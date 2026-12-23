//! The vertices of the mesh quads of a scene for a GPU renderer
//! (docs/dev/drawing-api.md). A GPU draws triangles with no exact area
//! of a pixel, so the edges get their blend another way:
//!
//! - A stroke (a half width `hw` above 0, in `Quad.params[2]`): each
//!   offset gets longer by half a pixel, and the fragment shader gives
//!   the coverage `clamp(hw + 0.5 - |offset|, 0, 1)` with the offset that
//!   the triangle interpolates. A fan center of a join or a cap has the
//!   offset 0, so the same rule rounds it. The end offset of a square cap
//!   gets the same rule on its own, and the coverage is the smaller one,
//!   so a square cap is straight on each side. The tip of a miter is a
//!   little round: its offset is longer than the half width.
//! - A fill (`hw` is 0): an edge that only one triangle of the mesh has
//!   is an outer edge. Each point on an outer edge moves half a pixel in,
//!   along the miter of the normals of its two outer edges, and the
//!   triangles inside have the coverage 1. Each outer edge gets a band of
//!   two triangles from the moved points, with the coverage 1, to the
//!   points moved half a pixel out, with the coverage 0. The band and the
//!   inside do not overlap, so a color with alpha blends one time.
//!   Points in one place count as one point, and a triangle with no area
//!   is left out. The slabs of a sweep meet on horizontal lines, where a
//!   span can meet two spans on the other side: a horizontal edge that a
//!   triangle on the other side overlaps on the same line gets no band.
//!
//! The vertices have no index: three for each triangle, each with the
//! color, the opacity, and the clip of its quad, so one draw call can
//! draw the meshes of many quads.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;

pub const Vert = extern struct {
    /// The position in device pixels.
    pos: [2]f32,
    /// The offset of a stroke from its anchor, in device pixels.
    off: [2]f32,
    /// The end offset of a square cap along the line, in device pixels.
    ext: [2]f32 = .{ 0, 0 },
    /// The half width of a stroke in device pixels; 0 for a fill.
    hw: f32,
    /// The coverage of a fill vertex: 1 inside, 0 at the outer side of
    /// the band of an edge.
    cov: f32,
    /// The color, premultiplied by its alpha and the opacity of the quad.
    color: [4]f32,
    /// x, y, w, h in device pixels.
    clip: [4]f32,
    /// The index of the quad in the buffer of quads that the renderer
    /// draws: a mesh with a paint (`MeshPaint` of the raster) reads it there.
    quad: u32 = 0,
    /// The paint of the quad: 0 for a color, which reads no quad.
    paint: u32 = 0,
};

/// Appends the vertices of the mesh quad `q` of `scene` to `out`. A quad
/// in a node gets the translation and the clip of the node
/// (`Scene.resolve`), as a renderer that reads the node table draws it.
pub fn append(gpa: std.mem.Allocator, scene: *const Scene, q: *const Quad, index: u32, out: *std.ArrayList(Vert)) !void {
    const start = out.items.len;
    if (q.node == 0 or q.node >= scene.nodes.items.len) {
        try appendFlat(gpa, scene, q, .{}, out);
    } else {
        // The points and the half width of a stroke under the scale of
        // the node, so the band of the edges stays one device pixel.
        const r = scene.resolve(q.*);
        try appendFlat(gpa, scene, &r, scene.nodes.items[q.node], out);
    }
    for (out.items[start..]) |*v| {
        v.quad = index;
        v.paint = q.shape;
    }
}

const FlatVert = Vert;

