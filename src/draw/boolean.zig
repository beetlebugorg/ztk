//! The boolean operations of paths: unite, subtract, intersect, and
//! exclude (ticket C4 of docs/dev/canvas-scene.md, ztk#1251).
//!
//! `combine` works on the sides of `crossings.zig`, which meet only at
//! their ends:
//!
//! 1. The winding number of each path at the left of a side is the one at
//!    its right plus the sum of the directions of the uses of the side.
//! 2. A ray along +x from the middle of one side of each connected part
//!    gives its first numbers. A walk from vertex to vertex then turns
//!    around each vertex once and adds the sum of each side that it
//!    passes, so it has the numbers of each side. The test is exact.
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
//!    one line. A long contour thinner than the tolerance of its chords
//!    goes away: it is between two curves with nearly the same course. A
//!    whole subpath of an operand stays.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const pathdata = @import("pathdata.zig");
const crossings = @import("crossings.zig");
const Allocator = std.mem.Allocator;
const Curve = crossings.Curve;
const none = crossings.none;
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

/// A side of the outline of the result, with the inside at its left.
const Outline = struct { from: u32, to: u32, side: u32, used: bool = false };

const Work = struct {
    a: Allocator,
    meter: *crossings.Meter,
    op: Op,
    operands: []const Operand,
    curves: []const Curve,
    split: crossings.Split,
    /// The points of the grid by number, and the numbers of the ends of
    /// each side.
    verts: std.AutoArrayHashMapUnmanaged(V, void) = .empty,
    ends: [][2]u32 = &.{},

    fn at(w: *const Work, v: u32) V {
        return w.verts.keys()[v];
    }
};

/// The outline of the operation on the operands, as closed subpaths.
/// `subtract` takes each other operand from the first one, and `exclude`
/// keeps the points in an odd count of operands. `a` is an arena. Empty
/// when the result has no area.
pub fn combine(a: Allocator, meter: *crossings.Meter, op: Op, operands: []const Operand) Error![]pathdata.Seg {
    var curves: std.ArrayList(Curve) = .empty;
    var paths: std.ArrayList(u32) = .empty;
    for (operands, 0..) |o, i| {
        try crossings.curvesOf(a, &curves, o.segs, o.matrix);
        try paths.appendNTimes(a, @intCast(i), curves.items.len - paths.items.len);
    }
    if (curves.items.len == 0) return &.{};
    const s = try crossings.split(a, meter, curves.items, paths.items) orelse return &.{};
    try visible(curves.items, paths.items, s.grid.step);
    var w: Work = .{ .a = a, .meter = meter, .op = op, .operands = operands, .curves = curves.items, .split = s };
    w.ends = try a.alloc([2]u32, s.sides.len);
    for (s.sides, w.ends) |e, *n| {
        n[0] = @intCast((try w.verts.getOrPut(a, e.a)).index);
        n[1] = @intCast((try w.verts.getOrPut(a, e.b)).index);
    }
    const sides = try select(&w);
    var out: std.ArrayList(pathdata.Seg) = .empty;
    try trace(&w, sides, &out);
    try meter.flush();
    return out.items;
}

/// Gives `Small` for an operand with an area whose points are in one
/// place on the grid: the result has no trace of it.
fn visible(curves: []const Curve, paths: []const u32, step: f64) !void {
    var i: usize = 0;
    while (i < curves.len) {
        const path = paths[i];
        var b = curves[i].box();
        while (i < curves.len and paths[i] == path) : (i += 1) {
            const k = curves[i].box();
            b = .{ @min(b[0], k[0]), @min(b[1], k[1]), @max(b[2], k[2]), @max(b[3], k[3]) };
        }
        const x = b[2] - b[0];
        const y = b[3] - b[1];
        if (x > 0 and y > 0 and @max(x, y) < 64 * step) return error.Small;
    }
}

/// The winding number of each path at one place, and the count of the
/// paths that have the place inside.
const Winding = struct {
    wn: []i32,
    count: usize = 0,

    fn inside(w: *const Work, n: i32, path: u32) bool {
        return if (w.operands[path].rule == .evenodd) @mod(n, 2) != 0 else n != 0;
    }

    /// Adds the directions of the uses of a side, from its `a` to its
    /// `b`, times `sign`.
    fn pass(s: *Winding, w: *const Work, side: u32, sign: i32) !void {
        var i = w.split.sides[side].head;
        while (i != none) {
            const u = w.split.uses[i];
            const n = &s.wn[u.path];
            const was = inside(w, n.*, u.path);
            n.* += if (u.along) sign else -sign;
            const is = inside(w, n.*, u.path);
            if (is and !was) s.count += 1;
            if (was and !is) s.count -= 1;
            i = u.next;
            try w.meter.add(1);
        }
    }

    fn answer(s: *const Winding, w: *const Work) bool {
        return switch (w.op) {
            .unite => s.count > 0,
            .intersect => s.count == s.wn.len,
            .subtract => s.count == 1 and inside(w, s.wn[0], 0),
            .exclude => s.count % 2 == 1,
        };
    }
};

