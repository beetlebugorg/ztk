//! The shape of a canvas item for its hit test (`search.zig`): the
//! distance of a point to the shape, and the test of an area against it.
//!
//! The shape is the paint of the item. A stroke is a set of convex pieces:
//! a rectangle for each segment, a piece for each joint (a disc, a bevel,
//! or a miter), and the caps. An arrowhead and the inside of a polygon are
//! one polygon each. The flattened curve of `-smooth` is that of the
//! painter (`items.smoothPoints`). A `Probe` walks the pieces with no list
//! of them, and stops when the answer is known: the least distance over the
//! pieces, or whether a piece touches the area and whether each one is in
//! it. A line with no arrowhead and no curve needs no allocation.
//!
//! The distance to an oval or to the curve of an arc is that of wish: it
//! is measured on the ray from the center.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const items = @import("items.zig");
const xform = @import("xform.zig");
const path = @import("../path.zig");
const ItemT = @import("canvas.zig").ItemT;

const P = [2]f64;
const inf = std.math.inf(f64);

const Probe = struct {
    goal: Goal,
    /// The transform of the item, for an area.
    m: ?xform.Mat = null,
    /// A corner of the area in item space.
    corner: P = .{ 0, 0 },
    /// The least distance so far.
    best: f64 = inf,
    /// A piece touches the area.
    hit: bool = false,
    /// Each piece is in the area.
    all: bool = true,

    const Goal = union(enum) { dist: P, overlap: [4]f64, enclose: [4]f64 };

    /// True when no other piece can change the answer.
    fn done(pr: *const Probe) bool {
        return switch (pr.goal) {
            .dist => pr.best <= 0,
            .overlap => pr.hit,
            .enclose => !pr.all,
        };
    }

    fn near(pr: *Probe, d: f64) void {
        pr.best = @min(pr.best, @max(d, 0));
    }

    /// The segment from `a` along the unit vector `u`, `len` long, with
    /// `h` on each side.
    fn segment(pr: *Probe, a: P, u: P, len: f64, h: f64) void {
        if (pr.goal == .dist) {
            const dx = pr.goal.dist[0] - a[0];
            const dy = pr.goal.dist[1] - a[1];
            const along = dx * u[0] + dy * u[1];
            const across = @abs(dy * u[0] - dx * u[1]);
            return pr.near(std.math.hypot(@max(-along, along - len, 0), @max(across - h, 0)));
        }
        const s: P = .{ -u[1] * h, u[0] * h };
        const b: P = .{ a[0] + u[0] * len, a[1] + u[1] * len };
        pr.polygon(&.{ .{ a[0] + s[0], a[1] + s[1] }, .{ b[0] + s[0], b[1] + s[1] }, .{ b[0] - s[0], b[1] - s[1] }, .{ a[0] - s[0], a[1] - s[1] } });
    }

    fn disc(pr: *Probe, c: P, h: f64) void {
        const r = switch (pr.goal) {
            .dist => |q| return pr.near(std.math.hypot(q[0] - c[0], q[1] - c[1]) - h),
            .overlap, .enclose => |r| r,
        };
        if (pr.m != null) {
            // A transform makes an ellipse of the disc.
            var ring: [24]P = undefined;
            for (&ring, 0..) |*p, i| {
                const t = @as(f64, @floatFromInt(i)) * std.math.tau / ring.len;
                p.* = .{ c[0] + h * @cos(t), c[1] + h * @sin(t) };
            }
            return pr.polygon(&ring);
        }
        if (c[0] - h < r[0] or c[1] - h < r[1] or c[0] + h > r[2] or c[1] + h > r[3]) pr.all = false;
        if (items.boxDist(r, c[0], c[1]) <= h) pr.hit = true;
    }

    /// The inside and the edge of a closed polygon.
    fn polygon(pr: *Probe, pts: []const P) void {
        if (pts.len == 0) return;
        switch (pr.goal) {
            .dist => |q| {
                if (items.inPolygon(pts, q[0], q[1])) {
                    pr.best = 0;
                    return;
                }
                var a = pts[pts.len - 1];
                for (pts) |b| {
                    pr.near(items.segDist(q[0], q[1], a[0], a[1], b[0], b[1]));
                    a = b;
                }
            },
            .overlap, .enclose => |r| {
                var a = pr.map(pts[pts.len - 1]);
                for (pts) |p| {
                    const b = pr.map(p);
                    if (!inArea(r, b)) pr.all = false;
                    if (crosses(r, a, b)) pr.hit = true;
                    if (pr.done()) return;
                    a = b;
                }
                // No edge meets the area: all of it is inside, or none.
                if (!pr.hit and items.inPolygon(pts, pr.corner[0], pr.corner[1])) pr.hit = true;
            },
        }
    }

    fn map(pr: *const Probe, p: P) P {
        return if (pr.m) |m| xform.apply(m, p[0], p[1]) else p;
    }

    /// The stroke of a polyline, `w` wide.
    fn stroke(pr: *Probe, pts: []const P, w: f64, cap: items.Cap, join: items.Join, closed: bool, limit: f64) void {
        if (pts.len == 0) return;
        const h = w / 2;
        const start = pts[0];
        var prev = start;
        var first: ?P = null;
        var dir: P = undefined;
        const n = if (closed) pts.len + 1 else pts.len;
        for (1..n) |i| {
            const q = pts[i % pts.len];
            const len = std.math.hypot(q[0] - prev[0], q[1] - prev[1]);
            if (len == 0) continue;
            const u: P = .{ (q[0] - prev[0]) / len, (q[1] - prev[1]) / len };
            if (first == null) first = u else pr.joint(prev, dir, u, h, join, limit);
            pr.segment(prev, u, len, h);
            if (pr.done()) return;
            prev = q;
            dir = u;
        }
        const begin = first orelse {
            // A line of one point.
            if (cap == .round or join == .round) return pr.disc(start, h);
            return pr.segment(.{ start[0] - h, start[1] }, .{ 1, 0 }, w, h);
        };
        if (closed) return pr.joint(start, dir, begin, h, join, limit);
        switch (cap) {
            .butt => {},
            .round => {
                pr.disc(start, h);
                pr.disc(prev, h);
            },
            .projecting => {
                pr.segment(start, .{ -begin[0], -begin[1] }, h, h);
                pr.segment(prev, dir, h, h);
            },
        }
    }

    /// The joint at `p` of a segment along `u` and the next one along `v`.
    fn joint(pr: *Probe, p: P, u: P, v: P, h: f64, join: items.Join, limit: f64) void {
        if (join == .round) return pr.disc(p, h);
        const cross = u[0] * v[1] - u[1] * v[0];
        if (@abs(cross) < 1e-12) return;
        // The outer side of the turn.
        const s: f64 = if (cross > 0) -h else h;
        const a: P = .{ p[0] - u[1] * s, p[1] + u[0] * s };
        const b: P = .{ p[0] - v[1] * s, p[1] + v[0] * s };
        if (join == .miter) if (items.miterTip(p, .{ -u[0], -u[1] }, v, h, limit)) |tip| return pr.polygon(&.{ p, a, tip, b });
        pr.polygon(&.{ p, a, b });
    }
};

