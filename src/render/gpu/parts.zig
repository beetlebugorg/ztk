//! A scene as a list of parts for a device that draws triangles
//! (`Device.VTable.scene`): the areas and lines of the meshes as triangles
//! of one color, the letters and the small images as pictures from their
//! page, the patterns as triangles with their tile, and the other quads as the primitives of the integer raster spec.
//! The parts keep the order of the quads.
//!
//! The device takes 4 samples in each pixel at the edge of a triangle, and
//! the CPU raster takes the exact area. So the two give other pixels at an
//! edge, and the same pixels inside a shape. An app chooses the faster way
//! for a canvas (`-edges fast`), which marks its meshes (`fast_edges`).
//!
//! The triangles of a mesh that a node moves stay in memory (`Parts.kept`):
//! a scroll of a canvas changes only the offset of its part, and no corner
//! is written again.
//!
//! A line gets at least one pixel of width: a thinner one would fall
//! between the samples. A mesh with a color that shows the pixels behind it
//! stays a mask, as its triangles can cover a pixel two times.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const lowering = raster.lowering;
const prim = raster.prim;
const Prim = prim.Prim;
const Quad = raster.Quad;
const Kept = @import("kept.zig").Kept;
const scene_mod = @import("../../scene.zig");
const Scene = scene_mod.Scene;
const Node = scene_mod.Node;

/// `Quad.params[0]` of a mesh of one color or of a pattern that an app
/// draws with the edges of the device.
pub const fast_edges: f32 = 1;

pub fn wants(q: *const Quad) bool {
    if (q.kind != @backingInt(raster.Kind.mesh) or q.params[0] != fast_edges) return false;
    return q.shape == @backingInt(raster.MeshPaint.solid) or q.shape == @backingInt(raster.MeshPaint.tile);
}

/// A corner of a triangle: the place in 1/16 of a pixel, then Z and 1/W.
pub const Vertex = extern struct { x: i16, y: i16, z: f32 = 0, w: f32 = 1 };

/// A corner of a picture, with its place on the page in texels.
pub const PictureVertex = extern struct { x: i16, y: i16, z: f32 = 0, w: f32 = 1, u: f32, v: f32 };

/// COUNT vertices from FIRST in the color of index COLOR.
pub const Draw = struct { first: u32, count: u32, color: u16 };

/// The pictures of one draw: letters of one color from the page of the
/// glyphs, images from one page of RGBA texels, or the triangles of one
/// pattern.
pub const Page = struct {
    /// In the order of `prim.page_programs`.
    kind: enum { images, glyphs, tiles },
    /// Of texel (0, 0) of the page, or of the tile.
    addr: u64,
    stride: u32,
    /// The weight of all of its texels.
    a: u8,
    /// Of the letters.
    color: [3]u8 = .{ 0, 0, 0 },
    /// The width and the height of the tile in texels.
    tile: [2]u16 = .{ 0, 0 },
};

pub const Part = union(enum) {
    /// The draws FIRST to END, and the clip X0 Y0 X1 Y1. The vertices of the
    /// draws are in `Parts.kept` with KEPT, else in `Parts.vertices`, and
    /// OFFSET is the place of their origin in 1/16 of a pixel.
    mesh: struct { first: u32, end: u32, clip: [4]u16, offset: [2]i16 = .{ 0, 0 }, kept: bool = false },
    /// The picture vertices FIRST to END, 3 for a triangle, and the clip.
    pictures: struct { first: u32, end: u32, page: Page, clip: [4]u16 },
    /// The primitives FIRST to END.
    prims: struct { first: u32, end: u32 },
};

/// The most colors of the meshes of a frame.
pub const max_colors = 1024;
/// A vertex has a place below 2048 to each side.
const reach = 2000;
/// The most kept vertices. Above it, all of them go, and the frame makes
/// those that it shows again.
const max_kept = 600_000;

/// The kept triangles of one mesh.
const Entry = struct {
    first: u32,
    count: u32,
    /// The place of the origin of the vertices in the space of the node.
    origin: [2]f32,
    /// The least and the most of the vertices, in 1/16 of a pixel.
    lo: [2]i32,
    hi: [2]i32,
};

