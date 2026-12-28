//! Tests of the appearance of the system: the scheme follows the dark
//! mode that the backend gives, at an `appearance` event, and the App
//! keeps the accent color.
//! Copyright (c) 2026 Jeremy Collins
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
    var h: Harness = .unset;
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
    var h: Harness = .unset;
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
        var h: Harness = .unset;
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

const geom = @import("../base/geom.zig");

/// The color `c` as drawn over the opaque `bg`, with its alpha times
/// `opacity`.
fn drawn(c: geom.Color, opacity: f32, bg: geom.Color) geom.Color {
    const a: f32 = @as(f32, @floatFromInt(c.a)) / 255 * opacity;
    const mix = struct {
        fn m(x: u8, y: u8, al: f32) u8 {
            return @intFromFloat(@round(@as(f32, @floatFromInt(x)) * al + @as(f32, @floatFromInt(y)) * (1 - al)));
        }
    }.m;
    return .{ .r = mix(c.r, bg.r, a), .g = mix(c.g, bg.g, a), .b = mix(c.b, bg.b, a) };
}

fn isEntry(w: *const @import("../widget.zig").Widget) bool {
    for ([_][]const u8{ "Entry", "Spinbox", "TEntry", "TCombobox", "TSpinbox" }) |c| if (std.mem.eql(u8, w.tk_class, c)) return true;
    return false;
}

// The thumb of a scrollbar keeps 3 to 1 on a -background of the
// script, in each scheme: the light thumb of the dark scheme on #fde68a
// was almost white on yellow.
test "appearance: the thumb of a scrollbar keeps its contrast on a -background of the script" {
    const checks = @import("../checks.zig");
    const sb = @import("../widgets/scrollbar.zig");
    const fills = [_][]const u8{ "#fde68a", "#bfdbfe", "#1e293b", "#808080" };
    var buf: [160]u8 = undefined;
    for (0..3) |set| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (set > 0) h.head.setAppearance(h.win, .{ .dark = set == 1, .more_contrast = set == 2 });
        for (fills, 0..) |fill, n| {
            _ = try h.eval(try std.fmt.bufPrint(&buf, "scrollbar .s{d} -orient horizontal -background {s}; pack .s{d}; .s{d} set 0.2 0.5", .{ n, fill, n, n }));
        }
        try h.update();
        for (0..fills.len) |n| {
            const c = sb.thumbColors(h.app.find(try std.fmt.bufPrint(&buf, ".s{d}", .{n})).?);
            const got = checks.contrast(@import("../style.zig").over(c[0], c[1]), c[1]);
            if (got < 3) std.debug.print("set {d} {s}: {d:.2}\n", .{ set, fills[n], got });
            try std.testing.expect(got >= 3);
        }
    }
}

