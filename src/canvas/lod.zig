//! The level of detail of a canvas (ticket E5 of docs/dev/canvas-scene.md,
//! ztk#1269): how much of one device pixel a very small item covers.
//!
//! The painter (`Painter.speck`) draws an item whose box is under one
//! device pixel on both sides as one box quad on the pixel at the center
//! of the box, with no mesh, and with the alpha times the area that `ink`
//! gives. The outline of a rectangle and an oval is at least one device
//! pixel wide, so it covers the fill of a shape this small, and the box has
//! its color. The outline of another shape gets thin with the zoom, so
//! there the fill and the outline have their shares of the color (`mixed`):
//!
//! - A rectangle and an oval: the area of the shape with its outline. With
//!   no fill it is the same area.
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
//! against each other cancel. There each strip between the heights of two
//! corners counts with the length that is inside, by the fill rule, on its
//! middle line. That is exact when no sides cross in the strip. A high
//! strip is cut in more, so a crossing in it makes only a small error.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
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
            return .{ .color = line orelse col.fill, .area = area * k * @as(f64, if (item.type == .oval) std.math.pi / 4.0 else 1) };
        },
        .arc => {
            if (c.len < 4) return null;
            const r = items.corners(c);
            const rx = (r[2] - r[0]) / 2;
            const ry = (r[3] - r[1]) / 2;
            const t = @min(@abs(std.math.degreesToRadians(a.extent)), 2 * std.math.pi);
            // The curve at the mean radius, and the sides of the slice.
            var len = (rx + ry) / 2 * t;
            if (a.arc_style == .pieslice) len += rx + ry;
            if (a.arc_style == .chord) len += (rx + ry) * @abs(@sin(t / 2));
            if (a.arc_style != .arc) if (col.fill) |f| {
                const chord = if (a.arc_style == .chord) @sin(t) else 0;
                const edge = if (outlined) len * width / 2 else 0;
                return mixed(f, line, rx * ry / 2 * (t - chord), edge, k);
            };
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
                return mixed(f, line, insideArea(&.{c}, .nonzero) orelse return null, edge, k);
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
            if (col.fill) |fill| return mixed(fill, line, insideArea(parts.items, a.fill_rule) orelse return null, area, k);
            return .{ .color = line, .area = area * k };
        },
        .text => {
            const e = item.ex().extent;
            return .{ .color = col.fill, .area = (e[2] - e[0]) * (e[3] - e[1]) * k * text_ink };
        },
        .image, .bitmap, .picture, .window, .group => return null,
    }
}

