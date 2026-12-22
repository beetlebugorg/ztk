//! The named paints of a canvas (ticket C8 of docs/dev/canvas-scene.md,
//! ztk#1255): linear, radial, and conic gradients, and patterns of a
//! photo, with `CANVAS paint create`, `configure`, `cget`, `names`, and
//! `delete`.
//!
//! A gradient has stops: an offset from 0 to 1 and a color. The value t
//! of a point is its place along the gradient: the projection on the
//! line from `-from` to `-to` (linear), the distance from `-center` over
//! `-radius`, or from `-focus` to the circle (radial), or the angle around
//! `-center` from `-angle` over a full turn (conic). `-spread` maps a t
//! outside 0 to 1: `pad` keeps the end colors, `repeat` starts again, and
//! `reflect` goes back. The color at t mixes the two stops around it.
//!
//! With `-units item` (the default) the points of the paint are
//! fractions of the box of the item: 0 0 is its top left corner and 1 1
//! its bottom right corner. With `-units canvas` they are canvas points.
//! `-transform` maps the space of the paint to that space.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const xform = @import("xform.zig");

pub const Kind = enum { linear, radial, conic, pattern };
pub const Units = enum { item, canvas };
pub const Spread = enum { pad, repeat, reflect };

pub const Stop = struct { offset: f64, color: [4]f32 };

pub const Paint = struct {
    kind: Kind = .linear,
    from: [2]f64 = .{ 0, 0 },
    to: [2]f64 = .{ 1, 0 },
    center: [2]f64 = .{ 0.5, 0.5 },
    radius: f64 = 0.5,
    focus: ?[2]f64 = null,
    angle: f64 = 0,
    stops: []Stop = &.{},
    units: Units = .item,
    spread: Spread = .pad,
    transform: ?xform.Mat = null,
    image: []u8 = &.{},
    size: ?[2]f64 = null,
    /// The text of each option as the script gave it, for `cget` and
    /// `configure`. Owned.
    texts: [option_names.len]?[]u8 = @splat(null),

    pub fn deinit(p: *Paint, gpa: std.mem.Allocator) void {
        gpa.free(p.stops);
        gpa.free(p.image);
        for (p.texts) |t| if (t) |x| gpa.free(x);
    }

    /// The value t of the point (x, y) of the space of the paint, after
    /// the spread; null for a pattern.
    pub fn tAt(p: *const Paint, x: f64, y: f64) f64 {
        const raw: f64 = switch (p.kind) {
            .linear => blk: {
                const dx = p.to[0] - p.from[0];
                const dy = p.to[1] - p.from[1];
                const l2 = dx * dx + dy * dy;
                if (l2 == 0) break :blk 0;
                break :blk ((x - p.from[0]) * dx + (y - p.from[1]) * dy) / l2;
            },
            .radial => blk: {
                if (p.radius <= 0) break :blk 1;
                const f = p.focus orelse break :blk std.math.hypot(x - p.center[0], y - p.center[1]) / p.radius;
                // The t of the circle through the point on the ray from
                // the focus: |f + (q - f)/t - c| = r.
                const qx = x - f[0];
                const qy = y - f[1];
                const fx = f[0] - p.center[0];
                const fy = f[1] - p.center[1];
                // Solve for s = 1/t: |F + s Q| = r, a quadratic in s.
                const a = qx * qx + qy * qy;
                if (a == 0) break :blk 0;
                const b = 2 * (fx * qx + fy * qy);
                const c = fx * fx + fy * fy - p.radius * p.radius;
                const disc = b * b - 4 * a * c;
                if (disc < 0) break :blk 1;
                const s = (-b + @sqrt(disc)) / (2 * a);
                if (s <= 0) break :blk 1;
                break :blk 1 / s;
            },
            .conic => blk: {
                const ang = std.math.radiansToDegrees(std.math.atan2(y - p.center[1], x - p.center[0])) - p.angle;
                break :blk @mod(ang, 360) / 360;
            },
            .pattern => 0,
        };
        return spreadT(p.spread, raw);
    }

    /// The color at t, from the stops.
    pub fn colorAt(p: *const Paint, t: f64) [4]f32 {
        const s = p.stops;
        if (s.len == 0) return .{ 0, 0, 0, 0 };
        if (t <= s[0].offset) return s[0].color;
        for (s[1..], 1..) |b, i| {
            if (t <= b.offset) {
                const a = s[i - 1];
                const span = b.offset - a.offset;
                const u: f32 = if (span <= 0) 1 else @floatCast((t - a.offset) / span);
                var out: [4]f32 = undefined;
                for (0..4) |k| out[k] = a.color[k] + (b.color[k] - a.color[k]) * u;
                return out;
            }
        }
        return s[s.len - 1].color;
    }

    /// The offsets of the stops in (0, 1), where the color of a linear
    /// gradient changes its slope.
    pub fn breaks(p: *const Paint) []const Stop {
        return p.stops;
    }
};

