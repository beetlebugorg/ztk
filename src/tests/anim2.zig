//! Tests of the animation engine of the widget stage: the timing of each
//! property, the delay, `@keyframes`, `ztk::animate`, reduced motion,
//! `ztk::clock`, and the transitions that the render thread moves while
//! the UI thread is busy. The headless clock is manual, so the colors at
//! a time are exact.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const anim = @import("../anim.zig");
const paint = @import("../paint.zig");
const host = @import("../sys/host.zig");
const t = std.testing;

fn pixel(h: *Harness, path: []const u8) u24 {
    const img = h.head.image(h.win).?;
    const w = h.app.find(path).?;
    const x: usize = @intCast(w.geom.x + 3);
    const y: usize = @intCast(w.geom.y + 3);
    const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
    return (@as(u24, px[0]) << 16) | (@as(u24, px[1]) << 8) | px[2];
}

fn red(c: u24) u8 {
    return @intCast(c >> 16);
}

test "anim2: a transition with a delay and its own timing for each property" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame.x { background-color: #000000; opacity: 1; transition: background-color 100ms linear 50ms, opacity 200ms steps(2) }
        \\  Frame.x.on { background-color: #ff0000; opacity: 0.5 }
        \\}
        \\frame .f -width 40 -height 40; ztk::class .f add x; pack .f; update
        \\ztk::class .f add on; update
    );
    const w = h.app.find(".f").?;
    // In the delay the color stays.
    h.head.advance(40);
    try h.update();
    try t.expectEqual(@as(u8, 0), anim.shown(h.app, w).background.r);
    // At the middle of the 100 ms after the delay, the color is in the middle.
    h.head.advance(60);
    try h.update();
    try t.expectEqual(@as(u8, 128), anim.shown(h.app, w).background.r);
    // steps(2) at 100 of 200 ms is the first step.
    try t.expectApproxEqAbs(@as(f32, 0.75), anim.shown(h.app, w).opacity, 0.001);
    // The scene that the renderer drew has the same color.
    // The pixel has the opacity 0.75 over the root color #f5f5f7: 128 * 0.75 + 245 * 0.25 = 157.
    try t.expectEqual(@as(u8, 157), red(pixel(&h, ".f")));
    h.head.advance(200);
    try h.update();
    try t.expectEqual(@as(u8, 255), anim.shown(h.app, w).background.r);
    try t.expectApproxEqAbs(@as(f32, 0.5), anim.shown(h.app, w).opacity, 0.001);
}

test "anim2: a change during a transition starts from the shown value" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame.x { background-color: #000000; transition: background-color 100ms linear }
        \\  Frame.x.on { background-color: #ff0000 }
        \\}
        \\frame .f -width 40 -height 40; ztk::class .f add x; pack .f; update
        \\ztk::class .f add on; update
    );
    const w = h.app.find(".f").?;
    h.head.advance(50);
    try h.update();
    const mid = anim.shown(h.app, w).background.r;
    _ = try h.eval("ztk::class .f remove on; update");
    try t.expectEqual(mid, anim.shown(h.app, w).background.r);
    h.head.advance(50);
    try h.update();
    try t.expectEqual(@as(u8, 64), anim.shown(h.app, w).background.r);
}

test "anim2: padding moves with the layout" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Label.x { padding: 0; border: 0; transition: padding 100ms linear }
        \\  Label.x.big { padding: 20px }
        \\}
        \\label .l -text {}; ztk::class .l add x; pack .l; update
        \\ztk::class .l add big; update
    );
    h.head.advance(50);
    try h.update();
    // An empty label has the width 0, so the width is the padding.
    try t.expectEqualStrings("20", try h.eval("winfo reqwidth .l"));
    h.head.advance(60);
    try h.update();
    try t.expectEqualStrings("40", try h.eval("winfo reqwidth .l"));
}

fn pixelAt(h: *Harness, path: []const u8, dx: i32) u24 {
    const img = h.head.image(h.win).?;
    const w = h.app.find(path).?;
    const x: usize = @intCast(w.geom.x + dx);
    const y: usize = @intCast(w.geom.y + 5);
    const px = img.pixels[(y * img.width + x) * 4 ..][0..3];
    return (@as(u24, px[0]) << 16) | (@as(u24, px[1]) << 8) | px[2];
}

