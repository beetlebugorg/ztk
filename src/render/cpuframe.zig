//! The CPU frame of a window backend. The back image keeps the last
//! frame. `draw` compares the quads of the new scene with the quads of
//! the last one (`renderer.sceneDamage`), adds the quads that read a
//! patch of the atlas, and draws only the pixels of that damage again. A
//! damage of at least 256 K pixels draws in bands on several threads. A
//! new size or a new clear color draws the whole image.
//!
//! A frame whose quads equal the last frame's and whose node table
//! differs in the translation of one node is a scroll. When the pixels
//! of the node's clip show only an opaque flat box and the quads of the
//! node, the moved pixels equal the old pixels shifted, so `draw` moves
//! them inside the image and draws only the strip that comes into view.
//! Else it draws the damage of the moved quads.
//!
//! Each buffer of the compositor records the frame that it has, as a
//! count (`seq`). `copy` puts into a buffer the union of the damage of
//! each frame after its own, from a history of the last 8 frames, or the
//! whole image for an older buffer or a buffer from before a new image.
//! A large copy also runs in bands on several threads. A buffer of
//! XBGR8888 gets the rows of the back image as they are, else each pixel
//! goes to XRGB8888.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const scene_mod = @import("../scene.zig");
const renderer = @import("renderer.zig");
const cpu = @import("cpu.zig");
const Scene = scene_mod.Scene;
const Quad = scene_mod.Quad;
const Image = renderer.Image;
const Damage = renderer.Damage;
const Rect = renderer.Rect;

/// The least count of pixels of a draw or a copy in bands on several threads.
const band_pixels = cpu.band_pixels;

