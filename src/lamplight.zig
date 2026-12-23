//! `ztk::lamplight`: a light that follows the keyboard focus. When it is
//! on, each frame of a toplevel draws a ring around the widget with the
//! focus, after the drag layer, so no widget covers it. When the focus
//! moves to another widget of the same toplevel, the ring glides from the
//! rect where it was to the rect of the new widget in `-duration` ms, with
//! the ease-out curve of CSS (`cubic-bezier(0, 0, 0.58, 1)`), and asks for
//! a frame while it moves. The rect of the widget is read at each frame,
//! so the ring follows a widget that moves or grows. With less motion
//! (`anim.reduced`), with no toplevel of the old rect, or with a duration
//! of 0, the ring jumps. The toplevel itself, an unmapped widget, and a
//! widget of another toplevel get no ring.
//!
//! The state is a few numbers in the App: the options, the widget that the
//! ring went to last (compared as a pointer, never read), the rect where
//! the glide starts, and the time of its start.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const easing = @import("base/easing.zig");
const options = @import("options.zig");
const anim = @import("anim.zig");
const scene = @import("scene.zig");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

pub const State = struct {
    enabled: bool = false,
    /// The color of the ring; null: the focus outline color of the widget.
    color: ?geom.Color = null,
    /// The text of `-color`, as the script gave it.
    color_text: [32]u8 = undefined,
    color_len: u8 = 0,
    /// Logical pixels.
    width: i64 = 2,
    radius: i64 = 4,
    pad: i64 = 2,
    duration_ms: i64 = 160,
    /// The widget of the last frame, and its toplevel.
    last: ?*const Widget = null,
    last_top: ?*const Widget = null,
    /// The rect of the ring in the last frame, in logical pixels of the
    /// toplevel: x, y, w, h.
    shown: [4]f32 = .{ 0, 0, 0, 0 },
    /// The start of the glide: its rect, and its time in microseconds.
    from: [4]f32 = .{ 0, 0, 0, 0 },
    start_us: i64 = 0,
};

const names = [_][]const u8{ "-color", "-duration", "-enabled", "-pad", "-radius", "-width" };

/// The rect of `w` in its toplevel, with the pad of the ring, in logical
/// pixels.
fn target(w: *const Widget, pad: f32) [4]f32 {
    var x: i32 = 0;
    var y: i32 = 0;
    var p: ?*const Widget = w;
    while (p) |n| : (p = n.parent) {
        if (n.isToplevel()) break;
        x +|= n.geom.x;
        y +|= n.geom.y;
    }
    return .{ @as(f32, @floatFromInt(x)) - pad, @as(f32, @floatFromInt(y)) - pad, @as(f32, @floatFromInt(w.geom.w)) + 2 * pad, @as(f32, @floatFromInt(w.geom.h)) + 2 * pad };
}

fn viewable(w: *const Widget) bool {
    var x: ?*const Widget = w;
    while (x) |p| : (x = p.parent) if (!p.mapped) return false;
    return true;
}

/// The rect of the ring at `now`, and whether it still moves.
pub fn rectAt(app: *App, top: *const Widget, w: *const Widget, now: i64) struct { rect: [4]f32, moving: bool } {
    const l = &app.lamp;
    const to = target(w, @floatFromInt(l.pad));
    if (l.last != w or l.last_top != top) {
        // A new widget: the glide starts where the ring was in this
        // toplevel, or the ring jumps.
        const glide = l.last != null and l.last_top == top and l.duration_ms > 0 and !anim.reduced(app);
        l.from = if (glide) l.shown else to;
        l.start_us = now;
        l.last = w;
        l.last_top = top;
    }
    const total: f32 = @floatFromInt(l.duration_ms * 1000);
    const since: f32 = @floatFromInt(@max(now - l.start_us, 0));
    const t = if (total <= 0) 1 else @min(since / total, 1);
    const e = easing.cubic(.{ 0, 0, 0.58, 1 }, t);
    var r: [4]f32 = undefined;
    for (&r, l.from, to) |*o, a, b| o.* = a + (b - a) * e;
    l.shown = r;
    return .{ .rect = r, .moving = t < 1 };
}

