//! Tests of the gestures of the first finger of a phone (`gesture.zig`):
//! a drag scrolls a listbox, a text, a treeview, and a canvas with a
//! scroll region, with no selection; a tap is a click; a lift with speed
//! glides on, and a touch stops the glide; a long press starts the drag
//! of a mouse; a drag keeps its meaning on a scrollbar, on a canvas with
//! no scroll region, and on a canvas item with a binding. A long press
//! is button 3 where a widget binds it, and the menu of `tk_popup` stays
//! open at the lift; a tap opens an option menu, and a second tap picks;
//! two fingers give the pinch events; a new dark mode gives
//! `<<SchemeChanged>>`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const lens_mod = @import("../lens.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;
const gesture = @import("../gesture.zig");

/// A listbox of 100 rows that fills a window of 200x200.
fn list(h: *Harness, animated: bool) !void {
    if (animated) try h.initAnimated() else try h.init();
    _ = try h.eval("wm geometry . 200x200; listbox .lb; for {set i 0} {$i < 100} {incr i} {.lb insert end row$i}; pack .lb -fill both -expand 1; update");
}

/// A finger from (x, y0) to (x, y1) in `steps` moves of 16 ms each.
fn drag(h: *Harness, id: u32, x: f32, y0: f32, y1: f32, steps: u32) void {
    h.head.touch(h.win, id, .began, x, y0);
    var i: u32 = 1;
    while (i <= steps) : (i += 1) {
        h.head.now_us += 16_000;
        const f: f32 = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(steps));
        h.head.touch(h.win, id, .moved, x, y0 + (y1 - y0) * f);
    }
}

fn top(h: *Harness, w: []const u8) !f64 {
    var buf: [64]u8 = undefined;
    const r = try h.eval(try std.fmt.bufPrint(&buf, "lindex [{s} yview] 0", .{w}));
    return std.fmt.parseFloat(f64, r);
}

test "gesture: a finger drag scrolls a listbox with no selection, and a tap selects" {
    var h: Harness = undefined;
    try list(&h, false);
    defer h.deinit();
    // A slow drag up by 100 pixels, held still before the lift: no glide.
    drag(&h, 1, 100, 150, 50, 10);
    h.head.now_us += 200_000;
    h.head.touch(h.win, 1, .moved, 100, 50);
    h.head.now_us += 200_000;
    h.head.touch(h.win, 1, .ended, 100, 50);
    try h.update();
    const f = try top(&h, ".lb");
    try t.expect(f > 0.03 and f < 0.1);
    try t.expectEqualStrings("", try h.eval(".lb curselection"));
    // A tap selects the row under it.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 2, .began, 50, 10);
    h.head.touch(h.win, 2, .moved, 52, 12);
    h.head.touch(h.win, 2, .ended, 52, 12);
    try h.update();
    try t.expectEqualStrings(try h.eval(".lb nearest 10"), try h.eval(".lb curselection"));
}

test "gesture: a fast lift glides on, and a touch stops the glide with no click" {
    var h: Harness = undefined;
    try list(&h, true);
    defer h.deinit();
    // A drag of 120 pixels, held still before the lift.
    drag(&h, 1, 100, 180, 60, 4);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 100, 60);
    try h.update();
    const held = try top(&h, ".lb");
    _ = try h.eval(".lb yview moveto 0");
    h.head.now_us += 1_000_000;
    try h.update();
    // The same drag with a lift at once, at 120 pixels in 64 ms: the
    // view glides on to about 3.5 times the drag.
    drag(&h, 1, 100, 180, 60, 4);
    h.head.touch(h.win, 1, .ended, 100, 60);
    try h.update();
    h.head.now_us += 1_000_000;
    try h.update();
    try t.expect(try top(&h, ".lb") > 2 * held);
    // A new glide, and a touch during it: the view stops, and no row is selected.
    drag(&h, 2, 100, 180, 60, 4);
    h.head.touch(h.win, 2, .ended, 100, 60);
    try h.update();
    const target = try top(&h, ".lb");
    h.head.now_us += 100_000;
    h.head.touch(h.win, 3, .began, 100, 100);
    h.head.touch(h.win, 3, .ended, 100, 100);
    try h.update();
    const stopped = try top(&h, ".lb");
    h.head.now_us += 1_000_000;
    try h.update();
    try t.expect(stopped < target);
    try t.expectEqual(stopped, try top(&h, ".lb"));
    try t.expectEqualStrings("", try h.eval(".lb curselection"));
}

test "gesture: a long press starts the drag of a mouse, which selects" {
    var h: Harness = undefined;
    try list(&h, false);
    defer h.deinit();
    _ = try h.eval(".lb configure -selectmode extended");
    h.head.touch(h.win, 1, .began, 50, 5);
    try h.update();
    h.head.now_us += 600_000;
    try h.update();
    h.head.touch(h.win, 1, .moved, 50, 60);
    h.head.touch(h.win, 1, .ended, 50, 60);
    try h.update();
    try t.expectEqual(@as(f64, 0), try top(&h, ".lb"));
    try t.expect((try h.eval(".lb curselection")).len > 3);
}

test "gesture: a finger drag scrolls a text, a treeview, and a canvas with a scroll region" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 600x200
        \\text .t; for {set i 0} {$i < 200} {incr i} {.t insert end "line $i\n"}
        \\ttk::treeview .tv; for {set i 0} {$i < 200} {incr i} {.tv insert {} end -text item$i}
        \\canvas .c -scrollregion {0 0 200 2000}
        \\.c create rectangle 10 10 50 50 -fill red
        \\place .t -x 0 -y 0 -width 200 -height 200
        \\place .tv -x 200 -y 0 -width 200 -height 200
        \\place .c -x 400 -y 0 -width 200 -height 200
        \\update
    );
    for ([_]f32{ 100, 300, 500 }) |x| {
        drag(&h, 1, x, 150, 50, 10);
        h.head.now_us += 300_000;
        h.head.touch(h.win, 1, .ended, x, 50);
        try h.update();
    }
    try t.expect(try top(&h, ".t") > 0);
    try t.expect(try top(&h, ".tv") > 0);
    try t.expect(try top(&h, ".c") > 0);
    // No text was selected.
    try t.expectEqualStrings("", try h.eval(".t tag ranges sel"));
}

test "gesture: a drag keeps its meaning on a scrollbar, a canvas with no scroll region, and an item with a binding" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x200
        \\set ::log {}
        \\listbox .lb -yscrollcommand {.sb set}
        \\for {set i 0} {$i < 100} {incr i} {.lb insert end row$i}
        \\scrollbar .sb -command {.lb yview}
        \\canvas .g
        \\bind .g <ButtonPress-1> {lappend ::log g-press}
        \\canvas .c -scrollregion {0 0 100 2000}
        \\.c create rectangle 0 0 100 100 -fill red -tags knob
        \\.c bind knob <B1-Motion> {lappend ::log knob-drag}
        \\place .lb -x 0 -y 0 -width 80 -height 200
        \\place .sb -x 80 -y 0 -width 20 -height 200
        \\place .g -x 100 -y 0 -width 200 -height 200
        \\place .c -x 300 -y 0 -width 100 -height 200
        \\update
    );
    // A press on the canvas of a game comes at once, before any move.
    h.head.touch(h.win, 1, .began, 150, 100);
    try h.update();
    try t.expectEqualStrings("g-press", try h.eval("set ::log"));
    h.head.touch(h.win, 1, .ended, 150, 100);
    // The thumb of the scrollbar follows the finger.
    drag(&h, 2, 90, 10, 100, 5);
    h.head.touch(h.win, 2, .ended, 90, 100);
    try h.update();
    try t.expect(try top(&h, ".lb") > 0.3);
    // The item drags, and its canvas does not scroll.
    const c0 = try top(&h, ".c");
    drag(&h, 3, 350, 50, 20, 5);
    h.head.touch(h.win, 3, .ended, 350, 20);
    try h.update();
    try t.expectEqual(c0, try top(&h, ".c"));
    try t.expect(std.mem.indexOf(u8, try h.eval("set ::log"), "knob-drag") != null);
}

