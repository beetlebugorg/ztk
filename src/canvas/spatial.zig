//! The spatial index of a canvas (ticket A8 of docs/dev/canvas-scene.md,
//! ztk#1238): a loose quadtree of the boxes of the items.
//!
//! A node at depth D has the half size H / 2^D of the root, and its loose
//! bounds are its square grown to twice its size about its center. An
//! item goes to the deepest node whose half size is at least the half of
//! the larger side of its box, along the path of the center of its box.
//! So the loose bounds of that node hold the whole box, and a query visits
//! only the nodes whose loose bounds meet the query box. An item with its
//! center outside the root square, or larger than the root, stays in the
//! root, and the root has no bounds.
//!
//! A node keeps its entries in a list: the item and its box. A map gives
//! the node and the place in the list of each item, so a remove is a swap
//! with the last entry. A query gives candidates only: the caller tests
//! each one as the linear search does, and sorts them by the display
//! order. Nodes stay when they go empty; a `reset` frees them all.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");

pub const Box = [4]i32;

pub fn Spatial(comptime Item: type) type {
    return struct {
        const Self = @This();

        const Entry = struct { item: *Item, box: Box };
        const Loc = struct { node: u32, idx: u32 };
        const Node = struct {
            cx: f64,
            cy: f64,
            h: f64,
            kids: [4]u32 = .{ 0, 0, 0, 0 },
            list: std.ArrayListUnmanaged(Entry) = .empty,
        };

        /// The deepest level of the tree.
        pub const max_depth = 20;

        nodes: std.ArrayListUnmanaged(Node) = .empty,
        loc: std.AutoHashMapUnmanaged(*Item, Loc) = .empty,

        /// Makes an empty tree whose root square is `bounds`.
        pub fn init(x: *Self, gpa: std.mem.Allocator, bounds: [4]f64) !void {
            x.reset(gpa);
            const cx = (bounds[0] + bounds[2]) / 2;
            const cy = (bounds[1] + bounds[3]) / 2;
            var h: f64 = 64;
            const need = @max(bounds[2] - bounds[0], bounds[3] - bounds[1]) / 2;
            while (h < need) h *= 2;
            try x.nodes.append(gpa, .{ .cx = cx, .cy = cy, .h = h });
        }

        /// The count of items in the tree.
        pub fn count(x: *const Self) usize {
            return x.loc.count();
        }

        /// The count of items in the root, the ones that fit no node.
        pub fn rootCount(x: *const Self) usize {
            return if (x.nodes.items.len > 0) x.nodes.items[0].list.items.len else 0;
        }

        pub fn contains(x: *const Self, item: *const Item) bool {
            return x.loc.contains(@constCast(item));
        }

        /// Puts `item` with `box` into the tree, or moves it there.
        pub fn put(x: *Self, gpa: std.mem.Allocator, item: *Item, box: Box) !void {
            std.debug.assert(x.nodes.items.len > 0);
            const target = try x.nodeFor(gpa, box);
            if (x.loc.getPtr(item)) |l| {
                if (l.node == target) {
                    x.nodes.items[target].list.items[l.idx].box = box;
                    return;
                }
                try x.nodes.items[target].list.ensureUnusedCapacity(gpa, 1);
                x.unlink(item, l.*);
                const list = &x.nodes.items[target].list;
                l.* = .{ .node = target, .idx = @intCast(list.items.len) };
                list.appendAssumeCapacity(.{ .item = item, .box = box });
                return;
            }
            try x.loc.ensureUnusedCapacity(gpa, 1);
            const list = &x.nodes.items[target].list;
            try list.append(gpa, .{ .item = item, .box = box });
            x.loc.putAssumeCapacity(item, .{ .node = target, .idx = @intCast(list.items.len - 1) });
        }

        /// Takes `item` out of the tree, if it is in it.
        pub fn remove(x: *Self, item: *const Item) void {
            const kv = x.loc.fetchRemove(@constCast(item)) orelse return;
            x.unlink(item, kv.value);
        }

        /// Takes the entry at `l` out of its list, and gives the entry that
        /// takes its place its new index.
        fn unlink(x: *Self, item: *const Item, l: Loc) void {
            const list = &x.nodes.items[l.node].list;
            std.debug.assert(list.items[l.idx].item == item);
            _ = list.swapRemove(l.idx);
            if (l.idx < list.items.len) x.loc.getPtr(list.items[l.idx].item).?.idx = l.idx;
        }

        /// The node of a box, with the nodes of its path made as needed.
        fn nodeFor(x: *Self, gpa: std.mem.Allocator, box: Box) !u32 {
            const bx: [4]f64 = .{ @floatFromInt(box[0]), @floatFromInt(box[1]), @floatFromInt(box[2]), @floatFromInt(box[3]) };
            const mx = (bx[0] + bx[2]) / 2;
            const my = (bx[1] + bx[3]) / 2;
            const half = @max(bx[2] - bx[0], bx[3] - bx[1]) / 2;
            const root = x.nodes.items[0];
            if (@abs(mx - root.cx) > root.h or @abs(my - root.cy) > root.h or half > root.h) return 0;
            var n: u32 = 0;
            var depth: u32 = 0;
            while (depth < max_depth) : (depth += 1) {
                const nd = x.nodes.items[n];
                const ch = nd.h / 2;
                if (half > ch) break;
                const q: usize = @as(usize, @intFromBool(mx >= nd.cx)) | (@as(usize, @intFromBool(my >= nd.cy)) << 1);
                if (nd.kids[q] == 0) {
                    const kid: Node = .{
                        .cx = nd.cx + (if (q & 1 != 0) ch else -ch),
                        .cy = nd.cy + (if (q & 2 != 0) ch else -ch),
                        .h = ch,
                    };
                    try x.nodes.append(gpa, kid);
                    x.nodes.items[n].kids[q] = @intCast(x.nodes.items.len - 1);
                }
                n = x.nodes.items[n].kids[q];
            }
            return n;
        }

        /// Adds each item whose box meets `r` (x0 y0 x1 y1, edges
        /// included) to `out`, in no order. Fails with `error.TooMany`
        /// when `out` would pass `max` items.
        pub fn query(x: *const Self, a: std.mem.Allocator, r: [4]f64, out: *std.ArrayListUnmanaged(*Item), max: usize) !void {
            if (x.nodes.items.len == 0) return;
            var stack: [4 * max_depth + 8]u32 = undefined;
            var sp: usize = 1;
            stack[0] = 0;
            while (sp > 0) {
                sp -= 1;
                const n = &x.nodes.items[stack[sp]];
                for (n.list.items) |e| {
                    const b = e.box;
                    if (@as(f64, @floatFromInt(b[2])) < r[0] or @as(f64, @floatFromInt(b[0])) > r[2] or
                        @as(f64, @floatFromInt(b[3])) < r[1] or @as(f64, @floatFromInt(b[1])) > r[3]) continue;
                    if (out.items.len >= max) return error.TooMany;
                    try out.append(a, e.item);
                }
                for (n.kids) |k| if (k != 0) {
                    const c = &x.nodes.items[k];
                    const l = 2 * c.h;
                    if (c.cx + l < r[0] or c.cx - l > r[2] or c.cy + l < r[1] or c.cy - l > r[3]) continue;
                    stack[sp] = k;
                    sp += 1;
                };
            }
        }

        /// Frees each node and entry.
        pub fn reset(x: *Self, gpa: std.mem.Allocator) void {
            for (x.nodes.items) |*n| n.list.deinit(gpa);
            x.nodes.clearAndFree(gpa);
            x.loc.clearAndFree(gpa);
        }

        pub fn deinit(x: *Self, gpa: std.mem.Allocator) void {
            x.reset(gpa);
        }
    };
}

