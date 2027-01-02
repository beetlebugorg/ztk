//! Tests of the scrollbar and of the scroll protocol: the options, `set`
//! and `get`, `fraction`, `delta`, `identify`, `activate`, the text of
//! `-command`, the wheel, an entry with a long text that scrolls with its
//! scrollbar, the ease of `xview moveto`, the momentum of fine steps, and
//! the drag of the thumb on the render thread. The messages are from
//! `wish` 8.6.16.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const scene = @import("../scene.zig");
const scroll = @import("../scroll.zig");
const t = std.testing;

test "scrollbar: options and the messages of wish" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("scrollbar .s");
    try t.expectEqualStrings("-orient orient Orient vertical vertical", try h.eval(".s configure -orient"));
    try t.expectEqualStrings("-width width Width 11 11", try h.eval(".s configure -width"));
    try t.expectEqualStrings("-jump jump Jump 0 0", try h.eval(".s configure -jump"));
    try t.expectEqualStrings("-elementborderwidth elementBorderWidth BorderWidth -1 -1", try h.eval(".s configure -elementborderwidth"));
    try t.expectEqualStrings("-highlightthickness highlightThickness HighlightThickness 0 0", try h.eval(".s configure -highlightthickness"));
    // Before a set, wish 8.6 gives the four values of the old protocol.
    try t.expectEqualStrings("0 0 0 0", try h.eval(".s get"));
    // Three times the width along -orient, as Tk requests (#775).
    try t.expectEqualStrings("13 39", try h.eval("update; list [winfo reqwidth .s] [winfo reqheight .s]"));
    try t.expectEqualStrings("39 13", try h.eval("scrollbar .sh -orient horizontal; update; list [winfo reqwidth .sh] [winfo reqheight .sh]"));
    try t.expectEqualStrings("13 39 39 13", try h.eval("ttk::scrollbar .tv; ttk::scrollbar .th -orient horizontal; update; list [winfo reqwidth .tv] [winfo reqheight .tv] [winfo reqwidth .th] [winfo reqheight .th]"));
    const cases = [_][2][]const u8{
        .{ ".s bogus", "bad option \"bogus\": must be activate, cget, configure, delta, fraction, get, identify, or set" },
        .{ ".s set 1", "wrong # args: should be \".s set firstFraction lastFraction\" or \".s set totalUnits windowUnits firstUnit lastUnit\"" },
        .{ ".s get 1", "wrong # args: should be \".s get\"" },
        .{ ".s fraction 1", "wrong # args: should be \".s fraction x y\"" },
        .{ ".s delta 1", "wrong # args: should be \".s delta xDelta yDelta\"" },
        .{ ".s identify 1", "wrong # args: should be \".s identify x y\"" },
        .{ ".s activate 1 2", "wrong # args: should be \".s activate element\"" },
        .{ ".s set x 1", "expected floating-point number but got \"x\"" },
        .{ ".s fraction x 1", "expected integer but got \"x\"" },
        .{ ".s configure -orient q", "bad orientation \"q\": must be vertical or horizontal" },
        .{ ".s configure -jump q", "expected boolean value but got \"q\"" },
        .{ ".s set 0.2 0.5 0.1 0.2", "expected integer but got \"0.2\"" },
    };
    for (cases) |c| try t.expectEqualStrings(c[1], try h.evalError(c[0]));
    _ = try h.eval(".s set 0.2 0.5");
    try t.expectEqualStrings("0.2 0.5", try h.eval(".s get"));
    _ = try h.eval(".s set 100 10 20 29");
    try t.expectEqualStrings("100 10 20 29", try h.eval(".s get"));
    try t.expectEqualStrings("", try h.eval(".s activate"));
    _ = try h.eval(".s activate slider");
    try t.expectEqualStrings("slider", try h.eval(".s activate"));
    _ = try h.eval(".s activate bogus");
    try t.expectEqualStrings("", try h.eval(".s activate"));
}

