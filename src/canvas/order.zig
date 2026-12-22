//! The display order of the items of a canvas (ticket A6 of
//! docs/dev/canvas-scene.md, ztk#1236).
//!
//! The order is a list of chunks of up to 512 item pointers. An item keeps
//! the id of its chunk (`pos.chunk`, 24 bits), and a table gives the place of each
//! chunk in the list (`rank`). So the neighbor of an item, its delete, and
//! a raise or a lower of one item read one chunk and move at most one
//! chunk's worth of pointers and the table of chunks: 2,000 numbers for a
//! million items, in place of the whole list of a plain array.
//!
//! A full chunk splits in two halves. An empty chunk leaves the list, and
//! its id goes to a free list. A restack of many items builds the list
//! again from a list of all the items in the new order (`rebuild`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const chunk_size = 512;

pub fn Order(comptime Item: type) type {
    return struct {
        const Self = @This();

        const Chunk = struct {
            items: [chunk_size]*Item = undefined,
            len: u32 = 0,

            fn slice(c: *Chunk) []*Item {
                return c.items[0..c.len];
            }
        };

        /// The chunks by id; null for a free id.
        chunks: std.ArrayListUnmanaged(?*Chunk) = .empty,
        free_ids: std.ArrayListUnmanaged(u32) = .empty,
        /// The ids of the chunks in display order.
        list: std.ArrayListUnmanaged(u32) = .empty,
        /// The place of each chunk id in `list`.
        rank: std.ArrayListUnmanaged(u32) = .empty,
        count: usize = 0,
        /// A chunk that `reserve` made, for the next split.
        spare: ?*Chunk = null,

        fn chunkOf(o: *const Self, id: u32) *Chunk {
            return o.chunks.items[id].?;
        }

        fn indexIn(c: *Chunk, item: *const Item) usize {
            return std.mem.indexOfScalar(*Item, c.slice(), @constCast(item)).?;
        }

        /// A new empty chunk at place `at` of the list.
        fn newChunk(o: *Self, gpa: std.mem.Allocator, at: usize) !u32 {
            try o.list.ensureUnusedCapacity(gpa, 1);
            try o.rank.ensureUnusedCapacity(gpa, 1);
            try o.chunks.ensureUnusedCapacity(gpa, 1);
            try o.free_ids.ensureTotalCapacity(gpa, o.chunks.items.len + 1);
            const c = if (o.spare) |s| s else try gpa.create(Chunk);
            o.spare = null;
            c.* = .{};
            const id: u32 = if (o.free_ids.pop()) |f| f else blk: {
                o.chunks.appendAssumeCapacity(null);
                o.rank.appendAssumeCapacity(0);
                break :blk @intCast(o.chunks.items.len - 1);
            };
            o.chunks.items[id] = c;
            o.list.insertAssumeCapacity(at, id);
            o.renumber(at);
            return id;
        }

        fn dropChunk(o: *Self, gpa: std.mem.Allocator, id: u32) void {
            const at = o.rank.items[id];
            _ = o.list.orderedRemove(at);
            o.renumber(at);
            gpa.destroy(o.chunks.items[id].?);
            o.chunks.items[id] = null;
            // The capacity is there from `newChunk`.
            o.free_ids.appendAssumeCapacity(id);
        }

        fn renumber(o: *Self, from: usize) void {
            for (o.list.items[from..], from..) |id, i| o.rank.items[id] = @intCast(i);
        }

        /// Puts `item` at place `i` of chunk `id`, with a split of a full
        /// chunk.
        fn insertIn(o: *Self, gpa: std.mem.Allocator, id: u32, i: usize, item: *Item) !void {
            var cid = id;
            var at = i;
            var c = o.chunkOf(cid);
            if (c.len == chunk_size) {
                const half = chunk_size / 2;
                const nid = try o.newChunk(gpa, o.rank.items[cid] + 1);
                const n = o.chunkOf(nid);
                @memcpy(n.items[0..half], c.items[half..chunk_size]);
                n.len = half;
                c.len = half;
                for (n.slice()) |x| x.pos.chunk = @intCast(nid);
                if (at > half) {
                    cid = nid;
                    c = n;
                    at -= half;
                }
            }
            std.mem.copyBackwards(*Item, c.items[at + 1 .. c.len + 1], c.items[at..c.len]);
            c.items[at] = item;
            c.len += 1;
            item.pos.chunk = @intCast(cid);
            o.count += 1;
        }

        /// Makes the memory of one split now, so the next insert does
        /// not fail: a move of one item takes it out and then puts it back.
        pub fn reserve(o: *Self, gpa: std.mem.Allocator) !void {
            try o.list.ensureUnusedCapacity(gpa, 1);
            try o.rank.ensureUnusedCapacity(gpa, 1);
            try o.chunks.ensureUnusedCapacity(gpa, 1);
            try o.free_ids.ensureTotalCapacity(gpa, o.chunks.items.len + 1);
            if (o.spare == null) o.spare = try gpa.create(Chunk);
        }

        /// Puts `item` at the top.
        pub fn append(o: *Self, gpa: std.mem.Allocator, item: *Item) !void {
            if (o.list.items.len == 0) _ = try o.newChunk(gpa, 0);
            const last = o.list.items[o.list.items.len - 1];
            try o.insertIn(gpa, last, o.chunkOf(last).len, item);
        }

        /// Puts `item` at the bottom.
        pub fn prepend(o: *Self, gpa: std.mem.Allocator, item: *Item) !void {
            if (o.list.items.len == 0) _ = try o.newChunk(gpa, 0);
            try o.insertIn(gpa, o.list.items[0], 0, item);
        }

        /// Puts `item` just above `ref` (`up`) or just below it.
        pub fn insertNext(o: *Self, gpa: std.mem.Allocator, ref: *const Item, item: *Item, up: bool) !void {
            const c = o.chunkOf(ref.pos.chunk);
            try o.insertIn(gpa, ref.pos.chunk, indexIn(c, ref) + @intFromBool(up), item);
        }

        /// Takes `item` out of the order.
        pub fn remove(o: *Self, gpa: std.mem.Allocator, item: *const Item) void {
            const id = item.pos.chunk;
            const c = o.chunkOf(id);
            const i = indexIn(c, item);
            std.mem.copyForwards(*Item, c.items[i .. c.len - 1], c.items[i + 1 .. c.len]);
            c.len -= 1;
            o.count -= 1;
            if (c.len == 0) o.dropChunk(gpa, id);
        }

        /// The item just above `item`, or null at the top.
        pub fn above(o: *const Self, item: *const Item) ?*Item {
            const c = o.chunkOf(item.pos.chunk);
            const i = indexIn(c, item);
            if (i + 1 < c.len) return c.items[i + 1];
            const r = o.rank.items[item.pos.chunk] + 1;
            if (r >= o.list.items.len) return null;
            return o.chunkOf(o.list.items[r]).items[0];
        }

        /// The item just below `item`, or null at the bottom.
        pub fn below(o: *const Self, item: *const Item) ?*Item {
            const c = o.chunkOf(item.pos.chunk);
            const i = indexIn(c, item);
            if (i > 0) return c.items[i - 1];
            const r = o.rank.items[item.pos.chunk];
            if (r == 0) return null;
            const p = o.chunkOf(o.list.items[r - 1]);
            return p.items[p.len - 1];
        }

        /// True when `a` is below `b`.
        pub fn isBelow(o: *const Self, a: *const Item, b: *const Item) bool {
            if (a.pos.chunk != b.pos.chunk) return o.rank.items[a.pos.chunk] < o.rank.items[b.pos.chunk];
            const c = o.chunkOf(a.pos.chunk);
            return indexIn(c, a) < indexIn(c, b);
        }

        /// A number that grows from the bottom to the top: the place of the
        /// chunk of `item`, then its place in the chunk.
        pub fn key(o: *const Self, item: *const Item) u64 {
            const r: u64 = o.rank.items[item.pos.chunk];
            return r * chunk_size + indexIn(o.chunkOf(item.pos.chunk), item);
        }

        /// The items from `item` to the top.
        pub fn iteratorFrom(o: *const Self, item: *const Item) Iterator {
            return .{ .o = o, .r = o.rank.items[item.pos.chunk], .i = indexIn(o.chunkOf(item.pos.chunk), item) };
        }

        /// The last item of the run that starts at `item` and for which
        /// `holds` is true: it is true for `item`, then for each item up
        /// to the end of the run, and false for each item after it. Two
        /// binary searches, over the chunks and in the chunk of the end.
        pub fn lastWhere(o: *const Self, item: *Item, ctx: anytype, comptime holds: fn (@TypeOf(ctx), *const Item) bool) *Item {
            const start: usize = o.rank.items[item.pos.chunk];
            const n = o.list.items.len;
            // The last chunk whose first item is in the run. The steps
            // double, so a short run looks at few chunks.
            var lo = start;
            var step: usize = 1;
            while (lo + step < n and holds(ctx, o.chunkOf(o.list.items[lo + step]).items[0])) {
                lo += step;
                step *= 2;
            }
            var hi = @min(lo + step, n);
            while (hi - lo > 1) {
                const mid = lo + (hi - lo) / 2;
                if (holds(ctx, o.chunkOf(o.list.items[mid]).items[0])) lo = mid else hi = mid;
            }
            const c = o.chunkOf(o.list.items[lo]);
            var a: usize = if (lo == start) indexIn(c, item) else 0;
            var b: usize = c.len;
            while (b - a > 1) {
                const mid = a + (b - a) / 2;
                if (holds(ctx, c.items[mid])) a = mid else b = mid;
            }
            return c.items[a];
        }

        /// The last item for which `holds` is true, or null: it is true for
        /// each item up to one place of the order and false after it.
        pub fn lastOfPrefix(o: *const Self, ctx: anytype, comptime holds: fn (@TypeOf(ctx), *const Item) bool) ?*Item {
            var lo: usize = 0;
            var hi: usize = o.list.items.len;
            // The count of the chunks whose first item is in the prefix.
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const c = o.chunkOf(o.list.items[mid]);
                if (c.len > 0 and holds(ctx, c.items[0])) lo = mid + 1 else hi = mid;
            }
            if (lo == 0) return null;
            const c = o.chunkOf(o.list.items[lo - 1]);
            var a: usize = 0;
            var b: usize = c.len;
            while (b - a > 1) {
                const mid = a + (b - a) / 2;
                if (holds(ctx, c.items[mid])) a = mid else b = mid;
            }
            return c.items[a];
        }

        /// The items from the bottom to the top.
        pub fn iterator(o: *const Self) Iterator {
            return .{ .o = o };
        }

        pub const Iterator = struct {
            o: *const Self,
            r: usize = 0,
            i: usize = 0,

            pub fn next(it: *Iterator) ?*Item {
                while (it.r < it.o.list.items.len) {
                    const c = it.o.chunkOf(it.o.list.items[it.r]);
                    if (it.i < c.len) {
                        it.i += 1;
                        return c.items[it.i - 1];
                    }
                    it.r += 1;
                    it.i = 0;
                }
                return null;
            }
        };

        /// The items from the top to the bottom.
        pub fn reverse(o: *const Self) Reverse {
            var r: Reverse = .{ .o = o, .r = o.list.items.len, .i = 0 };
            if (r.r > 0) r.i = o.chunkOf(o.list.items[r.r - 1]).len;
            return r;
        }

        pub const Reverse = struct {
            o: *const Self,
            /// One more than the place of the chunk, and one more than the
            /// index in it.
            r: usize,
            i: usize,

            pub fn next(it: *Reverse) ?*Item {
                while (it.r > 0) {
                    if (it.i > 0) {
                        it.i -= 1;
                        return it.o.chunkOf(it.o.list.items[it.r - 1]).items[it.i];
                    }
                    it.r -= 1;
                    if (it.r > 0) it.i = it.o.chunkOf(it.o.list.items[it.r - 1]).len;
                }
                return null;
            }
        };

        /// The items from the bottom to the top, in a new list.
        pub fn toSlice(o: *const Self, a: std.mem.Allocator) ![]*Item {
            const out = try a.alloc(*Item, o.count);
            var k: usize = 0;
            for (o.list.items) |id| {
                const s = o.chunkOf(id).slice();
                @memcpy(out[k..][0..s.len], s);
                k += s.len;
            }
            return out;
        }

        /// Gives the order of `all`, a list of each item from the bottom
        /// to the top, in full chunks. The chunks that exist take the
        /// items, so it needs no memory.
        pub fn rebuild(o: *Self, gpa: std.mem.Allocator, all: []const *Item) void {
            std.debug.assert(all.len == o.count);
            const need = std.math.divCeil(usize, all.len, chunk_size) catch unreachable;
            // Each chunk holds at most `chunk_size` items, so the chunks
            // that exist are enough.
            std.debug.assert(o.list.items.len >= need);
            for (o.list.items[0..need], 0..) |id, k| {
                const s = all[k * chunk_size .. @min(all.len, (k + 1) * chunk_size)];
                const c = o.chunkOf(id);
                @memcpy(c.items[0..s.len], s);
                c.len = @intCast(s.len);
                for (s) |x| x.pos.chunk = @intCast(id);
            }
            while (o.list.items.len > need) o.dropChunk(gpa, o.list.items[o.list.items.len - 1]);
        }

        pub fn deinit(o: *Self, gpa: std.mem.Allocator) void {
            if (o.spare) |s| gpa.destroy(s);
            for (o.chunks.items) |c| if (c) |p| gpa.destroy(p);
            o.chunks.deinit(gpa);
            o.free_ids.deinit(gpa);
            o.list.deinit(gpa);
            o.rank.deinit(gpa);
        }
    };
}

