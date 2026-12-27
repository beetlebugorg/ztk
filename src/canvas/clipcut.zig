//! The cut of `-clip` (ztk#1257): the shape of one item clips another,
//! as a coverage operation on the CPU before any renderer, so each
//! renderer draws the result with no change.
//!
//! The painter draws the clip item into the scene, takes the triangles
//! of its meshes (device pixels), and takes them out of the scene again.
//! It then draws the clipped item, and `cut` replaces each triangle of
//! its meshes with the parts inside the clip: the triangle against each
//! clip triangle whose box it meets (Sutherland-Hodgman of two convex
//! polygons), with the six numbers of each point (place, normal, and
//! edge offset) taken along each cut edge, and each part as a fan. The
//! triangles of a tessellation do not overlap, so the parts do not
//! either. A grid of 32 by 32 cells over the box of the clip gives the
//! clip triangles near an item triangle.
//!
//! Limits of this part: the edge of the clip has no band of anti-aliasing,
//! and a quad that is no mesh (a text, an image, a window) is cut by the
//! box of the clip only.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene = @import("../scene.zig");

pub const Tri = [3][2]f32;

/// The clip triangles of a paint, with a grid of their boxes.
pub const Clip = struct {
    tris: []Tri,
    box: [4]f32,
    cells: [grid * grid]std.ArrayListUnmanaged(u32),

    pub const grid = 32;

    pub fn deinit(c: *Clip, gpa: std.mem.Allocator) void {
        for (&c.cells) |*l| l.deinit(gpa);
        gpa.free(c.tris);
    }

    fn cellRange(c: *const Clip, lo: [2]f32, hi: [2]f32) ?[4]usize {
        const w = c.box[2] - c.box[0];
        const h = c.box[3] - c.box[1];
        if (hi[0] < c.box[0] or hi[1] < c.box[1] or lo[0] > c.box[2] or lo[1] > c.box[3]) return null;
        const f = struct {
            fn at(v: f32, o: f32, size: f32) usize {
                if (size <= 0) return 0;
                const k = @floor((v - o) / size * grid);
                return @intFromFloat(std.math.clamp(k, 0, grid - 1));
            }
        };
        return .{ f.at(lo[0], c.box[0], w), f.at(lo[1], c.box[1], h), f.at(hi[0], c.box[0], w), f.at(hi[1], c.box[1], h) };
    }
};

fn area2(t: Tri) f32 {
    return (t[1][0] - t[0][0]) * (t[2][1] - t[0][1]) - (t[2][0] - t[0][0]) * (t[1][1] - t[0][1]);
}

fn boxOf(t: Tri) [2][2]f32 {
    return .{
        .{ @min(t[0][0], t[1][0], t[2][0]), @min(t[0][1], t[1][1], t[2][1]) },
        .{ @max(t[0][0], t[1][0], t[2][0]), @max(t[0][1], t[1][1], t[2][1]) },
    };
}