test "anim2: translate moves the paint of a widget and its children, not its place" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame.x { translate: 0px; transition: translate 100ms linear }
        \\  Frame.x.on { translate: 40px 0px }
        \\  Frame.k { animation: nudge 100ms linear 1 }
        \\  @keyframes nudge { from { translate: 30px; } to { translate: 0px; } }
        \\}
        \\frame .f -width 40 -height 20 -background #ff0000; ztk::class .f add x
        \\frame .f.c -width 10 -height 10 -background #0000ff; place .f.c -x 0 -y 0
        \\pack .f -anchor w; update
        \\set x0 [winfo x .f]
        \\ztk::class .f add on; update
    );
    const w = h.app.find(".f").?;
    h.head.advance(50);
    try h.update();
    try t.expectApproxEqAbs(@as(f32, 20), anim.shown(h.app, w).translate[0], 0.01);
    // The box is 20 px to the right: its first pixels show the root, and
    // the child moved with it.
    try t.expect(red(pixelAt(&h, ".f", 3)) != 255);
    try t.expectEqual(@as(u24, 0x0000ff), pixelAt(&h, ".f", 23));
    try t.expectEqual(@as(u24, 0xff0000), pixelAt(&h, ".f", 33));
    h.head.advance(100);
    try h.update();
    try t.expectApproxEqAbs(@as(f32, 40), anim.shown(h.app, w).translate[0], 0.01);
    // The layout, winfo, and the hit tests keep the place of pack.
    try t.expectEqualStrings("1", try h.eval("expr {[winfo x .f] == $x0}"));
    // A keyframe animation starts at its first stop and ends at the computed style.
    _ = try h.eval("ztk::class .f remove x on; ztk::class .f add k; update");
    try t.expectApproxEqAbs(@as(f32, 30), anim.shown(h.app, w).translate[0], 0.01);
    h.head.advance(150);
    try h.update();
    try t.expectApproxEqAbs(@as(f32, 0), anim.shown(h.app, w).translate[0], 0.01);
    // A percentage is not kept, and the diagnostics name it.
    try t.expect(std.mem.indexOf(u8, try h.eval("ztk::style diagnostics [ztk::style add {Frame.p { translate: 10% }}]"), "translate") != null);
}

test "anim2: rotate, scale, and transform map the paint of a subtree" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    const style = @import("../style.zig");
    const X = @import("../scene.zig").Xform;
    // The map of the functions, about the origin.
    var st: style.Style = .{};
    try t.expect(st.transformMatrix(0, 0, 100, 50, 1) == null);
    st.rotate = 90;
    const m = st.transformMatrix(0, 0, 100, 50, 1).?;
    const p = X.apply(m, 100, 25);
    try t.expectApproxEqAbs(@as(f32, 50), p[0], 0.001);
    try t.expectApproxEqAbs(@as(f32, 75), p[1], 0.001);
    const back = X.apply(X.invert(m).?, p[0], p[1]);
    try t.expectApproxEqAbs(@as(f32, 100), back[0], 0.001);
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame.r { rotate: 90deg; transition: rotate 100ms linear }
        \\  Frame.s { transform: translateX(10px) scale(2, 0.5) skewX(0deg); transform-origin: left top }
        \\  Frame.m { transform: rotate(0.25turn) }
        \\}
        \\frame .f -width 60 -height 20 -background #ff0000
        \\place .f -x 40 -y 60; update
    );
    const w = h.app.find(".f").?;
    // A turn of 90 degrees about the center: the box of 60 by 20 stands
    // up, 20 wide and 60 high, with the same center (70, 70).
    _ = try h.eval("ztk::class .f add r; update");
    h.head.advance(50);
    try h.update();
    try t.expectApproxEqAbs(@as(f32, 45), anim.shown(h.app, w).rotate, 0.01);
    h.head.advance(100);
    try h.update();
    const img = h.head.image(h.win).?;
    const at = struct {
        fn red(i: anytype, x: usize, y: usize) u8 {
            return i.pixels[(y * i.width + x) * 4];
        }
    }.red;
    try t.expectEqual(@as(u8, 255), at(img, 70, 45));
    try t.expect(at(img, 45, 70) != 255);
    try t.expectEqualStrings("40", try h.eval("winfo x .f"));
    // The parse of the functions and of the origin.
    _ = try h.eval("ztk::class .f remove r; ztk::class .f add s; update");
    const tr = w.style.transform;
    try t.expectEqual(@as(u8, 3), tr.n);
    try t.expectEqual(@as(f32, 2), tr.ops[1].a[0]);
    try t.expectEqual(@as(f32, 0.5), tr.ops[1].a[1]);
    try t.expectEqual(@as(f32, 0), w.style.transform_origin[0].v);
    _ = try h.eval("ztk::class .f remove s; ztk::class .f add m; update");
    try t.expectApproxEqAbs(@as(f32, 90), w.style.transform.ops[0].a[0], 0.001);
    // A function that ztk does not know leaves the declaration out.
    try t.expect(std.mem.indexOf(u8, try h.eval("ztk::style diagnostics [ztk::style add {Frame.q { transform: perspective(10px) }}]"), "transform") != null);
}

