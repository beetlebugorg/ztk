//! The typed functions of the calls of the text of an entry (get, insert,
//! delete, icursor, selection) and of the move and the coordinates of the
//! items of a canvas (src/api/calls.zig, ztk#2250). For an entry or a
//! canvas, each one calls the code of the widget with its arguments: no
//! words of Tcl, no lookup of a command, and no compare of a subcommand
//! name. A spinbox or a combobox of ttk, which has its own code, gets the
//! words of the call through its widget command, so both paths give the
//! same result. The C ABI and the bindings run them through the adapter
//! (src/api/adapt.zig), which spends the compute unit of the call.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const entry = @import("../widgets/entry.zig");
const canvas = @import("../canvas/canvas.zig");
const canvas_cmds = @import("../canvas/subcommands.zig");
const canvas_search = @import("../canvas/search.zig");

const Widget = widget.Widget;
const Value = ztcl.Value;
const Error = ztcl.Error;

fn s(word: []const u8) Value {
    return .{ .str = word };
}

/// The widget command of `w` with `words`, for a class with no code here.
fn viaCommand(w: *Widget, words: []const Value) Error!Value {
    return widget.runOn(w, w.app.it, words, null);
}

/// The text of an entry (`$w get`).
pub fn entryGet(w: *Widget) Error![]const u8 {
    if (entry.isEntry(w)) return entry.dataOf(w).edit.text();
    return w.app.it.str(try viaCommand(w, &.{ s(w.path), s("get") }));
}

/// `$w insert index text`.
pub fn entryInsert(w: *Widget, index: []const u8, text: []const u8) Error!void {
    if (!entry.isEntry(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("insert"), s(index), s(text) });
        return;
    }
    const it = w.app.it;
    const at = try entry.parseIndex(w, it, s(index));
    if (!entry.isNormal(w)) return;
    entry.forgetHistory(w);
    // The text goes in the heap of the interpreter, as in the path of
    // Tcl: a validation script can keep it.
    entry.dataOf(w).var_failed = false;
    entry.insertChars(w, at, try it.alloc().dupe(u8, text));
    try entry.checkEdit(w);
}

/// `$w delete first last`.
pub fn entryDelete(w: *Widget, first: []const u8, last: []const u8) Error!void {
    if (!entry.isEntry(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("delete"), s(first), s(last) });
        return;
    }
    const it = w.app.it;
    const a = try entry.parseIndex(w, it, s(first));
    const b = try entry.parseIndex(w, it, s(last));
    if (!entry.isNormal(w)) return;
    entry.forgetHistory(w);
    entry.dataOf(w).var_failed = false;
    entry.deleteChars(w, a, b);
    try entry.checkEdit(w);
}

/// `$w icursor index`.
pub fn entrySetCursor(w: *Widget, index: []const u8) Error!void {
    if (!entry.isEntry(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("icursor"), s(index) });
        return;
    }
    const at = try entry.parseIndex(w, w.app.it, s(index));
    entry.dataOf(w).edit.caret = at;
    entry.restartCaret(w);
}

/// `$w selection range first last`.
pub fn entrySelect(w: *Widget, first: []const u8, last: []const u8) Error!void {
    if (!entry.isEntry(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("selection"), s("range"), s(first), s(last) });
        return;
    }
    const it = w.app.it;
    // wish reads the end first, so a bad end is the error.
    const b = try entry.parseIndex(w, it, s(last));
    const a = try entry.parseIndex(w, it, s(first));
    if (w.state.disabled) return;
    entry.dataOf(w).edit.select(a, b);
    entry.changed(w);
}

/// `$w selection clear`.
pub fn entryClearSelection(w: *Widget) Error!void {
    if (!entry.isEntry(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("selection"), s("clear") });
        return;
    }
    if (w.state.disabled) return;
    entry.dataOf(w).edit.clearSelection();
    entry.changed(w);
}

/// `$w move tagOrId dx dy` of a canvas.
pub fn canvasMove(w: *Widget, item: []const u8, dx: i32, dy: i32) Error!void {
    const it = w.app.it;
    if (!canvas.isCanvas(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("move"), s(item), .{ .int = dx }, .{ .int = dy } });
        return;
    }
    const list = try canvas_search.matching(w, it, s(item));
    try canvas_cmds.moveItems(w, it, list, @floatFromInt(dx), @floatFromInt(dy));
}

/// `$w coords tagOrId coords` of a canvas, with the list of coordinates.
pub fn canvasCoords(w: *Widget, item: []const u8, coords: []const u8) Error!void {
    const it = w.app.it;
    if (!canvas.isCanvas(w)) {
        _ = try viaCommand(w, &.{ s(w.path), s("coords"), s(item), s(coords) });
        return;
    }
    const x = (try canvas_search.first(w, it, s(item))) orelse return;
    try canvas_cmds.coordsOf(w, it, x, &.{s(coords)});
}