test "gesture: a long press is button 3 on a widget with a binding of it, and a tap is still button 1" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x200
        \\frame .f -width 300 -height 200
        \\pack .f
        \\set log {}
        \\foreach {e n} {ButtonPress-1 p1 ButtonRelease-1 r1 ButtonPress-3 p3 ButtonRelease-3 r3} {bind .f <$e> "lappend ::log $n"}
        \\update
    );
    h.head.touch(h.win, 1, .began, 50, 50);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set log"));
    h.head.now_us += 600_000;
    try h.update();
    try t.expectEqualStrings("p3", try h.eval("set log"));
    h.head.touch(h.win, 1, .ended, 50, 50);
    h.head.now_us += 100_000;
    h.head.touch(h.win, 2, .began, 60, 60);
    h.head.touch(h.win, 2, .ended, 60, 60);
    try h.update();
    try t.expectEqualStrings("p3 r3 p1 r1", try h.eval("set log"));
}

test "gesture: a long press opens the menu of tk_popup, the lift picks nothing, and a tap picks" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\frame .f -width 400 -height 300
        \\pack .f
        \\menu .m -tearoff 0
        \\.m add command -label One -command {lappend ::log one}
        \\.m add command -label Two -command {lappend ::log two}
        \\bind .f <Button-3> {tk_popup .m %X %Y}
        \\set log {}
        \\update
    );
    const m = h.app.find(".m").?;
    h.head.touch(h.win, 1, .began, 50, 50);
    try h.update();
    h.head.now_us += 600_000;
    try h.update();
    try t.expect(h.app.menu_root == m);
    // The finger lifts over the first entry: no pick.
    h.head.touch(h.win, 1, .moved, 53, 52);
    h.head.touch(h.win, 1, .ended, 53, 52);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set log"));
    try t.expect(h.app.menu_root == m);
    const md = @import("../widgets/menudraw.zig");
    const r = md.rect(m);
    const y2: f32 = @floatFromInt(r.y + @import("../widgets/menu.zig").yOf(m, 1) + 4);
    const x2: f32 = @floatFromInt(r.x + 10);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .began, x2, y2);
    h.head.touch(h.win, 2, .ended, x2, y2);
    try h.update();
    try t.expectEqualStrings("two", try h.eval("set log"));
    try t.expect(h.app.menu_root == null);
}

test "gesture: a tap opens an option menu, and a second tap picks" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\set v Apples
        \\tk_optionMenu .om v Apples Pears Plums
        \\place .om -x 20 -y 20
        \\update
    );
    const om = h.app.find(".om").?;
    const m = h.app.find(".om.menu").?;
    const x: f32 = @floatFromInt(om.geom.x + @divTrunc(om.geom.w, 2));
    const y: f32 = @floatFromInt(om.geom.y + @divTrunc(om.geom.h, 2));
    h.head.touch(h.win, 1, .began, x, y);
    h.head.touch(h.win, 1, .ended, x, y);
    try h.update();
    try t.expect(h.app.menu_root == m);
    try t.expectEqualStrings("Apples", try h.eval("set v"));
    const md = @import("../widgets/menudraw.zig");
    const r = md.rect(m);
    const y3: f32 = @floatFromInt(r.y + @import("../widgets/menu.zig").yOf(m, 2) + 4);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .began, @floatFromInt(r.x + 10), y3);
    h.head.touch(h.win, 2, .ended, @floatFromInt(r.x + 10), y3);
    try h.update();
    try t.expectEqualStrings("Plums", try h.eval("set v"));
}

test "gesture: two fingers give the pinch events with the scale and the middle point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\frame .f -width 400 -height 300
        \\pack .f
        \\set log {}
        \\foreach e {PinchBegan PinchMoved PinchEnded} {bind .f <<$e>> "lappend ::log {$e %d %x %y}"}
        \\update
    );
    h.head.touch(h.win, 1, .began, 100, 100);
    h.head.touch(h.win, 2, .began, 200, 100);
    h.head.touch(h.win, 2, .moved, 300, 100);
    h.head.touch(h.win, 2, .ended, 300, 100);
    h.head.touch(h.win, 1, .ended, 100, 100);
    try h.update();
    try t.expectEqualStrings("{PinchBegan 1.000 150 100} {PinchMoved 2.000 200 100} {PinchEnded 2.000 200 100}", try h.eval("set log"));
}

test "gesture: a change of the dark mode of the system sends <<SchemeChanged>> to ." {
    var h: Harness = undefined;
    try h.initTouch();
    defer h.deinit();
    _ = try h.eval("set log {}; bind . <<SchemeChanged>> {lappend ::log [ztk::style scheme]}; update");
    h.head.setAppearance(h.win, .{ .dark = true, .font_scale = 1 });
    try h.update();
    try t.expectEqualStrings("dark", try h.eval("set log"));
}

test "gesture: a finger drag on a canvas moves the widgets of its window items" {
    // The scene of #1298: rows in a frame in a canvas window item. The drag
    // moves the view, and the frame must move with it, or the display stays.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 200x200
        \\canvas .c -yscrollincrement 1 -highlightthickness 0
        \\pack .c -fill both -expand 1
        \\frame .c.f
        \\for {set i 0} {$i < 40} {incr i} { label .c.f.r$i -text "Row $i"; pack .c.f.r$i -anchor w }
        \\update
        \\.c create window 0 0 -window .c.f -anchor nw
        \\update
        \\.c configure -scrollregion [.c bbox all]
        \\update
    );
    const y0 = try std.fmt.parseInt(i32, try h.eval("winfo y .c.f"), 10);
    const scene0 = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(h.app.lastScene().quads.items));
    drag(&h, 1, 100, 150, 50, 10);
    h.head.now_us += 200_000;
    h.head.touch(h.win, 1, .moved, 100, 50);
    h.head.now_us += 200_000;
    h.head.touch(h.win, 1, .ended, 100, 50);
    try h.update();
    try t.expect(try top(&h, ".c") > 0);
    const y1 = try std.fmt.parseInt(i32, try h.eval("winfo y .c.f"), 10);
    try t.expect(y1 < y0);
    const scene1 = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(h.app.lastScene().quads.items));
    try t.expect(scene1 != scene0);
}

/// The fields of #2584 as rows 0 to 4 of 40 pixels each. With `page`,
/// they are in a canvas of 200x200 whose content is 800 pixels high.
fn fields(h: *Harness, page: bool) !void {
    try h.init();
    _ = try h.eval(if (page)
        \\wm geometry . 200x200
        \\canvas .c -yscrollincrement 1 -highlightthickness 0
        \\pack .c -fill both -expand 1
        \\frame .c.f -width 200 -height 800
        \\set p .c.f
    else
        \\wm geometry . 200x200
        \\set p {}
    );
    _ = try h.eval(
        \\entry $p.w0; ttk::entry $p.w1; spinbox $p.w2; ttk::spinbox $p.w3; ttk::combobox $p.w4 -values {a b}
        \\for {set i 0} {$i < 5} {incr i} { place $p.w$i -x 10 -y [expr {$i * 40 + 5}] -width 180 -height 30 }
        \\button $p.b -text Other; place $p.b -x 10 -y 205 -width 180 -height 30
        \\if {$p ne ""} { .c create window 0 0 -window .c.f -anchor nw; update; .c configure -scrollregion {0 0 200 800} }
        \\update
    );
}

test "gesture: a finger drag from a field scrolls the page and gives no focus, and a tap gives it (ztk#2584)" {
    var h: Harness = undefined;
    try fields(&h, true);
    defer h.deinit();
    var buf: [64]u8 = undefined;
    for (0..5) |i| {
        _ = try h.eval(".c yview moveto 0; focus .; update");
        const y: f32 = @floatFromInt(i * 40 + 20);
        h.head.now_us += 1_000_000;
        drag(&h, 1, 100, y, y - 15, 5);
        h.head.now_us += 200_000;
        h.head.touch(h.win, 1, .ended, 100, y - 15);
        try h.update();
        errdefer std.debug.print("field {d}\n", .{i});
        try t.expect(try top(&h, ".c") > 0);
        try t.expectEqualStrings(".", try h.eval("focus"));
        // A tap on the same field gives it the focus.
        _ = try h.eval(".c yview moveto 0; update");
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 2, .began, 60, y);
        h.head.touch(h.win, 2, .ended, 60, y);
        try h.update();
        try t.expectEqualStrings(try std.fmt.bufPrint(&buf, ".c.f.w{d}", .{i}), try h.eval("focus"));
        try t.expectEqual(@as(f64, 0), try top(&h, ".c"));
    }
}

