//! The subcommand `CANVAS view` (ticket E1 of docs/dev/canvas-scene.md,
//! ztk#1265): the zoom of the view, the box of the canvas it shows, and
//! the map between window pixels and canvas units. Window points are in
//! logical pixels from the top-left corner of the window, as `%x` and `%y`
//! of an event; canvas points are in canvas units.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const view = @import("view.zig");
const canvas = @import("canvas.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const dbl = @import("subcommands.zig").dbl;

const run = @import("editor.zig").run;

const usage = "zoom, box, center, map, unmap, or bind";

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view {s} ?arg ...?\"", .{ w.path, "zoom|box|center|map|unmap|bind" });
    const sub = try it.str(args[0]);
    const rest = args[1..];
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "zoom")) {
        if (rest.len == 0) return .{ .str = try options.formatDouble(a, view.zoom(w)) };
        if (rest.len != 1 and rest.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view zoom ?factor ?x y??\"", .{w.path});
        const f = try dbl(it, rest[0]);
        if (!(f > 0)) return it.fail("bad zoom factor \"{s}\": must be above 0", .{try it.str(rest[0])});
        const at: ?[2]f64 = if (rest.len == 3) .{ try dbl(it, rest[1]), try dbl(it, rest[2]) } else null;
        try view.setZoom(w, view.zoom(w) * f, at);
        return .{ .str = try options.formatDouble(a, view.zoom(w)) };
    }
    if (std.mem.eql(u8, sub, "box")) {
        if (rest.len == 0) {
            const b = shownBox(w);
            return try pointList(a, &b);
        }
        if (rest.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view box ?x0 y0 x1 y1?\"", .{w.path});
        var b: [4]f64 = undefined;
        for (&b, rest) |*v, x| v.* = try dbl(it, x);
        const bw = @abs(b[2] - b[0]);
        const bh = @abs(b[3] - b[1]);
        // The zoom that shows all of the box, then its center at the center.
        const vis = visible(w);
        if (bw > 0 or bh > 0) {
            const zx = if (bw > 0) vis[0] / bw else std.math.inf(f64);
            const zy = if (bh > 0) vis[1] / bh else std.math.inf(f64);
            try view.setZoom(w, @min(zx, zy), null);
        }
        center(w, (b[0] + b[2]) / 2, (b[1] + b[3]) / 2);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "center")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view center x y\"", .{w.path});
        center(w, try dbl(it, rest[0]), try dbl(it, rest[1]));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "map") or std.mem.eql(u8, sub, "unmap")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view {s} x y\"", .{ w.path, sub });
        const x = try dbl(it, rest[0]);
        const y = try dbl(it, rest[1]);
        const p = if (sub[0] == 'm') view.toCanvas(w, x, y) else view.toWindow(w, x, y);
        return try pointList(a, &p);
    }
    if (std.mem.eql(u8, sub, "bind")) return bindCommand(w, it, rest);
    return it.fail("bad view option \"{s}\": must be {s}", .{ sub, usage });
}

// ---- view bind ----

/// The bind tags of `view bind`. Each one is on the canvas while its part
/// is on, after the path of the canvas, so a binding of the script comes
/// first and can stop it with `break`.
const wheel_tag = "ztkViewWheel";
const pinch_tag = "ztkViewPinch";
const drag_tag = "ztkViewDrag";

fn flag(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const t = try it.str(v);
    return options.parseBool(t) orelse it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
}

/// The button of a bind tag `ztkViewDragN`, or null for another tag.
fn dragButton(tag: []const u8) ?i64 {
    if (!std.mem.startsWith(u8, tag, drag_tag)) return null;
    const n = tag[drag_tag.len..];
    for (n) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseInt(i64, n, 10) catch null;
}

/// Gives the bind tag TAG its bindings, as pairs of an event and a script.
/// A tag that has a binding keeps its own: a script can change the
/// bindings of a tag for each canvas.
fn bindTag(it: *ztcl.Interp, tag: []const u8, pairs: []const [2][]const u8) ztcl.Error!void {
    if ((try it.str(try run(it, &.{ .{ .str = "bind" }, .{ .str = tag } }))).len > 0) return;
    for (pairs) |p| _ = try run(it, &.{ .{ .str = "bind" }, .{ .str = tag }, .{ .str = p[0] }, .{ .str = p[1] } });
}

