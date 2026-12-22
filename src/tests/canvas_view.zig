//! Tests of `-yorigin` and `CANVAS view bind` (ztk#1265): the map of the
//! view, the paint against a canvas with the points turned over, the
//! upright items, the pick, the scroll, the exports, and the bindings.
//! The expected values follow docs/dev/canvas-scene.md, as Tk has no such
//! option.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectAll(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("script {s} failed: {s}\n", .{ c[0], h.it.str(h.it.result) catch "?" });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

const make = "wm geometry . 200x100; canvas .c -width 200 -height 100 -highlightthickness 0 -borderwidth 0 -background white; pack .c -fill both -expand 1; update";

test "canvas view: -yorigin bottom turns the map and the scroll over" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(make);
    try expectAll(&h, &.{
        .{ ".c cget -yorigin", "top" },
        .{ "llength [.c configure]", "29" },
        .{ ".c configure -yorigin bottom; .c cget -yorigin", "bottom" },
        .{ "list [.c canvasy 0] [.c canvasy 100] [.c canvasx 30]", "100.0 0.0 30.0" },
        .{ ".c view box", "0.0 0.0 200.0 100.0" },
        .{ "list [.c view map 10 20] [.c view unmap 10 80]", "{10.0 80.0} {10.0 20.0}" },
        .{ ".c view zoom 2 100 20; .c view map 100 20", "100.0 80.0" },
        .{ ".c view center 50 60; .c view map 100 50", "50.0 60.0" },
        .{ ".c view box 0 0 100 50; .c view box", "0.0 0.0 100.0 50.0" },
        // The first fraction is the top of the window, the largest y.
        .{ ".c configure -zoom 1 -scrollregion {0 0 200 400}; .c yview moveto 0; update; list [.c canvasy 0] [.c yview]", "400.0 {0.0 0.25}" },
        .{ ".c yview moveto 1; update; list [.c canvasy 0] [.c canvasy 100]", "100.0 0.0" },
        .{ ".c scan mark 0 0; .c scan dragto 0 50 1; update; .c canvasy 0", "150.0" },
        .{ ".c configure -yorigin top; .c view box", "0.0 50.0 200.0 150.0" },
        .{ "catch {.c configure -yorigin left} m; set m", "bad yorigin \"left\": must be top or bottom" },
        // A new canvas shows y from 0 at its bottom edge.
        .{ "canvas .d -yorigin bottom -width 50 -height 40 -highlightthickness 0 -borderwidth 0; .d view box", "0.0 0.0 50.0 40.0" },
    });
}

/// The items of the paint test: Y gives the word of a y, and S the sign
/// of the angles of an arc.
const items =
    \\proc fill {Y} {
    \\  .c create rectangle 10 [{*}$Y 10] 50 [{*}$Y 30] -fill red -outline black
    \\  .c create oval 60 [{*}$Y 10] 90 [{*}$Y 40] -fill green -width 3
    \\  .c create line 5 [{*}$Y 50] 60 [{*}$Y 50] 80 [{*}$Y 90] -arrow last -width 2 -dash {6 3}
    \\  .c create polygon 100 [{*}$Y 10] 140 [{*}$Y 15] 120 [{*}$Y 45] -fill blue -outline black
    \\  .c create text 100 [{*}$Y 70] -text Hello -anchor nw
    \\  .c create text 30 [{*}$Y 75] -text Turn -angle 30
    \\  .c create image 150 [{*}$Y 60] -image im -anchor sw
    \\  .c create bitmap 170 [{*}$Y 20] -bitmap error
    \\}
    \\proc same {y} {return $y}
    \\proc over {y} {return [expr {100 - $y}]}
    \\image create photo im -width 12 -height 9
    \\im put red -to 0 0 12 3; im put blue -to 0 3 4 9
;

