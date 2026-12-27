//! Tests of the commands of ztk for a phone: the events of each finger
//! (<<TouchBegan>>, <<TouchMoved>>, <<TouchEnded>>), `tk touchscreen`,
//! `tk appdata`, and `wm attributes -orientation` and `-zoom`, with the
//! zoom host of the web build and the pixels that a window keeps at each
//! zoom.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const event = @import("../base/event.zig");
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

test "phone: the events of a finger have the time of the system (#2613)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::log {}; frame .a -width 100 -height 100; pack .a; foreach e {TouchBegan TouchMoved TouchEnded} {bind .a <<$e>> {lappend ::log %t}}; update");
    for ([_]event.TouchPhase{ .began, .moved, .ended }, [_]u32{ 1000, 1016, 1200 }) |phase, ms| {
        h.head.push(.{ .touch = .{ .window = h.win, .id = 1, .phase = phase, .x = 10, .y = 10, .time_ms = ms } });
    }
    try h.update();
    try t.expectEqualStrings("1000 1016 1200", try h.eval("set ::log"));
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

/// The factor that `zoomHost` got.
var host_zoom: f32 = 0;

/// A zoom host that keeps the window at its size and doubles its scale,
/// as no rule of the backend does.
fn zoomHost(w: *@import("../platform/platform.zig").Window, factor: f32) void {
    host_zoom = factor;
    w.scale = 2;
}

test "phone: the zoom host of the headless backend gets the zoom in place of the backend" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 300 -height 200; pack .f; update");
    host_zoom = 0;
    h.head.zoom_host = zoomHost;
    _ = try h.eval("wm attributes . -zoom 2; update");
    try t.expect(host_zoom == 2);
    // The backend did not divide the size, and did not set the scale of its rule.
    try t.expect(h.head.zoom == 1);
    try t.expect(h.win.scale == 2);
    try t.expectEqualStrings("2 300 200", try h.eval("list [wm attributes . -zoom] [winfo width .] [winfo height .]"));
}

test "phone: a frame has the pixels that its window keeps for the size of the toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A page of 413 by 839 pixels and a zoom of 2: the size rounds up to
    // 207 by 420, and that size times the scale is 414 by 840 pixels.
    _ = try h.eval("wm geometry . 207x420; update");
    h.head.setScale(h.win, 2);
    try h.update();
    try t.expectEqual(@as(u32, 414), h.app.lastScene().width);
    try t.expectEqual(@as(u32, 840), h.app.lastScene().height);
    // The window keeps 413 by 839 pixels: the frame is cut.
    h.win.pixels = .{ .size = .{ .w = 207, .h = 420 }, .px = .{ 413, 839 } };
    _ = try h.eval(". configure -background #123456; update");
    try t.expectEqual(@as(u32, 413), h.app.lastScene().width);
    try t.expectEqual(@as(u32, 839), h.app.lastScene().height);
    // The window keeps 415 by 841 pixels: the frame has them, and the
    // last pixel of each row and of each column shows the background.
    h.win.pixels = .{ .size = .{ .w = 207, .h = 420 }, .px = .{ 415, 841 } };
    _ = try h.eval(". configure -background #654321; update");
    try t.expectEqual(@as(u32, 415), h.app.lastScene().width);
    try t.expectEqual(@as(u32, 841), h.app.lastScene().height);
    // The pixels are for one size: a toplevel of another size has its
    // size times the scale.
    _ = try h.eval("wm geometry . 100x50; update");
    try t.expectEqual(@as(u32, 200), h.app.lastScene().width);
    try t.expectEqual(@as(u32, 100), h.app.lastScene().height);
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