test "anim2: the layers of two windows keep their own images" {
    // The headless backend maps quads, so it bakes nothing; the bake of
    // a renderer that cannot runs here on scenes of two windows.
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Frame.r { rotate: 10deg } }
        \\frame .a -width 30 -height 30 -background #00ff00; ztk::class .a add r; place .a -x 10 -y 10
        \\update
    );
    for (h.app.layer_cache.owner) |o| try t.expectEqual(@as(usize, 0), o);
    const layers = @import("../layers.zig");
    const scene_tests = @import("scene.zig");
    const gpa = h.app.gpa;
    var cache: layers.Cache = .{};
    defer cache.deinit(gpa);
    defer layers.release(gpa, &h.app.atlas, &cache, 2);
    for ([_]usize{ 1, 2 }) |owner| {
        var s: @import("../scene.zig").Scene = .{};
        defer s.deinit(gpa);
        try scene_tests.buildTurned(gpa, &s, 10, 1);
        try layers.bake(gpa, &s, &h.app.atlas, &cache, owner);
    }
    var n: [3]usize = .{ 0, 0, 0 };
    for (cache.owner) |o| n[o] += 1;
    try t.expectEqual(@as(usize, 1), n[1]);
    try t.expectEqual(@as(usize, 1), n[2]);
    layers.release(gpa, &h.app.atlas, &cache, 1);
    n = .{ 0, 0, 0 };
    for (cache.owner) |o| n[o] += 1;
    try t.expectEqual(@as(usize, 0), n[1]);
    try t.expectEqual(@as(usize, 1), n[2]);
}

test "anim2: keyframes with three stops, infinite and alternate" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  @keyframes glow { from { background-color: #000000 } 50% { background-color: #ff0000 } to { background-color: #ffffff } }
        \\  Frame.g { animation: glow 200ms linear infinite alternate }
        \\}
        \\frame .f -width 40 -height 40; ztk::class .f add g; pack .f; update
    );
    const w = h.app.find(".f").?;
    const want = [_]struct { ms: i64, r: u8, g: u8 }{
        .{ .ms = 0, .r = 0, .g = 0 },
        .{ .ms = 50, .r = 128, .g = 0 },
        .{ .ms = 100, .r = 255, .g = 0 },
        .{ .ms = 150, .r = 255, .g = 128 },
        // The second iteration runs backward.
        .{ .ms = 250, .r = 255, .g = 128 },
        .{ .ms = 350, .r = 128, .g = 0 },
    };
    var now: i64 = 0;
    for (want) |c| {
        h.head.advance(c.ms - now);
        now = c.ms;
        try h.update();
        const st = anim.shown(h.app, w);
        try t.expectEqual(c.r, st.background.r);
        try t.expectEqual(c.g, st.background.g);
    }
    // The animation asks for frames while it runs.
    const req = h.head.frames_requested;
    h.head.advance(16);
    try h.update();
    try t.expect(h.head.frames_requested > req);
}

