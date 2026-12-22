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
    const l = titlebar.Layout.of(400, barH(&h), .{});
    // A drag of the title starts a move after 8 pixels, and the widgets do not see it.
    _ = try h.eval("set got {}; bind . <ButtonPress> {lappend got %W}");
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, 208, 15);
    try h.update();
    try t.expect(lastAction(&h) == null);
    h.head.pointerMove(h.win, 209, 15);
    try h.update();
    try t.expectEqual(plat.WindowAction.move, lastAction(&h).?);
    h.head.pointerButton(h.win, 1, false);
    // A press after a move is the first press of a double click.
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(@as(usize, 1), h.head.actions.items.len);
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
    const l = titlebar.Layout.of(400, barH(&h), .{});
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
    const l = titlebar.Layout.of(400, bh, .{});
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
    // A drag of the empty part of the bar moves the window.
    h.head.advance(1000);
    h.head.pointerMove(h.win, 200, 5);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, 220, 5);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction.move, lastAction(&h).?);
    // destroy gives the bar back: the title row is as before.
    _ = try h.eval("destroy .titlebar; update");
    try t.expectEqual(bh0, barH(&h));
}

// ztk#1030: the compositor tells its capabilities.
test "titlebar: a button that the compositor does not support does not show" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const l = titlebar.Layout.of(400, barH(&h), .{});
    const min = l.buttons[@backingInt(titlebar.Button.minimize)].?;
    const max = l.buttons[@backingInt(titlebar.Button.maximize)].?;
    h.head.decor.caps = .{ .menu = false, .maximize = false, .fullscreen = false, .minimize = false };
    try h.update();
    const n = h.head.actions.items.len;
    // A press at the place of each button is on the title.
    for ([_]geom.Rect{ min, max }) |r| {
        h.head.advance(1000);
        h.head.click(h.win, @floatFromInt(r.x + 4), @floatFromInt(r.y + 4));
        try h.update();
        for (h.head.actions.items[n..]) |a| try t.expectEqual(plat.WindowAction.move, a);
    }
    const n2 = h.head.actions.items.len;
    // Button 3 sends no request, and a double click does not maximize.
    h.head.pointerButton(h.win, 3, true);
    h.head.pointerButton(h.win, 3, false);
    try h.update();
    try t.expectEqual(n2, h.head.actions.items.len);
    h.head.advance(1000);
    h.head.click(h.win, 100, 15);
    h.head.click(h.win, 100, 15);
    try h.update();
    for (h.head.actions.items[n2..]) |a| try t.expectEqual(plat.WindowAction.move, a);
}

// ztk#1030: a suspended window lays out and does not paint.
test "titlebar: a suspended window paints at its next frame" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const n = h.app.frames;
    h.head.decor.suspended = true;
    _ = try h.eval(".f configure -background red; place .f -x 30; update");
    try t.expectEqual(n, h.app.frames);
    try t.expectEqualStrings("30", try h.eval("winfo x .f"));
    try t.expect(h.app.root.?.dirty.paint);
    // A picture of the window paints it.
    _ = try h.eval("ztk::snapshot .");
    try t.expect(h.app.frames > n);
    const n2 = h.app.frames;
    _ = try h.eval(".f configure -background blue; update");
    try t.expectEqual(n2, h.app.frames);
    h.head.decor.suspended = false;
    _ = try h.eval("update");
    try t.expectEqual(n2 + 1, h.app.frames);
    try t.expect(!h.app.root.?.dirty.paint);
}

// ztk#1031: the limits of the window have the row of the title bar.
test "titlebar: the size limits have the height of the bar" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const bh = barH(&h);
    try t.expectEqual(geom.Size{}, h.head.maxSize(h.win));
    _ = try h.eval("wm minsize . 300 200; wm maxsize . 600 450; update");
    try t.expectEqual(geom.Size{ .w = 300, .h = 200 + bh }, h.head.minSize(h.win));
    try t.expectEqual(geom.Size{ .w = 600, .h = 450 + bh }, h.head.maxSize(h.win));
    // A window with a fixed height keeps the limits of its width.
    _ = try h.eval("wm resizable . 1 0; update");
    try t.expectEqual(geom.Size{ .w = 300, .h = 300 + bh }, h.head.minSize(h.win));
    try t.expectEqual(geom.Size{ .w = 600, .h = 300 + bh }, h.head.maxSize(h.win));
    // With both fixed, the limits follow a size of the script.
    _ = try h.eval("wm resizable . 0 0; update; wm geometry . 500x320; update");
    try t.expectEqual(geom.Size{ .w = 500, .h = 320 + bh }, h.head.minSize(h.win));
    try t.expectEqual(geom.Size{ .w = 500, .h = 320 + bh }, h.head.maxSize(h.win));
    // The size of a maximized window is no limit.
    h.head.decor.maximized = true;
    h.head.resize(h.win, .{ .w = 900, .h = 700 });
    try h.update();
    try t.expectEqual(geom.Size{ .w = 500, .h = 320 + bh }, h.head.maxSize(h.win));
    h.head.decor.maximized = false;
    h.head.resize(h.win, .{ .w = 500, .h = 320 + bh });
    _ = try h.eval("update; wm resizable . 1 1; update");
    try t.expectEqual(geom.Size{ .w = 300, .h = 200 + bh }, h.head.minSize(h.win));
    try t.expectEqual(geom.Size{ .w = 600, .h = 450 + bh }, h.head.maxSize(h.win));
    // With a frame of the compositor, the limits are those of the script.
    h.head.decor = .{};
    try h.update();
    try t.expectEqual(geom.Size{ .w = 300, .h = 200 }, h.head.minSize(h.win));
}

