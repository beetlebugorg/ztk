//! Tests of the console of ztk (`src/console.zig`,
//! `src/library/console.tcl`): `tk_library` and its console.tcl, the
//! branch of a script that finds a `console` command, the subcommands
//! and their errors, the shell of the window, and the copy of `puts`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "console: tk_library has console.tcl" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("//zipfs:/lib/tk", try h.eval("set tk_library"));
    // A script can source the file again: it only defines procs.
    // `source` and `file` need the capability that the `ztk` program
    // turns on for a script.
    try h.it.allow(@backingInt(ztcl.interp.Capability.embedded));
    _ = try h.eval("source [file join $tk_library console.tcl]");
    try t.expectEqualStrings("::console", try h.eval("info commands ::console"));
    // hide and title make no window.
    _ = try h.eval("console hide; console title T");
    try t.expectEqualStrings("T", try h.eval("console title"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .console"));
    _ = try h.eval("console eval {}");
    try t.expectEqualStrings("T", try h.eval("wm title .console"));
}

test "console: the branch of a script with a console command" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The pattern of an app that makes its own console when Tk has none.
    _ = try h.eval(
        \\set ::mapped 0
        \\if {[llength [info commands ::console]] == 0} {
        \\    source [file join $tk_library console.tcl]
        \\}
        \\console eval {bind .console <Map> {incr ::mapped}}
        \\console title "App Console"
        \\console show
        \\update
    );
    // The binding of the toplevel runs once, not for the terminal too.
    try t.expectEqualStrings("1", try h.eval("set ::mapped"));
    try t.expectEqualStrings("1", try h.eval("winfo viewable .console"));
    try t.expectEqualStrings("App Console", try h.eval("console title"));
    try t.expectEqualStrings("App Console", try h.eval("wm title .console"));
    _ = try h.eval("console hide; update");
    try t.expectEqualStrings("0", try h.eval("winfo viewable .console"));
    try t.expectEqualStrings("3", try h.eval("console eval {expr {1 + 2}}"));
    try t.expectEqualStrings("6", try h.eval("proc f {} {consoleinterp eval {set x 6}}; f; set ::x"));
    try t.expectEqualStrings("7", try h.eval("consoleinterp record {set x 7}"));
}

test "console: errors of the commands" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("wrong # args: should be \"console option ?arg?\"", try h.evalError("console"));
    try t.expectEqualStrings("bad option \"foo\": must be eval, hide, show, or title", try h.evalError("console foo"));
    try t.expectEqualStrings("wrong # args: should be \"console eval command\"", try h.evalError("console eval"));
    try t.expectEqualStrings("wrong # args: should be \"console show\"", try h.evalError("console show x"));
    try t.expectEqualStrings("wrong # args: should be \"console title ?title?\"", try h.evalError("console title a b"));
    try t.expectEqualStrings("wrong # args: should be \"consoleinterp eval|record script\"", try h.evalError("consoleinterp eval"));
    try t.expectEqualStrings("bad option \"x\": must be eval or record", try h.evalError("consoleinterp x y"));
    // A prefix names a subcommand.
    _ = try h.eval("console sh; update");
    try t.expectEqualStrings("1", try h.eval("winfo viewable .console"));
}

test "console: the shell runs in the main interp, and puts goes above the prompt" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("console show; update");
    _ = try h.eval(".console.term send \"set ::y 7\\r\"");
    try t.expectEqualStrings("7", try h.eval("set ::y"));
    try t.expectEqualStrings("% set ::y 7\n7\n%", try h.eval(".console.term get 0 2"));
    // Output of the app goes above the prompt, and the line that is
    // being typed stays.
    _ = try h.eval(".console.term send \"exp\"");
    _ = try h.eval("puts hello; puts stderr oops");
    try t.expectEqualStrings("% set ::y 7\n7\nhello\noops\n% exp", try h.eval(".console.term get 0 4"));
    // The output of a command of the shell goes to the shell once.
    _ = try h.eval(".console.term send \"\\x15puts hi\\r\"");
    try t.expectEqualStrings("% puts hi\nhi\n%", try h.eval(".console.term get 4 6"));
}

test "console: tk_library stays after a compact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A compact runs only with no capability on.
    try @import("../compact.zig").run(h.app);
    h.app.script_gen +%= 1;
    try h.it.allow(@backingInt(ztcl.interp.Capability.embedded));
    _ = try h.eval("source [file join $tk_library console.tcl]");
    try t.expectEqualStrings("1", try h.eval("file exists $tk_library/console.tcl"));
}
