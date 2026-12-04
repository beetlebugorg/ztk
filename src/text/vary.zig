//! The axes of a variable font, and the place of a font on them
//! (docs/dev/variable-fonts.md, step 1). `Axes.parse` reads the axes of
//! `fvar` and the segment maps of `avar`. `Axes.normalize` turns a value
//! of the user on each axis into the normalized coordinates of the
//! OpenType specification ("OpenType Font Variations Overview", the
//! chapters of fvar and avar): the value is clamped to the axis, then
//! scaled to -1 below the default and to 1 above it, rounded to F2DOT14,
//! and then mapped by the piecewise linear map of `avar` for its axis.
//! `scalar` gives the weight of a region at a coordinate: the product
//! over the axes of a ramp that is 0 at the start and the end of the
//! region on that axis and 1 at its peak. The deltas of `gvar`, `HVAR`,
//! `MVAR`, and the device tables of `GPOS` are each multiplied by it.
//! `Gvar.deltas` reads the tuple variations of a glyph in `gvar`: the
//! packed point numbers and deltas of each tuple, times its scalar. A
//! tuple that names only some points of a simple glyph gives the other
//! points of each contour the inferred deltas of the specification.
//! Each read checks its offset against the length of the table, so a
//! bad table gives `error.BadFont`, and a font with more axes than
//! `max_axes` or a version 2 `avar` gives `error.Unsupported`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const max_axes = 4;
/// 1.0 in F2DOT14.
pub const one: i16 = 1 << 14;

const Err = error{ BadFont, Unsupported };

fn be16(d: []const u8, o: usize) error{BadFont}!u16 {
    if (o > d.len or d.len - o < 2) return error.BadFont;
    return std.mem.readInt(u16, d[o..][0..2], .big);
}

fn be16s(d: []const u8, o: usize) error{BadFont}!i16 {
    return @bitCast(try be16(d, o));
}

fn fixed(d: []const u8, o: usize) error{BadFont}!f64 {
    if (o > d.len or d.len - o < 4) return error.BadFont;
    const v: i32 = @bitCast(std.mem.readInt(u32, d[o..][0..4], .big));
    return @as(f64, @floatFromInt(v)) / 65536.0;
}

pub const Axis = struct {
    tag: [4]u8,
    min: f64,
    default: f64,
    max: f64,
};

