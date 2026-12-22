//! Tests of a stroke inside and outside of a closed shape of the canvas
//! (`-strokealign` and the `align` of a layer of `-strokes`, ztk#1256):
//! the pixels, the box, the pick, the exports, and the messages. The
//! expected values follow docs/dev/canvas-scene.md, as Tk has no such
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

/// `row Y` gives the runs of red in a row of the canvas, as pairs of the
/// first and the last pixel.
const setup =
    \\canvas .c -background white -scrollregion {0 0 99 99} -highlightthickness 0 -borderwidth 0
    \\image create photo shot
    \\proc row {y} { .c image shot; set out {}; set in 0
    \\  for {set x 0} {$x < 100} {incr x} { lassign [shot get $x $y] r g; set red [expr {$r > 200 && $g < 60}]
    \\    if {$red != $in} { lappend out [expr {$red ? $x : $x - 1}]; set in $red } }
    \\  return $out }
;

test "canvas align: each closed type draws its stroke on the one side" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    const shapes = [_][]const u8{
        "rectangle 20 20 60 60",
        "polygon 20 20 60 20 60 60 20 60 -joinstyle miter -fill {}",
        "path {M 20 20 H 60 V 60 H 20 Z}",
        "path {M 20 20 V 60 H 60 V 20 Z} -fillrule evenodd",
    };
    for (shapes) |s| {
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, ".c delete all; .c create {s} -outline red -width 6", .{s}));
        try expectAll(&h, &.{
            .{ "row 40", "17 22 57 62" },
            .{ ".c itemconfigure all -strokealign inside; row 40", "20 25 54 59" },
            .{ "row 22", "20 59" },
            .{ "row 18", "" },
            .{ ".c itemconfigure all -strokealign outside; row 40", "14 19 60 65" },
            .{ "row 15", "14 65" },
            .{ "row 22", "14 19 60 65" },
            // A layer with no align has the option of the item.
            .{ ".c itemconfigure all -strokes {{paint red width 4}}; row 40", "16 19 60 63" },
            .{ ".c itemconfigure all -strokes {{paint red width 4 align inside}}; row 40", "20 23 56 59" },
            .{ ".c itemconfigure all -strokes {{paint red width 4 align center}}; row 40", "18 21 58 61" },
        });
    }
    // The stroke of an oval stays in its box, and out of it.
    try expectAll(&h, &.{
        .{ ".c delete all; .c create oval 20 20 60 60 -outline red -width 6 -strokealign inside; row 40", "20 25 54 59" },
        .{ ".c itemconfigure all -strokealign outside; row 40", "14 19 60 65" },
        // A slice of a pie: the straight edge at x 40 and the bow at 60.
        .{ ".c delete all; .c create arc 20 20 60 60 -start -90 -extent 180 -style chord -outline red -width 4 -strokealign inside; row 40", "40 43 56 59" },
        .{ ".c itemconfigure all -strokealign outside; row 40", "36 39 60 63" },
        // An open shape keeps its stroke on the center.
        .{ ".c delete all; .c create line 20 0 20 90 -fill red -width 6 -strokealign inside; row 40", "17 22" },
        .{ ".c delete all; .c create path {M 20 0 V 90 M 50 0 H 80 V 90 H 50 Z} -outline red -width 6 -strokealign inside; row 40", "17 22 50 55 74 79" },
        // The hole of a shape: inside is the side of the paint.
        .{ ".c delete all; .c create path {M 10 10 H 90 V 90 H 10 Z M 30 30 H 70 V 70 H 30 Z} -fillrule evenodd -outline red -width 4 -strokealign inside; row 50", "10 13 26 29 70 73 86 89" },
        .{ ".c itemconfigure all -strokealign outside; row 50", "6 9 30 33 66 69 90 93" },
        // A transform and a view scale the stroke with the shape.
        .{ ".c delete all; .c create rectangle 10 10 30 30 -outline red -width 3 -strokealign inside -transform {2 0 0 2 0 0}; row 40", "20 25 54 59" },
    });
}

