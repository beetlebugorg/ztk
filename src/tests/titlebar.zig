//! Tests of the title bar that the core draws (`titlebar.zig`) on the
//! headless backend: the content below the bar, the menu bar below the
//! bar, the requests of a press on each part, the close button, the
//! cursor of an edge, the pixels of the bar, and the margin of the shadow.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const titlebar = @import("../titlebar.zig");
const plat = @import("../platform/platform.zig");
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
    const l = titlebar.Layout.of(400, barH(&h), true, true);
    // A drag on the title starts a move past 8 pixels, and the widgets do
    // not see it. A press and a release do not move.
    _ = try h.eval("set got {}; bind . <ButtonPress> {lappend got %W}");
    const n0 = h.head.actions.items.len;
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerMove(h.win, 205, 15);
    try h.update();
    try t.expectEqual(n0, h.head.actions.items.len);
    h.head.pointerMove(h.win, 209, 15);
    try h.update();
    try t.expectEqual(plat.WindowAction.move, lastAction(&h).?);
    h.head.pointerButton(h.win, 1, false);
    h.head.pointerMove(h.win, 200, 15);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set got"));
    h.head.advance(1000);
    const n1 = h.head.actions.items.len;
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(n1, h.head.actions.items.len);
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
    const l = titlebar.Layout.of(400, barH(&h), true, true);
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

test "titlebar: the margin has the shadow and the outer resize area" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const geom = @import("../base/geom.zig");
    h.head.decor = .{ .client = true, .margin = geom.Insets.all(24) };
    _ = try h.eval(
        \\ztk::style add { :root::frame { box-shadow: 0px 0px 12px rgba(0, 0, 0, 0.5); } }
        \\. configure -background #3366cc
        \\set got {}
        \\bind . <ButtonPress> {lappend got %W}
        \\update
    );
    const bh = barH(&h);
    // The frame has the margin on each side, and the content starts at
    // the margin and the bar.
    const img = h.head.image(h.win).?;
    try t.expectEqual(@as(u32, 400 + 48), img.width);
    try t.expectEqual(@as(u32, @intCast(300 + bh + 48)), img.height);
    const px = struct {
        fn at(i: anytype, x: usize, y: usize) []const u8 {
            return i.pixels[(y * i.width + x) * 4 ..][0..4];
        }
    }.at;
    const content = px(img, 24 + 200, @intCast(24 + bh + 100));
    try t.expectEqualSlices(u8, &.{ 0x33, 0x66, 0xcc, 0xff }, content);
    // The shadow near the edge: some alpha, but not opaque. The corner of
    // the surface is clear.
    const near = px(img, 24 + 200, 22)[3];
    try t.expect(near > 0 and near < 255);
    try t.expectEqual(@as(u8, 0), px(img, 0, 0)[3]);
    // A press in the margin, 10 pixels right of the geometry, resizes
    // the right edge. The widgets do not get it.
    h.head.pointerMove(h.win, 410, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .resize = .{ .right = true } }, lastAction(&h).?);
    // The corner zone reaches as far as the margin along the edge.
    h.head.pointerMove(h.win, 410, @floatFromInt(300 + bh - 20));
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .resize = .{ .right = true, .bottom = true } }, lastAction(&h).?);
    // With no resize, a press in the margin goes nowhere.
    _ = try h.eval("wm resizable . 0 0; update");
    const n = h.head.actions.items.len;
    h.head.pointerMove(h.win, -10, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(n, h.head.actions.items.len);
    try t.expectEqualStrings("", try h.eval("set got"));
    // A tiled edge does not resize, and the margin there is 0.
    _ = try h.eval("wm resizable . 1 1; update");
    h.head.decor = .{ .client = true, .tiled = true, .tiled_edges = .{ .right = true }, .margin = .{ .top = 24, .bottom = 24, .left = 24 } };
    try h.update();
    const n2 = h.head.actions.items.len;
    h.head.pointerMove(h.win, 398, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(n2, h.head.actions.items.len);
    h.head.pointerMove(h.win, -10, 150);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .resize = .{ .left = true } }, lastAction(&h).?);
}

test "titlebar: the preferences of the desktop set the buttons and the clicks" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const portal = @import("../platform/portal.zig");
    const bh = barH(&h);
    // button-layout 'close:': the close button at the left end, no other.
    var p: plat.TitlebarPrefs = .{};
    const lay = portal.parseButtonLayout("close:");
    p.left = lay.left;
    p.right = lay.right;
    p.middle_click = .minimize;
    p.right_click = .none;
    p.double_click = .menu;
    h.head.titlebar_prefs = p;
    _ = try h.eval("update");
    const l = titlebar.Layout.ofPrefs(400, bh, p, true, true);
    const close = l.buttons[@backingInt(titlebar.Button.close)].?;
    try t.expect(close.x < 20);
    try t.expect(l.buttons[@backingInt(titlebar.Button.minimize)] == null);
    _ = try h.eval("set closed 0; wm protocol . WM_DELETE_WINDOW {set closed 1}");
    h.head.click(h.win, @floatFromInt(close.x + 4), @floatFromInt(close.y + 4));
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set closed"));
    // The middle click minimizes, the right click does nothing, and the
    // double click shows the window menu.
    h.head.advance(1000);
    h.head.pointerMove(h.win, 200, 15);
    h.head.pointerButton(h.win, 2, true);
    h.head.pointerButton(h.win, 2, false);
    try h.update();
    try t.expectEqual(plat.WindowAction.minimize, lastAction(&h).?);
    const n = h.head.actions.items.len;
    h.head.pointerButton(h.win, 3, true);
    h.head.pointerButton(h.win, 3, false);
    try h.update();
    try t.expectEqual(n, h.head.actions.items.len);
    h.head.advance(1000);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    h.head.advance(100);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(plat.WindowAction{ .menu = .{ .x = 200, .y = 15 } }, lastAction(&h).?);
    // The time of a double click comes from the desktop.
    p.double_ms = 50;
    h.head.titlebar_prefs = p;
    _ = try h.eval("update");
    const n2 = h.head.actions.items.len;
    h.head.advance(1000);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    h.head.advance(100);
    h.head.pointerButton(h.win, 1, true);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expectEqual(n2, h.head.actions.items.len);
}

