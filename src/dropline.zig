//! The insert line of a drop target (ztk#736). While an in-app drag is
//! over a target, a widget class can show where the drop goes in it
//! through one hook, `Class.drop_line`: the gap between two items that is
//! nearest to the point, as a box of the width of the items and of no
//! height, in the coordinates of the widget. The frame of the drag
//! (`dnd.paintDrag`) draws the line there in the accent color of the
//! theme. The gap is the one before the item under the point when the
//! point is in the upper half of the item, else the one after it, so a
//! drop script finds the same gap with `nearest` (or `identify item`) and
//! `bbox`.
//!
//! The hooks ask the widget through its own subcommands, as the hooks of
//! the drag picture do (`dragimage.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Widget = @import("widget.zig").Widget;
const geom = @import("base/geom.zig");
const di = @import("dragimage.zig");

pub const Hook = *const fn (w: *Widget, x: i32, y: i32) ?geom.Rect;

/// The gap above or below the box `b` (x, y, w, h), for the point y.
fn gap(b: [4]i32, y: i32, x0: i32, width: i32) geom.Rect {
    const at = if (y < b[1] + @divTrunc(b[3], 2)) b[1] else b[1] + b[3];
    return .{ .x = x0, .y = at, .w = width, .h = 0 };
}

/// The gap between two rows of a list, of the full inner width. Below
/// the last row, the gap after it.
pub fn listbox(w: *Widget, x: i32, y: i32) ?geom.Rect {
    _ = x;
    var yb: [16]u8 = undefined;
    const at = di.ask(w, &.{ "nearest", di.fmtInt(&yb, y) }) orelse return null;
    const row = std.mem.trim(u8, at, " ");
    if (row.len == 0 or std.mem.eql(u8, row, "-1")) return null;
    var rb: [16]u8 = undefined;
    const row_copy = rb[0..@min(row.len, rb.len)];
    @memcpy(row_copy, row[0..row_copy.len]);
    const b = di.ints(di.ask(w, &.{ "bbox", row_copy }) orelse return null, 4) orelse return null;
    const inset = di.insetOf(w);
    return gap(b, y, inset, w.geom.w - 2 * inset);
}

/// The gap between two items of a tree, from the left of the item to the
/// right edge, so the line shows the level of the item.
pub fn treeview(w: *Widget, x: i32, y: i32) ?geom.Rect {
    var xb: [16]u8 = undefined;
    var yb: [16]u8 = undefined;
    const at = di.ask(w, &.{ "identify", "item", di.fmtInt(&xb, x), di.fmtInt(&yb, y) }) orelse return null;
    if (at.len == 0) return null;
    var ib: [64]u8 = undefined;
    const item = ib[0..@min(at.len, ib.len)];
    @memcpy(item, at[0..item.len]);
    const b = di.ints(di.ask(w, &.{ "bbox", item }) orelse return null, 4) orelse return null;
    return gap(b, y, b[0], b[2]);
}
