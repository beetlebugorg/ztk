//! Links between a widget and a global Tcl variable, for options such as
//! `-variable`. A link is a write trace with the script `command path`,
//! where `command` is a native command of `::ztk::priv`. The name is the
//! global name, as Tk reads it. The trace goes through the native
//! `trace` command, so a script that renames `trace` does not change it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("widget.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

fn words(w: *const Widget, name: []const u8, command: []const u8, verb: []const u8, tops: []const u8) [6]Value {
    const a = w.app.it.alloc();
    const script = widget.traceScript(a, command, w.path);
    return .{ .{ .str = "trace" }, .{ .str = verb }, .{ .str = "variable" }, .{ .str = name }, .{ .str = tops }, .{ .str = script } };
}

/// The operations of a link trace. A label, a checkbutton, a
/// radiobutton, or a scale also watches `unset`: an unset removes the
/// traces of the variable, so its handler adds the link again (`revive`).
pub const ops = "write unset";

fn opsOf(command: []const u8) []const u8 {
    if (std.mem.eql(u8, command, "::ztk::priv::textvar") or std.mem.eql(u8, command, "::ztk::priv::checkvar") or std.mem.eql(u8, command, "::ztk::priv::scalevar")) return ops;
    return "write";
}

/// True when the arguments of a trace call (`command path name1 name2 op`) are an unset.
pub fn isUnset(it: *ztcl.Interp, argv: []const Value) bool {
    if (argv.len < 5) return false;
    const op = it.str(argv[4]) catch return false;
    return std.mem.eql(u8, op, "unset");
}

/// Adds the trace of a link again after an unset of its variable. Tk does
/// this in ButtonTextVarProc and ButtonVarProc (generic/tkButton.c, Tk
/// 8.6.16) only when TCL_INTERP_DESTROYED is not set. A closing app or a
/// widget that is not alive makes no trace and no variable.
pub fn revive(w: *Widget, name: []const u8, command: []const u8) void {
    if (w.app.closing or w.life != .alive) return;
    remove(w, name, command);
    add(w, name, command) catch {};
}

/// Adds the write trace of a link.
pub fn add(w: *Widget, name: []const u8, command: []const u8) ztcl.Error!void {
    return addOps(w, name, command, opsOf(command));
}

/// Like `add`, with the trace operations `ops`, such as `write unset`.
pub fn addOps(w: *Widget, name: []const u8, command: []const u8, tops: []const u8) ztcl.Error!void {
    if (name.len == 0) return;
    const ws = words(w, name, command, "add", tops);
    _ = try w.app.callTrace(&ws);
}

/// Removes the write trace of a link. An error is ignored.
pub fn remove(w: *Widget, name: []const u8, command: []const u8) void {
    removeOps(w, name, command, opsOf(command));
}

/// Like `remove`, for a trace that `addOps` made with the same `ops`.
pub fn removeOps(w: *Widget, name: []const u8, command: []const u8, tops: []const u8) void {
    if (name.len == 0) return;
    const ws = words(w, name, command, "remove", tops);
    _ = w.app.callTrace(&ws) catch {};
}

/// The value of the variable, as a copy in the arena of the interpreter,
/// or null. The name is a name of the global frame, as in `write`: a proc
/// can make the widget, and its own variables are not the ones of a link.
pub fn read(w: *Widget, name: []const u8) ?[]const u8 {
    return readWith(w, name, ztcl.Interp.getVarOpt);
}

/// Like `read`, but it runs no read trace, as Tk reads no variable when
/// it draws.
pub fn readQuiet(w: *Widget, name: []const u8) ?[]const u8 {
    return readWith(w, name, ztcl.Interp.getVarQuiet);
}

fn readWith(w: *Widget, name: []const u8, comptime get: anytype) ?[]const u8 {
    const it = w.app.it;
    if (name.len == 0) return null;
    const a = it.alloc();
    const copy = a.dupe(u8, name) catch return null;
    const frame = it.frame;
    const ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = frame;
        it.ns = ns;
    }
    const v = (get(it, copy) catch null) orelse return null;
    return a.dupe(u8, it.str(v) catch return null) catch null;
}

/// The name of the link as the script gave it, or `global` when no
/// variable option of the widget has it. A `-textvariable ::x` stays
/// `::x`, and `x` stays `x`.
fn scriptName(w: *const Widget, global: []const u8) []const u8 {
    for (w.class.specs, 0..) |s, i| {
        if (s.type != .variable) continue;
        const t = w.opts[i].text;
        if (t.len == 0) continue;
        const bare = if (std.mem.startsWith(u8, global, "::")) global[2..] else global;
        if (std.mem.eql(u8, t, global) or std.mem.eql(u8, t, bare)) return t;
    }
    return global;
}

/// Sets the variable. Its traces run, and they can delete the widget.
/// The write goes through the global frame with the name of the script, so
/// that an error message shows the name as Tk does.
pub fn write(w: *Widget, name: []const u8, value: []const u8) ztcl.Error!void {
    if (name.len == 0) return;
    return writeValue(w, name, .{ .str = try w.app.it.alloc().dupe(u8, value) });
}

/// Like `write`, with a value of the interp that keeps its type.
pub fn writeValue(w: *Widget, name: []const u8, value: Value) ztcl.Error!void {
    const it = w.app.it;
    if (name.len == 0) return;
    const n = try it.alloc().dupe(u8, givenName(w, name));
    // Tk sets the variable with TCL_GLOBAL_ONLY under the name the script
    // gave (Tk_SetVar2 in tkButton.c, ButtonVarProc), so an error of a
    // trace shows that name and has the errorCode of the trace.
    const frame = it.frame;
    const ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = frame;
        it.ns = ns;
    }
    _ = try it.setVar(n, value);
}

/// The name that the script gave for the global name `global`: the text
/// of the `-variable` or `-textvariable` option that holds it, or `global`.
fn givenName(w: *const Widget, global: []const u8) []const u8 {
    for (w.class.specs, 0..) |sp, i| {
        if (!std.mem.eql(u8, sp.name, "-variable") and !std.mem.eql(u8, sp.name, "-textvariable")) continue;
        const t = w.opts[i].text;
        if (t.len == 0) continue;
        if (std.mem.eql(u8, t, global)) return t;
        if (std.mem.startsWith(u8, global, "::") and std.mem.eql(u8, t, global[2..])) return t;
    }
    return global;
}

/// Changes the name of a link. `slot` holds the owned global name.
/// The trace moves to the new variable.
pub fn rename(w: *Widget, slot: *[]u8, new_text: []const u8, command: []const u8) ztcl.Error!void {
    return renameOps(w, slot, new_text, command, opsOf(command));
}

/// Like `rename`, for a trace with the operations `ops`.
pub fn renameOps(w: *Widget, slot: *[]u8, new_text: []const u8, command: []const u8, tops: []const u8) ztcl.Error!void {
    const gpa = w.app.gpa;
    const new_name: []u8 = if (new_text.len > 0) try widget.globalVar(gpa, new_text) else &.{};
    if (std.mem.eql(u8, new_name, slot.*)) {
        if (new_name.len > 0) gpa.free(new_name);
        return;
    }
    removeOps(w, slot.*, command, tops);
    gpa.free(slot.*);
    slot.* = new_name;
    try addOps(w, slot.*, command, tops);
}
