//! The triangles of the inside of closed rings by a winding rule, for a
//! fill with the nonzero rule, where the rings can cross and overlap.
//!
//! The sweep cuts the plane into slabs between the y values of the
//! vertices. In a slab, each edge that spans it is a straight piece from
//! its top to its bottom. Two edges whose order of x at the top differs
//! from the order at the bottom cross in the slab: an insertion sort by
//! the x at the bottom finds each such pair, and the y of each crossing
//! cuts the slab again. In a slab with no crossing, the edges go from
//! left to right in one order. The winding number goes up by the
//! direction of each edge (down +1, up -1), and each span between two
//! edges where the rule takes the winding is a trapezoid of two
//! triangles. A horizontal edge spans no slab and changes no winding.
//!
//! The count of slabs is the count of distinct y values plus the
//! crossings, so a ring of n points with no crossings gives at most
//! 2 (n - 1) triangles for each span of its slabs.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const pathdata = @import("pathdata.zig");
const Vertex = @import("stroke.zig").Vertex;

const P = pathdata.P;

pub const Rule = enum { nonzero, evenodd };

/// Closed rings with their rule. `fillSets` keeps the inside of each set,
/// or the space around it with `outside`.
pub const Set = struct { rings: []const []const P, rule: Rule, outside: bool = false };

/// The most sets of one fill: a path and the clips around it.
pub const max_sets = 32;

const Edge = struct {
    x0: f64,
    y0: f64,
    x1: f64,
    y1: f64,
    dir: i32,
    /// The set of the ring of the edge (`Set`).
    set: u8 = 0,

    fn xAt(e: Edge, y: f64) f64 {
        if (e.y1 == e.y0) return e.x0;
        return e.x0 + (e.x1 - e.x0) * (y - e.y0) / (e.y1 - e.y0);
    }
};

const Mesh = struct {
    verts: *std.ArrayList(Vertex),
    indices: *std.ArrayList(u32),
};

fn trap(gpa: std.mem.Allocator, m: Mesh, ya: f64, yb: f64, la: f64, lb: f64, ra: f64, rb: f64) !void {
    if (ra - la <= 0 and rb - lb <= 0) return;
    const base: u32 = @intCast(m.verts.items.len);
    const v = [_][2]f64{ .{ la, ya }, .{ ra, ya }, .{ rb, yb }, .{ lb, yb } };
    for (v) |q| try m.verts.append(gpa, .{ .x = @floatCast(q[0]), .y = @floatCast(q[1]), .ox = 0, .oy = 0 });
    try m.indices.appendSlice(gpa, &.{ base, base + 1, base + 2, base, base + 2, base + 3 });
}

const Cut = struct { x: f64, k: usize };

fn lessCut(_: void, a: Cut, b: Cut) bool {
    return a.x < b.x;
}

/// Fills the slab from ya to yb, with no crossing inside, for the
/// edges of `act`. A span is inside when it is inside each set, by the
/// winding of the edges of that set and its rule.
fn slab(gpa: std.mem.Allocator, m: Mesh, edges: []const Edge, act: []const usize, cuts: *std.ArrayListUnmanaged(Cut), ya: f64, yb: f64, sets: []const Set, join: bool) !void {
    if (!(yb > ya)) return;
    const ym = (ya + yb) / 2;
    cuts.clearRetainingCapacity();
    for (act) |k| try cuts.append(gpa, .{ .x = edges[k].xAt(ym), .k = k });
    std.mem.sort(Cut, cuts.items, {}, lessCut);
    var wind: [max_sets]i32 = @splat(0);
    // With `join`, the left edge of the open run of spans that are inside.
    var from: ?Edge = null;
    var open: Edge = undefined;
    for (cuts.items, 0..) |c, i| {
        wind[edges[c.k].set] += edges[c.k].dir;
        if (i + 1 >= cuts.items.len) break;
        const in = for (sets, 0..) |st, n| {
            const w = wind[n];
            const ok = switch (st.rule) {
                .nonzero => w != 0,
                .evenodd => @mod(w, 2) != 0,
            };
            if (ok == st.outside) break false;
        } else true;
        if (!in) {
            if (from) |l| try trap(gpa, m, ya, yb, l.xAt(ya), l.xAt(yb), open.xAt(ya), open.xAt(yb));
            from = null;
            continue;
        }
        const r = edges[cuts.items[i + 1].k];
        if (join) {
            if (from == null) from = edges[c.k];
            open = r;
            continue;
        }
        const l = edges[c.k];
        try trap(gpa, m, ya, yb, l.xAt(ya), l.xAt(yb), r.xAt(ya), r.xAt(yb));
    }
    if (from) |l| try trap(gpa, m, ya, yb, l.xAt(ya), l.xAt(yb), open.xAt(ya), open.xAt(yb));
}

fn lessF(_: void, a: f64, b: f64) bool {
    return a < b;
}