// ztk#1315: a -background of the script with no -foreground keeps text
// that can be read on it, for each widget with a -background: 4.5 to 1,
// and 3 to 1 when disabled. The sets are light, dark, and light with
// more contrast. The placeholder of an entry is measured in the color of
// the theme, as drawn.
test "appearance: the text keeps its contrast on a -background of the script" {
    const checks = @import("../checks.zig");
    const entry = @import("../widgets/entry.zig");
    const tk = [_][]const u8{ "button", "checkbutton", "radiobutton", "label", "menubutton", "message", "entry", "spinbox", "listbox", "text" };
    const ttk = [_][]const u8{ "ttk::label", "ttk::entry", "ttk::combobox", "ttk::spinbox" };
    const fills = [_][]const u8{ "#fde68a", "#1e293b", "#808080" };
    const sets = [_][]const u8{ "light", "dark", "contrast" };
    var buf: [160]u8 = undefined;
    var bad: u32 = 0;
    for (sets, 0..) |set_name, set| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        if (set > 0) h.head.setAppearance(h.win, .{ .dark = set == 1, .more_contrast = set == 2 });
        var n: usize = 0;
        for (fills) |fill| {
            for (tk ++ ttk) |cmd| {
                for ([_]bool{ false, true }) |off| {
                    // A message has no state.
                    if (off and std.mem.eql(u8, cmd, "message")) continue;
                    _ = try h.eval(try std.fmt.bufPrint(&buf, "{s} .w{d} -background {s}; pack .w{d}", .{ cmd, n, fill, n }));
                    _ = h.it.eval(try std.fmt.bufPrint(&buf, ".w{d} configure -placeholder Name", .{n})) catch {};
                    if (off) {
                        const s = if (std.mem.startsWith(u8, cmd, "ttk::"))
                            try std.fmt.bufPrint(&buf, ".w{d} state disabled", .{n})
                        else
                            try std.fmt.bufPrint(&buf, ".w{d} configure -state disabled", .{n});
                        _ = try h.eval(s);
                    }
                    n += 1;
                }
            }
        }
        try h.update();
        for (0..n) |i| {
            const w = h.app.find(try std.fmt.bufPrint(&buf, ".w{d}", .{i})).?;
            const bg = w.style.background;
            const need: f32 = if (w.state.disabled) 3 else 4.5;
            const got = checks.contrast(drawn(w.style.color, 1, bg), bg);
            if (got < need) {
                std.debug.print("{s} {s} on #{x:0>2}{x:0>2}{x:0>2}{s}: {d:.2}\n", .{ set_name, w.class.command, bg.r, bg.g, bg.b, if (w.state.disabled) " disabled" else "", got });
                bad += 1;
            }
            // A disabled widget with an opacity of its own gets no second
            // fade in its text.
            const bw = (w.style.color.r == 0 or w.style.color.r == 255) and w.style.color.r == w.style.color.g and w.style.color.g == w.style.color.b;
            if (w.state.disabled and w.style.opacity < 1 and bw and w.style.color.a < 255) {
                std.debug.print("{s} {s}: two fades\n", .{ set_name, w.class.command });
                bad += 1;
            }
            if (!isEntry(w)) continue;
            const ps = h.app.styles.compute(w, "placeholder", &w.style, h.app.env);
            if (ps.opacity == 0) continue;
            const ph = drawn(entry.placeholderColor(w, ps.color), ps.opacity, bg);
            if (checks.contrast(ph, bg) < need) {
                std.debug.print("{s} placeholder {s} on #{x:0>2}{x:0>2}{x:0>2}{s}: {d:.2}\n", .{ set_name, w.class.command, bg.r, bg.g, bg.b, if (w.state.disabled) " disabled" else "", checks.contrast(ph, bg) });
                bad += 1;
            }
        }
    }
    try t.expectEqual(@as(u32, 0), bad);
}

test "appearance: a text color of the script or of a rule stays on a -background of the script" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.setAppearance(h.win, .{ .dark = true });
    _ = try h.eval(
        \\ztk::style add {Label.red { color: #ff0000 }}
        \\label .fg -text a -background #fde68a -foreground #ffffff
        \\label .rule -text b -background #fde68a
        \\ztk::class .rule add red
        \\label .plain -text c -background #fde68a
        \\pack .fg .rule .plain
        \\update
    );
    // The script set the foreground: it stays, as in Tk.
    try t.expectEqual(@as(u8, 0xff), h.app.find(".fg").?.style.color.b);
    // A rule of the script names the color: it stays.
    const rule = h.app.find(".rule").?.style.color;
    try t.expect(rule.r == 0xff and rule.g == 0 and rule.b == 0);
    // The color of the theme: black on the light fill.
    try t.expectEqual(@as(u8, 0), h.app.find(".plain").?.style.color.r);
}

// ztk#1320: the colors of a state win over -background and -foreground,
// as in Tk.
test "appearance: -activebackground and -disabledforeground win over -background and -foreground" {
    var h: Harness = undefined;
    h.render_mode = .inline_draw;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\button .b -text Save -background #1e293b -activebackground #fde68a
        \\button .c -text Go -foreground #ffffff -background #000000 -activeforeground #ff0000
        \\label .d -text Off -foreground #ffffff -background #000000 -disabledforeground #888888 -state disabled
        \\pack .b .c .d
        \\update
    );
    const b = h.app.find(".b").?;
    try t.expectEqual(@as(u8, 0x1e), b.style.background.r);
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 3), @floatFromInt(b.geom.y + 3));
    try h.update();
    try t.expect(b.state.hover);
    try t.expectEqual(@as(u8, 0xfd), b.style.background.r);
    // The text on the active fill keeps its contrast (ztk#1315).
    try t.expect(@import("../checks.zig").contrast(drawn(b.style.color, 1, b.style.background), b.style.background) >= 4.5);
    const c = h.app.find(".c").?;
    try t.expectEqual(@as(u8, 0xff), c.style.color.g);
    h.head.pointerMove(h.win, @floatFromInt(c.geom.x + 3), @floatFromInt(c.geom.y + 3));
    try h.update();
    try t.expect(c.state.hover);
    try t.expectEqual(@as(u8, 0), c.style.color.g);
    try t.expectEqual(@as(u8, 0x88), h.app.find(".d").?.style.color.r);
    // -state active shows the active fill with no pointer, and a disabled
    // button shows none under the pointer, as in Tk.
    _ = try h.eval(
        \\button .x -text A -state active -background #1e293b -activebackground #fde68a
        \\button .y -text B -state disabled -background #1e293b -activebackground #fde68a
        \\pack .x .y
        \\update
    );
    try t.expectEqual(@as(u8, 0xfd), h.app.find(".x").?.style.background.r);
    const y = h.app.find(".y").?;
    h.head.pointerMove(h.win, @floatFromInt(y.geom.x + 3), @floatFromInt(y.geom.y + 3));
    try h.update();
    try t.expectEqual(@as(u8, 0x1e), y.style.background.r);
}

