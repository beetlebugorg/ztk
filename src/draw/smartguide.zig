//! The smart guides of a snap (ztk#1273, ticket F3 of
//! docs/dev/canvas-scene.md): a point or a moving box lines up with the
//! boxes of other shapes, on each axis apart.
//!
//! For a query point q, or a moving box, and a radius r, each axis takes
//! the smallest move of at most r of these kinds:
//!
//! - `edge`: q, or the low or the high edge of the box, on the low or the
//!   high edge of a target box.
//! - `center`: q, or the center of the box, on the center of a target.
//! - `gap` (a box only): the space between the box and its neighbor in
//!   its row equals a space between two targets next to each other in the
//!   row, or the box sits in the middle between its two neighbors. The
//!   row is the targets that overlap the box on the other axis.
//! - `size` (a point with a start point only): the distance from the
//!   start to q equals the width or the height of a target, as for the
//!   corner of a new rectangle.
//!
//! `angle` (a point with a start point only) puts q on a line through the
//! start at one of the angles, in degrees counterclockwise from the x
//! axis, with y down as on the screen. An angle wins over the axes when
//! its distance is no larger than the smaller move of an axis.
//!
//! The result has the move, the kind and the target of the smaller move,
//! and the guides: the lines to draw for the feedback, each as x0 y0 x1
//! y1. An edge or a center gives the line through the target and the
//! moved point or box; a gap gives the two equal spaces; a size gives the
//! size of the target and the new size; an angle gives the line from the
//! start to the point.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const P = @import("pathdata.zig").P;

pub const Kind = enum { edge, center, gap, size, angle };
pub const Kinds = std.EnumSet(Kind);

/// A line of the feedback: x0 y0 x1 y1.
pub const Guide = [4]f64;

pub const Query = struct {
    q: P,
    /// A moving box, x0 y0 x1 y1, in place of the point.
    box: ?[4]f64 = null,
    /// The start point of a drag or a segment, for `size` and `angle`.
    from: ?P = null,
    r: f64,
    kinds: Kinds,
    /// The angles of `angle`, in degrees.
    angles: []const f64 = &.{ 0, 45, 90 },
    /// The axes to look at. With one axis, no angle counts.
    axes: [2]bool = .{ true, true },
    /// The count of boxes at the end of the list that only `edge` and
    /// `center` use: a page of a drawing is no shape of a row.
    pages: usize = 0,
};

pub const Result = struct {
    /// The move of q or of the box.
    d: P,
    kind: Kind,
    /// The index of the target box, or null for an angle.
    target: ?u32,
    dist: f64,
    guides: []Guide,
    /// The axes that the guide moves: an edge or a center moves one or
    /// both, an angle both.
    axes: [2]bool = .{ true, true },
};

const AxisHit = struct {
    delta: f64,
    kind: Kind,
    target: u32,
    /// The line of an edge or a center, on its axis.
    value: f64 = 0,
    /// The lines of a gap or a size.
    lines: [2]?Guide = .{ null, null },
};

fn consider(best: *?AxisHit, h: AxisHit, r: f64) void {
    if (!(@abs(h.delta) <= r)) return;
    if (best.*) |b| if (@abs(b.delta) <= @abs(h.delta)) return;
    best.* = h;
}

/// A line across axis `ax` at the coordinate `at` of that axis, from lo
/// to hi on the other axis.
pub fn across(ax: usize, at: f64, lo: f64, hi: f64) Guide {
    return if (ax == 0) .{ at, lo, at, hi } else .{ lo, at, hi, at };
}

/// A line along axis `ax` from lo to hi, at the coordinate `at` of the
/// other axis.
fn along(ax: usize, lo: f64, hi: f64, at: f64) Guide {
    return if (ax == 0) .{ lo, at, hi, at } else .{ at, lo, at, hi };
}

/// The middle of the overlap of two ranges.
fn midOverlap(a0: f64, a1: f64, b0: f64, b1: f64) f64 {
    return (@max(a0, b0) + @min(a1, b1)) / 2;
}