pub fn spreadT(sp: Spread, t: f64) f64 {
    if (!std.math.isFinite(t)) return 0;
    return switch (sp) {
        .pad => std.math.clamp(t, 0, 1),
        .repeat => t - @floor(t),
        .reflect => blk: {
            const m = @mod(t, 2);
            break :blk if (m > 1) 2 - m else m;
        },
    };
}

/// The options of a paint, in the order of `configure`.
pub const option_names = [_][]const u8{ "-angle", "-center", "-focus", "-from", "-image", "-radius", "-size", "-spread", "-stops", "-to", "-transform", "-type", "-units" };

pub fn optionIndex(name: []const u8) ?usize {
    for (option_names, 0..) |n, i| if (std.mem.eql(u8, n, name)) return i;
    // A unique prefix.
    var hit: ?usize = null;
    for (option_names, 0..) |n, i| if (name.len > 1 and std.mem.startsWith(u8, n, name)) {
        if (hit != null) return null;
        hit = i;
    };
    return hit;
}

fn point(text: []const u8) ?[2]f64 {
    var it = std.mem.tokenizeAny(u8, text, " \t\r\n");
    var out: [2]f64 = undefined;
    for (0..2) |k| {
        const w = it.next() orelse return null;
        out[k] = std.fmt.parseFloat(f64, w) catch return null;
        if (!std.math.isFinite(out[k])) return null;
    }
    if (it.next() != null) return null;
    return out;
}

fn num(text: []const u8) ?f64 {
    const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " \t")) catch return null;
    return if (std.math.isFinite(v)) v else null;
}

/// Sets option `i` of `p` from `text`. The stops are a flat list of
/// offset and color pairs. Gives the message of an error.
pub fn setOption(gpa: std.mem.Allocator, p: *Paint, i: usize, text: []const u8, list: []const []const u8, buf: []u8) !?[]const u8 {
    const name = option_names[i];
    const bad = struct {
        fn f(b: []u8, n: []const u8, t: []const u8, want: []const u8) []const u8 {
            return std.fmt.bufPrint(b, "bad value \"{s}\" for {s}: must be {s}", .{ t, n, want }) catch "bad value";
        }
    }.f;
    switch (i) {
        0 => p.angle = num(text) orelse return bad(buf, name, text, "a number"),
        1 => p.center = point(text) orelse return bad(buf, name, text, "a point x y"),
        2 => p.focus = if (std.mem.trim(u8, text, " ").len == 0) null else point(text) orelse return bad(buf, name, text, "a point x y or empty"),
        3 => p.from = point(text) orelse return bad(buf, name, text, "a point x y"),
        4 => {
            const own = try gpa.dupe(u8, text);
            gpa.free(p.image);
            p.image = own;
        },
        5 => p.radius = num(text) orelse return bad(buf, name, text, "a number"),
        6 => p.size = if (std.mem.trim(u8, text, " ").len == 0) null else point(text) orelse return bad(buf, name, text, "a size w h or empty"),
        7 => p.spread = std.meta.stringToEnum(Spread, text) orelse return bad(buf, name, text, "pad, repeat, or reflect"),
        8 => {
            if (list.len % 2 != 0) return bad(buf, name, text, "a list of offset and color pairs");
            const st = try gpa.alloc(Stop, list.len / 2);
            errdefer gpa.free(st);
            var k: usize = 0;
            while (k < list.len) : (k += 2) {
                const off = num(list[k]) orelse return bad(buf, name, text, "a list of offset and color pairs");
                const c = geom.Color.parseTkAlpha(list[k + 1]) orelse return @import("../options.zig").colorMessage(buf, list[k + 1]);
                st[k / 2] = .{ .offset = std.math.clamp(off, 0, 1), .color = .{
                    @as(f32, @floatFromInt(c.r)) / 255,
                    @as(f32, @floatFromInt(c.g)) / 255,
                    @as(f32, @floatFromInt(c.b)) / 255,
                    @as(f32, @floatFromInt(c.a)) / 255,
                } };
            }
            // The offsets go up: a smaller offset takes the one before it.
            if (st.len > 1) for (st[1..], 1..) |*s, j| {
                s.offset = @max(s.offset, st[j - 1].offset);
            };
            gpa.free(p.stops);
            p.stops = st;
        },
        9 => p.to = point(text) orelse return bad(buf, name, text, "a point x y"),
        10 => p.transform = xform.parse(text) catch return bad(buf, name, text, "a list of 6 numbers or empty"),
        11 => p.kind = std.meta.stringToEnum(Kind, text) orelse return bad(buf, name, text, "linear, radial, conic, or pattern"),
        12 => p.units = std.meta.stringToEnum(Units, text) orelse return bad(buf, name, text, "item or canvas"),
        else => unreachable,
    }
    const own = try gpa.dupe(u8, text);
    if (p.texts[i]) |o| gpa.free(o);
    p.texts[i] = own;
    return null;
}