// ztk#1033: the settings of the desktop for the title bar.
test "titlebar: the buttons go to the sides that the desktop sets" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const portal_layout: plat.ButtonLayout = .{ .left = .{ .close, null, null }, .right = .{ .minimize, null, null } };
    const l = titlebar.Layout.of(400, 36, .{ .places = portal_layout });
    const std_l = titlebar.Layout.of(400, 36, .{});
    // The close button is at the left, as far from the edge as it was at the right.
    const close = l.buttons[@backingInt(titlebar.Button.close)].?;
    try t.expectEqual(@as(i32, 6), close.x);
    try t.expectEqual(std_l.buttons[@backingInt(titlebar.Button.close)].?, l.buttons[@backingInt(titlebar.Button.minimize)].?);
    try t.expect(l.buttons[@backingInt(titlebar.Button.maximize)] == null);
    try t.expectEqual(@as(i32, 400), l.title.x * 2 + l.title.w);
    // A bar with no button has the title in its full width.
    const none = titlebar.Layout.of(400, 36, .{ .places = .{ .right = .{ null, null, null } } });
    try t.expectEqual(@as(i32, 0), none.left + none.right);
    try t.expect(none.title.w > l.title.w);
    // A change of the setting shows at the next frame, and the click works there.
    _ = try h.eval("set closed 0; wm protocol . WM_DELETE_WINDOW {set closed 1}");
    const n = h.app.frames;
    h.head.titlebar_prefs.layout = portal_layout;
    h.app.requestFrame();
    try h.update();
    try t.expect(h.app.frames > n);
    h.head.click(h.win, 18, @floatFromInt(@divTrunc(barH(&h), 2)));
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set closed"));
    // The widgets of ztk::titlebar start after the buttons at the left.
    _ = try h.eval("set tb [ztk::titlebar .]; pack [label $tb.l -text A]; update");
    try t.expect(try std.fmt.parseInt(i32, try h.eval("winfo x .titlebar"), 10) >= close.x + close.w);
}

test "titlebar: the clicks on the title follow the settings of the desktop" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    h.head.titlebar_prefs = .{ .double = .minimize, .middle = .maximize, .right = .none, .double_ms = 100 };
    h.head.pointerMove(h.win, 200, 15);
    const press = struct {
        fn f(x: *Harness, b: u8) !void {
            x.head.pointerButton(x.win, b, true);
            x.head.pointerButton(x.win, b, false);
            try x.update();
        }
    }.f;
    try press(&h, 1);
    h.head.advance(150);
    try press(&h, 1);
    try t.expectEqual(@as(usize, 0), h.head.actions.items.len);
    h.head.advance(50);
    try press(&h, 1);
    try t.expectEqual(plat.WindowAction.minimize, lastAction(&h).?);
    try press(&h, 2);
    try t.expectEqual(plat.WindowAction.maximize, lastAction(&h).?);
    const n = h.head.actions.items.len;
    try press(&h, 3);
    try t.expectEqual(n, h.head.actions.items.len);
}

test "titlebar: a long title ends with an ellipsis" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { :root::titlebar { background-color: #123456; } }
        \\wm title . [string repeat W 200]
        \\update
    );
    const bh = barH(&h);
    const box = titlebar.Layout.of(400, bh, .{}).title;
    const img = h.head.image(h.win).?;
    const ink = struct {
        fn f(x: anytype, x0: i32, x1: i32, y0: i32, y1: i32) bool {
            var y = y0;
            while (y < y1) : (y += 1) {
                var at = x0;
                while (at < x1) : (at += 1) {
                    const i = (@as(usize, @intCast(y)) * x.width + @as(usize, @intCast(at))) * 4;
                    if (!std.mem.eql(u8, x.pixels[i..][0..3], &.{ 0x12, 0x34, 0x56 })) return true;
                }
            }
            return false;
        }
    }.f;
    // The start of the box has the top of a W. The end has only the dots
    // of the ellipsis, on the base line.
    const mid = @divTrunc(bh, 2);
    try t.expect(ink(img, box.x, box.x + 12, mid - 4, mid));
    try t.expect(!ink(img, box.x + box.w - 6, box.x + box.w, 1, mid));
    try t.expect(ink(img, box.x + box.w - 30, box.x + box.w, mid, bh - 1));
}

test "titlebar: a material of ztk::titlebar leaves the drawn buttons" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    h.head.titlebar_prefs.layout = .{ .left = .{ .close, null, null }, .right = .{ .minimize, null, null } };
    _ = try h.eval(
        \\ztk::style add { :root::titlebar { background-color: #123456; } Titlebar { backdrop: titlebar; } }
        \\pack [label [ztk::titlebar .].l -text A]
        \\update
    );
    const img = h.head.image(h.win).?;
    // Beside the button at each side, the bar has its own color.
    for ([_]usize{ 2, img.width - 3 }) |x| {
        const at = (4 * @as(usize, img.width) + x) * 4;
        try t.expectEqualSlices(u8, &.{ 0x12, 0x34, 0x56 }, img.pixels[at..][0..3]);
    }
}