pub const Back = struct {
    image: ?Image = null,
    /// The quads and the clear color of the frame in `image`.
    quads: std.ArrayListUnmanaged(Quad) = .empty,
    /// The quads of a scene with nodes, with the nodes applied.
    flat: Scene.Flat = .{},
    /// The boxes of the quads of the frame that draws (`raster.boxOf`).
    boxes: std.ArrayListUnmanaged(raster.Box) = .empty,
    /// The quads and the nodes of the last frame as they came, to find a move of one node.
    raw: std.ArrayListUnmanaged(Quad) = .empty,
    raw_nodes: std.ArrayListUnmanaged(scene_mod.Node) = .empty,
    clear: [4]f32 = .{ 0, 0, 0, 0 },
    /// True when the last frame had a node with a map (`Scene.Xform`):
    /// its quads keep the space of the node, so the damage of the next
    /// frame cannot come from a compare of the quads.
    mapped: bool = false,
    /// True when the device drew the last frame as parts (`cpu.partsScene`):
    /// `raw` and `raw_nodes` are that frame, and `quads` is not.
    parts: bool = false,
    /// The memory of a screen of XRGB8888 that shows the window, of the
    /// size of the frame, or null. The device then draws a frame of parts
    /// straight into it, and no copy follows. The platform sets it.
    screen: ?Image = null,
    /// True when the last frame is in `screen` and not in `image`.
    on_screen: bool = false,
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
        b.boxes.deinit(gpa);
        b.raw.deinit(gpa);
        b.raw_nodes.deinit(gpa);
    }

    /// Frees the image, so the next frame draws each pixel.
    pub fn drop(b: *Back, gpa: std.mem.Allocator) void {
        if (b.image) |p| gpa.free(p.pixels);
        b.image = null;
    }

    /// Draws the damage of SCENE into the back image. An empty damage
    /// means that the frame is equal to the last one: nothing changes.
    pub fn draw(b: *Back, gpa: std.mem.Allocator, scene_in: *const Scene, atlas: ?*const anyopaque, patches: []const scene_mod.AtlasPatch) !Drawn {
        if (cpu.partsWanted(scene_in)) {
            if (try b.drawParts(gpa, scene_in, atlas, patches)) |drawn| return drawn;
        } else if (b.parts) {
            b.parts = false;
            b.on_screen = false;
            b.drop(gpa);
        }
        // A node that moves changes the quads that the damage compares.
        const scene = &(try scene_in.flattened(gpa, &b.flat));
        const width = scene.width;
        const height = scene.height;
        // A frame with a map, or after one, draws each pixel
        // (`cpu.renderLayers`).
        const mapped = scene.hasXforms();
        const same = !mapped and !b.mapped and if (b.image) |p| p.width == width and p.height == height and std.mem.eql(f32, &b.clear, &scene.clear) else false;
        b.mapped = mapped;
        var damage: Damage = .{};
        var strips: Damage = .{};
        var moved = false;
        if (same) {
            if (patches.len == 0) if (nodeShift(b, scene_in)) |sh| {
                strips = shiftImage(b.image.?, sh);
                damage.add(sh.clip);
                moved = true;
            };
            if (!moved) {
                renderer.sceneDamage(b.quads.items, scene.quads.items, width, height, &damage);
                renderer.patchDamage(scene.quads.items, patches, width, height, &damage);
                damage.join();
                strips = damage;
            }
            if (damage.n == 0) return .{ .damage = damage, .threads = 0 };
        } else {
            strips.add(.{ 0, 0, @intCast(width), @intCast(height) });
            damage.add(.{ 0, 0, @intCast(width), @intCast(height) });
            b.drop(gpa);
            const img = try gpa.alloc(u8, @as(usize, width) * height * 4);
            b.image = .{ .width = width, .height = height, .pixels = img };
            b.clear = scene.clear;
            b.base = b.seq + 1;
        }
        try b.quads.resize(gpa, scene.quads.items.len);
        @memcpy(b.quads.items, scene.quads.items);
        if (scene_in.hasNodes()) {
            // After a shift the quads are the same.
            if (!moved) {
                try b.raw.resize(gpa, scene_in.quads.items.len);
                @memcpy(b.raw.items, scene_in.quads.items);
            }
            try b.raw_nodes.resize(gpa, scene_in.nodes.items.len);
            @memcpy(b.raw_nodes.items, scene_in.nodes.items);
        } else {
            b.raw.clearRetainingCapacity();
            b.raw_nodes.clearRetainingCapacity();
        }
        const back = b.image.?;
        var most: u32 = 1;
        b.boxes.clearRetainingCapacity();
        if (width <= std.math.maxInt(i16) and height <= std.math.maxInt(i16)) {
            try b.boxes.ensureTotalCapacity(gpa, scene.quads.items.len);
            for (scene.quads.items) |*q| b.boxes.appendAssumeCapacity(raster.boxOf(q, width, height));
        }
        var parts: [Damage.max_parts]Rect = undefined;
        const whole = strips.n == 1 and area(strips.rects[0]) == @as(i64, width) * height;
        // The GPU draws the frame when it can: the CPU raster is the
        // fallback.
        if (mapped) {
            var out = back;
            cpu.renderLayers(scene, atlas, &out);
            b.seq += 1;
            b.hist[@intCast(b.seq % b.hist.len)] = damage;
            return .{ .damage = damage, .threads = 1 };
        }
        const on_gpu = gpu: {
            var out = back;
            break :gpu cpu.gpuAreas(scene, atlas, &out, if (whole) strips.items() else strips.parts(&parts) orelse strips.items());
        };
        const done = on_gpu or !whole and if (strips.parts(&parts)) |p| areas: {
            var out = back;
            break :areas cpu.renderAreas(scene, b.boxes.items, atlas, &out, p);
        } else false;
        if (!done) for (strips.items()) |r| {
            const threads = if (area(r) >= band_pixels) cpuThreads() else 1;
            most = @max(most, threads);
            var out = back;
            cpu.renderBands(scene, b.boxes.items, atlas, &out, r, threads);
        };
        b.seq += 1;
        b.hist[@intCast(b.seq % b.hist.len)] = damage;
        return .{ .damage = damage, .threads = most };
    }

    /// Draws the whole of SCENE with the parts of the device. A device that
    /// draws triangles needs no damage: a frame costs it the same with one
    /// moved node as with none. Null when the frame goes the other way.
    fn drawParts(b: *Back, gpa: std.mem.Allocator, scene: *const Scene, atlas: ?*const anyopaque, patches: []const scene_mod.AtlasPatch) !?Drawn {
        const width = scene.width;
        const height = scene.height;
        const fits = if (b.image) |p| p.width == width and p.height == height else false;
        if (b.parts and fits and patches.len == 0 and std.mem.eql(f32, &b.clear, &scene.clear) and
            std.mem.eql(u8, std.mem.sliceAsBytes(b.raw.items), std.mem.sliceAsBytes(scene.quads.items)) and
            std.mem.eql(u8, std.mem.sliceAsBytes(b.raw_nodes.items), std.mem.sliceAsBytes(scene.nodes.items)))
            return .{ .damage = .{}, .threads = 0 };
        if (!fits) {
            b.drop(gpa);
            const img = try gpa.alloc(u8, @as(usize, width) * height * 4);
            b.image = .{ .width = width, .height = height, .pixels = img };
            b.base = b.seq + 1;
        }
        const direct = if (b.screen) |s| s.width == width and s.height == height else false;
        var out = if (direct) b.screen.? else b.image.?;
        if (!cpu.partsScene(scene, atlas, &out, direct)) {
            // The image has no frame that the damage could start from. A
            // new image goes to the screen in whole (`base`).
            b.parts = false;
            b.on_screen = false;
            b.drop(gpa);
            return null;
        }
        if (b.on_screen and !direct) b.base = b.seq + 1;
        b.on_screen = direct;
        b.parts = true;
        b.mapped = false;
        b.clear = scene.clear;
        b.quads.clearRetainingCapacity();
        try b.raw.resize(gpa, scene.quads.items.len);
        @memcpy(b.raw.items, scene.quads.items);
        try b.raw_nodes.resize(gpa, scene.nodes.items.len);
        @memcpy(b.raw_nodes.items, scene.nodes.items);
        var damage: Damage = .{};
        damage.add(.{ 0, 0, @intCast(width), @intCast(height) });
        b.seq += 1;
        b.hist[@intCast(b.seq % b.hist.len)] = damage;
        return .{ .damage = damage, .threads = 1 };
    }

    /// The rows that changed since the frame `seen.*` (0: none): the
    /// lowest row and the row after the highest. It records the current
    /// frame in `seen`. A screen that shows the image writes only these.
    pub fn rowsSince(b: *const Back, seen: *u64) [2]u32 {
        const back = b.image orelse return .{ 0, 0 };
        const have = seen.*;
        seen.* = b.seq;
        if (b.on_screen) return .{ 0, 0 };
        if (have == 0 or have < b.base or b.seq - have >= b.hist.len) return .{ 0, back.height };
        var lo: i32 = std.math.maxInt(i32);
        var hi: i32 = 0;
        var k = have + 1;
        while (k <= b.seq) : (k += 1) for (b.hist[k % b.hist.len].items()) |r| {
            lo = @min(lo, r[1]);
            hi = @max(hi, r[3]);
        };
        if (hi <= lo) return .{ 0, 0 };
        return .{ @intCast(@max(lo, 0)), @intCast(@min(hi, @as(i32, @intCast(back.height)))) };
    }

    /// Copies into DST, a buffer of the size of the image that has the
    /// frame `dst_seq.*` (0: none), the pixels that it lacks, and records
    /// the current frame in `dst_seq`. It gives the copied rectangles.
    pub fn copy(b: *const Back, dst: []u8, dst_seq: *u64, xbgr: bool) Damage {
        const back = b.image orelse return .{};
        var out: Damage = .{};
        // The screen has the frame already.
        if (b.on_screen) {
            dst_seq.* = b.seq;
            return out;
        }
        const have = dst_seq.*;
        if (have != 0 and have >= b.base and b.seq - have < b.hist.len) {
            var k = have + 1;
            while (k <= b.seq) : (k += 1) for (b.hist[@intCast(k % b.hist.len)].items()) |r| out.add(r);
        } else out.add(.{ 0, 0, @intCast(back.width), @intCast(back.height) });
        for (out.items()) |r| copyBands(dst, back, r, xbgr, if (area(r) >= band_pixels) cpuThreads() else 1);
        dst_seq.* = b.seq;
        return out;
    }
};

