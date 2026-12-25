//! Tests of a path item of the canvas with the commands of Tk (ztk#1249):
//! `coords`, `move`, `scale`, `rotate`, `index`, `insert`, `dchars`,
//! `rchars`, `imove`, and `postscript`, with lines, curves, and arcs. The
//! expected values follow docs/dev/canvas-scene.md, as Tk has no path
//! item.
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

test "canvas path: coords, move, scale, and rotate with curves and arcs" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c
        \\proc near {a b} { foreach x $a y $b { if {![string is double -strict $x]} { if {$x ne $y} { return "$x is not $y in $a" } } elseif {abs($x - $y) > 1e-6} { return "$x is not $y in $a" } }; return [expr {[llength $a] == [llength $b]}] }
    );
    try expectAll(&h, &.{
        .{ "set p [.c create path {M 0 0 L 10 0 C 10 5 5 10 0 10 Q -5 5 0 2 A 4 3 20 1 0 8 6 Z}]", "1" },
        // An arc gives its end point only.
        .{ ".c coords $p", "0.0 0.0 10.0 0.0 10.0 5.0 5.0 10.0 0.0 10.0 -5.0 5.0 0.0 2.0 8.0 6.0" },
        .{ ".c coords $p {1 1 10 0 10 5 5 10 0 10 -5 5 0 2 9 9}; .c itemcget $p -d", "M 1 1 L 10 0 C 10 5 5 10 0 10 Q -5 5 0 2 A 4 3 20 1 0 9 9 Z" },
        .{ ".c move $p 10 20; .c itemcget $p -d", "M 11 21 L 20 20 C 20 25 15 30 10 30 Q 5 25 10 22 A 4 3 20 1 0 19 29 Z" },
        // The same factor on both axes keeps the arc.
        .{ ".c scale $p 10 20 2 2; .c itemcget $p -d", "M 12 22 L 30 20 C 30 30 20 40 10 40 Q 0 30 10 24 A 8 6 20 1 0 28 38 Z" },
        // A mirror turns the sweep and the axis angle around.
        .{ ".c scale $p 10 20 -1 1; .c itemcget $p -d", "M 8 22 L -10 20 C -10 30 0 40 10 40 Q 20 30 10 24 A 8 6 -20 1 1 -8 38 Z" },
        // A turn of 90 degrees anticlockwise turns the axis of the arc.
        .{ "set q [.c create path {M 10 0 A 6 3 0 0 1 20 0}]; .c rotate $q 0 0 90; near [.c itemcget $q -d] {M 0 -10 A 6 3 -90 0 1 0 -20}", "1" },
        // Two factors: the arc is cubics, and its box is the scaled box.
        .{ "set r [.c create path {M 0 10 A 10 10 0 0 1 20 10 Z} -outline {}]; .c bbox $r", "-1 -1 21 11" },
        .{ ".c scale $r 0 0 1 3; string map {. {}} [regexp -all -inline {[A-Z]} [.c itemcget $r -d]]", "M C C Z" },
        .{ ".c bbox $r", "-1 -1 21 31" },
        .{ "llength [.c coords $r]", "14" },
        // The scale and the turn go into a transform, and the data stays.
        .{ "set s [.c create path {M 0 0 A 4 2 0 0 1 8 0} -transform {1 0 0 1 5 5}]; .c scale $s 0 0 1 2; list [.c itemcget $s -d] [.c transform $s]", "{M 0 0 A 4 2 0 0 1 8 0} {1 0 0 2 5 10}" },
    });
}

