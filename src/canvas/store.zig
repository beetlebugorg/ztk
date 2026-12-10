//! The store of the items of a canvas (ticket A4 of docs/dev/canvas-scene.md).
//!
//! The items live in slots of a segmented array: a slot does not move when
//! the array grows, so a pointer to an item stays good until its delete.
//! An item does not keep its slot: a binary search over the segments in
//! the order of their addresses finds it from the pointer (`slotOf`).
//! The segments hold 8, 16, and so on up to 1,024 slots, and then 1,024
//! each, so a canvas of a few items has one segment of 8, and a large
//! canvas has at most 1,023 slots that are not in use at its end. A deleted item frees its slot to
//! a free list, and the next create takes it.
//!
//! The map of ids is an array of `u32` indexed by the id minus the first
//! id of the store: the slot of the item plus 1, or 0 for an id with no
//! item. Ids go up by one at each create and are never used again, as in
//! Tk, so the array has no gap but the ids of deleted items and of failed
//! creates. When the array has more than 4 entries for each live id, it
//! keeps the last ids only, and the live ids before them go to a hash map:
//! the map stays about the size of the live items.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// Segment k holds `first_segment << k` slots up to `max_segment`, and
/// each segment after those holds `max_segment` slots.
const first_segment: usize = 8;
const max_segment: usize = 1024;
/// The doubling segments: 8 to 1,024 slots, 2,040 in all.
const doubling = std.math.log2_int(usize, max_segment / first_segment) + 1;
const doubling_slots = first_segment * ((1 << doubling) - 1);

fn segmentSize(k: usize) usize {
    return if (k < doubling) first_segment << @intCast(k) else max_segment;
}

/// The first slot of segment k.
fn segmentStart(k: usize) usize {
    if (k < doubling) return first_segment * ((@as(usize, 1) << @intCast(k)) - 1);
    return doubling_slots + (k - doubling) * max_segment;
}

pub fn Store(comptime Item: type) type {
    return struct {
        const Self = @This();

        segments: std.ArrayListUnmanaged([*]Item) = .empty,
        /// The segments in the order of their addresses, for `slotOf`.
        by_addr: std.ArrayListUnmanaged(u32) = .empty,
        count: u32 = 0,
        free_slots: std.ArrayListUnmanaged(u32) = .empty,
        /// The slot of each id from `first_id`, plus 1; 0 for none.
        by_id: std.ArrayListUnmanaged(u32) = .empty,
        first_id: u32 = 1,
        /// The slot of each live id before `first_id`.
        old_ids: std.AutoHashMapUnmanaged(u32, u32) = .empty,
        /// The count of the ids with an item.
        live: u32 = 0,

        /// A slot with `item` in it. The caller then maps its id with
        /// `bind`.
        pub fn add(s: *Self, gpa: std.mem.Allocator, item: Item) !*Item {
            const slot: u32 = if (s.free_slots.pop()) |k| k else blk: {
                const k = s.count;
                if (segmentOf(k)[0] == s.segments.items.len) {
                    const n = s.segments.items.len;
                    const seg = try gpa.alloc(Item, segmentSize(n));
                    s.segments.ensureUnusedCapacity(gpa, 1) catch |e| {
                        gpa.free(seg);
                        return e;
                    };
                    s.by_addr.ensureUnusedCapacity(gpa, 1) catch |e| {
                        gpa.free(seg);
                        return e;
                    };
                    s.segments.appendAssumeCapacity(seg.ptr);
                    var pos: usize = s.by_addr.items.len;
                    while (pos > 0 and @intFromPtr(s.segments.items[s.by_addr.items[pos - 1]]) > @intFromPtr(seg.ptr)) pos -= 1;
                    s.by_addr.insertAssumeCapacity(pos, @intCast(n));
                }
                s.count += 1;
                break :blk k;
            };
            const p = s.at(slot);
            p.* = item;
            return p;
        }

        /// Maps the id of `item` to its slot.
        pub fn bind(s: *Self, gpa: std.mem.Allocator, item: *const Item) !void {
            // An old id that comes back (an undo of a delete).
            if (item.id < s.first_id) {
                try s.old_ids.put(gpa, item.id, s.slotOf(item));
                s.live += 1;
                return;
            }
            const i = item.id - s.first_id;
            if (i >= s.by_id.items.len) try s.by_id.appendNTimes(gpa, 0, i + 1 - s.by_id.items.len);
            s.by_id.items[i] = s.slotOf(item) + 1;
            s.live += 1;
        }

        /// The item of `id`, or null.
        pub fn get(s: *const Self, id: u32) ?*Item {
            if (id < s.first_id) return if (s.old_ids.get(id)) |k| s.at(k) else null;
            const i = id - s.first_id;
            if (i >= s.by_id.items.len) return null;
            const k = s.by_id.items[i];
            if (k == 0) return null;
            return s.at(k - 1);
        }

        /// The segment of a slot and the index in it.
        fn segmentOf(slot: u32) [2]usize {
            if (slot >= doubling_slots) {
                const n = slot - doubling_slots;
                return .{ doubling + n / max_segment, n % max_segment };
            }
            const k = std.math.log2_int(usize, slot / first_segment + 1);
            const start = first_segment * ((@as(usize, 1) << @intCast(k)) - 1);
            return .{ k, slot - start };
        }

        /// The slot of an item of the store, from its address: the last
        /// segment that starts at or before it, by a binary search.
        pub fn slotOf(s: *const Self, item: *const Item) u32 {
            const addr = @intFromPtr(item);
            var lo: usize = 0;
            var hi: usize = s.by_addr.items.len;
            while (hi - lo > 1) {
                const mid = (lo + hi) / 2;
                if (@intFromPtr(s.segments.items[s.by_addr.items[mid]]) <= addr) lo = mid else hi = mid;
            }
            const k = s.by_addr.items[lo];
            const i = (addr - @intFromPtr(s.segments.items[k])) / @sizeOf(Item);
            std.debug.assert(i < segmentSize(k));
            return @intCast(segmentStart(k) + i);
        }

        fn at(s: *const Self, slot: u32) *Item {
            const so = segmentOf(slot);
            return &s.segments.items[so[0]][so[1]];
        }

        /// Frees the slot of `item` and its id. The caller frees the data
        /// of the item first.
        pub fn remove(s: *Self, gpa: std.mem.Allocator, item: *Item) void {
            const slot = s.slotOf(item);
            if (item.id >= s.first_id) {
                const i = item.id - s.first_id;
                if (i < s.by_id.items.len and s.by_id.items[i] == slot + 1) {
                    s.by_id.items[i] = 0;
                    s.live -= 1;
                }
            } else if (s.old_ids.remove(item.id)) s.live -= 1;
            s.shrinkIds(gpa);
            // With no room on the free list the slot stays unused.
            s.free_slots.append(gpa, slot) catch {};
        }

        /// Keeps the array of ids about the size of the live ids: when it
        /// has more than 4 entries for each live id, the array starts at
        /// the id that leaves it 2 entries for each live id, and the live
        /// ids before that go to `old_ids`. A canvas that deletes all its
        /// items and makes new ones at each frame then keeps a small array,
        /// also with an old item that stays.
        fn shrinkIds(s: *Self, gpa: std.mem.Allocator) void {
            const n = s.by_id.items.len;
            if (n < 1024 or n / 4 < s.live) return;
            const keep = @min(n, 2 * @as(usize, s.live) + 64);
            const cut = n - keep;
            var moving: u32 = 0;
            for (s.by_id.items[0..cut]) |k| moving += @intFromBool(k != 0);
            // With no memory for the map, the array stays as it is.
            s.old_ids.ensureUnusedCapacity(gpa, moving) catch return;
            for (s.by_id.items[0..cut], 0..) |k, i| if (k != 0) {
                s.old_ids.putAssumeCapacityNoClobber(s.first_id + @as(u32, @intCast(i)), k - 1);
            };
            std.mem.copyForwards(u32, s.by_id.items[0..keep], s.by_id.items[cut..]);
            s.by_id.shrinkAndFree(gpa, keep);
            s.first_id += @intCast(cut);
        }

        pub fn deinit(s: *Self, gpa: std.mem.Allocator) void {
            s.old_ids.deinit(gpa);
            for (s.segments.items, 0..) |seg, k| gpa.free(seg[0..segmentSize(k)]);
            s.segments.deinit(gpa);
            s.by_addr.deinit(gpa);
            s.free_slots.deinit(gpa);
            s.by_id.deinit(gpa);
        }
    };
}