test "scrollbar: identify, fraction, delta, and the text of -command" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; scrollbar .s -borderwidth 0 -command {lappend log}; place .s -x 0 -y 0 -width 12 -height 200; update; .s set 0.2 0.5");
    try t.expectEqualStrings("trough1", try h.eval(".s identify 5 20"));
    try t.expectEqualStrings("slider", try h.eval(".s identify 5 80"));
    try t.expectEqualStrings("trough2", try h.eval(".s identify 5 150"));
    try t.expectEqualStrings("", try h.eval(".s identify 50 80"));
    // Tk divides by the length of the trough less 1: 100 / 199.
    try t.expectEqualStrings("0.5025", try h.eval("format %.4f [.s fraction 5 100]"));
    try t.expectEqualStrings("0.0", try h.eval(".s fraction 5 -10"));
    try t.expectEqualStrings("0.0503", try h.eval("format %.4f [.s delta 0 10]"));
    // A press on the trough scrolls one page, and the wheel scrolls units.
    h.head.click(h.win, 5, 150);
    try h.update();
    h.head.click(h.win, 5, 20);
    try h.update();
    try t.expectEqualStrings("scroll 1 pages scroll -1 pages", try h.eval("set log"));
    _ = try h.eval("set log {}; event generate .s <MouseWheel> -delta -120; event generate .s <MouseWheel> -delta 60");
    try t.expectEqualStrings("scroll 4 units scroll -2 units", try h.eval("set log"));
    _ = try h.eval("set log {}; event generate .s <MouseWheel> -delta -12");
    try t.expectEqualStrings("scroll 0.4 units", try h.eval("set log"));
    // A wheel event of the backend goes to the widget under the pointer.
    _ = try h.eval("set log {}");
    h.head.pointerMove(h.win, 5, 100);
    h.head.pointerScroll(h.win, 0, 1);
    try h.update();
    try t.expectEqualStrings("scroll 4 units", try h.eval("set log"));
    // The keys, button 2, and a drag of the thumb.
    _ = try h.eval("set log {}; focus .s; update");
    try h.head.press(h.win, "Down");
    try h.head.press(h.win, "Next");
    try h.head.press(h.win, "Home");
    try h.head.press(h.win, "Left");
    try h.update();
    try t.expectEqualStrings("scroll 1 units scroll 1 pages moveto 0.0", try h.eval("set log"));
    _ = try h.eval("set log {}; event generate .s <Button-2> -x 5 -y 100; event generate .s <ButtonRelease-2> -x 5 -y 100");
    try t.expectEqualStrings("moveto 0.35", try h.eval("set log"));
    _ = try h.eval("set log {}");
    h.head.pointerMove(h.win, 5, 80);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, 5, 100);
    try h.update();
    try t.expectEqualStrings("moveto 0.3", try h.eval("set log"));
    try t.expectEqualStrings("0.3 0.6", try h.eval(".s get"));
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    // The old protocol gives a unit.
    _ = try h.eval("set log {}; .s set 100 10 20 29");
    h.head.click(h.win, 5, 190);
    try h.update();
    try t.expectEqualStrings("29", try h.eval("set log"));
}

test "scrollbar: an entry with a long text scrolls with its scrollbar" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\entry .e -width 10 -xscrollcommand {.s set}
        \\scrollbar .s -orient horizontal -command {.e xview}
        \\pack .e .s -fill x
        \\.e insert 0 [string repeat "abcdefghij " 20]
        \\.e icursor 0
        \\update
    );
    const f0 = try h.eval(".e xview");
    try t.expect(std.mem.startsWith(u8, f0, "0.0 0."));
    try t.expectEqualStrings(f0, try h.eval(".s get"));
    try t.expectEqualStrings("bad entry index \"moveto\"", try h.evalError(".e xview moveto"));
    try t.expectEqualStrings("wrong # args: should be \".e xview scroll number units|pages\"", try h.evalError(".e xview scroll 1"));
    try t.expectEqualStrings("bad argument \"foo\": must be units or pages", try h.evalError(".e xview scroll 1 foo"));
    try t.expectEqualStrings("expected floating-point number but got \"x\"", try h.evalError(".e xview moveto x"));
    try t.expectEqualStrings("expected integer but got \"x\"", try h.evalError(".e xview scroll x units"));
    try t.expectEqualStrings("unknown option \"1\": must be moveto or scroll", try h.evalError(".e xview 1 2 3"));
    try t.expectEqualStrings("-xscrollcommand xScrollCommand ScrollCommand {} {.s set}", try h.eval(".e configure -xscrollcommand"));
    // moveto: the view goes there at once for xview, and the scrollbar follows.
    _ = try h.eval(".e xview moveto 0.5; update");
    try t.expect(std.mem.startsWith(u8, try h.eval(".e xview"), "0.5 "));
    try t.expectEqualStrings(try h.eval(".e xview"), try h.eval(".s get"));
    // The end: the last fraction is 1.
    _ = try h.eval(".e xview moveto 1; update");
    const end = try h.eval(".e xview");
    try t.expect(std.mem.endsWith(u8, end, " 1.0"));
    // xview index: the character goes to the left edge, and scroll by units.
    _ = try h.eval(".e xview 0; .e xview scroll 3 units; update");
    const s3 = try h.eval(".e xview");
    try t.expect(!std.mem.startsWith(u8, s3, "0.0 "));
    // A drag of the thumb scrolls the entry.
    _ = try h.eval(".e xview moveto 0; update");
    const sb = h.app.find(".s").?;
    const y: f32 = @floatFromInt(sb.geom.y + @divTrunc(sb.geom.h, 2));
    h.head.pointerMove(h.win, 10, y);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, 40, y);
    try h.update();
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expect(!std.mem.startsWith(u8, try h.eval(".e xview"), "0.0 "));
    try t.expectEqualStrings(try h.eval(".e xview"), try h.eval(".s get"));
    // Typing moves the view back to the caret.
    _ = try h.eval(".e icursor 0; update");
    try t.expect(std.mem.startsWith(u8, try h.eval(".e xview"), "0.0 "));
}

