//! Tests of the calls of tools/tk-fuzz.tcl that differed from wish 8.6.
//! Each case runs one call and compares the code, the result, and the
//! error code with those of wish.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "fuzz: the errors of tk, font, and winfo match wish 8.6 (#2400)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "tk caret .zz", "1 {bad window path name \".zz\"} {TK LOOKUP WINDOW .zz}" },
        .{ "tk inactive x", "1 {bad option \"x\": must be reset} {TCL LOOKUP INDEX option x}" },
        .{ "tk busy {}", "1 {ambiguous option \"\": must be cget, configure, current, forget, hold, or status} {TCL LOOKUP INDEX option {}}" },
        .{ "tk busy", "1 {wrong # args: should be \"tk busy options ?arg arg ...?\"} {TCL WRONGARGS}" },
        // 1.5 is true, but only X11 has input methods: Tk gives 0 on
        // Windows and macOS (tk-4.7).
        .{ "expr {[tk useinputmethods 1.5] == ([tk windowingsystem] eq {x11})}", "0 1" },
        .{ "font delete nofont", "1 {named font \"nofont\" doesn't exist} {TK LOOKUP FONT nofont}" },
        .{ "font metrics {}", "1 {font \"\" doesn't exist} {TK LOOKUP FONT {}}" },
        .{ "font metrics -1", "1 {bad option \"-1\": must be -family, -size, -weight, -slant, -underline, or -overstrike} {TCL LOOKUP INDEX option -1}" },
        .{ "winfo atomname x", "1 {expected integer but got \"x\"} {TCL VALUE NUMBER}" },
        .{ "winfo atomname 99999999999999999999", "1 {integer value too large to represent} {ARITH IOVERFLOW {integer value too large to represent}}" },
        .{ "winfo atomname -1", "1 {no atom exists with id \"-1\"} {TK LOOKUP ATOM -1}" },
        .{ "winfo is .", "0 0" },
    };
    for (cases) |c| {
        var buf: [256]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(s));
    }
}

// Tk 8.6.16 reads -width and -height of a ttk::notebook as screen
// distances (TK_OPTION_PIXELS). Tk 8.6.18 reads them as integers, so a
// record made with wish 8.6.18 differs here (ztk#2445, ztk#2400).
test "fuzz: ttk::notebook -width and -height are screen distances in Tcl 8.6 mode" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "destroy .n; ttk::notebook .n -height 1c", "0 .n" },
        .{ "destroy .n; ttk::notebook .n -width x", "1 {bad screen distance \"x\"} {TK VALUE PIXELS}" },
        .{ "destroy .n; ttk::notebook .n -width 40; .n cget -width", "0 40" },
    };
    for (cases) |c| {
        var buf: [256]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(s));
    }
}

test "bell, clipboard, font, and option answer as wish 8.6 (#695)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const cases = [_][2][]const u8{
        .{ "clipboard clear; clipboard a x; clipboard get", "0 x" },
        .{ "font c", "1 {ambiguous option \"c\": must be actual, configure, create, delete, families, measure, metrics, or names} {TCL LOOKUP INDEX option c}" },
        .{ "font create f1 -size -20; font configure f1 -size", "0 -20" },
        .{ "font create f2 -size 12.5", "1 {expected integer but got \"12.5\"} {TCL VALUE INTEGER}" },
        .{ "font actual {Helvetica 12} -size extra", "1 {expected a single character but got \"extra\"} {TK VALUE FONT_SAMPLE}" },
        .{ "bell -displayof .nope", "1 {bad window path name \".nope\"} {TK LOOKUP WINDOW .nope}" },
        .{ "bell -foo", "1 {bad option \"-foo\": must be -displayof or -nice} {TCL LOOKUP INDEX option -foo}" },
    };
    for (cases) |c| {
        var buf: [256]u8 = undefined;
        const s = try std.fmt.bufPrint(&buf, "set c [catch {{{s}}} r]; if {{$c}} {{list $c $r $::errorCode}} else {{list $c $r}}", .{c[0]});
        try t.expectEqualStrings(c[1], try h.eval(s));
    }
}
