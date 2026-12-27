//! Tests of `ttk::treeview`: the subcommands, the events, the keys, a
//! column resize, and the messages of `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn expectEvals(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = h.eval(c[0]) catch |e| {
            std.debug.print("{s}: {}\n", .{ c[0], e });
            return e;
        };
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

fn expectErrors(h: *Harness, cases: []const [2][]const u8) !void {
    for (cases) |c| {
        const got = try h.evalError(c[0]);
        t.expectEqualStrings(c[1], got) catch |e| {
            std.debug.print("in: {s}\n", .{c[0]});
            return e;
        };
    }
}

const treeview = @import("../ttk/treeview.zig");

test "treeview: options, items, and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .t; pack .t");
    try expectEvals(&h, &.{
        .{ ".t configure -displaycolumns", "-displaycolumns displayColumns DisplayColumns #all #all" },
        .{ ".t configure -show", "-show show Show {tree headings} {tree headings}" },
        .{ ".t configure -emptytext", "-emptytext emptyText EmptyText {} {}" },
        .{ ".t insert {} end", "I001" },
        .{ ".t insert {} end -id a -text A -values {1 2} -open 1 -tags {x y}", "a" },
        .{ ".t item a", "-text A -image {} -values {1 2} -open 1 -tags {x y}" },
        .{ ".t item I001", "-text {} -image {} -values {} -open 0 -tags {}" },
        .{ ".t item {}", "-text {} -image {} -values {} -open 0 -tags {}" },
        .{ ".t column #0", "-width 200 -minwidth 20 -stretch 1 -anchor w -id {}" },
        .{ ".t heading #0", "-text {} -image {} -anchor center -command {} state {}" },
        .{ ".t tag configure x", "-text {} -image {} -anchor {} -background {} -foreground {} -font {}" },
        .{ ".t configure -columns {c1 c2}; .t column c1", "-width 200 -minwidth 20 -stretch 1 -anchor w -id c1" },
        .{ ".t column #1 -id", "c1" },
        .{ ".t column 1 -id", "c2" },
        .{ ".t heading c1 -text H1; .t heading c1 -text", "H1" },
        .{ ".t set a", "c1 1 c2 2" },
        .{ ".t set a c1", "1" },
        .{ ".t set a c1 v; .t set a", "c1 v c2 2" },
        .{ ".t insert {} end -id b; .t set b c2 w; .t item b -values", "{} w" },
        .{ ".t children {}", "I001 a b" },
        .{ ".t index a", "1" },
        .{ ".t next a", "b" },
        .{ ".t prev a", "I001" },
        .{ ".t parent a", "" },
        .{ ".t exists zz", "0" },
        .{ ".t insert a end -id a1; .t move b a 0; .t children a", "b a1" },
        .{ ".t detach b; .t children a", "a1" },
        .{ ".t exists b", "1" },
        .{ ".t move b {} end; .t children {}", "I001 a b" },
        .{ ".t children a {b}; .t children a", "b" },
        .{ ".t exists a1", "1" },
        .{ ".t delete a; .t exists b", "0" },
        .{ ".t configure -displaycolumns {c2}; .t column #1 -id", "c2" },
        .{ ".t tag add t1 {I001}; .t tag has t1", "I001" },
        .{ ".t tag has t1 I001", "1" },
        .{ ".t tag remove t1 I001; .t tag has t1", "" },
        .{ ".t tag bind t1 <1> {set hit 1}; .t tag bind t1", "<Button-1>" },
        .{ ".t tag bind t1 <1>", "set hit 1" },
        .{ ".t tag names", "x y t1" },
        .{ ".t selection set I001; .t selection", "I001" },
        .{ ".t selection toggle I001; .t selection", "" },
        .{ ".t focus I001; .t focus", "I001" },
    });
    try expectErrors(&h, &.{
        .{ ".t foo", "bad command \"foo\": must be bbox, children, cget, column, configure, delete, detach, drag, drop, exists, focus, heading, identify, index, instate, insert, item, move, next, parent, prev, see, selection, set, state, tag, xview, or yview" },
        .{ ".t insert", "wrong # args: should be \".t insert parent index ?-id id? -options...\"" },
        .{ ".t insert {} end -id I001", "Item I001 already exists" },
        .{ ".t insert nope end", "Item nope not found" },
        .{ ".t insert {} foo", "expected integer but got \"foo\"" },
        .{ ".t insert {} end -foo 1", "unknown option \"-foo\"" },
        .{ ".t insert {} end -open x", "expected boolean value but got \"x\"" },
        .{ ".t item I001 -bogus", "unknown option \"-bogus\"" },
        .{ ".t column c3", "Invalid column index c3" },
        .{ ".t column #3", "Column #3 out of range" },
        .{ ".t column c1 -width x", "expected integer but got \"x\"" },
        .{ ".t column c1 -anchor x", "bad anchor \"x\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ ".t column c1 -id b", "Attempt to change read-only option" },
        .{ ".t column c1 -stretch x", "expected boolean value but got \"x\"" },
        .{ ".t heading c1 -foo 1", "unknown option \"-foo\"" },
        .{ ".t tag configure t1 -foo 1", "unknown option \"-foo\"" },
        .{ ".t tag foo", "bad command \"foo\": must be add, bind, configure, has, names, or remove" },
        .{ ".t move I001 I001 0", "Cannot insert I001 as descendant of I001" },
        .{ ".t selection foo", "wrong # args: should be \".t selection ?add|remove|set|toggle items?\"" },
        .{ ".t selection set nope", "Item nope not found" },
        .{ ".t focus nope", "Item nope not found" },
        .{ ".t identify", "wrong # args: should be \".t identify command x y\"" },
        .{ ".t identify foo 5 5", "bad command \"foo\": must be region, item, column, row, or element" },
        .{ ".t configure -displaycolumns {zz}", "Invalid column index zz" },
        .{ ".t selection foo bar", "bad selection operation \"foo\": must be set, add, remove, or toggle" },
        .{ ".t delete {{}}", "Cannot delete root item" },
        .{ ".t detach {{}}", "Cannot detach root item" },
        .{ ".t identify region x 1", "bad screen distance \"x\"" },
        .{ ".t configure -selectmode foo", "bad selectmode \"foo\": must be none, browse, or extended" },
        .{ ".t configure -show foo", "bad value \"foo\": must be tree or headings" },
        .{ ".t configure -selectmode {}", "ambiguous selectmode \"\": must be none, browse, or extended" },
        .{ ".t tag {}", "ambiguous command \"\": must be add, bind, configure, has, names, or remove" },
        .{ ".t configure -cursor bad", "bad cursor spec \"bad\"" },
    });
}

