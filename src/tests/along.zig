//! Tests of a text along a path (`canvas/along.zig`, ztk#1260): the
//! place, the box, and the hit test of the glyphs, the changes of the
//! base item, `move`, the history, the exports, and hostile input. A
//! straight base line has a known answer: the place of a level text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const canvas = @import("../canvas/canvas.zig");
const along = @import("../canvas/along.zig");
const xform = @import("../canvas/xform.zig");
const t = std.testing;

const setup =
    \\canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -background white
    \\pack .c
    \\proc near {a b {d 1.5}} { foreach x $a y $b { if {abs($x-$y) > $d} {return "$a <> $b"} }; expr {[llength $a] == [llength $b]} }
    \\proc mid {id} { lassign [.c bbox $id] a b c d; list [expr {($a+$c)/2.0}] [expr {($b+$d)/2.0}] }
    \\proc size {id} { lassign [.c bbox $id] a b c d; list [expr {$c-$a}] [expr {$d-$b}] }
    \\
;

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

/// The box of the red quads of the last paint, or null for none.
fn red(h: *Harness) ?[4]f32 {
    var b: ?[4]f32 = null;
    for (h.app.lastScene().quads.items) |q| {
        if (!(q.fill[0] > 0.9 and q.fill[1] < 0.1 and q.fill[2] < 0.1 and q.fill[3] > 0.3)) continue;
        const r: [4]f32 = .{ q.rect[0], q.rect[1], q.rect[0] + q.rect[2], q.rect[1] + q.rect[3] };
        b = if (b) |o| .{ @min(o[0], r[0]), @min(o[1], r[1]), @max(o[2], r[2]), @max(o[3], r[3]) } else r;
    }
    return b;
}

test "canvas along: the options and their errors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v8_6);
    _ = try h.eval(setup);
    try expectAll(&h, &.{
        .{ ".c create line 0 100 400 100 -tags base", "1" },
        .{ ".c create text 0 0 -text Hi", "2" },
        // The list of Tk has no option of ztk until a script sets one.
        .{ "lsearch -glob [.c itemconfigure 2] -along*", "-1" },
        .{ "list [.c itemcget 2 -along] [.c itemcget 2 -alongoffset] [.c itemcget 2 -alongalign] [.c itemcget 2 -alongnormal]", "{} 0 tangent 0" },
        .{ ".c itemconfigure 2 -along base -alongoffset 50%; list [.c itemcget 2 -along] [.c itemcget 2 -alongoffset]", "base 50%" },
        .{ "catch {.c itemconfigure 2 -alongoffset 5x} m; set m", "bad screen distance \"5x\"" },
        .{ "catch {.c itemconfigure 2 -alongoffset 5c%} m; set m", "bad screen distance \"5c%\"" },
        .{ "catch {.c itemconfigure 2 -alongoffset %} m; set m", "bad screen distance \"%\"" },
        .{ "catch {.c itemconfigure 2 -alongoffset nan%} m; set m", "bad screen distance \"nan%\"" },
        .{ "catch {.c itemconfigure 2 -alongnormal x} m; set m", "bad screen distance \"x\"" },
        .{ "catch {.c itemconfigure 2 -alongalign up} m; set m", "bad alignment \"up\": must be none or tangent" },
        .{ "catch {.c itemconfigure 2 -along {a &&}} m; set m", "missing tag in tag search expression" },
        .{ "catch {.c create rectangle 0 0 1 1 -along base} m; set m", "unknown option \"-along\"" },
        // An error changes no option.
        .{ "list [.c itemcget 2 -along] [.c itemcget 2 -alongoffset]", "base 50%" },
    });
}

test "canvas along: a straight path places the text as a level text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 50 200 -text {Hello path} -anchor nw -tags flat
        \\.c create text 0 0 -text {Hello path} -along base -alongoffset 50 -anchor w -tags on
        \\lassign [.c bbox flat] fx0 fy0 fx1 fy1
        \\lassign [.c bbox on] x0 y0 x1 y1
        \\set asc [font metrics TkDefaultFont -ascent]
    );
    try expectAll(&h, &.{
        .{ "near [list $x0 $x1 $y0 [expr {$y1-$y0}]] [list $fx0 $fx1 [expr {100-$asc}] [expr {$fy1-$fy0}]]", "1" },
        // The middle and the end of the text at the offset.
        .{ ".c itemconfigure on -anchor center -alongoffset 50%; near [lindex [mid on] 0] 200", "1" },
        .{ ".c itemconfigure on -anchor e -alongoffset 100%; near [lindex [.c bbox on] 2] 400", "1" },
        // Above the path by 10, and the coordinates stay.
        .{ ".c itemconfigure on -alongnormal 10; list [near [lindex [.c bbox on] 1] [expr {90-$asc}]] [.c coords on]", "1 {0.0 0.0}" },
        // The characters under a point are those of the level text.
        .{
            \\.c itemconfigure on -anchor w -alongoffset 50 -alongnormal 0
            \\set r {}
            \\for {set x 40} {$x < 130} {incr x} {
            \\  if {[.c index on @$x,95] != [.c index flat @$x,205]} {lappend r $x}
            \\}
            \\expr {[llength $r] <= 12}
            ,
            "1",
        },
        .{ "list [.c index on @40,95] [.c index on @390,95]", "0 10" },
        // `-angle` has no effect on a path.
        .{ "set b [.c bbox on]; .c itemconfigure on -angle 30; expr {[.c bbox on] eq $b}", "1" },
    });
}

