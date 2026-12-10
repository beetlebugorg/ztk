//! The tag index of a canvas (ticket A7 of docs/dev/canvas-scene.md,
//! ztk#1237).
//!
//! The index maps each tag to the set of the items that have it. A set is
//! an array hash map of item pointers, so an add and a remove cost O(1),
//! and the index keeps its own copy of each tag text. A tag with no item
//! leaves the index.
//!
//! `setTags` of `create.zig` calls `change` with the old and the new tag
//! list of an item, and the delete of an item calls `change` with no new
//! list. A search for one tag (`withtag TAG`) reads the set of the tag. A
//! tag expression reads the set of a tag that each match must have: the
//! `required` tag of the program, the one with the smallest set. The
//! search then tests each item of that set and sorts the result by the
//! display order (`search.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tags_mod = @import("tags.zig");

pub fn TagIndex(comptime Item: type) type {
    return struct {
        const Self = @This();
        pub const Set = std.AutoArrayHashMapUnmanaged(*Item, void);

        map: std.StringHashMapUnmanaged(Set) = .empty,

        /// The items with tag `t`, or null for none.
        pub fn get(x: *const Self, t: []const u8) ?*const Set {
            return x.map.getPtr(t);
        }

        /// The count of items with tag `t`.
        pub fn countOf(x: *const Self, t: []const u8) usize {
            return if (x.map.getPtr(t)) |s| s.count() else 0;
        }

        /// Moves `item` from the tags of `old` to the tags of `new`. On an
        /// error, the index is as before.
        pub fn change(x: *Self, gpa: std.mem.Allocator, item: *Item, old: []const []const u8, new: []const []const u8) !void {
            var added: usize = 0;
            errdefer for (new[0..added]) |t| if (!has(old, t)) x.drop(gpa, t, item);
            for (new) |t| {
                if (!has(old, t)) try x.add(gpa, t, item);
                added += 1;
            }
            for (old) |t| if (!has(new, t)) x.drop(gpa, t, item);
        }

        /// Takes `item` out of the sets of the tags of `old`.
        pub fn removeItem(x: *Self, gpa: std.mem.Allocator, item: *Item, old: []const []const u8) void {
            for (old) |t| x.drop(gpa, t, item);
        }

        fn has(list: []const []const u8, t: []const u8) bool {
            for (list) |s| if (std.mem.eql(u8, s, t)) return true;
            return false;
        }

        fn add(x: *Self, gpa: std.mem.Allocator, t: []const u8, item: *Item) !void {
            const g = try x.map.getOrPut(gpa, t);
            if (!g.found_existing) {
                const key = gpa.dupe(u8, t) catch |e| {
                    x.map.removeByPtr(g.key_ptr);
                    return e;
                };
                g.key_ptr.* = key;
                g.value_ptr.* = .empty;
            }
            g.value_ptr.put(gpa, item, {}) catch |e| {
                if (g.value_ptr.count() == 0) x.removeTag(gpa, t);
                return e;
            };
        }

        fn drop(x: *Self, gpa: std.mem.Allocator, t: []const u8, item: *Item) void {
            const s = x.map.getPtr(t) orelse return;
            _ = s.swapRemove(item);
            if (s.count() == 0) x.removeTag(gpa, t);
        }

        fn removeTag(x: *Self, gpa: std.mem.Allocator, t: []const u8) void {
            const kv = x.map.fetchRemove(t) orelse return;
            var s = kv.value;
            s.deinit(gpa);
            gpa.free(kv.key);
        }

        /// The count of tags in the index.
        pub fn tagCount(x: *const Self) usize {
            return x.map.count();
        }

        pub fn deinit(x: *Self, gpa: std.mem.Allocator) void {
            var i = x.map.iterator();
            while (i.next()) |e| {
                e.value_ptr.deinit(gpa);
                gpa.free(e.key_ptr.*);
            }
            x.map.deinit(gpa);
        }

        /// A tag that each item that matches the program `prog` has, with
        /// the fewest items in the index; null when no tag is required (an
        /// `||`, `^`, or `!` at the top). `all` and `current` are no
        /// tag of the index.
        pub fn required(x: *const Self, prog: []const tags_mod.Op) ?[]const u8 {
            var stack: [64]?[]const u8 = undefined;
            var n: usize = 0;
            for (prog) |op| switch (op) {
                .tag => |t| {
                    if (n == stack.len) return null;
                    const plain = !std.mem.eql(u8, t, "all") and !std.mem.eql(u8, t, "current");
                    stack[n] = if (plain) t else null;
                    n += 1;
                },
                .not => {
                    if (n < 1) return null;
                    stack[n - 1] = null;
                },
                else => {
                    if (n < 2) return null;
                    const b = stack[n - 1];
                    const a = stack[n - 2];
                    n -= 1;
                    stack[n - 1] = if (op == .@"and") x.smaller(a, b) else null;
                },
            };
            return if (n == 1) stack[0] else null;
        }

        fn smaller(x: *const Self, a: ?[]const u8, b: ?[]const u8) ?[]const u8 {
            const p = a orelse return b;
            const q = b orelse return a;
            return if (x.countOf(q) < x.countOf(p)) q else p;
        }
    };
}

