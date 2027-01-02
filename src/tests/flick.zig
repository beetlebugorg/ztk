//! Tests of a scroll of a page, a flex container with `overflow`, as macOS
//! gives it. The steps of a flick are of the shape that AppKit sends: the
//! fingers with the phases of the gesture, the lift, and the momentum that
//! slows down, one step in each frame of 16 ms. A native view follows each
//! step, goes softly past its end and back, and keeps the flick that began
//! over it. The tests read the pixels, which are what a person sees.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const event = @import("../base/event.zig");
const t = std.testing;

/// The steps of the fingers, in pixels, and the lift after them.
const fingers = [_]f32{ 2, 6, 14, 24, 32 };

/// Starts an app with animations on a system that gives the momentum.
fn start(h: *Harness, script: [:0]const u8) !void {
    try h.initAnimated();
    errdefer h.deinit();
    h.head.system_momentum = true;
    _ = try h.eval(
        \\ztk::style add {
        \\  .page { display: flex; flex-direction: column; overflow-y: auto; background: #ffffff; }
        \\  .page > Frame { flex-shrink: 0; background: #c00000; }
        \\}
        \\wm geometry . 400x300
        \\proc page {w x width {rows 20}} {
        \\  frame $w; ztk::class $w add page
        \\  place $w -x $x -y 0 -width $width -height 200
        \\  for {set i 0} {$i < $rows} {incr i} { frame $w.r$i -height 50 -width 100 }
        \\}
    );
    _ = try h.eval(script);
    h.head.advance(1000);
    try h.update();
}

/// One frame of 16 ms, with a step of `d` pixels down.
fn step(h: *Harness, d: f32, phase: event.ScrollPhase) !void {
    h.head.pointerPanPhase(h.win, 0, d, phase);
    try h.update();
    h.head.advance(16);
}

fn pull(h: *Harness, dir: f32) !void {
    try step(h, 0, .may_begin);
    for (fingers, 0..) |d, i| try step(h, dir * d, if (i == 0) .began else .changed);
}

/// The step `i` of the momentum, or null when it is over.
fn momentum(i: usize) ?f32 {
    const d = 32 * std.math.pow(f32, 0.93, @floatFromInt(i + 1));
    return if (d < 0.5) null else d;
}

/// All of a flick. Returns the sum of its steps.
fn flick(h: *Harness, dir: f32) !f64 {
    var sum: f64 = 0;
    for (fingers) |d| sum += d;
    try pull(h, dir);
    try step(h, 0, .ended);
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) {
        try step(h, dir * d, .momentum);
        sum += d;
    }
    try step(h, 0, .momentum_ended);
    return sum;
}

/// True when the pixel shows a row of a page. The rows are red.
fn red(h: *Harness, x: usize, y: usize) bool {
    const img = h.head.image(h.win).?;
    const p = img.pixels[(y * img.width + x) * 4 ..];
    return p[0] > 0x90 and p[1] < 0x60;
}

/// The pixels above the first row of a page, and below its last row, in
/// the box of 200 pixels at `x`.
fn above(h: *Harness, x: usize) usize {
    var y: usize = 0;
    while (y < 200 and !red(h, x, y)) y += 1;
    return y;
}
fn below(h: *Harness, x: usize) usize {
    var y: usize = 200;
    while (y > 0 and !red(h, x, y - 1)) y -= 1;
    return 200 - y;
}

/// How far a page has scrolled, as a script reads it.
fn at(h: *Harness, path: []const u8) !f64 {
    var buf: [64]u8 = undefined;
    return std.fmt.parseFloat(f64, try h.eval(try std.fmt.bufPrintSentinel(&buf, "lindex [flex scroll {s}] 1", .{path}, 0)));
}

test "flick: a page is at the sum of the steps in each frame" {
    var h: Harness = undefined;
    try start(&h, "page .p 0 200 60");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    try step(&h, 0, .may_begin);
    var sum: f64 = 0;
    for (fingers, 0..) |d, k| {
        try step(&h, d, if (k == 0) .began else .changed);
        sum += d;
        try t.expectApproxEqAbs(sum, try at(&h, ".p"), 0.51);
    }
    try step(&h, 0, .ended);
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) {
        try step(&h, d, .momentum);
        sum += d;
        try t.expectApproxEqAbs(sum, try at(&h, ".p"), 0.51);
    }
    try step(&h, 0, .momentum_ended);
    // Nothing comes on top of the momentum of the system.
    h.head.advance(1000);
    try h.update();
    try t.expectApproxEqAbs(sum, try at(&h, ".p"), 0.51);
}