test "gesture: a finger drag from a field with no page to scroll gives no focus (ztk#2584)" {
    var h: Harness = undefined;
    try fields(&h, false);
    defer h.deinit();
    _ = try h.eval("text .t; place .t -x 10 -y 240 -width 180 -height 30; update");
    var buf: [64]u8 = undefined;
    for ([_]f32{ 20, 60, 100, 140, 180, 255 }, 0..) |y, i| {
        _ = try h.eval("focus .; update");
        h.head.now_us += 1_000_000;
        drag(&h, 1, 100, y, y + 60, 5);
        h.head.touch(h.win, 1, .ended, 100, y + 60);
        try h.update();
        errdefer std.debug.print("field {d}\n", .{i});
        try t.expectEqualStrings(".", try h.eval("focus"));
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 2, .began, 60, y);
        h.head.touch(h.win, 2, .ended, 60, y);
        try h.update();
        try t.expectEqualStrings(if (i == 5) ".t" else try std.fmt.bufPrint(&buf, ".w{d}", .{i}), try h.eval("focus"));
    }
    // With the magnifier off, the finger is a mouse on a field: the press
    // at the start of the drag gives the focus, and the drag selects.
    _ = try h.eval("set ::ztk::magnifier 0; focus .; .w0 insert end {some words here}; update");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, 20, 20);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, 80, 20);
    try h.update();
    try t.expectEqualStrings(".w0", try h.eval("focus"));
    h.head.touch(h.win, 1, .ended, 80, 20);
    try h.update();
    try t.expectEqualStrings("1", try h.eval(".w0 selection present"));
}

test "gesture: a finger moves a long text of an entry across, and a drag down on it scrolls the page" {
    var h: Harness = undefined;
    try fields(&h, true);
    defer h.deinit();
    _ = try h.eval(".c.f.w0 insert end [string repeat {many words in a short field } 8]; .c.f.w0 xview moveto 0; focus .; update");
    // Across: the text of the entry moves, the page stays, and no focus.
    h.head.touch(h.win, 1, .began, 150, 20);
    var i: u32 = 1;
    while (i <= 5) : (i += 1) {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, 150 - @as(f32, @floatFromInt(i)) * 16, 20);
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 70, 20);
    try h.update();
    try t.expect(try std.fmt.parseFloat(f64, try h.eval("lindex [.c.f.w0 xview] 0")) > 0);
    try t.expectEqual(@as(f64, 0), try top(&h, ".c"));
    try t.expectEqualStrings(".", try h.eval("focus"));
    // Down: the page moves, and the text of the entry stays.
    const x0 = try h.eval("lindex [.c.f.w0 xview] 0");
    var keep: [32]u8 = undefined;
    const was = try std.fmt.bufPrint(&keep, "{s}", .{x0});
    h.head.now_us += 1_000_000;
    drag(&h, 2, 100, 30, 5, 5);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 100, 5);
    try h.update();
    try t.expect(try top(&h, ".c") > 0);
    try t.expectEqualStrings(was, try h.eval("lindex [.c.f.w0 xview] 0"));
    try t.expectEqualStrings(".", try h.eval("focus"));
}

test "gesture: a second finger ends no scroll, and two thumbs tap two buttons one after the other" {
    var h: Harness = undefined;
    try list(&h, false);
    defer h.deinit();
    // A second finger comes down in the middle of a scroll and stays.
    drag(&h, 1, 100, 150, 100, 5);
    try h.update();
    const mid = try top(&h, ".lb");
    try t.expect(mid > 0);
    h.head.touch(h.win, 2, .began, 30, 180);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, 100, 50);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 30, 180);
    h.head.touch(h.win, 1, .ended, 100, 50);
    try h.update();
    try t.expect(try top(&h, ".lb") > mid);
    try t.expectEqualStrings("", try h.eval(".lb curselection"));
    // Two buttons: the second thumb is down before the first one is up.
    _ = try h.eval(
        \\destroy .lb
        \\set log {}
        \\button .a -text A -command {lappend log a}
        \\button .b -text B -command {lappend log b}
        \\place .a -x 10 -y 10 -width 80 -height 60
        \\place .b -x 110 -y 10 -width 80 -height 60
        \\update
    );
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 3, .began, 50, 40);
    h.head.now_us += 40_000;
    h.head.touch(h.win, 4, .began, 150, 40);
    try h.update();
    try t.expectEqualStrings("a", try h.eval("set log"));
    h.head.now_us += 40_000;
    h.head.touch(h.win, 3, .ended, 50, 40);
    h.head.now_us += 40_000;
    h.head.touch(h.win, 4, .ended, 150, 40);
    try h.update();
    try t.expectEqualStrings("a b", try h.eval("set log"));
    // Where a script waits for a pinch, the second finger is a part of
    // the pinch: it taps nothing of its own.
    _ = try h.eval("set log {}; bind .a <<PinchBegan>> {lappend log pinch}");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 5, .began, 50, 40);
    h.head.touch(h.win, 6, .began, 150, 40);
    h.head.touch(h.win, 5, .ended, 50, 40);
    h.head.touch(h.win, 6, .ended, 150, 40);
    try h.update();
    try t.expectEqualStrings("pinch a", try h.eval("set log"));
}

test "gesture: a finger on the track of a scale moves the slider to it, and a drag follows the finger" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm geometry . 300x100; ttk::scale .s -from 0 -to 100 -length 260; place .s -x 20 -y 20; update");
    const y: f32 = 20 + @as(f32, @floatFromInt(try std.fmt.parseInt(i32, try h.eval("winfo height .s"), 10))) / 2;
    // A finger on the track, far from the slider at 0: the value goes to it.
    h.head.touch(h.win, 1, .began, 220, y);
    try h.update();
    const at = try std.fmt.parseFloat(f64, try h.eval(".s get"));
    try t.expect(at > 60 and at < 90);
    // The finger moves back with no lift: the value follows it.
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, 60, y);
    try h.update();
    const back = try std.fmt.parseFloat(f64, try h.eval(".s get"));
    try t.expect(back > 5 and back < 30);
    h.head.touch(h.win, 1, .ended, 60, y);
    try h.update();
    // A mouse press on the track still moves one step, as in Tk.
    _ = try h.eval(".s set 50; update; event generate .s <ButtonPress-1> -x 240 -y 10; event generate .s <ButtonRelease-1> -x 240 -y 10; update");
    try t.expect(try std.fmt.parseFloat(f64, try h.eval(".s get")) < 52);
}

test "gesture: a slow drag that ends in a burst at the lift ends where the burst starts" {
    // The end of a drag of a slider on a capacitive panel of 42 Hz: the
    // finger slows, then the panel gives three fast points as it lifts.
    const xs = [_]f32{ 147.5, 151, 155, 159, 166, 173.5, 193.5, 217.5 };
    var sm: [xs.len]gesture.Sample = undefined;
    for (xs, 0..) |x, i| sm[i] = .{ .ms = @intCast(1000 + 24 * i), .x = x, .y = 208 };
    try t.expectEqual(@as(?usize, 5), gesture.liftStreak(&sm));
    // A fast drag ends as fast as it went: no burst.
    for (&sm, 0..) |*p, i| p.x = 20 + 30 * @as(f32, @floatFromInt(i));
    try t.expectEqual(@as(?usize, null), gesture.liftStreak(&sm));
    // A slow drag that stays slow: none.
    for (&sm, 0..) |*p, i| p.x = 20 + 3 * @as(f32, @floatFromInt(i));
    try t.expectEqual(@as(?usize, null), gesture.liftStreak(&sm));
    // Too few samples to tell: none.
    try t.expectEqual(@as(?usize, null), gesture.liftStreak(sm[0..4]));
}

