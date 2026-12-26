//! The snap of points to lines (ztk#1274, ticket F4 of
//! docs/dev/canvas-scene.md): the guides of a canvas and the edges of its
//! artboards.
//!
//! A line has a point and a direction of length 1. A vertical or a
//! horizontal line keeps its coordinate as given and leaves the other
//! axis free (`free`), so a snap to it moves one axis only. An edge of a
//! box has the range `seg` on its free axis; a guide has no end.
//!
//! `solve` tries each source point: the point of the query, or the nine
//! points of a moving box. The nearest line within the radius counts
//! first. The source goes to the nearest crossing of that line with
//! another line when the crossing is within the radius too, and else to
//! the nearest point of the line. Of the sources, the one with the nearest
//! line wins, then a crossing, then the smaller move. The nine points of a
//! box have each pair of its x and y coordinates, so a box that is near a
//! vertical and a horizontal line meets both.
//!
//! `second` takes a snap to a vertical or a horizontal line further, along
//! its free axis: to the nearest other line within the radius on that
//! axis. So two lines that are each within the radius both count, also
//! when their crossing is outside it. A move that leaves the range of an
//! edge does not count. The time grows with the count of the lines: each
//! source tests each line at most three times.
//!
//! `clip` gives the part of a line in a box, to draw it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const P = @import("pathdata.zig").P;

pub const Line = struct {
    p: P,
    dir: P,
    /// The axis that the line leaves free: 1 for a vertical line, 0 for a
    /// horizontal one, null for a line at another angle.
    free: ?u1,
    /// The range of an edge on its free axis.
    seg: ?[2]f64 = null,
    /// The index of the guide or of the artboard of the caller.
    owner: u32 = 0,
    /// True for an edge of an artboard.
    board: bool = false,

    /// The nearest point of the line to q, with no regard to `seg`.
    pub fn foot(l: Line, q: P) P {
        if (l.free) |f| return if (f == 1) .{ l.p[0], q[1] } else .{ q[0], l.p[1] };
        const k = (q[0] - l.p[0]) * l.dir[0] + (q[1] - l.p[1]) * l.dir[1];
        return .{ l.p[0] + k * l.dir[0], l.p[1] + k * l.dir[1] };
    }

    /// True when the point q of the line is in the range of the edge.
    pub fn holds(l: Line, q: P) bool {
        const s = l.seg orelse return true;
        const f = l.free orelse return true;
        return q[f] >= s[0] and q[f] <= s[1];
    }
};

pub fn vertical(x: f64) Line {
    return .{ .p = .{ x, 0 }, .dir = .{ 0, 1 }, .free = 1 };
}

pub fn horizontal(y: f64) Line {
    return .{ .p = .{ 0, y }, .dir = .{ 1, 0 }, .free = 0 };
}

/// The line through a point at an angle in degrees counterclockwise from
/// the x axis, with y down as on the screen. An angle along an axis gives
/// the exact vertical or horizontal line.
pub fn angled(deg: f64, through: P) Line {
    const turn = @mod(deg, 180);
    if (turn == 0) return horizontal(through[1]);
    if (turn == 90) return vertical(through[0]);
    const rad = std.math.degreesToRadians(turn);
    return .{ .p = through, .dir = .{ @cos(rad), -@sin(rad) }, .free = null };
}

/// The four edges of a box.
pub fn edges(b: [4]f64, owner: u32) [4]Line {
    var out = [4]Line{ vertical(b[0]), vertical(b[2]), horizontal(b[1]), horizontal(b[3]) };
    for (&out, 0..) |*l, i| {
        l.seg = if (i < 2) .{ b[1], b[3] } else .{ b[0], b[2] };
        l.owner = owner;
        l.board = true;
    }
    return out;
}

/// The crossing of two lines, or null for two parallel lines. A vertical
/// or a horizontal line gives its own coordinate with no rounding.
pub fn crossing(a: Line, b: Line) ?P {
    const den = a.dir[0] * b.dir[1] - a.dir[1] * b.dir[0];
    if (!(@abs(den) > 1e-9)) return null;
    const v: P = .{ b.p[0] - a.p[0], b.p[1] - a.p[1] };
    const k = (v[0] * b.dir[1] - v[1] * b.dir[0]) / den;
    var out: P = .{ a.p[0] + k * a.dir[0], a.p[1] + k * a.dir[1] };
    for ([_]Line{ a, b }) |l| if (l.free) |f| {
        const fixed = 1 - f;
        out[fixed] = l.p[fixed];
    };
    return out;
}

