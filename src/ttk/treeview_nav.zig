//! The keys and the pointer of `ttk::treeview` in Tk 9.1.
//!
//! The rules follow the procs of `library/ttk/treeview.tcl` of Tk 9.1:
//! `KeyNav`, `PageNav`, `SelectOp`, `BrowseTo`, `ExtendTo`, `InvokeItem`,
//! `Select.press`, `Select.drag`, and `DoubleClick`. Each change goes
//! through a subcommand of the widget, as in Tk, so the events have the
//! order of Tk, and a command that an app wraps sees each step. A script
//! of an event can delete an item, so the code keeps ids and no pointer
//! across a subcommand.
//!
//! A key goes from the focus item, or from the first item with no focus,
//! to a target and selects it (`moveTo`). A key with Shift goes from the
//! item of the last key or click (`Data.nav`) and selects from the anchor
//! to its target, so a run of such keys moves one end of the range. Tk
//! keeps that item for all tree views of the program; here each tree view
//! has its own. Prior and Next scroll by a page and take the row at the
//! old place in the window.
//!
//! With `-selecttype cell` the same keys move the focus cell: Left and
//! Right go one shown column, and a range is a rectangle of cells.
//!
//! What a move and a click do to the selection depends on `-selectmode`
//! (`select`): `none` moves the focus only, and so does a key with
//! `multiple`, where a click toggles.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const num = @import("../base/num.zig");
const tv = @import("treeview.zig");
const options = @import("../options.zig");

const Widget = widget.Widget;
const Item = tv.Item;
const Value = ztcl.Value;

const shift_mask = 1;
const control_mask = 4;
/// Alt on X11 and Windows (Mod1), and Command on macOS.
const alt_mask = 8;
/// Option of Tk on macOS (Mod2).
const option_mask = 16;

/// The item and the shown column of the last key or click. The column is
/// a number of a display column (`#N`), or null in the item mode.
pub const Spot = struct { item: *Item, col: ?usize = null };

/// A place that a key moves to: an item by its id, and a display column.
/// `named`: the column goes to a subcommand by its id, as Tk gives the
/// column of `cellfocus` back.
const Place = struct { id: []const u8, col: ?usize, named: bool = false };

pub fn cellMode(w: *const Widget) bool {
    return std.mem.eql(u8, tv.optText(w, "-selecttype"), "cell");
}

/// The first and the last row that the view shows whole.
fn page(w: *Widget, n: usize) [2]usize {
    const d = tv.data(w);
    const h: i64 = @max(tv.rowH(w), 1);
    const pos: i64 = num.pxRound(d.vy.pos);
    const view: i64 = tv.rowsRect(w).h;
    const first: usize = @intCast(@min(@max(@divFloor(pos + h - 1, h), 0), @as(i64, @intCast(n - 1))));
    const last_i: i64 = @divFloor(pos + view, h) - 1;
    const last: usize = @intCast(@min(@max(last_i, @as(i64, @intCast(first))), @as(i64, @intCast(n - 1))));
    return .{ first, last };
}

const Fn = enum { left, right, up, down, first, last, top, bottom, topleft, bottomright, page_left, page_right, page_top, page_bottom, scroll_left, scroll_right, scroll_up, scroll_down };

const Op = enum { moveto, choose, extend, toggle };

/// Runs a subcommand of the widget. The result is a copy.
fn run(w: *Widget, it: *ztcl.Interp, words: []const []const u8) ztcl.Error![]const u8 {
    if (!w.live()) return "";
    const a = it.alloc();
    const v = try a.alloc(Value, words.len + 1);
    v[0] = .{ .str = try a.dupe(u8, w.path) };
    for (words, v[1..]) |x, *y| y.* = .{ .str = x };
    return a.dupe(u8, try it.str(try it.evalTopWords(v)));
}

fn isTrue(w: *Widget, it: *ztcl.Interp, words: []const []const u8) ztcl.Error!bool {
    return options.parseBool(try run(w, it, words)) orelse false;
}

fn listOf(it: *ztcl.Interp, words: []const []const u8) ztcl.Error![]const u8 {
    const a = it.alloc();
    const v = try a.alloc(Value, words.len);
    for (words, v) |x, *y| y.* = .{ .str = x };
    return it.str(try ztcl.value.newList(a, v));
}

