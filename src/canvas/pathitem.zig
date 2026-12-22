//! The path item of a canvas (ticket C1 of docs/dev/canvas-scene.md,
//! ztk#1252): its box, its hit test, and the work of `CANVAS path`.
//!
//! The item keeps its segments (`pathdata.zig`) in its extension record,
//! and its coordinates are their points. The box, the hit test, and the
//! paint flatten the segments to points at a tolerance. A point is
//! inside by the fill rule of the item: the winding number of its
//! subpaths, each one closed, is not 0 (`nonzero`) or is odd (`evenodd`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const items = @import("items.zig");
const pathdata = @import("../draw/pathdata.zig");
const ItemT = @import("canvas.zig").ItemT;

/// The tolerance of the box and of the hit test, in item units.
pub const tolerance = 0.1;

/// The flattened subpaths of a path item. The caller frees them.
pub fn flat(gpa: std.mem.Allocator, item: *ItemT, tol: f64) !pathdata.Flat {
    return pathdata.flatten(gpa, item.pathSegs(), tol);
}

/// The box of the points of the flattened subpaths.
pub fn bounds(f: pathdata.Flat) ?[4]f64 {
    if (f.all.len == 0) return null;
    var b: [4]f64 = .{ f.all[0][0], f.all[0][1], f.all[0][0], f.all[0][1] };
    for (f.all) |p| b = .{ @min(b[0], p[0]), @min(b[1], p[1]), @max(b[2], p[0]), @max(b[3], p[1]) };
    return b;
}

/// The winding number of the point (x, y) for the subpaths, each one
/// closed.
pub fn winding(f: pathdata.Flat, x: f64, y: f64) i32 {
    var wn: i32 = 0;
    for (f.subs) |s| {
        const c = s.pts;
        for (c, 0..) |a, i| {
            const b = c[(i + 1) % c.len];
            const cross = (b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1]);
            if (a[1] <= y) {
                if (b[1] > y and cross > 0) wn += 1;
            } else if (b[1] <= y and cross < 0) wn -= 1;
        }
    }
    return wn;
}

pub fn inside(f: pathdata.Flat, rule: items.FillRule, x: f64, y: f64) bool {
    const wn = winding(f, x, y);
    return if (rule == .evenodd) @mod(wn, 2) != 0 else wn != 0;
}

/// The distance from (x, y) to the path: 0 inside a filled path, else
/// the distance to its outline less the part of the stroke on the side
/// of the point. An open subpath has its stroke on the center.
pub fn dist(gpa: std.mem.Allocator, item: *ItemT, width: f64, x: f64, y: f64) f64 {
    var f = flat(gpa, item, tolerance) catch return std.math.inf(f64);
    defer f.deinit(gpa);
    const a = &item.style.attr;
    const in = inside(f, a.fill_rule, x, y);
    if (a.fill != null and in) return 0;
    const span = items.drawnSpan(.path, a, width);
    var best: f64 = std.math.inf(f64);
    for (f.subs) |s| {
        const n = s.pts.len;
        const h = if (!s.closed) span.open else if (in) span.in else span.out;
        if (n == 1) best = @min(best, std.math.hypot(x - s.pts[0][0], y - s.pts[0][1]) - h);
        const sides = if (s.closed) n else n - 1;
        for (0..sides) |i| {
            const p = s.pts[i];
            const q = s.pts[(i + 1) % n];
            best = @min(best, items.segDist(x, y, p[0], p[1], q[0], q[1]) - h);
        }
    }
    return @max(best, 0);
}

/// True when `segsOf` gives segments for the item.
pub fn hasSegs(item: *const ItemT) bool {
    return switch (item.type) {
        .path => true,
        .arc, .line, .oval, .polygon, .rectangle => item.coord_len >= 4,
        .bitmap, .image, .text, .window, .picture => false,
    };
}

