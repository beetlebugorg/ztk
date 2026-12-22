//! The size and the view of a canvas (`canvas.zig`): the requested size
//! from `-width`, `-height`, the border, and the highlight; the origin of the
//! view in canvas points; and the scroll protocol of `scroll.zig` on each
//! axis. The view keeps to `-scrollregion` when `-confine` is on, steps by
//! `-xscrollincrement` and `-yscrollincrement`, and reports each change to
//! the `-xscrollcommand` and `-yscrollcommand` of the script.
//!
//! `-yorigin bottom` (ztk#1265): the view works in points of the view,
//! which are canvas points with y negated, so y goes down in the view and
//! up in the canvas. `region` and `origin` are in points of the view, and
//! `toCanvas` and `toWindow` change the sign.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const scroll = @import("../scroll.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const scrolled = @import("canvas.zig").scrolled;
const dataOf = @import("canvas.zig").dataOf;
const dbl = @import("subcommands.zig").dbl;
const optInt = @import("canvas.zig").optInt;

// ---- Size and view ----

pub fn inset(w: *Widget) i32 {
    w.app.ensureStyle(w);
    const bd: i32 = @intFromFloat(@ceil(w.style.border_width[0]));
    return bd + @max(optInt(w, "-highlightthickness"), 0);
}

pub fn measure(w: *Widget) geom.Size {
    const i = inset(w);
    return .{ .w = @max(optInt(w, "-width"), 0) + 2 * i, .h = @max(optInt(w, "-height"), 0) + 2 * i };
}

/// The size of the window: the geometry after the first layout, else the requested size.
pub fn winSize(w: *Widget) [2]f64 {
    if (w.mapped or w.geom.w > 1) return .{ @floatFromInt(w.geom.w), @floatFromInt(w.geom.h) };
    const m = measure(w);
    return .{ @floatFromInt(m.w), @floatFromInt(m.h) };
}

/// The zoom of the view (`-zoom`): window pixels for each canvas unit.
pub fn zoom(w: *Widget) f64 {
    return dataOf(w).zoom;
}

/// The inset of the window in canvas units at the zoom.
fn insetUnits(w: *Widget) f64 {
    return @as(f64, @floatFromInt(inset(w))) / zoom(w);
}

/// Gives the views the sizes of the region and of the window, in canvas
/// units: the window shows its size divided by the zoom.
pub fn syncViews(w: *Widget) void {
    const d = dataOf(w);
    const r = region(w) orelse return;
    const s = winSize(w);
    const i: f64 = @floatFromInt(inset(w));
    const z = zoom(w);
    // Tk keeps the origin on a multiple of the scroll increment, so the
    // view can stay a part of an increment past an end of the region.
    d.vx.slack = @floatFromInt(@max(optInt(w, "-xscrollincrement"), 1) - 1);
    d.vy.slack = @floatFromInt(@max(optInt(w, "-yscrollincrement"), 1) - 1);
    d.vx.setSize(r[2] - r[0], (s[0] - 2 * i) / z);
    d.vy.setSize(r[3] - r[1], (s[1] - 2 * i) / z);
}

/// The scroll region in points of the view.
pub fn region(w: *Widget) ?[4]f64 {
    return flipped(w, dataOf(w).region orelse return null);
}

/// A box of canvas points as a box of points of the view, and back.
pub fn flipped(w: *Widget, r: [4]f64) [4]f64 {
    return if (dataOf(w).flip) .{ r[0], -r[3], r[2], -r[1] } else r;
}

/// The y of a canvas point as the y of a point of the view, and back.
pub fn flipY(w: *Widget, y: f64) f64 {
    return if (dataOf(w).flip) -y + 0.0 else y;
}

/// Sets the way that y goes. The part of the canvas in the window stays,
/// so a new canvas with `-yorigin bottom` shows y from 0 at its bottom
/// edge to its height at the top.
pub fn setFlip(w: *Widget, on: bool) void {
    const d = dataOf(w);
    if (d.flip == on) return;
    const o = origin(w);
    d.flip = on;
    // A text, an image, a bitmap, and a window stay upright, so their
    // boxes change.
    var oi = d.order.iterator();
    while (oi.next()) |item| @import("extent.zig").touch(w, item);
    if (d.windows > 0) w.dirty.layout = true;
    d.vy = .{ .fit_inside = d.vy.fit_inside };
    setOrigin(w, o[0], -(o[1] + winSize(w)[1] / zoom(w)) + 0.0, true);
}

/// The canvas points in the window, with its border.
pub fn windowBox(w: *Widget) [4]f64 {
    const o = origin(w);
    const s = winSize(w);
    const z = zoom(w);
    return flipped(w, .{ o[0], o[1], o[0] + s[0] / z, o[1] + s[1] / z });
}

/// The point of the view at the top-left corner of the window: the target of
/// the view. A window point x is the point origin + x / zoom of the view.
pub fn origin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = region(w) orelse return freeOrigin(w);
    syncViews(w);
    const i = insetUnits(w);
    return .{ r[0] - i + d.vx.pos, r[1] - i + d.vy.pos };
}

