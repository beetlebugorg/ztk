//! The precompiled paths of the C ABI: a typed function for a call of
//! src/api/calls.zig, which the generated ABI function tries before it
//! makes the words of Tcl (tools/api-gen/calls.zig).
//!
//! The method dispatch of objc_msgSend is the model. A function checks the
//! class of the widget, as objc_msgSend checks the isa of the object, and
//! then calls the code of the widget with typed arguments: no words of
//! Tcl, no lookup of a command, no compare of a subcommand name, and no
//! copy of a result that the widget owns. For a widget of another class,
//! or when Tcl must see the call (a trace), it returns null, and the ABI
//! function takes the path of Tcl, so both paths give the same result.
//!
//! A function has the name of its call, the handle of the widget and the
//! positional arguments of the call in their C types, and gives
//! `Error!?Result`, or `Error!bool` for a call with no result: true when
//! it ran the call. `Ui.fastWidget` gives the widget and spends the one
//! compute unit of the call, as the path of Tcl does.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const abi = @import("abi.zig");
const entry = @import("widgets/entry.zig");
const pack_mod = @import("pack.zig");
const grid_mod = @import("grid.zig");
const canvas = @import("canvas/canvas.zig");
const canvas_cmds = @import("canvas/subcommands.zig");
const canvas_search = @import("canvas/search.zig");
const options = @import("options.zig");
const num = @import("base/num.zig");
const api_types = @import("api/types.zig");

const Ui = abi.Ui;
const Error = abi.Error;

/// The text of an entry (`$w get`), which the entry owns.
pub fn entry_get(ui: *Ui, h: u64) Error!?[]const u8 {
    const w = (try ui.fastWidget(h)) orelse return null;
    if (!entry.isEntry(w)) return null;
    return entry.dataOf(w).edit.text();
}

/// `$w insert index text` of an entry.
pub fn entry_insert(ui: *Ui, h: u64, index: [*:0]const u8, text: [*:0]const u8) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!entry.isEntry(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    const at = entry.parseIndex(w, app.it, .{ .str = std.mem.span(index) }) catch |e| return abi.refused(e);
    if (!entry.isNormal(w)) return true;
    entry.forgetHistory(w);
    // The text goes in the heap of the interpreter, as in the path of
    // Tcl: a validation script can keep it.
    entry.insertChars(w, at, app.it.alloc().dupe(u8, std.mem.span(text)) catch return error.OutOfMemory);
    return true;
}

/// `$w delete first last` of an entry.
pub fn entry_delete(ui: *Ui, h: u64, first: [*:0]const u8, last: [*:0]const u8) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!entry.isEntry(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    const a = entry.parseIndex(w, app.it, .{ .str = std.mem.span(first) }) catch |e| return abi.refused(e);
    const b = entry.parseIndex(w, app.it, .{ .str = std.mem.span(last) }) catch |e| return abi.refused(e);
    if (!entry.isNormal(w)) return true;
    entry.forgetHistory(w);
    entry.deleteChars(w, a, b);
    return true;
}

/// `$w icursor index` of an entry.
pub fn entry_set_cursor(ui: *Ui, h: u64, index: [*:0]const u8) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!entry.isEntry(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    const at = entry.parseIndex(w, app.it, .{ .str = std.mem.span(index) }) catch |e| return abi.refused(e);
    entry.dataOf(w).edit.caret = at;
    entry.restartCaret(w);
    return true;
}

/// `$w selection range first last` of an entry.
pub fn entry_select(ui: *Ui, h: u64, first: [*:0]const u8, last: [*:0]const u8) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!entry.isEntry(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    // wish reads the end first, so a bad end is the error.
    const b = entry.parseIndex(w, app.it, .{ .str = std.mem.span(last) }) catch |e| return abi.refused(e);
    const a = entry.parseIndex(w, app.it, .{ .str = std.mem.span(first) }) catch |e| return abi.refused(e);
    if (w.state.disabled) return true;
    entry.dataOf(w).edit.select(a, b);
    entry.changed(w);
    return true;
}