test "canvas path: index, insert, dchars, rchars, and imove" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    try expectAll(&h, &.{
        .{ "set p [.c create path {M 0 0 L 10 0 C 10 5 5 10 0 10 Z}]", "1" },
        .{ ".c index $p end", "10" },
        .{ ".c index $p 3", "2" },
        .{ ".c index $p @11,4", "4" },
        .{ ".c insert $p 2 {5 -5}; .c itemcget $p -d", "M 0 0 L 5 -5 L 10 0 C 10 5 5 10 0 10 Z" },
        .{ ".c insert $p end {1 8 1 7}; .c itemcget $p -d", "M 0 0 L 5 -5 L 10 0 C 10 5 5 10 0 10 L 1 8 L 1 7 Z" },
        .{ ".c coords $p", "0.0 0.0 5.0 -5.0 10.0 0.0 10.0 5.0 5.0 10.0 0.0 10.0 1.0 8.0 1.0 7.0" },
        .{ ".c dchars $p 12 end; .c itemcget $p -d", "M 0 0 L 5 -5 L 10 0 C 10 5 5 10 0 10 Z" },
        .{ ".c dchars $p 6; .c itemcget $p -d", "M 0 0 L 5 -5 L 10 0 Q 5 10 0 10 Z" },
        .{ ".c dchars $p 0; .c itemcget $p -d", "M 5 -5 L 10 0 Q 5 10 0 10 Z" },
        .{ ".c imove $p 2 12 1; .c itemcget $p -d", "M 5 -5 L 12 1 Q 5 10 0 10 Z" },
        .{ ".c rchars $p 2 2 {20 20 21 21}; .c itemcget $p -d", "M 5 -5 L 20 20 L 21 21 Q 5 10 0 10 Z" },
        .{ ".c bbox $p; .c dchars $p 0 end; list [.c coords $p] [.c itemcget $p -d] [.c bbox $p]", "{} {} {}" },
        .{ ".c scale $p 0 0 2 3; .c rotate $p 0 0 10; update; .c insert $p 0 {1 2 3 4}; .c itemcget $p -d", "M 1 2 L 3 4" },
    });
    // A bad list adds no point and gives no error, as for a line in Tk.
    try expectAll(&h, &.{.{ ".c insert $p 0 {1 2 3}; .c insert $p 0 {1 x}; .c itemcget $p -d", "M 1 2 L 3 4" }});
    try t.expectEqualStrings("bad index \"foo\"", try h.evalError(".c index $p foo"));
    try expectAll(&h, &.{
        .{ "catch {.c index $p foo}; set errorCode", "TK CANVAS ITEM_INDEX PATH" },
        // The history puts the curve back.
        .{ ".c history on; .c itemconfigure $p -d {M 0 0 Q 5 5 10 0}; .c history mark; .c dchars $p 2; .c itemcget $p -d", "M 0 0 L 10 0" },
        .{ ".c history undo; .c itemcget $p -d", "M 0 0 Q 5 5 10 0" },
    });
}

test "canvas path: the history brings back a path with no point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c; .c history on; proc d {} { global p; list [.c find all] [.c itemcget $p -d] }");
    try expectAll(&h, &.{
        .{ "set p [.c create path {M 0 0 L 9 0} -outline red]; .c history mark; .c dchars $p 0 end; .c history mark; .c insert $p 0 {1 1 2 2}; .c history mark; .c delete $p; .c history mark; .c find all", "" },
        .{ ".c history undo; d", "1 {M 1 1 L 2 2}" },
        .{ ".c history undo; d", "1 {}" },
        .{ ".c history undo; d", "1 {M 0 0 L 9 0}" },
        .{ ".c history redo; d", "1 {}" },
        // The delete of an empty path, and its undo.
        .{ ".c delete $p; .c history mark; .c history undo; list [d] [.c itemcget $p -outline]", "{1 {}} red" },
        .{ ".c insert $p 0 {3 3 4 4}; .c itemcget $p -d", "M 3 3 L 4 4" },
    });
    // A script still gives a path a point.
    try t.expectEqualStrings("bad path data \"\": no point", try h.evalError(".c create path {}"));
    try t.expectEqualStrings("bad path data \"\": no point", try h.evalError(".c itemconfigure $p -d {}"));
}

test "canvas path: rchars of the last point of a shape stays in that shape" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Drew found this one: two shapes in one path. A delete and then an
    // insert at the same index put the new point into the second shape.
    try expectAll(&h, &.{
        .{ "canvas .c; set p [.c create path {M 0 0 L 10 0 L 10 10 Z M 50 50 L 60 50 L 60 60 Z}]; .c rchars $p 4 5 {11 11}; .c itemcget $p -d", "M 0 0 L 10 0 L 11 11 Z M 50 50 L 60 50 L 60 60 Z" },
        // An open first shape, and two new points for one.
        .{ "set q [.c create path {M 0 0 L 10 0 L 10 10 M 50 50 L 60 50}]; .c rchars $q 4 5 {11 11 12 12}; .c itemcget $q -d", "M 0 0 L 10 0 L 11 11 L 12 12 M 50 50 L 60 50" },
        // The start of the second shape: the new point is its start.
        .{ ".c rchars $p 6 7 {51 51}; .c itemcget $p -d", "M 0 0 L 10 0 L 11 11 Z M 51 51 L 60 50 L 60 60 Z" },
        // The last point of all, and the same count of coordinates as before.
        .{ ".c rchars $p 10 11 {61 61}; list [.c itemcget $p -d] [llength [.c coords $p]]", "{M 0 0 L 10 0 L 11 11 Z M 51 51 L 60 50 L 61 61 Z} 12" },
    });
}

