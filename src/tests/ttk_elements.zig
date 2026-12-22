//! Tests of the elements of `ttk::style element create` in more than one
//! theme (ztk#885): each theme has its own elements, and a name finds its
//! element in the theme and then in the parents. The expected values are
//! those of `wish` 8.6.16 and 9.1.0, except where a comment says so.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The commands that each test uses: three images, the elements of a
/// theme in the order of `lsort`, and the requested size of a widget.
const prelude =
    \\image create photo i1 -width 10 -height 12
    \\image create photo i2 -width 30 -height 5
    \\image create photo i3 -width 7 -height 7
    \\proc names {theme} {
    \\    ttk::style theme settings $theme {set ::r [lsort [ttk::style element names]]}
    \\    return $::r
    \\}
    \\proc has {theme name} {expr {$name in [names $theme]}}
    \\proc options {theme name} {
    \\    ttk::style theme settings $theme "set ::r \[ttk::style element options $name\]"
    \\    return $::r
    \\}
    \\proc fails {script} {list [catch {uplevel #0 $script} m o] $m [expr {[dict exists $o -errorcode] ? [dict get $o -errorcode] : ""}]}
    \\proc size {w theme} {
    \\    ttk::style theme use $theme
    \\    update
    \\    return [winfo reqwidth $w]x[winfo reqheight $w]
    \\}
    \\ttk::style theme use default
;

fn check(cases: []const [2][]const u8) !void {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(prelude);
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

test "ttk elements: two themes have an element of one name (ztk#885)" {
    try check(&.{
        .{ "ttk::style theme create A -settings {ttk::style element create E image i1}; names A", "E" },
        .{ "ttk::style theme create B -settings {ttk::style element create E image i2}; names B", "E" },
        .{ "list [has default E] [expr {{A} in [ttk::style theme names]}] [expr {{B} in [ttk::style theme names]}]", "0 1 1" },
        // One theme has each name only once, for each type.
        .{ "fails {ttk::style theme settings A {ttk::style element create E image i1}}", "1 {Duplicate element E} {TTK REGISTER_ELEMENT DUPE}" },
        .{ "fails {ttk::style theme settings A {ttk::style element create E from default}}", "1 {Duplicate element E} {TTK REGISTER_ELEMENT DUPE}" },
        // The names of the default theme are free in another theme.
        .{ "fails {ttk::style element create background image i1}", "1 {Duplicate element background} {TTK REGISTER_ELEMENT DUPE}" },
        .{ "fails {ttk::style theme settings A {ttk::style element create background image i1; set r ok}; set r}", "0 ok {}" },
        .{ "names A", "E background" },
    });
}

test "ttk elements: names and options of a theme and its parents (ztk#885)" {
    try check(&.{
        // With no -settings, an element goes into the current theme.
        .{ "ttk::style theme create A -settings {ttk::style element create E image i1}; ttk::style element create G image i1; list [has default G] [has A G]", "1 0" },
        .{ "lindex [fails {ttk::style element create G image i1}] 1", "Duplicate element G" },
        // The names do not have those of the parent, and the options do.
        .{ "ttk::style theme create C -parent A -settings {ttk::style element create F image i2}; names C", "F" },
        .{ "list [options C border] [options A border] [options C Foo.Bar.border]", "{-background -borderwidth -relief} {-background -borderwidth -relief} {-background -borderwidth -relief}" },
        .{ "list [options C E] [options C nosuch]", "{} {}" },
        // An image element of the theme hides the element of the parent.
        .{ "ttk::style theme settings C {ttk::style element create E image i3; ttk::style element create border image i3}; list [names C] [options C border] [options A border]", "{E F border} {} {-background -borderwidth -relief}" },
        .{ "ttk::style theme settings A {ttk::style theme settings C {ttk::style element create N image i1}; ttk::style element create M image i1}; list [names C] [names A]", "{E F N border} {E M}" },
    });
}

test "ttk elements: the theme of use gives the image and the size (ztk#885)" {
    try check(&.{
        .{ "foreach {n i} {A i1 B i2} {ttk::style theme create $n -settings \"ttk::style element create E image $i; ttk::style layout X.TLabel {E -sticky nswe}\"}; " ++
            "ttk::style theme create C -parent A; ttk::style theme create D; ttk::style theme settings D {ttk::style layout X.TLabel {E -sticky nswe}}", "" },
        .{ "pack [ttk::label .x -style X.TLabel]; size .x A", "10x12" },
        .{ "size .x B", "30x5" },
        .{ "size .x A", "10x12" },
        // A child theme uses the layout and the element of its parent.
        .{ "size .x B; size .x C", "10x12" },
        // The theme D has the layout and no element E. `wish` gives 1x1.
        .{ "size .x B; size .x D", "1x14" },
    });
}

test "ttk elements: a theme tries each part of a name before its parent (ztk#885)" {
    try check(&.{
        .{ "ttk::style theme create A -settings {" ++
            "ttk::style element create E image i2; ttk::style element create B.E image i1; " ++
            "ttk::style layout X.TLabel {A.B.E -sticky nswe}; ttk::style layout Y.TLabel {A.Q.E -sticky nswe}}; " ++
            "ttk::style theme create B -parent A -settings {ttk::style element create E image i3}; " ++
            "pack [ttk::label .x -style X.TLabel] [ttk::label .y -style Y.TLabel]", "" },
        .{ "list [size .x A] [size .y A]", "10x12 30x5" },
        // The E of the child hides the B.E of the parent.
        .{ "list [size .x B] [size .y B]", "7x7 7x7" },
    });
}

test "ttk elements: the current theme gives the pixels of an image element (ztk#885)" {
    try check(&.{
        .{ "image create photo red -width 4 -height 4; red put #ff0000 -to 0 0 4 4; image create photo blue -width 4 -height 4; blue put #0000ff -to 0 0 4 4; " ++
            "foreach {n i} {A red B blue} {ttk::style theme create $n -settings \"ttk::style element create E image $i; ttk::style layout X.TFrame {E -sticky nswe}\"}; " ++
            "pack [ttk::frame .f -style X.TFrame -width 8 -height 8]; " ++
            "proc color {theme} {ttk::style theme use $theme; update; set p [image create photo -data [ztk::snapshot .f]]; return [$p get 4 4]}", "" },
        .{ "color A", "255 0 0" },
        .{ "color B", "0 0 255" },
        .{ "color A", "255 0 0" },
    });
}

test "ttk elements: a failed create or -settings script keeps the lists valid (ztk#885)" {
    // The testing allocator finds a leak, and a name that two owners free.
    try check(&.{
        .{ "lindex [fails {ttk::style element create Q image i1 -border \"\\{\"}] 1", "unmatched open brace in list" },
        .{ "list [has default Q] [catch {ttk::style element create Q image i1}] [has default Q]", "0 0 1" },
        .{ "lindex [fails {ttk::style theme create T1 -settings {ttk::style element create E image i1; error boom}}] 1", "boom" },
        .{ "list [names T1] [expr {{T1} in [ttk::style theme names]}] [ttk::style theme use]", "E 1 default" },
        // The script of a theme makes more themes, which moves the list.
        .{ "ttk::style theme create P -settings {for {set i 0} {$i < 40} {incr i} {ttk::style theme create P$i -settings {ttk::style element create E image i1}}; ttk::style element create Z image i1}; list [names P] [names P39]", "Z E" },
    });
}

test "ttk elements: from copies an image element of another theme (ztk#885)" {
    try check(&.{
        .{ "ttk::style theme create A -settings {ttk::style element create E image i1 -padding 3; ttk::style element create B.E image i2}; ttk::style theme create A2 -parent A; " ++
            "set k 0; proc from {args} {set n T[incr ::k]; ttk::style theme create $n -settings \"ttk::style element create $args; ttk::style layout S.TLabel {[lindex $args 0] -sticky nswe}\"; size .x $n}; " ++
            "pack [ttk::label .x -style S.TLabel]", "" },
        .{ "list [from E from A] [from F from A E]", "10x12 10x12" },
        // The source is found by the shorter forms of its name, and in the
        // parents of its theme.
        .{ "list [from G from A Q.E] [from H from A2 E] [from Q.B.E from A]", "10x12 10x12 30x5" },
        // A copy of a copy.
        .{ "from I from T2 F", "10x12" },
        // The copy of a missing element has no image, also when the source
        // gets the element later. `wish` gives 1x1 for both sizes.
        .{ "set r [from Z from A Z]; ttk::style theme settings A {ttk::style element create Z image i2}; size .x default; lappend r [size .x T7]", "1x14 1x14" },
        // An element with no source hides the element of the parent theme.
        // `wish` gives 1x1 for B.
        .{ "ttk::style theme settings A {ttk::style layout S.TLabel {E -sticky nswe}}; ttk::style theme create B -parent A -settings {ttk::style element create E from default}; list [size .x A] [size .x B]", "10x12 1x14" },
    });
}

test "ttk elements: theme use measures a widget with no image element (ztk#885)" {
    // At level 9.1 each theme of Tk has its own size of a ttk::scrollbar.
    // The size after the change equals the size of a new widget.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(prelude);
    _ = try h.eval("proc fresh {theme} {ttk::style theme use $theme; pack [ttk::scrollbar .n]; update; set r [winfo reqwidth .n]x[winfo reqheight .n]; destroy .n; return $r}; pack [ttk::scrollbar .s]");
    try t.expectEqualStrings("0", try h.eval("expr {[fresh alt] eq [fresh classic]}"));
    try t.expectEqualStrings("", try h.eval("set bad {}; foreach th {default clam alt classic default alt modern classic clam ember alt} {set s [size .s $th]; set f [fresh $th]; if {$s ne $f} {lappend bad $th $s $f}}; set bad"));
}

test "ttk elements: an image element pbar of a theme sets the height of a progressbar (ztk#885)" {
    // The heights of `wish` 9.1.0. At level 8.6 ztk does not use the image.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    _ = try h.eval(prelude);
    _ = try h.eval("proc height {theme} {size .p $theme; winfo reqheight .p}; pack [ttk::progressbar .p -length 100]");
    _ = try h.eval("ttk::style theme create P -parent default -settings {ttk::style element create pbar image i1}; ttk::style theme create P2 -parent P");
    _ = try h.eval("ttk::style theme create P3 -parent default -settings {ttk::style element create Horizontal.Progressbar.pbar image i1}");
    try t.expectEqualStrings("14 14 14", try h.eval("list [height P] [height P2] [height P3]"));
    // The default theme does not have the element.
    try t.expectEqualStrings("1", try h.eval("expr {[height default] < 14}"));
}

/// Runs `cases` with the theme `ember` at the start (or `modern`), at the
/// level of Tcl 8.6 or 9.1. The variable `st` is the theme at the start.
fn atStart(ember: bool, nine: bool, cases: []const [2][]const u8) !void {
    var h: Harness = undefined;
    @import("../testing.zig").next_ember = ember;
    try h.init();
    defer h.deinit();
    if (nine) try h.it.setTclVersion(.v9_1);
    _ = try h.eval("set st [ttk::style theme use]");
    _ = try h.eval(prelude ++ "; ttk::style theme use $st; " ++
        // Shows the element `e` in `theme` with a layout of that theme.
        "proc shown {theme e} {ttk::style theme use $theme; ttk::style layout K.TLabel \"$e -sticky nswe\"; .k configure -style K.TLabel; return [size .k $theme]}; " ++
        "pack [ttk::label .k]");
    for (cases) |c| t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
        std.debug.print("script: {s}\n", .{c[0]});
        return e;
    };
}

test "ttk elements: each theme finds an element made at the start (ztk#885)" {
    // The theme at the start of `wish` is default, the parent of the other
    // themes. The theme at the start of ztk is not a theme of Tk, so its
    // elements are elements of default too.
    for ([_][2]bool{ .{ true, false }, .{ true, true }, .{ false, false }, .{ false, true } }) |c| try atStart(c[0], c[1], &.{
        .{ "expr {$st in {ember modern}}", "1" },
        .{ "ttk::style element create K image i1; ttk::style layout K.TLabel {K -sticky nswe}; .k configure -style K.TLabel; size .k $st", "10x12" },
        .{ "expr {{K} in [ttk::style element names]}", "1" },
        .{ "lmap th {clam alt default classic} {shown $th K}", "10x12 10x12 10x12 10x12" },
        .{ "lmap th {clam alt default classic} {has $th K}", "0 0 1 0" },
        .{ "lmap th {clam default} {options $th K}", "{} {}" },
        // A second element of the name is an error at the start and in default.
        .{ "ttk::style theme use $st; fails {ttk::style element create K image i2}", "1 {Duplicate element K} {TTK REGISTER_ELEMENT DUPE}" },
        .{ "ttk::style theme use default; fails {ttk::style element create K image i2}", "1 {Duplicate element K} {TTK REGISTER_ELEMENT DUPE}" },
        .{ "lindex [fails {ttk::style theme settings default {ttk::style element create K image i2}}] 1", "Duplicate element K" },
        // A theme of the script finds it through its parents.
        .{ "ttk::style theme use clam; ttk::style theme create NP; ttk::style theme create PC -parent clam; lmap th {NP PC} {shown $th K}", "10x12 10x12" },
        // The element of clam is before that of default.
        .{ "ttk::style theme settings clam {ttk::style element create K image i2}; lmap th {clam PC NP alt default} {shown $th K}", "30x5 30x5 10x12 10x12 10x12" },
        // `from` finds the element in default and in a child of default.
        .{ "ttk::style theme settings alt {ttk::style element create K2 from default K}; ttk::style theme settings classic {ttk::style element create K3 from $::st K}; list [shown alt K2] [shown classic K3]", "10x12 10x12" },
        .{ "ttk::style theme settings NP {ttk::style element create K4 from alt K}; shown NP K4", "10x12" },
        // The settings of the current theme, and the theme of the start again.
        .{ "ttk::style theme use $st; ttk::style theme settings $st {ttk::style element create S image i3}; list [shown clam S] [shown NP S] [has default S]", "7x7 7x7 1" },
        .{ "ttk::style theme use $st; ttk::style element create R image i3; lmap th [list clam alt default $st] {shown $th R}", "7x7 7x7 7x7 7x7" },
        // An element of a theme of the script stays in that theme. `wish`
        // gives 1x1 for clam and default.
        .{ "ttk::style theme use NP; ttk::style element create O image i3; list [shown clam O] [shown default O] [shown NP O] [has default O]", "1x14 1x14 7x7 0" },
        // The longer name is before the shorter name of default.
        .{ "ttk::style theme use $st; ttk::style element create B.E image i1; ttk::style theme use default; ttk::style element create E image i2; list [shown default A.B.E] [shown alt A.B.E]", "10x12 10x12" },
    });
}

test "ttk elements: the themes that Tk does not have can use one name (ztk#885)" {
    try atStart(true, false, &.{
        // The settings of a theme that is not the current theme are only for
        // that theme. The element of the theme is before that of default.
        .{ "ttk::style theme settings modern {ttk::style element create M image i1}; ttk::style theme settings default {ttk::style element create M image i2}; list [shown modern M] [shown ember M] [shown clam M]", "10x12 30x5 30x5" },
        // Each theme in the order of `theme names`.
        .{ "foreach th [ttk::style theme names] {ttk::style theme use $th; ttk::style element create N image [expr {$th eq {modern} ? {i1} : $th eq {ember} ? {i3} : {i2}}]}; list [shown modern N] [shown ember N] [shown default N]", "10x12 7x7 30x5" },
        // default has one name for the elements of two themes.
        .{ "foreach th {ember modern} {ttk::style theme use $th; ttk::style element create Q image i1}; llength [lsearch -all -exact [names default] Q]", "1" },
        .{ "shown classic Q", "10x12" },
        // Each built-in theme has the elements of default.
        .{ "lindex [fails {ttk::style theme settings clam {ttk::style element create label image i1}}] 1", "Duplicate element label" },
    });
}