/// A side that leaves a vertex: `back` is false for the vertex `a`.
const Spoke = struct { side: u32, back: bool };

/// The turn around one vertex: `k` of its spokes from `first` are done.
const Turn = struct { v: u32, first: u32, k: u32 = 0 };

/// Steps 1 to 3: the sides of the outline of the result.
fn select(w: *Work) ![]Outline {
    const a = w.a;
    const n = w.ends.len;
    // The spokes of each vertex, anticlockwise.
    const starts = try a.alloc(u32, w.verts.count() + 1);
    @memset(starts, 0);
    for (w.ends) |e| for (e) |v| {
        starts[v + 1] += 1;
    };
    for (1..starts.len) |i| starts[i] += starts[i - 1];
    const spokes = try a.alloc(Spoke, 2 * n);
    const fill = try a.dupe(u32, starts);
    for (w.ends, 0..) |e, i| for (e, 0..) |v, k| {
        spokes[fill[v]] = .{ .side = @intCast(i), .back = k == 1 };
        fill[v] += 1;
    };
    for (0..w.verts.count()) |v| sort.stable(Spoke, spokes[starts[v]..starts[v + 1]], @as(*const Work, w), struct {
        fn less(ww: *const Work, x: Spoke, y: Spoke) bool {
            const d = direction(ww, x);
            const e = direction(ww, y);
            const zero: V = .{ 0, 0 };
            const up = crossings.before(zero, d);
            if (up != crossings.before(zero, e)) return up;
            return crossings.cross(d, e) > 0;
        }
    }.less);
    // The place of the spoke of each side at its two ends.
    const where = try a.alloc([2]u32, n);
    for (spokes, 0..) |s, i| where[s.side][@intFromBool(s.back)] = @intCast(i);

    // The answers at the left and at the right of each side.
    const answers = try a.alloc([2]bool, n);
    const seen = try a.alloc(bool, w.verts.count());
    @memset(seen, false);
    var here: Winding = .{ .wn = try a.alloc(i32, w.operands.len) };
    @memset(here.wn, 0);
    const rays = try Rays.init(w);
    var stack: std.ArrayList(Turn) = .empty;
    for (0..n) |root| {
        if (seen[w.ends[root][0]]) continue;
        const r: u32 = @intCast(root);
        try rays.pass(w, r, &here, 1);
        const v = w.ends[root][0];
        seen[v] = true;
        try stack.append(a, .{ .v = v, .first = where[root][0] });
        while (stack.items.len > 0) {
            const t = &stack.items[stack.items.len - 1];
            const lo = starts[t.v];
            const count = starts[t.v + 1] - lo;
            if (t.k == count) {
                stack.items.len -= 1;
                continue;
            }
            const s = spokes[lo + (t.first - lo + t.k) % count];
            t.k += 1;
            // From the right of the spoke to its left.
            const right = here.answer(w);
            try here.pass(w, s.side, if (s.back) -1 else 1);
            const left = here.answer(w);
            answers[s.side] = if (s.back) .{ right, left } else .{ left, right };
            const far = w.ends[s.side][@intFromBool(!s.back)];
            if (seen[far]) continue;
            seen[far] = true;
            // The left of the spoke is the right of it from the far end.
            try stack.append(a, .{ .v = far, .first = where[s.side][@intFromBool(!s.back)] });
        }
        // The walk ends where it started, so the ray gives zeros again.
        try rays.pass(w, r, &here, -1);
    }
    var out: std.ArrayList(Outline) = .empty;
    for (answers, w.ends, 0..) |x, e, i| if (x[0] != x[1]) {
        try out.append(a, .{ .from = e[@intFromBool(x[1])], .to = e[@intFromBool(x[0])], .side = @intCast(i) });
    };
    return out.items;
}

fn direction(w: *const Work, s: Spoke) V {
    const e = w.split.sides[s.side];
    return if (s.back) crossings.minus(e.a, e.b) else crossings.minus(e.b, e.a);
}