/// The meshes that stay in a buffer of the GPU from frame to frame: those
/// of a node that only moves and scales. The shader moves them, so a scroll
/// sends no vertices. A renderer gives its mapped buffer to `run`. The
/// entries fill it from the start, and nothing goes alone: at the end of the
/// buffer the renderer calls `clear`, and the frame fills it again.
pub const Still = struct {
    map: std.AutoHashMapUnmanaged(Key, Run) = .empty,
    /// The vertices in the buffer.
    len: u32 = 0,
    /// The vertices that the runs of the frame have.
    used: u32 = 0,
    /// The vertices that the frame wrote.
    wrote: u32 = 0,

    pub const Vert = extern struct {
        /// The position at the scale of the node, before its move.
        pos: [2]f32,
        off: [2]f32,
        ext: [2]f32,
        cov: f32,
    };
    pub const Run = struct { first: u32, count: u32 };
    const Key = struct { hash: u32, count: u32, scale: u32, hw: u32, rect: [4]u32 };

    pub fn deinit(c: *Still, gpa: std.mem.Allocator) void {
        c.map.deinit(gpa);
        c.* = .{};
    }

    /// Starts a frame.
    pub fn next(c: *Still) void {
        c.used = 0;
        c.wrote = 0;
    }

    /// Forgets all: the buffer is full, or a new one. True when the frame
    /// needs a larger buffer than the CAP vertices of this one: with less
    /// than half of it for the frame, the next scroll or zoom fits too.
    pub fn clear(c: *Still, cap: usize) bool {
        const grow = @as(usize, c.used) * 2 > cap;
        c.map.clearRetainingCapacity();
        c.len = 0;
        c.next();
        return grow;
    }

    /// The vertices of the mesh quad Q in BUF, written there when they are
    /// new. Null for a quad whose vertices `append` must make: one with no
    /// node, or a node with a map. `Full`: BUF has no room.
    pub fn run(c: *Still, gpa: std.mem.Allocator, scene: *const Scene, q: *const Quad, scratch: *std.ArrayList(FlatVert), buf: []Still.Vert) error{ OutOfMemory, Full }!?Run {
        if (q.uv[0] == 0 or q.mesh[1] == 0 or q.node == 0 or q.node >= scene.nodes.items.len or scene.nodes.items[q.node].mapped()) return null;
        const nd = scene.nodes.items[q.node];
        const g = try c.map.getOrPut(gpa, .{ .hash = @bitCast(q.uv[0]), .count = q.mesh[1], .scale = @bitCast(nd.s), .hw = @bitCast(q.params[2]), .rect = @bitCast(q.rect) });
        if (g.found_existing) {
            c.used += g.value_ptr.count;
            return g.value_ptr.*;
        }
        errdefer c.map.removeByPtr(g.key_ptr);
        var still = nd;
        still.tx = 0;
        still.ty = 0;
        const r = scene.resolve(q.*);
        scratch.clearRetainingCapacity();
        try appendFlat(gpa, scene, &r, still, scratch);
        const n: u32 = @intCast(scratch.items.len);
        c.used += n;
        if (n > buf.len - c.len) return error.Full;
        for (buf[c.len..][0..n], scratch.items) |*d, v| d.* = .{ .pos = v.pos, .off = v.off, .ext = v.ext, .cov = v.cov };
        g.value_ptr.* = .{ .first = c.len, .count = n };
        c.len += n;
        c.wrote += n;
        return g.value_ptr.*;
    }
};
/// The meshes of one frame: those of `Still`, and the vertices of the others.
pub const Meshes = struct {
    still: Still = .{},
    /// The vertices of the runs with no `still`, which a renderer sends in
    /// each frame.
    verts: std.ArrayList(Vert) = .empty,
    /// One run for each mesh quad, in paint order.
    runs: std.ArrayList(Run) = .empty,
    scratch: std.ArrayList(Vert) = .empty,
    /// True: the buffer of `still` is at its limit, or there is no memory
    /// for it, so each mesh goes in each frame.
    off: bool = false,

    pub const Run = struct { quad: u32, first: u32, count: u32, still: bool = false };

    /// The most bytes of the buffer of `still`.
    pub const limit = 256 << 20;

    pub fn deinit(m: *Meshes, gpa: std.mem.Allocator) void {
        m.still.deinit(gpa);
        m.verts.deinit(gpa);
        m.runs.deinit(gpa);
        m.scratch.deinit(gpa);
    }

    /// The runs of QUADS, the quads of SCENE that the renderer draws. BUF is
    /// its mapped buffer for `still`. After `Full` it calls `grow` and then
    /// this again: the buffer has nothing then.
    pub fn build(m: *Meshes, gpa: std.mem.Allocator, scene: *const Scene, quads: []const Quad, buf: []Still.Vert) error{ OutOfMemory, Full }!void {
        m.verts.clearRetainingCapacity();
        m.runs.clearRetainingCapacity();
        m.still.next();
        for (quads, 0..) |*q, i| {
            if (q.kind != @backingInt(scene_mod.Kind.mesh)) continue;
            if (!m.off) if (try m.still.run(gpa, scene, q, &m.scratch, buf)) |r| {
                try m.runs.append(gpa, .{ .quad = @intCast(i), .first = r.first, .count = r.count, .still = true });
                continue;
            };
            const first = m.verts.items.len;
            try append(gpa, scene, q, @intCast(i), &m.verts);
            try m.runs.append(gpa, .{ .quad = @intCast(i), .first = @intCast(first), .count = @intCast(m.verts.items.len - first) });
        }
    }

    /// After `Full` with a buffer of SIZE bytes: null when the same buffer
    /// fits, or the size of a new one. At the limit it turns `still` off.
    pub fn grow(m: *Meshes, size: usize) ?usize {
        if (!m.still.clear(size / @sizeOf(Still.Vert))) return null;
        if (size >= limit) {
            m.off = true;
            return null;
        }
        return @min(@max(size * 4, 1 << 20), limit);
    }

    /// For a renderer whose shader reads no node table: the quads of the
    /// `still` runs get their node applied, and the move of the node in
    /// `radii[0..2]`, which a mesh with no paint does not use.
    pub fn place(m: *const Meshes, scene: *const Scene, quads: []Quad) void {
        for (m.runs.items) |r| {
            if (!r.still) continue;
            const q = &quads[r.quad];
            const nd = scene.nodes.items[q.node];
            q.* = scene.resolve(q.*);
            q.radii[0] = nd.tx;
            q.radii[1] = nd.ty;
        }
    }
};

