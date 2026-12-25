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
const bind = @import("../bind.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const dbl = @import("subcommands.zig").dbl;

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
    if (std.mem.eql(u8, sub, "bind")) return bindCmd(w, it, rest);
    return it.fail("bad view option \"{s}\": must be {s}", .{ sub, usage });
}

/// The bindings of `view bind`, each on a tag of its own. A binding of the
/// canvas itself comes first, as its tag is before these. The power keeps
/// a wheel of any distance in the range of a double (ztk#2486).
///
/// A pinch of the canvas keeps its last scale and its last middle, and moves
/// the view with the middle. The first finger is also a mouse button, so the
/// drag waits for the end of the pinch, and then begins at the finger that is
/// left.
pub const bindings =
    \\bind CanvasViewWheel <MouseWheel> {%W view zoom [expr {1.2 ** (max(-1200, min(1200, %D)) / 120.0)}] %x %y; break}
    \\bind CanvasViewWheel <Shift-MouseWheel> {# the class scrolls}
    \\bind CanvasViewPinch <<PinchBegan>> {set ::tk::Priv(pinch,%W) {1.0 %x %y}}
    \\bind CanvasViewPinch <<PinchMoved>> {if {%d > 0 && [info exists ::tk::Priv(pinch,%W)]} {
    \\    %W scan mark {*}[lrange $::tk::Priv(pinch,%W) 1 2]
    \\    %W scan dragto %x %y 1
    \\    %W view zoom [expr {%d / [lindex $::tk::Priv(pinch,%W) 0]}] %x %y
    \\    set ::tk::Priv(pinch,%W) {%d %x %y}
    \\}}
    \\bind CanvasViewPinch <<PinchEnded>> {unset -nocomplain ::tk::Priv(pinch,%W); set ::tk::Priv(pinched,%W) 1}
    \\bind CanvasViewPinch <Destroy> {unset -nocomplain ::tk::Priv(pinch,%W) ::tk::Priv(pinched,%W)}
    \\foreach b {1 2 3 4 5} {
    \\    bind CanvasViewDrag$b <ButtonPress-$b> {unset -nocomplain ::tk::Priv(pinched,%W); %W scan mark %x %y}
    \\    bind CanvasViewDrag$b <B$b-Motion> {if {[info exists ::tk::Priv(pinch,%W)]} {} elseif {[info exists ::tk::Priv(pinched,%W)]} {
    \\        unset ::tk::Priv(pinched,%W)
    \\        %W scan mark %x %y
    \\    } else {%W scan dragto %x %y 1}}
    \\}
    \\unset b
;

const wheel_tag = "CanvasViewWheel";
const pinch_tag = "CanvasViewPinch";
const drag_tag = "CanvasViewDrag";

/// `CANVAS view bind`: turns the bindings of zoom and pan on or off, by
/// their tags in the list of `bindtags`. With no option, gives the state.
fn bindCmd(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    var wheel = false;
    var pinch = false;
    // The button of the drag, 0 for none.
    var drag: i64 = 0;
    var buf: [4][]const u8 = undefined;
    const old = bind.tagsOf(w, &buf);
    for (old) |t| {
        if (std.mem.eql(u8, t, wheel_tag)) wheel = true;
        if (std.mem.eql(u8, t, pinch_tag)) pinch = true;
        if (std.mem.startsWith(u8, t, drag_tag)) drag = std.fmt.parseInt(i64, t[drag_tag.len..], 10) catch 0;
    }
    if (args.len == 0) return try ztcl.value.wrapList(a, try a.dupe(Value, &.{
        .{ .str = "-wheel" }, .{ .int = @intFromBool(wheel) },
        .{ .str = "-pinch" }, .{ .int = @intFromBool(pinch) },
        .{ .str = "-drag" },  .{ .int = drag },
    }));
    if (args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view bind ?-wheel boolean? ?-pinch boolean? ?-drag button?\"", .{w.path});
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        const text = try it.str(args[i + 1]);
        if (std.mem.eql(u8, o, "-drag")) {
            drag = std.fmt.parseInt(i64, text, 10) catch -1;
            if (drag < 0 or drag > 5) return it.fail("bad button \"{s}\": must be from 1 to 5, or 0 for no drag", .{text});
        } else if (std.mem.eql(u8, o, "-wheel") or std.mem.eql(u8, o, "-pinch")) {
            const on = options.parseBool(text) orelse return it.fail("expected boolean value but got \"{s}\"", .{text});
            if (o[1] == 'w') wheel = on else pinch = on;
        } else return it.fail("bad option \"{s}\": must be -wheel, -pinch, or -drag", .{o});
    }
    // The tags go before the class, which scrolls with the wheel, or to
    // the end of a list with no class.
    var tags: std.ArrayListUnmanaged(Value) = .empty;
    var at: usize = std.math.maxInt(usize);
    for (old) |t| {
        if (std.mem.eql(u8, t, wheel_tag) or std.mem.eql(u8, t, pinch_tag) or std.mem.startsWith(u8, t, drag_tag)) continue;
        if (at > tags.items.len and std.mem.eql(u8, t, w.tk_class)) at = tags.items.len;
        try tags.append(a, .{ .str = try a.dupe(u8, t) });
    }
    at = @min(at, tags.items.len);
    if (drag > 0) try tags.insert(a, at, .{ .str = try std.fmt.allocPrint(a, "{s}{d}", .{ drag_tag, drag }) });
    if (pinch) try tags.insert(a, at, .{ .str = pinch_tag });
    if (wheel) try tags.insert(a, at, .{ .str = wheel_tag });
    w.setBindtags(tags.items, it) catch return error.OutOfMemory;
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
    return .{ p0[0], p0[1], p1[0], p1[1] };
}

/// Moves the view so the canvas point (x, y) is at the center of the
/// window, inside the scroll region when there is one.
fn center(w: *Widget, x: f64, y: f64) void {
    const vis = visible(w);
    const z = view.zoom(w);
    const i: f64 = @floatFromInt(view.inset(w));
    view.setOrigin(w, x - (i + vis[0] / 2) / z, y - (i + vis[1] / 2) / z, true);
}

fn pointList(a: std.mem.Allocator, v: []const f64) !Value {
    const out = try a.alloc(Value, v.len);
    for (out, v) |*o, x| o.* = .{ .str = try options.formatDouble(a, x) };
    return try ztcl.value.wrapList(a, out);
}