fn colText(it: *ztcl.Interp, col: usize) ztcl.Error![]const u8 {
    return std.fmt.allocPrint(it.alloc(), "#{d}", .{col});
}

fn cellText(w: *Widget, it: *ztcl.Interp, at: Place) ztcl.Error![]const u8 {
    const d = tv.data(w);
    const k = at.col.?;
    const name = if (at.named and k > 0 and k <= d.display.items.len) try it.alloc().dupe(u8, d.cols.items[d.display.items[k - 1]].id) else try colText(it, k);
    return listOf(it, &.{ at.id, name });
}

/// The number of the first display column: 0 for the tree column, or 1.
fn firstCol(w: *Widget) usize {
    return if (tv.showTree(w)) 0 else 1;
}

fn lastCol(w: *Widget) usize {
    return tv.data(w).display.items.len;
}

/// The place where a key starts. A key that extends starts at the last
/// key or click.
fn current(w: *Widget, it: *ztcl.Interp, extend: bool) ztcl.Error!Place {
    const d = tv.data(w);
    const a = it.alloc();
    const cells = cellMode(w);
    if (extend) if (d.nav) |n| if (!cells or n.col != null) return .{ .id = try a.dupe(u8, n.item.id), .col = if (cells) n.col else null };
    if (cells) {
        if (d.cell_focus) |c| return .{ .id = try a.dupe(u8, c.item.id), .col = tv.displayNumber(w, c.col), .named = true };
    } else if (d.focus != null and d.cell_focus == null) return .{ .id = try a.dupe(u8, d.focus.?.id), .col = null };
    return .{ .id = try run(w, it, &.{ "identifier", "", "0" }), .col = if (cells) firstCol(w) else null };
}

/// The row at the top or the bottom of the window that shows whole.
fn pageItem(w: *Widget, it: *ztcl.Interp, bottom: bool) ztcl.Error![]const u8 {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const rs = try tv.rows(w, arena.allocator());
    if (rs.len == 0) return "";
    return it.alloc().dupe(u8, rs[page(w, rs.len)[@intFromBool(bottom)]].id);
}

/// The first or the last shown column that the window shows whole.
fn pageCol(w: *Widget, right: bool) ztcl.Error!usize {
    const d = tv.data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const cols = try tv.shownCols(w, arena.allocator());
    const lo: i64 = num.pxRound(d.vx.pos);
    const hi: i64 = lo + num.pxRound(d.vx.visible);
    var x: i64 = 0;
    var pick: usize = if (right) 0 else firstCol(w);
    for (cols, firstCol(w)..) |c, k| {
        const end = x + d.cols.items[c].width;
        if (right and end > hi) break;
        pick = k;
        if (!right and x >= lo) break;
        x = end;
    }
    return pick;
}

/// The first or the last item of the tree in the rows.
fn endItem(w: *Widget, it: *ztcl.Interp, last: bool) ztcl.Error![]const u8 {
    var id = try run(w, it, &.{ "identifier", "", if (last) "last" else "first" });
    if (id.len == 0) return id;
    if (last) while (try isTrue(w, it, &.{ "item", id, "-open" }) and try isTrue(w, it, &.{ "haschildren", id })) {
        id = try run(w, it, &.{ "identifier", id, "last" });
    };
    if (try isTrue(w, it, &.{ "item", id, "-hidden" })) id = try run(w, it, &.{ if (last) "before" else "after", id });
    return id;
}

