//! Tests of `ztk::game` on the headless backend: the steps of the loop
//! on a clock that moves by hand, the cap of catch-up steps, the budget
//! of a step, the pace of the frames on the real clock, the pause of
//! the background, the actions of keys and of
//! fingers, and the fit of the view. The saves have their tests in
//! `store.zig`, so no test writes a file here.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "game: a late frame runs at most -maxsteps steps and counts the rest" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::n 0; proc tick {dt} { incr ::n }; ztk::game loop -update tick -rate 60; update");
    _ = try h.eval("ztk::clock set [expr {[ztk::clock get] + 1000}]; update");
    try t.expectEqualStrings("5 5 55", try h.eval("list $::n [ztk::game time] [dict get [ztk::game info] dropped]"));
    // The step in seconds is appended to the script.
    _ = try h.eval("ztk::game loop -update {set ::dt}; ztk::game step");
    try t.expectEqualStrings("0.016666666666666666", try h.eval("set ::dt"));
}

test "game: each step of the clock of a headless run runs one step" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::n 0; proc tick {dt} { incr ::n }; ztk::game loop -update tick -rate 50; update");
    _ = try h.eval("after 210 {set ::done 1}; vwait ::done");
    // 210 ms at 50 steps a second: 10 steps, as the native wake of the loop moves the clock.
    try t.expectEqualStrings("10", try h.eval("set ::n"));
    _ = try h.eval("ztk::game pause; after 200 {set ::done 2}; vwait ::done");
    try t.expectEqualStrings("10 1", try h.eval("list $::n [dict get [ztk::game info] paused]"));
    _ = try h.eval("ztk::game resume; after 110 {set ::done 3}; vwait ::done");
    try t.expectEqualStrings("15", try h.eval("set ::n"));
}

test "game: update ends while the loop runs on the real clock" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The real clock moves between two frames, and the headless backend
    // gives a frame at once: the loop asks for the next frame at most
    // each 4 ms, so `update` does not draw frames for ever.
    h.head.real_clock = true;
    // Before the fix, this `update` did not return.
    _ = try h.eval("ztk::game loop -update {}; update; update");
    try t.expectEqualStrings("1", try h.eval("dict get [ztk::game info] running"));
}

test "game: a step over its budget stops the loop with ZTK GAME BUDGET" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc bgerror {m} { set ::err [list $m $::errorCode] }; proc spin {dt} { while 1 {} }; ztk::game loop -update spin -budget 1000; ztk::game step; update idletasks");
    try t.expectEqualStrings("{the update step used its budget of 1000 compute units} {ZTK GAME BUDGET} 0", try h.eval("list {*}$::err [dict get [ztk::game info] running]"));
    // The interpreter has its compute units back.
    try t.expectEqualStrings("3", try h.eval("expr {1 + 2}"));
}

test "game: the background pauses the loop, and the return keeps the pause" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ev {}; bind . <<GamePause>> {lappend ::ev pause}; bind . <<GameResume>> {lappend ::ev resume}; ztk::game loop -update {}; update");
    h.head.lifecycle(.background);
    try h.update();
    try t.expectEqualStrings("pause 1", try h.eval("list {*}$::ev [dict get [ztk::game info] paused]"));
    h.head.lifecycle(.foreground);
    try h.update();
    try t.expectEqualStrings("pause resume 1", try h.eval("list {*}$::ev [dict get [ztk::game info] paused]"));
    _ = try h.eval("ztk::game resume");
    try t.expectEqualStrings("0", try h.eval("dict get [ztk::game info] paused"));
}

test "game: a key and a finger give one press, read at the next step" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; update; ztk::game action jump -keys {space} -touch left-half; ztk::game action fire -touch {{150 0 200 100}}");
    _ = try h.eval("event generate . <KeyPress-space>");
    h.head.touch(h.win, 5, .began, 10, 10);
    try h.update();
    try t.expectEqualStrings("0", try h.eval("ztk::game pressed jump"));
    _ = try h.eval("ztk::game step");
    try t.expectEqualStrings("1 1 0", try h.eval("list [ztk::game pressed jump] [ztk::game held jump] [ztk::game released jump]"));
    try t.expectEqualStrings("{id 6 x 10.0 y 10.0 state pressed}", try h.eval("ztk::game pointers"));
    _ = try h.eval("event generate . <KeyRelease-space>; ztk::game step");
    try t.expectEqualStrings("0 1 0", try h.eval("list [ztk::game pressed jump] [ztk::game held jump] [ztk::game released jump]"));
    // The finger slides to the box of fire.
    h.head.touch(h.win, 5, .moved, 160, 50);
    try h.update();
    _ = try h.eval("ztk::game step");
    try t.expectEqualStrings("0 0 1 1", try h.eval("list [ztk::game pressed jump] [ztk::game held jump] [ztk::game released jump] [ztk::game pressed fire]"));
    try t.expectEqualStrings("1 {no action \"nosuch\"} {ZTK GAME ACTION nosuch}", try h.eval("list [catch {ztk::game pressed nosuch} m] $m $::errorCode"));
    try t.expectEqualStrings("bad key \"Nokey\"", try h.evalError("ztk::game action x -keys Nokey"));
}