/// The index of one canvas: the tree, the items that the tree does not
/// hold (`always`: an image or a window, whose box can change with no
/// change of the item), and the items whose box changed since the last
/// query (`dirty`). The canvas turns the index on at its first query
/// with 512 items or more (`search.zig`).
pub fn State(comptime Item: type) type {
    return struct {
        tree: Spatial(Item) = .{},
        always: std.AutoArrayHashMapUnmanaged(*Item, void) = .empty,
        dirty: std.AutoArrayHashMapUnmanaged(*Item, void) = .empty,
        active: bool = false,
        /// The last paint with no index showed fewer than one item in 8:
        /// the next paint builds the index.
        want: bool = false,
        /// An add failed: the next query builds the index again.
        broken: bool = false,

        const Self = @This();

        /// Notes that the box of `item` changed.
        pub fn stale(x: *Self, gpa: std.mem.Allocator, item: *Item) void {
            if (!x.active) return;
            x.dirty.put(gpa, item, {}) catch {
                x.broken = true;
            };
        }

        /// Takes `item` out of the index.
        pub fn forget(x: *Self, item: *Item) void {
            if (!x.active) return;
            x.tree.remove(item);
            _ = x.always.swapRemove(item);
            _ = x.dirty.swapRemove(item);
        }

        /// Turns the index off and frees it.
        pub fn off(x: *Self, gpa: std.mem.Allocator) void {
            x.tree.reset(gpa);
            x.always.clearAndFree(gpa);
            x.dirty.clearAndFree(gpa);
            x.active = false;
            x.broken = false;
        }

        pub fn deinit(x: *Self, gpa: std.mem.Allocator) void {
            x.off(gpa);
        }
    };
}

