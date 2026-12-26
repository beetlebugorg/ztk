//! Tests of the values that Tk changes when it stores them (ztk#2516): a
//! size below 0, the sum of an index, a line that is no line, and a
//! shortened word. Each case has a script, then its result in `wish` 8.6.14
//! and in `wish` 9.1.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// A script, and its result in Tk 8.6 and in Tk 9.1.
const Case = struct { []const u8, []const u8, []const u8 };

/// `setall` sets an option of `.w` to each value, and gives the list of the
/// values that `cget` reads, or the error.
const set_all =
    \\proc set1 {o v} { if {[catch {.w configure $o $v} m]} {return $m}; .w cget $o }
    \\proc setall {o args} { set r {}; foreach v $args {lappend r [set1 $o $v]}; destroy .w; set r }
;

fn expectCases(cases: []const Case) !void {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval(set_all);
        for (cases) |c| {
            errdefer std.debug.print("{s} at {s}\n", .{ c[0], if (nine) "9.1" else "8.6" });
            try t.expectEqualStrings(if (nine) c[2] else c[1], try h.eval(c[0]));
        }
    }
}

test "options: a size below 0 of a button or a label is 0 in Tk 9.1" {
    try expectCases(&.{
        .{ "button .w; setall -width 5 -5 {} 0", "5 -5 {expected integer but got \"\"} 0", "5 0 {expected integer but got \"\"} 0" },
        .{ "label .w; setall -height -100 {} 0x10", "-100 {expected integer but got \"\"} 0x10", "0 {expected integer but got \"\"} 0x10" },
        .{ "checkbutton .w -width -3; setall -height -2 1", "-2 1", "0 1" },
        .{ "radiobutton .w -width -3 -height -1; set r [.w cget -width]; destroy .w; set r", "-3", "0" },
        .{ "menubutton .w; setall -width -5", "-5", "-5" },
        .{ "image create photo i -width 9 -height 9; button .w -image i; setall -width -2c 2c {}", "-2c 2c {bad screen distance \"\"}", "0 2c {expected screen distance but got \"\"}" },
        .{ "label .w -width -4 -width 6; setall -height 1", "1", "1" },
        .{ "option add *Button.width -4; button .w; set r [.w cget -width]; option clear; destroy .w; set r", "-4", "0" },
    });
}

test "options: -underline keeps the sum of an index in Tk 9.1" {
    try expectCases(&.{
        .{ "label .w; setall -underline 5+2 2-5 { 3} +4 -3+5 {} -1 99999999999 1e2", "{expected integer but got \"5+2\"} {expected integer but got \"2-5\"} 3 4 {expected integer but got \"-3+5\"} {expected integer but got \"\"} -1 {integer value too large to represent} {expected integer but got \"1e2\"}", "7 {} 3 4 2 {} {} end+1 {bad index \"1e2\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"}" },
        .{ "button .w; setall -underline end end-0 end-1 end+2 end-99 end-3000000000", "{expected integer but got \"end\"} {expected integer but got \"end-0\"} {expected integer but got \"end-1\"} {expected integer but got \"end+2\"} {expected integer but got \"end-99\"} {expected integer but got \"end-3000000000\"}", "end end end-1 end+1 end-99 {}" },
        .{ "menubutton .w; setall -underline 1--1 1+-1 {1 +1} { end}", "{expected integer but got \"1--1\"} {expected integer but got \"1+-1\"} {expected integer but got \"1 +1\"} {expected integer but got \" end\"}", "2 0 {bad index \"1 +1\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"} {bad index \" end\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"}" },
        .{ "menu .w -tearoff 0; .w add command -label abc; set r [list [.w entrycget 0 -underline] [.w entryconfigure 0 -underline]]; .w entryconfigure 0 -underline 2; lappend r [.w entrycget 0 -underline]; destroy .w; set r", "-1 {-underline {} {} -1 -1} 2", "{} {-underline {} {} {} {}} 2" },
        .{ "menu .w -tearoff 0; .w add cascade -label abc; set r [catch {.w entryconfigure 0 -underline 3-1} m]; lappend r [.w entrycget 0 -underline]; destroy .w; set r", "1 -1", "0 2" },
        .{ "canvas .w; .w create text 5 5 -text abc; set r [list [.w itemcget 1 -underline] [.w itemconfigure 1 -underline]]; catch {.w itemconfigure 1 -underline 3-2}; lappend r [.w itemcget 1 -underline]; destroy .w; set r", "-1 {-underline {} {} -1 -1} -1", "{} {-underline {} {} {} {}} 1" },
        .{ "text .w; .w tag configure a -underline yes; set r [.w tag cget a -underline]; lappend r [catch {.w tag configure a -underline 5+x}]; destroy .w; set r", "yes 1", "1 1" },
        .{ "ttk::label .w; setall -underline -1 2 {}", "-1 2 {expected integer but got \"\"}", "-1 2 {}" },
        .{ "label .w -text abcd; set r [catch {.w configure -underline 1+1}]; destroy .w; set r", "1", "0" },
    });
}

