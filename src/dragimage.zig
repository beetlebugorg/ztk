//! The drag picture of an item (ztk#736). A widget class gives the boxes
//! of the items of a drag through one hook, `Class.drag_items`: the
//! items at the point where the drag took the widget (the selection
//! when the point is on it, else the item under the point), each as a
//! piece of one or more boxes in the coordinates of the widget. The
//! frame of an in-app drag (`dnd.paintDrag`) paints the widget itself
//! clipped to each box, so the picture is the real item, drawn by the
//! widget at the scale of the screen: the row of a listbox or a tree,
//! the selected lines of a text, the selected text of an entry, the
//! item of a canvas.
//!
//! The hooks ask the widget through its own subcommands (`bbox`,
//! `curselection`, `selection`, `identify`, `tag ranges`, `find`), so
//! the boxes are the boxes that a script gets.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Widget = @import("widget.zig").Widget;
const geom = @import("base/geom.zig");
const Value = ztcl.Value;

/// The most boxes of a picture.
pub const max_boxes = 24;
/// The most pieces of a stack that the picture shows.
pub const max_pieces = 3;

/// The boxes of the items of a drag. Each box has the number of its
/// piece: an item of a list is one piece, and the lines of a text
/// selection are one piece of several boxes.
pub const Items = struct {
    boxes: [max_boxes]geom.Rect = undefined,
    piece: [max_boxes]u8 = undefined,
    n: usize = 0,
    /// The number of items, for the badge; can be more than the pieces.
    count: usize = 0,

    fn add(it: *Items, piece: usize, r: geom.Rect) void {
        if (it.n == max_boxes or piece >= max_pieces or r.w <= 0 or r.h <= 0) return;
        it.boxes[it.n] = r;
        it.piece[it.n] = @intCast(piece);
        it.n += 1;
    }

    /// The box around all the boxes.
    pub fn bounds(it: *const Items) geom.Rect {
        if (it.n == 0) return .{};
        var x0 = it.boxes[0].x;
        var y0 = it.boxes[0].y;
        var x1 = x0 + it.boxes[0].w;
        var y1 = y0 + it.boxes[0].h;
        for (it.boxes[1..it.n]) |r| {
            x0 = @min(x0, r.x);
            y0 = @min(y0, r.y);
            x1 = @max(x1, r.x + r.w);
            y1 = @max(y1, r.y + r.h);
        }
        return .{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 };
    }
};

pub const Hook = *const fn (w: *Widget, x: i32, y: i32, out: *Items) void;

/// Runs `path args...` and gives its result, or null on an error.
pub fn ask(w: *Widget, args: []const []const u8) ?[]const u8 {
    var words: [8]Value = undefined;
    words[0] = .{ .str = w.path };
    for (args, 1..) |a, i| words[i] = .{ .str = a };
    const it = w.app.it;
    const v = it.evalWords(words[0 .. args.len + 1]) catch return null;
    return it.str(v) catch null;
}

pub fn ints(s: []const u8, comptime n: usize) ?[n]i32 {
    var out: [n]i32 = undefined;
    var tok = std.mem.tokenizeAny(u8, s, " \t\n");
    for (&out) |*o| {
        const t = tok.next() orelse return null;
        const f = std.fmt.parseFloat(f64, t) catch return null;
        o.* = @intFromFloat(@round(f));
    }
    return out;
}

fn has(list: []const u8, item: []const u8) bool {
    var tok = std.mem.tokenizeAny(u8, list, " \t\n");
    while (tok.next()) |t| if (std.mem.eql(u8, t, item)) return true;
    return false;
}

pub fn fmtInt(buf: []u8, v: i32) []const u8 {
    return std.fmt.bufPrint(buf, "{d}", .{v}) catch "0";
}

/// The rows of a list: the selection when the point is on a selected
/// row, else the row under the point. A row is the full inner width.
pub fn listbox(w: *Widget, x: i32, y: i32, out: *Items) void {
    _ = x;
    var yb: [16]u8 = undefined;
    const at = ask(w, &.{ "nearest", fmtInt(&yb, y) }) orelse return;
    const row = std.mem.trim(u8, at, " ");
    if (row.len == 0 or std.mem.eql(u8, row, "-1")) return;
    const row_copy = w.app.gpa.dupe(u8, row) catch return;
    defer w.app.gpa.free(row_copy);
    const sel_text = ask(w, &.{"curselection"}) orelse "";
    const sel = w.app.gpa.dupe(u8, sel_text) catch return;
    defer w.app.gpa.free(sel);
    const inset = insetOf(w);
    if (has(sel, row_copy)) {
        var tok = std.mem.tokenizeAny(u8, sel, " ");
        // The row under the point first, then the other rows of the selection.
        out.count = 0;
        addRow(w, row_copy, 0, inset, out);
        out.count = 1;
        while (tok.next()) |r| {
            if (std.mem.eql(u8, r, row_copy)) continue;
            addRow(w, r, out.count, inset, out);
            out.count += 1;
        }
    } else {
        addRow(w, row_copy, 0, inset, out);
        out.count = 1;
    }
}