pub const Parts = struct {
    list: std.ArrayList(Part) = .empty,
    vertices: std.ArrayList(Vertex) = .empty,
    draws: std.ArrayList(Draw) = .empty,
    pictures: std.ArrayList(PictureVertex) = .empty,
    prims: std.ArrayList(Prim) = .empty,
    colors: std.ArrayList([4]u8) = .empty,
    clear: [4]u8 = .{ 0, 0, 0, 255 },
    /// The image has the bytes blue, green, red of a pixel, as a screen
    /// of XRGB8888, and not red, green, blue.
    bgr: bool = false,
    /// The vertices that stay from frame to frame, and where those of each
    /// mesh are.
    kept: std.ArrayList(Vertex) = .empty,
    kept_at: std.AutoHashMapUnmanaged(u64, Entry) = .empty,
    /// Counts up each time `kept` starts again from nothing: the device
    /// then has none of its vertices.
    kept_round: u32 = 0,
    /// The points of a moved mesh that stays a mask, for its lowering.
    moved_pts: std.ArrayList([6]f32) = .empty,
    moved_idx: std.ArrayList(u32) = .empty,

    pub fn deinit(p: *Parts, gpa: std.mem.Allocator) void {
        inline for (.{ &p.list, &p.vertices, &p.draws, &p.pictures, &p.prims, &p.colors, &p.kept, &p.moved_pts, &p.moved_idx }) |l| l.deinit(gpa);
        p.kept_at.deinit(gpa);
    }

    pub const Error = error{
        OutOfMemory,
        /// A quad with no primitives, or no room for its masks.
        NoPrimitives,
        /// More primitives or colors than the device takes.
        TooMany,
    };

    /// The parts of the scene S in the image IMG, with its nodes applied. ARENA holds the masks of the
    /// frame, KEPT those that stay, and MAX is the most primitives of the
    /// device. The memory of the frame before is used again.
    pub fn build(p: *Parts, gpa: std.mem.Allocator, s: *const Scene, pages: raster.Pages, img: raster.Image, kept: ?*Kept, arena: []align(64) u8, max: usize) Error!void {
        inline for (.{ &p.list, &p.vertices, &p.draws, &p.pictures, &p.prims, &p.colors }) |l| l.clearRetainingCapacity();
        // A map of a node turns its quads: the other ways draw that.
        if (s.hasXforms()) return error.NoPrimitives;
        if (p.kept.items.len > max_kept) p.forget();
        var used: usize = 0;
        for (s.quads.items) |*raw| {
            const moved = raw.node != 0 and raw.node < s.nodes.items.len;
            var resolved: Quad = undefined;
            const q: *const Quad = if (moved) blk: {
                resolved = s.resolve(raw.*);
                if (Scene.hidden(&resolved)) continue;
                break :blk &resolved;
            } else raw;
            const nd: Node = if (moved) s.nodes.items[raw.node] else .{};
            if (wants(q) and raster.byte(q.fill[3] * q.params[3] * 255) == 255) {
                if (q.shape != @backingInt(raster.MeshPaint.solid)) {
                    try p.pattern(gpa, q, nd, pages, img);
                } else if (!moved or !try p.keptMesh(gpa, raw, q, nd, pages, img)) try p.mesh(gpa, q, nd, pages, img);
                continue;
            }
            var o: lowering.Out = .{ .mem = arena[used..] };
            // A moved mesh that stays a mask: the lowering reads its points
            // at their place.
            const mask_mesh = moved and q.kind == @backingInt(raster.Kind.mesh);
            var local = pages;
            var at_local: Quad = undefined;
            if (mask_mesh) {
                at_local = q.*;
                if (!try p.movedPoints(gpa, &at_local, nd, &local)) continue;
            }
            const list = (if (mask_mesh) null else if (kept) |k| k.lower(q, pages, img) else null) orelse blk: {
                if (!lowering.lower(if (mask_mesh) &at_local else q, local, img, &o)) return error.NoPrimitives;
                used = @min(arena.len, used + std.mem.alignForward(usize, o.used, 64));
                break :blk o.slice();
            };
            for (list) |*x| {
                if (x.a == 0 and x.kind != .rbox) continue;
                if (pageOf(x, pages)) |pic| {
                    try p.picture(gpa, x, pic, .{ 0, 0, @intCast(img.width), @intCast(img.height) });
                    continue;
                }
                if (p.prims.items.len == max) return error.TooMany;
                const at: u32 = @intCast(p.prims.items.len);
                try p.prims.append(gpa, x.*);
                if (p.last()) |l| if (l.* == .prims) {
                    l.prims.end += 1;
                    continue;
                };
                try p.list.append(gpa, .{ .prims = .{ .first = at, .end = at + 1 } });
            }
        }
    }

    /// Drops the kept vertices.
    pub fn forget(p: *Parts) void {
        p.kept.clearRetainingCapacity();
        p.kept_at.clearRetainingCapacity();
        p.kept_round +%= 1;
    }

    /// The points of the mesh of Q under the node ND as the only points of
    /// LOCAL, and Q with their range. False for a mesh with no points.
    fn movedPoints(p: *Parts, gpa: std.mem.Allocator, q: *Quad, nd: Node, local: *raster.Pages) Error!bool {
        const first: usize = q.mesh[0];
        const count: usize = q.mesh[1];
        if (count == 0 or first + count > local.mesh_idx.len) return false;
        const idx = local.mesh_idx[first..][0..count];
        const lo = std.mem.min(u32, idx);
        const hi = std.mem.max(u32, idx);
        if (hi >= local.mesh_pts.len) return false;
        p.moved_pts.clearRetainingCapacity();
        p.moved_idx.clearRetainingCapacity();
        try p.moved_pts.ensureTotalCapacity(gpa, hi - lo + 1);
        try p.moved_idx.ensureTotalCapacity(gpa, count);
        for (local.mesh_pts[lo .. hi + 1]) |v| p.moved_pts.appendAssumeCapacity(nd.point(v));
        for (idx) |i| p.moved_idx.appendAssumeCapacity(i - lo);
        local.mesh_pts = p.moved_pts.items;
        local.mesh_idx = p.moved_idx.items;
        q.mesh = .{ 0, @intCast(count) };
        return true;
    }

    /// The mesh RAW of a node that moves it by ND, with its triangles from
    /// `kept`: Q is RAW at its place. False when the mesh goes the other
    /// way: a corner too far from its origin, or from the image.
    fn keptMesh(p: *Parts, gpa: std.mem.Allocator, raw: *const Quad, q: *const Quad, nd: Node, pages: raster.Pages, img: raster.Image) Error!bool {
        if (nd.mapped()) return false;
        var h = std.hash.Wyhash.init(0x6b657074);
        h.update(std.mem.asBytes(&raw.rect));
        h.update(std.mem.asBytes(&raw.uv[0]));
        h.update(std.mem.asBytes(&raw.mesh[1]));
        h.update(std.mem.asBytes(&raw.params[2]));
        h.update(std.mem.asBytes(&nd.s));
        const key = h.final();
        const e = p.kept_at.get(key) orelse blk: {
            const made = (try p.keep(gpa, raw, nd, pages)) orelse return false;
            try p.kept_at.put(gpa, key, made);
            break :blk made;
        };
        if (e.count == 0) return true;
        const off = [2]i32{
            @intFromFloat(@round((nd.tx + e.origin[0]) * 16)),
            @intFromFloat(@round((nd.ty + e.origin[1]) * 16)),
        };
        const far = reach * 16;
        for (0..2) |a| if (e.lo[a] + off[a] < -far or e.hi[a] + off[a] > far or @abs(off[a]) > far) return false;
        const cl = q.clip;
        const clip = [4]u16{
            side(cl[0], img.width),         side(cl[1], img.height),
            side(cl[0] + cl[2], img.width), side(cl[1] + cl[3], img.height),
        };
        if (clip[2] <= clip[0] or clip[3] <= clip[1]) return true;
        try p.drawn(gpa, e.first, e.count, try p.colorOf(gpa, q.fill), clip, .{ @intCast(off[0]), @intCast(off[1]) }, true);
        return true;
    }

    /// The triangles of the mesh RAW in `kept`, around an origin near its
    /// middle, at the scale of ND. Null when a corner is too far from it.
    fn keep(p: *Parts, gpa: std.mem.Allocator, raw: *const Quad, nd: Node, pages: raster.Pages) Error!?Entry {
        const first_idx: usize = raw.mesh[0];
        if (first_idx + raw.mesh[1] > pages.mesh_idx.len) return null;
        const idx = pages.mesh_idx[first_idx..][0..raw.mesh[1]];
        const pts = pages.mesh_pts;
        const s = nd.s;
        // Whole steps of 256 pixels, so that the meshes of one item have one
        // origin, and their draws one part.
        const origin = [2]f32{
            @round((raw.rect[0] + raw.rect[2] / 2) * s / 256) * 256,
            @round((raw.rect[1] + raw.rect[3] / 2) * s / 256) * 256,
        };
        if (!std.math.isFinite(origin[0]) or !std.math.isFinite(origin[1])) return null;
        const hw = raw.params[2] * s;
        const k: f32 = if (hw > 0 and hw < 0.5) 0.5 / hw else 1;
        const first: u32 = @intCast(p.kept.items.len);
        errdefer p.kept.shrinkRetainingCapacity(first);
        try p.kept.ensureUnusedCapacity(gpa, idx.len);
        var lo: [2]i32 = .{ std.math.maxInt(i32), std.math.maxInt(i32) };
        var hi: [2]i32 = .{ std.math.minInt(i32), std.math.minInt(i32) };
        var t: usize = 0;
        while (t + 2 < idx.len) : (t += 3) {
            if (idx[t] >= pts.len or idx[t + 1] >= pts.len or idx[t + 2] >= pts.len) continue;
            var v: [3]Vertex = undefined;
            for (&v, 0..) |*o, i| {
                const c = corner(pts[idx[t + i]], k);
                const x = c[0] * s - origin[0];
                const y = c[1] * s - origin[1];
                if (!(@abs(x) <= reach and @abs(y) <= reach)) {
                    p.kept.shrinkRetainingCapacity(first);
                    return null;
                }
                o.* = vertex(.{ x, y });
            }
            if (flat(v)) continue;
            for (v) |c| {
                lo = .{ @min(lo[0], c.x), @min(lo[1], c.y) };
                hi = .{ @max(hi[0], c.x), @max(hi[1], c.y) };
            }
            p.kept.appendSliceAssumeCapacity(&v);
        }
        return .{ .first = first, .count = @intCast(p.kept.items.len - first), .origin = origin, .lo = lo, .hi = hi };
    }

    /// COUNT vertices from FIRST as a draw of the last mesh part, or of a
    /// new one.
    fn drawn(p: *Parts, gpa: std.mem.Allocator, first: u32, count: u32, color: u16, clip: [4]u16, offset: [2]i16, kept: bool) Error!void {
        const at: u32 = @intCast(p.draws.items.len);
        if (p.last()) |l| if (l.* == .mesh and l.mesh.kept == kept and std.meta.eql(l.mesh.clip, clip) and std.meta.eql(l.mesh.offset, offset)) {
            const d = &p.draws.items[at - 1];
            if (d.color == color and d.first + d.count == first) {
                d.count += count;
                return;
            }
            try p.draws.append(gpa, .{ .first = first, .count = count, .color = color });
            l.mesh.end += 1;
            return;
        };
        try p.draws.append(gpa, .{ .first = first, .count = count, .color = color });
        try p.list.append(gpa, .{ .mesh = .{ .first = at, .end = at + 1, .clip = clip, .offset = offset, .kept = kept } });
    }

    fn last(p: *Parts) ?*Part {
        return if (p.list.items.len == 0) null else &p.list.items[p.list.items.len - 1];
    }

    const Place = struct { page: Page, u: u32, v: u32 };

    /// The page of a primitive that reads its texels 1 to 1, and the texel
    /// of its first pixel.
    fn pageOf(x: *const Prim, pages: raster.Pages) ?Place {
        const w: u32 = x.x1 - x.x0;
        const h: u32 = x.y1 - x.y0;
        switch (x.kind) {
            .mask => {
                const base = @intFromPtr(pages.glyphs.ptr);
                if (x.m_addr < base or x.m_addr >= base + pages.glyphs.len or x.m_sx != 1 or x.m_sy != pages.size) return null;
                const at: usize = @intCast(x.m_addr - base);
                return .{
                    .page = .{ .kind = .glyphs, .addr = base, .stride = @intCast(pages.size), .a = x.a, .color = x.color[0..3].* },
                    .u = @intCast(at % pages.size),
                    .v = @intCast(at / pages.size),
                };
            },
            .tex, .bilin => {
                const one: prim.Step = .{ .mag = 1 << 16 };
                const none: prim.Step = .{};
                if (!std.meta.eql(x.ux, one) or !std.meta.eql(x.vy, one) or !std.meta.eql(x.uy, none) or !std.meta.eql(x.vx, none)) return null;
                if (x.tu0 < 0 or x.tv0 < 0) return null;
                // Between two texels, a bilinear read mixes them.
                if (x.kind == .bilin and (x.tu0 | x.tv0) & 0xffff != 0) return null;
                const u: u32 = @intCast(x.tu0 >> 16);
                const v: u32 = @intCast(x.tv0 >> 16);
                if (u + w > x.t_w or v + h > x.t_h) return null;
                return .{ .page = .{ .kind = .images, .addr = x.t_addr, .stride = x.t_stride, .a = x.a }, .u = u, .v = v };
            },
            else => return null,
        }
    }

    fn picture(p: *Parts, gpa: std.mem.Allocator, x: *const Prim, at: Place, whole: [4]u16) Error!void {
        const first: u32 = @intCast(p.pictures.items.len);
        const w = x.x1 - x.x0;
        const h = x.y1 - x.y0;
        if (w == 0 or h == 0) return;
        const out = try p.pictures.addManyAsSlice(gpa, 6);
        for (out, [6][2]u1{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 0 }, .{ 1, 1 }, .{ 0, 1 } }) |*o, c| {
            const dx = if (c[0] == 1) w else 0;
            const dy = if (c[1] == 1) h else 0;
            o.* = .{ .x = sixteenth(x.x0 + dx), .y = sixteenth(x.y0 + dy), .u = @floatFromInt(at.u + dx), .v = @floatFromInt(at.v + dy) };
        }
        try p.pictured(gpa, first, at.page, whole);
    }

    /// The picture vertices from FIRST on go to the last part, or a new one.
    fn pictured(p: *Parts, gpa: std.mem.Allocator, first: u32, page: Page, clip: [4]u16) Error!void {
        const end: u32 = @intCast(p.pictures.items.len);
        if (p.last()) |l| if (l.* == .pictures and std.meta.eql(l.pictures.page, page) and std.meta.eql(l.pictures.clip, clip)) {
            l.pictures.end = end;
            return;
        };
        try p.list.append(gpa, .{ .pictures = .{ .first = first, .end = end, .page = page, .clip = clip } });
    }

    /// The triangles of a mesh with a tile. The place in the tile is linear
    /// in the pixel, so the varyings of the corners give it for each pixel.
    fn pattern(p: *Parts, gpa: std.mem.Allocator, q: *const Quad, nd: Node, pages: raster.Pages, img: raster.Image) Error!void {
        const t = q.border_color;
        if (pages.images.len == 0 or !(t[2] >= 1) or !(t[3] >= 1) or !(t[0] + t[2] <= @as(f32, @floatFromInt(pages.size))) or !(t[1] + t[3] <= @as(f32, @floatFromInt(pages.size)))) return;
        if (t[2] != @floor(t[2]) or t[3] != @floor(t[3])) return error.NoPrimitives;
        const from: u32 = @intCast(p.vertices.items.len);
        const clip = (try p.triangles(gpa, q, nd, pages, img)) orelse return;
        // The vertices were only made to be cut: the pictures get them.
        defer p.vertices.shrinkRetainingCapacity(from);
        const list = p.vertices.items[from..];
        // Whole tiles as an offset, so that no pixel of the triangles, nor
        // one next to them, has a place below 0.
        var low: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
        for (list) |v| {
            const uv = tileAt(q, v);
            low = .{ @min(low[0], uv[0]), @min(low[1], uv[1]) };
        }
        const pixel = .{ @abs(q.radii[0]) + @abs(q.radii[2]), @abs(q.radii[1]) + @abs(q.radii[3]) };
        const add = [2]f32{ -@floor((low[0] - pixel[0]) / t[2]) * t[2], -@floor((low[1] - pixel[1]) / t[3]) * t[3] };
        if (!std.math.isFinite(add[0]) or !std.math.isFinite(add[1])) return error.NoPrimitives;
        const first: u32 = @intCast(p.pictures.items.len);
        const out = try p.pictures.addManyAsSlice(gpa, list.len);
        for (out, list) |*o, v| {
            const uv = tileAt(q, v);
            o.* = .{ .x = v.x, .y = v.y, .u = uv[0] + add[0], .v = uv[1] + add[1] };
        }
        const x: usize = @intFromFloat(t[0]);
        const y: usize = @intFromFloat(t[1]);
        try p.pictured(gpa, first, .{
            .kind = .tiles,
            .addr = @intFromPtr(pages.images.ptr) + (y * pages.size + x) * 4,
            .stride = @intCast(pages.size * 4),
            .a = raster.byte(q.params[3] * 255),
            .tile = .{ @intFromFloat(t[2]), @intFromFloat(t[3]) },
        }, clip);
    }

    /// The place in the tile of Q, in texels, at the corner V.
    fn tileAt(q: *const Quad, v: Vertex) [2]f32 {
        const x = @as(f32, @floatFromInt(v.x)) / 16;
        const y = @as(f32, @floatFromInt(v.y)) / 16;
        return .{ q.radii[0] * x + q.radii[2] * y + q.border[0], q.radii[1] * x + q.radii[3] * y + q.border[1] };
    }

    fn sixteenth(v: u16) i16 {
        return @intCast(@as(i32, v) * 16);
    }

    fn colorOf(p: *Parts, gpa: std.mem.Allocator, c: [4]f32) Error!u16 {
        const want = [4]u8{ raster.byte(c[0] * 255), raster.byte(c[1] * 255), raster.byte(c[2] * 255), 255 };
        // The colors of a map repeat, the last ones first.
        var i = p.colors.items.len;
        while (i > 0) {
            i -= 1;
            if (std.meta.eql(p.colors.items[i], want)) return @intCast(i);
        }
        if (p.colors.items.len == max_colors) return error.TooMany;
        try p.colors.append(gpa, want);
        return @intCast(p.colors.items.len - 1);
    }

    /// The triangles of the mesh Q as vertices, and its clip. Null with no
    /// triangle in the clip.
    fn triangles(p: *Parts, gpa: std.mem.Allocator, q: *const Quad, nd: Node, pages: raster.Pages, img: raster.Image) Error!?[4]u16 {
        const b = raster.bounds(q, 1, img);
        if (b[2] <= b[0] or b[3] <= b[1]) return null;
        const first_idx: usize = q.mesh[0];
        if (first_idx + q.mesh[1] > pages.mesh_idx.len) return null;
        const idx = pages.mesh_idx[first_idx..][0..q.mesh[1]];
        const pts = pages.mesh_pts;
        const hw = q.params[2];
        const k: f32 = if (hw > 0 and hw < 0.5) 0.5 / hw else 1;
        const first: u32 = @intCast(p.vertices.items.len);
        const lo = [2]f32{ @floatFromInt(b[0]), @floatFromInt(b[1]) };
        const hi = [2]f32{ @floatFromInt(b[2]), @floatFromInt(b[3]) };
        try p.vertices.ensureUnusedCapacity(gpa, idx.len);
        var t: usize = 0;
        while (t + 2 < idx.len) : (t += 3) {
            if (idx[t] >= pts.len or idx[t + 1] >= pts.len or idx[t + 2] >= pts.len) continue;
            const c = [3][2]f32{ corner(nd.point(pts[idx[t]]), k), corner(nd.point(pts[idx[t + 1]]), k), corner(nd.point(pts[idx[t + 2]]), k) };
            const x0 = @min(c[0][0], c[1][0], c[2][0]);
            const y0 = @min(c[0][1], c[1][1], c[2][1]);
            const x1 = @max(c[0][0], c[1][0], c[2][0]);
            const y1 = @max(c[0][1], c[1][1], c[2][1]);
            // Also a corner that is no number ends here.
            if (!(x1 > lo[0] and y1 > lo[1] and x0 < hi[0] and y0 < hi[1])) continue;
            if (x0 >= -reach and y0 >= -reach and x1 <= reach and y1 <= reach) {
                try p.triangle(gpa, .{ vertex(c[0]), vertex(c[1]), vertex(c[2]) });
            } else try p.clipped(gpa, c);
        }
        if (p.vertices.items.len == first) return null;
        // The clip of the quad, with no pixel around it for the edges.
        const cl = q.clip;
        return .{
            side(cl[0], img.width),         side(cl[1], img.height),
            side(cl[0] + cl[2], img.width), side(cl[1] + cl[3], img.height),
        };
    }

    fn mesh(p: *Parts, gpa: std.mem.Allocator, q: *const Quad, nd: Node, pages: raster.Pages, img: raster.Image) Error!void {
        const first: u32 = @intCast(p.vertices.items.len);
        const clip = (try p.triangles(gpa, q, nd, pages, img)) orelse return;
        const n: u32 = @intCast(p.vertices.items.len - first);
        try p.drawn(gpa, first, n, try p.colorOf(gpa, q.fill), clip, .{ 0, 0 }, false);
    }

    fn side(v: f32, most: u32) u16 {
        return @intCast(std.math.clamp(raster.pxFloor(v + 0.5), 0, @as(i32, @intCast(most))));
    }

    fn corner(v: [6]f32, k: f32) [2]f32 {
        return .{ v[0] + (v[2] + v[4]) * k, v[1] + (v[3] + v[5]) * k };
    }

    fn vertex(v: [2]f32) Vertex {
        return .{ .x = @intFromFloat(@round(v[0] * 16)), .y = @intFromFloat(@round(v[1] * 16)) };
    }

    /// A triangle with no area covers no sample.
    fn triangle(p: *Parts, gpa: std.mem.Allocator, v: [3]Vertex) Error!void {
        if (flat(v)) return;
        try p.vertices.appendSlice(gpa, &v);
    }

    fn flat(v: [3]Vertex) bool {
        const ax = @as(i64, v[1].x) - v[0].x;
        const ay = @as(i64, v[1].y) - v[0].y;
        const bx = @as(i64, v[2].x) - v[0].x;
        const by = @as(i64, v[2].y) - v[0].y;
        return ax * by == ay * bx;
    }

    /// The triangle C cut at `reach` to each side, as a fan.
    fn clipped(p: *Parts, gpa: std.mem.Allocator, c: [3][2]f32) Error!void {
        var a: [8][2]f32 = undefined;
        a[0..3].* = c;
        var n: usize = 3;
        for ([_]struct { usize, f32 }{ .{ 0, 1 }, .{ 0, -1 }, .{ 1, 1 }, .{ 1, -1 } }) |e| {
            var b: [8][2]f32 = undefined;
            var m: usize = 0;
            for (0..n) |i| {
                const v = a[i];
                const u = a[(i + 1) % n];
                // The distance to the limit, 0 or more inside.
                const dv = reach - v[e[0]] * e[1];
                const du = reach - u[e[0]] * e[1];
                if (dv >= 0) {
                    b[m] = v;
                    m += 1;
                }
                if ((dv >= 0) != (du >= 0)) {
                    const f = dv / (dv - du);
                    b[m] = .{ v[0] + (u[0] - v[0]) * f, v[1] + (u[1] - v[1]) * f };
                    b[m][e[0]] = reach * e[1];
                    m += 1;
                }
            }
            a = b;
            n = m;
        }
        if (n < 3) return;
        for (a[0..n]) |*v| v.* = .{ std.math.clamp(v[0], -reach, reach), std.math.clamp(v[1], -reach, reach) };
        for (1..n - 1) |i| try p.triangle(gpa, .{ vertex(a[0]), vertex(a[i]), vertex(a[i + 1]) });
    }
};