test "canvas along: glyphs off the path do not show, and a closed path goes on" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 100 100 150 100 -tags base
        \\.c create text 0 0 -text WWWWWWWWWWWWWWWW -along base -anchor w -tags on
        \\proc shown {} { lassign [.c bbox on] a b c d; list $a $c }
    );
    try expectAll(&h, &.{
        .{ "lassign [shown] a b; expr {$a >= 100 && $a <= 101 && $b > 130 && $b < 165}", "1" },
        .{ ".c itemconfigure on -alongoffset 60; .c bbox on", "" },
        .{ ".c itemconfigure on -alongoffset -5000; .c bbox on", "" },
        .{ ".c find overlapping 0 0 400 300", "1" },
        // Around a square of 40 by 40: each side has glyphs, and no
        // glyph is there two times.
        .{ ".c create rectangle 100 100 140 140 -tags box; .c itemconfigure on -along box -alongoffset 20 -text {WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW}; near [mid on] {120 120} 4", "1" },
        .{ "lassign [.c bbox on] a b c d; expr {$a < 95 && $b < 95 && $c > 145 && $d > 145}", "1" },
    });
}

test "canvas along: a negative offset and an offset past the end of the path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 100 100 300 100 -tags base
        \\.c create rectangle 100 100 200 200 -tags box
        \\.c create text 0 0 -text [string repeat M 20] -along base -anchor w -tags on
        \\set w [font measure TkDefaultFont [string repeat M 20]]
        \\proc at {a o} { .c itemconfigure on -anchor $a -alongoffset $o; .c bbox on }
    );
    try expectAll(&h, &.{
        // On an open path the part of the text on the path shows.
        .{ "lassign [at w -50%] a b c d; list [expr {$a >= 99 && $a < 112}] [near $c [expr {$w}] 14]", "1 1" },
        .{ "lassign [at w -100] a b c d; near $c $w 14", "1" },
        .{ "lassign [at e 150%] a b c d; list [near $a [expr {400-$w}] 14] [expr {$c > 288 && $c <= 301}]", "1 1" },
        .{ "list [at e -1] [at w 150%] [at center 300%]", "{} {} {}" },
        // On a closed path an offset wraps: 150% is 50%, and -50% too.
        .{ ".c itemconfigure on -along box -text Text; foreach a {w center e} { set b [at $a 50%]; if {$b eq {} || [at $a 150%] ne $b || [at $a -50%] ne $b || [at $a -200] ne $b || [at $a 600] ne $b} {error $a} }", "" },
    });
}

test "canvas along: one turn of a closed path for each anchor, in both directions of writing" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The square starts at 100 100 and goes to the right: the point
    // `after` is just after the start of the path, and `before` is on the
    // last side, just before its end.
    _ = try h.eval(setup ++
        \\.c create rectangle 100 100 140 140 -tags box
        \\.c create text 0 0 -along box -tags on
        \\set ltr [string repeat abcd 25]
        \\set rtl [string repeat "\u05d0\u05d1\u05d2\u05d3" 25]
        \\proc ends {text anchor} {
        \\  .c itemconfigure on -text $text -anchor $anchor
        \\  list [.c index on @103,97] [.c index on @97,103]
        \\}
        \\proc shown {} { regexp -all {gsave \[} [.c postscript -x 0 -y 0 -width 400 -height 300] }
    );
    try expectAll(&h, &.{
        // Left to right. `w`: from the first character, for one turn.
        .{ "lassign [ends $ltr w] a b; list [expr {$a < 3}] [expr {$b > 10 && $b < 50}]", "1 1" },
        // `e`: up to the last character.
        .{ "lassign [ends $ltr e] a b; list [expr {$a > 50 && $a < 90}] [expr {$b > 96}]", "1 1" },
        // The middle: the two sides of the middle meet at the start.
        .{ "lassign [ends $ltr center] a b; list [expr {$a >= 49 && $a < 53}] [expr {$b > 46 && $b <= 50}]", "1 1" },
        // Right to left: the last character is at the left edge.
        .{ "lassign [ends $rtl w] a b; list [expr {$a > 96}] [expr {$b > 50 && $b < 90}]", "1 1" },
        .{ "lassign [ends $rtl e] a b; list [expr {$a > 10 && $a < 50}] [expr {$b < 3}]", "1 1" },
        .{ "lassign [ends $rtl center] a b; list [expr {$a > 46 && $a <= 50}] [expr {$b >= 49 && $b < 53}]", "1 1" },
        // One turn holds the length of the path, 160, for each of them.
        .{
            \\set r {}
            \\foreach text [list $ltr $rtl] {
            \\  set each [expr {[font measure TkDefaultFont $text] / 100.0}]
            \\  foreach a {w center e} {
            \\    .c itemconfigure on -text $text -anchor $a
            \\    if {abs([shown] - 160 / $each) > 2.5} {lappend r "$a [shown] $each"}
            \\  }
            \\}
            \\set r
            ,
            "",
        },
    });
}