test "anim2: ztk::animate with cancel, pause, resume, info, replace, and -command" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("set done 0; frame .f -width 40 -height 40 -background #000000; pack .f; update");
    const id = try h.eval("ztk::animate .f -background #ff0000 -width 140 -duration 100 -easing linear -command {incr done}");
    try t.expectEqualStrings("anim#1", id);
    try t.expectEqualStrings("anim#1", try h.eval("ztk::animate info"));
    h.head.advance(50);
    try h.update();
    try t.expectEqualStrings("#800000", try h.eval(".f cget -background"));
    try t.expectEqualStrings("90", try h.eval(".f cget -width"));
    try t.expectEqualStrings("-target .f -state running -elapsed 50", try h.eval("ztk::animate info anim#1"));
    _ = try h.eval("ztk::animate pause anim#1");
    h.head.advance(500);
    try h.update();
    try t.expectEqualStrings("#800000", try h.eval(".f cget -background"));
    _ = try h.eval("ztk::animate resume anim#1");
    h.head.advance(25);
    try h.update();
    try t.expectEqualStrings("#bf0000", try h.eval(".f cget -background"));
    // A new animation of -width replaces that track and starts from the shown value.
    _ = try h.eval("ztk::animate .f -width 15 -duration 100 -easing linear");
    h.head.advance(50);
    try h.update();
    try t.expectEqualStrings("65", try h.eval(".f cget -width"));
    h.head.advance(500);
    try h.update();
    try h.update();
    try t.expectEqualStrings("#ff0000", try h.eval(".f cget -background"));
    try t.expectEqualStrings("15", try h.eval(".f cget -width"));
    try t.expectEqualStrings("1", try h.eval("set done"));
    try t.expectEqualStrings("", try h.eval("ztk::animate info"));
    // Cancel keeps the shown value and runs no command.
    _ = try h.eval("ztk::animate .f -background #000000 -duration 100 -easing linear -command {incr done}");
    h.head.advance(50);
    try h.update();
    _ = try h.eval("ztk::animate cancel anim#3");
    h.head.advance(500);
    try h.update();
    try t.expectEqualStrings("#800000", try h.eval(".f cget -background"));
    try t.expectEqualStrings("1", try h.eval("set done"));
    try t.expectEqualStrings("animation \"anim#9\" doesn't exist", try h.evalError("ztk::animate cancel anim#9"));
    try t.expectEqualStrings("bad window path name \".zz\"", try h.evalError("ztk::animate .zz -width 3"));
    try t.expectEqualStrings("bad easing \"bounce\": must be linear, ease, ease-in, ease-out, ease-in-out, cubic-bezier, steps, or spring", try h.evalError("ztk::animate .f -width 3 -easing bounce"));
}

test "anim2: an animation that waits or changes nothing asks for the next frame (ztk#2451, ztk#2452)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("set log {}; canvas .c -width 200 -height 100; pack .c; .c create rectangle 0 20 10 30 -tags b; .c create rectangle 0 40 10 50 -tags c; update");
    // b waits 1000 ms. Nothing else is dirty, so the frame draws nothing,
    // but it asks for the next frame.
    _ = try h.eval("ztk::animate {.c b} -coords {20 20 30 30} -duration 100 -delay 1000 -command {lappend log b}");
    try h.update();
    h.app.frame_requested = false;
    var n = h.head.frames_requested;
    h.head.advance(16);
    try h.update();
    try t.expect(h.head.frames_requested > n);
    h.head.advance(1200);
    try h.update();
    try h.update();
    try t.expectEqualStrings("b", try h.eval("set log"));
    // c goes to the place where it is: no frame changes a pixel, and it
    // still ends and runs its command.
    _ = try h.eval("ztk::animate {.c c} -coords {0 40 10 50} -duration 100 -command {lappend log c}");
    try h.update();
    h.app.frame_requested = false;
    n = h.head.frames_requested;
    h.head.advance(16);
    try h.update();
    try t.expect(h.head.frames_requested > n);
    h.head.advance(200);
    try h.update();
    try h.update();
    try t.expectEqualStrings("b c", try h.eval("set log"));
    try t.expectEqualStrings("", try h.eval("ztk::animate info"));
}

