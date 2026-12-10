//! A small autohinter: it moves the edges of a glyph outline to whole
//! device pixels before the rasterizer fills it (ztk#2170).
//!
//! The input is an outline in device pixels. For one axis, an edge is
//! a straight segment between two on-curve points along the other axis
//! (the top of a bar or the side of a stem) or an on-curve point at an
//! extreme of its contour (the top of an "o"). The hinter sorts the edge
//! positions and joins positions closer than 0.02 pixels. Each edge goes
//! to its nearest whole pixel. An edge that rounds onto the edge before
//! it, with at least 0.3 pixels between them, goes one pixel after it,
//! so a thin stem keeps one pixel. The other points move by linear
//! interpolation between the two edges around them, or with the nearest
//! edge outside the first and the last edge. So the outline keeps its
//! order of points and its shape between the edges.
//!
//! `hintslight` hints the y axis only. `hintmedium` and `hintfull` hint
//! both axes. ztk has no interpreter of the hint programs of TrueType.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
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
    var start: usize = 0;
    for (ends) |end_u| {
        const end: usize = end_u;
        if (end < start or end >= pts.len) return error.BadOutline;
        const c = pts[start .. end + 1];
        start = end + 1;
        if (c.len < 2) continue;
        for (c, 0..) |p, i| {
            if (!p.on_curve) continue;
            const next = c[(i + 1) % c.len];
            const prev = c[(i + c.len - 1) % c.len];
            const v = at(p, axis);
            const flat = next.on_curve and @abs(at(next, axis) - v) < 1e-3 and @abs(across(next, axis) - across(p, axis)) > 0.25;
            const dp = at(prev, axis) - v;
            const dn = at(next, axis) - v;
            const extreme = (dp > 1e-3 and dn > 1e-3) or (dp < -1e-3 and dn < -1e-3);
            if (flat or extreme) try edges.append(gpa, v);
        }
    }
    if (edges.items.len == 0) return;
    std.mem.sort(f32, edges.items, {}, std.sort.asc(f32));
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

test "hint: a point between two edges moves by interpolation" {
    try std.testing.expectApproxEqAbs(@as(f32, 3), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 3), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -0.4), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 5.4), map(&.{ 1.4, 4.6 }, &.{ 1, 5 }, 5), 1e-5);
}
