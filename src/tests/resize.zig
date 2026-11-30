//! Tests of the cost of a frame during a resize: the paint skips the
//! widgets outside the clip, and `wm` finds the grid of `-setgrid` with
//! a walk in Zig that runs a script only for each text and listbox. The
//! times of tools/resize-frame.sh are not stable on a shared machine, so
//! these tests count the work.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "resize: the paint skips the widgets outside the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x100
        \\frame .f; place .f -x 0 -y 0 -width 200 -height 40000
        \\for {set i 0} {$i < 2000} {incr i} { label .f.l$i -text "Line $i"; place .f.l$i -x 0 -y [expr {$i * 20}] -width 200 -height 20 }
        \\update
    );
    const before = h.app.paint_count;
    _ = try h.eval("wm geometry . 210x110; update");
    const painted = h.app.paint_count - before;
    // The toplevel, the frame, and the labels in the 110 rows of the window.
    try t.expect(painted > 3);
    try t.expect(painted < 20);
    // A widget in view is painted.
    try t.expect(h.app.lastScene().quads.items.len > 5);
}

test "resize: wm walks the tree in Zig to find a grid" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\rename ::ztk::priv::wmgrid ::ztk::priv::wmgrid0
        \\proc ::ztk::priv::wmgrid {w} { incr ::calls; ::ztk::priv::wmgrid0 $w }
        \\set calls 0
        \\for {set i 0} {$i < 500} {incr i} { frame .f$i; pack .f$i }
        \\text .t -width 20 -height 5; pack .t
        \\listbox .lb -setgrid 1 -width 10 -height 4; pack .lb
        \\update
        \\wm geometry .
    );
    // One call for the text, and one for the listbox, which gives the grid.
    try t.expectEqualStrings("2", try h.eval("set calls"));
    try t.expect(std.mem.startsWith(u8, try h.eval("wm geometry ."), "10x4"));
}