test "anim2: reduced motion gives the end state in the next frame" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Frame.x { background-color: #000000; transition: all 1s } Frame.x.on { background-color: #ff0000 } }
        \\set done 0; frame .f -width 40 -height 40; ztk::class .f add x; pack .f; update
        \\ztk::animate reduce 1
        \\ztk::class .f add on
        \\ztk::animate .f -width 99 -duration 1000 -command {incr done}
        \\update; update
    );
    const w = h.app.find(".f").?;
    try t.expectEqual(@as(u8, 255), anim.shown(h.app, w).background.r);
    try t.expectEqualStrings("99", try h.eval(".f cget -width"));
    try t.expectEqualStrings("1", try h.eval("set done"));
    try t.expectEqualStrings("1", try h.eval("ztk::animate reduce"));
}

test "anim2: ztk::clock" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("ztk::clock set 1234");
    try t.expectEqualStrings("1234", try h.eval("ztk::clock get"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::clock get|set ?ms?\"", try h.evalError("ztk::clock"));
    // After set, the clock stays there while the timers go on (ztk#2360).
    try t.expectEqualStrings("1234", try h.eval("after 300 {set ::b 1}; vwait ::b; ztk::clock get"));
}

test "anim2: the render thread moves a transition while the script is busy" {
    var h: Harness = .unset;
    h.render_mode = .threaded;
    h.animations = true;
    h.dark = false;
    try h.initWith(null);
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Frame.x { background-color: #000000; transition: background-color 300ms linear } Frame.x.on { background-color: #ff0000 } }
        \\frame .f -width 40 -height 40; ztk::class .f add x; pack .f; update
        \\ztk::class .f add on; update
    );
    const before = h.app.render.drawn.load(.monotonic);
    // The UI thread runs no frame for 500 ms, as a script in a long loop.
    const t0 = host.nowUs();
    while (host.nowUs() - t0 < 500_000) host.sleepUs(10_000);
    const after = h.app.render.drawn.load(.monotonic);
    // The render thread drew frames of the transition by itself, at about 120 in each second.
    try t.expect(after - before >= 5);
    // The last frame shows the end color.
    try t.expectEqual(@as(u8, 255), red(pixel(&h, ".f")));
}

test "anim2: a far text see jumps at once, as in Tk (#1492)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\text .t -width 40 -height 10; pack .t
        \\.t tag configure heading -font {Helvetica 20 bold}
        \\for {set i 1} {$i <= 2000} {incr i} {
        \\    if {$i % 40 == 0} {.t insert end "# Heading $i\n" heading} else {.t insert end "line $i\n"}
        \\}
        \\update
        \\.t see 1600.0
    );
    // No glide: the view is at the target, with no move left.
    const d = @import("../widgets/text.zig").data(h.app.find(".t").?);
    try t.expect(!d.vy.moving);
    try t.expectEqualStrings("4", try h.eval("llength [.t bbox 1600.0]"));
    // A near move of a script is at once too, and the same move of an
    // input event glides.
    _ = try h.eval(".t see 1593.0");
    try t.expect(!d.vy.moving);
    _ = try h.eval(".t yview 1.0; .t see 1600.0");
    h.app.input += 1;
    _ = try h.eval(".t see 1593.0");
    h.app.input -= 1;
    try t.expect(d.vy.moving);
}

/// The bar of a progressbar has the `background` #22aa55 and the transition `tr`; the class
/// `dim` changes only `background`. Returns the shown background of the bar and whether the
/// render thread has a move for it, `ms` after the class went on.
fn barFade(tr: []const u8, dim_tr: []const u8, ms: u32, off: bool) !struct { r: u8, moving: bool } {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    var buf: [400]u8 = undefined;
    const css = try std.fmt.bufPrint(&buf, "ztk::style add {{ TProgressbar::bar {{ background: #20aa55; {s} }} TProgressbar.dim::bar {{ background: #a0aa55; {s} }} }}", .{ tr, dim_tr });
    _ = try h.eval(css);
    _ = try h.eval("ttk::progressbar .b -length 100 -value 60; pack .b; update");
    const w = h.app.find(".b").?;
    var slot: paint.PartAnim = .{};
    _ = paint.partStyle(w, "bar", &slot);
    if (off) {
        _ = try h.eval("ztk::class .b add dim; update");
        slot = .{};
        _ = paint.partStyle(w, "bar", &slot);
        _ = try h.eval("ztk::class .b remove dim; update");
    } else _ = try h.eval("ztk::class .b add dim; update");
    // The frame of the update sees the change, as the paint does.
    _ = paint.partStyle(w, "bar", &slot);
    h.head.advance(ms);
    const ps = paint.partStyle(w, "bar", &slot);
    return .{ .r = ps.style.background.r, .moving = slot.spec.active() };
}

