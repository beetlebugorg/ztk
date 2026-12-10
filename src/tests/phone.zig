//! Tests of the commands of ztk for a phone: the events of each finger
//! (<<TouchBegan>>, <<TouchMoved>>, <<TouchEnded>>), `tk touchscreen`,
//! `tk appdata`, and `wm attributes -orientation` and `-zoom`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "phone: the core sends the events of each finger to the widget where it began" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::log {}; frame .a -width 100 -height 100; frame .b -width 100 -height 100; pack .a .b -side left; foreach w {.a .b} {foreach e {TouchBegan TouchMoved TouchEnded} {bind $w <<$e>> [list lappend ::log \"$w $e %d %x %y\"]}}; update");
    h.head.touch(h.win, 7, .began, 10, 20);
    h.head.touch(h.win, 8, .began, 150, 30);
    // A finger keeps its widget when it moves out of it.
    h.head.touch(h.win, 7, .moved, 160, 25);
    h.head.touch(h.win, 8, .cancelled, 150, 30);
    h.head.touch(h.win, 7, .ended, 160, 25);
    try h.update();
    try t.expectEqualStrings("{.a TouchBegan 7 10 20} {.b TouchBegan 8 50 30} {.a TouchMoved 7 160 25} {.b TouchEnded 8 50 30} {.a TouchEnded 7 160 25}", try h.eval("set ::log"));
}

test "phone: a widget that a finger holds can be deleted" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::log {}; frame .a -width 100 -height 100; pack .a; bind .a <<TouchBegan>> {destroy .a}; update");
    h.head.touch(h.win, 1, .began, 10, 10);
    h.head.touch(h.win, 1, .moved, 12, 12);
    h.head.touch(h.win, 1, .ended, 12, 12);
    try h.update();
    try t.expectEqualStrings("0", try h.eval("winfo exists .a"));
}

test "phone: wm attributes -orientation keeps a value and gives the backend the orientation" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm attributes . -orientation portrait");
    try t.expect(h.head.orientation == .portrait);
    try t.expectEqualStrings("portrait", try h.eval("wm attributes . -orientation"));
    try t.expectEqualStrings("bad orientation \"sideways\": must be any, landscape, or portrait", try h.evalError("wm attributes . -orientation sideways"));
}

test "phone: wm attributes -zoom divides the logical size of the window by the factor" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 800x400; update");
    _ = try h.eval("wm attributes . -zoom 2; update");
    try t.expect(h.head.zoom == 2);
    try t.expectEqualStrings("2 400 200", try h.eval("list [wm attributes . -zoom] [winfo width .] [winfo height .]"));
    try t.expectEqualStrings("bad zoom \"9\": must be from 0.25 to 8", try h.evalError("wm attributes . -zoom 9"));
    try t.expectEqualStrings("expected floating-point number but got \"big\"", try h.evalError("wm attributes . -zoom big"));
}

test "phone: tk touchscreen and tk appdata give what the backend has" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0 {}", try h.eval("list [tk touchscreen] [tk appdata]"));
    try t.expectEqualStrings("wrong # args: should be \"tk appdata\"", try h.evalError("tk appdata x"));
    // tk documents (ztk#2149): the harness has no folder of the user.
    try t.expectEqualStrings("", try h.eval("tk documents"));
    try t.expectEqualStrings("wrong # args: should be \"tk documents\"", try h.evalError("tk documents x"));
    // In host mode the path of the host; in the jail of a root folder the
    // path from the root, or none for a folder out of the root.
    h.app.desktop_documents = "/u/me/Documents";
    const was = h.it.fs;
    defer h.it.fs = was;
    h.it.fs.host = true;
    try t.expectEqualStrings("/u/me/Documents", try h.eval("tk documents"));
    h.it.fs.host = false;
    h.it.fs.path = "/u/me";
    try t.expectEqualStrings("/Documents", try h.eval("tk documents"));
    h.it.fs.path = "/u/other";
    try t.expectEqualStrings("", try h.eval("tk documents"));
    h.it.fs.path = "/u/m";
    try t.expectEqualStrings("", try h.eval("tk documents"));
    var p: Harness = undefined;
    try p.initTouch();
    defer p.deinit();
    try t.expectEqualStrings("1", try p.eval("tk touchscreen"));
}