test "store: slots stay in place, ids map to slots, and a delete frees its slot" {
    const T = struct { id: u32, v: u64 = 0 };
    const gpa = std.testing.allocator;
    var s: Store(T) = .{};
    defer s.deinit(gpa);
    var ptrs: [5000]*T = undefined;
    for (&ptrs, 0..) |*p, i| {
        p.* = try s.add(gpa, .{ .id = @intCast(i + 1), .v = i });
        try s.bind(gpa, p.*);
    }
    // The pointers stay good as the array grows.
    for (ptrs, 0..) |p, i| try std.testing.expectEqual(@as(u64, i), p.v);
    try std.testing.expectEqual(ptrs[41], s.get(42).?);
    try std.testing.expectEqual(@as(?*T, null), s.get(0));
    try std.testing.expectEqual(@as(?*T, null), s.get(5001));
    s.remove(gpa, ptrs[41]);
    try std.testing.expectEqual(@as(?*T, null), s.get(42));
    // The next item takes the free slot, with a new id.
    const n = try s.add(gpa, .{ .id = 5001 });
    try s.bind(gpa, n);
    try std.testing.expectEqual(ptrs[41], n);
    try std.testing.expectEqual(n, s.get(5001).?);
    try std.testing.expectEqual(@as(?*T, null), s.get(42));
}

test "store: the map of ids stays small when items come and go" {
    const T = struct { id: u32 };
    const gpa = std.testing.allocator;
    var s: Store(T) = .{};
    defer s.deinit(gpa);
    // An old item that stays, and 100 frames of 1,000 new items each.
    const old = try s.add(gpa, .{ .id = 1 });
    try s.bind(gpa, old);
    var id: u32 = 2;
    var frame: [1000]*T = undefined;
    for (0..100) |_| {
        for (&frame) |*p| {
            p.* = try s.add(gpa, .{ .id = id });
            try s.bind(gpa, p.*);
            id += 1;
        }
        for (frame) |p| s.remove(gpa, p);
    }
    try std.testing.expect(s.by_id.items.len < 4 * 1000 + 1024);
    try std.testing.expectEqual(old, s.get(1).?);
    try std.testing.expectEqual(@as(u32, 1), s.live);
    // The ids of the last frame are gone, and a new one maps.
    try std.testing.expectEqual(@as(?*T, null), s.get(id - 1));
    const n = try s.add(gpa, .{ .id = id });
    try s.bind(gpa, n);
    try std.testing.expectEqual(n, s.get(id).?);
}