test "treeview: identify, bbox, the keys, the pointer, the events, and a column resize" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -columns {a b}; pack .t
        \\.t insert {} end -id p -text P
        \\.t insert p end -id c1 -text C1 -values {x y}
        \\.t insert p end -id c2 -text C2
        \\.t insert {} 0 -id q -text Q
        \\set ev {}
        \\bind .t <<TreeviewSelect>> {lappend ev select}
        \\bind .t <<TreeviewOpen>> {lappend ev open[.t item [.t focus] -open]}
        \\bind .t <<TreeviewClose>> {lappend ev close[.t item [.t focus] -open]}
        \\update
    );
    _ = try h.eval("lassign [.t bbox q] qx qy qw qh; lassign [.t bbox p] px py pw ph; set hy [expr {$qy - 5}]");
    try expectEvals(&h, &.{
        .{ "expr {$py - $qy == $qh}", "1" },
        .{ ".t identify region 5 [expr {$qy + 2}]", "tree" },
        .{ ".t identify item 5 [expr {$py + 2}]", "p" },
        .{ ".t identify column [expr {[lindex [.t bbox q #1] 0] + 5}] [expr {$qy + 2}]", "#1" },
        .{ ".t identify region 5 $hy", "heading" },
        .{ ".t identify 5 $hy", "heading #0" },
        .{ ".t identify region [expr {[lindex [.t bbox q #1] 0]}] $hy", "separator" },
        // The grab area of a border is 5 pixels on each side of it.
        .{ ".t identify region [expr {[lindex [.t bbox q #1] 0] + 5}] $hy", "separator" },
        .{ ".t identify region [expr {[lindex [.t bbox q #1] 0] - 5}] $hy", "separator" },
        .{ ".t identify region [expr {[lindex [.t bbox q #1] 0] + 6}] $hy", "heading" },
        .{ ".t bbox c1", "" },
        .{ "event generate .t <Button-1> -x 80 -y [expr {$qy + 2}]; event generate .t <ButtonRelease-1> -x 80 -y [expr {$qy + 2}]; update; .t selection", "q" },
        .{ "set ev", "select" },
        .{ "focus -force .t; event generate .t <Key-Down>; update; list [.t focus] [.t selection]", "p p" },
        .{ "event generate .t <Key-Right>; update; list [.t item p -open] $ev", "true {select select open0 select}" },
        .{ "event generate .t <Key-Right>; event generate .t <Shift-Key-Down>; update; .t selection", "c1 c2" },
        .{ "set ev {}; .t focus p; event generate .t <Key-Left>; update; list [.t item p -open] $ev", "false {closefalse select}" },
        .{ ".t configure -selectmode browse; .t selection set q; event generate .t <Control-Button-1> -x 80 -y [expr {$py + 2}]; update; .t selection", "p" },
        .{ ".t column a -width 120 -stretch 0; .t column #0 -stretch 0; .t column b -stretch 0; .t column a -width", "120" },
        .{ "set x0 [lindex [.t bbox q #2] 0]; event generate .t <Button-1> -x $x0 -y $hy; event generate .t <B1-Motion> -x [expr {$x0 + 30}] -y $hy; event generate .t <ButtonRelease-1> -x [expr {$x0 + 30}] -y $hy; update; .t column a -width", "150" },
        .{ ".t drag a [expr {[lindex [.t bbox q #1] 0] + 70}]; .t column a -width", "70" },
        .{ ".t heading #0 -command {set hc 1}; event generate .t <Button-1> -x 20 -y $hy; event generate .t <ButtonRelease-1> -x 20 -y $hy; set hc", "1" },
        .{ ".t tag add t1 q; .t tag bind t1 <Button-1> {set tg %x}; event generate .t <Button-1> -x 30 -y [expr {$qy + 2}]; set tg", "30" },
        .{ ".t delete [.t children {}]; .t configure -emptytext Nothing; update; .t children {}", "" },
    });
}

test "treeview: an item opens with a move of the rows, a frame in the middle, and a change during the move" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t; pack .t
        \\.t insert {} end -id p -text P
        \\foreach i {1 2 3} {.t insert p end -text C$i}
        \\update
    );
    const w = h.app.find(".t").?;
    try t.expectEqual(@as(f32, 0), treeview.openShownOf(w, "p"));
    _ = try h.eval(".t item p -open 1; update");
    // The script sees the end state at once.
    try expectEvals(&h, &.{.{ ".t item p -open", "1" }});
    h.head.advance(80);
    try h.update();
    const mid = treeview.openShownOf(w, "p");
    try t.expect(mid > 0 and mid < 1);
    // A close in the middle starts from the shown fraction.
    _ = try h.eval(".t item p -open 0; update");
    try t.expectApproxEqAbs(mid, treeview.openShownOf(w, "p"), 0.05);
    h.head.advance(300);
    try h.update();
    try t.expectEqual(@as(f32, 0), treeview.openShownOf(w, "p"));
}

test "treeview: a result of a subcommand stays after a delete of its item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The text of an item, an element of it, and an id from children
    // keep their value after the item goes away and new items reuse the
    // memory of the widget.
    _ = try h.eval("ttk::treeview .t; .t insert {} end -id a -text hello.rom; set x [.t item a -text]; " ++
        "set y [lindex [.t item a -text] 0]; set k [lindex [.t children {}] 0]; .t delete a; " ++
        "for {set i 0} {$i < 20} {incr i} { .t insert {} end -id b$i -text [string repeat Z 9] }");
    try t.expectEqualStrings("hello.rom hello.rom a", try h.eval("list $x $y $k"));
}

test "treeview: delete with an item named twice, and with an item under one of the list" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t
        \\pack .t
        \\foreach id {r p q} {.t insert {} end -id $id -text $id}
        \\foreach id {c1 c2} {.t insert p end -id $id -text $id}
        \\.t insert c1 end -id g -text g
        \\update
    );
    // The same id three times: one delete.
    _ = try h.eval(".t delete {r r r}");
    try t.expectEqualStrings("0 {p q}", try h.eval("list [.t exists r] [.t children {}]"));
    // A parent, then its child and its grandchild, and the child again.
    _ = try h.eval(".t delete {c1 p c1 g c2 p}");
    try t.expectEqualStrings("0 0 0 0 q", try h.eval("list [.t exists p] [.t exists c1] [.t exists c2] [.t exists g] [.t children {}]"));
    // Detach with an id twice keeps the item, and a later delete removes it.
    _ = try h.eval(".t detach {q q}; update");
    try t.expectEqualStrings("1 {}", try h.eval("list [.t exists q] [.t children {}]"));
    _ = try h.eval(".t delete {q q}; update");
    try t.expectEqualStrings("0", try h.eval(".t exists q"));
    try t.expectEqualStrings("", h.err.items);
}

// The results are the ones of wish: 9.1.0, and 8.6.16 without `expand`.
test "treeview: see and expand open the root of a tree that was not on the screen" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(
        \\proc root {args} {
        \\    destroy .t; ttk::treeview .t; .t insert {} end -id a; .t insert a end -id b
        \\    foreach s $args { eval $s }
        \\    .t item {} -open
        \\}
        \\set show {pack .t; update}
    );
    const cases = [_][2][]const u8{
        .{ "root", "0" },
        .{ "root {.t see a}", "1" },
        .{ "root {.t expand {}}", "1" },
        .{ "root {.t expand -recurse {}}", "1" },
        .{ "root {.t expand {}} {.t collapse {}}", "0" },
        .{ "root {.t item {} -open 1} {.t collapse {}}", "0" },
        .{ "root {.t expand {}} $show", "1" },
        .{ "root $show {.t expand {}}", "0" },
        .{ "root $show {.t see b}", "0" },
        .{ "root $show {.t item {} -open 1}", "1" },
        .{ "root $show {.t collapse {}} {.t expand {}}", "1" },
    };
    for (cases) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}

test "treeview: the text of a heading stays in its column" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A narrow column with a long heading, then the next column. Before,
    // the heading text drew over the next heading ("STAGEWHO").
    _ = try h.eval(
        \\ttk::treeview .t -columns {a b} -show headings
        \\.t column a -width 30 -stretch 0
        \\.t column b -width 80 -stretch 0
        \\.t heading a -text WWWWWWWWWWWWWWWW -anchor w
        \\.t heading b -text B
        \\pack .t
        \\update
    );
    const sc = h.app.lastScene();
    var glyphs: usize = 0;
    for (sc.quads.items) |q| {
        if (q.kind != 2) continue;
        // A glyph of the heading of column a: the first 30 pixels and an
        // inset.
        if (q.rect[0] >= 30) continue;
        glyphs += 1;
        // Its clip is the 30 pixels of the column, not the whole row.
        try t.expect(q.clip[2] <= 30.5);
    }
    try t.expect(glyphs > 0);
}

test "treeview: a huge -rowheight or -indent does not overflow" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::style configure Treeview -rowheight 16000000 -indent 16000000; ttk::treeview .t -height 200; pack .t; update");
    _ = try h.eval(".t configure -height 2; set p {}; for {set i 0} {$i < 300} {incr i} { set p [.t insert $p end -id i$i -text x] }");
    _ = try h.eval(".t bbox i200; .t identify element 5 5; .t identify region 5 40; update");
    _ = try h.eval("ttk::style configure Treeview -rowheight 20 -indent 20");
}

