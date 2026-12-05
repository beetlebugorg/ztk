//! Tests of the appearance of the system: the scheme follows the dark
//! mode that the backend gives, at an `appearance` event, and the App
//! keeps the accent color.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;
const paint = @import("../paint.zig");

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

test "appearance: ztk::style scheme sets the scheme and keeps it until system (#1212)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; bind . <<SchemeChanged>> {lappend ::log [ztk::style scheme]}; label .l -text x; pack .l; update");
    _ = try h.eval("ztk::style scheme dark; update");
    try t.expectEqualStrings("dark", try h.eval("ztk::style scheme"));
    // A change of the system leaves the scheme of the script.
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expectEqualStrings("dark", try h.eval("ztk::style scheme"));
    _ = try h.eval("ztk::style scheme light; update");
    try t.expectEqualStrings("light", try h.eval("ztk::style scheme"));
    h.head.setAppearance(h.win, .{ .dark = true });
    try h.update();
    try t.expectEqualStrings("light", try h.eval("ztk::style scheme"));
    // `system` follows the system again.
    _ = try h.eval("ztk::style scheme system; update");
    try t.expectEqualStrings("dark", try h.eval("ztk::style scheme"));
    try t.expectEqualStrings("dark light dark", try h.eval("set log"));
    try t.expectEqualStrings("bad scheme \"blue\": must be dark, light, or system", try h.evalError("ztk::style scheme blue"));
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
    try t.expectEqualStrings("1 yes", try h.eval("list [wm attributes . -topmost] [wm attributes . -fullscreen]"));
    try t.expectEqualStrings("expected boolean value but got \"x\"", try h.evalError("wm attributes . -topmost x"));
}

test "appearance: the scroll bars of macOS follow the setting Show scroll bars" {
    // ztk#1074: an overlay scroller shows only while its view scrolls; with
    // "Show scroll bars: Always" the legacy scroller always shows.
    var h: Harness = undefined;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("scrollbar .s; pack .s -fill y; .s set 0.2 0.5; update");
    const s = h.app.find(".s").?;
    var slot: paint.PartAnim = .{};
    // The thumb shows for a moment after `set`, then fades out.
    h.head.advance(5000);
    try h.update();
    try t.expect(!s.state.scrolling);
    slot = .{};
    try t.expectEqual(@as(f32, 0), paint.partStyle(s, "trough", &slot).style.opacity);
    h.head.setAppearance(h.win, .{ .dark = false, .legacy_scrollbars = true });
    try h.update();
    try t.expect(h.app.env.legacy_scrollbars);
    slot = .{};
    try t.expectEqual(@as(f32, 1), paint.partStyle(s, "trough", &slot).style.opacity);
    slot = .{};
    try t.expectEqual(@as(f32, 1), paint.partStyle(s, "thumb", &slot).style.opacity);
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    slot = .{};
    try t.expectEqual(@as(f32, 0), paint.partStyle(s, "trough", &slot).style.opacity);
}

test "appearance: the focus ring of macOS fades in as AppKit's, and goes at once" {
    // ztk#1074: AppKit fades the focus ring in with an opacity animation of
    // 0.25 s and the curve (0.25, 0.1, 0.25, 1), CSS `ease`, and removes it
    // off at once when the focus leaves.
    var h: Harness = undefined;
    h.animations = true;
    try h.initFull(null, "macos", null);
    defer h.deinit();
    _ = try h.eval("button .b -text OK; entry .e; pack .b .e; update");
    const b = h.app.find(".b").?;
    _ = try h.eval("focus -force .b");
    try h.update();
    h.head.advance(125);
    try h.update();
    const anim = @import("../anim.zig");
    const half = anim.shown(h.app, b).outline_color.a;
    try t.expect(half > 0 and half < 255);
    h.head.advance(200);
    try h.update();
    const full = anim.shown(h.app, b).outline_color.a;
    try t.expect(full > half);
    _ = try h.eval("focus -force .e");
    try h.update();
    try t.expectEqual(@as(u8, 0), anim.shown(h.app, b).outline_color.a);
}

