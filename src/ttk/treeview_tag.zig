//! The parts of `ttk::treeview tag` that Tk 9.1 adds: `tag delete`,
//! `tag cell add|has|remove`, and the options of `tag configure`.
//!
//! The tags of the cells are a map from a cell to its list of tag
//! names, beside the `-tags` of the items. A tag of an item does not
//! tag its cells. `tag cell has` gives the cells in the order of the
//! tree, and in each item in the order of the columns. `tag delete`
//! removes a tag from each item and each cell and drops its options and
//! its bindings.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const tv = @import("treeview.zig");
const sel9 = @import("treeview_sel.zig");

const Widget = widget.Widget;
const Value = ztcl.Value;
const Cell = tv.Cell;

/// The subcommands of `tag` in Tcl 9.
pub const ops = [_][]const u8{ "add", "bind", "cell", "configure", "delete", "has", "names", "remove" };

/// The options of a tag in Tcl 9.
pub const opts = [_][]const u8{ "-image", "-imageanchor", "-background", "-stripedbackground", "-foreground", "-font", "-padding" };

/// The tag names of a cell: a list in a string, or empty.
pub fn cellTags(d: *const tv.Data, c: Cell) []const u8 {
    return d.cell_tags.get(c) orelse "";
}

fn hasName(it: *ztcl.Interp, list: []const u8, tn: []const u8) bool {
    const words = it.list(.{ .str = list }) catch return false;
    for (words) |v| if (std.mem.eql(u8, it.str(v) catch continue, tn)) return true;
    return false;
}

/// Sets the tag list of a cell; an empty list drops the cell from the map.
fn setCellTags(w: *Widget, c: Cell, list: []const u8) !void {
    const d = tv.data(w);
    const gpa = w.app.gpa;
    if (d.cell_tags.fetchSwapRemove(c)) |old| gpa.free(old.value);
    if (list.len > 0) try d.cell_tags.put(gpa, c, try gpa.dupe(u8, list));
}

fn dropName(w: *Widget, it: *ztcl.Interp, c: Cell, tn: []const u8) ztcl.Error!void {
    const cur = cellTags(tv.data(w), c);
    if (!hasName(it, cur, tn)) return;
    const a = it.alloc();
    var l: std.ArrayList(Value) = .empty;
    for (try it.list(.{ .str = cur })) |v| if (!std.mem.eql(u8, try it.str(v), tn)) try l.append(a, v);
    setCellTags(w, c, try it.str(try ztcl.value.newList(a, l.items))) catch return error.OutOfMemory;
}

/// Takes a tag from each cell.
pub fn dropAll(w: *Widget, it: *ztcl.Interp, tn: []const u8) ztcl.Error!void {
    const d = tv.data(w);
    const keys = try it.alloc().dupe(Cell, d.cell_tags.keys());
    for (keys) |c| try dropName(w, it, c, tn);
}

/// Drops the cells of an item.
pub fn dropItem(w: *Widget, item: *const tv.Item) void {
    const d = tv.data(w);
    var k: usize = 0;
    while (k < d.cell_tags.count()) {
        if (d.cell_tags.keys()[k].item == item) {
            w.app.gpa.free(d.cell_tags.values()[k]);
            d.cell_tags.swapRemoveAt(k);
        } else k += 1;
    }
}

/// Drops each cell tag, as a change of `-columns` does.
pub fn clear(w: *Widget) void {
    const d = tv.data(w);
    for (d.cell_tags.values()) |v| w.app.gpa.free(v);
    d.cell_tags.clearRetainingCapacity();
}

pub fn deinit(w: *Widget) void {
    clear(w);
    tv.data(w).cell_tags.deinit(w.app.gpa);
}

/// `tag cell add|has|remove`.
pub fn cell(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag cell option ?arg ...?\"", .{w.path});
    const sub = [_][]const u8{ "add", "has", "remove" };
    const k = try tv.pickCommand(it, try it.str(argv[3]), &sub);
    const args = argv[4..];
    switch (k) {
        0 => {
            if (args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag cell add tagName cells\"", .{w.path});
            const tn = try it.str(args[0]);
            const cells = try sel9.parseCellsOr(w, it, args[1], "cannot tag root item");
            for (cells) |c| {
                const cur = cellTags(tv.data(w), c);
                if (hasName(it, cur, tn)) continue;
                var l: std.ArrayList(Value) = .empty;
                try l.appendSlice(a, try it.list(.{ .str = cur }));
                try l.append(a, .{ .str = tn });
                setCellTags(w, c, try it.str(try ztcl.value.newList(a, l.items))) catch return error.OutOfMemory;
            }
            tv.repaint(w);
            return Value.empty;
        },
        1 => {
            if (args.len != 1 and args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag cell has tagName ?cell?\"", .{w.path});
            const tn = try it.str(args[0]);
            const d = tv.data(w);
            if (args.len == 2) {
                const c = try sel9.parseCellOr(w, it, args[1], "cannot tag root item");
                return .{ .int = @intFromBool(hasName(it, cellTags(d, c), tn)) };
            }
            var keys: std.ArrayList(Cell) = .empty;
            for (d.cell_tags.keys(), d.cell_tags.values()) |c, v| if (hasName(it, v, tn)) try keys.append(a, c);
            const sorted = try sel9.treeOrder(w, a, keys.items);
            const out = try a.alloc(Value, sorted.len);
            for (sorted, out) |c, *o| o.* = try sel9.cellValue(it, d, c);
            return try ztcl.value.newList(a, out);
        },
        else => {
            if (args.len != 1 and args.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} tag cell remove tagName ?cells?\"", .{w.path});
            const tn = try it.str(args[0]);
            if (args.len == 1) try dropAll(w, it, tn) else for (try sel9.parseCellsOr(w, it, args[1], "cannot tag root item")) |c| try dropName(w, it, c, tn);
            tv.repaint(w);
            return Value.empty;
        },
    }
}
