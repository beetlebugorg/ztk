//! The level of detail of a canvas (ticket E5 of docs/dev/canvas-scene.md,
//! ztk#1269): how much of one device pixel a very small item covers.
//!
//! The painter (`Painter.speck`) draws an item whose box is under one
//! device pixel on both sides as one box quad on the pixel at the center
//! of the box, with no mesh. Its color is the fill, or the outline when
//! the item has no fill, with the alpha times the area that `ink` gives:
//!
//! - A rectangle and an oval: the area of the shape with its outline. With
//!   no fill it is the same area, because the paint of an outline is at
//!   least one device pixel wide and covers a shape this small.
//! - A polygon, an arc, and a path: the area inside the points. A line, and
//!   a shape with no fill: the length of the outline times its width.
//! - A text: a sixth of its box, which is the share that glyphs cover.
//!
//! An image, a bitmap, and a picture have no single color, and a window is
//! a widget, so they paint as at any size. An item with a stipple,
//! `-fills`, or `-strokes` does too.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const items = @import("items.zig");
const pathitem = @import("pathitem.zig");
const xform = @import("xform.zig");
const ItemT = @import("canvas.zig").ItemT;
const Colors = @import("painter.zig").Colors;

/// The share of the box of a text that its glyphs cover. The snapshots of
/// 25 texts (5 fonts, 5 strings) gave 0.12 to 0.19.
const text_ink = 1.0 / 6.0;

/// A color, null when the item covers no pixel, and the area that it
/// covers in square canvas units.
pub const Ink = struct { color: ?geom.Color, area: f64 };

/// What `item` covers. Null for an item that has to paint in full. The box
/// of the item (`itemBox`) must be up to date: a text reads its extent.
pub fn ink(gpa: std.mem.Allocator, item: *ItemT, col: Colors) !?Ink {
    const a = &item.style.attr;
    const c = item.coords();
    if (col.fill_mask != null or col.outline_mask != null or a.fills.len > 0 or a.strokes.len > 0) return null;
    const m = a.transform orelse xform.identity;
    const k = @abs(xform.det(m));
    const width = @max(col.width, 1);
    const outlined = col.outline != null and col.width > 0;
    const line: ?geom.Color = if (outlined) col.outline else null;
    switch (item.type) {
        .rectangle, .oval => {
            if (c.len < 4) return null;
            const r = items.corners(c);
            const grow = if (outlined) width else 0;
            const area = (r[2] - r[0] + grow) * (r[3] - r[1] + grow);
            return .{ .color = col.fill orelse line, .area = area * k * @as(f64, if (item.type == .oval) std.math.pi / 4.0 else 1) };
        },
        .arc => {
            if (c.len < 4) return null;
            const r = items.corners(c);
            const rx = (r[2] - r[0]) / 2;
            const ry = (r[3] - r[1]) / 2;
            const t = @min(@abs(std.math.degreesToRadians(a.extent)), 2 * std.math.pi);
            if (a.arc_style != .arc) if (col.fill) |f| {
                const chord = if (a.arc_style == .chord) @sin(t) else 0;
                return .{ .color = f, .area = rx * ry / 2 * (t - chord) * k };
            };
            // The curve at the mean radius, and the sides of the slice.
            var len = (rx + ry) / 2 * t;
            if (a.arc_style == .pieslice) len += rx + ry;
            if (a.arc_style == .chord) len += (rx + ry) * @abs(@sin(t / 2));
            return .{ .color = line, .area = len * width * k * dashShare(col.dash) };
        },
        .line => {
            if (c.len < 4) return null;
            var area = lengthOf(c, false) * width * dashShare(col.dash);
            const n = c.len;
            if (a.arrow == .first or a.arrow == .both) area += headArea(items.arrowPoly64(c[0], c[1], c[2], c[3], a.arrow_shape, col.width));
            if (a.arrow == .last or a.arrow == .both) area += headArea(items.arrowPoly64(c[n - 2], c[n - 1], c[n - 4], c[n - 3], a.arrow_shape, col.width));
            return .{ .color = col.fill, .area = area * k };
        },
        .polygon => {
            if (c.len < 4) return null;
            if (col.fill) |f| return .{ .color = f, .area = @abs(signedArea(c)) * k };
            return .{ .color = line, .area = lengthOf(c, true) * width * k * dashShare(col.dash) };
        },
        .path => {
            var f = try pathitem.flat(gpa, item, pathitem.tolerance);
            defer f.deinit(gpa);
            var area: f64 = 0;
            for (f.subs) |s| {
                const flat: []const f64 = @as([*]const f64, @ptrCast(s.pts.ptr))[0 .. s.pts.len * 2];
                // A hole turns the other way, so its area goes off the sum.
                area += if (col.fill != null) signedArea(flat) else lengthOf(flat, s.closed) * width * dashShare(col.dash);
            }
            return .{ .color = col.fill orelse line, .area = @abs(area) * k };
        },
        .text => {
            const e = item.ex().extent;
            return .{ .color = col.fill, .area = (e[2] - e[0]) * (e[3] - e[1]) * k * text_ink };
        },
        .image, .bitmap, .picture, .window => return null,
    }
}

/// The area inside the points x0 y0 x1 y1 ..., with the sign of its turn.
/// The points are relative to the first one, so an item far from the
/// origin loses no digits.
fn signedArea(c: []const f64) f64 {
    var sum: f64 = 0;
    var i: usize = 2;
    while (i + 3 < c.len) : (i += 2) sum += (c[i] - c[0]) * (c[i + 3] - c[1]) - (c[i + 2] - c[0]) * (c[i + 1] - c[1]);
    return sum / 2;
}

/// The length of the polyline of the points, with the side back to the
/// first point when `closed`.
fn lengthOf(c: []const f64, closed: bool) f64 {
    var sum: f64 = 0;
    var i: usize = 0;
    while (i + 3 < c.len) : (i += 2) sum += std.math.hypot(c[i + 2] - c[i], c[i + 3] - c[i + 1]);
    if (closed and c.len >= 4) sum += std.math.hypot(c[0] - c[c.len - 2], c[1] - c[c.len - 1]);
    return sum;
}

fn headArea(h: items.ArrowPoly64) f64 {
    return @abs(signedArea(@as(*const [12]f64, @ptrCast(&h.poly))));
}

/// The part of a dashed line that has ink.
fn dashShare(d: items.Dash) f64 {
    if (d.n < 2) return 1;
    var on: f64 = 0;
    var all: f64 = 0;
    for (d.v[0..d.n], 0..) |v, i| {
        all += v;
        if (i % 2 == 0) on += v;
    }
    return if (all > 0) on / all else 1;
}

const testing = std.testing;

test "lod: the area and the length of points far from the origin" {
    const sq = [_]f64{ 1e6, 1e6, 1e6 + 4, 1e6, 1e6 + 4, 1e6 + 3, 1e6, 1e6 + 3 };
    try testing.expectEqual(@as(f64, 12), signedArea(&sq));
    try testing.expectEqual(@as(f64, 11), lengthOf(&sq, false));
    try testing.expectEqual(@as(f64, 14), lengthOf(&sq, true));
    try testing.expectEqual(@as(f64, 0), signedArea(sq[0..2]));
    var d: items.Dash = .{ .n = 2 };
    d.v[0] = 6;
    d.v[1] = 2;
    try testing.expectEqual(@as(f64, 0.75), dashShare(d));
}