test "flick: a page stretches past its end under the fingers and springs back after the lift" {
    var h: Harness = undefined;
    try start(&h, "page .p 0 200");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    for ([_]f32{ -1, 1 }) |dir| {
        _ = try h.eval(if (dir < 0) "flex scroll .p 0 0" else "flex scroll .p 0 9999");
        try h.update();
        const end = try at(&h, ".p");
        const gap = if (dir < 0) &above else &below;
        try t.expectEqual(@as(usize, 0), gap(&h, 50));
        try step(&h, 0, .may_begin);
        var last: usize = 0;
        for (0..5) |i| {
            try step(&h, dir * 12, if (i == 0) .began else .changed);
            const now = gap(&h, 50);
            // It follows the fingers, and slower than they go.
            try t.expect(now > last and now - last < 12);
            last = now;
        }
        // The offset for a script stays at the end.
        try t.expectEqual(end, try at(&h, ".p"));
        // The fingers rest on the trackpad.
        h.head.advance(700);
        try h.update();
        try t.expectEqual(last, gap(&h, 50));
        try step(&h, 0, .ended);
        h.head.advance(1000);
        try h.update();
        try t.expectEqual(@as(usize, 0), gap(&h, 50));
        try t.expectEqual(end, try at(&h, ".p"));
    }
}

/// Reads a bounce at the top of the box at `x`, which has the gap `rest`
/// when it is still: out once and back once, with no jump.
fn bounce(h: *Harness, x: usize, rest: usize) !void {
    try pull(h, -1);
    try step(h, 0, .ended);
    var most: usize = rest;
    var last: usize = above(h, x);
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) {
        try step(h, -d, .momentum);
        const now = above(h, x);
        try t.expect(@max(now, last) - @min(now, last) <= 34);
        // On its way back it does not go out a second time.
        if (now > last and last + 2 < most) {
            std.debug.print("a second bounce at step {d}: {d} after {d}, the first went to {d}\n", .{ i, now, last, most });
            return error.SecondBounce;
        }
        last = now;
        most = @max(most, now);
    }
    try step(h, 0, .momentum_ended);
    try t.expect(most > rest + 4 and most < rest + 100);
    h.head.advance(500);
    try h.update();
    try t.expectEqual(rest, above(h, x));
}

test "flick: a flick into the end of a page gives one short soft bounce" {
    var h: Harness = undefined;
    try start(&h, "page .p 0 200");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    _ = try h.eval("flex scroll .p 0 100");
    try h.update();
    try bounce(&h, 50, 0);
    try t.expectEqual(@as(f64, 0), try at(&h, ".p"));
}

test "flick: a flick into the end of a list gives one short soft bounce" {
    var h: Harness = undefined;
    try start(&h,
        \\listbox .l -borderwidth 0 -highlightthickness 0
        \\for {set i 0} {$i < 99} {incr i} { .l insert end x; .l itemconfigure $i -background #c00000 -foreground #c00000 }
        \\place .l -x 0 -y 0 -width 200 -height 200
    );
    defer h.deinit();
    const rest = above(&h, 50);
    _ = try h.eval(".l yview scroll 100 pixels; update");
    h.head.advance(1000);
    h.head.pointerMove(h.win, 50, 100);
    try h.update();
    try bounce(&h, 50, rest);
}

test "flick: a page that fits, the wheel of a mouse, and reduced motion give no bounce" {
    var h: Harness = undefined;
    try start(&h, "page .p 0 200 3; page .q 200 200");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 50);
    try pull(&h, -1);
    try t.expectEqual(@as(usize, 0), above(&h, 50));
    try step(&h, 0, .ended);
    h.head.advance(1000);
    h.head.pointerMove(h.win, 250, 50);
    h.head.pointerScroll(h.win, 0, -1);
    try h.update();
    h.head.advance(50);
    try h.update();
    try t.expectEqual(@as(usize, 0), above(&h, 250));
    h.head.advance(1000);
    _ = try h.eval("ztk::animate reduce 1");
    try pull(&h, -1);
    try t.expectEqual(@as(usize, 0), above(&h, 250));
}

test "flick: a flick stays with the page where it began" {
    var h: Harness = undefined;
    try start(&h, "page .a 0 200 60; page .b 200 200 60");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    try pull(&h, 1);
    try step(&h, 0, .ended);
    var sum: f64 = 0;
    for (fingers) |d| sum += d;
    // The hand goes on to the other page while the first one still moves.
    h.head.pointerMove(h.win, 250, 100);
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) {
        try step(&h, d, .momentum);
        sum += d;
    }
    try step(&h, 0, .momentum_ended);
    try t.expectEqual(@as(f64, 0), try at(&h, ".b"));
    try t.expectApproxEqAbs(sum, try at(&h, ".a"), 0.51);
    // The next flick belongs to the page under the pointer.
    const next = try flick(&h, 1);
    try t.expectApproxEqAbs(next, try at(&h, ".b"), 0.51);
    try t.expectApproxEqAbs(sum, try at(&h, ".a"), 0.51);
}