pub fn insetOf(w: *Widget) i32 {
    const bw = ints(ask(w, &.{ "cget", "-borderwidth" }) orelse "0", 1) orelse [1]i32{0};
    const ht = ints(ask(w, &.{ "cget", "-highlightthickness" }) orelse "0", 1) orelse [1]i32{0};
    return bw[0] + ht[0];
}

fn addRow(w: *Widget, row: []const u8, piece: usize, inset: i32, out: *Items) void {
    const b = ints(ask(w, &.{ "bbox", row }) orelse return, 4) orelse return;
    out.add(piece, .{ .x = inset, .y = b[1], .w = w.geom.w - 2 * inset, .h = b[3] });
}

/// The rows of a tree: the selection when the point is on a selected
/// item, else the item under the point.
pub fn treeview(w: *Widget, x: i32, y: i32, out: *Items) void {
    var xb: [16]u8 = undefined;
    var yb: [16]u8 = undefined;
    const at = ask(w, &.{ "identify", "item", fmtInt(&xb, x), fmtInt(&yb, y) }) orelse return;
    if (at.len == 0) return;
    const item = w.app.gpa.dupe(u8, at) catch return;
    defer w.app.gpa.free(item);
    const sel_text = ask(w, &.{"selection"}) orelse "";
    const sel = w.app.gpa.dupe(u8, sel_text) catch return;
    defer w.app.gpa.free(sel);
    addItem(w, item, 0, out);
    out.count = 1;
    if (!has(sel, item)) return;
    var tok = std.mem.tokenizeAny(u8, sel, " ");
    while (tok.next()) |i| {
        if (std.mem.eql(u8, i, item)) continue;
        // An item that is not in view has no box, but it counts.
        addItem(w, i, out.count, out);
        out.count += 1;
    }
}

fn addItem(w: *Widget, item: []const u8, piece: usize, out: *Items) void {
    const b = ints(ask(w, &.{ "bbox", item }) orelse return, 4) orelse return;
    out.add(piece, .{ .x = b[0], .y = b[1], .w = b[2], .h = b[3] });
}

/// The selected text, one box for each display line, when the point is
/// in the selection; else the word under the point.
pub fn text(w: *Widget, x: i32, y: i32, out: *Items) void {
    var pb: [40]u8 = undefined;
    const point = std.fmt.bufPrint(&pb, "@{d},{d}", .{ x, y }) catch return;
    var first: []const u8 = "";
    var last: []const u8 = "";
    var fb: [64]u8 = undefined;
    var lb: [64]u8 = undefined;
    const ranges = ask(w, &.{ "tag", "ranges", "sel" }) orelse "";
    var in_sel = false;
    if (ranges.len > 0) {
        if (ask(w, &.{ "compare", point, ">=", "sel.first" })) |a| if (std.mem.eql(u8, a, "1")) {
            if (ask(w, &.{ "compare", point, "<", "sel.last" })) |c| in_sel = std.mem.eql(u8, c, "1");
        };
    }
    if (in_sel) {
        first = copy(&fb, ask(w, &.{ "index", "sel.first" }) orelse return);
        last = copy(&lb, ask(w, &.{ "index", "sel.last" }) orelse return);
    } else {
        var wb: [48]u8 = undefined;
        var eb: [48]u8 = undefined;
        const ws = std.fmt.bufPrint(&wb, "{s} wordstart", .{point}) catch return;
        const we = std.fmt.bufPrint(&eb, "{s} wordend", .{point}) catch return;
        first = copy(&fb, ask(w, &.{ "index", ws }) orelse return);
        last = copy(&lb, ask(w, &.{ "index", we }) orelse return);
    }
    out.count = 1;
    lines(w, first, last, out);
}

fn copy(buf: []u8, s: []const u8) []const u8 {
    const n = @min(buf.len, s.len);
    @memcpy(buf[0..n], s[0..n]);
    return buf[0..n];
}