/// A shape with a fill, and `edge`, the outer half of its outline. The
/// outline covers `edge` two times, and the fill has the rest of the area.
/// The parts mix by their alpha, so a clear outline does not darken a fill.
fn mixed(fill: geom.Color, line: ?geom.Color, inside: f64, edge: f64, k: f64) Ink {
    const area = inside + edge;
    const l = line orelse return .{ .color = fill, .area = area * k };
    const share = if (area > 0) @min(2 * edge / area, 1) else 1;
    const fa = @as(f64, @floatFromInt(fill.a)) * (1 - share);
    const la = @as(f64, @floatFromInt(l.a)) * share;
    if (!(fa + la > 0)) return .{ .color = null, .area = 0 };
    var c = fill;
    inline for (.{ "r", "g", "b" }) |n| {
        const x: f64 = @floatFromInt(@field(fill, n));
        const y: f64 = @floatFromInt(@field(l, n));
        @field(c, n) = @intFromFloat(@round((x * fa + y * la) / (fa + la)));
    }
    c.a = @intFromFloat(@round(fa + la));
    return .{ .color = c, .area = area * k };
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

/// The height of a shape over the most height of a strip of `insideArea`.
const rows = 32;

/// The area inside the closed outlines `parts` by the fill rule. Null for
/// more than 256 corners, or when one line crosses more than 64 sides: the
/// ordinary paint costs less then.
fn insideArea(parts: []const []const f64, rule: items.FillRule) ?f64 {
    if (parts.len == 0) return 0;
    if (parts.len == 1 and convex(parts[0])) return @abs(signedArea(parts[0]));
    var ys: [256]f64 = undefined;
    var corners: usize = 0;
    for (parts) |c| for (0..c.len / 2) |i| {
        if (corners == ys.len) return null;
        ys[corners] = c[2 * i + 1];
        corners += 1;
    };
    sort.stable(f64, ys[0..corners], {}, std.sort.asc(f64));
    const most = (ys[corners - 1] - ys[0]) / rows;
    const Cross = struct {
        x: f64,
        turn: i32,
        fn before(_: void, a: @This(), b: @This()) bool {
            return a.x < b.x;
        }
    };
    var sum: f64 = 0;
    var strip: usize = 0;
    var top = ys[0];
    while (strip + 1 < corners) {
        // The next strip: to the next corner, or a cut of `most`.
        const left = ys[strip + 1] - top;
        if (!(left > 0)) {
            strip += 1;
            continue;
        }
        const cuts = @max(@ceil(left / most), 1);
        const high = left / cuts;
        const y = top + high / 2;
        // Two heights that differ in the last digits: a cut does not move.
        if (!(top + high > top)) {
            strip += 1;
            top = ys[strip];
            continue;
        }
        defer top = if (cuts == 1) ys[strip + 1] else top + high;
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
        sort.stable(Cross, buf[0..n], {}, Cross.before);
        var turns: i32 = 0;
        for (buf[0..n], 1..) |s, next| {
            turns += s.turn;
            const in = if (rule == .evenodd) @mod(turns, 2) != 0 else turns != 0;
            if (in and next < n) sum += (buf[next].x - s.x) * high;
        }
    }
    return sum;
}

/// True for a closed outline that turns once, always to the same hand: the
/// direction in x changes at most twice. A side with no length does not
/// count, as it would hide the turn at its place.
fn convex(c: []const f64) bool {
    const n = c.len / 2;
    var left = false;
    var right = false;
    var flips: usize = 0;
    var first: ?[2]f64 = null;
    var last: [2]f64 = undefined;
    var dx_first: f64 = 0;
    var dx_last: f64 = 0;
    // The pass over the sides ends with the first one again.
    for (0..n + 1) |i| {
        const side: [2]f64 = if (i == n) first orelse return true else .{
            at(c, (i + 1) % n)[0] - at(c, i)[0], at(c, (i + 1) % n)[1] - at(c, i)[1],
        };
        if (side[0] == 0 and side[1] == 0) continue;
        if (first == null) {
            first = side;
        } else {
            const z = last[0] * side[1] - side[0] * last[1];
            if (z > 0) left = true;
            if (z < 0) right = true;
            // A side that goes straight back.
            if (z == 0 and last[0] * side[0] + last[1] * side[1] < 0) return false;
        }
        last = side;
        const dx = std.math.sign(side[0]);
        if (dx == 0 or i == n) continue;
        if (dx_first == 0) dx_first = dx;
        if (dx_last != 0 and dx != dx_last) flips += 1;
        dx_last = dx;
    }
    if (dx_first != dx_last) flips += 1;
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
        // Repeated points, and a spike.
        try T.is(32, rule, &.{&.{ 0, 0, 8, 8, 8, 8, 8, 0, 8, 0, 0, 8 }});
        try T.is(64, rule, &.{&.{ 0, 0, 0, 0, 8, 0, 8, 8, 8, 8, 8, 8, 0, 8 }});
        try T.is(64, rule, &.{&.{ 0, 0, 8, 0, 12, 0, 8, 0, 8, 8, 0, 8 }});
        // Two thin bands far apart.
        try T.is(16, rule, &.{ &.{ 0, 0, 32, 0, 32, 0.25, 0, 0.25 }, &.{ 0, 32, 32, 32, 32, 31.75, 0, 31.75 } });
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

test "lod: the mix of a fill and an outline counts the alpha of each" {
    const red: geom.Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
    const black: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
    const clear: geom.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    try testing.expectEqual(red, mixed(red, null, 10, 0, 1).color.?);
    // Half of the area is the outline.
    try testing.expectEqual(geom.Color{ .r = 128, .g = 0, .b = 0, .a = 255 }, mixed(red, black, 6, 2, 1).color.?);
    try testing.expectEqual(geom.Color{ .r = 255, .g = 0, .b = 0, .a = 128 }, mixed(red, clear, 6, 2, 1).color.?);
    try testing.expectEqual(@as(?geom.Color, null), mixed(clear, clear, 6, 2, 1).color);
}
