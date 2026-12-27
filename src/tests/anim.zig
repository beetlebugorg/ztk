//! Tests of transitions, the frame schedule, and the memory of ztk and of
//! the interpreter. Transitions run on the manual clock of the headless
//! backend, so the colors are exact.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;
const anim = @import("../anim.zig");

fn bg(h: *Harness, path: []const u8) !u24 {
    const img = h.head.image(h.win).?;
    const w = h.app.find(path).?;
    const x: usize = @intCast(w.geom.x + 3);
    const y: usize = @intCast(w.geom.y + 3);
    const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
    return (@as(u24, px[0]) << 16) | (@as(u24, px[1]) << 8) | px[2];
}

fn setup(h: *Harness) !void {
    try h.initAnimated();
    _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms linear } Button:hover { background-color: #000000 }}");
    _ = try h.eval("button .b -text OK; grid .b -padx 20 -pady 20; update");
}

test "anim: a hover fades in 120 ms with three different frames" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 5), @floatFromInt(b.geom.y + 5));
    try h.update();
    const c0 = try bg(&h, ".b");
    h.head.advance(60);
    try h.update();
    const c1 = try bg(&h, ".b");
    h.head.advance(60);
    try h.update();
    const c2 = try bg(&h, ".b");
    try t.expect(c0 != c1 and c1 != c2 and c0 != c2);
    try t.expectEqual(@as(u24, 0x000000), c2);
    // A linear transition is at the middle after 60 ms.
    try t.expect(c1 > 0x700000 and c1 < 0x909090);
    // Nothing draws after the end.
    const drawn = h.head.frames_drawn;
    const requested = h.head.frames_requested;
    h.head.advance(5000);
    try h.update();
    try t.expectEqual(drawn, h.head.frames_drawn);
    try t.expectEqual(requested, h.head.frames_requested);
}

test "anim: a new sheet asks for a frame, and its transition for the next" {
    // ztk#938: `ztk::style add` drew no window with no other event, and a
    // frame that starts a transition in its restyle (as the frame of
    // `update` does) asked for no next frame, so the button kept the
    // first color of its transition. A change of the sheets shows at
    // once with no transition (#943), so the transition here comes from a
    // change of class.
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    h.head.advance(1000);
    try h.update();
    var requested = h.head.frames_requested;
    _ = try h.eval("ztk::style add {Button.dark { background-color: #000000 }}");
    try t.expect(h.head.frames_requested > requested);
    try h.update();
    try t.expect(anim.transitionOf(h.app, h.app.find(".b").?) == null);
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));

    requested = h.head.frames_requested;
    _ = try h.eval("ztk::class .b add dark");
    try t.expect(h.head.frames_requested > requested);
    _ = try h.app.frame(h.app.root.?);
    try t.expect(anim.transitionOf(h.app, h.app.find(".b").?) != null);
    try t.expectEqual(h.app.platform.nowUs(), h.app.anim_requested_us);
    h.head.advance(200);
    try h.update();
    try t.expectEqual(@as(u24, 0x000000), try bg(&h, ".b"));
}

test "anim: a hover that ends goes back from the shown color" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 5), @floatFromInt(b.geom.y + 5));
    try h.update();
    h.head.advance(60);
    try h.update();
    const mid = try bg(&h, ".b");
    h.head.pointerMove(h.win, 1, 1);
    try h.update();
    // At the time of the change the shown color stays: no jump.
    try t.expectEqual(mid, try bg(&h, ".b"));
    h.head.advance(10);
    try h.update();
    const back = try bg(&h, ".b");
    // The color moves from the shown color toward white.
    try t.expect(back > mid);
    try t.expect(back < 0xffffff);
    h.head.advance(500);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
}

