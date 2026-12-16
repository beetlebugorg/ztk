//! Tests of the input method in the core: the backend hears of the text
//! widget with the focus and its box, a `commit` inserts its text in the
//! entry, and a `preedit` keeps the composition text for the widget.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "ime: the backend hears of the text widget with the focus" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text B; entry .e; pack .b .e; focus -force .b; update");
    try t.expect(!h.head.ime_on);
    _ = try h.eval("focus -force .e; update");
    try t.expect(h.head.ime_on);
    const e = h.app.find(".e").?;
    try t.expectEqual(e.geom.y, h.head.ime_rect.y);
    try t.expectEqual(e.geom.w, h.head.ime_rect.w);
    const calls = h.head.ime_calls;
    _ = try h.eval("update");
    // No change gives no call.
    try t.expectEqual(calls, h.head.ime_calls);
    _ = try h.eval("focus -force .b; update");
    try t.expect(!h.head.ime_on);
}

test "ime: a backend with a keyboard of the system gets no text input while the keyboard of ztk shows (#2433)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // As on Windows, where TSF shows the touch keyboard for a field.
    h.app.platform.system_soft_keyboard = true;
    _ = try h.eval("button .b -text B; entry .e; pack .b .e; ztk::keyboard configure -mode on; focus -force .b; update");
    _ = try h.eval("focus -force .e; update");
    try t.expect(h.app.osk.visible);
    try t.expect(!h.head.ime_on);
    const calls = h.head.ime_calls;
    _ = try h.eval("update");
    try t.expectEqual(calls, h.head.ime_calls);
    // The keyboard of ztk hides when the focus leaves the field.
    _ = try h.eval("focus -force .b; update");
    try t.expect(!h.app.osk.visible);
    // With the keyboard of ztk off, the backend gets the text input.
    _ = try h.eval("ztk::keyboard configure -mode off; focus -force .e; update");
    try t.expect(h.head.ime_on);
}

test "ime: a commit inserts its text and a preedit keeps the composition" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; focus -force .e; update");
    try h.head.imePreedit(h.win, "\u{306B}\u{307B}", 3);
    try h.update();
    try t.expectEqualStrings("\u{306B}\u{307B}", h.app.text_input.preedit.items);
    try t.expectEqual(@as(u32, 3), h.app.text_input.preedit_caret);
    try t.expect(h.app.text_input.preedit_widget == h.app.find(".e").?);
    try h.head.imeCommit(h.win, "\u{65E5}\u{672C}");
    try h.update();
    try t.expectEqualStrings("\u{65E5}\u{672C}", try h.eval(".e get"));
    // The commit ends the composition.
    try t.expectEqual(@as(usize, 0), h.app.text_input.preedit.items.len);
    try t.expect(h.app.text_input.preedit_widget == null);
}

test "ime: a click on an entry turns the input method on in one pass of the event loop" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text B; entry .e; pack .b .e; focus -force .b; update");
    try t.expect(!h.head.ime_on);
    const e = h.app.find(".e").?;
    h.head.click(h.win, @floatFromInt(e.geom.x + 5), @floatFromInt(e.geom.y + 5));
    _ = try h.app.doOneEvent(false);
    try t.expectEqualStrings(".e", try h.eval("focus"));
    try t.expect(h.head.ime_on);
}

fn glyphQuads(h: *Harness) usize {
    const f = h.app.render.last orelse return 0;
    var n: usize = 0;
    for (f.scene.quads.items) |q| {
        if (q.kind == @backingInt(@import("../scene.zig").Kind.glyph)) n += 1;
    }
    return n;
}

test "ime: an entry draws the composition at its caret, and the commit ends it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; .e insert end ab; .e icursor 1; focus -force .e; update");
    const before = glyphQuads(&h);
    try t.expect(before >= 2);
    try h.head.imePreedit(h.win, "xyz", 3);
    try h.update();
    // The three glyphs of the composition, and the text on each side.
    try t.expect(glyphQuads(&h) >= before + 3);
    try t.expectEqualStrings("ab", try h.eval(".e get"));
    try h.head.imeCommit(h.win, "xyz");
    try h.update();
    try t.expectEqualStrings("axyzb", try h.eval(".e get"));
    try t.expectEqual(before + 3, glyphQuads(&h));
}

test "ime: the backend hears that the keyboard of ztk is on, so a phone hides its own (ztk#2428)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .b -text B; entry .e; pack .b .e; ztk::keyboard configure -mode on; focus -force .e; update");
    try t.expect(h.head.own_keyboard);
    _ = try h.eval("focus -force .b; ztk::keyboard configure -mode off; focus -force .e; update");
    try t.expect(!h.head.own_keyboard);
}

test "keyboard: a right-to-left layout puts its first key at the right, and return stays at the right (ztk#2431)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("entry .e; pack .e; ztk::keyboard configure -mode on -languages {he ar}; focus -force .e; update");
    const keyboard = @import("../osk/keyboard.zig");
    var buf: [64]keyboard.KeyBox = undefined;
    const list = keyboard.keys(h.app, 400, 600, &buf);
    // The first key of the first row is פ, the rightmost of the row.
    const first = list[0];
    for (list) |k| if (k.r.y == first.r.y) try t.expect(k.r.x <= first.r.x);
    var ret: ?keyboard.KeyBox = null;
    for (list) |k| if (k.key == .@"return") {
        ret = k;
    };
    for (list) |k| if (k.r.y == ret.?.r.y) try t.expect(k.r.x <= ret.?.r.x);
    try t.expectEqualStrings("he", try h.eval("ztk::keyboard language"));
}