test "anim2: a transition of min-width does not fade a change of background" {
    const r = try barFade("transition: min-width 500ms ease-in-out", "", 50, false);
    try t.expect(!r.moving);
    try t.expectEqual(@as(u8, 0xa0), r.r);
}

test "anim2: a transition of min-width in the class does not fade it either" {
    const r = try barFade("transition: min-width 500ms ease-in-out", "transition: none", 50, true);
    try t.expect(!r.moving);
    try t.expectEqual(@as(u8, 0x20), r.r);
}

test "anim2: a change of background with no transition of its own does not fade" {
    const r = try barFade("", "", 50, false);
    try t.expect(!r.moving);
    try t.expectEqual(@as(u8, 0xa0), r.r);
}

test "anim2: a transition of background fades it" {
    const r = try barFade("transition: background 200ms linear", "", 100, false);
    try t.expect(r.moving);
    try t.expect(r.r > 0x20 and r.r < 0xa0);
}

test "anim2: a widget transition of min-width starts no move for a change of background" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Frame.x { background-color: #000000; min-width: 10px; transition: min-width 500ms }
        \\  Frame.x.on { background-color: #ff0000 }
        \\}
        \\frame .f -width 40 -height 40; ztk::class .f add x; pack .f; update
        \\ztk::class .f add on; update
    );
    try t.expect(anim.transitionOf(h.app, h.app.find(".f").?) == null);
    try t.expectEqual(@as(u8, 255), h.app.find(".f").?.style.background.r);
}

test "anim2: a script that a value of an animation runs can cancel and start animations" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\set v 0; set log {}
        \\ttk::progressbar .p -variable v -maximum 100; label .l -text X; pack .p .l; update
        \\trace add variable v write {ztk::animate cancel $id;#}
        \\set id [ztk::animate .p -value 50 -maximum 200 -duration 1 -command {lappend log p}]
        \\set other [ztk::animate .l -padx 50 -duration 5000]
    );
    h.head.advance(30);
    try h.update();
    // The canceled animation writes no more options, and the other one stays.
    try t.expectEqualStrings("100", try h.eval("expr {int([.p cget -maximum])}"));
    try t.expectEqualStrings("1 {}", try h.eval("list [expr {[ztk::animate info] eq $other}] $log"));
    // The list of the animations grows and moves in the walk.
    _ = try h.eval(
        \\trace remove variable v write {ztk::animate cancel $id;#}
        \\proc more args {
        \\  trace remove variable ::v write more
        \\  for {set i 0} {$i < 40} {incr i} { label .m$i -text x; ztk::animate .m$i -padx 9 -duration 1 }
        \\}
        \\trace add variable v write more
        \\ztk::animate .p -value 70 -maximum 200 -duration 1
    );
    h.head.advance(30);
    try h.update();
    h.head.advance(30);
    try h.update();
    try t.expectEqualStrings("200 1", try h.eval("list [expr {int([.p cget -maximum])}] [expr {[ztk::animate info] eq $other}]"));
    try t.expectEqualStrings("9", try h.eval(".m39 cget -padx"));
}

test "anim2: the animations of a widget end with it" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\frame .f; label .f.l -text X; label .k -text X; pack .f .f.l .k; update
        \\ztk::animate .f.l -padx 50 -duration 5000
        \\set id [ztk::animate .k -padx 50 -duration 5000]
        \\ztk::animate pause [ztk::animate .f.l -pady 50 -duration 5000]
    );
    // The memory of the widget is free after the command.
    _ = try h.eval("destroy .f");
    try t.expectEqualStrings("1", try h.eval("expr {[ztk::animate info] eq $id}"));
    h.head.advance(30);
    try h.update();
    try t.expectEqualStrings("1", try h.eval("expr {[ztk::animate info] eq $id}"));
}

