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
        // The theme D has the layout and no element E.
        .{ "size .x B; expr {[size .x D] in {10x12 30x5}}", "0" },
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
