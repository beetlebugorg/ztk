//! The keys and the clicks of `ttk::treeview` in Tk 9.1.
//!
//! The keys move the focus in the shown rows. Up and Down go one row,
//! Control-Up and Control-Down go to the first and the last row in the
//! view, Home and End go to the first and the last sibling, and
//! Control-Home and Control-End go to the first and the last row. A move
//! selects the new focus. With Shift the focus stays, the move starts at
//! the row of the last move or click of the user, and the selection is the
//! range from the anchor to the row of the move. With no anchor, a move
//! with Shift starts there too and selects its row, as with no Shift. Up
//! in the first row and Down in the last row change nothing. With no last
//! row and no focus item, a move starts at the first row. Left and Right with Control
//! select the focus item and change no open state. With Shift and an
//! anchor, Left keeps the range, and Right opens the item at the end of
//! the range, or extends the range to its first child.
//!
//! With `-selecttype cell` the same keys move the focus cell: Left and
//! Right go one shown column, Home and End go to the first and the last
//! column of the row, and Control-Home and Control-End to the first and
//! the last cell. With Shift the selection is the rectangle from the
//! anchor cell to the cell of the move. A click sets the focus cell, the
//! anchor, and the selection; Shift extends the selection and keeps the
//! focus cell, and Control toggles the cell. Return goes one row down.
//!
//! Next and Prior scroll by the rows of the view, and the focus moves by as
//! many rows as the view. When the view is at its end, the focus goes to
//! the last or the first row. A focus out of the view goes to the last or
//! the first row that shows. With Control the focus goes there too. With
//! Shift the view scrolls to the side, and a focus cell moves by the width
//! of the view.
//!
//! The drag after a plain click selects the range from the anchor to the
//! row or the cell under the pointer, and with `-selectmode browse` it
//! moves the focus and the selection. Each motion past an edge scrolls by
//! one unit. plus opens the focus item, asterisk opens it and each item
//! below it, and minus closes it. Each one sends its event, also for an
//! item with no children.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const num = @import("../base/num.zig");
const scroll = @import("../scroll.zig");
const tv = @import("treeview.zig");
const sel9 = @import("treeview_sel.zig");

const Widget = widget.Widget;
const Item = tv.Item;
const Cell = tv.Cell;

const shift_mask = 1;
pub const control_mask = 4;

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

/// The siblings of an item that show.
fn sibling(item: *Item, last: bool) *Item {
    const p = item.parent orelse return item;
    var pick: ?*Item = null;
    for (p.children.items) |c| {
        if (c.hidden) continue;
        if (!last and pick == null) pick = c;
        if (last) pick = c;
    }
    return pick orelse item;
}

/// The row of a move from row `at`, or null for a key that does not move.
fn target(w: *Widget, rs: []const *Item, at: usize, name: []const u8, ctrl: bool) ?usize {
    const eq = std.mem.eql;
    const n = rs.len;
    if (eq(u8, name, "up")) return if (ctrl) page(w, n)[0] else if (at > 0) at - 1 else 0;
    if (eq(u8, name, "down")) return if (ctrl) page(w, n)[1] else @min(at + 1, n - 1);
    if (eq(u8, name, "home")) return if (ctrl) 0 else std.mem.indexOfScalar(*Item, rs, sibling(rs[at], false)) orelse at;
    if (eq(u8, name, "end")) return if (ctrl) n - 1 else std.mem.indexOfScalar(*Item, rs, sibling(rs[at], true)) orelse at;
    return null;
}

/// A key in Tcl 9. Gives false when the key works as in Tcl 8.6.
/// Command and Option in the state of a key of Tk on macOS (Mod1, Mod2).
const command_mask = 8;
const option_mask = 16;

