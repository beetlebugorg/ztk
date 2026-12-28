//! `stable`: a stable sort for the lists of ztk, with one copy of the
//! machine code for each size of an item.
//!
//! `std.mem.sort` makes a copy of about 10 KB for each type and each
//! compare function, and ztk had 2 MB of them (ztk#2565). Here a call adds
//! only a small function that compares two items. A compare through a
//! pointer costs a little more, and a loop that sorts a short list for each
//! row of pixels shows it: that one uses `short`.
//!
//! No allocation, and at most n * log(n) * log(n) steps, for any order.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// Sorts `items`. Two items of which neither is less keep their order.
/// The parameters are those of `std.mem.sort`.
pub fn stable(comptime T: type, items: []T, context: anytype, comptime lessThan: fn (@TypeOf(context), T, T) bool) void {
    if (@sizeOf(T) == 0 or items.len < 2) return;
    const Context = @TypeOf(context);
    const compare = struct {
        fn less(c: *const anyopaque, a: *const anyopaque, b: *const anyopaque) bool {
            const ctx: Context = if (@sizeOf(Context) == 0) undefined else @as(*const Context, @ptrCast(@alignCast(c))).*;
            return lessThan(ctx, @as(*const T, @ptrCast(@alignCast(a))).*, @as(*const T, @ptrCast(@alignCast(b))).*);
        }
    };
    const Item = extern struct { bytes: [@sizeOf(T)]u8 align(@alignOf(T)) };
    const S = Sorter(Item);
    (S{ .context = @ptrCast(&context), .less = &compare.less }).sort(@as([*]Item, @ptrCast(items.ptr))[0..items.len]);
}

/// The same for a loop that sorts a short list again and again, such as the
/// crossings of a path with one row of pixels. A list of up to 16 items gets
/// an insertion sort with its compare inside, about 200 bytes of code.
pub fn short(comptime T: type, items: []T, context: anytype, comptime lessThan: fn (@TypeOf(context), T, T) bool) void {
    if (items.len > 16) return stable(T, items, context, lessThan);
    std.sort.insertion(T, items, context, lessThan);
}

/// The sort of items of one size. `Item` has no meaning of its own, so all
/// types of this size and alignment share the code.
fn Sorter(comptime Item: type) type {
    return struct {
        context: *const anyopaque,
        less: *const fn (*const anyopaque, *const anyopaque, *const anyopaque) bool,

        const Self = @This();
        /// The items that an insertion sort takes at once.
        const small = 12;
        /// The items that fit into the space for a merge.
        const room = @max(8, 2048 / @sizeOf(Item));

        noinline fn sort(s: Self, items: []Item) void {
            var at: usize = 0;
            while (at < items.len) : (at += small) s.insertion(items[at..@min(at + small, items.len)]);
            var width: usize = small;
            while (width < items.len) : (width *|= 2) {
                at = 0;
                while (items.len - at > width) {
                    const end = at + @min(width *| 2, items.len - at);
                    s.merge(items[at..end], width);
                    at = end;
                }
            }
        }

        fn insertion(s: Self, items: []Item) void {
            for (1..items.len) |i| {
                const item = items[i];
                var k = i;
                while (k > 0 and s.less(s.context, &item, &items[k - 1])) : (k -= 1) items[k] = items[k - 1];
                items[k] = item;
            }
        }

        /// Merges two sorted parts, items[0..mid] and items[mid..].
        noinline fn merge(s: Self, all: []Item, first: usize) void {
            var items = all;
            var mid = first;
            while (mid > 0 and mid < items.len) {
                // The parts are in order already: a sorted list costs one
                // compare here.
                if (!s.less(s.context, &items[mid], &items[mid - 1])) return;
                if (@min(mid, items.len - mid) <= room) return s.mergeInRoom(items, mid);
                // No space: cut the longer part in its middle, and the
                // other one at the same item. The two inner pieces change
                // places, and then each half is a merge of its own.
                var left: usize = undefined;
                var right: usize = undefined;
                if (mid >= items.len - mid) {
                    left = mid / 2;
                    right = mid + s.before(items[mid..], &items[left], false);
                } else {
                    right = mid + (items.len - mid) / 2;
                    left = s.before(items[0..mid], &items[right], true);
                }
                std.mem.rotate(Item, items[left..right], mid - left);
                const cut = left + (right - mid);
                s.merge(items[0..cut], left);
                items = items[cut..];
                mid = right - cut;
            }
        }

        /// The number of items of the sorted list that come before `item`:
        /// those that are less, and with `equal` also those of the same rank.
        fn before(s: Self, items: []const Item, item: *const Item, equal: bool) usize {
            var lo: usize = 0;
            var hi = items.len;
            while (lo < hi) {
                const k = lo + (hi - lo) / 2;
                const is_before = if (equal) !s.less(s.context, item, &items[k]) else s.less(s.context, &items[k], item);
                if (is_before) lo = k + 1 else hi = k;
            }
            return lo;
        }

        noinline fn mergeInRoom(s: Self, items: []Item, mid: usize) void {
            var space: [room]Item = undefined;
            if (mid <= items.len - mid) {
                const kept = space[0..mid];
                @memcpy(kept, items[0..mid]);
                var a: usize = 0;
                var b = mid;
                var to: usize = 0;
                while (a < kept.len) : (to += 1) {
                    if (b < items.len and s.less(s.context, &items[b], &kept[a])) {
                        items[to] = items[b];
                        b += 1;
                    } else {
                        items[to] = kept[a];
                        a += 1;
                    }
                }
            } else {
                const kept = space[0 .. items.len - mid];
                @memcpy(kept, items[mid..]);
                var a = mid;
                var b = kept.len;
                var to = items.len;
                while (b > 0) {
                    to -= 1;
                    if (a > 0 and s.less(s.context, &kept[b - 1], &items[a - 1])) {
                        a -= 1;
                        items[to] = items[a];
                    } else {
                        b -= 1;
                        items[to] = kept[b];
                    }
                }
            }
        }
    };
}

