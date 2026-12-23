//! The selection subcommands of `ttk::treeview` in Tk 9.1: `selection`
//! with its operations `add`, `anchor`, `has`, `includes`, `present`,
//! `remove`, `set`, `size`, and `toggle`, the same operations of
//! `cellselection` for cells, and `cellfocus`.
//!
//! The item selection is the flag `sel` of each item. The cell selection
//! is a set of cells in `Data.cells`, apart from the item selection. A
//! cell is an item and a column, written as the list `{ITEM COLUMN}`; a
//! cell list is a list of cells, or one cell. `add`, `remove`, `set`, and
//! `toggle` take a list, or the flags of a walk and a first and a last
//! item or cell: the items are those of `range` (`treeview_tree.zig`),
//! with the hidden items and the children of closed items by default,
//! and the cells are those of each such item in the shown columns from
//! the column of the first cell to the column of the last.
//!
//! Each command that changes a selection sends one `<<TreeviewSelect>>`
//! at the tail of the event queue. A `set` with items or cells sends it
//! also when nothing changes. The list of the cell selection has the
//! order of the tree, and in an item the tree column first and then the
//! data columns in the order of `-columns`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const ttk_style = @import("style.zig");
const tv = @import("treeview.zig");
const tree9 = @import("treeview_tree.zig");

const Widget = widget.Widget;
const Value = ztcl.Value;
const Item = tv.Item;
const Cell = tv.Cell;

const ops = [_][]const u8{ "add", "anchor", "has", "includes", "present", "remove", "set", "size", "toggle" };
const Op = enum { add, anchor, has, includes, present, remove, set, size, toggle };

/// The default walk of a range: the hidden items and the children of a
/// closed item are in it.
const range_walk: tree9.Walk = .{ .hidden = true, .recurse = true };

fn opUsage(it: *ztcl.Interp, w: *Widget, cmd: []const u8, op: Op, cells: bool) ztcl.Error {
    const word = if (cells) "cells" else "items";
    const rest = switch (op) {
        .add, .remove, .set, .toggle => try std.fmt.allocPrint(it.alloc(), "{s} ?{s}?|?options first last?", .{ @tagName(op), word }),
        .anchor => try std.fmt.allocPrint(it.alloc(), "anchor ?{s}?", .{if (cells) "cell" else "item"}),
        .has, .includes => try std.fmt.allocPrint(it.alloc(), "{s} {s}", .{ @tagName(op), word }),
        .present, .size => @tagName(op),
    };
    return tree9.usage(it, w, cmd, rest);
}

/// Checks the count of words of an operation.
fn checkCount(it: *ztcl.Interp, w: *Widget, cmd: []const u8, op: Op, n: usize, cells: bool) ztcl.Error!void {
    const ok = switch (op) {
        .add, .remove, .set, .toggle => n >= 1 and n <= 4,
        .anchor => n <= 1,
        .has, .includes => n == 1,
        .present, .size => n == 0,
    };
    if (!ok) return opUsage(it, w, cmd, op, cells);
}

// ---- The item selection ----

pub fn selection(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = tv.data(w);
    const a = it.alloc();
    var all: std.ArrayList(Value) = .empty;
    try tv.selection(w, &all, d.root, a);
    if (argv.len == 2) return try ztcl.value.newList(a, all.items);
    const op: Op = @fromBackingInt(@intCast(try ttk_style.pick(it, try it.str(argv[2]), &ops, "bad operation")));
    const args = argv[3..];
    try checkCount(it, w, "selection", op, args.len, false);
    switch (op) {
        .present => return .{ .int = @intFromBool(all.items.len > 0) },
        .size => return .{ .int = @intCast(all.items.len) },
        .anchor => {
            if (args.len == 0) return if (d.anchor) |x| Value{ .str = x.id } else Value.empty;
            const t = try it.str(args[0]);
            // The items and the cells have one anchor, as in Tk 9.1.
            d.anchor = if (t.len == 0) null else try tv.find(w, it, args[0]);
            d.cell_anchor = null;
            return Value.empty;
        },
        .has, .includes => {
            const list = try tv.findList(w, it, args[0]);
            if (list.len == 0) return .{ .int = 0 };
            for (list) |x| if (!x.sel) return .{ .int = 0 };
            return .{ .int = 1 };
        },
        else => {},
    }
    const list = if (args.len == 1) try tv.findList(w, it, args[0]) else blk: {
        const f = try tree9.flags(it, args[0 .. args.len - 2], range_walk);
        const first = try tv.find(w, it, args[args.len - 2]);
        const last = try tv.find(w, it, args[args.len - 1]);
        if (first == d.root or last == d.root) return it.fail("cannot select root item", .{});
        break :blk try tree9.rangeItems(d, f, a, first, last);
    };
    switch (op) {
        .add => for (list) |x| tv.setSel(w, x, true),
        .remove => for (list) |x| tv.setSel(w, x, false),
        .toggle => for (list) |x| tv.setSel(w, x, !x.sel),
        .set => {
            if (list.len > 0) tv.queueSelect(w);
            var iter = d.items.valueIterator();
            while (iter.next()) |v| {
                if (!v.*.sel) continue;
                if (std.mem.indexOfScalar(*Item, list, v.*) == null) tv.setSel(w, v.*, false);
            }
            for (list) |x| tv.setSel(w, x, true);
        },
        else => unreachable,
    }
    tv.flushSelect(w);
    return Value.empty;
}

