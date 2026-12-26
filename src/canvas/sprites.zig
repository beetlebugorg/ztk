//! A repeated, small flat mesh can be a coverage mask in the existing
//! glyph page. A fill and a stroke stay separate, in paint order. Their
//! colors and opacity stay on their quads. Keep the vector display list so
//! a zoom can still draw the meshes at the new scale.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const Atlas = @import("../text/atlas.zig").Atlas;
const scene = @import("../scene.zig");
const Quad = scene.Quad;
const Allocator = std.mem.Allocator;

const mesh = @backingInt(scene.Kind.mesh);
const side = 64;
const max_indices = 3 * 192;
const Candidate = struct { id: u64, box: [4]i32 };
const Slot = struct { index: usize, uv: [4]f32 };

/// For pixel comparisons with the vector renderer in tests.
pub var force_mesh = false;

// An integer translation is exact for the edge interpolator as long
// as the coordinates retain their floating point spacing. At a power
// of two a cap can pick up or lose one level of coverage. For a mark
// straddling that boundary, keep its actual origin in the cache key.
fn precision(pos: f32, extent: f32) u32 {
    const lo: u32 = @bitCast(@floor(pos));
    const hi: u32 = @bitCast(@ceil(pos + extent));
    const mask: u32 = 0xff800000;
    return if (lo & mask == hi & mask) lo & mask else lo;
}

fn sameSpacing(pos: f32, extent: f32, delta: f32) bool {
    if (delta == 0) return true;
    if (@trunc(delta) != delta) return false;
    const lo: u32 = @bitCast(@floor(pos));
    const hi: u32 = @bitCast(@ceil(pos + extent));
    const moved_lo: u32 = @bitCast(@floor(pos) + delta);
    const moved_hi: u32 = @bitCast(@ceil(pos + extent) + delta);
    return ((lo ^ hi) | (lo ^ moved_lo) | (lo ^ moved_hi)) >> 23 == 0;
}

/// The device-pixel positions of the triangles, after applying the stroke
/// offsets. Subtract the whole-pixel origin only. The same outline at a
/// different fraction of a pixel needs its own antialiasing.
fn candidate(q: *const Quad, pages: raster.Pages) ?Candidate {
    const n: usize = q.mesh[1];
    if (q.shape != @backingInt(raster.MeshPaint.solid) or !raster.sameColor(q) or
        n < 3 or n > max_indices or n % 3 != 0) return null;
    if (!(q.rect[2] > 0 and q.rect[2] <= side and q.rect[3] > 0 and q.rect[3] <= side)) return null;
    const b = [4]i32{ raster.pxFloor(q.rect[0]), raster.pxFloor(q.rect[1]), raster.pxCeil(q.rect[0] + q.rect[2]), raster.pxCeil(q.rect[1] + q.rect[3]) };
    const w = b[2] - b[0];
    const h = b[3] - b[1];
    if (w <= 0 or w > side or h <= 0 or h > side) return null;
    const first: usize = q.mesh[0];
    if (first > pages.mesh_idx.len or n > pages.mesh_idx.len - first) return null;
    const x: f32 = @floatFromInt(b[0]);
    const y: f32 = @floatFromInt(b[1]);
    var rel: [max_indices][2]f32 = undefined;
    for (pages.mesh_idx[first..][0..n], rel[0..n]) |k, *p| {
        if (k >= pages.mesh_pts.len) return null;
        const point = raster.meshPos(pages.mesh_pts[k]);
        p.* = .{ point[0] - x, point[1] - y };
    }
    const dims: u64 = @as(u64, precision(q.rect[0], q.rect[2])) << 32 | precision(q.rect[1], q.rect[3]);
    const seed = std.hash.Wyhash.hash(dims, std.mem.asBytes(&[2]i32{ w, h }));
    return .{ .id = std.hash.Wyhash.hash(seed, std.mem.sliceAsBytes(rel[0..n])), .box = b };
}

/// A zoom can introduce hundreds of subpixel versions of a symbol. The
/// first use of each needs a full rasterization and one for every possible
/// left cut. Count the cell visits and triangle edges in those scans, per
/// paint, including failed attempts. Existing masks always remain usable.
/// Shapes outside the allowance stay ordinary vector meshes.
const Admission = struct {
    const limit = 96 * 1024;
    left: usize = limit,

    fn take(a: *Admission, width: usize, height: usize, indices: usize) bool {
        const cost = width * height * indices + (width + 1) * width / 2 * height;
        if (cost > a.left) return false;
        a.left -= cost;
        return true;
    }
};