test "treeview: an open of a huge block in its animation does not overflow" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // 131,072 rows of 16,384 pixels are 2^31 pixels, past the range of i32.
    _ = try h.eval(
        \\ttk::style configure Treeview -rowheight 16384
        \\ttk::treeview .t; pack .t
        \\.t insert {} end -id p -text P
        \\for {set i 0} {$i < 131072} {incr i} {.t insert p end -text x}
        \\update
    );
    const w = h.app.find(".t").?;
    _ = try h.eval(".t item p -open 1; update");
    h.head.advance(80);
    try h.update();
    const mid = treeview.openShownOf(w, "p");
    try t.expect(mid > 0 and mid < 1);
    _ = try h.eval("ttk::style configure Treeview -rowheight 20");
}

test "treeview: a stretch queued before a destroy does not run on the freed widget" {
    // filebox.test: the drawn file dialog queued the stretch of its
    // tree, and the dialog went away before the idle call ran.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .tv -columns {a b}; pack .tv; .tv insert {} end -id x -text X; update");
    const w = h.app.find(".tv").?;
    _ = try h.eval(".tv column a -stretch 1; .tv delete [.tv children {}]; .tv insert {} end -text Y; destroy .tv");
    try t.expect(!h.app.loop.hasCtx(w));
    _ = try h.eval("update; ttk::treeview .tv2; .tv2 insert {} end -text Z; pack .tv2; update");
}

test "treeview: the tree area starts at the edge with Tcl 9, inside the border with Tcl 8.6 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .tv -columns a; .tv insert {} end -id x -text X; pack .tv; update");
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [.tv bbox x] 0] > 0}"));
    try h.it.setTclVersion(.v9_1);
    // The box of Bbox-15.6 of treeview.test of Tk 9.1 starts at x 0.
    _ = try h.eval("destroy .tv; ttk::treeview .tv -columns a; .tv insert {} end -id x -text X; pack .tv; update");
    try t.expectEqualStrings("0", try h.eval("lindex [.tv bbox x] 0"));
}

test "treeview: expand -recurse opens only the items with children (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // As in Button_Events-47.5 of treeview.test of Tk 9.1: the leaf pink
    // stays closed after `expand -recurse {}`.
    _ = try h.eval(
        \\ttk::treeview .tv
        \\.tv insert {} end -id red
        \\.tv insert red end -id pink
        \\.tv expand -recurse {}
    );
    try t.expectEqualStrings("1 0", try h.eval("list [.tv item red -open] [.tv item pink -open]"));
    _ = try h.eval(".tv expand pink");
    try t.expectEqualStrings("0", try h.eval(".tv item pink -open"));
}

test "treeview: a point up to 4 pixels past the right edge of a column is in that column (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The columns that wish 8.6 gives at 0, 3, 4, 5, and 6 pixels into #1.
    _ = try h.eval("ttk::treeview .t -columns a; pack .t; .t insert {} end -id q -text Q -values v; update");
    try t.expectEqualStrings("{#0} #0 #0 #1 #1", try h.eval(
        \\set x [lindex [.t bbox q #1] 0]
        \\set y [expr {[lindex [.t bbox q] 1] + 2}]
        \\lmap d {0 3 4 5 6} {.t identify column [expr {$x + $d}] $y}
    ));
}

test "treeview: identify element past the end of the item text is padding (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .t -show tree; .t column #0 -width 300; pack .t; .t insert {} end -id q -text Q; update");
    try t.expectEqualStrings("text padding", try h.eval(
        \\set y [expr {[lindex [.t bbox q] 1] + 2}]
        \\set x [expr {[lindex [.t bbox q #0] 0] + 22}]
        \\list [.t identify element $x $y] [.t identify element 250 $y]
    ));
}

test "treeview: the view fractions leave out the title columns (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .t -columns {a b} -titlecolumns 5; .t column #0 -width 300; pack .t; .t insert {} end -id q -text Q; update");
    try t.expectEqualStrings("0.0 1.0", try h.eval("lmap f [.t xview] {format %.1f $f}"));
}

test "treeview: with Tcl 9.1 the rows count whole in yview and a heading is at least its natural height (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(
        \\ttk::treeview .t -height 3 -rowheight 20 -headingheight 1
        \\pack .t
        \\for {set i 0} {$i < 10} {incr i} {.t insert {} end -text $i}
        \\update
        \\.t configure -height 0
        \\pack configure .t -fill y
        \\wm geometry . 200x[expr {[winfo height .t] + 10}]
        \\update
    );
    try t.expectEqualStrings("1", try h.eval("expr {[.t cget -headingheight] > 1}"));
    // Each fraction is a whole count of rows of the ten.
    try t.expectEqualStrings("1", try h.eval("set f [lindex [.t yview] 1]; expr {abs($f * 10 - round($f * 10)) < 1e-9}"));
    _ = try h.eval(".t yview moveto 0.25");
    try t.expectEqualStrings("0.3", try h.eval("lindex [.t yview] 0"));
}

test "ttk::style: a theme of theme create has no settings of its parent (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::style theme use default; ttk::style configure Treeview -rowheight 20; ttk::style theme create kid -parent default");
    try t.expectEqualStrings("20", try h.eval("ttk::style lookup Treeview -rowheight"));
    try t.expectEqualStrings("", try h.eval("ttk::style theme use kid; ttk::style lookup Treeview -rowheight"));
    _ = try h.eval("ttk::style theme use default");
}

test "treeview: with Tcl 9.1 a configured -headingheight holds until a change of the styles (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The steps of wish 9.1.0: the value of the creation does not count,
    // a configure sets the height, and a change of a style drops it.
    _ = try h.eval("ttk::treeview .t -headingheight 40; .t insert {} end -id r -text R; pack .t; update; set a [.t cget -headingheight]");
    try t.expectEqualStrings("1", try h.eval("expr {$a != 40}"));
    try t.expectEqualStrings("10", try h.eval(".t configure -headingheight 10; update; .t cget -headingheight"));
    try t.expectEqualStrings("1", try h.eval("ttk::style configure Treeview -rowheight 25; update; .t bbox r; expr {[.t cget -headingheight] == $a}"));
    try t.expectEqualStrings("50", try h.eval("ttk::style configure Treeview -headingheight 50; update; .t bbox r; .t cget -headingheight"));
    _ = try h.eval("ttk::style configure Treeview -headingheight 0 -rowheight 0");
}

test "treeview: the focus and a stretch keep the requested width (ztk#2406)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -columns {a b}
        \\.t column a -width 50
        \\.t column b -width 60
        \\ttk::button .b
        \\pack .t -fill both -expand 1
        \\pack .b
        \\wm geometry . 700x300
        \\update
        \\set w0 [winfo reqwidth .t]
    );
    var k: usize = 0;
    while (k < 3) : (k += 1) {
        _ = try h.eval("focus .t; update; focus .b; update");
    }
    try t.expectEqualStrings("1", try h.eval("expr {[winfo reqwidth .t] == $w0}"));
    try t.expectEqualStrings("1", try h.eval("expr {[.t column a -width] > 50}"));
}

test "treeview and toggleswitch: the errors of wish 8.6 and 9.1 (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .w; ttk::toggleswitch .s");
    const run = "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}";
    var buf: [256]u8 = undefined;
    const c86 = [_][2][]const u8{
        .{ ".w delete", "1 {wrong # args: should be \".w delete items\"} {TCL WRONGARGS}" },
        .{ ".w bbox", "1 {wrong # args: should be \".w bbox itemid ?column\"} {TCL WRONGARGS}" },
        .{ ".w drop x", "1 {wrong # args: should be \".w drop\"} {TCL WRONGARGS}" },
        .{ ".w xview 99999999999999999999", "1 {integer value too large to represent} {ARITH IOVERFLOW {integer value too large to represent}}" },
    };
    for (c86) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
    try h.it.setTclVersion(.v9_1);
    const c91 = [_][2][]const u8{
        .{ ".w selection {}", "1 {ambiguous operation \"\": must be add, anchor, has, includes, present, remove, set, size, or toggle} {TCL LOOKUP INDEX operation {}}" },
        .{ ".w detach", "1 {wrong # args: should be \".w detach items\"} {TCL WRONGARGS}" },
        .{ ".w cellfocus x", "1 {Cell id must be a list of two elements} {TTK TREE CELL}" },
        .{ ".w column 99999999999999999999", "1 {Column index \"99999999999999999999\" out of bounds} {TTK TREE COLBOUND}" },
        .{ ".s cget -underline", "0 {}" },
        .{ ".s switchstate 1.5", "0 {}" },
        .{ ".s get x", "1 {expected integer but got \"x\"} {TCL VALUE NUMBER}" },
    };
    for (c91) |c| try std.testing.expectEqualStrings(c[1], try h.eval(try std.fmt.bufPrint(&buf, run, .{c[0]})));
}