fn axis(gpa: std.mem.Allocator, ax: usize, boxes: []const [4]f64, qr: Query) !?AxisHit {
    const o = 1 - ax;
    var best: ?AxisHit = null;
    const lo, const hi = if (qr.box) |b| .{ b[ax], b[ax + 2] } else .{ qr.q[ax], qr.q[ax] };
    const mid = (lo + hi) / 2;
    const shapes = boxes[0 .. boxes.len - @min(qr.pages, boxes.len)];
    for (boxes, 0..) |tb, i| {
        const ti: u32 = @intCast(i);
        if (qr.kinds.contains(.edge)) for ([_]f64{ tb[ax], tb[ax + 2] }) |v| {
            consider(&best, .{ .delta = v - lo, .kind = .edge, .target = ti, .value = v }, qr.r);
            if (hi != lo) consider(&best, .{ .delta = v - hi, .kind = .edge, .target = ti, .value = v }, qr.r);
        };
        if (qr.kinds.contains(.center)) {
            const v = (tb[ax] + tb[ax + 2]) / 2;
            consider(&best, .{ .delta = v - mid, .kind = .center, .target = ti, .value = v }, qr.r);
        }
        if (qr.kinds.contains(.size) and qr.box == null and i < shapes.len) if (qr.from) |f| {
            const tw = tb[ax + 2] - tb[ax];
            if (tw > 0) {
                const sign: f64 = if (qr.q[ax] >= f[ax]) 1 else -1;
                const nv = f[ax] + sign * tw;
                consider(&best, .{ .delta = nv - qr.q[ax], .kind = .size, .target = ti, .lines = .{
                    along(ax, tb[ax], tb[ax + 2], (tb[o] + tb[o + 2]) / 2),
                    along(ax, @min(f[ax], nv), @max(f[ax], nv), qr.q[o]),
                } }, qr.r);
            }
        };
    }
    if (qr.kinds.contains(.gap)) if (qr.box) |b| {
        // The row: the targets that overlap the box on the other axis.
        var row: std.ArrayListUnmanaged(u32) = .empty;
        defer row.deinit(gpa);
        for (shapes, 0..) |tb, i| if (tb[o] < b[o + 2] and tb[o + 2] > b[o]) try row.append(gpa, @intCast(i));
        const S = struct {
            bs: []const [4]f64,
            ax: usize,
            fn less(s: @This(), x: u32, y: u32) bool {
                return s.bs[x][s.ax] < s.bs[y][s.ax];
            }
        };
        sort.stable(u32, row.items, S{ .bs = boxes, .ax = ax }, S.less);
        // The neighbors of the box in the row.
        var left: ?u32 = null;
        var right: ?u32 = null;
        for (row.items) |i| {
            const tb = boxes[i];
            if (tb[ax] < lo and tb[ax + 2] <= lo + qr.r and (left == null or tb[ax + 2] > boxes[left.?][ax + 2])) left = i;
            if (tb[ax + 2] > hi and tb[ax] >= hi - qr.r and (right == null or tb[ax] < boxes[right.?][ax])) right = i;
        }
        // The spaces between targets next to each other in the row.
        for (row.items[0..row.items.len -| 1], row.items[@min(1, row.items.len)..]) |ia, ib| {
            const a = boxes[ia];
            const c = boxes[ib];
            const g = c[ax] - a[ax + 2];
            // A space with the box in it is no reference.
            if (g <= 0 or (a[ax + 2] < hi and c[ax] > lo)) continue;
            const ref = along(ax, a[ax + 2], c[ax], midOverlap(a[o], a[o + 2], c[o], c[o + 2]));
            if (left) |l| {
                const lb = boxes[l];
                const nlo = lb[ax + 2] + g;
                consider(&best, .{ .delta = nlo - lo, .kind = .gap, .target = l, .lines = .{ ref, along(ax, lb[ax + 2], nlo, midOverlap(lb[o], lb[o + 2], b[o], b[o + 2])) } }, qr.r);
            }
            if (right) |rr| {
                const rb = boxes[rr];
                const nhi = rb[ax] - g;
                consider(&best, .{ .delta = nhi - hi, .kind = .gap, .target = rr, .lines = .{ ref, along(ax, nhi, rb[ax], midOverlap(rb[o], rb[o + 2], b[o], b[o + 2])) } }, qr.r);
            }
        }
        // The middle between the two neighbors.
        if (left != null and right != null) {
            const lb = boxes[left.?];
            const rb = boxes[right.?];
            const space = rb[ax] - lb[ax + 2] - (hi - lo);
            if (space >= 0) {
                const nlo = lb[ax + 2] + space / 2;
                consider(&best, .{ .delta = nlo - lo, .kind = .gap, .target = left.?, .lines = .{
                    along(ax, lb[ax + 2], nlo, midOverlap(lb[o], lb[o + 2], b[o], b[o + 2])),
                    along(ax, nlo + (hi - lo), rb[ax], midOverlap(rb[o], rb[o + 2], b[o], b[o + 2])),
                } }, qr.r);
            }
        }
    };
    return best;
}