/// The clip of the mesh quads from `q0` on, in device pixels. The quads,
/// points, and indices from `q0`, `p0`, and `i0` on leave the scene. Null
/// when the clip has no area.
pub fn take(gpa: std.mem.Allocator, sc: *scene.Scene, q0: usize, p0: usize, ix0: usize) !?Clip {
    var tris: std.ArrayListUnmanaged(Tri) = .empty;
    errdefer tris.deinit(gpa);
    var box: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
    for (sc.quads.items[q0..]) |q| {
        if (plainBox(q)) {
            // A box of round corners, such as a rectangle or a circle:
            // the fan of its outline.
            var buf: [max_ring][2]f32 = undefined;
            const ring = boxRing(q.rect, q.radii, &buf);
            const c = centerOf(ring);
            for (ring, 0..) |a, k| {
                const t: Tri = .{ c, a, ring[(k + 1) % ring.len] };
                const ar = area2(t);
                if (@abs(ar) < 1e-6) continue;
                const o: Tri = if (ar > 0) t else .{ t[0], t[2], t[1] };
                const b = boxOf(o);
                box = .{ @min(box[0], b[0][0]), @min(box[1], b[0][1]), @max(box[2], b[1][0]), @max(box[3], b[1][1]) };
                try tris.append(gpa, o);
            }
            continue;
        }
        if (q.kind != @backingInt(scene.Kind.mesh)) continue;
        // A stroke is not the shape of the clip: only fills (hw 0).
        if (q.params[2] != 0) continue;
        const idx = sc.mesh_idx.items[q.mesh[0]..][0..q.mesh[1]];
        var k: usize = 0;
        while (k + 2 < idx.len) : (k += 3) {
            const t: Tri = .{
                .{ sc.mesh_pts.items[idx[k]][0], sc.mesh_pts.items[idx[k]][1] },
                .{ sc.mesh_pts.items[idx[k + 1]][0], sc.mesh_pts.items[idx[k + 1]][1] },
                .{ sc.mesh_pts.items[idx[k + 2]][0], sc.mesh_pts.items[idx[k + 2]][1] },
            };
            const a = area2(t);
            if (@abs(a) < 1e-6) continue;
            // Each clip triangle turns the same way, for the half planes.
            const o: Tri = if (a > 0) t else .{ t[0], t[2], t[1] };
            const b = boxOf(o);
            box = .{ @min(box[0], b[0][0]), @min(box[1], b[0][1]), @max(box[2], b[1][0]), @max(box[3], b[1][1]) };
            try tris.append(gpa, o);
        }
    }
    sc.quads.shrinkRetainingCapacity(q0);
    sc.mesh_pts.shrinkRetainingCapacity(p0);
    sc.mesh_idx.shrinkRetainingCapacity(ix0);
    if (tris.items.len == 0) {
        tris.deinit(gpa);
        return null;
    }
    var c: Clip = .{ .tris = try tris.toOwnedSlice(gpa), .box = box, .cells = @splat(.empty) };
    errdefer c.deinit(gpa);
    for (c.tris, 0..) |t, n| {
        const b = boxOf(t);
        const r = c.cellRange(b[0], b[1]).?;
        for (r[1]..r[3] + 1) |cy| for (r[0]..r[2] + 1) |cx| try c.cells[cy * Clip.grid + cx].append(gpa, @intCast(n));
    }
    return c;
}

/// The points of each round corner of a box outline.
const corner_steps = 8;
const max_ring = 4 * (corner_steps + 1);

/// True for a box of one color with plain round corners: the cut can
/// give its outline (`boxRing`).
fn plainBox(q: scene.Quad) bool {
    if (q.kind != @backingInt(scene.Kind.box) or q.shape != 0) return false;
    if (!std.mem.eql(f32, &q.fill, &q.fill2)) return false;
    return q.rect[2] > 0 and q.rect[3] > 0;
}

/// The outline of the box `r` (x, y, w, h) with the corner radii `rad`
/// (top left, top right, bottom right, bottom left), clockwise on the
/// screen.
fn boxRing(r: [4]f32, rad: [4]f32, out: *[max_ring][2]f32) [][2]f32 {
    const x0 = r[0];
    const y0 = r[1];
    const x1 = r[0] + r[2];
    const y1 = r[1] + r[3];
    const lim = @min(r[2], r[3]) / 2;
    const centers = [4][2]f32{ .{ x0, y0 }, .{ x1, y1 - r[3] }, .{ x1, y1 }, .{ x0, y1 } };
    const signs = [4][2]f32{ .{ 1, 1 }, .{ -1, 1 }, .{ -1, -1 }, .{ 1, -1 } };
    const start = [4]f32{ std.math.pi, 1.5 * std.math.pi, 0, 0.5 * std.math.pi };
    var n: usize = 0;
    for (0..4) |k| {
        const rr = std.math.clamp(rad[k], 0, lim);
        const cx = centers[k][0] + signs[k][0] * rr;
        const cy = centers[k][1] + signs[k][1] * rr;
        if (rr == 0) {
            out[n] = .{ centers[k][0], centers[k][1] };
            n += 1;
            continue;
        }
        for (0..corner_steps + 1) |j| {
            const t = start[k] + @as(f32, @floatFromInt(j)) / corner_steps * (std.math.pi / 2.0);
            out[n] = .{ cx + rr * @cos(t), cy + rr * @sin(t) };
            n += 1;
        }
    }
    return out[0..n];
}

