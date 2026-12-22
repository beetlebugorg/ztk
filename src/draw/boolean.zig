//! The boolean operations of paths: unite, subtract, intersect, and
//! exclude (ticket C4 of docs/dev/canvas-scene.md, ztk#1251).
//!
//! `combine` works on the edges of `crossings.zig`, which meet only at
//! their ends:
//!
//! 1. Edges with the same two ends become one side. A side keeps, for
//!    each path, the sum of the directions of its edges.
//! 2. A ray from the middle of a side along +x gives the winding number
//!    of each path at the right of the side. The sum of the side itself
//!    gives the number at its left. The test is exact.
//! 3. The fill rule of each path turns the numbers into inside or
//!    outside, and the operation turns those into one answer for each
//!    side. A side with two different answers is on the outline of the
//!    result. It goes in the direction with the inside at its left, with
//!    y up, so an outer contour has a positive area and a hole a
//!    negative one, and both fill rules give the same region.
//! 4. The sides join at their ends into contours. At a vertex with more
//!    than two sides, the next side is the first one clockwise from the
//!    last one, and a vertex that comes again ends a contour. So no
//!    contour crosses itself or passes a vertex twice.
//! 5. The sides of one curve in a row become one part of that curve, with
//!    its exact ends from `crossings.meet`. Lines in one direction become
//!    one line. A contour thinner than the tolerance of the chords goes
//!    away.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const pathdata = @import("pathdata.zig");
const crossings = @import("crossings.zig");
const Allocator = std.mem.Allocator;
const Curve = crossings.Curve;
const Edge = crossings.Edge;
const P = pathdata.P;
const V = crossings.V;

pub const Op = enum { unite, subtract, intersect, exclude };

pub const Rule = enum { nonzero, evenodd };

pub const Operand = struct {
    segs: []const pathdata.Seg,
    rule: Rule = .nonzero,
    /// The map of the points of the segments, or null for none.
    matrix: ?crossings.Matrix = null,
};

pub const Error = crossings.Error;

/// A part of a curve that a side can come from.
const Source = struct { src: u32, t0: f64, t1: f64 };

/// A side of the outline of the result.
const Side = struct { from: u32, to: u32, group: u32, used: bool = false };

const none = std.math.maxInt(u32);

const Work = struct {
    a: Allocator,
    op: Op,
    operands: []const Operand,
    curves: []const Curve,
    split: crossings.Split,
    /// The points of the grid by number.
    verts: std.AutoArrayHashMapUnmanaged(V, void) = .empty,
    /// The two ends of each group of equal edges, the first one lower.
    groups: std.AutoArrayHashMapUnmanaged([2]u32, u32) = .empty,
    /// The next edge of the same group, or `none`.
    next: []u32 = &.{},

    fn at(w: *const Work, v: u32) V {
        return w.verts.keys()[v];
    }
};

/// The outline of the operation on the operands, as closed subpaths.
/// `subtract` takes each other operand from the first one, and `exclude`
/// keeps the points in an odd count of operands. `a` is an arena. Empty
/// when the result has no area.
pub fn combine(a: Allocator, op: Op, operands: []const Operand) Error![]pathdata.Seg {
    var curves: std.ArrayList(Curve) = .empty;
    var paths: std.ArrayList(u32) = .empty;
    for (operands, 0..) |o, i| {
        try crossings.curvesOf(a, &curves, o.segs, o.matrix);
        try paths.appendNTimes(a, @intCast(i), curves.items.len - paths.items.len);
    }
    if (curves.items.len == 0) return &.{};
    const s = try crossings.split(a, curves.items, paths.items) orelse return &.{};
    var w: Work = .{ .a = a, .op = op, .operands = operands, .curves = curves.items, .split = s };
    try group(&w);
    const sides = try select(&w);
    var out: std.ArrayList(pathdata.Seg) = .empty;
    try trace(&w, sides, &out);
    return out.items;
}

