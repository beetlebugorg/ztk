//! Tests of the layer that the phone backends share (ztk#305, ztk#306):
//! the first finger of the `touch` events is the pointer, the lifecycle
//! gives virtual events on `.`, `insets` sets `tk insets` and sends
//! `<<Insets>>`, the edits of a soft keyboard become key presses, the
//! backend hears of the text around the insert cursor, and the font
//! scale of the system scales the root size and the named fonts, and
//! the icons of the system bars follow the background of the window.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "mobile: the first finger is the pointer, and a cancel ends its press" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 200x200; bind . <ButtonPress-1> {lappend ::log P%x,%y}; bind . <B1-Motion> {lappend ::log M%x,%y}; bind . <ButtonRelease-1> {lappend ::log R%x,%y}; set ::log {}; update");
    h.head.touch(h.win, 5, .began, 10, 20);
    h.head.touch(h.win, 6, .began, 50, 50);
    h.head.touch(h.win, 6, .moved, 60, 60);
    h.head.touch(h.win, 5, .moved, 12, 24);
    h.head.touch(h.win, 5, .cancelled, 0, 0);
    h.head.touch(h.win, 6, .ended, 60, 60);
    try h.update();
    try t.expectEqualStrings("P10,20 M12,24 R12,24", try h.eval("set ::log"));
    // A tap on a button invokes it.
    _ = try h.eval("button .b -text Tap -command {set ::hit 1}; place .b -x 50 -y 50 -width 80 -height 40; set ::hit 0; update");
    h.head.touch(h.win, 9, .began, 90, 70);
    h.head.touch(h.win, 9, .ended, 90, 70);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set ::hit"));
}

test "mobile: the lifecycle gives virtual events on ." {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::life {}; foreach e {AppBackground AppForeground LowMemory AppTerminate} {bind . <<$e>> [list lappend ::life $e]}; update");
    for ([_]@import("../base/event.zig").Lifecycle{ .background, .surface_lost, .surface_ready, .foreground, .low_memory, .terminate }) |s| h.head.lifecycle(s);
    try h.update();
    try t.expectEqualStrings("AppBackground AppForeground LowMemory AppTerminate", try h.eval("set ::life"));
}

test "mobile: insets set tk insets and send <<Insets>> at each change" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::n 0; bind . <<Insets>> {incr ::n}; update");
    try t.expectEqualStrings("top 0 left 0 bottom 0 right 0 keyboard 0", try h.eval("tk insets"));
    h.head.insets(h.win, .{ .top = 24, .bottom = 16 }, 300);
    try h.update();
    try t.expectEqualStrings("top 24 left 0 bottom 16 right 0 keyboard 300", try h.eval("tk insets ."));
    h.head.insets(h.win, .{ .top = 24, .bottom = 16 }, 300);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set ::n"));
    _ = try h.eval("frame .f");
    try t.expectEqualStrings("window \".f\" isn't a top-level window", try h.evalError("tk insets .f"));
    try t.expectEqualStrings("bad window path name \".nosuch\"", try h.evalError("tk insets .nosuch"));
}

test "mobile: the edits of a soft keyboard delete and move in an entry" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; .e insert 0 {hello world}; .e icursor end; focus -force .e; update");
    h.head.deleteSurrounding(h.win, 3, 0);
    try h.update();
    try t.expectEqualStrings("hello wo", try h.eval(".e get"));
    h.head.cursorMove(h.win, -2);
    h.head.deleteSurrounding(h.win, 0, 1);
    try h.update();
    try t.expectEqualStrings("{hello o} 6", try h.eval("list [.e get] [.e index insert]"));
    h.head.cursorMove(h.win, 1);
    try h.update();
    try t.expectEqualStrings("7", try h.eval(".e index insert"));
}

test "mobile: the backend hears of the text around the insert cursor" {
    var h: Harness = undefined;
    try h.initSoftKeyboard();
    defer h.deinit();
    _ = try h.eval("entry .e; text .t; pack .e .t; .e insert 0 {abc def}; .e icursor 3; focus -force .e; update");
    try t.expectEqualStrings("abc", h.head.ctx_before.items);
    try t.expectEqualStrings(" def", h.head.ctx_after.items);
    const calls = h.head.ctx_calls;
    _ = try h.eval("update");
    try t.expectEqual(calls, h.head.ctx_calls);
    _ = try h.eval(".t insert end \"line1\\nline2\"; .t mark set insert 2.2; focus -force .t; update");
    try t.expectEqualStrings("line1\nli", h.head.ctx_before.items);
    try t.expectEqualStrings("ne2\n", h.head.ctx_after.items);
}