/// A key that moves the focus or extends the selection.
fn keyNav(w: *Widget, it: *ztcl.Interp, f: Fn, op: Op) ztcl.Error!void {
    const cells = cellMode(w);
    var at = try current(w, it, op == .extend);
    if (at.id.len == 0) return;
    var col = at.col orelse 0;
    switch (f) {
        .left => if (cells) {
            if (col > firstCol(w)) col -= 1;
        } else if (op != .extend) {
            if (try isTrue(w, it, &.{ "item", at.id, "-open" }) and try isTrue(w, it, &.{ "haschildren", at.id })) {
                try closeItem(w, it, at.id);
            } else at.id = try run(w, it, &.{ "parent", at.id });
        },
        .right => if (cells) {
            if (col < lastCol(w)) col += 1;
        } else if (try isTrue(w, it, &.{ "haschildren", at.id })) {
            if (try isTrue(w, it, &.{ "item", at.id, "-open" })) {
                at.id = try run(w, it, &.{ "identifier", at.id, "first" });
            } else try openItem(w, it, at.id, false);
        },
        .up => at.id = try run(w, it, &.{ "before", at.id }),
        .down => at.id = try run(w, it, &.{ "after", at.id }),
        .first, .last => if (cells) {
            col = if (f == .first) firstCol(w) else lastCol(w);
        } else {
            at.id = try run(w, it, &.{ "identifier", try run(w, it, &.{ "parent", at.id }), @tagName(f) });
        },
        .top, .bottom => at.id = try endItem(w, it, f == .bottom),
        .topleft, .bottomright => {
            if (cells) col = if (f == .topleft) firstCol(w) else lastCol(w);
            at.id = try endItem(w, it, f == .bottomright);
        },
        .page_left, .page_right => if (cells) {
            col = try pageCol(w, f == .page_right);
        },
        .page_top, .page_bottom => at.id = try pageItem(w, it, f == .page_bottom),
        .scroll_left, .scroll_right, .scroll_up, .scroll_down => return pageNav(w, it, f),
    }
    if (cells) at.col = col;
    at.named = false;
    if (at.id.len > 0) try select(w, it, at, op);
}

/// The keys that scroll by a page and select the place at the old point
/// of the window.
fn pageNav(w: *Widget, it: *ztcl.Interp, f: Fn) ztcl.Error!void {
    const cells = cellMode(w);
    const a = it.alloc();
    var at = try current(w, it, false);
    if (at.id.len == 0) return;
    const box = try it.list(.{ .str = try run(w, it, if (cells) &.{ "bbox", at.id, try colText(it, at.col.?) } else &.{ "bbox", at.id }) });
    const seen = box.len == 4;
    const y_axis = f == .scroll_up or f == .scroll_down;
    const to_edge = f == .page_top or f == .page_bottom;
    if (to_edge or (!seen and y_axis)) {
        at.id = try pageItem(w, it, f == .scroll_down or f == .page_bottom);
        if (at.id.len > 0) try select(w, it, at, .moveto);
        return;
    }
    const back = f == .scroll_left or f == .scroll_up;
    const view = try it.list(.{ .str = try run(w, it, &.{if (y_axis) "yview" else "xview"}) });
    if (view.len < 2) return;
    const part = std.fmt.parseFloat(f64, try it.str(view[if (back) 0 else 1])) catch return;
    const edge = if (back) part <= 0 else part >= 1;
    if (edge) {
        if (y_axis) {
            at.id = if (back) try run(w, it, &.{ "identifier", "", "first" }) else try endItem(w, it, true);
        } else if (cells) {
            at.col = if (back) firstCol(w) else lastCol(w);
            at.named = false;
        }
    } else {
        _ = try run(w, it, &.{ if (y_axis) "yview" else "xview", "scroll", if (back) "-1" else "1", "pages" });
        if (seen) {
            const x = try it.int(box[0]) + @divTrunc(try it.int(box[2]), 2);
            const y = try it.int(box[1]) + @divTrunc(try it.int(box[3]), 2);
            const xs = try std.fmt.allocPrint(a, "{d}", .{x});
            const ys = try std.fmt.allocPrint(a, "{d}", .{y});
            if (y_axis) {
                at.id = try run(w, it, &.{ "identify", "item", xs, ys });
            } else if (cells) {
                const c = try run(w, it, &.{ "identify", "column", xs, ys });
                at.col = std.fmt.parseInt(usize, std.mem.trimStart(u8, c, "#"), 10) catch return;
                at.named = false;
            }
        }
    }
    if (at.id.len > 0) try select(w, it, at, .moveto);
}

/// Moves to a place or extends the selection to it, as `-selectmode` says.
fn select(w: *Widget, it: *ztcl.Interp, at: Place, op: Op) ztcl.Error!void {
    const mode = tv.optText(w, "-selectmode");
    const is = struct {
        fn is(m: []const u8, x: []const u8) bool {
            return std.mem.eql(u8, m, x);
        }
    }.is;
    if (is(mode, "none")) return browseTo(w, it, at, null);
    const many = is(mode, "multiple");
    if (op == .extend and (many or is(mode, "extended"))) return extendTo(w, it, at, if (many) "add" else "set");
    if (many and op == .moveto) return browseTo(w, it, at, null);
    const toggles = if (op == .toggle) !is(mode, "browse") else many and op == .choose;
    try browseTo(w, it, at, if (toggles) "toggle" else "set");
}