test "options: a text has at least one column, and -startline and -endline drop a line that is no line" {
    try expectCases(&.{
        .{ "text .w; setall -width 0 -10 1 7", "1 1 1 7", "1 1 1 7" },
        .{ "text .w; setall -height 3 0", "3 1", "3 0" },
        .{ "text .w; .w insert end \"1\\n2\\n3\\n\"; setall -startline 0 -10 2 4 5 x", "{} {} 2 4 5 {expected integer but got \"x\"}", "{} {} 2 4 5 {expected integer but got \"x\"}" },
        .{ "text .w; .w insert end \"1\\n2\\n3\\n\"; setall -endline -1 0 3 100 {}", "{} {} 3 {} {}", "{} {} 3 {} {}" },
        .{ "text .w -startline -3 -width -1; set r [list [.w cget -startline] [.w cget -width]]; destroy .w; set r", "{} 1", "{} 1" },
    });
}

test "options: ttk::panedwindow gives an error for a new -orient, and a ttk size takes no empty value" {
    try expectCases(&.{
        .{ "ttk::panedwindow .w -orient h; setall -orient horizontal vertical bad", "{attempt to change read-only option} {attempt to change read-only option} {bad orient \"bad\": must be horizontal or vertical}", "{attempt to change read-only option} {attempt to change read-only option} {bad orient \"bad\": must be horizontal or vertical}" },
        .{ "ttk::panedwindow .w; setall -width {} 7", "{expected integer but got \"\"} 7", "{expected integer but got \"\"} 7" },
        .{ "ttk::panedwindow .w; setall -height {} 7", "{expected integer but got \"\"} 7", "{expected integer but got \"\"} 7" },
        .{ "ttk::frame .w; setall -width {} 7", "{bad screen distance \"\"} 7", "{expected screen distance but got \"\"} 7" },
        .{ "ttk::labelframe .w; setall -height {} 7", "{bad screen distance \"\"} 7", "{expected screen distance but got \"\"} 7" },
        // Tk 8.6.16 has a screen distance here, and 8.6.14 an integer.
        .{ "ttk::notebook .w; setall -width {} 7", "{bad screen distance \"\"} 7", "{expected screen distance but got \"\"} 7" },
        .{ "ttk::treeview .w; setall -height {} 7", "{bad screen distance \"\"} 7", "{expected screen distance but got \"\"} 7" },
    });
}

test "options: a ttk widget keeps a shortened word in full in Tk 9.1" {
    try expectCases(&.{
        .{ "ttk::progressbar .w; setall -orient v h", "v h", "vertical horizontal" },
        .{ "ttk::progressbar .w; setall -mode i", "i", "indeterminate" },
        .{ "ttk::label .w; setall -relief su", "su", "sunken" },
        .{ "ttk::button .w; setall -default a", "a", "active" },
        .{ "ttk::entry .w; setall -justify c", "center", "center" },
        .{ "ttk::treeview .w; setall -selectmode b n {}", "b n {ambiguous selectmode \"\": must be none, browse, or extended}", "browse none {ambiguous selectmode \"\": must be none, single, browse, extended, or multiple}" },
    });
}

test "options: the default -style of an arc reads as pieslice" {
    try expectCases(&.{
        .{ "canvas .w; .w create arc 1 1 9 9; set r [list [.w itemcget 1 -style] [.w itemconfigure 1 -style]]; .w itemconfigure 1 -style {}; lappend r [.w itemcget 1 -style]; destroy .w; set r", "pieslice {-style {} {} {} pieslice} pieslice", "pieslice {-style {} {} {} pieslice} pieslice" },
    });
}