/// The origin with no scroll region. With `-yorigin bottom`, a window that
/// got another height keeps its bottom edge, as one of a canvas whose y
/// goes down keeps its top edge.
fn freeOrigin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    if (!d.flip) return .{ d.free_x, d.free_y };
    return .{ d.free_x, d.free_y + (d.free_h - winSize(w)[1]) / zoom(w) };
}

/// The y of the top row of the canvas in points of the view before any
/// scroll: 0, or with `-yorigin bottom` the top of the scroll region or
/// of the window. An export puts the items of a layer with `-space
/// screen` there, as it has no window.
pub fn restTop(w: *Widget) f64 {
    const d = dataOf(w);
    if (!d.flip) return 0;
    return if (d.region) |r| -r[3] else -winSize(w)[1];
}

/// The origin that the paint shows, during a smooth scroll.
pub fn shownOrigin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = region(w) orelse return freeOrigin(w);
    const i = insetUnits(w);
    return .{ r[0] - i + d.vx.shown(w), r[1] - i + d.vy.shown(w) };
}

/// The canvas point of a window point.
pub fn toCanvas(w: *Widget, x: f64, y: f64) [2]f64 {
    const o = origin(w);
    const z = zoom(w);
    return .{ o[0] + x / z, flipY(w, o[1] + y / z) };
}

/// The window point of a canvas point.
pub fn toWindow(w: *Widget, x: f64, y: f64) [2]f64 {
    const o = origin(w);
    const z = zoom(w);
    return .{ (x - o[0]) * z, (flipY(w, y) - o[1]) * z };
}

// ---- Scrolling ----

fn steps(w: *Widget, y: bool) scroll.Steps {
    const s = winSize(w);
    const i: f64 = @floatFromInt(inset(w));
    const vis = (s[if (y) 1 else 0] - 2 * i) / zoom(w);
    const inc: f64 = @floatFromInt(if (y) optInt(w, "-yscrollincrement") else optInt(w, "-xscrollincrement"));
    const unit = if (inc > 0) inc else @max(vis / 10, 1);
    return .{ .unit = unit, .page = @max(vis * 0.9, 1), .pixel = 1 / zoom(w) };
}

/// Rounds an offset of a view so that the left edge of the window is on a multiple of the increment.
fn snap(w: *Widget, y: bool, pos: f64) f64 {
    const inc: f64 = @floatFromInt(if (y) optInt(w, "-yscrollincrement") else optInt(w, "-xscrollincrement"));
    if (inc <= 0) return pos;
    const r = region(w) orelse return pos;
    const lo = r[if (y) 1 else 0];
    return inc * @round((lo + pos) / inc) - lo;
}

/// The offset of the view after a command of the script, as
/// CanvasSetOrigin of generic/tkCanvas.c: the canvas point at the inner
/// edge of the window goes to the nearest multiple of the scroll
/// increment, and then, with `-confine`, the view moves back into the
/// region by whole increments, so that it can stay a part of an increment
/// past the edge.
fn tkPos(w: *Widget, y: bool, pos: f64) f64 {
    const r = region(w) orelse return pos;
    const inc: i64 = @max(if (y) optInt(w, "-yscrollincrement") else optInt(w, "-xscrollincrement"), 0);
    const in: i64 = @intFromFloat(@round(insetUnits(w)));
    const lo: i64 = @intFromFloat(@round(r[if (y) 1 else 0]));
    const hi: i64 = @intFromFloat(@round(r[if (y) 3 else 2]));
    const size: i64 = @intFromFloat(@round((if (y) winSize(w)[1] else winSize(w)[0]) / zoom(w)));
    var o: i64 = lo - in + @as(i64, @intFromFloat(@round(pos)));
    if (inc > 0) {
        if (o >= 0) {
            o += @divTrunc(inc, 2);
            o -= @rem(o + in, inc);
        } else {
            o = -o + @divTrunc(inc, 2);
            o = -(o - @rem(o - in, inc));
        }
    }
    if (@import("../options.zig").get(w, "-confine").value.boolean) {
        const left = o + in - lo;
        const right = hi - (o + size - in);
        if (w.app.it.tcl9() and hi - lo <= size - 2 * in) {
            // Tk 9.1: a region that fits in the window stays at its left
            // or top edge, and a scroll does not move it (canvas.test
            // 32.1, bug 2148529).
            o = lo - in;
        } else if (left < 0 and right > 0) {
            var delta = if (right > -left) -left else right;
            if (inc > 0) delta -= @rem(delta, inc);
            o += delta;
        } else if (right < 0 and left > 0) {
            var delta = if (left > -right) -right else left;
            if (inc > 0) delta -= @rem(delta, inc);
            o -= delta;
        }
    }
    return @floatFromInt(o - lo + in);
}