fn centerOf(ring: []const [2]f32) [2]f32 {
    var c: [2]f32 = .{ 0, 0 };
    for (ring) |p| c = .{ c[0] + p[0], c[1] + p[1] };
    const n: f32 = @floatFromInt(ring.len);
    return .{ c[0] / n, c[1] / n };
}

/// Appends a mesh quad of one color for the triangles `idx` of `pts`.
fn meshQuad(gpa: std.mem.Allocator, sc: *scene.Scene, like: scene.Quad, color: [4]f32, pts: []const [2]f32, idx: []const u32) !void {
    const base: u32 = @intCast(sc.mesh_pts.items.len);
    const first: u32 = @intCast(sc.mesh_idx.items.len);
    for (pts) |p| try sc.mesh_pts.append(gpa, .{ p[0], p[1], 0, 0, 0, 0 });
    for (idx) |i| try sc.mesh_idx.append(gpa, base + i);
    var q = like;
    q.kind = @backingInt(scene.Kind.mesh);
    q.fill = color;
    q.fill2 = color;
    q.params = .{ 0, 0, 0, like.params[3] };
    q.radii = .{ 0, 0, 0, 0 };
    q.border = .{ 0, 0, 0, 0 };
    q.mesh = .{ first, @as(u32, @intCast(sc.mesh_idx.items.len)) - first };
    try sc.quads.append(gpa, q);
}

/// Turns each plain box from `q0` on into meshes: the fill inside the
/// border, and the ring of the border, so the cut can take them.
fn boxesToMeshes(gpa: std.mem.Allocator, sc: *scene.Scene, q0: usize) !void {
    const end = sc.quads.items.len;
    for (q0..end) |qi| {
        const q = sc.quads.items[qi];
        if (!plainBox(q)) continue;
        const bw = @max(q.border[0], q.border[1], q.border[2], q.border[3]);
        var ob: [max_ring][2]f32 = undefined;
        var ib: [max_ring][2]f32 = undefined;
        const outer = boxRing(q.rect, q.radii, &ob);
        const inner_r: [4]f32 = .{ q.rect[0] + bw, q.rect[1] + bw, @max(q.rect[2] - 2 * bw, 0), @max(q.rect[3] - 2 * bw, 0) };
        var irad = q.radii;
        for (&irad) |*r| r.* = @max(r.* - bw, 0);
        const inner = boxRing(inner_r, irad, &ib);
        var idx: std.ArrayListUnmanaged(u32) = .empty;
        defer idx.deinit(gpa);
        var pts: std.ArrayListUnmanaged([2]f32) = .empty;
        defer pts.deinit(gpa);
        if (q.fill[3] > 0 and inner_r[2] > 0 and inner_r[3] > 0) {
            try pts.append(gpa, centerOf(inner));
            try pts.appendSlice(gpa, inner);
            const n: u32 = @intCast(inner.len);
            for (0..n) |k| try idx.appendSlice(gpa, &.{ 0, 1 + @as(u32, @intCast(k)), 1 + (@as(u32, @intCast(k)) + 1) % n });
            try meshQuad(gpa, sc, q, q.fill, pts.items, idx.items);
        }
        if (bw > 0 and q.border_color[3] > 0 and outer.len == inner.len) {
            pts.clearRetainingCapacity();
            idx.clearRetainingCapacity();
            try pts.appendSlice(gpa, outer);
            try pts.appendSlice(gpa, inner);
            const n: u32 = @intCast(outer.len);
            for (0..n) |k32| {
                const k: u32 = @intCast(k32);
                const j = (k + 1) % n;
                try idx.appendSlice(gpa, &.{ k, j, n + j, k, n + j, n + k });
            }
            try meshQuad(gpa, sc, q, q.border_color, pts.items, idx.items);
        }
        // The box itself draws nothing now.
        sc.quads.items[qi].clip = .{ 0, 0, 0, 0 };
    }
}