/// The best smart snap of the query to the target boxes, or null. The
/// guides are in `gpa`; the caller frees them.
pub fn solve(gpa: std.mem.Allocator, boxes: []const [4]f64, qr: Query) !?Result {
    const hx = if (qr.axes[0]) try axis(gpa, 0, boxes, qr) else null;
    const hy = if (qr.axes[1]) try axis(gpa, 1, boxes, qr) else null;
    // The best angle.
    var ang: ?struct { p: P, dist: f64 } = null;
    if (qr.kinds.contains(.angle) and qr.box == null and qr.axes[0] and qr.axes[1]) if (qr.from) |f| for (qr.angles) |deg| {
        const rad = std.math.degreesToRadians(deg);
        const dir: P = .{ @cos(rad), -@sin(rad) };
        const v: P = .{ qr.q[0] - f[0], qr.q[1] - f[1] };
        const k = v[0] * dir[0] + v[1] * dir[1];
        const p: P = .{ f[0] + k * dir[0], f[1] + k * dir[1] };
        const dist = std.math.hypot(qr.q[0] - p[0], qr.q[1] - p[1]);
        if (dist <= qr.r and (ang == null or dist < ang.?.dist)) ang = .{ .p = p, .dist = dist };
    };
    const ax_min = @min(if (hx) |h| @abs(h.delta) else std.math.inf(f64), if (hy) |h| @abs(h.delta) else std.math.inf(f64));
    if (ang) |an| if (an.dist <= ax_min) {
        const g = try gpa.alloc(Guide, 1);
        g[0] = .{ qr.from.?[0], qr.from.?[1], an.p[0], an.p[1] };
        return .{ .d = .{ an.p[0] - qr.q[0], an.p[1] - qr.q[1] }, .kind = .angle, .target = null, .dist = an.dist, .guides = g };
    };
    if (hx == null and hy == null) return null;
    const d: P = .{ if (hx) |h| h.delta else 0, if (hy) |h| h.delta else 0 };
    var guides: std.ArrayListUnmanaged(Guide) = .empty;
    errdefer guides.deinit(gpa);
    for ([_]?AxisHit{ hx, hy }, 0..) |hit, ax| {
        const h = hit orelse continue;
        const o = 1 - ax;
        switch (h.kind) {
            .edge, .center => {
                const tb = boxes[h.target];
                const s0, const s1 = if (qr.box) |b| .{ b[o] + d[o], b[o + 2] + d[o] } else .{ qr.q[o] + d[o], qr.q[o] + d[o] };
                try guides.append(gpa, across(ax, h.value, @min(tb[o], s0), @max(tb[o + 2], s1)));
            },
            else => for (h.lines) |l| if (l) |g| try guides.append(gpa, g),
        }
    }
    const main = if (hx != null and (hy == null or @abs(hx.?.delta) <= @abs(hy.?.delta))) hx.? else hy.?;
    return .{ .d = d, .kind = main.kind, .target = main.target, .dist = std.math.hypot(d[0], d[1]), .guides = try guides.toOwnedSlice(gpa), .axes = .{ hx != null, hy != null } };
}