test "canvas along: a combining mark stays with its letter" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text "x\u0301" -along base -alongoffset 50% -tags on
    );
    try expectAll(&h, &.{
        .{ "regexp -all {gsave \\[} [.c postscript -x 0 -y 0 -width 400 -height 300]", "1" },
        .{ "list [.c index on @190,95] [.c index on @200,95]", "0 0" },
    });
}

test "canvas along: the text follows a change of its base item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags {base b1}
        \\.c create text 0 0 -text Text -along base -alongoffset 50% -fill red -tags on
        \\update
        \\set y [lindex [mid on] 1]
        \\proc dy {} { expr {[lindex [mid on] 1] - $::y} }
    );
    const at = red(&h).?;
    try t.expect(at[0] > 170 and at[2] < 230 and at[1] > 80 and at[3] < 110);
    try expectAll(&h, &.{
        .{ ".c move b1 0 50; dy", "50.0" },
        .{ ".c coords b1 0 120 400 120; dy", "20.0" },
        .{ ".c itemconfigure b1 -transform {1 0 0 1 0 -20}; dy", "0.0" },
        // A hidden base line still places the text.
        .{ ".c itemconfigure b1 -state hidden; dy", "0.0" },
        // The first match: a line below with the same tag.
        .{ ".c create line 0 200 400 200 -tags {base b2}; dy", "0.0" },
        .{ ".c lower b2; dy", "100.0" },
        .{ ".c raise b2; dy", "0.0" },
        .{ ".c dtag b1 base; dy", "100.0" },
        .{ ".c addtag base withtag b1; dy", "0.0" },
        .{ ".c delete b1; dy", "100.0" },
        .{ ".c delete b2; .c bbox on", "" },
        .{ ".c create oval 100 50 300 250 -tags base; expr {[.c bbox on] ne {}}", "1" },
        // `path reverse` and an expression that starts with a digit.
        .{ ".c create line 0 100 400 100 -tags z; .c itemconfigure on -along z -anchor w -alongoffset 10; .c path reverse z; expr {[lindex [.c bbox on] 0] > 300}", "1" },
        .{ ".c itemconfigure on -along 1||z; .c create line 0 200 400 200 -tags z; .c lower {z&&!on}; .c raise [lindex [.c find withtag z] 0]; dy", "100.0" },
        .{ ".c itemconfigure on -along base -anchor center -alongoffset 50%; .c delete z", "" },
        // An item with no path gives no base line.
        .{ ".c delete base; .c create window 5 5 -tags base; .c bbox on", "" },
        // Off again: the text is at its point.
        .{ ".c itemconfigure on -along {}; near [mid on] {0 0} 3", "1" },
    });
}

test "canvas along: a change of the base item draws the text again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50% -fill red -tags on
        \\update
    );
    const a = red(&h).?;
    _ = try h.eval(".c move base 0 60; update");
    const b = red(&h).?;
    try t.expectApproxEqAbs(@as(f32, 60), b[1] - a[1], 1.01);
    _ = try h.eval(".c delete base; update");
    try t.expect(red(&h) == null);
    // The tag alone gives the text a base line and a paint.
    _ = try h.eval(".c create line 0 200 400 200 -tags other; update; .c addtag base withtag other; update");
    const c = red(&h).?;
    try t.expectApproxEqAbs(@as(f32, 100), c[1] - a[1], 1.01);
    // Straight down: the text turns, so its paint is higher than wide.
    _ = try h.eval(".c coords base 200 0 200 280; .c itemconfigure on -text {A long text}; update");
    const d = red(&h).?;
    try t.expect(d[3] - d[1] > 2 * (d[2] - d[0]));
    // Upright glyphs: each one stays level, below the one before it.
    _ = try h.eval(".c itemconfigure on -alongalign none; update");
    const e = red(&h).?;
    try t.expect(e[3] - e[1] > 2 * (e[2] - e[0]));
}

test "canvas along: move slides the text on its path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50 -tags on
        \\proc off {} { .c itemcget on -alongoffset }
    );
    try expectAll(&h, &.{
        .{ ".c move on 30 1000; off", "80" },
        .{ ".c itemconfigure on -alongoffset 50%; .c move on 40 0; off", "60%" },
        // With its base line in the same move, the text goes with it.
        .{ ".c move all 10 10; list [off] [.c coords base]", "60% {10.0 110.0 410.0 110.0}" },
        // Under a turn by 90 degrees, down is along the path.
        .{ ".c itemconfigure on -alongoffset 50 -transform {0 1 -1 0 0 0}; .c move on 7 20; off", "70" },
        .{ ".c itemcget on -transform", "0 1 -1 0 0 0" },
        // With no base line, `move` changes the point.
        .{ ".c itemconfigure on -transform {}; .c delete base; .c move on 5 6; .c coords on", "5.0 6.0" },
    });
}

