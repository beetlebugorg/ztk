//! Tests of `ztk::draw` and the canvas item `picture` on the headless
//! backend: the pixels of a fill and a stroke, the box of an item, a
//! change of a picture at the next frame, and the errors.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn pixel(h: *Harness, x: usize, y: usize) [3]u8 {
    const img = h.head.image(h.win).?;
    const c = h.app.find(".c").?;
    const px = img.pixels[((@as(usize, @intCast(c.geom.y)) + y) * img.width + @as(usize, @intCast(c.geom.x)) + x) * 4 ..][0..3];
    return px.*;
}

test "draw: a picture item shows the fill and the stroke of its picture" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::draw create sq
        \\ztk::draw fill sq {M 0 0 h 40 v 40 h -40 Z M 10 10 v 20 h 20 v -20 Z} -color #ff0000
        \\ztk::draw stroke sq {M 0 50 h 40} -color #0000ff -width 4
        \\canvas .c -width 200 -height 100 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create picture 20 20 -picture sq -tags p
        \\update
    );
    try t.expectEqualStrings("picture", try h.eval(".c type p"));
    // The fill, its hole, and the stroke.
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 25, 25));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 40, 40));
    try t.expectEqual([3]u8{ 0, 0, 255 }, pixel(&h, 40, 70));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 100, 40));
    // The box of the item is the box of the picture at its point, with
    // half the width of the stroke on each side.
    try t.expectEqualStrings("18 20 62 72", try h.eval(".c bbox p"));
    // A move takes the picture with it.
    _ = try h.eval(".c move p 100 0; update");
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 125, 25));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 25, 25));
    // A change of the picture shows at the next frame.
    _ = try h.eval("ztk::draw clear sq; update");
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 125, 25));
    try t.expectEqualStrings("", try h.eval(".c bbox p"));
    _ = try h.eval("ztk::draw fill sq {M 0 0 h 10 v 10 h -10 Z} -color #00ff00; update");
    try t.expectEqual([3]u8{ 0, 255, 0 }, pixel(&h, 125, 25));
    // A deleted picture draws nothing.
    _ = try h.eval("ztk::draw delete sq; update");
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 125, 25));
}

test "draw: a picture with only text has the box of its text (ztk#2359)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::draw create alone
        \\ztk::draw text alone 10 30 ALONE -font {Helvetica 16 bold} -color white
        \\canvas .c -width 200 -height 60 -bg black -highlightthickness 0 -bd 0; pack .c
        \\.c create picture 0 0 -picture alone -tags p
        \\update
    );
    _ = try h.eval("lassign [dict get [ztk::draw info alone] bbox] x0 y0 x1 y1");
    try t.expectEqualStrings("1", try h.eval("expr {$x0 == 10 && $y0 < 30 && $y1 > 30 && $x1 > 50}"));
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.c bbox p] 2] > 50}"));
    _ = try h.eval("image create photo shot -data [ztk::snapshot .c]");
    try t.expectEqualStrings("1", try h.eval("set n 0; for {set x 10} {$x < 80} {incr x} { for {set y 10} {$y < 36} {incr y} { if {[lindex [shot get $x $y] 0] > 128} { incr n } } }; expr {$n > 100}"));
}

test "draw: the lengths of -dash are pixels at each width (ztk#2355)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::draw create d1
        \\ztk::draw rect d1 0 0 40 8 -color #000000
        \\ztk::draw stroke d1 "M0 4 L40 4" -color #ffffff -width 4 -dash {2 2}
        \\image create photo p1
        \\ztk::draw render d1 p1 40 8
        \\set row ""
        \\for {set x 0} {$x < 40} {incr x} { append row [expr {[lindex [p1 get $x 4] 0] > 128 ? "#" : "."}] }
    );
    try t.expectEqualStrings("##..##..##..##..##..##..##..##..##..##..", try h.eval("set row"));
    try t.expectEqualStrings("1", try h.eval("expr {[string first {stroke-dasharray=\"2 2\"} [ztk::draw svg d1 40 8]] >= 0}"));
}