/// The mesh points of a scene under the scale and the move of a node.
const Pts = struct {
    raw: []const [6]f32,
    nd: scene_mod.Node,

    fn at(p: Pts, k: u32) [6]f32 {
        return p.nd.point(p.raw[k]);
    }
};

fn appendFlat(gpa: std.mem.Allocator, scene: *const Scene, q: *const Quad, nd: scene_mod.Node, out: *std.ArrayList(Vert)) !void {
    const first: usize = q.mesh[0];
    const count: usize = q.mesh[1];
    if (first + count > scene.mesh_idx.items.len) return;
    const idx_raw = scene.mesh_idx.items[first..][0..count];
    const raw = scene.mesh_pts.items;
    for (idx_raw) |k| if (k >= raw.len) return;
    const pts: Pts = .{ .raw = raw, .nd = nd };
    const a = q.fill[3] * q.params[3];
    const color: [4]f32 = .{ q.fill[0] * a, q.fill[1] * a, q.fill[2] * a, a };
    const hw = q.params[2];
    if (hw > 0) {
        const grow = (hw + 0.5) / hw;
        for (idx_raw) |k| {
            const p = pts.at(k);
            const off: [2]f32 = .{ p[2] * grow, p[3] * grow };
            const ext: [2]f32 = .{ p[4] * grow, p[5] * grow };
            try out.append(gpa, .{ .pos = .{ p[0] + off[0] + ext[0], p[1] + off[1] + ext[1] }, .off = off, .ext = ext, .hw = hw, .cov = 1, .color = color, .clip = q.clip });
        }
        return;
    }

    // The points of one place get one index, so that two triangles with
    // their own copies of a point share their edge: the sweep of the
    // nonzero rule gives each trapezoid its own points (ztk#2405).
    // A triangle with two points in one place has no area: it is left
    // out, or its edge would hide an outer edge of the triangle beside it.
    var welded: std.ArrayList(u32) = .empty;
    defer welded.deinit(gpa);
    {
        var first_at: std.AutoHashMapUnmanaged([2]u32, u32) = .empty;
        defer first_at.deinit(gpa);
        var t: usize = 0;
        while (t + 2 < idx_raw.len) : (t += 3) {
            var w: [3]u32 = undefined;
            for (&w, idx_raw[t..][0..3]) |*o, k| {
                const p = pts.at(k);
                const g = try first_at.getOrPut(gpa, .{ @bitCast(p[0]), @bitCast(p[1]) });
                if (!g.found_existing) g.value_ptr.* = k;
                o.* = g.value_ptr.*;
            }
            if (w[0] != w[1] and w[1] != w[2] and w[0] != w[2]) try welded.appendSlice(gpa, &w);
        }
    }
    const idx = welded.items;
    // The count of the triangles of each edge, with the lower index first.
    var edges: std.AutoHashMapUnmanaged([2]u32, u32) = .empty;
    defer edges.deinit(gpa);
    var t: usize = 0;
    while (t + 2 < idx.len) : (t += 3) {
        for (0..3) |e| {
            const i = idx[t + e];
            const j = idx[t + (e + 1) % 3];
            const g = try edges.getOrPut(gpa, .{ @min(i, j), @max(i, j) });
            g.value_ptr.* = if (g.found_existing) g.value_ptr.* + 1 else 1;
        }
    }
    // The slabs of a sweep meet on horizontal lines, where one span above
    // can meet two spans below: the edge of one triangle with the points
    // of another on it. Such an edge is inside where a triangle on the
    // other side has an edge on the same line that overlaps it.
    const Flat = struct { y: f32, x0: f32, x1: f32, down: bool };
    var flats: std.ArrayList(Flat) = .empty;
    defer flats.deinit(gpa);
    t = 0;
    while (t + 2 < idx.len) : (t += 3) {
        for (0..3) |e| {
            const i = idx[t + e];
            const j = idx[t + (e + 1) % 3];
            if (edges.get(.{ @min(i, j), @max(i, j) }).? != 1) continue;
            if (flatOf(pts.at(i), pts.at(j), pts.at(idx[t + (e + 2) % 3]))) |f| try flats.append(gpa, .{ .y = f[0], .x0 = f[1], .x1 = f[2], .down = f[3] > 0 });
        }
    }
    // The outer edges with their normals away from the inside, and for
    // each point the sum of the normals of its outer edges.
    const Outer = struct { i: u32, j: u32 };
    var outer: std.ArrayList(Outer) = .empty;
    defer outer.deinit(gpa);
    var sums: std.AutoHashMapUnmanaged(u32, [2][2]f32) = .empty;
    defer sums.deinit(gpa);
    t = 0;
    while (t + 2 < idx.len) : (t += 3) {
        for (0..3) |e| {
            const i = idx[t + e];
            const j = idx[t + (e + 1) % 3];
            if (edges.get(.{ @min(i, j), @max(i, j) }).? != 1) continue;
            if (flatOf(pts.at(i), pts.at(j), pts.at(idx[t + (e + 2) % 3]))) |f| {
                const covered = for (flats.items) |o| {
                    if (o.down != (f[3] > 0) and o.y == f[0] and @min(o.x1, f[2]) - @max(o.x0, f[1]) > 1e-3) break true;
                } else false;
                if (covered) continue;
            }
            const n = normal(pts.at(i), pts.at(j), pts.at(idx[t + (e + 2) % 3])) orelse continue;
            try outer.append(gpa, .{ .i = i, .j = j });
            for ([2]u32{ i, j }) |k| {
                const g = try sums.getOrPut(gpa, k);
                // [0] is the first normal, [1] the sum of the others.
                if (!g.found_existing) g.value_ptr.* = .{ n, .{ 0, 0 } } else g.value_ptr.*[1] = .{ g.value_ptr.*[1][0] + n[0], g.value_ptr.*[1][1] + n[1] };
            }
        }
    }
    // The triangles inside, at the moved points.
    for (idx) |k| try out.append(gpa, vert(moved(pts.at(k), sums.get(k), -1), 1, color, q.clip));
    // The bands of the outer edges.
    for (outer.items) |o| {
        const in_p = vert(moved(pts.at(o.i), sums.get(o.i), -1), 1, color, q.clip);
        const in_q = vert(moved(pts.at(o.j), sums.get(o.j), -1), 1, color, q.clip);
        const out_p = vert(moved(pts.at(o.i), sums.get(o.i), 1), 0, color, q.clip);
        const out_q = vert(moved(pts.at(o.j), sums.get(o.j), 1), 0, color, q.clip);
        try out.appendSlice(gpa, &.{ in_p, in_q, out_q, in_p, out_q, out_p });
    }
}