test "canvas along: undo and redo of the options, a move, and a deleted base" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -tags on
        \\.c history on
        \\set b0 [.c bbox on]
        \\.c itemconfigure on -along base -alongoffset 50% -alongnormal 4 -alongalign none; .c history mark a
        \\set b1 [.c bbox on]
        \\.c move on 40 0; .c history mark b
        \\set b2 [.c bbox on]
        \\.c delete base; .c history mark c
    );
    try expectAll(&h, &.{
        .{ ".c bbox on", "" },
        .{ ".c history undo; expr {[.c bbox on] eq $b2}", "1" },
        .{ ".c history undo; list [expr {[.c bbox on] eq $b1}] [.c itemcget on -alongoffset]", "1 50%" },
        .{ ".c history undo; list [expr {[.c bbox on] eq $b0}] [.c itemcget on -along]", "1 {}" },
        .{ ".c history redo; .c history redo; expr {[.c bbox on] eq $b2}", "1" },
        .{ ".c history redo; .c bbox on", "" },
        // The undo of a delete gives the item its ID again.
        .{ ".c history undo; .c itemconfigure on -along [.c find withtag base]; .c history mark d; set b3 [.c bbox on]; .c delete base; .c history mark e; .c bbox on", "" },
        .{ ".c history undo; expr {$b3 ne {} && [.c bbox on] eq $b3}", "1" },
    });
}

test "canvas along: lines, the insert cursor, the selection, and the underline" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50% -tags on
        \\set hh [lindex [size on] 1]
        \\.c configure -insertbackground red -insertwidth 2 -selectbackground red
    );
    try expectAll(&h, &.{
        .{ ".c itemconfigure on -text \"Text\\nMore text\"; near [lindex [size on] 1] [expr {2*$hh}] 1", "1" },
        .{ ".c index on @390,[expr {95+$hh}]", "14" },
        .{ ".c index on @10,90", "0" },
    });
    _ = try h.eval(".c itemconfigure on -text Text; focus -force .c; .c focus on; .c icursor on 0; update");
    const c = red(&h).?;
    try t.expectApproxEqAbs(@as(f32, 2), c[2] - c[0], 1.01);
    const first = try std.fmt.parseFloat(f32, try h.eval("lindex [.c bbox on] 0"));
    try t.expectApproxEqAbs(first, (c[0] + c[2]) / 2, 1.5);
    // An empty text keeps the place of its cursor.
    _ = try h.eval(".c itemconfigure on -text {}; update");
    const e = red(&h).?;
    try t.expectApproxEqAbs(@as(f32, 200), (e[0] + e[2]) / 2, 1.01);
    _ = try h.eval("focus .; .c focus {}; .c itemconfigure on -text Text; .c select from on 0; .c select to on end; update");
    const s = red(&h).?;
    const w = try std.fmt.parseFloat(f32, try h.eval("lindex [size on] 0"));
    try t.expectApproxEqAbs(w, s[2] - s[0], 2.5);
    _ = try h.eval(".c select clear; .c itemconfigure on -underline 1 -fill red; update");
    try t.expect(red(&h) != null);
}