/// Appends the triangles of the inside of the rings by `rule`.
pub fn fill(gpa: std.mem.Allocator, rings: []const []const P, rule: Rule, verts: *std.ArrayList(Vertex), indices: *std.ArrayList(u32)) !void {
    return fillSets(gpa, &.{.{ .rings = rings, .rule = rule }}, verts, indices);
}

/// Appends the triangles of the part of the plane that is inside each
/// set: a fill in its clips. More than `max_sets` sets is an error.
pub fn fillSets(gpa: std.mem.Allocator, sets: []const Set, verts: *std.ArrayList(Vertex), indices: *std.ArrayList(u32)) !void {
    return run(gpa, sets, verts, indices, false);
}

/// `fillSets` with one trapezoid for each run of spans that meet: a
/// stroke of many triangles gives fewer triangles.
pub fn fillJoined(gpa: std.mem.Allocator, sets: []const Set, verts: *std.ArrayList(Vertex), indices: *std.ArrayList(u32)) !void {
    return run(gpa, sets, verts, indices, true);
}

fn run(gpa: std.mem.Allocator, sets: []const Set, verts: *std.ArrayList(Vertex), indices: *std.ArrayList(u32), join: bool) !void {
    if (sets.len == 0) return;
    if (sets.len > max_sets) return error.TooManySets;
    var edges: std.ArrayListUnmanaged(Edge) = .empty;
    defer edges.deinit(gpa);
    var ys: std.ArrayListUnmanaged(f64) = .empty;
    defer ys.deinit(gpa);
    for (sets, 0..) |st, n| for (st.rings) |r| {
        if (r.len < 3) continue;
        for (r, 0..) |a, i| {
            const b = r[(i + 1) % r.len];
            if (!(std.math.isFinite(a[0]) and std.math.isFinite(a[1]))) continue;
            try ys.append(gpa, a[1]);
            if (a[1] == b[1] or !(std.math.isFinite(b[0]) and std.math.isFinite(b[1]))) continue;
            try edges.append(gpa, if (a[1] < b[1])
                .{ .x0 = a[0], .y0 = a[1], .x1 = b[0], .y1 = b[1], .dir = 1, .set = @intCast(n) }
            else
                .{ .x0 = b[0], .y0 = b[1], .x1 = a[0], .y1 = a[1], .dir = -1, .set = @intCast(n) });
        }
    };
    if (edges.items.len < 2) return;
    std.mem.sort(f64, ys.items, {}, lessF);
    // The edges in the order of their tops, for the active list.
    const order = try gpa.alloc(usize, edges.items.len);
    defer gpa.free(order);
    for (order, 0..) |*o, i| o.* = i;
    const E = struct {
        fn less(es: []const Edge, a: usize, b: usize) bool {
            return es[a].y0 < es[b].y0;
        }
    };
    std.mem.sort(usize, order, @as([]const Edge, edges.items), E.less);
    const m: Mesh = .{ .verts = verts, .indices = indices };
    var act: std.ArrayListUnmanaged(usize) = .empty;
    defer act.deinit(gpa);
    var cuts: std.ArrayListUnmanaged(Cut) = .empty;
    defer cuts.deinit(gpa);
    var sub: std.ArrayListUnmanaged(f64) = .empty;
    defer sub.deinit(gpa);
    var byb: std.ArrayListUnmanaged(Cut) = .empty;
    defer byb.deinit(gpa);
    var next: usize = 0;
    var i: usize = 0;
    while (i + 1 < ys.items.len) : (i += 1) {
        const ya = ys.items[i];
        const yb = ys.items[i + 1];
        if (!(yb > ya)) continue;
        // The active edges: those that span the slab.
        var k: usize = 0;
        while (k < act.items.len) {
            if (edges.items[act.items[k]].y1 <= ya) _ = act.swapRemove(k) else k += 1;
        }
        while (next < order.len and edges.items[order[next]].y0 <= ya) : (next += 1) {
            if (edges.items[order[next]].y1 > ya) try act.append(gpa, order[next]);
        }
        if (act.items.len < 2) continue;
        // The crossings: the pairs that swap from the order at the top
        // to the order at the bottom.
        sub.clearRetainingCapacity();
        try sub.append(gpa, ya);
        byb.clearRetainingCapacity();
        for (act.items) |e| try byb.append(gpa, .{ .x = edges.items[e].xAt(ya), .k = e });
        std.mem.sort(Cut, byb.items, {}, lessCut);
        for (byb.items) |*c| c.x = edges.items[c.k].xAt(yb);
        var a: usize = 1;
        while (a < byb.items.len) : (a += 1) {
            var j = a;
            while (j > 0 and byb.items[j - 1].x > byb.items[j].x) : (j -= 1) {
                const e1 = edges.items[byb.items[j - 1].k];
                const e2 = edges.items[byb.items[j].k];
                // x1(y) = x2(y) on the slab.
                const da = e1.xAt(ya) - e2.xAt(ya);
                const db = e1.xAt(yb) - e2.xAt(yb);
                if (da != db) {
                    const t = da / (da - db);
                    const y = ya + (yb - ya) * t;
                    if (y > ya and y < yb) try sub.append(gpa, y);
                }
                std.mem.swap(Cut, &byb.items[j - 1], &byb.items[j]);
            }
        }
        try sub.append(gpa, yb);
        std.mem.sort(f64, sub.items, {}, lessF);
        for (sub.items[0 .. sub.items.len - 1], sub.items[1..]) |s0, s1| try slab(gpa, m, edges.items, act.items, &cuts, s0, s1, sets, join);
    }
}