test "canvas view: -yorigin bottom paints what the turned points paint, with upright texts and images" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(make);
    _ = try h.eval(items);
    _ = try h.eval("fill over; update");
    const down = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(down);
    _ = try h.eval(".c delete all; .c configure -yorigin bottom; fill same; update");
    const up = h.head.image(h.win).?;
    var n: usize = 0;
    for (0..down.len / 4) |i| {
        var most: u8 = 0;
        for (0..3) |k| most = @max(most, @max(down[4 * i + k], up.pixels[4 * i + k]) - @min(down[4 * i + k], up.pixels[4 * i + k]));
        if (most > 24) n += 1;
    }
    if (n > 0) {
        std.debug.print("yorigin: {d} pixels differ\n", .{n});
        return error.TestExpectedEqual;
    }
    // The upright items: their boxes go down in the window from the point.
    try expectAll(&h, &.{
        .{ "lassign [.c bbox 13] x0 y0 x1 y1; expr {$y1 == 70 && $y0 < 70}", "1" },
        .{ ".c bbox 15", "150 60 162 69" },
        .{ "image create photo shot; .c image shot; list [shot get 152 32] [shot get 152 38]", "{255 0 0} {0 0 255}" },
        // The character under a window point.
        .{ ".c index 13 @101,65", "0" },
        .{ ".c find closest 20 20", "9" },
        .{ ".c delete all; .c create path {M 10 10 H 40 V 60 H 10 Z} -fill red -outline {}; .c create arc 100 10 140 50 -start 0 -extent 90 -fill blue -outline {}; .c image shot; list [shot get 20 45] [shot get 20 35] [shot get 20 85] [shot get 130 75] [shot get 130 60]", "{255 0 0} {255 255 255} {255 0 0} {0 0 255} {255 255 255}" },
    });
    // The pick is at the window point.
    _ = try h.eval(".c delete all; .c create rectangle 0 0 20 20 -fill red -tags r; set hit {}; .c bind r <Button-1> {set hit yes}; update; event generate .c <Motion> -x 10 -y 90; event generate .c <Button-1> -x 10 -y 90; update");
    try t.expectEqualStrings("yes", try h.eval("set hit"));
}

test "canvas view: svg keeps the texts upright with -yorigin bottom" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(make ++ "; .c configure -yorigin bottom; .c create rectangle 10 10 30 20 -fill red -outline {}; .c create text 50 60 -text Hi -anchor nw");
    const svg = try h.eval(".c svg -x 0 -y 0 -width 200 -height 100");
    try t.expect(std.mem.indexOf(u8, svg, "matrix(1 0 0 -1 0 ") != null);
    try t.expect(std.mem.startsWith(u8, try h.eval(".c pdf -x 0 -y 0 -width 200 -height 100"), "%PDF-"));
}

test "canvas view: bind turns on the zoom of the wheel and the pinch and the drag" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(make);
    try expectAll(&h, &.{
        .{ ".c view bind", "-wheel 0 -pinch 0 -drag 0" },
        .{ "event generate .c <MouseWheel> -delta 120 -x 10 -y 10; .c view zoom", "1.0" },
        .{ ".c view bind -wheel 1 -pinch yes -drag 2; .c view bind", "-wheel 1 -pinch 1 -drag 2" },
        .{ "bindtags .c", ".c ztkViewWheel ztkViewPinch ztkViewDrag2 Canvas . all" },
        .{ "event generate .c <MouseWheel> -delta 480 -x 100 -y 50; list [.c view zoom] [.c view map 100 50]", "2.0 {100.0 50.0}" },
        .{ "event generate .c <MouseWheel> -delta -480 -x 100 -y 50; .c view zoom", "1.0" },
        .{ "event generate .c <Shift-MouseWheel> -delta 480 -x 100 -y 50; .c view zoom", "1.0" },
        .{ "event generate .c <ButtonPress-2> -x 50 -y 50; event generate .c <B2-Motion> -x 40 -y 45; event generate .c <ButtonRelease-2> -x 40 -y 45; .c view map 0 0", "10.0 5.0" },
        .{ "event generate .c <<PinchBegan>> -data 1.000 -x 20 -y 20; event generate .c <<PinchMoved>> -data 2.000 -x 20 -y 20; event generate .c <<PinchMoved>> -data 3.000 -x 20 -y 20; event generate .c <<PinchEnded>> -data 3.000; .c view zoom", "3.0" },
        .{ "info exists ::ztk::priv::viewzoom(.c)", "0" },
        .{ ".c view bind -drag 0 -wheel 0; .c view bind", "-wheel 0 -pinch 1 -drag 0" },
        .{ ".c view bind -pinch 0; bindtags .c", ".c Canvas . all" },
        .{ "catch {.c view bind -drag 9} m; set m", "bad button \"9\": must be from 0 to 5" },
        .{ "catch {.c view bind -spin 1} m; set m", "bad option \"-spin\": must be -drag, -pinch, or -wheel" },
        .{ "catch {.c view bind -wheel} m; set m", "wrong # args: should be \".c view bind ?-wheel boolean? ?-pinch boolean? ?-drag button?\"" },
    });
}
