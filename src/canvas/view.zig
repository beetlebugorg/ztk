//! The size and the view of a canvas (`canvas.zig`): the requested size
//! from `-width`, `-height`, the border, and the highlight; the origin of the
//! view in canvas points; and the scroll protocol of `scroll.zig` on each
//! axis. The view keeps to `-scrollregion` when `-confine` is on, steps by
//! `-xscrollincrement` and `-yscrollincrement`, and reports each change to
//! the `-xscrollcommand` and `-yscrollcommand` of the script.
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
    if (!std.meta.eql(dataOf(w).settled, Settled.of(w))) settle(w) else setSizes(w);
}

fn setSizes(w: *Widget) void {
    const d = dataOf(w);
    const r = d.region orelse return;
    const s = winSize(w);
    const i: f64 = @floatFromInt(inset(w));
    const z = zoom(w);
    // Tk keeps the origin on a multiple of the scroll increment, so the
    // view can stay a part of an increment past an end of the region.
    // With `-confine 0` the region does not hold the view.
    const free: f64 = if (confined(w)) 0 else 1e9;
    d.vx.slack = free + @as(f64, @floatFromInt(@max(optInt(w, "-xscrollincrement"), 1) - 1));
    d.vy.slack = free + @as(f64, @floatFromInt(@max(optInt(w, "-yscrollincrement"), 1) - 1));
    d.vx.total = @max(r[2] - r[0], 0);
    d.vy.total = @max(r[3] - r[1], 0);
    d.vx.visible = @max((s[0] - 2 * i) / z, 0);
    d.vy.visible = @max((s[1] - 2 * i) / z, 0);
}

fn confined(w: *Widget) bool {
    return options.get(w, "-confine").value.boolean;
}

/// What the place of the origin follows, with the region, at the last
/// `settle`. The size is that of the window, 1 by 1 before its first
/// layout, as in Tk.
pub const Settled = struct {
    size: [2]f64 = .{ 1, 1 },
    /// The inset in canvas units.
    inset: f64 = 0,
    zoom: f64 = 1,
    inc: [2]i32 = .{ 0, 0 },
    confine: bool = true,

    fn of(w: *Widget) Settled {
        return .{
            .size = if (w.mapped or w.geom.w > 1) .{ @floatFromInt(w.geom.w), @floatFromInt(w.geom.h) } else .{ 1, 1 },
            .inset = insetUnits(w),
            .zoom = zoom(w),
            .inc = .{ optInt(w, "-xscrollincrement"), optInt(w, "-yscrollincrement") },
            .confine = confined(w),
        };
    }
};

/// The origin as the last `settle` or scroll left it: a new border or
/// size does not move it.
pub fn keptOrigin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = d.region orelse return .{ d.free_x, d.free_y };
    return .{ r[0] - d.settled.inset + d.vx.pos, r[1] - d.settled.inset + d.vy.pos };
}

/// Sets the origin that `keptOrigin` gives.
pub fn keepOrigin(w: *Widget, o: [2]f64) void {
    const d = dataOf(w);
    const r = d.region orelse {
        d.free_x = o[0];
        d.free_y = o[1];
        return;
    };
    for ([_]*scroll.View{ &d.vx, &d.vy }, 0..) |v, k| {
        const pos = o[k] - r[k] + d.settled.inset;
        if (pos == v.pos) continue;
        v.pos = pos;
        v.moving = false;
        v.glide = 0;
    }
}

/// Puts the origin on a multiple of the scroll increment and into the
/// region, as Tk does at each configure and each new size.
pub fn settle(w: *Widget) void {
    const o = keptOrigin(w);
    dataOf(w).settled = .of(w);
    setSizes(w);
    keepOrigin(w, .{ place(w, false, o[0]), place(w, true, o[1]) });
}

/// The canvas point at the top-left corner of the window: the target of
/// the view. A window point x is the canvas point origin + x / zoom.
pub fn origin(w: *Widget) [2]f64 {
    syncViews(w);
    return keptOrigin(w);
}

/// The origin that the paint shows, during a smooth scroll.
pub fn shownOrigin(w: *Widget) [2]f64 {
    const d = dataOf(w);
    const r = d.region orelse return .{ d.free_x, d.free_y };
    const i = insetUnits(w);
    return .{ r[0] - i + d.vx.shown(w), r[1] - i + d.vy.shown(w) };
}