pub const Hit = struct {
    /// The snapped source point, and its move.
    p: P,
    d: P,
    /// The index of the nearest line.
    line: usize,
    /// The distance to that line.
    off: f64,
    /// The index of the other line of a crossing: no axis is free.
    other: ?usize = null,
    dist: f64,
};

fn length(d: P) f64 {
    return std.math.hypot(d[0], d[1]);
}

fn better(a: Hit, b: Hit) bool {
    if (a.off != b.off) return a.off < b.off;
    if ((a.other != null) != (b.other != null)) return a.other != null;
    return a.dist < b.dist;
}

/// The best snap of the source points to the lines within `r`, or null. Of
/// two lines at the same distance the first one counts.
pub fn solve(lines: []const Line, sources: []const P, r: f64) ?Hit {
    var best: ?Hit = null;
    for (sources) |src| {
        var near: ?Hit = null;
        for (lines, 0..) |l, i| {
            const p = l.foot(src);
            const d: P = .{ p[0] - src[0], p[1] - src[1] };
            const off = length(d);
            if (!(off <= r) or !l.holds(p)) continue;
            if (near) |n| if (off >= n.off) continue;
            near = .{ .p = p, .d = d, .line = i, .off = off, .dist = off };
        }
        var hit = near orelse continue;
        for (lines, 0..) |l, i| {
            if (i == hit.line) continue;
            const p = crossing(lines[hit.line], l) orelse continue;
            const d: P = .{ p[0] - src[0], p[1] - src[1] };
            const dist = length(d);
            if (!(dist <= r) or (hit.other != null and dist >= hit.dist)) continue;
            if (!l.holds(p) or !lines[hit.line].holds(p)) continue;
            hit.p = p;
            hit.d = d;
            hit.other = i;
            hit.dist = dist;
        }
        if (best == null or better(hit, best.?)) best = hit;
    }
    return best;
}

/// A further move along the free axis of the line of a hit.
pub const Second = struct {
    line: usize,
    /// The move, and the place of the hit after it, on the free axis.
    move: f64,
    to: f64,
};

/// The nearest line within `r` of a source point along the free axis of the
/// line of `h`, after the move of `h`. Null when that line has no free axis.
pub fn second(lines: []const Line, sources: []const P, h: Hit, r: f64) ?Second {
    const first = lines[h.line];
    const ax: usize = first.free orelse return null;
    var best: ?Second = null;
    for (sources) |src| {
        const s: P = .{ src[0] + h.d[0], src[1] + h.d[1] };
        const way = if (ax == 1) vertical(s[0]) else horizontal(s[1]);
        for (lines, 0..) |l, i| {
            if (i == h.line) continue;
            const q = crossing(way, l) orelse continue;
            const move = q[ax] - s[ax];
            if (!(@abs(move) <= r) or !l.holds(q)) continue;
            if (best) |b| if (@abs(move) >= @abs(b.move)) continue;
            var p = h.p;
            // The source of the hit gets the coordinate of the line itself.
            p[ax] = if (s[ax] == h.p[ax]) q[ax] else h.p[ax] + move;
            if (!first.holds(p)) continue;
            best = .{ .line = i, .move = move, .to = p[ax] };
        }
    }
    return best;
}

/// The part of the line in the box x0 y0 x1 y1 as two points, or null.
pub fn clip(l: Line, b: [4]f64) ?[2]P {
    var lo = -std.math.inf(f64);
    var hi = std.math.inf(f64);
    for (0..2) |ax| {
        if (l.dir[ax] == 0) {
            if (!(l.p[ax] >= b[ax] and l.p[ax] <= b[ax + 2])) return null;
            continue;
        }
        const t0 = (b[ax] - l.p[ax]) / l.dir[ax];
        const t1 = (b[ax + 2] - l.p[ax]) / l.dir[ax];
        lo = @max(lo, @min(t0, t1));
        hi = @min(hi, @max(t0, t1));
    }
    if (!(std.math.isFinite(lo) and std.math.isFinite(hi) and lo <= hi)) return null;
    var out: [2]P = undefined;
    for ([_]f64{ lo, hi }, &out) |t, *q| for (0..2) |ax| {
        const v = l.p[ax] + t * l.dir[ax];
        if (!std.math.isFinite(v)) return null;
        // A point far away has no digits left for the place in the box.
        q[ax] = std.math.clamp(v, b[ax], b[ax + 2]);
    };
    return out;
}

const tt = std.testing;