test "canvas path: a bad list of rchars only deletes, as for a line" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try expectAll(&h, &.{
        .{ "canvas .c; .c create path {M 0 0 L 9 0 L 9 9 L 0 9}; .c create line 0 0 9 0 9 9 0 9; .c rchars all 0 2 {1 2 3}; list [.c coords 1] [.c coords 2]", "{9.0 9.0 0.0 9.0} {9.0 9.0 0.0 9.0}" },
        .{ ".c rchars all 0 0 {1 x}; list [.c itemcget 1 -d] [.c coords 2]", "{M 0 9} {0.0 9.0}" },
    });
}

test "canvas path: postscript in the two dialects" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 100 -height 100
        \\.c create path {M 0 0 L 30 0 Q 30 30 0 30 A 15 15 0 0 1 0 0 Z M 5 5 L 9 5 L 9 9 Z} -fill red -fillrule evenodd -outline blue -width 3 -capstyle round -joinstyle miter -miterlimit 6 -dash {4 2}
        \\proc ops {d} { regexp -all -inline {moveto|lineto|curveto|closepath|eofill|stroke|setmiterlimit} [lindex [split [string map [list "% item 1\n" \1 "clip newpath\n" \1] [.c postscript -dialect $d]] \1] end] }
    );
    const shape = "moveto lineto curveto curveto curveto closepath moveto lineto lineto closepath";
    try t.expectEqualStrings(shape ++ " eofill setmiterlimit stroke", try h.eval("ops ztk"));
    try t.expectEqualStrings(shape ++ " eofill " ++ shape ++ " setmiterlimit stroke", try h.eval("ops tk"));
    // The quadratic curve as a cubic, and the numbers of the stroke.
    try t.expectEqualStrings("1", try h.eval("string match {*\n30 20 20 30 0 30 curveto*6 setmiterlimit 3 setlinewidth 1 setlinecap 0 setlinejoin*} [.c postscript -dialect ztk]"));
}

test "canvas path: a text along a path follows the edit of the path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 300 -height 200 -highlightthickness 0 -borderwidth 0; pack .c
        \\set p [.c create path {M 0 50 L 200 50}]; set t [.c create text 0 0 -text Word -along $p]; update; .c bbox $t
        \\# `same` compares the text with one made after the edit.
        \\proc same {script} { global p t; .c bbox $t; set old [.c bbox $t]; eval $script
        \\  set new [.c bbox $t]; set u [.c create text 0 0 -text Word -along $p]; set want [.c bbox $u]; .c delete $u
        \\  list [expr {$new eq $want}] [expr {$new ne $old}] }
    );
    try expectAll(&h, &.{
        .{ "same {.c insert $p 0 {0 150}}", "1 1" },
        .{ "same {.c dchars $p 2 end}", "1 1" },
        // One point has no length, so the text does not show.
        .{ ".c bbox $t", "" },
        .{ "same {.c insert $p end {150 150}}", "1 1" },
        .{ "same {.c rchars $p 2 3 {0 0 80 80}}", "1 1" },
        .{ "same {.c imove $p 0 100 100}", "1 1" },
        .{ "same {.c scale $p 0 0 0.5 2}", "1 1" },
        .{ "same {.c dchars $p 0 end}; .c bbox $t", "" },
        .{ ".c delete $t; .c create line 0 50 200 50 -tags l; set p l; set t [.c create text 0 0 -text Word -along l]; same {.c insert l 0 {0 150}}", "1 1" },
    });
    // The undo of the edit puts the text back too.
    _ = try h.eval(".c delete all; .c history on; set p [.c create path {M 0 50 L 200 50}]; set t [.c create text 0 0 -text Word -along $p]; .c history mark; set was [.c bbox $t]; .c dchars $p 0 end; .c history mark");
    try t.expectEqualStrings("{} 1", try h.eval("list [.c bbox $t] [.c history undo; expr {[.c bbox $t] eq $was}]"));
}