/// Step 1: the vertices and the groups of equal edges.
fn group(w: *Work) !void {
    const es = w.split.edges;
    w.next = try w.a.alloc(u32, es.len);
    for (es, 0..) |e, i| {
        const p: u32 = @intCast((try w.verts.getOrPut(w.a, e.a)).index);
        const q: u32 = @intCast((try w.verts.getOrPut(w.a, e.b)).index);
        const slot = try w.groups.getOrPut(w.a, if (forward(e)) .{ p, q } else .{ q, p });
        w.next[i] = if (slot.found_existing) slot.value_ptr.* else none;
        slot.value_ptr.* = @intCast(i);
    }
}

/// True for an edge that goes to a larger y, or to a larger x on a row.
fn forward(e: Edge) bool {
    return e.a[1] < e.b[1] or e.a[1] == e.b[1] and e.a[0] < e.b[0];
}

/// Adds the directions of the edges of group `g`, times `sign`, to the
/// winding number of each path.
fn addGroup(w: *const Work, g: u32, wn: []i32, sign: i32) void {
    var i = w.groups.values()[g];
    while (i != none) : (i = w.next[i]) {
        const e = w.split.edges[i];
        wn[e.path] += if (forward(e)) sign else -sign;
    }
}

fn answer(w: *const Work, wn: []const i32) bool {
    var count: usize = 0;
    for (wn, w.operands, 0..) |n, o, i| {
        const in = if (o.rule == .evenodd) @mod(n, 2) != 0 else n != 0;
        switch (w.op) {
            .unite => if (in) return true,
            .intersect => if (!in) return false,
            .subtract => if (in != (i == 0)) return false,
            .exclude => if (in) {
                count += 1;
            },
        }
    }
    return switch (w.op) {
        .unite => false,
        .intersect, .subtract => true,
        .exclude => count % 2 == 1,
    };
}

/// Steps 2 and 3: the sides of the outline of the result.
fn select(w: *Work) ![]Side {
    const ends = w.groups.keys();
    const ys = try w.a.alloc([2]i64, ends.len);
    const order = try w.a.alloc(u32, ends.len);
    for (ends, ys, order, 0..) |g, *y, *o, i| {
        y.* = .{ w.at(g[0])[1], w.at(g[1])[1] };
        o.* = @intCast(i);
    }
    const rows = try crossings.Rows.init(w.a, ys, order);
    const wn = try w.a.alloc(i32, w.operands.len);
    var out: std.ArrayList(Side) = .empty;
    for (ends, 0..) |g, i| {
        const lo = w.at(g[0]);
        const hi = w.at(g[1]);
        // The middle of the side, times 2.
        const m: V = .{ lo[0] + hi[0], lo[1] + hi[1] };
        @memset(wn, 0);
        for (rows.row(rows.of(@divFloor(m[1], 2)))) |k| {
            if (k == i) continue;
            const p = w.at(ends[k][0]);
            const q = w.at(ends[k][1]);
            // A side on a row counts for the points above it.
            if (!(2 * p[1] <= m[1] and m[1] < 2 * q[1])) continue;
            if (crossings.cross(crossings.minus(q, p), .{ m[0] - 2 * p[0], m[1] - 2 * p[1] }) > 0) addGroup(w, k, wn, 1);
        }
        const flat = lo[1] == hi[1];
        const one = answer(w, wn);
        addGroup(w, @intCast(i), wn, if (flat) -1 else 1);
        const two = answer(w, wn);
        if (one == two) continue;
        // The answer at the left of the direction from `lo` to `hi`.
        const left = if (flat) one else two;
        try out.append(w.a, .{ .from = g[@intFromBool(!left)], .to = g[@intFromBool(left)], .group = @intCast(i) });
    }
    return out.items;
}