/// The path data of an item of another type, as segments in item space:
/// a polygon, a line, a rectangle, an oval, or an arc. Null for a text,
/// an image, a bitmap, or a window.
pub fn segsOf(gpa: std.mem.Allocator, item: *ItemT) !?[]pathdata.Seg {
    const c = item.coords();
    const a = &item.style.attr;
    var out: std.ArrayListUnmanaged(pathdata.Seg) = .empty;
    errdefer out.deinit(gpa);
    switch (item.type) {
        .path => try out.appendSlice(gpa, item.pathSegs()),
        .line, .polygon => {
            if (c.len < 4) return null;
            if (a.smooth != .none and c.len >= 6) {
                var sm: std.ArrayListUnmanaged([2]f64) = .empty;
                defer sm.deinit(gpa);
                try items.smoothPoints(gpa, &sm, c, a.spline_steps, a.smooth == .raw, item.type == .polygon);
                for (sm.items, 0..) |p, i| try out.append(gpa, if (i == 0) .{ .move = p } else .{ .line = p });
            } else {
                var i: usize = 0;
                while (i + 1 < c.len) : (i += 2) {
                    const p: pathdata.P = .{ c[i], c[i + 1] };
                    try out.append(gpa, if (i == 0) .{ .move = p } else .{ .line = p });
                }
            }
            if (item.type == .polygon) try out.append(gpa, .close);
        },
        .rectangle => {
            if (c.len < 4) return null;
            const k = items.corners(c);
            try out.appendSlice(gpa, &.{ .{ .move = .{ k[0], k[1] } }, .{ .line = .{ k[2], k[1] } }, .{ .line = .{ k[2], k[3] } }, .{ .line = .{ k[0], k[3] } }, .close });
        },
        .oval => {
            if (c.len < 4) return null;
            const k = items.corners(c);
            const rx = (k[2] - k[0]) / 2;
            const ry = (k[3] - k[1]) / 2;
            const cy = (k[1] + k[3]) / 2;
            try out.appendSlice(gpa, &.{
                .{ .move = .{ k[2], cy } },
                .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = false, .sweep = true, .to = .{ k[0], cy } } },
                .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = false, .sweep = true, .to = .{ k[2], cy } } },
                .close,
            });
        },
        .arc => {
            if (c.len < 4) return null;
            const k = items.corners(c);
            const rx = (k[2] - k[0]) / 2;
            const ry = (k[3] - k[1]) / 2;
            const cx = (k[0] + k[2]) / 2;
            const cy = (k[1] + k[3]) / 2;
            // Tk turns anticlockwise from 3 o'clock with y up the screen.
            const s0 = std.math.degreesToRadians(a.start);
            const s1 = std.math.degreesToRadians(a.start + a.extent);
            const p0: pathdata.P = .{ cx + rx * @cos(s0), cy - ry * @sin(s0) };
            const p1: pathdata.P = .{ cx + rx * @cos(s1), cy - ry * @sin(s1) };
            if (a.arc_style == .pieslice) try out.appendSlice(gpa, &.{ .{ .move = .{ cx, cy } }, .{ .line = p0 } }) else try out.append(gpa, .{ .move = p0 });
            // A full turn: two halves, as one arc of the same start and end draws nothing.
            const ext = std.math.clamp(a.extent, -360, 360);
            const sweep = ext < 0;
            if (@abs(ext) >= 360) {
                const sm = std.math.degreesToRadians(a.start + ext / 2);
                const pm: pathdata.P = .{ cx + rx * @cos(sm), cy - ry * @sin(sm) };
                try out.append(gpa, .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = false, .sweep = sweep, .to = pm } });
            }
            try out.append(gpa, .{ .arc = .{ .rx = rx, .ry = ry, .rot = 0, .large = @abs(ext) > 180 and @abs(ext) < 360, .sweep = sweep, .to = p1 } });
            if (a.arc_style != .arc) try out.append(gpa, .close);
        },
        else => return null,
    }
    return try out.toOwnedSlice(gpa);
}