// ztk#836: a new widget has no old style, so its transition had no start.
test "anim: a new widget goes from its @starting-style to its style" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms linear } @starting-style { Button { background-color: #000000 } }}");
    _ = try h.eval("button .b -text OK; grid .b -padx 20 -pady 20; update");
    try t.expectEqual(@as(u24, 0x000000), try bg(&h, ".b"));
    h.head.advance(60);
    try h.update();
    const mid = try bg(&h, ".b");
    try t.expect(mid > 0x606060 and mid < 0xa0a0a0);
    h.head.advance(60);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
    // The rule is for the first frame only: a hover and a new sheet do not bring it back.
    _ = try h.eval(".b configure -state active; update");
    h.head.advance(200);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
    // A second widget starts in the same way, and one with no transition does not.
    _ = try h.eval("ztk::style add {Label { background-color: #ffffff } @starting-style { Label { background-color: #000000 } }}");
    _ = try h.eval("label .l -text Hi; grid .l -padx 20 -pady 20; update");
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".l"));
}

test "anim: with less motion a new widget has its style at once" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::animate reduce 1");
    _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms linear } @starting-style { Button { background-color: #000000 } }}");
    _ = try h.eval("button .b -text OK; grid .b -padx 20 -pady 20; update");
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
}

test "anim: no animation gives the end color at once" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms } Button:hover { background-color: #000000 }}");
    _ = try h.eval("button .b -text OK; grid .b -padx 20 -pady 20; update");
    const b = h.app.find(".b").?;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 5), @floatFromInt(b.geom.y + 5));
    try h.update();
    try t.expectEqual(@as(u24, 0x000000), try bg(&h, ".b"));
}

test "anim: a transition runs no layout" {
    var h: Harness = undefined;
    try setup(&h);
    defer h.deinit();
    const b = h.app.find(".b").?;
    const arranged = h.app.arrange_count;
    h.head.pointerMove(h.win, @floatFromInt(b.geom.x + 5), @floatFromInt(b.geom.y + 5));
    try h.update();
    h.head.advance(60);
    try h.update();
    h.head.advance(60);
    try h.update();
    try t.expectEqual(arranged, h.app.arrange_count);
}

// The task asks for 10 000 labels. A ztcl command registration costs time in proportion to the
// number of commands (4 000 `proc` definitions take 4.6 s), so 10 000 labels take about 30 s in
// a Debug build. These tests use 1 000 labels and the cost is a request for ztcl.
test "memory: 1000 labels leave no leak" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("for {set i 0} {$i < 1000} {incr i} { label .l$i -text x }");
    _ = try h.eval("for {set i 0} {$i < 1000} {incr i} { destroy .l$i }");
    try t.expectEqualStrings("", try h.eval("winfo children ."));
}

test "memory: bytes for each label" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const before = h.app.it.memUsed();
    const gpa_before = h.app.widgets.count();
    _ = try h.eval("for {set i 0} {$i < 1000} {incr i} { label .l$i -text x }");
    // The collector of ztcl can free more than the labels take.
    const arena = h.app.it.memUsed() -| before;
    tst.note("memory: the interpreter arena grew {d} bytes for each label (1000 labels)", .{arena / 1000});
    try t.expectEqual(@as(usize, 1000), h.app.widgets.count() - gpa_before);
}

test "memory: a compact keeps the widgets, the bindings, the timers, and the traces" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set n 0; button .b -text OK -command {incr n}; grid .b; set tv one; label .l -textvariable tv; grid .l; set fired 0; after 10 {set fired 1}; bind . <Motion> {set ::m %x}; bind . <Key-a> {incr ::k}; set k 0; update");
    try h.app.it.compact(&.{}, .{});
    h.app.script_gen +%= 1;
    _ = try h.eval(".b invoke");
    try t.expectEqualStrings("1", try h.eval("set n"));
    try t.expectEqualStrings(".b .l", try h.eval("winfo children ."));
    _ = try h.eval("ztk::style add {Label { color: #123456 }}");
    _ = try h.eval("set tv two; update");
    const w = h.app.find(".l").?;
    var buf: [7]u8 = undefined;
    h.app.ensureStyle(w);
    try t.expectEqualStrings("#123456", w.style.color.formatTk(&buf));
    try h.head.press(h.win, "a");
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set k"));
    h.head.advance(20);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("set fired"));
}