fn generate(atlas: *Atlas, q: *const Quad, c: Candidate, pages: raster.Pages) !?[4]f32 {
    const b = c.box;
    const w: u32 = @intCast(b[2] - b[0]);
    const h: u32 = @intCast(b[3] - b[1]);
    var pixels: [side * side]u8 = undefined;
    const mask = pixels[0 .. w * h];
    // Cover the whole symbol, including parts outside today's clip.
    _ = raster.meshCoverage(q, pages, b, mask) orelse return null;
    // The first column of a tile starts a fresh sum of the areas of
    // the edges. On a cut through the mark that can round differently.
    // A tile can start anywhere (a damage rect or the core of an opaque
    // box). Admit a mask only if every suffix gives the same bytes.
    // Rows are independent. The right cut cannot affect earlier columns.
    var clipped: [side * side]u8 = undefined;
    for (1..w) |skip| {
        const n = w - skip;
        const cut = [4]i32{ b[0] + @as(i32, @intCast(skip)), b[1], b[2], b[3] };
        _ = raster.meshCoverage(q, pages, cut, clipped[0 .. n * h]);
        for (0..h) |y| {
            if (!std.mem.eql(u8, mask[y * w + skip ..][0..n], clipped[y * n ..][0..n])) return null;
        }
    }
    return atlas.sprite(c.id, w, h, mask);
}

fn apply(q: *Quad, uv: [4]f32) void {
    q.kind = @backingInt(scene.Kind.glyph);
    q.rect = .{ @floor(q.rect[0]), @floor(q.rect[1]), uv[2], uv[3] };
    q.mesh = .{ 0, 0 };
    q.params[2] = 0;
    q.uv = uv;
}

pub const Plan = struct {
    slots: std.ArrayListUnmanaged(Slot) = .empty,
    /// No other mesh needs the vector buffers of the retained layer.
    all: bool = false,
    // Mask equality at every cut depends on the geometry, not the atlas
    // shelf. Avoid the same failed work on the next pan.
    rejected: std.AutoHashMapUnmanaged(u64, void) = .empty,
    checked: if (@import("builtin").is_test) usize else void = if (@import("builtin").is_test) 0 else {},

    pub fn deinit(p: *Plan, gpa: Allocator) void {
        p.slots.deinit(gpa);
        p.rejected.deinit(gpa);
    }

    fn replace(p: *Plan, gpa: Allocator, qs: []Quad, i: usize, uv: [4]f32) !void {
        try p.slots.append(gpa, .{ .index = i, .uv = uv });
        apply(&qs[i], uv);
    }

    /// Only the second occurrence admits a shape to the atlas. In a chart
    /// nearly all the small lines of the coastline occur just once.
    pub fn build(p: *Plan, gpa: Allocator, atlas: *Atlas, qs: []Quad, pages: raster.Pages) !void {
        p.slots.clearRetainingCapacity();
        p.all = false;
        var admission: Admission = .{};
        defer if (@import("builtin").is_test) {
            p.checked = Admission.limit - admission.left;
        };
        if ((@import("builtin").is_test and force_mesh) or qs.len < 2) return;
        var first: std.AutoHashMapUnmanaged(u64, usize) = .empty;
        defer first.deinit(gpa);
        const unavailable = std.math.maxInt(usize);
        var meshes: usize = 0;
        for (qs, 0..) |*q, i| {
            if (q.kind != mesh) continue;
            meshes += 1;
            const c = candidate(q, pages) orelse continue;
            if (atlas.spriteAt(c.id)) |uv| {
                try p.replace(gpa, qs, i, uv);
                continue;
            }
            if (p.rejected.contains(c.id)) continue;
            const prev = try first.getOrPut(gpa, c.id);
            if (!prev.found_existing) {
                prev.value_ptr.* = i;
                continue;
            }
            if (prev.value_ptr.* == unavailable) continue;
            const w: u32 = @intCast(c.box[2] - c.box[0]);
            const h: u32 = @intCast(c.box[3] - c.box[1]);
            if (!atlas.spriteRoom(w, h) or !admission.take(w, h, q.mesh[1])) {
                prev.value_ptr.* = unavailable;
                continue;
            }
            const uv = try generate(atlas, q, c, pages) orelse {
                if (p.rejected.count() >= 256) p.rejected.clearRetainingCapacity();
                try p.rejected.put(gpa, c.id, {});
                prev.value_ptr.* = unavailable;
                continue;
            };
            try p.replace(gpa, qs, prev.value_ptr.*, uv);
            try p.replace(gpa, qs, i, uv);
        }
        p.all = meshes != 0 and meshes == p.slots.items.len;
    }

    /// The retained canvas checks the atlas epoch before replaying. A
    /// page restart or a shelf eviction therefore invalidates every slot.
    pub fn replay(p: *const Plan, qs: []Quad, node: scene.Node) bool {
        if (@import("builtin").is_test and force_mesh) return false;
        var all = p.all;
        for (p.slots.items) |slot| {
            const q = &qs[slot.index];
            if (sameSpacing(q.rect[0], q.rect[2], node.tx) and sameSpacing(q.rect[1], q.rect[3], node.ty)) apply(q, slot.uv) else all = false;
        }
        return all;
    }
};