/// One box for each display line from `first` to `last`.
fn lines(w: *Widget, first: []const u8, last: []const u8, out: *Items) void {
    var cur_buf: [64]u8 = undefined;
    var cur = copy(&cur_buf, first);
    var guard: usize = 0;
    while (guard < max_boxes) : (guard += 1) {
        const line = ints(ask(w, &.{ "dlineinfo", cur }) orelse return, 5) orelse return;
        const start = ints(ask(w, &.{ "bbox", cur }) orelse return, 4) orelse return;
        var eb: [80]u8 = undefined;
        const line_end = std.fmt.bufPrint(&eb, "{s} display lineend", .{cur}) catch return;
        const cmp: []const u8 = ask(w, &.{ "compare", line_end, ">=", last }) orelse "1";
        const end_is_last = cmp.len > 0 and cmp[0] == '1';
        var x1 = line[0] + line[2];
        if (end_is_last) {
            if (ints(ask(w, &.{ "bbox", last }) orelse "", 4)) |e| {
                if (e[1] == line[1] or e[1] < line[1] + line[3]) x1 = e[0];
            }
        }
        out.add(0, .{ .x = start[0], .y = line[1], .w = @max(x1 - start[0], 2), .h = line[3] });
        if (end_is_last) return;
        var nb: [80]u8 = undefined;
        const next = std.fmt.bufPrint(&nb, "{s} +1 display lines linestart", .{cur}) catch return;
        cur = copy(&cur_buf, ask(w, &.{ "index", next }) orelse return);
    }
}

/// The selected text of an entry, a `ttk::entry`, a combobox, or a
/// spinbox, when the point is on it; else nothing, for a picture of the
/// whole widget.
pub fn entry(w: *Widget, x: i32, y: i32, out: *Items) void {
    _ = y;
    const present = ask(w, &.{ "selection", "present" }) orelse return;
    if (!std.mem.eql(u8, present, "1")) return;
    const a = (ints(ask(w, &.{ "index", "sel.first" }) orelse return, 1) orelse return)[0];
    const z = (ints(ask(w, &.{ "index", "sel.last" }) orelse return, 1) orelse return)[0];
    var pb: [24]u8 = undefined;
    const p = std.fmt.bufPrint(&pb, "@{d}", .{x}) catch return;
    const at = (ints(ask(w, &.{ "index", p }) orelse return, 1) orelse return)[0];
    if (at < a or at >= z) return;
    var ab: [16]u8 = undefined;
    var zb: [16]u8 = undefined;
    const b0 = ints(ask(w, &.{ "bbox", fmtInt(&ab, a) }) orelse return, 4) orelse return;
    const b1 = ints(ask(w, &.{ "bbox", fmtInt(&zb, z - 1) }) orelse return, 4) orelse return;
    out.count = 1;
    out.add(0, .{ .x = b0[0], .y = b0[1], .w = @max(b1[0] + b1[2] - b0[0], 2), .h = b0[3] });
}

/// The item of a canvas under the point (`current`, else the topmost item
/// that overlaps the point).
pub fn canvas(w: *Widget, x: i32, y: i32, out: *Items) void {
    var id = ask(w, &.{ "find", "withtag", "current" }) orelse "";
    var ib: [24]u8 = undefined;
    if (id.len == 0) {
        var xb: [16]u8 = undefined;
        var yb: [16]u8 = undefined;
        var xb2: [16]u8 = undefined;
        var yb2: [16]u8 = undefined;
        const cx = ask(w, &.{ "canvasx", fmtInt(&xb, x) }) orelse return;
        const cxs = copy(&xb2, cx);
        const cy = ask(w, &.{ "canvasy", fmtInt(&yb, y) }) orelse return;
        const cys = copy(&yb2, cy);
        const all = ask(w, &.{ "find", "overlapping", cxs, cys, cxs, cys }) orelse return;
        var tok = std.mem.tokenizeAny(u8, all, " ");
        var top: []const u8 = "";
        while (tok.next()) |t| top = t;
        id = top;
    }
    if (id.len == 0) return;
    const ids = copy(&ib, std.mem.trim(u8, id, " "));
    const b = ints(ask(w, &.{ "bbox", ids }) orelse return, 4) orelse return;
    // The box of the canvas is in canvas coordinates; the view moves it.
    const ox = ints(ask(w, &.{ "canvasx", "0" }) orelse "0", 1) orelse [1]i32{0};
    const oy = ints(ask(w, &.{ "canvasy", "0" }) orelse "0", 1) orelse [1]i32{0};
    out.count = 1;
    out.add(0, .{ .x = b[0] - ox[0], .y = b[1] - oy[0], .w = b[2] - b[0], .h = b[3] - b[1] });
}