const P = [6]f32;

fn lerp(a: P, b: P, t: f32) P {
    var o: P = undefined;
    for (0..6) |k| o[k] = a[k] + (b[k] - a[k]) * t;
    return o;
}

/// The place of a point on the screen. A point of a stroke is on the
/// middle line, and its offset and its edge offset move it out.
fn placeOf(p: P) [2]f32 {
    return .{ p[0] + p[2] + p[4], p[1] + p[3] + p[5] };
}

/// The side of `p` to the edge from `a` to `b` of a clip triangle that
/// turns counterclockwise: 0 or more is inside.
fn side(a: [2]f32, b: [2]f32, p: P) f32 {
    const q = placeOf(p);
    return (b[0] - a[0]) * (q[1] - a[1]) - (b[1] - a[1]) * (q[0] - a[0]);
}

/// The part of the polygon `in` inside the clip triangle `t`, in `out`.
fn cutPoly(t: Tri, in: []const P, buf_a: []P, buf_b: []P) []const P {
    var cur: []const P = in;
    const bufs = [2][]P{ buf_a, buf_b };
    var which: usize = 0;
    for (0..3) |e| {
        if (cur.len == 0) return cur;
        const a = t[e];
        const b = t[(e + 1) % 3];
        const out = bufs[which];
        var n: usize = 0;
        for (cur, 0..) |p, k| {
            const q = cur[(k + 1) % cur.len];
            const sp = side(a, b, p);
            const sq = side(a, b, q);
            if (sp >= 0) {
                out[n] = p;
                n += 1;
            }
            if ((sp >= 0) != (sq >= 0)) {
                out[n] = lerp(p, q, sp / (sp - sq));
                n += 1;
            }
        }
        cur = out[0..n];
        which ^= 1;
    }
    return cur;
}

/// Cuts the quads of the scene from `q0` on by the clip: each mesh to its
/// parts inside the clip, and each other quad to the box of the clip.
pub fn cut(gpa: std.mem.Allocator, sc: *scene.Scene, q0: usize, c: *const Clip) !void {
    try boxesToMeshes(gpa, sc, q0);
    var seen: std.ArrayListUnmanaged(u32) = .empty;
    defer seen.deinit(gpa);
    var mark: std.ArrayListUnmanaged(u32) = .empty;
    defer mark.deinit(gpa);
    try mark.appendNTimes(gpa, 0, c.tris.len);
    var stamp: u32 = 0;
    var qi = q0;
    while (qi < sc.quads.items.len) : (qi += 1) {
        const q = &sc.quads.items[qi];
        if (q.kind != @backingInt(scene.Kind.mesh)) {
            if (q.clip[2] == 0 and q.clip[3] == 0) continue;
            const x0 = @max(q.clip[0], c.box[0]);
            const y0 = @max(q.clip[1], c.box[1]);
            const x1 = @min(q.clip[0] + q.clip[2], c.box[2]);
            const y1 = @min(q.clip[1] + q.clip[3], c.box[3]);
            q.clip = .{ x0, y0, @max(x1 - x0, 0), @max(y1 - y0, 0) };
            continue;
        }
        const first: u32 = @intCast(sc.mesh_idx.items.len);
        const idx_start = q.mesh[0];
        const idx_len = q.mesh[1];
        var k: u32 = 0;
        while (k + 2 < idx_len) : (k += 3) {
            const ia = sc.mesh_idx.items[idx_start + k];
            const ib = sc.mesh_idx.items[idx_start + k + 1];
            const ic = sc.mesh_idx.items[idx_start + k + 2];
            const tri = [3]P{ sc.mesh_pts.items[ia], sc.mesh_pts.items[ib], sc.mesh_pts.items[ic] };
            const at = [3][2]f32{ placeOf(tri[0]), placeOf(tri[1]), placeOf(tri[2]) };
            const lo: [2]f32 = .{ @min(at[0][0], at[1][0], at[2][0]), @min(at[0][1], at[1][1], at[2][1]) };
            const hi: [2]f32 = .{ @max(at[0][0], at[1][0], at[2][0]), @max(at[0][1], at[1][1], at[2][1]) };
            const r = c.cellRange(lo, hi) orelse continue;
            stamp +%= 1;
            if (stamp == 0) {
                @memset(mark.items, 0);
                stamp = 1;
            }
            for (r[1]..r[3] + 1) |cy| for (r[0]..r[2] + 1) |cx| for (c.cells[cy * Clip.grid + cx].items) |n| {
                if (mark.items[n] == stamp) continue;
                mark.items[n] = stamp;
                const b = boxOf(c.tris[n]);
                if (b[1][0] < lo[0] or b[1][1] < lo[1] or b[0][0] > hi[0] or b[0][1] > hi[1]) continue;
                var ba: [9]P = undefined;
                var bb: [9]P = undefined;
                const part = cutPoly(c.tris[n], &tri, &ba, &bb);
                if (part.len < 3) continue;
                const base: u32 = @intCast(sc.mesh_pts.items.len);
                try sc.mesh_pts.appendSlice(gpa, part);
                for (1..part.len - 1) |f| try sc.mesh_idx.appendSlice(gpa, &.{ base, base + @as(u32, @intCast(f)), base + @as(u32, @intCast(f + 1)) });
            };
        }
        const q2 = &sc.quads.items[qi];
        q2.mesh = .{ first, @as(u32, @intCast(sc.mesh_idx.items.len)) - first };
        q2.uv[0] = @bitCast(scene.Builder.meshHash(sc.mesh_pts.items, sc.mesh_idx.items[first..]));
    }
}