test "canvas align: the box and the pick follow the side" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectAll(&h, &.{
        .{ "set r [.c create rectangle 20 20 60 60 -outline red -width 10]; .c bbox $r", "15 15 65 65" },
        .{ ".c itemconfigure $r -strokealign inside; .c bbox $r", "20 20 60 60" },
        .{ ".c itemconfigure $r -strokealign outside; .c bbox $r", "10 10 70 70" },
        .{ ".c find overlapping 11 40 12 41", "1" },
        .{ ".c find overlapping 21 40 22 41", "" },
        .{ ".c itemconfigure $r -strokealign inside; .c find overlapping 11 40 12 41", "" },
        .{ ".c find overlapping 28 40 29 41", "1" },
        .{ ".c find overlapping 32 40 33 41", "" },
        .{ ".c itemconfigure $r -strokealign center -strokes {{paint red width 8 align outside} {paint blue width 2}}; .c bbox $r", "12 12 68 68" },
        .{ ".c delete all; set p [.c create path {M 20 20 H 60 V 60 H 20 Z} -outline red -width 10 -strokealign outside]; .c find overlapping 11 40 12 41", "2" },
        .{ ".c find overlapping 24 40 25 41", "" },
        .{ ".c itemconfigure $p -strokealign inside; .c find overlapping 11 40 12 41", "" },
        .{ ".c find overlapping 27 40 28 41", "2" },
    });
}

test "canvas align: options, messages, and the list of Tk" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectAll(&h, &.{
        .{ "set r [.c create rectangle 20 20 60 60]; .c itemcget $r -strokealign", "center" },
        .{ "llength [.c itemconfigure $r]", "23" },
        .{ "catch {.c itemconfigure $r -strokealign middle} m; set m", "bad stroke align \"middle\": must be center, inside, or outside" },
        .{ ".c itemcget $r -strokealign", "center" },
    });
}

test "canvas align: svg, pdf, and postscript clip a stroke of twice the width" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c create rectangle 20 20 60 60 -outline red -width 6 -strokealign inside");
    const svg = try h.eval(".c svg -x 0 -y 0 -width 100 -height 100");
    // The clip path, and the stroke that names it.
    const id_at = std.mem.indexOf(u8, svg, "<clipPath id=\"") orelse {
        std.debug.print("{s}\n", .{svg});
        return error.TestExpectedEqual;
    };
    const id = svg[id_at + 14 ..][0..std.mem.indexOfScalar(u8, svg[id_at + 14 ..], '"').?];
    var use_buf: [64]u8 = undefined;
    std.testing.expect(std.mem.indexOf(u8, svg, try std.fmt.bufPrint(&use_buf, "clip-path=\"url(#{s})\" fill=\"none\"", .{id})) != null) catch |e| {
        std.debug.print("{s}\n", .{svg});
        return e;
    };
    try t.expect(std.mem.indexOf(u8, svg, "stroke-width=\"12\"") != null);
    _ = try h.eval(".c itemconfigure all -strokealign outside");
    const out = try h.eval(".c svg -x 0 -y 0 -width 100 -height 100");
    try t.expect(std.mem.indexOf(u8, out, " clip-rule=\"evenodd\"/></clipPath>") != null);
    for ([_][]const u8{ "ztk", "tk" }) |d| {
        var buf: [120]u8 = undefined;
        const ps = try h.eval(try std.fmt.bufPrint(&buf, ".c postscript -width 100 -height 100 -dialect {s}", .{d}));
        try t.expect(std.mem.indexOf(u8, ps, "eoclip newpath\n") != null);
        try t.expect(std.mem.indexOf(u8, ps, "12 setlinewidth") != null);
    }
    try t.expect(std.mem.startsWith(u8, try h.eval(".c pdf -x 0 -y 0 -width 100 -height 100"), "%PDF-"));
}

