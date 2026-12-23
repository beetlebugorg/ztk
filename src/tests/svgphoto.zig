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

test "svg photo: the stroke of a curve has no gap, and the dashes run along its whole length (ztk#2529)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The count of the gaps along the middle of the stroke of a half
    // circle, 157 units long: a pixel with less than 200 of 255 of black.
    _ = try h.eval(
        \\proc breaks {attrs} {
        \\    set img [image create photo -format {svg -scale 4} -data "<svg viewBox='0 0 120 70' width='120' height='70'><rect width='120' height='70' fill='#fff'/><path d='M10 60 A50 50 0 0 1 110 60' fill='none' stroke='#000' stroke-width='8' $attrs/></svg>"]
        \\    set n 0; set solid 1
        \\    for {set i 40} {$i <= 3560} {incr i} {
        \\        set a [expr {$i * acos(-1) / 3600}]
        \\        set now [expr {[lindex [$img get [expr {int(4 * (60 - 50 * cos($a)))}] [expr {int(4 * (60 - 50 * sin($a)))}] ] 0] < 55}]
        \\        if {$solid && !$now} {incr n}
        \\        set solid $now
        \\    }
        \\    image delete $img; return $n
        \\}
    );
    for ([_][2][]const u8{
        .{ "", "0" },
        .{ "stroke-linejoin='round'", "0" },
        .{ "stroke-linejoin='bevel'", "0" },
        .{ "stroke-dasharray='1 11'", "13" },
        .{ "stroke-dasharray='6 6'", "13" },
        .{ "style='stroke-dasharray: 6px, 6px'", "13" },
        // An odd list counts two times: 6 6 6, then 6 6 6 with the gaps
        // and the dashes in each other's place.
        .{ "stroke-dasharray='6'", "13" },
        // These give no dashes.
        .{ "stroke-dasharray='none'", "0" },
        .{ "stroke-dasharray='6 -6'", "0" },
        .{ "stroke-dasharray='0 0'", "0" },
        .{ "stroke-dasharray='0.00001'", "0" },
        .{ "stroke-dasharray='6 0'", "0" },
        .{ "stroke-dasharray='500 6'", "0" },
    }) |c| {
        var buf: [200]u8 = undefined;
        const got = try h.eval(try std.fmt.bufPrint(&buf, "breaks {{{s}}}", .{c[0]}));
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("{s}\n", .{c[0]});
            return e;
        };
    }
}