/// The line y, the span x0..x1, and the side (1 when the third point r
/// is below) of a horizontal edge p, q; null for an edge that is not
/// horizontal or for a triangle with no height.
fn flatOf(p: [6]f32, q: [6]f32, r: [6]f32) ?[4]f32 {
    if (p[1] != q[1] or p[0] == q[0] or r[1] == p[1]) return null;
    return .{ p[1], @min(p[0], q[0]), @max(p[0], q[0]), if (r[1] > p[1]) 1 else -1 };
}

/// The unit normal of the edge p, q away from the third point r.
fn normal(p: [6]f32, q: [6]f32, r: [6]f32) ?[2]f32 {
    const dx = q[0] - p[0];
    const dy = q[1] - p[1];
    const len = @sqrt(dx * dx + dy * dy);
    if (len == 0) return null;
    var n: [2]f32 = .{ -dy / len, dx / len };
    if ((r[0] - p[0]) * n[0] + (r[1] - p[1]) * n[1] > 0) n = .{ -n[0], -n[1] };
    return n;
}

/// The point moved half a pixel out (`dir` 1) or in (`dir` -1) along the
/// miter of the normals of its outer edges. A point on no outer edge
/// does not move. At a sharp corner the move is at most 2 pixels.
fn moved(p: [6]f32, sum: ?[2][2]f32, dir: f32) [2]f32 {
    const s = sum orelse return .{ p[0], p[1] };
    const n1 = s[0];
    var m: [2]f32 = .{ n1[0] + s[1][0], n1[1] + s[1][1] };
    var len = @sqrt(m[0] * m[0] + m[1] * m[1]);
    if (len < 1e-4) {
        m = n1;
        len = 1;
    }
    m = .{ m[0] / len, m[1] / len };
    const d = @max(m[0] * n1[0] + m[1] * n1[1], 0.25);
    const k = 0.5 / d * dir;
    return .{ p[0] + m[0] * k, p[1] + m[1] * k };
}

