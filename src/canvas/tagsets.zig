//! The tag lists of the items of a canvas (ztk#1351), shared by the items
//! with the same tags in the same order.
//!
//! A tag set has the names of its tags, a hash of them, and a count of its
//! items. The table of a canvas holds each set once. An item points to its
//! set, or has null for no tag. A change of the tags of an item (`-tags`,
//! `addtag`, `dtag`) makes the new list, takes its set from the table
//! (`intern`), and releases the old one. A set goes away with its last
//! item. So an item costs one pointer for its tags, and a canvas of many
//! items with the same tags keeps their names once.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const TagSet = struct {
    names: [][]u8,
    refs: u32 = 1,
    hash: u64,

    fn hashOf(names: []const []const u8) u64 {
        var h = std.hash.Wyhash.init(0);
        for (names) |n| {
            h.update(std.mem.asBytes(&n.len));
            h.update(n);
        }
        return h.final();
    }

    fn equal(a: []const []const u8, b: []const []const u8) bool {
        if (a.len != b.len) return false;
        for (a, b) |x, y| if (!std.mem.eql(u8, x, y)) return false;
        return true;
    }
};

const Ctx = struct {
    pub fn hash(_: Ctx, s: *TagSet) u64 {
        return s.hash;
    }
    pub fn eql(_: Ctx, a: *TagSet, b: *TagSet) bool {
        return a == b;
    }
};

/// Finds a set by its names, with no set to allocate.
const Lookup = struct {
    h: u64,
    pub fn hash(c: Lookup, _: []const []const u8) u64 {
        return c.h;
    }
    pub fn eql(_: Lookup, a: []const []const u8, b: *TagSet) bool {
        return TagSet.equal(a, b.names);
    }
};

pub const Table = struct {
    map: std.HashMapUnmanaged(*TagSet, void, Ctx, 80) = .empty,

    /// The set of `names`, with one more item: the set of the table, or a
    /// new one. Null for no name.
    pub fn intern(tab: *Table, gpa: std.mem.Allocator, names: []const []const u8) !?*TagSet {
        if (names.len == 0) return null;
        const h = TagSet.hashOf(names);
        const look: Lookup = .{ .h = h };
        if (tab.map.getKeyAdapted(names, look)) |s| {
            s.refs += 1;
            return s;
        }
        const own = try gpa.alloc([]u8, names.len);
        var done: usize = 0;
        errdefer {
            for (own[0..done]) |n| gpa.free(n);
            gpa.free(own);
        }
        for (names, own) |n, *o| {
            o.* = try gpa.dupe(u8, n);
            done += 1;
        }
        const s = try gpa.create(TagSet);
        errdefer gpa.destroy(s);
        s.* = .{ .names = own, .hash = h };
        try tab.map.putNoClobber(gpa, s, {});
        return s;
    }

    /// Drops one item of `s`, and frees `s` with its last item.
    pub fn release(tab: *Table, gpa: std.mem.Allocator, s: ?*TagSet) void {
        const set = s orelse return;
        set.refs -= 1;
        if (set.refs > 0) return;
        _ = tab.map.remove(set);
        for (set.names) |n| gpa.free(n);
        gpa.free(set.names);
        gpa.destroy(set);
    }

    pub fn count(tab: *const Table) usize {
        return tab.map.count();
    }

    /// Frees the table. Each item releases its set first.
    pub fn deinit(tab: *Table, gpa: std.mem.Allocator) void {
        tab.map.deinit(gpa);
    }
};

/// The names of a set, or none.
pub fn namesOf(s: ?*const TagSet) []const []const u8 {
    return if (s) |set| set.names else &.{};
}

test "tagsets: equal lists share one set, and a set goes with its last item" {
    const gpa = std.testing.allocator;
    var tab: Table = .{};
    defer tab.deinit(gpa);
    try std.testing.expectEqual(@as(?*TagSet, null), try tab.intern(gpa, &.{}));
    const a = try tab.intern(gpa, &.{ "node", "red" });
    const b = try tab.intern(gpa, &.{ "node", "red" });
    const c = try tab.intern(gpa, &.{ "red", "node" });
    try std.testing.expectEqual(a, b);
    try std.testing.expect(a != c);
    try std.testing.expectEqual(@as(usize, 2), tab.count());
    try std.testing.expectEqualStrings("red", namesOf(a)[1]);
    tab.release(gpa, a);
    tab.release(gpa, b);
    tab.release(gpa, c);
    tab.release(gpa, null);
    try std.testing.expectEqual(@as(usize, 0), tab.count());
}