test "canvas along: the exports place the text on the path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text {A <b} -along base -alongoffset 50% -alongnormal 3 -tags on
        \\proc has {s p} { regexp -all -- $p $s }
    );
    try expectAll(&h, &.{
        .{ "set s [.c svg -x 0 -y 0 -width 400 -height 300]; has $s {<defs><path id=\"t1\" d=\"M0 100 L400 100\"/></defs>}", "1" },
        .{ "has $s {<text dy=\"-3\" text-anchor=\"middle\" [^>]*><textPath href=\"#t1\" startOffset=\"200\">A &lt;b</textPath></text>}", "1" },
        // A closed path is there two times, and the offset has room.
        .{ ".c create rectangle 100 100 150 150 -tags box; .c itemconfigure on -along box -alongoffset 10; set s [.c svg -x 0 -y 0 -width 400 -height 300]; list [has $s {L100 150 Z L150 100}] [has $s {startOffset=\"210\"}]", "1 1" },
        // The first strong letter gives the direction of a line, and
        // `start` of SVG is the right edge of a line from right to left.
        .{ ".c itemconfigure on -along base -alongoffset 20 -alongnormal 0 -anchor w -text \"\\u05d0\\u05d1 b c\"; set s [.c svg -x 0 -y 0 -width 400 -height 300]; has $s {<text direction=\"rtl\" text-anchor=\"end\" }", "1" },
        .{ ".c itemconfigure on -anchor e; set s [.c svg -x 0 -y 0 -width 400 -height 300]; list [has $s {<text direction=\"rtl\" }] [has $s {text-anchor}]", "1 0" },
        .{ ".c itemconfigure on -anchor center; set s [.c svg -x 0 -y 0 -width 400 -height 300]; has $s {<text direction=\"rtl\" text-anchor=\"middle\" }", "1" },
        .{ ".c itemconfigure on -anchor w -text \"b c \\u05d0\\u05d1\"; set s [.c svg -x 0 -y 0 -width 400 -height 300]; list [has $s {direction=}] [has $s {text-anchor}]", "0 0" },
        .{ ".c itemconfigure on -along box -alongoffset 10 -alongnormal 3 -anchor center -text {A <b}", "" },
        // Upright glyphs are a text for each.
        .{ ".c itemconfigure on -alongalign none; set s [.c svg -x 0 -y 0 -width 400 -height 300]; list [has $s {<textPath}] [has $s {<text }]", "0 3" },
        .{ ".c itemconfigure on -along base -alongoffset 50% -alongalign tangent; string range [.c pdf -x 0 -y 0 -width 400 -height 300] 0 4", "%PDF-" },
        .{ "set p [.c postscript -x 0 -y 0 -width 400 -height 300]; list [has $p {concat \\(A\\)}] [has $p {concat \\(b\\)}]", "1 1" },
        // The glyphs as outlines, near the box of the text.
        .{ ".c itemconfigure on -fill blue; set id [.c path fromtext on]; near [mid $id] [mid on] 6", "1" },
        // No base line, no text.
        .{ ".c delete base; set s [.c svg -x 0 -y 0 -width 400 -height 300]; list [has $s {<text}]", "0" },
        .{ "set p [.c postscript -x 0 -y 0 -width 400 -height 300]; has $p {\\(A\\)}", "0" },
    });
}

test "canvas along: hostile values give no paint and no crash" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try expectAll(&h, &.{
        .{
            \\foreach xy {{0 0 0 0} {1e9 1e9 -1e9 -1e9} {1 0 0 1} {3 0 9 1}} s {1 1 1e300 1e308} {
            \\  .c delete all
            \\  .c create line {*}$xy -tags base
            \\  .c scale base 0 0 $s $s
            \\  .c create text 0 0 -text {Some text} -along base -alongoffset 50% -tags on -fill red
            \\  foreach o {0 1e9 -1e9 100% -1e9%} n {0 1e9 -1e9 1 2} {
            \\    .c itemconfigure on -alongoffset $o -alongnormal $n
            \\    update
            \\    .c bbox on; .c find closest 5 5; .c index on @1e9,-1e9; .c move on 1e9 -1e9
            \\    .c svg -x 0 -y 0 -width 10 -height 10
            \\  }
            \\  .c itemconfigure on -transform {1e200 0 0 1e200 0 0}; update; .c bbox on
            \\  .c itemconfigure on -transform {0 0 0 0 0 0}; update; .c bbox on; .c move on 1 1
            \\}
            ,
            "",
        },
        // A text along itself, and two texts along each other.
        .{ ".c delete all; .c create text 5 5 -text A -tags {a t} -along b; .c create text 5 5 -text B -tags {b t} -along a; update; list [.c bbox a] [.c bbox b]", "{} {}" },
        .{ ".c itemconfigure a -along a; update; .c bbox a", "" },
        // A deep and a long tag expression.
        .{ "list [catch {.c itemconfigure a -along \"[string repeat ( 100]t[string repeat ) 100]&&t\"}] [catch {.c itemconfigure a -along \"[string repeat ( 5000]t[string repeat ) 5000]&&t\"}]", "0 1" },
    });
}

test "canvas along: the spatial index follows a base item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\for {set i 0} {$i < 600} {incr i} {.c create rectangle 390 290 391 291}
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text WWWW -along base -alongoffset 50% -tags on
    );
    try expectAll(&h, &.{
        .{ "expr {[.c find withtag on] in [.c find overlapping 195 90 205 98]}", "1" },
        .{ ".c move base 0 80; list [expr {[.c find withtag on] in [.c find overlapping 195 90 205 98]}] [expr {[.c find withtag on] in [.c find overlapping 195 170 205 178]}]", "0 1" },
        .{ ".c delete base; expr {[.c find withtag on] in [.c find overlapping 0 0 400 280]}", "0" },
    });
}