test "draw: the errors of ztk::draw" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::draw create a");
    try t.expectEqualStrings("picture \"a\" already exists", try h.evalError("ztk::draw create a"));
    try t.expectEqualStrings("picture \"b\" does not exist", try h.evalError("ztk::draw fill b {M 0 0 L 1 0 L 0 1 Z}"));
    try t.expectEqualStrings("bad path data \"L 1 1\"", try h.evalError("ztk::draw fill a {L 1 1}"));
    try t.expectEqualStrings("bad option \"-width\": must be -color or -opacity", try h.evalError("ztk::draw fill a {M 0 0 L 1 0 L 0 1 Z} -width 2"));
    try t.expectEqualStrings("bad join \"x\": must be miter, round, or bevel", try h.evalError("ztk::draw stroke a {M 0 0 L 1 1} -join x"));
    try t.expectEqualStrings("bad subcommand \"bogus\": must be create, fill, stroke, rect, text, image, push, pop, picture, clear, delete, render, svg, pdf, pdfpage, names, or info", try h.evalError("ztk::draw bogus a"));
    try t.expectEqualStrings("bad radius \"1 2\": must be 1 or 4 numbers", try h.evalError("ztk::draw rect a 0 0 10 10 -radius {1 2}"));
    try t.expectEqualStrings("bad transform \"1 0 0\": must be a list of 6 numbers", try h.evalError("ztk::draw push a -transform {1 0 0}"));
    try t.expectEqualStrings("bad option \"-font\": must be -opacity or -nearest", try h.evalError("ztk::draw image a ph 0 0 4 4 -font x"));
    try t.expectEqualStrings("expected boolean value but got \"maybe\"", try h.evalError("ztk::draw rect a 0 0 10 10 -smooth maybe"));
    try t.expectEqualStrings("a", try h.eval("ztk::draw names"));
}

test "draw: a picture item shows the rects, the states, the images, and the pictures of its picture" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo dots -width 2 -height 1
        \\dots put {{#ff0000 #0000ff}}
        \\ztk::draw create dot
        \\ztk::draw rect dot 0 0 6 6 -color #00ff00
        \\ztk::draw create p
        \\ztk::draw rect p 0 0 40 20 -color #ff0000 -borderwidth 4 -bordercolor #0000ff
        \\ztk::draw push p -transform {1 0 0 1 50 0} -clip {50 0 20 10}
        \\ztk::draw rect p 0 0 40 20 -color #ff0000
        \\ztk::draw pop p
        \\ztk::draw image p dots 0 30 20 10 -nearest 1
        \\ztk::draw picture p dot -transform {2 0 0 2 50 30}
        \\ztk::draw text p 0 70 Hi -color #000000
        \\canvas .c -width 200 -height 100 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create picture 0 0 -picture p
        \\update
    );
    // A box quad with its border.
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 20, 10));
    try t.expectEqual([3]u8{ 0, 0, 255 }, pixel(&h, 1, 10));
    // The push moves the rect by 50, and its clip, in the units at the
    // push, keeps 20 by 10 of it.
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 60, 5));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 60, 15));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 80, 5));
    // The photo with the nearest filter: two blocks of 10 by 10.
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 2, 35));
    try t.expectEqual([3]u8{ 0, 0, 255 }, pixel(&h, 17, 35));
    // The picture "dot" at 2 times its size.
    try t.expectEqual([3]u8{ 0, 255, 0 }, pixel(&h, 61, 41));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 64, 44));
    // The text: some dark pixels above its base line.
    var dark = false;
    for (0..20) |x| for (58..70) |y| {
        if (pixel(&h, x, y)[0] < 100) dark = true;
    };
    try t.expect(dark);
    // The box takes the moved rect before its clip, and no picture by name.
    try t.expectEqualStrings("commands 7 bbox {0.0 0.0 90.0 74.0}", try h.eval("ztk::draw info p"));
}

test "draw: svg gives the vectors of a picture" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::draw create p; ztk::draw fill p {M0 0 L4 0 L4 4 Z} -color red; ztk::draw text p 1 2 {a&b} -font {Helvetica 12}");
    const out = try h.eval("ztk::draw svg p 10 20");
    try t.expect(std.mem.startsWith(u8, out, "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"20\""));
    try t.expect(std.mem.indexOf(u8, out, "<path d=\"M0 0 L4 0 L4 4 Z\" fill=\"#ff0000\" fill-rule=\"evenodd\"/>") != null);
    try t.expect(std.mem.indexOf(u8, out, ">a&amp;b</text>") != null);
    try t.expectEqualStrings("the size must be more than 0", try h.evalError("ztk::draw svg p 0 10"));
}

