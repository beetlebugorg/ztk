//! Tests of the gestures of the first finger of a phone (`gesture.zig`):
//! a drag scrolls a listbox, a text, a treeview, and a canvas with a
//! scroll region, with no selection; a tap is a click; a lift with speed
//! glides on, and a touch stops the glide; a long press starts the drag
//! of a mouse; a drag keeps its meaning on a scrollbar, on a canvas with
//! no scroll region, and on a canvas item with a binding.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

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