test "canvas along: the work of a change grows with the texts that it changes" {
    for ([_]u64{ 100, 400 }) |n| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        _ = try h.eval(setup);
        var buf: [400]u8 = undefined;
        // Each label has its own line.
        _ = try h.eval(try std.fmt.bufPrint(&buf,
            \\for {{set i 0}} {{$i < {d}}} {{incr i}} {{
            \\  .c create line 0 $i 100 $i -tags l$i
            \\  .c create text 0 0 -text Ab -along l$i -alongoffset 50 -tags lab
            \\}}
            \\.c bbox lab
        , .{n}));
        const st = &canvas.dataOf(h.app.find(".c").?).along;
        try t.expectEqual(@as(usize, n), st.groups.count());
        // An item with no match visits no text, and marks none.
        var at = st.work;
        _ = try h.eval(".c create rectangle 0 0 5 5 -tags {r s}; .c raise r; .c addtag q withtag r; .c delete r");
        try t.expect(st.work - at <= 8);
        try t.expectEqual(@as(usize, 0), marked(st));
        // A second match above the base line changes nothing.
        _ = try h.eval(".c create line 0 0 9 9 -tags {l5 two}");
        try t.expectEqual(@as(usize, 0), marked(st));
        _ = try h.eval(".c lower two");
        try t.expectEqual(@as(usize, 1), marked(st));
        _ = try h.eval(".c delete two; .c bbox lab");
        // A move and a delete of all items visit each text a few times.
        at = st.work;
        _ = try h.eval(".c move all 1 1; .c bbox lab");
        try t.expect(st.work - at >= n);
        try t.expect(st.work - at <= 6 * n);
        try t.expectEqualStrings("50", try h.eval(".c itemcget lab -alongoffset"));
        at = st.work;
        _ = try h.eval(".c delete all");
        try t.expect(st.work - at <= 6 * n);
        try t.expectEqual(@as(usize, 0), st.groups.count());
        try t.expectEqual(@as(usize, 0), st.bases.count());
        // Each command spent its work from the compute limit.
        try t.expectEqual(st.work, st.paid);
    }
}

/// The count of the groups that wait for a new layout.
fn marked(st: anytype) usize {
    var n: usize = 0;
    var it = st.groups.valueIterator();
    while (it.next()) |g| n += @intFromBool(g.*.marked);
    return n;
}

test "canvas along: texts without a match stay as they are" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\foreach a {none x&&y 9} {.c create text 0 0 -text Ab -along $a -tags lab}
        \\.c bbox lab
    );
    const st = &canvas.dataOf(h.app.find(".c").?).along;
    _ = try h.eval(".c create line 0 0 100 0 -tags x");
    try t.expectEqual(@as(usize, 0), marked(st));
    _ = try h.eval(".c addtag y withtag x");
    try t.expectEqual(@as(usize, 1), marked(st));
    try t.expectEqualStrings("1", try h.eval("expr {[.c bbox 2] ne {}}"));
    _ = try h.eval(".c dtag x y");
    try t.expectEqual(@as(usize, 1), marked(st));
    try t.expectEqualStrings("", try h.eval(".c bbox 2"));
}

test "canvas along: the records of a move" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50 -anchor w -tags on
        \\.c create text 0 0 -text Text -along none
        \\.c changes on
    );
    try expectAll(&h, &.{
        .{ ".c move on 30 0; .c changes get", "{2 config}" },
        .{ ".c moveto on 200 0; .c changes get", "{2 config}" },
        // No base line: the point moves.
        .{ ".c move 3 5 5; .c changes get", "{3 coords}" },
        // With the base line, the text keeps its offset and its point.
        .{ ".c move all 1 1; .c changes get", "{1 coords} {3 coords}" },
    });
}

test "canvas along: an animation of colors runs in the render thread" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -fill #000000 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50% -fill #000000 -tags on
        \\update
        \\ztk::animate {.c base} -fill #ff0000 -duration 10000 -easing linear
        \\update
    );
    try t.expectEqual(@as(usize, 1), h.app.render.last.?.anims.items.len);
    _ = try h.eval("ztk::animate {.c on} -fill #ff0000 -duration 10000 -easing linear; update");
    try t.expectEqual(@as(usize, 2), h.app.render.last.?.anims.items.len);
    // A base line that moves: both items paint at each tick.
    _ = try h.eval("ztk::animate {.c base} -coords {0 200 400 200} -duration 10000 -easing linear; update");
    try t.expectEqual(@as(usize, 0), h.app.render.last.?.anims.items.len);
}