test "game: a finger is up after its widget was deleted under it (ztk#2538)" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f; place .f -width 100 -height 100; frame .f.b; place .f.b -width 80 -height 80; update; ztk::game action jump -touch left-half; set ::ends {}; bind . <<TouchEnded>> {lappend ::ends %W %d}");
    // The widget alone, and then a new one together with its parent.
    for ([_][2][]const u8{ .{ "destroy .f.b", ".f 5" }, .{ "destroy .f", ". 5" } }) |c| {
        h.head.touch(h.win, 5, .began, 10, 10);
        try h.update();
        _ = try h.eval("ztk::game step");
        try t.expectEqualStrings("1", try h.eval("ztk::game held jump"));
        _ = try h.eval(c[0]);
        h.head.touch(h.win, 5, .moved, 20, 30);
        h.head.touch(h.win, 5, .ended, 20, 30);
        try h.update();
        _ = try h.eval("ztk::game step");
        try t.expectEqualStrings("{id 6 x 20.0 y 30.0 state released} 0 1", try h.eval("list {*}[ztk::game pointers] [ztk::game held jump] [ztk::game released jump]"));
        try t.expectEqualStrings(c[1], try h.eval("set r $::ends; set ::ends {}; set r"));
        _ = try h.eval("ztk::game step");
        try t.expectEqualStrings("", try h.eval("ztk::game pointers"));
        _ = try h.eval("if {[winfo exists .f]} {frame .f.b; place .f.b -width 80 -height 80}; update");
    }
    // The next finger with the same ID has its own spot.
    h.head.touch(h.win, 5, .began, 60, 70);
    try h.update();
    _ = try h.eval("ztk::game step");
    try t.expectEqualStrings("{id 6 x 60.0 y 70.0 state pressed}", try h.eval("ztk::game pointers"));
}

test "game: on a touch screen with no finger events, the buttons are the finger" {
    // ztk#897: a browser on a phone has a touch screen, and gives the
    // first finger only as the pointer and button 1.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.touch_screen = true;
    h.head.finger_events = false;
    h.app.platform = h.head.platform();
    try t.expectEqualStrings("1", try h.eval("tk touchscreen"));
    _ = try h.eval("wm geometry . 200x100; update; ztk::game action jump -touch left-half");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    _ = try h.eval("ztk::game step");
    try t.expectEqualStrings("1 1", try h.eval("list [ztk::game pressed jump] [ztk::game held jump]"));
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    _ = try h.eval("ztk::game step");
    try t.expectEqualStrings("0 1", try h.eval("list [ztk::game held jump] [ztk::game released jump]"));
}

test "game: the fit zooms the window to the game inside the insets" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 200 -height 100 -highlightthickness 0; pack .c; update");
    _ = try h.eval("ztk::game view . -fit letterbox; update");
    try t.expectEqualStrings("2.0 0 25", try h.eval("list [wm attributes . -zoom] [. cget -padx] [. cget -pady]"));
    _ = try h.eval("ztk::game view . -fit integer -size {150 100}; update");
    try t.expectEqualStrings("2.0", try h.eval("wm attributes . -zoom"));
    try t.expectEqualStrings("-size {150 100} -fit integer -orientation {} -fullscreen 0", try h.eval("ztk::game view"));
    try t.expectEqualStrings("bad fit \"wide\": must be letterbox, fill, integer, or none", try h.evalError("ztk::game view . -fit wide"));
}

test "game: an option of the view with no value gives the usage, and no word of a window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const usage = "wrong # args: should be \"ztk::game view ?path? ?-option value ...?\"";
    try t.expectEqualStrings(usage, try h.evalError("ztk::game view -fit"));
    try t.expectEqualStrings(usage, try h.evalError("ztk::game view -fit fill -size"));
    try t.expectEqualStrings("TCL WRONGARGS", try h.eval("catch {ztk::game view -fit} m o; dict get $o -errorcode"));
    // A path that is no window keeps its own error.
    try t.expectEqualStrings("bad window path name \".none\"", try h.evalError("ztk::game view .none"));
}

test "game: with no folder of the app and no capability file, the saves stay in memory" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const io = std.testing.io;
    const before = if (std.Io.Dir.cwd().access(io, "game-saves", .{})) |_| true else |_| false;
    try t.expectEqualStrings("0", try h.eval("expr {\"file\" in [info commands file]}"));
    _ = try h.eval("ztk::game save best {score 3}");
    try t.expectEqualStrings("score 3 lives 1", try h.eval("ztk::game load best {score 0 lives 1}"));
    try t.expectEqualStrings("memory", try h.eval("dict get [ztk::game info] store"));
    // No folder and no file appear in the current folder.
    const after = if (std.Io.Dir.cwd().access(io, "game-saves", .{})) |_| true else |_| false;
    try t.expectEqual(before, after);
    try t.expectError(error.FileNotFound, std.Io.Dir.cwd().access(io, "game-saves/best.save", .{}));
}