/// The sides by rows, for the ray of the first side of a part.
const Rays = struct {
    rows: crossings.Rows,

    fn init(w: *const Work) !Rays {
        const ys = try w.a.alloc([2]i64, w.split.sides.len);
        const order = try w.a.alloc(u32, ys.len);
        for (w.split.sides, ys, order, 0..) |e, *y, *o, i| {
            y.* = .{ @min(e.a[1], e.b[1]), @max(e.a[1], e.b[1]) };
            o.* = @intCast(i);
        }
        return .{ .rows = try crossings.Rows.init(w.a, ys, order) };
    }

    /// Adds the winding numbers at the right of the side `r`, times `sign`.
    fn pass(rays: Rays, w: *const Work, r: u32, out: *Winding, sign: i32) !void {
        const e = w.split.sides[r];
        // The middle of the side, times 2.
        const m: V = .{ e.a[0] + e.b[0], e.a[1] + e.b[1] };
        const row = rays.rows.row(rays.rows.of(@divFloor(m[1], 2)));
        try w.meter.add(row.len);
        for (row) |k| {
            if (k == r) continue;
            const f = w.split.sides[k];
            const up = f.a[1] < f.b[1];
            const p = if (up) f.a else f.b;
            const q = if (up) f.b else f.a;
            // A side on a row counts for the points above it.
            if (!(2 * p[1] <= m[1] and m[1] < 2 * q[1])) continue;
            if (crossings.cross(crossings.minus(q, p), .{ m[0] - 2 * p[0], m[1] - 2 * p[1] }) > 0) try out.pass(w, k, if (up) sign else -sign);
        }
        // The ray has the place just above a side on a row, and else the
        // place at larger x. That is the left of a side to larger x, or
        // to smaller y.
        const left = if (e.a[1] == e.b[1]) e.a[0] < e.b[0] else e.a[1] > e.b[1];
        if (left) try out.pass(w, r, -sign);
    }
};

/// Step 4: the contours of the sides, into `out`.
fn trace(w: *Work, sides: []Outline, out: *std.ArrayList(pathdata.Seg)) !void {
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
            try w.meter.add(1 + starts[v + 1] - starts[v]);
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

/// The curves that a side comes from, in its direction: the first ones
/// of a side with many.
fn sources(w: *const Work, s: Outline, out: *std.ArrayList(Source)) !void {
    out.clearRetainingCapacity();
    const e = w.split.sides[s.side];
    const same = std.meta.eql(e.a, w.at(s.from));
    var i = e.head;
    while (i != none and out.items.len < 16) : (i = w.split.uses[i].next) {
        const u = w.split.uses[i];
        const x: Source = .{ .src = u.src, .t0 = if (same) u.ta else u.tb, .t1 = if (same) u.tb else u.ta };
        for (out.items) |y| {
            if (std.meta.eql(x, y)) break;
        } else try out.append(w.a, x);
        try w.meter.add(1);
    }
}

fn follows(p: Source, q: Source) bool {
    return p.src == q.src and p.t1 == q.t0 and (p.t1 > p.t0) == (q.t1 > q.t0);
}

/// Step 5: one contour as segments.
fn contour(w: *Work, sides: []const Outline, loop: []const u32, out: *std.ArrayList(pathdata.Seg)) !void {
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
    // The sum over a long contour passes 64 bits.
    var area: i128 = 0;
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
        const best = live.items[0];
        r.src = best.src;
        r.t0 = best.t0;
        r.t1 = best.t1;
    }
    const rs = runs.items;
    var tol = std.math.inf(f64);
    var whole = true;
    for (rs) |r| {
        if (w.curves[r.src] != .line) tol = @min(tol, w.split.tols[r.src] / g.step);
        if (@abs(r.t1 - r.t0) != 1) whole = false;
    }
    const curved = tol != std.math.inf(f64);
    // Twice the area over the length: about the width of a thin contour.
    const width = @as(f64, @floatFromInt(@abs(area))) / around;
    if (area == 0) return;
    if (!whole and (width < 2 or curved and width < tol and around > 64 * width)) return;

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
            crossings.dist(p, v) <= if (lines) 4 * g.step else 8 * @max(w.split.tols[x.src], w.split.tols[y.src]))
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
    var meter: crossings.Meter = .unlimited();
    return pathdata.format(a, try combine(a, &meter, op, os));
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
    // Two circles that touch from inside meet at one point.
    try testing.expectEqualStrings(
        "M 40 20 A 20 20 0 0 1 0 20 A 20 20 0 0 1 40 20 Z M 40 20 A 10 10 0 0 0 20 20 A 10 10 0 0 0 40 20 Z",
        try combineText(a, .subtract, &.{ "M 40 20 A 20 20 0 0 1 0 20 A 20 20 0 0 1 40 20 Z", "M 40 20 A 10 10 0 0 1 20 20 A 10 10 0 0 1 40 20 Z" }, .nonzero),
    );
    // A loop, and a curve with each point in one place.
    try testing.expectEqualStrings("M 30 30 C 80 30 70 90 30 30 Z", try combineText(a, .unite, &.{"M 30 30 C 80 30 70 90 30 30 C 30 30 30 30 30 30 Z"}, .nonzero));
    // The union of the parts of a circle is the circle again.
    const parts = try combineText(a, .unite, &.{ "M 10 10 L 20 10 A 10 10 0 0 1 4 18 Z", "M 10 10 L 4 18 A 10 10 0 1 1 20 10 Z" }, .nonzero);
    try testing.expect(std.mem.indexOfScalar(u8, parts, 'L') == null);
}

