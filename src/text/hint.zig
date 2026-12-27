//! A small autohinter: it moves the edges of a glyph outline to whole
//! device pixels before the rasterizer fills it (ztk#2170).
//!
//! The input is an outline in device pixels. For one axis, an edge is
//! a straight segment between two on-curve points along the other axis
//! (the top of a bar or the side of a stem) or an on-curve point at an
//! extreme of its contour (the top of an "o").
//!
//! `hintslight` (`snapBlues`) moves the y axis only, with the blue zones
//! of the font, as the light hinting of FreeType and the slight hinting
//! of fontconfig do (ztk#2347). A zone is a height that the letters
//! share: the baseline, the x-height, the cap height, the top of the
//! ascenders, and the bottom of the descenders. `blues` measures each
//! zone once for a face: the flat edge of a reference letter ("x" for
//! the x-height, "H" for the cap height) and the overshoot of a round
//! letter ("o", "O"). At each size the flat edge of a zone goes to its
//! nearest whole pixel, once, so each glyph gets the same row. An edge
//! of a glyph in a zone goes to that row; a round edge keeps its
//! overshoot inside the zone, on the same row while the overshoot is
//! less than half a pixel and on whole pixels after. The other points
//! move by linear interpolation between the zone edges around them, so
//! a stem keeps its weight, and no vertical edge moves.
//!
//! `hintmedium` and `hintfull` (`snap`) hint both axes, each glyph on its
//! own. The hinter sorts the edge positions and joins positions closer
//! than 0.02 pixels. Each edge goes to its nearest whole pixel. An edge
//! that rounds onto the edge before it, with at least 0.3 pixels between
//! them, goes one pixel after it, so a thin stem keeps one pixel. The
//! other points move by linear interpolation between the two edges around
//! them, or with the nearest edge outside the first and the last edge. So
//! the outline keeps its order of points and its shape between the edges.
//! ztk has no interpreter of the hint programs of TrueType.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ttf = @import("ttf.zig");

pub const Axis = enum { x, y };

fn at(p: ttf.Point, axis: Axis) f32 {
    return if (axis == .x) p.x else p.y;
}

fn across(p: ttf.Point, axis: Axis) f32 {
    return if (axis == .x) p.y else p.x;
}

/// Moves the edges of the points (in device pixels) along `axis` to
/// whole pixels. `ends` has the index of the last point of each contour.
pub fn snap(gpa: std.mem.Allocator, pts: []ttf.Point, ends: []const u16, axis: Axis) !void {
    var edges: std.ArrayListUnmanaged(f32) = .empty;
    defer edges.deinit(gpa);
    try collectEdges(gpa, &edges, pts, ends, axis);
    if (edges.items.len == 0) return;
    sort.stable(f32, edges.items, {}, std.sort.asc(f32));
    // Join the positions closer than 0.02 pixels.
    var n: usize = 1;
    for (edges.items[1..]) |v| {
        if (v - edges.items[n - 1] >= 0.02) {
            edges.items[n] = v;
            n += 1;
        }
    }
    const from = edges.items[0..n];
    const to = try gpa.alloc(f32, n);
    defer gpa.free(to);
    for (from, 0..) |v, i| {
        var s = @round(v);
        if (i > 0 and s <= to[i - 1]) s = if (v - from[i - 1] >= 0.3) to[i - 1] + 1 else to[i - 1];
        to[i] = s;
    }
    for (pts) |*p| {
        const v = at(p.*, axis);
        const m = map(from, to, v);
        if (axis == .x) p.x = m else p.y = m;
    }
}

/// Appends the positions of the edges of the points along `axis`.
fn collectEdges(gpa: std.mem.Allocator, edges: *std.ArrayListUnmanaged(f32), pts: []const ttf.Point, ends: []const u16, axis: Axis) !void {
    var start: usize = 0;
    for (ends) |end_u| {
        const end: usize = end_u;
        if (end < start or end >= pts.len) return error.BadOutline;
        const c = pts[start .. end + 1];
        start = end + 1;
        if (c.len < 2) continue;
        for (c, 0..) |p, i| {
            const next = c[(i + 1) % c.len];
            if (!p.on_curve) {
                // Two off-curve points have an implied on-curve point
                // between them; at the same height it is the extreme of a
                // round curve, such as the top of an "o".
                if (!next.on_curve and @abs(at(next, axis) - at(p, axis)) < 1e-3) try edges.append(gpa, (at(p, axis) + at(next, axis)) / 2);
                continue;
            }
            const prev = c[(i + c.len - 1) % c.len];
            const v = at(p, axis);
            const flat = next.on_curve and @abs(at(next, axis) - v) < 1e-3 and @abs(across(next, axis) - across(p, axis)) > 0.25;
            const dp = at(prev, axis) - v;
            const dn = at(next, axis) - v;
            // An extreme, or a point where the curve is level, as at the
            // top of a curve with its control points at the same height.
            const extreme = (dp > -1e-3 and dn > -1e-3) or (dp < 1e-3 and dn < 1e-3);
            if (flat or extreme) try edges.append(gpa, v);
        }
    }
}