test "treeview: with aqua, Command goes to the ends and Option to the ends of the page, as Tk on macOS (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set ::ztk::priv::windowingsystem aqua; ttk::treeview .tv; pack .tv; foreach i {a b c d} {.tv insert {} end -id $i -text $i}; update; focus -force .tv; .tv focus b; update");
    _ = try h.eval("event generate .tv <Command-Key-End>; update");
    try t.expectEqualStrings("d", try h.eval(".tv focus"));
    _ = try h.eval("event generate .tv <Command-Key-Home>; update");
    try t.expectEqualStrings("a", try h.eval(".tv focus"));
    _ = try h.eval(".tv focus c; event generate .tv <Option-Key-Up>; update");
    try t.expectEqualStrings("a", try h.eval(".tv focus"));
    // Control keeps its keys.
    _ = try h.eval(".tv focus b; event generate .tv <Control-Key-End>; update");
    try t.expectEqualStrings("d", try h.eval(".tv focus"));
}

// ztk#2400: the errors of wish 8.6 in the ttk containers.
test "ttk: frame padding, panedwindow cursor, and sashpos give the errors of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "list [catch {ttk::frame .f -padding x} m] $m $::errorCode", "1 {bad screen distance \"x\"} {TK VALUE PIXELS}" },
        .{ "list [catch {ttk::notebook .n -padding {1 y}} m] $m", "1 {bad screen distance \"y\"}" },
        .{ "list [catch {ttk::label .l -padding x}] [destroy .l]", "0 {}" },
        .{ "list [catch {ttk::panedwindow .p -cursor bad} m] $m", "1 {bad cursor spec \"bad\"}" },
        .{ "ttk::panedwindow .q; list [catch {.q sashpos x} m] $m $::errorCode", "1 {expected integer but got \"x\"} {TCL VALUE INTEGER}" },
        .{ "list [catch {.q sashpos 0} m] $m $::errorCode", "1 {sash index 0 out of range} {TTK PANE SASH_INDEX}" },
        .{ "list [catch {ttk::labelframe .lf -labelanchor x} m] $m $::errorCode", "1 {Bad label anchor specification x} {TTK LABEL ANCHOR}" },
        .{ "listbox .lb; list [catch {.lb nearest x} m] $m $::errorCode", "1 {expected integer but got \"x\"} {TCL VALUE INTEGER}" },
        .{ "list [catch {.lb xview 99999999999999999999} m] $::errorCode", "1 {ARITH IOVERFLOW {integer value too large to represent}}" },
        .{ "list [catch {label .fl -font {Helvetica x}} m] $m $::errorCode", "1 {expected integer but got \"x\"} {TCL VALUE INTEGER}" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.eval(c[0]));
}

/// Six leaves, and a helper that clicks an item and gives the selection
/// and the focus.
const click_setup =
    \\ttk::treeview .t; pack .t
    \\foreach i {a b c d e f} {.t insert {} end -id $i -text $i}
    \\update; focus -force .t; update
    \\set tm 1000
    \\proc click {i {mod {}} {gap 5000}} {
    \\  lassign [.t bbox $i] x y w h
    \\  set o [list -x [expr {$x + $w / 2}] -y [expr {$y + $h / 2}] -time [incr ::tm $gap]]
    \\  event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update
    \\  list [.t selection] [.t focus]
    \\}
    \\proc k {args} {set o {}; foreach i $args {event generate .t <$i>; update; lappend o [.t selection] [.t focus]}; set o}
;

test "treeview: a click with Shift keeps the focus item, and with Control too in 8.6 (#2503)" {
    // The steps of wish 8.6.16 and 9.1.0.
    const common = [_][2][]const u8{
        .{ "click c", "c c" },
        .{ "click e Shift-", "{c d e} c" },
        .{ "k Down", "d d" },
        .{ "click b", "b b" },
    };
    const c86 = [_][2][]const u8{
        .{ "click d Control-", "{b d} b" },
        .{ "click f Control-", "{b d f} b" },
        // The second press of a fast pair is a toggle too.
        .{ "click f Control- 50", "{b d} b" },
        .{ ".t selection set {}; .t focus b; click e Shift-", "{b c d e} b" },
        .{ "click a; click c Control-; click f Shift-", "{a b c d e f} a" },
        .{ ".t selection set {}; .t focus {}; click d Shift-", "d d" },
        .{ ".t selection set {}; .t focus {}; click d Control-", "d {}" },
        .{ ".t configure -selectmode browse; click b; click d Shift-; click e Control-", "e e" },
    };
    const c91 = [_][2][]const u8{
        .{ "click d Control-", "{b d} d" },
        .{ "click f Control-", "{b d f} f" },
        .{ "click f Control- 50", "{b d} f" },
        .{ "click d; .t selection set {}; .t focus b; click e Shift-", "{d e} b" },
        .{ "click a; click c Control-; click f Shift-", "{c d e f} c" },
        .{ ".t configure -selectmode browse; click b; click d Shift-; click e Control-", "b b" },
    };
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval(click_setup);
        try expectEvals(&h, &common);
        try expectEvals(&h, if (nine) &c91 else &c86);
    }
}

test "treeview: Return and a double click do not open an item with no children (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval(click_setup);
        _ = try h.eval(
            \\.t insert b end -id kid
            \\set ev {}
            \\foreach e {Open Close} {bind .t <<Treeview$e>> [list lappend ev $e]}
        );
        try expectEvals(&h, &.{
            .{ ".t focus a; k Return Return; list $ev [.t item a -open]", "{} 0" },
            .{ "click a; click a {} 50; list $ev [.t item a -open]", "{} 0" },
            .{ ".t focus b; k Return; list $ev [.t item b -open]", if (nine) "Open 1" else "Open true" },
            .{ "k Return; click b; click b {} 50; list $ev [.t item b -open]", if (nine) "{Open Close Open} 1" else "{Open Close Open} true" },
            // A fast pair with Control toggles the selection twice.
            .{ ".t item b -open 0; set ev {}; click a; click b Control-; click b Control- 50; list $ev [.t selection]", "{} a" },
        });
    }
}

test "treeview: a Shift-click on a cell keeps the focus cell (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(click_setup);
    _ = try h.eval(
        \\.t configure -columns {x y} -selecttype cell; update
        \\proc cell {i c {mod {}}} {
        \\  lassign [.t bbox $i $c] x y w h
        \\  set o [list -x [expr {$x + $w / 2}] -y [expr {$y + $h / 2}] -time [incr ::tm 5000]]
        \\  event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update
        \\  list [.t cellselection] [.t cellfocus]
        \\}
    );
    try expectEvals(&h, &.{
        .{ "cell a x", "{{a x}} {a x}" },
        .{ "cell b y Shift-", "{{a x} {a y} {b x} {b y}} {a x}" },
        .{ "event generate .t <Down>; update; .t cellfocus", "b x" },
    });
}

test "treeview: Shift with Up and Down goes on from the end of the range in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(click_setup);
    // The steps of wish 9.1.0.
    try expectEvals(&h, &.{
        // With no anchor, Shift has no effect.
        .{ ".t focus b; .t selection set b; k Shift-Down Shift-Down Shift-Down", "c c {c d} c {c d e} c" },
        .{ "k Shift-Up Shift-Up Shift-Up", "{c d} c c c {b c} c" },
        // A script that sets the focus or the selection keeps the range.
        .{ ".t focus f; k Shift-Down", "c f" },
        .{ ".t selection set d; k Shift-Down", "{c d} f" },
        .{ ".t focus a; .t selection anchor e; k Shift-Up", "{c d e} a" },
        // Up in the first row and Down in the last row change nothing.
        .{ "k Up", "{c d e} a" },
        .{ "k Shift-Down", "{d e} a" },
        .{ ".t focus f; .t selection set b; k Down End", "b f f f" },
        .{ "click b; click d Shift-; k Shift-Down", "{b c d e} b" },
        .{ "click b; click d Control-; k Shift-Down", "{d e} d" },
        // The item at the end goes away: the move starts at the focus item.
        .{ "click b; click d Shift-; .t delete d; k Shift-Down", "{b c} b" },
    });
}