fn inArea(r: [4]f64, p: P) bool {
    return p[0] >= r[0] and p[0] <= r[2] and p[1] >= r[1] and p[1] <= r[3];
}

/// True when the segment from `a` to `b` meets the area.
fn crosses(r: [4]f64, a: P, b: P) bool {
    var from: f64 = 0;
    var to: f64 = 1;
    for (0..2) |k| {
        const d = b[k] - a[k];
        if (d == 0) {
            if (a[k] < r[k] or a[k] > r[k + 2]) return false;
            continue;
        }
        const t0 = (r[k] - a[k]) / d;
        const t1 = (r[k + 2] - a[k]) / d;
        from = @max(from, @min(t0, t1));
        to = @min(to, @max(t0, t1));
    }
    return from <= to;
}

/// The coordinates as points.
fn pairs(c: []const f64) []const P {
    return @as([*]const P, @ptrCast(c.ptr))[0 .. c.len / 2];
}

/// The distance from a point in item space to a line, a polygon, an oval,
/// or an arc whose outline is `width` wide, 0 inside.
pub fn dist(gpa: std.mem.Allocator, item: *const ItemT, width: f64, x: f64, y: f64) f64 {
    const c = item.coords();
    switch (item.type) {
        .oval => return if (c.len < 4) inf else ovalDist(items.corners(c), outlineOf(item, width), hollow(item, width), x, y),
        .arc => return if (c.len < 4) inf else arcDist(item, outlineOf(item, width), x, y),
        else => {},
    }
    var pr: Probe = .{ .goal = .{ .dist = .{ x, y } } };
    walk(gpa, &pr, item, width);
    return pr.best;
}

/// The distance from a point in item space to the stroke of a path item
/// with the subpaths of `f`.
pub fn pathDist(item: *const ItemT, f: @import("../draw/pathdata.zig").Flat, width: f64, x: f64, y: f64) f64 {
    const a = &item.style.attr;
    var pr: Probe = .{ .goal = .{ .dist = .{ x, y } } };
    for (f.subs) |s| {
        pr.stroke(s.pts, outlineOf(item, width), a.cap, a.join, s.closed, a.miter_limit);
        if (pr.done()) break;
    }
    return pr.best;
}