pub const Axes = struct {
    count: u8 = 0,
    axis: [max_axes]Axis = undefined,
    /// The `avar` table, or empty for no maps.
    avar: []const u8 = &.{},
    /// The offset in `avar` of the segment map of each axis.
    map_at: [max_axes]u32 = @splat(0),

    /// Reads the axes of `fvar` and the maps of `avar` (null when the
    /// font has none). The slices must stay valid as long as the Axes.
    pub fn parse(fvar: []const u8, avar: ?[]const u8) Err!Axes {
        var a: Axes = .{};
        if (try be16(fvar, 0) != 1) return error.BadFont;
        const at = try be16(fvar, 4);
        const count = try be16(fvar, 8);
        const size = try be16(fvar, 10);
        if (count == 0 or size < 20) return error.BadFont;
        if (count > max_axes) return error.Unsupported;
        a.count = @intCast(count);
        for (0..count) |i| {
            const r = @as(usize, at) + i * size;
            if (r + 20 > fvar.len) return error.BadFont;
            const ax: Axis = .{
                .tag = fvar[r..][0..4].*,
                .min = try fixed(fvar, r + 4),
                .default = try fixed(fvar, r + 8),
                .max = try fixed(fvar, r + 12),
            };
            if (!(ax.min <= ax.default and ax.default <= ax.max)) return error.BadFont;
            a.axis[i] = ax;
        }
        const t = avar orelse return a;
        switch (try be16(t, 0)) {
            1 => {},
            2 => return error.Unsupported,
            else => return error.BadFont,
        }
        // A map for another count of axes does not belong to these
        // axes. The font is read with no maps, as with no avar.
        if (try be16(t, 6) != count) return a;
        var o: usize = 8;
        for (0..count) |i| {
            a.map_at[i] = @intCast(o);
            const n = try be16(t, o);
            if (o + 2 + @as(usize, n) * 4 > t.len) return error.BadFont;
            // The from values go up, or the map has no meaning.
            var prev: i32 = std.math.minInt(i32);
            for (0..n) |k| {
                const from = try be16s(t, o + 2 + k * 4);
                if (from < prev) return error.BadFont;
                prev = from;
            }
            o += 2 + @as(usize, n) * 4;
        }
        a.avar = t;
        return a;
    }

    /// The index of the axis `tag`, or null.
    pub fn find(a: *const Axes, tag: *const [4]u8) ?usize {
        for (a.axis[0..a.count], 0..) |ax, i| if (std.mem.eql(u8, &ax.tag, tag)) return i;
        return null;
    }

    /// The normalized coordinates, in F2DOT14, for a value of the user on
    /// each axis. A NaN value, or a missing one, is the default.
    pub fn normalize(a: *const Axes, user: []const f64, out: *[max_axes]i16) void {
        out.* = @splat(0);
        for (a.axis[0..a.count], 0..) |ax, i| {
            const v = if (i < user.len and !std.math.isNan(user[i])) std.math.clamp(user[i], ax.min, ax.max) else ax.default;
            var n: f64 = 0;
            if (v < ax.default and ax.default > ax.min) n = (v - ax.default) / (ax.default - ax.min);
            if (v > ax.default and ax.max > ax.default) n = (v - ax.default) / (ax.max - ax.default);
            out[i] = a.map(i, toF2dot14(n));
        }
    }

    /// The value of the map of `avar` for axis `i` at `x`.
    fn map(a: *const Axes, i: usize, x: i16) i16 {
        if (a.avar.len == 0) return x;
        const o: usize = a.map_at[i];
        // parse checked each pair, so these reads stay inside the table.
        const n = be16(a.avar, o) catch return x;
        if (n == 0) return x;
        const from = struct {
            fn at(t: []const u8, base: usize, k: usize) i32 {
                return be16s(t, base + 2 + k * 4) catch 0;
            }
        }.at;
        const to = struct {
            fn at(t: []const u8, base: usize, k: usize) i32 {
                return be16s(t, base + 2 + k * 4 + 2) catch 0;
            }
        }.at;
        // Below the first pair or above the last one, the map moves the
        // value by the offset of that pair.
        if (x <= from(a.avar, o, 0)) return clampF2dot14(to(a.avar, o, 0) + (x - from(a.avar, o, 0)));
        const last = @as(usize, n) - 1;
        if (x >= from(a.avar, o, last)) return clampF2dot14(to(a.avar, o, last) + (x - from(a.avar, o, last)));
        var k: usize = 1;
        while (k < n and from(a.avar, o, k) < x) k += 1;
        const f0 = from(a.avar, o, k - 1);
        const f1 = from(a.avar, o, k);
        const t0 = to(a.avar, o, k - 1);
        const t1 = to(a.avar, o, k);
        if (f1 == x) return clampF2dot14(t1);
        if (f1 == f0) return clampF2dot14(t0);
        const r = @as(f64, @floatFromInt(t0)) + @as(f64, @floatFromInt(t1 - t0)) * @as(f64, @floatFromInt(x - f0)) / @as(f64, @floatFromInt(f1 - f0));
        return clampF2dot14(@intFromFloat(@round(r)));
    }
};

fn toF2dot14(v: f64) i16 {
    return clampF2dot14(@intFromFloat(@round(std.math.clamp(v, -1, 1) * one)));
}

fn clampF2dot14(v: i32) i16 {
    return @intCast(std.math.clamp(v, -one, one));
}

/// The weight of a region at the coordinates `coords`: for each axis the
/// region has a start, a peak, and an end, in F2DOT14.
pub fn scalar(coords: []const i16, start: []const i16, peak: []const i16, end: []const i16) f32 {
    var s: f32 = 1;
    for (coords, start, peak, end) |c, lo, p, hi| {
        // An axis with no peak, or with a region that does not make a
        // ramp, does not limit the region.
        if (p == 0 or lo > p or p > hi) continue;
        if (lo < 0 and hi > 0) continue;
        if (c == p) continue;
        if (c <= lo or c >= hi) return 0;
        s *= if (c < p)
            @as(f32, @floatFromInt(c - lo)) / @as(f32, @floatFromInt(p - lo))
        else
            @as(f32, @floatFromInt(hi - c)) / @as(f32, @floatFromInt(hi - p));
    }
    return s;
}

