//! `load {} Tk ?INTERP?` and the option `-help` of Tk's command line.
//!
//! Tk is built into ztk, so `load {} Tk` in the main interpreter has
//! nothing to do. A load into a child interpreter first reads the `argv`
//! of the child as `wish` 8.6.16 does in a run: a `-help` before `--`
//! (or a start of it of 3 characters or more) stops the load with the
//! summary of the options.
//! Then the child gets a Tk app of its own (childapp.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const childapp = @import("childapp.zig");
const App = @import("app.zig").App;

/// The summary of the options of Tk's command line, as `wish -help`
/// prints it after "application-specific initialization failed: "
/// (the table of tkMain.c and tkWindow.c).
pub const options_help =
    \\Command-specific options:
    \\ -sync:     Use synchronous mode for display server
    \\ -colormap: Colormap for main window
    \\ -display:  Display to use
    \\ -geometry: Initial geometry for window
    \\ -name:     Name to use for application
    \\ -visual:   Visual for main window
    \\ -use:      Id of window in which to embed application
    \\ --:        Marks the end of the options
    \\ -help:     Print summary of command-line options and abort
;

/// Whether a word of argv asks for the summary: `-help` or a start of it
/// that names no other option, as `wish -hel` shows. `-h`
/// stays the help of the ztk program, so a start has 3 characters or more.
pub fn isHelp(word: []const u8) bool {
    return word.len >= 3 and std.mem.startsWith(u8, "-help", word);
}

/// Whether the `load` of ztk goes in the place of the `load` of `it`:
/// no `load`, or the `load` of ztcl with no loader of C packages.
pub fn replaces(it: *ztcl.Interp) bool {
    const c = it.commands.get("load") orelse return true;
    return c.impl == .native and c.impl.native == ztcl.pkg.cmdLoad;
}

/// `load fileName ?packageName? ?interp?`: the static package Tk. With
/// the capability package, the `load` of ztcl does each other load.
pub fn cmdLoad(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return loadTk(it, argv, false);
}

/// `::ztk::priv::safeload interp`: the load of `safe::loadTk`
/// (library/tk.tcl), the one way to give a safe child Tk.
pub fn cmdSafeLoad(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::safeload interp");
    const words = [_]Value{ .{ .str = "load" }, .{ .str = "" }, .{ .str = "Tk" }, argv[1] };
    return loadTk(it, &words, true);
}

fn loadTk(it: *ztcl.Interp, argv: []const Value, safe_ok: bool) ztcl.Error!Value {
    if (argv.len < 2 or argv.len > 4) return it.wrongArgs("load ?-global? ?-lazy? ?--? fileName ?packageName? ?interp?");
    const file = try it.str(argv[1]);
    const pkg = if (argv.len > 2) try it.str(argv[2]) else "";
    // Tktest, the package of the test commands of Tk, needs Tk: a load of
    // it loads Tk, and the test commands of ztk are in Tk.
    if (file.len != 0 or !(std.ascii.eqlIgnoreCase(pkg, "tk") or std.ascii.eqlIgnoreCase(pkg, "tktest"))) {
        if (it.capabilities & @backingInt(ztcl.interp.Capability.package) != 0) return ztcl.pkg.cmdLoad(it, argv, null);
        return it.fail("couldn't load file \"{s}\": ztk loads only its own package Tk, as load {{}} Tk", .{file});
    }
    if (argv.len < 4 or (try it.str(argv[3])).len == 0) return loadSelf(it);
    // The argv of the child: an error of `interp eval` (no such child,
    // or no argv) counts as an empty argv.
    const words = [_]Value{ .{ .str = "interp" }, .{ .str = "eval" }, argv[3], .{ .str = "if {[info exists argv]} {set argv}" } };
    const args = it.callWords(&words) catch Value.empty;
    return loadInto(it, argv[3], args, safe_ok);
}

/// `load {} Tk` in a child interpreter with no app of its own: the child
/// gets Tk, as in Tcl, through the app of its parent, so it has no
/// capability that the parent lacks. In the main interpreter, or in a
/// child that has Tk, the load does nothing. A safe child gets Tk only
/// through safe::loadTk.
fn loadSelf(it: *ztcl.Interp) ztcl.Error!Value {
    const p = it.parent orelse return Value.empty;
    if (it.user == null or it.user != p.user) return Value.empty;
    var it_name: ?[]const u8 = null;
    var ci = p.children.iterator();
    while (ci.next()) |e| if (e.value_ptr.*.it == it) {
        it_name = e.key_ptr.*;
    };
    const name = it_name orelse return Value.empty;
    if (it.is_safe) return it.fail("loading Tk into the safe interpreter \"{s}\" without safe::loadTk is not allowed", .{name});
    const args = (it.getVarQuiet("::argv") catch null) orelse Value.empty;
    return loadInto(p, .{ .str = name }, args, false);
}

/// Loads Tk into the child `target` (a path of interpreters from `it`)
/// with `args`, the argv of the child.
fn loadInto(it: *ztcl.Interp, target: Value, args: Value, safe_ok: bool) ztcl.Error!Value {
    const argv = [_]Value{ .empty, .empty, .empty, target };
    for (try it.list(args)) |w| {
        const s = try it.str(w);
        if (std.mem.eql(u8, s, "--")) break;
        if (isHelp(s)) return it.fail("{s}", .{options_help});
    }
    const path = try it.list(argv[3]);
    const child = (try childapp.childOf(it, path)) orelse
        return it.fail("could not find interpreter \"{s}\"", .{try it.str(argv[3])});
    if (child == it or child.user != it.user) return Value.empty;
    // A safe child gets Tk only through safe::loadTk, which hides the
    // commands that reach the host.
    if (child.is_safe and !safe_ok) return it.fail("loading Tk into the safe interpreter \"{s}\" without safe::loadTk is not allowed", .{try it.str(argv[3])});
    // The name of the app: -name of the argv of the child, or the last
    // word of the path of the interpreter, as Tk gives.
    var name: []const u8 = try it.str(path[path.len - 1]);
    var use: ?i64 = null;
    const ws = try it.list(args);
    for (ws, 0..) |w, i| {
        const word = try it.str(w);
        if (i + 1 >= ws.len) break;
        if (std.mem.eql(u8, word, "-name")) name = try it.str(ws[i + 1]);
        if (std.mem.eql(u8, word, "-use")) {
            const v = try it.str(ws[i + 1]);
            use = std.fmt.parseInt(i64, std.mem.trim(u8, v, " "), 0) catch return options.notInt(it, v);
        }
    }
    try childapp.load(App.of(it), child, name, use);
    return Value.empty;
}

test "isHelp takes -help and its starts" {
    try std.testing.expect(isHelp("-help"));
    try std.testing.expect(isHelp("-he"));
    try std.testing.expect(!isHelp("-h"));
    try std.testing.expect(!isHelp("-"));
    try std.testing.expect(!isHelp("-helpx"));
    try std.testing.expect(!isHelp("-display"));
}