test "canvas align: the box holds an open subpath, the miters, and a layer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    // `out` gives 1 when a pixel that is not white is out of the box of the item.
    _ = try h.eval(
        \\proc out {} { .c image shot; lassign [.c bbox all] x0 y0 x1 y1; set n 0
        \\  for {set y 0} {$y < 100} {incr y} { for {set x 0} {$x < 100} {incr x} {
        \\    if {[shot get $x $y] ne {255 255 255}} { incr n; if {$x < $x0 || $y < $y0 || $x >= $x1 || $y >= $y1} { return "$x $y [.c bbox all]" } } } }
        \\  return [expr {$n > 0 ? "in" : "empty"}] }
    );
    const shapes = [_][]const u8{
        "arc 30 30 80 80 -style chord -extent 100",
        "arc 30 30 80 80 -style chord -start 200 -extent 250",
        "arc 30 30 80 80 -style pieslice -extent 60",
        "arc 30 30 80 80 -style pieslice -start 40 -extent 100",
        "path {M 40 40 L 60 40 L 50 60 Z} -joinstyle miter",
        "path {M 40 40 L 60 40 L 50 60 Z M 20 80 L 60 80}",
        "oval 30 30 70 70",
        "oval 50 50 50 50",
        "rectangle 50 50 50 50",
        "rectangle 30 50 60 50",
    };
    for (shapes) |s| {
        var buf: [300]u8 = undefined;
        t.expectEqualStrings("in", h.eval(try std.fmt.bufPrint(&buf, ".c delete all; .c create {s} -outline red -width 11 -strokealign outside; out", .{s})) catch "failed") catch |e| {
            std.debug.print("shape {s}\n", .{s});
            return e;
        };
        t.expectEqualStrings("in", h.eval(try std.fmt.bufPrint(&buf, ".c delete all; .c create {s} -outline {{}} -strokes {{{{paint red width 11 align outside}}}}; out", .{s})) catch "failed") catch |e| {
            std.debug.print("layer of {s}\n", .{s});
            return e;
        };
    }
    try expectAll(&h, &.{
        // An open subpath keeps its stroke on the line.
        .{ ".c delete all; set p [.c create path {M 20 50 L 80 50} -outline red -width 40 -strokealign inside]; list [out] [.c find enclosed 10 45 90 55]", "in {}" },
        .{ "expr {[.c find overlapping 50 32 51 33] eq $p}", "1" },
        .{ ".c itemconfigure $p -outline {} -strokes {{paint red width 40 align inside}}; list [out] [expr {[.c find overlapping 50 32 51 33] eq $p}]", "in 1" },
        // A search finds a layer out of a shape with no outline, and only
        // the stroke of a shape with no fill.
        .{ ".c delete all; set r [.c create rectangle 30 30 70 70 -outline {} -strokes {{paint red width 10 align outside}}]; expr {[.c find overlapping 22 50 23 51] eq $r}", "1" },
        .{ ".c find overlapping 49 49 51 51", "" },
        .{ ".c delete all; set r [.c create oval 30 30 70 70 -outline {} -strokes {{paint red width 10 align outside}}]; expr {[.c find overlapping 22 50 23 51] eq $r}", "1" },
        .{ ".c delete all; set r [.c create path {M 30 30 H 70 V 70 H 30 Z} -outline {} -strokes {{paint red width 10 align outside}}]; expr {[.c find overlapping 22 50 23 51] eq $r}", "1" },
        // A shape with no size has all of its outside stroke.
        .{ ".c delete all; .c create rectangle 50 50 50 50 -outline red -width 5 -strokealign outside; list [row 44] [row 45] [row 54] [row 55]", "{} {45 54} {45 54} {}" },
        .{ ".c delete all; .c create rectangle 40 50 60 50 -outline red -width 5 -strokealign outside; row 50", "35 64" },
    });
}

test "canvas align: the result of a boolean has the align of the bottom item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectAll(&h, &.{
        .{ ".c create rectangle 20 20 45 60 -outline red -width 6 -strokealign outside -tags u; .c create rectangle 40 20 60 60 -outline blue -tags u; set p [.c path unite u]; .c itemcget $p -strokealign", "outside" },
        .{ "row 40", "14 19 60 65" },
        .{ "expr {[.c find overlapping 15 40 16 41] eq $p}", "1" },
        .{ ".c delete all; .c create rectangle 20 20 45 60 -outline red -strokes {{paint red width 4 align inside}} -tags u; .c create rectangle 40 20 60 60 -tags u; set p [.c path unite u]; row 40", "20 23 56 59" },
        // The stroke of a line and of an open arc stays on the center, so
        // the closed path of the result has no align from it.
        .{ ".c delete all; .c create line 20 20 60 20 60 60 -fill red -strokealign inside -tags u; .c create rectangle 40 20 60 60 -tags u; .c itemcget [.c path unite u] -strokealign", "center" },
        .{ ".c delete all; .c create arc 20 20 60 60 -style arc -extent 200 -strokealign outside -tags u; .c create rectangle 40 20 60 60 -tags u; .c itemcget [.c path unite u] -strokealign", "center" },
        // An option of the command goes before that of the item.
        .{ ".c delete all; .c create rectangle 20 20 45 60 -strokealign outside -tags u; .c create rectangle 40 20 60 60 -tags u; .c itemcget [.c path unite u -strokealign inside] -strokealign", "inside" },
    });
}

test "canvas align: the export of an artboard has the clip of the stroke" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval(".c artboard create page -box {10 10 90 70}; .c create rectangle 20 20 60 60 -outline red -width 6 -strokealign outside");
    try expectAll(&h, &.{
        .{ "set svg [.c svg -artboard page]; list [regexp {viewBox=\"0 0 80 60\"} $svg] [string match *<clipPath* $svg] [string match {*stroke-width=\"12\"*} $svg]", "1 1 1" },
        .{ "string equal $svg [.c svg -x 10 -y 10 -width 80 -height 60]", "1" },
    });
}
