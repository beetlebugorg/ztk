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
    // The game of 300x200 fills the window of 800x400: a zoom of 2, and
    // the game in the middle of the 400x200 logical pixels.
    try t.expect(h.head.zoom == 2);
    try t.expectEqualStrings("2.0 400 200 50 0", try h.eval("list [wm attributes . -zoom] [winfo width .] [winfo height .] [. cget -padx] [. cget -pady]"));
    // The margin of 50 is narrow, so the buttons shrink to 60 percent of
    // their size on the screen, and the d-pad begins in the margin.
    try t.expectEqualStrings("45 48 1", try h.eval("list [winfo width .ztk_toy_pad] [winfo width .ztk_toy_ab] [expr {[winfo x .ztk_toy_pad] < [. cget -padx]}]"));
    // The left arrow, the up arrow, and A, at fractions of their canvas.
    const at = struct {
        fn of(hh: *Harness, w: []const u8, fx: f32, fy: f32) ![2]f32 {
            var buf: [160]u8 = undefined;
            const s = try hh.eval(try std.fmt.bufPrint(&buf, "list [winfo x {s}] [winfo y {s}] [winfo width {s}] [winfo height {s}]", .{ w, w, w, w }));
            var it = std.mem.tokenizeScalar(u8, s, ' ');
            var v: [4]f32 = undefined;
            for (&v) |*x| x.* = @floatFromInt(try std.fmt.parseInt(i32, it.next().?, 10));
            return .{ v[0] + v[2] * fx, v[1] + v[3] * fy };
        }
    }.of;
    const left = try at(&h, ".ztk_toy_pad", 0.2, 0.5);
    const up = try at(&h, ".ztk_toy_pad", 0.5, 0.2);
    const a = try at(&h, ".ztk_toy_ab", 0.75, 0.36);
    h.head.touch(h.win, 1, .began, left[0], left[1]);
    h.head.touch(h.win, 2, .began, a[0], a[1]);
    h.head.touch(h.win, 2, .ended, a[0], a[1]);
    // The first finger slides to the up arrow, then ends.
    h.head.touch(h.win, 1, .moved, up[0], up[1]);
    h.head.touch(h.win, 1, .ended, up[0], up[1]);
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

test "toy: tk appdata is empty on a desktop, and the save goes in the current folder" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.app.runScript(game);
    try t.expectEqualStrings("{} toy.save", try h.eval("list [tk appdata] [::ztk::toy::savefile]"));
    try t.expectEqualStrings("wrong # args: should be \"tk appdata\"", try h.evalError("tk appdata x"));
}