/// Puts the focus on a place. `how` is the operation on the selection,
/// and with it the place is the anchor too.
fn browseTo(w: *Widget, it: *ztcl.Interp, at: Place, how: ?[]const u8) ztcl.Error!void {
    if (at.col) |c| {
        const cell = try cellText(w, it, at);
        if (how) |h| {
            _ = try run(w, it, &.{ "cellselection", "anchor", cell });
            _ = try run(w, it, &.{ "cellselection", h, try listOf(it, &.{cell}) });
        }
        _ = try run(w, it, &.{ "cellfocus", cell });
        _ = try run(w, it, &.{ "see", at.id, try colText(it, c) });
    } else {
        if (how) |h| {
            _ = try run(w, it, &.{ "selection", "anchor", at.id });
            _ = try run(w, it, &.{ "selection", h, try listOf(it, &.{at.id}) });
        }
        _ = try run(w, it, &.{ "focus", at.id });
        _ = try run(w, it, &.{ "see", at.id });
    }
    note(w, at);
}

fn extendTo(w: *Widget, it: *ztcl.Interp, at: Place, how: []const u8) ztcl.Error!void {
    const name = if (at.col != null) "cellselection" else "selection";
    const anchor = try run(w, it, &.{ name, "anchor" });
    if (anchor.len == 0) return browseTo(w, it, at, how);
    if (at.col) |c| {
        _ = try run(w, it, &.{ name, how, anchor, try cellText(w, it, at) });
        _ = try run(w, it, &.{ "see", at.id, try colText(it, c) });
    } else {
        _ = try run(w, it, &.{ name, how, anchor, at.id });
        _ = try run(w, it, &.{ "see", at.id });
    }
    note(w, at);
}

/// Keeps the place for the next key that extends.
fn note(w: *Widget, at: Place) void {
    if (!w.live()) return;
    const d = tv.data(w);
    d.nav = if (d.items.get(at.id)) |x| .{ .item = x, .col = at.col } else null;
}

fn openItem(w: *Widget, it: *ztcl.Interp, id: []const u8, recurse: bool) ztcl.Error!void {
    try treeEvent(w, it, "TreeviewOpen", id);
    if (!w.live() or !try isTrue(w, it, &.{ "exists", id })) return;
    const list = try listOf(it, &.{id});
    _ = try run(w, it, if (recurse) &.{ "expand", "-recurse", list } else &.{ "expand", list });
}

/// Closes an item. A focus that goes out of the rows moves to it.
fn closeItem(w: *Widget, it: *ztcl.Interp, id: []const u8) ztcl.Error!void {
    _ = try run(w, it, &.{ "collapse", try listOf(it, &.{id}) });
    try treeEvent(w, it, "TreeviewClose", id);
    if (!w.live()) return;
    const d = tv.data(w);
    const cells = cellMode(w);
    const f = (if (cells) (if (d.cell_focus) |c| c.item else null) else d.focus) orelse return;
    if (try isTrue(w, it, &.{ "visible", try it.alloc().dupe(u8, f.id) })) return;
    if (try isTrue(w, it, &.{ "exists", id })) try select(w, it, .{ .id = id, .col = if (cells) 0 else null }, .moveto);
}

fn treeEvent(w: *Widget, it: *ztcl.Interp, name: []const u8, id: []const u8) ztcl.Error!void {
    const a = it.alloc();
    _ = try it.evalTopWords(&.{ .{ .str = "event" }, .{ .str = "generate" }, .{ .str = try a.dupe(u8, w.path) }, .{ .str = try std.fmt.allocPrint(a, "<<{s}>>", .{name}) }, .{ .str = "-data" }, .{ .str = id } });
}

/// Opens or closes an item with children.
fn toggleOpen(w: *Widget, it: *ztcl.Interp, id: []const u8) ztcl.Error!void {
    if (!try isTrue(w, it, &.{ "haschildren", id })) return;
    if (try isTrue(w, it, &.{ "item", id, "-open" })) try closeItem(w, it, id) else try openItem(w, it, id, false);
}

/// The item of `focus` or `cellfocus`, or null.
fn focusId(w: *Widget, it: *ztcl.Interp) ztcl.Error!?Place {
    const d = tv.data(w);
    if (cellMode(w)) {
        const c = d.cell_focus orelse return null;
        return .{ .id = try it.alloc().dupe(u8, c.item.id), .col = tv.displayNumber(w, c.col), .named = true };
    }
    const f = d.focus orelse return null;
    if (d.cell_focus != null) return null;
    return .{ .id = try it.alloc().dupe(u8, f.id), .col = null };
}