test "appearance: Ember with more contrast (ztk#1221)" {
    var h: Harness = .unset;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initFull(null, null, null);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style theme ember
        \\ttk::button .b -text Go; ttk::label .l -text Off -state disabled; pack .b .l
    );
    try h.update();
    const b = h.app.find(".b").?;
    const l = h.app.find(".l").?;
    try t.expectEqual(@as(u8, 0x6c), l.style.color.r);
    h.head.setAppearance(h.win, .{ .dark = false, .more_contrast = true, .reads = .{ .contrast = true } });
    try h.update();
    // The disabled text of more contrast, and the press as the inverse fill.
    try t.expectEqual(@as(u8, 0x45), l.style.color.r);
    try t.expectEqual(@as(u8, 0xff), b.style.background.r);
    _ = try h.eval(".b state pressed");
    try h.update();
    try t.expectEqual(@as(u8, 0), b.style.background.r);
    _ = try h.eval(".b state !pressed");
    h.head.setAppearance(h.win, .{ .dark = true, .more_contrast = true, .reads = .{ .contrast = true } });
    try h.update();
    try t.expectEqual(@as(u8, 0xbd), l.style.color.r);
    try t.expectEqual(@as(u8, 0), b.style.background.r);
}

test "appearance: a window has a scheme of its own, and :scheme() matches it (#625)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\    :root { --ink: #111111; --paper: #eeeeee; }
        \\    @media (prefers-color-scheme: dark) { :root { --ink: #dddddd; } }
        \\    :root:scheme(dark) { --paper: #222222; }
        \\    Label { color: var(--ink); background-color: var(--paper); }
        \\    Label:scheme(light) { padding: 1px; }
        \\    Label:scheme(dark) { padding: 2px; }
        \\    Frame:scheme(dark) Label { border-width: 4px; }
        \\    Frame:scheme(light) Label { border-width: 3px; }
        \\}
        \\proc look w {join [lmap p {color background-color padding-top border-top-width} {ztk::style get $w $p}]}
        \\set log {}
        \\toplevel .t; toplevel .t.u
        \\foreach w {. .t .t.u} {bind $w <<SchemeChanged>> "if {{%W} eq {$w}} {lappend ::log $w}"}
        \\foreach w {"" .t .t.u} {frame $w.f; label $w.f.l -text x; pack $w.f; pack $w.f.l}
        \\update
    );
    const light = "#111111 #eeeeee 1 3";
    const dark = "#dddddd #222222 2 4";
    const looks = "list [look .f.l] [look .t.f.l] [look .t.u.f.l]";
    try t.expectEqualStrings("{" ++ light ++ "} {" ++ light ++ "} {" ++ light ++ "}", try h.eval(looks));
    // The window and the window below it follow; `.` does not.
    try t.expectEqualStrings("{" ++ light ++ "} {" ++ dark ++ "} {" ++ dark ++ "}", try h.eval("ztk::style scheme .t dark; update; " ++ looks));
    try t.expectEqualStrings("light light dark dark", try h.eval("list [ztk::style scheme] [ztk::style scheme .f.l] [ztk::style scheme .t.f.l] [ztk::style scheme .t.u]"));
    try t.expectEqual(@as(?bool, true), h.head.window_dark);
    // A window inside a dark window can be light, and the app can be dark.
    try t.expectEqualStrings("{" ++ dark ++ "} {" ++ dark ++ "} {" ++ light ++ "}", try h.eval("ztk::style scheme .t.u light; ztk::style scheme dark; update; " ++ looks));
    try t.expectEqualStrings("{" ++ light ++ "} {" ++ light ++ "} {" ++ light ++ "}", try h.eval("ztk::style scheme light; ztk::style scheme .t inherit; update; " ++ looks));
    // `.t` gets the event when its own scheme changes what it shows, and
    // `.` when the scheme of the app changes.
    try t.expectEqualStrings(".t .t.u . . .t", try h.eval("set log"));
    // The scheme of `.` applies to each window with none of its own.
    try t.expectEqualStrings("light {" ++ dark ++ "} {" ++ dark ++ "} {" ++ light ++ "}", try h.eval("ztk::style scheme . dark; update; list [ztk::style scheme] {*}[" ++ looks ++ "]"));
    try t.expectEqualStrings("bad scheme \"blue\": must be dark, inherit, or light", try h.evalError("ztk::style scheme .t blue"));
    try t.expectEqualStrings("window \".f\" isn't a top-level window", try h.evalError("ztk::style scheme .f dark"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("ztk::style scheme .zz"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::style scheme pathName ?light|dark|inherit?\"", try h.evalError("ztk::style scheme .t dark x"));
    try t.expectEqualStrings("{1 {:scheme() takes dark or light}}", try h.eval("ztk::style diagnostics [ztk::style add {Label:scheme(sepia) { color: red; }}]"));
}

test "appearance: a dark window has the colors of the dark scheme of its theme (#625)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const look = "proc look w {lmap p {background-color color} {ztk::style get $w $p}}; ";
    _ = try h.eval(look ++ "toplevel .t; foreach w {{} .t} {ttk::button $w.b -text x; entry $w.e; pack $w.b $w.e}; update");
    inline for (.{ "ember", "modern", "pixel" }) |theme| {
        _ = try h.eval("ztk::style theme " ++ theme ++ "; ztk::style scheme .t inherit; ztk::style scheme dark; update; set want [list [look .t] [look .t.b] [look .t.e]]; ztk::style scheme light; update; set light [list [look .t] [look .t.b] [look .t.e]]");
        try t.expect(!std.mem.eql(u8, try h.eval("set want"), try h.eval("set light")));
        const got = try t.allocator.dupe(u8, try h.eval("ztk::style scheme .t dark; update; list [look .t] [look .t.b] [look .t.e]"));
        defer t.allocator.free(got);
        try t.expectEqualStrings(try h.eval("set want"), got);
        try t.expectEqualStrings(try h.eval("set light"), try h.eval("list [look .] [look .b] [look .e]"));
    }
}

test "appearance: the colors of the system of Windows follow a change of the system (ztk#2521)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set ::ztk::priv::windowingsystem win32; ztk::style theme classic");
    _ = try h.eval("button .b -text b -background SystemHighlight; button .c -text c; button .d -text d -background #102030; pack .b .c .d");
    // The settings of ttk::style keep a color as #rrggbb in their sheet.
    _ = try h.eval("ttk::style configure P.TLabel -background SystemHighlight; ttk::style map Q.TLabel -foreground {!disabled SystemHighlight}");
    _ = try h.eval("ttk::label .p -text p -style P.TLabel; ttk::label .q -text q -style Q.TLabel; pack .p .q; update");
    const b = h.app.find(".b").?;
    const c = h.app.find(".c").?;
    const d = h.app.find(".d").?;
    const p = h.app.find(".p").?;
    const q = h.app.find(".q").?;
    // The values of the table while the backend reads none.
    try t.expectEqualStrings("0 30840 55255", try h.eval("winfo rgb . SystemHighlight"));
    try t.expectEqual(@as(u8, 215), b.style.background.b);
    try t.expectEqual(@as(u8, 240), c.style.background.r);
    try t.expectEqual(@as(u8, 215), p.style.background.b);
    try t.expectEqual(@as(u8, 215), q.style.color.b);
    // A contrast theme: COLOR_HIGHLIGHT 13 and COLOR_BTNFACE 15 change.
    h.head.setSystemColor(h.win, 13, .{ .r = 1, .g = 2, .b = 3 });
    h.head.setSystemColor(h.win, 15, .{ .r = 4, .g = 5, .b = 6 });
    try h.update();
    try t.expectEqualStrings("257 514 771", try h.eval("winfo rgb . SystemHighlight"));
    // The option that names a color of the system, and the default of the
    // classic look, get the new color; the text stays the name.
    try t.expectEqual(@as(u8, 3), b.style.background.b);
    try t.expectEqualStrings("SystemHighlight", try h.eval(".b cget -background"));
    try t.expectEqual(@as(u8, 4), c.style.background.r);
    // Another color stays.
    try t.expectEqual(@as(u8, 0x30), d.style.background.b);
    // The settings of ttk::style configure and map follow too.
    try t.expectEqual(@as(u8, 3), p.style.background.b);
    try t.expectEqual(@as(u8, 3), q.style.color.b);
    // Back to the colors of the table when the backend reads none.
    h.head.setSystemColor(h.win, 13, null);
    h.head.setSystemColor(h.win, 15, null);
    try h.update();
    try t.expectEqual(@as(u8, 215), b.style.background.b);
    try t.expectEqual(@as(u8, 240), c.style.background.r);
    try t.expectEqual(@as(u8, 215), p.style.background.b);
}