test "order: append, insert, remove, neighbors, and rebuild keep one order" {
    const T = struct { v: u32, pos: packed struct(u32) { chunk: u24 = 0, layer: u8 = 0 } = .{} };
    const gpa = std.testing.allocator;
    var o: Order(T) = .{};
    defer o.deinit(gpa);
    var items: [3000]T = undefined;
    // A model of the order as a plain list.
    var model: std.ArrayListUnmanaged(*T) = .empty;
    defer model.deinit(gpa);
    var prng = std.Random.DefaultPrng.init(7);
    const r = prng.random();
    for (&items, 0..) |*x, i| {
        x.* = .{ .v = @intCast(i) };
        switch (r.uintLessThan(u8, 3)) {
            0 => {
                try o.append(gpa, x);
                try model.append(gpa, x);
            },
            1 => {
                try o.prepend(gpa, x);
                try model.insert(gpa, 0, x);
            },
            else => if (model.items.len == 0) {
                try o.append(gpa, x);
                try model.append(gpa, x);
            } else {
                const k = r.uintLessThan(usize, model.items.len);
                const up = r.boolean();
                try o.insertNext(gpa, model.items[k], x, up);
                try model.insert(gpa, k + @intFromBool(up), x);
            },
        }
        if (r.uintLessThan(u8, 4) == 0) {
            const k = r.uintLessThan(usize, model.items.len);
            o.remove(gpa, model.items[k]);
            _ = model.orderedRemove(k);
        }
    }
    const check = struct {
        fn f(ord: *Order(T), m: []const *T) !void {
            try std.testing.expectEqual(m.len, ord.count);
            var it = ord.iterator();
            for (m) |x| try std.testing.expectEqual(x, it.next().?);
            try std.testing.expectEqual(@as(?*T, null), it.next());
            var rv = ord.reverse();
            var k = m.len;
            while (k > 0) {
                k -= 1;
                try std.testing.expectEqual(m[k], rv.next().?);
            }
            try std.testing.expectEqual(@as(?*T, null), rv.next());
            for (m, 0..) |x, i| {
                try std.testing.expectEqual(if (i + 1 < m.len) m[i + 1] else null, ord.above(x));
                try std.testing.expectEqual(if (i > 0) m[i - 1] else null, ord.below(x));
                if (i > 0) try std.testing.expect(ord.isBelow(m[i - 1], x));
            }
            // A run of any length from any item, and the items from it.
            if (m.len == 0) return;
            const In = struct {
                ord: *const Order(T),
                last: *const T,
                fn holds(c: @This(), x: *const T) bool {
                    return !c.ord.isBelow(c.last, x);
                }
            };
            const Up = struct {
                ord: *const Order(T),
                end: *const T,
                fn holds(c: @This(), x: *const T) bool {
                    return c.ord.isBelow(x, c.end);
                }
            };
            for (m, 0..) |x, i| try std.testing.expectEqual(if (i > 0) m[i - 1] else null, ord.lastOfPrefix(Up{ .ord = ord, .end = x }, Up.holds));
            var rnd = std.Random.DefaultPrng.init(m.len);
            for (0..200) |_| {
                const from = rnd.random().uintLessThan(usize, m.len);
                const end = from + rnd.random().uintLessThan(usize, m.len - from);
                try std.testing.expectEqual(m[end], ord.lastWhere(m[from], In{ .ord = ord, .last = m[end] }, In.holds));
                var up = ord.iteratorFrom(m[from]);
                for (m[from..end]) |x| try std.testing.expectEqual(x, up.next().?);
            }
        }
    }.f;
    try check(&o, model.items);
    // A rebuild in reverse order, then a remove of each item.
    std.mem.reverse(*T, model.items);
    o.rebuild(gpa, model.items);
    try check(&o, model.items);
    while (model.items.len > 0) {
        o.remove(gpa, model.items[model.items.len / 2]);
        _ = model.orderedRemove(model.items.len / 2);
    }
    try check(&o, model.items);
    try std.testing.expectEqual(@as(usize, 0), o.list.items.len);
}
