//! Tests of the SVG format of photo images (`base/svg.zig`): an SVG of
//! `-data` or of `put` makes a photo, `-format {svg ...}` sets its size
//! as Tk 9 does, and the errors of the options.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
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