test "canvas along: spans keep their style on a path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\set list {{ab fill #ff0000} {{ cd} font {Helvetica 24} fill #0000ff underline 1} {ef baseline 6}}
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -spans $list -along base -alongoffset 50 -anchor w -tags on
        \\.c create text 0 0 -along base -alongoffset 50 -anchor w -spans $list -tags other
        \\.c create text 50 200 -anchor w -spans $list -tags level
        \\proc count {re text} {regexp -all -- $re $text}
        \\proc svg {} {.c svg -x 0 -y 0 -width 400 -height 150}
        \\proc ps args {.c postscript -x 0 -y 0 -width 400 -height 150 {*}$args}
    );
    try expectAll(&h, &.{
        .{ "expr {[.c bbox on] eq [.c bbox other]}", "1" },
        .{ "near [size on] [size level] 2.5", "1" },
        .{ "list [.c index on @52,98] [.c index on @[expr {[lindex [.c bbox on] 2] - 3}],98]", "0 6" },
        // A line of its own height under the first line.
        .{ "set two [list [list \"ab\\n\"] {CD font {Helvetica 30}}]; .c itemconfigure on -spans $two; .c itemconfigure level -spans $two; near [size on] [size level] 2.5", "1" },
        .{ ".c delete other level; .c itemconfigure on -spans $list; .c itemcget on -along", "base" },
        // A text path for each span, and a box for each underlined cluster.
        .{ "set s [svg]; count {<textPath } $s", "3" },
        .{ "count {fill=\"#ff0000\"[^>]*><textPath href=\"#t1\" startOffset=\"50\">ab</textPath>} $s", "1" },
        .{ "count {fill=\"#0000ff\"[^>]*><textPath [^>]*> cd</textPath>} $s", "1" },
        .{ "count {<text dy=\"-6\" [^>]*><textPath [^>]*>ef</textPath>} $s", "1" },
        .{ "count {<rect [^>]*fill=\"#0000ff\"} $s", "3" },
        // Upright glyphs: a text for each cluster but the space.
        .{ ".c itemconfigure on -alongalign none; set s [svg]; list [count {<textPath} $s] [count {<text } $s] [count {<rect [^>]*fill=\"#0000ff\"} $s]", "0 6 3" },
        .{ ".c itemconfigure on -alongalign tangent; string range [.c pdf -x 0 -y 0 -width 400 -height 150] 0 4", "%PDF-" },
        .{ "set p [ps]; set t [ps -dialect tk]; list [count {\\(a\\)} $p] [count {\\(c\\)} $p] [count {\\(e\\)} $t]", "1 1 1" },
        .{ ".c itemconfigure on -spans [string map {{underline 1} {underline 0}} $list]; list [expr {[count rectfill $p] - [count rectfill [ps]]}] [expr {[count rectfill $t] - [count rectfill [ps -dialect tk]]}]", "3 3" },
        // An empty fill draws no glyph of its span.
        .{ ".c itemconfigure on -spans {{ab fill {}} cd}; count {<textPath } [svg]", "1" },
        .{ "set id [.c path fromtext on]; expr {$id ne {}}", "1" },
        .{ ".c delete $id; .c itemconfigure on -spans {}; list [.c itemcget on -text] [count {<textPath } [svg]]", "abcd 1" },
    });
}

test "canvas along: spans paint with their color and base line" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -spans {{WWWW} {MM fill #ff0000}} -along base -alongoffset 50 -anchor w -tags on
        \\update
    );
    const a = red(&h).?;
    try t.expect(a[0] > 70 and a[3] > 90 and a[3] < 110);
    // The base line of the span moves up.
    _ = try h.eval(".c itemconfigure on -spans {{WWWW} {MM fill #ff0000 baseline 20}}; update");
    const b = red(&h).?;
    try t.expectApproxEqAbs(@as(f32, 20), a[3] - b[3], 1.01);
    try t.expectApproxEqAbs(a[0], b[0], 1.01);
    // An edit of the text moves the spans on the path.
    _ = try h.eval(".c insert on 0 WWWW; update");
    try t.expect(red(&h).?[0] > b[0] + 20);
    // With no -fill, a span with a color still paints.
    _ = try h.eval(".c itemconfigure on -fill {}; update");
    try t.expect(red(&h) != null);
}

test "canvas along: the export of an artboard has the text on its path" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -tags base
        \\.c create text 0 0 -text Text -along base -alongoffset 50% -tags on
        \\.c artboard create page -box {100 60 300 160} -fill #00ff00
        \\set s [.c svg -artboard page]
    );
    try expectAll(&h, &.{
        .{ "list [regexp {viewBox=\"0 0 200 100\"} $s] [regexp -all {<textPath } $s]", "1 1" },
        .{ "expr {$s eq [.c svg -x 100 -y 60 -width 200 -height 100]}", "1" },
        // The artboard is under the text.
        .{ "expr {[string first #00ff00 $s] >= 0 && [string first #00ff00 $s] < [string first <textPath $s]}", "1" },
        .{ ".c itemconfigure on -spans {{Te fill #ff0000} xt}; regexp -all {<textPath } [.c svg -artboard page]", "2" },
        .{ "string range [.c pdf -artboard page] 0 4", "%PDF-" },
    });
}

test "canvas along: index on the inner side of a curve takes the nearest character" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create oval 140 40 260 160 -tags base
        \\.c create text 0 0 -along base -anchor w -justify left -text "mmmmmmmm\nmmmmmmmm" -tags on
    );
    const w = h.app.find(".c").?;
    const item = canvas.dataOf(w).store.get(2).?;
    var wk = (try along.Walk.init(w, item, 1)).?;
    var seen: usize = 0;
    while (wk.next()) |u| {
        const b = u.box(&wk);
        const at = wk.tc.starts[u.line] + u.cluster;
        // Both points are nearer to this middle than to the next one, and
        // in the second line they are in the box of a neighbor too.
        for ([_]f64{ -0.7, 0, 0.7 }) |k| {
            const q = xform.apply(u.m, k * u.half, (b[1] + b[3]) / 2);
            try t.expectEqual(at, along.byteAt(w, item, q[0], q[1]));
            seen += 1;
        }
    }
    try t.expectEqual(@as(usize, 48), seen);
}

