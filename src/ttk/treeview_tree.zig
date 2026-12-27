//! The subcommands of `ttk::treeview` that Tk 9.1 adds or changes: the
//! walk of the tree (`after`, `before`, `range`, `size`, `visible`,
//! `depth`, `detached`, `identifier`, `haschildren`), the open and the
//! hidden state of a set of items (`expand`, `collapse`, `hide`,
//! `unhide`), `current`, the index forms of Tk 9.1, and the forms
//! `before ITEM` and `after ITEM` of `insert` and `move`.
//!
//! The walk is the order of the rows. `after` goes to the first child of
//! an open item, else to the next sibling of the item or of its nearest
//! ancestor that has one. `before` goes to the last row under the
//! previous sibling, else to the parent. A hidden item and the items
//! under it have no row: the walk skips them, unless `-hidden` asks for
//! them, and then it also goes under a closed item. `-norecurse` keeps
//! the walk to the siblings of the item. `range` walks forward from the
//! first item to the last one, and else backward.
//!
//! An index is `first`, `last`, `end`, `end-N`, `end+N`, `M+N`, `M-N`,
//! or a number. `last` is the index of the last child, and `end` is the
//! count of the children.
//!
//! `treeview.zig` calls `subcommand` first in Tcl 9 mode. A null result
//! sends the command on to the subcommands of Tk 8.6.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const ttk_style = @import("style.zig");
const tv = @import("treeview.zig");

const Widget = widget.Widget;
const Value = ztcl.Value;
const Item = tv.Item;
const Data = tv.Data;

const walk_flags = [_][]const u8{ "-hidden", "-nohidden", "-recurse", "-recursive", "-norecurse" };

pub const Walk = struct { hidden: bool = false, recurse: bool = true };

/// Reads the flags of a walk from `args`, which end before the items.
pub fn flags(it: *ztcl.Interp, args: []const Value, start: Walk) ztcl.Error!Walk {
    var f = start;
    for (args) |v| switch (try ttk_style.pick(it, try it.str(v), &walk_flags, "bad option")) {
        0 => f.hidden = true,
        1 => f.hidden = false,
        2, 3 => f.recurse = true,
        else => f.recurse = false,
    };
    return f;
}

pub fn usage(it: *ztcl.Interp, w: *Widget, name: []const u8, rest: []const u8) ztcl.Error {
    return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s}{s}{s}\"", .{ w.path, name, if (rest.len > 0) " " else "", rest });
}

fn str(it: *ztcl.Interp, item: ?*Item) ztcl.Error!Value {
    return if (item) |x| tv.idValue(it, x) else Value.empty;
}

// ---- The walk ----

/// The top of the chain of parents of an item: the root, or a detached item.
fn top(item: *Item) *Item {
    var x = item;
    while (x.parent) |p| x = p;
    return x;
}

pub fn isDetached(d: *const Data, item: *Item) bool {
    return top(item) != d.root;
}

fn usable(f: Walk, item: *const Item) bool {
    return f.hidden or !item.hidden;
}

/// True when the walk goes under the item.
fn goesUnder(f: Walk, item: *const Item) bool {
    return f.recurse and (item.open or f.hidden);
}

fn firstChild(f: Walk, item: *Item) ?*Item {
    for (item.children.items) |c| if (usable(f, c)) return c;
    return null;
}

fn lastChild(f: Walk, item: *Item) ?*Item {
    var k = item.children.items.len;
    while (k > 0) {
        k -= 1;
        const c = item.children.items[k];
        if (usable(f, c)) return c;
    }
    return null;
}

/// The next usable sibling of an item, or null.
fn nextSibling(f: Walk, item: *Item) ?*Item {
    const p = item.parent orelse return null;
    const at = std.mem.indexOfScalar(*Item, p.children.items, item).?;
    for (p.children.items[at + 1 ..]) |c| if (usable(f, c)) return c;
    return null;
}

