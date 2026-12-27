//! Tests of what widgets do in the tkinter tests of CPython (ztk#2518):
//! the state of a generated key, `<Configure>` at a new border, the rows of
//! a listbox, the arrows of a spinbox, the list of a combobox, the
//! pages of a notebook, and a sash before the first layout. Each case has a
//! script, then its result in `wish` 8.6.14 and 9.1.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const Case = struct { []const u8, []const u8 };

fn expectCases(cases: []const Case) !void {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval(
            \\set log {}
            \\proc log args { lappend ::log {*}$args }
            \\proc take {} { set r $::log; set ::log {}; set r }
            \\proc click {w el} {
            \\    for {set y 0} {$y < [winfo height $w]} {incr y} {
            \\        for {set x [expr {[winfo width $w] - 1}]} {$x >= 0} {incr x -1} {
            \\            if {[string match *$el [$w identify element $x $y]]} {
            \\                event generate $w <Button-1> -x $x -y $y
            \\                event generate $w <ButtonRelease-1> -x $x -y $y
            \\                return
            \\            }
            \\        }
            \\    }
            \\    error "no $el"
            \\}
        );
        for (cases) |c| {
            errdefer std.debug.print("{s} at {s}\n", .{ c[0], if (nine) "9.1" else "8.6" });
            try t.expectEqualStrings(c[1], try h.eval(c[0]));
        }
    }
}

test "acts: a generated key has the state and the character of Tk" {
    try expectCases(&.{
        .{ "frame .f -width 50 -height 50; pack .f; update; focus -force .f; bind .f <Key> {log %s %K [scan %A %%c]}; event generate .f <Alt-z>; take", "131072 z 122" },
        .{ "event generate .f <Meta-z>; event generate .f <Mod1-z>; take", "65536 z 122 8 z 122" },
        .{ "event generate .f <Alt-Control-z>; event generate .f <Control-z>; take", "131076 z 26 4 z 26" },
        .{ "event generate .f <Lock-z>; event generate .f <Shift-Z>; event generate .f <z> -state 8; take", "2 Z 90 1 Z 90 8 z 122" },
        // `-state` is the whole state, also without the modifier of the
        // pattern, and it gives the case of the letter.
        .{ "foreach s {0 1 2 3 6 8 65536 131072 262144} {event generate .f <Control-A> -state $s}; take", "0 a 97 1 A 65 2 A 65 3 a 97 6 A 1 8 a 97 65536 a 97 131072 a 97 262144 a 97" },
        .{ "event generate .f <Alt-z> -state 8; event generate .f <Alt-KeyPress-z> -state -1; take", "8 z 122 4294967295 z 26" },
        .{ "bind .f <Alt-q> {log alt}; event generate .f <Alt-q>; take", "alt" },
    });
}

test "acts: a new border gives a widget its <Configure> at once" {
    try expectCases(&.{
        .{ "frame .f -width 50 -height 40; pack .f; bind .f <Configure> {log %w %h}; .f configure -bd 3; take", "" },
        .{ "update; take; .f configure -height 60 -borderwidth 5; take", "50 40" },
        .{ ".f configure -borderwidth 5; .f configure -height 70; take", "" },
        .{ "bind .f <Configure> {destroy .f}; .f configure -bd 2; winfo exists .f", "0" },
        .{ "canvas .c; pack .c; update; bind .c <Configure> {log c}; .c configure -bd 4; take", "" },
    });
}

test "acts: the height of a listbox row finds each row" {
    try expectCases(&.{
        .{ "listbox .l; for {set i 0} {$i < 8} {incr i} {.l insert end el$i}; pack .l; list [llength [.l bbox 0]] [.l bbox 7]", "4 {}" },
        .{ "update; lassign [.l bbox 0] x y w h; list [.l nearest [expr {$y + $h / 2}]] [.l nearest [expr {$y + 3 * $h + $h / 2}]]", "0 3" },
    });
}

test "acts: the arrows of a ttk::spinbox send <<Increment>> and <<Decrement>>" {
    try expectCases(&.{
        .{ "ttk::spinbox .s -from 0 -to 10; pack .s; update; .s set 1; bind .s <<Increment>> {log inc}; bind .s <<Decrement>> {log dec}; click .s uparrow; list [take] [.s get]", "inc 2" },
        .{ "click .s downarrow; list [take] [.s get]", "dec 1" },
        .{ ".s configure -format %10.3f; click .s uparrow; .s get", "     2.000" },
        .{ "ttk::spinbox .o -format %10.3f; pack .o; update; .o set 7; click .o uparrow; .o get", "     0.000" },
        .{ "bind .s <<Increment>> break; click .s uparrow; .s get", "     2.000" },
    });
}

test "acts: the arrow of a ttk::combobox takes the focus, and Return takes the first row" {
    try expectCases(&.{
        .{ "ttk::combobox .c -values {a b}; button .b; pack .c .b; update; focus -force .b; bind .c <<ComboboxSelected>> {log sel}; click .c downarrow; update; event generate .c <Return>; update; list [take] [.c get] [focus]", "sel a .c" },
    });
}

test "acts: a notebook unmaps and maps its pages at select" {
    try expectCases(&.{
        .{ "ttk::notebook .n; frame .n.a; frame .n.b; .n add .n.a; .n add .n.b; pack .n; update; bind .n.a <Unmap> {log unmap}; bind .n.b <Map> {log map}; .n select .n.b; take", "unmap map" },
        .{ "bind .n.b <Unmap> {log b}; bind .n.a <Map> {log a}; .n select .n.a; take", "b a" },
        .{ "bind .n.a <Unmap> {destroy .n}; .n select .n.b; winfo exists .n", "0" },
    });
}

test "acts: a sash moves before the first layout" {
    try expectCases(&.{
        .{ "ttk::panedwindow .p; .p add [frame .p.a -height 40]; .p add [frame .p.b -height 40]; list [.p sashpos 0] [.p sashpos 0 1000] [.p sashpos 0]", "0 -5 -5" },
        .{ "pack .p -fill both; update; .p sashpos 0", "0" },
        .{ "ttk::panedwindow .r; foreach i {1 2 3} {.r add [frame .r.$i -height 40]}; list [.r sashpos 0 -10] [.r sashpos 0 3]", "0 -10" },
        // The sashes have a place after the first pass, also in a widget
        // with no manager: each pane keeps 0 pixels at least.
        .{ "ttk::panedwindow .q; foreach i {1 2 3} {.q add [frame .q.$i -height 40]}; update idletasks; list [.q sashpos 0] [.q sashpos 1] [.q sashpos 0 30] [.q sashpos 1 60]", "0 5 0 5" },
    });
}