/// A window with a turned frame, a text, and a frame that lies over a
/// part of the turned one.
const turned_script =
    \\wm geometry . 300x200
    \\ztk::style add {.turn { transform: rotate(180deg); }}
    \\frame .a -width 80 -height 50 -background #c03030
    \\frame .a.k -width 20 -height 12 -background #2040c0
    \\place .a.k -x 0 -y 0
    \\place .a -x 20 -y 20
    \\ztk::class .a add turn
    \\label .l -text "Depth 17 ft"
    \\place .l -x 150 -y 120
    \\frame .o -width 30 -height 30 -background #30a030
    \\place .o -x 70 -y 40
    \\update
;

test "transform: a turned widget that stands still leaves the damage to what changes" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The way of a screen that keeps its last frame.
    h.head.damage_only = true;
    _ = try h.eval(turned_script);
    _ = try h.eval("update");
    const H = @TypeOf(h.head.*);
    const ctx = h.head.windows.items[0].surface;
    const im = h.head.image(h.win).?;
    const whole = @as(i64, im.width) * im.height;
    // A text far from the turned frame, and then the frame that lies over it.
    const steps = [_][]const u8{ ".l configure -text {Depth 59 ft}", "place .o -x 60 -y 30", ".l configure -text {}" };
    for (steps) |step| {
        _ = try h.eval(step);
        _ = try h.eval("update");
        var area: i64 = 0;
        for (H.lastDamage(ctx).items()) |r| area += @as(i64, r[2] - r[0]) * (r[3] - r[1]);
        try t.expect(area > 0 and area < @divTrunc(whole, 4));
        // The pixels are those of a window that draws the frame in whole.
        var other: Harness = undefined;
        try other.init();
        defer other.deinit();
        _ = try other.eval(turned_script);
        for (steps) |st| {
            _ = try other.eval(st);
            if (st.ptr == step.ptr) break;
        }
        _ = try other.eval("update");
        try t.expectEqualSlices(u8, other.head.image(other.win).?.pixels, h.head.image(h.win).?.pixels);
    }
    // A change of the turned frame itself draws each pixel, as before.
    _ = try h.eval(".a.k configure -background #ffffff; update");
    var area: i64 = 0;
    for (H.lastDamage(ctx).items()) |r| area += @as(i64, r[2] - r[0]) * (r[3] - r[1]);
    try t.expectEqual(whole, area);
}

// Winifred found this one: the turned quads are the same, but their place
// among the others changed. The frame is turned by 90 degrees, so it is
// drawn where its rectangle is not.
test "transform: a widget raised above a turned one is seen" {
    const script =
        \\wm geometry . 300x200
        \\ztk::style add {.turn { transform: rotate(90deg); }}
        \\frame .o -width 30 -height 20 -background #30a030
        \\frame .a -width 100 -height 20 -background #c03030
        \\place .a -x 40 -y 90
        \\place .o -x 75 -y 55
        \\ztk::class .a add turn
        \\update
    ;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    h.head.damage_only = true;
    _ = try h.eval(script);
    _ = try h.eval("update");
    const steps = [_][]const u8{ "raise .o", "lower .o", "raise .o; place .o -x 80 -y 120" };
    for (steps) |step| {
        _ = try h.eval(step);
        _ = try h.eval("update");
        var other: Harness = undefined;
        try other.init();
        defer other.deinit();
        _ = try other.eval(script);
        for (steps) |st| {
            _ = try other.eval(st);
            if (st.ptr == step.ptr) break;
        }
        _ = try other.eval("update");
        try t.expectEqualSlices(u8, other.head.image(other.win).?.pixels, h.head.image(h.win).?.pixels);
    }
    // And it did not draw the window in whole for that.
    const H = @TypeOf(h.head.*);
    const im = h.head.image(h.win).?;
    var area: i64 = 0;
    for (H.lastDamage(h.head.windows.items[0].surface).items()) |r| area += @as(i64, r[2] - r[0]) * (r[3] - r[1]);
    try t.expect(area > 0 and area < @divTrunc(@as(i64, im.width) * im.height, 2));
}
