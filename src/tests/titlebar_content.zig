//! Tests of the widgets in the title bar (`titlebar_content.zig`) on the
//! headless backend, which has a title bar 28 high with 78 at the left
//! for the window buttons, as macOS: the bar exists, its children get
//! their boxes inside it, the content goes below it, the backend gets the
//! boxes of the children as the holes of the area that moves the window,
//! and destroy gives the bar back.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn int(h: *Harness, script: []const u8) !i32 {
    return std.fmt.parseInt(i32, try h.eval(script), 10);
}

test "titlebar content: the children of the bar are in the title bar, and the rest of it moves the window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . 500x300
        \\set tb [ztk::titlebar .]
        \\ttk::checkbutton $tb.sw -text Sync
        \\ttk::label $tb.l -text Inbox
        \\ttk::button $tb.b -text New
        \\pack $tb.sw $tb.l -side left -padx 6
        \\pack $tb.b -side right -padx 6
        \\frame .body -width 100 -height 40
        \\pack .body -fill both -expand 1
        \\update
    );
    // The same bar at each call, with the manager "titlebar".
    try t.expectEqualStrings(".titlebar", try h.eval("set tb"));
    try t.expectEqualStrings(".titlebar", try h.eval("ztk::titlebar ."));
    try t.expectEqualStrings("titlebar", try h.eval("winfo manager .titlebar"));
    // The bar starts after the window buttons, spans the rest of the top
    // row, and has the height of the system, or of its content when that
    // is taller.
    try t.expectEqual(@as(i32, 78), try int(&h, "winfo x .titlebar"));
    try t.expectEqual(@as(i32, 0), try int(&h, "winfo y .titlebar"));
    try t.expectEqual(@as(i32, 500 - 78), try int(&h, "winfo width .titlebar"));
    const bar_h = try int(&h, "winfo height .titlebar");
    try t.expect(bar_h >= 28);
    try t.expect(bar_h >= try int(&h, "winfo reqheight .titlebar"));
    // Each child is inside the bar; the content goes below it.
    for ([_][]const u8{ ".titlebar.sw", ".titlebar.l", ".titlebar.b" }) |c| {
        var buf: [160]u8 = undefined;
        const s = try h.eval(try std.fmt.bufPrint(&buf, "list [winfo x {s}] [winfo y {s}] [winfo width {s}] [winfo height {s}]", .{ c, c, c, c }));
        var it = std.mem.tokenizeScalar(u8, s, ' ');
        const x = try std.fmt.parseInt(i32, it.next().?, 10);
        const y = try std.fmt.parseInt(i32, it.next().?, 10);
        const w = try std.fmt.parseInt(i32, it.next().?, 10);
        const ht = try std.fmt.parseInt(i32, it.next().?, 10);
        try t.expect(x >= 0 and y >= 0 and x + w <= 500 - 78 and y + ht <= bar_h);
    }
    try t.expectEqual(bar_h, try int(&h, "winfo y .body"));
    // The backend has the boxes of the three children, in the window: the
    // area that moves the window is the bar less those boxes.
    try t.expectEqual(@as(usize, 3), h.head.tb_holes.items.len);
    for (h.head.tb_holes.items) |r| {
        try t.expect(!h.head.dragsAt(r.x + 1, r.y + 1));
        try t.expect(r.x >= 78);
    }
    const sw = h.head.tb_holes.items[0];
    try t.expect(h.head.dragsAt(sw.x + sw.w + 2, 2));
    try t.expect(h.head.dragsAt(400, @divTrunc(bar_h, 2)));
    try t.expect(!h.head.dragsAt(400, bar_h + 1));
    // A taller child makes the bar taller, and the content moves down.
    _ = try h.eval("$tb.b configure -padding 20; update");
    const tall = try int(&h, "winfo height .titlebar");
    try t.expect(tall > bar_h);
    try t.expectEqual(tall, try int(&h, "winfo y .body"));
    // No new call when nothing changed.
    const calls = h.head.tb_calls;
    _ = try h.eval("update");
    try t.expectEqual(calls, h.head.tb_calls);
    // Destroy gives the bar back to the system.
    _ = try h.eval("destroy .titlebar; update");
    try t.expect(h.head.tb_height < 0);
    try t.expectEqual(@as(i32, 0), try int(&h, "winfo y .body"));
    try t.expect(!h.head.dragsAt(400, 2));
}

test "titlebar content: errors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f");
    try t.expectEqualStrings("\".f\" is not a toplevel", try h.evalError("ztk::titlebar .f"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::titlebar .nope"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::titlebar window\"", try h.evalError("ztk::titlebar"));
    // A widget of the script named titlebar stays.
    _ = try h.eval("frame .titlebar");
    try t.expectEqualStrings(".titlebar2", try h.eval("ztk::titlebar ."));
}

test "titlebar content: with no window buttons, as on the web, the bar is the full top row" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.tb_left = 0;
    _ = try h.eval(
        \\wm geometry . 500x300
        \\set tb [ztk::titlebar .]
        \\label $tb.l -text Tabs
        \\pack $tb.l -side left
        \\update
    );
    try t.expectEqual(@as(i32, 0), try int(&h, "winfo x .titlebar"));
    try t.expectEqual(@as(i32, 500), try int(&h, "winfo width .titlebar"));
}