const testing = std.testing;

test "sort: the same order as std.mem.sort, for each length and many equal items" {
    var prng = std.Random.DefaultPrng.init(2565);
    const r = prng.random();
    inline for (.{ 0, 5, 300 }) |more| {
        const T = struct {
            key: u32,
            place: u32,
            more: [more]u8 = @splat(7),
            fn less(up: bool, a: @This(), b: @This()) bool {
                return if (up) a.key < b.key else a.key > b.key;
            }
        };
        for (0..240) |round| {
            const len = if (round < 60) round else r.uintLessThan(usize, if (more == 300) 700 else 5000);
            const keys: u32 = if (round % 3 == 0) 4 else if (round % 3 == 1) 100 else 1 << 30;
            const got = try testing.allocator.alloc(T, len);
            defer testing.allocator.free(got);
            for (got, 0..) |*v, i| v.* = .{ .key = switch (round % 5) {
                0 => @intCast(i),
                1 => @intCast(len - i),
                else => r.uintLessThan(u32, keys),
            }, .place = @intCast(i) };
            const want = try testing.allocator.dupe(T, got);
            defer testing.allocator.free(want);
            if (round % 7 == 0) short(T, got, round % 2 == 0, T.less) else stable(T, got, round % 2 == 0, T.less);
            std.mem.sort(T, want, round % 2 == 0, T.less);
            for (want, got) |w, g| try testing.expectEqualDeep(w, g);
        }
    }
}

test "sort: slices, a context with no size, and a compare with no order (NaN)" {
    var names = [_][]const u8{ "pear", "fig", "apple", "fig" };
    stable([]const u8, &names, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);
    try testing.expectEqualDeep(&[_][]const u8{ "apple", "fig", "fig", "pear" }, &names);
    // No order is right with a NaN. Each number stays in the list.
    var numbers: [3000]f64 = undefined;
    for (&numbers, 0..) |*n, i| n.* = if (i % 7 == 0) std.math.nan(f64) else @floatFromInt((i * 7919) % 3001);
    stable(f64, &numbers, {}, std.sort.asc(f64));
    var nans: usize = 0;
    for (numbers) |n| nans += @intFromBool(std.math.isNan(n));
    try testing.expectEqual(@as(usize, 429), nans);
    var none: [3]void = @splat({});
    stable(void, &none, {}, struct {
        fn less(_: void, _: void, _: void) bool {
            return false;
        }
    }.less);
}
