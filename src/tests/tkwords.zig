//! Tests of the answers that the tkinter tests of CPython read (ztk#2517):
//! the error of an empty word, the form of `ttk::style layout`, a layout
//! for each style of a ttk widget, and a global grab of a window that is
//! not on the screen. Each case has a script, then its result in `wish`
//! 8.6.14 and in `wish` 9.1.0.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

const Case = struct { []const u8, []const u8, []const u8 };

fn same(script: []const u8, want: []const u8) Case {
    return .{ script, want, want };
}

fn expectCases(cases: []const Case) !void {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (nine) try h.it.setTclVersion(.v9_1);
        _ = try h.eval("proc err args { catch $args m; list $m $::errorCode }");
        for (cases) |c| {
            errdefer std.debug.print("{s} at {s}\n", .{ c[0], if (nine) "9.1" else "8.6" });
            try t.expectEqualStrings(if (nine) c[2] else c[1], try h.eval(c[0]));
        }
    }
}

test "words: an empty anchor is ambiguous, as in Tk" {
    const anchor = "{ambiguous anchor \"\": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor {}}";
    try expectCases(&.{
        same("frame .a; err grid anchor . {}", anchor),
        same("err pack .a -anchor {}", anchor),
        same("err place .a -anchor {}", anchor),
        same("err pack .a -anchor q", "{bad anchor \"q\": must be n, ne, e, se, s, sw, w, nw, or center} {TCL LOOKUP INDEX anchor q}"),
        .{ "canvas .c; .c create text 1 1; lindex [err .c itemconfigure 1 -anchor {}] 0", "bad anchor position \"\": must be n, ne, e, se, s, sw, w, nw, or center", "ambiguous anchor \"\": must be n, ne, e, se, s, sw, w, nw, or center" },
        .{ "lindex [err .c itemconfigure 1 -justify {}] 0", "bad justification \"\": must be left, right, or center", "ambiguous justification \"\": must be left, right, or center" },
    });
}

test "words: -bordermode, -sticky, and -stretch give the error of Tk" {
    try expectCases(&.{
        .{ "frame .a; err place .a -bordermode i", "{ambiguous bordermode \"i\": must be inside, outside, or ignore} {TCL LOOKUP INDEX bordermode i}", "{ambiguous bordermode \"i\": must be inside, ignore, or outside} {TCL LOOKUP INDEX bordermode i}" },
        same("place .a -bordermode o; dict get [place info .a] -bordermode", "outside"),
        same("panedwindow .p; .p add [frame .p.a]; lindex [err .p paneconfigure .p.a -sticky q] 1", "TK VALUE STICKY"),
        same("err .p paneconfigure .p.a -stretch {}", "{ambiguous stretch \"\": must be always, first, last, middle, or never} {TCL LOOKUP INDEX stretch {}}"),
    });
}

test "layout: a layout reads back in the form of Tk" {
    try expectCases(&.{
        same("proc lay s { ttk::style layout X.Y $s; ttk::style layout X.Y }; lay {Button.label}", "Button.label -sticky nswe"),
        same("lay {a -side l -sticky wn -unit yes b -expand 1 -side top -border 1}", "a -side left -sticky nw -unit 1 b -expand 1 -sticky nswe -border 1"),
        same("lay {a -border 1 -border 0 -children {{b c} -sticky {} -expand no}}", "a -sticky nswe -border 1 -children {{b c} -sticky {}}"),
        same("list [catch {ttk::style layout X.Y {}}] [ttk::style layout X.Y]", "1 {a -sticky nswe -border 1 -children {{b c} -sticky {}}}"),
    });
}

test "layout: the styles of the parts of a ttk widget have a layout" {
    try expectCases(&.{
        same("ttk::style theme use default; list [ttk::style layout TNotebook] [ttk::style layout TPanedwindow]", "{Notebook.client -sticky nswe} {Panedwindow.background -sticky {}}"),
        .{ "ttk::style layout Treeview.Row", "Treeitem.row -sticky nswe", "Treeitem.focus -sticky nswe -children {Treeitem.padding -sticky nswe -children {Treeitem.row -sticky nswe}}" },
        .{ "lindex [err ttk::style layout Treeview.Separator] 0", "Layout Treeview.Separator not found", "Treeitem.separator -sticky nswe" },
        same("ttk::style theme use clam; ttk::style layout A.TCombobox", "Combobox.downarrow -side right -sticky ns Combobox.field -sticky nswe -children {Combobox.padding -sticky nswe -children {Combobox.textarea -sticky nswe}}"),
    });
}

test "layout: a border element with no -borderwidth has the width of Tk" {
    try expectCases(&.{
        .{
            \\image create photo im -width 10 -height 10
            \\ttk::style theme create tt -settings {
            \\    ttk::style element create blk image im
            \\    ttk::style layout W {Button.border -children blk}
            \\}
            \\ttk::style theme use tt
            \\ttk::label .l -style W
            \\winfo reqwidth .l
            ,
            "14",
            "12",
        },
    });
}

test "grab: a global grab needs a window on the screen" {
    try expectCases(&.{
        same("frame .f -width 9 -height 9; pack .f; frame .n; update; grab -global .f; grab status .f", "global"),
        same("err grab -global .n", "{grab failed: window not viewable} {TK GRAB UNVIEWABLE}"),
        same("grab current", ""),
        same("grab .n; grab current", ".n"),
        same("lindex [err grab set -global .n] 0", "grab failed: window not viewable"),
    });
}