test "boolean: a small shape in a large drawing stays" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const page = "M 0 0 H 100000 V 100000 H 0 Z";
    const one = "M -14 3 A 3 3 0 0 1 -20 3 A 3 3 0 0 1 -14 3 Z";
    try testing.expectEqualStrings("M 0 0 L 100000 0 L 100000 100000 L 0 100000 Z " ++ one, try combineText(a, .unite, &.{ page, one }, .nonzero));
    // Two of them that cross are one contour of two arcs.
    const two = try combineText(a, .unite, &.{ page, one, "M -10 3 A 3 3 0 0 1 -16 3 A 3 3 0 0 1 -10 3 Z" }, .nonzero);
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, two, "M"));
    try testing.expect(std.mem.indexOfScalar(u8, two, 'A') != null);
    // A hole of one unit.
    const hole = try combineText(a, .subtract, &.{ page, "M 101 100.5 A 0.5 0.5 0 0 1 100 100.5 A 0.5 0.5 0 0 1 101 100.5 Z" }, .nonzero);
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, hole, "M"));
}

test "boolean: an operand that the grid loses is an error" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectError(error.Small, combineText(a, .unite, &.{ "M 0 0 H 1 V 1 H 0 Z", "M 1e9 0 h 10 v 10 h -10 Z" }, .nonzero));
}

test "boolean: a long spiral has an area sum above 64 bits" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const n = 200;
    const step = 1000.0 / (2.0 * n + 2.0);
    var segs: std.ArrayList(pathdata.Seg) = .empty;
    var back: std.ArrayList(P) = .empty;
    for (0..n) |k| {
        const r = 500 - step * @as(f64, @floatFromInt(k));
        const q = r - step / 2.0;
        for ([_]P{ .{ -r, -r }, .{ r, -r }, .{ r, r }, .{ step - r, r } }) |p| try segs.append(a, if (segs.items.len == 0) .{ .move = p } else .{ .line = p });
        try back.appendSlice(a, &.{ .{ -q, -q }, .{ q, -q }, .{ q, q }, .{ step - q, q } });
    }
    while (back.pop()) |p| try segs.append(a, .{ .line = p });
    try segs.append(a, .close);
    var meter: crossings.Meter = .unlimited();
    try testing.expect((try combine(a, &meter, .unite, &.{.{ .segs = segs.items }})).len > n);
}