fn prevSibling(f: Walk, item: *Item) ?*Item {
    const p = item.parent orelse return null;
    var k = std.mem.indexOfScalar(*Item, p.children.items, item).?;
    while (k > 0) {
        k -= 1;
        const c = p.children.items[k];
        if (usable(f, c)) return c;
    }
    return null;
}

pub fn after(d: *const Data, f: Walk, item: *Item) ?*Item {
    if (item == d.root or isDetached(d, item)) return null;
    if (goesUnder(f, item)) if (firstChild(f, item)) |c| return c;
    var x = item;
    while (true) {
        if (nextSibling(f, x)) |s| return s;
        if (!f.recurse) return null;
        const p = x.parent orelse return null;
        if (p == d.root) return null;
        x = p;
    }
}

pub fn before(d: *const Data, f: Walk, item: *Item) ?*Item {
    if (item == d.root or isDetached(d, item)) return null;
    if (prevSibling(f, item)) |s| {
        if (!f.recurse) return s;
        var x = s;
        while (goesUnder(f, x)) x = lastChild(f, x) orelse break;
        return x;
    }
    if (!f.recurse) return null;
    const p = item.parent.?;
    return if (p == d.root) null else p;
}

/// The items from `first` to `last` in the order of the rows, or
/// backward when `last` is above `first`.
pub fn rangeItems(d: *const Data, f: Walk, a: std.mem.Allocator, first: *Item, last: *Item) ![]*Item {
    if (first == d.root or last == d.root or isDetached(d, first)) return &.{};
    var fwd: std.ArrayList(*Item) = .empty;
    var x: ?*Item = first;
    while (x) |y| : (x = after(d, f, y)) {
        try fwd.append(a, y);
        if (y == last) return fwd.items;
    }
    var back: std.ArrayList(*Item) = .empty;
    x = first;
    while (x) |y| : (x = before(d, f, y)) {
        try back.append(a, y);
        if (y == last) return back.items;
    }
    return fwd.items;
}

fn count(f: Walk, item: *const Item) i64 {
    var n: i64 = 0;
    for (item.children.items) |c| {
        if (!usable(f, c)) continue;
        n += 1;
        if (goesUnder(f, c)) n += count(f, c);
    }
    return n;
}

/// The levels between the item and the root, or the top of a detached
/// item.
fn depth(d: *const Data, item: *const Item) i64 {
    var n: i64 = 0;
    var x = item;
    while (x != d.root) {
        x = x.parent orelse break;
        n += 1;
    }
    return n;
}

fn visible(d: *const Data, item: *Item) bool {
    if (item == d.root) return true;
    var x = item;
    while (x != d.root) {
        if (x.hidden) return false;
        const p = x.parent orelse return false;
        if (p != d.root and !p.open) return false;
        x = p;
    }
    return true;
}

// ---- The indexes ----

const index_words = "first, last, end, end-n, m+n, m-n, or an index number >= 0";

pub const Index = struct { k: i64, from_end: bool = false };

fn badIndex(it: *ztcl.Interp, t: []const u8) ztcl.Error {
    return it.fail("bad index \"{s}\": must be " ++ index_words, .{t});
}

fn int(t: []const u8) ?i64 {
    if (t.len == 0) return null;
    return std.fmt.parseInt(i64, t, 10) catch null;
}

