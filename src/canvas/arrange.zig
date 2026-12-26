//! Puts items of a canvas back in their places, for the undo and the redo
//! of `history.zig` (ztk#2481, ztk#1243). A place names the group of an
//! item, the sibling just below it, and its layer. All places are of one
//! moment, and the other items keep their relative order.
//!
//! - `few`: on a canvas with no group and no layers, a small set of items
//!   moves one by one: an item goes just above its sibling after that
//!   sibling is in place.
//! - `all`: else one pass makes the tree again. Each group gets a list of
//!   its children: the items of the canvas in display order, each one
//!   followed by the items that go just above it. A walk of the lists, with
//!   a stack in memory and no recursion, gives the new display order. The
//!   work is linear in the count of items of the canvas.
//!
//! A change that the history does not record can leave a place that does
//! not fit. When the sibling is gone, the item stays where it is, or goes
//! to the top of its group. When the group is gone, is under the item, or
//! has no room for the levels of the item, the item stays in the group
//! that it has. The walk finds the last two: it reaches no item of a cycle,
//! and it counts the levels. Then the pass runs again without the change of
//! the group that made the fault. The new order is made in memory of its
//! own first, so an error changes nothing.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const canvas = @import("canvas.zig");
const changes = @import("changes.zig");
const extent = @import("extent.zig");
const groups = @import("groups.zig");
const history = @import("history.zig");
const Widget = @import("../widget.zig").Widget;
const Data = canvas.Data;
const ItemT = canvas.ItemT;

/// `item` goes to `place`.
pub const Move = struct {
    item: *ItemT,
    place: history.Place,
    /// The group that the item goes to: the one of `place`, or the one that
    /// it has when that one does not fit.
    parent: u32 = 0,
    /// The item keeps its place among its siblings.
    stay: bool = false,
    /// The item has no sibling to go above: it goes to the top.
    top: bool = false,
    done: bool = false,
    /// The index of the item in the old order.
    pos: u32 = 0,
};

const Error = error{OutOfMemory};
const none = std.math.maxInt(u32);

/// Puts the items of `moves` in their places, and records the changes.
/// Each item is there once.
pub fn apply(w: *Widget, moves: []Move) Error!void {
    if (moves.len == 0) return;
    const d = canvas.dataOf(w);
    var arena: std.heap.ArenaAllocator = .init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const flat = d.parents.count() == 0 and d.layers == null and for (moves) |m| {
        if (m.place.parent != 0) break false;
    } else true;
    if (flat and moves.len * 16 < d.order.count) return few(w, a, moves);
    var p: Pass = .{ .w = w, .d = d, .a = a, .moves = moves, .all = try d.order.toSlice(a) };
    try p.run();
}

fn few(w: *Widget, a: std.mem.Allocator, moves: []Move) Error!void {
    const d = canvas.dataOf(w);
    const was = try a.alloc(?*ItemT, moves.len);
    for (moves, was) |m, *b| b.* = d.order.below(m.item);
    var set: std.AutoHashMapUnmanaged(u32, void) = .empty;
    // The move of the item that goes just above a sibling.
    var next: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    for (moves, 0..) |m, k| {
        try set.put(a, m.item.id, {});
        const got = try next.getOrPut(a, m.place.prev);
        if (!got.found_existing) got.value_ptr.* = @intCast(k);
    }
    for (moves) |first| {
        // The first of a chain goes above an item that does not move.
        if (first.place.prev != 0 and (set.contains(first.place.prev) or d.store.get(first.place.prev) == null)) continue;
        var prev = first.place.prev;
        while (next.get(prev)) |k| {
            const m = &moves[k];
            if (m.done) break;
            groups.count(1);
            m.done = true;
            try groups.move(w, m.item, .{ .place = if (d.store.get(prev)) |x| .{ .above = x } else .bottom });
            prev = m.item.id;
        }
    }
    for (moves, was) |m, b| if (d.order.below(m.item) != b) changes.record(w, m.item.id, .order);
}

