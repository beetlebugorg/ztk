//! Tests of the title bar that the core draws (`titlebar.zig`) on the
//! headless backend: the content below the bar, the menu bar below the
//! bar, the requests of a press on each part, the close button, the
//! cursor of an edge, and the pixels of the bar.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const titlebar = @import("../titlebar.zig");
const plat = @import("../platform/platform.zig");
const geom = @import("../base/geom.zig");
const t = std.testing;

fn start(h: *Harness) !void {
    try h.init();
    h.head.decor = .{ .client = true };
    _ = try h.eval(
        \\wm geometry . 400x300
        \\frame .f -width 100 -height 50
        \\place .f -x 0 -y 0
        \\update
    );
}

fn barH(h: *Harness) i32 {
    return titlebar.height(h.app.root.?);
}

fn lastAction(h: *Harness) ?plat.WindowAction {
    const a = h.head.actions.items;
    return if (a.len == 0) null else a[a.len - 1];
}

test "titlebar: the content goes below the bar, and the bar goes with the decorations" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const bh = barH(&h);
    try t.expect(bh >= 30);
    var buf: [16]u8 = undefined;
    try t.expectEqualStrings(try std.fmt.bufPrint(&buf, "{d}", .{bh}), try h.eval("winfo y .f"));
    // The bar is outside the size of `wm geometry`.
    try t.expectEqualStrings("400x300+0+0", try h.eval("wm geometry ."));
    try t.expectEqualStrings(try std.fmt.bufPrint(&buf, "{d}", .{300 + bh}), try h.eval("winfo height ."));
    // A full screen window, a window with override-redirect, and a window
    // with a frame of the system have no bar.
    h.head.decor.fullscreen = true;
    try h.update();
    try t.expectEqualStrings("0", try h.eval("winfo y .f"));
    h.head.decor.fullscreen = false;
    try h.update();
    try t.expect(!std.mem.eql(u8, "0", try h.eval("winfo y .f")));
    _ = try h.eval("wm overrideredirect . 1; update");
    try t.expectEqualStrings("0", try h.eval("winfo y .f"));
    _ = try h.eval("wm overrideredirect . 0; update");
    h.head.decor = .{};
    try h.update();
    try t.expectEqualStrings("0", try h.eval("winfo y .f"));
    try t.expectEqualStrings("300", try h.eval("winfo height ."));
}

test "titlebar: a drawn menu bar goes below the title bar" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval(
        \\menu .m
        \\.m add cascade -label File -menu .m.f
        \\menu .m.f
        \\.m.f add command -label Quit
        \\. configure -menu .m
        \\update
    );
    const bh = barH(&h);
    const md = @import("../widgets/menudraw.zig");
    const bar = h.app.find(".m").?;
    try t.expect(md.barAt(h.app.root.?, 10, bh + 2) == bar);
    try t.expect(md.barAt(h.app.root.?, 10, bh - 2) == null);
    try t.expectEqual(bh, md.barEntryRect(bar, 0).y);
    try t.expectEqual(bh + md.barHeight(bar), try std.fmt.parseInt(i32, try h.eval("winfo y .f"), 10));
}

