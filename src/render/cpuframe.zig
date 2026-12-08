//! The CPU frame of a window backend. The back image keeps the last
//! frame. `draw` compares the quads of the new scene with the quads of
//! the last one (`renderer.sceneDamage`), adds the quads that read a
//! patch of the atlas, and draws only the pixels of that damage again. A
//! damage of at least 256 K pixels draws in bands on several threads. A
//! new size or a new clear color draws the whole image.
//!
//! Each buffer of the compositor records the frame that it has, as a
//! count (`seq`). `copy` puts into a buffer the union of the damage of
//! each frame after its own, from a history of the last 8 frames, or the
//! whole image for an older buffer or a buffer from before a new image.
//! A large copy also runs in bands on several threads. A buffer of
//! XBGR8888 gets the rows of the back image as they are, else each pixel
//! goes to XRGB8888.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("../scene.zig");
const renderer = @import("renderer.zig");
const cpu = @import("cpu.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const Image = renderer.Image;
const Damage = renderer.Damage;
const Rect = renderer.Rect;

/// The least count of pixels of a draw or a copy in bands on several threads.
pub const band_pixels = 256 * 1024;

pub const Back = struct {
    image: ?Image = null,
    /// The quads and the clear color of the frame in `image`.
    quads: std.ArrayListUnmanaged(Quad) = .empty,
    /// The quads of a scene with nodes, with the nodes applied.
    flat: Scene.Flat = .{},
    clear: [4]f32 = .{ 0, 0, 0, 0 },
    /// The count of drawn frames, and the damage of the last ones, by count.
    seq: u64 = 0,
    hist: [8]Damage = undefined,
    /// The first frame of the current image. A buffer with an older frame gets a whole copy.
    base: u64 = 1,

    /// The result of a draw: the damage, and the most threads of one rectangle.
    pub const Drawn = struct { damage: Damage, threads: u32 };

    pub fn deinit(b: *Back, gpa: std.mem.Allocator) void {
        b.drop(gpa);
        b.quads.deinit(gpa);
        b.flat.deinit(gpa);
    }

    /// Frees the image, so the next frame draws each pixel.
    pub fn drop(b: *Back, gpa: std.mem.Allocator) void {
        if (b.image) |p| gpa.free(p.pixels);
        b.image = null;
    }

    /// Draws the damage of SCENE into the back image. An empty damage
    /// means that the frame is equal to the last one: nothing changes.
    pub fn draw(b: *Back, gpa: std.mem.Allocator, scene_in: *const Scene, atlas: ?*const anyopaque, patches: []const scene_mod.AtlasPatch) !Drawn {
        // A node that moves changes the quads that the damage compares.
        const scene = &(try scene_in.flattened(gpa, &b.flat));
        const width = scene.width;
        const height = scene.height;
        const same = if (b.image) |p| p.width == width and p.height == height and std.mem.eql(f32, &b.clear, &scene.clear) else false;
        var damage: Damage = .{};
        if (same) {
            renderer.sceneDamage(b.quads.items, scene.quads.items, width, height, &damage);
            renderer.patchDamage(scene.quads.items, patches, width, height, &damage);
            if (damage.n == 0) return .{ .damage = damage, .threads = 0 };
        } else {
            damage.add(.{ 0, 0, @intCast(width), @intCast(height) });
            b.drop(gpa);
            const img = try gpa.alloc(u8, @as(usize, width) * height * 4);
            b.image = .{ .width = width, .height = height, .pixels = img };
            b.clear = scene.clear;
            b.base = b.seq + 1;
        }
        try b.quads.resize(gpa, scene.quads.items.len);
        @memcpy(b.quads.items, scene.quads.items);
        const back = b.image.?;
        var most: u32 = 1;
        for (damage.items()) |r| {
            const threads = if (area(r) >= band_pixels) cpuThreads() else 1;
            most = @max(most, threads);
            var out = back;
            cpu.renderBands(scene, atlas, &out, r, threads);
        }
        b.seq += 1;
        b.hist[b.seq % b.hist.len] = damage;
        return .{ .damage = damage, .threads = most };
    }

    /// Copies into DST, a buffer of the size of the image that has the
    /// frame `dst_seq.*` (0: none), the pixels that it lacks, and records
    /// the current frame in `dst_seq`. It gives the copied rectangles.
    pub fn copy(b: *const Back, dst: []u8, dst_seq: *u64, xbgr: bool) Damage {
        const back = b.image orelse return .{};
        var out: Damage = .{};
        const have = dst_seq.*;
        if (have != 0 and have >= b.base and b.seq - have < b.hist.len) {
            var k = have + 1;
            while (k <= b.seq) : (k += 1) for (b.hist[k % b.hist.len].items()) |r| out.add(r);
        } else out.add(.{ 0, 0, @intCast(back.width), @intCast(back.height) });
        for (out.items()) |r| copyBands(dst, back, r, xbgr, if (area(r) >= band_pixels) cpuThreads() else 1);
        dst_seq.* = b.seq;
        return out;
    }
};

fn area(r: Rect) u64 {
    return @as(u64, @intCast(@max(r[2] - r[0], 0))) * @as(u64, @intCast(@max(r[3] - r[1], 0)));
}

/// The count of threads of a large CPU draw: the count of CPUs, at most `cpu.max_bands`.
pub fn cpuThreads() u32 {
    const n = std.Thread.getCpuCount() catch 1;
    return @intCast(@min(n, cpu.max_bands));
}

/// As `copyRect`, with the rows of R split into bands, one thread for
/// each band. The caller's thread copies the first band, and a thread
/// that does not start leaves its band to the caller's thread.
pub fn copyBands(dst: []u8, src: Image, r: Rect, xbgr: bool, threads: u32) void {
    const rows: u32 = @intCast(@max(r[3] - r[1], 0));
    const n: u32 = @max(1, @min(@min(threads, cpu.max_bands), rows / 64));
    if (n <= 1) return copyRect(dst, src, r, xbgr);
    var handles: [cpu.max_bands]?std.Thread = @splat(null);
    var bands: [cpu.max_bands]Rect = undefined;
    for (0..n) |i| {
        const y0 = r[1] + @as(i32, @intCast(rows * i / n));
        const y1 = r[1] + @as(i32, @intCast(rows * (i + 1) / n));
        bands[i] = .{ r[0], y0, r[2], y1 };
    }
    for (1..n) |i| handles[i] = std.Thread.spawn(.{}, copyRect, .{ dst, src, bands[i], xbgr }) catch null;
    copyRect(dst, src, bands[0], xbgr);
    for (1..n) |i| {
        if (handles[i]) |h| h.join() else copyRect(dst, src, bands[i], xbgr);
    }
}

/// Copies a rectangle of an RGBA image into a buffer of the same size:
/// as it is for XBGR8888 (bytes R, G, B, X), else to XRGB8888 (bytes B,
/// G, R, X).
pub fn copyRect(dst: []u8, src: Image, r: Rect, xbgr: bool) void {
    const stride: usize = @as(usize, src.width) * 4;
    const x0: usize = @intCast(r[0]);
    const x1: usize = @intCast(r[2]);
    var y: usize = @intCast(r[1]);
    while (y < @as(usize, @intCast(r[3]))) : (y += 1) {
        const from = src.pixels[y * stride + x0 * 4 .. y * stride + x1 * 4];
        const to = dst[y * stride + x0 * 4 .. y * stride + x1 * 4];
        if (xbgr) {
            @memcpy(to, from);
            continue;
        }
        const s32 = std.mem.bytesAsSlice(u32, from);
        const d32 = std.mem.bytesAsSlice(u32, to);
        for (s32, d32) |v, *o| {
            // Little-endian RGBA is 0xAABBGGRR; XRGB8888 is 0xXXRRGGBB.
            o.* = 0xff000000 | (v & 0x0000ff00) | ((v & 0xff) << 16) | ((v >> 16) & 0xff);
        }
    }
}

test "cpuframe: a copy in bands equals a copy in one piece" {
    const gpa = std.testing.allocator;
    const w = 300;
    const h = 200;
    const px = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(px);
    for (px, 0..) |*v, i| v.* = @truncate(i *% 2654435761 >> 7);
    const src: Image = .{ .width = w, .height = h, .pixels = px };
    const a = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(a);
    const b = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(b);
    for ([_]bool{ false, true }) |xbgr| {
        @memset(a, 0);
        @memset(b, 0);
        const r: Rect = .{ 7, 3, 291, 199 };
        copyRect(a, src, r, xbgr);
        copyBands(b, src, r, xbgr, 3);
        try std.testing.expectEqualSlices(u8, a, b);
    }
}

test "cpuframe: a buffer gets the damage of each later frame, or the whole image" {
    const gpa = std.testing.allocator;
    var back: Back = .{};
    defer back.deinit(gpa);
    var s: Scene = .{ .width = 64, .height = 48, .clear = .{ 0.1, 0.2, 0.3, 1 } };
    defer s.quads.deinit(gpa);
    var q: Quad = std.mem.zeroes(Quad);
    q.rect = .{ 4, 4, 10, 10 };
    q.clip = .{ 0, 0, 64, 48 };
    q.fill = .{ 1, 0, 0, 1 };
    q.fill2 = q.fill;
    q.params[3] = 1;
    try s.quads.append(gpa, q);
    const first = try back.draw(gpa, &s, null, &.{});
    try std.testing.expectEqual(@as(u64, 64 * 48), first.damage.pixels());
    const buf = try gpa.alloc(u8, 64 * 48 * 4);
    defer gpa.free(buf);
    var seq: u64 = 0;
    try std.testing.expectEqual(@as(u64, 64 * 48), back.copy(buf, &seq, true).pixels());
    // The same scene: no damage.
    try std.testing.expectEqual(@as(usize, 0), (try back.draw(gpa, &s, null, &.{})).damage.n);
    // A move: the copy has only the damage.
    s.quads.items[0].rect = .{ 30, 20, 10, 10 };
    const moved = try back.draw(gpa, &s, null, &.{});
    try std.testing.expect(moved.damage.pixels() < 64 * 48);
    try std.testing.expectEqual(moved.damage.pixels(), back.copy(buf, &seq, true).pixels());
    try std.testing.expectEqualSlices(u8, back.image.?.pixels, buf);
    // A new image: the buffer gets each pixel.
    back.drop(gpa);
    _ = try back.draw(gpa, &s, null, &.{});
    try std.testing.expectEqual(@as(u64, 64 * 48), back.copy(buf, &seq, true).pixels());
}