pub fn key(w: *Widget, it: *ztcl.Interp, name: []const u8, state: i64) ztcl.Error!bool {
    // Tk on macOS takes Command for Control with Home and End, and Option
    // for Control with Up and Down (Item_Events-48 and Cell_Events-49 of
    // Tk 9.1 with aqua, ztk#1851).
    const aqua = std.mem.eql(u8, @import("../wm.zig").windowingOf(w.app), "aqua");
    const updown = std.mem.eql(u8, name, "up") or std.mem.eql(u8, name, "down");
    const mac_mask: i64 = if (!aqua) 0 else if (updown) option_mask else command_mask;
    const ctrl = state & (control_mask | mac_mask) != 0;
    const shift = state & shift_mask != 0;
    if (std.mem.eql(u8, name, "next") or std.mem.eql(u8, name, "prior")) {
        try pageKey(w, it, name[0] == 'n', ctrl, shift);
        return true;
    }
    if (cellMode(w)) return try cellKey(w, it, name, ctrl, shift);
    const d = tv.data(w);
    const eq = std.mem.eql;
    const side = eq(u8, name, "left") or eq(u8, name, "right");
    // Left and Right take no Command key for Control.
    const still = side and (state & control_mask != 0 or (shift and name[0] == 'l'));
    const extend = shift and tv.selectMode(w) == 2 and d.anchor != null;
    if (side and !still and !extend and d.focus != null) return false;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const rs = try tv.rows(w, arena.allocator());
    if (rs.len == 0) return true;
    if (side and (still or extend)) {
        const from = (if (shift) d.range_end orelse d.focus else d.focus) orelse rs[0];
        // `see` below shows a focus item that a closed item hides.
        const at = std.mem.indexOfScalar(*Item, rs, from);
        if (at == null and (extend or !still)) return true;
        var item = from;
        if (!still and from.children.items.len > 0) {
            if (!from.open) {
                const id = try it.alloc().dupe(u8, from.id);
                try tv.openAt(w, from);
                if (!w.alive()) return true;
                item = tv.data(w).items.get(id) orelse return true;
            } else if (at.? + 1 < rs.len and rs[at.? + 1].parent == from) item = rs[at.? + 1];
        }
        _ = tv.see(w, item);
        if (extend) {
            const an = tv.data(w).anchor orelse return true;
            if (try tv.selectRange(w, an, item)) tv.data(w).range_end = item;
            tv.repaint(w);
        } else {
            try tv.choose(w, item, .set);
        }
        return true;
    }
    if (side) {
        // Left on a leaf does nothing. The other cases select the first
        // row, or its first child, and change its open state. Shift-Right
        // begins at the row of the last move.
        const k = if (shift) (if (d.range_end) |x| std.mem.indexOfScalar(*Item, rs, x) else null) orelse 0 else 0;
        const first = rs[k];
        const kids = first.children.items.len > 0;
        const into = name[0] == 'r' and first.open and k + 1 < rs.len and rs[k + 1].parent == first;
        if (name[0] == 'l' and !(kids and first.open)) return true;
        const item = if (into) rs[k + 1] else first;
        const flip = kids and !into;
        const id = try it.alloc().dupe(u8, item.id);
        _ = tv.see(w, item);
        try tv.choose(w, item, .set);
        if (flip) if (tv.data(w).items.get(id)) |x| try tv.toggle(w, x);
        return true;
    }
    const last = if (shift) (if (d.range_end) |x| std.mem.indexOfScalar(*Item, rs, x) else null) else null;
    const at = last orelse if (d.focus) |f| std.mem.indexOfScalar(*Item, rs, f) orelse return true else 0;
    const to = target(w, rs, at, name, ctrl) orelse return false;
    if (to == at and updown and !ctrl) return true;
    const item = rs[to];
    _ = tv.see(w, item);
    if (extend and try tv.selectRange(w, d.anchor.?, item)) {
        d.range_end = item;
        tv.repaint(w);
        return true;
    }
    try tv.choose(w, item, .set);
    return true;
}

fn cellKey(w: *Widget, it: *ztcl.Interp, name: []const u8, ctrl: bool, shift: bool) ztcl.Error!bool {
    const d = tv.data(w);
    const eq = std.mem.eql;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const rs = try tv.rows(w, a);
    const cols = try tv.shownCols(w, a);
    if (rs.len == 0 or cols.len == 0) return true;
    const fc: Cell = d.cell_focus orelse .{ .item = d.focus orelse rs[0], .col = cols[0] };
    const extend = shift and tv.selectMode(w) == 2 and d.cell_anchor != null;
    var start = fc;
    if (shift) if (d.cell_range_end) |x| if (std.mem.indexOfScalar(*Item, rs, x.item) != null) {
        start = x;
    };
    const row = std.mem.indexOfScalar(*Item, rs, start.item) orelse return true;
    const col = std.mem.indexOfScalar(usize, cols, start.col) orelse 0;
    var r = row;
    var c = col;
    if (eq(u8, name, "left")) {
        c = if (col > 0) col - 1 else 0;
    } else if (eq(u8, name, "right")) {
        c = @min(col + 1, cols.len - 1);
    } else if (eq(u8, name, "home")) {
        c = 0;
        if (ctrl) r = 0;
    } else if (eq(u8, name, "end")) {
        c = cols.len - 1;
        if (ctrl) r = rs.len - 1;
    } else if (eq(u8, name, "up")) {
        r = if (ctrl) page(w, rs.len)[0] else if (row > 0) row - 1 else 0;
    } else if (eq(u8, name, "down")) {
        r = if (ctrl) page(w, rs.len)[1] else @min(row + 1, rs.len - 1);
    } else return false;
    if (r == row and !ctrl and (eq(u8, name, "up") or eq(u8, name, "down"))) return true;
    const to: Cell = .{ .item = rs[r], .col = cols[c] };
    _ = tv.see(w, to.item);
    tv.seeColumn(w, to.col);
    if (extend) {
        try selectRect(w, a, rs, cols, d.cell_anchor.?, to);
        d.cell_range_end = to;
        d.sel_dirty = true;
        return true;
    }
    try sel9.setCellFocus(w, it, to);
    d.cell_anchor = to;
    d.cell_range_end = to;
    if (tv.selectMode(w) != 0) {
        try sel9.selectCells(w, &.{to});
        // Each move sends the event, also with the same cell.
        d.sel_dirty = true;
    }
    return true;
}

