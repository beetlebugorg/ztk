//! The geometry of a snap: the candidate points of shapes near a point.
//!
//! A shape is its outline as polylines (`pathdata.flatten` after the
//! transform), its segments for the points of its commands, and its box.
//! For a query point q and a radius r, the candidates are:
//!
//! - `point`: the end point of each segment of the path.
//! - `midpoint`: the middle of each line, and of each curve at t = 1/2.
//! - `corner`, `edgecenter`, `center`: the corners of the box, the middles
//!   of its edges, and its center.
//! - `crossing`: each point where two edges of two outlines cross.
//! - `nearest`: the nearest point of each outline to q.
//! - `baseline`: the nearest point of a base line of a text.
//!
//! Each candidate within r of q counts. The best one is the nearest of
//! the kinds other than `nearest`, and only with none of them the nearest
//! point of an outline, so a corner or a point wins over an edge near it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const pathdata = @import("pathdata.zig");

const P = pathdata.P;

/// `grid` is the nearest point of the grid of the canvas (`-grid`): the
/// caller adds it, as no shape has it. The caller also adds `guide`, a
/// guide of the canvas, and `artboard`, a point or an edge of an artboard.
pub const Kind = enum { point, midpoint, nearest, crossing, center, corner, edgecenter, baseline, grid, guide, artboard };

pub const Targets = std.EnumSet(Kind);

pub const Cand = struct {
    p: P,
    kind: Kind,
    /// The index of the shape of the caller.
    shape: u32,
    dist: f64,
};

/// One polyline of an outline, in the space of the query.
pub const Line = struct { pts: []const P, closed: bool };

pub const Shape = struct {
    lines: []const Line,
    /// The points of the commands and the middles, in the space of the query.
    points: []const P = &.{},
    mids: []const P = &.{},
    box: ?[4]f64 = null,
    /// The base lines of a text, each from its start to its end.
    baselines: []const [2]P = &.{},
};

fn dist(a: P, b: P) f64 {
    return std.math.hypot(a[0] - b[0], a[1] - b[1]);
}

/// The nearest point of the segment from a to b to q.
pub fn nearestOnSeg(a: P, b: P, q: P) P {
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const l2 = dx * dx + dy * dy;
    if (l2 == 0) return a;
    const t = std.math.clamp(((q[0] - a[0]) * dx + (q[1] - a[1]) * dy) / l2, 0, 1);
    return .{ a[0] + t * dx, a[1] + t * dy };
}

/// The crossing of the segments a-b and c-d, or null.
pub fn crossSegs(a: P, b: P, c: P, d: P) ?P {
    const r = P{ b[0] - a[0], b[1] - a[1] };
    const s = P{ d[0] - c[0], d[1] - c[1] };
    const den = r[0] * s[1] - r[1] * s[0];
    if (@abs(den) < 1e-12) return null;
    const t = ((c[0] - a[0]) * s[1] - (c[1] - a[1]) * s[0]) / den;
    const u = ((c[0] - a[0]) * r[1] - (c[1] - a[1]) * r[0]) / den;
    if (t < 0 or t > 1 or u < 0 or u > 1) return null;
    return .{ a[0] + t * r[0], a[1] + t * r[1] };
}

const Seg2 = struct { a: P, b: P };

fn edgesNear(gpa: std.mem.Allocator, s: Shape, q: P, r: f64, out: *std.ArrayListUnmanaged(Seg2)) !void {
    for (s.lines) |l| {
        const n = l.pts.len;
        if (n < 2) continue;
        const count = if (l.closed) n else n - 1;
        for (0..count) |i| {
            const a = l.pts[i];
            const b = l.pts[(i + 1) % n];
            if (@max(a[0], b[0]) < q[0] - r or @min(a[0], b[0]) > q[0] + r or @max(a[1], b[1]) < q[1] - r or @min(a[1], b[1]) > q[1] + r) continue;
            try out.append(gpa, .{ .a = a, .b = b });
        }
    }
}

fn add(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Cand), t: Targets, k: Kind, p: P, shape: u32, q: P, r: f64) !void {
    if (!t.contains(k)) return;
    const d = dist(p, q);
    if (d <= r) try out.append(gpa, .{ .p = p, .kind = k, .shape = shape, .dist = d });
}

