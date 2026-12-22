//! The bands of a gradient of more than two stops for a GPU. Such a
//! gradient is one box for each pair of stops, each with the size of the
//! whole box and a window of the gradient line (`uv`: start, end, 1 for
//! the last part, 1). A shader gives each pixel outside the window alpha
//! 0, but it runs there, so N stops filled the box N - 1 times (ztk#2520).
//!
//! A window is a band between two parallel lines. `cut` puts strips over
//! the band, in rows or in columns, whichever side the lines cross less.
//! Each strip is the same box with its clip cut to the pixels that the
//! band can reach in the strip, so a pixel has the same color as before.
//! Two strips of neighbor windows share the pixels beside their line: the
//! line moves `slack` pixels across a strip, or more when the band needs
//! more than `max_strips` strips, and there is a margin of one pixel. The
//! box that draws the border keeps its edge, as wide as the border and the
//! radius, so a pixel there fills at most twice, for any count of stops.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Quad = @import("raster").Quad;

/// The pixels that a line moves across one strip, for a box that needs at
/// most `max_strips` strips.
const slack = 8;
const max_strips = 128;

/// True when Q is a box with a window of a gradient line.
pub fn windowed(q: *const Quad) bool {
    return q.kind == 0 and q.uv[3] > 0;
}

/// True when Q can draw a border: its pixels are not only in the band.
fn bordered(q: *const Quad) bool {
    const b: @Vector(4, f32) = q.border;
    return q.border_color[3] > 0 and @reduce(.Or, b != @as(@Vector(4, f32), @splat(0)));
}

/// The quads of LIST from index FROM on, each windowed box as the strips
/// of its band. A box that draws a border keeps its edge: four pieces
/// around the pixels that are only fill. The other quads stay. The order
/// changes, so the quads must not overlap each other, as the pieces of
/// one box.
pub fn cut(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(Quad), from: usize) !void {
    var i = from;
    var end = list.items.len;
    while (i < end) {
        const q = list.items[i];
        if (!windowed(&q)) {
            i += 1;
            continue;
        }
        // The strips go to the end, where the loop does not look again.
        try pieces(gpa, list, &q);
        // The last quad that is not yet done takes the place of this one,
        // and the last strip the place of that one.
        end -= 1;
        list.items[i] = list.items[end];
        list.items[end] = list.items[list.items.len - 1];
        list.items.len -= 1;
    }
}

/// Appends the pieces of Q to LIST: its strips, and with a border also
/// its edge.
fn pieces(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(Quad), q: *const Quad) !void {
    if (!bordered(q)) return strips(gpa, list, q);
    const rad = @reduce(.Max, @as(@Vector(4, f32), q.radii));
    const wide = @reduce(.Max, @as(@Vector(4, f32), q.border));
    const inset = @ceil(@max(rad, 0) + @max(wide, 0));
    const x0 = @ceil(q.rect[0]) + inset;
    const y0 = @ceil(q.rect[1]) + inset;
    const x1 = @floor(q.rect[0] + q.rect[2]) - inset;
    const y1 = @floor(q.rect[1] + q.rect[3]) - inset;
    if (!(x1 > x0 and y1 > y0)) return list.append(gpa, q.*);
    const far = 1e9;
    for ([_][4]f32{ .{ -far, -far, far, y0 }, .{ -far, y1, far, far }, .{ -far, y0, x0, y1 }, .{ x1, y0, far, y1 } }) |p| {
        if (clipped(q, p)) |e| try list.append(gpa, e);
    }
    if (clipped(q, .{ x0, y0, x1, y1 })) |in| try strips(gpa, list, &in);
}

/// Q with its clip cut to P (x0, y0, x1, y1), or null when nothing is left.
fn clipped(q: *const Quad, p: [4]f32) ?Quad {
    const x0 = @max(q.clip[0], p[0]);
    const y0 = @max(q.clip[1], p[1]);
    const x1 = @min(q.clip[0] + q.clip[2], p[2]);
    const y1 = @min(q.clip[1] + q.clip[3], p[3]);
    if (!(x1 > x0 and y1 > y0)) return null;
    var e = q.*;
    e.clip = .{ x0, y0, x1 - x0, y1 - y0 };
    return e;
}