const t = std.testing;

test "smartguide: a point lines up with an edge and a center" {
    const boxes = [_][4]f64{ .{ 0, 0, 100, 50 }, .{ 200, 200, 260, 240 } };
    const r = (try solve(t.allocator, &boxes, .{ .q = .{ 103, 300 }, .r = 5, .kinds = Kinds.initMany(&.{ .edge, .center }) })).?;
    defer t.allocator.free(r.guides);
    try t.expectEqual(Kind.edge, r.kind);
    try t.expectEqual(P{ -3, 0 }, r.d);
    try t.expectEqual(@as(?u32, 0), r.target);
    // The line through x 100 from the top of the target to the point.
    try t.expectEqual(Guide{ 100, 0, 100, 300 }, r.guides[0]);

    const c = (try solve(t.allocator, &boxes, .{ .q = .{ 232, 300 }, .r = 5, .kinds = Kinds.initOne(.center) })).?;
    defer t.allocator.free(c.guides);
    try t.expectEqual(Kind.center, c.kind);
    try t.expectEqual(P{ -2, 0 }, c.d);
}

test "smartguide: a box takes the gap of its row, or the middle" {
    // Two boxes 20 apart in a row, and a box to the right of the second.
    const boxes = [_][4]f64{ .{ 0, 0, 40, 40 }, .{ 60, 0, 100, 40 } };
    const r = (try solve(t.allocator, &boxes, .{ .q = .{ 0, 0 }, .box = .{ 123, 10, 153, 30 }, .r = 5, .kinds = Kinds.initOne(.gap) })).?;
    defer t.allocator.free(r.guides);
    try t.expectEqual(Kind.gap, r.kind);
    try t.expectEqual(P{ -3, 0 }, r.d);
    try t.expectEqual(@as(usize, 2), r.guides.len);
    try t.expectEqual(Guide{ 40, 20, 60, 20 }, r.guides[0]);
    try t.expectEqual(Guide{ 100, 20, 120, 20 }, r.guides[1]);

    // Between the two: the middle.
    const m = (try solve(t.allocator, &boxes, .{ .q = .{ 0, 0 }, .box = .{ 44, 10, 54, 30 }, .r = 5, .kinds = Kinds.initOne(.gap) })).?;
    defer t.allocator.free(m.guides);
    try t.expectEqual(P{ 1, 0 }, m.d);
}

test "smartguide: a size from the start point, and an angle" {
    const boxes = [_][4]f64{.{ 0, 0, 80, 30 }};
    const s = (try solve(t.allocator, &boxes, .{ .q = .{ 278, 500 }, .from = .{ 200, 400 }, .r = 4, .kinds = Kinds.initOne(.size) })).?;
    defer t.allocator.free(s.guides);
    try t.expectEqual(Kind.size, s.kind);
    try t.expectEqual(P{ 2, 0 }, s.d);

    const a = (try solve(t.allocator, &boxes, .{ .q = .{ 302, 299 }, .from = .{ 200, 400 }, .r = 4, .kinds = Kinds.initOne(.angle) })).?;
    defer t.allocator.free(a.guides);
    try t.expectEqual(Kind.angle, a.kind);
    try t.expect(@abs(a.d[0] + 0.5) < 1e-9 and @abs(a.d[1] + 0.5) < 1e-9);
    try t.expect(a.target == null);
    try t.expect((try solve(t.allocator, &boxes, .{ .q = .{ 330, 300 }, .from = .{ 200, 400 }, .r = 4, .kinds = Kinds.initOne(.angle) })) == null);
}