test "treeview: a key with no focus item starts at the first row in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(click_setup);
    _ = try h.eval(".t insert a end -id k; proc n {key open} {.t focus {}; .t selection set {}; .t item a -open $open; list {*}[k $key] [.t item a -open]}");
    try expectEvals(&h, &.{
        .{ "n Up 1", "{} {} 1" },
        .{ "n Down 1", "k k 1" },
        .{ "n Right 1", "k k 1" },
        .{ "n Right 0", "a a 1" },
        .{ "n Left 1", "a a 0" },
        .{ "n Left 0", "{} {} 0" },
        .{ "n Home 1", "a a 1" },
        .{ "n End 1", "f f 1" },
        .{ "n Control-End 1", "f f 1" },
    });
}

test "treeview: Shift with an arrow goes on from the end of the cell range in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(click_setup);
    _ = try h.eval(
        \\.t configure -columns {x y} -selecttype cell; update
        \\proc c {args} {foreach i $args {event generate .t <$i>}; update; list [.t cellselection] [.t cellfocus]}
        \\.t cellfocus {b x}; .t cellselection set {{b x}}
    );
    try expectEvals(&h, &.{
        .{ "c Shift-Down", "{{c x}} {c x}" },
        .{ "c Shift-Down", "{{c x} {d x}} {c x}" },
        // Return with Control has no effect.
        .{ "c Control-Return", "{{c x} {d x}} {c x}" },
        .{ "c Shift-Right", "{{c x} {c y} {d x} {d y}} {c x}" },
        .{ "c Down", "{{d x}} {d x}" },
        .{ ".t cellselection anchor {e y}; c Shift-Up", "{{c x} {c y} {d x} {d y} {e x} {e y}} {d x}" },
        .{ ".t cellfocus {a #0}; .t cellselection set {{c x}}; c Up", "{{c x}} {a #0}" },
        .{ ".t cellfocus {f y}; c Down", "{{c x}} {f y}" },
    });
}

test "treeview: 8.6 has Home, End, and the range of Shift, as docs/differences.md says (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(click_setup);
    try expectEvals(&h, &.{
        .{ "k End", "f f" },
        .{ "k Home", "a a" },
        .{ "k Shift-Down Shift-Down", "{a b} b {a b c} c" },
        .{ ".t focus {}; .t selection set {}; k Down", "a a" },
    });
    // The keys that differ from wish 8.6.16. Each step gives the focus
    // item, the selection, the events, and the open state of a and f.
    _ = try h.eval(
        \\.t insert a end -id a1
        \\foreach {e l} {Select S Open O Close C} {bind .t <<Treeview$e>> [list lappend ev $l]}
        \\proc n {key focus {mode extended}} {.t configure -selectmode $mode; .t item a -open 1; .t item f -open 0; .t focus $focus; .t selection set $focus; update
        \\  set ::ev {}; event generate .t <$key>; update; list [.t focus] [.t selection] $::ev [.t item a -open] [.t item f -open]}
    );
    try expectEvals(&h, &.{
        // wish: a a C 0 0, with each -selectmode.
        .{ "n space a", "a {} S 1 0" },
        .{ "n space a browse", "a {} S 1 0" },
        // wish: a a {O S} 1 0
        .{ "n Right a", "a1 a1 S 1 0" },
        // wish: f f {O S} 1 1
        .{ "n Right f", "f f S 1 0" },
        // wish: f f {} 1 0
        .{ "n Down f", "f f S 1 0" },
        // wish: a a {} 1 0
        .{ "n Up a", "a a S 1 0" },
        // As in wish.
        .{ "n Return a", "a a C false 0" },
        .{ "n Return f", "f f {} 1 0" },
    });
}

test "treeview: -columns that breaks -displaycolumns is an error and changes nothing (#2503)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ttk::treeview .t -columns {x y z} -displaycolumns {z x}; .t insert {} end -id q -values {1 2 3}; pack .t; update");
    try expectErrors(&h, &.{
        .{ ".t configure -columns {x}", "Invalid column index z" },
        .{ ".t configure -columns {a b} -displaycolumns {a q}", "Invalid column index q" },
    });
    try expectEvals(&h, &.{
        .{ "list [.t cget -columns] [.t cget -displaycolumns] [.t set q]", "{x y z} {z x} {x 1 y 2 z 3}" },
        .{ ".t configure -displaycolumns {b} -columns {b c}; list [.t cget -columns] [.t column #1 -id]", "{b c} b" },
        .{ ".t configure -displaycolumns 1; .t configure -columns {c b}; .t column #1 -id", "b" },
    });
    try expectErrors(&h, &.{.{ ".t configure -columns {c}", "Column index 1 out of bounds" }});
    try expectEvals(&h, &.{.{ "list [.t cget -columns] [.t column #1 -id]", "{c b} b" }});
}

test "treeview: move in the same parent counts INDEX as each level does (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("proc m {item index} {destroy .t; ttk::treeview .t; foreach i {a b c d e} {.t insert {} end -id $i}; .t move $item {} $index; join [.t children {}] {}}");
        // The results of wish 8.6.16 and 9.1.0.
        try expectEvals(&h, &.{
            .{ "lmap i {0 1 2 3 4 end 9} {m a $i}", if (nine) "abcde abcde bacde bcade bcdae bcdea bcdea" else "abcde bacde bcade bcdae bcdea bcdea bcdea" },
            .{ "lmap i {0 1 2 3} {m c $i}", if (nine) "cabde acbde abcde abcde" else "cabde acbde abcde abdce" },
            .{ "lmap i {1 4 5} {m e $i}", "aebcd abcde abcde" },
        });
    }
}

test "treeview: see of an item under a detached item opens no item in 9.1 (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("ttk::treeview .t; pack .t; .t insert {} end -id p; .t insert p end -id q; .t insert q end -id r; .t detach p; update; .t see r");
        try expectEvals(&h, &.{
            .{ "list [.t item p -open] [.t item q -open]", if (nine) "0 0" else "1 1" },
            .{ ".t move p {} 0; .t see r; list [.t item p -open] [.t item q -open]", "1 1" },
        });
    }
}

test "treeview: the delete of a parent with a selected child sends <<TreeviewSelect>> (#2503)" {
    // wish sends it only when a selected item is in the list of the delete:
    // a difference in docs/differences.md.
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("ttk::treeview .t; pack .t; .t insert {} end -id b -open 1; .t insert b end -id c; .t selection set c; update; set n 0; bind .t <<TreeviewSelect>> {incr n}");
        try expectEvals(&h, &.{.{ ".t delete b; update; list $n [.t selection]", "1 {}" }});
    }
}

const tree_2503 =
    \\ttk::treeview .t; pack .t -fill both -expand 1
    \\proc mk {mode focus sel} {
    \\    .t delete [.t children {}]; .t configure -selectmode $mode
    \\    foreach i {a b c d e} {.t insert {} end -id $i -text $i}
    \\    foreach i {b1 b2} {.t insert b end -id $i}
    \\    .t insert d end -id d1; .t item b -open 1
    \\    .t selection set $sel; .t focus $focus; update; focus -force .t; update
    \\}
    \\proc st {} {update; list [lsort [.t selection]] [.t focus] [expr {!![.t item b -open]}] [expr {!![.t item d -open]}]}
    \\proc k {key mode focus sel} {mk $mode $focus $sel; event generate .t <$key>; st}
    \\proc ck {i args} {lassign [.t bbox $i] x y w h; event generate .t <Button-1> -x [expr {$x+$w-5}] -y [expr {$y+$h/2}] {*}$args; event generate .t <ButtonRelease-1> -x [expr {$x+$w-5}] -y [expr {$y+$h/2}] {*}$args; update}
;

