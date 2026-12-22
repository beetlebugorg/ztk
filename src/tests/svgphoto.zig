//! Tests of the SVG format of photo images (`base/svg.zig`): an SVG of
//! `-data` or of `put` makes a photo, `-format {svg ...}` sets its size
//! as Tk 9 does, and the errors of the options. A PNG gives the keys DPI
//! and aspect of -metadata from its pHYs chunk.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const Watchdog = @import("../testing.zig").Watchdog;
const t = std.testing;

test "svg photo: -data, -scale, -scaletowidth, and the pixels" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set svg {<svg width="16" height="8" xmlns="http://www.w3.org/2000/svg">
        \\  <rect width="8" height="8" fill="#ff0000"/>
        \\  <circle cx="12" cy="4" r="3" fill="#0000ff"/>
        \\</svg>}
        \\image create photo a -data $svg
        \\image create photo b -data $svg -format {svg -scale 2}
        \\image create photo c -data $svg -format {svg -scaletowidth 64}
    );
    try t.expectEqualStrings("16 8 32 16 64 32", try h.eval("list [image width a] [image height a] [image width b] [image height b] [image width c] [image height c]"));
    try t.expectEqualStrings("255 0 0", try h.eval("a get 3 3"));
    try t.expectEqualStrings("0 0 255", try h.eval("b get 24 8"));
    // put of SVG data at -to.
    _ = try h.eval("image create photo d -width 40 -height 20; d put $svg -format {svg -scale 1} -to 4 4");
    try t.expectEqualStrings("255 0 0", try h.eval("d get 6 6"));
}

test "svg photo: the errors of -format svg and of a bad file" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set svg {<svg width='4' height='4'><rect width='4' height='4'/></svg>}");
    try t.expectEqualStrings("bad option \"-zoom\": must be -dpi, -scale, -scaletoheight, or -scaletowidth", try h.evalError("image create photo -data $svg -format {svg -zoom 2}"));
    try t.expectEqualStrings("-scale value must be positive", try h.evalError("image create photo -data $svg -format {svg -scale 0}"));
    try t.expectEqualStrings("only one of -scale, -scaletoheight, -scaletowidth may be given", try h.evalError("image create photo -data $svg -format {svg -scale 1 -scaletowidth 20}"));
    try t.expectEqualStrings("wrong # args: should be \"-dpi value\"", try h.evalError("image create photo -data $svg -format {svg -dpi}"));
    try t.expectEqualStrings("1 1", try h.eval("image create photo tiny -data $svg -format {svg -scale 0.000001}; list [image width tiny] [image height tiny]"));
    try t.expectEqualStrings("expected floating-point number but got \"x\"", try h.evalError("image create photo -data $svg -format {svg -scale x}"));
    try t.expectEqualStrings("couldn't recognize image data", try h.evalError("image create photo -data {<svg width='4' height='4'><path d='Q'/></svg>}"));
}

test "svg photo: configure -format reads the -data again at Tk 9.1 (ztk#2388)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(
        \\set svg {<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><rect width="50" height="50"/></svg>}
        \\image create photo foo -format {svg -scaletoheight 16} -data $svg
        \\foo configure -format {svg -scale 2}
    );
    try t.expectEqualStrings("200 200", try h.eval("list [image width foo] [image height foo]"));
}

test "png photo: DPI and aspect of the pHYs chunk in -metadata at Tk 9.1, read and written (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The image dpi100aspect2 of imgPNG.test of Tk 9.1 (imgPNG-4.1, 4.3).
    _ = try h.eval(
        \\set d "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAACXBIWXMAAA9hAAAewgEw8YEEAAAAFklEQVR4nGP4+vXrP11lJgYGhj9xSQAzOwXsETZ69QAAAABJRU5ErkJggg=="
        \\image create photo i1 -data $d
    );
    try t.expectEqualStrings("DPI 99.9998 aspect 2.0", try h.eval("i1 cget -metadata"));
    _ = try h.eval("set x [i1 data -format png]; image delete i1; image create photo i1 -data $x");
    try t.expectEqualStrings("DPI 99.9998 aspect 2.0", try h.eval("i1 cget -metadata"));
    // Only an aspect: the unit 0, and no DPI.
    _ = try h.eval("image create photo i2 -width 2 -height 2 -metadata {aspect 0.5}; image create photo i3 -data [i2 data -format png]");
    try t.expectEqualStrings("aspect 0.5", try h.eval("i3 cget -metadata"));
}

test "svg photo: a part of a pixel at a -scale takes a whole pixel, as in Tk 9.1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set svg {<svg xmlns="http://www.w3.org/2000/svg" width="30" height="14"><rect width="30" height="14" fill="red"/></svg>}
        \\image create photo a -data $svg -format {svg -scale 0.8}
        \\image create photo b -data $svg -format {svg -scale 0.6}
    );
    try t.expectEqualStrings("24 12", try h.eval("list [image width a] [image height a]"));
    try t.expectEqualStrings("18 9", try h.eval("list [image width b] [image height b]"));
}

test "photo: Tk_PhotoExpand grows only a side with no set size, as in Tk (ztk#2375)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const image = @import("../image.zig");
    _ = try h.eval("image create photo a; image create photo b -width 4");
    const a = h.app.images.find("a").?;
    const b = h.app.images.find("b").?;
    try image.expand(h.app, a, 5, 6);
    try image.expand(h.app, b, 5, 6);
    try t.expectEqualStrings("5 6 4 6", try h.eval("list [image width a] [image height a] [image width b] [image height b]"));
    try image.setSize(h.app, a, 8, 2);
    try image.expand(h.app, a, 9, 9);
    try t.expectEqualStrings("8 2", try h.eval("list [image width a] [image height a]"));
}

test "svg photo: the time of a stroke follows its own pixels" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 1,000 points at 2048 by 2048. With the whole image for each segment,
    // this ran for more than a minute.
    _ = try h.eval(
        \\set pts {}
        \\for {set i 0} {$i < 1000} {incr i} {lappend pts [expr {$i/10.0}],[expr {45 + $i%2*10}]}
        \\set dots [string repeat {<rect x="1" y="1" width="1" height="1" fill="blue"/>} 200]
        \\image create photo a -data "<svg width='2048' height='2048' viewBox='0 0 100 100'><polyline fill='none' stroke='red' points='$pts'/>$dots</svg>"
    );
    try t.expectEqualStrings("{255 0 0} 0 1 {0 0 255} 1", try h.eval("list [a get 1024 1024] [a transparency get 1024 1024] [a transparency get 1024 800] [a get 30 30] [a transparency get 50 30]"));
}

test "svg photo: a shape of many points decodes in a short time" {
    var dog: Watchdog = undefined;
    try dog.start(20_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // 200,000 points down a 1024 by 1024 image. With all the edges for each
    // sample line, this ran for more than 20 seconds in a Debug build.
    _ = try h.eval(
        \\set pts {}
        \\for {set i 0} {$i < 200000} {incr i} {lappend pts [expr {50 + $i%2*40}],[expr {$i/2000.0}]}
        \\lappend pts 10,100 10,0
        \\image create photo a -data "<svg width='1024' height='1024' viewBox='0 0 100 100'><polygon fill='red' fill-rule='nonzero' points='$pts'/></svg>"
    );
    try t.expectEqualStrings("{255 0 0} 0 1", try h.eval("list [a get 300 500] [a transparency get 300 500] [a transparency get 50 500]"));
}