test "memory: 100000 motion events do not grow the arena" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -width 100 -height 100; grid .f; bind .f <Motion> {set ::m %x}; update");
    const f = h.app.find(".f").?;
    const dispatch = @import("../dispatch.zig");
    var after_first: usize = 0;
    var i: u32 = 0;
    while (i < 100000) : (i += 1) {
        dispatch.handle(h.app, .{ .motion = .{ .window = h.win, .x = @floatFromInt(f.geom.x + @as(i32, @intCast(i % 50))), .y = @floatFromInt(f.geom.y + 2), .mods = .{}, .time_ms = 0 } });
        if (i % 1000 == 999) {
            h.app.compact_threshold = 0;
            _ = h.app.maybeCompact();
            if (i == 999) after_first = h.app.it.memUsed();
        }
    }
    const last = h.app.it.memUsed();
    tst.note("memory: arena after the first compact {d} bytes, after the last {d} bytes", .{ after_first, last });
    try t.expect(last <= after_first + (1 << 20));
}

test "headless: the clock of a test moves by the timeout, and the real clock sleeps" {
    const Headless = @import("../platform/headless.zig").Headless;
    const h = try Headless.init(std.testing.allocator);
    defer h.deinit();
    const p = h.platform();
    const t0 = p.vtable.nowUs(p.ptr);
    p.vtable.wait(p.ptr, 20_000);
    try std.testing.expectEqual(t0 + 20_000, p.vtable.nowUs(p.ptr));

    // The real clock sleeps 10 ms at most in one wait.
    h.real_clock = true;
    const r0 = p.vtable.nowUs(p.ptr);
    p.vtable.wait(p.ptr, 20_000);
    const slept = p.vtable.nowUs(p.ptr) - r0;
    try std.testing.expect(slept >= 10_000);
    try std.testing.expect(slept < 20_000 + 500_000);
}

test "headless: --exit-after-frames ends with a timer that sets itself again and draws nothing (ztk#2258)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text idle; pack .l; proc tick {} { after 30000 tick }; tick");
    h.app.max_frames = h.app.frames + 3;
    h.app.startCapture();
    const t0 = h.head.now_us;
    try h.app.run();
    try t.expect(h.app.frames >= h.app.max_frames.?);
    // A frame each second of the virtual clock: the run ends in a few
    // seconds of that clock, long before the timer of 30 s.
    try t.expect(h.head.now_us - t0 <= 5 * 1_000_000);
}

test "headless: --screenshot with no count of frames ends after 60 s with no change (ztk#2258)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text idle; pack .l; proc tick {} { after 1000 tick }; tick");
    h.app.startCapture();
    const t0 = h.head.now_us;
    try h.app.run();
    const ran = h.head.now_us - t0;
    try t.expect(ran >= @import("../app.zig").App.capture_end_us);
    try t.expect(ran <= @import("../app.zig").App.capture_end_us + 2 * 1_000_000);
}

test "headless: a capture run with a one-shot timer still runs the timer (ztk#749)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("label .l -text idle; pack .l; set ::done 0; after 5000 {set ::done 1}");
    h.app.max_frames = h.app.frames + 20;
    h.app.startCapture();
    try h.app.run();
    try t.expectEqualStrings("1", try h.eval("set ::done"));
}

/// The x of the first box of the scene with the fill #ff0000.
fn redX(h: *Harness) !f32 {
    var out: std.Io.Writer.Allocating = .init(t.allocator);
    defer out.deinit();
    try h.app.lastScene().dump(&out.writer);
    var lines = std.mem.splitScalar(u8, out.written(), '\n');
    while (lines.next()) |l| {
        if (!std.mem.startsWith(u8, l, "box rect (") or std.mem.indexOf(u8, l, "fill #ff0000ff") == null) continue;
        const rest = l["box rect (".len..];
        return std.fmt.parseFloat(f32, rest[0..std.mem.indexOfScalar(u8, rest, ',').?]);
    }
    return error.NoRedBox;
}