test "treeview: Left and Right select the item that they close or open (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval(tree_2503);
        // The results of wish 8.6.16 and 9.1.0.
        try expectEvals(&h, &.{
            .{ "k Left extended b {b c}", "b b 0 0" },
            .{ "k Right extended d {}", "d d 1 1" },
            .{ "k Right browse a c", "a a 1 0" },
            .{ "k Right browse d1 {}", "d1 d1 1 1" },
            .{ "k Right none d c", "c d 1 1" },
        });
    }
}

test "treeview: Return, space, and a double click select the focus item as wish 9.1 does (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(tree_2503);
    try expectEvals(&h, &.{
        .{ "k Return extended a c", "a a 1 0" },
        .{ "k Return browse d1 {}", "d1 d1 1 1" },
        .{ "k Return extended d c", "c d 1 1" },
        .{ "k Return none a c", "c a 1 0" },
        .{ "k space extended d1 c", "{c d1} d1 1 1" },
        .{ "k space extended a a", "{} a 1 0" },
        .{ "k space browse a a", "a a 1 0" },
        .{ "k space browse a c", "c a 1 0" },
        .{ "mk browse {} {}; ck c; ck a -state 1; ck a -state 1; st", "a a 1 0" },
        .{ "mk extended {} {}; ck c; ck a -state 1; ck a -state 1; st", "a a 1 0" },
    });
}

test "treeview: a range over a closed item has the hidden items below it (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval(tree_2503);
        try expectEvals(&h, &.{
            .{ "mk extended {} {}; ck c; ck e -state 1; .t selection", "c d d1 e" },
            .{ "mk extended {} {}; ck c; ck d -state 1; .t selection", "c d" },
            .{ "mk extended {} {}; ck e; ck d -state 1; .t selection", "d d1 e" },
        });
    }
}

test "treeview: a cell range over a closed item has the cells of the hidden rows in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -height 8 -columns {x y} -selecttype cell; pack .t
        \\foreach i {a b c} {.t insert {} end -id $i}
        \\foreach {p c} {b b1 b1 b2} {.t insert $p end -id $c}
        \\update; focus -force .t; update
        \\proc ck {i c {mod {}}} {lassign [.t bbox $i $c] x y w h; set o [list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time [incr ::tm 5000]]; event generate .t <${mod}ButtonPress-1> {*}$o; event generate .t <${mod}ButtonRelease-1> {*}$o; update}
        \\proc r {a b} {ck {*}$a; ck {*}$b Shift-; .t cellselection}
    );
    // The cells of wish 9.1.0.
    try expectEvals(&h, &.{
        .{ "r {a x} {c x}", "{a x} {b x} {b1 x} {b2 x} {c x}" },
        .{ "r {c x} {b y}", "{b x} {b y} {b1 x} {b1 y} {b2 x} {b2 y} {c x} {c y}" },
        .{ "r {a x} {b x}", "{a x} {b x}" },
        .{ ".t item b -open 1; r {c x} {a x}", "{a x} {b x} {b1 x} {b2 x} {c x}" },
    });
}

test "treeview: Shift with Home and End goes to the first and last sibling in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(tree_2503);
    _ = try h.eval("proc s {i args} {mk extended {} {}; .t insert b end -id b3; .t insert b1 end -id q; .t item b1 -open 1; update; ck $i; foreach k $args {if {$k in {a b c d e b1 b2 b3 q}} {ck $k -state 1} else {event generate .t <$k>}}; update; .t selection}");
    // The ranges of wish 9.1.0.
    try expectEvals(&h, &.{
        .{ "s b2 Shift-Home", "b1 q b2" },
        .{ "s b2 Shift-End", "b2 b3" },
        .{ "s b2 Shift-End Shift-Home", "b1 q b2" },
        .{ "s c Shift-Home", "a b b1 q b2 b3 c" },
        .{ "s b Shift-End", "b b1 q b2 b3 c d d1 e" },
        // The siblings are those of the end of the range.
        .{ "s a b2 Shift-Home", "a b b1" },
        .{ "s c b2 Shift-End", "b3 c" },
        .{ "s b2 e Shift-Home", "a b b1 q b2" },
    });
}

test "treeview: Return and space with -selecttype cell in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -height 8 -columns {x y} -selecttype cell; pack .t
        \\foreach i {a b c} {.t insert {} end -id $i}
        \\.t insert b end -id b1; focus -force .t; update
        \\proc k {key mode cell sel} {.t configure -selectmode $mode; .t cellselection set $sel; .t cellfocus $cell; .t item b -open 1; update; event generate .t <$key>; update; list [.t cellselection] [.t cellfocus] [.t item b -open]}
    );
    // The results of wish 9.1.0.
    try expectEvals(&h, &.{
        .{ "k Return extended {b x} {{a x}}", "{{b1 x}} {b1 x} 1" },
        .{ "k Return browse {a #0} {}", "{{b #0}} {b #0} 1" },
        .{ "k Return none {b x} {{a x}}", "{{a x}} {b1 x} 1" },
        .{ "k Return extended {c x} {{a x}}", "{{a x}} {c x} 1" },
        .{ "k space extended {b x} {{a x}}", "{{a x} {b x}} {b x} 1" },
        .{ ".t cellselection anchor", "b x" },
        .{ "k space extended {a x} {{a x} {c y}}", "{{c y}} {a x} 1" },
        .{ "k space browse {b x} {{a x}}", "{{a x}} {b x} 1" },
        .{ "k Control-space extended {b x} {{a y}}", "{{a x} {b x} {b1 x} {c x}} {b x} 1" },
        .{ "k Shift-space extended {b x} {{a y}}", "{{b #0} {b x} {b y}} {b x} 1" },
        .{ "k Shift-space none {b x} {{a y}}", "{{a y}} {b x} 1" },
        .{ "k space extended {} {{a y}}", "{{a y}} {} 1" },
    });
}

test "treeview: Shift with space selects the focus item only in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(tree_2503);
    try expectEvals(&h, &.{
        .{ "k Shift-space extended a {a c}", "a a 1 0" },
        .{ "k Shift-space extended {} {b c}", "a {} 1 0" },
        .{ "k Shift-space browse a {a c}", "{a c} a 1 0" },
        .{ "k Control-space extended a {a c}", "c a 1 0" },
    });
}

test "treeview: a double click that closes an item keeps the focus cell in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\ttk::treeview .t -height 8 -columns {x y} -selecttype cell; pack .t
        \\.t insert {} end -id b -open 1; .t insert b end -id b1; focus -force .t; update
        \\lassign [.t bbox b x] x y w h
        \\foreach t {5000 5050} {foreach e {ButtonPress-1 ButtonRelease-1} {event generate .t <$e> -x [expr {$x+$w/2}] -y [expr {$y+$h/2}] -time $t}}
        \\update
    );
    try expectEvals(&h, &.{.{ "list [.t cellfocus] [.t cellselection] [.t item b -open]", "{b x} {{b x}} 0" }});
}

test "treeview: the range of Shift starts at the focus item after space in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(click_setup);
    // The results of wish 9.1.0.
    try expectEvals(&h, &.{
        .{ "click b; click d Shift-; k space", "{c d} b" },
        .{ "k Shift-Down", "{b c} b" },
        .{ "click b; click d Shift-; k Control-space Shift-Up", "{c d} b {a b} b" },
        // Shift with space keeps the end of the range.
        .{ "click b; click d Shift-; k Shift-space Shift-Down", "b b {b c d e} b" },
        .{ ".t focus e; .t selection set {}; k space Shift-Down", "e e {e f} e" },
    });
}