/// `CANVAS view bind ?-wheel B? ?-pinch B? ?-drag BUTTON?`: the wheel
/// zooms about the pointer, 4 notches for a factor of 2; two fingers zoom
/// about their middle; a drag of BUTTON moves the view. BUTTON 0 is off.
/// With no option, gives the three values.
fn bindCommand(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    const s = struct {
        fn f(x: []const u8) Value {
            return .{ .str = x };
        }
    }.f;
    const old = try it.list(try run(it, &.{ s("bindtags"), s(w.path) }));
    var on = [2]bool{ false, false };
    var button: i64 = 0;
    var tags: std.ArrayListUnmanaged(Value) = .empty;
    for (old) |v| {
        const t = try it.str(v);
        if (std.mem.eql(u8, t, wheel_tag)) {
            on[0] = true;
        } else if (std.mem.eql(u8, t, pinch_tag)) {
            on[1] = true;
        } else if (dragButton(t)) |n| {
            button = n;
        } else try tags.append(a, v);
    }
    if (args.len == 0) return .{ .str = try std.fmt.allocPrint(a, "-wheel {d} -pinch {d} -drag {d}", .{ @intFromBool(on[0]), @intFromBool(on[1]), button }) };
    if (args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view bind ?-wheel boolean? ?-pinch boolean? ?-drag button?\"", .{w.path});
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        if (std.mem.eql(u8, opt, "-wheel")) {
            on[0] = try flag(it, args[k + 1]);
        } else if (std.mem.eql(u8, opt, "-pinch")) {
            on[1] = try flag(it, args[k + 1]);
        } else if (std.mem.eql(u8, opt, "-drag")) {
            button = try it.int(args[k + 1]);
            if (button < 0 or button > 5) return it.fail("bad button \"{s}\": must be from 0 to 5", .{try it.str(args[k + 1])});
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -drag, -pinch, or -wheel", .{opt});
    }
    var at: usize = 0;
    for (tags.items, 0..) |v, n| {
        if (std.mem.eql(u8, try it.str(v), w.path)) at = n + 1;
    }
    var mine: std.ArrayListUnmanaged(Value) = .empty;
    if (on[0]) {
        try mine.append(a, s(wheel_tag));
        // With Shift, the wheel scrolls as before.
        try bindTag(it, wheel_tag, &.{
            .{ "<MouseWheel>", "%W view zoom [expr {2 ** (%D / 480.0)}] %x %y; break" },
            .{ "<Shift-MouseWheel>", "continue" },
        });
    }
    if (on[1]) {
        try mine.append(a, s(pinch_tag));
        // `%d` is the scale from the start of the pinch. The zoom at the
        // start goes away at the end of the pinch, or with the canvas.
        try bindTag(it, pinch_tag, &.{
            .{ "<<PinchBegan>>", "set ::ztk::priv::viewzoom(%W) [%W view zoom]" },
            .{ "<<PinchMoved>>", "if {[info exists ::ztk::priv::viewzoom(%W)] && %d > 0} {%W view zoom [expr {$::ztk::priv::viewzoom(%W) * %d / [%W view zoom]}] %x %y}" },
            .{ "<<PinchEnded>>", "unset -nocomplain ::ztk::priv::viewzoom(%W)" },
            .{ "<Destroy>", "unset -nocomplain ::ztk::priv::viewzoom(%W)" },
        });
    } else {
        // A pinch that was on has no end for the canvas now.
        _ = try run(it, &.{ s("unset"), s("-nocomplain"), s(try std.fmt.allocPrint(a, "::ztk::priv::viewzoom({s})", .{w.path})) });
    }
    if (button > 0) {
        const tag = try std.fmt.allocPrint(a, "{s}{d}", .{ drag_tag, button });
        try mine.append(a, s(tag));
        try bindTag(it, tag, &.{
            .{ try std.fmt.allocPrint(a, "<ButtonPress-{d}>", .{button}), "%W scan mark %x %y" },
            .{ try std.fmt.allocPrint(a, "<B{d}-Motion>", .{button}), "%W scan dragto %x %y 1" },
        });
    }
    try tags.insertSlice(a, at, mine.items);
    _ = try run(it, &.{ s("bindtags"), s(w.path), try ztcl.value.wrapList(a, tags.items) });
    return Value.empty;
}

/// The size of the window inside its inset, in window pixels.
fn visible(w: *Widget) [2]f64 {
    const s = view.winSize(w);
    const i: f64 = @floatFromInt(view.inset(w));
    return .{ @max(s[0] - 2 * i, 1), @max(s[1] - 2 * i, 1) };
}

/// The part of the canvas in the window inside its inset, in canvas units.
fn shownBox(w: *Widget) [4]f64 {
    const i: f64 = @floatFromInt(view.inset(w));
    const vis = visible(w);
    const p0 = view.toCanvas(w, i, i);
    const p1 = view.toCanvas(w, i + vis[0], i + vis[1]);
    return .{ p0[0], @min(p0[1], p1[1]), p1[0], @max(p0[1], p1[1]) };
}

/// Moves the view so the canvas point (x, y) is at the center of the
/// window, inside the scroll region when there is one.
fn center(w: *Widget, x: f64, y: f64) void {
    const vis = visible(w);
    const z = view.zoom(w);
    const i: f64 = @floatFromInt(view.inset(w));
    view.setOrigin(w, x - (i + vis[0] / 2) / z, view.flipY(w, y) - (i + vis[1] / 2) / z, true);
}

fn pointList(a: std.mem.Allocator, v: []const f64) !Value {
    const out = try a.alloc(Value, v.len);
    for (out, v) |*o, x| o.* = .{ .str = try options.formatDouble(a, x) };
    return try ztcl.value.wrapList(a, out);
}