test "titlebar: a press on each part sends its request" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const l = titlebar.Layout.of(400, barH(&h), true, .{}, .parse(titlebar.default_layout));
    // A press on the title starts a move, and the widgets do not see it.
    _ = try h.eval("set got {}; bind . <ButtonPress> {lappend got %W}");
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    // The move starts after a drag of 8 pixels.
    try t.expectEqual(@as(?plat.WindowAction, null), lastAction(&h));
    h.head.pointerMove(h.win, 204, 15);
    try h.update();
    try t.expectEqual(@as(?plat.WindowAction, null), lastAction(&h));
    h.head.pointerMove(h.win, 210, 15);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    h.head.pointerMove(h.win, 200, 15);
    try h.update();
    try t.expectEqual(plat.WindowAction.move, lastAction(&h).?);
    try t.expectEqualStrings("", try h.eval("set got"));
    // A second press in a short time toggles the maximized state.
    h.head.advance(100);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction.maximize, lastAction(&h).?);
    h.head.decor.maximized = true;
    h.head.advance(1000);
    h.head.pointerButton(h.win, 1, true);
    h.head.advance(100);
    h.head.pointerButton(h.win, 1, false);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    try t.expectEqual(plat.WindowAction.unmaximize, lastAction(&h).?);
    h.head.decor.maximized = false;
    h.head.pointerButton(h.win, 1, false);
    h.head.advance(1000);
    // Button 3 shows the window menu at the pointer.
    h.head.pointerButton(h.win, 3, true);
    h.head.pointerButton(h.win, 3, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .menu = .{ .x = 200, .y = 15 } }, lastAction(&h).?);
    // The buttons act at the release.
    const min = l.buttons[@backingInt(titlebar.Button.minimize)].?;
    const n = h.head.actions.items.len;
    h.head.pointerMove(h.win, @floatFromInt(min.x + 4), @floatFromInt(min.y + 4));
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    try t.expectEqual(n, h.head.actions.items.len);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction.minimize, lastAction(&h).?);
    const max = l.buttons[@backingInt(titlebar.Button.maximize)].?;
    h.head.click(h.win, @floatFromInt(max.x + 4), @floatFromInt(max.y + 4));
    try h.update();
    try t.expectEqual(plat.WindowAction.maximize, lastAction(&h).?);
    // A release off the button sends no request.
    const m2 = h.head.actions.items.len;
    h.head.pointerMove(h.win, @floatFromInt(min.x + 4), @floatFromInt(min.y + 4));
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(m2, h.head.actions.items.len);
    // A press on an edge starts a resize of that edge, with its cursor.
    h.head.pointerMove(h.win, 398, 150);
    try h.update();
    try t.expectEqual(plat.Cursor.ew_resize, h.head.cursor.?);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .resize = .{ .right = true } }, lastAction(&h).?);
    h.head.pointerMove(h.win, 1, @floatFromInt(300 + barH(&h) - 2));
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .resize = .{ .bottom = true, .left = true } }, lastAction(&h).?);
    // The content gets its pointer again, with its cursor.
    h.head.pointerMove(h.win, 200, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.Cursor.default, h.head.cursor.?);
    try t.expectEqualStrings(".", try h.eval("set got"));
    // A maximized window and a window with `wm resizable . 0 0` have no edges.
    h.head.decor.maximized = true;
    const m3 = h.head.actions.items.len;
    h.head.pointerMove(h.win, 398, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(m3, h.head.actions.items.len);
    try t.expectEqualStrings(". .", try h.eval("set got"));
}

test "titlebar: the close button runs WM_DELETE_WINDOW" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval("set closed 0; wm protocol . WM_DELETE_WINDOW {set closed 1}");
    const l = titlebar.Layout.of(400, barH(&h), true, .{}, .parse(titlebar.default_layout));
    const close = l.buttons[@backingInt(titlebar.Button.close)].?;
    h.head.click(h.win, @floatFromInt(close.x + 12), @floatFromInt(close.y + 12));
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set closed"));
}

test "titlebar: the bar paints with its style" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { :root::titlebar { background-color: #123456; } }
        \\wm title . "A title"
        \\update
    );
    const img = h.head.image(h.win).?;
    const at = (5 * @as(usize, img.width) + 30) * 4;
    try t.expectEqualSlices(u8, &.{ 0x12, 0x34, 0x56 }, img.pixels[at..][0..3]);
    // The title text has pixels of another color in the middle of the bar.
    var other = false;
    const bh: usize = @intCast(barH(&h));
    var y: usize = 0;
    while (y < bh) : (y += 1) {
        var x: usize = 150;
        while (x < 250) : (x += 1) {
            const p = img.pixels[(y * img.width + x) * 4 ..][0..3];
            if (!std.mem.eql(u8, p, &.{ 0x12, 0x34, 0x56 })) other = true;
        }
    }
    try t.expect(other);
}

// ztk#1096: wm iconify and wm state iconic ask the backend to minimize
// the window. A backend with no icons keeps the state for `wm state`.
test "titlebar: wm iconify and wm state iconic ask to minimize the window" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const n0 = h.head.actions.items.len;
    _ = try h.eval("wm iconify .");
    try t.expectEqual(n0 + 1, h.head.actions.items.len);
    try t.expectEqual(plat.WindowAction.minimize, lastAction(&h).?);
    try t.expectEqualStrings("iconic", try h.eval("wm state ."));
    try t.expectEqualStrings("0", try h.eval("winfo ismapped ."));
    _ = try h.eval("wm deiconify .");
    try t.expectEqualStrings("normal", try h.eval("wm state ."));
    try t.expectEqual(n0 + 1, h.head.actions.items.len);
    _ = try h.eval("wm state . iconic");
    try t.expectEqual(n0 + 2, h.head.actions.items.len);
    try t.expectEqual(plat.WindowAction.minimize, lastAction(&h).?);
}