test "gesture: two taps of a finger a little apart are a double tap, and select a word" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x200
        \\text .t -wrap word
        \\pack .t -fill both -expand 1
        \\.t insert end "the quick brown fox jumps over the lazy dog"
        \\update
    );
    const xy = try h.eval("lassign [.t bbox 1.6] x y w h; list [expr {$x + 2}] [expr {$y + $h / 2}]");
    var it = std.mem.tokenizeScalar(u8, xy, ' ');
    const x = try std.fmt.parseFloat(f32, it.next().?);
    const y = try std.fmt.parseFloat(f32, it.next().?);
    // Two taps 200 ms apart, the second 12 pixels to the right and 4 down,
    // as in a recording of a real double tap: the word "quick".
    h.head.touch(h.win, 1, .began, x, y);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 1, .ended, x, y);
    h.head.now_us += 120_000;
    h.head.touch(h.win, 2, .began, x + 12, y + 4);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 2, .ended, x + 12, y + 4);
    try h.update();
    try t.expectEqualStrings("1.4 1.9", try h.eval(".t tag ranges sel"));
    // Two taps 40 pixels apart are two taps: no selection.
    _ = try h.eval(".t tag remove sel 1.0 end");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 3, .began, x, y);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 3, .ended, x, y);
    h.head.now_us += 120_000;
    h.head.touch(h.win, 4, .began, x + 40, y);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 4, .ended, x + 40, y);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".t tag ranges sel"));
}

test "gesture: a tap on no control just out of a button presses the button, and a tap on a control stays on it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\set hits {}
        \\button .a -text A -command {lappend hits a}
        \\button .b -text B -command {lappend hits b}
        \\place .a -x 50 -y 50 -width 80 -height 40
        \\place .b -x 134 -y 50 -width 80 -height 40
        \\update
    );
    // 6 pixels below A, on the window: A.
    h.head.touch(h.win, 1, .began, 90, 95);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 1, .ended, 90, 95);
    try h.update();
    try t.expectEqualStrings("a", try h.eval("set hits"));
    // 30 pixels below A: nothing.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 2, .began, 90, 120);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 2, .ended, 90, 120);
    try h.update();
    try t.expectEqualStrings("a", try h.eval("set hits"));
    // On B, 1 pixel from the gap next to A: B.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 3, .began, 135, 70);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 3, .ended, 135, 70);
    try h.update();
    try t.expectEqualStrings("a b", try h.eval("set hits"));
    // In the gap between A and B, nearer B: B.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 4, .began, 133, 70);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 4, .ended, 133, 70);
    try h.update();
    try t.expectEqualStrings("a b b", try h.eval("set hits"));
}

test "gesture: a tap next to a small canvas item with a binding of its own presses the item" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\set hits {}
        \\canvas .c -highlightthickness 0 -borderwidth 0
        \\pack .c -fill both -expand 1
        \\.c create oval 95 95 105 105 -fill red -outline "" -tags dot
        \\.c create rectangle 200 200 260 260 -fill gray -outline ""
        \\.c bind dot <ButtonPress-1> {lappend hits dot}
        \\update
    );
    // 7 pixels right of the dot of 10 pixels: the dot.
    h.head.touch(h.win, 1, .began, 112, 100);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 1, .ended, 112, 100);
    try h.update();
    try t.expectEqualStrings("dot", try h.eval("set hits"));
    // 30 pixels away: nothing.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 2, .began, 135, 100);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 2, .ended, 135, 100);
    try h.update();
    try t.expectEqualStrings("dot", try h.eval("set hits"));
    // The rectangle has no binding: a tap next to it is no hit of the dot,
    // and the closest item for `find closest` is still the rectangle.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 3, .began, 265, 230);
    h.head.now_us += 80_000;
    h.head.touch(h.win, 3, .ended, 265, 230);
    try h.update();
    try t.expectEqualStrings("dot", try h.eval("set hits"));
}

test "gesture: the pinch of a trackpad gives the pinch events to the widget under its point" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\frame .a -width 200 -height 300
        \\frame .b -width 200 -height 300
        \\pack .a .b -side left
        \\set log {}
        \\foreach w {.a .b} {foreach e {PinchBegan PinchMoved PinchEnded} {bind $w <<$e>> "lappend ::log {$w $e %d %x %y}"}}
        \\update
    );
    h.head.pinch(h.win, .began, 1, 250, 40);
    h.head.pinch(h.win, .moved, 1.5, 250, 40);
    // The pinch stays with its widget when the point leaves it.
    h.head.pinch(h.win, .ended, 2, 150, 40);
    try h.update();
    try t.expectEqualStrings("{.b PinchBegan 1.000 50 40} {.b PinchMoved 1.500 50 40} {.b PinchEnded 2.000 -50 40}", try h.eval("set log"));
}

/// The point in "." of the left edge of character `index` of `w`, at
/// the middle of its line, for an entry (`bbox N`) or a text (`bbox 1.N`).
fn charAt(h: *Harness, w: []const u8, index: []const u8) ![2]f32 {
    var buf: [160]u8 = undefined;
    const xy = try h.eval(try std.fmt.bufPrint(&buf, "lassign [{s} bbox {s}] x y w h; list [expr {{$x + [winfo rootx {s}] - [winfo rootx .] + 1}}] [expr {{$y + [winfo rooty {s}] - [winfo rooty .] + $h / 2}}]", .{ w, index, w, w }));
    var it = std.mem.tokenizeScalar(u8, xy, ' ');
    return .{ try std.fmt.parseFloat(f32, it.next().?), try std.fmt.parseFloat(f32, it.next().?) };
}

// ztk#2436: a long press on a text widget shows the magnifier, a drag
// moves the insertion cursor, and the lift leaves it there.
test "gesture: a long press on an entry and a text moves the insertion cursor under the magnifier" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\entry .e -width 30
        \\text .t -width 30 -height 5
        \\pack .e -pady {80 20}
        \\pack .t
        \\.e insert end "the quick brown fox"
        \\.t insert end "jumps over the lazy dog"
        \\update
    );
    const lens = @import("../lens.zig");
    for ([_][3][]const u8{ .{ ".e", "2", "12" }, .{ ".t", "1.2", "1.14" } }) |c| {
        const a = try charAt(&h, c[0], c[1]);
        const b = try charAt(&h, c[0], c[2]);
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 1, .began, a[0], a[1]);
        try h.update();
        try t.expect(h.app.lens.widget == null);
        h.head.now_us += 600_000;
        try h.update();
        // The lens shows, and the cursor is under the finger.
        try t.expect(h.app.lens.widget != null);
        const idx = if (c[0][1] == 'e') ".e index insert" else ".t index insert";
        try t.expectEqualStrings(c[1], try h.eval(idx));
        // The drag moves the cursor, with no selection.
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, (a[0] + b[0]) / 2, a[1]);
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, b[0], b[1]);
        try h.update();
        try t.expectEqualStrings(c[2], try h.eval(idx));
        h.head.touch(h.win, 1, .ended, b[0], b[1]);
        try h.update();
        try t.expect(h.app.lens.widget == null);
        try t.expectEqualStrings(c[2], try h.eval(idx));
        try t.expectEqualStrings("", try h.eval(if (c[0][1] == 'e') "if {[.e selection present]} {list sel}" else ".t tag ranges sel"));
        try t.expectEqualStrings(c[0], try h.eval("focus"));
    }
    // The frame of the lens stays in the window: above the finger, and
    // below it near the top.
    const above = lens.frame(&.{ .x = 200, .y = 200 }, 400, 300);
    try t.expect(above[1] + above[3] <= 200 - 40);
    const below = lens.frame(&.{ .x = 5, .y = 20 }, 400, 300);
    try t.expect(below[1] >= 20 + 40 and below[0] >= 0);
    // With ::ztk::magnifier 0 a long press is the drag of a mouse.
    _ = try h.eval("set ::ztk::magnifier 0; .e icursor 0");
    const a = try charAt(&h, ".e", "2");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 2, .began, a[0], a[1]);
    try h.update();
    h.head.now_us += 600_000;
    try h.update();
    try t.expect(h.app.lens.widget == null);
    h.head.touch(h.win, 2, .ended, a[0], a[1]);
    try h.update();
}

