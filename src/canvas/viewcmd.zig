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

const usage = "zoom, box, center, map, or unmap";

pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} view {s} ?arg ...?\"", .{ w.path, "zoom|box|center|map|unmap" });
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
    return it.fail("bad view option \"{s}\": must be {s}", .{ sub, usage });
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
