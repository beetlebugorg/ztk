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