pub fn view(w: *Widget, it: *ztcl.Interp, argv: []const Value, y: bool) ztcl.Error!Value {
    const d = dataOf(w);
    const st = steps(w, y);
    if (d.region == null) {
        // No scroll region: the fractions are 0 and 1, and a scroll moves the origin with no limit.
        if (argv.len == 2) return scroll.fractionsValue(it.alloc(), .{ 0, 1 });
        var tmp: scroll.View = .{};
        const op = try it.str(argv[2]);
        const o = if (y) &d.free_y else &d.free_x;
        d.free_y = freeOrigin(w)[1];
        d.free_h = winSize(w)[1];
        if (std.mem.eql(u8, op, "scroll") and argv.len == 5) {
            const t = try it.str(argv[3]);
            const n = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return options.notInt(it, t);
            const what = try it.str(argv[4]);
            o.* += n * try scroll.scrollUnit(it, what, st);
        } else if (std.mem.eql(u8, op, "moveto") and argv.len == 4) {
            _ = try dbl(it, argv[3]);
            o.* = if (y and d.flip) -d.free_h / zoom(w) else 0;
        } else {
            _ = try scroll.command(w, it, argv, &tmp, st, false);
        }
        reportViews(w, true);
        scrolled(w);
        return Value.empty;
    }
    syncViews(w);
    const v = if (y) &d.vy else &d.vx;
    // `moveto` puts the origin at the fraction of the region before the
    // snap and the limits, as Tk does.
    var raw: ?f64 = null;
    if (argv.len == 4 and std.mem.eql(u8, try it.str(argv[2]), "moveto")) {
        if (std.fmt.parseFloat(f64, std.mem.trim(u8, try it.str(argv[3]), " ")) catch null) |f| {
            if (std.math.isFinite(f)) raw = f * v.total;
        }
    }
    const r = try scroll.command(w, it, argv, v, st, false);
    // With window items, a scroll of the script goes to its end at once,
    // as in Tk: `winfo y` and `winfo ismapped` of a window give its new
    // place right after `update`.
    if (d.windows > 0 and v.moving) v.jump(v.pos);
    if (argv.len > 2) {
        const p = tkPos(w, y, raw orelse v.pos);
        if (p != v.pos) {
            v.pos = p;
            if (!v.moving) v.glide = 0;
        }
        reportViews(w, true);
        scrolled(w);
    }
    return r orelse Value.empty;
}

/// Calls the scroll commands with the views, as Tk does: after a change
/// of the view (`force`) or of the size of the canvas, even with the same
/// fractions, and else only when the fractions change. A change of an
/// item does not call them when the fractions stay, so a command that
/// redraws an item does not run again for its own redraw.
pub fn reportViews(w: *Widget, force: bool) void {
    const d = dataOf(w);
    const size: geom.Size = .{ .w = w.geom.w, .h = w.geom.h };
    const again = force or size.w != d.reported_size.w or size.h != d.reported_size.h;
    d.reported_size = size;
    const vx = if (d.region == null) &d.free_vx else &d.vx;
    const vy = if (d.region == null) &d.free_vy else &d.vy;
    if (again) {
        vx.reported = .{ -1, -1 };
        vy.reported = .{ -1, -1 };
    }
    scroll.report(w, vx, "-xscrollcommand");
    scroll.report(w, vy, "-yscrollcommand");
    @import("rulers.zig").viewMoved(w);
}

/// Moves the origin at once, in points of the view.
pub fn setOrigin(w: *Widget, x: f64, y: f64, clamp: bool) void {
    _ = clamp;
    const d = dataOf(w);
    if (region(w)) |r| {
        syncViews(w);
        const i = insetUnits(w);
        d.vx.jump(snap(w, false, x - r[0] + i));
        d.vy.jump(snap(w, true, y - r[1] + i));
    } else {
        d.free_x = x;
        d.free_y = y;
        d.free_h = winSize(w)[1];
    }
    reportViews(w, true);
    scrolled(w);
}

// ---- Zoom ----

/// Sets the zoom to Z, kept to the limits of `-zoom`. The canvas point
/// under the window point AT stays under it: with no point, the top-left
/// corner of the window. `cget -zoom` gives the new zoom.
pub fn setZoom(w: *Widget, z_in: f64, at: ?[2]f64) !void {
    const canvas = @import("canvas.zig");
    const d = dataOf(w);
    const z = std.math.clamp(z_in, canvas.min_zoom, canvas.max_zoom);
    const p = at orelse .{ 0, 0 };
    const c = toCanvas(w, p[0], p[1]);
    try canvas.setZoomText(w, @import("../options.zig").index(w, "-zoom"), z);
    // The new origin keeps C at P.
    if (z != d.zoom) canvas.zoomMoved(w);
    // The boxes of the items with `-strokescale 0` follow the zoom.
    if (z != d.zoom and d.fixed_strokes) {
        var oi = d.order.iterator();
        while (oi.next()) |item| if (!item.style.attr.stroke_scale) @import("extent.zig").markStale(w, item);
    }
    d.zoom = z;
    setOrigin(w, c[0] - p[0] / z, flipY(w, c[1]) - p[1] / z, true);
}