/// A move of one node: the clip of the node in pixels, and the distance.
const Shift = struct { clip: Rect, dx: i32, dy: i32 };

/// The move of the last frame to NEW, when the two differ only in the
/// translation of one node by whole pixels, and the shift of the old
/// pixels is exact. `flat` is NEW with the nodes applied.
fn nodeShift(b: *const Back, new: *const Scene) ?Shift {
    const old_q = b.raw.items;
    const old_n = b.raw_nodes.items;
    const nn = new.nodes.items;
    if (old_q.len == 0 or old_q.len != new.quads.items.len or old_n.len != nn.len) return null;
    if (new.clear[3] < 1) return null;
    if (!std.mem.eql(u8, std.mem.sliceAsBytes(old_q), std.mem.sliceAsBytes(new.quads.items))) return null;
    var k: usize = 0;
    for (old_n, nn, 0..) |a, c, i| {
        if (std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&c))) continue;
        if (k != 0 or i == 0 or !std.mem.eql(f32, &a.clip, &c.clip)) return null;
        k = i;
    }
    if (k == 0) return null;
    // A change of the scale of the node moves no old pixel to a new place.
    if (nn[k].s != old_n[k].s) return null;
    const ddx = nn[k].tx - old_n[k].tx;
    const ddy = nn[k].ty - old_n[k].ty;
    if (ddx != @round(ddx) or ddy != @round(ddy) or @abs(ddx) > 1e6 or @abs(ddy) > 1e6) return null;
    const w: i32 = @intCast(new.width);
    const h: i32 = @intCast(new.height);
    const cl = nn[k].clip;
    if (!(@abs(cl[0]) < 1e6 and @abs(cl[1]) < 1e6)) return null;
    const c: Rect = .{
        @max(@as(i32, @intFromFloat(@floor(cl[0]))), 0),
        @max(@as(i32, @intFromFloat(@floor(cl[1]))), 0),
        @min(@as(i32, @intFromFloat(@ceil(cl[0] + cl[2]))), w),
        @min(@as(i32, @intFromFloat(@ceil(cl[1] + cl[3]))), h),
    };
    if (c[2] <= c[0] or c[3] <= c[1]) return null;
    // The quads of the node are one run. Before it, the last quad over the
    // clip must be an opaque box of one color that covers the clip. After
    // it, no quad touches the clip.
    var first: ?usize = null;
    var last: usize = 0;
    for (new.quads.items, 0..) |q, i| if (q.node == k) {
        if (first == null) first = i;
        last = i;
    };
    const f = first orelse return null;
    var cover: ?usize = null;
    for (new.quads.items, 0..) |*q, i| {
        if (q.node == k) continue;
        // A quad of another node is not resolved here.
        if (q.node != 0) return null;
        if (!touches(q, c, new.width, new.height)) continue;
        if (i > last or i >= f and i <= last) return null;
        cover = i;
    }
    const cv = cover orelse return null;
    if (!coversFlat(&new.quads.items[cv], c)) return null;
    return .{ .clip = c, .dx = @intFromFloat(ddx), .dy = @intFromFloat(ddy) };
}

