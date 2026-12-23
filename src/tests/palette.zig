//! Tests of `tk_setPalette` and `tk_bisque` (ztk#2517): the colors that
//! come from a background, the widgets that change, and a ttk widget after
//! a palette. Each case has a script, then its result in `wish` 8.6.14 and
//! in `wish` 9.1.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const Case = struct { []const u8, []const u8, []const u8 };

fn expectCases(cases: []const Case) !void {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval(
            \\proc err args { catch $args m; set m }
            \\proc pal args { set r {}; foreach n $args { lappend r $::tk::Palette($n) }; set r }
        );
        for (cases) |c| {
            errdefer std.debug.print("{s} at {s}\n", .{ c[0], if (nine) "9.1" else "8.6" });
            try t.expectEqualStrings(if (nine) c[2] else c[1], try h.eval(c[0]));
        }
    }
}

test "palette: the colors come from the background as in Tk" {
    const names = "activeBackground foreground disabledForeground troughColor selectBackground highlightColor";
    try expectCases(&.{
        .{ "tk_setPalette #aabbcc; pal " ++ names, "{#c6d7ea} black #7f8c99 #99a8b8 #99a8b8 black", "{#c6d7ea} black #7f8c99 #99a8b8 #99a8b8 black" },
        .{ "tk_setPalette #335577; pal " ++ names, "{#778da4} white #667f99 #2e4c6b #2e4c6b white", "{#778da4} white #667f99 #2e4c6b #2e4c6b white" },
        .{ "tk_setPalette background red highlightColor yellow; pal highlightColor disabledForeground", "yellow #ff3f3f", "yellow #ff3f3f" },
        .{ "info exists ::tk::Palette(selectColor)", "0", "1" },
        .{ "err tk_setPalette", "must specify a background color", "must specify a background color" },
        .{ "err tk_setPalette a b c", "list must have an even number of elements", "list must have an even number of elements" },
        .{ "err tk_setPalette nocolor", "unknown color name \"nocolor\"", "unknown color name \"nocolor\"" },
    });
}

test "palette: Tk 8.6 keeps a color of the script, and Tk 9.1 does not" {
    try expectCases(&.{
        .{
            \\button .b; label .l -fg red; label .d -bg #D9D9D9
            \\tk_setPalette #aabbcc
            \\list [.b cget -bg] [.b cget -activebackground] [.l cget -fg] [.d cget -bg]
            ,
            "{#aabbcc} #c6d7ea red #aabbcc",
            "{#aabbcc} #c6d7ea black #aabbcc",
        },
        .{ ".b configure -bg purple; tk_setPalette #ccaa88; list [.b cget -bg] [.l cget -bg]", "purple #ccaa88", "{#ccaa88} #ccaa88" },
        .{ "button .n; list [.n cget -bg] [.n cget -disabledforeground]", "{#ccaa88} #997f66", "{#ccaa88} #997f66" },
        .{ "tk_bisque; list [.l cget -bg] [.l cget -activebackground]", "{#ffe4c4} #e6ceb1", "{#ffe4c4} #e6ceb1" },
    });
}

test "palette: a ttk widget can be made after a palette" {
    try expectCases(&.{
        .{ "tk_setPalette #aabbcc; ttk::button .b -text a; ttk::entry .e; winfo class .b", "TButton", "TButton" },
    });
}