const Pass = struct {
    w: *Widget,
    d: *Data,
    a: std.mem.Allocator,
    moves: []Move,
    /// The old order. The lists below use the index of an item in it.
    all: []*ItemT,
    /// The move of an item id.
    at: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    /// The move of the item that goes just above a sibling in a group, by
    /// `history.chainKey`.
    above: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    /// The children of each group, as a list: the first and the last one,
    /// and for each item the next sibling.
    kids: std.AutoHashMapUnmanaged(u32, Ends) = .empty,
    next: []u32 = &.{},
    /// The new order, and the new layer of each item of `all`.
    out: []*ItemT = &.{},
    layer: []u8 = &.{},

    const Ends = struct { first: u32, last: u32 };

    fn run(p: *Pass) Error!void {
        const d = p.d;
        try p.at.ensureTotalCapacity(p.a, @intCast(p.moves.len));
        for (p.moves, 0..) |*m, k| {
            p.at.putAssumeCapacity(m.item.id, @intCast(k));
            const g = d.store.get(m.place.parent);
            m.parent = if (m.place.parent == 0 or (g != null and g.?.type == .group)) m.place.parent else groups.parentId(d, m.item);
        }
        for (p.all, 0..) |x, i| if (p.at.get(x.id)) |k| {
            p.moves[k].pos = @intCast(i);
        };
        p.next = try p.a.alloc(u32, p.all.len);
        p.out = try p.a.alloc(*ItemT, p.all.len);
        p.layer = try p.a.alloc(u8, p.all.len);
        var round: usize = 0;
        while (true) : (round += 1) {
            groups.count(p.all.len);
            // With no change of a group the tree is the one of now, which
            // is good.
            if (round == 8) for (p.moves) |*m| {
                m.parent = groups.parentId(d, m.item);
            };
            try p.link();
            if (try p.walk()) break;
        }
        try p.keep();
    }

    fn parentOf(p: *const Pass, id: u32) u32 {
        return if (p.at.get(id)) |k| p.moves[k].parent else p.d.parents.get(id) orelse 0;
    }

    /// Makes the lists of the children.
    fn link(p: *Pass) Error!void {
        const d = p.d;
        p.above.clearRetainingCapacity();
        p.kids.clearRetainingCapacity();
        for (p.moves, 0..) |*m, k| {
            const prev = m.place.prev;
            var fits = m.parent == m.place.parent and (prev == 0 or (d.store.get(prev) != null and p.parentOf(prev) == m.parent));
            if (fits) {
                const got = try p.above.getOrPut(p.a, history.chainKey(m.parent, prev));
                if (got.found_existing) fits = false else got.value_ptr.* = @intCast(k);
            }
            const same = m.parent == groups.parentId(d, m.item);
            m.stay = !fits and same;
            m.top = !fits and !same;
            m.done = false;
        }
        for (p.moves) |m| if (m.place.prev == 0 and !m.stay and !m.top) try p.chain(m.parent, 0);
        for (p.all, 0..) |x, i| {
            const parent = if (p.at.get(x.id)) |k| blk: {
                const m = &p.moves[k];
                if (!m.stay) continue;
                m.done = true;
                break :blk m.parent;
            } else groups.parentId(d, x);
            try p.append(parent, @intCast(i));
            try p.chain(parent, x.id);
        }
        // The items with no sibling to go above, and a chain with no start.
        for ([_]bool{ true, false }) |top| for (p.moves) |*m| {
            if (m.done or m.top != top) continue;
            m.done = true;
            try p.append(m.parent, m.pos);
            try p.chain(m.parent, m.item.id);
        };
    }

    fn append(p: *Pass, parent: u32, i: u32) Error!void {
        p.next[i] = none;
        const got = try p.kids.getOrPut(p.a, parent);
        if (got.found_existing) {
            p.next[got.value_ptr.last] = i;
            got.value_ptr.last = i;
        } else got.value_ptr.* = .{ .first = i, .last = i };
    }

    /// Puts the items that go above the sibling `prev` in the list.
    fn chain(p: *Pass, parent: u32, prev: u32) Error!void {
        var id = prev;
        while (p.above.get(history.chainKey(parent, id))) |k| {
            const m = &p.moves[k];
            if (m.done) return;
            m.done = true;
            try p.append(parent, m.pos);
            id = m.item.id;
        }
    }

    /// Fills `out` and `layer` from the lists. False when an item keeps its
    /// group for the next round.
    fn walk(p: *Pass) Error!bool {
        const roots = try p.rootList();
        var climbed: std.AutoHashMapUnmanaged(u32, void) = .empty;
        const seen = try p.a.alloc(bool, p.all.len);
        defer p.a.free(seen);
        @memset(seen, false);
        var good = true;
        var n: usize = 0;
        // The next item of each group that is open.
        var stack: std.ArrayListUnmanaged(u32) = .empty;
        for (roots) |root| {
            const layer = p.layer[root];
            // The next sibling of `root` is the next one of `roots`.
            p.next[root] = none;
            try stack.append(p.a, root);
            while (stack.items.len > 0) {
                const i = stack.items[stack.items.len - 1];
                if (i == none) {
                    _ = stack.pop();
                    continue;
                }
                stack.items[stack.items.len - 1] = p.next[i];
                const x = p.all[i];
                seen[i] = true;
                p.layer[i] = layer;
                p.out[n] = x;
                n += 1;
                if (x.type != .group) continue;
                if (stack.items.len > groups.max_levels) {
                    good = false;
                    try p.climb(x.id, &climbed);
                } else if (p.kids.get(x.id)) |c| try stack.append(p.a, c.first);
            }
        }
        if (n < p.all.len) {
            good = false;
            for (p.all, seen) |x, s| if (!s) try p.climb(x.id, &climbed);
        }
        return good;
    }

    /// The items at the top of the tree in their layers, sorted by layer.
    fn rootList(p: *Pass) Error![]u32 {
        var roots: std.ArrayListUnmanaged(u32) = .empty;
        var i: u32 = if (p.kids.get(0)) |c| c.first else none;
        while (i != none) : (i = p.next[i]) {
            const x = p.all[i];
            p.layer[i] = x.pos.layer;
            if (p.at.get(x.id)) |k| {
                const m = p.moves[k];
                if (m.place.parent == 0) {
                    if (m.place.layerNow(p.w)) |l| {
                        p.layer[i] = l;
                    } else if (!m.stay and roots.items.len > 0) p.layer[i] = p.layer[roots.items[roots.items.len - 1]];
                }
            }
            try roots.append(p.a, i);
        }
        if (p.d.layers) |s| std.mem.sort(u32, roots.items, Rank{ .rank = s.rank.items, .layer = p.layer }, Rank.less);
        return roots.items;
    }

    const Rank = struct {
        rank: []const u16,
        layer: []const u8,

        // std.mem.sort is stable.
        fn less(c: Rank, x: u32, y: u32) bool {
            return c.rank[c.layer[x]] < c.rank[c.layer[y]];
        }
    };

    /// Finds the first item from `start` up that changes its group, and
    /// lets it keep the group that it has.
    fn climb(p: *Pass, start: u32, climbed: *std.AutoHashMapUnmanaged(u32, void)) Error!void {
        var id = start;
        while (id != 0) : (id = p.parentOf(id)) {
            groups.count(1);
            if ((try climbed.getOrPut(p.a, id)).found_existing) return;
            const m = &p.moves[p.at.get(id) orelse continue];
            const old = groups.parentId(p.d, m.item);
            if (m.parent == old) continue;
            m.parent = old;
            return;
        }
    }

    /// Gives the canvas the new order, groups, and layers.
    fn keep(p: *Pass) Error!void {
        const d = p.d;
        const gpa = p.w.app.gpa;
        try d.parents.ensureUnusedCapacity(gpa, @intCast(p.moves.len));
        d.order.rebuild(gpa, p.out);
        for (p.all, p.layer) |x, l| if (x.pos.layer != l) {
            x.pos.layer = l;
            extent.markStale(p.w, x);
        };
        for (p.moves) |m| {
            const old = groups.parentId(d, m.item);
            if (m.parent != 0) {
                d.parents.putAssumeCapacity(m.item.id, m.parent);
            } else _ = d.parents.remove(m.item.id);
            const below: ?*ItemT = if (m.pos > 0) p.all[m.pos - 1] else null;
            if (m.parent != old) {
                changes.record(p.w, m.item.id, .group);
            } else if (d.order.below(m.item) != below) changes.record(p.w, m.item.id, .order);
        }
    }
};