test "gesture: a finger drags the handles of the selection of an entry and a text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 400x300
        \\entry .e -width 30
        \\text .t -width 30 -height 5
        \\pack .e -pady {80 20}
        \\pack .t
        \\.e insert end "the quick brown fox"
        \\.t insert end "jumps over the lazy dog"
        \\update
    );
    const cases = [_]struct { w: []const u8, sel: []const u8, first: []const u8, last: []const u8, to_last: []const u8, new_last: []const u8, to_first: []const u8, new_first: []const u8 }{
        .{ .w = ".e", .sel = ".e selection range 4 9", .first = ".e index sel.first", .last = ".e index sel.last", .to_last = "14", .new_last = "14", .to_first = "1", .new_first = "1" },
        .{ .w = ".t", .sel = ".t tag add sel 1.6 1.10", .first = ".t index sel.first", .last = ".t index sel.last", .to_last = "1.18", .new_last = "1.18", .to_first = "1.1", .new_first = "1.1" },
    };
    for (cases) |c| {
        // A tap gives the widget the focus; the selection then shows handles.
        const p = try charAt(&h, c.w, if (c.w[1] == 'e') "2" else "1.2");
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 1, .began, p[0], p[1]);
        h.head.now_us += 50_000;
        h.head.touch(h.win, 1, .ended, p[0], p[1]);
        try h.update();
        _ = try h.eval(c.sel);
        try h.update();
        try t.expect(h.app.lens.handles != null);
        const e = h.app.lens.ends orelse return error.NoEnds;
        var buf: [64]u8 = undefined;
        const ox: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval(try std.fmt.bufPrint(&buf, "winfo x {s}", .{c.w})), 10));
        const oy: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval(try std.fmt.bufPrint(&buf, "winfo y {s}", .{c.w})), 10));
        const first0 = try h.gpa.dupe(u8, try h.eval(c.first));
        defer h.gpa.free(first0);
        // The knob of the end hangs below the end of the selection.
        const kx = ox + e[3];
        const ky = oy + e[4] + e[5] + 6;
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 1, .began, kx, ky);
        try h.update();
        // The lens shows at once, with no long press.
        try t.expect(h.app.lens.widget != null);
        const q = try charAt(&h, c.w, c.to_last);
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, q[0], ky);
        try h.update();
        h.head.touch(h.win, 1, .ended, q[0], ky);
        try h.update();
        try t.expect(h.app.lens.widget == null);
        try t.expectEqualStrings(c.new_last, try h.eval(c.last));
        try t.expectEqualStrings(first0, try h.eval(c.first));
        // The knob of the start moves the start, and the end stays.
        const e2 = h.app.lens.ends orelse return error.NoEnds;
        const sx = ox + e2[0];
        const sy = oy + e2[1] + e2[2] + 6;
        h.head.now_us += 1_000_000;
        h.head.touch(h.win, 1, .began, sx, sy);
        const r = try charAt(&h, c.w, c.to_first);
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, r[0], sy);
        h.head.touch(h.win, 1, .ended, r[0], sy);
        try h.update();
        try t.expectEqualStrings(c.new_first, try h.eval(c.first));
        try t.expectEqualStrings(c.new_last, try h.eval(c.last));
    }
    // With no selection the handles hide, and they go with the focus.
    _ = try h.eval(".t tag remove sel 1.0 end");
    try h.update();
    try t.expect(h.app.lens.ends == null);
    _ = try h.eval("focus .e");
    try h.update();
    try t.expect(h.app.lens.handles == null);
}

/// The first and the last row of the frame `fr` of the lens (x y w h in
/// the window) with a dark pixel of text, in the pixels of a snapshot, or
/// null with none. The border and its rounded corners are left out.
fn darkRows(h: *Harness, fr: [4]f32) !?[2]i32 {
    var buf: [400]u8 = undefined;
    const x0: i32 = @intFromFloat(@ceil(fr[0]) + 4);
    const y0: i32 = @intFromFloat(@ceil(fr[1]) + 2);
    const x1: i32 = @intFromFloat(@floor(fr[0] + fr[2]) - 4);
    const y1: i32 = @intFromFloat(@floor(fr[1] + fr[3]) - 2);
    const r = try h.eval(try std.fmt.bufPrint(&buf,
        \\catch {{image delete lensShot}}
        \\image create photo lensShot -data [ztk::snapshot .]
        \\set rows {{}}
        \\for {{set y {d}}} {{$y < {d}}} {{incr y}} {{
        \\    for {{set x {d}}} {{$x < {d}}} {{incr x 2}} {{
        \\        lassign [lensShot get $x $y] r g b
        \\        if {{$r + $g + $b < 200}} {{lappend rows $y; break}}
        \\    }}
        \\}}
        \\if {{$rows eq ""}} {{return ""}}
        \\list [lindex $rows 0] [lindex $rows end]
    , .{ y0, y1, x0, x1 }));
    if (r.len == 0) return null;
    var it = std.mem.tokenizeScalar(u8, r, ' ');
    return .{ try std.fmt.parseInt(i32, it.next().?, 10), try std.fmt.parseInt(i32, it.next().?, 10) };
}

// ztk#2461: with a large font the lens is as high as the line at two
// times, and no letter touches its top or its bottom.
test "gesture: the magnifier fits a line of a large font" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 600x400
        \\entry .e -font {TkDefaultFont -28}
        \\pack .e -side top -fill x -padx 16 -pady 140
        \\.e insert 0 "Rivera family home"
        \\update
    );
    const p = try charAt(&h, ".e", "8");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, p[0], p[1]);
    try h.update();
    h.head.now_us += 650_000;
    try h.update();
    try t.expect(h.app.lens.widget != null);
    const line: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("lindex [.e bbox 8] 3"), 10));
    const fr = lens_mod.frame(&h.app.lens, 600, 400);
    try t.expect(fr[3] >= line * 2);
    const rows = (try darkRows(&h, fr)) orelse return error.NoText;
    // The letters stay clear of the edges of the lens.
    try t.expect(rows[0] > @as(i32, @intFromFloat(fr[1])) + 3);
    try t.expect(rows[1] < @as(i32, @intFromFloat(fr[1] + fr[3])) - 3);
    h.head.touch(h.win, 1, .ended, p[0], p[1]);
    try h.update();
}

// ztk#2460: while a finger drags the handle of the end of a selection,
// the lens shows the line of the text, not the knob below it.
test "gesture: the magnifier of a handle drag shows the line of the text" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 600x300
        \\entry .e -font {TkDefaultFont 24}
        \\pack .e -side top -fill x -padx 16 -pady 120
        \\.e insert 0 "Pack the tent and the stove"
        \\update
    );
    // A tap gives the focus, then the selection shows its handles.
    const p = try charAt(&h, ".e", "2");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, p[0], p[1]);
    h.head.now_us += 50_000;
    h.head.touch(h.win, 1, .ended, p[0], p[1]);
    try h.update();
    _ = try h.eval(".e selection range 5 12");
    try h.update();
    const e = h.app.lens.ends orelse return error.NoEnds;
    const ox: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("winfo x .e"), 10));
    const oy: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("winfo y .e"), 10));
    const kx = ox + e[3];
    const ky = oy + e[4] + e[5] + 6;
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, kx, ky);
    try h.update();
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, kx + 60, ky);
    try h.update();
    try t.expect(h.app.lens.widget != null);
    const fr = lens_mod.frame(&h.app.lens, 600, 300);
    const rows = (try darkRows(&h, fr)) orelse return error.NoText;
    // The text is in the middle of the lens: its rows cover the center.
    const mid: i32 = @intFromFloat(fr[1] + fr[3] / 2);
    try t.expect(rows[0] < mid and rows[1] > mid);
    h.head.touch(h.win, 1, .ended, kx + 60, ky);
    try h.update();
}

test "gesture: a touch in the vwait of a release gets its own press and release (ztk#2560)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The label moves nothing (the finger is a mouse at once), and the
    // listbox scrolls (the press waits for the lift).
    _ = try h.eval(
        \\wm geometry . 200x200
        \\label .l -text L; pack .l -fill x -ipady 30
        \\listbox .lb; for {set i 0} {$i < 100} {incr i} {.lb insert end r$i}; pack .lb -fill both -expand 1
        \\set log {}
        \\foreach w {.l .lb} {
        \\    bind $w <ButtonPress-1> {lappend log press}
        \\    bind $w <ButtonRelease-1> {lappend log release; if {![info exists in]} {set in 1; after 300 {set woke 1}; vwait woke; unset in; lappend log woke}}
        \\}
        \\update
    );
    for ([_]f32{ 20, 120 }) |y| {
        _ = try h.eval("set log {}");
        h.head.touch(h.win, 0, .began, 50, y);
        h.head.touch(h.win, 0, .ended, 50, y);
        h.head.touch(h.win, 0, .began, 60, y);
        h.head.touch(h.win, 0, .ended, 60, y);
        try h.update();
        try t.expectEqualStrings("press release press release woke", try h.eval("set log"));
        // A finger that is still down when the wait ends stays down.
        _ = try h.eval("set log {}");
        h.head.touch(h.win, 0, .began, 50, y);
        h.head.touch(h.win, 0, .ended, 50, y);
        h.head.touch(h.win, 0, .began, 60, y);
        try h.update();
        _ = try h.eval("lappend log lift");
        h.head.touch(h.win, 0, .ended, 60, y);
        try h.update();
        try t.expectEqualStrings(if (y < 100) "press release press woke lift release woke" else "press release woke lift press release woke", try h.eval("set log"));
        try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    }
}