/// The cut that an item kept from its last paint: the paint of the clip
/// and of the item with no color (`shapeBytes`), the color words of the
/// item, and the quads, points, and indices of the cut, from 0.
pub const Kept = struct {
    key: []u8,
    hash: u64,
    colors: [2]u64,
    used: u64,
    /// The box of the clip, which cuts the clip of each quad that is no
    /// mesh.
    box: [4]f32,
    quads: []scene.Quad,
    pts: [][6]f32,
    idx: []u32,

    pub fn deinit(k: *Kept, gpa: std.mem.Allocator) void {
        gpa.free(k.key);
        gpa.free(k.quads);
        gpa.free(k.pts);
        gpa.free(k.idx);
    }

    /// Whether KEY is the key of the kept cut: the hash, then each byte.
    pub fn same(k: *const Kept, key: []const u8) bool {
        return k.hash == std.hash.Wyhash.hash(0, key) and std.mem.eql(u8, k.key, key);
    }
};

/// The most cuts that a canvas keeps. A paint with more drops the cut
/// used longest ago.
pub const max_kept = 64;

/// Appends to OUT the paint of the scene from Q0, P0, and IX0 on, with no
/// color and with the indices from 0: the bytes of each quad, each point,
/// and each index.
pub fn shapeBytes(gpa: std.mem.Allocator, sc: *const scene.Scene, q0: usize, p0: usize, ix0: usize, out: *std.ArrayListUnmanaged(u8)) !void {
    const n: u32 = @intCast(sc.quads.items.len - q0);
    try out.appendSlice(gpa, std.mem.asBytes(&n));
    for (sc.quads.items[q0..]) |q0v| {
        var q = q0v;
        q.fill = .{ 0, 0, 0, 0 };
        q.fill2 = .{ 0, 0, 0, 0 };
        // A mesh has the place of its ramp or of its pattern there.
        if (q.kind != @backingInt(scene.Kind.mesh)) q.border_color = .{ 0, 0, 0, 0 };
        // The clip of a quad is the part of the window that the frame
        // paints, which `put` gives the kept cut.
        q.clip = .{ 0, 0, 0, 0 };
        if (q.kind == @backingInt(scene.Kind.mesh)) q.mesh[0] -%= @intCast(ix0);
        try out.appendSlice(gpa, std.mem.asBytes(&q));
    }
    try out.appendSlice(gpa, std.mem.sliceAsBytes(sc.mesh_pts.items[p0..]));
    for (sc.mesh_idx.items[ix0..]) |i| {
        const r: u32 = i -% @as(u32, @intCast(p0));
        try out.appendSlice(gpa, std.mem.asBytes(&r));
    }
}