test "titlebar: widgets of ztk::titlebar go in the drawn bar" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const bh0 = barH(&h);
    _ = try h.eval(
        \\set tb [ztk::titlebar .]
        \\button $tb.b -text Go -command {set ran 1}
        \\pack $tb.b -side left -padx 8
        \\set got {}
        \\update
    );
    // The bar is the row of the drawn title bar: no second row, and the
    // buttons of the window stay clear.
    try t.expectEqualStrings("0", try h.eval("winfo y .titlebar"));
    try t.expectEqualStrings("titlebar", try h.eval("winfo manager .titlebar"));
    const bh = barH(&h);
    try t.expect(bh >= bh0);
    var buf: [16]u8 = undefined;
    try t.expectEqualStrings(try std.fmt.bufPrint(&buf, "{d}", .{bh}), try h.eval("winfo y .f"));
    const l = titlebar.Layout.of(400, bh, true, .{}, .parse(titlebar.default_layout));
    const right = try std.fmt.parseInt(i32, try h.eval("expr {[winfo x .titlebar] + [winfo width .titlebar]}"), 10);
    try t.expect(right <= l.buttons[@backingInt(titlebar.Button.minimize)].?.x);
    // A press on the widget reaches it, and the window does not move.
    const n = h.head.actions.items.len;
    const bx = try std.fmt.parseFloat(f32, try h.eval("expr {[winfo rootx .titlebar.b] + [winfo width .titlebar.b] / 2}"));
    const by = try std.fmt.parseFloat(f32, try h.eval("expr {[winfo rooty .titlebar.b] + [winfo height .titlebar.b] / 2}"));
    h.head.pointerMove(h.win, bx, by);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(n, h.head.actions.items.len);
    try t.expectEqualStrings("1", try h.eval("set ran"));
    // A press on the empty part of the bar moves the window.
    h.head.advance(1000);
    h.head.pointerMove(h.win, 200, 5);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, 212, 5);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction.move, lastAction(&h).?);
    // destroy gives the bar back: the title row is as before.
    _ = try h.eval("destroy .titlebar; update");
    try t.expectEqual(bh0, barH(&h));
}

test "titlebar: wm minsize, wm maxsize, and wm resizable go to the backend with the bar" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const bh = barH(&h);
    _ = try h.eval("wm minsize . 300 200; wm maxsize . 800 600; update");
    const win = h.app.winOf(h.app.root.?).?;
    try t.expectEqual(@as(i32, 200 + bh), h.head.minSize(win).h);
    try t.expectEqual(@as(i32, 600 + bh), h.head.maxSize(win).h);
    try t.expectEqual(@as(i32, 800), h.head.maxSize(win).w);
    _ = try h.eval("wm resizable . 0 0; update");
    const g = h.app.root.?.geom;
    try t.expectEqual(g.w, h.head.maxSize(win).w);
    try t.expectEqual(g.h, h.head.maxSize(win).h);
    try t.expectEqual(g.h, h.head.minSize(win).h);
}

test "titlebar: a fixed window whose content shrinks gets the new size and limits" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval(
        \\wm geometry . {}
        \\place forget .f
        \\pack .f
        \\wm resizable . 0 0
        \\update
        \\.f configure -width 60 -height 30
        \\update
    );
    const win = h.app.winOf(h.app.root.?).?;
    const g = h.app.root.?.geom;
    try t.expectEqual(@as(i32, 60), g.w);
    try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.minSize(win));
    try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.maxSize(win));
    try t.expectEqual(g.w, win.size.w);
    try t.expectEqual(g.h, win.size.h);
}

test "titlebar: wm geometry on a fixed window sends the new size as the limits" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval("wm resizable . 0 0; update");
    const win = h.app.winOf(h.app.root.?).?;
    for ([_][]const u8{ "wm geometry . 500x400; update", "wm geometry . 200x150; update" }, [_]i32{ 500, 200 }) |cmd, w| {
        _ = try h.eval(cmd);
        const g = h.app.root.?.geom;
        try t.expectEqual(w, g.w);
        try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.minSize(win));
        try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.maxSize(win));
    }
}

test "titlebar: wm resizable on again gives back the limits of before" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const bh = barH(&h);
    _ = try h.eval("update");
    const win = h.app.winOf(h.app.root.?).?;
    const min0 = h.head.minSize(win);
    _ = try h.eval("wm resizable . 0 0; update");
    try t.expect(h.head.maxSize(win).w > 0);
    _ = try h.eval("wm resizable . 1 1; update");
    try t.expectEqual(geom.Size{}, h.head.maxSize(win));
    try t.expectEqual(min0, h.head.minSize(win));
    // With wm maxsize, the largest size is it plus the bar.
    _ = try h.eval("wm maxsize . 800 600; wm resizable . 0 0; update; wm resizable . 1 1; update");
    try t.expectEqual(geom.Size{ .w = 800, .h = 600 + bh }, h.head.maxSize(win));
    try t.expectEqual(min0, h.head.minSize(win));
}

test "titlebar: -width on a fixed toplevel sends the new size as the limits" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval("wm geometry . {}; wm resizable . 0 0; update; . configure -width 250 -height 180; update");
    const win = h.app.winOf(h.app.root.?).?;
    const g = h.app.root.?.geom;
    try t.expectEqual(@as(i32, 250), g.w);
    try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.minSize(win));
    try t.expectEqual(geom.Size{ .w = g.w, .h = g.h }, h.head.maxSize(win));
}