test "lineguide: a point goes to a line, and to the crossing of two" {
    const lines = [_]Line{ vertical(100), horizontal(50) };
    const one = solve(&lines, &.{.{ 103, 80 }}, 5).?;
    try tt.expectEqual(P{ 100, 80 }, one.p);
    try tt.expect(one.other == null);
    const two = solve(&lines, &.{.{ 103, 49 }}, 5).?;
    try tt.expectEqual(P{ 100, 50 }, two.p);
    try tt.expectEqual(@as(?usize, 0), two.other);
    // The nearest line is the horizontal one.
    try tt.expectEqual(@as(usize, 1), two.line);
    try tt.expect(solve(&lines, &.{.{ 106, 56 }}, 5) == null);
    // No number of a script gives a snap out of the radius.
    try tt.expect(solve(&lines, &.{.{ std.math.nan(f64), 80 }}, 5) == null);
    try tt.expect(solve(&.{vertical(1e308)}, &.{.{ -1e308, 80 }}, 5) == null);
}

test "lineguide: an angled line, its crossing, and its part in a box" {
    const l = angled(45, .{ 0, 100 });
    const h = solve(&.{l}, &.{.{ 52, 50 }}, 5).?;
    try tt.expectApproxEqAbs(@as(f64, 51), h.p[0], 1e-9);
    try tt.expectApproxEqAbs(@as(f64, 49), h.p[1], 1e-9);
    const x = solve(&.{ l, vertical(50) }, &.{.{ 52, 50 }}, 5).?;
    try tt.expectEqual(@as(f64, 50), x.p[0]);
    try tt.expectApproxEqAbs(@as(f64, 50), x.p[1], 1e-9);
    try tt.expect(x.other != null);
    const part = clip(l, .{ 0, 0, 60, 200 }).?;
    for ([_]f64{ 0, 100, 60, 40 }, [_]f64{ part[0][0], part[0][1], part[1][0], part[1][1] }) |want, got| try tt.expectApproxEqAbs(want, got, 1e-9);
    try tt.expect(clip(l, .{ 200, 200, 300, 300 }) == null);
    // A whole quarter turn is the exact axis.
    try tt.expectEqual(@as(?u1, 1), angled(-270, .{ 3, 4 }).free);
    try tt.expectEqual(@as(?u1, 0), angled(540, .{ 3, 4 }).free);
}

test "lineguide: an edge ends at its corners, and a box meets two lines" {
    const e = edges(.{ 0, 0, 100, 60 }, 7);
    try tt.expect(solve(&e, &.{.{ 102, 70 }}, 5) == null);
    const on = solve(&e, &.{.{ 102, 30 }}, 5).?;
    try tt.expectEqual(P{ 100, 30 }, on.p);
    try tt.expectEqual(@as(u32, 7), e[on.line].owner);
    // The left edge of the box is near x 100, its low edge near y 50.
    const nine = [_]P{ .{ 101, 20 }, .{ 111, 20 }, .{ 121, 20 }, .{ 101, 34 }, .{ 111, 34 }, .{ 121, 34 }, .{ 101, 48 }, .{ 111, 48 }, .{ 121, 48 } };
    const h = solve(&.{ vertical(100), horizontal(50) }, &nine, 5).?;
    try tt.expectEqual(P{ -1, 2 }, h.d);
}

test "lineguide: two lines each within the radius, with the crossing outside it" {
    const lines = [_]Line{ vertical(100), horizontal(50) };
    const src = [_]P{.{ 93, 43 }};
    const h = solve(&lines, &src, 8).?;
    try tt.expect(h.other == null);
    const s = second(&lines, &src, h, 8).?;
    try tt.expectEqual(@as(usize, 1), s.line);
    try tt.expectEqual([2]f64{ 7, 50 }, [2]f64{ s.move, s.to });
    try tt.expect(second(&lines, &.{.{ 93, 41 }}, solve(&lines, &.{.{ 93, 41 }}, 8).?, 8) == null);
    // An angled line crosses the free axis too, and it has none itself.
    const slant = [_]Line{ vertical(100), angled(45, .{ 0, 100 }) };
    const near = [_]P{.{ 99, 7 }};
    const on = solve(slant[0..1], &near, 8).?;
    try tt.expectApproxEqAbs(@as(f64, 0), second(&slant, &near, on, 8).?.to, 1e-9);
    try tt.expect(second(slant[1..], &near, solve(slant[1..], &near, 8).?, 8) == null);
    // The end of an edge: the move to y 202 would leave the edge at x 100.
    var page = edges(.{ 0, 0, 100, 200 }, 0);
    page[2] = horizontal(202);
    const low = [_]P{.{ 99, 193.5 }};
    try tt.expectEqual(@as(f64, 200), second(&page, &low, solve(&page, &low, 3).?, 8.6).?.to);
    page[3] = horizontal(202);
    try tt.expect(second(&page, &low, solve(&page, &low, 3).?, 8.6) == null);
}