/// An index of Tk 9.1 in a list of `n` children, with no bounds.
pub fn parseIndex(it: *ztcl.Interp, v: Value, n: usize) ztcl.Error!Index {
    const t = try it.str(v);
    const len: i64 = @intCast(n);
    const eq = std.mem.eql;
    if (eq(u8, t, "first")) return .{ .k = 0 };
    if (eq(u8, t, "last")) return .{ .k = len - 1 };
    if (eq(u8, t, "end")) return .{ .k = len, .from_end = true };
    if (int(t)) |k| return .{ .k = k };
    if (std.mem.startsWith(u8, t, "end") and t.len > 4 and (t[3] == '-' or t[3] == '+')) {
        const k = int(t[4..]) orelse return badIndex(it, t);
        return .{ .k = if (t[3] == '-') len - k else len + k, .from_end = true };
    }
    // M+N and M-N: the sign after the first digit.
    var i: usize = 1;
    while (i < t.len) : (i += 1) if (t[i] == '+' or t[i] == '-') {
        const m = int(t[0..i]) orelse break;
        const k = int(t[i + 1 ..]) orelse break;
        return .{ .k = if (t[i] == '-') m - k else m + k };
    };
    return badIndex(it, t);
}

/// An index of Tk 9.1 kept between 0 and `n`.
pub fn clampIndex(it: *ztcl.Interp, v: Value, n: usize) ztcl.Error!usize {
    const x = try parseIndex(it, v, n);
    return @intCast(std.math.clamp(x.k, 0, @as(i64, @intCast(n))));
}

// ---- The subcommands ----

