//! Tests of the checkbutton and the radiobutton: the options, the
//! variable in both directions, the subcommands, the class bindings, the
//! states, and the indicator motion. The expected texts are from `wish`
//! 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn center(h: *Harness, path: []const u8) [2]f32 {
    const w = h.app.find(path).?;
    return .{ @floatFromInt(w.geom.x + 8), @floatFromInt(w.geom.y + @divTrunc(w.geom.h, 2)) };
}

/// Defines a Tcl helper that counts the pixels of one color in a
/// snapshot of a widget. It gives the count and the leftmost column.
fn installColorCounter(h: *Harness) !void {
    _ = try h.eval(
        \\proc ::countColor {path rgb} {
        \\    image create photo shot -data [ztk::snapshot $path]
        \\    set n 0
        \\    set left [image width shot]
        \\    for {set x 0} {$x < [image width shot]} {incr x} {
        \\        for {set y 0} {$y < [image height shot]} {incr y} {
        \\            if {[shot get $x $y] eq $rgb} {
        \\                incr n
        \\                if {$x < $left} {set left $x}
        \\            }
        \\        }
        \\    }
        \\    image delete shot
        \\    if {$n == 0} {set left -1}
        \\    list $n $left
        \\}
    );
}

/// The count of the pixels of `rgb` in a snapshot of `path`, and the
/// leftmost column of that color, or -1 when there is none.
fn colorStat(h: *Harness, path: []const u8, rgb: []const u8) ![2]i64 {
    var buf: [128]u8 = undefined;
    const call = try std.fmt.bufPrint(&buf, "::countColor {s} [list {s}]", .{ path, rgb });
    const res = try h.eval(call);
    var it = std.mem.splitScalar(u8, res, ' ');
    const n = try std.fmt.parseInt(i64, it.next() orelse return error.BadResult, 10);
    const left = try std.fmt.parseInt(i64, it.next() orelse return error.BadResult, 10);
    return .{ n, left };
}

test "check: options, defaults, and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("checkbutton .c; radiobutton .r");
    try t.expectEqualStrings("-variable variable Variable {} c", try h.eval(".c configure -variable"));
    try t.expectEqualStrings("selectedButton", try h.eval(".r cget -variable"));
    try t.expectEqualStrings("-onvalue onValue Value 1 1", try h.eval(".c configure -onvalue"));
    try t.expectEqualStrings("-indicatoron indicatorOn IndicatorOn 1 1", try h.eval(".c configure -indicatoron"));
    try t.expectEqualStrings("-tristatevalue tristateValue TristateValue {} {}", try h.eval(".c configure -tristatevalue"));
    try t.expectEqualStrings("-underline underline Underline -1 -1", try h.eval(".r configure -underline"));
    const cases = [_][2][]const u8{
        .{ ".c bogus", "bad option \"bogus\": must be cget, configure, deselect, flash, invoke, select, or toggle" },
        .{ ".r bogus", "bad option \"bogus\": must be cget, configure, deselect, flash, invoke, or select" },
        .{ ".r toggle", "bad option \"toggle\": must be cget, configure, deselect, flash, invoke, or select" },
        .{ ".c invoke x", "wrong # args: should be \".c invoke\"" },
        .{ ".c select x", "wrong # args: should be \".c select\"" },
        .{ ".c configure -state bogus", "bad state \"bogus\": must be active, disabled, or normal" },
        .{ ".c configure -compound q", "bad compound \"q\": must be bottom, center, left, none, right, or top" },
        .{ ".r configure -onvalue 1", "unknown option \"-onvalue\"" },
        .{ ".c configure -value 1", "unknown option \"-value\"" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
}

test "check: the variable in both directions" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("checkbutton .c -text C; pack .c; update");
    const c = h.app.find(".c").?;
    try t.expectEqualStrings("0", try h.eval("set c"));
    _ = try h.eval(".c select");
    try t.expectEqualStrings("1", try h.eval("set c"));
    try t.expect(c.state.selected);
    _ = try h.eval(".c toggle");
    try t.expectEqualStrings("0", try h.eval("set c"));
    try t.expect(!c.state.selected);
    _ = try h.eval("set c 1");
    try t.expect(c.state.selected);
    _ = try h.eval(".c configure -onvalue yes");
    try t.expect(!c.state.selected);
    // A new variable that does not exist gets the off value.
    _ = try h.eval("checkbutton .f -variable ff -onvalue on -offvalue off");
    try t.expectEqualStrings("off", try h.eval("set ff"));
    // The tristate value sets the alternate state, and invoke selects.
    _ = try h.eval("checkbutton .t -variable tv -tristatevalue x; set tv x");
    try t.expect(h.app.find(".t").?.state.alternate);
    _ = try h.eval(".t invoke");
    try t.expectEqualStrings("1", try h.eval("set tv"));
    try t.expect(!h.app.find(".t").?.state.alternate);
}

