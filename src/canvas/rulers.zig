//! The rulers of `ztk::canvas` (ztk#1278, ticket F8 of
//! docs/dev/canvas-scene.md): `rulers PATH ?-size PX?` and `rulers PATH
//! off`.
//!
//! A ruler runs along the top and one along the left of the window, in
//! the layer `ztk::rulers`, a locked layer with `-space screen`: its items
//! are in window pixels, so the view does not move them, and no pick,
//! snap, or history sees them. The marks are in canvas units. The step of
//! a labeled mark is the smallest of 1, 2, and 5 times a power of 10 that
//! is at least 50 window pixels at the zoom, with 5 small marks in a step
//! (2 when they would be closer than 5 pixels).
//!
//! `reportViews` of view.zig, at each paint, sees a change of the origin,
//! the zoom, or the size of the window and asks for a new drawing at the
//! next idle time (`viewMoved`), so the rulers follow a scroll and a zoom
//! with one drawing for each frame that changed the view. A change of the
//! color scheme draws them again in the colors of the new scheme.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const view = @import("view.zig");
const ed = @import("editor.zig");
const Value = ztcl.Value;

const s = ed.s;
const num = ed.num;
const run = ed.run;
const quiet = ed.quiet;

pub const ruler_tag = "ztk::ruler";
pub const ruler_layer = "ztk::rulers";

pub const Rulers = struct {
    size: f64 = 20,
    /// The view of the last drawing: the origin, the zoom, the size, and
    /// 1 for the dark scheme, as a new scheme draws them in its colors.
    seen: [6]f64 = .{ std.math.nan(f64), 0, 0, 0, 0, 0 },
    pending: bool = false,
};

/// The step of the labeled marks in canvas units: 1, 2, or 5 times a
/// power of 10, at least `min_px` window pixels at the zoom `z`.
pub fn step(z: f64, min_px: f64) f64 {
    const want = min_px / z;
    var p = std.math.pow(f64, 10, @floor(std.math.log10(want)));
    while (true) : (p *= 10) {
        for ([_]f64{ 1, 2, 5 }) |m| if (m * p >= want * (1 - 1e-9)) return m * p;
    }
}

/// The text of a mark: no digits after the point for a step of 1 or
/// more, else as many as the step needs.
fn label(a: std.mem.Allocator, v: f64, st: f64) ![]u8 {
    const digits: usize = if (st >= 1) 0 else @intFromFloat(@ceil(-std.math.log10(st) - 1e-9));
    const r = if (@abs(v) < st * 1e-6) 0 else v;
    return switch (digits) {
        0 => std.fmt.allocPrint(a, "{d}", .{@round(r)}),
        1 => std.fmt.allocPrint(a, "{d:.1}", .{r}),
        2 => std.fmt.allocPrint(a, "{d:.2}", .{r}),
        else => std.fmt.allocPrint(a, "{d:.3}", .{r}),
    };
}

/// Called at each paint with the view: asks for a new drawing when the
/// view changed.
pub fn viewMoved(w: *Widget) void {
    const d = canvas.dataOf(w);
    const r = d.rulers orelse return;
    const o = view.origin(w);
    const now: [6]f64 = .{ o[0], o[1], view.zoom(w), @floatFromInt(w.geom.w), @floatFromInt(w.geom.h), @floatFromInt(@intFromBool(w.app.env.dark)) };
    if (std.mem.eql(f64, &now, &r.seen) or r.pending) return;
    r.pending = true;
    const a = w.app.it.alloc();
    var path: std.ArrayList(u8) = .empty;
    ztcl.value.appendElement(a, &path, w.path, false) catch return;
    const script = std.fmt.allocPrint(w.app.gpa, "if {{[winfo exists {s}]}} {{::ztk::canvas rulers {s} redraw}}", .{ path.items, path.items }) catch return;
    defer w.app.gpa.free(script);
    _ = w.app.loop.addIdle(script) catch {};
}