comptime {
    // web/ztk.js (MESH_BYTES) and web/webgpu.js read this layout.
    std.debug.assert(@sizeOf(Vert) == 72);
    std.debug.assert(@offsetOf(Vert, "ext") == 16 and @offsetOf(Vert, "color") == 32 and @offsetOf(Vert, "clip") == 48);
}

fn vert(pos: [2]f32, cov: f32, color: [4]f32, clip: [4]f32) Vert {
    return .{ .pos = pos, .off = .{ 0, 0 }, .hw = 0, .cov = cov, .color = color, .clip = clip };
}

test "meshgpu: a fill square gets 2 triangles and 4 bands; a stroke grows by half a pixel" {
    const gpa = std.testing.allocator;
    var s: Scene = .{};
    defer s.deinit(gpa);
    try s.mesh_pts.appendSlice(gpa, &.{ .{ 0, 0, 0, 0, 0, 0 }, .{ 10, 0, 0, 0, 0, 0 }, .{ 10, 10, 0, 0, 0, 0 }, .{ 0, 10, 0, 0, 0, 0 } });
    try s.mesh_idx.appendSlice(gpa, &.{ 0, 1, 2, 0, 2, 3 });
    var q = std.mem.zeroes(Quad);
    q.fill = .{ 1, 0, 0, 1 };
    q.params[3] = 1;
    q.mesh = .{ 0, 6 };
    var out: std.ArrayList(Vert) = .empty;
    defer out.deinit(gpa);
    try append(gpa, &s, &q, 0, &out);
    try std.testing.expectEqual(@as(usize, 6 + 4 * 6), out.items.len);
    // The inside is the square moved in by half a pixel.
    for ([_][2]f32{ out.items[0].pos, .{ 10 - out.items[2].pos[0], 10 - out.items[2].pos[1] } }) |p| {
        try std.testing.expectApproxEqAbs(@as(f32, 0.5), p[0], 1e-5);
        try std.testing.expectApproxEqAbs(@as(f32, 0.5), p[1], 1e-5);
    }
    // The band of each edge goes from the moved points (coverage 1) to
    // the points half a pixel out (coverage 0).
    for (out.items[6..]) |v| {
        const x = @abs(v.pos[0] - 5);
        try std.testing.expectApproxEqAbs(@as(f32, if (v.cov == 1) 4.5 else 5.5), x, 1e-5);
    }

    out.clearRetainingCapacity();
    s.mesh_pts.items[1] = .{ 10, 0, 0, 2, 0, 0 };
    q.params[2] = 2;
    try append(gpa, &s, &q, 0, &out);
    try std.testing.expectEqual(@as(usize, 6), out.items.len);
    try std.testing.expectEqual(@as(f32, 2.5), out.items[1].off[1]);
    try std.testing.expectEqual(@as(f32, 2.5), out.items[1].pos[1]);
}

