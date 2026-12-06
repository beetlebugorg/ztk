//! Tests of the row check of the segmented control (`segments.zig`):
//! the rows of pack and grid that get the class `segmented`, the forms
//! that do not, the opt-out and the forced class of `ztk::class`, a
//! destroy of a member, and the look of the gallery row.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The 1 or 0 of the class `segmented` of each widget, in one string.
fn classes(h: *Harness, paths: []const []const u8) ![]const u8 {
    var buf: [256]u8 = undefined;
    var n: usize = 0;
    for (paths) |p| {
        var cmd: [128]u8 = undefined;
        const res = try h.eval(try std.fmt.bufPrint(&cmd, "expr {{\"segmented\" in [ztk::class {s}]}}", .{p}));
        buf[n] = res[0];
        n += 1;
    }
    return try t.allocator.dupe(u8, buf[0..n]);
}

fn expectClasses(h: *Harness, want: []const u8, paths: []const []const u8) !void {
    const got = try classes(h, paths);
    defer t.allocator.free(got);
    try t.expectEqualStrings(want, got);
}

const abc = [_][]const u8{ ".f.a", ".f.b", ".f.c" };

test "segments: a pack row and a grid row get the class" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f; pack .f
        \\foreach v {a b c} { radiobutton .f.$v -text $v -variable view -value $v -indicatoron 0; pack .f.$v -side left }
        \\update
    );
    try expectClasses(&h, "111", &abc);
    _ = try h.eval(
        \\frame .g; pack .g
        \\foreach v {a b c} i {0 1 2} { radiobutton .g.$v -text $v -variable g -value $v -indicatoron 0; grid .g.$v -row 0 -column $i }
        \\update
    );
    try expectClasses(&h, "111", &.{ ".g.a", ".g.b", ".g.c" });
    // A ttk::radiobutton row with the style Toolbutton.
    _ = try h.eval(
        \\ttk::frame .t; pack .t
        \\foreach v {a b} { ttk::radiobutton .t.$v -text $v -variable ::tv -value $v -style Toolbutton; pack .t.$v -side right }
        \\update
    );
    try expectClasses(&h, "11", &.{ ".t.a", ".t.b" });
}

test "segments: a column, a gap, mixed variables, and one button get no class" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A column of pack.
    _ = try h.eval(
        \\frame .f; pack .f
        \\foreach v {a b c} { radiobutton .f.$v -text $v -variable view -value $v -indicatoron 0; pack .f.$v -side top }
        \\update
    );
    try expectClasses(&h, "000", &abc);
    // A column of grid.
    _ = try h.eval(
        \\pack forget .f.a .f.b .f.c
        \\foreach v {a b c} i {0 1 2} { grid .f.$v -row $i -column 0 }
        \\update
    );
    try expectClasses(&h, "000", &abc);
    // A row with a label between the buttons.
    _ = try h.eval(
        \\grid forget .f.a .f.b .f.c
        \\label .f.gap -text |
        \\pack .f.a .f.gap .f.b .f.c -side left
        \\update
    );
    try expectClasses(&h, "011", &abc);
    _ = try h.eval("destroy .f.gap; update");
    try expectClasses(&h, "111", &abc);
    // Mixed variables.
    _ = try h.eval(".f.b configure -variable other; update");
    try expectClasses(&h, "000", &abc);
    _ = try h.eval(".f.b configure -variable view; update");
    try expectClasses(&h, "111", &abc);
    // A button with its indicator leaves the row.
    _ = try h.eval(".f.c configure -indicatoron 1; update");
    try expectClasses(&h, "110", &abc);
    // A single button.
    _ = try h.eval(
        \\frame .s; pack .s
        \\radiobutton .s.a -text a -variable one -value a -indicatoron 0; pack .s.a -side left
        \\radiobutton .s.b -text b -variable one -value b; pack .s.b -side left
        \\update
    );
    try expectClasses(&h, "00", &.{ ".s.a", ".s.b" });
}

test "segments: the opt-out sticks, the forced class stays, and a destroy breaks the row" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f; pack .f
        \\foreach v {a b c} { radiobutton .f.$v -text $v -variable view -value $v -indicatoron 0; pack .f.$v -side left }
        \\update
    );
    try expectClasses(&h, "111", &abc);
    // The opt-out stays after a relayout.
    _ = try h.eval("ztk::class .f.b remove segmented; update");
    try expectClasses(&h, "101", &abc);
    _ = try h.eval("pack forget .f.b; pack .f.b -side left; update; pack .f.a .f.b .f.c -side left; .f.b configure -variable view; update");
    try expectClasses(&h, "101", &abc);
    // `add` forces the class on, and a later row check keeps it.
    _ = try h.eval("ztk::class .f.b add segmented; update");
    try expectClasses(&h, "111", &abc);
    _ = try h.eval("frame .solo; pack .solo; radiobutton .solo.x -variable z -indicatoron 0; ztk::class .solo.x add segmented; pack .solo.x; update");
    try t.expectEqualStrings("1", try h.eval("expr {\"segmented\" in [ztk::class .solo.x]}"));
    // A destroy of a member: two buttons stay a row, one button does not.
    _ = try h.eval("ztk::class .f.b remove segmented; destroy .f.a; update");
    try expectClasses(&h, "01", &.{ ".f.b", ".f.c" });
    _ = try h.eval("ztk::class .f.b add segmented; update");
    try expectClasses(&h, "11", &.{ ".f.b", ".f.c" });
    _ = try h.eval("destroy .f.b; update");
    try t.expectEqualStrings("0", try h.eval("expr {\"segmented\" in [ztk::class .f.c]}"));
    // The Tk behavior stays: the variable, invoke, and -command.
    _ = try h.eval("set n 0; .f.c configure -command {incr n}; .f.c invoke");
    try t.expectEqualStrings("c 1", try h.eval("list $view $n"));
}

test "segments: the gallery row draws as it did with the class call" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The row of examples/gallery.tcl, once with the class call of the
    // old gallery and once with no call.
    _ = try h.eval(
        \\set view list
        \\foreach f {.old .new} {
        \\    frame $f; pack $f -anchor w -padx 4 -pady 4
        \\    foreach {v t} {list "List" grid "Grid" columns "Columns"} {
        \\        radiobutton $f.$v -text $t -variable view -value $v -indicatoron 0
        \\        pack $f.$v -side left
        \\        if {$f eq ".old"} { ztk::class $f.$v add segmented }
        \\    }
        \\}
        \\update
    );
    const old = try t.allocator.dupe(u8, try h.eval("ztk::snapshot .old"));
    defer t.allocator.free(old);
    const new = try h.eval("ztk::snapshot .new");
    try t.expect(old.len > 0);
    try t.expectEqualStrings(old, new);
    // The buttons touch, so the theme joins them (`check.segmentRadii`).
    try t.expectEqualStrings("1", try h.eval("expr {[winfo x .new.grid] == [winfo x .new.list] + [winfo width .new.list]}"));
}