/// Step 4: the contours of the sides, into `out`.
fn trace(w: *Work, sides: []Side, out: *std.ArrayList(pathdata.Seg)) !void {
    const a = w.a;
    // The sides that start at each vertex.
    const starts = try a.alloc(u32, w.verts.count() + 1);
    @memset(starts, 0);
    for (sides) |s| starts[s.from + 1] += 1;
    for (1..starts.len) |i| starts[i] += starts[i - 1];
    const list = try a.alloc(u32, sides.len);
    const fill = try a.dupe(u32, starts);
    for (sides, 0..) |s, i| {
        list[fill[s.from]] = @intCast(i);
        fill[s.from] += 1;
    }
    // The place in `stack` of the side that starts at a vertex.
    const place = try a.alloc(u32, w.verts.count());
    @memset(place, none);
    var stack: std.ArrayList(u32) = .empty;
    for (0..sides.len) |first| {
        if (sides[first].used) continue;
        var cur: u32 = @intCast(first);
        while (true) {
            sides[cur].used = true;
            place[sides[cur].from] = @intCast(stack.items.len);
            try stack.append(a, cur);
            const v = sides[cur].to;
            if (place[v] != none) {
                const loop = stack.items[place[v]..];
                for (loop) |i| place[sides[i].from] = none;
                try contour(w, sides, loop, out);
                stack.items.len -= loop.len;
                if (stack.items.len == 0) break;
            }
            const back = crossings.minus(w.at(sides[cur].from), w.at(v));
            var best: ?u32 = null;
            var bd: V = undefined;
            for (list[starts[v]..starts[v + 1]]) |i| {
                if (sides[i].used) continue;
                const d = crossings.minus(w.at(sides[i].to), w.at(v));
                if (best == null or clockwise(back, d, bd)) {
                    best = i;
                    bd = d;
                }
            }
            // As many sides end at a vertex as start there, so the walk
            // always has a next side.
            cur = best orelse return error.Unstable;
        }
    }
}

/// True when `d` comes before `e` on a clockwise turn from `r`.
fn clockwise(r: V, d: V, e: V) bool {
    const part = struct {
        fn f(from: V, x: V) u2 {
            const c = crossings.cross(from, x);
            if (c < 0) return 0;
            if (c > 0) return 2;
            return if (from[0] * x[0] + from[1] * x[1] < 0) 1 else 3;
        }
    }.f;
    const pd = part(r, d);
    const pe = part(r, e);
    if (pd != pe) return pd < pe;
    return crossings.cross(d, e) < 0;
}

/// The part of one curve in a contour. The vertex is its start.
const Run = struct { src: u32, t0: f64, t1: f64, v: V, p: P = undefined };

/// The curves that a side comes from, in its direction.
fn sources(w: *const Work, s: Side, out: *std.ArrayList(Source)) !void {
    out.clearRetainingCapacity();
    var i = w.groups.values()[s.group];
    while (i != none) : (i = w.next[i]) {
        const e = w.split.edges[i];
        const same = std.meta.eql(e.a, w.at(s.from));
        try out.append(w.a, .{ .src = e.src, .t0 = if (same) e.t0 else e.t1, .t1 = if (same) e.t1 else e.t0 });
    }
}

fn follows(p: Source, q: Source) bool {
    return p.src == q.src and p.t1 == q.t0 and (p.t1 > p.t0) == (q.t1 > q.t0);
}

