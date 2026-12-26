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
//! - A polygon, an arc, and a path: the area inside the points, and the
//!   outer half of the outline. A line, and a shape with no fill: the
//!   length of the outline times its width.
//! - A text: a sixth of its box, which is the share that glyphs cover.
//!
//! An image, a bitmap, and a picture have no single color, and a window is
//! a widget, so they paint as at any size. An item with a stipple,
//! `-fills`, or `-strokes` does too.
//!
//! The area inside comes from the sides (the shoelace formula) for one
//! convex outline only. In each other shape the areas of parts that turn
//! against each other cancel, so there it is the mean of the lengths that
//! are inside, by the fill rule, on `rows` lines through the shape.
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
            if (col.fill) |f| {
                const edge = if (outlined) lengthOf(c, true) * width / 2 else 0;
                return .{ .color = f, .area = ((insideArea(&.{c}, .nonzero) orelse return null) + edge) * k };
            }
            return .{ .color = line, .area = lengthOf(c, true) * width * k * dashShare(col.dash) };
        },
        .path => {
            var f = try pathitem.flat(gpa, item, pathitem.tolerance);
            defer f.deinit(gpa);
            var area: f64 = 0;
            var parts: std.ArrayListUnmanaged([]const f64) = .empty;
            defer parts.deinit(gpa);
            for (f.subs) |s| {
                const flat: []const f64 = @as([*]const f64, @ptrCast(s.pts.ptr))[0 .. s.pts.len * 2];
                const len = lengthOf(flat, s.closed) * width;
                if (col.fill == null) {
                    area += len * dashShare(col.dash);
                    continue;
                }
                if (outlined) area += len / 2;
                if (s.pts.len > 2) try parts.append(gpa, flat);
            }
            if (col.fill != null) area += insideArea(parts.items, a.fill_rule) orelse return null;
            return .{ .color = col.fill orelse line, .area = area * k };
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

/// The lines through a shape that `insideArea` measures.
const rows = 32;

/// The area inside the closed outlines `parts` by the fill rule. Null when
/// one line crosses more than 64 sides.
fn insideArea(parts: []const []const f64, rule: items.FillRule) ?f64 {
    if (parts.len == 0) return 0;
    if (parts.len == 1 and convex(parts[0])) return @abs(signedArea(parts[0]));
    var top = std.math.inf(f64);
    var bottom = -std.math.inf(f64);
    for (parts) |c| for (0..c.len / 2) |i| {
        top = @min(top, c[2 * i + 1]);
        bottom = @max(bottom, c[2 * i + 1]);
    };
    const Cross = struct {
        x: f64,
        turn: i32,
        fn before(_: void, a: @This(), b: @This()) bool {
            return a.x < b.x;
        }
    };
    var sum: f64 = 0;
    for (0..rows) |row| {
        const y = top + (bottom - top) * (@as(f64, @floatFromInt(row)) + 0.5) / rows;
        var buf: [64]Cross = undefined;
        var n: usize = 0;
        for (parts) |c| for (0..c.len / 2) |i| {
            const a = at(c, i);
            const b = at(c, (i + 1) % (c.len / 2));
            if ((a[1] <= y) == (b[1] <= y)) continue;
            if (n == buf.len) return null;
            buf[n] = .{ .x = a[0] + (y - a[1]) / (b[1] - a[1]) * (b[0] - a[0]), .turn = if (b[1] > a[1]) 1 else -1 };
            n += 1;
        };
        std.mem.sort(Cross, buf[0..n], {}, Cross.before);
        var turns: i32 = 0;
        for (buf[0..n], 1..) |s, next| {
            turns += s.turn;
            const in = if (rule == .evenodd) @mod(turns, 2) != 0 else turns != 0;
            if (in and next < n) sum += buf[next].x - s.x;
        }
    }
    return sum * (bottom - top) / rows;
}

/// True for a closed outline that turns once, always to the same hand: the
/// direction in x changes at most twice.
fn convex(c: []const f64) bool {
    var n = c.len / 2;
    while (n > 1 and c[2 * n - 2] == c[0] and c[2 * n - 1] == c[1]) n -= 1;
    if (n < 3) return true;
    var left = false;
    var right = false;
    var flips: usize = 0;
    var first: f64 = 0;
    var last: f64 = 0;
    for (0..n) |i| {
        const a = at(c, i);
        const b = at(c, (i + 1) % n);
        const d = at(c, (i + 2) % n);
        const z = (b[0] - a[0]) * (d[1] - b[1]) - (d[0] - b[0]) * (b[1] - a[1]);
        if (z > 0) left = true;
        if (z < 0) right = true;
        const dx = std.math.sign(b[0] - a[0]);
        if (dx == 0) continue;
        if (first == 0) first = dx;
        if (last != 0 and dx != last) flips += 1;
        last = dx;
    }
    if (first != last) flips += 1;
    return !(left and right) and flips <= 2;
}

fn at(c: []const f64, i: usize) [2]f64 {
    return c[2 * i ..][0..2].*;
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

test "lod: the area inside follows the fill rule, whichever way the parts turn" {
    const T = struct {
        fn is(want: f64, rule: items.FillRule, comptime parts: []const []const f64) !void {
            // Each part in both directions, and far from the origin.
            for (0..@as(usize, 1) << parts.len) |mask| {
                var store: [parts.len][32]f64 = undefined;
                var got: [parts.len][]const f64 = undefined;
                inline for (parts, 0..) |pts, k| {
                    var i: usize = 0;
                    while (i < pts.len) : (i += 2) {
                        const from = if (mask >> k & 1 == 1) pts.len - 2 - i else i;
                        store[k][i..][0..2].* = .{ pts[from] + 4096, pts[from + 1] - 4096 };
                    }
                    got[k] = store[k][0..pts.len];
                }
                try testing.expectApproxEqAbs(want, insideArea(&got, rule).?, want * 0.02);
            }
        }
    };
    const square = &[_]f64{ 0, 0, 8, 0, 8, 8, 0, 8 };
    for ([_]items.FillRule{ .nonzero, .evenodd }) |rule| {
        try T.is(64, rule, &.{square});
        try T.is(64, rule, &.{&.{ 0, 0, 8, 0, 8, 8, 0, 8, 0, 0 }});
        // Two squares side by side, an L, and two bow ties.
        try T.is(128, rule, &.{ square, &.{ 12, 0, 20, 0, 20, 8, 12, 8 } });
        try T.is(48, rule, &.{&.{ 0, 0, 8, 0, 8, 4, 4, 4, 4, 8, 0, 8 }});
        try T.is(32, rule, &.{&.{ 0, 0, 8, 8, 8, 0, 0, 8 }});
        try T.is(32, rule, &.{&.{ 0, 0, 4, 4, 8, 0, 8, 8, 4, 4, 0, 8 }});
        try T.is(0, rule, &.{&.{ 0, 0, 8, 0, 4, 0 }});
    }
    // A square in a square is a hole for one rule, in both directions.
    const inner = &[_]f64{ 2, 2, 6, 2, 6, 6, 2, 6 };
    try T.is(48, .evenodd, &.{ square, inner });
    try testing.expectApproxEqAbs(@as(f64, 64), insideArea(&.{ square, inner }, .nonzero).?, 1);
    try testing.expectApproxEqAbs(@as(f64, 48), insideArea(&.{ square, &.{ 2, 2, 2, 6, 6, 6, 6, 2 } }, .nonzero).?, 1);
    // Two turns around a square, and a star drawn in one line.
    const twice = [_]f64{ 0, 0, 8, 0, 8, 8, 0, 8, 0, 0, 8, 0, 8, 8, 0, 8 };
    try testing.expectApproxEqAbs(@as(f64, 64), insideArea(&.{&twice}, .nonzero).?, 1);
    try testing.expectApproxEqAbs(@as(f64, 0), insideArea(&.{&twice}, .evenodd).?, 1);
}