/// True when the shape of an item, with its transform, touches the area.
pub fn overlaps(gpa: std.mem.Allocator, item: *const ItemT, width: f64, r: [4]f64) bool {
    var pr: Probe = .{ .goal = .{ .overlap = r }, .m = item.style.attr.transform, .corner = .{ r[0], r[1] } };
    if (pr.m) |m| pr.corner = xform.apply(xform.invert(m) orelse return false, r[0], r[1]);
    walk(gpa, &pr, item, width);
    return pr.hit;
}

/// True when the area holds the whole shape of an item.
pub fn enclosed(gpa: std.mem.Allocator, item: *const ItemT, width: f64, r: [4]f64) bool {
    var pr: Probe = .{ .goal = .{ .enclose = r }, .m = item.style.attr.transform };
    walk(gpa, &pr, item, width);
    return pr.all;
}

/// The width of the outline, 0 for none.
fn outlineOf(item: *const ItemT, width: f64) f64 {
    return if (item.style.attr.stroked()) width else 0;
}

/// True when the inside of a rectangle, an oval, or an arc is not a part
/// of it: it has an outline and no fill. An outline of the width 0 is no
/// outline, as in wish.
pub fn hollow(item: *const ItemT, width: f64) bool {
    return item.style.attr.fill == null and outlineOf(item, width) > 0;
}

/// Gives each piece of the shape of an item to the probe.
fn walk(gpa: std.mem.Allocator, pr: *Probe, item: *const ItemT, width: f64) void {
    const c = item.coords();
    const a = &item.style.attr;
    var buf: [8192]u8 = undefined;
    var first: std.heap.BufferFirstAllocator = .init(&buf, gpa);
    const al = first.allocator();
    var curve: std.ArrayListUnmanaged(P) = .empty;
    defer curve.deinit(al);
    var pts = pairs(c);
    switch (item.type) {
        .line => {
            if (pts.len == 0) return;
            var ends: std.ArrayListUnmanaged(f64) = .empty;
            defer ends.deinit(al);
            var cs: []const f64 = c;
            // The line ends in the neck of an arrowhead.
            if (a.arrow != .none and pts.len >= 2) {
                const n = pts.len;
                ends.appendSlice(al, c) catch return;
                if (a.arrow != .last) head(pr, pts[0], pts[1], a.arrow_shape, width, ends.items[0..2]);
                if (a.arrow != .first) head(pr, pts[n - 1], pts[n - 2], a.arrow_shape, width, ends.items[c.len - 2 ..][0..2]);
                if (pr.done()) return;
                cs = ends.items;
                pts = pairs(cs);
            }
            if (a.smooth != .none and pts.len >= 3) {
                items.smoothPoints(al, &curve, cs, a.spline_steps, a.smooth == .raw, false) catch return;
                pts = curve.items;
            }
            pr.stroke(pts, @max(width, 1), a.cap, a.join, false, a.miter_limit);
        },
        .polygon => {
            if (a.smooth != .none and pts.len >= 3) {
                items.smoothPoints(al, &curve, c, a.spline_steps, a.smooth == .raw, true) catch return;
                pts = curve.items;
            }
            // The inside is a part of a polygon with no fill too.
            pr.polygon(pts);
            if (outlineOf(item, width) > 0 and !pr.done()) pr.stroke(pts, width, .butt, a.join, true, a.miter_limit);
        },
        .rectangle => {
            if (c.len < 4) return;
            const k = items.corners(c);
            const box = [4]P{ .{ k[0], k[1] }, .{ k[2], k[1] }, .{ k[2], k[3] }, .{ k[0], k[3] } };
            if (!hollow(item, width)) pr.polygon(&box);
            if (outlineOf(item, width) > 0) pr.stroke(&box, width, .butt, .miter, true, a.miter_limit);
        },
        .oval, .arc => {
            if (c.len < 4) return;
            const k = items.corners(c);
            const oval = item.type == .oval;
            var arc: std.ArrayListUnmanaged(path.Pt) = .empty;
            defer arc.deinit(al);
            items.arcPoints(al, &arc, k, if (oval) 0 else a.start, if (oval) 360 else a.extent, 1, 1, 0, 0) catch return;
            curve.ensureTotalCapacity(al, arc.items.len + 1) catch return;
            for (arc.items) |p| curve.appendAssumeCapacity(.{ p.x, p.y });
            const n = curve.items.len;
            const w = outlineOf(item, width);
            // The outline of the curve, then the chord or the two radii.
            pr.stroke(curve.items, w, .butt, .miter, oval, a.miter_limit);
            if (!oval and a.arc_style == .arc) return;
            if (!oval) {
                const from = curve.items[0];
                const to = curve.items[n - 1];
                if (a.arc_style == .pieslice) {
                    const center: P = .{ (k[0] + k[2]) / 2, (k[1] + k[3]) / 2 };
                    pr.stroke(&.{ from, center, to }, w, .butt, .bevel, false, a.miter_limit);
                    curve.appendAssumeCapacity(center);
                } else pr.stroke(&.{ from, to }, w, .butt, .bevel, false, a.miter_limit);
            }
            if (!hollow(item, width)) pr.polygon(curve.items);
        },
        else => {},
    }
}