test "gesture: two fingers move two scales, and each one gets its own press, drag, and release" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\scale .a -orient horizontal -from 0 -to 100 -length 260 -showvalue 0
        \\scale .b -orient horizontal -from 0 -to 100 -length 260 -showvalue 0
        \\place .a -x 10 -y 20
        \\place .b -x 10 -y 160
        \\update
        \\lassign [.a coords] ax ay
        \\lassign [.b coords] bx by
        \\set ax [expr {$ax + 10}]; set ay [expr {$ay + 20}]
        \\set bx [expr {$bx + 10}]; set by [expr {$by + 160}]
    );
    const ax: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("set ax"), 10));
    const ay: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("set ay"), 10));
    const bx: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("set bx"), 10));
    const by: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("set by"), 10));
    h.head.touch(h.win, 1, .began, ax, ay);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .began, bx, by);
    // The two fingers move in turns, the first one right and the second
    // one farther right.
    for (1..9) |i| {
        const f: f32 = @floatFromInt(i);
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, ax + f * 10, ay);
        h.head.now_us += 16_000;
        h.head.touch(h.win, 2, .moved, bx + f * 20, by);
    }
    try h.update();
    const a = try std.fmt.parseFloat(f64, try h.eval(".a get"));
    const b = try std.fmt.parseFloat(f64, try h.eval(".b get"));
    try t.expect(a > 20 and a < 45);
    try t.expect(b > 50 and b < 80);
    // The first finger leaves, and the second one still moves its scale.
    h.head.touch(h.win, 1, .ended, ax + 80, ay);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .moved, bx + 200, by);
    h.head.touch(h.win, 2, .ended, bx + 200, by);
    try h.update();
    try t.expect(try std.fmt.parseFloat(f64, try h.eval(".b get")) > b);
    try t.expectEqual(a, try std.fmt.parseFloat(f64, try h.eval(".a get")));
    // No press stays behind: a finger alone moves the first scale again.
    h.head.now_us += 1_000_000;
    _ = try h.eval("lassign [.a coords] ax ay; set ax [expr {$ax + 10}]");
    const nx: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("set ax"), 10));
    h.head.touch(h.win, 7, .began, nx, ay);
    h.head.touch(h.win, 7, .moved, nx + 40, ay);
    h.head.touch(h.win, 7, .ended, nx + 40, ay);
    try h.update();
    try t.expect(try std.fmt.parseFloat(f64, try h.eval(".a get")) > a + 5);
}

test "gesture: two fingers hold two buttons at the same time, and a cancel ends a hold" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\foreach n {a b c} x {10 110 210} {
        \\    button .$n -text $n -command [list lappend log $n]
        \\    place .$n -x $x -y 10 -width 80 -height 60
        \\}
        \\foreach n {a b} {
        \\    bind .$n <ButtonPress-1> [list lappend log $n-down]
        \\    bind .$n <ButtonRelease-1> [list lappend log $n-up]
        \\}
        \\update
    );
    h.head.touch(h.win, 1, .began, 50, 40);
    h.head.now_us += 40_000;
    h.head.touch(h.win, 2, .began, 150, 40);
    h.head.now_us += 40_000;
    // A third finger taps a plain button while the two are held.
    h.head.touch(h.win, 3, .began, 250, 40);
    try h.update();
    try t.expectEqualStrings("a-down b-down", try h.eval("set log"));
    h.head.now_us += 40_000;
    h.head.touch(h.win, 3, .ended, 250, 40);
    // A second finger on a button that is held does nothing.
    h.head.touch(h.win, 4, .began, 160, 40);
    h.head.touch(h.win, 4, .ended, 160, 40);
    h.head.now_us += 400_000;
    h.head.touch(h.win, 2, .ended, 150, 40);
    h.head.now_us += 40_000;
    h.head.touch(h.win, 1, .ended, 50, 40);
    try h.update();
    try t.expectEqualStrings("a-down b-down c b-up b a-up a", try h.eval("set log"));
    // A hold that leaves its button and ends outside invokes nothing,
    // and a cancel releases where the finger was.
    _ = try h.eval("set log {}; bind .a <ButtonRelease-1> {lappend log a-up@%x,%y}");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, 50, 40);
    h.head.touch(h.win, 2, .began, 150, 40);
    h.head.touch(h.win, 5, .began, 250, 40);
    h.head.touch(h.win, 5, .moved, 250, 200);
    h.head.touch(h.win, 5, .ended, 250, 200);
    h.head.touch(h.win, 2, .moved, 152, 44);
    h.head.touch(h.win, 2, .cancelled, 0, 0);
    h.head.touch(h.win, 1, .ended, 50, 40);
    try h.update();
    try t.expectEqualStrings("a-down b-down b-up b a-up@40,30 a", try h.eval("set log"));
    // A held button that its own binding destroys ends its hold.
    _ = try h.eval("set log {}; bind .b <ButtonPress-1> {destroy .b}");
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 1, .began, 50, 40);
    h.head.touch(h.win, 2, .began, 150, 40);
    h.head.touch(h.win, 2, .moved, 150, 50);
    h.head.touch(h.win, 2, .ended, 150, 50);
    h.head.touch(h.win, 1, .ended, 50, 40);
    try h.update();
    try t.expectEqualStrings("a-down a-up@40,30 a", try h.eval("set log"));
}

test "gesture: a finger number that comes back while the release of its hold still runs is a new finger" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\foreach n {a b c} x {10 110 210} {
        \\    button .$n -text $n -command [list lappend log $n]
        \\    place .$n -x $x -y 10 -width 80 -height 60
        \\    bind .$n <ButtonPress-1> [list lappend log $n-down]
        \\    bind .$n <ButtonRelease-1> [list lappend log $n-up]
        \\}
        \\bind .b <ButtonRelease-1> {lappend log b-up; if {![info exists in]} {set in 1; after 300 {set woke 1}; vwait woke; unset in; lappend log woke}}
        \\update
    );
    h.head.touch(h.win, 0, .began, 50, 40);
    h.head.touch(h.win, 1, .began, 150, 40);
    h.head.touch(h.win, 1, .ended, 150, 40);
    h.head.touch(h.win, 1, .began, 250, 40);
    h.head.touch(h.win, 1, .ended, 250, 40);
    try h.update();
    h.head.touch(h.win, 0, .ended, 50, 40);
    try h.update();
    try t.expectEqualStrings("a-down b-down b-up c-down c-up c woke b a-up a", try h.eval("set log"));
}

test "gesture: a finger that rests on a button of the view that scrolls presses nothing, and one beside the view does" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\text .t -width 10 -height 10 -state disabled; place .t -x 0 -y 0 -width 300 -height 250
        \\button .bar -text Mark -command {lappend log mark}; place .bar -x 10 -y 255 -width 100 -height 40
        \\.t configure -state normal
        \\for {set i 0} {$i < 60} {incr i} {.t insert end "row $i "; button .t.b$i -text "Delete $i" -command [list lappend log delete-$i]; .t window create end -window .t.b$i; .t insert end \n}
        \\.t configure -state disabled
        \\update
    );
    const x: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("expr {[winfo x .t.b3] + 20}"), 10));
    const y: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("expr {[winfo y .t.b3] + 8}"), 10));
    h.head.touch(h.win, 0, .began, 280, 200);
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 0, .moved, 280, 200 - 8 * @as(f32, @floatFromInt(i)));
    }
    try h.update();
    try t.expectEqual(.pan, h.app.dispatch.gesture.mode);
    h.head.touch(h.win, 1, .began, x, y);
    h.head.now_us += 100_000;
    h.head.touch(h.win, 1, .ended, x, y);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set log"));
    // The button below the view does not move: a finger can press it.
    h.head.touch(h.win, 2, .began, 50, 270);
    h.head.now_us += 100_000;
    h.head.touch(h.win, 2, .ended, 50, 270);
    h.head.touch(h.win, 0, .ended, 280, 160);
    try h.update();
    try t.expectEqualStrings("mark", try h.eval("set log"));
}