test "svg photo: the place of each dash, on open and closed lines (ztk#2529)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The columns of the row 5 with ink, for lines from x 10 to 50.
    _ = try h.eval(
        \\proc ink {body} {
        \\    set img [image create photo -format svg -data "<svg width='60' height='60' stroke='#000' stroke-width='2' fill='none'><rect width='60' height='60' fill='#fff' stroke='none'/>$body</svg>"]
        \\    set r {}; set old 0
        \\    for {set x 0} {$x < 60} {incr x} {set now [expr {[lindex [$img get $x 5] 0] < 127}]; if {$now != $old} {lappend r $x}; set old $now}
        \\    image delete $img; return $r
        \\}
    );
    for ([_][2][]const u8{
        .{ "<path d='M10 5H50' stroke-dasharray='10 5'/>", "10 20 25 35 40 50" },
        .{ "<path d='M10 5H50' stroke-dasharray='10 5' stroke-dashoffset='5'/>", "10 15 20 30 35 45" },
        .{ "<path d='M10 5H50' stroke-dasharray='10 5' stroke-dashoffset='-5'/>", "15 25 30 40 45 50" },
        // The pattern runs over a point of the line.
        .{ "<path d='M10 5H13H50' stroke-dasharray='10 5'/>", "10 20 25 35 40 50" },
        // The group gives its pattern, in the units of the child.
        .{ "<g stroke-dasharray='5 2.5'><path transform='translate(0 -5) scale(2)' d='M5 5H25'/></g>", "10 20 25 35 40 50" },
        // The dash over the start of a closed square, 160 long: its last
        // dash and its first one are one line round the corner.
        .{ "<path d='M10 5H50V45H10Z' stroke-dasharray='10 10' stroke-dashoffset='5'/>", "9 15 25 35 45 51" },
        // The part of a line out of the image counts for the pattern, and a
        // dash can start at a corner of the line.
        .{ "<path d='M-1000 5H50' stroke-dasharray='20 10'/>", "0 10 20 40" },
        .{ "<path d='M10 5H20H50' stroke-dasharray='10 5' stroke-linecap='square'/>", "9 21 24 36 39 51" },
        .{ "<path d='M10 5H10H45' stroke-dasharray='0 20' stroke-linecap='square' stroke-width='6'/>", "7 13 27 33" },
        // A bad value keeps the pattern of the group.
        .{ "<g stroke-dasharray='10 5'><path d='M10 5H50' stroke-dasharray='6 -6'/></g>", "10 20 25 35 40 50" },
        .{ "<g stroke-dasharray='10 5'><path d='M10 5H50' stroke-dasharray='none'/></g>", "10 50" },
        // Three closed contours, the last one first in the row.
        .{ "<path d='M40 5H50V15H40Z M25 5H35V15H25Z M10 5H20V15H10Z' stroke-dasharray='8 2' stroke-dashoffset='4'/>", "9 14 16 21 24 29 31 36 39 44 46 51" },
        // A dash of 0 with a round cap is a dot.
        .{ "<path d='M10 5H45' stroke-dasharray='0 20' stroke-linecap='round' stroke-width='6'/>", "7 13 27 33" },
    }) |c| {
        var buf: [300]u8 = undefined;
        const got = try h.eval(try std.fmt.bufPrint(&buf, "ink {{{s}}}", .{c[0]}));
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("{s}\n", .{c[0]});
            return e;
        };
    }
}

test "svg photo: a dash over the start of a closed line is one line, and a square dot turns with the line (ztk#2529)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("proc img {body} {image create photo a -format svg -data \"<svg width='60' height='60' stroke='#000' stroke-width='2' fill='none'><rect width='60' height='60' fill='#fff' stroke='none'/>$body</svg>\"}");
    // The miter of the corner is there only when the last dash and the
    // first one are one line.
    try t.expectEqualStrings("{0 0 0}", try h.eval("img {<path d='M10 5H50V45H10Z' stroke-dasharray='10 10' stroke-dashoffset='5'/>}; list [a get 9 4]"));
    try t.expectEqualStrings("{255 255 255}", try h.eval("img {<path d='M10 5H50V45H10Z' stroke-dasharray='10 10' stroke-dashoffset='10'/>}; list [a get 9 4]"));
    // A dot of 10 by 10 on a line at 45 degrees has its corners above and
    // beside its middle, at 7 pixels.
    try t.expectEqualStrings("{0 0 0} {255 255 255}", try h.eval("img {<path d='M30 30L60 60' stroke-dasharray='0 90' stroke-linecap='square' stroke-width='10'/>}; list [a get 30 24] [a get 25 25]"));
}

test "svg photo: a fine dash pattern takes a short time (ztk#2529)" {
    var dog: Watchdog = undefined;
    try dog.start(60_000);
    defer dog.stop();
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    for ([_][]const u8{
        // 83,000 dashes, each as high as the image.
        "<path d='M0 500H1000' stroke-width='1000' stroke-dasharray='.006'/>",
        "<path d='M0 500H1000' stroke-width='1000' stroke-dasharray='.3' stroke-linecap='round'/>",
        "<path d='M-1e9 500H1e9' stroke-width='20' stroke-dasharray='1'/>",
        "<g stroke-dasharray='[string repeat {1 } 200000]'>[string repeat {<path d='M0 0h9'/>} 5000]</g>",
        "<g stroke-dasharray='1'>[string repeat {<path d='M0 500H1000'/>} 3000]</g>",
    }) |body| {
        var buf: [400]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "image create photo a -format svg -data \"<svg width='1000' height='1000' stroke='#000' fill='none'>{s}</svg>\"; image width a", .{body}));
    }
}
