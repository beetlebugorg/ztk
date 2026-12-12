//! Tests of `ztk::lamplight` (`src/lamplight.zig`): the options, an error
//! that changes nothing, the ring on the widget with the focus, its glide
//! to the next widget on the manual clock of the headless backend, and the
//! jump with less motion (ztk#2328).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "lamplight: the options and their errors" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("-color {} -duration 160 -enabled 0 -pad 2 -radius 4 -width 2", try h.eval("ztk::lamplight"));
    _ = try h.eval("ztk::lamplight -enabled yes -color gold -width 3");
    try t.expectEqualStrings("1 gold 3", try h.eval("list [ztk::lamplight -enabled] [ztk::lamplight -color] [ztk::lamplight -width]"));
    try t.expectEqualStrings("bad option \"-bogus\": must be -color, -duration, -enabled, -pad, -radius, or -width", try h.eval("catch {ztk::lamplight -bogus} m; set m"));
    // An error in the second pair changes nothing, not even the first pair.
    try t.expectEqualStrings("bad width \"0\": must be from 1 to 16", try h.eval("catch {ztk::lamplight -radius 9 -width 0} m; set m"));
    try t.expectEqualStrings("4", try h.eval("ztk::lamplight -radius"));
    try t.expectEqualStrings("unknown color name \"nocolor\"", try h.eval("catch {ztk::lamplight -color nocolor} m; set m"));
    try t.expectEqualStrings("wrong # args: should be \"ztk::lamplight ?-option? ?value -option value ...?\"", try h.eval("catch {ztk::lamplight -width 1 -pad} m; set m"));
}

test "lamplight: the ring glides to the next widget, and jumps with less motion" {
    var h: Harness = undefined;
    try h.initAnimated();
    defer h.deinit();
    _ = try h.eval(
        \\button .a -text A; button .b -text B; pack .a .b -side left -padx 20 -pady 20
        \\ztk::lamplight -enabled 1 -duration 200 -pad 3
        \\focus .a; update
    );
    const l = &h.app.lamp;
    const a = h.app.find(".a").?;
    const b = h.app.find(".b").?;
    // The first ring is at once on .a, with the pad.
    try t.expectEqual(@as(f32, @floatFromInt(a.geom.x - 3)), l.shown[0]);
    try t.expectEqual(@as(f32, @floatFromInt(a.geom.w + 6)), l.shown[2]);
    // The focus moves to .b: the ring starts at .a and moves.
    _ = try h.eval("focus .b; update");
    h.head.advance(100);
    _ = try h.eval("update");
    const bx: f32 = @floatFromInt(b.geom.x - 3);
    const ax: f32 = @floatFromInt(a.geom.x - 3);
    try t.expect(l.shown[0] > ax and l.shown[0] < bx);
    try t.expect(h.app.anim_more or h.app.frame_requested);
    // At the end of the duration it is on .b.
    h.head.advance(150);
    _ = try h.eval("update");
    try t.expectEqual(bx, l.shown[0]);
    // With less motion, the ring jumps.
    _ = try h.eval("ztk::animate reduce 1; focus .a; update");
    try t.expectEqual(ax, l.shown[0]);
}

test "lamplight: no ring when it is off or on the toplevel" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("button .a; pack .a; focus .a; update");
    try t.expect(h.app.lamp.last == null);
    _ = try h.eval("ztk::lamplight -enabled 1; focus .; update");
    try t.expect(h.app.lamp.last == null);
    _ = try h.eval("focus .a; update");
    try t.expect(h.app.lamp.last == h.app.find(".a").?);
}