test "scrollbar: moveto eases, fine steps glide, and a replace starts from the shown place" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // The moves of the test stand for those of an input event: only
    // they glide (scroll.zig).
    h.app.input += 1;
    defer h.app.input -= 1;
    _ = try h.eval(
        \\entry .e -width 10
        \\pack .e
        \\.e insert 0 [string repeat "abcdefghij " 40]
        \\.e icursor 0
        \\update
    );
    var v: scroll.View = .{ .total = 1000, .visible = 100 };
    const w = h.app.find(".e").?;
    // The end state at once, a point in the middle at a fixed time.
    v.moveTo(w, 500, scroll.step_us);
    try t.expectEqual(@as(f64, 500), v.pos);
    try t.expectEqual(@as(f64, 0), v.shown(w));
    h.head.advance(80);
    const mid = v.shown(w);
    try t.expect(mid > 250 and mid < 500);
    // A replace during the move starts from the shown place.
    v.moveTo(w, 0, scroll.step_us);
    try t.expectEqual(mid, v.shown(w));
    h.head.advance(200);
    try t.expectEqual(@as(f64, 0), v.shown(w));
    // Fine steps: the view glides on past the sum of the steps.
    var k: usize = 0;
    while (k < 5) : (k += 1) {
        v.scrollBy(w, 10, true);
        h.head.advance(16);
    }
    try t.expect(v.pos > 50);
    h.head.advance(1000);
    try t.expectEqual(v.pos, v.shown(w));
    // A coarse step has no glide.
    const before = v.pos;
    v.scrollBy(w, 40, false);
    try t.expectEqual(before + 40, v.pos);
}

test "scrollbar: with the momentum of the system, fine steps move the view at once and add no glide" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // The moves of the test stand for those of an input event: only
    // they glide (scroll.zig).
    h.app.input += 1;
    defer h.app.input -= 1;
    _ = try h.eval("entry .e; pack .e; update");
    const w = h.app.find(".e").?;
    // A fling as a browser gives it on a Mac trackpad: a wheel event in
    // each frame, the fingers, then the momentum of the system, which
    // decays to nothing. A native view is at the sum of the deltas in
    // each frame (ztk#824).
    const deltas = [_]f64{ 8, 22, 41, 58, 64, 60, 52, 45, 39, 33, 28, 24, 20, 17, 14, 12, 10, 8, 6, 5, 4, 3, 2, 2, 1, 1, 1 };
    var own: scroll.View = .{ .total = 100_000, .visible = 600 };
    h.head.system_momentum = false;
    var own_sum: f64 = 0;
    for (deltas) |d| {
        own.scrollBy(w, d, true);
        own_sum += d;
        h.head.advance(16);
    }
    h.head.advance(1000);
    // With a glide of its own, the view goes on past the end of the fling.
    try t.expect(own.shown(w) > own_sum + 10);
    var v: scroll.View = .{ .total = 100_000, .visible = 600 };
    h.head.system_momentum = true;
    var sum: f64 = 0;
    for (deltas) |d| {
        v.scrollBy(w, d, true);
        sum += d;
        try t.expectEqual(sum, v.shown(w));
        h.head.advance(16);
    }
    h.head.advance(1000);
    try t.expectEqual(sum, v.shown(w));
    // The view stops at an end, as a native view does.
    v.scrollBy(w, 200_000, true);
    try t.expectEqual(@as(f64, 100_000 - 600), v.shown(w));
    // A coarse step of a mouse wheel still eases.
    v.scrollBy(w, -300, false);
    try t.expect(v.shown(w) > v.pos);
}

test "scrollbar: the render thread moves the thumb and the entry with the pointer" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\entry .e -width 10 -xscrollcommand {.s set}
        \\scrollbar .s -orient horizontal -command {.e xview}
        \\pack .e .s -fill x
        \\.e insert 0 [string repeat "abcdefghij " 20]
        \\.e icursor 0
        \\update
    );
    const sb = h.app.find(".s").?;
    const y: f32 = @floatFromInt(sb.geom.y + @divTrunc(sb.geom.h, 2));
    h.head.pointerMove(h.win, 10, y);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, 12, y);
    try h.update();
    const fr = h.app.render.last orelse return error.SkipZigTest;
    // Two drags: the thumb (gain 1) and the text of the entry (a negative gain).
    var thumb = false;
    var content = false;
    for (fr.drags.items) |d| {
        if (d.gain == 1) thumb = true;
        if (d.gain < 0) content = true;
    }
    try t.expect(thumb and content);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expect(h.app.scroll_link == null);
    _ = scene;
}