/// The action of Return and of a double click on an item: an item with
/// children opens or closes, and another one is selected.
fn invoke(w: *Widget, it: *ztcl.Interp, at: Place) ztcl.Error!void {
    if (!try isTrue(w, it, &.{ "haschildren", at.id })) return select(w, it, at, .choose);
    try toggleOpen(w, it, at.id);
    if (!w.live() or !try isTrue(w, it, &.{ "exists", at.id })) return;
    _ = if (at.col != null) try run(w, it, &.{ "cellfocus", try cellText(w, it, at) }) else try run(w, it, &.{ "focus", at.id });
}

/// Selects a whole row, or in the cell mode a whole column, with the
/// modes of more than one item.
fn selectLine(w: *Widget, it: *ztcl.Interp, column: ?usize) ztcl.Error!void {
    const mode = tv.optText(w, "-selectmode");
    if (!std.mem.eql(u8, mode, "extended") and !std.mem.eql(u8, mode, "multiple")) return;
    const cells = cellMode(w);
    const at = try current(w, it, false);
    if (column) |c| {
        const first = try endItem(w, it, false);
        const last = try endItem(w, it, true);
        if (first.len == 0) return;
        _ = try run(w, it, &.{ "cellselection", "set", "-nohidden", "-recurse", try cellText(w, it, .{ .id = first, .col = c }), try cellText(w, it, .{ .id = last, .col = c }) });
    } else if (at.id.len == 0) {
        return;
    } else if (cells) {
        _ = try run(w, it, &.{ "cellselection", "set", "-nohidden", try cellText(w, it, .{ .id = at.id, .col = firstCol(w) }), try cellText(w, it, .{ .id = at.id, .col = lastCol(w) }) });
    } else _ = try run(w, it, &.{ "selection", "set", try listOf(it, &.{at.id}) });
}

/// A key in Tcl 9, with the modifiers of `%s`.
pub fn key(w: *Widget, it: *ztcl.Interp, name: []const u8, state: i64) ztcl.Error!void {
    const Name = enum { up, down, left, right, home, end, prior, next, @"return", space, plus, minus, asterisk };
    const k = std.meta.stringToEnum(Name, name) orelse return;
    // Tk on macOS takes Command for Control with Home, End, Prior, and
    // Next, and Option for Control with the arrows (Item_Events-48 and
    // Cell_Events-49 of Tk 9.1 with aqua, ztk#1851).
    const aqua = std.mem.eql(u8, @import("../wm.zig").windowingOf(w.app), "aqua");
    const arrow = k == .up or k == .down or k == .left or k == .right;
    const mac_mask: i64 = if (!aqua) 0 else if (arrow) option_mask else alt_mask;
    const ctrl = state & (control_mask | mac_mask) != 0;
    const shift = state & shift_mask != 0;
    const alt = !aqua and state & alt_mask != 0;
    const op: Op = if (shift) .extend else .moveto;
    switch (k) {
        .up => try keyNav(w, it, if (ctrl) .page_top else if (alt) .top else .up, op),
        .down => try keyNav(w, it, if (ctrl) .page_bottom else if (alt) .bottom else .down, op),
        // Control and Shift with Left and Right are the keys that select
        // by a word.
        .left => try keyNav(w, it, if (ctrl) .page_left else .left, op),
        .right => try keyNav(w, it, if (ctrl) .page_right else .right, op),
        .home => try keyNav(w, it, if (ctrl) .topleft else .first, op),
        .end => try keyNav(w, it, if (ctrl) .bottomright else .last, op),
        .prior, .next => {
            const back = k == .prior;
            const f: Fn = if (ctrl) (if (shift) (if (back) .page_left else .page_right) else (if (back) .page_top else .page_bottom)) else if (shift or alt) (if (back) .scroll_left else .scroll_right) else (if (back) .scroll_up else .scroll_down);
            // With Control the column keeps its id, as in PageNav of Tk.
            if (ctrl and !shift) try pageNav(w, it, f) else try keyNav(w, it, f, .moveto);
        },
        .@"return" => {
            if (ctrl) return;
            if (cellMode(w)) return keyNav(w, it, if (shift) .up else .down, .moveto);
            if (try focusId(w, it)) |at| try invoke(w, it, at);
        },
        .space => {
            if (shift) return selectLine(w, it, null);
            if (ctrl and cellMode(w)) return selectLine(w, it, (try current(w, it, false)).col);
            const mode = tv.selectMode(w);
            if (mode == 0 or std.mem.eql(u8, tv.optText(w, "-selectmode"), "browse")) return;
            if (try focusId(w, it)) |at| try select(w, it, at, .toggle);
        },
        .plus, .asterisk => if (try focusId(w, it)) |at| try openItem(w, it, at.id, k == .asterisk),
        .minus => if (try focusId(w, it)) |at| try closeItem(w, it, at.id),
    }
}