/// The start and the end of a tuple of `gvar` with no intermediate
/// region: from 0 to its peak on each axis.
pub fn implicitRegion(peak: []const i16, start: []i16, end: []i16) void {
    for (peak, start, end) |p, *lo, *hi| {
        lo.* = @min(p, 0);
        hi.* = @max(p, 0);
    }
}

/// The most tuple variations of one glyph.
pub const max_tuples = 4096;
/// The most points of one glyph, with the four phantom points.
pub const max_points = 16384 + 4;

/// The `gvar` table: the deltas of the points of each glyph.
pub const Gvar = struct {
    t: []const u8,
    axis_count: u8,
    shared_at: usize,
    shared_count: u16,
    glyph_count: u16,
    long: bool,
    array_at: usize,

    pub fn parse(t: []const u8, axis_count: u8) Err!Gvar {
        if (try be16(t, 0) != 1) return error.BadFont;
        if (try be16(t, 4) != axis_count) return error.BadFont;
        const shared_count = try be16(t, 6);
        const shared_at = try be32(t, 8);
        const glyph_count = try be16(t, 12);
        const long = (try be16(t, 14)) & 1 != 0;
        const array_at = try be32(t, 16);
        if (@as(u64, shared_at) + @as(u64, shared_count) * axis_count * 2 > t.len) return error.BadFont;
        const offs_len = (@as(usize, glyph_count) + 1) * @as(usize, if (long) 4 else 2);
        if (20 + offs_len > t.len or array_at > t.len) return error.BadFont;
        return .{ .t = t, .axis_count = axis_count, .shared_at = shared_at, .shared_count = shared_count, .glyph_count = glyph_count, .long = long, .array_at = array_at };
    }

    fn offset(g: *const Gvar, i: usize) error{BadFont}!usize {
        return if (g.long) try be32(g.t, 20 + i * 4) else @as(usize, try be16(g.t, 20 + i * 2)) * 2;
    }

    /// The variation data of a glyph, or empty.
    fn glyphData(g: *const Gvar, glyph: u16) error{BadFont}![]const u8 {
        if (glyph >= g.glyph_count) return &.{};
        const a = g.array_at + try g.offset(glyph);
        const b = g.array_at + try g.offset(@as(usize, glyph) + 1);
        if (a > b or b > g.t.len) return error.BadFont;
        return g.t[a..b];
    }

    /// Adds the deltas of the glyph at `coords` to `dx` and `dy`, one for
    /// each point with the four phantom points last. `orig_x` and
    /// `orig_y` are the points of the glyph, and `ends` the index of the
    /// last point of each contour, for the inferred deltas of a simple
    /// glyph. A composite glyph gives no `ends`: a point with no delta
    /// does not move.
    pub fn deltas(g: *const Gvar, gpa: std.mem.Allocator, glyph: u16, coords: []const i16, orig_x: []const f32, orig_y: []const f32, ends: ?[]const u16, dx: []f32, dy: []f32) error{ BadFont, Unsupported, OutOfMemory }!void {
        const n = dx.len;
        if (n > max_points or dy.len != n or orig_x.len != n or orig_y.len != n) return error.BadFont;
        const d = try g.glyphData(glyph);
        if (d.len == 0) return;
        const head = try be16(d, 0);
        const count = head & 0x0fff;
        if (count > max_tuples) return error.Unsupported;
        var ser: usize = try be16(d, 2);
        if (ser > d.len) return error.BadFont;

        const scratch = try gpa.alloc(u16, 2 * n);
        defer gpa.free(scratch);
        const shared_pts = scratch[0..n];
        const own_pts = scratch[n..];
        const fl = try gpa.alloc(f32, 4 * n);
        defer gpa.free(fl);
        const tx = fl[0..n];
        const ty = fl[n .. 2 * n];
        const ux = fl[2 * n .. 3 * n];
        const uy = fl[3 * n ..];
        const touched = try gpa.alloc(bool, n);
        defer gpa.free(touched);

        var shared: ?[]const u16 = null; // null: all points
        if (head & 0x8000 != 0) shared = try readPoints(d, &ser, d.len, shared_pts);

        var at: usize = 4;
        const ac: usize = g.axis_count;
        var peak: [max_axes]i16 = undefined;
        var lo: [max_axes]i16 = undefined;
        var hi: [max_axes]i16 = undefined;
        for (0..count) |_| {
            const size = try be16(d, at);
            const idx = try be16(d, at + 2);
            at += 4;
            if (idx & 0x8000 != 0) {
                for (0..ac) |k| peak[k] = try be16s(d, at + k * 2);
                at += ac * 2;
            } else {
                const si = idx & 0x0fff;
                if (si >= g.shared_count) return error.BadFont;
                for (0..ac) |k| peak[k] = try be16s(g.t, g.shared_at + (@as(usize, si) * ac + k) * 2);
            }
            if (idx & 0x4000 != 0) {
                for (0..ac) |k| lo[k] = try be16s(d, at + k * 2);
                for (0..ac) |k| hi[k] = try be16s(d, at + (ac + k) * 2);
                at += ac * 4;
            } else implicitRegion(peak[0..ac], lo[0..ac], hi[0..ac]);
            const end = ser + size;
            if (end > d.len) return error.BadFont;
            defer ser = end;
            const s = scalar(coords[0..ac], lo[0..ac], peak[0..ac], hi[0..ac]);
            if (s == 0) continue;
            var pos = ser;
            const pts = if (idx & 0x2000 != 0) try readPoints(d, &pos, end, own_pts) else shared;
            const m = if (pts) |p| p.len else n;
            try readDeltas(d, &pos, end, ux[0..m]);
            try readDeltas(d, &pos, end, uy[0..m]);
            const p = pts orelse {
                for (dx, dy, ux, uy) |*x, *y, a, b| {
                    x.* += s * a;
                    y.* += s * b;
                }
                continue;
            };
            @memset(tx, 0);
            @memset(ty, 0);
            @memset(touched, false);
            for (p, ux[0..m], uy[0..m]) |i, a, b| {
                if (i >= n) return error.BadFont;
                tx[i] = a;
                ty[i] = b;
                touched[i] = true;
            }
            if (ends) |e| try infer(e, orig_x, orig_y, touched, tx, ty);
            for (dx, dy, tx, ty) |*x, *y, a, b| {
                x.* += s * a;
                y.* += s * b;
            }
        }
    }
};