test "game: the folder of tk appdata needs no capability" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const io = std.testing.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", t.allocator);
    defer t.allocator.free(dir);
    h.app.platform.app_data = dir;
    _ = try h.eval("ztk::game save best {score 3}");
    try t.expectEqualStrings("files", try h.eval("dict get [ztk::game info] store"));
    try tmp.dir.access(io, "game-saves/best.save", .{});
    try t.expectEqualStrings("score 3", try h.eval("ztk::game load best"));
}

test "game: with no folder of the saves on a desktop, a save gives the cause" {
    // ztk#946: the program found no folder; the save does not go to the
    // current folder.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const io = std.testing.io;
    const before = if (std.Io.Dir.cwd().access(io, "game-saves", .{})) |_| true else |_| false;
    try h.it.allow(@backingInt(@import("ztcl").interp.Capability.file));
    h.app.game_data_missing = "HOME is not set";
    try t.expectEqualStrings("cannot save \"best\": HOME is not set", try h.evalError("ztk::game save best {score 3}"));
    try t.expectEqualStrings("ZTK GAME SAVE FOLDER", try h.eval("catch {ztk::game save best {score 3}} m o; dict get $o -errorcode"));
    try t.expectEqualStrings("none", try h.eval("dict get [ztk::game info] store"));
    try t.expectEqualStrings("score 0", try h.eval("ztk::game load best {score 0}"));
    const after = if (std.Io.Dir.cwd().access(io, "game-saves", .{})) |_| true else |_| false;
    try t.expectEqual(before, after);
}

test "game: the folder of the saves of a game on a desktop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const io = std.testing.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", t.allocator);
    defer t.allocator.free(dir);
    const sub = try std.fmt.allocPrint(t.allocator, "{s}/jumper", .{dir});
    defer t.allocator.free(sub);
    h.app.game_data = sub;
    _ = try h.eval("ztk::game save best {score 5}");
    try t.expectEqualStrings("files", try h.eval("dict get [ztk::game info] store"));
    // The first save makes the folder.
    try tmp.dir.access(io, "jumper/game-saves/best.save", .{});
    try t.expectEqualStrings("score 5", try h.eval("ztk::game load best"));
}

test "game: with the capability file and a root folder, the saves go to the root" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const io = std.testing.io;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", t.allocator);
    defer t.allocator.free(dir);
    const ztcl = @import("ztcl");
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try ztcl.fsroot.setRoot(&h.it, dir);
    _ = try h.eval("ztk::game save best {score 4}");
    try t.expectEqualStrings("files", try h.eval("dict get [ztk::game info] store"));
    try tmp.dir.access(io, "game-saves/best.save", .{});
    try t.expectEqualStrings("1", try h.eval("file exists /game-saves/best.save"));
}

test "game: -scale runs the steps of the game time, and the time goes on over stop and loop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Moves the clock in frames of 10 ms for MS ms.
    _ = try h.eval(
        \\proc run {ms} { for {set i 0} {$i < $ms / 10} {incr i} { ztk::clock set [expr {[ztk::clock get] + 10}]; update } }
        \\set ::n 0
        \\proc tick {dt} { incr ::n; set ::dt $dt }
        \\ztk::game loop -update tick -rate 100
        \\update
    );
    _ = try h.eval("run 1000");
    try t.expectEqualStrings("100", try h.eval("ztk::game time"));
    // Half speed: 50 steps in a second of the clock, each one of 0.01 s.
    _ = try h.eval("ztk::game loop -scale 0.5; run 1000");
    try t.expectEqualStrings("150 0.01", try h.eval("list [ztk::game time] $::dt"));
    // Double speed, and the info of the game time.
    _ = try h.eval("ztk::game loop -scale 2; run 500");
    try t.expectEqualStrings("250 2.0", try h.eval("list [ztk::game time] [dict get [ztk::game info] scale]"));
    try t.expectEqualStrings("2.5", try h.eval("dict get [ztk::game info] seconds"));
    // Scale 0: no step, and the time stays.
    _ = try h.eval("ztk::game loop -scale 0; run 300");
    try t.expectEqualStrings("250", try h.eval("ztk::game time"));
    // The time goes on over a stop and a new loop, and -time sets it.
    _ = try h.eval("ztk::game stop; ztk::game loop -update tick -scale 1; run 100");
    try t.expectEqualStrings("260", try h.eval("ztk::game time"));
    _ = try h.eval("ztk::game loop -time 0; run 100");
    try t.expectEqualStrings("10", try h.eval("ztk::game time"));
    try t.expectEqualStrings("expected a scale from 0 to 16 but got \"-1\"", try h.evalError("ztk::game loop -scale -1"));
    try t.expectEqualStrings("expected a count of 0 or more but got \"-5\"", try h.evalError("ztk::game loop -time -5"));
}

test "game: a zoom keeps the size of a window taller than the screen (ztk#2334)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 800x1280; update");
    _ = try h.eval("wm attributes . -zoom 2; update");
    try t.expectEqualStrings("400x640", try h.eval("return [winfo width .]x[winfo height .]"));
    _ = try h.eval("wm attributes . -zoom 1; update");
    try t.expectEqualStrings("800x1280", try h.eval("return [winfo width .]x[winfo height .]"));
}