/// Step 5: one contour as segments.
fn contour(w: *Work, sides: []const Side, loop: []const u32, out: *std.ArrayList(pathdata.Seg)) !void {
    const a = w.a;
    const g = w.split.grid;
    var live: std.ArrayList(Source) = .empty;
    var now: std.ArrayList(Source) = .empty;
    // The contour starts where one curve ends and another starts.
    var first: usize = 0;
    for (0..loop.len) |i| {
        try sources(w, sides[loop[(i + loop.len - 1) % loop.len]], &live);
        try sources(w, sides[loop[i]], &now);
        var joined = false;
        for (live.items) |p| for (now.items) |q| if (follows(p, q)) {
            joined = true;
        };
        if (!joined) {
            first = i;
            break;
        }
    }
    var runs: std.ArrayList(Run) = .empty;
    var area: i64 = 0;
    var around: f64 = 0;
    const base = w.at(sides[loop[0]].from);
    live.clearRetainingCapacity();
    for (0..loop.len) |k| {
        const s = sides[loop[(first + k) % loop.len]];
        const p = crossings.minus(w.at(s.from), base);
        const q = crossings.minus(w.at(s.to), base);
        area += crossings.cross(p, q);
        around += std.math.hypot(@as(f64, @floatFromInt(q[0] - p[0])), @as(f64, @floatFromInt(q[1] - p[1])));
        try sources(w, s, &now);
        // The curves of the run that go on, each with the start of the run.
        var kept: usize = 0;
        for (live.items) |l| for (now.items) |n| if (follows(l, n)) {
            live.items[kept] = .{ .src = l.src, .t0 = l.t0, .t1 = n.t1 };
            kept += 1;
            break;
        };
        if (kept > 0) {
            live.items.len = kept;
        } else {
            live.clearRetainingCapacity();
            try live.appendSlice(a, now.items);
            try runs.append(a, .{ .src = 0, .t0 = 0, .t1 = 0, .v = w.at(s.from) });
        }
        const r = &runs.items[runs.items.len - 1];
        const best = live.items[live.items.len - 1];
        r.src = best.src;
        r.t0 = best.t0;
        r.t1 = best.t1;
    }
    const rs = runs.items;
    var curved = false;
    for (rs) |r| if (w.curves[r.src] != .line) {
        curved = true;
    };
    // Twice the area over the length: about the width of a thin contour.
    const width = @as(f64, @floatFromInt(@abs(area))) / around;
    if (width < if (curved) w.split.tol / g.step else 2) return;

    const old = try a.dupe(Run, rs);
    for (rs, 0..) |*r, i| join(w, &rs[(i + rs.len - 1) % rs.len], r);
    // A run that the exact ends turn around keeps the ends of its chords.
    for (rs, old) |*r, o| if ((r.t1 > r.t0) != (o.t1 > o.t0) or r.t1 == r.t0) {
        r.t0 = o.t0;
        r.t1 = o.t1;
    };

    var nodes: std.ArrayList(Run) = .empty;
    for (rs) |r| {
        while (nodes.items.len > 1 and straight(w, nodes.items[nodes.items.len - 2], nodes.items[nodes.items.len - 1], r)) nodes.items.len -= 1;
        try nodes.append(a, r);
    }
    var ns = nodes.items;
    // The same test around the start.
    while (ns.len > 2 and straight(w, ns[ns.len - 2], ns[ns.len - 1], ns[0])) ns.len -= 1;
    while (ns.len > 2 and straight(w, ns[ns.len - 1], ns[0], ns[1])) ns = ns[1..];
    if (!curved and ns.len < 3) return;
    try out.append(a, .{ .move = ns[0].p });
    for (ns, 0..) |n, i| {
        const to = ns[(i + 1) % ns.len].p;
        const c = w.curves[n.src];
        // The close draws the last line.
        if (c == .line and i + 1 == ns.len) break;
        try c.part(a, out, n.t0, n.t1, n.p, to);
    }
    try out.append(a, .close);
}

/// True when the lines of `x` and `y` make one line, so that the start
/// `y.p` between them is not a corner. `z` starts at the end of `y`.
fn straight(w: *const Work, x: Run, y: Run, z: Run) bool {
    if (w.curves[x.src] != .line or w.curves[y.src] != .line) return false;
    const d: P = .{ z.p[0] - x.p[0], z.p[1] - x.p[1] };
    const e: P = .{ y.p[0] - x.p[0], y.p[1] - x.p[1] };
    const l = std.math.hypot(d[0], d[1]);
    const along = d[0] * e[0] + d[1] * e[1];
    if (along <= 0 or along >= l * l) return false;
    return @abs(d[0] * e[1] - d[1] * e[0]) <= 2 * w.split.grid.step * l;
}

/// The exact point where the run `x` ends and the run `y` starts, and
/// the parameters of both there.
fn join(w: *const Work, x: *Run, y: *Run) void {
    const g = w.split.grid;
    const c = w.curves[x.src];
    const d = w.curves[y.src];
    const x_end = x.t1 == 0 or x.t1 == 1;
    const y_end = y.t0 == 0 or y.t0 == 1;
    const near = 32 * g.step;
    if (x_end or y_end) {
        y.p = if (x_end) c.at(x.t1) else d.at(y.t0);
        if (!x_end) {
            const t = c.nearest(x.t1, y.p);
            if (crossings.dist(c.at(t), y.p) <= near) x.t1 = t;
        }
        if (!y_end) {
            const t = d.nearest(y.t0, y.p);
            if (crossings.dist(d.at(t), y.p) <= near) y.t0 = t;
        }
        return;
    }
    const v = g.point(y.v);
    const lines = c == .line and d == .line;
    if (crossings.meet(c, d, x.t1, y.t0)) |r| {
        const p = c.at(r[0]);
        if (crossings.dist(p, d.at(r[1])) <= g.step and
            crossings.dist(p, v) <= if (lines) 4 * g.step else 8 * w.split.tol)
        {
            x.t1 = r[0];
            y.t0 = r[1];
            y.p = p;
            for ([_]Curve{ c, d }) |k| if (k == .line) for (0..2) |i| {
                // A line along an axis has one exact coordinate.
                if (k.line[0][i] == k.line[1][i]) y.p[i] = k.line[0][i];
            };
            for (&y.p, g.origin) |*q, o| {
                // The rounding of a point of the grid goes away.
                const n = @round((q.* - o) / g.step) * g.step + o;
                if (@abs(q.* - n) < g.step / 4096) q.* = n;
            }
            return;
        }
    }
    y.p = v;
}

