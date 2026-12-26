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

test "anim2: two frames in the same microsecond of a clock that runs: the animation in its delay still gets its next frame (ztk#2588)" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("set log {}; canvas .c -width 200 -height 100; pack .c; .c create rectangle 0 20 10 30 -tags b; update");
    // The clock of `ztk --headless` runs. Two frames that draw nothing
    // can come so fast that both read the same microsecond.
    h.head.clock_runs = true;
    _ = try h.eval("ztk::animate {.c b} -coords {20 20 30 30} -duration 100 -delay 1000 -command {lappend log b}");
    const top = h.app.root.?;
    _ = try h.app.frame(top);
    for (0..3) |_| {
        h.app.frame_requested = false;
        const n = h.head.frames_requested;
        _ = try h.app.frame(top);
        try t.expect(h.head.frames_requested > n);
    }
    // A clock that stands asks for no frame at the same time, so it does not loop.
    h.head.clock_runs = null;
    h.app.frame_requested = false;
    const n = h.head.frames_requested;
    _ = try h.app.frame(top);
    try t.expectEqual(n, h.head.frames_requested);
    h.head.advance(1200);
    try h.update();
    try h.update();
    try t.expectEqualStrings("b", try h.eval("set log"));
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

test "ztk::animate next runs a script one time at the next frame, with the time of the frame" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("frame .f -width 40 -height 40; place .f -x 0 -y 0; update; ztk::clock set 1000; update");
    // Nothing runs before the frame, and one call is one run.
    _ = try h.eval("set got {}; set id [ztk::animate next {lappend got}]");
    try t.expectEqualStrings("anim#", (try h.eval("set id"))[0..5]);
    try t.expectEqualStrings("1 {-target {} -state waiting -elapsed 0}", try h.eval("list [expr {$id in [ztk::animate info]}] [ztk::animate info $id]"));
    try t.expectEqualStrings("", try h.eval("set got"));
    try t.expectEqualStrings("1000", try h.eval("update; set got"));
    try t.expectEqualStrings("1000 {}", try h.eval("ztk::clock set 1016; update; list $got [ztk::animate info]"));
    // What the script places is in the picture of the same frame, and a
    // script that asks again runs once for each frame of the clock.
    _ = try h.eval(
        \\set got {}
        \\proc step {t} {
        \\    lappend ::got $t
        \\    place .f -x [expr {($t - 2000) / 2}] -y 0
        \\    if {$t < 2032} { set ::id [ztk::animate next step] }
        \\}
        \\ztk::clock set 2000
        \\ztk::animate next step
        \\update
    );
    try t.expectEqualStrings("2000 0", try h.eval("list $got [winfo x .f]"));
    // The clock stands: an update makes no second run.
    try t.expectEqualStrings("2000", try h.eval("update; update; set got"));
    try t.expectEqualStrings("2000 2016 8", try h.eval("ztk::clock set 2016; update; list {*}$got [winfo x .f]"));
    try t.expectEqualStrings("2000 2016 2032 16", try h.eval("ztk::clock set 2032; update; list {*}$got [winfo x .f]"));
    try t.expectEqualStrings("2000 2016 2032", try h.eval("ztk::clock set 2048; update; set got"));
    // Cancel before the frame, and from a script of the same frame.
    _ = try h.eval("set got {}; set a [ztk::animate next {lappend got a}]; ztk::animate cancel $a; ztk::clock set 3000; update");
    try t.expectEqualStrings("", try h.eval("set got"));
    _ = try h.eval("set b [ztk::animate next {ztk::animate cancel $c; lappend got b}]; set c [ztk::animate next {lappend got c}]; ztk::clock set 3016; update");
    try t.expectEqualStrings("b 3016", try h.eval("set got"));
    // An error goes to bgerror, and the next script still runs.
    _ = try h.eval("set got {}; set err {}; interp bgerror {} {apply {{m o} {lappend ::err $m}}}; ztk::animate next {error boom;#}; ztk::animate next {lappend got ok}; ztk::clock set 3032; update");
    try t.expectEqualStrings("ok 3032 boom", try h.eval("update; list {*}$got {*}$err"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::animate next script\"", try h.evalError("ztk::animate next"));
    // A script that waits when the app ends is freed (the test allocator checks).
    _ = try h.eval("ztk::animate next {lappend got never}");
}