/// Appends the strips of the band of Q to LIST.
fn strips(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(Quad), q: *const Quad) !void {
    // The pixels that the box and its clip reach.
    const x0 = @max(@floor(q.rect[0]) - 1, q.clip[0]);
    const y0 = @max(@floor(q.rect[1]) - 1, q.clip[1]);
    const x1 = @min(@ceil(q.rect[0] + q.rect[2]) + 1, q.clip[0] + q.clip[2]);
    const y1 = @min(@ceil(q.rect[1] + q.rect[3]) + 1, q.clip[1] + q.clip[3]);
    if (!(x1 > x0 and y1 > y0)) return;
    const dx = q.params[0];
    const dy = q.params[1];
    // `gradientT` of the shaders: t = (X dx + Y dy) / len + 0.5 from the
    // center of the box, clamped, so a window at an end has no line there.
    const len = @abs(q.rect[2] * dx) + @abs(q.rect[3] * dy);
    // A length or a window that is no number has no line to follow.
    if (!(len > 0 and len < std.math.inf(f32) and q.uv[0] <= q.uv[1])) return list.append(gpa, q.*);
    const inf = std.math.inf(f32);
    const lo: f32 = if (q.uv[0] <= 0) -inf else (q.uv[0] - 0.5) * len;
    const hi: f32 = if (q.uv[1] >= 1) inf else (q.uv[1] - 0.5) * len;
    const rows = @abs(dx) >= @abs(dy);
    // U runs across the strips, and V along the band.
    const du = if (rows) dx else dy;
    const dv = if (rows) dy else dx;
    const cu = if (rows) q.rect[0] + q.rect[2] * 0.5 else q.rect[1] + q.rect[3] * 0.5;
    const cv = if (rows) q.rect[1] + q.rect[3] * 0.5 else q.rect[0] + q.rect[2] * 0.5;
    const ends_u: [2]f32 = if (rows) .{ x0, x1 } else .{ y0, y1 };
    const ends_v: [2]f32 = if (rows) .{ y0, y1 } else .{ x0, x1 };
    const extent = ends_v[1] - ends_v[0];
    const count = std.math.clamp(@ceil(extent * @abs(dv / du) / slack), 1, max_strips);
    const n: usize = @intFromFloat(count);
    try list.ensureUnusedCapacity(gpa, n);
    var v0 = ends_v[0];
    for (1..n + 1) |k| {
        const v1 = if (k == n) ends_v[1] else @floor(ends_v[0] + extent * @as(f32, @floatFromInt(k)) / count);
        defer v0 = v1;
        if (!(v1 > v0)) continue;
        // The two lines at the two edges of the strip.
        const a = (lo - dv * (v0 - cv)) / du;
        const b = (lo - dv * (v1 - cv)) / du;
        const c = (hi - dv * (v0 - cv)) / du;
        const d = (hi - dv * (v1 - cv)) / du;
        const from_u = @max(ends_u[0], @floor(cu + @min(a, b, c, d)) - 1);
        const to_u = @min(ends_u[1], @ceil(cu + @max(a, b, c, d)) + 1);
        if (!(to_u > from_u)) continue;
        var s = q.*;
        s.clip = if (rows) .{ from_u, v0, to_u - from_u, v1 - v0 } else .{ v0, from_u, v1 - v0, to_u - from_u };
        list.appendAssumeCapacity(s);
    }
}

/// QUADS with each windowed box as its strips, in paint order, or QUADS
/// itself when it has none. OUT holds the new list. A quad with a map of
/// its node (`node` other than 0) stays as it is.
pub fn flat(gpa: std.mem.Allocator, quads: []const Quad, out: *std.ArrayListUnmanaged(Quad)) ![]const Quad {
    for (quads) |*q| {
        if (windowed(q) and q.node == 0) break;
    } else return quads;
    out.clearRetainingCapacity();
    try out.ensureTotalCapacity(gpa, quads.len);
    for (quads) |*q| {
        const at = out.items.len;
        try out.append(gpa, q.*);
        if (windowed(q) and q.node == 0) try cut(gpa, out, at);
    }
    return out.items;
}