test "flick: a list that comes under the pointer does not take the flick of its page" {
    var h: Harness = undefined;
    try start(&h,
        \\page .p 0 200 3
        \\listbox .p.l -height 6
        \\for {set i 0} {$i < 99} {incr i} { .p.l insert end "line $i" }
        \\for {set i 3} {$i < 60} {incr i} { frame .p.r$i -height 50 -width 100 }
    );
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    try t.expectEqualStrings(".p.r2", try h.eval("winfo containing [expr {[winfo rootx .]+50}] [expr {[winfo rooty .]+100}]"));
    // The list is under the pointer when the fingers lift.
    try pull(&h, 1);
    try t.expectEqualStrings(".p.l", try h.eval("winfo containing [expr {[winfo rootx .]+50}] [expr {[winfo rooty .]+100}]"));
    try step(&h, 0, .ended);
    var sum: f64 = 0;
    for (fingers) |d| sum += d;
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) {
        try step(&h, d, .momentum);
        sum += d;
    }
    try step(&h, 0, .momentum_ended);
    try t.expectEqualStrings("0.0", try h.eval("lindex [.p.l yview] 0"));
    try t.expectApproxEqAbs(sum, try at(&h, ".p"), 0.51);
}

test "flick: a page in a page keeps the flick at its end, and the next one moves the outer page" {
    var h: Harness = undefined;
    try start(&h,
        \\page .p 0 200 60
        \\frame .p.r0.in; ztk::class .p.r0.in add page
        \\.p.r0 configure -height 150
        \\place .p.r0.in -x 0 -y 0 -width 100 -height 150
        \\for {set i 0} {$i < 4} {incr i} { frame .p.r0.in.r$i -height 50 -width 90 }
    );
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 70);
    _ = try flick(&h, 1);
    try t.expectEqual(@as(f64, 50), try at(&h, ".p.r0.in"));
    try t.expectEqual(@as(f64, 0), try at(&h, ".p"));
    h.head.advance(1000);
    try h.update();
    const sum = try flick(&h, 1);
    try t.expectApproxEqAbs(sum, try at(&h, ".p"), 0.51);
}

test "flick: a page that goes during its flick takes the rest with it" {
    var h: Harness = undefined;
    try start(&h, "page .b 0 200 60; page .a 0 200 60; raise .a");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    try pull(&h, 1);
    try step(&h, 0, .ended);
    _ = try h.eval("destroy .a");
    var i: usize = 0;
    while (momentum(i)) |d| : (i += 1) try step(&h, d, .momentum);
    try step(&h, 0, .momentum_ended);
    try t.expectEqual(@as(f64, 0), try at(&h, ".b"));
    const sum = try flick(&h, 1);
    try t.expectApproxEqAbs(sum, try at(&h, ".b"), 0.51);
}

/// How far the rows are from their place at the start, as a person sees it.
fn shown(h: *Harness) !f64 {
    return -try std.fmt.parseFloat(f64, try h.eval("winfo y .p.r0"));
}

test "flick: the wheel of a mouse glides for a slow turn as for a fast one" {
    var h: Harness = undefined;
    try start(&h, "page .p 0 200 60");
    defer h.deinit();
    h.head.pointerMove(h.win, 50, 100);
    // AppKit gives parts of a line for a slow turn. A line is 48 pixels.
    var sum: f64 = 0;
    for ([_]f32{ 1, 0.3, 0.7, 2.5 }) |lines| {
        const way = lines * 48;
        h.head.pointerScroll(h.win, 0, lines);
        try h.update();
        // Nothing jumps in the frame of the step.
        try t.expect(try shown(&h) - sum < way / 2);
        h.head.advance(48);
        try h.update();
        const mid = try shown(&h) - sum;
        try t.expect(mid > 0 and mid < way);
        h.head.advance(1000);
        try h.update();
        sum += way;
        try t.expectApproxEqAbs(sum, try shown(&h), 0.51);
    }
    // Steps that come before the last one is over add up.
    for (0..10) |_| {
        h.head.pointerScroll(h.win, 0, 0.2);
        try h.update();
        h.head.advance(16);
    }
    h.head.advance(1000);
    try h.update();
    try t.expectApproxEqAbs(sum + 96, try shown(&h), 0.51);
}
