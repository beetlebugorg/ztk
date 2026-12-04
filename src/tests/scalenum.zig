//! Tests of `::tk::scalingPct` and `tk::ScaleNum` of the library of Tk 9
//! (`src/library/tk.tcl`): the percentage of `tk scaling` by the rule of
//! the manual page tkvars, its update at each `tk scaling`, and the
//! scaled numbers.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "tk::ScaleNum: 20 at 100% and at 200%, and the percentage of each tk scaling" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The default scaling of ztk is 100%: the backend scales the pixels.
    try t.expectEqualStrings("100 20 7 2.5", try h.eval("list $::tk::scalingPct [tk::ScaleNum 20] [tk::ScaleNum 7] [tk::ScaleNum 2.5]"));
    try t.expectEqualStrings("200 40 14", try h.eval("tk scaling [expr {200 / 75.0}]; list $::tk::scalingPct [tk::ScaleNum 20] [tk::ScaleNum 7]"));
    // [tk scaling] * 75, to the nearest multiple of 25, and at least 100.
    try t.expectEqualStrings("100 125 125 150 225 300", try h.eval("lmap s {1.0 1.5 1.6 2.0 3.0 4.0} {tk scaling $s; set ::tk::scalingPct}"));
    try t.expectEqualStrings("100", try h.eval("tk scaling 1.3333333333333333; set ::tk::scalingPct"));
}