test "gesture: a button shown in a canvas that scrolls, and not its child, is not pressed by a hand at rest" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\canvas .c -scrollregion {0 0 300 2000} -highlightthickness 0; place .c -x 0 -y 0 -width 300 -height 250
        \\button .del -text Delete -command {lappend log delete}
        \\.c create window 20 100 -window .del -anchor nw -width 100 -height 40
        \\update
    );
    h.head.touch(h.win, 0, .began, 280, 200);
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 0, .moved, 280, 200 - 8 * @as(f32, @floatFromInt(i)));
    }
    try h.update();
    try t.expectEqual(.pan, h.app.dispatch.gesture.mode);
    const y: f32 = @floatFromInt(try std.fmt.parseInt(i32, try h.eval("expr {[winfo y .del] + 10}"), 10));
    h.head.touch(h.win, 1, .began, 60, y);
    h.head.now_us += 100_000;
    h.head.touch(h.win, 1, .ended, 60, y);
    h.head.touch(h.win, 0, .ended, 280, 160);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set log"));
}

test "gesture: a release that destroys its button and waits leaves the hold of the next finger whole" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\foreach n {a b c} x {10 110 210} {
        \\    button .$n -text $n -command [list lappend log $n]
        \\    place .$n -x $x -y 10 -width 80 -height 60
        \\    bind .$n <ButtonPress-1> [list lappend log $n-down]
        \\    bind .$n <ButtonRelease-1> [list lappend log $n-up]
        \\}
        \\bind .b <ButtonRelease-1> {lappend log b-up; destroy .b; after 300 {set woke 1}; vwait woke; lappend log woke}
        \\update
    );
    h.head.touch(h.win, 0, .began, 50, 40);
    h.head.touch(h.win, 1, .began, 150, 40);
    h.head.touch(h.win, 1, .ended, 150, 40);
    h.head.touch(h.win, 1, .began, 250, 40);
    try h.update();
    h.head.touch(h.win, 1, .ended, 250, 40);
    h.head.touch(h.win, 0, .ended, 50, 40);
    try h.update();
    try t.expectEqualStrings("a-down b-down b-up c-down woke c-up c a-up a", try h.eval("set log"));
}

/// Two listboxes of 100 rows side by side in a window of 400x200.
fn twoLists(h: *Harness) !void {
    try h.init();
    _ = try h.eval(
        \\wm geometry . 400x200
        \\listbox .a; listbox .b
        \\for {set i 0} {$i < 100} {incr i} {.a insert end a$i; .b insert end b$i}
        \\place .a -x 0 -y 0 -width 200 -height 200; place .b -x 200 -y 0 -width 200 -height 200
        \\update
    );
}

test "gesture: two fingers on two views scroll both, and neither is a tap" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 100, 150);
    h.head.touch(h.win, 2, .began, 300, 150);
    for (1..11) |i| {
        h.head.now_us += 16_000;
        const y = 150 - 10 * @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 100, y);
        h.head.touch(h.win, 2, .moved, 300, y);
    }
    // Held still before the lift: no glide.
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .moved, 100, 50);
    h.head.touch(h.win, 2, .moved, 300, 50);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 300, 50);
    h.head.touch(h.win, 1, .ended, 100, 50);
    try h.update();
    const a = try top(&h, ".a");
    const b = try top(&h, ".b");
    try t.expect(a > 0.03 and a < 0.1);
    try t.expectEqual(a, b);
    try t.expectEqualStrings("", try h.eval(".a curselection"));
    try t.expectEqualStrings("", try h.eval(".b curselection"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    for (&h.app.dispatch.sides) |*sd| try t.expectEqual(.none, sd.mode);
}

test "gesture: a second finger that only touches the other view moves and selects nothing" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 100, 150);
    h.head.touch(h.win, 2, .began, 300, 150);
    h.head.now_us += 100_000;
    h.head.touch(h.win, 2, .ended, 300, 150);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 100, 150);
    try h.update();
    try t.expectEqual(@as(f64, 0), try top(&h, ".b"));
    try t.expectEqualStrings("", try h.eval(".b curselection"));
    // The first finger did not move: it is a tap.
    try t.expectEqualStrings(try h.eval(".a nearest 150"), try h.eval(".a curselection"));
}

test "gesture: two fingers on one view scroll it as one finger does" {
    var h: Harness = undefined;
    try list(&h, false);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 60, 150);
    h.head.touch(h.win, 2, .began, 140, 150);
    for (1..11) |i| {
        h.head.now_us += 16_000;
        const y = 150 - 10 * @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 60, y);
        h.head.touch(h.win, 2, .moved, 140, y);
    }
    try h.update();
    const both = try top(&h, ".lb");
    try t.expect(both > 0.03 and both < 0.1);
    // The first finger lifts: the view stays, with no glide and no jump,
    // and the finger that is left moves it on from there.
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .moved, 60, 50);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 60, 50);
    try h.update();
    try t.expectEqual(both, try top(&h, ".lb"));
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 2, .moved, 140, 50 - 8 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .moved, 140, 10);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 140, 10);
    try h.update();
    const after = try top(&h, ".lb");
    try t.expect(after > both + 0.01 and after < both + 0.05);
    try t.expectEqualStrings("", try h.eval(".lb curselection"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
}

test "gesture: the finger that is left after a pinch scrolls the view again" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\canvas .c -scrollregion {0 0 300 3000} -highlightthickness 0 -yscrollincrement 1
        \\place .c -x 0 -y 0 -width 300 -height 300
        \\bind .c <<PinchEnded>> {lappend log ended}
        \\update
    );
    // The second finger lifts, and the first one goes on.
    h.head.touch(h.win, 1, .began, 100, 200);
    h.head.touch(h.win, 2, .began, 200, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .moved, 240, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .ended, 240, 200);
    try h.update();
    try t.expectEqualStrings("ended", try h.eval("set log"));
    try t.expectEqualStrings("0", try h.eval("expr {int([.c canvasy 0])}"));
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 1, .moved, 100, 200 - 20 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .moved, 100, 100);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 100, 100);
    try h.update();
    try t.expectEqualStrings("100", try h.eval("expr {int([.c canvasy 0])}"));
    // The first finger lifts, and the second one goes on.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 3, .began, 100, 200);
    h.head.touch(h.win, 4, .began, 200, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 4, .moved, 240, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 3, .ended, 100, 200);
    try h.update();
    try t.expectEqualStrings("ended ended", try h.eval("set log"));
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 4, .moved, 240, 200 - 10 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 4, .moved, 240, 150);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 4, .ended, 240, 150);
    try h.update();
    try t.expectEqualStrings("150", try h.eval("expr {int([.c canvasy 0])}"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
}

test "gesture: both fingers of a pinch lift while the script of its end waits, and the next finger scrolls" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The script of the end calls `update`, as an app does that draws the
    // result of a zoom. The lift of the second finger arrives in that time.
    _ = try h.eval(
        \\wm geometry . 300x300
        \\set log {}
        \\canvas .c -scrollregion {0 0 300 3000} -highlightthickness 0 -yscrollincrement 1
        \\place .c -x 0 -y 0 -width 300 -height 300
        \\bind .c <<PinchEnded>> {lappend log ended; update}
        \\update
    );
    h.head.touch(h.win, 1, .began, 100, 200);
    h.head.touch(h.win, 2, .began, 200, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .moved, 240, 200);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .ended, 100, 200);
    h.head.touch(h.win, 2, .ended, 240, 200);
    try h.update();
    try t.expectEqualStrings("ended", try h.eval("set log"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    // A new finger moves the view. Before, the view stayed with finger 2,
    // which was gone, and no touch arrived.
    h.head.now_us += 1_000_000;
    h.head.touch(h.win, 5, .began, 100, 200);
    for (1..6) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 5, .moved, 100, 200 - 20 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 5, .moved, 100, 100);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 5, .ended, 100, 100);
    try h.update();
    try t.expectEqualStrings("100", try h.eval("expr {int([.c canvasy 0])}"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
}

test "gesture: a view that is deleted under a second finger leaves no finger behind" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 100, 150);
    h.head.touch(h.win, 2, .began, 300, 150);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .moved, 300, 100);
    _ = try h.eval("destroy .b; update");
    h.head.now_us += 16_000;
    h.head.touch(h.win, 2, .moved, 300, 50);
    h.head.touch(h.win, 2, .ended, 300, 50);
    h.head.touch(h.win, 1, .ended, 100, 150);
    try h.update();
    for (&h.app.dispatch.sides) |*sd| try t.expectEqual(.none, sd.mode);
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
}