test "draw: pdfpage draws a page of a PDF into a picture (ztk#1756)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\package require ztcl::pdf
        \\set d [ztcl::pdf create]
        \\set p [ztcl::pdf page $d 100 50]
        \\ztcl::pdf rect $d $p 10 10 30 20 -fill {1 0 0}
        \\ztk::draw create pg
        \\set size [ztk::draw pdfpage pg $d 1 -scale 2]
        \\canvas .c -width 200 -height 100 -bg white -highlightthickness 0 -bd 0; pack .c
        \\.c create picture 0 0 -picture pg
        \\update
    );
    try t.expectEqualStrings("200.0 100.0", try h.eval("set size"));
    // The rect of the page from 10 10 to 40 30, with the y axis up, is
    // from 20 40 to 80 80 at the scale 2.
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 50, 60));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 50, 20));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 100, 60));
    // An image of 4 by 2 pixels, red and green over blue and white, at
    // 10 10 to 50 30 of a second page: 20 40 to 100 80 of the picture.
    _ = try h.eval(
        \\image create photo src -width 4 -height 2
        \\src put {{#ff0000 #ff0000 #00ff00 #00ff00} {#0000ff #0000ff #ffffff #ffffff}}
        \\set png [src data -format png]
        \\if {![string match "\x89PNG*" $png]} {set png [binary decode base64 $png]}
        \\set p2 [ztcl::pdf page $d 100 50]
        \\ztcl::pdf place $d $p2 [lindex [ztcl::pdf image $d $png] 0] 10 10 40 20
        \\ztk::draw pdfpage pg $d 2 -scale 2
        \\image create photo out
        \\ztk::draw render pg out 200 100
    );
    try t.expectEqualStrings("255 0 0|0 255 0|0 0 255|255 255 255", try h.eval("join [lmap {x y} {25 45 95 45 25 75 95 75} {out get $x $y}] |"));
    // An axial shading from red to blue in a band of a third page, and
    // a radial one from white to black on a fourth.
    _ = try h.eval(
        \\set p3 [ztcl::pdf page $d 200 100]
        \\set fade [ztcl::pdf shading $d -coords {0 0 200 0} -stops {0 {1 0 0} 1 {0 0 1}}]
        \\ztcl::pdf path $d $p3 {M 0 20 h 200 v 60 h -200 z} -paint $fade
        \\ztk::draw pdfpage pg $d 3
        \\image create photo out3
        \\ztk::draw render pg out3 200 100
        \\set p4 [ztcl::pdf page $d 100 100]
        \\set rad [ztcl::pdf shading $d -type radial -coords {50 50 0 50 50 40} -stops {0 {1 1 1} 1 {0 0 0}}]
        \\ztcl::pdf path $d $p4 {M 0 0 h 100 v 100 h -100 z} -paint $rad
        \\ztk::draw pdfpage pg $d 4
        \\image create photo out4
        \\ztk::draw render pg out4 100 100
    );
    // A band of 128 takes the color at its middle: within 3 of the line.
    try t.expectEqualStrings("1 1 1 1", try h.eval(
        \\proc near {got want} {foreach g $got w $want {if {abs($g - $w) > 3} {return 0}}; return 1}
        \\list [near [out3 get 2 50] {253 0 2}] [near [out3 get 100 50] {127 0 128}] [near [out4 get 70 50] {124 124 124}] [out3 transparency get 100 10]
    ));
    try t.expectEqualStrings("the document has no page 5", try h.evalError("ztk::draw pdfpage pg $d 5"));
    try t.expectEqualStrings("can not find document \"pdf9\"", try h.evalError("ztk::draw pdfpage pg pdf9 1"));
    try t.expectEqualStrings("bad option \"-zoom\": must be -scale", try h.evalError("ztk::draw pdfpage pg $d 1 -zoom 2"));
    try t.expectEqualStrings("the scale must be more than 0 and at most 64", try h.evalError("ztk::draw pdfpage pg $d 1 -scale 0"));
}