test "canvas along: the marks of a text with spans have the size and the place of a level text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c configure -insertbackground red -insertwidth 2 -selectbackground red
        \\set list {{ab} {CD font {Helvetica 40}} {ef baseline 5}}
        \\.c create line 0 100 400 100 -tags base -fill {}
        \\.c create text 0 0 -spans $list -along base -alongoffset 50 -anchor w -tags on
        \\.c create text 50 200 -anchor w -spans $list -tags level
        \\focus -force .c
        \\proc caret {tag at} { .c select clear; .c focus $tag; .c icursor $tag $at; update }
        \\proc sel {tag a b} { .c focus {}; .c select from $tag $a; .c select to $tag $b; update }
        \\proc rule {tag} {
        \\  .c select clear; .c focus {}; .c itemconfigure all -state hidden
        \\  .c itemconfigure $tag -state normal -fill black -spans {{ab} {{   } fill #ff0000 underline 1 baseline 4} {CD font {Helvetica 40}}}; update
        \\}
    );
    // Each script marks the text on the path, and then the level text.
    for ([_][2][]const u8{
        .{ "caret on 0", "caret level 0" },
        .{ "caret on 2", "caret level 2" },
        .{ "caret on 4", "caret level 4" },
        .{ "caret on 6", "caret level 6" },
        // The end of a span, and a part of two spans.
        .{ "sel on 0 1", "sel level 0 1" },
        .{ "sel on 1 4", "sel level 1 4" },
        // Only the underline is red: the span has no other glyph. The
        // other text is hidden, as a frame can paint both.
        .{ "rule on", "rule level" },
    }) |c| {
        _ = try h.eval(c[0]);
        const a = red(&h) orelse return error.NoMark;
        // The base line of the text on the path is at y = 100.
        try t.expect(a[1] < 101 and a[3] < 150);
        _ = try h.eval(c[1]);
        const b = red(&h) orelse return error.NoMark;
        errdefer std.debug.print("{s}: {any} and {any}\n", .{ c[0], a, b });
        try t.expect(b[1] > 140);
        try t.expectApproxEqAbs(b[0], a[0], 2);
        try t.expectApproxEqAbs(b[2], a[2], 2);
        try t.expectApproxEqAbs(b[3] - b[1], a[3] - a[1], 2);
        // The rule is one pixel under its own base line, y = 96.
        if (std.mem.startsWith(u8, c[0], "rule")) try t.expect(a[1] > 95.4 and a[3] < 99.6);
    }
}

test "canvas along: an underline of a character off the path does not show (ztk#1260)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 100 100 150 100 -tags base
        \\.c create text 0 0 -text WWWWWWWWWWWWWWWW -along base -anchor w -tags on
        \\image create photo p
        \\proc shot u { .c itemconfigure on -underline $u; update; .c image p; p data }
        \\set none [shot -1]
    );
    try expectAll(&h, &.{
        .{ "expr {[shot 1] ne $none}", "1" },
        .{ "expr {[shot 15] eq $none}", "1" },
        .{ "expr {[shot 12] eq $none}", "1" },
    });
}

test "canvas along: a zoom paints the text at the new size and place (ztk#1260)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 20 60 140 60 -tags base
        \\.c create text 0 0 -text WWWW -along base -alongoffset 50% -fill red -tags on; update
    );
    const a = red(&h).?;
    _ = try h.eval(".c configure -zoom 2; update");
    const b = red(&h).?;
    // The view keeps the canvas point at its top-left corner.
    const o = try std.fmt.parseFloat(f32, try h.eval(".c canvasx 0"));
    try t.expectApproxEqAbs((a[0] - o) * 2, b[0], 3);
    try t.expectApproxEqAbs((a[2] - o) * 2, b[2], 3);
    try t.expectApproxEqAbs((a[3] - a[1]) * 2, b[3] - b[1], 3);
}

test "canvas along: the tag current follows the pointer (ztk#1260)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\.c create line 0 100 400 100 -width 9
        \\.c create line 0 200 400 200 -width 9
        \\.c create text 0 0 -text W -along current -alongoffset 50% -state disabled -tags on
        \\.c create text 0 0 -text W -along {current && !x} -alongoffset 50% -state disabled -tags too
        \\proc at {x y} { event generate .c <Motion> -x $x -y $y; update; list [llength [.c bbox on]] [lindex [.c bbox on] 1] [expr {[.c bbox on] eq [.c bbox too]}] }
        \\proc by {x y} { lassign [at $x $y] n top same; expr {$n == 4 && $same && $top < $y && $top > $y-30} }
        \\update
    );
    try expectAll(&h, &.{
        .{ "by 20 100", "1" },
        .{ "by 20 200", "1" },
        .{ "at 20 280", "0 {} 1" },
        .{ "by 30 100", "1" },
    });
}