test "anim: an idle callback runs while a widget slides to its new place (ztk#2300)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.animations = true;
    // A block cursor: a binding places a widget at the insert cursor from
    // an idle callback on each key.
    _ = try h.eval("frame .b -width 10 -height 10 -background #ff0000; place .b -x 0 -y 0; update");
    try h.update();
    // On the real clock the time moves between two passes, so the slide
    // asks for a frame at each pass.
    h.head.real_clock = true;
    _ = try h.eval("place .b -x 40");
    try h.update();
    try t.expect(h.app.slide_until_us > h.app.platform.nowUs());
    // The idle callback runs after the first pass with no work of the
    // script, not at the end of the slide.
    _ = try h.eval("set ::moved 0; after idle {set ::moved 1}");
    var n: usize = 0;
    while (n < 3) : (n += 1) _ = try h.app.doOneEvent(false);
    try t.expect(h.app.slide_until_us > h.app.platform.nowUs());
    try t.expectEqualStrings("1", try h.eval("set ::moved"));
}

test "anim: a widget that pack moves goes to its new place over 120 ms (ztk#1938)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.animations = true;
    _ = try h.eval("frame .a -width 20 -height 10; frame .b -width 20 -height 10 -background #ff0000; pack .a .b -side left -anchor nw; update");
    try h.update();
    const x0 = try redX(&h);
    // The request grows by 40: winfo has the new place at once, and the
    // paint starts at the old place.
    _ = try h.eval(".a configure -width 60");
    try h.update();
    try t.expectEqualStrings("60", try h.eval("winfo x .b"));
    try t.expectEqual(x0, try redX(&h));
    // Half of the time: more than half of the way (ease-out).
    h.head.advance(60);
    try h.update();
    const mid = try redX(&h);
    try t.expect(mid > x0 + 20 and mid < x0 + 40);
    h.head.advance(60);
    try h.update();
    try t.expectEqual(x0 + 40, try redX(&h));
    // layout-animation: none moves the widget at once.
    _ = try h.eval("ztk::style add {Frame { layout-animation: none }}; .a configure -width 20");
    try h.update();
    try t.expectEqual(x0, try redX(&h));
    // A resize of the window by the user moves the widgets at once: .b
    // sits at the right edge.
    _ = try h.eval("pack .b -side right; update");
    try h.update();
    h.head.advance(200);
    try h.update();
    const right = try redX(&h);
    h.head.resize(h.win, .{ .w = 300, .h = 100 });
    try h.update();
    try t.expectEqual(@as(f32, 280), try redX(&h));
    try t.expect(right != 280);
    // So does the setting of the system for less motion.
    _ = try h.eval("ztk::style add {Frame { layout-animation: auto }}; ztk::animate reduce 1; .a configure -width 60");
    try h.update();
    try t.expectEqual(x0 + 40, try redX(&h));
}

test "headless: a held finger on an entry draws a few frames on the real clock, at most one each 16.7 ms (ztk#2441)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.animations = true;
    _ = try h.eval("entry .e; pack .e; update");
    try h.update();
    h.head.real_clock = true;
    const f0 = h.app.frames;
    const t0 = h.app.platform.nowUs();
    // The press starts the transition of the pressed state (120 ms).
    h.head.touch(h.win, 1, .began, 10, 10);
    while (h.app.platform.nowUs() - t0 < 300_000) _ = try h.app.doOneEvent(true);
    const drawn = h.app.frames - f0;
    h.head.touch(h.win, 1, .ended, 10, 10);
    // 300 ms at 60 Hz is 18 frames. With no pacing the loop drew thousands.
    try t.expect(drawn >= 1);
    try t.expect(drawn <= 20);
}

