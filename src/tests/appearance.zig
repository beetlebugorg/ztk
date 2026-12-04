//! Tests of the appearance of the system: the scheme follows the dark
//! mode that the backend gives, at an `appearance` event, and the App
//! keeps the accent color.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "appearance: the scheme follows the dark mode of the system" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text x; pack .l; update");
    try t.expectEqualStrings("light", try h.eval("ztk::style scheme"));
    h.head.setAppearance(h.win, .{ .dark = true, .accent = .{ .r = 0, .g = 120, .b = 215 } });
    try h.update();
    try t.expectEqualStrings("dark", try h.eval("ztk::style scheme"));
    try t.expectEqual(@as(u8, 215), h.app.accent.?.b);
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expectEqualStrings("light", try h.eval("ztk::style scheme"));
}

test "appearance: a switch of the theme shows at once, with no transition (#938)" {
    const anim = @import("../anim.zig");
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The harness turns the animations off; this test needs them.
    h.app.animations = true;
    _ = try h.eval(
        \\ztk::animate reduce 0
        \\ztk::style add {
        \\    :root { --face: #ffffff; }
        \\    Button { background-color: var(--face); transition: all 120ms ease; }
        \\    Button.hot { background-color: #ff0000; }
        \\}
        \\label .l -text x; button .b -text b; pack .l .b; update
    );
    const b = h.app.widgets.get(".b").?;
    try t.expectEqualStrings("#ffffff", try h.eval(".b cget -background"));
    // A dark :root block, as a script adds it to switch the theme: the
    // button shows its new color after `update`, with no time passing.
    _ = try h.eval("set dark [ztk::style add {:root { --face: #202020; }}]; update");
    try t.expect(anim.transitionOf(h.app, b) == null);
    try t.expectEqual(@as(u8, 0x20), anim.shown(h.app, b).background.r);
    // The same with the system scheme.
    _ = try h.eval("ztk::style remove $dark; update");
    try t.expect(anim.transitionOf(h.app, b) == null);
    try t.expectEqual(@as(u8, 0xff), anim.shown(h.app, b).background.r);
    // A change of one widget still runs its transition.
    _ = try h.eval("ztk::class .b add hot; update");
    try t.expect(anim.transitionOf(h.app, b) != null);
    // A switch of the theme during that transition ends it at once.
    _ = try h.eval("ztk::style add {:root { --face: #202020; }}; update");
    try t.expect(anim.transitionOf(h.app, b) == null);
    try t.expectEqual(@as(u8, 0xff), anim.shown(h.app, b).background.r);
    try t.expectEqual(@as(u8, 0x00), anim.shown(h.app, b).background.g);
}

test "appearance: animations follow the setting of the system for less motion until a script chooses" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The harness turns the animations off, so the test reads the flag.
    try t.expect(!h.app.reduce_motion);
    h.head.reduced_motion = true;
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expect(h.app.reduce_motion);
    // The choice of the script stays over a change of the system.
    _ = try h.eval("ztk::animate reduce 0");
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expect(!h.app.reduce_motion);
}

test "appearance: wm attributes -topmost and -fullscreen take booleans" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("wm attributes . -topmost 1 -fullscreen yes");
    // As in Tk, the values are kept as 0 and 1.
    try t.expectEqualStrings("1 1", try h.eval("list [wm attributes . -topmost] [wm attributes . -fullscreen]"));
    try t.expectEqualStrings("expected boolean value but got \"x\"", try h.evalError("wm attributes . -topmost x"));
}