const testing = std.testing;

const TestItem = struct { n: u32 };

fn brute(items: []TestItem, boxes: []const Box, r: [4]f64, out: *std.ArrayListUnmanaged(u32), a: std.mem.Allocator) !void {
    for (items, boxes) |it, b| {
        if (@as(f64, @floatFromInt(b[2])) < r[0] or @as(f64, @floatFromInt(b[0])) > r[2] or
            @as(f64, @floatFromInt(b[3])) < r[1] or @as(f64, @floatFromInt(b[1])) > r[3]) continue;
        try out.append(a, it.n);
    }
}

fn lessU32(_: void, p: u32, q: u32) bool {
    return p < q;
}

test "spatial: a query gives the same items as a scan, after moves and removes" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(7);
    const rnd = prng.random();
    const n = 3000;
    const items = try gpa.alloc(TestItem, n);
    defer gpa.free(items);
    const boxes = try gpa.alloc(Box, n);
    defer gpa.free(boxes);
    var x: Spatial(TestItem) = .{};
    defer x.deinit(gpa);
    try x.init(gpa, .{ 0, 0, 2000, 1500 });
    for (items, boxes, 0..) |*it, *b, i| {
        it.n = @intCast(i);
        const x0 = rnd.intRangeAtMost(i32, -300, 2300);
        const y0 = rnd.intRangeAtMost(i32, -300, 1800);
        const sz = if (i % 50 == 0) rnd.intRangeAtMost(i32, 0, 3000) else rnd.intRangeAtMost(i32, 0, 40);
        b.* = .{ x0, y0, x0 + sz, y0 + rnd.intRangeAtMost(i32, 0, 40) };
        try x.put(gpa, it, b.*);
    }
    const removed = try gpa.alloc(bool, n);
    defer gpa.free(removed);
    @memset(removed, false);
    var round: usize = 0;
    while (round < 200) : (round += 1) {
        // Move some items, and take some out.
        for (0..20) |_| {
            const i = rnd.uintLessThan(usize, n);
            if (rnd.boolean()) {
                const dx = rnd.intRangeAtMost(i32, -500, 500);
                boxes[i] = .{ boxes[i][0] + dx, boxes[i][1], boxes[i][2] + dx, boxes[i][3] };
                try x.put(gpa, &items[i], boxes[i]);
                removed[i] = false;
            } else {
                x.remove(&items[i]);
                removed[i] = true;
            }
        }
        const qx = @as(f64, @floatFromInt(rnd.intRangeAtMost(i32, -400, 2400)));
        const qy = @as(f64, @floatFromInt(rnd.intRangeAtMost(i32, -400, 1900)));
        const r: [4]f64 = .{ qx, qy, qx + @as(f64, @floatFromInt(rnd.intRangeAtMost(i32, 0, 300))), qy + 120 };
        var got: std.ArrayListUnmanaged(*TestItem) = .empty;
        defer got.deinit(gpa);
        try x.query(gpa, r, &got, n);
        var gn: std.ArrayListUnmanaged(u32) = .empty;
        defer gn.deinit(gpa);
        for (got.items) |g| try gn.append(gpa, g.n);
        var want: std.ArrayListUnmanaged(u32) = .empty;
        defer want.deinit(gpa);
        var all: std.ArrayListUnmanaged(u32) = .empty;
        defer all.deinit(gpa);
        try brute(items, boxes, r, &all, gpa);
        for (all.items) |k| if (!removed[k]) try want.append(gpa, k);
        sort.stable(u32, gn.items, {}, lessU32);
        try testing.expectEqualSlices(u32, want.items, gn.items);
    }
}

test "spatial: a query stops past its limit" {
    const gpa = testing.allocator;
    var items: [10]TestItem = undefined;
    var x: Spatial(TestItem) = .{};
    defer x.deinit(gpa);
    try x.init(gpa, .{ 0, 0, 100, 100 });
    for (&items, 0..) |*it, i| {
        it.n = @intCast(i);
        try x.put(gpa, it, .{ 1, 1, 5, 5 });
    }
    var got: std.ArrayListUnmanaged(*TestItem) = .empty;
    defer got.deinit(gpa);
    try testing.expectError(error.TooMany, x.query(gpa, .{ 0, 0, 10, 10 }, &got, 5));
    got.clearRetainingCapacity();
    try x.query(gpa, .{ 0, 0, 10, 10 }, &got, 10);
    try testing.expectEqual(@as(usize, 10), got.items.len);
}