fn layerExists(w: *Widget, it: *ztcl.Interp) ztcl.Error!bool {
    const names = try it.list(try run(it, &.{ s(w.path), s("layer"), s("names") }));
    for (names) |n| if (std.mem.eql(u8, try it.str(n), ruler_layer)) return true;
    return false;
}

/// Draws the rulers again for the view now.
fn draw(w: *Widget, it: *ztcl.Interp, r: *Rulers) ztcl.Error!void {
    r.pending = false;
    const o = view.origin(w);
    const z = view.zoom(w);
    const ww: f64 = @floatFromInt(w.geom.w);
    const wh: f64 = @floatFromInt(w.geom.h);
    const dark = w.app.env.dark;
    r.seen = .{ o[0], o[1], z, ww, wh, @floatFromInt(@intFromBool(dark)) };
    _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(ruler_tag) });
    if (!try layerExists(w, it)) {
        const cur = try run(it, &.{ s(w.path), s("layer"), s("current") });
        _ = try run(it, &.{ s(w.path), s("layer"), s("create"), s(ruler_layer), s("-space"), s("screen"), s("-locked"), s("1") });
        _ = try run(it, &.{ s(w.path), s("layer"), s("current"), cur });
    }
    const a = it.alloc();
    const size = r.size;
    // The colors of the scheme: a band a little apart from the window.
    const bg = if (dark) "#26272b" else "#f2f2f2";
    const line = if (dark) "#6b6d73" else "#9a9a9a";
    const text = if (dark) "#b4b6bc" else "#555555";
    // The numbers take the family of TkSmallCaptionFont at 8 points, so
    // they fit the band with room around them (ztk#2369).
    const font = "ztk::rulerfont";
    _ = it.eval("if {\"ztk::rulerfont\" ni [font names]} {font create ztk::rulerfont {*}[font actual TkSmallCaptionFont] -size 8}") catch {};
    const rect = struct {
        fn f(ww_: *Widget, it_: *ztcl.Interp, x0: f64, y0: f64, x1: f64, y1: f64, fill: []const u8) ztcl.Error!void {
            _ = try quiet(ww_, it_, &.{ s(ww_.path), s("create"), s("rectangle"), try num(it_, x0), try num(it_, y0), try num(it_, x1), try num(it_, y1), s("-fill"), s(fill), s("-outline"), s(""), s("-tags"), s(ruler_tag) });
        }
    }.f;
    const seg = struct {
        fn f(ww_: *Widget, it_: *ztcl.Interp, x0: f64, y0: f64, x1: f64, y1: f64, col: []const u8) ztcl.Error!void {
            _ = try quiet(ww_, it_, &.{ s(ww_.path), s("create"), s("line"), try num(it_, x0), try num(it_, y0), try num(it_, x1), try num(it_, y1), s("-fill"), s(col), s("-tags"), s(ruler_tag) });
        }
    }.f;
    try rect(w, it, 0, 0, ww, size, bg);
    try rect(w, it, 0, 0, size, wh, bg);
    try seg(w, it, size, size - 0.5, ww, size - 0.5, line);
    try seg(w, it, size - 0.5, size, size - 0.5, wh, line);
    const st = step(z, 50);
    const minor = if (st / 5 * z >= 5) st / 5 else st / 2;
    // Each axis: the canvas units from the edge of the ruler to the end
    // of the window.
    for (0..2) |ax| {
        const span = if (ax == 0) ww else wh;
        const c0 = o[ax] + size / z;
        const c1 = o[ax] + span / z;
        // The marks by their number: a mark is at least 2 pixels wide, so
        // the count has a limit also where a step changes no digit of a far
        // origin.
        const first = @floor(c0 / minor);
        const count: usize = @intFromFloat(@min(@ceil(span / (minor * z)), 1e5) + 1);
        for (0..count) |k| {
            const v = (first + @as(f64, @floatFromInt(k))) * minor;
            if (v > c1) break;
            const px = (v - o[ax]) * z;
            if (px < size) continue;
            const major = @abs(v / st - @round(v / st)) < 1e-6;
            const len = if (major) size * 0.6 else size * 0.25;
            if (ax == 0) {
                try seg(w, it, px, size - len, px, size, line);
            } else try seg(w, it, size - len, px, size, px, line);
            if (!major) continue;
            const t = try label(a, @round(v / minor) * minor, st);
            if (ax == 0) {
                _ = try quiet(w, it, &.{ s(w.path), s("create"), s("text"), try num(it, px + 2), s("1"), s("-text"), s(t), s("-anchor"), s("nw"), s("-fill"), s(text), s("-font"), s(font), s("-tags"), s(ruler_tag) });
            } else {
                _ = try quiet(w, it, &.{ s(w.path), s("create"), s("text"), s("1"), try num(it, px - 2), s("-text"), s(t), s("-anchor"), s("nw"), s("-angle"), s("90"), s("-fill"), s(text), s("-font"), s(font), s("-tags"), s(ruler_tag) });
            }
        }
    }
    try rect(w, it, 0, 0, size, size, bg);
    _ = try quiet(w, it, &.{ s(w.path), s("layer"), s("set"), s(ruler_tag), s(ruler_layer) });
}