/// A blue zone in font units, y up: the height of the flat edge of its
/// reference letter, and the height of the overshoot of its round letter.
pub const Zone = struct { flat: f32, over: f32 };

/// The blue zones of a face (`blues`).
pub const Blues = struct {
    zones: [5]Zone = undefined,
    len: u8 = 0,

    pub fn slice(b: *const Blues) []const Zone {
        return b.zones[0..b.len];
    }

    fn add(b: *Blues, flat: f32, over: f32) void {
        for (b.slice()) |z| if (z.flat == flat) return;
        b.zones[b.len] = .{ .flat = flat, .over = over };
        b.len += 1;
    }
};

/// The lowest and the highest on-curve point of the glyph of `cp`, in
/// font units, or null when the face has no outline for it.
fn extent(gpa: std.mem.Allocator, face: *const ttf.Face, coords: []const i16, cp: u21) ?[2]f32 {
    const g = face.glyphIndex(cp);
    if (g == 0) return null;
    const o = face.outlineAt(gpa, g, coords) catch return null;
    defer o.deinit(gpa);
    var lo = std.math.inf(f32);
    var hi = -std.math.inf(f32);
    for (o.points, 0..) |p, i| {
        // An implied on-curve point between two off-curve points.
        const q = o.points[if (i + 1 < o.points.len) i + 1 else i];
        const y = if (p.on_curve) p.y else if (!q.on_curve) (p.y + q.y) / 2 else continue;
        lo = @min(lo, y);
        hi = @max(hi, y);
    }
    return if (lo <= hi) .{ lo, hi } else null;
}

/// Measures the blue zones of a face: the baseline and the x-height from
/// "x" and "o", the cap height from "H" and "O", the top of the
/// ascenders from "l", and the bottom of the descenders from "p". A
/// face with no Latin letters has fewer zones.
pub fn blues(gpa: std.mem.Allocator, face: *const ttf.Face, coords: []const i16) Blues {
    var b: Blues = .{};
    const x = extent(gpa, face, coords, 'x');
    const o = extent(gpa, face, coords, 'o');
    if (x) |e| {
        b.add(e[0], if (o) |r| @min(r[0], e[0]) else e[0]);
        b.add(e[1], if (o) |r| @max(r[1], e[1]) else e[1]);
    }
    if (extent(gpa, face, coords, 'H')) |e| {
        if (x == null) b.add(e[0], e[0]);
        const r = extent(gpa, face, coords, 'O');
        b.add(e[1], if (r) |v| @max(v[1], e[1]) else e[1]);
    }
    if (extent(gpa, face, coords, 'l')) |e| b.add(e[1], e[1]);
    if (extent(gpa, face, coords, 'p')) |e| b.add(e[0], e[0]);
    return b;
}

/// The edges in this distance of a zone, in pixels, are in the zone.
const zone_slack = 0.3;

/// Moves the y of the points (in device pixels, y down, the baseline
/// at 0) with the blue zones `b` of the font at `scale` device pixels
/// for each font unit: the edges in a zone go to the row of the zone,
/// and the other points move by interpolation. The x does not change.
pub fn snapBlues(gpa: std.mem.Allocator, pts: []ttf.Point, ends: []const u16, b: *const Blues, scale: f32) !void {
    var edges: std.ArrayListUnmanaged(f32) = .empty;
    defer edges.deinit(gpa);
    try collectEdges(gpa, &edges, pts, ends, .y);
    if (edges.items.len == 0) return;
    sort.stable(f32, edges.items, {}, std.sort.asc(f32));
    var from: std.ArrayListUnmanaged(f32) = .empty;
    defer from.deinit(gpa);
    var to: std.ArrayListUnmanaged(f32) = .empty;
    defer to.deinit(gpa);
    for (edges.items) |v| {
        const target = zoneTarget(b, scale, v) orelse continue;
        if (from.items.len > 0 and v - from.items[from.items.len - 1] < 0.02) continue;
        try from.append(gpa, v);
        // Keep the order of the edges.
        try to.append(gpa, if (to.items.len > 0) @max(target, to.items[to.items.len - 1]) else target);
    }
    if (from.items.len == 0) return;
    for (pts) |*p| p.y = map(from.items, to.items, p.y);
}