test "check: invoke runs the command and gives its result" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; checkbutton .d -variable dd -command {lappend log cmd}; .d invoke; .d invoke");
    try t.expectEqualStrings("cmd cmd 0", try h.eval("list {*}$log $dd"));
    _ = try h.eval(".d configure -state disabled; .d invoke");
    try t.expectEqualStrings("cmd cmd 0", try h.eval("list {*}$log $dd"));
    _ = try h.eval(".d configure -state normal; .d select");
    try t.expectEqualStrings("cmd cmd 1", try h.eval("list {*}$log $dd"));
    _ = try h.eval("checkbutton .e -command {set x 5}");
    try t.expectEqualStrings("5", try h.eval(".e invoke"));
}

test "check: a group of radiobuttons" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("foreach v {a b c} { radiobutton .$v -variable zz -value $v -text $v; pack .$v }; update");
    try t.expectEqualStrings("1 {}", try h.eval("list [info exists zz] $zz"));
    _ = try h.eval(".b invoke");
    try t.expectEqualStrings("b", try h.eval("set zz"));
    try t.expect(h.app.find(".b").?.state.selected);
    try t.expect(!h.app.find(".a").?.state.selected);
    _ = try h.eval("set zz c");
    try t.expect(h.app.find(".c").?.state.selected);
    try t.expect(!h.app.find(".b").?.state.selected);
    _ = try h.eval(".b deselect");
    try t.expectEqualStrings("c", try h.eval("set zz"));
    _ = try h.eval(".c deselect");
    try t.expectEqualStrings("", try h.eval("set zz"));
    // The pointer: a press invokes, as in wish on X11.
    const p = center(&h, ".a");
    h.head.click(h.win, p[0], p[1]);
    try h.update();
    try t.expectEqualStrings("a", try h.eval("set zz"));
}

test "check: the class bindings and the keys" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("<<Invoke>> <Button-1> <Enter> <Key-Return> <Key-space> <Leave>", try h.eval("lsort [bind Checkbutton]"));
    try t.expectEqualStrings("<<Invoke>> <Button-1> <Enter> <Key-Return> <Key-space> <Leave>", try h.eval("lsort [bind Radiobutton]"));
    _ = try h.eval("checkbutton .c -text C; pack .c; update; focus .c; update");
    try h.head.press(h.win, "space");
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set c"));
    try h.head.press(h.win, "Return");
    try h.update();
    try t.expectEqualStrings("0", try h.eval("set c"));
    _ = try h.eval("event generate .c <<Invoke>>");
    try t.expectEqualStrings("1", try h.eval("set c"));
    // A disabled checkbutton does not change.
    _ = try h.eval(".c configure -state disabled");
    const p = center(&h, ".c");
    h.head.click(h.win, p[0], p[1]);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set c"));
    try t.expect(h.app.find(".c").?.state.disabled);
}

test "check: the indicator moves with the transition of the part" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Checkbutton::indicator { background-color: #000000; transition: background-color 100ms linear } Checkbutton:checked::indicator { background-color: #ff0000 } }
        \\checkbutton .c -text C; pack .c; update
        \\.c select; update
    );
    h.head.advance(50);
    try h.update();
    // The frame at the middle of the move asks for the next frame.
    const req = h.head.frames_requested;
    h.head.advance(10);
    try h.update();
    try t.expect(h.head.frames_requested > req);
    h.head.advance(500);
    try h.update();
    const done = h.head.frames_requested;
    h.head.advance(500);
    try h.update();
    try t.expectEqual(done, h.head.frames_requested);
}

