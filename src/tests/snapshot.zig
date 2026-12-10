//! Tests of `ztk::snapshot` and `ztk::tree` on the headless backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The width and the height in the IHDR chunk of a PNG file.
fn pngSize(b64: []const u8) ![2]u32 {
    var buf: [65536]u8 = undefined;
    const dec = std.base64.standard.Decoder;
    const n = try dec.calcSizeForSlice(b64);
    try dec.decode(buf[0..n], b64);
    try t.expectEqualSlices(u8, "\x89PNG\r\n\x1a\n", buf[0..8]);
    return .{ std.mem.readInt(u32, buf[16..20], .big), std.mem.readInt(u32, buf[20..24], .big) };
}

test "snapshot: a PNG of a widget and of the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40 -background red; place .f -x 10 -y 20; update");
    const sz = try pngSize(try h.eval("ztk::snapshot .f"));
    try t.expectEqual(@as(u32, 60), sz[0]);
    try t.expectEqual(@as(u32, 40), sz[1]);
    // The pixels of the frame are red.
    try t.expectEqualStrings("255 0 0", try h.eval("image create photo shot -data [ztk::snapshot .f]; shot get 30 20"));
    const all = try pngSize(try h.eval("ztk::snapshot ."));
    try t.expectEqual(@as(u32, 200), all[0]);
    try t.expectEqual(@as(u32, 100), all[1]);
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::snapshot .nope"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::snapshot pathName\"", try h.evalError("ztk::snapshot"));
}

test "snapshot: the image shows the widgets after the last pass of the flush" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40 -background red; place .f -x 10 -y 20; update");
    // Each step changes the color and adds the next step, so the work
    // lasts longer than the passes of one flush, as a `fileevent` of gitk does.
    _ = try h.eval(
        \\set ::n 0
        \\proc step {} {
        \\    incr ::n
        \\    .f configure -background [expr {$::n % 2 ? "blue" : "red"}]
        \\    if {$::n < 40} {after 0 step}
        \\}
        \\after 0 step
        \\image create photo shot -data [ztk::snapshot .f]
        \\set ::got [shot get 30 20]
        \\set ::want [expr {[.f cget -background] eq {blue} ? {0 0 255} : {255 0 0}}]
    );
    try t.expectEqualStrings(try h.eval("set ::want"), try h.eval("set ::got"));
    // The steps did not end in the flush, so the test checks a state in the middle.
    try t.expect(!std.mem.eql(u8, try h.eval("set ::n"), "40"));
}

test "tree: the widgets with their geometry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x100; frame .f -width 60 -height 40; place .f -x 10 -y 20; label .f.l -text hi; place .f.l -x 5 -y 6 -width 30 -height 10; update");
    try t.expectEqualStrings("{.f Frame 10 20 60 40 1} {.f.l Label 15 26 30 10 1}", try h.eval("ztk::tree .f"));
    try t.expectEqualStrings(". Ztk 0 0 200 100 1", try h.eval("lindex [ztk::tree] 0"));
}

// The reliefs of Tk (ztk#821): in each theme, a frame and a label give six
// different pictures for the six reliefs, and `raised` has a top edge
// lighter than its bottom edge, both from the background as in Tk. In the
// classic theme a button does too, and its `solid` line is black.
test "snapshot: the six reliefs differ, with the shades of the background" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\proc ::shots {theme w} {
        \\    ztk::style theme $theme
        \\    set seen {}
        \\    foreach r {flat raised sunken groove ridge solid} {
        \\        destroy .x
        \\        if {$w eq "frame"} { frame .x -width 40 -height 20 -relief $r -borderwidth 4 -background #808080 } else { $w .x -text Save -relief $r -borderwidth 4 -background #808080 }
        \\        place .x -x 10 -y 10
        \\        update
        \\        set png [ztk::snapshot .x]
        \\        dict set seen $png $r
        \\        if {$r in {raised solid}} {
        \\            catch {image delete shot}
        \\            image create photo shot -data $png
        \\            set ::edge($r) [list [shot get 20 1] [shot get 20 [expr {[image height shot] - 2}]]]
        \\        }
        \\    }
        \\    return [dict size $seen]
        \\}
        \\wm geometry . 300x100
    );
    for ([_][]const u8{ "modern", "classic" }) |theme| {
        for ([_][]const u8{ "frame", "label" }) |w| {
            var buf: [64]u8 = undefined;
            try t.expectEqualStrings("6", try h.eval(try std.fmt.bufPrint(&buf, "shots {s} {s}", .{ theme, w })));
            // The light shade of #808080 is #bfbfbf, and the dark one #4c4c4c, as TkpGetShadows gives them.
            try t.expectEqualStrings("{191 191 191} {76 76 76}", try h.eval("set ::edge(raised)"));
        }
    }
    try t.expectEqualStrings("6", try h.eval("shots classic button"));
    try t.expectEqualStrings("{0 0 0} {0 0 0}", try h.eval("set ::edge(solid)"));
}