/// The row of an edge at `v` (device pixels, y down) in a zone, or null
/// for an edge in no zone. The flat edge of the zone goes to its nearest
/// row. The overshoot stays on that row while it is less than half a
/// pixel, and else goes to whole pixels from the row. An edge between
/// the two moves by interpolation.
fn zoneTarget(b: *const Blues, scale: f32, v: f32) ?f32 {
    for (b.slice()) |z| {
        const flat = -z.flat * scale;
        const over = -z.over * scale;
        if (v < @min(flat, over) - zone_slack or v > @max(flat, over) + zone_slack) continue;
        const row = @round(flat);
        const dist = over - flat;
        const over_row = if (@abs(dist) < 0.5) row else row + @round(dist);
        if (@abs(dist) < 1e-3) return row;
        const t = std.math.clamp((v - flat) / dist, 0, 1);
        return row + t * (over_row - row);
    }
    return null;
}
/// The place of `v` after the edges `from` moved to `to`.
fn map(from: []const f32, to: []const f32, v: f32) f32 {
    const last = from.len - 1;
    if (v <= from[0]) return v + (to[0] - from[0]);
    if (v >= from[last]) return v + (to[last] - from[last]);
    var lo: usize = 0;
    var hi: usize = last;
    while (hi - lo > 1) {
        const m = (lo + hi) / 2;
        if (from[m] <= v) lo = m else hi = m;
    }
    const t = (v - from[lo]) / (from[hi] - from[lo]);
    return to[lo] + t * (to[hi] - to[lo]);
}

test "hint: the edges of a bar go to whole pixels" {
    // A bar from y 2.3 to 3.6 and x 0.4 to 5.2.
    var pts = [_]ttf.Point{
        .{ .x = 0.4, .y = 2.3, .on_curve = true },
        .{ .x = 5.2, .y = 2.3, .on_curve = true },
        .{ .x = 5.2, .y = 3.6, .on_curve = true },
        .{ .x = 0.4, .y = 3.6, .on_curve = true },
    };
    try snap(std.testing.allocator, &pts, &.{3}, .y);
    try std.testing.expectEqual(@as(f32, 2), pts[0].y);
    try std.testing.expectEqual(@as(f32, 4), pts[2].y);
    // The x axis does not change.
    try std.testing.expectEqual(@as(f32, 0.4), pts[0].x);
    try snap(std.testing.allocator, &pts, &.{3}, .x);
    try std.testing.expectEqual(@as(f32, 0), pts[0].x);
    try std.testing.expectEqual(@as(f32, 5), pts[1].x);
}

test "hint: a thin stem keeps one pixel" {
    // A stem 0.5 pixels wide that rounds to one place.
    var pts = [_]ttf.Point{
        .{ .x = 2.1, .y = 0, .on_curve = true },
        .{ .x = 2.1, .y = 8, .on_curve = true },
        .{ .x = 2.6, .y = 8, .on_curve = true },
        .{ .x = 2.6, .y = 0, .on_curve = true },
    };
    try snap(std.testing.allocator, &pts, &.{3}, .x);
    try std.testing.expectEqual(@as(f32, 2), pts[0].x);
    try std.testing.expectEqual(@as(f32, 3), pts[2].x);
}

test "hint: the blue zones put a flat top and a round top on one row" {
    // A zone with the flat edge at 10.3 font units and the overshoot at
    // 10.6, at the scale 1: the "x" top and the "o" top go to row -10.
    var b: Blues = .{};
    b.add(10.3, 10.6);
    b.add(0, -0.2);
    var bar = [_]ttf.Point{
        .{ .x = 0, .y = 0, .on_curve = true },
        .{ .x = 5, .y = 0, .on_curve = true },
        .{ .x = 5, .y = -10.3, .on_curve = true },
        .{ .x = 0, .y = -10.3, .on_curve = true },
    };
    try snapBlues(std.testing.allocator, &bar, &.{3}, &b, 1);
    try std.testing.expectEqual(@as(f32, -10), bar[2].y);
    try std.testing.expectEqual(@as(f32, 0), bar[0].y);
    // The x does not change.
    try std.testing.expectEqual(@as(f32, 5), bar[1].x);
    // A diamond with its top at the overshoot and its bottom below the
    // baseline.
    var round = [_]ttf.Point{
        .{ .x = 2, .y = -10.6, .on_curve = true },
        .{ .x = 4, .y = -5, .on_curve = true },
        .{ .x = 2, .y = 0.2, .on_curve = true },
        .{ .x = 0, .y = -5, .on_curve = true },
    };
    try snapBlues(std.testing.allocator, &round, &.{3}, &b, 1);
    try std.testing.expectEqual(@as(f32, -10), round[0].y);
    try std.testing.expectEqual(@as(f32, 0), round[2].y);
    // An overshoot of a pixel or more keeps whole pixels.
    try std.testing.expectEqual(@as(f32, -22), zoneTarget(&b, 2, -21.2).?);
    try std.testing.expectEqual(@as(f32, -21), zoneTarget(&b, 2, -20.6).?);
    try std.testing.expectEqual(@as(?f32, null), zoneTarget(&b, 1, -5));
}

test "hint: a point between two edges moves by interpolation" {
    try std.testing.expectApproxEqAbs(@as(f32, 3), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 3), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -0.4), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 5.4), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 5), 1e-5);
}