pub const Click = enum { press, extend, toggle, double };

/// A click on an item, in the display column `col`. `arrow`: the click is
/// on the arrow of an item with children.
pub fn click(w: *Widget, it: *ztcl.Interp, item: *Item, col: ?usize, arrow: bool, how: Click) ztcl.Error!void {
    const at: Place = .{ .id = try it.alloc().dupe(u8, item.id), .col = if (cellMode(w)) col else null };
    const mode = tv.optText(w, "-selectmode");
    const browse = std.mem.eql(u8, mode, "browse");
    tv.data(w).nav_drag = false;
    switch (how) {
        .press => {
            if (arrow) return toggleOpen(w, it, at.id);
            if (cellMode(w) and at.col == null) return;
            try select(w, it, at, .choose);
            if (w.live()) tv.data(w).nav_drag = browse or std.mem.eql(u8, mode, "extended");
        },
        .double => if (arrow) try toggleOpen(w, it, at.id) else try invoke(w, it, at),
        .extend, .toggle => {
            if (browse or std.mem.eql(u8, mode, "none")) return;
            try select(w, it, at, if (how == .extend) .extend else .toggle);
        },
    }
}

/// A click with Shift or Control on a heading selects its cells.
pub fn clickHeading(w: *Widget, it: *ztcl.Interp, col: usize) ztcl.Error!void {
    if (cellMode(w)) try selectLine(w, it, col);
}

/// A move of the pointer in a drag that started on an item: the range
/// from the anchor to the item under the pointer. A drag past an edge of
/// the window scrolls one step.
pub fn drag(w: *Widget, it: *ztcl.Interp, x0: i64, y0: i64) ztcl.Error!void {
    if (!tv.data(w).nav_drag) return;
    const top: i64 = tv.rowsRect(w).y;
    var x = x0;
    var y = y0;
    if (y >= w.geom.h) {
        _ = try run(w, it, &.{ "yview", "scroll", "1", "units" });
        y = w.geom.h - 5;
    } else if (y < top) {
        _ = try run(w, it, &.{ "yview", "scroll", "-1", "units" });
        y = top + 5;
    } else if (x >= w.geom.w) {
        _ = try run(w, it, &.{ "xview", "scroll", "5", "units" });
        x = w.geom.w - 5;
    } else if (x <= 0) {
        _ = try run(w, it, &.{ "xview", "scroll", "-5", "units" });
        x = 5;
    }
    if (!w.live()) return;
    const hit = tv.itemAt(w, x, y) orelse return;
    const d = tv.data(w);
    const at: Place = .{ .id = try it.alloc().dupe(u8, hit.item.id), .col = if (cellMode(w)) tv.displayNumber(w, hit.col orelse return) else null };
    const same = if (d.nav) |n| n.item == hit.item else false;
    const browse = std.mem.eql(u8, tv.optText(w, "-selectmode"), "browse");
    if (at.col != null) {
        const cell = try cellText(w, it, at);
        if (browse) {
            _ = try run(w, it, &.{ "cellselection", "set", try listOf(it, &.{cell}) });
            _ = try run(w, it, &.{ "cellfocus", cell });
        } else _ = try run(w, it, &.{ "cellselection", "set", try run(w, it, &.{ "cellselection", "anchor" }), cell });
    } else if (!same) {
        if (browse) {
            _ = try run(w, it, &.{ "selection", "set", try listOf(it, &.{at.id}) });
            _ = try run(w, it, &.{ "focus", at.id });
        } else _ = try run(w, it, &.{ "selection", "set", try run(w, it, &.{ "selection", "anchor" }), at.id });
    }
    note(w, at);
}