test "mobile: the backend hears of the box of the insert cursor" {
    var h: Harness = undefined;
    try h.initSoftKeyboard();
    defer h.deinit();
    _ = try h.eval("entry .e; text .t; pack .e .t; .e insert 0 {abc def}; .e icursor 3; focus -force .e; update");
    // The box of `bbox insert` in the window: x and y of the cursor, w 0.
    const e = try h.eval("lassign [.e bbox insert] x y w hh; list [expr {[winfo x .e] + $x}] [expr {[winfo y .e] + $y}] $hh");
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings(e, try std.fmt.bufPrint(&buf, "{d} {d} {d}", .{ h.head.caret.x, h.head.caret.y, h.head.caret.h }));
    try t.expectEqual(@as(i32, 0), h.head.caret.w);
    // A move of the cursor gives a new box; no change gives no call.
    const x0 = h.head.caret.x;
    _ = try h.eval(".e icursor end; update");
    try t.expect(h.head.caret.x > x0);
    const calls = h.head.caret_calls;
    _ = try h.eval("update");
    try t.expectEqual(calls, h.head.caret_calls);
    // A text widget: the cursor on its second line.
    _ = try h.eval(".t insert end \"line1\\nline2\"; .t mark set insert 2.2; focus -force .t; update");
    const y = try h.eval("lassign [.t bbox insert] x y w hh; expr {[winfo y .t] + $y}");
    try t.expectEqualStrings(y, try std.fmt.bufPrint(&buf, "{d}", .{h.head.caret.y}));
}

test "mobile: the font scale of the system scales the root size and the named fonts" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("font create Big -size 10; update");
    const fontcmd = @import("../fontcmd.zig");
    const base: @import("../text/font.zig").FontDesc = .{ .family = "sans-serif", .size = 13 };
    const before = fontcmd.parse(h.app, "Big", base).?.size;
    h.head.setAppearance(h.win, .{ .dark = false, .font_scale = 1.5 });
    try h.update();
    try t.expectEqual(@as(f32, 19.5), h.app.env.root_font_size);
    try t.expectApproxEqAbs(before * 1.5, fontcmd.parse(h.app, "Big", base).?.size, 0.001);
    // A size in a -font value stays.
    try t.expectApproxEqAbs(before, fontcmd.parse(h.app, "-size 10", base).?.size, 0.001);
}

test "mobile: a label grows with the font scale of the system" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text Hello; pack .l; update");
    const before = try std.fmt.parseInt(i32, try h.eval("winfo reqheight .l"), 10);
    h.head.setAppearance(h.win, .{ .dark = false, .font_scale = 1.5 });
    try h.update();
    _ = try h.eval("update");
    const after = try std.fmt.parseInt(i32, try h.eval("winfo reqheight .l"), 10);
    try t.expect(after > before);
}

test "mobile: the icons of the system bars follow the background of the window" {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval(". configure -background #f5f5f7; update");
    try t.expectEqual(@as(?bool, false), h.head.window_dark);
    _ = try h.eval(". configure -background #101a2a; update");
    try t.expectEqual(@as(?bool, true), h.head.window_dark);
    // A desktop keeps the title bar of the scheme of the system.
    var d: Harness = undefined;
    try d.init();
    defer d.deinit();
    _ = try d.eval(". configure -background #101a2a; update");
    try t.expectEqual(@as(?bool, null), d.head.window_dark);
}

test "mobile: ztk::ios is absent from a backend with no native views" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0", try h.eval("namespace exists ztk::ios"));
    try t.expectEqualStrings("", try h.eval("info commands ::ztk::ios::*"));
    // A native event reaches no script when no command set the hook.
    h.app.handleEvent(.{ .native = .{ .handle = 1, .kind = .action } });
    try h.update();
}

test "mobile: Ember gives each control and each row of a list 44 on a touch screen, and keeps the desktop sizes" {
    const script =
        \\ttk::button .b -text OK; ttk::checkbutton .c -text Sync; ttk::entry .e
        \\ttk::combobox .cb -values {a b}; menubutton .mb -text M
        \\listbox .l; .l insert end a b
        \\ttk::treeview .t; .t insert {} end -id r1 -text a; .t insert {} end -id r2 -text b
        \\pack .b .c .e .cb .mb .l .t
        \\update
        \\list [winfo reqheight .b] [winfo reqheight .c] [winfo reqheight .e] [winfo reqheight .cb] [winfo reqheight .mb] [expr {[lindex [.l bbox 1] 1] - [lindex [.l bbox 0] 1]}] [expr {[lindex [.t bbox r2] 1] - [lindex [.t bbox r1] 1]}]
    ;
    {
        @import("../testing.zig").next_ember = true;
        var h: Harness = undefined;
        try h.initTouch();
        defer h.deinit();
        try t.expectEqualStrings("44 44 44 44 44 44 44", try h.eval(script));
        // The text of a listbox row is in the middle of its 44.
        const mid = try h.eval("lassign [.l bbox 0] x y w hh; expr {abs(2 * ($y - [lindex [.l bbox 0] 1] + 0) + $hh - 44) <= 44}");
        try t.expectEqualStrings("1", mid);
    }
    {
        @import("../testing.zig").next_ember = true;
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        const r = try h.eval(script);
        var it = std.mem.tokenizeScalar(u8, r, ' ');
        while (it.next()) |v| try t.expect(try std.fmt.parseInt(i32, v, 10) < 44);
    }
}