/// Selects the cells of the rectangle from one cell to another, in the
/// shown columns. The rows are those of `treeview.selectRange`: a closed
/// item before the last row has the hidden items below it.
fn selectRect(w: *Widget, a: std.mem.Allocator, rs: []const *Item, cols: []const usize, from: Cell, to: Cell) !void {
    const r1 = std.mem.indexOfScalar(*Item, rs, from.item) orelse return;
    const r2 = std.mem.indexOfScalar(*Item, rs, to.item) orelse return;
    const c1 = std.mem.indexOfScalar(usize, cols, from.col) orelse return;
    const c2 = std.mem.indexOfScalar(usize, cols, to.col) orelse return;
    var out: std.ArrayList(Cell) = .empty;
    const span = cols[@min(c1, c2) .. @max(c1, c2) + 1];
    const last = @max(r1, r2);
    for (rs[@min(r1, r2) .. last + 1], @min(r1, r2)..) |x, i| {
        for (span) |k| try out.append(a, .{ .item = x, .col = k });
        if (i < last and !x.open) try cellsBelow(a, &out, x, span);
    }
    try sel9.selectCells(w, out.items);
}

fn cellsBelow(a: std.mem.Allocator, out: *std.ArrayList(Cell), item: *Item, span: []const usize) !void {
    for (item.children.items) |c| {
        for (span) |k| try out.append(a, .{ .item = c, .col = k });
        try cellsBelow(a, out, c, span);
    }
}

/// The space key with `-selecttype cell` and `-selectmode extended`. It
/// toggles the focus cell. With Shift it selects the cells of the row, and
/// with Control the cells of the column in the shown rows.
pub fn space(w: *Widget, it: *ztcl.Interp, state: i64) ztcl.Error!void {
    const d = tv.data(w);
    if (state & (shift_mask | control_mask) == 0) {
        const c = d.cell_focus orelse return;
        _ = tv.see(w, c.item);
        return clickCell(w, it, c, .toggle);
    }
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const rs = try tv.rows(w, a);
    const cols = try tv.shownCols(w, a);
    if (rs.len == 0 or cols.len == 0) return;
    const at: Cell = d.cell_focus orelse .{ .item = d.focus orelse rs[0], .col = cols[0] };
    var out: std.ArrayList(Cell) = .empty;
    if (state & shift_mask != 0) {
        for (cols) |k| try out.append(a, .{ .item = at.item, .col = k });
    } else for (rs) |x| try out.append(a, .{ .item = x, .col = at.col });
    try sel9.selectCells(w, out.items);
    d.sel_dirty = true;
}

pub const Click = enum { set, extend, toggle };