test "scrollbar: a scroll shows the thumb, and a change of the size of the view does not" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("scrollbar .s -orient vertical; pack .s -fill y; update");
    const w = h.app.find(".s").?;
    // A new scrollbar shows its thumb for a moment; this test starts after.
    w.state.scrolling = false;
    // The first fractions and a resize of the view: no thumb (ztk#714).
    _ = try h.eval(".s set 0 0.4");
    try t.expect(!w.state.scrolling);
    _ = try h.eval(".s set 0 0.6");
    try t.expect(!w.state.scrolling);
    // A scroll: the view moves with the same size.
    _ = try h.eval(".s set 0.2 0.8");
    try t.expect(w.state.scrolling);
}

test "scrollbar: a list stretches past its end under a trackpad and springs back" {
    // ztk#1074: the elastic edge of AppKit. The pixels past the top show
    // as a band that grows slower than the steps, and the band springs
    // back when the steps stop.
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // The moves of the test stand for those of an input event: only
    // they glide (scroll.zig).
    h.app.input += 1;
    defer h.app.input -= 1;
    _ = try h.eval("listbox .l -height 5; pack .l; for {set i 0} {$i < 50} {incr i} {.l insert end item$i}; update");
    const w = h.app.find(".l").?;
    var view: scroll.View = .{ .total = 1000, .visible = 100, .elastic = true };
    const v = &view;
    h.head.system_momentum = true;
    var last: f64 = 0;
    for (0..6) |_| {
        v.scrollBy(w, -20, true);
        const s = v.shown(w);
        try t.expectEqual(@as(f64, 0), v.pos);
        try t.expect(s < last and s > -v.visible);
        last = s;
        h.head.advance(16);
    }
    // The band grows slower than the steps.
    try t.expect(last > -120);
    // A step back uses up the stretch first.
    v.scrollBy(w, 10, true);
    try t.expect(v.shown(w) > last and v.pos == 0);
    h.head.advance(scroll.settle_us / 1000 + scroll.spring_us / 2000);
    const mid = v.shown(w);
    try t.expect(mid < 0 and mid > last);
    h.head.advance(scroll.spring_us / 1000);
    try t.expectEqual(@as(f64, 0), v.shown(w));
    // Reduce motion stops the view at the end.
    _ = try h.eval("ztk::animate reduce 1");
    v.scrollBy(w, -50, true);
    try t.expectEqual(@as(f64, 0), v.shown(w));
}

/// The first row of the image with dark text in the box of a widget.
fn firstInk(h: *Harness, path: []const u8) usize {
    const img = h.head.image(h.win).?;
    const g = h.app.find(path).?.geom;
    var y: usize = @intCast(g.y);
    while (y < @as(usize, @intCast(g.y + g.h))) : (y += 1) {
        var x: usize = @intCast(g.x);
        while (x < @as(usize, @intCast(g.x + g.w))) : (x += 1) {
            if (img.pixels[(y * img.width + x) * 4] < 0x80) return y;
        }
    }
    return 0;
}

test "scrollbar: a listbox stretches under <TouchpadScroll> and stops for yview" {
    // ztk#1074: the pixels of a trackpad stretch a list past its top, and
    // `yview scroll` from a script stops at the top.
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("listbox .l -height 5 -borderwidth 0 -highlightthickness 0; pack .l; for {set i 0} {$i < 50} {incr i} {.l insert end item$i}; update");
    h.head.system_momentum = true;
    const ink = firstInk(&h, ".l");
    _ = try h.eval(".l yview scroll -40 pixels; update");
    try t.expectEqual(ink, firstInk(&h, ".l"));
    _ = try h.eval("ztk::inject . pan 10 10 0 -40");
    try h.update();
    try t.expect(!h.app.in_touchpad);
    try t.expectEqualStrings("0.0 0.1", try h.eval(".l yview"));
    const down = firstInk(&h, ".l");
    try t.expect(down > ink + 5 and down < ink + 40);
    h.head.advance(1000);
    try h.update();
    try t.expectEqual(ink, firstInk(&h, ".l"));
}