/// `ztk::canvas rulers PATH ?-size PX?`, `rulers PATH off`, and the
/// internal `rulers PATH redraw`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const gpa = w.app.gpa;
    const d = canvas.dataOf(w);
    if (args.len == 1 and std.mem.eql(u8, try it.str(args[0]), "redraw")) {
        if (d.rulers) |r| try draw(w, it, r);
        return Value.empty;
    }
    if (args.len == 1 and std.mem.eql(u8, try it.str(args[0]), "off")) {
        if (d.rulers) |r| {
            gpa.destroy(r);
            d.rulers = null;
            _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(ruler_tag) });
        }
        return Value.empty;
    }
    if (args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::canvas rulers pathName ?-size pixels?\" or \"ztk::canvas rulers pathName off\"", .{});
    var size: ?f64 = null;
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        if (!std.mem.eql(u8, opt, "-size")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -size", .{opt});
        const v = try it.real(args[k + 1]);
        if (!(v >= 8 and v <= 100)) return it.fail("the size must be from 8 to 100 pixels", .{});
        size = v;
    }
    const r = d.rulers orelse blk: {
        const n = try gpa.create(Rulers);
        n.* = .{};
        d.rulers = n;
        break :blk n;
    };
    if (size) |v| r.size = v;
    try draw(w, it, r);
    return Value.empty;
}

test "rulers: the step of the marks" {
    const t = std.testing;
    try t.expectEqual(@as(f64, 50), step(1, 50));
    try t.expectEqual(@as(f64, 20), step(4, 50));
    try t.expectEqual(@as(f64, 100), step(0.5, 50));
    try t.expectEqual(@as(f64, 0.5), step(100, 50));
    try t.expectEqual(@as(f64, 200), step(0.3, 50));
}

test "rulers: the colors follow the scheme" {
    const Harness = @import("../testing.zig").Harness;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The fill of the bands of the rulers.
    const script = "lsort -unique [lmap i [.c find withtag " ++ ruler_tag ++ "] {if {[.c type $i] ne {rectangle}} continue; .c itemcget $i -fill}]";
    _ = try h.eval("canvas .c -width 200 -height 150; pack .c; ztk::canvas rulers .c");
    try h.update();
    try std.testing.expectEqualStrings("{#f2f2f2}", try h.eval(script));
    _ = try h.eval("ztk::style scheme dark");
    try h.update();
    try h.update();
    try std.testing.expectEqualStrings("{#26272b}", try h.eval(script));
}
