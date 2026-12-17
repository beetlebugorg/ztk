//! The styles of the items of a canvas (ticket A5 of
//! docs/dev/canvas-scene.md): the option texts of an item and their parse
//! (`items.Attr`), shared by the items with equal options.
//!
//! A style has the type of its items, the scaling of its parse, the text
//! of each option (null for the default), the parse, and a count of its
//! items. The table of a canvas holds each shared style once, by a hash of
//! the type, the scaling, and the texts. An item points to its style.
//!
//! A change of an option makes a private copy of the style of the item
//! (`own`), when the item shares it, and changes the copy. After the parse
//! of the copy, `intern` gives the shared style with the same texts and
//! frees the copy, or puts the copy in the table. So items with equal
//! options cost one pointer each for them, and a style goes away with its
//! last item.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const items = @import("items.zig");

pub const Style = struct {
    type: items.Type,
    scaling: f64,
    /// The text of each option of the type, null for the default.
    vals: []?[]u8,
    attr: items.Attr = .{},
    /// True when the fill or the outline is the default color of the
    /// theme: the paint takes the color of the theme of the canvas.
    fill_theme: bool = false,
    outline_theme: bool = false,
    /// The items with this style.
    refs: u32 = 1,
    /// True for a style in the table; false for the private copy of one
    /// item.
    interned: bool = false,
    hash: u64 = 0,

    /// The hash of the type, the scaling, and the texts.
    pub fn contentHash(s: *const Style) u64 {
        var h = std.hash.Wyhash.init(0);
        h.update(std.mem.asBytes(&s.type));
        h.update(std.mem.asBytes(&s.scaling));
        for (s.vals) |v| {
            if (v) |t| {
                h.update(&.{1});
                h.update(std.mem.asBytes(&t.len));
                h.update(t);
            } else h.update(&.{0});
        }
        return h.final();
    }

    fn equal(a: *const Style, b: *const Style) bool {
        if (a.type != b.type or a.scaling != b.scaling or a.vals.len != b.vals.len) return false;
        for (a.vals, b.vals) |x, y| {
            if ((x == null) != (y == null)) return false;
            if (x) |t| if (!std.mem.eql(u8, t, y.?)) return false;
        }
        return true;
    }
};

const Ctx = struct {
    pub fn hash(_: Ctx, s: *Style) u64 {
        return s.hash;
    }
    pub fn eql(_: Ctx, a: *Style, b: *Style) bool {
        return a.hash == b.hash and a.equal(b);
    }
};

pub const Table = struct {
    map: std.HashMapUnmanaged(*Style, void, Ctx, 80) = .empty,

    /// A new private style of `t` with each option at its default, or
    /// with a copy of the texts of `from`. The caller then parses it.
    pub fn draft(gpa: std.mem.Allocator, t: items.Type, scaling: f64, from: ?*const Style) !*Style {
        const n = items.optsOf(t).len;
        const vals = try gpa.alloc(?[]u8, n);
        @memset(vals, null);
        errdefer freeVals(gpa, vals);
        if (from) |f| for (vals, f.vals) |*d, v| {
            if (v) |text| d.* = try gpa.dupe(u8, text);
        };
        const s = try gpa.create(Style);
        s.* = .{ .type = t, .scaling = scaling, .vals = vals };
        return s;
    }

    /// The shared style with the texts of the private style `s`, which has
    /// its parse: an equal style of the table, and `s` is freed, or `s`,
    /// which goes in the table. With no memory for the table, `s` stays
    /// the private style of its item.
    pub fn intern(tab: *Table, gpa: std.mem.Allocator, s: *Style) *Style {
        std.debug.assert(!s.interned and s.refs == 1);
        s.hash = s.contentHash();
        const r = tab.map.getOrPut(gpa, s) catch return s;
        if (r.found_existing) {
            const shared = r.key_ptr.*;
            shared.refs += 1;
            destroy(gpa, s);
            return shared;
        }
        s.interned = true;
        return s;
    }

    /// Drops one item of `s`, and frees `s` with its last item.
    pub fn release(tab: *Table, gpa: std.mem.Allocator, s: *Style) void {
        s.refs -= 1;
        if (s.refs > 0) return;
        if (s.interned) _ = tab.map.remove(s);
        destroy(gpa, s);
    }

    /// The count of the shared styles.
    pub fn count(tab: *const Table) usize {
        return tab.map.count();
    }

    /// Frees the table. Each item releases its style first.
    pub fn deinit(tab: *Table, gpa: std.mem.Allocator) void {
        tab.map.deinit(gpa);
    }
};

fn freeVals(gpa: std.mem.Allocator, vals: []?[]u8) void {
    for (vals) |v| if (v) |t| gpa.free(t);
    gpa.free(vals);
}

fn destroy(gpa: std.mem.Allocator, s: *Style) void {
    freeVals(gpa, s.vals);
    gpa.destroy(s);
}

test "styles: equal texts share one style, and a style goes with its last item" {
    const gpa = std.testing.allocator;
    var tab: Table = .{};
    defer tab.deinit(gpa);
    const fill = for (items.optsOf(.rectangle), 0..) |o, i| {
        if (o.field == .fill) break i;
    } else unreachable;
    var a = try Table.draft(gpa, .rectangle, 1, null);
    a.vals[fill] = try gpa.dupe(u8, "red");
    a = tab.intern(gpa, a);
    var b = try Table.draft(gpa, .rectangle, 1, null);
    b.vals[fill] = try gpa.dupe(u8, "red");
    b = tab.intern(gpa, b);
    try std.testing.expectEqual(a, b);
    try std.testing.expectEqual(@as(u32, 2), a.refs);
    // Another text, type, or scaling is another style.
    var c = try Table.draft(gpa, .rectangle, 1, a);
    gpa.free(c.vals[fill].?);
    c.vals[fill] = try gpa.dupe(u8, "blue");
    c = tab.intern(gpa, c);
    const d = tab.intern(gpa, try Table.draft(gpa, .oval, 1, null));
    const e = tab.intern(gpa, try Table.draft(gpa, .rectangle, 2, null));
    try std.testing.expect(c != a and d != a and e != a);
    try std.testing.expectEqual(@as(usize, 4), tab.count());
    tab.release(gpa, a);
    try std.testing.expectEqual(@as(usize, 4), tab.count());
    tab.release(gpa, b);
    tab.release(gpa, c);
    tab.release(gpa, d);
    tab.release(gpa, e);
    try std.testing.expectEqual(@as(usize, 0), tab.count());
}