fn touches(q: *const Quad, c: Rect, width: u32, height: u32) bool {
    const bq = @import("raster").quadBounds(q, width, height);
    return bq[0] < c[2] and c[0] < bq[2] and bq[1] < c[3] and c[1] < bq[3];
}

/// True when the box paints one opaque color over all of C.
fn coversFlat(q: *const Quad, c: Rect) bool {
    if (q.kind != @backingInt(scene_mod.Kind.box)) return false;
    if (!std.mem.eql(f32, &q.fill, &q.fill2) or q.uv[3] > 0) return false;
    if (!(q.fill[3] * q.params[3] >= 1)) return false;
    for (q.radii ++ q.border) |v| if (v != 0) return false;
    const cf: [4]f32 = .{ @floatFromInt(c[0]), @floatFromInt(c[1]), @floatFromInt(c[2]), @floatFromInt(c[3]) };
    for ([2][4]f32{ q.rect, q.clip }) |r| {
        if (r[0] > cf[0] or r[1] > cf[1] or r[0] + r[2] < cf[2] or r[1] + r[3] < cf[3]) return false;
    }
    return true;
}

/// Moves the pixels of the clip by the shift, inside the image, and gives
/// the strips that no old pixel fills.
fn shiftImage(img: Image, sh: Shift) Damage {
    const c = sh.clip;
    const stride: usize = @as(usize, img.width) * 4;
    // The source rectangle: the pixels of the clip that stay in the clip.
    const sx0 = @max(c[0], c[0] - sh.dx);
    const sx1 = @min(c[2], c[2] - sh.dx);
    const sy0 = @max(c[1], c[1] - sh.dy);
    const sy1 = @min(c[3], c[3] - sh.dy);
    var out: Damage = .{};
    if (sx1 <= sx0 or sy1 <= sy0) {
        out.add(c);
        return out;
    }
    const n: usize = @intCast((sx1 - sx0) * 4);
    var row: i32 = 0;
    const rows = sy1 - sy0;
    while (row < rows) : (row += 1) {
        // Down: the last row first, so a row is read before it is written.
        const y = if (sh.dy > 0) sy1 - 1 - row else sy0 + row;
        const from = @as(usize, @intCast(y)) * stride + @as(usize, @intCast(sx0)) * 4;
        const to = @as(usize, @intCast(y + sh.dy)) * stride + @as(usize, @intCast(sx0 + sh.dx)) * 4;
        @memmove(img.pixels[to..][0..n], img.pixels[from..][0..n]);
    }
    const dx0 = sx0 + sh.dx;
    const dx1 = sx1 + sh.dx;
    const dy0 = sy0 + sh.dy;
    const dy1 = sy1 + sh.dy;
    out.add(.{ c[0], c[1], c[2], dy0 });
    out.add(.{ c[0], dy1, c[2], c[3] });
    out.add(.{ c[0], dy0, dx0, dy1 });
    out.add(.{ dx1, dy0, c[2], dy1 });
    return out;
}