/// The arrowhead at `tip` of a line that comes from `from`. `end` gets the
/// new end of the line.
fn head(pr: *Probe, tip: P, from: P, shape: [3]f64, width: f64, end: *[2]f64) void {
    const h = items.arrowPoly64(tip[0], tip[1], from[0], from[1], shape, width);
    pr.polygon(h.poly[0..5]);
    end.* = h.neck;
}

/// The distance to an oval in the box `k` with an outline `w` wide, on the
/// ray from its center. In a hollow oval it is the distance to the inner
/// edge of the outline.
fn ovalDist(k: [4]f64, w: f64, empty: bool, x: f64, y: f64) f64 {
    const rx = (k[2] - k[0] + w) / 2;
    const ry = (k[3] - k[1] + w) / 2;
    if (rx == 0 or ry == 0) return items.boxDist(k, x, y);
    const dx = x - (k[0] + k[2]) / 2;
    const dy = y - (k[1] + k[3]) / 2;
    // The part of the ray to the point that is in the oval is 1 / r.
    const r = std.math.hypot(dx / rx, dy / ry);
    const d = std.math.hypot(dx, dy);
    if (r > 1) return d * (1 - 1 / r);
    if (!empty) return 0;
    const in = if (r > 1e-10) d * (1 / r - 1) else @min(rx, ry);
    return @max(in - w, 0);
}

/// The distance to an arc: to its curve when the ray from the center to
/// the point meets it, else to its ends, and to its chord or its radii.
fn arcDist(item: *const ItemT, w: f64, x: f64, y: f64) f64 {
    const a = &item.style.attr;
    const k = items.corners(item.coords());
    const cx = (k[0] + k[2]) / 2;
    const cy = (k[1] + k[3]) / 2;
    const rx = (k[2] - k[0]) / 2;
    const ry = (k[3] - k[1]) / 2;
    const deg = if (rx == 0 or ry == 0) 0 else std.math.radiansToDegrees(std.math.atan2((cy - y) / ry, (x - cx) / rx));
    const from = if (a.extent < 0) a.start + a.extent else a.start;
    const in_range = @abs(a.extent) >= 360 or @mod(deg - from, 360) <= @abs(a.extent);
    var ends: [2]P = undefined;
    for (&ends, [_]f64{ a.start, a.start + a.extent }) |*e, t| {
        const rad = std.math.degreesToRadians(t);
        e.* = .{ cx + rx * @cos(rad), cy - ry * @sin(rad) };
    }
    if (a.arc_style == .arc) {
        if (in_range) return ovalDist(k, w, true, x, y);
        return @min(std.math.hypot(x - ends[0][0], y - ends[0][1]), std.math.hypot(x - ends[1][0], y - ends[1][1]));
    }
    const empty = hollow(item, w);
    var pr: Probe = .{ .goal = .{ .dist = .{ x, y } } };
    // A straight side of one pixel has no thickness, as in wish.
    const side = if (w <= 1) 0 else w;
    if (a.arc_style == .pieslice) {
        pr.stroke(&.{ ends[0], .{ cx, cy }, ends[1] }, side, .butt, .bevel, false, a.miter_limit);
    } else {
        pr.stroke(&ends, side, .butt, .bevel, false, a.miter_limit);
        // The triangle of the center and the chord is on the other side of
        // the chord for less than a half turn, and in the shape for more.
        const in_tri = items.inPolygon(&.{ .{ cx, cy }, ends[0], ends[1] }, x, y);
        if (in_tri and @abs(a.extent) < 180) return pr.best;
        if (in_tri and !in_range and !empty) return 0;
    }
    return if (in_range) @min(pr.best, ovalDist(k, w, empty, x, y)) else pr.best;
}