test "meshgpu: a mesh stays in the buffer while its node moves, and a full buffer starts again" {
    const gpa = std.testing.allocator;
    var s: Scene = .{};
    defer s.deinit(gpa);
    try s.mesh_pts.appendSlice(gpa, &.{ .{ 0, 0, 0, 0, 0, 0 }, .{ 10, 0, 0, 0, 0, 0 }, .{ 10, 10, 0, 0, 0, 0 }, .{ 0, 10, 0, 0, 0, 0 } });
    try s.mesh_idx.appendSlice(gpa, &.{ 0, 1, 2, 0, 2, 3 });
    try s.nodes.appendSlice(gpa, &.{ .{}, .{} });
    var q = std.mem.zeroes(Quad);
    q.rect = .{ 0, 0, 10, 10 };
    q.clip = scene_mod.no_clip;
    q.kind = @backingInt(scene_mod.Kind.mesh);
    q.node = 1;
    q.params[3] = 1;
    q.uv[0] = @bitCast(@as(u32, 77));
    q.mesh = .{ 0, 6 };
    var m: Meshes = .{};
    defer m.deinit(gpa);
    // The square has 30 vertices: there is room for two of them.
    var buf: [70]Still.Vert = undefined;
    var want: std.ArrayList(Vert) = .empty;
    defer want.deinit(gpa);
    const Step = struct { x: f32, s: f32, red: f32, clip: f32, wrote: u32 };
    for ([_]Step{
        .{ .x = 0, .s = 1, .red = 1, .clip = 100, .wrote = 30 },
        // A move, another color, and another clip send no vertices.
        .{ .x = 7, .s = 1, .red = 0.5, .clip = 12, .wrote = 0 },
        // The band stays one pixel wide, so a scale needs new ones.
        .{ .x = 7, .s = 2, .red = 0.5, .clip = 12, .wrote = 30 },
        .{ .x = 3, .s = 1, .red = 0.5, .clip = 12, .wrote = 0 },
    }) |step| {
        s.nodes.items[1] = .{ .tx = step.x, .s = step.s, .clip = .{ 0, 0, step.clip, 50 } };
        q.fill = .{ step.red, 0, 0, 1 };
        want.clearRetainingCapacity();
        try append(gpa, &s, &q, 0, &want);
        try m.build(gpa, &s, &.{q}, &buf);
        try std.testing.expectEqual(step.wrote, m.still.wrote);
        // What a shader with the placed quad makes of the vertices.
        var placed = [1]Quad{q};
        m.place(&s, &placed);
        const run = m.runs.items[0];
        try std.testing.expectEqual(want.items.len, run.count);
        for (buf[run.first..][0..run.count], want.items) |v, w| {
            const a = placed[0].fill[3] * placed[0].params[3];
            try std.testing.expectEqual(w, Vert{
                .pos = .{ v.pos[0] + placed[0].radii[0], v.pos[1] + placed[0].radii[1] },
                .off = v.off,
                .ext = v.ext,
                .hw = placed[0].params[2],
                .cov = v.cov,
                .color = .{ placed[0].fill[0] * a, placed[0].fill[1] * a, placed[0].fill[2] * a, a },
                .clip = placed[0].clip,
            });
        }
    }
    // A third scale has no room, and half of the buffer is enough for it.
    s.nodes.items[1].s = 3;
    try std.testing.expectError(error.Full, m.build(gpa, &s, &.{q}, &buf));
    try std.testing.expectEqual(null, m.grow(@sizeOf(@TypeOf(buf))));
    try m.build(gpa, &s, &.{q}, &buf);
    try std.testing.expectEqual(0, m.runs.items[0].first);
    // A frame that needs more than half asks for a larger one.
    _ = m.still.clear(70);
    try std.testing.expectError(error.Full, m.build(gpa, &s, &.{q}, buf[0..20]));
    try std.testing.expectEqual(1 << 20, m.grow(20 * @sizeOf(Still.Vert)));
    // At the limit the meshes go in each frame, as before.
    try std.testing.expectError(error.Full, m.build(gpa, &s, &.{q}, buf[0..20]));
    m.still.used = Meshes.limit;
    try std.testing.expectEqual(null, m.grow(Meshes.limit));
    try m.build(gpa, &s, &.{q}, buf[0..20]);
    try std.testing.expect(!m.runs.items[0].still);
    try std.testing.expectEqual(30, m.verts.items.len);
}

