//! The outlines of glyphs as path data of the draw API.
//!
//! A TrueType contour is a ring of points, each on the curve or off it.
//! Two points off the curve in a row have an implied point on the curve
//! at their middle. The walk starts at a point on the curve: the first
//! one, else the last one, else the middle of the first and the last.
//! Then a point on the curve after a point on the curve is a line, and a
//! point off the curve is the control of a quadratic to the next point
//! on the curve, real or implied. Each contour ends with a close.
//!
//! `runSegs` puts the glyphs of a shaped run (`shape.Run`) at their pens:
//! the face of each glyph (the font or one of its fallback faces), the
//! slant of an italic with no italic face, and the y axis of the font
//! (up) turned down. A font of the system has no outline, so its glyphs
//! are left out.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const draw = @import("draw.zig");
const pathdata = @import("pathdata.zig");
const ttf = @import("../text/ttf.zig");
const font_mod = @import("../text/font.zig");
const shape = @import("../text/shape.zig");

const Seg = pathdata.Seg;
const P = pathdata.P;

/// Appends the contours of `o` through `m` to `out`.
pub fn outlineSegs(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Seg), o: ttf.Outline, m: draw.Mat) !void {
    var start: usize = 0;
    for (o.contour_ends) |end_u| {
        const end: usize = end_u;
        if (end < start or end >= o.points.len) break;
        try contour(gpa, out, o.points[start .. end + 1], m);
        start = end + 1;
    }
}

fn at(m: draw.Mat, p: ttf.Point) P {
    return m.apply(p.x, p.y);
}

fn mid(a: P, b: P) P {
    return .{ (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 };
}

fn contour(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Seg), pts: []const ttf.Point, m: draw.Mat) !void {
    const n = pts.len;
    if (n < 2) return;
    // The first point on the curve, and the index after it.
    var first: P = undefined;
    var k: usize = 0;
    if (pts[0].on_curve) {
        first = at(m, pts[0]);
        k = 1;
    } else if (pts[n - 1].on_curve) {
        first = at(m, pts[n - 1]);
        k = 0;
    } else {
        first = mid(at(m, pts[0]), at(m, pts[n - 1]));
        k = 0;
    }
    try out.append(gpa, .{ .move = first });
    // The points after the start, once around, back to the start.
    const count = if (pts[0].on_curve) n - 1 else if (pts[n - 1].on_curve) n - 1 else n;
    var ctrl: ?P = null;
    for (0..count) |i| {
        const p = pts[(k + i) % n];
        const q = at(m, p);
        if (p.on_curve) {
            if (ctrl) |c| try out.append(gpa, .{ .quad = .{ c, q } }) else try out.append(gpa, .{ .line = q });
            ctrl = null;
        } else {
            if (ctrl) |c| try out.append(gpa, .{ .quad = .{ c, mid(c, q) } });
            ctrl = q;
        }
    }
    if (ctrl) |c| try out.append(gpa, .{ .quad = .{ c, first } });
    try out.append(gpa, .close);
}

/// Appends the outlines of the glyphs of `run` with the pen at (ox, oy)
/// of the run, in its device pixels, then through `m`.
pub fn runSegs(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Seg), run: *const shape.Run, ox: f64, oy: f64, m: draw.Mat) !void {
    if (run.parts.len == 0) return fontSegs(gpa, out, run, ox, oy, m);
    // A line of several fonts: each piece has its own.
    for (run.parts) |*p| try fontSegs(gpa, out, &p.run, ox, oy, m);
}

fn fontSegs(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Seg), run: *const shape.Run, ox: f64, oy: f64, m: draw.Mat) !void {
    for (run.glyphs) |g| {
        var font = run.font;
        var k = g.face;
        while (k > 0) : (k -= 1) font = font.fallback orelse break;
        if (font.system != null) continue;
        const o = font.face.outlineAt(gpa, g.id, font.axisCoords()) catch |e| switch (e) {
            error.OutOfMemory => return e,
            else => continue,
        };
        defer o.deinit(gpa);
        const us: f64 = font.unitScale();
        const shear: f64 = if (font.slant) font_mod.slant_shear else 0;
        // Font units, y up, to the device pixels of the run, y down.
        const g_m: draw.Mat = .{ .a = us, .c = us * shear, .d = -us, .e = ox + g.x, .f = oy + g.y };
        try outlineSegs(gpa, out, o, m.mul(g_m));
    }
}

test "glyphs: a contour with off points has implied points on the curve" {
    const gpa = std.testing.allocator;
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    defer out.deinit(gpa);
    // A square of four off points: four quadratics between the middles.
    const pts = [_]ttf.Point{ .{ .x = 0, .y = 0, .on_curve = false }, .{ .x = 10, .y = 0, .on_curve = false }, .{ .x = 10, .y = 10, .on_curve = false }, .{ .x = 0, .y = 10, .on_curve = false } };
    const ends = [_]u16{3};
    try outlineSegs(gpa, &out, .{ .points = &pts, .contour_ends = &ends }, .{});
    try std.testing.expectEqual(@as(usize, 6), out.items.len);
    try std.testing.expectEqual(P{ 0, 5 }, out.items[0].move);
    try std.testing.expectEqual(P{ 5, 0 }, out.items[1].quad[1]);
    try std.testing.expectEqual(P{ 0, 5 }, out.items[4].quad[1]);
    // A triangle of on points: three lines and a close.
    out.clearRetainingCapacity();
    const tri = [_]ttf.Point{ .{ .x = 0, .y = 0, .on_curve = true }, .{ .x = 4, .y = 0, .on_curve = true }, .{ .x = 0, .y = 4, .on_curve = true } };
    const e2 = [_]u16{2};
    try outlineSegs(gpa, &out, .{ .points = &tri, .contour_ends = &e2 }, .{});
    try std.testing.expectEqual(@as(usize, 4), out.items.len);
    try std.testing.expectEqual(P{ 0, 4 }, out.items[2].line);
}