fn be32(d: []const u8, o: usize) error{BadFont}!u32 {
    if (o > d.len or d.len - o < 4) return error.BadFont;
    return std.mem.readInt(u32, d[o..][0..4], .big);
}

fn byte(d: []const u8, pos: *usize, end: usize) error{BadFont}!u8 {
    if (pos.* >= end or pos.* >= d.len) return error.BadFont;
    defer pos.* += 1;
    return d[pos.*];
}

/// Reads packed point numbers into `out`. Null means all the points.
fn readPoints(d: []const u8, pos: *usize, end: usize, out: []u16) error{BadFont}!?[]const u16 {
    var count: usize = try byte(d, pos, end);
    if (count == 0) return null;
    if (count & 0x80 != 0) count = ((count & 0x7f) << 8) | try byte(d, pos, end);
    if (count > out.len) return error.BadFont;
    var i: usize = 0;
    var cur: u32 = 0;
    while (i < count) {
        const control = try byte(d, pos, end);
        const run = (control & 0x7f) + @as(usize, 1);
        if (i + run > count) return error.BadFont;
        for (0..run) |_| {
            if (control & 0x80 != 0) {
                const hi_b = try byte(d, pos, end);
                cur += (@as(u32, hi_b) << 8) | try byte(d, pos, end);
            } else cur += try byte(d, pos, end);
            if (cur > 0xffff) return error.BadFont;
            out[i] = @intCast(cur);
            i += 1;
        }
    }
    return out[0..count];
}

/// Reads packed deltas, one for each item of `out`.
fn readDeltas(d: []const u8, pos: *usize, end: usize, out: []f32) error{BadFont}!void {
    var i: usize = 0;
    while (i < out.len) {
        const control = try byte(d, pos, end);
        const run = (control & 0x3f) + @as(usize, 1);
        if (i + run > out.len) return error.BadFont;
        for (out[i..][0..run]) |*v| {
            v.* = switch (control & 0xc0) {
                0x80 => 0,
                0x40 => blk: {
                    const a = try byte(d, pos, end);
                    const b = try byte(d, pos, end);
                    break :blk @floatFromInt(@as(i16, @bitCast((@as(u16, a) << 8) | b)));
                },
                0xc0 => blk: {
                    var w: u32 = 0;
                    for (0..4) |_| w = (w << 8) | try byte(d, pos, end);
                    break :blk @floatFromInt(@as(i32, @bitCast(w)));
                },
                else => @floatFromInt(@as(i8, @bitCast(try byte(d, pos, end)))),
            };
        }
        i += run;
    }
}