const testing = std.testing;

test "tagindex: change keeps a set of items for each tag" {
    const gpa = testing.allocator;
    const It = struct { n: u32 };
    var a: It = .{ .n = 1 };
    var b: It = .{ .n = 2 };
    var x: TagIndex(It) = .{};
    defer x.deinit(gpa);
    try x.change(gpa, &a, &.{}, &.{ "red", "node" });
    try x.change(gpa, &b, &.{}, &.{"red"});
    try testing.expectEqual(@as(usize, 2), x.countOf("red"));
    try testing.expectEqual(@as(usize, 1), x.countOf("node"));
    try x.change(gpa, &a, &.{ "red", "node" }, &.{ "node", "blue" });
    try testing.expectEqual(@as(usize, 1), x.countOf("red"));
    try testing.expect(x.get("red").?.contains(&b));
    try testing.expectEqual(@as(usize, 3), x.tagCount());
    x.removeItem(gpa, &a, &.{ "node", "blue" });
    try x.change(gpa, &b, &.{"red"}, &.{});
    try testing.expectEqual(@as(usize, 0), x.tagCount());
}

test "tagindex: an error leaves the index as before" {
    const It = struct { n: u32 };
    var a: It = .{ .n = 1 };
    var fail_at: usize = 0;
    while (fail_at < 20) : (fail_at += 1) {
        var fa = testing.FailingAllocator.init(testing.allocator, .{ .fail_index = fail_at });
        const gpa = fa.allocator();
        var x: TagIndex(It) = .{};
        defer x.deinit(gpa);
        x.change(gpa, &a, &.{}, &.{ "p", "q", "r" }) catch {
            try testing.expectEqual(@as(usize, 0), x.tagCount());
            continue;
        };
        try testing.expectEqual(@as(usize, 3), x.tagCount());
    }
}

test "tagindex: required picks the smallest tag under &&" {
    const gpa = testing.allocator;
    const It = struct { n: u32 };
    var a: It = .{ .n = 1 };
    var b: It = .{ .n = 2 };
    var x: TagIndex(It) = .{};
    defer x.deinit(gpa);
    try x.change(gpa, &a, &.{}, &.{ "big", "small" });
    try x.change(gpa, &b, &.{}, &.{"big"});
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const ar = arena.allocator();
    const q1 = try tags_mod.parse(ar, "big&&small");
    try testing.expectEqualStrings("small", x.required(q1.expr).?);
    const q2 = try tags_mod.parse(ar, "big&&!small");
    try testing.expectEqualStrings("big", x.required(q2.expr).?);
    const q3 = try tags_mod.parse(ar, "big||small");
    try testing.expectEqual(@as(?[]const u8, null), x.required(q3.expr));
    const q4 = try tags_mod.parse(ar, "(big&&small)||small");
    try testing.expectEqual(@as(?[]const u8, null), x.required(q4.expr));
}