/// The text of option `i`, as `cget` gives it.
pub fn optionText(p: *const Paint, i: usize) []const u8 {
    if (p.texts[i]) |t| return t;
    return switch (i) {
        0 => "0",
        1 => "0.5 0.5",
        3 => "0 0",
        5 => "0.5",
        7 => "pad",
        9 => "1 0",
        11 => "linear",
        12 => "item",
        else => "",
    };
}

const testing = std.testing;

test "paints: linear, radial, conic, and the spread" {
    var p: Paint = .{};
    var stops = [_]Stop{ .{ .offset = 0, .color = .{ 0, 0, 0, 1 } }, .{ .offset = 1, .color = .{ 1, 1, 1, 1 } } };
    p.stops = &stops;
    try testing.expectApproxEqAbs(@as(f64, 0.25), p.tAt(0.25, 7), 1e-12);
    try testing.expectApproxEqAbs(@as(f32, 0.5), p.colorAt(0.5)[0], 1e-6);
    try testing.expectEqual(@as(f64, 1), p.tAt(3, 0));
    p.spread = .repeat;
    try testing.expectApproxEqAbs(@as(f64, 0.5), p.tAt(1.5, 0), 1e-12);
    p.spread = .reflect;
    try testing.expectApproxEqAbs(@as(f64, 0.25), p.tAt(1.75, 0), 1e-12);
    p.kind = .radial;
    p.spread = .pad;
    try testing.expectApproxEqAbs(@as(f64, 0.5), p.tAt(0.75, 0.5), 1e-12);
    p.focus = .{ 0.5, 0.5 };
    try testing.expectApproxEqAbs(@as(f64, 0.5), p.tAt(0.75, 0.5), 1e-12);
    p.focus = .{ 0.25, 0.5 };
    try testing.expectApproxEqAbs(@as(f64, 0), p.tAt(0.25, 0.5), 1e-12);
    try testing.expectApproxEqAbs(@as(f64, 1), p.tAt(1.0, 0.5), 1e-12);
    p.kind = .conic;
    try testing.expectApproxEqAbs(@as(f64, 0.25), p.tAt(0.5, 1.5), 1e-12);
}

test "paints: options" {
    const gpa = testing.allocator;
    var p: Paint = .{};
    defer p.deinit(gpa);
    var buf: [200]u8 = undefined;
    try testing.expectEqual(@as(?[]const u8, null), try setOption(gpa, &p, optionIndex("-stops").?, "0 red 1 #0000ff80", &.{ "0", "red", "1", "#0000ff80" }, &buf));
    try testing.expectEqual(@as(usize, 2), p.stops.len);
    try testing.expectApproxEqAbs(@as(f32, 128.0 / 255.0), p.stops[1].color[3], 1e-6);
    try testing.expectEqualStrings("bad value \"spin\" for -type: must be linear, radial, conic, or pattern", (try setOption(gpa, &p, optionIndex("-ty").?, "spin", &.{}, &buf)).?);
    try testing.expectEqualStrings("linear", optionText(&p, optionIndex("-type").?));
    try testing.expectEqual(@as(?usize, null), optionIndex("-s"));
}