/// A click on a cell with `-selecttype cell`.
pub fn clickCell(w: *Widget, it: *ztcl.Interp, cell: Cell, how: Click) ztcl.Error!void {
    const d = tv.data(w);
    const mode = tv.selectMode(w);
    if (how == .extend and mode == 2) if (d.cell_anchor) |an| {
        var arena = std.heap.ArenaAllocator.init(w.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        try selectRect(w, a, try tv.rows(w, a), try tv.shownCols(w, a), an, cell);
        d.cell_range_end = cell;
        d.sel_dirty = true;
        return;
    };
    try sel9.setCellFocus(w, it, cell);
    d.cell_anchor = cell;
    d.cell_range_end = cell;
    if (mode == 0) return;
    if (how == .toggle and mode == 2) return try sel9.toggleCell(w, cell);
    try sel9.selectCells(w, &.{cell});
    d.sel_dirty = true;
}

/// Control or Shift with a click on a heading selects the cells of the
/// column in the shown rows.
pub fn column(w: *Widget, col: usize) ztcl.Error!void {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.ArrayList(Cell) = .empty;
    for (try tv.rows(w, a)) |x| try out.append(a, .{ .item = x, .col = col });
    try sel9.selectCells(w, out.items);
    tv.data(w).sel_dirty = true;
}

/// One `<<TreeviewSelect>>` for the change up to now, and one when nothing
/// changed: a key of a page and the second click of a double click send it.
pub fn sendSelect(w: *Widget) void {
    if (!w.alive() or tv.selectMode(w) == 0) return;
    tv.data(w).sel_dirty = true;
    tv.flushSelect(w);
}

/// The row of the focus after a vertical page, with the scroll.
fn pageRow(w: *Widget, n: usize, at: usize, next: bool) usize {
    const d = tv.data(w);
    const seen = page(w, n);
    if (at < seen[0] or at > seen[1]) return if (next) seen[1] else seen[0];
    const most = @max(d.vy.total - d.vy.visible, 0);
    const to = std.math.clamp(d.vy.pos + if (next) d.vy.visible else -d.vy.visible, 0, most);
    if (to != d.vy.pos) d.vy.moveTo(w, to, scroll.step_us);
    const now = page(w, n)[0];
    if (now == seen[0]) return if (next) n - 1 else 0;
    return if (next) @min(at + (now - seen[0]), n - 1) else at -| (seen[0] - now);
}

/// The shown column of the focus cell after a page to the side, with the
/// scroll, or null when the cell stays. The steps are measured in wish 9.1.
fn pageCol(w: *Widget, cols: []const usize, at: usize, next: bool) ?usize {
    const d = tv.data(w);
    const from = @round(d.vx.pos);
    const width = d.vx.visible;
    const most = @max(d.vx.total - width, 0);
    const to = std.math.clamp(from + if (next) width else -width, 0, most);
    if (@abs(to - from) < 1) {
        if (!next and from < 1) return 0;
        if (next and width >= 1) return cols.len - 1;
    }
    d.vx.moveTo(w, to, scroll.step_us);
    // The cell keeps its place in the window, so a title column stays.
    const nt = tv.titleCols(w, cols);
    if (at < nt) return at;
    const left: f64 = @floatFromInt(tv.columnX(w, cols, at));
    const right: f64 = @floatFromInt(tv.columnX(w, cols, at + 1));
    const band: f64 = @floatFromInt(tv.columnX(w, cols, nt));
    // A title column covers the place, and half of the cell is in the window.
    if (nt > 0 and left - from < band and (left + right) / 2 >= from) return columnAt(w, cols, left - from);
    // A page back and the last page begin at the edge of a column.
    var edge = to;
    if (!next or to == most) for (nt..cols.len) |i| {
        edge = @as(f64, @floatFromInt(tv.columnX(w, cols, i))) - band;
        if (edge >= to) break;
    };
    const x = left + edge - from;
    if (x < 0 and right <= from) return null;
    const col = columnAt(w, cols, x) orelse return null;
    return if (col < nt) null else col;
}

/// The shown column at `x` from the left edge of the first one. A place
/// before it is in the first one.
fn columnAt(w: *Widget, cols: []const usize, x: f64) ?usize {
    for (0..cols.len) |i| {
        if (x < @as(f64, @floatFromInt(tv.columnX(w, cols, i + 1)))) return i;
    }
    return null;
}

fn pageKey(w: *Widget, it: *ztcl.Interp, next: bool, ctrl: bool, shift: bool) ztcl.Error!void {
    const d = tv.data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const rs = try tv.rows(w, a);
    const cols = try tv.shownCols(w, a);
    if (rs.len == 0) return;
    const cells = cellMode(w);
    if (cells and cols.len == 0) return;
    const focus = d.focus orelse rs[0];
    // A closed item can hide the focus: it is then out of the view.
    const at = std.mem.indexOfScalar(*Item, rs, focus);
    var to = focus;
    if (!shift) {
        const seen = page(w, rs.len);
        const row = if (ctrl or at == null) (if (next) seen[1] else seen[0]) else pageRow(w, rs.len, at.?, next);
        to = rs[row];
    }
    if (cells) {
        const fc: Cell = d.cell_focus orelse .{ .item = focus, .col = cols[0] };
        const c = std.mem.indexOfScalar(usize, cols, fc.col) orelse 0;
        var col = c;
        if (shift and ctrl) {
            col = sideCol(w, cols, next);
        } else if (shift) {
            col = pageCol(w, cols, c, next) orelse return finish(w);
        }
        _ = tv.see(w, to);
        tv.seeColumn(w, cols[col]);
        try clickCell(w, it, .{ .item = to, .col = cols[col] }, .set);
    } else {
        if (shift and !ctrl) _ = pageCol(w, cols, 0, next);
        _ = tv.see(w, to);
        try tv.choose(w, to, .set);
    }
    finish(w);
    sendSelect(w);
}

/// The last or the first column that the view shows whole. The title columns
/// are not a part of what scrolls. Tk 9.1 counts them, and goes to a column
/// that does not show (docs/differences.md).
fn sideCol(w: *Widget, cols: []const usize, last: bool) usize {
    const d = tv.data(w);
    const nt = tv.titleCols(w, cols);
    const band = tv.columnX(w, cols, nt);
    const pos = @round(d.vx.pos);
    var pick: ?usize = null;
    for (nt..cols.len) |i| {
        const left: f64 = @floatFromInt(tv.columnX(w, cols, i) - band);
        const right: f64 = @floatFromInt(tv.columnX(w, cols, i + 1) - band);
        if (left < pos or right > pos + d.vx.visible) continue;
        if (pick == null or last) pick = i;
    }
    return pick orelse 0;
}

fn finish(w: *Widget) void {
    tv.report(w);
    tv.repaint(w);
}

/// The motion of a drag after a plain click, with the pointer at `x`, `y`.
pub fn drag(w: *Widget, it: *ztcl.Interp, x: i64, y: i64) ztcl.Error!void {
    const mode = tv.selectMode(w);
    if (mode == 0) return;
    const d = tv.data(w);
    const r = tv.rowsRect(w);
    if (r.h <= 0 or r.w <= 0) return;
    const rh: f64 = @floatFromInt(tv.rowH(w));
    const down: f64 = if (y < r.y) -rh else if (y >= r.y + r.h) rh else 0;
    const side: f64 = if (x < r.x) -5 else if (x >= r.x + r.w) 5 else 0;
    if (down != 0) d.vy.moveTo(w, std.math.clamp(d.vy.pos + down, 0, @max(d.vy.total - d.vy.visible, 0)), scroll.step_us);
    if (side != 0) d.vx.moveTo(w, std.math.clamp(d.vx.pos + side, 0, @max(d.vx.total - d.vx.visible, 0)), scroll.step_us);
    if (down != 0 or side != 0) finish(w);
    // A row that shows in part at the bottom is not a target.
    const whole: i64 = @divFloor(@as(i64, r.h), tv.rowH(w)) * tv.rowH(w);
    const bottom: i64 = r.y + (if (whole > 0) whole else @as(i64, r.h)) - 1;
    const h = tv.hitTest(w, std.math.clamp(x, r.x, r.x + r.w - 1), std.math.clamp(y, r.y, bottom));
    const item = h.item orelse return;
    if (cellMode(w)) {
        const cell: Cell = .{ .item = item, .col = h.col orelse blk: {
            var arena = std.heap.ArenaAllocator.init(w.app.gpa);
            defer arena.deinit();
            const cols = try tv.shownCols(w, arena.allocator());
            if (cols.len == 0) return;
            break :blk cols[cols.len - 1];
        } };
        return clickCell(w, it, cell, if (mode == 2) .extend else .set);
    }
    if (d.range_end == item) return;
    try tv.choose(w, item, if (mode == 2) .extend else .set);
}

/// plus, asterisk, and minus on the focus item.
pub fn expand(w: *Widget, it: *ztcl.Interp, name: []const u8) ztcl.Error!void {
    const f = tv.data(w).focus orelse return;
    const id = try it.alloc().dupe(u8, f.id);
    const open = name[0] != 'm';
    _ = try it.eval(try std.fmt.allocPrint(it.alloc(), "event generate {{{s}}} <<Treeview{s}>>{s}", .{ try it.alloc().dupe(u8, w.path), if (open) "Open" else "Close", try tv.dataArg(it, id) }));
    if (!w.alive()) return;
    // The script of the event can delete the item.
    const item = tv.data(w).items.get(id) orelse return;
    if (open) {
        openBelow(w, item, name[0] == 'a');
        return;
    }
    if (item.children.items.len > 0) tv.setOpen(w, item, false);
    if (cellMode(w)) return;
    // A focus that a closed item hides comes into view and is selected.
    var up = item.parent;
    while (up) |p| : (up = p.parent) {
        if (p == tv.data(w).root or p.open) continue;
        _ = tv.see(w, item);
        if (tv.selectMode(w) != 0) try tv.choose(w, item, .set);
        return;
    }
}

fn openBelow(w: *Widget, item: *Item, all: bool) void {
    if (item.children.items.len == 0) return;
    if (!item.open) tv.setOpen(w, item, true);
    if (all) for (item.children.items) |c| openBelow(w, c, true);
}