/// `$w selection clear` of an entry.
pub fn entry_clear_selection(ui: *Ui, h: u64) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!entry.isEntry(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    if (w.state.disabled) return true;
    entry.dataOf(w).edit.clearSelection();
    entry.changed(w);
    return true;
}

/// `pack configure $w` with the options of the call, a
/// `ztk_pack_options`. The words of Tcl run for `-in`, `-before`, and
/// `-after`, for a value that the path of Tcl refuses (an enum out of
/// range or a negative pad, with its message), and when the `pack` command
/// is not the one of ztk or has a trace.
pub fn pack(ui: *Ui, h: u64, o: anytype) Error!bool {
    if (o.in_ != 0 or o.before != 0 or o.after != 0) return false;
    const app = ui.app;
    const it = app.it;
    if (!ownCommand(it, &ui.pack_cmd, "pack", &pack_mod.command)) return false;
    var p: pack_mod.Opts = .{};
    if (o.set_side) p.side = switch (std.enums.fromInt(api_types.Side, o.side) orelse return false) {
        inline else => |t| @field(pack_mod.Side, @tagName(t)),
    };
    if (o.set_fill) p.fill = switch (std.enums.fromInt(api_types.Fill, o.fill) orelse return false) {
        .none => .{},
        .x => .{ .x = true },
        .y => .{ .y = true },
        .both => .{ .x = true, .y = true },
    };
    if (o.set_expand) p.expand = o.expand;
    if (o.set_anchor) p.anchor = switch (std.enums.fromInt(api_types.Anchor, o.anchor) orelse return false) {
        inline else => |t| @field(options.Anchor, @tagName(t)),
    };
    if (o.set_padx or o.set_padx_right) {
        const a = pixels(app, o.padx) orelse return false;
        p.padx = .{ a, if (o.set_padx_right) pixels(app, o.padx_right) orelse return false else a };
    }
    if (o.set_pady or o.set_pady_bottom) {
        const a = pixels(app, o.pady) orelse return false;
        p.pady = .{ a, if (o.set_pady_bottom) pixels(app, o.pady_bottom) orelse return false else a };
    }
    if (o.set_ipadx) p.ipadx = pixels(app, o.ipadx) orelse return false;
    if (o.set_ipady) p.ipady = pixels(app, o.ipady) orelse return false;
    const w = try ui.widget(h);
    // One compute unit for the call, as `pack` through Tcl.
    if (it.compute_limit == 0) it.limitOut() catch |e| return abi.refused(e);
    it.compute_limit -= 1;
    app.enter();
    defer app.leave();
    pack_mod.packWidget(it, app, w, p) catch |e| return abi.refused(e);
    return true;
}

/// A pad of a call in pixels, as `-padx` of Tcl gives it from the word of
/// the integer, or null for a value that Tcl refuses.
fn pixels(app: anytype, v: i64) ?i32 {
    // An integer with no unit is a count of pixels: parsePixels of its
    // text gives the same number, clamped to the same bound, so the call
    // needs no text.
    _ = app;
    const px = num.px(v);
    return if (px < 0) null else px;
}

/// `$w move tagOrId dx dy` of a canvas, with the numbers as they are.
pub fn canvas_move(ui: *Ui, h: u64, item: [*:0]const u8, dx: i64, dy: i64) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!canvas.isCanvas(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    const it = app.it;
    const list = canvas_search.matching(w, it, .{ .str = std.mem.span(item) }) catch |e| return abi.refused(e);
    canvas_cmds.moveItems(w, it, list, @floatFromInt(dx), @floatFromInt(dy)) catch |e| return abi.refused(e);
    return true;
}

