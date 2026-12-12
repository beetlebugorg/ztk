//! Tests of `ztk::shortcut` with the headless backend: the table, the
//! bindings on a toplevel and its children, the keys that a text input
//! keeps, and the text of the menus with the looks of Linux and of
//! macOS, on each system of the build.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "shortcut: add, list, accelerator, tip, sequence, and remove" {
    var h: Harness = undefined;
    // The look of Linux, on each system of the build.
    try h.initFull(null, "linux", null);
    defer h.deinit();
    _ = try h.eval("ztk::shortcut add undo Primary+Z -command {lappend ::log undo} -label Undo");
    _ = try h.eval("ztk::shortcut add redo {Shift+Primary+Z Primary+Y} -command {lappend ::log redo}");
    _ = try h.eval("ztk::shortcut add delete Delete -label {Delete selection}");
    try t.expectEqualStrings("{undo Primary+Z Undo} {redo {Shift+Primary+Z Primary+Y} redo} {delete Delete {Delete selection}}", try h.eval("ztk::shortcut list"));
    try t.expectEqualStrings("undo Primary+Z Undo", try h.eval("ztk::shortcut list undo"));
    try t.expectEqualStrings("Ctrl+Z", try h.eval("ztk::shortcut accelerator undo"));
    try t.expectEqualStrings("Ctrl+Shift+Z", try h.eval("ztk::shortcut accelerator redo"));
    try t.expectEqualStrings("Undo (Ctrl+Z)", try h.eval("ztk::shortcut tip undo"));
    try t.expectEqualStrings("redo (Ctrl+Shift+Z)", try h.eval("ztk::shortcut tip redo"));
    try t.expectEqualStrings("<Control-z> <Control-Lock-Z>", try h.eval("ztk::shortcut sequence undo"));
    try t.expectEqualStrings("<Delete>", try h.eval("ztk::shortcut sequence delete"));
    _ = try h.eval("proc p {} { ztk::shortcut invoke undo }; p");
    try t.expectEqualStrings("undo", try h.eval("set ::log"));
    try t.expectEqualStrings("lappend ::log undo", try h.eval("ztk::shortcut command undo"));
    _ = try h.eval("ztk::shortcut command undo {lappend ::log undo2}; ztk::shortcut invoke undo");
    try t.expectEqualStrings("undo undo2", try h.eval("set ::log"));
    _ = try h.eval("ztk::shortcut remove delete");
    try t.expectEqualStrings("{undo Primary+Z Undo} {redo {Shift+Primary+Z Primary+Y} redo}", try h.eval("ztk::shortcut list"));
    // A new add of an action takes the place of the old one.
    _ = try h.eval("ztk::shortcut add undo Alt+BackSpace");
    try t.expectEqualStrings("Alt+Backspace", try h.eval("ztk::shortcut accelerator undo"));
    try t.expectEqualStrings("undo (Alt+Backspace)", try h.eval("ztk::shortcut tip undo"));
}

test "shortcut: the errors" {
    var h: Harness = undefined;
    // The look of Linux, on each system of the build.
    try h.initFull(null, "linux", null);
    defer h.deinit();
    _ = try h.eval("ztk::shortcut add undo Primary+Z");
    try t.expectEqualStrings("key \"Control+Z\" is already the shortcut of \"undo\"", try h.evalError("ztk::shortcut add other Control+Z"));
    try t.expectEqualStrings("bad modifier \"Hyper\" in \"Hyper+Z\": must be Primary, Control, Alt, Shift, or Command", try h.evalError("ztk::shortcut add a Hyper+Z"));
    try t.expectEqualStrings("bad key \"Nokey\" in \"Primary+Nokey\"", try h.evalError("ztk::shortcut add a Primary+Nokey"));
    try t.expectEqualStrings("bad key \"\" in \"Primary+\"", try h.evalError("ztk::shortcut add a Primary+"));
    try t.expectEqualStrings("bad option \"-x\": must be -command or -label", try h.evalError("ztk::shortcut add a F2 -x 1"));
    try t.expectEqualStrings("action \"nope\" doesn't exist", try h.evalError("ztk::shortcut accelerator nope"));
    try t.expectEqualStrings("action \"nope\" doesn't exist", try h.evalError("ztk::shortcut remove nope"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::shortcut bind .nope"));
    try t.expectEqualStrings("bad option \"x\": must be accelerator, add, bind, command, invoke, list, remove, sequence, or tip", try h.evalError("ztk::shortcut x"));
    // The table did not change.
    try t.expectEqualStrings("{undo Primary+Z undo}", try h.eval("ztk::shortcut list"));
}

test "shortcut: bindings on a toplevel and the keys of a text input" {
    var h: Harness = undefined;
    // The look of Linux, on each system of the build.
    try h.initFull(null, "linux", null);
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\ttk::entry .e
        \\ttk::button .b
        \\pack .e .b
        \\ztk::shortcut add undo Primary+Z -command {lappend ::log undo}
        \\ztk::shortcut add save Primary+S -command {lappend ::log save}
        \\ztk::shortcut bind .
        \\ztk::shortcut add delete Delete -command {lappend ::log delete}
        \\ztk::shortcut add help F1 -command {lappend ::log help}
        \\focus .b; update
        \\event generate .b <Control-z>
        \\event generate .b <Control-Lock-Z>
        \\event generate .b <Delete>
        \\focus .e; update
        \\event generate .e <Control-z>
        \\event generate .e <Delete>
        \\event generate .e <Control-s>
        \\event generate .e <F1>
    );
    try t.expectEqualStrings("undo undo delete save help", try h.eval("set log"));
    _ = try h.eval("ztk::shortcut remove save; set log {}; focus .b; update; event generate .b <Control-s>");
    try t.expectEqualStrings("", try h.eval("set log"));
    try t.expectEqualStrings("", try h.eval("bind . <Control-s>"));
    // A binding of the script stays.
    _ = try h.eval("bind . <Control-z> {lappend ::log mine}; ztk::shortcut remove undo; event generate .b <Control-z>");
    try t.expectEqualStrings("mine", try h.eval("set log"));
}

test "shortcut: the keys and the text of macOS" {
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("ztk::shortcut add redo Shift+Primary+Z; ztk::shortcut add quit Command+Q; ztk::shortcut add back {Control+Alt+Left}");
    try t.expectEqualStrings("⇧⌘Z", try h.eval("ztk::shortcut accelerator redo"));
    try t.expectEqualStrings("⌃⌥←", try h.eval("ztk::shortcut accelerator back"));
    try t.expectEqualStrings("<Shift-Command-Z> <Shift-Lock-Command-z>", try h.eval("ztk::shortcut sequence redo"));
    try t.expectEqualStrings("<Command-q> <Lock-Command-Q>", try h.eval("ztk::shortcut sequence quit"));
    try t.expectEqualStrings("<Control-Option-Left>", try h.eval("ztk::shortcut sequence back"));
    // Control+Z is not Primary+Z on macOS.
    _ = try h.eval("ztk::shortcut add a Control+Z; ztk::shortcut add b Primary+Z");
}

test "shortcut: a key of macOS only on Linux" {
    var h: Harness = undefined;
    // The look of Linux, on each system of the build.
    try h.initFull(null, "linux", null);
    defer h.deinit();
    _ = try h.eval("ztk::shortcut add quit {Command+Q Primary+Q}");
    try t.expectEqualStrings("Ctrl+Q", try h.eval("ztk::shortcut accelerator quit"));
    try t.expectEqualStrings("<Control-q> <Control-Lock-Q>", try h.eval("ztk::shortcut sequence quit"));
}