fn area(r: Rect) u64 {
    return @as(u64, @intCast(@max(r[2] - r[0], 0))) * @as(u64, @intCast(@max(r[3] - r[1], 0)));
}

const cpuThreads = cpu.cpuThreads;

/// As `copyRect`, with the rows of R split into bands, one thread for
/// each band. The caller's thread copies the first band, and a thread
/// that does not start leaves its band to the caller's thread.
pub fn copyBands(dst: []u8, src: Image, r: Rect, xbgr: bool, threads: u32) void {
    // A build with no threads (the Pi with no OS) copies on this core.
    if (comptime @import("builtin").single_threaded) return copyRect(dst, src, r, xbgr);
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

test "cpuframe: frames of random changes equal a full draw of each scene" {
    // From a change of one quad to a change of each one, so that the
    // damage has from one to many rectangles, joined or not, and so that
    // some rectangles are large enough for the threads of the bands.
    const gpa = std.testing.allocator;
    const w = 640;
    const h = 420;
    var prng = std.Random.DefaultPrng.init(0x2385);
    const rnd = prng.random();
    var back: Back = .{};
    defer back.deinit(gpa);
    var s: Scene = .{ .width = w, .height = h, .clear = .{ 1, 1, 1, 1 } };
    defer s.quads.deinit(gpa);
    try s.quads.resize(gpa, 150);
    for (s.quads.items) |*q| q.* = randomQuad(rnd, w, h);
    const want = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(want);
    const buf = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(buf);
    var seq: u64 = 0;
    for ([_]usize{ 0, 1, 1, 3, 10, 40, 150, 150, 2, 25, 80, 5 }) |changes| {
        for (0..changes) |_| s.quads.items[rnd.uintLessThan(usize, s.quads.items.len)] = randomQuad(rnd, w, h);
        _ = try back.draw(gpa, &s, null, &.{});
        raster.renderRegionEach(s.quads.items, s.clear, .{}, .{ .width = w, .height = h, .pixels = want }, .{ 0, 0, w, h });
        try std.testing.expectEqualSlices(u8, want, back.image.?.pixels);
        _ = back.copy(buf, &seq, true);
        try std.testing.expectEqualSlices(u8, want, buf);
        // A frame with no window draws in the same bands (#2385).
        var out: cpu.Image = .{ .width = w, .height = h, .pixels = buf };
        @memset(buf, 7);
        cpu.render(&s, null, &out);
        try std.testing.expectEqualSlices(u8, want, buf);
        seq = 0;
    }
}

/// A box with a radius, a border, and alpha, or a shadow, also over the
/// edges of the image.
fn randomQuad(rnd: std.Random, w: i32, h: i32) Quad {
    var q: Quad = std.mem.zeroes(Quad);
    q.rect = .{
        @floatFromInt(rnd.intRangeLessThan(i32, -30, w)),
        @floatFromInt(rnd.intRangeLessThan(i32, -30, h)),
        @floatFromInt(rnd.intRangeLessThan(i32, 4, 60)),
        @floatFromInt(rnd.intRangeLessThan(i32, 4, 40)),
    };
    q.clip = .{ 0, 0, @floatFromInt(w), @floatFromInt(h) };
    q.radii = @splat(rnd.float(f32) * 4);
    q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), 0.3 + 0.7 * rnd.float(f32) };
    q.fill2 = q.fill;
    q.params[3] = 1;
    if (rnd.uintLessThan(u32, 5) == 0) {
        q.kind = @backingInt(raster.Kind.shadow);
        q.params[2] = 4;
    } else {
        q.border = @splat(@floatFromInt(rnd.uintLessThan(u32, 3)));
        q.border_color = .{ 0, 0, 0, 0.7 };
    }
    return q;
}