test "scrollbar: a recorded gesture of a trackpad scrolls 1:1 with the direction lock (ztk#1957)" {
    // The deltas of a two-finger swipe down on a Mac trackpad, with a
    // drift of the fingers to the side, and the momentum of AppKit after
    // it: each frame moves the canvas by the delta of its step, on one axis.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval("canvas .c -width 200 -height 200 -scrollregion {0 0 2000 4000} -xscrollincrement 1 -yscrollincrement 1 -highlightthickness 0 -borderwidth 0; pack .c; update");
    h.head.pointerMove(h.win, 100, 100);
    const gesture = [_][2]f32{ .{ 1, 6 }, .{ 2, 10 }, .{ 3, 14 }, .{ 2, 12 }, .{ 1, 8 }, .{ 3, 6.5 }, .{ 1, 4.5 }, .{ 0.5, 2.5 }, .{ 0.5, 1.5 } };
    var y: f64 = 0;
    for (gesture) |d| {
        h.head.pointerPan(h.win, d[0], d[1]);
        try h.update();
        h.head.advance(16);
        y += d[1];
        try t.expectEqualStrings("0.0", try h.eval(".c canvasx 0"));
        const shown = try std.fmt.parseFloat(f64, try h.eval(".c canvasy 0"));
        try t.expectEqual(@trunc(y), shown);
    }
    // A pause ends the gesture: the next one may go across.
    h.head.advance(300);
    h.head.pointerPan(h.win, 20, 3);
    try h.update();
    try t.expectEqualStrings("20.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("65.0", try h.eval(".c canvasy 0"));
}

test "scrollbar: the band of the elastic edge holds until the fingers lift (ztk#1957)" {
    // AppKit gives the phases of a gesture. A list pulled past its top
    // keeps the band while the fingers rest on the trackpad, and springs
    // back after they lift, as an NSScrollView does.
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("listbox .l -height 5 -borderwidth 0 -highlightthickness 0; pack .l; for {set i 0} {$i < 50} {incr i} {.l insert end item$i}; update");
    h.head.system_momentum = true;
    const ink = firstInk(&h, ".l");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerPanPhase(h.win, 0, 0, .may_begin);
    h.head.pointerPanPhase(h.win, 0, -40, .began);
    try h.update();
    const down = firstInk(&h, ".l");
    try t.expect(down > ink + 5 and down < ink + 40);
    // The fingers rest for longer than the settle and the spring.
    h.head.advance(@intCast((scroll.settle_us + scroll.spring_us) / 1000 + 200));
    try h.update();
    try t.expectEqual(down, firstInk(&h, ".l"));
    // The lift lets the band spring back.
    h.head.pointerPanPhase(h.win, 0, 0, .ended);
    try h.update();
    h.head.advance(1000);
    try h.update();
    try t.expectEqual(ink, firstInk(&h, ".l"));
    try t.expect(!h.app.touch_held);
}

test "scrollbar: a new gesture of AppKit picks its own axis at once (ztk#1957)" {
    // With the phases of AppKit, the direction lock ends with the
    // gesture: a sideways gesture 50 ms after a vertical one goes
    // across, where the gap of 200 ms with no phases keeps it vertical.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval("canvas .c -width 200 -height 200 -scrollregion {0 0 2000 4000} -xscrollincrement 1 -yscrollincrement 1 -highlightthickness 0 -borderwidth 0; pack .c; update");
    h.head.pointerMove(h.win, 100, 100);
    h.head.pointerPanPhase(h.win, 1, 10, .began);
    h.head.pointerPanPhase(h.win, 1, 10, .changed);
    h.head.pointerPanPhase(h.win, 0, 0, .ended);
    try h.update();
    try t.expectEqualStrings("0.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("20.0", try h.eval(".c canvasy 0"));
    h.head.advance(50);
    h.head.pointerPanPhase(h.win, 0, 0, .may_begin);
    h.head.pointerPanPhase(h.win, 10, 1, .began);
    h.head.pointerPanPhase(h.win, 10, 1, .changed);
    try h.update();
    try t.expectEqualStrings("20.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("20.0", try h.eval(".c canvasy 0"));
    // The same steps with no phases: the lock of the vertical gesture
    // holds for 200 ms.
    h.head.advance(300);
    h.head.pointerPan(h.win, 1, 10);
    try h.update();
    h.head.advance(50);
    h.head.pointerPan(h.win, 10, 1);
    try h.update();
    try t.expectEqualStrings("20.0", try h.eval(".c canvasx 0"));
    try t.expectEqualStrings("31.0", try h.eval(".c canvasy 0"));
}

test "scrollbar: a scroll moves a scrolled frame with no slide of the layout (ztk#1957)" {
    // A frame in a canvas, as a scrolled frame of place: a scroll moves the
    // widgets at once, where a move by the layout slides over 120 ms.
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval("frame .f -width 200 -height 200; pack .f; frame .f.in -width 200 -height 2000 -background #ff0000; place .f.in -x 0 -y 0; bind .f.in <TouchpadScroll> {lassign [tk::PreciseScrollDeltas %D] dx dy; place .f.in -y [expr {[winfo y .f.in] + $dy}]}; update");
    try h.update();
    h.head.pointerMove(h.win, 100, 100);
    h.head.pointerPan(h.win, 0, 40);
    try h.update();
    try t.expectEqualStrings("-40", try h.eval("winfo y .f.in"));
    try t.expect(h.app.find(".f.in").?.slide == null);
}

test "scrollbar: the render thread moves content no further than its paint covers the view" {
    const q = struct {
        fn at(y: f32, h: f32) scene.Quad {
            const z: [4]f32 = .{ 0, 0, 0, 0 };
            return .{ .rect = .{ 0, y, 100, h }, .clip = .{ 0, 100, 100, 200 }, .radii = z, .border = z, .fill = z, .border_color = z, .uv = z, .params = z, .fill2 = z, .kind = 0 };
        }
    };
    // A text paints only its lines in the view (y 100 to 300), and one
    // line more: with a gain of -50 per pointer pixel, the pointer may move
    // only 16/50 down before the last line leaves the bottom of the view.
    const text = [_]scene.Quad{ q.at(100, 16), q.at(116, 184), q.at(300, 16) };
    const r = scroll.dragRange(&text, 1, -50, -40, 120);
    try t.expectApproxEqAbs(@as(f32, 0), r[0], 1e-6);
    try t.expectApproxEqAbs(@as(f32, 16.0 / 50.0), r[1], 1e-6);
    // A canvas paints all of its items, 2000 pixels from y 100: the
    // pointer keeps its range.
    const canvas = [_]scene.Quad{ q.at(100, 1000), q.at(1100, 1000) };
    const c = scroll.dragRange(&canvas, 1, -10, -40, 120);
    try t.expectApproxEqAbs(@as(f32, 0), c[0], 1e-6);
    try t.expectApproxEqAbs(@as(f32, 120), c[1], 1e-6);
    // Content shorter than the view does not jump: 0 stays in the range.
    const short = [_]scene.Quad{q.at(100, 50)};
    const z = scroll.dragRange(&short, 1, -50, -40, 120);
    try t.expect(z[0] <= 0 and z[1] >= 0);
    // A quad with no clip gives no view: the range stays.
    var free = text;
    free[1].clip = scene.no_clip;
    const f = scroll.dragRange(&free, 1, -50, -40, 120);
    try t.expectEqual(@as(f32, -40), f[0]);
    try t.expectEqual(@as(f32, 120), f[1]);
}

test "scroll: the momentum of a flick at an end gives a short band that springs back when it slows (#2378)" {
    var v: scroll.View = .{ .elastic = true };
    v.setSize(1000, 100);
    // A flick at the top: steps of 30 pixels each 16 ms, then a momentum
    // of 60 steps that slow down by 5 % each, as the wheel events of a
    // browser after a lift.
    var now: i64 = 0;
    var d: f64 = -30;
    for (0..4) |_| {
        scroll.stretchBy(&v, v.pos, d, now);
        now += 16_000;
    }
    const fast_end = now - 16_000;
    for (0..60) |_| {
        d *= 0.95;
        scroll.stretchBy(&v, v.pos, d, now);
        now += 16_000;
    }
    // The stretch is bound by the speed of the flick.
    try std.testing.expect(v.stretch < 0);
    try std.testing.expect(-v.stretch <= 30 * scroll.bounce_k);
    // The wait of settle_us started when the steps fell under half of
    // their speed, after 14 steps of momentum, and before the last step.
    try std.testing.expect(v.stretch_us < fast_end + 16 * 16_000);
    try std.testing.expect(v.stretch_us >= fast_end);
    // A step back toward the content uses up the stretch first.
    const s0 = v.stretch;
    scroll.stretchBy(&v, v.pos, 10, now);
    try std.testing.expectApproxEqAbs(s0 + 10, v.stretch, 1e-9);
    try std.testing.expectEqual(@as(f64, 0), v.pos);
}

test "scroll: a flick with no phases bounces once, and a new push stretches again" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.head.system_momentum = true;
    h.app.input += 1;
    defer h.app.input -= 1;
    _ = try h.eval("listbox .l; pack .l; update");
    const w = h.app.find(".l").?;
    var v: scroll.View = .{ .total = 1000, .visible = 100, .elastic = true };
    // The momentum of a browser in whole pixels, down to one pixel.
    var d: f64 = -30;
    for (0..60) |_| {
        v.scrollBy(w, @min(@round(d), -1), true);
        _ = v.shown(w);
        d *= 0.93;
        h.head.advance(16);
    }
    try t.expectEqual(@as(f64, 0), v.shown(w));
    // The next flick comes with no pause.
    v.scrollBy(w, -20, true);
    try t.expect(v.shown(w) < -5);
}

test "scroll: the fingers pull a view past the bound of a flick, and the lift does not jump" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval("listbox .l -height 10 -borderwidth 0 -highlightthickness 0; pack .l; for {set i 0} {$i < 50} {incr i} {.l insert end item$i}; update");
    const ink = firstInk(&h, ".l");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerPanPhase(h.win, 0, 0, .may_begin);
    for (0..30) |i| {
        h.head.pointerPanPhase(h.win, 0, -3, if (i == 0) .began else .changed);
        try h.update();
        h.head.advance(16);
    }
    const down = firstInk(&h, ".l");
    try t.expect(down > ink + 25);
    h.head.pointerPanPhase(h.win, 0, 0, .ended);
    h.head.pointerPanPhase(h.win, 0, -2, .momentum);
    try h.update();
    try t.expect(firstInk(&h, ".l") + 1 >= down);
    h.head.advance(1000);
    try h.update();
    try t.expectEqual(ink, firstInk(&h, ".l"));
}

test "scroll: the wheel of a mouse in parts of a line glides in a list and does not stretch it" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval("listbox .l -height 5; pack .l; for {set i 0} {$i < 50} {incr i} {.l insert end item$i}; update");
    h.head.pointerMove(h.win, 10, 10);
    h.head.pointerScroll(h.win, 0, -0.3);
    try h.update();
    const d: *@import("../widgets/listbox.zig").Data = @ptrCast(@alignCast(h.app.find(".l").?.data));
    const v = &d.vy;
    try t.expectEqual(@as(f64, 0), v.stretch);
    h.head.pointerScroll(h.win, 0, 0.3);
    try h.update();
    try t.expect(v.moving);
}