pub fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value, name: []const u8) ztcl.Error!?Value {
    const d = tv.data(w);
    const a = it.alloc();
    const eq = std.mem.eql;
    const args = argv[2..];
    if (eq(u8, name, "expand") or eq(u8, name, "collapse") or eq(u8, name, "hide") or eq(u8, name, "unhide")) {
        if (args.len < 1 or args.len > 2) return usage(it, w, name, "?-recurse? items");
        const f = try flags(it, args[0 .. args.len - 1], .{ .recurse = false });
        // An empty list is the root item.
        const empty = (try it.str(args[args.len - 1])).len == 0;
        const list = if (empty) &[_]*Item{d.root} else try tv.findList(w, it, args[args.len - 1]);
        // `hide` and `unhide` leave the root item as it is.
        const with_root = name[0] == 'e' or name[0] == 'c';
        for (list) |item| setTree(w, item, name, f.recurse, with_root or item != d.root);
        tv.rowsChanged(w);
        return Value.empty;
    }
    if (eq(u8, name, "after") or eq(u8, name, "before")) {
        if (args.len < 1 or args.len > 3) return usage(it, w, name, "?-hidden? ?-norecurse? item");
        const f = try flags(it, args[0 .. args.len - 1], .{});
        const item = try tv.find(w, it, args[args.len - 1]);
        return try str(it, if (name[0] == 'a') after(d, f, item) else before(d, f, item));
    }
    if (eq(u8, name, "range")) {
        if (args.len < 2 or args.len > 4) return usage(it, w, name, "?-hidden? ?-norecurse? first last");
        const f = try flags(it, args[0 .. args.len - 2], .{});
        const first = try tv.find(w, it, args[args.len - 2]);
        const last = try tv.find(w, it, args[args.len - 1]);
        const items = try rangeItems(d, f, a, first, last);
        const out = try a.alloc(Value, items.len);
        for (items, out) |x, *o| o.* = try tv.idValue(it, x);
        return try ztcl.value.newList(a, out);
    }
    if (eq(u8, name, "size")) {
        if (args.len < 1 or args.len > 3) return usage(it, w, name, "?-hidden? ?-recurse? item");
        const f = try flags(it, args[0 .. args.len - 1], .{ .recurse = false });
        return .{ .int = count(f, try tv.find(w, it, args[args.len - 1])) };
    }
    if (eq(u8, name, "visible") or eq(u8, name, "depth") or eq(u8, name, "haschildren")) {
        if (args.len != 1) return usage(it, w, name, "item");
        const item = try tv.find(w, it, args[0]);
        return switch (name[0]) {
            'v' => .{ .int = @intFromBool(visible(d, item)) },
            'd' => .{ .int = depth(d, item) },
            else => .{ .int = @intFromBool(item.children.items.len > 0) },
        };
    }
    if (eq(u8, name, "detached")) {
        if (args.len > 1) return usage(it, w, name, "?-all|item?");
        const all = args.len == 1 and eq(u8, try it.str(args[0]), "-all");
        if (args.len == 1 and !all) return .{ .int = @intFromBool(isDetached(d, try tv.find(w, it, args[0]))) };
        var out: std.ArrayList(Value) = .empty;
        var iter = d.items.valueIterator();
        while (iter.next()) |p| {
            const item = p.*;
            if (item == d.root) continue;
            if (if (all) isDetached(d, item) else item.parent == null) try out.append(a, try tv.idValue(it, item));
        }
        return try ztcl.value.newList(a, out.items);
    }
    if (eq(u8, name, "identifier")) {
        if (args.len != 2) return usage(it, w, name, "item index");
        const item = try tv.find(w, it, args[0]);
        const n = item.children.items.len;
        const x = try parseIndex(it, args[1], n);
        if (n == 0) return Value.empty;
        // Here `end` is the last child.
        const k = if (x.from_end) x.k - 1 else x.k;
        return try tv.idValue(it, item.children.items[@intCast(std.math.clamp(k, 0, @as(i64, @intCast(n - 1))))]);
    }
    if (eq(u8, name, "index")) {
        if (args.len != 1 and args.len != 2) return usage(it, w, name, "item ?index?");
        const item = try tv.find(w, it, args[0]);
        if (args.len == 1) return null;
        const n = item.children.items.len;
        const x = try parseIndex(it, args[1], n);
        if (x.k < 0 or (x.from_end and x.k > n)) return Value.empty;
        return .{ .int = x.k };
    }
    if (eq(u8, name, "current")) {
        if (args.len != 0) return usage(it, w, name, "");
        const item = d.hover orelse return Value.empty;
        const k = d.hover_col orelse 0;
        const col: Value = if (k == 0) .{ .str = "#0" } else .{ .str = d.cols.items[k].id };
        return try ztcl.value.newList(a, &.{ try tv.idValue(it, item), col });
    }
    if (eq(u8, name, "insert")) {
        if (args.len < 2) return usage(it, w, name, "?parent index?|?before|after item? ?-id id? ?-option value ...?");
        const where = try it.str(args[0]);
        if (!eq(u8, where, "before") and !eq(u8, where, "after")) return null;
        const other = try tv.find(w, it, args[1]);
        const p = other.parent orelse return it.fail("cannot insert {s} detached item", .{where});
        if (isDetached(d, other)) return it.fail("cannot insert {s} detached item", .{where});
        const at = std.mem.indexOfScalar(*Item, p.children.items, other).? + @intFromBool(where[0] == 'a');
        const copy = try a.dupe(Value, argv);
        copy[2] = .{ .str = p.id };
        copy[3] = .{ .int = @intCast(at) };
        return try tv.insertItem(w, it, copy);
    }
    if (eq(u8, name, "move")) {
        if (args.len != 3) return usage(it, w, name, "item ?parent index?|?before|after otherItem?");
        const item = try tv.find(w, it, args[0]);
        if (item == d.root) return it.fail("cannot move root item", .{});
        const where = try it.str(args[1]);
        if (!eq(u8, where, "before") and !eq(u8, where, "after")) return null;
        const other = try tv.find(w, it, args[2]);
        if (other.parent == null or isDetached(d, other)) return it.fail("cannot move {s} detached item", .{where});
        const p = other.parent.?;
        if (tv.isAncestor(item, p)) return it.fail("Cannot insert {s} as descendant of {s}", .{ item.id, p.id });
        if (item == other) return Value.empty;
        tv.unlink(item);
        const at = std.mem.indexOfScalar(*Item, p.children.items, other).? + @intFromBool(where[0] == 'a');
        try tv.link(w.app.gpa, item, p, at);
        tv.rowsChanged(w);
        return Value.empty;
    }
    if (eq(u8, name, "set")) {
        if (args.len < 1 or (args.len > 2 and args.len % 2 == 0)) return usage(it, w, name, "item ?column? ?value? ?column value ...?");
        const item = try tv.find(w, it, args[0]);
        const vals = try tv.itemValues(it, item);
        const ncol = d.cols.items.len;
        const cell = struct {
            fn get(ip: *ztcl.Interp, x: *const Item, vs: []const Value, k: usize) ztcl.Error!Value {
                if (k == 0) return tv.itemText(ip, x);
                return if (k - 1 < vs.len) vs[k - 1] else Value.empty;
            }
        };
        if (args.len == 1) {
            var out: std.ArrayList(Value) = .empty;
            for (0..ncol) |k| try out.appendSlice(a, &.{ .{ .str = if (k == 0) "#0" else d.cols.items[k].id }, try cell.get(it, item, vals, k) });
            return try ztcl.value.newList(a, out.items);
        }
        if (args.len == 2) return try cell.get(it, item, vals, try tv.columnArg(w, it, args[1]));
        // Each column is checked before a change.
        const ks = try a.alloc(usize, (args.len - 1) / 2);
        for (ks, 0..) |*k, i| k.* = try tv.columnArg(w, it, args[1 + 2 * i]);
        var next: std.ArrayList(Value) = .empty;
        try next.appendSlice(a, vals);
        for (ks, 0..) |k, i| {
            const v = args[2 + 2 * i];
            if (k == 0) {
                tv.setKept(w.app.gpa, it, &item.text, &item.text_kinds, v, false) catch return error.OutOfMemory;
                continue;
            }
            while (next.items.len < k) try next.append(a, Value.empty);
            next.items[k - 1] = v;
        }
        tv.setKept(w.app.gpa, it, &item.values, &item.values_kinds, try ztcl.value.newList(a, next.items), true) catch return error.OutOfMemory;
        tv.rowsChanged(w);
        return Value.empty;
    }
    // The commands whose message of a wrong count of words differs.
    const Usage = struct { name: []const u8, min: usize, max: usize, rest: []const u8 };
    const usages = [_]Usage{
        .{ .name = "item", .min = 1, .max = std.math.maxInt(usize), .rest = "item ?-option? ?value? ?-option value ...?" },
        .{ .name = "delete", .min = 1, .max = 1, .rest = "items" },
        .{ .name = "detach", .min = 1, .max = 1, .rest = "items" },
        .{ .name = "see", .min = 1, .max = 2, .rest = "item ?column?" },
        .{ .name = "drag", .min = 2, .max = 2, .rest = "column xposition" },
        .{ .name = "drop", .min = 0, .max = 0, .rest = "" },
        .{ .name = "identify", .min = 3, .max = 3, .rest = "command x y" },
        .{ .name = "column", .min = 1, .max = std.math.maxInt(usize), .rest = "column ?-option? ?value? ?-option value ...?" },
        .{ .name = "heading", .min = 1, .max = std.math.maxInt(usize), .rest = "column ?-option? ?value? ?-option value ...?" },
    };
    for (usages) |u| if (eq(u8, u.name, name) and (args.len < u.min or args.len > u.max)) return usage(it, w, name, u.rest);
    return null;
}

/// Opens, closes, hides, or shows an item, and with `recurse` each item
/// under it.
fn setTree(w: *Widget, item: *Item, name: []const u8, recurse: bool, self: bool) void {
    if (self) switch (name[0]) {
        // `expand` opens only an item with children, as in Tk 9.1: a
        // leaf stays closed.
        'e' => if (item.children.items.len > 0) tv.setOpen(w, item, true),
        'c' => tv.setOpen(w, item, false),
        'h' => item.hidden = true,
        else => item.hidden = false,
    };
    if (recurse) for (item.children.items) |c| setTree(w, c, name, true, true);
}