const testing = std.testing;

fn combineText(a: Allocator, op: Op, texts: []const []const u8, rule: Rule) ![]const u8 {
    const os = try a.alloc(Operand, texts.len);
    for (os, texts) |*o, t| o.* = .{ .segs = try pathdata.parse(a, t), .rule = rule };
    return pathdata.format(a, try combine(a, op, os));
}

test "boolean: two squares" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const sq = [_][]const u8{ "M 0 0 H 10 V 10 H 0 Z", "M 5 5 H 15 V 15 H 5 Z" };
    const cases = [_]struct { Op, []const u8 }{
        .{ .unite, "M 0 0 L 10 0 L 10 5 L 15 5 L 15 15 L 5 15 L 5 10 L 0 10 Z" },
        .{ .subtract, "M 0 0 L 10 0 L 10 5 L 5 5 L 5 10 L 0 10 Z" },
        .{ .intersect, "M 10 5 L 10 10 L 5 10 L 5 5 Z" },
        .{ .exclude, "M 0 0 L 10 0 L 10 5 L 5 5 L 5 10 L 0 10 Z M 10 10 L 10 5 L 15 5 L 15 15 L 5 15 L 5 10 Z" },
    };
    for (cases) |c| try testing.expectEqualStrings(c[1], try combineText(a, c[0], &sq, .nonzero));
}

test "boolean: shared sides, touching corners, and equal contours" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const unit = "M 0 0 H 10 V 10 H 0 Z";
    const cases = [_]struct { Op, []const u8, []const u8, []const u8 }{
        // A shared side goes away, with its corners.
        .{ .unite, unit, "M 10 0 H 20 V 10 H 10 Z", "M 0 0 L 20 0 L 20 10 L 0 10 Z" },
        .{ .intersect, unit, "M 10 0 H 20 V 10 H 10 Z", "" },
        .{ .subtract, unit, "M 10 0 H 20 V 10 H 10 Z", "M 0 0 L 10 0 L 10 10 L 0 10 Z" },
        // One corner in common gives two contours.
        .{ .unite, unit, "M 10 10 H 20 V 20 H 10 Z", "M 0 0 L 10 0 L 10 10 L 0 10 Z M 10 10 L 20 10 L 20 20 L 10 20 Z" },
        // The same contour, in the other direction.
        .{ .unite, unit, "M 0 0 V 10 H 10 V 0 Z", "M 0 0 L 10 0 L 10 10 L 0 10 Z" },
        .{ .intersect, unit, "M 0 0 V 10 H 10 V 0 Z", "M 0 0 L 10 0 L 10 10 L 0 10 Z" },
        .{ .subtract, unit, "M 0 0 V 10 H 10 V 0 Z", "" },
        .{ .exclude, unit, unit, "" },
        // A hole goes the other way.
        .{ .subtract, unit, "M 2 2 H 8 V 8 H 2 Z", "M 0 0 L 10 0 L 10 10 L 0 10 Z M 8 2 L 2 2 L 2 8 L 8 8 Z" },
    };
    for (cases) |c| try testing.expectEqualStrings(c[3], try combineText(a, c[0], &.{ c[1], c[2] }, .nonzero));
}