/// Puts the kept cut K into the scene in place of what it has from Q0,
/// P0, and IX0 on, with FRAME, the clip of the paint of the item in this
/// frame: a mesh quad takes it, a quad that the cut left out keeps the
/// clip 0, and another quad takes it cut by the box of the clip, as `cut`
/// gives them.
pub fn put(gpa: std.mem.Allocator, sc: *scene.Scene, q0: usize, p0: usize, ix0: usize, k: *const Kept, frame: [4]f32) !void {
    sc.quads.shrinkRetainingCapacity(q0);
    sc.mesh_pts.shrinkRetainingCapacity(p0);
    sc.mesh_idx.shrinkRetainingCapacity(ix0);
    try sc.mesh_pts.appendSlice(gpa, k.pts);
    try sc.mesh_idx.ensureUnusedCapacity(gpa, k.idx.len);
    for (k.idx) |i| sc.mesh_idx.appendAssumeCapacity(i + @as(u32, @intCast(p0)));
    try sc.quads.appendSlice(gpa, k.quads);
    for (sc.quads.items[q0..]) |*q| {
        if (q.kind == @backingInt(scene.Kind.mesh)) {
            q.mesh[0] += @intCast(ix0);
            q.clip = frame;
            continue;
        }
        if (q.clip[2] == 0 and q.clip[3] == 0) continue;
        const x0 = @max(frame[0], k.box[0]);
        const y0 = @max(frame[1], k.box[1]);
        const x1 = @min(frame[0] + frame[2], k.box[2]);
        const y1 = @min(frame[1] + frame[3], k.box[3]);
        q.clip = .{ x0, y0, @max(x1 - x0, 0), @max(y1 - y0, 0) };
    }
}

/// Keeps the cut of IT, the scene from Q0, P0, and IX0 on, under KEY in
/// MAP, and drops the cut used longest ago past `max_kept`.
pub fn keep(gpa: std.mem.Allocator, map: anytype, it: anytype, key: []const u8, colors: [2]u64, clock: u64, box: [4]f32, sc: *const scene.Scene, q0: usize, p0: usize, ix0: usize) !void {
    const quads = try gpa.dupe(scene.Quad, sc.quads.items[q0..]);
    errdefer gpa.free(quads);
    for (quads) |*q| {
        if (q.kind == @backingInt(scene.Kind.mesh)) q.mesh[0] -= @intCast(ix0);
    }
    const pts = try gpa.dupe([6]f32, sc.mesh_pts.items[p0..]);
    errdefer gpa.free(pts);
    const idx = try gpa.alloc(u32, sc.mesh_idx.items.len - ix0);
    errdefer gpa.free(idx);
    for (sc.mesh_idx.items[ix0..], idx) |i, *o| o.* = i - @as(u32, @intCast(p0));
    const key_copy = try gpa.dupe(u8, key);
    errdefer gpa.free(key_copy);
    const k: Kept = .{ .key = key_copy, .hash = std.hash.Wyhash.hash(0, key), .colors = colors, .used = clock, .box = box, .quads = quads, .pts = pts, .idx = idx };
    const gop = try map.getOrPut(gpa, it);
    if (gop.found_existing) gop.value_ptr.deinit(gpa);
    gop.value_ptr.* = k;
    if (map.count() <= max_kept) return;
    var oldest: ?@TypeOf(it) = null;
    var at: u64 = std.math.maxInt(u64);
    var vi = map.iterator();
    while (vi.next()) |e| if (e.value_ptr.used < at) {
        at = e.value_ptr.used;
        oldest = e.key_ptr.*;
    };
    if (oldest) |o| if (map.fetchRemove(o)) |kv| {
        var v = kv.value;
        v.deinit(gpa);
    };
}