test "ztk::animate next: an update inside of a script leaves the frame outside as it was" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("frame .f -width 40 -height 40; place .f -x 0 -y 0; update; ztk::clock set 1000; update");
    // With a clock that stands: the call after the `update` waits for the
    // next frame, as the one before it, and the cancel finds its call.
    _ = try h.eval(
        \\set got {}
        \\proc A {ms} {
        \\    lappend ::got A$ms
        \\    ztk::animate next {apply {ms {lappend ::got B$ms}}}
        \\    update
        \\    ztk::animate cancel $::d
        \\    ztk::animate next {apply {ms {lappend ::got C$ms}}}
        \\}
        \\ztk::animate next A
        \\set d [ztk::animate next {apply {ms {lappend ::got D$ms}}}]
        \\update
    );
    try t.expectEqualStrings("A1000", try h.eval("set got"));
    try t.expectEqualStrings("A1000 B1016 C1016", try h.eval("ztk::clock set 1016; update; set got"));
    // The clock goes on before the `update`: the frame inside runs the
    // call that waits, and the cancel outside still finds its call. No
    // D shows that the cancel worked, where it gave an error before.
    _ = try h.eval(
        \\set got {}
        \\proc A {ms} {
        \\    lappend ::got A$ms
        \\    ztk::animate next {apply {ms {lappend ::got B$ms}}}
        \\    ztk::clock set 2001
        \\    update
        \\    ztk::animate cancel $::d
        \\    ztk::animate next {apply {ms {lappend ::got C$ms}}}
        \\}
        \\ztk::clock set 2000
        \\ztk::animate next A
        \\set d [ztk::animate next {apply {ms {lappend ::got D$ms}}}]
        \\update
    );
    // The time is another one after the script, so the same `update` has
    // a next frame, and the last call runs in it.
    try t.expectEqualStrings("{A2000 B2001 C2001} {}", try h.eval("list $got [ztk::animate info]"));
}

test "ztk::animate next: with more than one window a script that asks again runs one time for each round of frames" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    // Each toplevel has a frame of its own. On a clock that runs, the frame of
    // the second window ran the call that the script made in the frame of the
    // first one, so a motion had two steps for each picture with two windows.
    for ([_]usize{ 1, 3 }) |more| {
        for (0..more) |k| {
            const make = try std.fmt.allocPrint(t.allocator, "toplevel .t{d}{d}", .{ more, k });
            defer t.allocator.free(make);
            _ = try h.eval(make);
        }
        _ = try h.eval("update; set n 0; proc step {ms} { incr ::n; ztk::animate next step }");
        h.head.clock_runs = true;
        defer h.head.clock_runs = null;
        _ = try h.eval("set id [ztk::animate next step]");
        for (0..10) |_| _ = h.app.frameAll();
        try t.expectEqualStrings("10", try h.eval("set n"));
        // The toplevel of the frame that asked goes away: the next frame of
        // another one runs the call, and it does not wait with no end.
        _ = try h.eval("ztk::animate cancel [lindex [ztk::animate info] 0]; set n 0; ztk::animate next step");
        _ = try h.app.frame(h.app.tops.items[0]);
        try t.expectEqualStrings("1", try h.eval("set n"));
        _ = try h.app.frame(h.app.root.?);
        try t.expectEqualStrings("1", try h.eval("set n"));
        _ = try h.eval("ztk::animate cancel [lindex [ztk::animate info] 0]; proc step {ms} { incr ::n }; ztk::animate next {ztk::animate next step; list}");
        _ = try h.app.frame(h.app.tops.items[0]);
        _ = try h.eval("foreach w [winfo children .] { destroy $w }");
        _ = try h.app.frame(h.app.root.?);
        try t.expectEqualStrings("2", try h.eval("set n"));
        try t.expectEqualStrings("", try h.eval("ztk::animate info"));
    }
}

test "ztk::animate next: a script goes on when the window of its frame has no more frames" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval("toplevel .t; update; ztk::clock set 1000; update; set n 0; proc step {ms} { incr ::n; ztk::animate next step }; ztk::animate next step");
    // The dialog runs the first step. Then only the main window has frames.
    _ = try h.app.frame(h.app.tops.items[0]);
    for (0..60) |k| {
        const c = try std.fmt.allocPrint(t.allocator, "ztk::clock set {d}", .{1016 + k * 16});
        defer t.allocator.free(c);
        _ = try h.eval(c);
        _ = try h.app.frame(h.app.root.?);
    }
    try t.expectEqualStrings("55", try h.eval("set n"));
}