test "boolean: the fill rules of a path that covers itself" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const two = "M 0 0 H 10 V 10 H 0 Z M 2 2 H 8 V 8 H 2 Z";
    try testing.expectEqualStrings("M 0 0 L 10 0 L 10 10 L 0 10 Z", try combineText(a, .unite, &.{two}, .nonzero));
    try testing.expectEqualStrings("M 0 0 L 10 0 L 10 10 L 0 10 Z M 8 2 L 2 2 L 2 8 L 8 8 Z", try combineText(a, .unite, &.{two}, .evenodd));
    // A bow tie is two triangles.
    try testing.expectEqualStrings("M 0 0 L 5 5 L 0 10 Z M 10 10 L 5 5 L 10 0 Z", try combineText(a, .unite, &.{"M 0 0 L 10 10 V 0 L 0 10 Z"}, .nonzero));
}

test "boolean: the curves stay curves" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const oval = "M 20 10 A 10 10 0 0 1 0 10 A 10 10 0 0 1 20 10 Z";
    try testing.expectEqualStrings(oval, try combineText(a, .unite, &.{ oval, oval }, .nonzero));
    // The lower half of a circle, cut at its start and end.
    try testing.expectEqualStrings("M 20 10 A 10 10 0 0 1 0 10 Z", try combineText(a, .intersect, &.{ oval, "M 0 10 H 20 V 20 H 0 Z" }, .nonzero));
    // An inscribed circle touches the square at four points.
    try testing.expectEqualStrings("M 0 0 L 20 0 L 20 20 L 0 20 Z", try combineText(a, .unite, &.{ "M 0 0 H 20 V 20 H 0 Z", oval }, .nonzero));
    // The crossing of the curve is exact: t = 1/2 of Q at y = 5.
    const half = try combineText(a, .intersect, &.{ "M 0 0 Q 10 20 20 0 Z", "M 10 -5 H 30 V 30 H 10 Z" }, .nonzero);
    try testing.expectEqualStrings("M 10 10 L 10 0 L 20 0 Q 15 10 10 10 Z", half);
    // The union of the parts of a circle is the circle again.
    const parts = try combineText(a, .unite, &.{ "M 10 10 L 20 10 A 10 10 0 0 1 4 18 Z", "M 10 10 L 4 18 A 10 10 0 1 1 20 10 Z" }, .nonzero);
    try testing.expect(std.mem.indexOfScalar(u8, parts, 'L') == null);
}

/// The winding number of a point for subpaths of points, each closed.
fn windingAt(f: pathdata.Flat, x: f64, y: f64) i32 {
    var wn: i32 = 0;
    for (f.subs) |s| for (s.pts, 0..) |p, i| {
        const q = s.pts[(i + 1) % s.pts.len];
        if ((p[1] <= y) == (q[1] <= y)) continue;
        if (p[0] + (y - p[1]) / (q[1] - p[1]) * (q[0] - p[0]) > x) wn += if (q[1] > p[1]) 1 else -1;
    };
    return wn;
}

/// The distance from a point to the sides of subpaths.
fn sideDist(f: pathdata.Flat, x: f64, y: f64) f64 {
    var best = std.math.inf(f64);
    for (f.subs) |s| for (s.pts, 0..) |p, i| {
        const q = s.pts[(i + 1) % s.pts.len];
        const d: P = .{ q[0] - p[0], q[1] - p[1] };
        const l = d[0] * d[0] + d[1] * d[1];
        const t = if (l > 0) std.math.clamp(((x - p[0]) * d[0] + (y - p[1]) * d[1]) / l, 0, 1) else 0;
        best = @min(best, std.math.hypot(p[0] + t * d[0] - x, p[1] + t * d[1] - y));
    };
    return best;
}

/// How `randomPath` picks its points.
const Kind = enum { small, tenths, curves, small_curves };

