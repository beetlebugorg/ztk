//! Tests of the completion provider of the shell (#783): Tab in the
//! shell of `ztk::terminal -shell 1` after each kind of Tk word.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// Types `line` and Tab in the shell of .t, and gives the screen.
fn tab(h: *Harness, line: []const u8) ![]const u8 {
    var buf: [256]u8 = undefined;
    _ = try h.eval(try std.fmt.bufPrint(&buf, ".t send \"\\x1b\"; .t send \"\\x15{s}\\t\"; update", .{line}));
    return h.eval(".t get 0 29");
}

fn has(screen: []const u8, part: []const u8) !void {
    if (std.mem.indexOf(u8, screen, part) == null) {
        std.debug.print("no \"{s}\" in:\n{s}\n", .{ part, screen });
        return error.TestExpectedEqual;
    }
}

test "complete: Tab gives the options, values, and widgets of Tk in the shell" {
    // The terminal logs a warning for a mode that it does not know (mode
    // 8), and the test runner prints each warning on stderr, so the step
    // fails with all tests passed. The app drops the logs of this scope
    // (src/main.zig), as the test of terminal.zig does (#927).
    const level = std.testing.log_level;
    std.testing.log_level = .err;
    defer std.testing.log_level = level;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::terminal .t -shell 1 -width 100 -height 30; pack .t
        \\button .b -text Hi; frame .f; frame .f.a; text .tx
        \\.tx tag add big 1.0 1.2
        \\update
    );
    // The options at the creation of a widget, from its class.
    var s = try tab(&h, "button .c -te");
    try has(s, "-textvariable  variable, default");
    // The options of configure and cget, with the current values.
    s = try tab(&h, ".b configure -te");
    try has(s, "-text          = Hi");
    // The values of an option with a fixed set.
    s = try tab(&h, ".b configure -relief ");
    try has(s, "= sunken");
    s = try tab(&h, ".b configure -state ");
    try has(s, "= disabled");
    // The widget paths, live.
    s = try tab(&h, "pack .f");
    try has(s, ".f.a  Frame");
    // The subcommands of a geometry manager, and the options of configure.
    s = try tab(&h, "grid ");
    try has(s, "columnconfigure");
    s = try tab(&h, "pack configure .b -");
    try has(s, "-expand");
    // The tags of a text widget, and the subcommands of its marks.
    s = try tab(&h, ".tx tag configure ");
    try has(s, "big");
    s = try tab(&h, ".tx mark ");
    try has(s, "gravity");
    _ = try h.eval("destroy .t");
}