test "titlebar: the button layouts of GNOME" {
    const portal = @import("../platform/portal.zig");
    const B = titlebar.Button;
    var p: plat.TitlebarPrefs = .{};
    const a = portal.parseButtonLayout("appmenu:minimize,maximize,close");
    p.left = a.left;
    p.right = a.right;
    // The same boxes as the bar with no preference.
    const def = titlebar.Layout.of(400, 36, true, true);
    const l = titlebar.Layout.ofPrefs(400, 36, p, true, true);
    try t.expectEqual(def, l);
    // The left end: the buttons go from the left in their order, and the
    // title keeps the same room on each side.
    const b = portal.parseButtonLayout("close,minimize:");
    p.left = b.left;
    p.right = b.right;
    const m = titlebar.Layout.ofPrefs(400, 36, p, true, true);
    const c = m.buttons[@backingInt(B.close)].?;
    const mi = m.buttons[@backingInt(B.minimize)].?;
    try t.expect(c.x < mi.x);
    try t.expect(m.buttons[@backingInt(B.maximize)] == null);
    try t.expectEqual(@as(i32, 400) - m.title.x, m.title.x + m.title.w);
    try t.expect(m.title.x > mi.x + mi.w);
    // A spacer is a gap; a hidden minimize takes no place.
    const s = portal.parseButtonLayout(":minimize,spacer,close");
    p.left = s.left;
    p.right = s.right;
    const sp = titlebar.Layout.ofPrefs(400, 36, p, true, false);
    try t.expect(sp.buttons[@backingInt(B.minimize)] == null);
    const close = sp.buttons[@backingInt(B.close)].?;
    try t.expect(close.x + close.w > 380);
    // The spacer keeps its room: the title starts after it.
    try t.expect(sp.title.x > titlebar.Layout.of(400, 36, false, false).title.x);
    // No button at all: the title has the whole bar but the gap.
    const e = portal.parseButtonLayout("");
    p.left = e.left;
    p.right = e.right;
    const none = titlebar.Layout.ofPrefs(400, 36, p, true, true);
    for (none.buttons) |x| try t.expect(x == null);
    try t.expect(none.title.w >= 380);
}

test "titlebar: a long title ends with an ellipsis" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    _ = try h.eval(
        \\wm title . "A title of a window that is much too long for the bar of a window that is 400 pixels wide, so it ends"
        \\update
    );
    const img = h.head.image(h.win).?;
    _ = img;
    // The bar draws the start of the title and the ellipsis inside the box of the title.
    try t.expect(titlebar.elidedForTest(h.app.root.?).len > 3);
    try t.expect(std.mem.endsWith(u8, titlebar.elidedForTest(h.app.root.?), "\u{2026}"));
    _ = try h.eval("wm title . Short; update");
    try t.expectEqualStrings("Short", titlebar.elidedForTest(h.app.root.?));
}

test "titlebar: the top corners follow the radius of the frame" {
    var h: Harness = undefined;
    try start(&h);
    defer h.deinit();
    const geom = @import("../base/geom.zig");
    h.head.decor = .{ .client = true, .margin = geom.Insets.all(24) };
    _ = try h.eval(
        \\ztk::style add {
        \\  :root::frame { border-radius: 12px; box-shadow: none; }
        \\  :root::titlebar { background-color: #123456; }
        \\  :root::titlebar-backdrop { background-color: #654321; }
        \\}
        \\update
    );
    const px = struct {
        fn at(i: anytype, x: usize, y: usize) []const u8 {
            return i.pixels[(y * i.width + x) * 4 ..][0..4];
        }
    }.at;
    var img = h.head.image(h.win).?;
    // Outside the radius at the top left and the top right: alpha 0.
    try t.expectEqual(@as(u8, 0), px(img, 24, 24)[3]);
    try t.expectEqual(@as(u8, 0), px(img, 24 + 399, 24)[3]);
    // Inside the bar: its color, opaque. The bottom corners stay square.
    try t.expectEqualSlices(u8, &.{ 0x12, 0x34, 0x56, 0xff }, px(img, 24 + 30, 24 + 5));
    try t.expectEqual(@as(u8, 0xff), px(img, 24, @intCast(24 + 300 + barH(&h) - 1))[3]);
    // A window that is not active has the backdrop color.
    h.head.decor.active = false;
    _ = try h.eval("update");
    img = h.head.image(h.win).?;
    try t.expectEqualSlices(u8, &.{ 0x65, 0x43, 0x21, 0xff }, px(img, 24 + 30, 24 + 5));
    // A maximized window has no margin and square corners.
    h.head.decor = .{ .client = true, .maximized = true };
    _ = try h.eval("update");
    img = h.head.image(h.win).?;
    try t.expectEqualSlices(u8, &.{ 0x12, 0x34, 0x56, 0xff }, px(img, 0, 0));
}