test "meshgpu: two trapezoids with their own copies of a point share their edge (ztk#2405)" {
    const gpa = std.testing.allocator;
    var s: Scene = .{};
    defer s.deinit(gpa);
    // Two slabs of a sweep, each with its own 4 points: y 0..5 and 5..10.
    try s.mesh_pts.appendSlice(gpa, &.{
        .{ 0, 0, 0, 0, 0, 0 }, .{ 10, 0, 0, 0, 0, 0 }, .{ 10, 5, 0, 0, 0, 0 },  .{ 0, 5, 0, 0, 0, 0 },
        .{ 0, 5, 0, 0, 0, 0 }, .{ 10, 5, 0, 0, 0, 0 }, .{ 10, 10, 0, 0, 0, 0 }, .{ 0, 10, 0, 0, 0, 0 },
    });
    try s.mesh_idx.appendSlice(gpa, &.{ 0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7 });
    var q = std.mem.zeroes(Quad);
    q.fill = .{ 1, 0, 0, 1 };
    q.params[3] = 1;
    q.mesh = .{ 0, 12 };
    var out: std.ArrayList(Vert) = .empty;
    defer out.deinit(gpa);
    try append(gpa, &s, &q, 0, &out);
    // 4 triangles inside and a band on each of the 6 outer edges: no band
    // on the line y 5 between the slabs.
    try std.testing.expectEqual(@as(usize, 12 + 6 * 6), out.items.len);
    for (out.items[12..]) |v| try std.testing.expect(v.pos[0] < 1 or v.pos[0] > 9);
}

test "meshgpu: a span above two spans gets no band between them (ztk#2405)" {
    const gpa = std.testing.allocator;
    var s: Scene = .{};
    defer s.deinit(gpa);
    // One trapezoid on y 0..5 over x 0..10, and two below on x 0..4 and
    // 6..10: the points of the lower ones at x 4 and 6 are on the edge of
    // the upper one.
    try s.mesh_pts.appendSlice(gpa, &.{
        .{ 0, 0, 0, 0, 0, 0 }, .{ 10, 0, 0, 0, 0, 0 }, .{ 10, 5, 0, 0, 0, 0 },  .{ 0, 5, 0, 0, 0, 0 },
        .{ 0, 5, 0, 0, 0, 0 }, .{ 4, 5, 0, 0, 0, 0 },  .{ 4, 10, 0, 0, 0, 0 },  .{ 0, 10, 0, 0, 0, 0 },
        .{ 6, 5, 0, 0, 0, 0 }, .{ 10, 5, 0, 0, 0, 0 }, .{ 10, 10, 0, 0, 0, 0 }, .{ 6, 10, 0, 0, 0, 0 },
    });
    try s.mesh_idx.appendSlice(gpa, &.{ 0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7, 8, 9, 10, 8, 10, 11 });
    var q = std.mem.zeroes(Quad);
    q.fill = .{ 1, 0, 0, 1 };
    q.params[3] = 1;
    q.mesh = .{ 0, 18 };
    var out: std.ArrayList(Vert) = .empty;
    defer out.deinit(gpa);
    try append(gpa, &s, &q, 0, &out);
    // The bands: top, the two outer sides of each slab, the two bottoms,
    // the two inner sides of the gap: 9 edges, none on y 5 over 0..4.
    try std.testing.expectEqual(@as(usize, 18 + 9 * 6), out.items.len);
}