/// The inferred deltas of the points that a tuple does not name, for
/// each contour: one named point moves the whole contour, and a point
/// between two named points gets, on each axis, the delta interpolated
/// from their original places, or the delta of the nearer one when it is
/// outside them.
fn infer(ends: []const u16, ox: []const f32, oy: []const f32, touched: []const bool, tx: []f32, ty: []f32) error{BadFont}!void {
    var start: usize = 0;
    for (ends) |e_| {
        const e: usize = e_;
        if (e < start or e >= touched.len) return error.BadFont;
        defer start = e + 1;
        var first: ?usize = null;
        var i = start;
        while (i <= e) : (i += 1) if (touched[i]) {
            first = i;
            break;
        };
        const f = first orelse continue;
        var p1 = f;
        while (true) {
            // The next named point after p1, around the contour.
            var p2 = if (p1 == e) start else p1 + 1;
            while (!touched[p2]) p2 = if (p2 == e) start else p2 + 1;
            var q = if (p1 == e) start else p1 + 1;
            while (q != p2) : (q = if (q == e) start else q + 1) {
                tx[q] = interp(ox[q], ox[p1], ox[p2], tx[p1], tx[p2]);
                ty[q] = interp(oy[q], oy[p1], oy[p2], ty[p1], ty[p2]);
            }
            p1 = p2;
            if (p1 == f) break;
        }
    }
}

fn interp(c: f32, c1: f32, c2: f32, d1: f32, d2: f32) f32 {
    if (c1 == c2) return if (d1 == d2) d1 else 0;
    const lo_c, const lo_d, const hi_c, const hi_d = if (c1 < c2) .{ c1, d1, c2, d2 } else .{ c2, d2, c1, d1 };
    if (c <= lo_c) return lo_d;
    if (c >= hi_c) return hi_d;
    return lo_d + (c - lo_c) * (hi_d - lo_d) / (hi_c - lo_c);
}

// ---- tests ----

/// The `fvar` and `avar` tables of InterVariable.ttf of Inter 4.1: the
/// header and the two axis records of fvar, and all of avar.
const inter_fvar = hex("0001000000100002000200140009000e" ++
    "6f70737a000e0000000e000000200000" ++ "00000100" ++
    "7767687400640000019000000384000000000101");
const inter_avar = hex("00010000000000020003c000c000000000004000400000" ++
    "07c000c000000000000ccd0b85199a170a2666228f333330a440004000");

fn hex(comptime s: []const u8) [s.len / 2]u8 {
    var out: [s.len / 2]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, s) catch unreachable;
    return out;
}

fn wghtOf(a: *const Axes, w: f64) i16 {
    var out: [max_axes]i16 = undefined;
    a.normalize(&.{ std.math.nan(f64), w }, &out);
    return out[1];
}

test "vary: the axes of Inter, and wght with the map of avar" {
    const a = try Axes.parse(&inter_fvar, &inter_avar);
    try std.testing.expectEqual(@as(u8, 2), a.count);
    try std.testing.expectEqual(@as(?usize, 0), a.find("opsz"));
    try std.testing.expectEqual(@as(?usize, 1), a.find("wght"));
    try std.testing.expectEqual(@as(f64, 100), a.axis[1].min);
    try std.testing.expectEqual(@as(f64, 400), a.axis[1].default);
    try std.testing.expectEqual(@as(f64, 900), a.axis[1].max);
    // 400 is the default, 100 and 900 are the ends.
    try std.testing.expectEqual(@as(i16, 0), wghtOf(&a, 400));
    try std.testing.expectEqual(-one, wghtOf(&a, 100));
    try std.testing.expectEqual(one, wghtOf(&a, 900));
    // The pairs of the map: 0.2 (3277) goes to 2949, 0.4 to 5898, and
    // 0.6 to 8847.
    try std.testing.expectEqual(@as(i16, 2949), wghtOf(&a, 500));
    try std.testing.expectEqual(@as(i16, 5898), wghtOf(&a, 600));
    try std.testing.expectEqual(@as(i16, 8847), wghtOf(&a, 700));
    // 450 is 0.1 (1638), between the pairs 0 and 3277: 1638 * 2949 / 3277.
    try std.testing.expectEqual(@as(i16, 1474), wghtOf(&a, 450));
    // A value outside the axis is clamped.
    try std.testing.expectEqual(one, wghtOf(&a, 2000));
    // With no avar, 500 stays 0.2.
    const plain = try Axes.parse(&inter_fvar, null);
    try std.testing.expectEqual(@as(i16, 3277), wghtOf(&plain, 500));
    // opsz has the identity map, and its default is its minimum.
    var out: [max_axes]i16 = undefined;
    a.normalize(&.{ 23, 400 }, &out);
    try std.testing.expectEqual(@as(i16, 8192), out[0]);
    a.normalize(&.{ 10, 400 }, &out);
    try std.testing.expectEqual(@as(i16, 0), out[0]);
}

