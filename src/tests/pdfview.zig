//! Tests of `ztk::pdfview` on the headless backend: the pages of a
//! document in a column, the pages that build when they come into view,
//! the zoom, the keys, the current page, and the errors (ztk#1756).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn pixel(h: *Harness, x: usize, y: usize) [3]u8 {
    const img = h.head.image(h.win).?;
    const c = h.app.find(".v.canvas").?;
    const v = h.app.find(".v").?;
    const ox: usize = @intCast(v.geom.x + c.geom.x);
    const oy: usize = @intCast(v.geom.y + c.geom.y);
    return img.pixels[((oy + y) * img.width + ox + x) * 4 ..][0..3].*;
}

test "pdfview: shows a document, builds the pages in view, zooms, and scrolls (ztk#1756)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Ten pages of 200 by 300 points, each with a red rect.
    _ = try h.eval(
        \\package require ztcl::pdf
        \\set d [ztcl::pdf create]
        \\for {set i 0} {$i < 10} {incr i} {
        \\    set p [ztcl::pdf page $d 200 300]
        \\    ztcl::pdf rect $d $p 20 20 160 260 -fill {1 0 0}
        \\}
        \\set doc [ztcl::pdf open [ztcl::pdf bytes $d]]
        \\set seen {}
        \\ztk::pdfview .v -document $doc -zoom 100 -width 240 -height 400 -pagecommand {lappend seen}
        \\pack .v
        \\update
    );
    try t.expectEqualStrings("10", try h.eval(".v pages"));
    try t.expectEqualStrings("1.0", try h.eval(".v scale"));
    // A view of 400 pixels shows page 1 and the top of page 2.
    try t.expectEqualStrings("1 2", try h.eval(".v built"));
    try t.expectEqualStrings("1", try h.eval(".v page"));
    // The first page is white at its edge and red inside: the page is
    // at x 20 (the middle of 240) and y 10, its rect 20 points in.
    try t.expectEqualStrings("20.0 10.0", try h.eval("lrange [.v.canvas coords p1] 0 1"));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 30, 20));
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 60, 60));
    // Page 5: the view moves, and only the pages in view build.
    try t.expectEqualStrings("5", try h.eval(".v page 5; update; .v page"));
    try t.expectEqualStrings("1 2 5 6", try h.eval(".v built"));
    try t.expectEqualStrings("1 5", try h.eval("set seen"));
    // The keys: End goes to the last page, Home to the first.
    _ = try h.eval("focus .v.canvas; update");
    _ = try h.eval("event generate .v.canvas <End>; update");
    try t.expectEqualStrings("10", try h.eval(".v page"));
    _ = try h.eval("event generate .v.canvas <Home>; update");
    try t.expectEqualStrings("1", try h.eval(".v page"));
    _ = try h.eval("event generate .v.canvas <Next>; update");
    try t.expectEqualStrings("2", try h.eval(".v page"));
    // Control-plus zooms by 1.25, and a new zoom builds only the pages
    // in view again.
    _ = try h.eval("event generate .v.canvas <Control-plus>; update");
    try t.expectEqualStrings("125", try h.eval(".v cget -zoom"));
    try t.expectEqualStrings("1.25", try h.eval(".v scale"));
    try t.expectEqualStrings("2", try h.eval(".v page"));
    try t.expectEqualStrings("2 3", try h.eval(".v built"));
    // fitwidth fills the width of the canvas less the gaps.
    _ = try h.eval(".v configure -zoom fitwidth; update");
    try t.expectEqualStrings("1.1", try h.eval(".v scale"));
    try t.expectEqualStrings("fitwidth", try h.eval("lindex [.v configure -zoom] 1"));
    // Errors.
    try t.expectEqualStrings("bad page \"11\": must be from 1 to 10", try h.evalError(".v page 11"));
    try t.expectEqualStrings("bad zoom \"5\": must be fitwidth, fitpage, or a percent from 10 to 6400", try h.evalError(".v configure -zoom 5"));
    try t.expectEqualStrings("bad option \"-bogus\": must be -document, -zoom, -gap, -background, -width, -height, or -pagecommand", try h.evalError("ztk::pdfview .w -bogus 1"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .w"));
    try t.expectEqualStrings("can not find document \"pdf9\"", try h.evalError("ztk::pdfview .w -document pdf9"));
    try t.expectEqualStrings("0", try h.eval("winfo exists .w"));
    // A destroy deletes the pictures and the command.
    _ = try h.eval("destroy .v");
    try t.expectEqualStrings("", try h.eval("info commands .v"));
    try t.expectEqualStrings("", try h.eval("lsearch -all -inline [ztk::draw names] *pdfview*"));
}

test "pdfview: shows a page with a picture (ztk#1756)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The photo of a picture has a name with four colons in a row.
    _ = try h.eval(
        \\package require ztcl::pdf
        \\image create photo red -width 4 -height 4
        \\red put #ff0000 -to 0 0 4 4
        \\set d [ztcl::pdf create]
        \\set p [ztcl::pdf page $d 200 200]
        \\lassign [ztcl::pdf image $d [red data -format png]] img
        \\ztcl::pdf place $d $p $img 20 20 160 160
        \\set doc [ztcl::pdf open [ztcl::pdf bytes $d]]
        \\ztk::pdfview .v -document $doc -zoom 100 -width 240 -height 240
        \\pack .v
        \\update
    );
    try t.expectEqual([3]u8{ 255, 0, 0 }, pixel(&h, 120, 110));
    try t.expectEqual([3]u8{ 255, 255, 255 }, pixel(&h, 30, 20));
    _ = try h.eval("destroy .v");
    // The same name from a script, and its delete.
    try t.expectEqualStrings("a::::b", try h.eval("image create photo a::::b -width 7"));
    try t.expectEqualStrings("7", try h.eval("a::b cget -width"));
    try t.expectEqualStrings("", try h.eval("image delete a::::b; info commands a::b"));
}
