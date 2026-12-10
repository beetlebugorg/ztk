//! The row check of the segmented control. Tk apps make a segmented
//! control from a row of `radiobutton -indicatoron 0`, or of
//! `ttk::radiobutton -style Toolbutton`, with one `-variable`. This file
//! finds such rows and gives each button of a row the style class
//! `segmented`, so that the rules of the theme for `.segmented` draw it.
//!
//! A row is two or more of these buttons with the same `-variable` and
//! the same parent, next to each other in the manager of the parent: in
//! the packing list with the same side `left` or `right`, or in one grid
//! row with the column of one directly after the column span of the
//! other. Another widget between two buttons ends the row.
//!
//! A change of `-variable`, `-indicatoron`, or `-style`, a `pack` or a
//! `grid` command, and a `destroy` set `App.segments_pending`. The next
//! frame walks the widget tree once, before the style pass. A button in
//! a row gets the class and `Widget.segment_auto`. A button with
//! `segment_auto` that left its row loses the class. A button with
//! `Widget.segment_off` (after `ztk::class PATH remove segmented`) is
//! never changed, and a class from `ztk::class PATH add segmented` has no
//! `segment_auto`, so the check never removes it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const widget = @import("widget.zig");
const options = @import("options.zig");
const pack = @import("pack.zig");
const grid = @import("grid.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;

const class_name = "segmented";

/// Checks each row of the app and clears `App.segments_pending`.
pub fn sync(app: *App) void {
    app.segments_pending = false;
    const root = app.root orelse return;
    visit(root);
}

fn visit(p: *Widget) void {
    if (!p.alive()) return;
    checkChildren(p);
    for (p.children.items) |c| visit(c);
}

/// True for a button that can be a segment: a classic radiobutton with
/// `-indicatoron 0`, or a `ttk::radiobutton` with the style `Toolbutton`.
pub fn isSegment(w: *const Widget) bool {
    if (!w.alive()) return false;
    if (w.class.ttk) return std.mem.eql(u8, w.class.command, "ttk::radiobutton") and std.mem.eql(u8, w.styleType(), "Toolbutton");
    if (!std.mem.eql(u8, w.class.command, "radiobutton")) return false;
    const v = options.get(w, "-indicatoron").value;
    return v == .boolean and !v.boolean;
}

/// The global name of `-variable`, with no leading `::`.
fn varName(w: *const Widget) []const u8 {
    const s = options.get(w, "-variable").text;
    return if (std.mem.startsWith(u8, s, "::")) s[2..] else s;
}

/// True when `a` and `b` are segments of one parent with one variable.
fn pairs(p: *const Widget, a: *const Widget, b: *const Widget) bool {
    if (a.parent != p or b.parent != p) return false;
    if (!isSegment(a) or !isSegment(b)) return false;
    return std.mem.eql(u8, varName(a), varName(b));
}

/// Marks the children of `p` that are in a row, and applies the marks.
fn checkChildren(p: *Widget) void {
    const kids = p.children.items;
    if (kids.len == 0) return;
    for (kids) |c| c.segment_mark = false;
    var any = false;
    // A row of pack: neighbors in the packing list with one side.
    const list = pack.order(p);
    if (list.len > 1) for (list[0 .. list.len - 1], list[1..]) |a, b| {
        const sa = pack.sideOf(a) orelse continue;
        const sb = pack.sideOf(b) orelse continue;
        if (sa != sb or (sa != .left and sa != .right)) continue;
        if (!pairs(p, a, b)) continue;
        a.segment_mark = true;
        b.segment_mark = true;
        any = true;
    };
    // A row of grid: one row, and the column of one directly after the other.
    const slaves = grid.slavesOf(p);
    for (slaves) |a| {
        if (!isSegment(a)) continue;
        const ca = grid.managedCell(a) orelse continue;
        if (ca.rowspan != 1) continue;
        for (slaves) |b| {
            if (a == b or !isSegment(b)) continue;
            const cb = grid.managedCell(b) orelse continue;
            if (cb.rowspan != 1 or cb.row != ca.row) continue;
            if (@as(u32, ca.column) + ca.columnspan != cb.column) continue;
            if (!pairs(p, a, b)) continue;
            a.segment_mark = true;
            b.segment_mark = true;
            any = true;
        }
    }
    for (kids) |c| {
        if (!any and !c.segment_auto) continue;
        apply(c, c.segment_mark);
    }
}

/// Adds or removes the class of the row check on one button.
fn apply(w: *Widget, in_row: bool) void {
    if (w.segment_off or !w.alive()) return;
    const gpa = w.app.gpa;
    var idx: ?usize = null;
    for (w.classes.items, 0..) |cl, i| if (std.mem.eql(u8, cl, class_name)) {
        idx = i;
    };
    if (in_row) {
        if (idx != null) return;
        const owned = gpa.dupe(u8, class_name) catch return;
        w.classes.append(gpa, owned) catch {
            gpa.free(owned);
            return;
        };
        w.segment_auto = true;
    } else {
        if (!w.segment_auto) return;
        w.segment_auto = false;
        const i = idx orelse return;
        gpa.free(w.classes.orderedRemove(i));
    }
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}