test "vary: a bad fvar or avar gives an error and no read outside" {
    // Cut at each length.
    for (0..inter_fvar.len) |n| {
        if (Axes.parse(inter_fvar[0..n], null)) |_| return error.TestUnexpectedResult else |_| {}
    }
    for (0..inter_avar.len) |n| {
        if (Axes.parse(&inter_fvar, inter_avar[0..n])) |_| return error.TestUnexpectedResult else |_| {}
    }
    // Five axes are past the limit.
    var five = inter_fvar;
    five[9] = 5;
    try std.testing.expectError(error.Unsupported, Axes.parse(&five, null));
    // A version 2 avar.
    var v2 = inter_avar;
    v2[1] = 2;
    try std.testing.expectError(error.Unsupported, Axes.parse(&inter_fvar, &v2));
    // A map whose from values go down.
    var down = inter_avar;
    down[32] = 0x20; // the from value of the pair of 0.2 is now above 0.4
    try std.testing.expectError(error.BadFont, Axes.parse(&inter_fvar, &down));
    // A default outside the axis.
    var bad = inter_fvar;
    bad[16 + 20 + 8] = 0x10;
    try std.testing.expectError(error.BadFont, Axes.parse(&bad, null));
}

test "vary: the scalar of a region" {
    const h = one / 2;
    // The peak gives 1, half way gives 0.5, outside gives 0.
    try std.testing.expectEqual(@as(f32, 1), scalar(&.{one}, &.{0}, &.{one}, &.{one}));
    try std.testing.expectEqual(@as(f32, 0.5), scalar(&.{h}, &.{0}, &.{one}, &.{one}));
    try std.testing.expectEqual(@as(f32, 0), scalar(&.{-h}, &.{0}, &.{one}, &.{one}));
    try std.testing.expectEqual(@as(f32, 0), scalar(&.{0}, &.{0}, &.{one}, &.{one}));
    // An intermediate region from 0.25 to 1 with its peak at 0.5.
    try std.testing.expectEqual(@as(f32, 0.5), scalar(&.{one / 4 + one / 8}, &.{one / 4}, &.{h}, &.{one}));
    try std.testing.expectEqual(@as(f32, 0.5), scalar(&.{one / 4 * 3}, &.{one / 4}, &.{h}, &.{one}));
    // A peak of 0 does not limit the axis, and two axes multiply.
    try std.testing.expectEqual(@as(f32, 0.25), scalar(&.{ h, h, -one }, &.{ 0, 0, 0 }, &.{ one, one, 0 }, &.{ one, one, 0 }));
    // A region across 0 does not limit the axis.
    try std.testing.expectEqual(@as(f32, 1), scalar(&.{-h}, &.{-one}, &.{h}, &.{one}));
    // A tuple of gvar with only a peak.
    var lo: [2]i16 = undefined;
    var hi: [2]i16 = undefined;
    implicitRegion(&.{ -one, h }, &lo, &hi);
    try std.testing.expectEqualSlices(i16, &.{ -one, 0 }, &lo);
    try std.testing.expectEqualSlices(i16, &.{ 0, h }, &hi);
    try std.testing.expectEqual(@as(f32, 0.5), scalar(&.{ -h, h }, &lo, &.{ -one, h }, &hi));
}