/// Draws the ring of the toplevel `top` (`App.paintTop`).
pub fn paint(app: *App, top: *Widget, b: *scene.Builder, now: i64) !void {
    const l = &app.lamp;
    if (!l.enabled) return;
    const w = app.focus.current orelse return;
    if (w == top or !w.alive() or w.toplevel() != top or !viewable(w)) return;
    const at = rectAt(app, top, w, now);
    if (at.moving) app.anim_more = true;
    const s = b.scale;
    // A field of some themes shows its focus with its border alone.
    const color = l.color orelse if (w.style.outline_color.a > 0) w.style.outline_color else w.style.border_color;
    const rect = [4]f32{ at.rect[0] * s, at.rect[1] * s, at.rect[2] * s, at.rect[3] * s };
    try b.ring(rect, @as(f32, @floatFromInt(l.radius)) * s, @max(1, @round(@as(f32, @floatFromInt(l.width)) * s)), color);
}

fn value(it: *ztcl.Interp, l: *const State, name: []const u8) ztcl.Error!Value {
    _ = it;
    if (std.mem.eql(u8, name, "-enabled")) return .{ .int = @intFromBool(l.enabled) };
    if (std.mem.eql(u8, name, "-color")) return .{ .str = l.color_text[0..l.color_len] };
    if (std.mem.eql(u8, name, "-width")) return .{ .int = l.width };
    if (std.mem.eql(u8, name, "-radius")) return .{ .int = l.radius };
    if (std.mem.eql(u8, name, "-pad")) return .{ .int = l.pad };
    return .{ .int = l.duration_ms };
}

fn lookup(it: *ztcl.Interp, name: []const u8) ztcl.Error![]const u8 {
    for (names) |n| if (std.mem.eql(u8, n, name)) return n;
    return options.failCode(it, "TCL LOOKUP INDEX option", name, "bad option \"{s}\": must be -color, -duration, -enabled, -pad, -radius, or -width", .{name});
}

fn intIn(it: *ztcl.Interp, v: Value, name: []const u8, lo: i64, hi: i64) ztcl.Error!i64 {
    const n = try it.int(v);
    if (n < lo or n > hi) return it.fail("bad {s} \"{d}\": must be from {d} to {d}", .{ name[1..], n, lo, hi });
    return n;
}

/// `ztk::lamplight ?-option? ?value -option value ...?`: with no
/// argument, the options and their values; with one option, its value;
/// with pairs, sets them all or none.
pub fn cmd(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const l = &app.lamp;
    if (argv.len == 1) {
        const al = it.alloc();
        var items: [names.len * 2]Value = undefined;
        for (names, 0..) |n, i| {
            items[2 * i] = .{ .str = n };
            items[2 * i + 1] = try value(it, l, n);
        }
        // The value of -color lives in the App: copy it out.
        items[1] = .{ .str = try al.dupe(u8, l.color_text[0..l.color_len]) };
        return ztcl.value.newList(al, &items);
    }
    if (argv.len == 2) {
        const n = try lookup(it, try it.str(argv[1]));
        const v = try value(it, l, n);
        return switch (v) {
            .str => |s| .{ .str = try it.alloc().dupe(u8, s) },
            else => v,
        };
    }
    if (argv.len % 2 == 0) return it.wrongArgs("ztk::lamplight ?-option? ?value -option value ...?");
    // Check each pair before a change, so an error changes nothing.
    var next = l.*;
    var i: usize = 1;
    while (i < argv.len) : (i += 2) {
        const n = try lookup(it, try it.str(argv[i]));
        const v = argv[i + 1];
        if (std.mem.eql(u8, n, "-enabled")) {
            const s = try it.str(v);
            next.enabled = options.parseBool(s) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{s});
        } else if (std.mem.eql(u8, n, "-color")) {
            const s = try it.str(v);
            if (s.len == 0) {
                next.color = null;
            } else {
                next.color = geom.Color.parseTk(s) orelse return it.fail("unknown color name \"{s}\"", .{s});
            }
            if (s.len > next.color_text.len) return it.fail("unknown color name \"{s}\"", .{s});
            @memcpy(next.color_text[0..s.len], s);
            next.color_len = @intCast(s.len);
        } else if (std.mem.eql(u8, n, "-width")) {
            next.width = try intIn(it, v, n, 1, 16);
        } else if (std.mem.eql(u8, n, "-radius")) {
            next.radius = try intIn(it, v, n, 0, 64);
        } else if (std.mem.eql(u8, n, "-pad")) {
            next.pad = try intIn(it, v, n, -16, 32);
        } else {
            next.duration_ms = try intIn(it, v, n, 0, 5000);
        }
    }
    l.* = next;
    // A frame of each toplevel shows the change.
    app.requestFrame();
    return Value.empty;
}