// ---- The cells ----

/// A cell `{ITEM COLUMN}`. The root item gives null.
fn parseCell(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!?Cell {
    const words = try it.list(v);
    if (words.len != 2) return it.failCode("TTK TREE CELL", "Cell id must be a list of two elements", .{});
    const item = try tv.find(w, it, words[0]);
    const col = try tv.columnArg(w, it, words[1]);
    if (item == tv.data(w).root) return null;
    return .{ .item = item, .col = col };
}

/// A cell, with the message `root` for the root item.
pub fn parseCellOr(w: *Widget, it: *ztcl.Interp, v: Value, root: []const u8) ztcl.Error!Cell {
    return try parseCell(w, it, v) orelse it.fail("{s}", .{root});
}

/// A list of cells, or one cell, with the message `root` for a cell of
/// the root item.
pub fn parseCellsOr(w: *Widget, it: *ztcl.Interp, v: Value, root: []const u8) ztcl.Error![]Cell {
    const a = it.alloc();
    const words = try it.list(v);
    if (words.len == 0) return &.{};
    const one = words.len == 2 and (try it.list(words[0])).len != 2;
    if (one) return try a.dupe(Cell, &.{try parseCellOr(w, it, v, root)});
    var out: std.ArrayList(Cell) = .empty;
    for (words) |x| try out.append(a, try parseCellOr(w, it, x, root));
    return out.items;
}

/// A list of cells, or one cell.
fn parseCells(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]Cell {
    const a = it.alloc();
    const words = try it.list(v);
    if (words.len == 0) return &.{};
    const one = words.len == 2 and (try it.list(words[0])).len != 2;
    if (one) return if (try parseCell(w, it, v)) |c| try a.dupe(Cell, &.{c}) else &.{};
    var out: std.ArrayList(Cell) = .empty;
    for (words) |x| if (try parseCell(w, it, x)) |c| try out.append(a, c);
    return out.items;
}

fn colName(d: *const tv.Data, col: usize) []const u8 {
    return if (col == 0) "#0" else d.cols.items[col].id;
}

pub fn cellValue(it: *ztcl.Interp, d: *const tv.Data, c: Cell) ztcl.Error!Value {
    return try ztcl.value.newList(it.alloc(), &.{ .{ .str = c.item.id }, .{ .str = colName(d, c.col) } });
}

/// The cells of a rectangle: the rows of the walk from the item of
/// `first` to the item of `last`, and the shown columns between theirs.
fn rect(w: *Widget, it: *ztcl.Interp, f: tree9.Walk, first: Cell, last: Cell) ztcl.Error![]Cell {
    const d = tv.data(w);
    const a = it.alloc();
    const shown = try tv.shownCols(w, a);
    const p1 = std.mem.indexOfScalar(usize, shown, first.col) orelse return it.fail("Cell id must be in a visible column", .{});
    const p2 = std.mem.indexOfScalar(usize, shown, last.col) orelse return it.fail("Cell id must be in a visible column", .{});
    const rows = try tree9.rangeItems(d, f, a, first.item, last.item);
    var out: std.ArrayList(Cell) = .empty;
    for (rows) |r| for (shown[@min(p1, p2) .. @max(p1, p2) + 1]) |c| try out.append(a, .{ .item = r, .col = c });
    return out.items;
}

fn inList(list: []const Cell, c: Cell) bool {
    for (list) |x| if (x.item == c.item and x.col == c.col) return true;
    return false;
}

fn setCell(w: *Widget, c: Cell, on: bool) !void {
    const d = tv.data(w);
    if (on == d.cells.contains(c)) return;
    if (on) try d.cells.put(w.app.gpa, c, {}) else _ = d.cells.swapRemove(c);
    tv.queueSelect(w);
    tv.repaint(w);
}

/// The selected cells in the order of the tree.
fn cellList(w: *Widget, a: std.mem.Allocator) ![]Cell {
    return treeOrder(w, a, tv.data(w).cells.keys());
}

/// Cells in the order of the tree, and in an item in the order of the
/// columns. A cell of an item out of the tree is dropped.
pub fn treeOrder(w: *Widget, a: std.mem.Allocator, keys: []const Cell) ![]Cell {
    const d = tv.data(w);
    var order = std.AutoHashMap(*Item, usize).init(a);
    var stack: std.ArrayList(*Item) = .empty;
    try stack.append(a, d.root);
    var n: usize = 0;
    while (stack.pop()) |x| {
        try order.put(x, n);
        n += 1;
        var k = x.children.items.len;
        while (k > 0) {
            k -= 1;
            try stack.append(a, x.children.items[k]);
        }
    }
    var out: std.ArrayList(Cell) = .empty;
    for (keys) |c| if (order.contains(c.item)) try out.append(a, c);
    const Ctx = struct {
        order: *const std.AutoHashMap(*Item, usize),
        fn less(ctx: @This(), x: Cell, y: Cell) bool {
            const ox = ctx.order.get(x.item).?;
            const oy = ctx.order.get(y.item).?;
            return if (ox != oy) ox < oy else x.col < y.col;
        }
    };
    std.mem.sort(Cell, out.items, Ctx{ .order = &order }, Ctx.less);
    return out.items;
}

pub fn cellselection(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = tv.data(w);
    const a = it.alloc();
    const sel = try cellList(w, a);
    if (argv.len == 2) {
        const out = try a.alloc(Value, sel.len);
        for (sel, out) |c, *o| o.* = try cellValue(it, d, c);
        return try ztcl.value.newList(a, out);
    }
    const op: Op = @fromBackingInt(@intCast(try ttk_style.pick(it, try it.str(argv[2]), &ops, "bad operation")));
    const args = argv[3..];
    try checkCount(it, w, "cellselection", op, args.len, true);
    switch (op) {
        .present => return .{ .int = @intFromBool(sel.len > 0) },
        .size => return .{ .int = @intCast(sel.len) },
        .anchor => {
            if (args.len == 0) {
                const c = d.cell_anchor orelse return Value.empty;
                if (!d.cell_anchor_num) return cellValue(it, d, c);
                const shown = try tv.shownCols(w, a);
                const k = std.mem.indexOfScalar(usize, shown, c.col) orelse return cellValue(it, d, c);
                const col = try std.fmt.allocPrint(a, "#{d}", .{k + @intFromBool(shown[0] != 0)});
                return ztcl.value.newList(a, &.{ .{ .str = c.item.id }, .{ .str = col } });
            }
            d.cell_anchor = if ((try it.str(args[0])).len == 0) null else try parseCell(w, it, args[0]);
            d.anchor = if (d.cell_anchor) |c| c.item else null;
            if (d.cell_anchor != null) d.cell_anchor_num = std.mem.startsWith(u8, try it.str((try it.list(args[0]))[1]), "#");
            return Value.empty;
        },
        .has, .includes => {
            const list = try parseCells(w, it, args[0]);
            if (list.len == 0) return .{ .int = 0 };
            for (list) |c| if (!d.cells.contains(c)) return .{ .int = 0 };
            return .{ .int = 1 };
        },
        else => {},
    }
    const list = if (args.len == 1) try parseCells(w, it, args[0]) else blk: {
        const f = try tree9.flags(it, args[0 .. args.len - 2], range_walk);
        const first = try parseCell(w, it, args[args.len - 2]) orelse return it.fail("cannot select root item", .{});
        const last = try parseCell(w, it, args[args.len - 1]) orelse return it.fail("cannot select root item", .{});
        break :blk try rect(w, it, f, first, last);
    };
    switch (op) {
        .add => for (list) |c| try setCell(w, c, true),
        .remove => for (list) |c| try setCell(w, c, false),
        .toggle => for (list) |c| try setCell(w, c, !d.cells.contains(c)),
        .set => {
            if (list.len > 0) tv.queueSelect(w);
            for (sel) |c| if (!inList(list, c)) try setCell(w, c, false);
            for (list) |c| try setCell(w, c, true);
        },
        else => unreachable,
    }
    tv.flushSelect(w);
    return Value.empty;
}

/// `cellfocus ?CELL?`: the focus item and the column of the focus.
pub fn cellfocus(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = tv.data(w);
    if (argv.len > 3) return tree9.usage(it, w, "cellfocus", "?cell?");
    if (argv.len == 2) return if (d.cell_focus) |c| try cellValue(it, d, c) else Value.empty;
    const c: ?Cell = if ((try it.str(argv[2])).len == 0) null else try parseCell(w, it, argv[2]);
    if (c) |x| if (tree9.isDetached(d, x.item)) return it.fail("detached item", .{});
    try setCellFocus(w, it, c);
    return Value.empty;
}

/// Sets the focus cell and the focus item, with `<<TreeviewFocus>>` on a
/// change.
pub fn setCellFocus(w: *Widget, it: *ztcl.Interp, c: ?Cell) ztcl.Error!void {
    const d = tv.data(w);
    const same = if (c) |x| (if (d.cell_focus) |y| x.item == y.item and x.col == y.col else false) else d.cell_focus == null;
    d.cell_focus = c;
    d.focus = if (c) |x| x.item else null;
    tv.repaint(w);
    if (same) return;
    const detail = if (c) |x| try it.str(try cellValue(it, d, x)) else "";
    const word = try it.str(try ztcl.value.newList(it.alloc(), &.{.{ .str = detail }}));
    const script = try std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<TreeviewFocus>> -when tail -data {s}", .{ w.path, if (word.len == 0) "{}" else word });
    _ = try it.eval(script);
}