test "treeview: Left, Right, and Return with Control or Shift in 9.1 (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(click_setup);
    _ = try h.eval(
        \\.t insert a end -id a1; .t insert a end -id a2; .t insert c end -id c1
        \\foreach {e l} {Select S Open O Close C} {bind .t <<Treeview$e>> [list lappend ev $l]}
        \\proc n {focus args} {.t item a -open 1; .t item c -open 0; .t focus $focus; .t selection set $focus; update; set o {}
        \\  foreach i $args {set ::ev {}; event generate .t <$i>; update; lappend o [.t selection] [.t focus] $::ev}
        \\  lappend o [.t item a -open] [.t item c -open]}
    );
    // Each step gives the selection, the focus item, and the events, and
    // the end gives the open state of a and c, as wish 9.1.0 does.
    try expectEvals(&h, &.{
        .{ "n b Shift-Left", "b b S 1 0" },
        .{ "n a Control-Left", "a a S 1 0" },
        .{ "n a Control-Right", "a a S 1 0" },
        .{ "n a2 Control-Left", "a2 a2 S 1 0" },
        // A closed item hides the focus item: the key shows it.
        .{ "n c1 Control-Left", "c1 c1 S 1 1" },
        .{ "n c Control-Right", "c c S 1 0" },
        .{ "n a Control-Return", "a a {} 1 0" },
        .{ "n b Control-Return", "b b {} 1 0" },
        .{ "n b Shift-Return", "b b S 1 0" },
        .{ "n b Down Shift-Down Shift-Left Shift-Left", "c c S {c c1 d} c S {c c1 d} c S {c c1 d} c S 1 0" },
        .{ "n b Down Shift-Down Control-Left Shift-Down", "c c S {c c1 d} c S c c S {c c1 d} c S 1 0" },
        .{ "n b Down Shift-Right Shift-Right Shift-Down", "c c S c c {O S} {c c1} c S {c c1 d} c S 1 1" },
        .{ "n a1 Up Shift-Right Control-Shift-Right Shift-Down", "a a S {a a1} a S {a a1} a S {a a1 a2} a S 1 0" },
    });
}

test "treeview: a script that deletes the item at Shift with Right keeps the program (#2503)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(click_setup);
    _ = try h.eval(".t insert c end -id c1; k Down Down; bind .t <<TreeviewOpen>> {.t delete c}");
    try expectEvals(&h, &.{.{ "event generate .t <Shift-Right>; update; .t children {}", "a b d e f" }});
    _ = try h.eval(".t insert d end -id d1; click d; bind .t <<TreeviewOpen>> {destroy .t}; event generate .t <Shift-Right>; update");
    try expectEvals(&h, &.{.{ "winfo exists .t", "0" }});
}

test "treeview: a column number has the forms of an integer of Tcl (#2503)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval("ttk::treeview .t -columns {a b c d e f g h i j}; proc c i {.t configure -displaycolumns [list $i]; list [.t column #1 -id] [.t column $i -id]}");
        // The results of wish 8.6.16 and 9.1.0.
        try expectEvals(&h, &.{
            .{ "c 0x1", "b b" },
            .{ "c { 2 }", "c c" },
            .{ "c +0x3", "d d" },
            .{ "c 0o7", "h h" },
        });
        try expectErrors(&h, &.{
            .{ ".t configure -displaycolumns 0xff", if (nine) "Column index \"0xff\" out of bounds" else "Column index 0xff out of bounds" },
            .{ ".t column -0x1", if (nine) "Column index \"-0x1\" out of bounds" else "Column index -0x1 out of bounds" },
            .{ ".t configure -displaycolumns 0x", if (nine) "Invalid column index \"0x\"" else "Invalid column index 0x" },
        });
        if (nine) {
            try expectEvals(&h, &.{ .{ "c end-1", "j j" }, .{ "c 1+1", "c c" }, .{ "c 08", "i i" } });
            try expectErrors(&h, &.{.{ ".t column 010", "Column index \"010\" out of bounds" }});
        } else {
            // A zero first gives an octal number in Tcl 8.6.
            try expectEvals(&h, &.{.{ "c 010", "i i" }});
            try expectErrors(&h, &.{.{ ".t column 08", "Invalid column index 08" }});
        }
    }
}

/// The steps of a treeview for a script that wish 9.1.0 runs too. Each step
/// gives the focus, the selection, the first letters of the events, and the
/// first row that shows.
const steps_setup =
    \\set tm 0
    \\proc mk {type mode {h 4}} {
    \\  destroy .t; ttk::treeview .t -columns {x y} -height $h -selectmode $mode -selecttype $type
    \\  foreach c {#0 x y} {.t column $c -width 80 -stretch 0}
    \\  pack .t; foreach i {a b c d e f g h i j} {.t insert {} end -id $i -text $i}; .t insert c end -id k
    \\  foreach e {Select Open Close} {bind .t <<Treeview$e>> [list lappend ::ev [string index $e 0]]}
    \\  update; focus -force .t; update; set ::ev {}
    \\}
    \\proc r {} {update; if {[.t cget -selecttype] eq "cell"} {set l [list [.t cellfocus] [.t cellselection]]} else {set l [list [.t focus] [.t selection]]}; lappend l [join $::ev {}] [.t identify row 5 32]; set ::ev {}; return $l}
    \\proc k {args} {foreach i $args {event generate .t <$i>; update}; r}
    \\proc at {i c} {lassign [.t bbox $i $c] x y w h; list -x [expr {$x+$w/2}] -y [expr {$y+$h/2}]}
    \\proc down {i c {m {}} {dt 5000}} {event generate .t <${m}ButtonPress-1> {*}[at $i $c] -time [incr ::tm $dt]; r}
    \\proc move {i c} {event generate .t <B1-Motion> {*}[at $i $c] -time [incr ::tm 20]; r}
    \\proc up {i c} {event generate .t <ButtonRelease-1> {*}[at $i $c] -time [incr ::tm 20]; r}
    \\proc head {{m {}} {dt 5000}} {foreach e [list ${m}ButtonPress-1 ButtonRelease-1] {event generate .t <$e> -x 120 -y 8 -time [incr ::tm $dt]; set dt 20}; r}
;

fn expectSteps(steps: []const [2][]const u8) !void {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(steps_setup);
    try expectEvals(&h, steps);
}

test "treeview: Shift with Home in cells keeps the focus cell in 9.1 (#2523)" {
    try expectSteps(&.{
        .{ "mk cell extended; .t cellfocus {b y}; k Shift-Down", "{c y} {{c y}} S a" },
        .{ "k Shift-Home", "{c y} {{c #0} {c x} {c y}} S a" },
        .{ "k Shift-Down", "{c y} {{c #0} {c x} {c y} {k #0} {k x} {k y} {d #0} {d x} {d y}} S a" },
        .{ "k Right", "{c y} {{c y}} S a" },
    });
}

test "treeview: Next and Prior move the focus and the selection by a page in 9.1 (#2523)" {
    try expectSteps(&.{
        .{ "mk item extended; k Next", "e e S e" },
        .{ "k Next", "g g S g" },
        .{ "k Next Next", "j j SS g" },
        .{ "k Prior", "f f S c" },
        .{ "k Prior Prior Prior", "a a SSS a" },
        .{ ".t focus d; .t yview moveto 1; k Prior", "g g S g" },
        .{ ".t focus d; .t yview moveto 1; k Next", "j j S g" },
        .{ "mk item extended; k Control-Next", "d d S a" },
        .{ "k Control-Prior", "a a S a" },
        .{ "k Shift-Next", "a a S a" },
        .{ "mk item none; .t focus a; k Next", "e {} {} e" },
        .{ "mk cell extended; k Next", "{e #0} {{e #0}} S e" },
        .{ ".t cellfocus {a x}; .t yview moveto 0; k Next", "{e x} {{e x}} S e" },
        .{ "k Prior", "{a x} {{a x}} S a" },
        .{ "k Shift-Next", "{a y} {{a y}} S a" },
        .{ "k Shift-Prior", "{a #0} {{a #0}} S a" },
        .{ "k Control-Shift-Next", "{a y} {{a y}} S a" },
        .{ ".t focus", "" },
    });
}

// The values are those of wish 9.1. Only for Control-Shift it is another way:
// wish goes to columns that do not show (docs/differences.md).
test "treeview: a page to the side beside title columns in 9.1 (#2523)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x200
        \\proc side {titles col pos key} {
        \\    destroy .s
        \\    ttk::treeview .s -columns {u v w x y z} -selecttype cell -titlecolumns $titles
        \\    foreach c {#0 u v w x y z} { .s column $c -width 80 -stretch 0 }
        \\    .s insert {} end -id a
        \\    place .s -x 0 -y 0 -width 240 -height 150
        \\    update; focus -force .s; .s focus a; .s cellfocus [list a $col]; update
        \\    .s xview moveto $pos; update
        \\    event generate .s <$key>; update
        \\    list [lindex [.s cellfocus] 1] [format %.3f [lindex [.s xview] 0]]
        \\}
    );
    try expectEvals(&h, &.{
        .{ "side 0 #0 0.143 Shift-Next", "w 0.429" },
        .{ "side 0 u 0.071 Shift-Next", "x 0.500" },
        .{ "side 0 u 0.429 Shift-Prior", "u 0.000" },
        .{ "side 0 v 0.357 Shift-Prior", "{#0} 0.000" },
        .{ "side 1 u 0.000 Shift-Next", "w 0.333" },
        .{ "side 1 u 0.083 Shift-Next", "{#0} 0.417" },
        .{ "side 1 v 0.500 Shift-Next", "w 0.333" },
        .{ "side 1 w 0.667 Shift-Prior", "u 0.000" },
        .{ "side 2 u 0.200 Shift-Next", "u 0.400" },
        .{ "side 2 v 0.300 Shift-Next", "{#0} 0.500" },
        .{ "side 2 w 0.200 Shift-Next", "x 0.400" },
        .{ "side 2 x 0.800 Shift-Next", "z 0.800" },
        .{ "side 2 v 0.800 Shift-Prior", "v 0.600" },
        .{ "side 2 w 0.800 Shift-Prior", "v 0.000" },
        .{ "side 1 z 0.167 Control-Shift-Next", "w 0.167" },
        .{ "side 1 z 0.167 Control-Shift-Prior", "v 0.167" },
    });
}