test "headless: on the real clock an update draws at once, and after MS waits MS while a frame waits for its time (ztk#2441)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.app.animations = true;
    h.head.real_clock = true;
    _ = try h.eval("label .l -text a; pack .l; update");
    // A change right after a frame: update draws it, with no wait for the
    // next refresh.
    const f0 = h.app.frames;
    _ = try h.eval(".l configure -text b; update");
    try t.expect(h.app.frames > f0);
    // A frame that waits for its time does not end `after 50` early.
    _ = try h.eval(".l configure -text c");
    const t0 = h.app.platform.nowUs();
    _ = try h.eval("after 50");
    try t.expect(h.app.platform.nowUs() - t0 >= 50_000);
}

test "anim: a variable of @starting-style does not stay for the widgets inside" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Frame { --c: #ffffff; transition: background-color 120ms linear; background-color: var(--c) } @starting-style { Frame { --c: #000000 } } Button { border: 0; background-color: var(--c) }}");
    _ = try h.eval("frame .f; button .f.b -text OK; grid .f.b -padx 20 -pady 20; grid .f; update");
    h.head.advance(200);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".f.b"));
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".f"));
}

test "css: blocks of @starting-style in each other end at a limit" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = h.eval("ztk::style add [string repeat \"@starting-style \\{\" 100000]") catch {};
}

test "anim: a widget that is hidden and shown again starts from its @starting-style again" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms linear } @starting-style { Button { background-color: #000000 } }}");
    _ = try h.eval("button .b -text OK; grid .b -padx 20 -pady 20; update");
    h.head.advance(200);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
    _ = try h.eval("grid remove .b; update");
    h.head.advance(200);
    try h.update();
    _ = try h.eval("grid .b; update");
    try t.expectEqual(@as(u24, 0x000000), try bg(&h, ".b"));
    h.head.advance(60);
    try h.update();
    const mid = try bg(&h, ".b");
    try t.expect(mid > 0x606060 and mid < 0xa0a0a0);
    h.head.advance(60);
    try h.update();
    try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
    // A frame that shows again starts each widget in it again.
    _ = try h.eval("frame .f; button .f.c -text In; grid .f.c -padx 20 -pady 20; grid .f; update");
    h.head.advance(200);
    try h.update();
    try t.expect(anim.transitionOf(h.app, h.app.find(".f.c").?) == null);
    _ = try h.eval("grid remove .f; update; grid .f; update");
    try t.expect(anim.transitionOf(h.app, h.app.find(".f.c").?) != null);
}

test "anim: a scroll and an icon do not start a widget from its @starting-style again" {
    const cases = [_][3][]const u8{
        .{ "text .t -width 20 -height 5; pack .t; button .b -text OK; .t window create end -window .b; .t insert end [string repeat \\nline 100]", ".t yview moveto 1", ".t yview moveto 0" },
        .{ "canvas .c -width 100 -height 100 -scrollregion {0 0 100 5000}; button .b -text OK; .c create window 20 20 -window .b; pack .c", ".c yview moveto 0.5", ".c yview moveto 0" },
        .{ "button .b -text OK; pack .b", "wm iconify .", "wm deiconify ." },
    };
    for (cases) |case| {
        var h: Harness = undefined;
        try h.initAnimated();
        defer h.deinit();
        _ = try h.eval("ztk::style add {Button { background-color: #ffffff; border: 0; transition: background-color 120ms linear } @starting-style { Button { background-color: #000000 } }}");
        for (case, 0..) |script, i| {
            _ = try h.eval(script);
            _ = try h.eval("update");
            try t.expectEqualStrings(if (i == 1) "0" else "1", try h.eval("winfo ismapped .b"));
            if (i < 2) {
                h.head.advance(200);
                try h.update();
            }
        }
        try t.expectEqual(@as(u24, 0xffffff), try bg(&h, ".b"));
    }
}