test "scroll: a flick goes on when the row under the pointer is deleted" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval(
        \\ztk::style add {.page { display: flex; flex-direction: column; overflow-y: auto; } .page > Frame { flex-shrink: 0; }}
        \\frame .p; ztk::class .p add page; place .p -x 0 -y 0 -width 200 -height 200
        \\for {set i 0} {$i < 40} {incr i} { frame .p.r$i -height 50 -width 100 }
        \\update
    );
    h.head.pointerMove(h.win, 50, 100);
    h.head.pointerPanPhase(h.win, 0, 0, .may_begin);
    h.head.pointerPanPhase(h.win, 0, 10, .began);
    try h.update();
    _ = try h.eval("destroy .p.r2");
    h.head.pointerPanPhase(h.win, 0, 10, .changed);
    try h.update();
    try t.expectEqualStrings("0 20", try h.eval("flex scroll .p"));
}

test "ttk::scrollbar: the size of each theme of Tk 9.1 (ztk#2387)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try h.it.setTclVersion(.v9_1);
    // The sizes that wish 9.1.0 gives at tk scaling 1.3333.
    try std.testing.expectEqualStrings("default 15 38 clam 15 45 alt 16 38 classic 14 36", try h.eval(
        \\tk scaling 1.3333
        \\set r {}
        \\foreach th {default clam alt classic} {
        \\    ttk::style theme use $th
        \\    destroy .s; ttk::scrollbar .s
        \\    lappend r $th [winfo reqwidth .s] [winfo reqheight .s]
        \\}
        \\ttk::style theme use default
        \\set r
    ));
}