/// Appends each candidate of `shapes` within `r` of `q` to `out`.
pub fn candidates(gpa: std.mem.Allocator, shapes: []const Shape, q: P, r: f64, t: Targets, out: *std.ArrayListUnmanaged(Cand)) !void {
    var edges: std.ArrayListUnmanaged(std.ArrayListUnmanaged(Seg2)) = .empty;
    defer {
        for (edges.items) |*e| e.deinit(gpa);
        edges.deinit(gpa);
    }
    for (shapes, 0..) |s, i| {
        const si: u32 = @intCast(i);
        for (s.points) |p| try add(gpa, out, t, .point, p, si, q, r);
        for (s.mids) |p| try add(gpa, out, t, .midpoint, p, si, q, r);
        if (s.box) |b| {
            const mx = (b[0] + b[2]) / 2;
            const my = (b[1] + b[3]) / 2;
            try add(gpa, out, t, .center, .{ mx, my }, si, q, r);
            for ([_]P{ .{ b[0], b[1] }, .{ b[2], b[1] }, .{ b[2], b[3] }, .{ b[0], b[3] } }) |p| try add(gpa, out, t, .corner, p, si, q, r);
            for ([_]P{ .{ mx, b[1] }, .{ b[2], my }, .{ mx, b[3] }, .{ b[0], my } }) |p| try add(gpa, out, t, .edgecenter, p, si, q, r);
        }
        for (s.baselines) |bl| try add(gpa, out, t, .baseline, nearestOnSeg(bl[0], bl[1], q), si, q, r);
        var es: std.ArrayListUnmanaged(Seg2) = .empty;
        try edgesNear(gpa, s, q, r, &es);
        try edges.append(gpa, es);
        if (t.contains(.nearest) and es.items.len > 0) {
            var best: ?P = null;
            var bd = std.math.inf(f64);
            for (es.items) |e| {
                const p = nearestOnSeg(e.a, e.b, q);
                const d = dist(p, q);
                if (d < bd) {
                    bd = d;
                    best = p;
                }
            }
            if (best) |p| try add(gpa, out, t, .nearest, p, si, q, r);
        }
    }
    if (!t.contains(.crossing)) return;
    for (edges.items, 0..) |ea, i| for (edges.items[i + 1 ..], i + 1..) |eb, j| {
        for (ea.items) |x| for (eb.items) |y| if (crossSegs(x.a, x.b, y.a, y.b)) |p| try add(gpa, out, t, .crossing, p, @intCast(i), q, r) else {};
        _ = j;
    };
}

/// True when a is a better snap than b: a kind other than `nearest` wins,
/// then the smaller distance.
pub fn better(_: void, a: Cand, b: Cand) bool {
    const an = a.kind == .nearest;
    const bn = b.kind == .nearest;
    if (an != bn) return bn;
    return a.dist < b.dist;
}

test "snap: a corner wins over the nearest point of an edge, and lines cross" {
    const gpa = std.testing.allocator;
    const sq = [_]P{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 0, 10 } };
    const cross = [_]P{ .{ 5, -5 }, .{ 5, 5 } };
    const shapes = [_]Shape{
        .{ .lines = &.{.{ .pts = &sq, .closed = true }}, .points = &sq, .box = .{ 0, 0, 10, 10 } },
        .{ .lines = &.{.{ .pts = &cross, .closed = false }} },
    };
    var out: std.ArrayListUnmanaged(Cand) = .empty;
    defer out.deinit(gpa);
    try candidates(gpa, &shapes, .{ 9, 1 }, 3, Targets.full, &out);
    sort.stable(Cand, out.items, {}, better);
    try std.testing.expectEqual(Kind.point, out.items[0].kind);
    try std.testing.expectEqual(P{ 10, 0 }, out.items[0].p);
    out.clearRetainingCapacity();
    try candidates(gpa, &shapes, .{ 5.5, 0.5 }, 2, Targets.initOne(.crossing), &out);
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expectEqual(P{ 5, 0 }, out.items[0].p);
    out.clearRetainingCapacity();
    try candidates(gpa, &shapes, .{ 3, 6 }, 4, Targets.initMany(&.{ .nearest, .center }), &out);
    sort.stable(Cand, out.items, {}, better);
    try std.testing.expectEqual(Kind.center, out.items[0].kind);
}
