//! Tests of the canvas: the options and the messages of `wish` 8.6.16,
//! each item type, each subcommand, tag expressions, `find`, item
//! bindings with Enter and Leave, the scroll protocol with a scroll
//! region and increments, window items, the stand-in `image` command,
//! and `ztk::animate` on canvas items. The expected values come from
//! `wish` 8.6.16 under `xvfb-run`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const ztcl = @import("ztcl");
const scene = @import("../scene.zig");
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

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.evalError(c[0]) catch |e| {
            std.debug.print("script {s} gave no error\n", .{c[0]});
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "canvas: options and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 0 0 1 1; image create photo p1 -width 4 -height 4");
    // `image create photo -file` reads through `open`, so the messages of a file need the file commands, as in wish.
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setHost(&h.it);
    try expectAll(&h, &.{
        .{ ".c configure -confine", "-confine confine Confine 1 1" },
        .{ ".c configure -closeenough", "-closeenough closeEnough CloseEnough 1 1.0" },
        .{ ".c configure -scrollregion", "-scrollregion scrollRegion ScrollRegion {} {}" },
        .{ ".c configure -xscrollincrement", "-xscrollincrement xScrollIncrement ScrollIncrement 0 0" },
        .{ ".c cget -state", "normal" },
        .{ "llength [.c configure]", "29" },
        .{ "llength [.c configure -all]", "31" },
    });
    try expectErrors(&h, &.{
        .{ ".c bogus", "bad option \"bogus\": must be addtag, bbox, bind, canvasx, canvasy, cget, configure, coords, create, dchars, delete, dtag, find, focus, gettags, icursor, imove, index, insert, itemcget, itemconfigure, lower, move, moveto, postscript, raise, rchars, scale, scan, select, type, xview, or yview" },
        .{ ".c create", "wrong # args: should be \".c create type coords ?arg ...?\"" },
        .{ ".c create foo 1 2", "unknown or ambiguous item type \"foo\"" },
        .{ ".c create rect 1 2", "wrong # coordinates: expected 0 or 4, got 2" },
        .{ ".c create line 1", "wrong # coordinates: expected an even number, got 1" },
        .{ ".c create rectangle 1 2 3 x", "bad screen distance \"x\"" },
        .{ ".c create oval 1 2 3 4 -bogus 1", "unknown option \"-bogus\"" },
        .{ ".c coords", "wrong # args: should be \".c coords tagOrId ?x y x y ...?\"" },
        .{ ".c find", "wrong # args: should be \".c find searchCommand ?arg ...?\"" },
        .{ ".c find bogus", "bad search command \"bogus\": must be above, all, below, closest, enclosed, overlapping, or withtag" },
        .{ ".c find closest", "wrong # args: should be \".c find closest x y ?halo? ?start?\"" },
        .{ ".c find above", "wrong # args: should be \".c find above tagOrId\"" },
        .{ ".c find overlapping 1 2 3", "wrong # args: should be \".c find overlapping x1 y1 x2 y2\"" },
        .{ ".c find all 1", "wrong # args: should be \".c find all\"" },
        .{ ".c move 1", "wrong # args: should be \".c move tagOrId xAmount yAmount\"" },
        .{ ".c scale 1 2", "wrong # args: should be \".c scale tagOrId xOrigin yOrigin xScale yScale\"" },
        .{ ".c bind 1 <Foo>", "bad event type or keysym \"Foo\"" },
        .{ ".c bind", "wrong # args: should be \".c bind tagOrId ?sequence? ?command?\"" },
        .{ ".c addtag", "wrong # args: should be \".c addtag tag searchCommand ?arg ...?\"" },
        .{ ".c addtag x bogus", "bad search command \"bogus\": must be above, all, below, closest, enclosed, overlapping, or withtag" },
        .{ ".c find withtag {a &&}", "missing tag in tag search expression" },
        .{ ".c find withtag {!}", "missing tag in tag search expression" },
        .{ ".c xview bogus", "unknown option \"bogus\": must be moveto or scroll" },
        .{ ".c create rectangle 0 0 10 10 -fill bogus", "unknown color name \"bogus\"" },
        .{ ".c create rectangle 0 0 10 10 -width x", "bad screen distance \"x\"" },
        .{ ".c create rectangle 0 0 10 10 -state x", "bad state value \"x\": must be normal, hidden, or disabled" },
        .{ ".c create line 0 0 10 10 -arrow x", "bad arrow spec \"x\": must be none, first, last, or both" },
        .{ ".c create line 0 0 10 10 -capstyle x", "bad cap style \"x\": must be butt, projecting, or round" },
        .{ ".c create line 0 0 10 10 -joinstyle x", "bad join style \"x\": must be bevel, miter, or round" },
        .{ ".c create line 0 0 10 10 -smooth x", "expected boolean value but got \"x\"" },
        .{ ".c create line 0 0 10 10 -dash x", "expected integer in the range 1..255 but got \"x\"" },
        .{ ".c create arc 0 0 10 10 -style x", "bad -style option \"x\": must be arc, chord, or pieslice" },
        .{ ".c create text 0 0 -anchor x", "bad anchor position \"x\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ ".c create image 0 0 -image nope", "image \"nope\" doesn't exist" },
        .{ ".c create bitmap 0 0 -bitmap nope", "bitmap \"nope\" not defined" },
        .{ ".c create window 0 0 -window .nope", "bad window path name \".nope\"" },
        .{ ".c configure -scrollregion {1 2 3}", "bad scrollRegion \"1 2 3\"" },
        .{ ".c configure -state foo", "bad state value \"foo\": must be normal or disabled" },
        .{ ".c canvasx", "wrong # args: should be \".c canvasx screenx ?gridspacing?\"" },
        .{ ".c canvasx 1 x", "bad screen distance \"x\"" },
        .{ ".c gettags", "wrong # args: should be \".c gettags tagOrId\"" },
        .{ ".c type", "wrong # args: should be \".c type tag\"" },
        .{ ".c bbox", "wrong # args: should be \".c bbox tagOrId ?tagOrId ...?\"" },
        .{ ".c lower", "wrong # args: should be \".c lower tagOrId ?belowThis?\"" },
        .{ ".c raise", "wrong # args: should be \".c raise tagOrId ?aboveThis?\"" },
        .{ ".c moveto 1 2", "wrong # args: should be \".c moveto tagOrId x y\"" },
        .{ ".c dchars", "wrong # args: should be \".c dchars tagOrId first ?last?\"" },
        .{ ".c insert 1", "wrong # args: should be \".c insert tagOrId beforeThis string\"" },
        .{ ".c index 1", "wrong # args: should be \".c index tagOrId string\"" },
        .{ ".c icursor 1", "wrong # args: should be \".c icursor tagOrId index\"" },
        .{ ".c select", "wrong # args: should be \".c select option ?tagOrId? ?arg?\"" },
        .{ ".c select bogus", "bad select option \"bogus\": must be adjust, clear, from, item, or to" },
        .{ ".c focus 1 2", "wrong # args: should be \".c focus ?tagOrId?\"" },
        .{ ".c itemcget 1", "wrong # args: should be \".c itemcget tagOrId option\"" },
        .{ ".c itemcget 1 -bogus", "unknown option \"-bogus\"" },
        .{ ".c dtag", "wrong # args: should be \".c dtag tagOrId ?tagToDelete?\"" },
        .{ ".c rchars 1 2", "wrong # args: should be \".c rchars tagOrId first last string\"" },
        .{ ".c imove 1 2", "wrong # args: should be \".c imove tagOrId index x y\"" },
        .{ ".c scan", "wrong # args: should be \".c scan mark|dragto x y ?dragGain?\"" },
        .{ ".c scan bogus 1 2", "bad scan option \"bogus\": must be mark or dragto" },
        .{ ".c index 1 bogus", "can't find an indexable item \"1\"" },
        .{ "image create bogus", "image type \"bogus\" doesn't exist" },
        .{ "image create photo -file /nonexistent.png", "couldn't open \"/nonexistent.png\": no such file or directory" },
        .{ "image delete nope", "image \"nope\" doesn't exist" },
        .{ "image width nope", "image \"nope\" doesn't exist" },
        .{ "image", "wrong # args: should be \"image option ?args?\"" },
        .{ "image bogus", "bad option \"bogus\": must be create, delete, height, inuse, names, type, types, or width" },
    });
    // A bad scroll region keeps the old value.
    _ = try h.eval(".c configure -scrollregion {0 0 10 10}");
    _ = try h.evalError(".c configure -scrollregion bad");
    try t.expectEqualStrings("0 0 10 10", try h.eval(".c cget -scrollregion"));
}

test "canvas: the defaults of each item type" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; image create photo p1 -width 4 -height 4");
    const cases = [_][2][]const u8{
        .{ "arc {0 0 10 10}", "-activedash {} -activefill {} -activeoutline {} -activeoutlinestipple {} -activestipple {} -activewidth 0.0 -dash {} -dashoffset 0 -disableddash {} -disabledfill {} -disabledoutline {} -disabledoutlinestipple {} -disabledstipple {} -disabledwidth 0.0 -extent 90 -fill {} -offset 0,0 -outline #000000 -outlineoffset 0,0 -outlinestipple {} -start 0 -state {} -stipple {} -style {} -tags {} -width 1.0" },
        .{ "bitmap {5 5}", "-activebackground {} -activebitmap {} -activeforeground {} -anchor center -background {} -bitmap {} -disabledbackground {} -disabledbitmap {} -disabledforeground {} -foreground #000000 -state {} -tags {}" },
        .{ "image {5 5}", "-activeimage {} -anchor center -disabledimage {} -image {} -state {} -tags {}" },
        .{ "line {0 0 10 10}", "-activedash {} -activefill {} -activestipple {} -activewidth 0.0 -arrow none -arrowshape {8 10 3} -capstyle butt -fill #000000 -dash {} -dashoffset 0 -disableddash {} -disabledfill {} -disabledstipple {} -disabledwidth 0.0 -joinstyle round -offset 0,0 -smooth 0 -splinesteps 12 -state {} -stipple {} -tags {} -width 1.0" },
        .{ "oval {0 0 10 10}", "-activedash {} -activefill {} -activeoutline {} -activeoutlinestipple {} -activestipple {} -activewidth 0.0 -dash {} -dashoffset 0 -disableddash {} -disabledfill {} -disabledoutline {} -disabledoutlinestipple {} -disabledstipple {} -disabledwidth 0.0 -fill {} -offset 0,0 -outline #000000 -outlineoffset 0,0 -outlinestipple {} -state {} -stipple {} -tags {} -width 1.0" },
        .{ "polygon {0 0 10 10 5 5}", "-activedash {} -activefill {} -activeoutline {} -activeoutlinestipple {} -activestipple {} -activewidth 0.0 -dash {} -dashoffset 0 -disableddash {} -disabledfill {} -disabledoutline {} -disabledoutlinestipple {} -disabledstipple {} -disabledwidth 0.0 -fill #000000 -joinstyle round -offset 0,0 -outline {} -outlineoffset 0,0 -outlinestipple {} -smooth 0 -splinesteps 12 -state {} -stipple {} -tags {} -width 1.0" },
        .{ "rectangle {0 0 10 10}", "-activedash {} -activefill {} -activeoutline {} -activeoutlinestipple {} -activestipple {} -activewidth 0.0 -dash {} -dashoffset 0 -disableddash {} -disabledfill {} -disabledoutline {} -disabledoutlinestipple {} -disabledstipple {} -disabledwidth 0.0 -fill {} -offset 0,0 -outline #000000 -outlineoffset 0,0 -outlinestipple {} -state {} -stipple {} -tags {} -width 1.0" },
        .{ "text {5 5}", "-activefill {} -activestipple {} -anchor center -angle 0.0 -disabledfill {} -disabledstipple {} -fill #000000 -font TkDefaultFont -justify left -offset 0,0 -state {} -stipple {} -tags {} -text {} -underline -1 -width 0" },
        .{ "window {5 5}", "-anchor center -height 0 -state {} -tags {} -width 0 -window {}" },
    };
    for (cases) |c| {
        var buf: [512]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set id [.c create {s}]; set l {{}}; foreach o [.c itemconfigure $id] {{ lappend l [lindex $o 0] [lindex $o 3] }}; set l", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(s));
    }
}

test "canvas: coordinates, bbox, find, tags, and text editing as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; pack .c; update");
    try expectAll(&h, &.{
        .{ ".c create rectangle 10 10 50 30", "1" },
        .{ ".c bbox 1", "9 9 51 31" },
        .{ ".c create rectangle 10 10 50 30 -width 4", "2" },
        .{ ".c bbox 2", "8 8 52 32" },
        .{ ".c create oval 0 0 20 20 -width 0", "3" },
        .{ ".c bbox 3", "0 0 20 20" },
        .{ ".c create line 0 0 100 0 -width 3", "4" },
        .{ ".c bbox 4", "-4 -4 104 4" },
        .{ ".c create line 0 0 100 0 -arrow last", "5" },
        .{ ".c bbox 5", "-2 -4 102 5" },
        .{ ".c create polygon 0 0 10 0 5 10", "6" },
        .{ ".c bbox 6", "-1 -1 11 11" },
        .{ ".c create text 50 50 -text hello", "7" },
        .{ ".c create arc 0 0 100 100 -start 0 -extent 90", "8" },
        .{ ".c bbox 8", "48 -2 102 52" },
        .{ ".c coords 1", "10.0 10.0 50.0 30.0" },
        .{ ".c move 1 1.5 2; .c coords 1", "11.5 12.0 51.5 32.0" },
        .{ ".c scale 1 0 0 2 0.5; .c coords 1", "23.0 6.0 103.0 16.0" },
        .{ ".c find overlapping 0 0 20 20", "2 3 4 5 6" },
        .{ ".c find enclosed -5 -5 60 40", "2 3 6" },
        .{ ".c find closest 52 31", "2" },
        .{ ".c addtag foo withtag 1; .c addtag bar all; .c gettags 1", "foo bar" },
        .{ ".c find withtag {foo&&bar}", "1" },
        .{ ".c find withtag {!foo}", "2 3 4 5 6 7 8" },
        .{ ".c find withtag {foo^bar}", "2 3 4 5 6 7 8" },
        .{ ".c find withtag {(foo||bar)&&!foo}", "2 3 4 5 6 7 8" },
        .{ ".c addtag baz withtag 2; .c find withtag {foo&&baz||bar}", "1" },
        .{ ".c dtag 2 baz; .c find withtag all", "1 2 3 4 5 6 7 8" },
        // `all` in an expression is a plain tag, as in wish 8.6.16 and 9.1.0.
        .{ ".c find withtag {!all}", "1 2 3 4 5 6 7 8" },
        .{ ".c find withtag {all&&foo}", "" },
        .{ ".c dtag 1 bar; .c gettags 1", "foo" },
        .{ ".c type 7", "text" },
        .{ ".c insert 7 2 XX; .c itemcget 7 -text", "heXXllo" },
        .{ ".c index 7 end", "7" },
        .{ ".c dchars 7 0 1; .c itemcget 7 -text", "XXllo" },
        .{ ".c rchars 7 0 0 Q; .c itemcget 7 -text", "QXllo" },
        .{ ".c raise 1; .c find all", "2 3 4 5 6 7 8 1" },
        .{ ".c lower 1 3; .c find all", "2 1 3 4 5 6 7 8" },
        .{ ".c find above 1", "3" },
        .{ ".c find below 1", "2" },
        .{ ".c moveto 1 100 100; .c coords 1", "101.0 101.0 181.0 111.0" },
        .{ ".c imove 6 1 50 50; .c coords 6", "50.0 50.0 10.0 0.0 5.0 10.0" },
        .{ ".c itemconfigure 1 -fill", "-fill {} {} {} {}" },
        .{ ".c itemconfigure 1 -tags", "-tags {} {} {} foo" },
        .{ ".c create line 0 0 10 10 20 0 -smooth 1", "9" },
        .{ ".c bbox 9", "-2 -2 22 12" },
        .{ ".c create oval 0 0 10 10 -state hidden", "10" },
        .{ ".c find overlapping 0 0 5 5", "3 4 5 9" },
        .{ ".c focus", "" },
        .{ ".c focus 7; .c focus", "7" },
        .{ ".c icursor 7 2; .c index 7 insert", "2" },
        .{ ".c select from 7 0; .c select to 7 2; .c select item", "7" },
        .{ ".c index 7 sel.first", "0" },
        .{ ".c index 7 sel.last", "2" },
        .{ ".c bind 1 <Enter> {puts hi}; .c bind 1", "<Enter>" },
        .{ ".c bind 1 <Enter>", "puts hi" },
        .{ ".c delete 1; .c find all", "2 3 4 5 6 7 8 9 10" },
        .{ ".c bbox nothing", "" },
        .{ ".c insert 6 2 {7 8}; .c coords 6", "50.0 50.0 7.0 8.0 10.0 0.0 5.0 10.0" },
        .{ ".c dchars 6 2; .c coords 6", "50.0 50.0 10.0 0.0 5.0 10.0" },
        .{ ".c itemconfigure 4 -tags {a b a}; .c gettags 4", "a b a" },
        .{ ".c delete a; .c find withtag b", "" },
    });
}

test "canvas: the scroll protocol with a scroll region and increments" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0 -xscrollcommand {lappend log}; pack .c; update");
    try expectAll(&h, &.{
        .{ ".c canvasx 10", "10.0" },
        .{ ".c xview", "0.0 1.0" },
        .{ ".c xview scroll 1 units; .c canvasx 0", "20.0" },
        .{ ".c xview", "0.0 1.0" },
        .{ ".c xview moveto 0; .c canvasx 0", "0.0" },
        .{ ".c configure -scrollregion {0 0 1000 500}; update; .c xview", "0.0 0.2" },
        .{ ".c yview", "0.0 0.2" },
        .{ ".c canvasx 0", "0.0" },
        .{ ".c xview scroll 1 units; .c canvasx 0", "20.0" },
        .{ ".c xview scroll 1 pages; .c canvasx 0", "200.0" },
        .{ ".c xview", "0.2 0.4" },
        .{ ".c xview moveto 0.5; .c canvasx 0", "500.0" },
        .{ ".c xview moveto 1; .c canvasx 0", "800.0" },
        .{ ".c configure -xscrollincrement 25; .c xview moveto 0.0; .c xview scroll 1 units; .c canvasx 0", "25.0" },
        .{ ".c canvasx 13 10", "40.0" },
        .{ "update; lrange $log end-1 end", "0.025 0.225" },
        .{ ".c configure -xscrollincrement 0; .c scan mark 100 0; .c scan dragto 90 0 1; .c canvasx 0", "35.0" },
        .{ ".c xview moveto 0; .c yview moveto 0; update; event generate .c <MouseWheel> -delta -120 -x 50 -y 50; .c canvasy 0", "20.0" },
    });
}

test "canvas: a wheel and a touchpad leave a canvas with no scroll region" {
    // ztk#950: with no -scrollregion a canvas has no range, so a flick
    // moved the picture away with no limit.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; pack .c; update");
    try expectAll(&h, &.{
        .{ "event generate .c <MouseWheel> -delta -120 -x 50 -y 50; .c canvasy 0", "0.0" },
        .{ "event generate .c <Shift-MouseWheel> -delta -120 -x 50 -y 50; .c canvasx 0", "0.0" },
        .{ "event generate .c <TouchpadScroll> -delta [expr {(-30 << 16) | (-40 & 0xffff)}] -x 50 -y 50; list [.c canvasx 0] [.c canvasy 0]", "0.0 0.0" },
        .{ "ztk::inject . pan 50 50 -30 -40; update; list [.c canvasx 0] [.c canvasy 0]", "0.0 0.0" },
        // A script still scrolls it.
        .{ ".c yview scroll 1 units; .c canvasy 0", "10.0" },
        // With a region, the wheel scrolls.
        .{ ".c yview moveto 0; .c configure -scrollregion {0 0 1000 500}; update; event generate .c <MouseWheel> -delta -120 -x 50 -y 50; .c canvasy 0", "20.0" },
    });
}

test "canvas: item bindings, Enter and Leave, and the current item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; place .c -x 0 -y 0
        \\.c create rectangle 10 10 50 50 -fill red -activefill blue -tags box
        \\.c create oval 100 10 140 50 -fill green -tags round
        \\.c bind box <Enter> {lappend log enter-box}
        \\.c bind box <Leave> {lappend log leave-box}
        \\.c bind all <Enter> {lappend log enter-all}
        \\.c bind round <Button-1> {lappend log click-%x-%y}
        \\.c bind 2 <ButtonRelease-1> {lappend log release}
        \\bind .c <Button-1> {lappend log widget}
        \\update
    );
    h.head.pointerMove(h.win, 30, 30);
    try h.update();
    try t.expectEqualStrings("enter-all enter-box", try h.eval("set log"));
    try t.expectEqualStrings("1", try h.eval(".c find withtag current"));
    try t.expectEqualStrings("box current", try h.eval(".c gettags current"));
    h.head.pointerMove(h.win, 120, 30);
    try h.update();
    try t.expectEqualStrings("enter-all enter-box leave-box enter-all", try h.eval("set log"));
    _ = try h.eval("set log {}");
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    // The item binding runs before the binding of the widget.
    try t.expectEqualStrings("click-120-30 widget release", try h.eval("set log"));
    h.head.pointerMove(h.win, 180, 90);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".c find withtag current"));
    // A disabled item is not the current item.
    _ = try h.eval(".c itemconfigure box -state disabled");
    h.head.pointerMove(h.win, 30, 30);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".c find withtag current"));
}

test "canvas: each item type paints, in light and dark" {
    for ([_]bool{ false, true }) |dark| {
        var h: Harness = undefined;
        try h.initExamples(dark);
        defer h.deinit();
        _ = try h.eval(
            \\image create photo pic -width 4 -height 2
            \\pic put {{red green blue #ffffff} {#000000 #000000 red red}}
            \\canvas .c -width 300 -height 200; pack .c
            \\.c create rectangle 10 10 60 40 -fill #ff0000 -outline #000000 -width 2
            \\.c create oval 70 10 110 50 -fill #00ff00
            \\.c create oval 120 10 180 40 -fill #0000ff -outline #ff0000 -dash {4 2}
            \\.c create arc 190 10 240 60 -start 30 -extent 120 -fill yellow
            \\.c create line 10 60 100 60 100 100 -width 3 -arrow both -smooth 1
            \\.c create line 10 120 100 120 -dash . -capstyle round
            \\.c create polygon 120 60 160 60 140 100 -fill purple -outline black -width 2
            \\.c create text 200 100 -text "Hello\nworld" -anchor nw -underline 0
            \\.c create image 20 150 -image pic -anchor nw
            \\.c create bitmap 60 160 -bitmap error
            \\button .c.b -text Go
            \\.c create window 250 160 -window .c.b
            \\update
        );
        const sc = h.app.lastScene();
        try t.expect(sc.quads.items.len > 20);
        // The image and the bitmap are one image quad each.
        var imgs: usize = 0;
        for (sc.quads.items) |q| {
            if (q.kind == @backingInt(@import("../scene.zig").Kind.image) and q.params[0] == 1) imgs += 1;
        }
        try t.expectEqual(@as(usize, 2), imgs);
        // The window item placed its button.
        try expectAll(&h, &.{
            .{ "winfo ismapped .c.b", "1" },
            .{ "winfo manager .c.b", "canvas" },
            .{ "expr {abs([winfo x .c.b] + [winfo width .c.b]/2 - 250) <= 1}", "1" },
            .{ "image names", "pic ::tk::icons::error ::tk::icons::information ::tk::icons::question ::tk::icons::warning" },
            .{ "list [image width pic] [image height pic]", "4 2" },
            .{ "pic get 1 0", "0 128 0" },
            .{ ".c bbox 9", "20 150 24 152" },
            .{ ".c bbox 10", "52 152 69 169" },
        });
        // Deleting the button clears the window option.
        _ = try h.eval("destroy .c.b; update");
        try t.expectEqualStrings("", try h.eval(".c itemcget 11 -window"));
    }
}

test "canvas: ztk::animate moves items, with a frame in the middle and a replace" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; pack .c
        \\.c create rectangle 0 0 10 10 -fill #000000 -outline {} -tags r
        \\update
        \\set t0 [ztk::clock get]
        \\set id [ztk::animate {.c r} -coords {100 0 110 10} -fill #ff0000 -duration 100 -easing linear -command {set done 1}]
        \\update
    );
    try t.expect(std.mem.startsWith(u8, try h.eval("set id"), "anim#"));
    try t.expect(std.mem.indexOf(u8, try h.eval("ztk::animate info $id"), "-target {.c 1}") != null);
    // The render thread gets the quads now and at the end.
    const f = h.app.render.last.?;
    try t.expectEqual(@as(usize, 1), f.anims.items.len);
    const t0 = f.time_us;
    try t.expect(h.app.render.advance(t0 + 50_000));
    const q = f.scene.quads.items[f.anims.items[0].first];
    try t.expectApproxEqAbs(@as(f32, 50), q.rect[0], 1);
    try t.expectApproxEqAbs(@as(f32, 0.5), q.fill[0], 0.02);
    // A frame of the App at a fixed time in the middle.
    _ = try h.eval("ztk::clock set [expr {$t0 + 50}]; update");
    try t.expectEqualStrings("50.0", try h.eval("lindex [.c coords 1] 0"));
    // A replace starts from the shown value.
    _ = try h.eval("ztk::animate {.c 1} -coords {0 50 10 60} -duration 100 -easing linear; ztk::clock set [expr {$t0 + 100}]; update");
    try t.expectEqualStrings("25.0 25.0", try h.eval("lrange [.c coords 1] 0 1"));
    _ = try h.eval("ztk::clock set [expr {$t0 + 300}]; update; update");
    try t.expectEqualStrings("0.0 50.0 10.0 60.0", try h.eval(".c coords 1"));
    try t.expectEqualStrings("#ff0000", try h.eval(".c itemcget 1 -fill"));
    try t.expectEqualStrings("", try h.eval("ztk::animate info"));
    try t.expectEqualStrings("1", try h.eval("set done"));
}

test "canvas: a text that the edge cuts shows its own letters in each moment of a move (ztk#2586)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // Two lines, 0 and 1, go up by one line in a canvas of one line. Then
    // ten digits go to the left in a canvas of 60 pixels. In each moment
    // the item looks as it does when `coords` puts it at that place.
    _ = try h.eval(
        \\set high [font metrics {Helvetica 32} -linespace]
        \\canvas .c -width 60 -height $high -background white -highlightthickness 0
        \\pack .c
        \\ztk::animate reduce 0
        \\proc differ {to} {
        \\    set home [.c coords col]
        \\    set bad {}
        \\    foreach ms {20 100 200 300} {
        \\        .c coords col {*}$home
        \\        set from [ztk::clock get]
        \\        ztk::clock set $from
        \\        update
        \\        set id [ztk::animate {.c col} -coords $to -duration 400 -easing linear]
        \\        ztk::clock set [expr {$from + $ms}]
        \\        update
        \\        set at [.c coords col]
        \\        set moved [ztk::snapshot .c]
        \\        ztk::animate cancel $id
        \\        .c coords col 10 200
        \\        update
        \\        .c coords col {*}$at
        \\        update
        \\        if {$moved ne [ztk::snapshot .c]} { lappend bad $ms }
        \\    }
        \\    .c coords col {*}$home
        \\    return $bad
        \\}
        \\.c create text 10 0 -anchor nw -text 0\n1 -font {Helvetica 32} -tags col
        \\update
    );
    try t.expectEqualStrings("", try h.eval("differ [list 10 -$high]"));
    _ = try h.eval(".c itemconfigure col -text 0123456789; update");
    try t.expectEqualStrings("", try h.eval("differ {-140 0}"));
}

test "canvas: a width that an easing takes past 0 stays at 0 (ztk#2585)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 100 -height 60 -background white -highlightthickness 0
        \\pack .c
        \\.c create rectangle 10 10 60 40 -fill {} -outline red -width 2 -tags x
        \\ztk::animate reduce 0
        \\update
        \\set from [ztk::clock get]
        \\ztk::clock set $from
        \\update
        \\ztk::animate {.c x} -width 0 -duration 400 -easing {cubic-bezier 0.5 -1 0.5 2}
        \\ztk::clock set [expr {$from + 320}]
        \\update
        \\set w320 [.c itemcget x -width]
        \\set s320 [ztk::snapshot .c]
        \\ztk::clock set [expr {$from + 400}]
        \\update
    );
    // The same picture as at the end, where the width is 0: no outline.
    try t.expectEqualStrings("0", try h.eval("set w320"));
    try t.expectEqualStrings("0", try h.eval(".c itemcget x -width"));
    try t.expectEqualStrings("1", try h.eval("expr {$s320 eq [ztk::snapshot .c]}"));
    // On the way up from 0, the same curve goes below 0 at its start.
    _ = try h.eval("set from [ztk::clock get]; ztk::animate {.c x} -width 4 -duration 400 -easing {cubic-bezier 0.5 -1 0.5 2}; ztk::clock set [expr {$from + 80}]; update");
    try t.expectEqualStrings("0", try h.eval(".c itemcget x -width"));
}

test "canvas: a polygon, a line, and an oval of a new size show in each moment of a move" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // The red pixels of a grid, and the left one.
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -background white -highlightthickness 0 -bd 0; pack .c
        \\proc red {} {
        \\    set p [image create photo -data [ztk::snapshot .c]]
        \\    set seen {}
        \\    for {set x 0} {$x < 200} {incr x 4} {
        \\        for {set y 0} {$y < 100} {incr y 4} { if {[$p get $x $y] eq {255 0 0}} { lappend seen $x } }
        \\    }
        \\    image delete $p
        \\    return [list [llength $seen] [lindex $seen 0]]
        \\}
        \\proc moved {kind from to width} {
        \\    .c delete all
        \\    .c create $kind $from -fill red -width $width -tags x
        \\    update
        \\    set t [ztk::clock get]
        \\    ztk::clock set $t
        \\    ztk::animate {.c x} -coords $to -duration 400 -easing linear
        \\    set left -1
        \\    foreach ms {100 200 300 500} {
        \\        ztk::clock set [expr {$t + $ms}]; update
        \\        lassign [red] n x
        \\        if {$n < 10 || $x <= $left} { return "$kind at $ms ms: $n pixels from $x, before from $left" }
        \\        set left $x
        \\    }
        \\    return ok
        \\}
    );
    try t.expectEqualStrings("ok", try h.eval("moved rectangle {20 30 60 70} {120 30 160 70} 1"));
    try t.expectEqualStrings("ok", try h.eval("moved polygon {20 30 60 30 60 70 20 70} {120 30 160 30 160 70 120 70} 1"));
    try t.expectEqualStrings("ok", try h.eval("moved line {20 30 60 70} {120 30 160 70} 8"));
    try t.expectEqualStrings("ok", try h.eval("moved oval {20 30 60 70} {120 30 161 70} 1"));
    // A color alone still goes to the render thread, for a polygon too.
    _ = try h.eval(
        \\.c delete all; .c create polygon 20 30 60 30 60 70 20 70 -fill red -tags x; update
        \\ztk::animate {.c x} -fill blue -duration 400 -easing linear; update
    );
    try t.expectEqual(@as(usize, 1), h.app.render.last.?.anims.items.len);
}

test "canvas: a spring takes an item past its end and back" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -background white -highlightthickness 0 -bd 0; pack .c
        \\.c create rectangle 20 30 60 70 -fill red -outline {} -tags x
        \\update
        \\set t [ztk::clock get]
        \\ztk::clock set $t
        \\ztk::animate {.c x} -coords {120 30 160 70} -easing {spring 200 7 1}
        \\proc left ms {
        \\    ztk::clock set [expr {$::t + $ms}]; update
        \\    set p [image create photo -data [ztk::snapshot .c]]
        \\    for {set x 0} {$x < 199 && [$p get $x 50] ne {255 0 0}} {incr x} {}
        \\    image delete $p
        \\    return $x
        \\}
    );
    // Each picture has the item where its coordinates are.
    try t.expectEqualStrings("", try h.eval(
        \\set bad {}; set most 0
        \\for {set ms 20} {$ms <= 900} {incr ms 20} {
        \\    set x [left $ms]; set at [lindex [.c coords x] 0]
        \\    if {abs($x - $at) > 1.5} { lappend bad "$ms ms: $x and not $at" }
        \\    set most [expr {max($most, $x)}]
        \\}
        \\set bad
    ));
    try t.expectEqualStrings("1", try h.eval("expr {$most > 155 && $most < 170}"));
    // Between two paints the render thread goes on from there, near the end too.
    _ = try h.eval("ztk::clock set $t; .c coords x 20 30 60 70; ztk::animate {.c x} -coords {120 30 160 70} -easing {spring 200 7 1}; update");
    const timing: @import("../base/easing.zig").Timing = .{ .spring = .{ 200, 7, 1 } };
    const len = @import("../base/easing.zig").springDuration(.{ 200, 7, 1 });
    var ms: u32 = 20;
    while (ms < 900) : (ms += 20) {
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "ztk::clock set [expr {{$t + {d}}}]; update", .{ms}));
        const f = h.app.render.last.?;
        if (f.anims.items.len == 0) continue;
        const a = f.anims.items[0];
        _ = h.app.render.advance(f.time_us + 16_000);
        const at = timing.eval((@as(f32, @floatFromInt(ms)) + 16) / 1000 / len);
        try t.expectApproxEqAbs(20 + 100 * at, f.scene.quads.items[a.first].rect[0], 2.5);
    }
}

test "canvas: ztk::limit bounds a child interpreter of the console of the vector app" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("interp create con");
    try t.expectEqualStrings("compute limit reached", try h.eval("catch {ztk::limit -compute 1000 {interp eval con {while 1 {}}}} e; set e"));
    try t.expectEqualStrings("the script used too much memory", try h.eval("catch {ztk::limit -compute 100000 -memory 1000000 {interp eval con {set s x; while 1 {append s $s}}}} e; set e"));
    // One large request: the heap refuses it before the allocation.
    try t.expectEqualStrings("the script used too much memory", try h.eval("catch {ztk::limit -memory 1000000 {interp eval con {string repeat x 5000000}}} e; set e"));
    try t.expectEqualStrings("10", try h.eval("ztk::limit -compute 1000 {interp eval con {set a 0; for {set i 0} {$i < 10} {incr i} {incr a}; set a}}"));
    try t.expectEqualStrings("100", try h.eval("set n 0; for {set i 0} {$i < 100} {incr i} {incr n}; set n"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::limit ?-compute units? ?-memory bytes? script\"", try h.evalError("ztk::limit -compute 1"));
}

test "canvas: a bitmap item reads the XBM file of an @file name" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{ .sub_path = "dot.xbm", .data = "#define dot_width 10\n#define dot_height 3\nstatic char dot_bits[] = {\n 0xff, 0x03, 0x01, 0x02, 0xff, 0x03};\n" });
    try tmp.dir.writeFile(t.io, .{ .sub_path = "bad.xbm", .data = "no bitmap" });
    var buf: [512]u8 = undefined;
    const n = try tmp.dir.realPathFile(t.io, ".", &buf);
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 100 -height 100; pack .c");
    _ = try h.eval(try std.fmt.allocPrint(h.it.alloc(), "set dir {{{s}}}", .{buf[0..n]}));
    // With no file commands the read fails, and the item is not made.
    try t.expectEqualStrings("1", try h.eval("catch {.c create bitmap 20 20 -bitmap @$dir/dot.xbm}"));
    try t.expectEqualStrings("", try h.eval(".c find all"));
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setHost(&h.it);
    // The create that failed used id 1, as in Tk.
    try expectAll(&h, &.{
        .{ ".c create bitmap 20 20 -bitmap @$dir/dot.xbm -anchor nw -foreground #ff0000", "2" },
        .{ ".c bbox 2", "20 20 30 23" },
        .{ "string equal [.c itemcget 2 -bitmap] @$dir/dot.xbm", "1" },
        .{ ".c create bitmap 50 50 -bitmap error -activebitmap @$dir/dot.xbm", "3" },
    });
    try expectErrors(&h, &.{
        .{ ".c create bitmap 0 0 -bitmap @/nonexistent.xbm", "error reading bitmap file \"/nonexistent.xbm\"" },
        .{ ".c create bitmap 0 0 -bitmap nope", "bitmap \"nope\" not defined" },
    });
    try t.expectEqualStrings("1 1", try h.eval("list [catch {.c itemconfigure 2 -bitmap @$dir/bad.xbm} m] [string match {error reading bitmap file \"*bad.xbm\"} $m]"));
    // The bitmap is one image quad of 10 by 3 texels, with the nearest
    // texel; its set bits are red in the image page.
    _ = try h.eval(".c delete 3; update");
    var n_img: usize = 0;
    var red: usize = 0;
    const page = h.app.atlas.imagePage();
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(@import("../scene.zig").Kind.image)) continue;
        n_img += 1;
        try t.expectEqual(@as(f32, 1), q.params[0]);
        try t.expectEqual(@as(f32, 10), q.uv[2]);
        try t.expectEqual(@as(f32, 3), q.uv[3]);
        var y: usize = 0;
        while (y < 3) : (y += 1) {
            var x: usize = 0;
            while (x < 10) : (x += 1) {
                const px = page[((@as(usize, @intFromFloat(q.uv[1])) + y) * 1024 + @as(usize, @intFromFloat(q.uv[0])) + x) * 4 ..][0..4];
                if (px[0] == 255 and px[1] == 0 and px[3] == 255) red += 1;
            }
        }
    }
    try t.expectEqual(@as(usize, 1), n_img);
    try t.expectEqual(@as(usize, 22), red);
}

test "canvas: raise and lower give the order of wish for tags, ids, and a reference that moves" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\for {set i 1} {$i <= 12} {incr i} { .c create line 0 0 1 1 -tags [list t[expr {$i % 3}] u[expr {$i % 4}]] }
        \\proc step {args} { list [catch {.c {*}$args} m] $m [.c find all] }
    );
    // 120 calls from a random generator, with the output of wish 8.6.16.
    try expectAll(&h, &.{
        .{ "step lower t0 none", "1 {tagOrId \"none\" doesn't match any items} {1 2 3 4 5 6 7 8 9 10 11 12}" },
        .{ "step raise t2", "0 {} {1 3 4 6 7 9 10 12 2 5 8 11}" },
        .{ "step raise t0&&u1", "0 {} {1 3 4 6 7 10 12 2 5 8 11 9}" },
        .{ "step raise u2", "0 {} {1 3 4 7 12 5 8 11 9 6 10 2}" },
        .{ "step lower u2", "0 {} {6 10 2 1 3 4 7 12 5 8 11 9}" },
        .{ "step lower u2", "0 {} {6 10 2 1 3 4 7 12 5 8 11 9}" },
        .{ "step lower u1 u0", "0 {} {6 10 2 3 1 5 9 4 7 12 8 11}" },
        .{ "step lower none u0", "0 {} {6 10 2 3 1 5 9 4 7 12 8 11}" },
        .{ "step raise u0 5", "0 {} {6 10 2 3 1 5 4 12 8 9 7 11}" },
        .{ "step lower u0 t1||u2", "0 {} {4 12 8 6 10 2 3 1 5 9 7 11}" },
        .{ "step lower none 5", "0 {} {4 12 8 6 10 2 3 1 5 9 7 11}" },
        .{ "step raise 5 u3", "0 {} {4 12 8 6 10 2 3 1 9 7 11 5}" },
        .{ "step lower none", "0 {} {4 12 8 6 10 2 3 1 9 7 11 5}" },
        .{ "step raise 12", "0 {} {4 8 6 10 2 3 1 9 7 11 5 12}" },
        .{ "step raise none 12", "0 {} {4 8 6 10 2 3 1 9 7 11 5 12}" },
        .{ "step raise t0 u2", "0 {} {4 8 10 2 6 3 9 12 1 7 11 5}" },
        .{ "step raise 1 u2", "0 {} {4 8 10 2 6 1 3 9 12 7 11 5}" },
        .{ "step lower all 1", "0 {} {4 8 10 2 6 1 3 9 12 7 11 5}" },
        .{ "step lower all", "0 {} {4 8 10 2 6 1 3 9 12 7 11 5}" },
        .{ "step lower 12 u3", "0 {} {4 8 10 2 6 1 12 3 9 7 11 5}" },
        .{ "step lower u0 none", "1 {tagOrId \"none\" doesn't match any items} {4 8 10 2 6 1 12 3 9 7 11 5}" },
        .{ "step raise 1 u3", "0 {} {4 8 10 2 6 12 3 9 7 11 1 5}" },
        .{ "step raise 1 all", "0 {} {4 8 10 2 6 12 3 9 7 11 5 1}" },
        .{ "step raise all 12", "0 {} {4 8 10 2 6 12 3 9 7 11 5 1}" },
        .{ "step lower u0", "0 {} {4 8 12 10 2 6 3 9 7 11 5 1}" },
        .{ "step lower 99 t1", "0 {} {4 8 12 10 2 6 3 9 7 11 5 1}" },
        .{ "step lower u2", "0 {} {10 2 6 4 8 12 3 9 7 11 5 1}" },
        .{ "step raise u2 1", "0 {} {4 8 12 3 9 7 11 5 1 10 2 6}" },
        .{ "step raise 5", "0 {} {4 8 12 3 9 7 11 1 10 2 6 5}" },
        .{ "step lower t1||u2 12", "0 {} {8 4 7 1 10 2 6 12 3 9 11 5}" },
        .{ "step raise t0 none", "1 {tagOrId \"none\" doesn't match any items} {8 4 7 1 10 2 6 12 3 9 11 5}" },
        .{ "step raise u0 t0", "0 {} {7 1 10 2 6 3 9 8 4 12 11 5}" },
        .{ "step raise u3 t2", "0 {} {1 10 2 6 9 8 4 12 5 7 3 11}" },
        .{ "step raise u1 t0", "0 {} {10 2 6 8 4 12 7 3 1 9 5 11}" },
        .{ "step lower t1||u2 12", "0 {} {8 10 2 6 4 7 1 12 3 9 5 11}" },
        .{ "step raise none", "0 {} {8 10 2 6 4 7 1 12 3 9 5 11}" },
        .{ "step raise u2", "0 {} {8 4 7 1 12 3 9 5 11 10 2 6}" },
        .{ "step raise 12 t0&&u1", "0 {} {8 4 7 1 3 9 12 5 11 10 2 6}" },
        .{ "step lower u0 all", "0 {} {8 4 12 7 1 3 9 5 11 10 2 6}" },
        .{ "step raise t1||u2 t0&&u1", "0 {} {8 12 3 9 4 7 1 10 2 6 5 11}" },
        .{ "step lower u3 u2", "0 {} {8 12 9 4 1 3 7 11 10 2 6 5}" },
        .{ "step lower t0&&u1 u0", "0 {} {9 8 12 4 1 3 7 11 10 2 6 5}" },
        .{ "step lower all", "0 {} {9 8 12 4 1 3 7 11 10 2 6 5}" },
        .{ "step lower t0&&u1 none", "1 {tagOrId \"none\" doesn't match any items} {9 8 12 4 1 3 7 11 10 2 6 5}" },
        .{ "step lower u1", "0 {} {9 1 5 8 12 4 3 7 11 10 2 6}" },
        .{ "step raise t0&&u1", "0 {} {1 5 8 12 4 3 7 11 10 2 6 9}" },
        .{ "step raise u3 t0&&u1", "0 {} {1 5 8 12 4 10 2 6 9 3 7 11}" },
        .{ "step lower all 12", "0 {} {1 5 8 12 4 10 2 6 9 3 7 11}" },
        .{ "step lower 5 none", "1 {tagOrId \"none\" doesn't match any items} {1 5 8 12 4 10 2 6 9 3 7 11}" },
        .{ "step lower u0 t0", "0 {} {1 5 8 12 4 10 2 6 9 3 7 11}" },
        .{ "step raise u3 5", "0 {} {1 5 3 7 11 8 12 4 10 2 6 9}" },
        .{ "step raise u2", "0 {} {1 5 3 7 11 8 12 4 9 10 2 6}" },
        .{ "step lower t2 none", "1 {tagOrId \"none\" doesn't match any items} {1 5 3 7 11 8 12 4 9 10 2 6}" },
        .{ "step raise t2 99", "1 {tagOrId \"99\" doesn't match any items} {1 5 3 7 11 8 12 4 9 10 2 6}" },
        .{ "step raise t0 all", "0 {} {1 5 7 11 8 4 10 2 3 12 9 6}" },
        .{ "step lower u1", "0 {} {1 5 9 7 11 8 4 10 2 3 12 6}" },
        .{ "step lower none u2", "0 {} {1 5 9 7 11 8 4 10 2 3 12 6}" },
        .{ "step raise t1||u2 99", "1 {tagOrId \"99\" doesn't match any items} {1 5 9 7 11 8 4 10 2 3 12 6}" },
        .{ "step lower t2 none", "1 {tagOrId \"none\" doesn't match any items} {1 5 9 7 11 8 4 10 2 3 12 6}" },
        .{ "step raise 12 1", "0 {} {1 12 5 9 7 11 8 4 10 2 3 6}" },
        .{ "step lower t0", "0 {} {12 9 3 6 1 5 7 11 8 4 10 2}" },
        .{ "step lower t0", "0 {} {12 9 3 6 1 5 7 11 8 4 10 2}" },
        .{ "step lower u3 all", "0 {} {3 7 11 12 9 6 1 5 8 4 10 2}" },
        .{ "step lower all t0&&u1", "0 {} {3 7 11 12 9 6 1 5 8 4 10 2}" },
        .{ "step raise 5", "0 {} {3 7 11 12 9 6 1 8 4 10 2 5}" },
        .{ "step raise t0 t0&&u1", "0 {} {7 11 3 12 9 6 1 8 4 10 2 5}" },
        .{ "step raise t1||u2 u0", "0 {} {11 3 12 9 8 7 6 1 4 10 2 5}" },
        .{ "step lower all u0", "0 {} {11 3 12 9 8 7 6 1 4 10 2 5}" },
        .{ "step lower u3", "0 {} {11 3 7 12 9 8 6 1 4 10 2 5}" },
        .{ "step lower t0&&u1 u0", "0 {} {11 3 7 9 12 8 6 1 4 10 2 5}" },
        .{ "step lower t1 1", "0 {} {11 3 9 12 8 6 7 1 4 10 2 5}" },
        .{ "step lower t0&&u1", "0 {} {9 11 3 12 8 6 7 1 4 10 2 5}" },
        .{ "step raise t1 t0&&u1", "0 {} {9 7 1 4 10 11 3 12 8 6 2 5}" },
        .{ "step raise all t0&&u1", "0 {} {9 7 1 4 10 11 3 12 8 6 2 5}" },
        .{ "step raise t0&&u1 t0&&u1", "0 {} {9 7 1 4 10 11 3 12 8 6 2 5}" },
        .{ "step raise u3 12", "0 {} {9 1 4 10 12 7 11 3 8 6 2 5}" },
        .{ "step raise u0", "0 {} {9 1 10 7 11 3 6 2 5 4 12 8}" },
        .{ "step lower t0&&u1", "0 {} {9 1 10 7 11 3 6 2 5 4 12 8}" },
        .{ "step raise u0 t1", "0 {} {9 1 10 7 11 3 6 2 5 4 12 8}" },
        .{ "step raise u0 u0", "0 {} {9 1 10 7 11 3 6 2 5 4 12 8}" },
        .{ "step lower t0 1", "0 {} {9 3 6 12 1 10 7 11 2 5 4 8}" },
        .{ "step raise t2 5", "0 {} {9 3 6 12 1 10 7 11 2 5 8 4}" },
        .{ "step lower 99", "0 {} {9 3 6 12 1 10 7 11 2 5 8 4}" },
        .{ "step raise t1 t2", "0 {} {9 3 6 12 11 2 5 8 1 10 7 4}" },
        .{ "step lower t2 t2", "0 {} {9 3 6 12 11 2 5 8 1 10 7 4}" },
        .{ "step raise t0 12", "0 {} {9 3 6 12 11 2 5 8 1 10 7 4}" },
        .{ "step raise u0 99", "1 {tagOrId \"99\" doesn't match any items} {9 3 6 12 11 2 5 8 1 10 7 4}" },
        .{ "step raise u0 t0&&u1", "0 {} {9 12 8 4 3 6 11 2 5 1 10 7}" },
        .{ "step lower t2 u0", "0 {} {9 8 11 2 5 12 4 3 6 1 10 7}" },
        .{ "step lower t2 99", "1 {tagOrId \"99\" doesn't match any items} {9 8 11 2 5 12 4 3 6 1 10 7}" },
        .{ "step raise u3", "0 {} {9 8 2 5 12 4 6 1 10 11 3 7}" },
        .{ "step raise 5 t0&&u1", "0 {} {9 5 8 2 12 4 6 1 10 11 3 7}" },
        .{ "step raise u0", "0 {} {9 5 2 6 1 10 11 3 7 8 12 4}" },
        .{ "step raise t0", "0 {} {5 2 1 10 11 7 8 4 9 6 3 12}" },
        .{ "step raise u0 u1", "0 {} {5 2 1 10 11 7 9 8 4 12 6 3}" },
        .{ "step raise 1", "0 {} {5 2 10 11 7 9 8 4 12 6 3 1}" },
        .{ "step lower all 5", "0 {} {5 2 10 11 7 9 8 4 12 6 3 1}" },
        .{ "step lower 12 5", "0 {} {12 5 2 10 11 7 9 8 4 6 3 1}" },
        .{ "step lower 1", "0 {} {1 12 5 2 10 11 7 9 8 4 6 3}" },
        .{ "step lower 99", "0 {} {1 12 5 2 10 11 7 9 8 4 6 3}" },
        .{ "step lower t0&&u1 u3", "0 {} {1 12 5 2 10 9 11 7 8 4 6 3}" },
        .{ "step lower t0 1", "0 {} {12 9 6 3 1 5 2 10 11 7 8 4}" },
        .{ "step lower u0 u1", "0 {} {12 8 4 9 6 3 1 5 2 10 11 7}" },
        .{ "step lower 12 u0", "0 {} {12 8 4 9 6 3 1 5 2 10 11 7}" },
        .{ "step lower 99", "0 {} {12 8 4 9 6 3 1 5 2 10 11 7}" },
        .{ "step raise none t0&&u1", "0 {} {12 8 4 9 6 3 1 5 2 10 11 7}" },
        .{ "step lower t0", "0 {} {12 9 6 3 8 4 1 5 2 10 11 7}" },
        .{ "step raise 99 5", "0 {} {12 9 6 3 8 4 1 5 2 10 11 7}" },
        .{ "step lower 99", "0 {} {12 9 6 3 8 4 1 5 2 10 11 7}" },
        .{ "step raise u1 u2", "0 {} {12 6 3 8 4 2 10 9 1 5 11 7}" },
        .{ "step raise 1", "0 {} {12 6 3 8 4 2 10 9 5 11 7 1}" },
        .{ "step lower u1", "0 {} {9 5 1 12 6 3 8 4 2 10 11 7}" },
        .{ "step raise 1 t1||u2", "0 {} {9 5 12 6 3 8 4 2 10 11 7 1}" },
        .{ "step raise t1||u2 u0", "0 {} {9 5 12 3 8 6 4 2 10 7 1 11}" },
        .{ "step raise t0&&u1 t1||u2", "0 {} {5 12 3 8 6 4 2 10 7 1 9 11}" },
        .{ "step lower u0 12", "0 {} {5 12 8 4 3 6 2 10 7 1 9 11}" },
        .{ "step raise none", "0 {} {5 12 8 4 3 6 2 10 7 1 9 11}" },
        .{ "step raise u2 t1||u2", "0 {} {5 12 8 4 3 7 1 6 2 10 9 11}" },
        .{ "step raise 12", "0 {} {5 8 4 3 7 1 6 2 10 9 11 12}" },
        .{ "step lower t1||u2 t0", "0 {} {5 8 4 7 1 6 2 10 3 9 11 12}" },
    });
}

test "canvas: a tag expression with too many levels is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; .c create rectangle 0 0 10 10 -tags foo");
    try t.expectEqualStrings("too many nested levels in tag search expression", try h.evalError(".c find withtag [string repeat (! 100000]x"));
    try t.expectEqualStrings("too many nested levels in tag search expression", try h.evalError(".c itemconfigure [string repeat (! 100000]foo -fill red"));
    // Two `!` in a row are an error of Tk.
    try t.expectEqualStrings("too many '!' in tag search expression", try h.evalError(".c itemconfigure [string repeat ! 100000]foo -fill red"));
    try t.expectEqualStrings("1", try h.eval(".c find withtag [string repeat ( 200]foo&&foo[string repeat ) 200]"));
    // Parentheses with no operator are one tag, as in Tk.
    try t.expectEqualStrings("", try h.eval(".c find withtag [string repeat ( 200]foo[string repeat ) 200]"));
}

test "canvas: an arc after a huge scale draws with a limited count of points" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 100 -height 100; pack .c; .c create arc 10 10 60 60 -start 0 -extent 270 -fill red -tags a; update");
    _ = try h.eval(".c scale a 0 0 1e300 1e300; update");
    _ = try h.eval(".c scale a 0 0 1e300 1e300; update");
    _ = try h.eval(".c itemconfigure a -extent 1e308; update");
    try t.expectEqualStrings("arc", try h.eval(".c type a"));
    try t.expectEqualStrings("", h.err.items);
}

test "canvas: raise and lower of one item by its ID give the order of the tag form" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Two canvases with 7 items each. One gets each move by the ID of
    // the item, the other by a tag of the item, which is the general
    // path. Each pair of item and reference item, above and below, and
    // the moves with no reference item.
    const script =
        \\canvas .a; canvas .b
        \\for {set i 1} {$i <= 7} {incr i} {
        \\    .a create rectangle 0 0 $i $i
        \\    .b create rectangle 0 0 $i $i -tags t$i
        \\}
        \\set bad {}
        \\set n 0
        \\foreach cmd {raise lower} {
        \\    for {set i 1} {$i <= 7} {incr i} {
        \\        .a $cmd $i; .b $cmd t$i; incr n
        \\        if {[.a find all] ne [.b find all]} {lappend bad "$cmd $i: [.a find all] / [.b find all]"}
        \\        for {set r 1} {$r <= 7} {incr r} {
        \\            .a $cmd $i $r; .b $cmd t$i t$r; incr n
        \\            if {[.a find all] ne [.b find all]} {lappend bad "$cmd $i $r: [.a find all] / [.b find all]"}
        \\        }
        \\    }
        \\}
        \\list $n $bad [.a find all]
    ;
    try t.expectEqualStrings("112 {} {1 2 3 4 5 7 6}", try h.eval(script));
    // Four moves with the order after each one, and an ID of no item.
    try t.expectEqualStrings("{2 3 4 5 6 7 1} {7 2 3 4 5 6 1} {7 2 4 3 5 6 1} {7 4 2 3 5 6 1}", try h.eval(
        \\canvas .c
        \\for {set i 1} {$i <= 7} {incr i} {.c create rectangle 0 0 $i $i}
        \\set r {}
        \\.c raise 1; lappend r [.c find all]
        \\.c lower 7; lappend r [.c find all]
        \\.c raise 3 4; lappend r [.c find all]
        \\.c lower 4 2; lappend r [.c find all]
        \\.c raise 99; .c lower 99
        \\set r
    ));
}

/// The bytes of the quads of the last scene, owned by the caller.
/// The quads of the last scene with the nodes applied: a canvas that
/// scrolls paints a margin that the clip of its node hides.
fn sceneBytes(h: *Harness) ![]u8 {
    var scratch: @import("../scene.zig").Scene.Flat = .{};
    defer scratch.deinit(t.allocator);
    const flat = try h.app.lastScene().flattened(t.allocator, &scratch);
    return t.allocator.dupe(u8, std.mem.sliceAsBytes(flat.quads.items));
}

fn hasFill(h: *Harness, rgb: [3]f32) bool {
    for (h.app.lastScene().quads.items) |q| {
        if (@abs(q.fill[0] - rgb[0]) < 0.01 and @abs(q.fill[1] - rgb[1]) < 0.01 and @abs(q.fill[2] - rgb[2]) < 0.01 and q.fill[3] > 0) return true;
    }
    return false;
}

/// The red quads of the last scene, and the sum of their areas.
/// The red pixels of the window over a white background, as an area: the
/// sum of the coverage of red, (255 - green) / 255, over the pixels.
fn redArea(h: *Harness) f32 {
    const img = h.head.image(h.win).?;
    var area: f32 = 0;
    var i: usize = 0;
    while (i + 3 < img.pixels.len) : (i += 4) {
        if (img.pixels[i] < 250) continue;
        area += @as(f32, @floatFromInt(255 - img.pixels[i + 1])) / 255;
    }
    return area;
}

/// The glyph quads of the last scene, and the sum of their areas.
fn glyphQuads(h: *Harness) struct { n: usize, area: f32 } {
    var n: usize = 0;
    var area: f32 = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.glyph)) {
            n += 1;
            area += q.rect[2] * q.rect[3];
        }
    }
    return .{ .n = n, .area = area };
}

test "canvas: a stipple keeps the pixels of a text item where its bits are set" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 60 -highlightthickness 0 -background #ffffff
        \\pack .c
        \\.c create text 10 10 -anchor nw -text "Hello, world" -fill #ff0000 -tags t
        \\update
    );
    const plain = glyphQuads(&h);
    try t.expect(plain.n > 0);
    _ = try h.eval(".c itemconfigure t -stipple gray50; update");
    const half = glyphQuads(&h);
    try t.expect(half.n > plain.n);
    try t.expectApproxEqAbs(plain.area / 2, half.area, plain.area * 0.1);
    // The atlas part of each piece stays inside its glyph.
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(@import("../scene.zig").Kind.glyph)) continue;
        try t.expect(q.uv[2] > 0 and q.uv[3] > 0);
    }
    _ = try h.eval(".c itemconfigure t -stipple {}; update");
    try t.expectEqual(plain.n, glyphQuads(&h).n);
}

test "canvas: -offset #x,y puts the origin of a stipple at a point of the toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -width 120 -height 60
        \\canvas .c -width 100 -height 50 -highlightthickness 0 -borderwidth 0 -background #ffffff
        \\place .c -x 7 -y 0
        \\.c create rectangle 10 10 30 30 -fill #ff0000 -outline {} -stipple gray50 -offset 0,0 -tags r
        \\update
    );
    const a = try canvasCopy(&h, t.allocator);
    defer t.allocator.free(a);
    // The canvas is at 7,0 of the toplevel: #7,0 is its origin.
    _ = try h.eval(".c itemconfigure r -offset #7,0; update");
    const b = try canvasCopy(&h, t.allocator);
    defer t.allocator.free(b);
    try t.expectEqualSlices(u8, a, b);
    _ = try h.eval(".c itemconfigure r -offset #8,0; update");
    const c = try canvasCopy(&h, t.allocator);
    defer t.allocator.free(c);
    try t.expect(!std.mem.eql(u8, a, c));
}

test "canvas: a stipple paints the set bits of its bitmap, and the state picks it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 100 -height 100 -highlightthickness 0 -background #ffffff
        \\pack .c
        \\.c create rectangle 10 10 26 26 -fill #ff0000 -outline {} -tags r
        \\update
    );
    const plain = redArea(&h);
    try t.expect(plain > 0);
    // gray50 keeps half of the pixels, in a checker.
    _ = try h.eval(".c itemconfigure r -stipple gray50; update");
    try t.expectApproxEqAbs(plain / 2, redArea(&h), plain * 0.03);
    // gray25 keeps a quarter: a disabled item uses -disabledstipple.
    _ = try h.eval(".c itemconfigure r -disabledstipple gray25 -state disabled; update");
    try t.expectApproxEqAbs(plain / 4, redArea(&h), plain * 0.03);
    // An ellipse (a path, as a circle is a box) keeps half too, and an
    // empty stipple keeps all.
    _ = try h.eval(
        \\.c delete r
        \\.c create oval 10 10 70 40 -fill #ff0000 -outline {} -tags o
        \\update
    );
    const oval = redArea(&h);
    _ = try h.eval(".c itemconfigure o -stipple gray50; update");
    try t.expectApproxEqAbs(oval / 2, redArea(&h), oval * 0.05);
    _ = try h.eval(".c itemconfigure o -stipple {}; update");
    try t.expectApproxEqAbs(oval, redArea(&h), oval * 0.01);
}

test "canvas: the cache of a shape gives the same quads, and a change paints it again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -highlightthickness 0 -background #ffffff
        \\pack .c
        \\.c create polygon 20 10 120 20 60 100 -fill #ff0000 -outline {} -activefill #00ff00 -tags poly
        \\.c create oval 130 20 190 60 -fill #0000ff -tags ov
        \\.c create rectangle 2 2 6 6 -fill #000000 -tags m
        \\update
    );
    const first = try sceneBytes(&h);
    defer t.allocator.free(first);
    try t.expect(hasFill(&h, .{ 1, 0, 0 }));

    // Another item moves and comes back: the shapes come from the cache,
    // and the scene is the same as the first paint.
    _ = try h.eval(".c move m 50 0; update; .c move m -50 0; update");
    const back = try sceneBytes(&h);
    defer t.allocator.free(back);
    try t.expectEqualSlices(u8, first, back);

    // A new fill paints the polygon again, and the old fill comes back.
    _ = try h.eval(".c itemconfigure poly -fill #ffff00; update");
    try t.expect(hasFill(&h, .{ 1, 1, 0 }) and !hasFill(&h, .{ 1, 0, 0 }));
    _ = try h.eval(".c itemconfigure poly -fill #ff0000; update");
    const refill = try sceneBytes(&h);
    defer t.allocator.free(refill);
    try t.expectEqualSlices(u8, first, refill);

    // New coordinates paint it again.
    _ = try h.eval(".c move poly 7 0; update");
    const moved = try sceneBytes(&h);
    defer t.allocator.free(moved);
    try t.expect(!std.mem.eql(u8, first, moved));
    _ = try h.eval(".c move poly -7 0; update");
    const unmoved = try sceneBytes(&h);
    defer t.allocator.free(unmoved);
    try t.expectEqualSlices(u8, first, unmoved);

    // The pointer over the polygon: the active fill.
    _ = try h.eval("ztk::inject . motion 60 40; update");
    try t.expect(hasFill(&h, .{ 0, 1, 0 }));
    _ = try h.eval("ztk::inject . motion 195 115; update");
    try t.expect(!hasFill(&h, .{ 0, 1, 0 }) and hasFill(&h, .{ 1, 0, 0 }));

    // A scroll moves each item: the shapes are painted again.
    _ = try h.eval(".c configure -scrollregion {0 0 400 400}; .c xview moveto 0.1; update");
    const scrolled = try sceneBytes(&h);
    defer t.allocator.free(scrolled);
    try t.expect(!std.mem.eql(u8, first, scrolled));
}

fn canvasPixel(h: *Harness, x: usize, y: usize) [3]u8 {
    const img = h.head.image(h.win).?;
    const c = h.app.find(".c").?;
    const px = img.pixels[((@as(usize, @intCast(c.geom.y)) + y) * img.width + @as(usize, @intCast(c.geom.x)) + x) * 4 ..][0..3];
    return px.*;
}

test "canvas: a fill and an outline of #rrggbbaa blend with their alpha" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 100 -height 60 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create rectangle 0 0 50 30 -fill #ff0000 -outline {}
        \\.c create rectangle 25 0 100 30 -fill #0000ff80 -outline {}
        \\.c create line 0 45 100 45 -width 10 -fill #00000040
        \\update
    );
    try t.expectEqualStrings("#0000ff80", try h.eval(".c itemcget 2 -fill"));
    try t.expectEqual([3]u8{ 255, 0, 0 }, canvasPixel(&h, 10, 15));
    // 0x80 of blue over red and over white.
    const over_red = canvasPixel(&h, 40, 15);
    try t.expect(@abs(@as(i16, over_red[0]) - 127) <= 1 and over_red[1] == 0 and @abs(@as(i16, over_red[2]) - 128) <= 1);
    const over_white = canvasPixel(&h, 80, 15);
    try t.expect(@abs(@as(i16, over_white[0]) - 127) <= 1 and over_white[2] == 255);
    // 0x40 of black over white.
    const line = canvasPixel(&h, 50, 45);
    try t.expect(@abs(@as(i16, line[0]) - 191) <= 1 and line[0] == line[1] and line[1] == line[2]);
    // The other widgets keep the color forms of Tk.
    try t.expectEqualStrings("invalid color name \"#0000ff80\"", try h.evalError(".c configure -bg #0000ff80"));
    try t.expectEqualStrings("invalid color name \"#0000ff8\"", try h.evalError(".c itemconfigure 2 -fill #0000ff8"));
}

test "canvas: ztk::animate fades a fill to #rrggbbaa" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 100 -height 100 -highlightthickness 0 -bd 0; pack .c
        \\.c create rectangle 0 0 10 10 -fill #ff0000 -outline {} -tags r
        \\update
        \\set t0 [ztk::clock get]
        \\ztk::animate {.c r} -fill #ff000000 -duration 100 -easing linear
        \\update
        \\ztk::clock set [expr {$t0 + 50}]; update
    );
    try t.expectEqualStrings("#ff000080", try h.eval(".c itemcget 1 -fill"));
    _ = try h.eval("ztk::clock set [expr {$t0 + 300}]; update; update");
    try t.expectEqualStrings("#ff000000", try h.eval(".c itemcget 1 -fill"));
}

test "canvas: -angle turns a text item around its anchor, for its box, its hit test, its index, and its pixels (#853)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 300 -highlightthickness 0 -borderwidth 0
        \\pack .c
        \\set id [.c create text 150 150 -text Hello -anchor w -fill red]
        \\update
        \\lassign [.c bbox $id] x1 y1 x2 y2
        \\set w0 [expr {$x2 - $x1}]
        \\set h0 [expr {$y2 - $y1}]
        \\.c itemconfigure $id -angle 90
        \\update
        \\lassign [.c bbox $id] a1 b1 a2 b2
    );
    // At 90 degrees anticlockwise the text goes up from the anchor: the
    // box has the height of the level width, and ends at the anchor.
    try t.expectEqualStrings("1 1 1 1", try h.eval(
        \\list [expr {abs(($a2 - $a1) - $h0) <= 2}] [expr {abs(($b2 - $b1) - $w0) <= 2}] [expr {abs($b2 - 150) <= 2}] [expr {$a1 < 150 && $a2 > 150}]
    ));
    // The hit test follows the turn: the place of the level text is empty.
    try t.expectEqualStrings("1 1", try h.eval(
        \\list [expr {$id in [.c find overlapping 150 [expr {150 - $w0 / 2}] 151 [expr {151 - $w0 / 2}]]}] [expr {$id ni [.c find overlapping [expr {150 + $w0 / 2}] 150 [expr {151 + $w0 / 2}] 151]}]
    ));
    // `@x,y` reads the point in the frame of the text.
    try t.expectEqualStrings("0 5", try h.eval(
        \\list [.c index $id @150,151] [.c index $id @150,[expr {int(150 - $w0 - 2)}]]
    ));
    // The red glyphs are in the box, and the text is taller than wide.
    // Each glyph of "Hello" is one glyph quad of its image turned in the
    // atlas.
    var x0: f32 = 1e9;
    var x1: f32 = -1e9;
    var y0: f32 = 1e9;
    var y1: f32 = -1e9;
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (!(q.fill[0] == 1 and q.fill[1] == 0 and q.fill[2] == 0 and q.fill[3] > 0)) continue;
        n += 1;
        x0 = @min(x0, q.rect[0]);
        y0 = @min(y0, q.rect[1]);
        x1 = @max(x1, q.rect[0] + q.rect[2]);
        y1 = @max(y1, q.rect[1] + q.rect[3]);
    }
    try t.expectEqual(@as(usize, 5), n);
    for (h.app.lastScene().quads.items) |q| if (q.fill[0] == 1 and q.fill[1] == 0 and q.fill[2] == 0 and q.fill[3] > 0) try t.expectEqual(@backingInt(scene.Kind.glyph), q.kind);
    try t.expect(y1 - y0 > 2 * (x1 - x0));
    try t.expect(y1 <= 151 and y0 >= 150 - try std.fmt.parseFloat(f32, try h.eval("set w0")) - 2);
    try t.expect(x0 >= try std.fmt.parseFloat(f32, try h.eval("set a1")) - 1 and x1 <= try std.fmt.parseFloat(f32, try h.eval("set a2")) + 1);
    // Back to 0, the glyph quads of the atlas draw it again.
    _ = try h.eval(".c itemconfigure $id -angle 0; update");
    var glyphs: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.glyph) and q.fill[0] == 1 and q.fill[1] == 0) glyphs += 1;
    }
    try t.expectEqual(@as(usize, 5), glyphs);
}

test "canvas: rotate gives the coordinates of the canvas-21 and canvas-22 tests of Tk 9.1 (#853)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc f {id} { lmap c [.c coords $id] {format %.2f $c} }");
    // Each case: the setup, the rotate, and the result that the test of
    // Tk 9.1 records for wish.
    const cases = [_][3][]const u8{
        .{ "canvas .c; .c create line 50 50 50 100 100 100", ".c rotate all 75 75 90", "50.00 100.00 100.00 100.00 100.00 50.00" },
        .{ "canvas .c; .c create line 50 50 50 100 100 100", ".c rotate all 75 75 -10", "54.72 46.04 46.04 95.28 95.28 103.96" },
        .{ "canvas .c; .c create arc 50 50 75 75 -start 45 -extent 90", ".c rotate all 100 100 90", "50.00 125.00 75.00 150.00" },
        .{ "canvas .c; .c create bitmap 50 50 -bitmap info -anchor se", ".c rotate all 100 100 90", "50.00 150.00" },
        .{ "canvas .c; .c create line 50 50 75 50 50 75 75 75", ".c rotate all 100 100 90", "50.00 150.00 50.00 125.00 75.00 150.00 75.00 125.00" },
        .{ "canvas .c; .c create oval 50 50 65 85", ".c rotate all 100 100 90", "60.00 125.00 75.00 160.00" },
        .{ "canvas .c; .c create polygon 50 50 75 50 50 75 75 75", ".c rotate all 100 100 90", "50.00 150.00 50.00 125.00 75.00 150.00 75.00 125.00" },
        .{ "canvas .c; .c create rectangle 50 50 75 75", ".c rotate all 100 100 90", "50.00 125.00 75.00 150.00" },
        .{ "canvas .c; .c create text 50 50 -text foo -angle 45", ".c rotate all 100 100 90", "50.00 150.00" },
        .{ "canvas .c; .c create window 50 50 -window [frame .c.f -width 25 -height 25] -anchor se", ".c rotate all 100 100 90", "50.00 150.00" },
    };
    for (cases) |cs| {
        _ = try h.eval(cs[0]);
        _ = try h.eval(cs[1]);
        try t.expectEqualStrings(cs[2], try h.eval("f all"));
        _ = try h.eval("destroy .c");
    }
    _ = try h.eval("canvas .c; .c create line 50 50 50 100 -tag a; .c create line 50 50 100 50 -tag b; .c rotate all 75 75 45");
    try t.expectEqualStrings("{39.64 75.00 75.00 110.36} {39.64 75.00 75.00 39.64}", try h.eval("list [f a] [f b]"));
    // The text keeps its -angle; the arc keeps -start and -extent.
    _ = try h.eval(".c create text 50 50 -text foo -angle 45 -tags tx; .c create arc 50 50 75 75 -start 45 -extent 90 -tags ar; .c rotate tx||ar 100 100 90");
    try t.expectEqualStrings("45.0 45.0 90.0", try h.eval("list [.c itemcget tx -angle] [.c itemcget ar -start] [.c itemcget ar -extent]"));
    try t.expectEqualStrings("", try h.eval("destroy .c; canvas .c; .c rotate all 75 75 10"));
    try t.expectEqualStrings("wrong # args: should be \".c rotate tagOrId x y angle\"", try h.evalError(".c rotate all 75 75"));
    try t.expectEqualStrings("wrong # args: should be \".c rotate tagOrId x y angle\"", try h.evalError(".c rotate all 75 75 123 123"));
    try t.expectEqualStrings("expected floating-point number but got \"x\"", try h.evalError(".c rotate all 1 1 x"));
}

test "canvas: image draws the scroll region into a photo, as the canvas-23 tests of Tk 9.1 record (#853)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The pixels of the photo, each as #rrggbb, row by row.
    _ = try h.eval(
        \\proc px {p} {
        \\    set rows {}
        \\    for {set y 0} {$y < [image height $p]} {incr y} {
        \\        set r {}
        \\        for {set x 0} {$x < [image width $p]} {incr x} { lappend r [format #%02x%02x%02x {*}[$p get $x $y]] }
        \\        lappend rows $r
        \\    }
        \\    return $rows
        \\}
        \\proc want {w h fn} {
        \\    set rows {}
        \\    for {set y 0} {$y < $h} {incr y} { set r {}; for {set x 0} {$x < $w} {incr x} { lappend r [apply $fn $x $y] }; lappend rows $r }
        \\    return $rows
        \\}
    );
    // Each case: the rectangle, the arguments of image, and the photo that
    // the test of Tk 9.1 records, as a size and a rule for each pixel.
    const cases = [_][3][]const u8{
        .{ ".c create rectangle 0 0 0 9 -fill #000080 -outline #000080", "", "want 10 10 {{x y} {expr {$x == 0 ? \"#000080\" : \"#c0c0c0\"}}}" },
        .{ ".c create rectangle 0 0 1 9 -fill #008000 -outline #008000", "2", "want 5 5 {{x y} {expr {$x == 0 ? \"#008000\" : \"#c0c0c0\"}}}" },
        .{ ".c create rectangle 0 0 9 0 -fill #800000 -outline #800000", "1 2", "want 20 20 {{x y} {expr {$y < 2 ? \"#800000\" : \"#c0c0c0\"}}}" },
    };
    for (cases) |cs| {
        _ = try h.eval("canvas .c; image create photo testimage; .c configure -background #c0c0c0 -scrollregion {0 0 9 9}");
        _ = try h.eval(cs[0]);
        const cmd = try std.fmt.allocPrint(t.allocator, ".c image testimage {s}", .{cs[1]});
        defer t.allocator.free(cmd);
        try t.expectEqualStrings("", try h.eval(cmd));
        const check = try std.fmt.allocPrint(t.allocator, "expr {{[px testimage] eq [{s}]}}", .{cs[2]});
        defer t.allocator.free(check);
        try t.expectEqualStrings("1", try h.eval(check));
        _ = try h.eval("destroy .c; image delete testimage");
    }
    // With no scroll region, the photo has the size of the widget.
    _ = try h.eval("canvas .c -width 40 -height 20 -highlightthickness 0 -borderwidth 0; image create photo p; .c image p");
    try t.expectEqualStrings("40 20", try h.eval("list [image width p] [image height p]"));
    try t.expectEqualStrings("wrong # args: should be \".c image imagename ?subsample? ?zoom?\"", try h.evalError(".c image"));
    // -box and -zoom of ztk: the area, and a sharp scale.
    _ = try h.eval(".c create rectangle 10 10 20 20 -fill red -outline {}; image create photo bz");
    try t.expectEqualStrings("40 20 {255 0 0} {255 0 0}", try h.eval(".c image bz -box {10 10 30 20} -zoom 2; list [image width bz] [image height bz] [bz get 0 0] [bz get 19 19]"));
    try t.expectEqualStrings("bad option \"-size\": must be -box or -zoom", try h.evalError(".c image bz -size 2"));
    try t.expectEqualStrings("bad box \"1 2 3\": must be x0 y0 x1 y1", try h.evalError(".c image bz -box {1 2 3}"));
    try t.expectEqualStrings("image \"absent\" doesn't exist", try h.evalError(".c image absent"));
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError(".c image p x"));
    // The factors of wish 9.1: the size is the whole part of the size
    // times the zoom over the subsample; an empty size leaves the photo.
    try t.expectEqualStrings("subsample cannot be zero", try h.evalError(".c image p 0"));
    try t.expectEqualStrings("26 13", try h.eval(".c image p 3 2; list [image width p] [image height p]"));
    try t.expectEqualStrings("26 13 26 13 26 13", try h.eval("set l {}; foreach f {{-2 1} {1 0} {80 1}} {.c image p {*}$f; lappend l [image width p] [image height p]}; set l"));
    try t.expectEqualStrings("2600 1300", try h.eval(".c image p 1 65; list [image width p] [image height p]"));
}

test "canvas: postscript puts the area on the page as wish 8.6 does (#181)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\tk scaling 2.0
        \\canvas .c -width 200 -height 100
        \\proc box {args} { regexp {%%BoundingBox: ([^\n]*)} [.c postscript {*}$args] -> b; return $b }
        \\proc orient {args} { regexp {%%Orientation: (\S+)} [.c postscript {*}$args] -> o; return $o }
    );
    // Each case: the options, and the box that wish 8.6.16 gives with the
    // same `tk scaling`. A page size fixes the scale, so the screen of
    // wish has no part in it.
    const cases = [_][2][]const u8{
        .{ "-x 10 -y 10 -width 50 -height 30 -pagewidth 25", "293 388 319 404" },
        .{ "-width 11 -height 7 -pagewidth 22", "296 390 319 405" },
        .{ "-height 11 -pageheight 11 -width 9", "302 391 312 403" },
        .{ "-width 11 -height 7 -pagewidth 11 -rotate 1", "302 391 310 403" },
        .{ "-width 11 -height 7 -pagewidth 11 -rotate 1 -pageanchor w -pagex 50 -pagey 50", "46 50 54 62" },
        .{ "-width 11 -height 7 -pagewidth 11 -rotate 1 -pageanchor se -pagex 50 -pagey 50", "43 39 51 51" },
        .{ "-width 11 -height 7 -pagewidth 11 -pageanchor ne -pagex 50 -pagey 50", "39 43 51 51" },
        .{ "-width 11 -height 7 -pagewidth 11 -pageanchor s -pagex 50 -pagey 50", "45 50 57 58" },
        .{ "-width 11 -height 7 -pagewidth 11 -pageanchor e -pagex 50.5 -pagey 50.5", "39 47 51 55" },
        .{ "-width 13 -height 9 -pagewidth 26 -rotate 1 -pageanchor sw -pagex 1i -pagey 1i", "54 72 73 99" },
        .{ "-width 204 -height 104 -pagewidth 3i -pageheight 1i", "198 340 415 452" },
        .{ "-width 204 -height 104 -pageheight 2i", "164 324 448 469" },
        .{ "-width 204 -height 104 -pagewidth 300", "156 319 457 473" },
        .{ "-width 204 -height 104 -pagex 2c -pagey 10m", "5 2 108 55" },
        .{ "-width 204 -height 104 -pagex 0 -pagey 0 -pageanchor nw", "0 -52 103 1" },
        .{ "-width 204 -height 104 -pagewidth 0", "306 396 307 397" },
    };
    for (cases) |cs| {
        const cmd = try std.fmt.allocPrint(t.allocator, "box {s}", .{cs[0]});
        defer t.allocator.free(cmd);
        try t.expectEqualStrings(cs[1], try h.eval(cmd));
    }
    try t.expectEqualStrings("Portrait Landscape Landscape", try h.eval("list [orient] [orient -rotate 1] [orient -rot yes]"));
    // The messages of wish 8.6.16, and its result for a bad distance on
    // the page: the message, with no error.
    try t.expectEqualStrings("unknown option \"-bogus\"", try h.evalError(".c postscript -bogus 1"));
    try t.expectEqualStrings("ambiguous option \"-page\"", try h.evalError(".c postscript -page 1"));
    try t.expectEqualStrings("value for \"-width\" missing", try h.evalError(".c postscript -width"));
    try t.expectEqualStrings("bad screen distance \"bad\"", try h.evalError(".c postscript -x bad"));
    try t.expectEqualStrings("expected boolean value but got \"bad\"", try h.evalError(".c postscript -rotate bad"));
    try t.expectEqualStrings("bad color mode \"bad\": must be monochrome, gray, or color", try h.evalError(".c postscript -colormode bad"));
    try t.expectEqualStrings("bad anchor position \"q\": must be n, ne, e, se, s, sw, w, nw, or center", try h.evalError(".c postscript -pageanchor q"));
    try t.expectEqualStrings("bad distance \"bad\"", try h.eval(".c postscript -pagex bad"));
    try t.expectEqualStrings("bad distance \"bad\"", try h.eval(".c postscript -pagewidth bad"));
}

test "canvas: postscript draws the items, with the color modes, the maps, a file, and a channel (#181)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\tk scaling 2.0
        \\canvas .c -width 200 -height 100
        \\.c create rectangle 10 10 50 40 -fill red -outline blue -width 2
        \\.c create oval 60 10 90 40 -fill #00ff00
        \\.c create arc 100 10 140 50 -start 30 -extent 120 -fill yellow
        \\.c create line 10 60 60 90 110 60 -arrow last -width 3 -dash {6 2}
        \\.c create polygon 120 60 150 90 180 60 -fill gray50
        \\.c create text 150 20 -text "Gr\u00f6\u00dfe (x)\nline 2" -font myfont -fill black
        \\.c create rectangle 0 0 5 5 -state hidden
        \\.c create rectangle 500 500 510 510
        \\proc ps {args} { .c postscript -width 200 -height 100 {*}$args }
        \\set ps [ps -pagewidth 200]
    );
    try t.expectEqualStrings("1 1 1", try h.eval("list [string match {%!PS-Adobe-3.0 EPSF-3.0\n*} $ps] [string match {*\n%%EOF\n} $ps] [string match {*%%DocumentData: Clean7Bit*} $ps]"));
    // Items 1 to 6; the hidden item and the item out of the area are absent.
    try t.expectEqualStrings("1 2 3 4 5 6", try h.eval("lmap {- n} [regexp -all -inline {% item (\\d+)} $ps] {set n}"));
    try t.expectEqualStrings("1 1 1 1 1 1", try h.eval(
        \\list [string match {*1 0 0 setrgbcolor*} $ps] [string match {*\[6 2\] 0 setdash stroke*} $ps] \
        \\    [string match {*ztkEllipse*} $ps] [string match {*120 30 20 20 30 150 ztkArc*} $ps] \
        \\    [string match {*gsave eofill grestore*} $ps] [string match "*(Gr\\\\366\\\\337e \\\\(x\\\\)) * ztkShow*" $ps]
    ));
    try t.expectEqualStrings("1", try h.eval("expr {[regexp -all {gsave} $ps] == [regexp -all {grestore} $ps]}"));
    // Each byte of the text is 7-bit.
    try t.expectEqualStrings("0", try h.eval("regexp {[^\\x09\\x0a\\x20-\\x7e]} $ps"));
    // The modes of color.
    try t.expectEqualStrings("0 1", try h.eval("set g [ps -colormode gray]; list [string match *setrgbcolor* $g] [string match {*0.3 setgray*} $g]"));
    try t.expectEqualStrings("0 1", try h.eval("set m [ps -colormode mono]; list [string match *setrgbcolor* $m] [string match {*\n0 setgray*} $m]"));
    // -colormap gives the PostScript of a color name; -fontmap the font
    // and its size in points.
    try t.expectEqualStrings("1", try h.eval("set cm(red) {0.25 setgray}; string match {*\n0.25 setgray\ngsave fill*} [ps -colormap ::cm]"));
    try t.expectEqualStrings("1 1", try h.eval("set fm(myfont) {Courier 10}; set f [ps -fontmap ::fm]; list [string match {*20 /Courier ztkFont*} $f] [string match {*%%DocumentNeededResources: font Courier\n*} $f]"));
    // -file and -channel write the text and give an empty result.
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dn = try tmp.dir.realPathFile(t.io, ".", &buf);
    try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
    try ztcl.fsroot.setHost(&h.it);
    _ = try h.eval(try std.fmt.allocPrint(h.it.alloc(), "set p {{{s}/page.eps}}", .{buf[0..dn]}));
    _ = try h.eval(
        \\proc body {text} { regsub {%%CreationDate: [^\n]*\n} $text {} }
        \\set r1 [ps -file $p]
        \\set f [open $p r]; set got1 [read $f]; close $f
        \\set f [open $p w]; set r2 [ps -channel $f]; puts -nonewline $f +; close $f
        \\set f [open $p r]; set got2 [read $f]; close $f
    );
    try t.expectEqualStrings("{} {} 1 1", try h.eval("list $r1 $r2 [expr {[body $got1] eq [body [ps]]}] [expr {[body $got2] eq \"[body [ps]]+\"}]"));
    try t.expectEqualStrings("can not find channel named \"absent\"", try h.evalError(".c postscript -channel absent"));
}

test "canvas: the arrowheads and the @x,y index give the points, boxes, and indices of wish 8.6 (#983)" {
    const items = @import("../canvas/items.zig");
    // Each case: the end, the point before it, -arrowshape, -width, the
    // points that `.c postscript` of wish gives for the head, and the new
    // end of the line.
    const Case = struct { p: [2]f64, q: [2]f64, shape: [3]f64, width: f64, poly: [5][2]f64, neck: [2]f64 };
    const cases = [_]Case{
        .{ .p = .{ 110, 80 }, .q = .{ 10, 50 }, .shape = .{ 8, 10, 3 }, .width = 1, .poly = .{ .{ 110, 80 }, .{ 101.426784268871, 73.772883971892 }, .{ 102.206519349376, 77.139940479367 }, .{ 101.919171463809, 78.097766764588 }, .{ 99.4147743741355, 80.47958362101 } }, .neck = .{ 105.347388093292, 78.604216427988 } },
        .{ .p = .{ 30, 150 }, .q = .{ 60, 20 }, .shape = .{ 12, 15, 5 }, .width = 3, .poly = .{ .{ 30, 150 }, .{ 39.7076346231988, 136.8449693264336 }, .{ 34.3157737537605, 137.9691457657676 }, .{ 31.3926001666767, 137.29456724567132 }, .{ 27.0386002967774, 133.9213460203364 } }, .neck = .{ 31.816239472263, 142.12962895352712 } },
        .{ .p = .{ 110, 50 }, .q = .{ 10, 50 }, .shape = .{ 8, 10, 3 }, .width = 1, .poly = .{ .{ 110, 50 }, .{ 99.999, 46.499 }, .{ 101.713367323622, 49.5 }, .{ 101.713367323622, 50.5 }, .{ 99.999, 53.501 } }, .neck = .{ 105.142530562696, 50 } },
    };
    for (cases) |c| {
        const r = items.arrowPoly(c.p[0], c.p[1], c.q[0], c.q[1], c.shape, c.width);
        // The polygon closes on its first point; each point of wish is in it.
        try t.expectApproxEqAbs(r.poly[0].x, r.poly[5].x, 1e-9);
        for (c.poly) |want| {
            var near: f64 = 1e9;
            for (r.poly[0..5]) |got| near = @min(near, std.math.hypot(@as(f64, got.x) - want[0], @as(f64, got.y) - want[1]));
            try t.expect(near < 1e-3);
        }
        try t.expect(std.math.hypot(@as(f64, r.neck.x) - c.neck[0], @as(f64, r.neck.y) - c.neck[1]) < 1e-3);
    }
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 200");
    try expectAll(&h, &.{
        .{ ".c delete all; .c create line 10 50 110 50 -arrow last -width 1; .c bbox all", "8 45 112 55" },
        .{ ".c delete all; .c create line 10 50 110 80 -arrow first -width 4; .c bbox all", "5 45 115 85" },
        .{ ".c delete all; .c create line 30 150 60 20 -arrow both -width 3 -arrowshape {12 15 5}; .c bbox all", "26 16 64 154" },
        .{ ".c delete all; .c create line 30 150 60 20 120 30 -arrow both -width 2 -arrowshape {5 5 2}; .c bbox all", "27 17 123 153" },
        .{ ".c delete all; .c create line 50 50 60 60 -arrow last -width 0; .c bbox all", "48 48 62 62" },
        .{ ".c delete all; .c create line 50 50 60 60 -arrow last -width 10 -arrowshape {20 10 1}; .c bbox all", "39 39 71 71" },
        .{ ".c delete all; .c create line 100 100 40 100 -arrow last -width 1 -arrowshape {8 10 0}; .c bbox all", "38 98 102 102" },
        .{ ".c delete all; .c create line 10 10 10 10 -arrow both; .c bbox all", "8 8 12 12" },
        .{ ".c delete all; .c create line 0 0 3 4 -arrow last -arrowshape {0 0 0}; .c bbox all", "-2 -2 5 6" },
    });
    // @x,y: the nearest point, the earlier one on a tie, and numbers of
    // Tcl with no unit.
    _ = try h.eval(".c delete all; .c create line 0 0 10 0 20 0 30 0 -tags l; .c create polygon 0 0 10 0 10 10 0 10 -tags g");
    try expectAll(&h, &.{
        .{ "lmap i {@0,0 @5,0 @6,0 @15,0 @25,0 @100,100 @-50,-50 @5.5,0 @1e1,0 @0x10,0} {.c index l $i}", "0 0 2 2 4 6 0 2 2 4" },
        .{ "lmap i {@0,0 @5,5 @6,4 @4,6 @9,9 @100,0} {.c index g $i}", "0 0 2 6 4 2" },
    });
    try expectErrors(&h, &.{
        .{ ".c index l @1", "bad index \"@1\"" },
        .{ ".c index l @1,2,3", "bad index \"@1,2,3\"" },
        .{ ".c index l @1,", "bad index \"@1,\"" },
        .{ ".c index l @1c,0", "bad index \"@1c,0\"" },
    });
}

test "canvas: postscript turns a text item with -angle around its anchor, and keeps its lines level inside the turn" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200
        \\pack .c
        \\set id [.c create text 100 100 -text "Hello\nWorld" -anchor w -font {Helvetica 12}]
        \\update
        \\proc body {} {
        \\    set ps [.c postscript -x 0 -y 0 -width 200 -height 200]
        \\    set out {}
        \\    foreach ln [split [string range $ps [string first "%%Page:" $ps] end] \n] {
        \\        if {[regexp {ztkShow|rotate|grestore} $ln]} { lappend out $ln }
        \\    }
        \\    return $out
        \\}
        \\set level [body]
        \\.c itemconfigure $id -angle 30
        \\update
        \\set turned [body]
    );
    // The page has y down, so -30 is a turn of 30 degrees anticlockwise
    // on the paper, as Tk turns the text.
    try t.expectEqualStrings("{gsave 100 100 translate -30 rotate -100 -100 translate}", try h.eval("lrange $turned 0 0"));
    try t.expectEqualStrings("1", try h.eval("expr {[lrange $turned 1 end-1] eq [lsearch -all -inline $level *ztkShow]}"));
    try t.expectEqualStrings("grestore", try h.eval("lindex $turned end"));
    try t.expectEqualStrings("0", try h.eval("llength [lsearch -all $level *rotate*]"));
}

test "canvas: the scroll command runs after a resize or a view change and skips an item change" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set log {}
        \\proc cb {args} { lappend ::log $args }
        \\canvas .c -width 50 -height 100 -yscrollcommand cb
        \\pack .c -fill both -expand 1
        \\proc calls {script} { set ::log {}; uplevel #0 $script; update; llength $::log }
        \\update
        \\image create photo p
    );
    // Each expected count is the output of wish 8.6.14. TkDiff 5.7 redraws
    // a photo of its canvas in the scroll command, so a call after an
    // item change makes a loop.
    const cases = [_][2][]const u8{
        .{ "calls {.c create image 1 1 -image p -anchor nw}", "0" },
        .{ "calls {p put #000 -to 0 0 40 300}", "0" },
        .{ "calls {.c create line 0 0 10 400}", "0" },
        .{ "calls {.c configure -height 150}", "2" },
        .{ "calls {wm geometry . 80x200}", "1" },
        .{ "calls {.c yview moveto 0}", "1" },
        .{ "set log", "{0.0 1.0}" },
    };
    try expectAll(&h, &cases);
}

test "canvas: a view command that keeps the origin calls no scroll command" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Two canvases that scroll each other. The guard ends a loop.
    _ = try h.eval(
        \\set n 0
        \\proc sync {to f l} {if {[incr ::n] > 500} {error loop}; $to xview moveto $f}
        \\foreach c {.a .b} {canvas $c -width 100 -height 30 -bd 0 -highlightthickness 0 -scrollregion {0 0 1000 30}; pack $c}
        \\.a configure -xscrollcommand {sync .b}; .b configure -xscrollcommand {sync .a}
        \\proc calls {script} { update; set ::log {}; uplevel #0 $script; update; set ::log }
    );
    try h.update();
    try expectAll(&h, &.{
        .{ "expr {$n < 10}", "1" },
        .{ "set n 0; .a xview moveto 0.3; update; list $n [.b xview]", "2 {0.3 0.4}" },
        .{ ".b configure -xscrollcommand {}; .a configure -xscrollcommand {lappend log}; calls {.a xview moveto 0.3}", "" },
        .{ "calls {.a xview scroll 0 units}", "" },
        .{ "calls {.a scan mark 0 0; .a scan dragto 0 0}", "" },
        .{ "calls {.a scan mark 0 0; .a scan dragto 1 0}", "0.29 0.39" },
        // A configure, a new region, and a new size still call it.
        .{ "calls {.a configure -background red}", "0.29 0.39" },
        .{ "calls {.a configure -scrollregion {0 0 500 30}}", "0.58 0.78" },
        .{ "calls {.a configure -width 120}; lrange $log end-1 end", "0.58 0.82" },
    });
}

/// `runs Y ?X?`: the dark runs of a row (or of the column X) of the
/// canvas `.c`, each as its start and its length.
const runs_proc =
    \\proc runs {y {x {}}} {
    \\    image create photo runs_p
    \\    .c image runs_p
    \\    set out {}
    \\    set from {}
    \\    set n [expr {$x eq {} ? [image width runs_p] : [image height runs_p]}]
    \\    for {set i 0} {$i <= $n} {incr i} {
    \\        set dark [expr {$i < $n && [lindex [runs_p get {*}[expr {$x eq {} ? [list $i $y] : [list $x $i]}]] 0] < 128}]
    \\        if {$dark && $from eq {}} {set from $i}
    \\        if {!$dark && $from ne {}} {lappend out $from [expr {$i - $from}]; set from {}}
    \\    }
    \\    image delete runs_p
    \\    return $out
    \\}
;

test "canvas: -dashoffset starts the dashes in the pattern, also with a negative offset" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(runs_proc);
    _ = try h.eval(
        \\canvas .c -width 70 -height 60 -bd 0 -highlightthickness 0 -background white; pack .c; update
        \\proc dash {offset {dash {10 6}} {width 2}} {.c delete all; .c create line 10 10 60 10 -fill black -dash $dash -dashoffset $offset -width $width; runs 10}
    );
    // Each run is a row of the window of wish 8.6.14.
    try expectAll(&h, &.{
        .{ "dash 0", "10 10 26 10 42 10 58 2" },
        .{ "dash 5", "10 5 21 10 37 10 53 7" },
        .{ "dash -5", "15 10 31 10 47 10" },
        .{ "dash 25", "10 1 17 10 33 10 49 10" },
        .{ "dash -25", "10 3 19 10 35 10 51 9" },
        .{ "dash -100", "14 10 30 10 46 10" },
        .{ "dash 5 -.", "10 7 25 4 37 12 57 3" },
        // A stipple and a transform take the other paths of the painter.
        .{ ".c itemconfigure all -dash {10 6} -dashoffset 5 -width 2 -transform {1 0 0 1 0 0}; runs 10", "10 5 21 10 37 10 53 7" },
        // The left side of a rectangle.
        .{ ".c delete all; .c create polygon 10 10 60 10 60 50 10 50 -fill {} -outline black -dash {10 6} -dashoffset 5 -width 2; runs 10", "9 6 21 10 37 10 53 8" },
    });
}

test "canvas: -smooth raw completes the last curve with the first points" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(runs_proc);
    // The points of each curve that the PostScript has, with y down.
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -bd 0 -highlightthickness 0 -background white; pack .c; update
        \\proc curves {type args} {
        \\    .c delete all
        \\    .c create $type $args -smooth raw -width 1 {*}[expr {$type eq {polygon} ? {-fill {} -outline black} : {-fill black}}]
        \\    regsub {.*%%EndProlog} [.c postscript -dialect tk -x 0 -y 0 -width 200 -height 100] {} ps
        \\    set out {}
        \\    set pts {}
        \\    foreach word [regexp -all -inline {[-\d.]+ [-\d.]+(?=\s)|moveto|curveto|setlinecap|setlinejoin} $ps] {
        \\        if {$word eq {curveto}} {lappend out [join [lrange $pts end-2 end]]; set pts {}} elseif {[string match {* *} $word]} {lappend pts [list [lindex $word 0] [expr {100 - [lindex $word 1]}]]}
        \\    }
        \\    return $out
        \\}
    );
    // The curves of wish 8.6.14.
    try expectAll(&h, &.{
        .{ "curves line 10 40 50 5 90 40", "{50 5 90 40 10 40}" },
        .{ "curves line 10 40 50 5 90 40 130 75", "{50 5 90 40 130 75}" },
        .{ "curves line 10 40 50 5 90 40 130 75 170 40", "{50 5 90 40 130 75} {170 40 10 40 50 5}" },
        .{ "curves line 10 40 50 5 90 40 130 75 170 40 200 10", "{50 5 90 40 130 75} {170 40 200 10 10 40}" },
        .{ "curves polygon 10 40 50 5 90 40", "{50 5 90 40 10 40}" },
        .{ "curves polygon 10 40 50 5 90 40 130 75", "{50 5 90 40 130 75} {10 40 10 40 50 5}" },
        .{ "curves polygon 10 40 50 5 90 40 130 75 170 40", "{50 5 90 40 130 75} {170 40 10 40 10 40}" },
        // The window draws the last curve: back at the first point.
        .{ ".c delete all; .c create line 10 90 100 5 190 90 -smooth raw -width 3 -fill black; expr {[llength [runs 70]] / 2}", "2" },
    });
}

test "canvas: coords gives the corners of a rectangle, an oval, and an arc in order" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 200; pack .c; update");
    for ([_][]const u8{ "rectangle", "oval", "arc" }) |ty| {
        const make = try std.fmt.allocPrint(t.allocator, ".c delete all; set i [.c create {s} 90 80 10 20]", .{ty});
        defer t.allocator.free(make);
        for ([_][2][]const u8{
            .{ "", "10.0 20.0 90.0 80.0" },
            .{ ".c coords $i 40 10 30 50", "30.0 10.0 40.0 50.0" },
            .{ ".c scale $i 0 0 -1 1", "-90.0 20.0 -10.0 80.0" },
            .{ ".c scale $i 0 0 -1 -1", "-90.0 -80.0 -10.0 -20.0" },
            .{ ".c scale $i 50 50 1 -2", "10.0 -10.0 90.0 110.0" },
        }) |c| {
            _ = try h.eval(make);
            _ = try h.eval(c[0]);
            try t.expectEqualStrings(c[1], try h.eval(".c coords $i"));
        }
    }
    // The items of `bulk create` after the first one take another path.
    try t.expectEqualStrings("{1.0 2.0 5.0 6.0} {3.0 4.0 7.0 8.0}", try h.eval(".c delete all; .c bulk create rectangle {5 6 1 2 7 8 3 4} -stride 4; lmap i [.c find all] {.c coords $i}"));
    // A line keeps the order of its points.
    try t.expectEqualStrings("-9.0 8.0 -1.0 2.0", try h.eval(".c delete all; .c create line 9 8 1 2; .c scale all 0 0 -1 1; .c coords all"));
}

test "canvas: a scroll by units or pages moves the origin by whole units" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 157 -height 101 -bd 5 -highlightthickness 0; pack .c; update");
    // The origins of wish 8.6.14.
    try expectAll(&h, &.{
        .{ ".c xview scroll 1 units; .c canvasx 0", "15.0" },
        .{ ".c xview scroll 1 units; .c canvasx 0", "30.0" },
        .{ ".c xview scroll -3 units; .c canvasx 0", "-17.0" },
        .{ ".c yview scroll 1 pages; .c canvasy 0", "90.0" },
        // With no region, moveto puts the point 0 at the inner edge.
        .{ ".c xview moveto 0; .c yview moveto 0.5; list [.c canvasx 0] [.c canvasy 0]", "-5.0 -5.0" },
        .{ ".c configure -bd 0 -scrollregion {0 0 1000 1000}; update; .c xview moveto 0.211; .c xview scroll -1 units; .c canvasx 0", "195.0" },
        .{ ".c yview moveto 0; .c yview scroll 5 units; .c canvasy 0", "50.0" },
    });
}

test "canvas: the origin keeps to the region and to the scroll increments at each configure, size, scroll, and scan" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc make {args} {destroy .c; canvas .c -width 100 -height 80 -bd 0 -highlightthickness 0 {*}$args; pack .c; update}
        \\proc at {} {list [.c canvasx 0] [.c canvasy 0]}
        \\proc drag {dx} {.c scan mark 0 0; .c scan dragto $dx 0}
    );
    // Each value is the output of wish 8.6.14.
    try expectAll(&h, &.{
        // A region smaller than the window.
        .{ "make -width 200 -height 200 -scrollregion {20 30 100 100}; at", "20.0 30.0" },
        .{ "make -width 200 -height 200 -scrollregion {20 30 1000 1000}; at", "20.0 30.0" },
        .{ "make -width 200 -height 200 -scrollregion {-20 -30 100 100}; at", "-20.0 -30.0" },
        .{ "make -bd 5 -scrollregion {0 0 1000 1000}; at", "0.0 0.0" },
        // The increment, at a configure, a scan, and a new size.
        .{ "make -scrollregion {0 0 1000 1000}; .c xview moveto 0.1; .c configure -xscrollincrement 30; at", "90.0 0.0" },
        .{ ".c configure -xscrollincrement 70; at", "70.0 0.0" },
        .{ "make -xscrollincrement 30; .c xview scroll 1 pages; at", "90.0 0.0" },
        .{ "drag -4; at", "120.0 0.0" },
        .{ "make -bd 5 -xscrollincrement 10; at", "5.0 0.0" },
        .{ "make -xscrollincrement 70 -scrollregion {0 0 1000 1000}; .c xview scroll 25 units; .c configure -width 300; update; list [at] [.c xview]", "{700.0 0.0} {0.7 1.0}" },
        // -confine.
        .{ "make -scrollregion {0 0 1000 1000} -confine 0; .c xview moveto -0.5; list [at] [.c xview]", "{-499.0 0.0} {0.0 0.0}" },
        .{ ".c xview moveto 1.5; list [at] [.c xview]", "{1500.0 0.0} {1.5 1.5}" },
        .{ "update; at", "1500.0 0.0" },
        .{ ".c configure -confine 1; at", "900.0 0.0" },
        .{ "drag -40; at", "900.0 0.0" },
        .{ "drag 400; at", "0.0 0.0" },
        // The origin stays when the region goes.
        .{ ".c xview moveto 0.24; .c configure -scrollregion {}; at", "240.0 0.0" },
    });
}

test "canvas: postscript of a smooth line that ends at its first point is a closed curve" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200 -bd 0 -highlightthickness 0; pack .c; update
        \\proc start {args} {
        \\    .c delete all
        \\    .c create line $args -smooth 1
        \\    regsub {.*%%EndProlog} [.c postscript -dialect tk -x 0 -y 0 -width 200 -height 200] {} ps
        \\    list [regexp -all curveto $ps] [regexp -inline {[-\d.]+ [-\d.]+ moveto\n[-\d.]+ [-\d.]+} $ps]
        \\}
    );
    // The start and the first control point of wish 8.6.14.
    try expectAll(&h, &.{
        .{ "start 20 20 100 20 60 90 20 20", "3 {{40 145 moveto\n26.68 168.31}}" },
        .{ "start 20 20 100 20 60 90 30 20", "2 {{20 180 moveto\n73.36 180}}" },
    });
}

test "canvas: the lengths of the dash patterns" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(runs_proc);
    _ = try h.eval(
        \\canvas .c -width 120 -height 20 -bd 0 -highlightthickness 0 -background white; pack .c; update
        \\proc dash {width pattern} {
        \\    .c delete all
        \\    .c create line 10 10 110 10 -fill black -width $width -dash $pattern
        \\    lindex [regexp -all -inline {\[([\d ]*)\] 0 setdash} [.c postscript -dialect tk]] end
        \\}
    );
    // The lengths that `.c postscript` of wish 8.6.14 writes.
    try expectAll(&h, &.{
        .{ "lmap p {. , - _ -.} {dash 1 $p}", "{2 4} {4 4} {6 4} {8 4} {6 4 2 4}" },
        .{ "lmap p {{. } {- - } {-  .} {_  ,}} {dash 1 $p}", "{2 6} {6 6 6 6} {6 8 2 4} {8 8 4 4}" },
        .{ "lmap w {0 1.4 1.5 2.6 4} {dash $w {. }}", "{2 6} {2 6} {4 11} {6 16} {8 21}" },
        .{ "dash 1 -.-.-.-.-", "6 4 2 4 6 4 2 4 6 4 2 4 6 4 2 4 6 4" },
        .{ "dash 2 {1 2 3 4 5 6 7 8 9}", "1 2 3 4 5 6 7 8 9 1 2 3 4 5 6 7 8 9" },
        .{ "dash 2 {1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18}", "1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18" },
        // The window draws the same lengths.
        .{ "dash 2 {- - }; runs 10", "10 12 33 12 56 12 79 12 102 8" },
        .{ "dash 2 {4 6 4 6 4 6 4 6 20}; runs 10", "10 4 20 4 30 4 40 4 50 20 74 6 84 6 94 6 104 6" },
    });
}

test "canvas: itemcget gives the full word of an option and the pixels of a distance" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c; .c create line 1 1 5 5 9 1 -tags l; .c create arc 1 1 9 9 -tags a; .c create text 9 9 -text a -tags t
        \\tk scaling 1.0
        \\proc back {item option args} {lmap v $args {.c itemconfigure $item $option $v; .c itemcget $item $option}}
    );
    // The answers of wish 8.6.14.
    try expectAll(&h, &.{
        .{ "back l -arrow f l b n {}", "first last both none none" },
        .{ "back l -joinstyle m b r", "miter bevel round" },
        .{ "back l -capstyle p b r", "projecting butt round" },
        .{ "back a -style c a pie {}", "chord arc pieslice pieslice" },
        .{ "back t -anchor c nw", "center nw" },
        .{ "back t -justify c r", "center right" },
        .{ "back l -state d h {}", "disabled hidden {}" },
        .{ "back l -arrowshape {1m 2 3} {1.5 2 3} {1.23456789 2 3} {100000 2 3}", "{2.8346 2 3} {1.5 2 3} {1.2346 2 3} {1e+05 2 3}" },
        .{ "back l -dashoffset 5.5 -2 3.4 -0.4 0.0 1c", "6 -2 3 0 0 28" },
        .{ ".c itemcget [.c create line 1 1 5 5 -arrow f] -arrow", "first" },
    });
    // wish 9.1.0 keeps the text of -dashoffset, and the full words.
    try h.it.setTclVersion(.v9_1);
    try expectAll(&h, &.{
        .{ "back l -dashoffset 5.5 1c", "5.5 1c" },
        .{ "back l -arrow f l", "first last" },
    });
}

test "canvas: the errors of scan, -arrowshape, and postscript with -file and -channel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 100 -height 80 -bd 0 -highlightthickness 0; pack .c; update; .c create line 1 1 5 5");
    try expectAll(&h, &.{
        .{ ".c scan m 0 0; .c scan d 1 2; list [.c canvasx 0] [.c canvasy 0]", "-10.0 -20.0" },
    });
    // The messages of wish 8.6.14.
    try expectErrors(&h, &.{
        .{ ".c scan", "wrong # args: should be \".c scan mark|dragto x y ?dragGain?\"" },
        .{ ".c scan mark 1", "wrong # args: should be \".c scan mark|dragto x y ?dragGain?\"" },
        .{ ".c scan mark 1 2 3 4", "wrong # args: should be \".c scan mark x y\"" },
        .{ ".c scan dragto 1 2 3 4", "wrong # args: should be \".c scan dragto x y ?gain?\"" },
        .{ ".c scan dragto 1 2 x", "expected integer but got \"x\"" },
        .{ ".c scan x a b c d", "bad scan option \"x\": must be mark or dragto" },
        .{ ".c scan {} 1 2", "ambiguous scan option \"\": must be mark or dragto" },
        .{ ".c itemconfigure 1 -arrowshape a", "bad arrow shape \"a\": must be list with three numbers" },
        .{ ".c itemconfigure 1 -arrowshape {1 2 x}", "bad arrow shape \"1 2 x\": must be list with three numbers" },
        .{ ".c postscript -file a -channel stdout", "can't specify both -file and -channel" },
        .{ ".c postscript -channel nochan -file a", "can't specify both -file and -channel" },
    });
}

/// An allocator that counts the bytes in use.
const Counting = struct {
    child: std.mem.Allocator,
    live: usize = 0,

    fn allocator(c: *Counting) std.mem.Allocator {
        return .{ .ptr = c, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }
    fn alloc(ctx: *anyopaque, n: usize, a: std.mem.Alignment, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        const p = c.child.rawAlloc(n, a, ra) orelse return null;
        c.live += n;
        return p;
    }
    fn resize(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) bool {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        if (!c.child.rawResize(m, a, n, ra)) return false;
        c.live = c.live + n - m.len;
        return true;
    }
    fn remap(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, n: usize, ra: usize) ?[*]u8 {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        const p = c.child.rawRemap(m, a, n, ra) orelse return null;
        c.live = c.live + n - m.len;
        return p;
    }
    fn free(ctx: *anyopaque, m: []u8, a: std.mem.Alignment, ra: usize) void {
        const c: *Counting = @ptrCast(@alignCast(ctx));
        c.child.rawFree(m, a, ra);
        c.live -= m.len;
    }
};

// The bytes in use for one rectangle with a fill and no outline: the mean
// over 1 000 new ones, with their draw. Ticket A4 of #808
// (docs/dev/canvas-scene.md) took it from about 1,690 to 1,459 in Debug,
// the shared styles of ticket A5 to 367, and the record of 72 bytes of
// ztk#1351 to 277 (ztk#1234, ztk#1235).
test "canvas: the bytes of one rectangle" {
    var c: Counting = .{ .child = t.allocator };
    var h: Harness = undefined;
    try h.initAllocator(c.allocator());
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; update; .c create rectangle 0 0 8 8; .c delete all; update");
    _ = try h.eval("proc fill {} { for {set i 0} {$i < 1000} {incr i} { .c create rectangle $i 0 [expr {$i + 8}] 8 -fill #4080c0 -outline {} } }");
    // No fill before: a deleted item leaves its slot to the next one, so
    // a second fill would take the slots of the first and count none.
    // A collection before each count: the garbage that waits for the
    // next collection depends on when the last one ran, so a change of
    // the memory of the interpreter elsewhere changes the count.
    try h.it.allow(@backingInt(ztcl.interp.Capability.meter));
    _ = try h.eval("ztcl::gc collect");
    const before = c.live;
    _ = try h.eval("fill; update; ztcl::gc collect");
    const per = (c.live -| before) / 1000;
    if (@import("../testing.zig").verbose()) std.debug.print("bytes of one rectangle: {d}\n", .{per});
    try t.expect(per > 0);
    try t.expect(per <= 300);
}

// Ticket A5 (ztk#1235): the items with equal options share one style, a
// change of one item leaves the others as they are, and a style goes away
// with its last item.
test "canvas: items with equal options share one style" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c; set a [.c create rectangle 0 0 8 8 -fill red]; set b [.c create rectangle 4 4 9 9 -fill red]");
    const d = cv.dataOf(h.app.find(".c").?);
    try t.expectEqual(@as(usize, 1), d.styles.count());
    try t.expectEqual(d.store.get(1).?.style, d.store.get(2).?.style);
    _ = try h.eval(".c itemconfigure $a -fill blue");
    try t.expectEqual(@as(usize, 2), d.styles.count());
    try t.expectEqualStrings("red", try h.eval(".c itemcget $b -fill"));
    try t.expectEqualStrings("blue", try h.eval(".c itemcget $a -fill"));
    _ = try h.eval(".c itemconfigure $a -fill red");
    try t.expectEqual(@as(usize, 1), d.styles.count());
    // A text edit changes only its item.
    _ = try h.eval("set x [.c create text 0 0 -text ab]; set y [.c create text 0 0 -text ab]; .c insert $x end c");
    try t.expectEqualStrings("ab", try h.eval(".c itemcget $y -text"));
    try t.expectEqualStrings("abc", try h.eval(".c itemcget $x -text"));
    _ = try h.eval(".c delete all");
    try t.expectEqual(@as(usize, 0), d.styles.count());
}

// ztk#1351: the record of an item stays small; a new field goes to `Extra`
// or to a shared record when only some items need it.
test "canvas: the record of an item is at most 72 bytes" {
    try t.expect(@sizeOf(@import("../canvas/canvas.zig").ItemT) <= 72);
}

// ztk#1351: the items with the same tags share one list, and addtag and
// dtag change only their items.
test "canvas: items with the same tags share one list" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c; set a [.c create line 0 0 5 5 -tags {n e}]; set b [.c create line 1 1 5 5 -tags {n e}]");
    const d = cv.dataOf(h.app.find(".c").?);
    try t.expectEqual(@as(usize, 1), d.tagsets.count());
    _ = try h.eval(".c addtag x withtag $a");
    try t.expectEqualStrings("n e x", try h.eval(".c gettags $a"));
    try t.expectEqualStrings("n e", try h.eval(".c gettags $b"));
    _ = try h.eval(".c dtag $b e");
    try t.expectEqualStrings("n", try h.eval(".c gettags $b"));
    try t.expectEqualStrings("n e x", try h.eval(".c gettags $a"));
    try t.expectEqual(@as(usize, 2), d.tagsets.count());
    _ = try h.eval(".c itemconfigure $b -tags {}; .c delete $a");
    try t.expectEqual(@as(usize, 0), d.tagsets.count());
    try t.expectEqualStrings("", try h.eval(".c gettags $b"));
}

// The parse of a shared style keeps a name that does not exist at that
// moment, so an item made after the image comes back draws it.
test "canvas: a shared style does not keep the state of an image" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c; image create photo p -width 4 -height 4; set a [.c create image 0 0 -image p]; image delete p");
    _ = try h.eval(".c itemconfigure $a -anchor nw; .c itemconfigure $a -anchor center");
    _ = try h.eval("image create photo p -width 4 -height 4; set b [.c create image 0 0 -image p]");
    const d = cv.dataOf(h.app.find(".c").?);
    try t.expectEqualStrings("p", d.store.get(2).?.style.attr.image);
}

// Rule 3 of docs/dev/canvas-scene.md (ztk#1233): an extension option is
// in the full list of `itemconfigure ID` only when the item has a value
// of it, and the abbreviation of a Tk option never matches it.
test "canvas: an extension option is not in the full list and does not change the abbreviations of Tk" {
    const items = @import("../canvas/items.zig");
    const create = @import("../canvas/create.zig");
    const opts = [_]items.Opt{
        .{ .name = "-fill", .default = "", .field = .fill },
        .{ .name = "-filter", .default = "", .field = .fill, .ext = true },
        .{ .name = "-width", .default = "1.0", .field = .width },
        .{ .name = "-wobble", .default = "0", .field = .width, .ext = true },
        .{ .name = "-wonder", .default = "0", .field = .width, .ext = true },
    };
    // A full name, and the abbreviations of Tk as before.
    try t.expectEqual(@as(?usize, 1), create.optIndex(&opts, "-filter"));
    try t.expectEqual(@as(?usize, 0), create.optIndex(&opts, "-fil"));
    try t.expectEqual(@as(?usize, 0), create.optIndex(&opts, "-f"));
    try t.expectEqual(@as(?usize, 2), create.optIndex(&opts, "-w"));
    // A prefix of no Tk option and of one extension option.
    try t.expectEqual(@as(?usize, 1), create.optIndex(&opts, "-filt"));
    try t.expectEqual(@as(?usize, 3), create.optIndex(&opts, "-wob"));
    // Two extension options: ambiguous, as two Tk options are.
    try t.expectEqual(@as(?usize, null), create.optIndex(&opts, "-wo"));
    try t.expectEqual(@as(?usize, null), create.optIndex(&opts, "-x"));
    try t.expectEqual(@as(?usize, null), create.optIndex(&opts, "-"));
    try t.expectEqual(@as(?usize, null), create.optIndex(&opts, "fill"));
    try t.expect(items.listed(opts[0], false));
    try t.expect(!items.listed(opts[1], false));
    try t.expect(items.listed(opts[1], true));
}

// The full list of `itemconfigure ID` of each item type has the Tk
// options only, in the order of Tk: tests/canvas/options.tcl compares
// them with Tk 8.6.18, and this test checks that no extension option of
// the tables shows when the script set none.
test "canvas: the full list of each item type has no extension option" {
    const items = @import("../canvas/items.zig");
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const types = [_]struct { name: []const u8, coords: []const u8, ty: items.Type }{
        .{ .name = "arc", .coords = "0 0 9 9", .ty = .arc },
        .{ .name = "bitmap", .coords = "0 0", .ty = .bitmap },
        .{ .name = "image", .coords = "0 0", .ty = .image },
        .{ .name = "line", .coords = "0 0 9 9", .ty = .line },
        .{ .name = "oval", .coords = "0 0 9 9", .ty = .oval },
        .{ .name = "polygon", .coords = "0 0 9 9 0 9", .ty = .polygon },
        .{ .name = "rectangle", .coords = "0 0 9 9", .ty = .rectangle },
        .{ .name = "text", .coords = "0 0", .ty = .text },
        .{ .name = "window", .coords = "0 0", .ty = .window },
    };
    _ = try h.eval("canvas .c");
    var buf: [160]u8 = undefined;
    for (types) |ty| {
        const names = try h.eval(try std.fmt.bufPrint(&buf, "set id [.c create {s} {s}]; lmap o [.c itemconfigure $id] {{lindex $o 0}}", .{ ty.name, ty.coords }));
        var want: std.ArrayList(u8) = .empty;
        defer want.deinit(t.allocator);
        for (items.optsOf(ty.ty)) |o| if (!o.ext) {
            if (want.items.len > 0) try want.append(t.allocator, ' ');
            try want.appendSlice(t.allocator, o.name);
        };
        try t.expectEqualStrings(want.items, names);
    }
}

// The tag index (ztk#1237) gives the same list as a scan of the display
// order, after raises, lowers, tag changes, and deletes.
test "canvas: the tag index gives the matches in display order" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval(
        \\canvas .c
        \\for {set i 0} {$i < 400} {incr i} {
        \\    set tg {}
        \\    if {$i % 10 == 0} {lappend tg ten}
        \\    if {$i % 3 == 0} {lappend tg three}
        \\    .c create rectangle $i 0 [expr {$i+5}] 5 -tags $tg
        \\}
        \\foreach i {50 20 390 7 300} {.c raise $i}
        \\foreach i {60 3 211} {.c lower $i}
        \\.c raise 120 30
        \\.c addtag ten withtag 9
        \\.c dtag 40 ten
        \\.c delete 70 91
        \\proc scan {expr} {
        \\    set out {}
        \\    foreach id [.c find all] {
        \\        set tg [.c gettags $id]
        \\        set ten [expr {"ten" in $tg}]
        \\        set three [expr {"three" in $tg}]
        \\        if $expr {lappend out $id}
        \\    }
        \\    return $out
        \\}
    );
    const cases = [_][2][]const u8{
        .{ "ten", "$ten" },
        .{ "ten&&three", "$ten && $three" },
        .{ "three&&ten", "$ten && $three" },
        .{ "ten&&!three", "$ten && !$three" },
        .{ "!three&&ten", "$ten && !$three" },
        .{ "ten||three", "$ten || $three" },
        .{ "three", "$three" },
    };
    for (cases) |c| {
        var buf: [200]u8 = undefined;
        const want = try t.allocator.dupe(u8, try h.eval(try std.fmt.bufPrint(&buf, "scan {{{s}}}", .{c[1]})));
        defer t.allocator.free(want);
        try t.expect(want.len > 0);
        try t.expectEqualStrings(want, try h.eval(try std.fmt.bufPrint(&buf, ".c find withtag {{{s}}}", .{c[0]})));
    }
    try t.expectEqualStrings("", try h.eval(".c find withtag none"));
    const d = cv.dataOf(h.app.find(".c").?);
    try t.expectEqual(@as(usize, 2), d.tag_index.tagCount());
    _ = try h.eval(".c delete all");
    try t.expectEqual(@as(usize, 0), d.tag_index.tagCount());
}

// The spatial index (ztk#1238) gives the same `find` results as the scan
// of each item, after moves, raises, option changes, and deletes.
test "canvas: the spatial index gives the results of the scan" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const search = @import("../canvas/search.zig");
    defer search.force_scan = false;
    _ = try h.eval(
        \\canvas .c
        \\expr {srand(11)}
        \\proc r {n} {expr {int(rand()*$n)}}
        \\for {set i 0} {$i < 1500} {incr i} {
        \\    set x [r 3000]; set y [r 2000]; set s [expr {[r 10] == 0 ? [r 900] : [r 40]}]
        \\    switch [expr {$i % 5}] {
        \\        0 {.c create rectangle $x $y [expr {$x+$s}] [expr {$y+$s/2}] -fill red -width [r 9]}
        \\        1 {.c create oval $x $y [expr {$x+$s}] [expr {$y+$s}] -activewidth 20}
        \\        2 {.c create line $x $y [expr {$x+$s}] [expr {$y-$s}] [expr {$x+2*$s}] $y -width 3}
        \\        3 {.c create polygon $x $y [expr {$x+$s}] $y $x [expr {$y+$s}] -fill blue}
        \\        4 {.c create text $x $y -text "t$i" -anchor nw}
        \\    }
        \\}
        \\proc queries {} {
        \\    set out {}
        \\    expr {srand(5)}
        \\    for {set k 0} {$k < 60} {incr k} {
        \\        set x [r 3200]; set y [r 2200]
        \\        lappend out [.c find overlapping $x $y [expr {$x+[r 300]}] [expr {$y+[r 200]}]]
        \\        lappend out [.c find enclosed [expr {$x-400}] [expr {$y-300}] $x $y]
        \\        lappend out [.c find closest $x $y [r 30]]
        \\        lappend out [.c find closest $x $y 5 [expr {1 + [r 1500]}]]
        \\    }
        \\    return $out
        \\}
        \\proc shuffle {} {
        \\    for {set k 0} {$k < 200} {incr k} {
        \\        set id [expr {1 + [r 1500]}]
        \\        switch [r 5] {
        \\            0 {.c move $id [expr {[r 800]-400}] [expr {[r 600]-300}]}
        \\            1 {.c raise $id}
        \\            2 {.c itemconfigure $id -width [r 30]}
        \\            3 {.c coords $id {*}[lmap c [.c coords $id] {expr {$c + 17}}]}
        \\            4 {.c scale $id 1500 1000 1.5 0.5}
        \\        }
        \\    }
        \\    .c delete [expr {1 + [r 1500]}]
        \\    .c create rectangle 100000 100000 100010 100010
        \\}
    );
    var round: usize = 0;
    while (round < 4) : (round += 1) {
        search.force_scan = false;
        const with = try t.allocator.dupe(u8, try h.eval("queries"));
        defer t.allocator.free(with);
        search.force_scan = true;
        try t.expectEqualStrings(try h.eval("queries"), with);
        search.force_scan = false;
        _ = try h.eval("shuffle");
    }
    const d = @import("../canvas/canvas.zig").dataOf(h.app.find(".c").?);
    try t.expect(d.spatial.active);
}

// `-transform` and `CANVAS transform` (ztk#1241).
test "canvas: an item with a transform" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\set r [.c create rectangle 0 0 10 10 -fill red -width 0 -tags box]
        \\set plain [.c bbox $r]
    );
    try expectAll(&h, &.{
        .{ ".c itemcget $r -transform", "" },
        .{ ".c transform $r", "1 0 0 1 0 0" },
        .{ "lmap o [.c itemconfigure $r] {lindex $o 0}", "-activedash -activefill -activeoutline -activeoutlinestipple -activestipple -activewidth -dash -dashoffset -disableddash -disabledfill -disabledoutline -disabledoutlinestipple -disabledstipple -disabledwidth -fill -offset -outline -outlineoffset -outlinestipple -state -stipple -tags -width" },
        .{ ".c itemconfigure $r -transform {1 0 0 1 100 50}; .c transform $r", "1 0 0 1 100 50" },
        .{ "lindex [.c itemconfigure $r] end", "-transform {} {} {} {1 0 0 1 100 50}" },
        .{ "expr {[.c bbox $r] eq [lmap v $plain d {100 50 100 50} {expr {$v + $d}}]}", "1" },
        .{ ".c coords $r", "0.0 0.0 10.0 10.0" },
        .{ ".c find overlapping 104 54 106 56", "1" },
        .{ ".c find overlapping 4 4 6 6", "" },
        .{ ".c find closest 105 55", "1" },
        // `move` changes the translation, not the coordinates.
        .{ ".c move $r 10 -5; list [.c coords $r] [.c transform $r]", "{0.0 0.0 10.0 10.0} {1 0 0 1 110 45}" },
        .{ ".c transform $r translate -110 -45; .c transform $r", "1 0 0 1 0 0" },
        .{ ".c transform $r rotate 90; .c transform $r", "0 1 -1 0 0 0" },
        .{ ".c transform $r map 10 0", "0.0 10.0" },
        .{ ".c transform $r unmap 0 10", "10.0 0.0" },
        .{ "lassign [.c bbox $r] x0 y0 x1 y1; expr {$x0 <= -10 && $x1 <= 1 && $y0 <= 0 && $y1 >= 10}", "1" },
        .{ ".c find overlapping -6 4 -4 6", "1" },
        .{ ".c find overlapping 4 -6 6 -4", "" },
        .{ ".c transform $r {}; .c itemcget $r -transform", "" },
        .{ ".c transform $r scale 2 3 10 10; .c transform $r", "2 0 0 3 -10 -20" },
        // `scale` and `rotate` of the canvas multiply into a transform.
        .{ ".c scale $r 0 0 0.5 0.5; .c transform $r", "1 0 0 1.5 -5 -10" },
        .{ ".c coords $r", "0.0 0.0 10.0 10.0" },
        .{ ".c transform $r {1 0 0 1 0 0}; .c rotate $r 0 0 90; .c transform $r", "0 -1 1 0 0 0" },
        .{ ".c transform $r skew 45 0; .c transform $r map 0 10", "10.0 0.0" },
        .{ "expr {[.c transform $r canvas] eq [.c transform $r]}", "1" },
        // A transform with no inverse: no hit.
        .{ ".c transform $r {0 0 0 0 5 5}; .c find closest 5 5 3", "" },
        .{ "set l [.c create line 0 0 10 0]; .c move $l 5 5; .c coords $l", "5.0 5.0 15.0 5.0" },
    });
    try expectErrors(&h, &.{
        .{ ".c itemconfigure $r -transform {1 2 3}", "bad transform \"1 2 3\": must be a list of 6 numbers" },
        .{ ".c transform $r {1 2 x 4 5 6}", "bad transform \"1 2 x 4 5 6\": must be a list of 6 numbers" },
        .{ ".c transform $r unmap 1 1", "the transform of item 1 has no inverse" },
        .{ ".c transform $r spin 1", "bad transform command \"spin\": must be translate, rotate, scale, skew, canvas, map, or unmap" },
    });
}

// The path item and `CANVAS path` (ztk#1252).
test "canvas: a path item and the path subcommands" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    try expectAll(&h, &.{
        .{ "set p [.c create path {M 10 10 h 20 v 20 h -20 z} -fill red -width 2]", "1" },
        .{ ".c type $p", "path" },
        .{ ".c coords $p", "10.0 10.0 30.0 10.0 30.0 30.0 10.0 30.0" },
        .{ ".c itemcget $p -d", "M 10 10 L 30 10 L 30 30 L 10 30 Z" },
        .{ ".c bbox $p", "7 7 33 33" },
        .{ ".c find closest 20 20", "1" },
        .{ ".c find overlapping 19 19 21 21", "1" },
        .{ ".c find overlapping 40 40 41 41", "" },
        .{ ".c move $p 5 0; .c itemcget $p -d", "M 15 10 L 35 10 L 35 30 L 15 30 Z" },
        .{ ".c path data $p", "M 15 10 L 35 10 L 35 30 L 15 30 Z" },
        .{ ".c path reverse $p; .c path data $p", "M 15 30 L 35 30 L 35 10 L 15 10 Z" },
        .{ ".c path point $p 0", "15.0 30.0 0.0" },
        .{ ".c path point $p 0.5", "35.0 10.0 -90.0" },
        .{ ".c path point $p 1", "15.0 30.0 90.0" },
        .{ ".c itemconfigure $p -d {M 0 0 Q 10 20 20 0}; .c coords $p", "0.0 0.0 10.0 20.0 20.0 0.0" },
        .{ "string match {M 0 0 L * L 20 0} [.c path flatten $p 0.5]", "1" },
        // The even-odd rule makes a hole in the middle.
        .{ "set q [.c create path {M 100 100 h 60 v 60 h -60 z M 120 120 h 20 v 20 h -20 z} -fill blue -fillrule evenodd -outline {}]", "2" },
        .{ ".c find overlapping 129 129 131 131", "" },
        .{ ".c find overlapping 109 109 111 111", "2" },
        .{ ".c itemconfigure $q -fillrule nonzero; .c find overlapping 129 129 131 131", "2" },
        // The data of the other types.
        .{ ".c path data [.c create rectangle 0 0 10 5]", "M 0 0 L 10 0 L 10 5 L 0 5 Z" },
        .{ ".c path data [.c create line 0 0 10 5 20 0]", "M 0 0 L 10 5 L 20 0" },
        .{ ".c path data [.c create oval 0 0 20 10]", "M 20 5 A 10 5 0 0 1 0 5 A 10 5 0 0 1 20 5 Z" },
        .{ ".c path data [.c create polygon 0 0 10 0 5 5]", "M 0 0 L 10 0 L 5 5 Z" },
        .{ ".c path data [.c create text 0 0 -text x]", "" },
        .{ "set l [.c create line 0 0 10 0 -transform {1 0 0 1 100 0}]; .c path data $l -canvas", "M 100 0 L 110 0" },
        .{ ".c path reverse $l; .c coords $l", "10.0 0.0 0.0 0.0" },
        // The outline of a line: a path filled with its color.
        .{ "set o [.c path outline $l]; list [.c type $o] [.c itemcget $o -fill] [.c itemcget $o -outline]", "path #000000 {}" },
        .{ "lassign [.c bbox $o] x0 y0 x1 y1; expr {$x0 <= 100 && $x1 >= 110 && $y0 < 0 && $y1 > 0}", "1" },
        // An abbreviation keeps the type of Tk.
        .{ ".c type [.c create p 0 0 1 1 2 0]", "polygon" },
        .{ ".c type [.c create pa {M 0 0 L 1 1}]", "path" },
    });
    try expectErrors(&h, &.{
        .{ ".c create path {L 1 1}", "bad path data \"L 1 1\"" },
        .{ ".c create path {}", "bad path data \"\": no point" },
        .{ ".c itemconfigure 1 -fillrule odd", "bad fill rule \"odd\": must be nonzero or evenodd" },
        .{ ".c path spin 1", "bad path command \"spin\": must be data, exclude, flatten, fromtext, intersect, outline, point, reverse, subtract, or unite" },
        .{ ".c path data 1 -world", "bad option \"-world\": must be -canvas" },
    });
}

// `CANVAS paint`, the paint layers, and the opacities (ztk#1255).
test "canvas: paints, paint layers, and opacity" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -background white -scrollregion {0 0 99 29} -highlightthickness 0 -borderwidth 0
        \\.c paint create g -type linear -from {0 0} -to {1 0} -stops {0 black 1 white}
        \\.c create rectangle 0 0 100 10 -outline {} -fills {{paint g}}
        \\.c create rectangle 0 10 100 20 -fill red -outline {} -opacity 0.5
        \\.c create rectangle 0 20 100 30 -fill red -outline {} -fills {{paint #0000ff opacity 0.5}}
        \\image create photo shot
        \\.c image shot
        \\proc px {x y} {shot get $x $y}
    );
    try expectAll(&h, &.{
        .{ ".c paint names", "g" },
        .{ ".c paint cget g -type", "linear" },
        .{ ".c paint cget g -stops", "0 black 1 white" },
        .{ ".c paint cget g -spread", "pad" },
        .{ "lindex [.c paint configure g -units] 1", "item" },
        // The gradient goes from black at the left to white at the right.
        .{ "lassign [px 3 5] r; expr {$r < 30}", "1" },
        .{ "lassign [px 50 5] r; expr {$r > 100 && $r < 155}", "1" },
        .{ "lassign [px 96 5] r; expr {$r > 225}", "1" },
        // Red at half opacity on white.
        .{ "lassign [px 50 15] r g b; expr {$r > 250 && $g > 120 && $g < 136}", "1" },
        // A blue layer at half opacity in place of the red fill.
        .{ "lassign [px 50 25] r g b; expr {$r > 120 && $r < 136 && $b > 250}", "1" },
        .{ ".c itemcget 2 -opacity", "0.5" },
        .{ ".c itemcget 1 -fill", "" },
        // A Tk script sees no new option in the full list.
        .{ "llength [.c itemconfigure [.c create oval 0 0 5 5]]", "23" },
        .{ ".c paint configure g -type radial -center {0.5 0.5} -radius 0.5; .c paint cget g -type", "radial" },
        .{ ".c paint delete g; .c paint names", "" },
    });
    try expectErrors(&h, &.{
        .{ ".c paint create g2 -type spiral", "bad value \"spiral\" for -type: must be linear, radial, conic, or pattern" },
        .{ ".c paint cget none -type", "paint \"none\" does not exist" },
        .{ ".c paint create x; .c paint create x", "paint \"x\" already exists" },
        .{ ".c itemconfigure 1 -fills {{paint red width 3}}", "bad layer key or value \"width 3\": the keys are paint, opacity, or blend" },
        .{ ".c itemconfigure 1 -opacity x", "expected floating-point number but got \"x\"" },
        .{ ".c paint spin x", "bad paint command \"spin\": must be cget, configure, create, delete, or names" },
    });
}

test "canvas: a rectangle with gradient fills is a few boxes and draws as its spans do" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The same rectangle twice: with no transform it is boxes, with the
    // identity transform it is the spans of the path filler.
    _ = try h.eval(
        \\canvas .c -width 200 -height 130 -background white -highlightthickness 0 -borderwidth 0
        \\pack .c
        \\.c paint create g -type linear -from {0 0} -to {0 1} -stops {0 #ff9966 0.5 #ff5e62 1 #6a3093}
        \\.c create rectangle 10 10 90 120 -fills {{paint g} {paint #ffffff opacity 0.25}} -outline #223344 -width 2
        \\.c create rectangle 110 10 190 120 -fills {{paint g} {paint #ffffff opacity 0.25}} -outline #223344 -width 2 -transform {1 0 0 1 0 0}
        \\update
        \\image create photo shot
        \\.c image shot
    );
    var n: [2]usize = .{ 0, 0 };
    for (h.app.render.lastFrame().scene.quads.items) |q| {
        const x = q.rect[0] + q.rect[2] / 2;
        if (q.rect[2] < 150) n[if (x < 100) 0 else 1] += 1;
    }
    // Two boxes for the gradient of three stops, one for the white layer,
    // and one for the outline, against a mesh for each layer and the
    // outline.
    try t.expect(n[0] <= 4);
    try t.expect(n[1] <= 3);
    // Inside the outline, each pixel of the boxes is within 3 of the meshes.
    var worst: i64 = 0;
    var y: usize = 13;
    while (y < 117) : (y += 1) {
        var x: usize = 13;
        while (x < 87) : (x += 1) {
            var buf: [64]u8 = undefined;
            // A copy: the next eval can reuse the text of a result.
            var keep: [64]u8 = undefined;
            const got = try h.eval(try std.fmt.bufPrint(&buf, "shot get {d} {d}", .{ x, y }));
            const a = keep[0..got.len];
            @memcpy(a, got);
            const b = try h.eval(try std.fmt.bufPrint(&buf, "shot get {d} {d}", .{ x + 100, y }));
            var ia = std.mem.tokenizeScalar(u8, a, ' ');
            var ib = std.mem.tokenizeScalar(u8, b, ' ');
            while (ia.next()) |sa| {
                const d = try std.fmt.parseInt(i64, sa, 10) - try std.fmt.parseInt(i64, ib.next().?, 10);
                worst = @max(worst, @as(i64, @intCast(@abs(d))));
            }
        }
    }
    try t.expect(worst <= 3);
}

test "canvas: a path that is a rounded rect is one box and draws as its spans do" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The same path twice on a color: with no transform it is a box, with
    // the identity transform it is a mesh of the path filler. A third path
    // has corners that bend inward and stays a mesh.
    _ = try h.eval(
        \\canvas .c -width 300 -height 130 -background #3366aa -highlightthickness 0 -borderwidth 0
        \\pack .c
        \\set d {M 34 10 h 52 a 24 24 0 0 1 24 24 v 62 a 24 24 0 0 1 -24 24 h -52 a 24 24 0 0 1 -24 -24 v -62 a 24 24 0 0 1 24 -24 z}
        \\.c create path $d -fill white -outline {} -opacity 0.2
        \\.c create path $d -fill white -outline {} -opacity 0.2 -transform {1 0 0 1 140 0}
        \\.c create path {M 10 10 h 40 a 10 10 0 0 0 10 10 v 40 a 10 10 0 0 0 -10 10 h -40 z} -fill white -outline {} -transform {1 0 0 1 280 0}
        \\update
        \\image create photo shot
        \\.c image shot
    );
    // The kind of the quads of each path.
    var kinds: [3]std.ArrayListUnmanaged(u32) = .{ .empty, .empty, .empty };
    defer for (&kinds) |*k| k.deinit(t.allocator);
    for (h.app.render.lastFrame().scene.quads.items) |q| {
        if (q.rect[2] > 250) continue;
        const x = q.rect[0] + q.rect[2] / 2;
        try kinds[if (x < 130) 0 else if (x < 270) 1 else 2].append(t.allocator, q.kind);
    }
    const box: u32 = @backingInt(scene.Kind.box);
    const mesh: u32 = @backingInt(scene.Kind.mesh);
    try t.expectEqualSlices(u32, &.{box}, kinds[0].items);
    try t.expectEqualSlices(u32, &.{mesh}, kinds[1].items);
    try t.expectEqualSlices(u32, &.{mesh}, kinds[2].items);
    // Each pixel of the box is within 3 of the mesh, and within 12 in a
    // corner: the box covers a pixel there by its distance to the arc, and
    // the mesh by its area under the arc.
    var worst: i64 = 0;
    var worst_corner: i64 = 0;
    var y: usize = 8;
    while (y < 122) : (y += 1) {
        var x: usize = 8;
        while (x < 112) : (x += 1) {
            var buf: [64]u8 = undefined;
            // A copy: the next eval can reuse the text of a result.
            var keep: [64]u8 = undefined;
            const got = try h.eval(try std.fmt.bufPrint(&buf, "shot get {d} {d}", .{ x, y }));
            const a = keep[0..got.len];
            @memcpy(a, got);
            const b = try h.eval(try std.fmt.bufPrint(&buf, "shot get {d} {d}", .{ x + 140, y }));
            var ia = std.mem.tokenizeScalar(u8, a, ' ');
            var ib = std.mem.tokenizeScalar(u8, b, ' ');
            while (ia.next()) |sa| {
                const d = try std.fmt.parseInt(i64, sa, 10) - try std.fmt.parseInt(i64, ib.next().?, 10);
                const corner = (x < 34 or x >= 86) and (y < 34 or y >= 96);
                if (corner) {
                    worst_corner = @max(worst_corner, @as(i64, @intCast(@abs(d))));
                } else worst = @max(worst, @as(i64, @intCast(@abs(d))));
            }
        }
    }
    try t.expect(worst <= 3);
    try t.expect(worst_corner <= 12);
}

fn canvasCopy(h: *Harness, gpa: std.mem.Allocator) ![]u8 {
    const img = h.head.image(h.win).?;
    return gpa.dupe(u8, img.pixels);
}

test "canvas: a scroll inside the margin moves a node and draws what a full paint draws, within 1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -background #f4f0e8 -yscrollincrement 1; pack .c -fill both -expand 1");
    _ = try h.eval(".c paint create g -type radial -center {0.3 0.4} -radius 0.6 -stops {0 #ff0000 0.5 #00ff00 1 #0000ff}");
    var script: std.ArrayListUnmanaged(u8) = .empty;
    defer script.deinit(t.allocator);
    var i: usize = 0;
    while (i < 40) : (i += 1) {
        const y = i * 70;
        try script.print(t.allocator, ".c create rectangle 10 {d} 190 {d} -fill #{x:0>2}88cc -outline #223344 -width 2\n", .{ y + 4, y + 60, (i * 23) % 256 });
        try script.print(t.allocator, ".c create oval 200 {d} 260 {d} -fill #cc{x:0>2}44 -outline black\n", .{ y + 8, y + 56, (i * 41) % 256 });
        try script.print(t.allocator, ".c create text 20 {d} -anchor nw -text {{Card number {d}}} -fill #112233\n", .{ y + 14, i });
        try script.print(t.allocator, ".c create line 270 {d} 390 {d} -width 3 -fill #884400\n", .{ y + 10, y + 50 });
        try script.print(t.allocator, ".c create polygon 280 {d} 330 {d} 380 {d} -fill #66aa66 -smooth 1\n", .{ y + 60, y + 20, y + 62 });
        // A ramp of a paint, which a move of the node must keep on its item.
        try script.print(t.allocator, ".c create rectangle 300 {d} 395 {d} -fills {{{{paint g}}}} -outline {{}}\n", .{ y + 2, y + 66 });
    }
    _ = try h.eval(script.items);
    _ = try h.eval(".c configure -scrollregion {0 0 400 2800}; update");
    const w = h.app.find(".c").?;
    const d = @import("../canvas/canvas.zig").dataOf(w);
    const steps = [_]i32{ 1, 3, 40, 40, 100, -17, 250, -250, 299, 5, -5, 700, 40, 40, 40, -1000, 1, 2, 3, 1500, -2, 7 };
    var fast: [steps.len][]u8 = undefined;
    var at: [steps.len]i32 = undefined;
    var pos: i32 = 0;
    // The frames of the scrolls in a row, which keep their paint when the view stays in the margin.
    for (steps, 0..) |st, k| {
        pos = std.math.clamp(pos + st, 0, 2500);
        at[k] = pos;
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c yview moveto [expr {{{d}.0 / 2800}}]; update", .{pos}));
        fast[k] = try canvasCopy(&h, t.allocator);
    }
    defer for (fast) |f| t.allocator.free(f);
    // Most scrolls moved the node.
    try t.expect(d.retained.hits > 8);
    try t.expect(d.retained.paints > 2);
    // Each position again, with a paint of the items at that position.
    for (steps, 0..) |_, k| {
        var buf: [64]u8 = undefined;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c yview moveto [expr {{{d}.0 / 2800}}]; update", .{at[k]}));
        const full = h.head.image(h.win).?;
        // Within 1: a mesh point moved by whole pixels in f32 can round
        // apart from the same point painted at its place.
        try t.expectEqual(full.pixels.len, fast[k].len);
        for (full.pixels, fast[k], 0..) |a, f, px| {
            if (@abs(@as(i16, a) - f) <= 1) continue;
            std.debug.print("scroll to {d}: the frames differ at x {d} y {d}: {d} and {d}\n", .{ at[k], (px / 4) % full.width, (px / 4) / full.width, a, f });
            return error.TestExpectedEqual;
        }
    }
}

test "canvas: a kept shape that moves or changes color draws what a new paint draws" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 300x200; canvas .c -width 300 -height 200 -highlightthickness 0 -background #f4f0e8; pack .c -fill both -expand 1");
    _ = try h.eval(".c paint create g -type linear -stops {0 #ff0000 1 #0000ff}");
    _ = try h.eval(
        \\.c create polygon 20 20 120 30 90 110 30 90 -fill #336699 -outline #112233 -width 3 -smooth 1 -tags a
        \\.c create oval 150 20 230 90 -fill #cc8844 -outline #cc8844 -width 2 -tags b
        \\.c create rectangle 40 120 140 180 -fill #88aa44 -outline black -tags c
        \\.c create line 160 120 280 190 -width 5 -fill #aa2266 -tags d
        \\.c create rectangle 180 110 260 150 -fills {{paint g}} -outline {} -tags e
        \\update
    );
    const w = h.app.find(".c").?;
    const steps = [_][]const u8{
        ".c move all 3 0",
        ".c itemconfigure a -fill #ff0000",
        ".c move all 0 2; .c itemconfigure c -fill #000000 -outline #ffffff",
        ".c itemconfigure b -fill #00ff00",
        ".c itemconfigure d -fill #123456; .c move d -7 4",
        ".c move all 0.5 0",
        ".c move all -11 -6; .c itemconfigure a -outline #00ff00",
        ".c move e 9 1",
        ".c itemconfigure a -fill {}",
        ".c itemconfigure a -fill #445566",
    };
    for (steps) |st| {
        _ = try h.eval(st);
        _ = try h.eval("update");
        const fast = try canvasCopy(&h, t.allocator);
        defer t.allocator.free(fast);
        // A new paint of each item: no kept shape.
        const d = @import("../canvas/canvas.zig").dataOf(w);
        var id: u32 = 1;
        while (id <= 5) : (id += 1) if (d.store.get(id)) |it| it.freeShape(h.app.gpa);
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        _ = try h.eval("update");
        const full = h.head.image(h.win).?;
        try t.expectEqual(full.pixels.len, fast.len);
        for (full.pixels, fast, 0..) |a, f, px| {
            if (a == f) continue;
            std.debug.print("{s}: the frames differ at x {d} y {d}: {d} and {d}\n", .{ st, (px / 4) % full.width, (px / 4) / full.width, a, f });
            return error.TestExpectedEqual;
        }
    }
}

test "canvas: changes records each change of an item once, and sends one CanvasChanged at idle" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; update; set n 0; bind .c <<CanvasChanged>> {incr n}");
    // Off by default: nothing is recorded and no event comes.
    _ = try h.eval(".c create rectangle 0 0 10 10 -tags a; update");
    try t.expectEqualStrings("0", try h.eval(".c changes"));
    try t.expectEqualStrings("", try h.eval(".c changes get"));
    try t.expectEqualStrings("0", try h.eval("set n"));
    _ = try h.eval(".c changes on");
    try t.expectEqualStrings("1", try h.eval(".c changes"));
    _ = try h.eval(".c create oval 0 0 5 5 -tags b; .c move a 1 1; .c move a 2 2; .c itemconfigure b -fill red; .c raise a; .c create text 0 0 -text hi -tags t; .c insert t end x; .c create line 0 0 9 9 -tags l; .c insert l end {20 20}");
    // Queries change nothing.
    _ = try h.eval(".c coords a; .c itemconfigure b; .c itemcget b -fill; .c bbox all; .c find all; .c transform a");
    try t.expectEqualStrings("0", try h.eval("set n"));
    _ = try h.eval("update");
    try t.expectEqualStrings("1", try h.eval("set n"));
    try t.expectEqualStrings("{2 create} {1 coords} {2 config} {1 order} {3 create} {3 config} {4 create} {4 coords}", try h.eval(".c changes get"));
    try t.expectEqualStrings("", try h.eval(".c changes get"));
    _ = try h.eval(".c addtag x withtag a; .c dtag b; .c transform 2 translate 3 0; .c delete a nothing; update");
    try t.expectEqualStrings("2", try h.eval("set n"));
    try t.expectEqualStrings("{1 config} {2 config} {2 coords} {1 delete}", try h.eval(".c changes get"));
    // A failed subcommand records nothing; off empties the list.
    try t.expectEqualStrings("bad screen distance \"x\"", try h.evalError(".c move b x 0"));
    try t.expectEqualStrings("", try h.eval(".c changes get"));
    _ = try h.eval(".c move b 1 1; .c changes off; update");
    try t.expectEqualStrings("", try h.eval(".c changes get"));
    try t.expectEqualStrings("bad option \"maybe\": must be get, off, or on", try h.evalError(".c changes maybe"));
}

test "canvas: a photo wider than the image page is image quads of its tiles, with no boxes" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 100 -highlightthickness 0 -borderwidth 0 -background white
        \\pack .c
        \\set p [image create photo -width 1100 -height 30]
        \\$p put red -to 0 0 1100 30
        \\.c create image 0 0 -image $p -anchor nw
        \\update
    );
    // The tiles of 126 texels in the clip of the canvas, of the 9 of the
    // photo.
    var images: usize = 0;
    var red_boxes: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(scene.Kind.image)) images += 1;
        if (q.kind == @backingInt(scene.Kind.box) and q.fill[0] == 1 and q.fill[1] == 0 and q.fill[2] == 0) red_boxes += 1;
    }
    try t.expect(images >= 3 and images < 9);
    try t.expectEqual(@as(usize, 0), red_boxes);
}

test "canvas: a photo that the full image page cannot hold draws the same pixels, with no background between them (#2573)" {
    // With a tie, a pixel center is on the edge between two texels, and
    // each of the two is right.
    for ([_][]const u8{ "0.4", "0.76", "1", "1.12", "1.6", "3", "1.1", "1.25", "1.5" }, 0..) |zoom, k| {
        const tie = k >= 6;
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        // The largest image page holds 16 of the large photos, two in each
        // of its 8 shelves. The 24 photos fill it, so the small photo
        // draws as boxes, over a white box.
        var buf: [128]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -background white -zoom {s}", .{zoom}));
        _ = try h.eval(
            \\pack .c -fill both -expand 1
            \\for {set i 0} {$i < 24} {incr i} {
            \\    image create photo big$i -width 500 -height 510
            \\    big$i put green -to 0 0 500 510
            \\    .c create image 0 0 -image big$i -anchor nw -tags big
            \\}
            \\.c create rectangle -10 -10 1100 1100 -fill white -outline {}
            \\image create photo small -width 61 -height 47
            \\for {set y 0} {$y < 47} {incr y} {
            \\    set row {}
            \\    for {set x 0} {$x < 61} {incr x} { lappend row [format #%02x%02x40 [expr {$x / 3 * 12}] [expr {$y * 5}]] }
            \\    small put [list $row] -to 0 $y
            \\}
            \\.c create image 7 5 -image small -anchor nw
            \\update
        );
        try t.expect(!smallImage(&h));
        const boxes = try canvasCopy(&h, t.allocator);
        defer t.allocator.free(boxes);
        _ = try h.eval(".c itemconfigure big -state hidden; update");
        try t.expect(smallImage(&h));
        const page = h.head.image(h.win).?.pixels;
        var n: usize = 0;
        var i: usize = 2;
        while (i < page.len) : (i += 4) {
            if (@abs(@as(i16, page[i]) - boxes[i]) > 1) n += 1;
        }
        if (!tie) n += differ(page, boxes, 1);
        if (n > 0) {
            std.debug.print("zoom {s}: {d} pixels differ\n", .{ zoom, n });
            return error.TestExpectedEqual;
        }
    }
}

test "canvas: two photos side by side have no line between them at a zoom" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0
        \\pack .c -fill both -expand 1
        \\image create photo part -width 26 -height 26
        \\part put red -to 0 0 26 26
        \\foreach x {1 27 53 79} { .c create image $x 1 -image part -anchor nw }
    );
    for ([_][]const u8{ "0.4", "0.55", "0.76", "1.1", "1.25", "1.6" }) |zoom| {
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c configure -zoom {s}; update", .{zoom}));
        // A GPU draws the pixels whose center is in the quad, so the whole
        // pixels of one quad end where the next starts, or after it.
        var end: ?f32 = null;
        var n: usize = 0;
        for (h.app.lastScene().quads.items) |q| {
            if (q.kind != @backingInt(scene.Kind.image)) continue;
            for (q.rect) |v| try t.expectEqual(@round(v), v);
            if (end) |e| try t.expect(q.rect[0] <= e and q.rect[0] >= e - 1);
            end = q.rect[0] + q.rect[2];
            n += 1;
        }
        try t.expectEqual(@as(usize, 4), n);
    }
}

test "canvas: 24 photos at a zoom are 24 image quads, also after a zoom (#2573)" {
    // The speed of a paint is in the count of its quads: a photo that the
    // image page cannot hold is thousands of boxes.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 800x600
        \\canvas .c -highlightthickness 0 -borderwidth 0 -zoom 0.4
        \\pack .c -fill both -expand 1
        \\for {set i 0} {$i < 24} {incr i} {
        \\    image create photo p$i -width 256 -height 256
        \\    for {set y 0} {$y < 256} {incr y 8} { p$i put [format #%02x%02x40 [expr {$i * 10}] $y] -to [expr {$y / 2}] $y 256 [expr {$y + 8}] }
        \\    .c create image [expr {$i % 6 * 256}] [expr {$i / 6 * 256}] -image p$i -anchor nw
        \\}
        \\update
    );
    for ([_][]const u8{ "0.4", "0.45", "0.5" }) |zoom| {
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c configure -zoom {s}; update", .{zoom}));
        var images: usize = 0;
        const quads = h.app.lastScene().quads.items;
        for (quads) |q| {
            if (q.kind == @backingInt(scene.Kind.image)) images += 1;
        }
        try t.expectEqual(@as(usize, 24), images);
        try t.expect(quads.len < 40);
    }
    // The paints after the first one find each photo in the page.
    const r0 = h.app.atlas.images.restarts;
    _ = try h.eval(".c configure -zoom 0.4; update; .c configure -zoom 0.48; update");
    try t.expectEqual(r0, h.app.atlas.images.restarts);
}

test "canvas: ztk::draw image draws 16 photos, and counts the photos that find no room (#2574)" {
    // The line about the photos with no room is a warning: keep it off the
    // output of the tests.
    const level = t.log_level;
    t.log_level = .err;
    defer t.log_level = level;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 800x800
        \\canvas .c -highlightthickness 0 -borderwidth 0
        \\pack .c -fill both -expand 1
        \\ztk::draw create p
        \\.c create picture 0 0 -picture p
        \\proc add {from to} {
        \\    for {set i $from} {$i < $to} {incr i} {
        \\        image create photo p$i -width 256 -height 256
        \\        p$i put #ff0000 -to 0 0 256 256
        \\        ztk::draw image p p$i [expr {$i % 8 * 100}] [expr {$i / 8 * 100}] 90 90
        \\    }
        \\    update
        \\}
    );
    // The largest page holds 45 of these photos: 3 in each of 15 shelves.
    for ([_][]const u8{ "add 0 16", "add 16 45", "add 45 60" }, [_]usize{ 16, 45, 45 }, [_]u32{ 0, 0, 15 }) |script, want, left| {
        _ = try h.eval(script);
        var images: usize = 0;
        for (h.app.lastScene().quads.items) |q| {
            if (q.kind == @backingInt(scene.Kind.image)) images += 1;
        }
        try t.expectEqual(want, images);
        try t.expectEqual(left, h.app.atlas.images_dropped);
    }
}

/// True when the last frame has the photo of 61 by 47 as an image quad.
fn smallImage(h: *Harness) bool {
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(scene.Kind.image) and q.uv[2] == 61) return true;
    }
    return false;
}

// ---- The zoom of the view (ztk#1265) ----

/// The items of the zoom tests at the scale K: shapes, a stroke whose
/// width is in canvas units, a ramp, a text whose font is K times as large,
/// and a photo shown at K times its size by the zoom only.
fn zoomItems(h: *Harness, k: u32, photo: bool) !void {
    var buf: [2048]u8 = undefined;
    const script = try std.fmt.bufPrint(&buf,
        \\.c paint create g -type linear -from {{0 0}} -to {{1 0}} -stops {{0 #ff0000 1 #0000ff}}
        \\.c create rectangle {d} {d} {d} {d} -fill #3366cc -outline {{}}
        \\.c create oval {d} {d} {d} {d} -fill #cc6633 -outline {{}}
        \\.c create polygon {d} {d} {d} {d} {d} {d} -fill #66aa66 -outline {{}}
        \\.c create line {d} {d} {d} {d} -width {d} -fill #222222
        \\.c create rectangle {d} {d} {d} {d} -fills {{{{paint g}}}} -outline {{}}
        \\.c create text {d} {d} -anchor nw -text Zoom -font {{Helvetica -{d}}} -fill black
        \\
    , .{
        // The rectangle, the oval, and the polygon.
        10 * k,  10 * k,  60 * k,  40 * k,
        70 * k,  10 * k,  110 * k, 50 * k,
        10 * k,  90 * k,  60 * k,  60 * k,
        110 * k, 90 * k,
            // The line and its width.
         20 * k,  110 * k,
        120 * k, 130 * k, 3 * k,
            // The ramp, and the text with its size.
          130 * k,
        60 * k,  180 * k, 100 * k, 140 * k,
        110 * k, 12 * k,
    });
    _ = try h.eval(script);
    if (photo) {
        _ = try h.eval("image create photo zp -width 8 -height 8; zp put #cc3333 -to 0 0 4 4; zp put #3333cc -to 4 4 8 8");
        _ = try h.eval(".c create image 150 10 -anchor nw -image zp");
    }
}

/// The count of the pixels of two images that differ by more than D in a
/// channel.
fn differ(a: []const u8, b: []const u8, d: u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i + 3 < a.len) : (i += 4) {
        for (0..3) |c| {
            if (@abs(@as(i16, a[i + c]) - b[i + c]) > d) {
                n += 1;
                break;
            }
        }
    }
    return n;
}

test "canvas: a zoom of 2 draws what the items at twice their size draw" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -background white; pack .c -fill both -expand 1");
    try zoomItems(&h, 2, false);
    _ = try h.eval("update");
    const big = try canvasCopy(&h, t.allocator);
    defer t.allocator.free(big);
    _ = try h.eval(".c delete all; .c paint delete g");
    try zoomItems(&h, 1, false);
    _ = try h.eval(".c configure -zoom 2; update");
    const zoomed = h.head.image(h.win).?;
    try t.expectEqual(big.len, zoomed.pixels.len);
    // The edges of the shapes are the same; the glyphs of a run laid out
    // at the device size may sit apart by a pixel.
    const n = differ(big, zoomed.pixels, 24);
    if (n > 20) {
        std.debug.print("zoom 2: {d} pixels differ\n", .{n});
        return error.TestExpectedEqual;
    }
}

test "canvas: a photo at a zoom of 2 draws at twice its size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -background white -zoom 2; pack .c -fill both -expand 1");
    _ = try h.eval("image create photo zp -width 8 -height 8; zp put #ff0000 -to 0 0 8 8; .c create image 10 10 -anchor nw -image zp; update");
    // 16 by 16 red pixels.
    try t.expectApproxEqAbs(@as(f32, 256), redArea(&h), 1);
}

test "canvas: -zoom keeps the point at the top-left corner, and the view counts in canvas units" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -scrollregion {0 0 1000 1000} -xscrollincrement 1; pack .c; update");
    _ = try h.eval(".c xview scroll 100 units; update");
    try t.expectEqualStrings("100.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("0.1 0.5", try h.eval(".c xview"));
    _ = try h.eval(".c configure -zoom 2; update");
    try t.expectEqualStrings("2", try h.eval(".c cget -zoom"));
    try t.expectEqualStrings("100.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("150.0", try h.eval(".c canvasx 100"));
    try t.expectEqualStrings("0.1 0.3", try h.eval(".c xview"));
    // A drag of the scan moves by window pixels.
    _ = try h.eval(".c scan mark 0 0; .c scan dragto -10 0 1; update");
    try t.expectEqualStrings("105.0", try h.eval(".c canvasx 0"));
    // A bad zoom keeps the last one.
    try t.expectEqualStrings("bad zoom \"0.0\": must be from 0.015625 to 64", try h.evalError(".c configure -zoom 0"));
    // -zoom is an option of ztk: its error has no code of Tk.
    try t.expectEqualStrings("NONE", try h.eval("catch {.c configure -zoom 0} m o; dict get $o -errorcode"));
    try t.expectEqualStrings("2", try h.eval(".c cget -zoom"));
    try t.expectEqualStrings("bad zoom \"100.0\": must be from 0.015625 to 64", try h.evalError(".c configure -zoom 100"));
}

test "canvas: view bind zooms with the wheel and the pinch, and pans with a drag (ztk#1265)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0; pack .c; update");
    const wheel = "event generate .c <MouseWheel> -delta {d} -x 100 -y 100; format %.3f [.c view zoom]";
    var buf: [200]u8 = undefined;
    // Off at the start: the wheel leaves the zoom.
    try t.expectEqualStrings("-wheel 0 -pinch 0 -drag 0", try h.eval(".c view bind"));
    try t.expectEqualStrings("1.000", try h.eval(try std.fmt.bufPrint(&buf, wheel, .{120})));
    _ = try h.eval(".c view bind -wheel 1 -drag 2; .c view bind -pinch 1");
    try t.expectEqualStrings("-wheel 1 -pinch 1 -drag 2", try h.eval(".c view bind"));
    try t.expectEqualStrings(".c CanvasViewWheel CanvasViewPinch CanvasViewDrag2 Canvas . all", try h.eval("bindtags .c"));
    try t.expectEqualStrings("1.200", try h.eval(try std.fmt.bufPrint(&buf, wheel, .{120})));
    // The point under the pointer stays.
    try t.expectEqualStrings("100.0 100.0", try h.eval("lmap v [.c view map 100 100] {format %.1f $v}"));
    try t.expectEqualStrings("1.000", try h.eval(try std.fmt.bufPrint(&buf, wheel, .{-120})));
    // A very large distance stops at the limits, with no background error.
    _ = try h.eval("set err {}; interp bgerror {} {lappend ::err}");
    try t.expectEqualStrings("6.192", try h.eval(try std.fmt.bufPrint(&buf, wheel, .{4800000})));
    for (0..3) |_| _ = try h.eval(try std.fmt.bufPrint(&buf, wheel, .{4800000}));
    try t.expectEqualStrings("64.0", try h.eval(".c view zoom"));
    for (0..6) |_| _ = try h.eval(try std.fmt.bufPrint(&buf, wheel, .{-4800000}));
    try t.expectEqualStrings("0.015625", try h.eval(".c view zoom"));
    // The pinch: the scale counts from its start.
    _ = try h.eval(".c configure -zoom 1; .c view box 0 0 400 300");
    _ = try h.eval("event generate .c <<PinchBegan>> -data 1.0 -x 100 -y 100; event generate .c <<PinchMoved>> -data 1.5 -x 100 -y 100; event generate .c <<PinchMoved>> -data 2.0 -x 100 -y 100; event generate .c <<PinchEnded>> -data 2.0 -x 100 -y 100");
    try t.expectEqualStrings("2.000 100.0 100.0", try h.eval("list [format %.3f [.c view zoom]] {*}[lmap v [.c view map 100 100] {format %.1f $v}]"));
    // The drag moves the canvas with the pointer.
    _ = try h.eval("event generate .c <ButtonPress-2> -x 100 -y 100; event generate .c <B2-Motion> -x 120 -y 90; event generate .c <ButtonRelease-2> -x 120 -y 90");
    try t.expectEqualStrings("100.0 100.0", try h.eval("lmap v [.c view map 120 90] {format %.1f $v}"));
    try t.expectEqualStrings("", try h.eval("update; set err"));
    // Off again, with the tags as they were.
    _ = try h.eval(".c view bind -wheel 0 -pinch 0 -drag 0");
    try t.expectEqualStrings(".c Canvas . all", try h.eval("bindtags .c"));
    try t.expectEqualStrings("bad button \"9\": must be from 1 to 5, or 0 for no drag", try h.eval("catch {.c view bind -drag 9} e; set e"));
    try t.expectEqualStrings("bad option \"-x\": must be -wheel, -pinch, or -drag", try h.eval("catch {.c view bind -x 1} e; set e"));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.eval("catch {.c view bind -wheel maybe} e; set e"));
}

test "canvas: view bind with true fingers, where one moves and two zoom (ztk#1265)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0; pack .c; update
        \\proc at {x y} {lmap v [.c view map $x $y] {expr {round($v)}}}
        \\proc finger {what id x y} {ztk::inject . touch $what $id $x $y; update}
        \\.c view bind -pinch 1 -drag 1
    );
    // The middle stays, so its point stays.
    _ = try h.eval("finger down 0 100 100; finger down 1 200 100; finger move 0 50 100; finger move 1 250 100; finger move 0 25 100; finger move 1 275 100");
    try t.expectEqualStrings("2.5 150 100", try h.eval("list [format %.1f [.c view zoom]] {*}[at 150 100]"));
    // Two fingers that slide take the view with them.
    _ = try h.eval("for {set i 1} {$i <= 10} {incr i} {finger move 0 [expr {25 + 4 * $i}] 100; finger move 1 [expr {275 + 4 * $i}] 100}");
    try t.expectEqualStrings("2.5 150 100", try h.eval("list [format %.1f [.c view zoom]] {*}[at 190 100]"));
    // The finger that is left moves the point under it.
    _ = try h.eval("finger up 1 315 100; finger move 0 66 100; set p [at 66 100]; finger move 0 100 140; finger move 0 101 140");
    try t.expectEqualStrings("1", try h.eval("lassign $p x y; lassign [at 101 140] u v; expr {abs($x - $u) <= 1 && abs($y - $v) <= 1}"));
    _ = try h.eval("finger up 0 101 140");
    // Two canvases, each with its own pinch.
    _ = try h.eval(".c configure -zoom 1; canvas .d; .d view bind -pinch 1; event generate .c <<PinchBegan>> -x 9 -y 9; event generate .c <<PinchMoved>> -data 3.0 -x 9 -y 9; event generate .d <<PinchBegan>> -x 9 -y 9; event generate .c <<PinchMoved>> -data 3.0 -x 9 -y 9");
    try t.expectEqualStrings("3.0", try h.eval(".c view zoom"));
    // Shift and the wheel are for the scroll of the class.
    try t.expectEqualStrings("3.0", try h.eval(".c view bind -wheel 1; event generate .c <Shift-MouseWheel> -delta 120 -x 100 -y 100; .c view zoom"));
    try t.expectEqualStrings("0", try h.eval("destroy .c .d; llength [array names ::tk::Priv pinch*]"));
}

test "canvas: view zoom keeps the canvas point under the window point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0; pack .c; update");
    try t.expectEqualStrings("1.0", try h.eval(".c view zoom"));
    try t.expectEqualStrings("2.0", try h.eval(".c view zoom 2 100 100"));
    try t.expectEqualStrings("100.0 100.0", try h.eval(".c view map 100 100"));
    try t.expectEqualStrings("0.0 0.0", try h.eval(".c view unmap 50 50"));
    try t.expectEqualStrings("50.0 50.0 250.0 200.0", try h.eval(".c view box"));
    _ = try h.eval(".c view box 0 0 100 50");
    try t.expectEqualStrings("4.0", try h.eval(".c view zoom"));
    try t.expectEqualStrings("0.0 -12.5 100.0 62.5", try h.eval(".c view box"));
    _ = try h.eval(".c view center 500 500");
    try t.expectEqualStrings("500.0 500.0", try h.eval(".c view map 200 150"));
    // An item under the pointer at the zoom.
    _ = try h.eval(".c view zoom 0.25; .c view center 0 0; .c create rectangle 0 0 40 40 -fill red -tags r; set hit {}; .c bind r <Button-1> {set hit yes}; update");
    _ = try h.eval("event generate .c <Motion> -x 202 -y 152; event generate .c <Button-1> -x 202 -y 152; update");
    try t.expectEqualStrings("yes", try h.eval("set hit"));
}

test "canvas: while the zoom moves the retained paint draws scaled, near a paint at the zoom, and at rest it paints again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -background #f4f0e8 -scrollregion {0 0 2000 2000} -xscrollincrement 1; pack .c -fill both -expand 1");
    var script: std.ArrayListUnmanaged(u8) = .empty;
    defer script.deinit(t.allocator);
    for (0..30) |i| {
        const x = 100 + (i % 6) * 60;
        const y = 100 + (i / 6) * 50;
        try script.print(t.allocator, ".c create rectangle {d} {d} {d} {d} -fill #{x:0>2}88cc -outline #223344 -width 2\n", .{ x, y, x + 40, y + 30, (i * 23) % 256 });
        try script.print(t.allocator, ".c create text {d} {d} -anchor nw -text {{n{d}}} -fill #112233 -tags label\n", .{ x + 4, y + 8, i });
    }
    // The pixels compare the shapes: while the zoom moves a text scales
    // its glyph images, and at rest it has new glyphs (ztk#2385, the test
    // "a zoom that moves rasterizes no glyph until it rests").
    try script.appendSlice(t.allocator, ".c itemconfigure label -state hidden\n");
    _ = try h.eval(script.items);
    const w = h.app.find(".c").?;
    const cv = @import("../canvas/canvas.zig");
    const d = cv.dataOf(w);
    // Two paints of the same content: the second keeps its quads.
    _ = try h.eval("update; .c xview scroll 20 units; update");
    try t.expect(d.retained.valid);
    for ([_]f64{ 1.06, 1.06, 1.06, 1.0 / 1.06, 1.06 }) |f| {
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c view zoom {d} 200 150", .{f}));
        // Still moving, however long the frame takes.
        d.zoom_us = std.math.maxInt(i64) / 2;
        const scaled_before = d.retained.scaled;
        _ = try h.eval("update");
        try t.expectEqual(scaled_before + 1, d.retained.scaled);
        const fast = try canvasCopy(&h, t.allocator);
        defer t.allocator.free(fast);
        // At rest: the items paint at the zoom.
        d.zoom_us = -(1 << 60);
        const paints_before = d.retained.paints;
        cv.scrolled(w);
        _ = try h.eval("update");
        try t.expectEqual(paints_before + 1, d.retained.paints);
        const full = h.head.image(h.win).?;
        // The edges of the scaled paint are soft by up to a pixel.
        const n = differ(full.pixels, fast, 48);
        if (n > 50) {
            std.debug.print("zoom by {d}: {d} pixels differ\n", .{ f, n });
            return error.TestExpectedEqual;
        }
    }
    // Past the largest scale of a level, the items paint at the zoom.
    _ = try h.eval(".c view zoom 1.6 200 150");
    d.zoom_us = std.math.maxInt(i64) / 2;
    const paints_before = d.retained.paints;
    _ = try h.eval("update");
    try t.expectEqual(paints_before + 1, d.retained.paints);
}

// ztk#2385: while the zoom moves, a level text scales the glyph images
// that it has, and only the paint at rest rasterizes the new size.
test "canvas: a zoom that moves rasterizes no glyph until it rests" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 400x300; canvas .c -width 400 -height 300 -highlightthickness 0 -scrollregion {0 0 2000 2000}; pack .c -fill both -expand 1");
    _ = try h.eval("for {set i 0} {$i < 40} {incr i} {.c create text [expr {20 + ($i % 8) * 45}] [expr {20 + ($i / 8) * 50}] -anchor nw -text word$i}; update; .c xview scroll 1 units; update");
    const w = h.app.find(".c").?;
    const d = @import("../canvas/canvas.zig").dataOf(w);
    const before = h.app.atlas.rasterized;
    for ([_]f64{ 1.07, 1.07, 1.07, 1.07 }) |f| {
        var buf: [64]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c view zoom {d} 200 150", .{f}));
        d.zoom_us = std.math.maxInt(i64) / 2;
        _ = try h.eval("update");
    }
    try t.expectEqual(before, h.app.atlas.rasterized);
    // At rest the text paints with the glyphs of its size.
    d.zoom_us = -(1 << 60);
    @import("../canvas/canvas.zig").scrolled(w);
    _ = try h.eval("update");
    try t.expect(h.app.atlas.rasterized > before);
    // The text at rest has the pixels of a fresh paint at that zoom.
    const rest = try canvasCopy(&h, t.allocator);
    defer t.allocator.free(rest);
    d.retained.valid = false;
    @import("../canvas/canvas.zig").scrolled(w);
    _ = try h.eval("update");
    try t.expectEqual(@as(usize, 0), differ(h.head.image(h.win).?.pixels, rest, 0));
}

/// The glyph quads of the last scene of "." whose place in the glyph page
/// is no glyph of the page now: a stale place, which shows another glyph
/// or a gap.
fn staleGlyphs(h: *Harness) usize {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind != @backingInt(scene.Kind.glyph)) continue;
        var it = h.app.atlas.map.valueIterator();
        const found = while (it.next()) |g| {
            if (std.mem.eql(f32, &g.uv, &q.uv)) break true;
        } else false;
        if (!found) n += 1;
    }
    return n;
}

test "canvas: a glyph page that starts again in the paint of the retained copy does not keep stale glyphs (Q318)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // "a" in the view, and "Z" in the margin below it, which only the
    // second paint of the same content (the retained copy) draws.
    _ = try h.eval("canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; pack .c; .c create text 20 20 -anchor nw -text aaaa; .c create text 20 130 -anchor nw -text ZZZZ; update");
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
    // The page is full: the next new glyph ("Z" in the margin) starts it
    // again in the middle of the paint of the canvas, after "a".
    const Atlas = @import("../text/atlas.zig").Atlas;
    // The page forgets the glyphs of the margin, so they are new.
    var keep: std.ArrayListUnmanaged([4]f32) = .empty;
    defer keep.deinit(t.allocator);
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == @backingInt(scene.Kind.glyph) and q.rect[1] < 100) try keep.append(t.allocator, q.uv);
    }
    var drop: std.ArrayListUnmanaged(@FieldType(@TypeOf(h.app.atlas.map).KV, "key")) = .empty;
    defer drop.deinit(t.allocator);
    var it = h.app.atlas.map.iterator();
    while (it.next()) |e| {
        const used = for (keep.items) |u| {
            if (std.mem.eql(f32, &u, &e.value_ptr.uv)) break true;
        } else false;
        if (!used) try drop.append(t.allocator, e.key_ptr.*);
    }
    try t.expect(drop.items.len > 0);
    for (drop.items) |k| _ = h.app.atlas.map.remove(k);
    h.app.atlas.shelf_y = Atlas.page_size - 2;
    h.app.atlas.shelf_h = 0;
    h.app.atlas.cursor_x = 1;
    // No shelf to drop: the page starts again.
    h.app.atlas.shelves.clearRetainingCapacity();
    const e0 = h.app.atlas.epoch();
    // The next paint makes the retained copy again (as after a scroll
    // past its margin): the view and the margin, with the same content.
    @import("../canvas/canvas.zig").dataOf(h.app.find(".c").?).retained.valid = false;
    _ = try h.eval("frame .f1 -height 4; pack .f1; update");
    try t.expect(h.app.atlas.epoch() != e0);
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
    // A later frame with the same content keeps the glyphs right.
    _ = try h.eval("frame .f2 -height 4; pack .f2; update");
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
}

test "canvas: -smooth prefixes, a relief message, and tags given twice, as in Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; set id [.c create line {0 0 1 1 2 2}]");
    try t.expectEqualStrings("0 true raw raw true", try h.eval("set r [.c itemcget $id -smooth]; foreach s {yes raw r b} {.c itemconfigure $id -smooth $s; lappend r [.c itemcget $id -smooth]}; set r"));
    try t.expectEqualStrings("bad relief \"r\": must be flat, groove, raised, ridge, solid, or sunken", try h.evalError(".c configure -relief r"));
    try t.expectEqualStrings("{a b a a} b 1", try h.eval(".c itemconfigure $id -tags {a b a a}; set r [list [.c gettags $id]]; .c dtag $id a; lappend r [.c gettags $id] [llength [.c find withtag b]]"));
}

test "canvas: bulk create shares one style and one tag set, and bulk configure gives each item its value" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    try t.expectEqualStrings("1 3", try h.eval(".c bulk create rectangle {0 0 8 8 10 0 18 8 20 0 28 8} -fill red -tags {cell grid}"));
    try t.expectEqualStrings("10.0 0.0 18.0 8.0 red {cell grid} 3", try h.eval("list {*}[.c coords 2] [.c itemcget 3 -fill] [.c gettags 3] [llength [.c find withtag grid]]"));
    try t.expectEqualStrings("4 5", try h.eval(".c bulk create text {5 5 9 9} -text hi"));
    _ = try h.eval(".c bulk configure {1 3} -fill {blue green}");
    try t.expectEqualStrings("blue red green", try h.eval("lmap i {1 2 3} {.c itemcget $i -fill}"));
    // A change of one item of the group leaves the others as they were.
    _ = try h.eval(".c dtag 2 grid");
    try t.expectEqualStrings("{cell grid} cell", try h.eval("list [.c gettags 1] [.c gettags 2]"));
    try expectErrors(&h, &.{
        .{ ".c bulk create line {0 0 5 5 1}", "5 coordinates are not a whole count of items of 4" },
        .{ ".c bulk create path {M0 0 L1 1}", "bulk create does not make path items" },
        .{ ".c bulk configure {1 99} -fill {red red}", "no item with the id \"99\"" },
        .{ ".c bulk nothing", "bad option \"nothing\": must be create or configure" },
    });
}

test "canvas: history undoes and redoes steps, and a deleted item keeps its id" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c history on; .c create rectangle 0 0 10 10 -fill red -tags box; .c create oval 20 20 40 40; .c history mark A; .c move box 5 5; .c itemconfigure box -fill blue; .c raise 1; .c history mark B; .c delete 2; .c create path {M 0 0 L 5 5 Z}; .c history mark C");
    try t.expectEqualStrings("{A B C} 3", try h.eval(".c history steps"));
    try t.expectEqualStrings("{coords 1 {0.0 0.0 10.0 10.0} {5.0 5.0 15.0 15.0}} {config 1 -fill red blue} {order 1 0 2}", try h.eval(".c history get 1"));
    try t.expectEqualStrings("2 1", try h.eval(".c history undo; .c find all"));
    try t.expectEqualStrings("1 2 {0.0 0.0 10.0 10.0} red", try h.eval(".c history undo; list {*}[.c find all] [.c coords 1] [.c itemcget 1 -fill]"));
    try t.expectEqualStrings("", try h.eval(".c history undo; .c find all"));
    try t.expectEqualStrings("0", try h.eval(".c history undo"));
    try t.expectEqualStrings("1 3 box", try h.eval(".c history redo; .c history redo; .c history redo; list {*}[.c find all] [.c gettags 1]"));
    try t.expectEqualStrings("{A B x} 3", try h.eval(".c history undo; .c create line 0 0 1 1; .c history mark x; .c history steps"));
    try t.expectEqualStrings("{x y} 2", try h.eval(".c history on -limit 2; .c move 1 1 1; .c history mark y; .c history steps"));
    try t.expectEqualStrings("0 {{} 0}", try h.eval(".c history off; list [.c history] [.c history steps]"));
    // The options of ztk come back too.
    try t.expectEqualStrings("{} 1", try h.eval(".c history on; .c transform 1 translate 5 5; .c itemconfigure 1 -opacity 0.5; .c history mark t; .c history undo; list [.c itemcget 1 -transform] [.c itemcget 1 -opacity]"));
    try t.expectEqualStrings("{1 0 0 1 5 5} 0.5", try h.eval(".c history redo; list [.c itemcget 1 -transform] [.c itemcget 1 -opacity]"));
}

test "canvas: the boolean operations of paths" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc two {args} {
        \\    .c delete all
        \\    set a [.c create rectangle 0 0 10 10 -fill red -width 3 -tags {low x}]
        \\    set b [.c create rectangle 5 5 15 15 -fill blue]
        \\    return [list $a $b]
        \\}
    );
    try expectAll(&h, &.{
        // The options of the bottom item, and its tags.
        .{ "two; set u [.c path unite all]; list [.c find all] [.c type $u] [.c itemcget $u -fill] [.c itemcget $u -width] [.c gettags $u]", "3 path red 3.0 {low x}" },
        .{ ".c path data $u", "M 0 0 L 10 0 L 10 5 L 15 5 L 15 15 L 5 15 L 5 10 L 0 10 Z" },
        // The bottom item in the display order, not in the order of the IDs.
        .{ "lassign [two] a b; .c lower $b; set u [.c path subtract all -keep -fill green -tags new]; list [.c path data $u] [.c itemcget $u -fill] [.c gettags $u] [llength [.c find all]]", "{M 10 5 L 15 5 L 15 15 L 5 15 L 5 10 L 10 10 Z} green new 3" },
        .{ "two; .c path data [.c path intersect all]", "M 10 5 L 10 10 L 5 10 L 5 5 Z" },
        .{ "two; .c create rectangle 5 5 10 10; .c path data [.c path exclude all]", "M 0 0 L 10 0 L 10 5 L 15 5 L 15 15 L 5 15 L 5 10 L 0 10 Z" },
        // No area: no item.
        .{ "two; .c create text 0 0 -text x -tags t; .c create rectangle 90 90 95 95; set t [.c find withtag t]; list [.c path intersect all] [expr {[.c find all] eq $t}]", "{} 1" },
        .{ ".c path unite nosuch", "" },
        // A list of IDs, in the display order.
        .{ "lassign [two] a b; .c path data [.c path subtract [list $b $a]]", "M 0 0 L 10 0 L 10 5 L 5 5 L 5 10 L 0 10 Z" },
        // The result is in the space of the bottom item.
        .{ ".c delete all; .c create rectangle 0 0 10 10 -transform {2 0 0 2 100 0}; .c create rectangle 110 10 130 30; set u [.c path unite all]; list [.c path data $u] [.c itemcget $u -transform]", "{M 0 0 L 10 0 L 10 5 L 15 5 L 15 15 L 5 15 L 5 10 L 0 10 Z} {2 0 0 2 100 0}" },
        // The fill rule of an operand.
        .{ ".c delete all; .c create path {M 0 0 H 9 V 9 H 0 Z M 3 3 H 6 V 6 H 3 Z} -fillrule evenodd; set u [.c path unite all]; .c itemconfigure $u -fillrule nonzero -fill red; .c find overlapping 4 4 5 5", "" },
        .{ ".c delete all; .c create oval 0 0 20 20; .c create rectangle 0 10 20 20; .c path data [.c path intersect all]", "M 20 10 A 10 10 0 0 1 0 10 Z" },
        // The history and the changes.
        .{ "two; .c create rectangle 80 80 90 90 -tags top; set all [.c find all]; .c history on; .c changes on; .c changes get; set u [.c path unite [lrange $all 0 1]]; llength [.c changes get]", "3" },
        .{ ".c history mark U; .c history undo; expr {[.c find all] eq $all}", "1" },
        .{ ".c history redo; expr {[.c find all] eq [list [lindex $all 2] $u]}", "1" },
        // A failure leaves no record that a redo applies.
        .{ ".c history clear; two; .c history mark; catch {.c path unite all -fill nocolor}; .c history undo; .c history redo; llength [.c find all]", "2" },
        // An item with one point stays, and `changes` does not name it.
        .{ ".c delete all; set p [.c create polygon 5 5]; .c create rectangle 0 0 10 10; .c changes get; set u [.c path unite all]; list [expr {[.c find all] eq [list $p $u]}] [llength [.c changes get]]", "1 2" },
        // The color of a line fills the new item, with no outline.
        .{ ".c delete all; .c create line 0 0 10 0 10 10 -fill red -width 3; set u [.c path unite all]; list [.c itemcget $u -fill] [.c itemcget $u -outline]", "red {}" },
        // The compute limit stops the work and keeps the items.
        .{ "two; list [catch {ztk::limit -compute 10 {.c path unite all}} e] [string match *limit* $e] [llength [.c find all]]", "1 1 2" },
        // An item that is too small for the others stays.
        .{ ".c delete all; .c create path {M 0 0 h 1 v 1 h -1 z}; .c create path {M 1e9 0 h 10 v 10 h -10 z}; list [catch {.c path unite all} e] $e [llength [.c find all]]", "1 {can't unite the items: an item is too small next to the others} 2" },
        // A bottom item with no inverse of its transform.
        .{ "two; .c itemconfigure low -transform {1 0 0 0 0 0}; list [catch {.c path unite all} e] $e [llength [.c find all]]", "1 {can't unite the items: the transform of the bottom item has no inverse} 2" },
        // An error changes no item.
        .{ ".c history off; two; catch {.c path unite all -fill nocolor}; llength [.c find all]", "2" },
    });
    try expectErrors(&h, &.{
        .{ ".c path unite", "wrong # args: should be \".c path data|exclude|flatten|fromtext|intersect|outline|point|reverse|subtract|unite tagOrId ?arg ...?\"" },
        .{ ".c path unite all -d {M 0 0 L 9 9}", "option \"-d\" is not allowed: the operation gives the path data" },
        .{ ".c path unite all -fill", "value for \"-fill\" missing" },
        .{ ".c path unite all -nosuch 1", "unknown option \"-nosuch\"" },
    });
}

test "canvas: path fromtext makes the glyph outlines of a text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create text 20 20 -text \"Hi\\nyo\" -anchor nw -font {TkDefaultFont 20} -fill red; .c create rectangle 0 0 5 5; .c create text 0 0 -text x -fill {}");
    try t.expectEqualStrings("4", try h.eval(".c path fromtext all"));
    try t.expectEqualStrings("path red {}", try h.eval("list [.c type 4] [.c itemcget 4 -fill] [.c itemcget 4 -outline]"));
    // The ink is inside the box of the layout, to 1 unit of the rounding.
    try t.expectEqualStrings("1", try h.eval("lassign [.c bbox 1] a b c d; lassign [.c bbox 4] e f g k; expr {$e >= $a - 1 && $f >= $b && $g <= $c + 1 && $k <= $d + 1 && $k - $f > 20}"));
    try t.expectEqualStrings("wrong # args: should be \".c path fromtext tagOrId\"", try h.evalError(".c path fromtext 1 2"));
}

test "canvas: pick follows the true shape, the transform, the state, and the halo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -closeenough 0; .c create rectangle 10 10 50 50 -fill red; .c create oval 30 30 70 70; .c create rectangle 0 0 20 20 -state hidden -fill red; .c create rectangle 0 0 15 15 -state disabled -fill red; .c create line 0 100 100 100 -width 4 -transform {1 0 0 1 0 50}");
    // An empty oval is hit near its outline only.
    try t.expectEqualStrings("1", try h.eval(".c pick 40 40"));
    try t.expectEqualStrings("2 1", try h.eval(".c pick 50 30 -all"));
    try t.expectEqualStrings("1", try h.eval(".c pick 12 12 -all"));
    try t.expectEqualStrings("4 3 1", try h.eval(".c pick 12 12 -all -hidden -locked"));
    try t.expectEqualStrings("5", try h.eval(".c pick 50 152"));
    try t.expectEqualStrings("", try h.eval(".c pick 50 100"));
    try t.expectEqualStrings("", try h.eval(".c pick 50 156 -halo 3"));
    try t.expectEqualStrings("5", try h.eval(".c pick 50 156 -halo 5"));
    try t.expectEqualStrings("bad option \"-under\": must be -all, -group, -halo, -hidden, or -locked", try h.evalError(".c pick 1 2 -under"));
}

test "canvas: pdf keeps the alpha of the stops of a gradient as a soft mask (ztk#2404)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 300
        \\.c paint create soft -type radial -center {0.5 0.5} -radius 0.5 -stops {0 #ffffffff 1 #ffffff00}
        \\.c paint create hard -type radial -center {0.5 0.5} -radius 0.5 -stops {0 #ffffff 1 #000000}
        \\.c create oval 50 50 250 250 -outline {} -fills {{paint soft}} -tags o
    );
    try t.expect(std.mem.indexOf(u8, try h.eval(".c pdf -x 0 -y 0 -width 300 -height 300"), "/SMask") != null);
    _ = try h.eval(".c itemconfigure o -fills {{paint hard}}");
    try t.expect(std.mem.indexOf(u8, try h.eval(".c pdf -x 0 -y 0 -width 300 -height 300"), "/SMask") == null);
}

test "canvas: pdf writes bold and italic text as the canvas shows it (ztk#2507)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; proc fonts {args} {.c delete all; foreach f $args {.c create text 10 10 -font [list Helvetica -20 {*}$f] -text Bold}; set p [.c pdf -x 0 -y 0 -width 100 -height 40]; llength [regexp -all -inline {/FontFile2} $p]}; proc body {f} {fonts $f; .c pdf -x 0 -y 0 -width 100 -height 40}");
    // Each weight is a font of its own, one time in the file.
    try t.expectEqualStrings("1 1 2", try h.eval("list [fonts {} {}] [fonts bold bold] [fonts {} bold]"));
    // An italic is the upright font with a shear.
    try t.expectEqualStrings("1 1", try h.eval("list [fonts {} italic] [expr {[body {}] ne [body italic]}]"));
}

test "canvas: the box and find have the tip of a miter and the layers of -strokes (ztk#2486)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 260; pack .c; proc tip {args} {.c delete all; set p [.c create path {M 90 250 L 100 170 L 110 250} -fill {} -outline black -width 12 {*}$args]; set l [.c create line 90 250 100 170 110 250 -width 12 -joinstyle miter {*}$args]; list [.c bbox $p] [expr {[.c bbox $p] eq [.c bbox $l]}] [llength [.c find overlapping 100 126 100 126]]}");
    // The box of a path is that of a line with its points.
    try t.expectEqualStrings("{77 121 123 263} 1 2", try h.eval("tip"));
    try t.expectEqualStrings("{77 157 123 263} 1 0", try h.eval("tip -miterlimit 2"));
    try t.expectEqualStrings("{77 121 123 263} 1 2", try h.eval("tip -miterlimit 40"));
    // A layer needs no -outline, in each type.
    try t.expectEqualStrings("1 1 1 1 1 1", try h.eval(
        \\lmap {t c} {rectangle {20 20 60 60} oval {20 20 60 60} polygon {20 20 60 20 60 60} path {{M 20 20 L 60 20 L 60 60 Z}} arc {20 20 60 60} line {20 20 60 20}} {
        \\    set i [.c create $t {*}$c -fill {}]
        \\    catch {.c itemconfigure $i -outline {}}
        \\    .c itemconfigure $i -strokes {{paint red width 10}}
        \\    expr {$i in [.c find overlapping 38 16 42 17]}
        \\}
    ));
    // Without the layer, the box is the old one. On Windows it has one more
    // pixel on each side, as in Tk there.
    try t.expectEqualStrings("{15 15 65 65} 1", try h.eval("set i [.c create rectangle 20 20 60 60 -fill red -outline {}]; set old [.c bbox $i]; .c itemconfigure $i -strokes {{paint red width 10}}; set b [.c bbox $i]; .c itemconfigure $i -strokes {}; list $b [expr {[.c bbox $i] eq $old}]"));
}

test "canvas: pdf writes a page of vectors in the area" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 10 10 30 20 -fill red -outline blue -width 2; .c create arc 40 0 60 20 -start 0 -extent 90");
    const out = try h.eval(".c pdf -x 0 -y 0 -width 80 -height 40");
    try t.expect(std.mem.startsWith(u8, out, "%PDF-"));
    // The page is 0.75 point for each unit.
    try t.expect(std.mem.indexOf(u8, out, "/MediaBox [0 0 60 30]") != null);
    try t.expectEqualStrings("bad option \"-dpi\": must be -artboard, -file, -height, -width, -x, or -y", try h.evalError(".c pdf -dpi 2"));
    try t.expectEqualStrings("the area is empty", try h.evalError("canvas .e; .e pdf"));
}

test "canvas: svg import makes path items with the styles and the transforms" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    const doc = "<svg width='40' height='20' viewBox='0 0 20 10'><g transform='translate(1 1)' stroke='blue'><circle cx='3' cy='3' r='2' fill='red' opacity='.5'/></g><polygon points='10,0 14,0 12,4' fill-rule='evenodd'/><text>x</text></svg>";
    try t.expectEqualStrings("1 2 3", try h.eval(".c svg import {" ++ doc ++ "} -tags art"));
    try t.expectEqualStrings("#ff0000", try h.eval(".c itemcget 1 -fill"));
    try t.expectEqualStrings("0.5 {2.0 0.0 0.0 2.0 2.0 2.0} art", try h.eval("list [.c itemcget 1 -opacity] [.c itemcget 1 -transform] [.c gettags 1]"));
    try t.expectEqualStrings("#0000ff", try h.eval(".c itemcget 1 -outline"));
    try t.expectEqualStrings("evenodd {M 10 0 L 14 0 L 12 4 Z}", try h.eval("list [.c itemcget 2 -fillrule] [.c itemcget 2 -d]"));
    try t.expectEqualStrings("the data is not an SVG document", try h.evalError(".c svg import {<p/>}"));
    try t.expectEqualStrings("bad option \"-at\": must be -tags", try h.evalError(".c svg import {<svg/>} -at 1"));
}

test "canvas: svg import makes text items and image items" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; image create photo dot -width 2 -height 4; dot put red -to 0 0 2 4");
    _ = try h.eval(
        \\set png [binary encode base64 [dot data -format png]]
        \\set doc "<svg width='100' height='50'>
        \\ <text x='10' y='40' font-family='Helvetica' font-size='20' font-weight='bold' fill='#00ff00' text-anchor='end'>a &lt;
        \\  <tspan>b</tspan></text>
        \\ <image x='5' y='6' width='8' height='8' href='data:image/png;base64,$png'/></svg>"
    );
    try t.expectEqualStrings("1 2", try h.eval(".c svg import $doc"));
    try t.expectEqualStrings("{a < b} se #00ff00 {Helvetica -20 bold}", try h.eval("list [.c itemcget 1 -text] [.c itemcget 1 -anchor] [.c itemcget 1 -fill] [.c itemcget 1 -font]"));
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.c itemcget 1 -transform] 5] == 40 + [font metrics {Helvetica -20 bold} -descent]}"));
    try t.expectEqualStrings("2 4 {4.0 0.0 0.0 2.0 5.0 6.0}", try h.eval("set p [.c itemcget 2 -image]; list [image width $p] [image height $p] [.c itemcget 2 -transform]"));
    try t.expectEqualStrings("the data of an image of the SVG document is not a picture", try h.evalError(".c svg import {<svg><image width='1' height='1' href='data:image/png;base64,AAAA'/></svg>}"));
}

test "canvas: svg import makes a paint of each gradient that a shape uses" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c paint create svg1");
    const doc = "<svg width='100' height='50'><defs><linearGradient id='a' x2='0' y2='1'><stop offset='0' stop-color='red'/><stop offset='1' stop-color='blue'/></linearGradient><radialGradient id='r' gradientUnits='userSpaceOnUse' cx='5' cy='5' r='5' spreadMethod='repeat'><stop offset='.5' stop-color='#0f0'/></radialGradient><linearGradient id='unused'/></defs><rect width='10' height='10' fill='url(#a)' stroke='url(#r)' stroke-width='3' fill-opacity='.5'/><circle r='4' fill='url(#a)'/></svg>";
    try t.expectEqualStrings("1 2", try h.eval(".c svg import {" ++ doc ++ "}"));
    try t.expectEqualStrings("svg1 svg2 svg3", try h.eval(".c paint names"));
    try t.expectEqualStrings("linear {0.0 0.0} {0.0 1.0} {0.0 #ff0000 1.0 #0000ff} item pad", try h.eval("lmap o {-type -from -to -stops -units -spread} {.c paint cget svg2 $o}"));
    try t.expectEqualStrings("radial {5.0 5.0} 5.0 {5.0 5.0} {0.5 #00ff00} canvas repeat", try h.eval("lmap o {-type -center -radius -focus -stops -units -spread} {.c paint cget svg3 $o}"));
    try t.expectEqualStrings("{{paint svg2 opacity 0.5}} {{paint svg3 width 3.0 opacity 1.0 cap butt join miter}} {{paint svg2 opacity 1.0}}", try h.eval("list [.c itemcget 1 -fills] [.c itemcget 1 -strokes] [.c itemcget 2 -fills]"));
}

test "canvas: svg import leaves out an image of a file with no file capability" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expect(h.it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0);
    _ = try h.eval("canvas .c");
    try t.expectEqualStrings("1", try h.eval(".c svg import {<svg><image href='/etc/hostname' width='1' height='1'/><rect width='1' height='1'/></svg>}"));
}

test "canvas: svg import puts the items of a layer of Inkscape in a canvas layer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c layer create top");
    const doc = "<svg width='10' height='10'><rect width='1' height='1'/><g inkscape:groupmode='layer' inkscape:label='Sky'><rect width='1' height='1'/></g><g inkscape:groupmode='layer' inkscape:label='top'><circle r='1'/></g></svg>";
    try t.expectEqualStrings("1 2 3", try h.eval(".c svg import {" ++ doc ++ "}"));
    try t.expectEqualStrings("{default top Sky} top {top Sky top}", try h.eval("list [.c layer names] [.c layer current] [lmap i {1 2 3} {.c layer of $i}]"));
}

test "canvas: svg and pdf write the layers of -fills and -strokes, gradients, and the fill rule" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c paint create sky -type linear -from {0 0} -to {1 0} -stops {0 red 1 blue}; .c paint create sun -type radial -stops {0 white 1 green}; .c create rectangle 10 10 50 30 -fills {{paint sky}} -outline {}; .c create oval 60 0 80 20 -fills {{paint sun opacity 0.5}} -outline {}; .c create path {M0 40 L9 40 L9 49 Z} -fill red -fillrule nonzero -outline {}; .c create line 0 60 50 60 -strokes {{paint #00aa00 width 6} {paint black width 2}}");
    const svg = try h.eval(".c svg -x 0 -y 0 -width 100 -height 100");
    // The box of the item maps the units of the paint.
    try t.expect(std.mem.indexOf(u8, svg, "<linearGradient id=\"g0\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" y1=\"0\" x2=\"1\" y2=\"0\" gradientTransform=\"matrix(40 0 0 20 10 10)\"><stop offset=\"0\" stop-color=\"#ff0000\"/><stop offset=\"1\" stop-color=\"#0000ff\"/></linearGradient>") != null);
    try t.expect(std.mem.indexOf(u8, svg, "fill=\"url(#g0)\"") != null);
    try t.expect(std.mem.indexOf(u8, svg, "<radialGradient id=\"g1\"") != null);
    try t.expect(std.mem.indexOf(u8, svg, "fill=\"url(#g1)\" fill-opacity=\"0.5\"") != null);
    // A nonzero path has no fill-rule attribute: nonzero is the default of SVG.
    try t.expect(std.mem.indexOf(u8, svg, "<path d=\"M0 40 L9 40 L9 49 Z\" fill=\"#ff0000\"/>") != null);
    try t.expect(std.mem.indexOf(u8, svg, "stroke=\"#00aa00\" stroke-width=\"6\"") != null);
    try t.expect(std.mem.indexOf(u8, svg, "stroke=\"#000000\" stroke-width=\"2\"") != null);
    const pdf = try h.eval(".c pdf -x 0 -y 0 -width 100 -height 100");
    try t.expect(std.mem.startsWith(u8, pdf, "%PDF-"));
}

test "canvas: snap to corners, crossings, base lines, and a moving box" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 10 10 50 50; .c create line 0 30 100 30; .c create text 100 100 -text Hello -anchor nw; .c create polygon 150 10 190 10 170 50");
    try t.expectEqualStrings("50.0 10.0 corner", try h.eval("set d [.c snap 49 12]; list [dict get $d x] [dict get $d y] [dict get $d kind]"));
    try t.expectEqualStrings("10.0 30.0 crossing", try h.eval("set d [.c snap 11 32 -targets crossing]; list [dict get $d x] [dict get $d y] [dict get $d kind]"));
    try t.expectEqualStrings("170.0 10.0 4", try h.eval("set d [.c snap 170 11 -targets midpoint]; list [dict get $d x] [dict get $d y] [dict get $d item]"));
    try t.expectEqualStrings("baseline 3", try h.eval("set d [.c snap 120 115 -targets baseline]; list [dict get $d kind] [dict get $d item]"));
    try t.expectEqualStrings("2.0 2.0", try h.eval("set d [.c snap 0 0 -box {48 48 58 58} -exclude 4]; list [dict get $d dx] [dict get $d dy]"));
    try t.expectEqualStrings("", try h.eval(".c snap 250 150"));
    // The radius is in window pixels: a zoom of 2 halves it in canvas units.
    try t.expectEqualStrings("{} corner", try h.eval(".c configure -zoom 2; list [.c snap 46 12 -targets corner] [dict get [.c snap 48 12 -targets corner] kind]"));
}

test "ztk::canvas: selection, move, scale by a handle, marquee, and the history" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -closeenough 0; .c create rectangle 10 10 50 50 -fill red; .c create oval 100 10 140 50 -fill blue; .c create rectangle 200 100 240 140 -fill green; .c history on; set n 0; ztk::canvas select .c -command {apply {{w} {incr ::n}}}");
    // The events of the bind tag, in window points (no scroll, no zoom).
    try t.expectEqualStrings("1 9 1", try h.eval("ztk::canvas event .c press 20 20 0; ztk::canvas event .c release 20 20 0; list [ztk::canvas selection .c] [llength [.c find withtag ztk::handle]] $n"));
    try t.expectEqualStrings("1 2", try h.eval("ztk::canvas event .c press 120 30 1; ztk::canvas event .c release 120 30 1; ztk::canvas selection .c"));
    try t.expectEqualStrings("30.0 20.0 70.0 60.0 Move", try h.eval("foreach {e x y} {press 20 20 motion 30 25 motion 40 30 release 40 30} {ztk::canvas event .c $e $x $y 0}; list {*}[.c coords 1] [lindex [.c history steps] 0]"));
    // The handle at the bottom right scales about the top left.
    try t.expectEqualStrings("29 19 201 81", try h.eval("foreach {e x y} {press 161 61 motion 201 81 release 201 81} {ztk::canvas event .c $e $x $y 0}; .c bbox selected"));
    try t.expectEqualStrings("3 0", try h.eval("foreach {e x y} {press 290 190 motion 150 90 release 150 90} {ztk::canvas event .c $e $x $y 0}; list [ztk::canvas selection .c] [llength [.c find withtag ztk::marquee]]"));
    // An undo keeps the selection, and the handles follow.
    try t.expectEqualStrings("10.0 10.0 50.0 50.0 3 195 95 246 146", try h.eval(".c history undo; .c history undo; list {*}[.c coords 1] [ztk::canvas selection .c] {*}[.c bbox ztk::handle]"));
    try t.expectEqualStrings("{Move Scale} 0", try h.eval(".c history steps"));
    try t.expectEqualStrings(".c Canvas . all 0", try h.eval("ztk::canvas select .c off; list {*}[bindtags .c] [llength [.c find withtag ztk::handle]]"));
}

test "canvas: the grid of snap ranks after the items and the smart guides" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -grid 10; .c create rectangle 100 100 140 140");
    try t.expectEqualStrings("40.0 50.0 grid {}", try h.eval("set d [.c snap 37 52]; list [dict get $d x] [dict get $d y] [dict get $d kind] [dict get $d item]"));
    try t.expectEqualStrings("corner", try h.eval("dict get [.c snap 101 99] kind"));
    // An edge guide on y, and the grid on x.
    try t.expectEqualStrings("x 60.0 y 140.0 kind edge", try h.eval("set d [.c snap 63 141 -smart edge]; list x [dict get $d x] y [dict get $d y] kind [dict get $d kind]"));
    // A box moves its nearest point onto the grid.
    try t.expectEqualStrings("-3.0 2.0", try h.eval("set d [.c snap 37 52 -box {33 48 53 68}]; list [dict get $d dx] [dict get $d dy]"));
    try t.expectEqualStrings("35.0 45.0", try h.eval(".c configure -grid {10 20 5 5}; set d [.c snap 37 52 -targets grid]; list [dict get $d x] [dict get $d y]"));
    try t.expectEqualStrings("1 10 20 5 5", try h.eval("list [catch {.c configure -grid {1 x}}] {*}[.c cget -grid]"));
    try t.expectEqualStrings("", try h.eval(".c configure -grid {}; .c snap 37 52"));
}

test "ztk::canvas: the round handle turns the selection, and groups select together" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -closeenough 0; .c create rectangle 100 100 140 140 -fill red -tags g:1; .c create rectangle 150 100 190 140 -fill blue -tags g:1; .c create rectangle 20 20 40 40 -fill green; .c history on; ztk::canvas select .c -rotate 1 -groups g:*");
    try t.expectEqualStrings("1 2 1", try h.eval("ztk::canvas event .c press 120 120 0; ztk::canvas event .c release 120 120 0; list {*}[ztk::canvas selection .c] [llength [.c find withtag ztk::handler]]"));
    // The knob is 20 pixels above the box (100 to 190); a drag from it to
    // the right of the center (145, 120) turns by 90 degrees.
    try t.expectEqualStrings("0 1 -1 0 265 -25 Rotate", try h.eval("foreach {e x y} {press 145 80 motion 245 120 release 245 120} {ztk::canvas event .c $e $x $y 0}; list {*}[.c transform 1] [lindex [.c history steps] 0 end]"));
    // With Shift (state 1), the angle goes in steps of 15 degrees.
    try t.expectEqualStrings("15", try h.eval(".c history undo; ztk::canvas selection .c set {1 2}; foreach {e x y s} {press 145 80 0 motion 155 80 1 release 155 80 0} {ztk::canvas event .c $e $x $y $s}; expr {round(atan2([lindex [.c transform 1] 1], [lindex [.c transform 1] 0]) * 180 / acos(-1))}"));
    // Shift on a member takes its group away; the marquee takes it whole.
    try t.expectEqualStrings("", try h.eval("ztk::canvas event .c press 170 120 1; ztk::canvas event .c release 170 120 1; ztk::canvas selection .c"));
    try t.expectEqualStrings("1 2", try h.eval(".c history undo; foreach {e x y} {press 95 95 motion 145 145 release 145 145} {ztk::canvas event .c $e $x $y 0}; ztk::canvas selection .c"));
}

test "canvas: history undoes and redoes the layers, the order, and an import" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc st {} {set r {}; foreach l [.c layer names] {lappend r $l [.c layer configure $l] [.c layer items $l]}; return $r}
        \\proc go args {
        \\    catch {destroy .c}; canvas .c; foreach {i t} {1 a 2 a 3 b 4 b 5 a} {.c create rectangle $i $i 9 9 -tags $t}
        \\    .c layer create A; .c layer create B; .c layer set {1 || 2} A; .c layer current default; .c history on
        \\    set s0 [st]; foreach x $args {.c {*}$x}; .c history mark; set s1 [st]
        \\    set r [.c history undo]; append r [expr {[st] eq $s0}] [.c history redo] [expr {[st] eq $s1}] [expr {$s0 ne $s1}]
        \\}
    );
    for ([_][]const u8{
        "{layer move A below default}",
        "{layer set b B} {layer rename B C}",
        "{layer create D -below A -visible 0} {create oval 1 1 5 5}",
        "{layer delete A}",
        "{layer delete default -into B}",
        "{layer configure A -visible 0 -locked 1}",
        "{layer current A} {create oval 1 1 5 5} {layer current B}",
        "{layer set 3 B}",
        "{raise 2 5} {layer set 3 B}",
        "{delete 4} {layer set 3 B}",
        "{raise 1 4}",
        "{raise a}",
        "{lower b} {delete 1 5}",
        "{raise 3} {raise 4} {lower 5}",
        "{bulk create rectangle {10 10 90 90 5 5 20 20}}",
        "{svg import {<svg xmlns:inkscape=\"http://www.inkscape.org/namespaces/inkscape\"><g inkscape:groupmode=\"layer\" inkscape:label=\"I\"><rect width=\"5\" height=\"5\"/></g></svg>}}",
        "{path outline 3}",
    }) |words| {
        var buf: [512]u8 = undefined;
        const got = try h.eval(try std.fmt.bufPrint(&buf, "go {s}", .{words}));
        if (!std.mem.eql(u8, got, "11111")) {
            std.debug.print("{s}: {s}\n", .{ words, got });
            return error.TestUnexpectedResult;
        }
    }
    // The current layer alone is no step.
    try t.expectEqualStrings("0 {{} 0}", try h.eval("catch {destroy .c}; canvas .c; .c layer create A; .c history on; .c layer current default; .c history mark; list [.c history undo] [.c history steps]"));
    try t.expectEqualStrings("{layers {default {-locked 0 -space canvas -visible 1}} {default {-locked 0 -space canvas -visible 1} N {-locked 0 -space canvas -visible 1}}} {layer 1 default N}", try h.eval("destroy .c; canvas .c; .c create line 0 0 1 1; .c history on; .c layer create N; .c layer set 1 N; .c history mark; .c history get 0"));
    try t.expectEqualStrings("{1 create} {1 layer}", try h.eval("destroy .c; canvas .c; .c changes on; .c svg import {<svg><rect width=\"5\" height=\"5\"/></svg>}; .c layer create N; .c layer set 1 N; .c changes get"));
    // An option that is not set stays so: its color follows the theme.
    try t.expectEqualStrings("1 1", try h.eval(
        \\destroy .c; canvas .c -width 60 -height 60; pack .c; .c create rectangle 5 5 40 40; update; set a [ztk::snapshot .c -format png]
        \\.c history on; .c itemconfigure 1 -outline red; .c history mark; .c delete 1; .c history mark; .c history undo; .c history undo; update
        \\set b [ztk::snapshot .c -format png]; .c history redo; .c history redo; .c history undo; .c history undo; update
        \\list [expr {$a eq $b}] [expr {$a eq [ztk::snapshot .c -format png]}]
    ));
}

test "canvas: random edits with layers, undone and redone" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Each program walks its steps back and forth, and compares each item,
    // each layer, and the order with the state after the step.
    _ = try h.eval(
        \\expr {srand(2535)}
        \\proc R n {expr {int(rand() * $n)}}
        \\proc pick l {lindex $l [R [llength $l]]}
        \\proc st {} {
        \\    set r {}
        \\    foreach l [.c layer names] {lappend r $l [.c layer configure $l] [.c layer items $l]}
        \\    foreach i [.c find all] {lappend r $i [.c type $i] [.c coords $i] [.c gettags $i] [.c itemcget $i -fill]}
        \\    return $r
        \\}
        \\proc sel {} {set a [.c find all]; if {[R 3] == 0 || $a eq ""} {return [pick {t1 t2 all none}]}; pick $a}
        \\proc op {} {
        \\    set L [.c layer names]
        \\    switch [R 19] {
        \\        0 - 1 - 2 {.c create [pick {rectangle oval}] [R 90] [R 90] [R 90] [R 90] -fill [pick {red green}] -tags [pick {t1 t2}]}
        \\        3 {.c delete [sel] [sel]} 4 {.c raise [sel]} 5 {.c lower [sel]} 6 {.c raise [sel] [sel]} 7 {.c lower [sel] [sel]}
        \\        8 {.c move [sel] 3 4} 9 {.c itemconfigure [sel] -fill blue}
        \\        10 {.c layer create L[R 9] {*}[pick [list {} [list -above [pick $L]] [list -below [pick $L] -visible 0]]]}
        \\        11 {.c layer delete [pick $L]} 12 {.c layer delete [pick $L] -into [pick $L]}
        \\        13 {.c layer move [pick $L] [pick {above below}] [pick $L]} 14 {.c layer rename [pick $L] L[R 9]}
        \\        15 {.c layer configure [pick $L] [pick {-visible -locked}] [R 2]} 16 - 17 {.c layer set [sel] [pick $L]}
        \\        18 {.c layer current [pick $L]}
        \\    }
        \\}
        \\proc program {} {
        \\    canvas .c; for {set i [R 7]} {$i > 0} {incr i -1} {catch op}
        \\    .c history on; set S [list [st]]; set at 0
        \\    for {set i 0} {$i < 20} {incr i} {
        \\        if {[R 5] == 0} {
        \\            for {set k [R 6]} {$k >= 0} {incr k -1} {
        \\                set d [pick {undo redo}]; set to [expr {$d eq "undo" ? $at - 1 : $at + 1}]
        \\                if {[.c history $d]} {set at $to}
        \\                if {[st] ne [lindex $S $at]} {error "$d to $at: want [lindex $S $at], got [st]"}
        \\            }
        \\            continue
        \\        }
        \\        set was [.c history steps]; for {set k [R 4]} {$k >= 0} {incr k -1} {catch op}; .c history mark
        \\        if {[.c history steps] ne $was} {
        \\            set S [lrange $S 0 $at]; lappend S [st]; incr at
        \\        } elseif {[st] ne [lindex $S $at]} {error "no step: want [lindex $S $at], got [st]"}
        \\    }
        \\    destroy .c; return $at
        \\}
    );
    for (0..40) |_| _ = try h.eval("program");
}

test "canvas: history quiet keeps the marks of an editor out of the steps" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c history on; set n 0; bind .c <<CanvasChanged>> {incr n}; .c changes on");
    try t.expectEqualStrings("3", try h.eval(".c history quiet {.c create line 0 0 10 10; .c create line 5 5 9 9; expr {1 + 2}}"));
    try t.expectEqualStrings("{{} 0} 0", try h.eval("update; list [.c history steps] $n"));
    try t.expectEqualStrings("{Draw 1}", try h.eval(".c create rectangle 0 0 10 10; .c history mark Draw; list [.c history steps]"));
}

test "ztk::canvas: select from a namespace with its own bind" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The tool runs its Tcl with global names, so a proc of the caller's
    // namespace with the name of a command of Tk is not called.
    _ = try h.eval("canvas .c; namespace eval app { proc bind {args} { error no } }; proc app::go {} { ztk::canvas select .c -groups g:*; ztk::canvas select .c off }; app::go");
    try t.expectEqualStrings(".c Canvas . all", try h.eval("bindtags .c"));
}

test "canvas: svg writes the items as vectors in the area" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 10 10 30 20 -fill red -outline blue -width 2; .c create line 0 0 5 0 -dash {4 2}; .c create text 5 5 -text {a<b} -state hidden");
    const out = try h.eval(".c svg -x 0 -y 0 -width 40 -height 30");
    try t.expect(std.mem.indexOf(u8, out, "width=\"40\" height=\"30\"") != null);
    try t.expect(std.mem.indexOf(u8, out, "<path d=\"M10 10 L30 10 L30 20 L10 20 Z\" fill=\"#ff0000\"") != null);
    try t.expect(std.mem.indexOf(u8, out, "stroke=\"#0000ff\" stroke-width=\"2\"") != null);
    try t.expect(std.mem.indexOf(u8, out, "stroke-dasharray=\"4 2\"") != null);
    // A hidden item is left out.
    try t.expect(std.mem.indexOf(u8, out, "<text") == null);
    try t.expectEqualStrings("bad option \"-dpi\": must be -artboard, -height, -width, -x, or -y", try h.evalError(".c svg -dpi 2"));
}

test "canvas: the text indices and messages of Tk 9.1 in Tcl 9.1 mode (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create text 0 0 -tag test -text abcdefghijklmno -anchor nw");
    try std.testing.expectEqualStrings("bad index \"\"", try h.eval("catch {.c index test {}} m; set m"));
    try std.testing.expectEqualStrings("bad anchor position \"xyz\": must be n, ne, e, se, s, sw, w, nw, or center", try h.eval("catch {.c itemconfigure test -anchor xyz} m; set m"));
    try h.it.setTclVersion(.v9_1);
    // The expected texts are from canvText.test 1.2, 1.13, and 14.1 of Tk 9.1.
    try std.testing.expectEqualStrings("0 10 15 14 5", try h.eval("list [.c index test {}] [.c index test 10] [.c index test 100] [.c index test end-1] [.c index test 2+3]"));
    try std.testing.expectEqualStrings("bad anchor \"xyz\": must be n, ne, e, se, s, sw, w, nw, or center", try h.eval("catch {.c itemconfigure test -anchor xyz} m; set m"));
    try std.testing.expectEqualStrings("bad index \"xyz\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"", try h.eval("catch {.c itemconfigure test -underline xyz} m; set m"));
}

test "canvas: a scroll region that fits stays at its edge in Tcl 9.1 mode (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // As canvas.test 32.1 of Tk 9.1 (bug 2148529).
    _ = try h.eval("canvas .c -width 200 -height 200 -scrollregion {0 0 50 50} -highlightthickness 0; pack .c; update");
    try std.testing.expectEqualStrings("0.0", try h.eval("set res {}; foreach cmd {{xview scroll -1 units} {xview scroll -5 pages} {xview moveto -0.5} {yview scroll -1 units} {yview moveto -0.5}} {.c {*}$cmd; update; lappend res [.c canvasx 0] [.c canvasy 0]}; lsort -unique $res"));
}

test "canvas: a click on text from right to left gives the character under it (ztk#2390)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 60
        \\pack .c
        \\.c create text 10 10 -anchor nw -text "שלום עולם" -tags t
        \\update
        \\set b [.c bbox t]
        \\proc at {f} {
        \\    set b [.c bbox t]
        \\    .c index t @[expr {int([lindex $b 0] + ([lindex $b 2] - [lindex $b 0]) * $f)}],[expr {([lindex $b 1] + [lindex $b 3]) / 2}]
        \\}
    );
    // The first character is at the right: a click at the left gives a
    // late index, and the indices fall from left to right.
    const got = try h.eval("list [at 0.05] [at 0.5] [at 0.95]");
    var it = std.mem.splitScalar(u8, got, ' ');
    const a = try std.fmt.parseInt(i32, it.next().?, 10);
    const m = try std.fmt.parseInt(i32, it.next().?, 10);
    const z = try std.fmt.parseInt(i32, it.next().?, 10);
    try t.expect(a >= 7 and a <= 8);
    try t.expect(a > m and m > z);
    try t.expectEqual(@as(i32, 0), z);
    // Text from left to right keeps the index of the character under the point.
    _ = try h.eval(".c dchars t 0 end; .c insert t 0 abcdef");
    const l = try h.eval("list [at 0.05] [at 0.95]");
    try t.expectEqualStrings("0 5", l);
}

test "canvas: a selection across a run from right to left draws a box for each piece (ztk#2390)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 300 -height 60 -selectbackground #ff0000; pack .c; .c create text 10 10 -anchor nw -text {abc שלום} -tags t; .c select from t 2; .c select to t 4");
    try h.update();
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (q.kind == 0 and q.fill[0] == 1 and q.fill[1] == 0 and q.fill[2] == 0 and q.fill[3] == 1) n += 1;
    }
    try t.expectEqual(@as(usize, 2), n);
}

test "canvas: a window item out of view takes its new size and gets <Configure> (ztk#2395)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -height 200; pack .c; frame .c.f
        \\.c create window 0 0 -window .c.f -anchor nw
        \\for {set i 0} {$i < 60} {incr i} { grid [label .c.f.l$i -text "line $i"] -row $i }
        \\update
        \\.c configure -scrollregion [list 0 0 200 [winfo reqheight .c.f]]
        \\.c yview moveto 1; update
        \\set n 0
        \\bind .c.f <Configure> {incr n}
        \\for {set i 20} {$i < 60} {incr i} { grid forget .c.f.l$i }
        \\update
    );
    try t.expectEqualStrings("1 0 1", try h.eval("list [expr {[winfo height .c.f] == [winfo reqheight .c.f]}] [winfo ismapped .c.f] [expr {$n > 0}]"));
}

test "canvas: the bbox of a new window item has the size that its window asks for (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("25 25 50 50", try h.eval(
        \\pack [canvas .c]
        \\.c create window 50 50 -window [frame .c.f -width 25 -height 25] -anchor se
        \\.c bbox all
    ));
}

test "canvas: the bbox of a polygon has its width and its miter points, as wish 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The boxes that wish 9.1.0 gives for the same items.
    try t.expectEqualStrings("47 47 78 78 48 48 77 77 46 48 104 62", try h.eval(
        \\canvas .c
        \\.c create polygon 50 50 75 50 75 75 50 75 -outline black -width 4 -tags a
        \\.c create polygon 50 50 75 50 75 75 50 75 -outline black -width 2 -tags b
        \\.c create polygon 50 50 100 50 75 60 -outline black -joinstyle miter -tags c
        \\concat [.c bbox a] [.c bbox b] [.c bbox c]
    ));
}

test "canvas: with Tcl 9.1 a polygon has an outline by default, as Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("canvas .c; .c create polygon 0 0 10 0 5 10 -tags p");
    try t.expectEqualStrings("#000000", try h.eval(".c itemcget p -outline"));
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval(".c create polygon 0 0 10 0 5 10 -tags q");
    try t.expectEqualStrings("", try h.eval(".c itemcget q -outline"));
}

test "canvas: with Tcl 9.1 the bbox of an arc counts each point at its nearest pixel (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("canvas .c; .c create arc 50 125 75 150 -start 45 -extent 90");
    try t.expectEqualStrings("52 123 73 140", try h.eval(".c bbox all"));
}

test "canvas: -height of an arc turns into coords, -start, and -extent at Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("canvas .c; .c create arc 0 0 100 0 -height 50 -tags a");
    try t.expectEqualStrings("0.0 -50.0 100.0 50.0", try h.eval(".c coords a"));
    try t.expectEqualStrings("180.0 -180.0 0.0", try h.eval("list [.c itemcget a -start] [.c itemcget a -extent] [.c itemcget a -height]"));
}

// ztk#2387: -height of an arc of Tk 9.1, with the answers of wish 9.1.
test "canvas: the -height of an arc of Tcl 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("canvas .c; .c create arc 100 200 300 200 -height -50 -tags b");
    try t.expectEqualStrings("75.0 0.0 325.0 250.0", try h.eval(".c coords b"));
    try t.expectEqualStrings("217 106", try h.eval("lmap o {-start -extent} {expr {round([.c itemcget b $o])}}"));
    // The chord is the points of the create, as in wish 9.1: a move, a
    // scale, or an earlier -height does not change it, and `coords` sets it.
    _ = try h.eval("proc r t {lmap v [concat [.c coords $t] [.c itemcget $t -start] [.c itemcget $t -extent]] {expr {round($v)}}}");
    _ = try h.eval(".c itemconfigure b -height 100");
    try t.expectEqualStrings("100 100 300 300 180 -180", try h.eval("r b"));
    _ = try h.eval(".c itemconfigure b -height 40");
    try t.expectEqualStrings("55 160 345 450 134 -87", try h.eval("r b"));
    _ = try h.eval(".c coords b 0 0 100 100; .c itemconfigure b -height 10");
    try t.expectEqualStrings("-378 -32 132 478 61 -32", try h.eval("r b"));
    _ = try h.eval(".c create arc 100 200 300 200 -height -50 -tags m; .c move m 10 10; .c scale m 0 0 2 2; .c itemconfigure m -height 100");
    try t.expectEqualStrings("100 100 300 300 180 -180", try h.eval("r m"));
    _ = try h.eval(".c create arc 0 0 100 100 -tags n; .c itemconfigure n -height 10; .c itemconfigure n -height 20");
    try t.expectEqualStrings("-166 -4 104 266 77 -63", try h.eval("r n"));
    try t.expectEqualStrings("0.0", try h.eval(".c itemcget b -height"));
    try t.expectEqualStrings("-height {} {} {} 0.0", try h.eval(".c itemconfigure b -height"));
    try t.expectEqualStrings("-height", try h.eval("lindex [lsearch -inline -index 0 [.c itemconfigure b] -height] 0"));
    try t.expectEqualStrings("expected floating-point number but got \"x\"", try h.evalError(".c create arc 0 0 9 9 -height x"));
    // The angles read as doubles.
    _ = try h.eval(".c create arc 10 10 50 50 -tags p");
    try t.expectEqualStrings("0.0 90.0", try h.eval("list [.c itemcget p -start] [.c itemcget p -extent]"));
}

test "canvas: itemconfigure with the values that the item has changes nothing, and still checks the rest" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; set a [.c create rectangle 0 0 9 9 -fill #102030 -width 2]; set b [.c create rectangle 0 0 9 9 -fill #102030 -width 2]");
    const canvas = @import("../canvas/canvas.zig");
    const w = h.app.find(".c").?;
    const args = struct {
        fn unchanged(ht: *Harness, wt: anytype, pairs: []const ztcl.Value) !bool {
            var it = canvas.dataOf(wt).order.iterator();
            return @import("../canvas/create.zig").unchanged(wt, &ht.it, it.next().?, pairs);
        }
    }.unchanged;
    try std.testing.expect(try args(&h, w, &.{ .{ .str = "-fill" }, .{ .str = "#102030" } }));
    try std.testing.expect(!try args(&h, w, &.{ .{ .str = "-fill" }, .{ .str = "#102031" } }));
    try std.testing.expect(!try args(&h, w, &.{ .{ .str = "-fill" }, .{ .str = "#102030" }, .{ .str = "-tags" }, .{ .str = "x" } }));
    try std.testing.expect(!try args(&h, w, &.{.{ .str = "-fill" }}));
    try expectAll(&h, &.{.{ ".c itemconfigure $a -fill #102030 -tags x; format {%s %s} [.c itemcget $a -fill] [.c gettags $a]", "#102030 x" }});
    try expectAll(&h, &.{.{ ".c itemconfigure $a -fill #ff0000; format {%s %s} [.c itemcget $a -fill] [.c itemcget $b -fill]", "#ff0000 #102030" }});
    try expectAll(&h, &.{.{ "catch {.c itemconfigure $a -fill #ff0000 -width zz} m; set m", "bad screen distance \"zz\"" }});
}

test "canvas: the subcommand errors of wish (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    const cases = [_][2][]const u8{
        .{ ".c find {}", "1 {ambiguous search command \"\": must be above, all, below, closest, enclosed, overlapping, or withtag} {TCL LOOKUP INDEX {search command} {}}" },
        .{ ".c select x", "1 {bad select option \"x\": must be adjust, clear, from, item, or to} {TCL LOOKUP INDEX {select option} x}" },
        .{ ".c xview x", "1 {unknown option \"x\": must be moveto or scroll} {TCL LOOKUP INDEX option x}" },
        .{ ".c canvasx {}", "1 {bad screen distance \"\"} {TK VALUE PIXELS}" },
        .{ ".c canvasx 99999999999999999999", "0 -2147483648.0" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
    try h.it.setTclVersion(.v9_1);
    try std.testing.expectEqualStrings("1 {wrong # args: should be \".c yview moveto|scroll args\"} {TCL WRONGARGS}", try h.eval(try std.fmt.bufPrint(&buf, run, .{".c yview {}"})));
}

test "canvas: a shelf of the glyph page that no paint uses goes for a new glyph, with no stale glyph (ztk#2385)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The glyphs of a label fill a shelf; the label goes, and the canvas
    // then needs a new glyph in a full page.
    const a = h.app.atlas;
    _ = try h.eval("label .l -text Hello -font {Helvetica 18}; pack .l; update");
    // The glyphs of the canvas go in a shelf of their own.
    a.shelf_y += a.shelf_h + 1;
    a.shelf_h = 0;
    a.cursor_x = 1;
    _ = try h.eval("canvas .c -width 200 -height 100 -highlightthickness 0 -bd 0; pack .c; .c create text 20 20 -anchor nw -text aaaa; update");
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
    try t.expect(a.shelves.items.len >= 2);
    // Each shelf is old and full, and no space is left at the bottom.
    for (a.shelves.items) |*sh| {
        sh.used = 0;
        sh.x = @import("../text/atlas.zig").Atlas.page_size;
    }
    a.shelf_y = @import("../text/atlas.zig").Atlas.page_size - 2;
    a.shelf_h = 0;
    a.cursor_x = 1;
    const ev0 = a.evictions;
    const r0 = a.restarts -% a.evictions;
    _ = try h.eval("destroy .l; .c create text 20 50 -anchor nw -text nnnn; update");
    try t.expect(a.evictions > ev0);
    // A shelf went, not the page.
    try t.expectEqual(r0, a.restarts -% a.evictions);
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
    _ = try h.eval("frame .f2 -height 4; pack .f2; update");
    try t.expectEqual(@as(usize, 0), staleGlyphs(&h));
}

test "canvas: find enclosed tests the points of a polygon, with half of its outline (ztk#692)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\.c create polygon 0 0 10 0 5 10
        \\.c create polygon 0 0 10 0 5 10 -outline red
        \\.c create polygon 0 0 10 0 5 10 -outline red -width 4
        \\.c create polygon 1 1 10 1 5 10 -smooth 1
    );
    try t.expectEqualStrings("1 4", try h.eval(".c find enclosed 0 0 55 35"));
    try t.expectEqualStrings("1 2 4", try h.eval(".c find enclosed -1 -1 55 35"));
    try t.expectEqualStrings("1 2 3 4", try h.eval(".c find enclosed -2 -2 55 35"));
    try t.expectEqualStrings("4", try h.eval(".c find enclosed 0 0 9 9"));
}

test "canvas: bind of an item id that does not exist is an error, as in wish 8.6 (ztk#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval("canvas .c; .c create line 0 0 1 1");
    const run = "list [catch {{.c bind {s}}} r] $r [expr {{[catch {{.c bind {s}}}] ? $::errorCode : {{}}}}]";
    var buf: [256]u8 = undefined;
    const cases = [_][2][]const u8{
        .{ "999", "1 {item \"999\" doesn't exist} {TK LOOKUP CANVAS_ITEM 999}" },
        .{ "999 <1>", "1 {item \"999\" doesn't exist} {TK LOOKUP CANVAS_ITEM 999}" },
        .{ "999 <1> x", "1 {item \"999\" doesn't exist} {TK LOOKUP CANVAS_ITEM 999}" },
        .{ "99999999999999999999", "1 {item \"99999999999999999999\" doesn't exist} {TK LOOKUP CANVAS_ITEM 99999999999999999999}" },
        .{ "1 <1> x", "0 {} {}" },
        .{ "foo <1> x", "0 {} {}" },
        .{ "999x", "0 {} {}" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{ c[0], c[0] })));
}

// ztk#1242: an image, a bitmap, and a text item paint under -transform.
fn redBoxes(h: *Harness) [4]f32 {
    var bb: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
    for (h.app.lastScene().quads.items) |q| {
        if (!(q.fill[0] > 0.9 and q.fill[1] < 0.1 and q.fill[2] < 0.1 and q.fill[3] > 0.9)) continue;
        bb = .{ @min(bb[0], q.rect[0]), @min(bb[1], q.rect[1]), @max(bb[2], q.rect[0] + q.rect[2]), @max(bb[3], q.rect[1] + q.rect[3]) };
    }
    return bb;
}

test "canvas: an image item under a transform paints its pixels mapped" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A red photo of 10 by 10 at (20, 20), scaled by 2 about the origin:
    // its pixels cover (40, 40) to (60, 60) of the canvas, in a window at
    // the origin of the test screen.
    _ = try h.eval(
        \\image create photo red -width 10 -height 10
        \\red put red -to 0 0 10 10
        \\canvas .c -width 100 -height 100 -highlightthickness 0 -borderwidth 0 -background white
        \\pack .c
        \\.c create image 20 20 -image red -anchor nw -transform {2 0 0 2 0 0}
        \\update
    );
    const bb = redBoxes(&h);
    // The edge pixels sample half the photo, so they are not full red.
    try t.expect(bb[0] >= 40 and bb[0] <= 42 and bb[2] >= 58 and bb[2] <= 60);
    try t.expect(bb[1] >= 40 and bb[1] <= 42 and bb[3] >= 58 and bb[3] <= 60);
    try t.expectEqualStrings("40 40 60 60", try h.eval(".c bbox 1"));
    // A bitmap under a transform paints its set bits mapped, as quads of
    // boxes, and no image quad.
    _ = try h.eval(".c delete all; .c create bitmap 50 50 -bitmap gray50 -foreground red -transform {1 0 0 1 10 0}; update");
    var img: usize = 0;
    for (h.app.lastScene().quads.items) |q| if (q.kind == @backingInt(@import("../scene.zig").Kind.image)) {
        img += 1;
    };
    try t.expectEqual(@as(usize, 0), img);
    const bb2 = redBoxes(&h);
    try t.expect(bb2[2] > bb2[0]);
}

test "canvas: a text item under a transform paints its glyphs mapped" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -borderwidth 0 -background white
        \\pack .c
        \\.c create text 20 20 -text MMMM -anchor nw -fill red
        \\update
    );
    const level = redBoxes(&h);
    try t.expect(level[2] > level[0]);
    // Moved by (60, 80): the glyphs move with it.
    _ = try h.eval(".c itemconfigure 1 -transform {1 0 0 1 60 80}; update");
    const moved = redBoxes(&h);
    try t.expect(@abs((moved[0] - level[0]) - 60) <= 1);
    try t.expect(@abs((moved[1] - level[1]) - 80) <= 1);
    // Scaled by 2 about the origin: the glyphs cover about twice the width.
    _ = try h.eval(".c itemconfigure 1 -transform {2 0 0 2 0 0}; update");
    const wide = redBoxes(&h);
    const lw = level[2] - level[0];
    try t.expect(wide[2] - wide[0] > 1.8 * lw and wide[2] - wide[0] < 2.2 * lw);
}

/// The bounds of the quads with a fill, in logical pixels: x0, y0, x1, y1.
/// Only the quads that start at `below` or lower count.
fn fillBounds(h: *Harness, fill: [3]f32, below: f32, scale: f32) [4]f32 {
    var b: [4]f32 = .{ 1e9, 1e9, -1e9, -1e9 };
    for (h.app.lastScene().quads.items) |q| {
        if (q.fill[3] <= 0 or q.fill[0] != fill[0] or q.fill[1] != fill[1] or q.fill[2] != fill[2]) continue;
        const r: [4]f32 = .{ q.rect[0] / scale, q.rect[1] / scale, (q.rect[0] + q.rect[2]) / scale, (q.rect[1] + q.rect[3]) / scale };
        if (r[1] < below) continue;
        b = .{ @min(b[0], r[0]), @min(b[1], r[1]), @max(b[2], r[2]), @max(b[3], r[3]) };
    }
    return b;
}

test "canvas: an image and a bitmap with -transform keep their place at each scale and scroll (ztk#2543)" {
    // A blue square of 16 by 16 with its top left at (60, 40), and the box
    // that each transform gives, in canvas points.
    const cases = [_]struct { t: []const u8, box: [4]f32 }{
        .{ .t = "1 0 0 1 0 0", .box = .{ 60, 40, 76, 56 } },
        .{ .t = "1 0 0 1 20 -10", .box = .{ 80, 30, 96, 46 } },
        .{ .t = "0.5 0 0 0.5 30 20", .box = .{ 60, 40, 68, 48 } },
        .{ .t = "2 0 0 2 -60 -40", .box = .{ 60, 40, 92, 72 } },
        .{ .t = "0 1 -1 0 116 -20", .box = .{ 60, 40, 76, 56 } },
    };
    for ([_][]const u8{ "image -image p", "bitmap -bitmap gray50 -foreground #0000ff -background #0000ff" }) |item| {
        for ([_]f32{ 1, 1.5, 2 }) |scale| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            h.head.setScale(h.win, scale);
            var buf: [256]u8 = undefined;
            // The canvas is not at the corner of the window.
            _ = try h.eval(
                \\image create photo p -width 16 -height 16
                \\p put #0000ff -to 0 0 16 16
                \\canvas .c -width 150 -height 120 -highlightthickness 0 -borderwidth 0 -background white -scrollregion {0 0 400 400} -xscrollincrement 1 -yscrollincrement 1
                \\place .c -x 7 -y 11
            );
            var words = std.mem.splitScalar(u8, item, ' ');
            const kind = words.first();
            _ = try h.eval(try std.fmt.bufPrint(&buf, ".c create {s} 60 40 -anchor nw {s}", .{ kind, words.rest() }));
            for ([_][2]f32{ .{ 0, 0 }, .{ 20, 10 } }) |scroll| {
                _ = try h.eval(try std.fmt.bufPrint(&buf, ".c xview moveto 0; .c yview moveto 0; .c xview scroll {d} units; .c yview scroll {d} units", .{ scroll[0], scroll[1] }));
                for (cases) |k| {
                    _ = try h.eval(try std.fmt.bufPrint(&buf, ".c itemconfigure 1 -transform {{{s}}}; update", .{k.t}));
                    const got = fillBounds(&h, .{ 0, 0, 1 }, 0, scale);
                    for (0..4) |i| {
                        const want = k.box[i] + (if (i % 2 == 0) 7 - scroll[0] else 11 - scroll[1]);
                        if (@abs(got[i] - want) <= 1.01) continue;
                        std.debug.print("{s} at the scale {d}, scrolled by {d} {d}, -transform {{{s}}}: the box is {any}, and side {d} must be {d}\n", .{ kind, scale, scroll[0], scroll[1], k.t, got, i, want });
                        return error.WrongPlace;
                    }
                }
            }
        }
    }
}

test "canvas: the selection, the caret, -underline, and -justify of a text item keep their place at each scale (ztk#2482)" {
    // Upright, and under a transform that moves the item (`turnedText`).
    for ([_][]const u8{ "", "1 0 0 1 3 0" }) |xf| {
        var first: [4][4]f32 = undefined;
        for ([_]f32{ 1, 1.5, 2 }) |scale| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            h.head.setScale(h.win, scale);
            var buf: [64]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set xf {{{s}}}", .{xf}));
            _ = try h.eval(
                \\canvas .c -width 200 -height 200 -highlightthickness 0 -borderwidth 0 -background white -selectbackground #00ff00 -insertbackground #ff00ff -insertwidth 2
                \\pack .c
                \\.c create text 20 20 -anchor nw -fill red -text "Hello wide world" -underline 6 -transform $xf
                \\.c create text 20 60 -anchor nw -fill blue -justify right -text "a wide line\nab" -transform $xf
                \\.c select from 1 6; .c select to 1 9
                \\.c focus 1; focus -force .c; .c icursor 1 11
                \\update
            );
            // No character of the red text goes below its base line, so
            // only the underline is there. The second blue line is "ab".
            const under = try std.fmt.parseFloat(f32, try h.eval("expr {20.5 + [font metrics TkDefaultFont -ascent]}"));
            const second = try std.fmt.parseFloat(f32, try h.eval("expr {60.0 + [font metrics TkDefaultFont -linespace]}"));
            const got: [4][4]f32 = .{
                fillBounds(&h, .{ 0, 1, 0 }, 0, scale),
                fillBounds(&h, .{ 1, 0, 1 }, 0, scale),
                fillBounds(&h, .{ 1, 0, 0 }, under, scale),
                fillBounds(&h, .{ 0, 0, 1 }, second, scale),
            };
            if (scale == 1) first = got;
            for (got, first, 0..) |g, f, what| {
                if (g[2] <= g[0]) {
                    std.debug.print("part {d} is not in the scene at the scale {d} with -transform {{{s}}}\n", .{ what, scale, xf });
                    return error.NoQuad;
                }
                for ([_]usize{ 0, 2 }) |k| try t.expectApproxEqAbs(f[k], g[k], 1.01);
            }
            try t.expect(got[2][2] - got[2][0] < 0.5 * (got[0][2] - got[0][0]));
            // The boxes hold the characters that `index` finds at their place.
            // `index @x,y` does not follow -transform.
            if (xf.len > 0) continue;
            const mid = "expr {{[.c index 1 @{d},30]}}";
            var b2: [64]u8 = undefined;
            try t.expectEqualStrings("6", try h.eval(try std.fmt.bufPrint(&b2, mid, .{got[0][0] + 1.5})));
            try t.expectEqualStrings("9", try h.eval(try std.fmt.bufPrint(&b2, mid, .{got[0][2] - 2})));
            try t.expectEqualStrings("11", try h.eval(try std.fmt.bufPrint(&b2, mid, .{got[1][2] + 1})));
        }
    }
}

test "canvas: a path keeps its own segments when a command reads it after coords (ztk#2491)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create path {M 0 0 L 10 0 L 10 10 Z}");
    // Each reader sees a new count of points first, then the path changes
    // once more and frees what the reader left.
    for ([_][]const u8{ ".c path data 1", ".c itemcget 1 -d", ".c snap 1 1", ".c bbox 1", ".c find closest 3 3", ".c svg", "string length [.c pdf]", ".c path reverse 1" }) |read| {
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c coords 1 0 0 5 5 9 9 3 3; {s}", .{read}));
        try t.expectEqualStrings("M 0 0 L 5 5", try h.eval(".c coords 1 0 0 5 5; .c path data 1"));
        try t.expectEqualStrings("M 1 1 L 2 2 L 3 0", try h.eval(".c coords 1 1 1 2 2 3 0; update; .c itemcget 1 -d"));
    }
    _ = try h.eval(".c delete 1");
}

test "canvas: path reverse takes a path with a close at any place" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create path {M 0 0}");
    try expectAll(&h, &.{
        .{ ".c itemconfigure 1 -d {M 0 0 Z Z}; .c path reverse 1; .c path data 1", "M 0 0 Z" },
        .{ ".c itemconfigure 1 -d {M 0 0 Z L 1 1}; .c path reverse 1; .c path data 1", "M 0 0 Z M 1 1 L 0 0" },
        .{ ".c coords 1", "0.0 0.0 1.0 1.0 0.0 0.0" },
        .{ ".c itemconfigure 1 -d {M 5 5 h 9 v 9 z l -3 0 l 0 -3 z}; .c path reverse 1; .c path data 1", "M 14 14 L 14 5 L 5 5 Z M 2 2 L 2 5 L 5 5 Z" },
    });
}

test "canvas fault: a paint with an empty -stops makes no stop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; pack .c; .c paint create p -stops {}; .c paint cget p -stops", "" },
        .{ ".c create rectangle 0 0 50 50 -fills {{paint p}} -strokes {{paint p width 2}}; update; .c paint configure p -stops {0 red 1 blue}; update; .c paint configure p -stops {}; update; .c paint cget p -stops", "" },
        .{ "expr {[string length [.c svg]] > 0}", "1" },
    });
}

test "canvas fault: a window that another window item takes leaves its old item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The values of wish 8.6.16.
    try expectAll(&h, &.{
        .{ "canvas .a; canvas .b; pack .a .b; button .x; .a create window 5 5 -window .x -tags w; .b create window 5 5 -window .x; update; list [.a itemcget w -window] [.b itemcget 1 -window]", "{} .x" },
        .{ ".b create window 9 9 -window .x -tags z; list [.b itemcget 1 -window] [.b itemcget z -window]", "{} .x" },
        .{ ".b itemconfigure z -window .x; .b itemcget z -window", ".x" },
        .{ ".b delete 1; update; list [winfo manager .x] [winfo ismapped .x]", "canvas 1" },
        .{ ".a itemconfigure w -window .x; .b delete z; update; list [winfo manager .x] [winfo ismapped .x]", "canvas 1" },
        .{ ".b create window 5 5 -window .x; destroy .x; update; for {set k 0} {$k < 50} {incr k} {frame .f$k}; .a create window 9 9; .b create window 9 9; update; list [.a itemcget w -window] [.b find all]", "{} {3 4}" },
    });
}

test "canvas fault: the -command of the editor turns the editor off or destroys the canvas" {
    for ([_][]const u8{ "ztk::canvas select .c off", "destroy .c", "ztk::canvas select .c -command {} -tag other" }) |body| {
        for ([_][]const u8{
            "ztk::canvas event .c press 20 20 0",
            "ztk::canvas event .c press 20 20 0; ztk::canvas event .c release 20 20 0",
            "ztk::canvas selection .c set 1",
            ".c addtag selected all; ztk::canvas event .c press 200 200 0; ztk::canvas event .c release 200 200 0",
            ".c addtag selected all; ztk::canvas event .c press 20 20 1",
            "ztk::canvas event .c press 200 200 0; ztk::canvas event .c release 5 5 0",
            ".c addtag selected all; ztk::canvas event .c press 20 20 0; ztk::canvas event .c motion 40 40 0; ztk::canvas event .c release 40 40 0",
        }) |act| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            var buf: [400]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set n 0; canvas .c; pack .c; .c create rectangle 0 0 50 50 -fill red; proc cb w {{incr ::n; {s}}}; update; ztk::canvas select .c -command cb", .{body}));
            // Not `h.eval`: it prints an error, and some are expected here.
            _ = h.it.eval(act) catch |e| {
                // A second event finds no canvas.
                if (!std.mem.startsWith(u8, body, "destroy")) return e;
                try t.expectEqualStrings("bad window path name \".c\"", try h.it.str(h.it.result));
            };
            try t.expectEqualStrings("1", try h.eval("set n"));
            try t.expectEqualStrings("0", try h.eval("expr {[winfo exists .c] ? [llength [.c find withtag ztk::marquee]] : 0}"));
            try h.update();
        }
    }
}

test "canvas fault: a trace turns the editor off during an undo, a redo, or a drag" {
    for ([_][]const u8{
        "ztk::canvas select .c off",
        "ztk::canvas select .c -tag q$::n; .c addtag q$::n all",
        "ztk::canvas select .c off; ztk::canvas select .c -tag q$::n; .c addtag q$::n all",
    }) |body| {
        for ([_][]const u8{
            ".c history undo",
            ".c history undo; .c history redo",
            "ztk::canvas event .c press 20 20 0; ztk::canvas event .c motion 40 40 0; ztk::canvas event .c release 40 40 0",
        }) |act| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            _ = try h.eval(
                \\canvas .c; pack .c; update
                \\for {set k 0} {$k < 10} {incr k} {.c create rectangle $k 0 50 50 -fill red}
                \\ztk::canvas select .c -tag sel; .c addtag sel all
                \\.c history on; .c itemconfigure all -fill blue; .c history mark
            );
            var buf: [400]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set in 0; set n 0; proc cb args {{if {{$::in}} return; set ::in 1; incr ::n; {s}; set ::in 0}}; trace add execution .c enter cb", .{body}));
            _ = try h.eval(act);
            _ = try h.eval("trace remove execution .c enter cb");
            try t.expectEqualStrings("1", try h.eval("expr {$n > 0}"));
            try h.update();
        }
    }
}

test "canvas fault: a trace ends or replaces the drag of an item during the drag" {
    for ([_][]const u8{
        "ztk::canvas drag .c off",
        "ztk::canvas drag .c box",
        "ztk::canvas drag .c off; ztk::canvas drag .c box -snap {-radius 9}",
        "ztk::canvas select .c -tag q$::n",
    }) |body| for ([_][]const u8{ "", "ztk::canvas select .c -tag box;" }) |first| {
        for ([_][]const u8{
            "ztk::canvas event .c dragpress 20 20 0; ztk::canvas event .c dragmotion 40 40 0; ztk::canvas event .c dragrelease 40 40 0",
            "ztk::canvas drag .c off",
            "ztk::canvas drag .c other",
        }) |act| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            var buf: [600]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, "canvas .c -highlightthickness 0; pack .c; .c create rectangle 0 0 50 50 -fill red -tags box; .c create rectangle 90 90 99 99; {s} ztk::canvas drag .c box -snap {{-radius 5}}; update; event generate .c <Motion> -x 20 -y 20", .{first}));
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set in 0; set n 0; proc cb args {{if {{$::in}} return; set ::in 1; incr ::n; {s}; set ::in 0}}; trace add execution .c enter cb", .{body}));
            _ = try h.eval(act);
            _ = try h.eval("trace remove execution .c enter cb");
            try t.expectEqualStrings("1", try h.eval("expr {$n > 0}"));
            try h.update();
        }
    };
}

test "canvas fault: a Leave binding deletes the item that the pointer enters" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc run {script} {
        \\    catch {destroy .c}; set ::log {}
        \\    canvas .c -highlightthickness 0; pack .c
        \\    .c create rect 0 0 50 50 -fill red -tags a; .c create rect 60 0 100 50 -fill red -tags b; .c create rect 55 0 110 55 -fill blue -tags u; .c lower u
        \\    .c bind a <Leave> "lappend log leave-a; $script"
        \\    foreach t {b u} {.c bind $t <Enter> "lappend log enter-$t"; .c bind $t <Motion> "lappend log motion-$t"; .c bind $t <Leave> "lappend log leave-$t"}
        \\    update
        \\    foreach x {20 80 82} {event generate .c <Motion> -x $x -y 20; if {[winfo exists .c]} {lappend ::log [.c find withtag current]}}
        \\    return $::log
        \\}
    );
    // The logs of wish 8.6.16.
    try expectAll(&h, &.{
        .{ "run {}", "1 leave-a enter-b motion-b 2 motion-b 2" },
        .{ "run {.c delete b}", "1 leave-a {} enter-u motion-u 3" },
        .{ "run {.c delete a}", "1 leave-a enter-b motion-b 2 motion-b 2" },
        .{ "run {.c delete all}", "1 leave-a {} {}" },
        .{ "run {.c delete b; .c create rect 60 0 100 50 -fill green -tags b}", "1 leave-a {} enter-b motion-b 4" },
        .{ "run {.c move b 500 0}", "1 leave-a enter-b motion-b 2 leave-b enter-u motion-u 3" },
        .{ "run {.c delete b}; .c create rect 200 200 210 210 -tags n; .c gettags n", "n" },
    });
    _ = h.it.eval("run {destroy .c}") catch {}; // not `h.eval`, which prints the error
    try t.expectEqualStrings("1 leave-a", try h.eval("set log"));
}

test "canvas fault: a trace on open deletes the items that get a bitmap file" {
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(t.io, .{ .sub_path = "dot.xbm", .data = "#define dot_width 10\n#define dot_height 3\nstatic char dot_bits[] = {\n 0xff, 0x03, 0x01, 0x02, 0xff, 0x03};\n" });
    for ([_][]const u8{ ".c delete all; for {set k 0} {$k < 40} {incr k} {.c create line 0 0 $k $k 3 $k -tags t$k -fill red}", "destroy .c" }) |body| {
        for ([_][]const u8{
            ".c itemconfigure $i -bitmap @$dir/dot.xbm -tags zz",
            ".c itemconfigure all -bitmap @$dir/dot.xbm -tags zz",
            ".c bulk configure [list $i 2] -bitmap [list @$dir/dot.xbm error]",
            ".c create bitmap 5 5 -bitmap @$dir/dot.xbm -tags new",
            ".c create rectangle 1 2 3 4 -fill red -stipple @$dir/dot.xbm -tags new",
            ".c bulk create bitmap {1 2 3 4} -bitmap @$dir/dot.xbm -tags new",
        }) |act| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            try h.it.allow(@backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels));
            try ztcl.fsroot.setHost(&h.it);
            _ = try h.it.setVar("dir", .{ .str = try tmp.dir.realPathFileAlloc(t.io, ".", h.it.alloc()) });
            var buf: [400]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set n 0; canvas .c; pack .c; set i [.c create bitmap 5 5 -bitmap gray50]; .c create bitmap 9 9 -bitmap gray50; proc cb args {{incr ::n; {s}}}; trace add execution open enter cb", .{body}));
            // Not `h.eval`: it prints an error, and some are expected here.
            _ = h.it.eval(act) catch {};
            try t.expectEqualStrings("1", try h.eval("trace remove execution open enter cb; set n"));
            try t.expectEqualStrings("", try h.eval("expr {[winfo exists .c] ? [.c find withtag zz] : {}}"));
            // The coordinates of a new item are its own.
            if (std.mem.startsWith(u8, body, ".c") and std.mem.indexOf(u8, act, "create") != null) try t.expect(std.mem.startsWith(u8, try h.eval(".c coords new"), if (std.mem.indexOf(u8, act, "create bitmap 5") != null) "5.0 5.0" else "1.0 2.0"));
            try h.update();
            _ = try h.eval("if {[winfo exists .c]} {.c delete all}");
        }
    }
}

test "canvas fault: the rulers end at a view far from 0" {
    var dog: @import("../testing.zig").Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 100 -highlightthickness 0; pack .c; update");
    for ([_][]const u8{ "xview scroll 1e19 pixels", "xview scroll -1e300 units", "yview scroll 1e308 pages", "xview scroll 1e17 units", "scan dragto 10 10 1e308", "view center 1e300 -1e300", "configure -zoom 64", "configure -zoom 0.015625" }) |act| {
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c {s}; ztk::canvas rulers .c; update; update; .c {s}; update", .{ act, act }));
        const n = try std.fmt.parseInt(usize, try h.eval("llength [.c find withtag ztk::ruler]"), 10);
        try t.expect(n > 5 and n < 500);
        for ([_][]const u8{ "expr {abs([.c canvasx 0]) < 1e10}", "expr {abs([.c canvasy 0]) < 1e10}" }) |q| try t.expectEqualStrings("1", try h.eval(q));
    }
}

test "canvas fault: a failed subcommand leaves the history as it is" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; .c history on; set i [.c create line 0 0 9 9 -fill green]; .c create text 5 5; .c history mark a");
    for ([_][]const u8{
        ".c itemconfigure $i -fill nocolor",
        ".c bulk configure [list $i] -fill nocolor",
        ".c bulk configure -1 -fill red",
        ".c bulk configure 5000 -fill red",
        ".c bulk configure 99999999999 -fill red",
        ".c bulk configure x -fill red",
        ".c move $i a b",
        ".c coords $i 1 2 3",
        ".c raise $i nothing",
    }) |act| {
        var buf: [300]u8 = undefined;
        // The error stays the error of the subcommand.
        try t.expectEqualStrings("1 1", try h.eval(try std.fmt.bufPrint(&buf, "set e [catch {{{s}}} m o]; list $e [string equal $m [lindex [split [dict get $o -errorinfo] \\n] 0]]", .{act})));
        try t.expectEqualStrings("a 1", try h.eval(".c history mark b; .c history steps"));
        try t.expectEqualStrings("1 {} 1 {1 2}", try h.eval("list [.c history undo] [.c find all] [.c history redo] [.c find all]"));
    }
    try t.expectEqualStrings("unknown color name \"nocolor\"", try h.eval("catch {.c itemconfigure $i -fill nocolor} m; set m"));
    try t.expectEqualStrings("TK LOOKUP COLOR nocolor", try h.eval("set errorCode"));
    // A step that a failed subcommand comes after keeps its changes, and a
    // subcommand that fails on its second item is a change of the first.
    try expectAll(&h, &.{
        .{ ".c itemconfigure $i -fill red; catch {.c itemconfigure $i -fill nocolor}; .c history mark c; .c history undo; .c itemcget $i -fill", "green" },
        .{ ".c history redo; .c itemcget $i -fill", "red" },
        .{ "catch {.c itemconfigure all -width 3 -capstyle round}; .c history mark d; .c history undo; list [.c itemcget $i -width] [.c history redo] [.c itemcget $i -width] [.c find all]", "1.0 1 3.0 {1 2}" },
    });
}

test "canvas fault: a limit at each place of a command keeps the undo and the redo exact" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // `sweep LIMIT PRE CMD` runs CMD with a growing limit until it passes.
    // After each run, an undo gives the state before PRE, and a redo the
    // state after CMD. It gives two flags: a limit stopped CMD, and a limit
    // stopped it after it changed items.
    _ = try h.eval(
        \\canvas .c
        \\proc st {} {lmap i [.c find all] {list $i [.c coords $i] [.c gettags $i] [.c itemcget $i -width]}}
        \\proc sweep {limit pre cmd} {
        \\    set failed 0
        \\    set changed 0
        \\    for {set n 0} 1 {set n [expr {$limit eq "-compute" ? $n + 1 : $n + 1 + $n / 8}]} {
        \\        .c history off; .c delete all
        \\        foreach t {a b c d} {.c create line 0 0 1 1 -tags $t}
        \\        .c history on
        \\        set old [st]
        \\        foreach c $pre {.c {*}$c}
        \\        set mid [st]
        \\        set run [subst $cmd]
        \\        set e [catch {ztk::limit $limit $n {.c {*}$run}}]
        \\        set now [st]
        \\        if {$e} {set failed 1; if {$now ne $mid} {set changed 1}}
        \\        .c history mark
        \\        .c history undo
        \\        if {[st] ne $old} {error "undo of \"$cmd\" with $limit $n: [st]\nand it was $old"}
        \\        .c history redo
        \\        if {[st] ne $now} {error "redo of \"$cmd\" with $limit $n: [st]\nand it was $now"}
        \\        if {!$e} break
        \\        if {$n > 100000000} {error "\"$cmd\" does not pass"}
        \\    }
        \\    list $failed $changed
        \\}
        \\set cmds {
        \\    {} {raise a||b||c}
        \\    {} {move a||b||c 5 5}
        \\    {} {delete a||b}
        \\    {} {create line 0 0 5 5 -tags z}
        \\    {} {bulk create line {0 0 5 5 1 1 6 6 2 2 7 7}}
        \\    {} {bulk configure {[.c find withtag a||b||c]} -width {2 3 4}}
        \\    {} {svg import {<svg><rect width="5" height="5"/><rect width="6" height="6"/></svg>}}
        \\    {{raise a} {move a 1 1}} {raise a||b||c}
        \\    {{itemconfigure a -width 3} {lower b}} {raise a||c}
        \\    {{move a 1 1} {raise a}} {delete a||b}
        \\    {{create line 1 1 2 2 -tags y} {raise a y}} {raise y||b}
        \\}
    );
    try expectAll(&h, &.{
        // The history reads no state of an item that is gone.
        .{ "foreach {pre cmd} $cmds {if {[set r [sweep -compute $pre $cmd]] ne [list 1 [expr {![string match delete* $cmd]}]]} {error \"$pre, $cmd: $r\"}}", "" },
        .{ "foreach {pre cmd} $cmds {sweep -memory $pre $cmd}", "" },
        // A command that a limit stops with no change is no step.
        .{ ".c history clear; catch {ztk::limit -compute 14 {.c move a||b||c 0 0}}; .c history mark; .c history steps", "{} 0" },
    });
}

test "canvas fault: undo and redo of dchars that leaves a line with one point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; .c create line 0 0 10 10; .c history on; .c dchars 1 0 1; .c history mark; .c history undo; set x [.c coords 1]; .c history redo; list $x [.c coords 1]", "{0.0 0.0 10.0 10.0} {10.0 10.0}" },
        .{ ".c delete 1; .c history mark; .c history undo; set x [.c coords 1]; .c history undo; list $x [.c coords 1]", "{10.0 10.0} {0.0 0.0 10.0 10.0}" },
        .{ "list [catch {.c coords 1 5 5} m] $m [catch {.c create line 5 5}]", "1 {wrong # coordinates: expected at least 4, got 2} 1" },
    });
    // A script that a trace runs in an undo gets the errors of the counts.
    _ = try h.eval(
        \\destroy .c; canvas .c; .c create line 0 0 9 9; .c history on
        \\.c itemconfigure 1 -fill red; .c history mark
        \\set out {}
        \\proc cb args {
        \\    if {[info exists ::in] || [lindex [lindex $args 0] 1] eq "history"} return
        \\    set ::in 1
        \\    foreach c {{rectangle 5} {oval 1 2} {arc 1 2 3} {line 1} {line 1 2 3} {polygon 1} {text 1} {image 1}} {lappend ::out [catch {.c create {*}$c}]}
        \\    foreach c {5 {1 2 3} {}} {lappend ::out [catch {.c coords 1 $c}]}
        \\}
        \\trace add execution .c enter cb
        \\.c history undo
        \\trace remove execution .c enter cb
    );
    try expectAll(&h, &.{
        .{ "set out", "1 1 1 1 1 1 1 1 1 1 1" },
        .{ "list [.c find closest 3 3] [.c find all] [.c coords 1]", "1 1 {0.0 0.0 9.0 9.0}" },
    });
}

test "canvas fault: a script that runs during an undo clears the history" {
    for ([_][]const u8{ "clear", "off", "undo", "redo", "mark x", "on -limit 1" }) |op| {
        for ([_][]const u8{ ".c history undo", ".c history undo; .c history redo", ".c itemconfigure 1 -fill blue", ".c create line 1 1 2 2" }) |act| {
            var h: Harness = undefined;
            try h.init();
            defer h.deinit();
            var buf: [300]u8 = undefined;
            _ = try h.eval("canvas .c; .c history on; .c create line 0 0 9 9 -fill green; .c create line 0 0 5 5; .c history mark a; .c itemconfigure all -fill red; .c move all 5 5; .c history mark b");
            _ = try h.eval(try std.fmt.bufPrint(&buf, "set in 0; proc cb args {{if {{$::in}} return; set ::in 1; .c history {s}; set ::in 0}}; trace add execution .c enterstep cb; trace add execution .c enter cb", .{op}));
            _ = try h.eval(act);
            _ = try h.eval("trace remove execution .c enter cb; trace remove execution .c enterstep cb");
            _ = try h.eval(".c history steps; .c history undo; .c history undo; .c history redo; .c history redo; update");
            // A clear leaves no step.
            if (std.mem.eql(u8, op, "clear")) try t.expectEqualStrings("{} 0", try h.eval(".c history clear; .c history steps"));
        }
    }
    // A clear in an undo of two items: both go back, and then no step is left.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create line 0 0 9 9 -fill green; .c create line 0 0 5 5 -fill green; .c history on; .c itemconfigure all -fill red; .c history mark b");
    _ = try h.eval("proc cb {cmd op} {if {[lindex $cmd 1] eq {coords}} {.c history clear}}; trace add execution .c enter cb");
    try t.expectEqualStrings("1 green green", try h.eval("list [.c history undo] [.c itemcget 1 -fill] [.c itemcget 2 -fill]"));
    try t.expectEqualStrings("{} 0", try h.eval("trace remove execution .c enter cb; .c history steps"));
}

test "canvas fault: a layer create or configure with a bad value changes nothing" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; list [catch {.c layer create a -visible bogus} m] $m [.c layer names] [.c layer current]", "1 {expected boolean value but got \"bogus\"} default default" },
        .{ "list [catch {.c layer create a -locked 1 -space bogus} m] $m [.c layer names] [.c layer current]", "1 {bad space \"bogus\": must be canvas or screen} default default" },
        .{ ".c layer create a -visible 0; list [.c layer names] [.c layer current] [.c layer cget a -visible]", "{default a} a 0" },
        .{ "list [catch {.c layer configure a -visible 1 -locked bogus}] [.c layer cget a -visible]", "1 0" },
    });
}

test "canvas fault: a failed create of a window item lets go of the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; pack .c; button .c.b; list [catch {.c create window 5 5 -window .c.b -tags \"a \\{b\"} m] $m [winfo manager .c.b] [.c find all]", "1 {unmatched open brace in list} {} {}" },
        .{ "update; winfo ismapped .c.b", "0" },
        .{ "place .c.b -x 1 -y 1; update; list [winfo manager .c.b] [winfo ismapped .c.b]", "place 1" },
        .{ ".c create window 9 9 -window .c.b; destroy .c.b; update; .c itemcget all -window", "" },
    });
}

test "canvas fault: -tag of the editor changes during a drag of the selection" {
    for ([_][]const u8{ "ztk::canvas select .c -tag boxx", "ztk::canvas select .c off", "ztk::canvas select .c off; ztk::canvas select .c -tag other" }) |change| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval("canvas .c -highlightthickness 0; pack .c; .c create rectangle 0 0 50 50 -fill red -tags {box sel}; ztk::canvas select .c -tag sel; ztk::canvas drag .c box; update; event generate .c <Motion> -x 20 -y 20; ztk::canvas event .c dragpress 20 20 0");
        _ = try h.eval(change);
        // The items that the press took still move.
        try t.expectEqualStrings("20.0 20.0 70.0 70.0", try h.eval("ztk::canvas event .c dragmotion 40 40 0; .c coords 1"));
        _ = try h.eval("ztk::canvas event .c dragrelease 40 40 0");
        try t.expectEqualStrings("box sel current", try h.eval(".c gettags 1"));
        // A second press picks the tag again.
        try t.expectEqualStrings("25.0 25.0 75.0 75.0", try h.eval("ztk::canvas event .c dragpress 40 40 0; ztk::canvas event .c dragmotion 45 45 0; ztk::canvas event .c dragrelease 45 45 0; .c coords 1"));
    }
}

test "canvas fault: a scroll by nan or inf is an error, and a huge number stays in range" {
    for ([_][]const u8{ "", "-scrollregion {0 0 1000 1000}", "-scrollregion {0 0 1000 1000} -confine 0", "-scrollregion {0 0 1000 1000} -xscrollincrement 7 -confine 0", "-scrollregion {0 0 1e9 1e9}", "-scrollregion {0 0 1e9 1e9} -zoom 0.015625 -confine 0" }) |opts| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        var buf: [300]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "canvas .c -width 200 -height 100 -highlightthickness 0 {s}; pack .c; update", .{opts}));
        for ([_][]const u8{ "nan", "inf", "-inf", "NaN" }) |v| {
            for ([_][]const u8{ "units", "pages", "pixels" }) |u| {
                try t.expectEqualStrings("1 0.0", try h.eval(try std.fmt.bufPrint(&buf, "list [catch {{.c xview scroll {s} {s}}}] [.c canvasx 0]", .{ v, u })));
                try t.expectEqualStrings("1 0.0", try h.eval(try std.fmt.bufPrint(&buf, "list [catch {{.c yview scroll {s} {s}}}] [.c canvasy 0]", .{ v, u })));
            }
            try t.expectEqualStrings("1 0.0", try h.eval(try std.fmt.bufPrint(&buf, "list [catch {{.c xview moveto {s}}}] [.c canvasx 0]", .{v})));
            try t.expectEqualStrings("1 0.0", try h.eval(try std.fmt.bufPrint(&buf, "list [catch {{.c scan dragto 10 0 {s}}}] [.c canvasx 0]", .{v})));
            try t.expectEqualStrings("1", try h.eval(try std.fmt.bufPrint(&buf, "catch {{.c configure -scrollregion {{0 0 {s} 100}}}}", .{v})));
        }
        for ([_][]const u8{ "xview scroll 1e19 units", "xview moveto 1e19", "xview moveto -1e308", "xview scroll -1e308 pages", "xview scroll 1e308 pixels", "yview moveto 1e308", "scan dragto 0 0 1e308", "scan dragto 9 -9 1e308", "view center 1e308 1e308", "view box 1e307 0 1e308 1", "xview scroll 1 units" }) |act| {
            _ = try h.eval(try std.fmt.bufPrint(&buf, ".c {s}; update", .{act}));
            try t.expectEqualStrings("1 1", try h.eval("list [expr {abs([.c canvasx 0]) < 1e13}] [expr {abs([.c canvasy 0]) < 1e13}]"));
        }
        try t.expectEqualStrings("0", try h.eval("catch {.c xview; .c yview; .c view box; update}"));
    }
}

test "canvas fault: svg and pdf of an area out of range is an error" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 1 1 9 9 -fill red");
    for ([_][]const u8{ "svg", "pdf" }) |what| for ([_][]const u8{ "-width 1e300", "-height 1e300", "-x 1e300", "-y -1e300", "-width inf", "-x inf", "-width nan", "-y nan" }) |o| {
        var buf: [200]u8 = undefined;
        const want = try std.fmt.bufPrint(&buf, "list [catch {{.c {s} {s}}} m] [string match {{bad area: *}} $m]", .{ what, o });
        try t.expectEqualStrings("1 1", try h.eval(want));
    };
    try t.expectEqualStrings("1", try h.eval("string match {*width=\"1000000\"*} [.c svg -width 1e6]"));
}

/// Commands of the tests of the shapes: `ov` and `en` give the count of the
/// items that `find` gives, and `near` is 1 when the item is nearer to a
/// point than a box at a distance to its right.
const shape_procs =
    \\canvas .c -width 200 -height 200 -highlightthickness 0; pack .c; wm geometry . 200x200+0+0; update
    \\proc T s {set r [uplevel #0 $s]; .c delete all; set r}
    \\proc ov args {llength [.c find overlapping {*}$args]}
    \\proc en args {llength [.c find enclosed {*}$args]}
    \\proc near {x y d} {
    \\    .c create rectangle [expr {$x+$d}] [expr {$y-5}] [expr {$x+$d+10}] [expr {$y+5}] -fill red -outline {} -tags box
    \\    .c lower box
    \\    set r [expr {[.c gettags [.c find closest $x $y]] ne "box"}]
    \\    .c delete box
    \\    set r
    \\}
    \\frame .c.f -width 17 -height 17
;

/// Runs each script on an empty canvas, at both levels. The values are those
/// of wish 8.6.16 and 9.1.0.
fn expectShapes(cases: []const [2][]const u8) !void {
    for ([_]ztcl.interp.TclVersion{ .v8_6, .v9_1 }) |level| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(level);
        _ = try h.eval(shape_procs);
        for (cases) |c| {
            var buf: [1024]u8 = undefined;
            try expectAll(&h, &.{.{ try std.fmt.bufPrint(&buf, "T {{{s}}}", .{c[0]}), c[1] }});
        }
    }
}

test "canvas: the search finds the shape of a line and a polygon: the curve, the joints, the caps, and the arrowhead (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create line 10 90 100 0 190 90 -smooth 1 -width 3; list [ov 99 44 101 46] [ov 99 0 101 4]
            ,
            "1 0",
        },
        .{
            \\.c create polygon 10 90 100 0 190 90 -smooth 1; list [ov 99 30 101 34] [ov 99 0 101 10] [near 100 0 20] [near 100 0 28]
            ,
            "1 0 0 1",
        },
        .{
            \\.c create line 0 0 200 200; list [ov 80 0 200 60] [ov 80 0 200 81]
            ,
            "0 1",
        },
        .{
            \\.c create polygon 0 0 200 200 0 200; list [ov 80 0 200 60] [ov 80 0 200 90] [ov 20 150 30 160]
            ,
            "0 1 1",
        },
        .{
            \\.c create arc 20 20 180 180 -start 0 -extent 90 -style arc; list [ov 60 90 110 140] [ov 90 60 130 140] [ov 170 60 175 95]
            ,
            "0 0 1",
        },
        .{
            \\.c create line 10 100 100 100 -arrow last -arrowshape {40 50 30}; list [ov 54 120 56 122] [ov 54 134 56 136]
            ,
            "1 0",
        },
        .{
            \\.c create line 50 50 150 50 -width 20 -capstyle projecting; .c create line 50 50 150 50 -width 20 -capstyle round;.c create line 50 50 150 50 -width 20; list [ov 151 57 158 59] [ov 155 45 156 46]
            ,
            "2 2",
        },
        .{
            \\foreach j {miter round bevel} {.c create line 40 180 100 60 160 180 -width 20 -joinstyle $j}; list [ov 99 38 101 45] [ov 99 48 101 53] [ov 99 48 101 57]
            ,
            "1 2 3",
        },
    });
}

test "canvas: find closest finds a polygon with no fill from its inside (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create polygon 20 20 180 20 180 180 20 180 -fill {} -outline red; list [near 100 100 1] [ov 90 90 95 95]
            ,
            "1 1",
        },
    });
}

test "canvas: the distance to an oval is that of wish on each side (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create oval 3 17 63 57; list [near 89 0 41] [near 89 0 41.5]
            ,
            "0 1",
        },
        .{
            \\.c create oval 28 76 185 86; list [near 106 60 15] [near 106 60 16] [near 10 81 17] [near 10 81 18]
            ,
            "0 1 0 1",
        },
    });
}

test "canvas: find enclosed tests the shape of a line and not its box (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create line 10 10 90 50; list [en 9 9 91 51] [en 11 9 91 51]
            ,
            "1 0",
        },
        .{
            \\.c create line 10 100 100 100 -arrow last -arrowshape {40 50 30}; list [en 9 69 101 131] [en 9 75 101 125]
            ,
            "1 0",
        },
    });
}

test "canvas: -miterlimit cuts or keeps the corners of each shape in the window, find, and bbox (ztk#2544)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The miter of the first corner is 2.24 times the width, and the one of
    // the second corner is 5 times. The point is inside the miter and
    // outside the bevel. `at` gives 1 for a painted point and for a point
    // that `find` finds on the item, and the top of the box.
    _ = try h.eval(
        \\canvas .c -width 120 -height 140 -background white -highlightthickness 0 -borderwidth 0
        \\pack .c
        \\image create photo shot
        \\proc at {x y args} {
        \\    .c delete all
        \\    .c create {*}$args
        \\    update; .c image shot
        \\    list [expr {[lindex [shot get $x $y] 0] < 128}] [llength [.c find overlapping $x $y $x $y]] [lindex [.c bbox all] 1]
        \\}
        \\proc paint {args} {lindex [at {*}$args] 0}
        \\set wide {20 110 42 66 64 110}
        \\set thin {51 104 60 60 69 104}
        \\set o {-width 10 -joinstyle miter}
        \\set p {-width 10 -joinstyle miter -fill {} -outline black}
    );
    const cases = [_]struct { []const u8, []const u8 }{
        // A line, a polygon, and a path: cut, sharp, and with no option.
        .{ "at 42 60 line $wide {*}$o -miterlimit 2", "0 0 55" },
        .{ "at 42 60 line $wide {*}$o -miterlimit 12", "1 1 54" },
        .{ "at 42 60 line $wide {*}$o", "1 1 54" },
        .{ "at 60 45 line $thin {*}$o -miterlimit 4", "0 0 49" },
        .{ "at 60 45 line $thin {*}$o", "1 1 34" },
        .{ "at 60 45 polygon $thin {*}$p -miterlimit 4", "0 0 54" },
        .{ "at 60 45 polygon $thin {*}$p", "1 1 34" },
        .{ "lrange [at 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -miterlimit 2] 0 0", "0" },
        .{ "lrange [at 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -miterlimit 12] 0 0", "1" },
        .{ "lrange [at 60 45 path {M 51 104 L 60 60 L 69 104} {*}$p] 0 0", "1" },
        // A change of the option alone paints again.
        .{ ".c itemconfigure all -miterlimit 4; update; .c image shot; lindex [shot get 60 45] 0", "255" },
        // A dash that is longer than the line has the corner in it.
        .{ "paint 42 60 line $wide {*}$o -dash {200 10} -miterlimit 2", "0" },
        .{ "paint 42 60 line $wide {*}$o -dash {200 10} -miterlimit 12", "1" },
        // A layer of -strokes: its own limit, else the one of the item.
        .{ "paint 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -strokes {{paint black miterlimit 2}}", "0" },
        .{ "paint 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -strokes {{paint black miterlimit 12}}", "1" },
        .{ "paint 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -miterlimit 2 -strokes {{paint black}}", "0" },
        .{ "paint 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -miterlimit 2 -strokes {{paint black miterlimit 12}}", "1" },
        .{ "paint 42 60 path {M 20 110 L 42 66 L 64 110} {*}$p -strokes {{paint black join bevel}}", "0" },
        // The corner of a rectangle has a miter of 1.41 times the width.
        .{ "paint 16 16 rectangle 20 20 80 80 -width 10", "1" },
        .{ "paint 16 16 rectangle 20 20 80 80 -width 10 -miterlimit 1.5", "1" },
        .{ "paint 16 16 rectangle 20 20 80 80 -width 10 -miterlimit 1.4", "0" },
        // The path of the stroke has the corners of the stroke.
        .{ ".c delete all; set a [.c create line $wide {*}$o -miterlimit 2]; set b [.c create line $wide {*}$o]; list [lindex [.c bbox [.c path outline $a]] 1] [lindex [.c bbox [.c path outline $b]] 1]", "62 53" },
        // The default, and the exports with it.
        .{ ".c delete all; .c create path {M 0 0 L 9 9} -width 2 -outline red; .c itemcget all -miterlimit", "10" },
        .{ "regexp {stroke-miterlimit=\"10\"} [.c svg]", "1" },
        // The default of SVG is 4. A bad limit counts as none.
        .{ ".c delete all; .c svg import {<svg><path d='M0 0L9 9L9 0' stroke='red'/><path d='M0 0L9 9' stroke='red' stroke-miterlimit='7'/><path d='M0 0L9 9' stroke='red' stroke-miterlimit='0.5'/><g stroke-miterlimit='10'><path d='M0 0L9 9' stroke='red'/></g></svg>}; lmap i [.c find all] {.c itemcget $i -miterlimit}", "4.0 7.0 4.0 10" },
    };
    var bad: usize = 0;
    for (cases) |c| {
        const got = try h.eval(c[0]);
        if (std.mem.eql(u8, got, c[1])) continue;
        std.debug.print("{s}\n    gives {s}, and must give {s}\n", .{ c[0], got, c[1] });
        bad += 1;
    }
    try t.expectEqual(0, bad);
}

test "canvas: the bbox of a line has its miters (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create line 40 80 60 20 80 80 -width 10 -joinstyle miter; .c bbox all
            ,
            "29 3 91 91",
        },
        .{
            \\.c create line 40 80 60 20 80 80 -width 10 -joinstyle round; .c bbox all
            ,
            "29 9 91 91",
        },
        .{
            \\.c create line 40 80 60 77 80 80 40 80 -width 10 -joinstyle miter; .c bbox all
            ,
            "29 66 91 91",
        },
    });
}

test "canvas: the bbox of a point polygon and of a flat rectangle (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create polygon 50 50 -outline {}; .c bbox all
            ,
            "49 49 51 51",
        },
        .{
            \\.c create polygon 50 50 -outline red -width 4; .c bbox all
            ,
            "47 47 53 53",
        },
        .{
            \\.c create rectangle 10 10 10 10; .c bbox all
            ,
            "9 9 12 12",
        },
        .{
            \\.c create rectangle 10 10 10 40 -width 0; .c bbox all
            ,
            "10 10 11 40",
        },
        .{
            \\.c create oval 108.8 94 141 150.7 -width 2; .c bbox all
            ,
            "108 93 142 152",
        },
        .{
            \\.c create rectangle 12 73 124 173.35; .c bbox all
            ,
            "11 72 125 174",
        },
        .{
            \\.c create rectangle 182 146 182 199; .c bbox all
            ,
            "181 145 184 200",
        },
        .{
            \\set r {}; foreach w {0 0.4 1 1.4 1.6 2 2.4 2.5 2.8 3 3.6 4 4.6} {.c create polygon 50 50 100 50 75 90 -width $w -outline red; lappend r [lindex [.c bbox all] 0]; .c delete all}; set r
            ,
            "49 49 48 48 48 48 48 47 47 47 47 47 46",
        },
    });
}

test "canvas: the bbox of an arc has its ends and the sides that it passes (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create arc 45 -16 109 85 -extent 90; .c bbox all
            ,
            "75 -17 111 37",
        },
    });
}

test "canvas: a rectangle or an oval with no outline and no fill has an inside (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create rectangle 20 20 100 100 -width 0; list [ov 40 40 50 50] [near 60 60 1]
            ,
            "1 1",
        },
        .{
            \\.c create rectangle 20 20 100 100 -width 1; list [ov 40 40 50 50] [near 60 60 1]
            ,
            "0 0",
        },
        .{
            \\.c create rectangle 20 20 100 100 -fill {} -outline {}; list [ov 40 40 50 50] [near 60 60 1]
            ,
            "1 1",
        },
        .{
            \\.c create oval 20 20 100 100 -fill {} -outline {}; list [ov 55 55 60 60] [near 60 60 1]
            ,
            "1 1",
        },
    });
}

test "canvas: the search finds an image, a bitmap, and a window with no content (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create image 10 10 -anchor nw; list [.c bbox all] [near 40 10 25] [near 40 10 31] [near 40 10 35] [ov 0 0 20 20] [ov 30 30 40 40] [en 0 0 20 20]
            ,
            "{} 0 1 1 1 0 1",
        },
        .{
            \\.c create image 10 10 -anchor nw -image [image create photo]; list [.c bbox all] [near 40 10 25] [near 40 10 31] [near 40 10 35] [ov 0 0 20 20] [ov 30 30 40 40] [en 0 0 20 20]
            ,
            "{} 0 1 1 1 0 1",
        },
        .{
            \\.c create bitmap 10 10 -anchor nw; list [.c bbox all] [near 40 10 25] [near 40 10 31] [near 40 10 35] [ov 0 0 20 20] [ov 30 30 40 40] [en 0 0 20 20]
            ,
            "{} 0 1 1 1 0 1",
        },
        .{
            \\.c create window 10 10 -anchor nw; list [.c bbox all] [near 40 10 25] [near 40 10 31] [near 40 10 35] [ov 0 0 20 20] [ov 30 30 40 40] [en 0 0 20 20]
            ,
            "{10 10 11 11} 0 1 1 1 0 1",
        },
        .{
            \\.c create bitmap 10 10 -anchor nw -bitmap error; list [.c bbox all] [ov 27 10 40 20] [ov 26.5 10 40 20] [ov 0 0 10 20] [ov 0 27 40 40] [ov 0 0 40 10]
            ,
            "{10 10 27 27} 0 1 0 0 0",
        },
        .{
            \\.c create window 10 10 -anchor nw -window .c.f; list [.c bbox all] [ov 27 10 40 20] [ov 26.5 10 40 20] [ov 0 0 10 20] [ov 0 27 40 40] [ov 0 0 40 10]
            ,
            "{10 10 27 27} 0 1 0 0 0",
        },
    });
}

test "canvas: <Enter> on a smooth line comes on its curve (ztk#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200 -highlightthickness 0; pack .c; wm geometry . 200x200+0+0; update
        \\.c create line 10 90 100 0 190 90 -smooth 1 -width 3 -tags l
        \\.c bind l <Enter> {lappend e in}
        \\.c bind l <Leave> {lappend e out}
    );
    // A corner of the control polygon, the curve, and the chord.
    try t.expectEqualStrings("5 in 45 out 90", try h.eval("foreach y {5 45 90} {event generate .c <Motion> -x 100 -y $y; update; lappend e $y}; set e"));
}

test "canvas: a raw curve with too few points takes the first ones again (ztk#2502)" {
    try expectShapes(&.{
        .{
            \\.c create line 10 100 60 10 150 180 -smooth raw; list [ov 60 72 70 80] [ov 74 110 86 120]
            ,
            "1 1",
        },
        .{
            \\.c create line 10 100 60 10 120 20 150 100 100 180 -smooth raw; list [ov 44 140 48 148] [ov 56 10 62 20]
            ,
            "0 1",
        },
    });
}

test "canvas: the bbox follows -activewidth of the current item (ztk#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 200 -highlightthickness 0; pack .c; wm geometry . 200x200+0+0; update");
    try expectAll(&h, &.{
        .{ ".c create rectangle 50 50 150 150 -fill blue -width 1 -activewidth 15; .c bbox 1", "49 49 151 151" },
        .{ "event generate .c <Motion> -x 100 -y 100; update; .c bbox 1", "42 42 158 158" },
        .{ "event generate .c <Motion> -x 5 -y 195; update; .c bbox 1", "49 49 151 151" },
    });
}

test "canvas: an image item keeps its bbox after the delete of its image (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; image create photo i -width 20 -height 10; .c create image 50 50 -image i; update; image delete i");
    // The boxes of wish 8.6.16 and 9.1.0.
    try t.expectEqualStrings("40 45 60 55", try h.eval(".c bbox 1"));
    try t.expectEqualStrings("45 45 65 55", try h.eval(".c move 1 5 0; .c bbox 1"));
    try t.expectEqualStrings("53 49 57 52", try h.eval("image create photo i -width 4 -height 3; .c bbox 1"));
    try t.expectEqualStrings("53 49 57 52", try h.eval("rename i {}; .c bbox 1"));
    try t.expectEqualStrings("", try h.eval(".c itemconfigure 1 -image {}; .c bbox 1"));
}

test "canvas: the bbox of a bitmap item follows the -state of the canvas (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c; .c create bitmap 50 47 -bitmap gray50 -disabledbitmap questhead; update");
    // The boxes of wish 8.6.16 and 9.1.0.
    try t.expectEqualStrings("42 39 58 55", try h.eval(".c bbox all"));
    try t.expectEqualStrings("40 36 60 58", try h.eval(".c configure -state disabled; .c bbox all"));
    try t.expectEqualStrings("42 39 58 55", try h.eval(".c configure -state normal; .c bbox all"));
}

test "canvas: -anchor of an item reads as the full word (#2502)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The answers of wish 8.6.16 and 9.1.0.
    _ = try h.eval("canvas .c; .c create image 5 5 -anchor c; .c create text 5 5 -anchor ce; .c create window 5 5 -anchor cent; .c create bitmap 5 5 -anchor sw");
    try t.expectEqualStrings("center center center sw", try h.eval("lmap i {1 2 3 4} { .c itemcget $i -anchor }"));
    try t.expectEqualStrings("-foreground {} {} #000000 #000000", try h.eval(".c itemconfigure 4 -foreground"));
}

test "canvas fault: a width past the range of an i32 gives a box and a paint" {
    for ([_][]const u8{
        "line {10 10 50 50 90 10} -width 1e9c",
        "line {10 10 50 50 90 10} -width 1e9c -joinstyle miter -arrow both -smooth 1",
        "polygon {10 10 50 50 90 10} -width 1e9c -outline red",
        "rectangle {10 10 50 50} -width 1e9c",
        "oval {10 10 50 50} -width 1e9c",
        "arc {10 10 50 50} -width 1e9c",
        "path {10 10 50 50} -width 1e9c -outline red",
        "text {10 10} -width 1e9c -text {a b}",
    }) |item| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        var buf: [300]u8 = undefined;
        _ = try h.eval("canvas .c; pack .c; update");
        // An item that takes no such width gives an error, and no crash.
        _ = try h.eval(try std.fmt.bufPrint(&buf, "catch {{.c create {s}}}; update", .{item}));
        try t.expectEqualStrings("0", try h.eval("catch {.c bbox all; .c find closest 5 5; .c find overlapping 0 0 9 9; .c find enclosed 0 0 9 9; .c move all 1 1; update}"));
        _ = try h.eval("catch {.c svg}; catch {.c pdf}; catch {.c postscript}");
    }
}

test "canvas: a turn, a color, or an anchor of a text keeps its shaped lines (#2385)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c -width 300 -height 200; pack .c; .c create text 90 60 -width 60 -text {one two three four five}; .c create text 9 9 -text {one two three four five} -width 60 -angle 30; update");
    const d = cv.dataOf(h.app.find(".c").?);
    var it = d.order.iterator();
    const item = it.next().?;
    const old = item.ex().text_cache.?.runs.ptr;
    for ([_][]const u8{ "-angle 30", "-fill red", "-anchor nw", "-angle 75 -fill blue -anchor se", "-angle 0" }) |o| {
        var buf: [120]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c itemconfigure 1 {s}; update", .{o}));
        const c = item.ex().text_cache.?;
        try t.expectEqual(old, c.runs.ptr);
        // Each line is a part of the text that the style has now.
        const text = item.style.attr.text;
        try t.expect(c.lines.len > 1);
        for (c.lines, c.starts) |l, s| try t.expectEqual(text.ptr + s, l.ptr);
    }
    // The other options shape the text again, also next to a kept one.
    for ([_][2][]const u8{
        .{ "-text {six seven}", "six seven" },
        .{ "-angle 10 -text {one\ntwo\nthree\nfour}", "one" },
        .{ "-text {six seven} -angle 0", "six seven" },
        .{ "-width 20 -fill red", "six " },
    }) |k| {
        var buf: [120]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c itemconfigure 1 {s}; update", .{k[0]}));
        try t.expectEqualStrings(std.mem.trimEnd(u8, k[1], " "), std.mem.trimEnd(u8, item.ex().text_cache.?.lines[0], " "));
    }
    try t.expectEqualStrings("1", try h.eval("set a [.c bbox 1]; .c itemconfigure 1 -font {Helvetica 30}; update; expr {[lindex [.c bbox 1] 3] - [lindex [.c bbox 1] 1] > [lindex $a 3] - [lindex $a 1]}"));
}

test "canvas: a text in a zoomed view keeps its layouts at both scales (#2385)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cv = @import("../canvas/canvas.zig");
    _ = try h.eval("canvas .c -width 300 -height 200; pack .c; .c create text 90 60 -width 60 -text {one two three four}; .c view zoom 1.5 0 0; update; .c bbox 1");
    const d = cv.dataOf(h.app.find(".c").?);
    var it = d.order.iterator();
    const item = it.next().?;
    const box = item.ex().text_cache.?;
    const device = box.device.?;
    try t.expectEqual(@as(f32, 1), box.scale);
    try t.expect(device.scale != 1);
    const old = [2]usize{ @intFromPtr(box.runs.ptr), @intFromPtr(device.runs.ptr) };
    // A turn and a move take the box and paint again, and shape nothing.
    for ([_][]const u8{ ".c itemconfigure 1 -angle 40", ".c move 1 5 5", ".c itemconfigure 1 -fill red -angle 0" }) |o| {
        _ = try h.eval(o);
        _ = try h.eval("update; .c bbox 1");
        try t.expectEqual(old, [2]usize{ @intFromPtr(box.runs.ptr), @intFromPtr(device.runs.ptr) });
        const text = item.style.attr.text;
        for (device.lines, device.starts) |l, s| try t.expectEqual(text.ptr + s, l.ptr);
    }
    // Another zoom shapes for the paint only, and another text for both.
    _ = try h.eval(".c view zoom 1.2 0 0; update; .c bbox 1");
    try t.expectEqual(old[0], @intFromPtr(box.runs.ptr));
    try t.expectEqual(device, box.device.?);
    _ = try h.eval(".c itemconfigure 1 -text {six}; update; .c bbox 1");
    try t.expectEqualStrings("six", box.lines[0]);
    try t.expectEqualStrings("six", box.device.?.lines[0]);
}

test "canvas: a text takes the new size of its named font at once, as in wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("font create F -family Helvetica -size 10; canvas .c; pack .c; .c create text 100 100 -text {hello there} -font F; .c create text 100 100 -text {hello there} -font {Helvetica 30}; update");
    try t.expectEqualStrings("0", try h.eval("expr {[.c bbox 1] eq [.c bbox 2]}"));
    try t.expectEqualStrings("1", try h.eval("font configure F -size 30; expr {[.c bbox 1] eq [.c bbox 2]}"));
    // With no change of the item, the paint and the search follow too.
    try t.expectEqualStrings("2 1", try h.eval("update; .c lower 2; list [llength [.c find overlapping 20 98 22 102]] [.c find closest 100 100]"));
}

test "canvas: -spans gives the joined text and is an extension option (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; .c create text 5 5 -text plain; llength [.c itemconfigure 1]", "16" },
        .{ ".c itemcget 1 -spans", "" },
        .{ ".c itemconfigure 1 -spans {{Hello {fill} red} {{ wide }} {world font {Helvetica 20} baseline 2 underline 1}}; .c itemcget 1 -text", "Hello wide world" },
        .{ ".c itemcget 1 -spans", "{Hello fill red} {{ wide }} {world font {Helvetica 20} underline 1 baseline 2}" },
        .{ "lindex [lindex [.c itemconfigure 1] end] 0", "-spans" },
        // An empty list for items that share a style and have no spans.
        .{ "canvas .e; .e create text 5 5 -text a; .e create text 9 9 -text a; .e itemconfigure 1 -spans {}; .e itemconfigure all -spans {} -spans {}; list [.e itemcget 1 -text] [llength [.e itemconfigure 1]]", "a 16" },
        .{ ".e itemconfigure 1 -spans {{b fill red}} -spans {}; list [.e itemcget 1 -text] [.e itemcget 2 -text] [.e itemcget 1 -spans]", "b a {}" },
        .{ ".e create text 5 5 -text a -spans {}; .e itemcget 3 -text", "a" },
        // An abbreviation of an option of Tk stays as it is.
        .{ ".c itemcget 1 -sta", "" },
        // A copy of an item through its options.
        .{ "set o {}; foreach e [.c itemconfigure 1] {lappend o [lindex $e 0] [lindex $e 4]}; .c create text 5 5 {*}$o; expr {[.c itemcget 2 -spans] eq [.c itemcget 1 -spans] && [.c bbox 1] eq [.c bbox 2]}", "1" },
        // A new text, and an empty list, drop the spans.
        .{ ".c itemconfigure 2 -text new; list [.c itemcget 2 -spans] [llength [.c itemconfigure 2]]", "{} 16" },
        .{ ".c itemconfigure 1 -spans {}; list [.c itemcget 1 -text] [.c itemcget 1 -spans] [llength [.c itemconfigure 1]]", "{Hello wide world} {} 16" },
        // The last of `-text` and `-spans` wins, and a span with no text goes.
        .{ ".c create text 0 0 -text x -spans {{c fill blue} {{}} d} -tags z; list [.c itemcget z -text] [.c itemcget z -spans]", "cd {{c fill blue} d}" },
    });
    try expectErrors(&h, &.{
        .{ ".c itemconfigure 1 -spans {{a fill nocolor}}", "unknown color name \"nocolor\"" },
        .{ ".c itemconfigure 1 -spans {{a size 2}}", "bad span option \"size\": must be baseline, fill, font, or underline" },
        .{ ".c itemconfigure 1 -spans {{a fill}}", "bad span \"a fill\": must be a text and a list of options and values" },
        .{ ".c itemconfigure 1 -spans \\{", "bad spans \"{\": must be a list of spans" },
        .{ ".c itemconfigure 1 -bogus 1", "unknown option \"-bogus\"" },
        .{ ".c create line 0 0 1 1 -spans {}", "unknown option \"-spans\"" },
    });
    try t.expectEqualStrings("Hello wide world", try h.eval(".c itemcget 1 -text"));
}

test "canvas: an edit of a text moves its spans and the selection (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; .c create text 5 5 -spans {{ab fill red} {cd} {\u{e9}f fill blue}}; .c index 1 end", "6" },
        // The style of the character before the insert.
        .{ ".c insert 1 2 X; .c itemcget 1 -spans", "{abX fill red} cd {\u{e9}f fill blue}" },
        .{ ".c insert 1 0 Y; .c insert 1 end Z; .c itemcget 1 -spans", "{YabX fill red} cd {\u{e9}fZ fill blue}" },
        .{ ".c itemcget 1 -text", "YabXcd\u{e9}fZ" },
        .{ ".c icursor 1 7; .c select from 1 3; .c select to 1 6; .c insert 1 5 {1 2}; list [.c index 1 insert] [.c index 1 sel.first] [.c index 1 sel.last]", "10 3 9" },
        .{ ".c itemcget 1 -spans", "{YabX fill red} {{c1 2d}} {\u{e9}fZ fill blue}" },
        // A cut over three spans.
        .{ ".c dchars 1 2 9; list [.c itemcget 1 -spans] [.c index 1 insert]", "{{Ya fill red} {fZ fill blue}} 2" },
        .{ ".c rchars 1 1 1 {new }; .c itemcget 1 -spans", "{{Ynew } fill red} {fZ fill blue}" },
        // The last characters leave the style of the first span.
        .{ ".c dchars 1 0 end; list [.c itemcget 1 -text] [.c itemcget 1 -spans]", "{} {{{} fill red}}" },
        .{ ".c insert 1 0 again; .c itemcget 1 -spans", "{again fill red}" },
        // The history puts the spans back, also none.
        .{ ".c create text 0 0 -text plain; .c history on; .c insert 1 end !; .c itemconfigure 2 -spans {{x fill red}}; .c history mark; .c history undo; list [.c itemcget 1 -spans] [.c itemcget 2 -text] [.c itemcget 2 -spans]", "{{again fill red}} plain {}" },
        .{ ".c history redo; list [.c itemcget 1 -spans] [.c itemcget 2 -spans]", "{{again! fill red}} {{x fill red}}" },
    });
}

/// A copy of the quads of the last frame with no clip: the clip depends on
/// whether the canvas keeps its paint for the next frames.
fn frameQuads(h: *Harness, out: *[256]scene.Quad) []scene.Quad {
    const qs = h.app.lastScene().quads.items;
    const n = @min(qs.len, out.len);
    @memcpy(out[0..n], qs[0..n]);
    for (out[0..n]) |*q| q.clip = @splat(0);
    return out[0..n];
}

test "canvas: spans of one font give the box and the quads of a plain item (ztk#1259)" {
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval(
            \\canvas .c -width 300 -height 200 -highlightthickness 0 -borderwidth 0 -background white
            \\pack .c
            \\proc plain {args} {.c delete all; .c create text 150 100 -text "Some words\n\nof a\ttext" -font {Helvetica 13} -fill red {*}$args; .c select from all 2; .c select to all 14; update; .c bbox all}
            \\proc styled {args} {.c delete all; .c create text 150 100 -spans [list [list "Some words\n\nof a\ttext" font {Helvetica 13} fill red]] -font {Helvetica 13} {*}$args; .c select from all 2; .c select to all 14; update; .c bbox all}
        );
        for ([_][]const u8{ "", "-width 60 -justify right", "-anchor se -justify center", "-angle 30", "-transform {1.5 0 0 1.5 -80 -60}", "-stipple gray50", "-opacity 0.5", "-underline 3" }) |extra| {
            var buf: [2][256]scene.Quad = undefined;
            var line: [128]u8 = undefined;
            const box = try t.allocator.dupe(u8, try h.eval(try std.fmt.bufPrint(&line, "plain {s}", .{extra})));
            defer t.allocator.free(box);
            const a = frameQuads(&h, &buf[0]);
            t.expectEqualStrings(box, try h.eval(try std.fmt.bufPrint(&line, "styled {s}", .{extra}))) catch |e| {
                std.debug.print("options {s}\n", .{extra});
                return e;
            };
            const b = frameQuads(&h, &buf[1]);
            t.expectEqualSlices(u8, std.mem.sliceAsBytes(a), std.mem.sliceAsBytes(b)) catch |e| {
                std.debug.print("options {s}\n", .{extra});
                return e;
            };
        }
    }
}

test "canvas: many lines after a tall one with spans pass the range of an i32 (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c");
    // A first line of 5,000,000 pixels, and 1,000 lines after it.
    _ = try h.eval(".c create text 0 0 -anchor nw -spans [list a {b baseline 5000000} [list [string repeat \\n 1000]x]]; update");
    try t.expectEqualStrings("1", try h.eval("lassign [.c bbox all] x y x2 y2; expr {$y2 > 5000000 && $y2 < 5100000}"));
}

test "canvas: each line finds its own spans, an empty line too (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; pack .c");
    // Spans that end at, before, and after the end of a line, and an empty
    // span. The big font is only in the lines 2 and 4.
    _ = try h.eval(".c create text 0 0 -anchor nw -font {Helvetica -10} -spans {{{a\nb}} {{} fill red} {C font {Helvetica -40}} {{\n\nd}} {E font {Helvetica -40}} {{\nf}}} -tags s");
    _ = try h.eval(".c create text 0 0 -anchor nw -font {Helvetica -10} -text x -tags lo; .c create text 0 0 -anchor nw -font {Helvetica -40} -text x -tags hi");
    try t.expectEqualStrings("1", try h.eval("proc ht t {lassign [.c bbox $t] a b c d; expr {$d - $b}}; expr {abs([ht s] - (3 * [ht lo] + 2 * [ht hi])) <= 5}"));
}

test "canvas: spans of several fonts share a base line, and the caret follows (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 200 -highlightthickness 0 -borderwidth 0 -background white
        \\pack .c
        \\proc size {i} {lassign [.c bbox $i] a b c d; list [expr {$c - $a}] [expr {$d - $b}]}
        \\.c create text 10 10 -anchor nw -tags small -font {Helvetica 10} -text ab
        \\.c create text 10 10 -anchor nw -tags big -font {Helvetica 30} -text cd
        \\.c create text 10 10 -anchor nw -tags two -font {Helvetica 10} -spans {{ab} {cd font {Helvetica 30}}}
        \\.c create text 10 10 -anchor nw -tags lines -font {Helvetica 10} -spans [list ab {cd font {Helvetica 30}} [list "\nxy"]]
        \\.c create text 10 10 -anchor nw -tags up -font {Helvetica 10} -spans {{ab} {cd baseline 5}}
        \\update
        \\lassign [size small] sw sh; lassign [size big] bw bh
        \\lassign [size two] tw th; lassign [size lines] lw lh; lassign [size up] uw uh
    );
    try expectAll(&h, &.{
        .{ "expr {abs($tw - $sw - $bw) <= 2}", "1" },
        .{ "expr {$th == $bh}", "1" },
        // The second line has the height of its own font.
        .{ "expr {$lh == $bh + $sh}", "1" },
        .{ "expr {$uh == $sh + 5}", "1" },
        // The characters under points of both fonts and of the second line.
        .{ ".c index two @11,12", "0" },
        .{ ".c index two @[expr {10 + $sw + $bw - 4}],12", "3" },
        .{ ".c index lines @[expr {10 + $sw + 4}],12", "2" },
        .{ ".c index lines @11,[expr {10 + $bh + 3}]", "5" },
        // The wrap breaks with the widths of each font.
        .{ ".c delete all; .c create text 0 0 -anchor nw -width 100 -font {Helvetica 10} -text {aa bb cc}; .c create text 0 0 -anchor nw -width 100 -font {Helvetica 10} -spans {{{aa }} {{bb cc} font {Helvetica 40}}}; lassign [size 6] - h1; lassign [size 7] - h2; lassign [.c bbox 7] - - x -; list [expr {$h1 < 30}] [expr {$h2 > 100}] [expr {$x <= 102}]", "1 1 1" },
    });
    // The caret at the change of the font is at the end of the small text.
    _ = try h.eval(
        \\.c delete all
        \\.c configure -insertbackground red -insertwidth 2
        \\.c create text 10 10 -anchor nw -font {Helvetica 10} -spans {{ab} {cd font {Helvetica 30}}}
        \\.c focus all; focus -force .c; .c icursor all 2; update
    );
    const caret = redBoxes(&h);
    const x = 10 + try std.fmt.parseFloat(f32, try h.eval("expr {$sw - 2}"));
    try t.expect(@abs(caret[0] + 1 - x) <= 2);
    try t.expectApproxEqAbs(try std.fmt.parseFloat(f32, try h.eval("set bh")), caret[3] - caret[1], 2);
}

test "canvas: the exports have a text for each span (ztk#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100
        \\pack .c
        \\.c create text 10 20 -anchor nw -fill {} -spans {{{one }} {two fill #ff0000 font {Helvetica 20 bold} underline 1} {three fill #0000ff}}
        \\update
        \\set svg [.c svg]
        \\set ps [.c postscript]
    );
    try expectAll(&h, &.{
        // The first span has the empty fill of the item, so it is left out.
        .{ "regexp -all {<text} $svg", "2" },
        .{ "regexp {fill=\"#ff0000\"[^>]*>two</text>} $svg", "1" },
        .{ "regexp {fill=\"#0000ff\"[^>]*>three</text>} $svg", "1" },
        .{ "regexp {\\(two\\)} $ps", "1" },
        .{ "regexp {\\(one \\)} $ps", "0" },
        .{ ".c itemconfigure 1 -angle 90; regexp {90 rotate 0 0 moveto \\[\\(two\\)\\] cstringshow} [.c postscript -dialect tk]", "1" },
        // The name of the color map: the fill of the span while it shows.
        .{ "array set cm {#ff0000 SPAN #00ff00 ITEM}; .c itemconfigure 1 -fill #00ff00; set p [.c postscript -colormap cm]; list [regexp SPAN $p] [regexp ITEM $p]", "1 1" },
        .{ ".c itemconfigure 1 -disabledfill #123456 -state disabled; set p [.c postscript -colormap cm]; list [regexp SPAN $p] [regexp ITEM $p]", "0 1" },
    });
}

test "canvas: a turn in a zoomed view gives the pixels of a fresh text, with spans and along a path (#2385)" {
    // Item 1 keeps its layouts over the changes. Item 2 is made with the
    // last options, so it shapes its text for them.
    for ([_][2][]const u8{
        .{ "-text {one two three four} -width 60", "-angle 30 -fill red -anchor nw" },
        .{ "-spans {{one font {Helvetica 18}} { two } {three underline 1 fill blue} { four}} -width 60", "-angle 30 -fill red -anchor nw" },
        .{ "-text {one two} -along p", "-fill red -anchor w" },
        .{ "-spans {{one font {Helvetica 18}} { two}} -along p", "-fill red -anchor w" },
    }) |k| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        var buf: [900]u8 = undefined;
        _ = try h.eval("canvas .c -width 300 -height 200 -background white; pack .c; .c create line 20 150 90 90 200 120 -smooth 1 -tags p; .c view zoom 1.5 0 0");
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c create text 80 60 {s} -tags a; update; .c bbox a; foreach g {{10 80}} {{ catch {{.c itemconfigure a -angle $g}}; update; .c bbox a }}; .c itemconfigure a -angle 0 {s}; update", .{ k[0], k[1] }));
        _ = try h.eval("set kept [ztk::snapshot .c]; set box [.c bbox a]; .c delete a");
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c create text 80 60 {s} -tags a; .c itemconfigure a -angle 0; .c itemconfigure a {s}; .c itemconfigure a -justify left; update", .{ k[0], k[1] }));
        try t.expectEqualStrings("1 1", try h.eval("list [expr {$kept eq [ztk::snapshot .c]}] [expr {$box eq [.c bbox a]}]"));
        // Another text gives another picture, so the picture has the text.
        try t.expectEqualStrings("0", try h.eval(".c delete a; update; expr {$kept eq [ztk::snapshot .c]}"));
    }
}

test "canvas: new spans of a text drop its shaped lines (#1259)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 300 -height 200 -background white; pack .c; .c view zoom 1.5 0 0; proc shot {args} {.c itemconfigure 1 {*}$args; update; list [.c bbox 1] [ztk::snapshot .c]}; proc new {args} {.c create text 60 40 {*}$args -tags n; .c itemconfigure 1 -state hidden; update; set r [list [.c bbox n] [ztk::snapshot .c]]; .c delete n; .c itemconfigure 1 -state normal; update; set r}; .c create text 60 40 -text {a longer plain text} -fill #123456; update");
    for ([_][]const u8{
        "-spans {{hello fill red font {Helvetica 18}} { world}}",
        "-spans {{hi fill blue}}",
        "-spans {{{a much longer text}} {{ of two spans} underline 1}} -fill red -anchor nw",
        "-spans {} -text {a much longer text of two spans}",
        "-spans {{{one two} fill red}} -width 1e9i",
    }) |o| {
        var buf: [600]u8 = undefined;
        // The old options stay in the item, so the new one gets them too.
        const got = try h.eval(try std.fmt.bufPrint(&buf, "set a [shot {s}]; expr {{$a eq [new -anchor [.c itemcget 1 -anchor] -fill [.c itemcget 1 -fill] {s}]}}", .{ o, o }));
        t.expectEqualStrings("1", got) catch |e| {
            std.debug.print("{s}: box {s}\n", .{ o, try h.eval("lindex $a 0") });
            return e;
        };
    }
}

test "canvas: index @x,y of a text item follows its -transform (ztk#2483)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 300 -height 100; pack .c; .c create text 20 20 -anchor nw -text {Hello wide world} -tags a; update");
    // The same point of the text before and after a move by the transform.
    _ = try h.eval("set plain {}; foreach x {22 50 90 140} {lappend plain [.c index a @$x,28]}");
    _ = try h.eval(".c itemconfigure a -transform {1 0 0 1 30 0}; update; set moved {}; foreach x {52 80 120 170} {lappend moved [.c index a @$x,28]}");
    try t.expectEqualStrings("1", try h.eval("expr {$plain eq $moved && [lindex $plain 0] == 0 && [lindex $plain 3] > 4}"));
    try t.expectEqualStrings("0", try h.eval(".c index a @50,28"));
    // A transform that grows the text two times: the point is two times as far.
    _ = try h.eval(".c itemconfigure a -transform {2 0 0 2 0 0}; update; set big {}; foreach x {22 50 90 140} {lappend big [.c index a @[expr {2 * $x}],56]}");
    try t.expectEqualStrings("1", try h.eval("expr {$plain eq $big}"));
}

test "canvas: a text item takes the new size of its named font at once (ztk#2484)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("font create F -family Helvetica -size -20; canvas .c; pack .c; .c create text 10 10 -anchor nw -font F -text Hello; update; set small [.c bbox 1]");
    _ = try h.eval("font configure F -size -40; update; set big [.c bbox 1]; .c itemconfigure 1 -font F; update");
    try t.expectEqualStrings("1 1", try h.eval("list [expr {$big eq [.c bbox 1]}] [expr {[lindex $big 3] - [lindex $big 1] > 1.6 * ([lindex $small 3] - [lindex $small 1])}]"));
}

test "canvas: a tab of a text item has the glyph of a space, and not the box of a missing one (ztk#2492)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const shape = @import("../text/shape.zig");
    const font = try h.app.fonts.get(.{ .family = "Helvetica", .size = 18 }, 1);
    var blank = try shape.shape(t.allocator, font, " ");
    defer blank.deinit(t.allocator);
    var run = try shape.shapeTabbed(t.allocator, font, "a\tb\tc");
    defer run.deinit(t.allocator);
    try t.expectEqual(5, run.glyphs.len);
    try t.expectEqual(blank.glyphs[0].id, run.glyphs[1].id);
    try t.expectEqual(blank.glyphs[0].id, run.glyphs[3].id);
    try t.expect(run.glyphs[0].id != blank.glyphs[0].id);
    // The places stay: the b is at a tab stop, far right of the a.
    try t.expect(run.glyphs[2].x - run.glyphs[0].x > 40);
}

test "canvas: the exports put the text after a tab at its stop (ztk#2492)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 500 -height 200; pack .c
        \\proc x {} {set r {}; foreach {- x s} [regexp -all -inline {<text x="([^"]*)"[^>]*>([^<]*)} [.c svg]] {lappend r $s [expr {round($x)}]}; return $r}
        \\proc ps {} {set r {}; foreach {- s x} [regexp -all -inline {\(([^)]*)\) ([0-9.]+) \S+ \S+ ztkShow} [.c postscript -dialect ztk]] {lappend r $s [expr {round($x)}]}; return $r}
        \\proc new args {.c delete all; .c create text 40 20 -anchor nw -font {Helvetica -18} {*}$args; update; expr {8 * [font measure {Helvetica -18} 0]}}
    );
    const cases = [_][2][]const u8{
        .{ "set w [new -text \"a\\tb\\t\\tc\"]; expr {[x] eq [list a 40 b [expr {40 + $w}] c [expr {40 + 3 * $w}]]}", "1" },
        .{ "expr {[ps] eq [x]}", "1" },
        // The first piece of a line can be a tab, and the last one too.
        .{ "set w [new -text \"\\ta\\t\"]; expr {[x] eq [list a [expr {40 + $w}]] && [ps] eq [x]}", "1" },
        .{ "set w [new -spans \"{{a\\tb} fill red} {{c\\td} fill blue}\"]; expr {[lrange [x] 0 3] eq [list a 40 b [expr {40 + $w}]] && [lrange [x] 6 7] eq [list d [expr {40 + 2 * $w}]]}", "1" },
        // A text with no tab is one piece at its anchor.
        .{ "new -text {a b}; list [x] [ps]", "{{a b} 40} {{a b} 40}" },
        // A line from right to left has its pieces from left to right.
        .{ "set w [new -text \"\\u05d0\\t\\u05d1\"]; expr {[x] eq [list \\u05d1 40 \\u05d0 [expr {40 + $w}]]}", "1" },
        // A mark goes back over its letter, and the tab keeps its stop.
        .{ "set w [new -text \"e\\u0301\\u0323\\tb\"]; expr {[lindex [x] 3] == 40 + $w}", "1" },
    };
    for (cases) |c| {
        errdefer std.debug.print("case: {s}\n", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(c[0]));
    }
}

test "canvas: a carriage return ends a line of a text item and of a label (ztk#2492)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 200; pack .c; set f {Helvetica -18}; set lh [font metrics $f -linespace]
        \\label .l -font $f -bd 0 -pady 0 -highlightthickness 0
        \\proc n {s} {
        \\  .c delete all; set i [.c create text 10 10 -anchor nw -font $::f -text $s]; lassign [.c bbox $i] a b c d
        \\  .l configure -text $s
        \\  list [expr {round(double($d - $b) / $::lh)}] [expr {round(double([winfo reqheight .l]) / $::lh)}] [.c index $i @250,[expr {10 + $::lh / 2}]] [.c index $i @250,190]
        \\}
    );
    // The lines and the indices of wish 8.6.14 and 9.1.0.
    for ([_][2][]const u8{
        .{ "n \"a\\nb\"", "2 2 1 3" },
        .{ "n \"a\\rb\"", "2 2 1 3" },
        .{ "n \"a\\r\\nb\"", "3 3 1 4" },
        .{ "n \"a\\n\\rb\"", "3 3 1 4" },
        .{ "n \"a\\r\"", "1 1 2 2" },
        .{ "n \"a\\n\"", "2 2 1 2" },
        .{ "n \"a\\vb\"", "1 1 3 3" },
        .{ "set i [.c create text 9 9 -text \"a\\r\"]; .c icursor $i end; .c insert $i insert b; .c dchars $i 0; string length [.c itemcget $i -text]", "2" },
    }) |c| {
        errdefer std.debug.print("case: {s}\n", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(c[0]));
    }
}

test "canvas: a text item draws the underline and the overstrike of its font (ztk#2490)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 300 -height 120 -background white -highlightthickness 0; pack .c; .c create text 10 30 -anchor nw -text {Over strike} -font {Helvetica 24} -fill black -tags a; update");
    // The dark pixels of each row of the picture: a line of the font is a row that is dark from the left of the text to its right.
    _ = try h.eval(
        \\image create photo shot
        \\proc rows {} {
        \\    update; shot put [ztk::snapshot .c]
        \\    lassign [.c bbox a] x0 y0 x1 y1
        \\    set full {}
        \\    for {set y 0} {$y < 120} {incr y} {
        \\        set n 0
        \\        for {set x [expr {$x0 + 3}]} {$x < $x1 - 3} {incr x} {if {[lindex [shot get $x $y] 0] < 128} {incr n}}
        \\        if {$n == $x1 - $x0 - 6} {lappend full $y}
        \\    }
        \\    return $full
        \\}
        \\set plain [rows]
        \\.c itemconfigure a -font {Helvetica 24 underline}; set under [rows]
        \\.c itemconfigure a -font {Helvetica 24 overstrike}; set over [rows]
        \\.c itemconfigure a -font {Helvetica 24 underline overstrike}; set both [rows]
        \\font create Named -family Helvetica -size 24 -overstrike 1
        \\.c itemconfigure a -font Named; set named [rows]
    );
    // Each line is as thick as the font says: two pixels at this size, as
    // the line of a label (ztk#1043).
    try t.expectEqualStrings("0 2 2 4", try h.eval("list [llength $plain] [llength $under] [llength $over] [llength $both]"));
    // A span with an underline, and -underline of a character, use the
    // same line of the font.
    try t.expectEqualStrings("1", try h.eval(".c itemconfigure a -font {Helvetica 24} -spans {{{Over strike} underline 1}}; expr {[rows] eq $under}"));
    _ = try h.eval(".c itemconfigure a -spans {}; .c itemconfigure a -text {Over strike}");
    // The overstrike is above the underline, inside of the letters, and a named font gives it too.
    try t.expectEqualStrings("1 1 1", try h.eval("list [expr {[lindex $over 0] < [lindex $under 0] - 4}] [expr {$both eq [concat $over $under]}] [expr {$named eq $over}]"));
    // A turned text has the lines too.
    _ = try h.eval(".c itemconfigure a -font {Helvetica 24} -angle 20; update; set p2 [ztk::snapshot .c]; .c itemconfigure a -font {Helvetica 24 underline}; update; set u2 [ztk::snapshot .c]; .c itemconfigure a -font {Helvetica 24 overstrike}; update; set o2 [ztk::snapshot .c]");
    try t.expectEqualStrings("0 0 0", try h.eval("list [expr {$p2 eq $u2}] [expr {$p2 eq $o2}] [expr {$u2 eq $o2}]"));
}

// ---- The level of detail (ztk#1269) ----

test "canvas: a tiny item with a clip shows only the part inside the clip" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\for {set i 0} {$i < 400} {incr i} {
        \\    set x [expr {20 + ($i % 20) * 640}]; set y [expr {20 + ($i / 20) * 640}]
        \\    .c create rectangle $x $y [expr {$x+20}] [expr {$y+40}] -fill #000000 -outline {} -tags cut$i
        \\    .c create rectangle $x $y [expr {$x+40}] [expr {$y+40}] -fill #cc0000 -outline {} -tags all -clip cut$i
        \\}
        \\.c view zoom 0.015625; .c view center 6400 6400; update
    );
    const half = 255 - meanColor(&h)[1];
    _ = try h.eval(".c delete all; for {set i 0} {$i < 400} {incr i} {set x [expr {20 + ($i % 20) * 640}]; set y [expr {20 + ($i / 20) * 640}]; .c create rectangle $x $y [expr {$x+20}] [expr {$y+40}] -fill #cc0000 -outline {}}; update");
    const want = 255 - meanColor(&h)[1];
    // 400 areas of 800 units at 1/64 are 78 of the 40,000 pixels.
    try t.expectApproxEqAbs(0.498, want, 0.05);
    try t.expectApproxEqAbs(want, half, 0.35 * want);
}

/// The mean color of the canvas .c in the last frame.
fn meanColor(h: *Harness) [3]f64 {
    const img = h.head.image(h.win).?;
    const g = h.app.find(".c").?.geom;
    var sum: [3]f64 = .{ 0, 0, 0 };
    for (@intCast(g.y)..@intCast(g.y + g.h)) |y| for (@intCast(g.x)..@intCast(g.x + g.w)) |x| {
        for (&sum, img.pixels[(y * img.width + x) * 4 ..][0..3]) |*v, b| v.* += @floatFromInt(b);
    };
    for (&sum) |*v| v.* /= @floatFromInt(g.w * g.h);
    return sum;
}

test "canvas: 10,000 items under one device pixel paint one box quad each and no mesh" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The least zoom of a view is 1/64: 12 units are 0.19 of a pixel.
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\proc fill {n make} {
        \\    .c delete all
        \\    for {set i 0} {$i < $n} {incr i} {
        \\        set x [expr {20 + ($i % 100) * 125}]; set y [expr {20 + ($i / 100) * 125}]
        \\        eval $make
        \\    }
        \\    .c view zoom 0.015625; .c view center 6400 6400; update
        \\}
    );
    const kinds = [_][]const u8{
        ".c create rectangle $x $y [expr {$x+12}] [expr {$y+12}] -fill #cc0000 -outline {}",
        ".c create polygon $x $y [expr {$x+12}] $y [expr {$x+6}] [expr {$y+12}] -fill #cc0000 -outline {}",
        ".c create oval $x $y [expr {$x+12}] [expr {$y+8}] -fill #cc0000 -outline {}",
        ".c create path \"M $x $y h 12 v 12 z\" -fill #cc0000 -outline {}",
        ".c create line $x $y [expr {$x+12}] [expr {$y+12}] -fill #cc0000",
        ".c create text $x $y -text a -fill #cc0000",
    };
    for (kinds) |k| {
        var buf: [300]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill 10000 {{{s}}}", .{k}));
        const sc = h.app.lastScene();
        var n: usize = 0;
        for (sc.quads.items) |q| {
            try t.expectEqual(@backingInt(scene.Kind.box), q.kind);
            if (q.fill[0] == 0.8 and q.fill[1] == 0) {
                n += 1;
                try t.expect(q.fill[3] > 0 and q.fill[3] < 1);
                try t.expectEqual([2]f32{ 1, 1 }, q.rect[2..4].*);
            }
        }
        try t.expectEqual(@as(usize, 10000), n);
        try t.expectEqual(@as(usize, 0), sc.mesh_idx.items.len);
    }
    // The box, the search, and the pick are the ones of the item.
    _ = try h.eval("fill 100 {" ++ kinds[0] ++ "}");
    try expectAll(&h, &.{
        // On Windows, the box of a rectangle with no outline is a pixel
        // larger on each side, as in Tk (canvRect-5.1).
        .{ "proc system name { set ::ztk::priv::windowingsystem $name; fill 100 {" ++ kinds[0] ++ "}; .c bbox all }; system win32", "19 19 12408 33" },
        .{ "system x11", "20 20 12407 32" },
        .{ "llength [.c find overlapping 0 0 1000 1000]", "8" },
        .{ "set a [.c find withtag all]; expr {[.c pick 26 26 -halo 0] == [lindex $a 0] && [.c pick 40 40 -halo 0] eq {}}", "1" },
        .{ "expr {[.c find closest 150 25] == [lindex $a 1]}", "1" },
    });
}

test "canvas: a tiny shape with a white fill and a black outline does not vanish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\proc fill {make fill} {
        \\    .c delete all
        \\    for {set i 0} {$i < 400} {incr i} {
        \\        set x [expr {20 + ($i % 20) * 640}]; set y [expr {20 + ($i / 20) * 640}]
        \\        {*}[subst $make] -fill $fill -outline black
        \\    }
        \\    .c view zoom 0.015625; .c view center 6400 6400; update
        \\}
    );
    for ([_][]const u8{
        ".c create rectangle $x $y [expr {$x+40}] [expr {$y+40}]",
        ".c create oval $x $y [expr {$x+40}] [expr {$y+40}]",
        ".c create polygon $x $y [expr {$x+40}] $y [expr {$x+20}] [expr {$y+40}]",
        ".c create arc $x $y [expr {$x+40}] [expr {$y+40}] -extent 200 -style chord",
        ".c create arc $x $y [expr {$x+40}] [expr {$y+40}] -extent 200 -style pieslice",
        ".c create path {M $x $y h 40 v 40 z}",
    }) |k| {
        errdefer std.debug.print("shape: {s}\n", .{k});
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill {{{s}}} {{}}", .{k}));
        const hollow = 255 - meanColor(&h)[0];
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill {{{s}}} white", .{k}));
        const white = 255 - meanColor(&h)[0];
        try t.expect(hollow > 0);
        // Eight or nine steps of 255 in a pixel: one step is rounding.
        try t.expect(white > 0.8 * hollow);
    }
    // The outline of these is thin here, so a red shape stays red.
    for ([_][]const u8{
        ".c create polygon $x $y [expr {$x+56}] $y [expr {$x+56}] [expr {$y+56}] $x [expr {$y+56}]",
        ".c create arc $x $y [expr {$x+56}] [expr {$y+56}] -extent 200 -style pieslice",
        ".c create path {M $x $y h 56 v 56 h -56 z}",
    }) |k| {
        errdefer std.debug.print("shape: {s}\n", .{k});
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill {{{s}}} red", .{k}));
        const red = meanColor(&h);
        try t.expect(255 - red[1] > 0.5);
        try t.expect(255 - red[0] < 0.25 * (255 - red[1]));
    }
}

test "canvas: a tiny shape whose heights differ in the last digits paints and ends" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200; pack .c; .c view zoom 0.05
        \\.c create polygon 0 100 10 100.00000000000001 4 100 8 100.00000000000001 2 100 -fill red -outline {}
        \\.c create path {M 0 100 L 10 100.00000000000001 L 4 100 L 8 100.00000000000001 L 2 100 z} -fill red -outline {}
        \\update
    );
}

test "canvas: the mean color of items under one device pixel is the color of their area" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\proc fill {make} {
        \\    .c delete all
        \\    for {set i 0} {$i < 10000} {incr i} {
        \\        set x [expr {8 + ($i % 100) * 128}]; set y [expr {8 + ($i / 100) * 128}]
        \\        eval $make
        \\    }
        \\    .c view zoom 0.015625; .c view center 6400 6400; update
        \\}
    );
    // Each item has its own 2 by 2 pixels. The mean of the paint is the
    // background with the area of the item over 4 pixels of its color.
    const px = 1.0 / 4096.0;
    const kinds = [_]struct { []const u8, f64 }{
        .{ ".c create rectangle $x $y [expr {$x+56}] [expr {$y+56}] -fill #cc0000 -outline {}", 56 * 56 * px },
        .{ ".c create polygon $x $y [expr {$x+56}] $y [expr {$x+28}] [expr {$y+56}] -fill #cc0000 -outline {}", 28 * 56 * px },
        .{ ".c create oval $x $y [expr {$x+56}] [expr {$y+40}] -fill #cc0000 -outline {}", std.math.pi * 28 * 20 * px },
        .{ ".c create arc $x $y [expr {$x+56}] [expr {$y+56}] -extent 90 -fill #cc0000 -outline {}", std.math.pi / 4.0 * 28 * 28 * px },
        .{ ".c create path \"M $x $y h 56 v 56 z m 0 0\" -fill #cc0000 -outline {}", 28 * 56 * px },
        .{ ".c create line $x $y [expr {$x+48}] $y -width 4 -fill #cc0000", 48 * 4 * px },
        .{ ".c create polygon $x $y [expr {$x+50}] $y [expr {$x+50}] [expr {$y+50}] $x [expr {$y+50}] -fill {} -outline #cc0000 -width 4", 200 * 4 * px },
    };
    for (kinds) |k| {
        var buf: [400]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill {{{s}}}", .{k[0]}));
        try t.expectEqual(@as(usize, 0), h.app.lastScene().mesh_idx.items.len);
        const m = meanColor(&h);
        try t.expectApproxEqAbs(255 - k[1] / 4 * 51, m[0], 2);
        try t.expectApproxEqAbs(255 - k[1] / 4 * 255, m[1], 2);
    }
}

test "canvas: a small shape of parts that turn against each other does not vanish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\proc fill {make} {
        \\    .c delete all
        \\    for {set i 0} {$i < 10000} {incr i} {
        \\        set x [expr {8 + ($i % 100) * 128}]; set y [expr {8 + ($i / 100) * 128}]
        \\        eval $make
        \\    }
        \\    .c view zoom 0.015625; .c view center 6400 6400; update
        \\}
    );
    // Each item has its own 2 by 2 pixels, and the area of its ink. The
    // second paint of each kind of parts turns one part the other way.
    const kinds = [_]struct { []const u8, f64 }{
        .{ "path \"M$x $y h16 v16 h-16 Z m24 0 v16 h16 v-16 Z\" -fill #cc0000 -outline {}", 512 },
        .{ "path \"M$x $y h16 v16 h-16 Z m24 0 h16 v16 h-16 Z\" -fill #cc0000 -outline {}", 512 },
        .{ "path \"M$x $y h16 v16 h-16 Z m24 0 v16 h16 v-16 Z\" -fill #cc0000 -outline {} -fillrule evenodd", 512 },
        .{ "path \"M$x $y h16 v16 h-16 Z m24 0 h16 v16 h-16 Z\" -fill #cc0000 -outline {} -fillrule evenodd", 512 },
        .{ "path \"M$x $y h40 v40 h-40 Z m10 10 h20 v20 h-20 Z\" -fill #cc0000 -outline {} -fillrule evenodd", 1200 },
        .{ "path \"M$x $y h40 v40 h-40 Z m10 10 h20 v20 h-20 Z\" -fill #cc0000 -outline {}", 1600 },
        .{ "path \"M$x $y h40 v40 h-40 Z m10 10 v20 h20 v-20 Z\" -fill #cc0000 -outline {}", 1200 },
        .{ "polygon $x $y [expr {$x+40}] [expr {$y+40}] [expr {$x+40}] $y $x [expr {$y+40}] -fill #cc0000 -outline {}", 800 },
        .{ "polygon $x $y [expr {$x+40}] [expr {$y+40}] [expr {$x+40}] [expr {$y+40}] [expr {$x+40}] $y [expr {$x+40}] $y $x [expr {$y+40}] -fill #cc0000 -outline {}", 800 },
        .{ "path \"M$x $y h40 v4 h-40 Z m0 40 h40 v-4 h-40 Z\" -fill #cc0000 -outline {}", 320 },
        // A shape with no area shows its outline.
        .{ "polygon $x $y [expr {$x+40}] $y [expr {$x+20}] $y -fill #cc0000 -outline #cc0000 -width 8", 320 },
    };
    for (kinds, 0..) |k, n| {
        var buf: [400]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "fill {{.c create {s}}}", .{k[0]}));
        try t.expectEqual(@as(usize, 0), h.app.lastScene().mesh_idx.items.len);
        const m = meanColor(&h);
        errdefer std.debug.print("kind {d}: {any}\n", .{ n, m });
        try t.expectApproxEqAbs(255 - k[1] / 4096 / 4 * 255, m[1], 0.6);
    }
}

test "canvas: an item under one device pixel paints in full after a zoom in, and a stipple paints in full at each zoom" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 200 -highlightthickness 0 -background white
        \\pack .c
        \\.c create polygon 0 0 12 0 6 12 -fill #cc0000 -outline {} -tags p
        \\.c view center 0 0; update
    );
    const first = try sceneBytes(&h);
    defer t.allocator.free(first);
    try t.expect(h.app.lastScene().mesh_idx.items.len > 0);
    _ = try h.eval(".c view zoom 0.05; .c view center 0 0; update");
    try t.expectEqual(@as(usize, 0), h.app.lastScene().mesh_idx.items.len);
    // A new color of the small item, then the first zoom again.
    _ = try h.eval(".c itemconfigure p -fill #00cc00; update; .c itemconfigure p -fill #cc0000; .c view zoom 20; .c view center 0 0; update");
    const back = try sceneBytes(&h);
    defer t.allocator.free(back);
    try t.expectEqualSlices(u8, first, back);
    _ = try h.eval(".c itemconfigure p -stipple gray50; .c view zoom 0.05; .c view center 0 0; update");
    for (h.app.lastScene().quads.items) |q| {
        if (q.fill[0] == 0.8 and q.fill[1] == 0 and q.fill[3] < 1 and q.fill[3] > 0 and q.kind == @backingInt(scene.Kind.box)) return error.TestUnexpectedResult;
    }
}

test "canvas: artboard sizes, at, and the paint under the items (#1267)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 60 -height 40 -highlightthickness 0 -borderwidth 0 -background gray");
    // Each paper size in each orientation, in canvas units of 96 to the
    // inch, at -origin.
    const cases = [_][3][]const u8{
        .{ "A3", "portrait", "10 20 1132.51968503937 1607.4015748031495" }, .{ "A3", "landscape", "10 20 1597.4015748031495 1142.51968503937" },
        .{ "A4", "portrait", "10 20 803.7007874015748 1142.51968503937" },  .{ "A4", "landscape", "10 20 1132.51968503937 813.7007874015748" },
        .{ "A5", "portrait", "10 20 569.3700787401575 813.7007874015748" }, .{ "A5", "landscape", "10 20 803.7007874015748 579.3700787401575" },
        .{ "Letter", "portrait", "10 20 826 1076" },                        .{ "Letter", "landscape", "10 20 1066 836" },
        .{ "Legal", "portrait", "10 20 826 1364" },                         .{ "Legal", "landscape", "10 20 1354 836" },
        .{ "{100 50}", "portrait", "10 20 60 120" },                        .{ "{100 50}", "landscape", "10 20 110 70" },
    };
    for (cases, 0..) |c, i| {
        var buf: [200]u8 = undefined;
        const script = try std.fmt.bufPrint(&buf, ".c artboard create s{d} -size {s} -orientation {s} -origin {{10 20}}; .c artboard cget s{d} -box", .{ i, c[0], c[1], i });
        try t.expectEqualStrings(c[2], try h.eval(script));
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c artboard delete s{d}", .{i}));
    }
    // With no orientation a list of a width and a height stays as given,
    // and a paper stands upright. An empty value takes the turn back.
    try t.expectEqualStrings("0 0 800 600", try h.eval(".c artboard create s -size {800 600}; .c artboard cget s -box"));
    try t.expectEqualStrings("", try h.eval(".c artboard cget s -orientation"));
    try t.expectEqualStrings("0 0 600 800", try h.eval(".c artboard configure s -orientation portrait; .c artboard cget s -box"));
    try t.expectEqualStrings("0 0 800 600", try h.eval(".c artboard configure s -orientation {}; .c artboard cget s -box"));
    try t.expectEqualStrings("0 0 816 1056", try h.eval(".c artboard configure s -size Letter; .c artboard cget s -box"));
    try t.expectEqualStrings("0 0 600 800", try h.eval(".c artboard configure s -size {600 800}; .c artboard cget s -box; .c artboard cget s -box"));
    _ = try h.eval(".c artboard delete s");
    try t.expectEqualStrings("", try h.eval(".c artboard names"));
    // -box orders its corners; `at` gives the top visible artboard.
    _ = try h.eval(".c artboard create p -box {40 30 0 0} -fill red; .c artboard create q -box {20 10 30 20} -fill blue");
    try t.expectEqualStrings("0 0 40 30", try h.eval(".c artboard cget p -box"));
    try t.expectEqualStrings("q p {}", try h.eval("list [.c artboard at 25 15] [.c artboard at 5 5] [.c artboard at 50 35]"));
    _ = try h.eval(".c artboard configure q -visible 0");
    try t.expectEqualStrings("p", try h.eval(".c artboard at 25 15"));
    // An artboard is no item, and draws under the items.
    try t.expectEqualStrings("", try h.eval(".c find all"));
    _ = try h.eval(".c create rectangle 30 0 60 40 -fill green -outline {}; image create photo ab; .c image ab");
    try t.expectEqualStrings("255 0 0|0 128 0|128 128 128", try h.eval("join [list [ab get 5 5] [ab get 35 5] [ab get 10 35]] |"));
    try t.expectEqualStrings("bad size \"B5\": must be A3, A4, A5, Letter, Legal, or a list of a width and a height", try h.evalError(".c artboard create r -size B5"));
    try t.expectEqualStrings("artboard \"p\" already exists", try h.evalError(".c artboard create p"));
    try t.expectEqualStrings("artboard \"r\" does not exist", try h.evalError(".c artboard cget r -box"));
    // The export of an artboard: its box is the area, and its fill
    // is under the items.
    _ = try h.eval(".c artboard configure p -box {10 20 110 70} -fill #ff0000");
    try t.expectEqualStrings("1 1", try h.eval("set s [.c svg -artboard p]; list [regexp {viewBox=\"0 0 100 50\"} $s] [regexp -nocase {ff0000|255,0,0} $s]"));
    try t.expectEqualStrings("artboard \"none\" does not exist", try h.evalError(".c svg -artboard none"));
    try t.expectEqualStrings("", try h.eval(".c artboard names; .c artboard delete p q; .c artboard names"));
}

test "canvas: a script keeps the names of deleted artboards, and a bad artboard changes nothing (ztk#1267)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c artboard create page-one -size A5 -origin {1 2} -fill red; .c artboard create page-two -box {0 0 10 10}");
    // The list keeps its names after the artboards are gone, and new
    // names do not write over them.
    try t.expectEqualStrings("page-one page-two", try h.eval("set l [.c artboard names]; .c artboard delete page-one page-two; .c artboard create xxxxxxxx; .c artboard create yyyyyyyy; join $l"));
    _ = try h.eval(".c artboard delete xxxxxxxx yyyyyyyy; .c artboard create p -size {100 50} -origin {1 2} -fill red");
    // Each value before the bad one stays unset too.
    _ = try h.eval("set was [.c artboard configure p]");
    for ([_][2][]const u8{
        .{ "-fill blue -visible maybe", "expected boolean value but got \"maybe\"" },
        .{ "-fill blue -box {5 5 5 9}", "the box of an artboard needs a finite width and height above 0" },
        .{ "-visible 0 -origin {1.7e308 0} -size {1.7e308 1}", "the box of an artboard needs a finite width and height above 0" },
        .{ "-box {-1.7e308 0 1.7e308 1}", "the box of an artboard needs a finite width and height above 0" },
        .{ "-size {0 5}", "bad size \"0 5\": must be A3, A4, A5, Letter, Legal, or a list of a width and a height" },
        .{ "-fill blue -origin", "value for \"-origin\" missing" },
    }) |c| {
        var buf: [160]u8 = undefined;
        try t.expectEqualStrings(c[1], try h.evalError(try std.fmt.bufPrint(&buf, ".c artboard configure p {s}", .{c[0]})));
        try t.expectEqualStrings("1", try h.eval("expr {[.c artboard configure p] eq $was}"));
        // A word with no value is a wrong count of words for create.
        if (std.mem.endsWith(u8, c[0], "-origin")) continue;
        try t.expectEqualStrings(c[1], try h.evalError(try std.fmt.bufPrint(&buf, ".c artboard create q {s}", .{c[0]})));
        try t.expectEqualStrings("p", try h.eval(".c artboard names"));
    }
    try t.expectEqualStrings("an artboard needs a name", try h.evalError(".c artboard create {}"));
    // A bad subcommand has its own message, with a name or with none.
    for ([_][]const u8{ ".c artboard foo", ".c artboard foo p", ".c artboard foo none" }) |c| {
        try t.expectEqualStrings("bad artboard command \"foo\": must be at, cget, configure, create, delete, or names", try h.evalError(c));
    }
    // An artboard with no box: `at` skips it, and an export has no area.
    _ = try h.eval(".c artboard delete p; .c artboard create none");
    try t.expectEqualStrings("0 0 0 0|", try h.eval("join [list [.c artboard cget none -box] [.c artboard at 0 0]] |"));
    try t.expectEqualStrings("the area is empty", try h.evalError(".c svg -artboard none"));
    try t.expectEqualStrings("the area is empty", try h.evalError(".c pdf -artboard none"));
}

test "canvas: pdf -artboard gives a page of the paper size (ztk#1267)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -scrollregion {0 0 50 50}; .c artboard create p -size Letter -origin {-40 30}");
    // Letter is 612 by 792 points, and the scroll region does not count.
    try t.expect(std.mem.indexOf(u8, try h.eval(".c pdf -artboard p"), "/MediaBox [0 0 612 792]") != null);
    _ = try h.eval(".c artboard configure p -orientation landscape");
    try t.expect(std.mem.indexOf(u8, try h.eval(".c pdf -artboard p"), "/MediaBox [0 0 792 612]") != null);
}

test "canvas: an artboard follows the zoom and the scroll of the view (ztk#1267)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 80 -height 60 -highlightthickness 0 -borderwidth 0 -background #0000ff; pack .c; .c artboard create p -box {10 10 20 20} -fill #ff0000; .c configure -zoom 2; update");
    // At the zoom 2 the box has the window pixels 20 to 40.
    const look = "update; image create photo s -data [ztk::snapshot .c]; set r {}; foreach {x y} $pts {lappend r [lindex [s get $x $y] 0]}; set r";
    try t.expectEqualStrings("0 255 255 0", try h.eval("set pts {17 17 22 22 37 37 42 42}; " ++ look));
    // A scroll by 5 canvas units moves it by 10 pixels, in a new paint and
    // in the paint that the canvas keeps for the next scroll.
    try t.expectEqualStrings("0 255 255 0", try h.eval(".c scan mark 0 0; .c scan dragto -10 -10 1; set pts {7 7 12 12 27 27 32 32}; " ++ look));
    try t.expectEqualStrings("0 255 255 0", try h.eval(".c scan mark 0 0; .c scan dragto -4 -4 1; set pts {3 3 8 8 23 23 28 28}; " ++ look));
}

test "canvas: -clip cuts an item to the shape of another, which does not draw" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create oval 20 20 100 100 -fill black -outline {} -tags c1
        \\.c create polygon 110 10 190 10 150 110 -fill black -tags c2
        \\.c create rectangle 10 10 190 110 -fill red -outline {} -clip c1 -tags r
        \\update
    );
    try t.expectEqualStrings("c1", try h.eval(".c itemcget r -clip"));
    // Inside the circle: the red of the rectangle.
    try t.expectEqual([3]u8{ 255, 0, 0 }, canvasPixel(&h, 60, 60));
    // A corner of the box of the circle, outside it: no red, and no black
    // of the clip item.
    try t.expectEqual([3]u8{ 255, 255, 255 }, canvasPixel(&h, 24, 24));
    // Outside the clip: white. The polygon is no clip and draws.
    try t.expectEqual([3]u8{ 255, 255, 255 }, canvasPixel(&h, 105, 60));
    try t.expectEqual([3]u8{ 0, 0, 0 }, canvasPixel(&h, 150, 30));
    // A clip by a polygon (a mesh), then no clip: the rectangle is whole.
    _ = try h.eval(".c itemconfigure r -clip c2; update");
    try t.expectEqual([3]u8{ 255, 0, 0 }, canvasPixel(&h, 150, 30));
    // The circle is no clip now, and draws again.
    try t.expectEqual([3]u8{ 0, 0, 0 }, canvasPixel(&h, 60, 60));
    _ = try h.eval(".c delete c2; update");
    try t.expectEqual([3]u8{ 255, 0, 0 }, canvasPixel(&h, 15, 100));
}

test "canvas: -clip cuts a wide line along the edge of the clip, not across the line (#2605)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create polygon 40 0 160 0 100 120 -fill black -tags c1
        \\.c create line 0 40 200 40 -width 40 -fill red -clip c1
        \\update
    );
    // The left edge of the clip is at x 50 for y 20, and at x 70 for y 60.
    for ([_]struct { usize, usize, bool }{ .{ 54, 24, true }, .{ 146, 24, true }, .{ 63, 55, false }, .{ 137, 55, false }, .{ 73, 55, true }, .{ 127, 55, true } }) |c| {
        const want: [3]u8 = if (c[2]) .{ 255, 0, 0 } else .{ 255, 255, 255 };
        try t.expectEqual(want, canvasPixel(&h, c[0], c[1]));
    }
}

test "canvas: svg writes a -clip as a clipPath, and leaves the clip out (#2605)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const svg = try h.eval(
        \\canvas .c
        \\.c create rectangle 10 10 50 50 -fill gold -tags a
        \\.c create rectangle 0 0 90 90 -fill red -outline {} -clip a
        \\.c create polygon 0 0 9 0 9 9 -fill gold -transform {2 0 0 2 5 6} -tags b
        \\.c create line 0 5 90 5 -fill blue -clip b
        \\.c create text 5 5 -anchor nw -text hi -clip a
        \\.c svg -x 0 -y 0 -width 100 -height 100
    );
    for ([_][]const u8{
        "<defs><clipPath id=\"c1\"><path d=\"M10 10 L50 10 L50 50 L10 50 Z\" clip-rule=\"evenodd\"/></clipPath></defs>\n<g clip-path=\"url(#c1)\">",
        // The matrix of the clip, the clip, and the matrix back.
        "<g transform=\"matrix(2 0 0 2 5 6)\">\n<defs><clipPath id=\"c2\">",
        "<g clip-path=\"url(#c2)\">\n<g transform=\"matrix(0.5 0 0 0.5 -2.5 -3)\">\n<path d=\"M0 5 L90 5\"",
        // A text has the box of the clip.
        "<clipPath id=\"c3\"><rect",
    }) |part| if (std.mem.indexOf(u8, svg, part) == null) {
        std.debug.print("no {s}\nin {s}\n", .{ part, svg });
        return error.Missing;
    };
    try t.expect(std.mem.indexOf(u8, svg, "#ffd700") == null);
    try t.expectEqual(std.mem.count(u8, svg, "<g"), std.mem.count(u8, svg, "</g>"));
}

test "canvas: a change of tags alone changes the picture of a -clip" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -background white -highlightthickness 0; pack .c
        \\.c create rectangle 60 30 140 90 -fill blue -outline {} -tags {a hole}
        \\.c create rectangle 10 10 190 110 -fill red -outline {} -clip hole
        \\proc px {} {image create photo s -data [ztk::snapshot .c]; list [s get 20 20] [s get 100 60]}
        \\update
    );
    const cut = "{255 255 255} {255 0 0}";
    try t.expectEqualStrings(cut, try h.eval("px"));
    // No item has the tag: the rectangle is whole. Then one has it again.
    try t.expectEqualStrings("{255 0 0} {255 0 0}", try h.eval(".c dtag a hole; update; px"));
    try t.expectEqualStrings(cut, try h.eval(".c addtag hole withtag a; update; px"));
}

fn keptCut(h: *Harness, tag: []const u8) ?*@import("../canvas/clipcut.zig").Kept {
    const w = h.app.find(".c").?;
    const d = @import("../canvas/canvas.zig").dataOf(w);
    var it = d.kept_cuts.iterator();
    while (it.next()) |e| {
        for (e.key_ptr.*.tagNames()) |tg| if (std.mem.eql(u8, tg, tag)) return e.value_ptr;
    }
    return null;
}

test "canvas: a -clip keeps its cut, recolors it at a -fill change, and cuts again at a move" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create oval 20 20 100 100 -fill black -outline {} -tags c1
        \\.c create polygon 10 10 190 10 190 110 10 110 -fill red -outline black -clip c1 -tags r
        \\update
    );
    const k1 = keptCut(&h, "r") orelse return error.TestUnexpectedResult;
    const key1 = k1.key.ptr;
    try t.expectEqual([3]u8{ 255, 0, 0 }, canvasPixel(&h, 60, 60));
    // A new fill: the same kept cut, with the new color.
    _ = try h.eval(".c itemconfigure r -fill blue; update");
    try t.expectEqual([3]u8{ 0, 0, 255 }, canvasPixel(&h, 60, 60));
    try t.expectEqual(key1, keptCut(&h, "r").?.key.ptr);
    // A move of the clip: a new cut, at the new place.
    _ = try h.eval(".c move c1 80 0; update");
    try t.expect(keptCut(&h, "r").?.key.ptr != key1);
    try t.expectEqual([3]u8{ 0, 0, 255 }, canvasPixel(&h, 140, 60));
    try t.expectEqual([3]u8{ 255, 255, 255 }, canvasPixel(&h, 40, 60));
    // A delete drops the kept cut.
    _ = try h.eval(".c delete r; update");
    try t.expect(keptCut(&h, "r") == null);
}

test "canvas: the pixels of a kept cut equal those of a new cut, with a gradient fill" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c paint create g -type linear -from {0 0} -to {1 0} -stops {0 #ff9966 1 #6a3093}
        \\.c create polygon 100 5 190 60 100 115 10 60 -fill black -tags c1
        \\.c create polygon 10 10 190 10 190 110 10 110 -fill red -outline black -width 3 -clip c1 -tags r
        \\.c create rectangle 20 20 180 100 -fills {{paint g}} -outline {} -clip c1 -tags gr
        \\update
    );
    const img = h.head.image(h.win).?;
    const first = try t.allocator.dupe(u8, img.pixels);
    defer t.allocator.free(first);
    // Two new fills, then the first again: each from the kept cut.
    _ = try h.eval(".c itemconfigure r -fill blue; update; .c itemconfigure r -fill red; update");
    try t.expect(keptCut(&h, "r") != null);
    try t.expectEqualSlices(u8, first, h.head.image(h.win).?.pixels);
    // The gradient is under the clip, and changes from left to right.
    const left = canvasPixel(&h, 60, 60);
    const right = canvasPixel(&h, 140, 60);
    try t.expect(!std.mem.eql(u8, &left, &right));
    try t.expectEqual([3]u8{ 255, 255, 255 }, canvasPixel(&h, 15, 15));
}

test "canvas: a kept cut drawn in a part of the canvas, then in all of it, has the pixels of a new cut" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 120 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create oval 20 10 180 110 -fill black -outline {} -tags c1
        \\.c create polygon 10 10 190 10 190 110 10 110 -fill red -outline black -width 3 -clip c1 -tags r
        \\update
    );
    const first = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(first);
    // A small item over the clipped one, then its delete: each frame
    // paints only the box of the small item, with the kept cut.
    _ = try h.eval(".c create rectangle 90 50 110 70 -fill green -tags s; update");
    try t.expectEqual([3]u8{ 0, 128, 0 }, canvasPixel(&h, 100, 60));
    _ = try h.eval(".c delete s; update");
    try t.expect(keptCut(&h, "r") != null);
    try t.expectEqualSlices(u8, first, h.head.image(h.win).?.pixels);
    // A paint of the whole canvas from the kept cut.
    _ = try h.eval(".c configure -bg #fefefe; update; .c configure -bg white; update");
    try t.expectEqualSlices(u8, first, h.head.image(h.win).?.pixels);
}

test "canvas: snap to guides, with the grid or a smart guide on the free axis (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("guide1 guide2", try h.eval("canvas .c; list [.c guide create -x 100] [.c guide create -y 50]"));
    // The whole dictionary, with the name at its end.
    try t.expectEqualStrings("x 100.0 y 80.0 item {} kind guide distance 3.0 guides {} name guide1", try h.eval(".c snap 103 80"));
    try t.expectEqualStrings("100.0 50.0", try h.eval("set d [.c snap 103 49]; list [dict get $d x] [dict get $d y]"));
    try t.expectEqualStrings("", try h.eval(".c snap 109 80"));
    // The free axis goes to the grid, or to a smart guide before it.
    try t.expectEqualStrings("100.0 90.0 guide", try h.eval(".c configure -grid 30; set d [.c snap 103 82]; list [dict get $d x] [dict get $d y] [dict get $d kind]"));
    try t.expectEqualStrings("100.0 75.0 {{100.0 75.0 240.0 75.0}}", try h.eval(".c create rectangle 200 75 240 100; set d [.c snap 103 78 -smart edge]; list [dict get $d x] [dict get $d y] [dict get $d guides]"));
    // A corner wins over a guide, and a guide over an outline.
    try t.expectEqualStrings("corner guide", try h.eval(".c configure -grid {}; .c guide create -x 198; list [dict get [.c snap 201 76] kind] [dict get [.c snap 199.5 81 -targets {nearest guide}] kind]"));
    // With -all, the guide is between them.
    try t.expectEqualStrings("corner guide nearest", try h.eval("lmap d [.c snap 201 76 -targets {corner guide nearest} -all] {dict get $d kind}"));
    // A moving box meets two guides with two of its edges.
    try t.expectEqualStrings("3.0 2.0", try h.eval("set d [.c snap 0 0 -box {97 20 117 48}]; list [dict get $d dx] [dict get $d dy]"));
    // The radius is in window pixels at each zoom.
    try t.expectEqualStrings("|guide", try h.eval(".c configure -zoom 2; join [list [.c snap 105 200] [dict get [.c snap 103 200] kind]] |"));
    // An angled guide moves both axes.
    try t.expectEqualStrings("51.000 49.000", try h.eval(".c configure -zoom 1; .c guide delete guide1 guide2 guide3; .c guide create -angle 45 -through {0 100}; set d [.c snap 52 50]; format {%.3f %.3f} [dict get $d x] [dict get $d y]"));
    try t.expectEqualStrings("", try h.eval(".c snap 52 50 -targets {point grid}"));
    // The drag of ztk::canvas moves its box onto a guide.
    _ = try h.eval(".c delete all; .c guide delete guide4; .c guide create -x 100; .c create rectangle 20 20 40 40 -tags box -fill red; pack .c; ztk::canvas drag .c box -snap {-radius 5}; update");
    try t.expectEqualStrings("80.0 30.0 100.0 50.0", try h.eval("event generate .c <Motion> -x 30 -y 30; update; foreach {e x y} {dragpress 30 30 dragmotion 88 40 dragrelease 88 40} {ztk::canvas event .c $e $x $y 0}; .c coords box"));
}

test "canvas: the options of a guide, and errors that change nothing (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c guide create -angle 45 -through {0 100}");
    try t.expectEqualStrings("{-angle 30.0} {-through {0.0 100.0}} {-x {}} {-y {}}", try h.eval(".c guide configure guide1 -angle 30; .c guide configure guide1"));
    try t.expectEqualStrings("{} 12.5", try h.eval(".c guide configure guide1 -y 12.5; list [.c guide cget guide1 -angle] [.c guide cget guide1 -y]"));
    const one = "a guide needs one of -x, -y, or -angle with -through";
    for ([_][2][]const u8{
        .{ "configure guide1 -angle 30", one },
        .{ "configure guide1 -x 1 -y 2", one },
        .{ "configure guide1 -x 5 -y", "value for \"-y\" missing" },
        .{ "configure guide1 -x NaN", "expected floating-point number but got \"NaN\"" },
        .{ "configure guide1 -x Inf", "expected floating-point number but got \"Inf\"" },
        .{ "configure guide1 -angle 1 -through 5", "bad point \"5\": must be x y" },
        .{ "configure guide1 -z 1", "bad option \"-z\": must be -angle, -through, -x, or -y" },
        .{ "create", one },
        .{ "create -through {1 2}", one },
        .{ "cget guide2 -x", "guide \"guide2\" does not exist" },
        .{ "cget guide01 -x", "guide \"guide01\" does not exist" },
        .{ "cget guide+1 -x", "guide \"guide+1\" does not exist" },
        .{ "cget guide -x", "guide \"guide\" does not exist" },
        .{ "cget guide99999999999999999999 -x", "guide \"guide99999999999999999999\" does not exist" },
        .{ "layer nosuch", "layer \"nosuch\" doesn't exist" },
        .{ "layer default", "the layer \"default\" of the guides needs -space screen" },
        .{ "flip guide1", "bad guide command \"flip\": must be cget, configure, create, delete, layer, or names" },
    }) |c| {
        var buf: [160]u8 = undefined;
        try t.expectEqualStrings(c[1], try h.evalError(try std.fmt.bufPrint(&buf, ".c guide {s}", .{c[0]})));
        try t.expectEqualStrings("guide1 12.5 {}", try h.eval("list [.c guide names] [.c guide cget guide1 -y] [.c guide layer]"));
    }
    // A name never comes back, and the list outlives the guides.
    try t.expectEqualStrings("guide1 guide2", try h.eval("set l [.c guide names]; .c guide delete guide1 nosuch; list $l [.c guide create -x 1]"));
    // Far places draw nothing and give no snap.
    try t.expectEqualStrings("", try h.eval(".c layer create marks -space screen; .c guide layer marks; .c guide configure guide2 -x 1e308; .c guide create -y -1e308; .c guide create -angle 10 -through {1e300 -1e300}; pack .c; update; .c snap 5 5"));
    try t.expectEqualStrings("too many guides: a canvas has at most 1000", try h.evalError("while 1 {.c guide create -x 1}"));
    try t.expectEqualStrings("1000", try h.eval("llength [.c guide names]"));
}

test "canvas: a guide draws in its screen layer only (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 80 -height 60 -highlightthickness 0 -borderwidth 0 -background #ffffff; pack .c; .c create rectangle 0 0 80 20 -fill #ff0000 -outline {}");
    _ = try h.eval("proc look args {update; image create photo s -data [ztk::snapshot .c]; lmap {x y} $args {s get $x $y}}");
    // With no layer, the pixels are the same as with no guide.
    try t.expectEqualStrings("1", try h.eval("update; set before [ztk::snapshot .c]; .c guide create -x 20; .c guide create -y 40; update; expr {[ztk::snapshot .c] eq $before}"));
    _ = try h.eval(".c layer create marks -space screen; .c guide layer marks");
    // One pixel wide, over the canvas and its items, and a light mix.
    try t.expectEqualStrings("{255 255 255} {255 255 255}", try h.eval("lassign [look 20 30 19 30 21 30 50 40 20 10] on a b flat item; list $a $b"));
    try t.expectEqualStrings("1 1 1", try h.eval("list [expr {$on eq $flat}] [expr {[lindex $on 0] > 128 && [lindex $on 0] < 230}] [expr {$item ne {255 0 0} && [lindex $item 0] > 128}]"));
    // The width stays at a zoom, and the place follows the zoom and a scroll.
    try t.expectEqualStrings("1 1 1", try h.eval(".c configure -zoom 2; lassign [look 40 55 39 55 41 55] m a b; list [expr {$m eq $on}] [expr {$a eq {255 255 255}}] [expr {$b eq {255 255 255}}]"));
    try t.expectEqualStrings("1 1", try h.eval(".c scan mark 0 0; .c scan dragto -4 0 1; lassign [look 36 55 40 55] m a; list [expr {$m eq $on}] [expr {$a eq {255 255 255}}]"));
    // An item of the layer covers the guide, and an angled guide draws.
    try t.expectEqualStrings("{0 0 255} 1 1", try h.eval(".c create rectangle 30 50 44 58 -fill #0000ff -outline {}; .c guide create -angle 45 -through {0 30}; lassign [look 36 55 50 6 60 6] m a b; list $m [expr {$a ne {255 0 0}}] [expr {$b eq {255 0 0}}]"));
    // A hidden layer: no paint and no target, unless -visible 0.
    try t.expectEqualStrings("|guide", try h.eval(".c layer configure marks -visible 0; join [list [.c snap 21 200 -targets guide] [dict get [.c snap 21 200 -targets guide -visible 0] kind]] |"));
    try t.expectEqualStrings("{255 255 255}", try h.eval("look 36 55"));
    // The guides lose a layer that is deleted, also when its id comes back.
    try t.expectEqualStrings("{} {}", try h.eval(".c layer configure marks -visible 1; .c layer delete marks; set a [.c guide layer]; .c layer create other -space screen; list $a [.c guide layer]"));
    try t.expectEqualStrings("{255 255 255}", try h.eval("look 36 55"));
}

test "canvas: snap to the points and the edges of an artboard (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c artboard create page -box {0 0 300 200}; .c artboard create empty; proc at args {set d [.c snap {*}$args]; if {$d eq {}} return; list [dict get $d x] [dict get $d y] [dict get $d kind] [dict get $d name]}");
    try t.expectEqualStrings("300.0 0.0 artboard page", try h.eval("at 297 4"));
    try t.expectEqualStrings("150.0 100.0 artboard page", try h.eval("at 152 97"));
    try t.expectEqualStrings("300.0 77.0 artboard page", try h.eval("at 296 77"));
    // Inside, past the end of an edge, and with other targets: no snap.
    try t.expectEqualStrings("{} {} {}", try h.eval("list [at 77 60] [at 303 220] [at 297 4 -targets {corner guide}]"));
    try t.expectEqualStrings("300.0 77.0 artboard page", try h.eval(".c artboard configure page -visible 0; if {[at 296 77] ne {}} {error {a hidden artboard}}; set r [at 296 77 -visible 0]; .c artboard configure page -visible 1; set r"));
    // The crossing of an edge and a guide.
    try t.expectEqualStrings("300.0 80.0 artboard page", try h.eval(".c guide create -y 80; at 298 77"));
    // The smart guides line up with the page, but it is no part of a gap.
    try t.expectEqualStrings("x 150.0 y 40.0 item {} kind center distance 2.0 guides {{150.0 0.0 150.0 200.0}} name page", try h.eval(".c snap 152 40 -smart center"));
    try t.expectEqualStrings("", try h.eval(".c snap 152 40 -smart center -targets {}"));
    try t.expectEqualStrings("gap -2.0", try h.eval(".c create rectangle 10 10 110 60; .c create rectangle 200 10 260 60; .c artboard create narrow -box {150 0 1000 90}; set d [.c snap 0 0 -box {352 20 402 50} -smart gap]; list [dict get $d kind] [dict get $d dx]"));
}

test "canvas: two lines each within the radius, and the end of an edge (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -grid 30; .c guide create -x 100; .c guide create -y 50; proc at args {set d [.c snap {*}$args]; lmap k {x y kind name} {dict get $d $k}}; proc by args {set d [.c snap 0 0 {*}$args]; list [dict get $d dx] [dict get $d dy]}");
    // The crossing is 9.9 away: each line counts on its own axis, before the grid.
    try t.expectEqualStrings("100.0 50.0 guide guide1", try h.eval("at 93 43"));
    try t.expectEqualStrings("6.0 7.0", try h.eval("by -box {94 43 134 83}"));
    // Two points of the box: the left edge at x 100, the low edge at y 50.
    try t.expectEqualStrings("6.0 -7.0", try h.eval("by -box {94 17 134 57}"));
    // With no second line in the radius, the free axis of a box takes the grid.
    try t.expectEqualStrings("6.0 -2.0", try h.eval("by -box {94 72 134 112}"));
    // The second line comes before a smart guide too.
    try t.expectEqualStrings("100.0 50.0 guide guide1", try h.eval(".c create rectangle 200 44 240 144; at 93 43 -smart edge"));
    // The order of -all: the line, the smart guide, and the grid.
    try t.expectEqualStrings("guide edge grid", try h.eval(".c create rectangle 200 175 240 200; lmap d [.c snap 103 178 -smart edge -all] {dict get $d kind}"));
    // An edge ends at its corner: the grid at y 210 is past it, and 140 is not.
    _ = try h.eval(".c delete all; .c guide delete guide1 guide2; .c configure -grid 70; .c artboard create page -box {0 0 300 200}");
    try t.expectEqualStrings("x 300.0 y 191.0 item {} kind artboard distance 3.0 guides {{300.0 0.0 300.0 200.0}} name page", try h.eval(".c snap 297 191"));
    try t.expectEqualStrings("300.0 140.0 artboard page", try h.eval("at 297 142"));
}

test "canvas: the whole dictionary of a line for a moving box (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c guide create -x 100");
    // A guide draws itself, so it gives no line in `guides`.
    try t.expectEqualStrings("x 100.0 y 20.0 item {} kind guide distance 3.0 guides {} dx 3.0 dy 0.0 name guide1", try h.eval(".c snap 0 0 -box {97 20 117 40}"));
    _ = try h.eval(".c guide delete guide1; .c artboard create page -box {0 0 300 200}");
    try t.expectEqualStrings("x 300.0 y 60.0 item {} kind artboard distance 3.0 guides {{300.0 0.0 300.0 200.0}} dx 3.0 dy 0.0 name page", try h.eval(".c snap 0 0 -box {280 60 297 80}"));
    // The line reaches the whole box past the corner of the artboard.
    try t.expectEqualStrings("{{300.0 0.0 300.0 230.0}}", try h.eval("list [dict get [.c snap 0 0 -box {280 150 297 230}] guides]"));
    // Two edges give two lines, and an edge with a guide gives its own.
    try t.expectEqualStrings("{{300.0 0.0 300.0 200.0} {0.0 200.0 300.0 200.0}}", try h.eval("list [dict get [.c snap 294 193] guides]"));
    try t.expectEqualStrings("{{300.0 0.0 300.0 200.0}}", try h.eval(".c guide create -y 80; list [dict get [.c snap 298 77] guides]"));
}

test "canvas: a guide layer that is no screen layer hides no guide (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c guide create -x 20; .c layer create marks -space screen; .c guide layer marks; .c layer configure marks -visible 0");
    try t.expectEqualStrings("", try h.eval(".c snap 21 90"));
    try t.expectEqualStrings("guide", try h.eval(".c layer configure marks -space canvas; dict get [.c snap 21 90] kind"));
}

test "canvas: a guide at scale 2 is two device pixels wide (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.setScale(h.win, 2);
    _ = try h.eval("canvas .c -width 80 -height 60 -highlightthickness 0 -borderwidth 0 -background #ffffff; pack .c; .c layer create marks -space screen; .c guide layer marks; .c guide create -x 20; .c guide create -y 40; update");
    try h.update();
    try t.expectEqualStrings("0 1 1 0 0 1 1 0", try h.eval("image create photo s -data [ztk::snapshot .c]; lmap {x y} {39 20 40 20 41 20 42 20 100 79 100 80 100 81 100 82} {expr {[s get $x $y] ne {255 255 255}}}"));
    // The radius stays in window pixels.
    try t.expectEqualStrings("1 0", try h.eval("list [expr {[.c snap 27 10 -targets guide] ne {}}] [expr {[.c snap 29 10 -targets guide] ne {}}]"));
}

test "canvas: a snap and a paint with the most guides (ztk#1274)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 1,000 guides, the limit: the work of a snap is at most three tests of
    // each guide for each of the nine points of the box.
    _ = try h.eval("canvas .c -width 80 -height 60; pack .c; .c layer create marks -space screen; .c guide layer marks; for {set i 0} {$i < 500} {incr i} {.c guide create -x [expr {$i * 100}]; .c guide create -y [expr {$i * 100}]}; update");
    try t.expectEqualStrings("40000.0 7000.0 guide801", try h.eval("set d [.c snap 40003 6993]; list [dict get $d x] [dict get $d y] [dict get $d name]"));
    try t.expectEqualStrings("-3.0 -4.0", try h.eval("set d [.c snap 0 0 -box {40003 6994 40023 7014}]; list [dict get $d dx] [dict get $d dy]"));
    try t.expectEqualStrings("999 {} 49900.0", try h.eval(".c guide delete guide801; list [llength [.c guide names]] [.c snap 40003 6950] [.c guide cget guide1000 -y]"));
}

/// Fails when the canvas window does not show `want` at (x, y).
fn expectPixel(h: *Harness, x: usize, y: usize, want: [3]u8) !void {
    const img = h.head.image(h.win).?;
    const px = img.pixels[(y * @as(usize, @intCast(img.width)) + x) * 4 ..][0..3];
    if (!std.mem.eql(u8, px, &want)) {
        std.debug.print("pixel {d} {d}: {any}, not {any}\n", .{ x, y, px.*, want });
        return error.TestExpectedEqual;
    }
}

const px_red: [3]u8 = .{ 255, 0, 0 };
const px_green: [3]u8 = .{ 0, 255, 0 };
const px_blue: [3]u8 = .{ 0, 0, 255 };
const px_white: [3]u8 = .{ 255, 255, 255 };

test "canvas: a photo that changes shows its new pixels, also after the canvas keeps its paint (#2615)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\canvas .c -width 100 -height 100 -highlightthickness 0 -background white -borderwidth 0
        \\canvas .d -width 100 -height 100 -highlightthickness 0 -background white -borderwidth 0
        \\pack .c .d -side left
        \\image create photo p -width 40 -height 40
        \\p put #ff0000 -to 0 0 40 40
        \\.c create image 0 0 -image p -anchor nw
        \\.c create image 50 50 -image ::p -anchor nw
        \\.d create image 0 0 -image p -anchor nw
        \\update; .c yview scroll 0 units; .d yview scroll 0 units; update
    );
    const cv = @import("../canvas/canvas.zig");
    const d = cv.dataOf(h.app.find(".c").?);
    const steps = [_]struct { []const u8, [3]u8 }{
        .{ "p put #00ff00 -to 0 0 40 40", px_green },
        .{ "p put #0000ff -to 0 0 40 40", px_blue },
        .{ "p put #ff0000 -to 0 0 40 40", px_red },
        .{ "p blank", px_white },
        .{ "image create photo q -width 40 -height 40; q put #00ff00 -to 0 0 40 40; p copy q", px_green },
        .{ "image delete p", px_white },
        .{ "image create photo p -width 40 -height 40; p put #0000ff -to 0 0 40 40", px_blue },
        // The same size, name, and count of changes, maybe at the same address.
        .{ "image delete p; image create photo p -width 40 -height 40; p put #ff0000 -to 0 0 40 40", px_red },
        .{ "image delete p; image create photo p -width 40 -height 40; p put #00ff00 -to 0 0 40 40", px_green },
    };
    for (steps) |s| {
        // With a kept paint, and with one that is not kept yet.
        for (0..2) |_| {
            _ = try h.eval(".c yview scroll 0 units; .d yview scroll 0 units");
            cv.scrolled(h.app.find(".c").?);
            cv.scrolled(h.app.find(".d").?);
            _ = try h.eval("update");
        }
        try t.expect(d.retained.valid);
        _ = try h.eval(s[0]);
        _ = try h.eval("update");
        for ([_][2]usize{ .{ 10, 10 }, .{ 60, 60 }, .{ 110, 10 } }) |at| {
            errdefer std.debug.print("after: {s}\n", .{s[0]});
            try expectPixel(&h, at[0], at[1], s[1]);
        }
    }
}

test "canvas: a change of a photo paints only the canvases that show it (#2615)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\canvas .c -width 100 -height 100 -highlightthickness 0
        \\canvas .d -width 100 -height 100 -highlightthickness 0
        \\pack .c .d -side left
        \\image create photo p -width 20 -height 20
        \\image create photo q -width 20 -height 20
        \\.c create rectangle 5 5 50 50 -fill red
        \\.d create image 0 0 -image q -anchor nw
        \\update
    );
    const cv = @import("../canvas/canvas.zig");
    const c = h.app.find(".c").?;
    const d = h.app.find(".d").?;
    for (0..2) |_| {
        cv.scrolled(c);
        cv.scrolled(d);
        _ = try h.eval("update");
    }
    try t.expect(cv.dataOf(c).retained.valid and cv.dataOf(d).retained.valid);
    const before = [2]u32{ cv.dataOf(c).retained.paints, cv.dataOf(d).retained.paints };
    _ = try h.eval("for {set i 0} {$i < 5} {incr i} {p put #00ff00 -to 0 0 5 5; update}; image delete p; update");
    try t.expectEqual(before, [2]u32{ cv.dataOf(c).retained.paints, cv.dataOf(d).retained.paints });
    _ = try h.eval("q put #00ff00 -to 0 0 5 5; update");
    try t.expectEqual([2]u32{ before[0], before[1] + 1 }, [2]u32{ cv.dataOf(c).retained.paints, cv.dataOf(d).retained.paints });
}

test "canvas: a pattern paint and the box of an image item follow the photo (#2615)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 100x100
        \\canvas .c -width 100 -height 100 -highlightthickness 0 -background white -borderwidth 0
        \\pack .c
        \\image create photo p -width 10 -height 10
        \\p put #ff0000 -to 0 0 10 10
        \\.c paint create g -type pattern -image p
        \\.c create path {M 0 0 L 30 0 L 30 30 L 0 30 Z} -fills {{paint g}} -outline {}
        \\image create photo b -width 10 -height 10
        \\b put #ff0000 -to 0 0 10 10
        \\.c create image 40 40 -image b -anchor nw -tags b
        \\image create photo late -width 2 -height 2
        \\.c create image 95 -30 -image late -anchor ne -tags late
        \\image delete late
        \\update
    );
    const cv = @import("../canvas/canvas.zig");
    const w = h.app.find(".c").?;
    cv.scrolled(w);
    _ = try h.eval("update");
    try expectPixel(&h, 15, 15, px_red);
    _ = try h.eval("p put #0000ff -to 0 0 10 10; update");
    try expectPixel(&h, 15, 15, px_blue);
    try t.expectEqualStrings("40 40 50 50", try h.eval(".c bbox b"));
    // A larger photo, and a photo that reaches into the view from outside.
    _ = try h.eval("b configure -width 40 -height 40; b put #00ff00 -to 0 0 40 40; image create photo late -width 20 -height 50; late put #0000ff -to 0 0 20 50; update");
    try t.expectEqualStrings("40 40 80 80", try h.eval(".c bbox b"));
    try expectPixel(&h, 70, 70, px_green);
    try expectPixel(&h, 85, 5, px_blue);
}

test "canvas: a pattern in a fill, a stroke, and a clipped shape follows its photo (#2615)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -background white -borderwidth 0
        \\pack .c
        \\image create photo p -width 10 -height 10
        \\p put #ff0000 -to 0 0 10 10
        \\.c paint create g -type pattern -image p
        \\.c create rectangle 0 0 30 30 -fills {{paint g}} -outline {}
        \\.c create path {M 40 15 L 80 15} -strokes {{paint g width 20}} -fill {} -outline {}
        \\.c create rectangle 100 0 130 30 -tags hole
        \\.c create rectangle 90 0 140 40 -fills {{paint g}} -outline {} -clip hole
        \\.c create rectangle 190 90 195 95 -fill black -tags other
        \\update
    );
    const cv = @import("../canvas/canvas.zig");
    const w = h.app.find(".c").?;
    const steps = [_]struct { []const u8, [3]u8 }{
        .{ "p put #00ff00 -to 0 0 10 10", px_green },
        .{ "p put #ff0000 -to 0 0 10 10", px_red },
        .{ "image delete p; image create photo p -width 10 -height 10; p put #0000ff -to 0 0 10 10", px_blue },
        .{ "image delete p; image create photo p -width 10 -height 10; p put #00ff00 -to 0 0 10 10", px_green },
    };
    for (steps) |s| {
        // The shapes replay their quads in this paint, and the canvas
        // keeps the one after it.
        _ = try h.eval(".c move other -1 0; update");
        cv.scrolled(w);
        _ = try h.eval("update");
        try t.expect(cv.dataOf(w).retained.valid);
        _ = try h.eval(s[0]);
        _ = try h.eval("update");
        for ([_][2]usize{ .{ 15, 15 }, .{ 60, 15 }, .{ 115, 15 } }) |at| {
            errdefer std.debug.print("after: {s}\n", .{s[0]});
            try expectPixel(&h, at[0], at[1], s[1]);
        }
    }
}

test "canvas: a photo has the mark of an opaque picture only when each pixel is opaque" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo full -width 8 -height 8
        \\full put red -to 0 0 8 8
        \\image create photo hole -width 8 -height 8
        \\hole put red -to 0 0 8 7
        \\canvas .c -width 80 -height 40 -highlightthickness 0
        \\pack .c
        \\.c create image 10 10 -image full
        \\.c create image 40 10 -image hole
        \\update
    );
    var marks: [2]u32 = undefined;
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| if (q.kind == @backingInt(@import("../scene.zig").Kind.image)) {
        if (n < 2) marks[n] = q.mesh[1];
        n += 1;
    };
    try t.expectEqual(@as(usize, 2), n);
    try t.expectEqual([2]u32{ 1, 0 }, marks);
}