/// The canvas point of a window point.
pub fn toCanvas(w: *Widget, x: f64, y: f64) [2]f64 {
    const o = origin(w);
    const z = zoom(w);
    return .{ o[0] + x / z, o[1] + y / z };
}

/// The window point of a canvas point.
pub fn toWindow(w: *Widget, x: f64, y: f64) [2]f64 {
    const o = origin(w);
    const z = zoom(w);
    return .{ (x - o[0]) * z, (y - o[1]) * z };
}

/// The largest origin of a view with no scroll region, in canvas units:
/// the range of the `int` that holds it in Tk. A mark or a pixel there
/// still has its own place in an `f64`.
const max_origin: f64 = std.math.maxInt(i32);

/// An origin in the range of `max_origin`, from a sum that a script can
/// make as large as it likes. NaN, from an infinite gain, gives 0.
fn inRange(v: f64) f64 {
    if (std.math.isNan(v)) return 0;
    return std.math.clamp(v, -max_origin, max_origin);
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
    const d = dataOf(w);
    const r = d.region orelse return pos;
    const lo = r[if (y) 1 else 0];
    return inc * @round((lo + pos) / inc) - lo;
}

/// The place of the origin O on an axis: the canvas point at the inner
/// edge of the window goes to the nearest multiple of the scroll
/// increment, and then, with `-confine`, the view moves back into the
/// region by whole increments, so that it can stay a part of an increment
/// past the edge. The size is that of the last `settle`.
fn place(w: *Widget, y: bool, to: f64) f64 {
    const d = dataOf(w);
    const k: usize = if (y) 1 else 0;
    const st = d.settled;
    const inc: f64 = @floatFromInt(@max(st.inc[k], 0));
    const in = st.inset;
    var o = std.math.clamp(to, -2e9, 2e9);
    if (inc > 0) {
        o = @round(o);
        const half = @trunc(inc / 2);
        if (o >= 0) {
            o += half;
            o -= @rem(o + @round(in), inc);
        } else {
            o = -o + half;
            o = -(o - @rem(o - @round(in), inc));
        }
    }
    const r = d.region orelse return o;
    if (!st.confine) return o;
    const lo = r[k];
    const hi = r[k + 2];
    const size = st.size[k] / st.zoom;
    const left = o + in - lo;
    const right = hi - (o + size - in);
    if (w.app.it.tcl9() and hi - lo <= size - 2 * in) {
        // Tk 9.1: a region that fits in the window stays at its left or
        // top edge, and a scroll does not move it (canvas.test 32.1, bug
        // 2148529).
        o = lo - in;
    } else if (left < 0 and right > 0) {
        const by = @min(right, -left);
        o += if (inc > 0) by - @rem(by, inc) else by;
    } else if (right < 0 and left > 0) {
        const by = @min(-right, left);
        o -= if (inc > 0) by - @rem(by, inc) else by;
    }
    return o;
}