test "scrollbar: min-width and min-height of a sheet set the thickness (ztk#1074)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Scrollbar { min-width: 17px; min-height: 17px; }}");
    _ = try h.eval("scrollbar .v; scrollbar .h -orient horizontal; pack .v -side right -fill y; pack .h -side bottom -fill x; update");
    try t.expectEqualStrings("17 17", try h.eval("list [winfo reqwidth .v] [winfo reqheight .h]"));
    // A thinner minimum leaves the size of -width.
    _ = try h.eval("ztk::style add {Scrollbar { min-width: 4px; min-height: 4px; }}; update");
    try t.expectEqualStrings("13", try h.eval("winfo reqwidth .v"));
}

test "scrollbar: the width of the part arrow of a sheet gives arrows on the hover (ztk#1079)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Scrollbar:hover::arrow { width: 12px; color: #000000; }}");
    _ = try h.eval("ttk::scrollbar .v; place .v -x 0 -y 0 -width 16 -height 200; .v set 0.25 0.5; update");
    // At rest the trough runs to the ends.
    try t.expectEqualStrings("trough", try h.eval(".v identify 8 3"));
    // On the hover each end has an arrow of 12 pixels.
    _ = try h.eval("ztk::inject . motion 8 100; update");
    try t.expectEqualStrings("uparrow", try h.eval(".v identify 8 3"));
    try t.expectEqualStrings("downarrow", try h.eval(".v identify 8 196"));
    try t.expectEqualStrings("trough", try h.eval(".v identify 8 14"));
}