test "treeview: plus, minus, and asterisk open and close the focus item in 9.1 (#2523)" {
    try expectSteps(&.{
        .{ "mk item extended 12; k plus", "{} {} {} a" },
        .{ ".t focus a; k plus", "a {} O a" },
        .{ "k asterisk", "a {} O a" },
        .{ "k minus", "a {} C a" },
        .{ ".t item a -open", "0" },
        .{ ".t focus c; k plus", "c {} O a" },
        .{ ".t focus k; k minus", "k {} C a" },
        .{ ".t focus c; k minus", "c {} C a" },
        .{ ".t focus k; k minus", "k k CS a" },
        .{ ".t focus c; k Shift-minus", "c k {} a" },
    });
}

test "treeview: a drag with button 1 selects the rows or the cells in 9.1 (#2523)" {
    try expectSteps(&.{
        .{ "mk item extended; down b x", "b b S a" },
        .{ "move c y", "b {b c} S a" },
        .{ "move d x", "b {b c k d} S a" },
        .{ "move a x", "b {a b} S a" },
        .{ "up a x", "b {a b} {} a" },
        .{ "move d x", "b {a b} {} a" },
        .{ "mk item browse; down b x", "b b S a" },
        .{ "move d x", "d d S a" },
        .{ "up d x", "d d {} a" },
        .{ "mk item none; down b x", "b {} {} a" },
        .{ "move d x", "b {} {} a" },
        .{ "mk item extended; down b x; up b x; down d x Control-", "d {b d} S a" },
        .{ "move c x", "d {b d} {} a" },
        .{ "mk item extended; down b x; up b x; down c x Shift-", "b {b c} S a" },
        .{ "move d x", "b {b c} {} a" },
        .{ "mk cell extended; down b x", "{b x} {{b x}} S a" },
        .{ "move c y", "{b x} {{b x} {b y} {c x} {c y}} S a" },
        .{ "up c y", "{b x} {{b x} {b y} {c x} {c y}} {} a" },
        .{ "mk cell browse; down b x", "{b x} {{b x}} S a" },
        .{ "move c y", "{c y} {{c y}} S a" },
        .{ "mk item extended; down b x; up b x", "b b {} a" },
        .{ "down b x {} 20", "b b S a" },
        .{ "move d x", "b b {} a" },
        .{ "mk item extended; down b x; event generate .t <B1-Motion> -x 100 -y 900; r", "b {b c k d e} S b" },
        .{ "event generate .t <B1-Motion> -x 100 -y 900; r", "b {b c k d e f} S c" },
        .{ "event generate .t <B1-Motion> -x 100 -y -9; r", "b b S b" },
    });
}

test "treeview: only a plain click on a heading runs its -command in 9.1 (#2523)" {
    try expectSteps(&.{
        .{ "mk item extended; .t heading x -command {lappend ev C}; head", "{} {} C a" },
        .{ "head {} 20", "{} {} {} a" },
        .{ "head Control-", "{} {} {} a" },
        .{ "head Shift-", "{} {} {} a" },
        .{ "mk cell extended; .t heading x -command {lappend ev C}; head Control-", "{} {{a x} {b x} {c x} {d x} {e x} {f x} {g x} {h x} {i x} {j x}} S a" },
        .{ "head Shift-", "{} {{a x} {b x} {c x} {d x} {e x} {f x} {g x} {h x} {i x} {j x}} S a" },
        .{ "mk cell browse; .t heading x -command {lappend ev C}; head Control-", "{} {} {} a" },
    });
}

test "treeview: Shift with an arrow goes on from the row of the last move in 9.1 (#2542)" {
    var h: Harness = undefined;
    try h.initTcl9();
    defer h.deinit();
    _ = try h.eval(
        \\proc mk {type mode} {
        \\  catch {destroy .t}; ttk::treeview .t -columns {one two} -selecttype $type -selectmode $mode -height 4; pack .t
        \\  for {set i 0} {$i < 12} {incr i} {.t insert {} end -id r$i -values {a b}}
        \\  update; focus -force .t; update
        \\}
        \\proc k {key} {event generate .t <$key>; update; if {[.t cget -selecttype] eq "cell"} {list [.t cellfocus] [.t cellselection]} else {list [.t focus] [.t selection]}}
        \\proc none {} {.t focus {}; .t selection anchor {}; .t selection set {}; .t cellfocus {}; .t cellselection anchor {}; .t cellselection set {}; .t yview moveto .5; update}
    );
    // The results of wish 9.1.0.
    try expectEvals(&h, &.{
        // With no move before, the first row is the start.
        .{ "mk item extended; none; k Shift-Down", "r1 r1" },
        .{ "mk item extended; .t focus r2; k Down; none; k Shift-Down", "r4 r4" },
        .{ "mk item extended; .t focus r2; k Down; none; k Shift-Right", "r3 r3" },
        .{ "mk item none; .t focus r2; k Down; none; k Shift-Up", "r2 {}" },
        .{ "mk cell extended; none; k Shift-Down", "{r1 #0} {{r1 #0}}" },
        .{ "mk cell extended; .t cellfocus {r5 one}; k Down; none; k Shift-Down", "{r7 one} {{r7 one}}" },
        // The anchor of a script is one end of the range, and not the start
        // of the move.
        .{ "mk item extended; .t focus r8; .t selection anchor r6; k Shift-Down", "r8 {r6 r7 r8 r9}" },
        .{ "mk cell extended; .t cellfocus {r8 one}; .t cellselection anchor {r7 one}; k Shift-Down", "{r8 one} {{r7 one} {r8 one} {r9 one}}" },
        // Right with no focus shows the row that it selects.
        .{ "mk item extended; none; k Right; .t yview", "0.0 0.3333333333333333" },
    });
}

test "treeview: -open gives the word of the script, and true or false after a key at 8.6 (#2542)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        if (nine) try h.initTcl9() else try h.init();
        defer h.deinit();
        _ = try h.eval("ttk::treeview .t; pack .t; .t insert {} end -id a; .t insert a end -id b; focus -force .t; .t focus a; update; proc k {key} {event generate .t <$key>; update; .t item a -open}");
        try expectEvals(&h, &.{
            .{ ".t item a -open", "0" },
            .{ "k Return", if (nine) "1" else "true" },
            .{ "k Return", if (nine) "0" else "false" },
            .{ ".t item a -open yes; dict get [.t item a] -open", "yes" },
            .{ ".t see b; .t item a -open", "yes" },
            .{ ".t item a -open 1; .t item a -open", "1" },
            .{ ".t item a -open 0; .t see b; .t item a -open", "1" },
        });
    }
}