/// `$w coords tagOrId coords` of a canvas, with the list of coordinates.
pub fn canvas_coords(ui: *Ui, h: u64, item: [*:0]const u8, coords: [*:0]const u8) Error!bool {
    const w = (try ui.fastWidget(h)) orelse return false;
    if (!canvas.isCanvas(w)) return false;
    const app = ui.app;
    app.enter();
    defer app.leave();
    const it = app.it;
    const x = (canvas_search.first(w, it, .{ .str = std.mem.span(item) }) catch |e| return abi.refused(e)) orelse return true;
    canvas_cmds.coordsOf(w, it, x, &.{.{ .str = std.mem.span(coords) }}) catch |e| return abi.refused(e);
    return true;
}

/// True when the command `name` is the native command `f` of ztk with no
/// trace, so a typed path does what a call of it through Tcl does.
fn ownCommand(it: anytype, cache: *abi.CommandCache, name: []const u8, f: anytype) bool {
    // The command of the name stays the same for one epoch of the
    // interp: the epoch changes when a command is added, renamed, or
    // deleted, as for the command sites of the VM.
    if (cache.epoch != it.epoch) {
        cache.cmd = it.findCommand(name);
        cache.epoch = it.epoch;
    }
    const cmd = cache.cmd orelse return false;
    if (cmd.traces != null or it.exec_hooks.items.len != 0) return false;
    return switch (cmd.impl) {
        .native => |g| g == f,
        else => false,
    };
}

/// `grid configure $w` with the options of the call, a
/// `ztk_grid_options`. The words of Tcl run for `-in`, for a value that
/// the path of Tcl refuses (a row, a column, or a span out of range, or a
/// negative pad, with its message), and when the `grid` command is not
/// the one of ztk or has a trace.
pub fn grid(ui: *Ui, h: u64, o: anytype) Error!bool {
    if (o.in_ != 0) return false;
    const app = ui.app;
    const it = app.it;
    if (!ownCommand(it, &ui.grid_cmd, "grid", &grid_mod.command)) return false;
    var g: grid_mod.Opts = .{};
    if (o.set_row) g.row = gridIndex(o.row, 0) orelse return false;
    if (o.set_column) g.column = gridIndex(o.column, 0) orelse return false;
    if (o.set_rowspan) g.rowspan = gridIndex(o.rowspan, 1) orelse return false;
    if (o.set_columnspan) g.columnspan = gridIndex(o.columnspan, 1) orelse return false;
    if (o.set_padx or o.set_padx_right) {
        const a = pixels(app, o.padx) orelse return false;
        g.padx = .{ a, if (o.set_padx_right) pixels(app, o.padx_right) orelse return false else a };
    }
    if (o.set_pady or o.set_pady_bottom) {
        const a = pixels(app, o.pady) orelse return false;
        g.pady = .{ a, if (o.set_pady_bottom) pixels(app, o.pady_bottom) orelse return false else a };
    }
    if (o.set_ipadx) g.ipadx = pixels(app, o.ipadx) orelse return false;
    if (o.set_ipady) g.ipady = pixels(app, o.ipady) orelse return false;
    const w = try ui.widget(h);
    // One compute unit for the call, as `grid` through Tcl.
    if (it.compute_limit == 0) it.limitOut() catch |e| return abi.refused(e);
    it.compute_limit -= 1;
    app.enter();
    defer app.leave();
    if (o.sticky) |s| g.sticky = grid_mod.parseSticky(it, std.mem.span(s)) catch |e| return abi.refused(e);
    if (w.isToplevel()) return abi.refused(it.fail("can't manage \"{s}\": it's a top-level window", .{w.path}));
    _ = grid_mod.place(it, app, &.{.{ .str = w.path }}, w, g) catch |e| return abi.refused(e);
    return true;
}

/// A row, a column, or a span of `grid`, or null out of the range of Tcl.
fn gridIndex(v: i64, min: i64) ?i64 {
    return if (v < min or v > 10000) null else v;
}