test "scrollbar: a <MouseWheel> binding of a canvas gets a trackpad scroll before the class binding (ztk#2426)" {
    // A map zooms with <MouseWheel> on the widget. The class Canvas binds
    // <TouchpadScroll>, and the first tag that binds one of the two forms
    // takes the scroll: here the widget, as <MouseWheel>.
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c -width 200 -height 200 -highlightthickness 0 -borderwidth 0; pack .c; set ::z {}; bind .c <MouseWheel> {lappend ::z %D}; update");
    h.head.pointerMove(h.win, 100, 100);
    h.head.pointerPan(h.win, 0, 40);
    try h.update();
    try t.expectEqualStrings("-48", try h.eval("set ::z"));
    // A binding of <TouchpadScroll> on the widget keeps the pixels.
    _ = try h.eval("set ::z {}; bind .c <TouchpadScroll> {lappend ::z touch}");
    h.head.advance(300);
    h.head.pointerPan(h.win, 0, 40);
    try h.update();
    try t.expectEqualStrings("touch", try h.eval("set ::z"));
    // A widget that binds only <Control-MouseWheel> leaves a plain scroll
    // to the class: the canvas with a scroll region pans.
    _ = try h.eval("bind .c <TouchpadScroll> {}; bind .c <MouseWheel> {}; bind .c <Control-MouseWheel> {lappend ::z zoom}; .c configure -scrollregion {0 0 2000 2000} -yscrollincrement 1; set ::z {}");
    h.head.advance(300);
    h.head.pointerPan(h.win, 0, 40);
    try h.update();
    try t.expectEqualStrings("", try h.eval("set ::z"));
    try t.expectEqualStrings("40.0", try h.eval(".c canvasy 0"));
}

test "scrollbar: a thumb drag of a long text paints a window of lines above and below, so the render thread moves the text that far (ztk#2321)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -height 10 -width 30 -yscrollcommand {.s set}
        \\scrollbar .s -command {.t yview}
        \\pack .s -side right -fill y
        \\pack .t -side left
        \\for {set i 0} {$i < 2000} {incr i} { .t insert end "line $i\n" }
        \\.t yview moveto 0.5
        \\update
    );
    const sb = h.app.find(".s").?;
    const tw = h.app.find(".t").?;
    const x: f32 = @floatFromInt(sb.geom.x + @divTrunc(sb.geom.w, 2));
    const sy = try h.eval("for {set y 0} {$y < [winfo height .s]} {incr y} { if {[.s identify 6 $y] eq \"slider\"} break }; set y");
    const y: f32 = @floatFromInt(sb.geom.y + try std.fmt.parseInt(i32, sy, 10));
    h.head.pointerMove(h.win, x, y);
    h.head.pointerButton(h.win, 1, true);
    try h.update();
    h.head.pointerMove(h.win, x, y - 20);
    try h.update();
    h.head.pointerMove(h.win, x, y - 40);
    try h.update();
    const fr = h.app.render.last orelse return error.SkipZigTest;
    var range: f32 = 0;
    var gain: f32 = 0;
    for (fr.drags.items) |d| if (d.gain < 0) {
        range = d.hi - d.lo;
        gain = d.gain;
    };
    try t.expect(gain < 0);
    // The text may move by at least most of a window each way.
    const win_h: f32 = @floatFromInt(tw.geom.h);
    try t.expect(range * -gain >= win_h);
    h.head.pointerButton(h.win, 1, false);
    try h.update();
    try t.expect(h.app.scroll_link == null);
}

test "scrollbar: a smooth scroll of a text by the wheel moves on the render thread, with the lines of its start and its end (ztk#2321)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -height 10 -width 30
        \\pack .t
        \\for {set i 0} {$i < 2000} {incr i} { .t insert end "line $i\n" }
        \\.t yview moveto 0.5
        \\update
    );
    h.head.pointerMove(h.win, 20, 20);
    h.head.pointerScroll(h.win, 0, -1);
    try h.update();
    const f = h.app.render.last orelse return error.SkipZigTest;
    // One move for the render thread, and the quads past the view.
    try t.expect(f.anims.items.len >= 1);
    const tw = h.app.find(".t").?;
    const top: f32 = @as(f32, @floatFromInt(tw.geom.y)) * h.win.scale;
    const bottom: f32 = @as(f32, @floatFromInt(tw.geom.y + tw.geom.h)) * h.win.scale;
    var past = false;
    for (f.scene.quads.items) |q| if (q.rect[1] >= bottom or q.rect[1] + q.rect[3] <= top) {
        past = true;
    };
    try t.expect(past);
}