test "appearance: the progress bar of macOS moves as AppKit's, the modern one faster" {
    // ztk#1074: AppKit moves the bar of NSProgressIndicator to a new value
    // in 0.5 s with ease-in-out; the modern theme eases it in 0.2 s.
    const range = @import("../ttk/range.zig");
    for ([_]?[]const u8{ "macos", null }) |look| {
        var h: Harness = undefined;
        h.animations = true;
        try h.initFull(null, look, null);
        defer h.deinit();
        _ = try h.eval("set ::pv 0; ttk::progressbar .p -maximum 100 -variable ::pv; pack .p; update; set ::pv 100");
        const p = h.app.find(".p").?;
        h.head.advance(100);
        const early = range.shownValue(p);
        h.head.advance(150);
        const later = range.shownValue(p);
        if (look != null) {
            // ease-in-out starts slow: less than a quarter of the way at
            // 0.1 s, and half at 0.25 s.
            try t.expect(early > 0 and early < 25);
            try t.expect(later > 45 and later < 55);
            h.head.advance(260);
            try t.expectEqual(@as(f64, 100), range.shownValue(p));
        } else {
            try t.expect(early > 60);
            try t.expectEqual(@as(f64, 100), later);
        }
    }
}

test "appearance: the styles follow the contrast, the transparency, and the motion of the system" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame { background-color: #000001 }
        \\  @media (prefers-contrast: more) { Frame { background-color: #000002 } }
        \\  @media (prefers-reduced-transparency: reduce) { Frame.glass { background-color: #000003 } }
        \\  @media (prefers-reduced-motion: reduce) { Frame.moving { background-color: #000004 } }
        \\}
        \\frame .f; frame .g; frame .m; ztk::class .g add glass; ztk::class .m add moving; pack .f .g .m
        \\set ::changes 0; bind . <<AccessibilityChanged>> {incr ::changes}
    );
    try h.update();
    try t.expectEqualStrings("scheme light contrast no-preference transparency no-preference motion no-preference text-scale 1", try h.eval("ztk::style system"));
    // The headless backend reads the setting of motion, as each desktop does.
    try t.expectEqualStrings("0 0 0 1", try h.eval("list [ztk::has system-contrast] [ztk::has system-transparency] [ztk::has system-text-scale] [ztk::has system-motion]"));
    const f = h.app.find(".f").?;
    try t.expectEqual(@as(u8, 1), f.style.background.b);
    h.head.setAppearance(h.win, .{ .dark = false, .more_contrast = true, .less_transparency = true, .reads = .{ .contrast = true, .transparency = true } });
    h.head.reduced_motion = true;
    try h.update();
    try t.expectEqual(@as(u8, 2), f.style.background.b);
    try t.expectEqual(@as(u8, 3), h.app.find(".g").?.style.background.b);
    try t.expectEqual(@as(u8, 4), h.app.find(".m").?.style.background.b);
    try t.expectEqualStrings("scheme light contrast more transparency reduce motion reduce text-scale 1", try h.eval("ztk::style system"));
    try t.expectEqualStrings("1 1 0 1", try h.eval("list [ztk::has system-contrast] [ztk::has system-transparency] [ztk::has system-text-scale] [ztk::has system-motion]"));
    try t.expect(!std.mem.eql(u8, "0", try h.eval("set ::changes")));
    // The rules of motion follow the system after a choice of the script.
    _ = try h.eval("ztk::animate reduce 0");
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expectEqual(@as(u8, 1), f.style.background.b);
    try t.expectEqual(@as(u8, 4), h.app.find(".m").?.style.background.b);
    h.head.reduced_motion = false;
    h.head.setAppearance(h.win, .{ .dark = false });
    try h.update();
    try t.expectEqual(@as(u8, 1), h.app.find(".m").?.style.background.b);
}