test "check: -wraplength draws the lines that a newline gives (ztk#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    inline for (.{ "", " -indicatoron 0", " -anchor w -justify left" }) |opts| {
        inline for (.{ "checkbutton", "radiobutton" }) |cmd| {
            _ = try h.eval("destroy .a .b .c; " ++ cmd ++ " .a -wraplength 50 -text {alpha gamma}" ++ opts ++ "; " ++
                cmd ++ " .b -text \"alpha\\ngamma\"" ++ opts ++ "; " ++
                cmd ++ " .c -text {alpha gamma}" ++ opts ++ "; pack .a .b .c; update");
            try t.expectEqualStrings("1", try h.eval("expr {[winfo reqheight .a] == [winfo reqheight .b] && [winfo reqheight .a] > [winfo reqheight .c]}"));
            try t.expectEqualStrings("1", try h.eval("expr {[ztk::snapshot .a] eq [ztk::snapshot .b]}"));
        }
    }
}

test "check: -image draws next to the indicator" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try installColorCounter(&h);
    _ = try h.eval("image create photo g -width 16 -height 16; g put #00ff00 -to 0 0 16 16");
    var buf: [128]u8 = undefined;
    for ([_][]const u8{ "checkbutton", "radiobutton", "ttk::checkbutton", "ttk::radiobutton" }) |c| {
        _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} .w -text Agree -image g -compound left; pack .w; update", .{c}));
        const left = try colorStat(&h, ".w", "0 255 0");
        try t.expect(left[0] >= 200);
        const reqh = try std.fmt.parseInt(i64, try h.eval("winfo reqheight .w"), 10);
        try t.expect(left[1] > @divTrunc(reqh, 2));
        const wide = try std.fmt.parseInt(i64, try h.eval("winfo reqwidth .w"), 10);
        _ = try h.eval(".w configure -compound none; update");
        const none = try colorStat(&h, ".w", "0 255 0");
        try t.expect(none[0] >= 200);
        const narrow = try std.fmt.parseInt(i64, try h.eval("winfo reqwidth .w"), 10);
        try t.expect(narrow <= wide - 20);
        _ = try h.eval("destroy .w");
    }
}

test "check: -selectimage and -tristateimage replace -image" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try installColorCounter(&h);
    _ = try h.eval(
        \\image create photo r -width 16 -height 16; r put #ff0000 -to 0 0 16 16
        \\image create photo b -width 16 -height 16; b put #0000ff -to 0 0 16 16
        \\image create photo g -width 16 -height 16; g put #00ff00 -to 0 0 16 16
        \\checkbutton .w -text A -image g -selectimage r -tristateimage b -tristatevalue t -variable v -compound left
        \\pack .w; update
    );
    try t.expect((try colorStat(&h, ".w", "0 255 0"))[0] >= 200);
    try t.expectEqual(@as(i64, 0), (try colorStat(&h, ".w", "255 0 0"))[0]);
    _ = try h.eval(".w select; update");
    try t.expect((try colorStat(&h, ".w", "255 0 0"))[0] >= 200);
    try t.expectEqual(@as(i64, 0), (try colorStat(&h, ".w", "0 255 0"))[0]);
    _ = try h.eval("set v t; update");
    try t.expect((try colorStat(&h, ".w", "0 0 255"))[0] >= 200);
    _ = try h.eval(".w deselect; update");
    try t.expect((try colorStat(&h, ".w", "0 255 0"))[0] >= 200);
    _ = try h.eval(
        \\radiobutton .w2 -value 1 -variable rv -image g -selectimage r -compound left
        \\pack .w2; update
    );
    try t.expect((try colorStat(&h, ".w2", "0 255 0"))[0] >= 200);
    try t.expectEqual(@as(i64, 0), (try colorStat(&h, ".w2", "255 0 0"))[0]);
    _ = try h.eval(".w2 select; update");
    try t.expect((try colorStat(&h, ".w2", "255 0 0"))[0] >= 200);
    try t.expectEqual(@as(i64, 0), (try colorStat(&h, ".w2", "0 255 0"))[0]);
}
