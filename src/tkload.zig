//! `load {} Tk ?INTERP?` and the option `-help` of Tk's command line.
//!
//! Tk is built into ztk, so `load {} Tk` in the main interpreter has
//! nothing to do. A load into a child interpreter first reads the `argv`
//! of the child as Tk_ParseArgv of tkArgv.c does: a `-help` before `--`
//! (or a start of it of 3 characters or more) stops the load with the
//! summary of the options.
//! ztk has no Tk in a child interpreter yet, so each other load into a
//! child is an error that says so.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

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
/// that names no other option, as Tk_ParseArgv matches a start. `-h`
/// stays the help of the ztk program, so a start has 3 characters or more.
pub fn isHelp(word: []const u8) bool {
    return word.len >= 3 and std.mem.startsWith(u8, "-help", word);
}

/// `load fileName ?packageName? ?interp?`: only the static package Tk.
pub fn cmdLoad(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 2 or argv.len > 4) return it.wrongArgs("load ?-global? ?-lazy? ?--? fileName ?packageName? ?interp?");
    const file = try it.str(argv[1]);
    const pkg = if (argv.len > 2) try it.str(argv[2]) else "";
    if (file.len != 0 or !std.ascii.eqlIgnoreCase(pkg, "tk")) {
        return it.fail("couldn't load file \"{s}\": ztk loads only its own package Tk, as load {{}} Tk", .{file});
    }
    if (argv.len < 4 or (try it.str(argv[3])).len == 0) return Value.empty;
    // The argv of the child: an error of `interp eval` (no such child,
    // or no argv) counts as an empty argv.
    const words = [_]Value{ .{ .str = "interp" }, .{ .str = "eval" }, argv[3], .{ .str = "if {[info exists argv]} {set argv}" } };
    const args = it.callWords(&words) catch Value.empty;
    for (try it.list(args)) |w| {
        const s = try it.str(w);
        if (std.mem.eql(u8, s, "--")) break;
        if (isHelp(s)) return it.fail("{s}", .{options_help});
    }
    return it.fail("ztk has no Tk in a child interpreter yet", .{});
}

test "isHelp takes -help and its starts" {
    try std.testing.expect(isHelp("-help"));
    try std.testing.expect(isHelp("-he"));
    try std.testing.expect(!isHelp("-h"));
    try std.testing.expect(!isHelp("-"));
    try std.testing.expect(!isHelp("-helpx"));
    try std.testing.expect(!isHelp("-display"));
}
