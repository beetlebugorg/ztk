//! Tests of `ztk::scene` on the headless backend: the backdrop becomes
//! one image item, a resize draws it again, paint changes its pixels, and
//! an animation ends, waits while hidden, and counts slow frames.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "scene: the backdrop becomes one image" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\ztk::scene create .s -background black
        \\pack .s -fill both -expand 1
        \\update
        \\ztk::scene backdrop .s {
        \\    for {set x 0} {$x < 200} {incr x 4} { %W create rectangle $x 50 [expr {$x + 2}] 100 -fill red -width 0 }
        \\}
        \\.s create oval 10 10 20 20 -fill white -tags hero
    );
    // 50 rectangles became one image, and the hero stays an item.
    try t.expectEqualStrings("2", try h.eval("llength [.s find all]"));
    try t.expectEqualStrings("1", try h.eval("dict get [ztk::scene info .s] bakes"));
    try t.expectEqualStrings("hero", try h.eval("lindex [.s gettags [lindex [.s find all] end]] 0"));
    // The pixels of the backdrop are the pixels of the rectangles.
    try t.expectEqualStrings("255 0 0", try h.eval("set img [.s itemcget ztk_backdrop -image]; $img get 0 60"));
    // Paint changes one pixel of the photo.
    _ = try h.eval("ztk::scene paint .s #00ff00 0 60 1 61");
    try t.expectEqualStrings("0 255 0", try h.eval("$img get 0 60"));
    // A resize draws the backdrop again, after the resize stops.
    _ = try h.eval("wm geometry . 300x100; update; after 200; update");
    try t.expectEqualStrings("2", try h.eval("dict get [ztk::scene info .s] bakes"));
    try t.expectEqualStrings("300", try h.eval("image width $img"));
    try t.expectEqualStrings("\"x\" is not a scene", try h.evalError("ztk::scene info x"));
}

test "scene: an animation ends, and done stops it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::scene create .s -width 100 -height 50
        \\pack .s
        \\update
        \\set n 0
        \\set id [ztk::scene animate .s {incr ::n; if {$::n == 5} { return done }} -fps 50]
        \\after 1000 {set ::wait 1}; vwait ::wait
    );
    try t.expectEqualStrings("5", try h.eval("set n"));
    try t.expectEqualStrings("", try h.eval("dict get [ztk::scene info .s] animations"));
    _ = try h.eval("set m 0; ztk::scene animate .s {incr ::m} -fps 10 -for 300; after 1000 {set ::wait 2}; vwait ::wait");
    try t.expect(std.fmt.parseInt(u32, try h.eval("set m"), 10) catch 99 <= 4);
    try t.expectEqualStrings("bad -fps \"0\": must be 1 to 120", try h.evalError("ztk::scene animate .s {} -fps 0"));
}

test "scene: an animation waits while the window is hidden" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::scene create .s -width 100 -height 50
        \\pack .s
        \\update
        \\set n 0
        \\set id [ztk::scene animate .s {incr ::n} -fps 20 -for 0]
        \\after 200 {set ::wait 1}; vwait ::wait
        \\wm withdraw .
        \\set k $n
        \\after 500 {set ::wait 2}; vwait ::wait
    );
    // At most one frame after the window hid.
    try t.expect(std.fmt.parseInt(i64, try h.eval("expr {$n - $k}"), 10) catch 99 <= 1);
    try t.expectEqualStrings("waiting", try h.eval("dict get [dict get [ztk::scene info .s] animations] $id state"));
    _ = try h.eval("wm deiconify .; update; after 200 {set ::wait 3}; vwait ::wait; ztk::scene stop $id");
    try t.expectEqualStrings("running", try h.eval("expr {$n - $k > 1 ? {running} : {waiting}}"));
}

test "scene: a paint before the first draw and before a resize stays" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\ztk::scene create .s -background black
        \\pack .s -fill both -expand 1
        \\ztk::scene backdrop .s { %W create rectangle 0 0 400 100 -fill blue -width 0 }
        \\ztk::scene paint .s #ff0000 10 10 12 12
        \\update; after 200; update
        \\set img [.s itemcget ztk_backdrop -image]
    );
    try t.expectEqualStrings("255 0 0", try h.eval("$img get 10 10"));
    try t.expectEqualStrings("0 0 255", try h.eval("$img get 20 20"));
    _ = try h.eval("wm geometry . 300x100; update; after 200; update");
    try t.expectEqualStrings("255 0 0", try h.eval("$img get 10 10"));
}