test "gesture: a fast lift of the first of two fingers on one view gives no glide" {
    var h: Harness = undefined;
    try list(&h, true);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 60, 180);
    h.head.touch(h.win, 2, .began, 140, 180);
    for (1..5) |i| {
        h.head.now_us += 16_000;
        const y = 180 - 30 * @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 60, y);
        h.head.touch(h.win, 2, .moved, 140, y);
    }
    try h.update();
    const at = try top(&h, ".lb");
    try t.expect(at > 0.03);
    // The first finger lifts at once, and the second one stays where it is.
    h.head.touch(h.win, 1, .ended, 60, 60);
    try h.update();
    h.head.now_us += 500_000;
    try h.update();
    try t.expectEqual(at, try top(&h, ".lb"));
    h.head.touch(h.win, 2, .ended, 140, 60);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".lb curselection"));
}

test "gesture: the second of two fingers drags while the first one is still, and the view scrolls with no tap" {
    // The first finger lifts first, and then the second one lifts first.
    for ([2]bool{ true, false }) |first_up| {
        var h: Harness = undefined;
        try list(&h, false);
        defer h.deinit();
        h.head.touch(h.win, 1, .began, 60, 150);
        h.head.touch(h.win, 2, .began, 140, 180);
        for (1..9) |i| {
            h.head.now_us += 16_000;
            h.head.touch(h.win, 2, .moved, 140, 180 - 15 * @as(f32, @floatFromInt(i)));
        }
        h.head.now_us += 300_000;
        h.head.touch(h.win, 2, .moved, 140, 60);
        h.head.now_us += 300_000;
        if (first_up) {
            h.head.touch(h.win, 1, .ended, 60, 150);
            h.head.touch(h.win, 2, .ended, 140, 60);
        } else {
            h.head.touch(h.win, 2, .ended, 140, 60);
            h.head.touch(h.win, 1, .ended, 60, 150);
        }
        try h.update();
        const f = try top(&h, ".lb");
        try t.expect(f > 0.03 and f < 0.1);
        try t.expectEqualStrings("", try h.eval(".lb curselection"));
        try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    }
}

test "gesture: the finger that is left moves the view of the first finger, also from over another view" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    h.head.touch(h.win, 1, .began, 60, 180);
    h.head.touch(h.win, 2, .began, 140, 160);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, 60, 150);
    h.head.now_us += 16_000;
    h.head.touch(h.win, 1, .moved, 60, 120);
    // The second finger goes over the list .b, and the first one lifts.
    h.head.touch(h.win, 2, .moved, 201, 160);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 60, 120);
    try h.update();
    const a = try top(&h, ".a");
    for (1..9) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 2, .moved, 201, 160 - 10 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .moved, 201, 80);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 201, 80);
    try h.update();
    try t.expectEqual(@as(f64, 0), try top(&h, ".b"));
    try t.expect(try top(&h, ".a") > a + 0.02);
}

test "gesture: a touch on a view that another finger drags selects nothing" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    // One finger on each list. Both drag, and the one on .a lifts.
    h.head.touch(h.win, 1, .began, 100, 180);
    h.head.touch(h.win, 2, .began, 300, 180);
    for (1..5) |i| {
        h.head.now_us += 16_000;
        const y = 180 - 10 * @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 100, y);
        h.head.touch(h.win, 2, .moved, 300, y);
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .moved, 100, 140);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 1, .ended, 100, 140);
    try h.update();
    // A third finger touches .b, which the second finger still drags.
    h.head.touch(h.win, 3, .began, 300, 60);
    h.head.now_us += 50_000;
    h.head.touch(h.win, 3, .ended, 300, 60);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".b curselection"));
    // The second finger goes on, and its lift ends all.
    const b = try top(&h, ".b");
    for (1..5) |i| {
        h.head.now_us += 16_000;
        h.head.touch(h.win, 2, .moved, 300, 140 - 10 * @as(f32, @floatFromInt(i)));
    }
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .moved, 300, 100);
    h.head.now_us += 300_000;
    h.head.touch(h.win, 2, .ended, 300, 100);
    try h.update();
    try t.expect(try top(&h, ".b") > b);
    try t.expectEqualStrings("", try h.eval(".b curselection"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    for (&h.app.dispatch.sides) |*sd| try t.expectEqual(.none, sd.mode);
}

test "gesture: a third finger on a view that a second finger moves gets nothing" {
    var h: Harness = undefined;
    try twoLists(&h);
    defer h.deinit();
    // Finger 1 on .a, fingers 2 and 3 on .b. Finger 3 moves twice as far.
    h.head.touch(h.win, 1, .began, 100, 180);
    h.head.touch(h.win, 2, .began, 260, 180);
    h.head.touch(h.win, 3, .began, 340, 180);
    for (1..11) |i| {
        h.head.now_us += 16_000;
        const d = @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 100, 180 - 4 * d);
        h.head.touch(h.win, 2, .moved, 260, 180 - 4 * d);
        try h.update();
        const after2 = try top(&h, ".b");
        h.head.touch(h.win, 3, .moved, 340, 180 - 12 * d);
        try h.update();
        try t.expectEqual(after2, try top(&h, ".b"));
    }
    try t.expectEqual(try top(&h, ".a"), try top(&h, ".b"));
    h.head.now_us += 600_000;
    for ([_]u32{ 3, 2, 1 }) |id| h.head.touch(h.win, id, .ended, 100, 100);
    try h.update();
    try t.expectEqualStrings("", try h.eval(".b curselection"));
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    for (&h.app.dispatch.sides) |*sd| try t.expectEqual(.none, sd.mode);
}

test "gesture: a finger on a view inside of a view that another finger moves does not move that one too" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // A page that scrolls down, and in it a text that scrolls only across.
    _ = try h.eval(
        \\wm geometry . 300x300
        \\canvas .c -scrollregion {0 0 300 3000} -highlightthickness 0 -yscrollincrement 1
        \\place .c -x 0 -y 0 -width 300 -height 300
        \\text .c.t -wrap none -height 2 -width 10
        \\.c.t insert end [string repeat {a wide row of a table } 20]
        \\.c create window 20 150 -window .c.t -anchor nw -width 200 -height 60
        \\update
    );
    h.head.touch(h.win, 1, .began, 280, 280);
    h.head.touch(h.win, 2, .began, 100, 190);
    for (1..11) |i| {
        h.head.now_us += 16_000;
        const d = @as(f32, @floatFromInt(i));
        h.head.touch(h.win, 1, .moved, 280, 280 - 10 * d);
        try h.update();
        const after1 = try h.eval("expr {int([.c canvasy 0])}");
        var buf: [16]u8 = undefined;
        const want = try std.fmt.bufPrint(&buf, "{s}", .{after1});
        h.head.touch(h.win, 2, .moved, 100, 190 - 4 * d);
        try h.update();
        try t.expectEqualStrings(want, try h.eval("expr {int([.c canvasy 0])}"));
    }
    try t.expectEqualStrings("100", try h.eval("expr {int([.c canvasy 0])}"));
    h.head.now_us += 600_000;
    h.head.touch(h.win, 2, .ended, 100, 150);
    h.head.touch(h.win, 1, .ended, 280, 180);
    try h.update();
    try t.expectEqual(.none, h.app.dispatch.gesture.mode);
    for (&h.app.dispatch.sides) |*sd| try t.expectEqual(.none, sd.mode);
}
