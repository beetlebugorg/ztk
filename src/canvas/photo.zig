//! `PATHNAME image IMAGENAME ?SUBSAMPLE? ?ZOOM? ?-box BOX? ?-zoom SCALE?`
//! of Tk 9 (`canvas.zig`): the canvas paints its items into a photo, over
//! the scroll region or the size of the widget, with a subsample that
//! keeps each Nth pixel and a zoom that repeats each pixel.
//!
//! The options of ztk (ztk#1283): `-box {X0 Y0 X1 Y1}` paints that area of
//! the canvas in place of the scroll region, and `-zoom SCALE` paints the
//! items at that scale, so the vectors and the text stay sharp. The photo
//! is the box times the scale, at most 8192 pixels on each side.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const anim = @import("../anim.zig");
const scene = @import("../scene.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Painter = @import("painter.zig").Painter;
const colorF = @import("painter.zig").colorF;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const itemBox = @import("extent.zig").itemBox;

// ---- The canvas into a photo ----

/// `PATHNAME image IMAGENAME ?SUBSAMPLE? ?ZOOM?` of Tk 9: draws the items
/// into a photo. The region is the scroll region, both ends counted, as
/// the canvas-23 tests of Tk 9.1 record (`0 0 9 9` gives 10 by 10), or
/// else the size of the widget from 0,0. The background is the color of
/// the canvas. A subsample keeps each Nth pixel, and a zoom repeats each
/// pixel N times. The CPU renderer draws at one pixel for each point.
pub fn toPhoto(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    // The words of Tk, then the options of ztk.
    var npos: usize = 0;
    while (npos < args.len) : (npos += 1) {
        const t = try it.str(args[npos]);
        if (npos > 0 and t.len >= 2 and t[0] == '-' and std.ascii.isAlphabetic(t[1])) break;
    }
    if (npos < 1 or npos > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} image imagename ?subsample? ?zoom?\"", .{w.path});
    var box: ?[4]f64 = null;
    var scale: f64 = 1;
    var k = npos;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{opt});
        if (std.mem.eql(u8, opt, "-box")) {
            const l = try it.list(args[k + 1]);
            if (l.len != 4) return it.fail("bad box \"{s}\": must be x0 y0 x1 y1", .{try it.str(args[k + 1])});
            var b: [4]f64 = undefined;
            for (l, &b) |v, *o| o.* = try it.real(v);
            if (!(b[2] > b[0] and b[3] > b[1])) return it.fail("bad box \"{s}\": must be x0 y0 x1 y1 with x1 > x0 and y1 > y0", .{try it.str(args[k + 1])});
            box = b;
        } else if (std.mem.eql(u8, opt, "-zoom")) {
            scale = try it.real(args[k + 1]);
            if (!(scale >= 0.01 and scale <= 64)) return it.fail("bad zoom \"{s}\": must be from 0.01 to 64", .{try it.str(args[k + 1])});
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -box or -zoom", .{opt});
    }
    const app = w.app;
    const name = try it.str(args[0]);
    @import("../tkicons.zig").ensure(app, name);
    const photo = app.images.find(name) orelse return options.failCode(it, "TK LOOKUP IMAGE", name, "image \"{s}\" {s}", .{ name, options.notExist(it) });
    const sub: u32 = if (npos >= 2) try factor(it, args[1]) else 1;
    const zoom: u32 = if (npos >= 3) try factor(it, args[2]) else 1;
    const d = dataOf(w);
    var x0: f64 = 0;
    var y0: f64 = 0;
    // A canvas with no place yet in its parent has the size it asks for.
    const placed = w.geom.w > 1 or w.geom.h > 1;
    if (!placed) {
        app.ensureStyle(w);
        @import("../layout.zig").measureNow(w);
    }
    var wd: u32 = @intCast(std.math.clamp(if (placed) w.geom.w else w.req.w, 1, 8192));
    var ht: u32 = @intCast(std.math.clamp(if (placed) w.geom.h else w.req.h, 1, 8192));
    if (d.region) |r| {
        x0 = r[0];
        y0 = r[1];
        wd = @intFromFloat(std.math.clamp(@floor(r[2] - r[0]) + 1, 1, 8192));
        ht = @intFromFloat(std.math.clamp(@floor(r[3] - r[1]) + 1, 1, 8192));
    }
    if (box) |r| {
        x0 = r[0];
        y0 = r[1];
        wd = @intFromFloat(std.math.clamp(@ceil(r[2] - r[0]), 1, 8192));
        ht = @intFromFloat(std.math.clamp(@ceil(r[3] - r[1]), 1, 8192));
    }
    if (scale != 1) {
        wd = @intFromFloat(std.math.clamp(@ceil(@as(f64, @floatFromInt(wd)) * scale), 1, 8192));
        ht = @intFromFloat(std.math.clamp(@ceil(@as(f64, @floatFromInt(ht)) * scale), 1, 8192));
    }
    const gpa = app.gpa;
    var sc: scene.Scene = .{};
    defer sc.deinit(gpa);
    sc.reset(wd, ht);
    const st = anim.shown(app, w);
    sc.clear = colorF(st.background);
    var b = scene.Builder.init(gpa, &sc, 1);
    var pt: Painter = .{ .w = w, .b = &b, .xf = .{ .ox = -x0, .oy = -y0, .s = scale, .clip = b.clip }, .fg = st.color, .gpa = gpa };
    var oi4 = d.order.iterator();
    while (oi4.next()) |item| {
        if (effState(w, item) == .hidden) continue;
        _ = itemBox(w, item) orelse continue;
        pt.item(item) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return it.fail("cannot draw the canvas: {s}", .{@errorName(e)});
        };
    }
    var full: @import("../render/renderer.zig").Image = .{ .width = wd, .height = ht, .pixels = try gpa.alloc(u8, @as(usize, wd) * ht * 4) };
    defer gpa.free(full.pixels);
    @import("../render/cpu.zig").render(&sc, &app.atlas, &full);
    // The subsample and the zoom.
    const ow = (wd + sub - 1) / sub * zoom;
    const oh = (ht + sub - 1) / sub * zoom;
    const out = try gpa.alloc(u8, @as(usize, ow) * oh * 4);
    defer gpa.free(out);
    for (0..oh) |oy| {
        const sy = oy / zoom * sub;
        for (0..ow) |ox| {
            const sx = ox / zoom * sub;
            @memcpy(out[(oy * ow + ox) * 4 ..][0..4], full.pixels[(sy * wd + sx) * 4 ..][0..4]);
        }
    }
    const image = @import("../image.zig");
    try image.setSize(app, photo, ow, oh);
    try image.putBlock(app, photo, .{ .pixels = out.ptr, .width = @intCast(ow), .height = @intCast(oh), .pitch = @intCast(ow * 4), .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } }, 0, 0, @intCast(ow), @intCast(oh), false);
    return Value.empty;
}

/// A subsample or a zoom: a whole number of 1 or more.
fn factor(it: *ztcl.Interp, v: Value) ztcl.Error!u32 {
    const text = try it.str(v);
    const n = std.fmt.parseInt(i64, std.mem.trim(u8, text, " \t"), 10) catch return options.notInt(it, text);
    if (n < 1 or n > 64) return it.fail("bad factor \"{s}\": must be 1 to 64", .{text});
    return @intCast(n);
}
