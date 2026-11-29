//! Tests of the host of the games of the Toys page (`library/toy.tcl`)
//! and of the parts of the core that it uses: the events of each finger
//! (<<TouchBegan>>, <<TouchMoved>>, <<TouchEnded>>), `tk touchscreen`, and
//! `wm attributes -orientation`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// A game in the form of the Toys page: it logs each input.
const game =
    \\set ::log {}
    \\array set toy {sfx {} music title save {} calm 0}
    \\proc toy_input {key state} { lappend ::log "$key $state" }
    \\canvas .c -width 300 -height 200 -highlightthickness 0
    \\pack .c
;

test "toy: the keys of the site give toy_input, and a repeat gives no second press" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.app.runScript(game);
    _ = try h.eval("update");
    try h.head.key(h.win, "Right", true);
    try h.head.key(h.win, "Right", true);
    try h.head.key(h.win, "z", true);
    try h.head.key(h.win, "Right", false);
    try h.head.key(h.win, "z", false);
    try h.head.press(h.win, "Return");
    try h.head.press(h.win, "q");
    try h.update();
    try t.expectEqualStrings("{right press} {a press} {right release} {a release} {start press} {start release}", try h.eval("set ::log"));
    // A desktop has no touch buttons and keeps its orientation.
    try t.expectEqualStrings("0 0 any", try h.eval("list [tk touchscreen] [winfo exists .ztk_toy_pad] [wm attributes . -orientation]"));
}

test "toy: on a touch screen, a finger on the d-pad and a tap on A work at the same time" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("wm geometry . 800x400; update");
    try h.app.runScript(game);
    _ = try h.eval("update");
    try t.expectEqualStrings("1 landscape", try h.eval("list [tk touchscreen] [wm attributes . -orientation]"));
    try t.expect(h.head.orientation == .landscape);
    // The centers of the left arrow, the up arrow, and A, in the window.
    const pad = try std.fmt.parseInt(i32, try h.eval("winfo x .ztk_toy_pad"), 10);
    const pad_y = try std.fmt.parseInt(i32, try h.eval("winfo y .ztk_toy_pad"), 10);
    const ab = try std.fmt.parseInt(i32, try h.eval("winfo x .ztk_toy_ab"), 10);
    const ab_y = try std.fmt.parseInt(i32, try h.eval("winfo y .ztk_toy_ab"), 10);
    const f = struct {
        fn of(v: i32) f32 {
            return @floatFromInt(v);
        }
    }.of;
    h.head.touch(h.win, 1, .began, f(pad + 30), f(pad_y + 75));
    h.head.touch(h.win, 2, .began, f(ab + 120), f(ab_y + 40));
    h.head.touch(h.win, 2, .ended, f(ab + 120), f(ab_y + 40));
    // The first finger slides to the up arrow, then ends.
    h.head.touch(h.win, 1, .moved, f(pad + 75), f(pad_y + 30));
    h.head.touch(h.win, 1, .ended, f(pad + 75), f(pad_y + 30));
    try h.update();
    try t.expectEqualStrings("{left press} {a press} {a release} {left release} {up press} {up release}", try h.eval("set ::log"));
}

test "toy: the core sends the events of each finger to the widget where it began" {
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

test "toy: wm attributes -orientation keeps a value and gives the backend the orientation" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm attributes . -orientation portrait");
    try t.expect(h.head.orientation == .portrait);
    try t.expectEqualStrings("portrait", try h.eval("wm attributes . -orientation"));
    try t.expectEqualStrings("bad orientation \"sideways\": must be any, landscape, or portrait", try h.evalError("wm attributes . -orientation sideways"));
}