test "boolean: equal and separate shapes need linear work" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const Count = struct {
        n: u64 = 0,
        fn spend(ctx: *anyopaque, units: u64) error{Limit}!void {
            const c: *@This() = @ptrCast(@alignCast(ctx));
            c.n += units;
            if (c.n > 1_000_000) return error.Limit;
        }
    };
    var used: [2][2]u64 = undefined;
    for ([_]usize{ 50, 200 }, 0..) |n, i| {
        const same = try a.alloc(Operand, n);
        const apart = try a.alloc(Operand, n);
        for (same, apart, 0..) |*x, *y, k| {
            x.* = .{ .segs = try pathdata.parse(a, "M 1000 500 A 500 500 0 0 1 0 500 A 500 500 0 0 1 1000 500 Z") };
            y.* = .{ .segs = try pathdata.parse(a, try std.fmt.allocPrint(a, "M {d} {d} h 5 v 5 h -5 z", .{ k % 10 * 10, k / 10 * 10 })) };
        }
        for ([_][]const Operand{ same, apart }, 0..) |os, k| {
            var c: Count = .{};
            var meter: crossings.Meter = .{ .ctx = &c, .spend = Count.spend };
            const res = try combine(a, &meter, .unite, os);
            try testing.expectEqual(if (k == 0) @as(usize, 4) else 5 * n, res.len);
            used[k][i] = c.n;
        }
    }
    // Four times the shapes: less than eight times the units.
    for (used) |u| try testing.expect(u[1] < 8 * u[0]);
    // A meter stops the work.
    var c: Count = .{ .n = 1_000_000 };
    var meter: crossings.Meter = .{ .ctx = &c, .spend = Count.spend };
    try testing.expectError(error.Limit, combine(a, &meter, .unite, &.{.{ .segs = try pathdata.parse(a, "M 0 0 H 9 V 9 Z") }}));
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
            var meter: crossings.Meter = .unlimited();
            const res = try combine(a, &meter, op, os);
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

/// The area of the subpaths, with a hole negative.
fn areaOf(a: Allocator, segs: []const pathdata.Seg) !f64 {
    if (segs.len == 0) return 0;
    const f = try pathdata.flatten(a, segs, 1e-3);
    var sum: f64 = 0;
    for (f.subs) |s| for (s.pts, 0..) |p, i| {
        const q = s.pts[(i + 1) % s.pts.len];
        const o = s.pts[0];
        sum += (p[0] - o[0]) * (q[1] - o[1]) - (q[0] - o[0]) * (p[1] - o[1]);
    };
    return sum / 2;
}

test "boolean: the areas of the four operations agree" {
    var prng = std.Random.DefaultPrng.init(808);
    const r = prng.random();
    const rounds: usize = if (std.debug.runtime_safety) 60 else 600;
    for (0..rounds) |round| {
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const kind: Kind = if (round % 2 == 0) .curves else .tenths;
        var x: []const pathdata.Seg = try randomPath(a, r, kind);
        var y: []const pathdata.Seg = try randomPath(a, r, kind);
        switch (round % 5) {
            // The same path, the path in the other direction, and nearly
            // the same path.
            0 => y = x,
            1 => y = try pathdata.reverse(a, x),
            2 => {
                const near = try a.dupe(pathdata.Seg, x);
                for (near) |*s| if (s.* == .line) {
                    s.line[0] += r.float(f64) * 1e-6;
                };
                y = near;
            },
            // Two circles that touch, from outside or from inside.
            3 => {
                const ra = @round(r.float(f64) * 20) + 1;
                const rb = @round(r.float(f64) * 20) + 1;
                const w = @as(f64, @floatFromInt(r.uintLessThan(u32, 8))) * std.math.pi / 4.0;
                const d = if (r.boolean()) ra + rb else ra - rb;
                x = try pathdata.parse(a, try std.fmt.allocPrint(a, "M {d} 50 a {d} {d} 0 0 1 {d} 0 a {d} {d} 0 0 1 {d} 0 z", .{ 50 + ra, ra, ra, -2 * ra, ra, ra, 2 * ra }));
                y = try pathdata.parse(a, try std.fmt.allocPrint(a, "M {d} {d} a {d} {d} 0 0 1 {d} 0 a {d} {d} 0 0 1 {d} 0 z", .{ 50 + d * @cos(w) + rb, 50 + d * @sin(w), rb, rb, -2 * rb, rb, rb, 2 * rb }));
            },
            else => {},
        }
        const os = [_]Operand{ .{ .segs = x, .rule = if (r.boolean()) .evenodd else .nonzero }, .{ .segs = y, .rule = if (r.boolean()) .evenodd else .nonzero } };
        var meter: crossings.Meter = .unlimited();
        const one = try areaOf(a, try combine(a, &meter, .unite, os[0..1]));
        const two = try areaOf(a, try combine(a, &meter, .unite, os[1..2]));
        const both = try areaOf(a, try combine(a, &meter, .intersect, &os));
        // The area of the drawing is 10,000.
        try testing.expectApproxEqAbs(one + two, try areaOf(a, try combine(a, &meter, .unite, &os)) + both, 3);
        try testing.expectApproxEqAbs(one, try areaOf(a, try combine(a, &meter, .subtract, &os)) + both, 3);
        try testing.expectApproxEqAbs(one + two, try areaOf(a, try combine(a, &meter, .exclude, &os)) + 2 * both, 3);
    }
}
