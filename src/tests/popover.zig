//! Tests of `popover.zig` on the headless backend with
//! `Platform.popovers`, as in the web build: the list of a combobox and
//! a tooltip go in popup windows that can extend past the window, and
//! the events of the popup of the list go to the combobox.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const popover = @import("../popover.zig");
const t = std.testing;

fn alphaAt(h: *Harness, win: anytype, x: i32, y: i32) u8 {
    const img = h.head.image(win).?;
    const s = win.scale;
    const px: usize = @intFromFloat(@as(f32, @floatFromInt(x)) * s);
    const py: usize = @intFromFloat(@as(f32, @floatFromInt(y)) * s);
    return img.pixels[(py * img.width + px) * 4 + 3];
}

test "popover: the list of a combobox is a popup past the window, and a click on it selects a row" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    h.head.screen = .{ .x = -100, .y = -100, .w = 1000, .h = 1000 };
    _ = try h.eval("wm geometry . 200x60; ttk::combobox .cb -values {alpha beta gamma} -height 3 -state readonly; place .cb -x 10 -y 20; update");
    const cb = h.app.find(".cb").?;
    h.head.click(h.win, @floatFromInt(cb.geom.x + cb.geom.w - 6), @floatFromInt(cb.geom.y + 6));
    try h.update();
    const p = h.app.popovers.items[@backingInt(popover.Kind.list)] orelse return error.NoPopup;
    try t.expect(h.head.popupOf(p.win).?.parent == h.win);
    const box = popover.boxOf(h.app, .list).?;
    // The list goes below the field and past the bottom of the window.
    try t.expect(box.y > cb.geom.y + 10);
    try t.expect(box.y + box.h > 60);
    // The popup has the list; the corner of its surface is clear for the shadow.
    try t.expectEqual(@as(u8, 255), alphaAt(&h, p.win, box.x - p.win.pos.x + @divTrunc(box.w, 2), box.y - p.win.pos.y + @divTrunc(box.h, 2)));
    try t.expectEqual(@as(u8, 0), h.head.image(p.win).?.pixels[3]);
    // A click in the middle of the list, in the coordinates of the popup, selects the middle row.
    h.head.click(p.win, @floatFromInt(box.x - p.win.pos.x + @divTrunc(box.w, 2)), @floatFromInt(box.y - p.win.pos.y + @divTrunc(box.h, 2)));
    try h.update();
    try t.expectEqualStrings("beta", try h.eval(".cb get"));
    h.head.advance(400);
    try h.update();
    try t.expect(h.app.popovers.items[@backingInt(popover.Kind.list)] == null);
}

test "popover: a tap in the popup of a list selects the row under the finger" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    h.head.screen = .{ .x = -100, .y = -100, .w = 1000, .h = 1000 };
    _ = try h.eval("wm geometry . 200x60; ttk::combobox .cb -values {alpha beta gamma} -height 3 -state readonly; place .cb -x 10 -y 20; update");
    const cb = h.app.find(".cb").?;
    h.head.click(h.win, @floatFromInt(cb.geom.x + cb.geom.w - 6), @floatFromInt(cb.geom.y + 6));
    try h.update();
    const p = h.app.popovers.items[@backingInt(popover.Kind.list)] orelse return error.NoPopup;
    const box = popover.boxOf(h.app, .list).?;
    const x: f32 = @floatFromInt(box.x - p.win.pos.x + @divTrunc(box.w, 2));
    const y: f32 = @floatFromInt(box.y - p.win.pos.y + @divTrunc(box.h, 2));
    h.head.touch(p.win, 0, .began, x, y);
    h.head.touch(p.win, 0, .ended, x, y);
    try h.update();
    try t.expectEqualStrings("beta", try h.eval(".cb get"));
}

test "popover: a press dismissed by the system closes the list" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    _ = try h.eval("wm geometry . 200x200; ttk::combobox .cb -values {a b} -state readonly; place .cb -x 10 -y 20; update");
    const cb = h.app.find(".cb").?;
    h.head.click(h.win, @floatFromInt(cb.geom.x + cb.geom.w - 6), @floatFromInt(cb.geom.y + 6));
    try h.update();
    const p = h.app.popovers.items[@backingInt(popover.Kind.list)] orelse return error.NoPopup;
    h.head.close(p.win);
    h.head.advance(400);
    try h.update();
    try t.expect(h.app.popdown.widget == null);
    try t.expect(h.app.popovers.items[@backingInt(popover.Kind.list)] == null);
}

test "popover: a tooltip is a popup that takes no pointer, and goes away with the tip" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.platform.popovers = true;
    _ = try h.eval("wm geometry . 200x40; button .b -text Save; place .b -x 10 -y 4; ztk::tooltip .b {Saves the file}; update");
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 4), @floatFromInt(b.geom.y + 4));
    try h.update();
    h.head.advance(700);
    try h.update();
    try t.expect(h.app.tip.shown);
    const p = h.app.popovers.items[@backingInt(popover.Kind.tip)] orelse return error.NoPopup;
    try t.expect(!h.head.popupOf(p.win).?.grab);
    h.head.pointerMove(h.win, 190, 1);
    try h.update();
    try t.expect(!h.app.tip.shown);
    try t.expect(h.app.popovers.items[@backingInt(popover.Kind.tip)] == null);
}