pub fn view(w: *Widget, it: *ztcl.Interp, argv: []const Value, y: bool) ztcl.Error!Value {
    const d = dataOf(w);
    const st = steps(w, y);
    const before = origin(w);
    if (d.region == null) {
        // No scroll region: the fractions are 0 and 1, and a scroll moves the origin with no limit.
        if (argv.len == 2) return scroll.fractionsValue(it.alloc(), .{ 0, 1 });
        var tmp: scroll.View = .{};
        const op = try it.str(argv[2]);
        const o = if (y) &d.free_y else &d.free_x;
        if (std.mem.eql(u8, op, "scroll") and argv.len == 5) {
            const n = try scroll.scrollCount(it, try it.str(argv[3]));
            const what = try it.str(argv[4]);
            o.* = inRange(whole(w, o.* + n * try scroll.scrollUnit(it, what, st)));
        } else if (std.mem.eql(u8, op, "moveto") and argv.len == 4) {
            _ = try dbl(it, argv[3]);
            // The canvas point 0 goes to the inner edge of the border.
            o.* = -insetUnits(w);
        } else {
            _ = try scroll.command(w, it, argv, &tmp, st, false);
        }
        o.* = place(w, y, o.*);
        reportViews(w, moved(w, before));
        scrolled(w);
        return Value.empty;
    }
    syncViews(w);
    const v = if (y) &d.vy else &d.vx;
    // `moveto` puts the origin at the fraction of the region, and
    // `scroll` by an integer count at the sum in whole units, before the
    // snap and the limits, as Tk does.
    var raw: ?f64 = null;
    if (argv.len == 5) {
        const n = std.fmt.parseFloat(f64, std.mem.trim(u8, try it.str(argv[3]), " ")) catch 0.5;
        const what = try it.str(argv[4]);
        const pixels = what.len > 1 and std.mem.startsWith(u8, "pixels", what);
        if (!pixels and std.math.isFinite(n) and n == @trunc(n)) if (scroll.scrollUnit(it, what, st) catch null) |unit| {
            const lo = d.region.?[if (y) 1 else 0] - insetUnits(w);
            raw = whole(w, lo + v.pos + n * unit) - lo;
        };
    }
    if (argv.len == 4 and std.mem.eql(u8, try it.str(argv[2]), "moveto")) {
        if (std.fmt.parseFloat(f64, std.mem.trim(u8, try it.str(argv[3]), " ")) catch null) |f| {
            if (std.math.isFinite(f)) raw = whole(w, f * v.total + @as(f64, if (zoom(w) == 1) 0.5 else 0));
        }
    }
    const r = try scroll.command(w, it, argv, v, st, false);
    // With window items, a scroll of the script goes to its end at once,
    // as in Tk: `winfo y` and `winfo ismapped` of a window give its new
    // place right after `update`.
    if (d.windows > 0 and v.moving) v.jump(v.pos);
    if (argv.len > 2) {
        const start = d.region.?[if (y) 1 else 0] - insetUnits(w);
        const p = place(w, y, start + (raw orelse if (zoom(w) == 1) @round(v.pos) else v.pos)) - start;
        if (p != v.pos) {
            v.pos = p;
            if (!v.moving) v.glide = 0;
        }
        reportViews(w, moved(w, before));
        scrolled(w);
    }
    return r orelse Value.empty;
}

/// The origin O of a scroll in whole canvas units, cut toward zero as in
/// Tk. A zoomed view keeps the fraction: a window pixel is less than a unit.
fn whole(w: *Widget, o: f64) f64 {
    return if (zoom(w) == 1) @trunc(o) else o;
}

/// True when the origin is not at BEFORE. A command that moves the view to
/// the place it has calls no scroll command, as in Tk: two canvases that
/// scroll each other from their scroll commands come to rest.
fn moved(w: *Widget, before: [2]f64) bool {
    const o = origin(w);
    return o[0] != before[0] or o[1] != before[1];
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

/// Moves the origin at once, for `scan dragto`, with the increments and
/// the region as `xview` keeps them. NaN, from an infinite gain with no
/// move, leaves the view as it is.
pub fn scanTo(w: *Widget, x: f64, y: f64) void {
    if (std.math.isNan(x) or std.math.isNan(y)) return;
    const before = origin(w);
    keepOrigin(w, .{ place(w, false, x), place(w, true, y) });
    reportViews(w, moved(w, before));
    scrolled(w);
}

/// Moves the origin at once, for the zoom and `view center`. NaN leaves
/// the view as it is.
pub fn setOrigin(w: *Widget, x: f64, y: f64, clamp: bool) void {
    _ = clamp;
    if (std.math.isNan(x) or std.math.isNan(y)) return;
    const d = dataOf(w);
    const before = origin(w);
    if (d.region) |r| {
        syncViews(w);
        const i = insetUnits(w);
        d.vx.jump(snap(w, false, x - r[0] + i));
        d.vy.jump(snap(w, true, y - r[1] + i));
    } else {
        d.free_x = inRange(x);
        d.free_y = inRange(y);
    }
    reportViews(w, moved(w, before));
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
    try canvas.setZoomText(w, options.index(w, "-zoom"), z);
    // The new origin keeps C at P.
    if (z != d.zoom) canvas.zoomMoved(w);
    // The boxes of the items with `-strokescale 0` follow the zoom.
    if (z != d.zoom and d.fixed_strokes) {
        var oi = d.order.iterator();
        while (oi.next()) |item| if (!item.style.attr.stroke_scale) @import("extent.zig").markStale(w, item);
    }
    d.zoom = z;
    setOrigin(w, c[0] - p[0] / z, c[1] - p[1] / z, true);
}