fn areaOf(verts: []const Vertex, idx: []const u32) f64 {
    var sum: f64 = 0;
    var t: usize = 0;
    while (t + 2 < idx.len) : (t += 3) {
        const a = verts[idx[t]];
        const b = verts[idx[t + 1]];
        const c = verts[idx[t + 2]];
        sum += @abs((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2;
    }
    return sum;
}

test "sweep: two squares the same way fill whole by nonzero, with a hole by even-odd" {
    const gpa = std.testing.allocator;
    const outer = [_]P{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 0, 10 } };
    const inner = [_]P{ .{ 3, 3 }, .{ 7, 3 }, .{ 7, 7 }, .{ 3, 7 } };
    var v: std.ArrayList(Vertex) = .empty;
    defer v.deinit(gpa);
    var ix: std.ArrayList(u32) = .empty;
    defer ix.deinit(gpa);
    try fill(gpa, &.{ &outer, &inner }, .nonzero, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 100), areaOf(v.items, ix.items), 1e-6);
    v.clearRetainingCapacity();
    ix.clearRetainingCapacity();
    try fill(gpa, &.{ &outer, &inner }, .evenodd, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 84), areaOf(v.items, ix.items), 1e-6);
}

test "sweep: two overlapping squares and a star cross" {
    const gpa = std.testing.allocator;
    var v: std.ArrayList(Vertex) = .empty;
    defer v.deinit(gpa);
    var ix: std.ArrayList(u32) = .empty;
    defer ix.deinit(gpa);
    // The union of two squares that overlap by 2 by 2.
    const a = [_]P{ .{ 0, 0 }, .{ 4, 0 }, .{ 4, 4 }, .{ 0, 4 } };
    const b = [_]P{ .{ 2, 2 }, .{ 6, 2 }, .{ 6, 6 }, .{ 2, 6 } };
    try fill(gpa, &.{ &a, &b }, .nonzero, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 28), areaOf(v.items, ix.items), 1e-6);
    // A bow tie: two triangles of area 1 that meet at (1, 1).
    v.clearRetainingCapacity();
    ix.clearRetainingCapacity();
    const bow = [_]P{ .{ 0, 0 }, .{ 2, 2 }, .{ 2, 0 }, .{ 0, 2 } };
    try fill(gpa, &.{&bow}, .nonzero, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 2), areaOf(v.items, ix.items), 1e-6);
}

test "sweep: a fill in a clip keeps only the part inside each set" {
    const gpa = std.testing.allocator;
    var v: std.ArrayList(Vertex) = .empty;
    defer v.deinit(gpa);
    var ix: std.ArrayList(u32) = .empty;
    defer ix.deinit(gpa);
    // A square of 10 in a clip of a square of 10 moved by 4 and 6: 6 by 4.
    const a = [_]P{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 0, 10 } };
    const b = [_]P{ .{ 4, 6 }, .{ 14, 6 }, .{ 14, 16 }, .{ 4, 16 } };
    try fillSets(gpa, &.{ .{ .rings = &.{&a}, .rule = .nonzero }, .{ .rings = &.{&b}, .rule = .nonzero } }, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 24), areaOf(v.items, ix.items), 1e-6);
    // A second clip with a hole by even-odd: the ring from 5 to 7 cuts
    // 2 by 2 out of the 6 by 4.
    v.clearRetainingCapacity();
    ix.clearRetainingCapacity();
    const out = [_]P{ .{ -20, -20 }, .{ 30, -20 }, .{ 30, 30 }, .{ -20, 30 } };
    const hole = [_]P{ .{ 5, 7 }, .{ 7, 7 }, .{ 7, 9 }, .{ 5, 9 } };
    try fillSets(gpa, &.{
        .{ .rings = &.{&a}, .rule = .nonzero },
        .{ .rings = &.{&b}, .rule = .nonzero },
        .{ .rings = &.{ &out, &hole }, .rule = .evenodd },
    }, &v, &ix);
    try std.testing.expectApproxEqAbs(@as(f64, 20), areaOf(v.items, ix.items), 1e-6);
    // No overlap gives no triangles.
    v.clearRetainingCapacity();
    ix.clearRetainingCapacity();
    const far = [_]P{ .{ 50, 50 }, .{ 60, 50 }, .{ 60, 60 }, .{ 50, 60 } };
    try fillSets(gpa, &.{ .{ .rings = &.{&a}, .rule = .nonzero }, .{ .rings = &.{&far}, .rule = .nonzero } }, &v, &ix);
    try std.testing.expectEqual(@as(usize, 0), ix.items.len);
}