fn randomPath(a: Allocator, r: std.Random, kind: Kind) ![]pathdata.Seg {
    var out: std.ArrayList(pathdata.Seg) = .empty;
    const span: f64 = switch (kind) {
        .small => 6,
        .small_curves => 8,
        else => 100,
    };
    const pick = struct {
        fn f(rr: std.Random, k: Kind, s: f64) P {
            var p: P = .{ rr.float(f64) * s, rr.float(f64) * s };
            if (k != .curves) for (&p) |*x| {
                x.* = if (k == .tenths) @round(x.* * 10) / 10 else @round(x.*);
            };
            return p;
        }
    }.f;
    for (0..r.intRangeAtMost(usize, 1, 3)) |_| {
        try out.append(a, .{ .move = pick(r, kind, span) });
        for (0..r.intRangeAtMost(usize, 2, 7)) |_| {
            const what = if (kind == .small or kind == .tenths) 0 else r.uintLessThan(u8, 5);
            const to = pick(r, kind, span);
            try out.append(a, switch (what) {
                2 => .{ .quad = .{ pick(r, kind, span), to } },
                3 => .{ .cubic = .{ pick(r, kind, span), pick(r, kind, span), to } },
                4 => .{ .arc = .{
                    .rx = @round(r.float(f64) * span / 2) + 1,
                    .ry = @round(r.float(f64) * span / 2) + 1,
                    .rot = @floatFromInt(r.uintLessThan(u32, 8) * 15),
                    .large = r.boolean(),
                    .sweep = r.boolean(),
                    .to = to,
                } },
                else => .{ .line = to },
            });
        }
        if (r.boolean()) try out.append(a, .close);
    }
    return out.items;
}

test "boolean: random shapes have the region of their operands" {
    var prng = std.Random.DefaultPrng.init(1251);
    const r = prng.random();
    const per_kind: usize = if (std.debug.runtime_safety) 25 else 200;
    var tested: usize = 0;
    for (std.enums.values(Kind)) |kind| for (0..per_kind) |round| {
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const n = r.intRangeAtMost(usize, 1, 4);
        const os = try a.alloc(Operand, n);
        const fs = try a.alloc(pathdata.Flat, n);
        for (os, fs, 0..) |*o, *f, i| {
            o.* = .{ .segs = try randomPath(a, r, kind), .rule = if (r.boolean()) .evenodd else .nonzero };
            // A copy of an operand has each of its sides in common.
            if (i > 0 and r.uintLessThan(u8, 5) == 0) o.segs = try pathdata.reverse(a, os[i - 1].segs);
            if (i > 0 and r.uintLessThan(u8, 5) == 0) o.segs = os[i - 1].segs;
            f.* = try pathdata.flatten(a, o.segs, 1e-3);
        }
        const span: f64 = switch (kind) {
            .small => 6,
            .small_curves => 8,
            else => 100,
        };
        // The points next to a side depend on the chords of the test.
        const margin: f64 = if (kind == .small) 1e-6 else 0.01;
        for (std.enums.values(Op)) |op| {
            const res = try combine(a, op, os);
            const f = try pathdata.flatten(a, res, 1e-3);
            for (0..19) |ix| for (0..19) |iy| {
                // No point is on a line through two small whole points.
                const x = (@as(f64, @floatFromInt(ix)) + 0.4713) * span / 18 - span * 0.02;
                const y = (@as(f64, @floatFromInt(iy)) + 0.3391) * span / 18 - span * 0.02;
                var in: [4]bool = undefined;
                var close = false;
                var count: usize = 0;
                for (os, fs, 0..) |o, g, i| {
                    const wn = windingAt(g, x, y);
                    in[i] = if (o.rule == .evenodd) @mod(wn, 2) != 0 else wn != 0;
                    count += @intFromBool(in[i]);
                    if (sideDist(g, x, y) < margin) close = true;
                }
                if (close) continue;
                const want = switch (op) {
                    .unite => count > 0,
                    .intersect => count == n,
                    .subtract => in[0] and count == 1,
                    .exclude => count % 2 == 1,
                };
                // Both fill rules give the region, so the number is 0 or 1.
                const got = windingAt(f, x, y);
                tested += 1;
                if (got != @intFromBool(want)) {
                    std.debug.print("{t} round {d} {t} at {d} {d}: winding {d}, want {}\n", .{ kind, round, op, x, y, got, want });
                    for (os) |o| std.debug.print("  {t} {s}\n", .{ o.rule, try pathdata.format(a, o.segs) });
                    std.debug.print("  = {s}\n", .{try pathdata.format(a, res)});
                    return error.WrongRegion;
                }
            };
        }
    };
    try testing.expect(tested > 50_000);
}
