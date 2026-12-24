//! The CPU renderer. It draws a scene to an RGBA image with the math of
//! renderer.zig. It clears the image, then draws each quad in order with
//! "source over" on 8-bit sRGB values: out = src * a + dst * (1 - a),
//! rounded to the nearest integer. The target is opaque, unless the clear
//! color has an alpha under 1 (a popup surface): then the image has
//! premultiplied alpha, and each blend also sets the alpha byte to
//! a + dst * (1 - a). A pixel outside
//! the clip of a quad gets no color. A scene with nodes (`Scene.nodes`) is
//! flattened first: each quad moves by the translation of its node. A pixel in the solid core of a box
//! (farther from each edge than the largest radius and border) skips the
//! distance math.
//!
//! A quad of a node with a map (`scene.Xform`, CSS `transform`) is in a
//! layer: each run of quads of one layer draws to a scratch image with
//! premultiplied alpha, at the place of the quads before the map. Each
//! pixel of the target in the clip of the layer then takes the point
//! under the inverse map, samples the scratch image there with a
//! bilinear filter, and blends it "source over" (`drawLayer`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const scene_mod = @import("../scene.zig");
const raster = @import("raster");
const Scene = scene_mod.Scene;
pub const Image = @import("renderer.zig").Image;
const Atlas = @import("../text/atlas.zig").Atlas;

/// Draws the scene. `atlas` is the glyph atlas, or null for a scene
/// with no glyphs. The pixel loops are in the module raster
/// (render/raster/raster.zig).
pub fn render(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image) void {
    if (scene.hasNodes()) {
        // The loops read a flat list: apply the nodes first.
        const gpa = std.heap.page_allocator;
        var scratch: scene_mod.Scene.Flat = .{};
        defer scratch.deinit(gpa);
        const flat = scene.flattened(gpa, &scratch) catch return;
        if (flat.hasXforms()) {
            missed(.transform);
            return renderLayers(&flat, atlas_ptr, out);
        }
        return renderBoxed(&flat, atlas_ptr, out);
    }
    renderBoxed(scene, atlas_ptr, out);
}

/// The fewest quads of a scene that `renderBoxed` takes the boxes of.
const min_boxed = 64;

/// `renderFull` with the box of each quad. With no box, the raster cuts a
/// quad only by its clip: a glyph of a canvas goes to each tile of the
/// canvas. With no memory for the boxes, it draws with none.
fn renderBoxed(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image) void {
    const quads = scene.quads.items;
    const max = std.math.maxInt(i16);
    if (quads.len < min_boxed or out.width > max or out.height > max) return renderFull(scene, &.{}, atlas_ptr, out);
    const gpa = std.heap.page_allocator;
    const boxes = gpa.alloc(raster.Box, quads.len) catch return renderFull(scene, &.{}, atlas_ptr, out);
    defer gpa.free(boxes);
    for (quads, boxes) |*q, *b| b.* = raster.boxOf(q, out.width, out.height);
    // A large image draws in bands on several threads, as a window does
    // (cpuframe.zig). A GPU device takes the whole image.
    const threads = if (gpu.device == null and @as(usize, out.width) * out.height >= band_pixels) cpuThreads() else 1;
    if (threads <= 1) return renderFull(scene, boxes, atlas_ptr, out);
    renderBands(scene, boxes, atlas_ptr, out, .{ 0, 0, @intCast(out.width), @intCast(out.height) }, threads);
}

fn layerOf(scene: *const Scene, q: *const raster.Quad) u16 {
    return if (scene.xformOf(q.node)) |x| x.layer else 0;
}

/// Draws a scene with layers (`drawLayer`): the runs of quads with no
/// layer as `renderRegionFrom` draws them, and each run of a layer
/// through its map, in the order of the list.
pub fn renderLayers(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image) void {
    var exts: [max_exts]raster.Ext = undefined;
    const pages = pagesOf(scene, atlas_ptr, &exts);
    const full: raster.Rect = .{ 0, 0, @intCast(out.width), @intCast(out.height) };
    const quads = scene.quads.items;
    raster.renderRegionFrom(&.{}, scene.clear, true, pages, out.*, full);
    var i: usize = 0;
    while (i < quads.len) {
        const layer = layerOf(scene, &quads[i]);
        var j = i + 1;
        while (j < quads.len and layerOf(scene, &quads[j]) == layer) j += 1;
        if (layer == 0) {
            raster.renderRegionFrom(quads[i..j], scene.clear, false, pages, out.*, full);
        } else drawRun(quads[i..j], scene.xformOf(quads[i].node).?, scene.clear[3] < 1, pages, out);
        i = j;
    }
}

/// Draws a run of the quads of one layer through its map X: each quad
/// with `raster.drawMapped`, which maps the quad and not its pixels. A
/// run with a ramp or a mesh, which have no point form, goes through a
/// picture of the run (`drawLayer`).
fn drawRun(quads: []const raster.Quad, x: scene_mod.Xform, alpha: bool, pages: raster.Pages, out: *Image) void {
    for (quads) |*q| {
        if (!raster.mappedKind(q.kind)) return drawLayer(quads, x, alpha, pages, out, .{ 0, 0 }, null);
    }
    const inv = scene_mod.Xform.invert(x.m) orelse return;
    for (quads) |*q| {
        if (alpha) raster.drawMapped(true, q, x.m, inv, x.clip, pages, out.*) else raster.drawMapped(false, q, x.m, inv, x.clip, pages, out.*);
    }
}

/// The pixels that the quads can change, cut to the image: x0, y0, x1, y1.
fn layerBounds(quads: []const raster.Quad, w: u32, h: u32) ?raster.Rect {
    var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
    var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
    for (quads) |*q| {
        const pad: f32 = switch (q.kind) {
            @backingInt(raster.Kind.shadow) => @max(q.params[2], 1) + 1,
            else => 1,
        };
        const x0 = @max(q.rect[0] - pad, q.clip[0]);
        const y0 = @max(q.rect[1] - pad, q.clip[1]);
        const x1 = @min(q.rect[0] + q.rect[2] + pad, q.clip[0] + q.clip[2]);
        const y1 = @min(q.rect[1] + q.rect[3] + pad, q.clip[1] + q.clip[3]);
        if (x1 <= x0 or y1 <= y0) continue;
        lo = .{ @min(lo[0], x0), @min(lo[1], y0) };
        hi = .{ @max(hi[0], x1), @max(hi[1], y1) };
    }
    if (hi[0] <= lo[0]) return null;
    const r: raster.Rect = .{
        std.math.clamp(raster.pxFloor(lo[0]), 0, @as(i32, @intCast(w))),
        std.math.clamp(raster.pxFloor(lo[1]), 0, @as(i32, @intCast(h))),
        std.math.clamp(raster.pxCeil(hi[0]), 0, @as(i32, @intCast(w))),
        std.math.clamp(raster.pxCeil(hi[1]), 0, @as(i32, @intCast(h))),
    };
    if (r[2] <= r[0] or r[3] <= r[1]) return null;
    return r;
}

/// The box of the target that the map X of the quads covers, in the
/// clip of the layer and in a scene of W by H: x0, y0, x1, y1, or null.
pub fn layerBox(quads: []const raster.Quad, x: scene_mod.Xform, w: u32, h: u32) ?raster.Rect {
    const b = layerBounds(quads, w, h) orelse return null;
    const r = mappedBox(b, x, w, h);
    return if (r[2] <= r[0] or r[3] <= r[1]) null else r;
}

fn mappedBox(b: raster.Rect, x: scene_mod.Xform, w: u32, h: u32) raster.Rect {
    var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
    var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
    for ([4][2]i32{ .{ b[0], b[1] }, .{ b[2], b[1] }, .{ b[2], b[3] }, .{ b[0], b[3] } }) |c| {
        const p = scene_mod.Xform.apply(x.m, @floatFromInt(c[0]), @floatFromInt(c[1]));
        lo = .{ @min(lo[0], p[0]), @min(lo[1], p[1]) };
        hi = .{ @max(hi[0], p[0]), @max(hi[1], p[1]) };
    }
    const cl = x.clip;
    return .{
        @max(@max(raster.pxFloor(lo[0]), raster.pxFloor(cl[0])), 0),
        @max(@max(raster.pxFloor(lo[1]), raster.pxFloor(cl[1])), 0),
        @min(@min(raster.pxCeil(hi[0]), raster.pxCeil(cl[0] + cl[2])), @as(i32, @intCast(w))),
        @min(@min(raster.pxCeil(hi[1]), raster.pxCeil(cl[1] + cl[3])), @as(i32, @intCast(h))),
    };
}

/// Draws a run of the quads of one layer of SCENE through the map X into
/// OUT, whose pixel (0, 0) is the pixel ORIGIN of the scene; with ALPHA,
/// OUT has premultiplied alpha. For `layers.zig`.
pub fn drawLayerOf(scene: *const Scene, atlas_ptr: ?*const anyopaque, quads: []const raster.Quad, x: scene_mod.Xform, out: *Image, origin: [2]i32, alpha: bool) void {
    var exts: [max_exts]raster.Ext = undefined;
    const pages = pagesOf(scene, atlas_ptr, &exts);
    drawLayer(quads, x, alpha, pages, out, origin, .{ scene.width, scene.height });
}

/// Draws one run of the quads of a layer through its map X (see the top
/// of the file) into OUT, whose pixel (0, 0) is the pixel ORIGIN of the
/// scene. SIZE is the size of the scene, or null for that of OUT. The
/// scratch image has the size of the scene, and only the bounds of the
/// quads are drawn and read.
fn drawLayer(quads: []const raster.Quad, x: scene_mod.Xform, alpha: bool, pages: raster.Pages, out: *Image, origin: [2]i32, size: ?[2]u32) void {
    const inv = scene_mod.Xform.invert(x.m) orelse return;
    const sw, const sh = size orelse .{ out.width, out.height };
    const b = layerBounds(quads, sw, sh) orelse return;
    const gpa = std.heap.page_allocator;
    const pixels = gpa.alloc(u8, @as(usize, sw) * sh * 4) catch return;
    defer gpa.free(pixels);
    const tmp: Image = .{ .width = sw, .height = sh, .pixels = pixels };
    raster.renderRegionFrom(quads, .{ 0, 0, 0, 0 }, false, pages, tmp, b);
    // The box of the scene that the map of the bounds covers, in the
    // clip of the layer and in OUT.
    const mb = mappedBox(b, x, sw, sh);
    const tx0 = @max(mb[0], origin[0]);
    const ty0 = @max(mb[1], origin[1]);
    const tx1 = @min(mb[2], origin[0] + @as(i32, @intCast(out.width)));
    const ty1 = @min(mb[3], origin[1] + @as(i32, @intCast(out.height)));
    var y = ty0;
    while (y < ty1) : (y += 1) {
        var px = tx0;
        while (px < tx1) : (px += 1) {
            const p = scene_mod.Xform.apply(inv, @as(f32, @floatFromInt(px)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5);
            const s = sampleLayer(tmp, b, p[0] - 0.5, p[1] - 0.5);
            if (s[3] <= 0) continue;
            const o = out.pixels[(@as(usize, @intCast(y - origin[1])) * out.width + @as(usize, @intCast(px - origin[0]))) * 4 ..][0..4];
            const k = 1 - s[3] / 255;
            for (0..3) |c| o[c] = raster.byte(s[c] + @as(f32, @floatFromInt(o[c])) * k);
            if (alpha) o[3] = raster.byte(s[3] + @as(f32, @floatFromInt(o[3])) * k);
        }
    }
}

/// The premultiplied color of the scratch image at (fx, fy) in texel
/// units, with a bilinear filter; texels outside the bounds B are clear.
fn sampleLayer(img: Image, b: raster.Rect, fx: f32, fy: f32) [4]f32 {
    const x0f = @floor(fx);
    const y0f = @floor(fy);
    const ax = fx - x0f;
    const ay = fy - y0f;
    const x0: i32 = @intFromFloat(std.math.clamp(x0f, -2, 1 << 24));
    const y0: i32 = @intFromFloat(std.math.clamp(y0f, -2, 1 << 24));
    var acc: [4]f32 = .{ 0, 0, 0, 0 };
    inline for (.{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 }, .{ 1, 1 } }) |d| {
        const tx = x0 + d[0];
        const ty = y0 + d[1];
        if (tx >= b[0] and tx < b[2] and ty >= b[1] and ty < b[3]) {
            const wgt = (if (d[0] == 1) ax else 1 - ax) * (if (d[1] == 1) ay else 1 - ay);
            const t = img.pixels[(@as(usize, @intCast(ty)) * img.width + @as(usize, @intCast(tx))) * 4 ..][0..4];
            for (0..4) |c| acc[c] += @as(f32, @floatFromInt(t[c])) * wgt;
        }
    }
    return acc;
}

/// Draws the whole image: with a GPU device, the device draws the clear
/// and the opaque boxes at the start of the scene, and the CPU the rest.
fn renderFull(scene: *const Scene, boxes: []const raster.Box, atlas_ptr: ?*const anyopaque, out: *Image) void {
    const full: raster.Rect = .{ 0, 0, @intCast(out.width), @intCast(out.height) };
    if (gpu.claim()) |d| {
        defer gpu.release();
        if (splitFrame(scene, boxes, atlas_ptr, out, d)) return;
        if (raster_lib or scene.clear[3] < 1) return drawQuads(scene, boxes, atlas_ptr, out, full, 0, true);
        const p = gpu.prefix(scene.quads.items, out.width, out.height, &gpu_fills);
        // The GPU path costs the cache work of the whole image. The CPU
        // fills the largest box cheaply (the occluder of the raster), so
        // the GPU pays only when the other boxes cover a quarter of the
        // image or more.
        if (!gpu.worth(gpu_fills[0..p.fills], out.width, out.height)) return drawQuads(scene, boxes, atlas_ptr, out, full, 0, true);
        const cl = scene.clear;
        const clear = [4]u8{ raster.byte(cl[0] * 255), raster.byte(cl[1] * 255), raster.byte(cl[2] * 255), 255 };
        gpu.frames += 1;
        if (d.vtable.fill(d.ptr, out.*, clear, gpu_fills[0..p.fills])) {
            gpu.fills_drawn += p.fills;
            return drawQuads(scene, boxes, atlas_ptr, out, full, p.quads, false);
        }
    }
    drawQuads(scene, boxes, atlas_ptr, out, full, 0, true);
}

const gpu = @import("gpu/device.zig");
const Kept = @import("gpu/kept.zig").Kept;
const cores = @import("cores.zig");
const lowering = raster.lowering;

/// The memory of the masks and the textures of the primitives of the
/// GPU in one frame, made at the first frame of the GPU.
var gpu_arena: ?[]align(64) u8 = null;
const gpu_arena_size = 8 << 20;
/// The masks of the boxes and the shadows that stay from frame to frame,
/// made with the arena.
var gpu_kept: ?*Kept = null;
const gpu_kept_size = 4 << 20;
var gpu_prims: [1024]raster.prim.Prim = undefined;
var gpu_tiles: [1024]u16 = undefined;
/// The share of the rows of tiles that the GPU draws, in 1/32. The split
/// moves each frame toward the share where the GPU and the cores end at
/// one time.
pub var gpu_share: u32 = 8;
/// The last frame of the split: the time of the cores, and the wait for
/// the GPU after them, in microseconds.
pub var split_cpu_us: i64 = 0;
pub var split_wait_us: i64 = 0;

/// Draws the whole image with the GPU and the cores at one time: the GPU
/// draws the rows of tiles at the bottom (the integer raster spec, from
/// the same primitives as the CPU), and the cores the rows above them.
/// False when the device has no tiles or the frame does not fit: the
/// caller then draws it another way.
/// The count of the frames that `splitFrame` gave back to the CPU, for
/// each reason: no tile job, a clear color that is not opaque, no arena,
/// too many tiles, a quad that does not lower, too many primitives, and a
/// tile job that did not start.
pub var split_miss: [7]u32 = @splat(0);

fn miss(k: usize) bool {
    split_miss[k] +%= 1;
    return false;
}

/// Why a frame stayed on the CPU though the program has a GPU device.
/// The first seven are the counts of `split_miss`, with names. The last
/// three had no count: such a frame looked like one that nobody refused.
pub const Miss = enum(u8) {
    /// The device has no tile job.
    no_tiles,
    /// The clear color is not opaque.
    clear,
    /// No memory for the masks and the textures of a frame.
    memory,
    /// More tiles than a job takes.
    tiles,
    /// A quad that has no primitive.
    quad,
    /// More primitives than a job takes.
    primitives,
    /// The device did not start the job.
    refused,
    /// A quad of the scene has a transform (`cpu.renderLayers`).
    transform,
    /// Another thread draws with the device.
    busy,
    /// The job started and did not end well.
    failed,
};

const miss_first_new = @backingInt(Miss.transform);
/// The counts of the reasons from `Miss.transform` on.
var miss_more: [std.enums.values(Miss).len - miss_first_new]u32 = @splat(0);

/// Counts a frame that the GPU did not draw for the reason WHY. With no
/// device it counts nothing: then no frame could go there.
pub fn missed(why: Miss) void {
    if (gpu.device == null) return;
    const k = @backingInt(why);
    if (k < miss_first_new) split_miss[k] +%= 1 else miss_more[k - miss_first_new] +%= 1;
}

/// The count of the frames that stayed on the CPU for the reason WHY.
pub fn missCount(why: Miss) u32 {
    const k = @backingInt(why);
    return if (k < miss_first_new) split_miss[k] else miss_more[k - miss_first_new];
}

/// The text "NAME COUNT NAME COUNT ...", a dict of Tcl, of each reason.
pub fn missText(out: []u8) []const u8 {
    var w = std.Io.Writer.fixed(out);
    for (std.enums.values(Miss), 0..) |why, k| {
        w.print("{s}{s} {d}", .{ if (k == 0) "" else " ", @tagName(why), missCount(why) }) catch break;
    }
    return w.buffered();
}

test "each reason for a frame with no GPU has a name and a count" {
    const fake: gpu.Device.VTable = .{ .name = "fake", .fill = struct {
        fn f(_: ?*anyopaque, _: Image, _: [4]u8, _: []const gpu.Fill) bool {
            return false;
        }
    }.f };
    const before_device = gpu.device;
    defer gpu.device = before_device;
    // With no device no frame could go to a GPU: nothing counts.
    gpu.device = null;
    const t0 = missCount(.transform);
    missed(.transform);
    try std.testing.expectEqual(t0, missCount(.transform));
    gpu.device = .{ .vtable = &fake };
    missed(.transform);
    missed(.transform);
    missed(.failed);
    try std.testing.expectEqual(t0 + 2, missCount(.transform));
    // The old list keeps its places: the sixth is "too many primitives".
    const p0 = split_miss[5];
    missed(.primitives);
    try std.testing.expectEqual(p0 + 1, split_miss[5]);
    try std.testing.expectEqual(p0 + 1, missCount(.primitives));
    var buf: [256]u8 = undefined;
    const text = missText(&buf);
    try std.testing.expect(std.mem.startsWith(u8, text, "no_tiles "));
    try std.testing.expect(std.mem.indexOf(u8, text, " transform ") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, " busy ") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, " failed ") != null);
}

/// The kept masks for a new frame, or null with no memory for them.
fn keptFrame() ?*Kept {
    if (gpu_kept == null) {
        const gpa = std.heap.page_allocator;
        const mem = gpa.alignedAlloc(u8, .@"64", gpu_kept_size) catch return null;
        const k = gpa.create(Kept) catch {
            gpa.free(mem);
            return null;
        };
        k.init(mem);
        gpu_kept = k;
    }
    gpu_kept.?.frame();
    return gpu_kept;
}

/// Adds the primitives of Q to those of the frame: N of them in
/// `gpu_prims`, and USED bytes of ARENA. False with the reason counted
/// when it does not lower, or there are more than MAX.
fn lowerQuad(kept: ?*Kept, q: *const scene_mod.Quad, pages: raster.Pages, out: Image, arena: []align(64) u8, used: *usize, n: *usize, max: usize) bool {
    var o: lowering.Out = .{ .mem = arena[used.*..] };
    const list = (if (kept) |k| k.lower(q, pages, out) else null) orelse blk: {
        if (!lowering.lower(q, pages, out, &o)) return miss(4);
        used.* += std.mem.alignForward(usize, o.used, 64);
        break :blk o.slice();
    };
    if (n.* + list.len > max) return miss(5);
    @memcpy(gpu_prims[n.*..][0..list.len], list);
    n.* += list.len;
    return true;
}

fn splitFrame(scene: *const Scene, boxes: []const raster.Box, atlas_ptr: ?*const anyopaque, out: *Image, d: gpu.Device) bool {
    const tiles_fn = d.vtable.tiles orelse return miss(0);
    const wait_fn = d.vtable.wait orelse return miss(0);
    if (raster_lib or scene.clear[3] < 1) return miss(1);
    const arena = gpu_arena orelse blk: {
        const m = std.heap.page_allocator.alignedAlloc(u8, .@"64", gpu_arena_size) catch return miss(2);
        gpu_arena = m;
        break :blk m;
    };
    var exts: [max_exts]raster.Ext = undefined;
    const pages = pagesOf(scene, atlas_ptr, &exts);
    const side = raster.tile_side;
    const wt: u32 = (out.width + side - 1) / side;
    const ht: u32 = (out.height + side - 1) / side;
    const g: u32 = std.math.clamp(ht * gpu_share / 32, 1, ht);
    const split_y: i32 = @intCast((ht - g) * side);
    if (wt * g > gpu_tiles.len) return miss(3);
    const fy0: f32 = @floatFromInt(split_y);
    const fh: f32 = @floatFromInt(out.height);
    // The quads cut to the rows of the GPU, lowered.
    const max = @min(gpu_prims.len, d.vtable.max_prims);
    var n: usize = 0;
    var used: usize = 0;
    const kept = keptFrame();
    for (scene.quads.items) |*q| {
        const y0 = @max(q.clip[1], fy0);
        const y1 = @min(q.clip[1] + q.clip[3], fh);
        if (!(y1 > y0) or !(q.clip[2] > 0)) continue;
        var cut = q.*;
        cut.clip[1] = y0;
        cut.clip[3] = y1 - y0;
        if (!lowerQuad(kept, &cut, pages, out.*, arena, &used, &n, max)) return false;
    }
    var k: usize = 0;
    for (ht - g..ht) |ty| for (0..wt) |tx| {
        gpu_tiles[k] = @intCast(ty * wt + tx);
        k += 1;
    };
    const cl = scene.clear;
    const clear = [4]u8{ raster.byte(cl[0] * 255), raster.byte(cl[1] * 255), raster.byte(cl[2] * 255), 255 };
    if (!tiles_fn(d.ptr, out.*, clear, gpu_prims[0..n], gpu_tiles[0..k], false)) return miss(6);
    gpu.frames += 1;
    const now = cores.now_us;
    const t0 = if (now) |f| f() else 0;
    if (split_y > 0) drawQuads(scene, boxes, atlas_ptr, out, .{ 0, 0, @intCast(out.width), split_y }, 0, true);
    const t1 = if (now) |f| f() else 0;
    const ok = wait_fn(d.ptr);
    const t2 = if (now) |f| f() else 0;
    if (!ok) {
        missed(.failed);
        drawQuads(scene, boxes, atlas_ptr, out, .{ 0, split_y, @intCast(out.width), @intCast(out.height) }, 0, true);
    }
    split_cpu_us = t1 - t0;
    split_wait_us = t2 - t1;
    // A wait of more than 1 ms: the GPU has too much; none: too little.
    if (now != null) {
        if (split_wait_us > 1000 and gpu_share > 1) gpu_share -= 1;
        if (split_wait_us < 200 and gpu_share < 32) gpu_share += 1;
    }
    return true;
}

/// Draws the areas RECTS of a frame on the GPU: each tile of 64 by 64
/// pixels that an area touches is one tile of a job of the device, with
/// the primitives of each quad that reaches such a tile. A tile of the
/// device draws all of its pixels from the whole scene, so the pixels
/// outside the areas get the values they had. Gives false when the
/// frame stays on the CPU: no device with tiles, a clear with alpha, or
/// too many tiles or primitives.
/// The kinds of primitive (a bit for each `prim.Kind`) that a frame may
/// send to the GPU; `tclos::gpu kinds` sets it.
pub var gpu_kinds: u32 = 0xffff_ffff;

pub fn gpuAreas(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image, rects: []const raster.Rect) bool {
    if (raster_lib or rects.len == 0) return false;
    const d = gpu.claim() orelse {
        missed(.busy);
        return false;
    };
    defer gpu.release();
    const tiles_fn = d.vtable.tiles orelse return miss(0);
    const wait_fn = d.vtable.wait orelse return miss(0);
    if (scene.clear[3] < 1) return miss(1);
    const arena = gpu_arena orelse blk: {
        const m = std.heap.page_allocator.alignedAlloc(u8, .@"64", gpu_arena_size) catch return miss(2);
        gpu_arena = m;
        break :blk m;
    };
    const side: i32 = @intCast(raster.tile_side);
    const wt: u32 = (out.width + raster.tile_side - 1) / raster.tile_side;
    const ht: u32 = (out.height + raster.tile_side - 1) / raster.tile_side;
    if (wt * ht > gpu_marks.len) return miss(3);
    // The tiles of the areas, each one time.
    @memset(gpu_marks[0 .. wt * ht], false);
    var k: usize = 0;
    for (rects) |r| {
        if (!(r[2] > r[0] and r[3] > r[1])) continue;
        const tx0: u32 = @intCast(@divFloor(@max(r[0], 0), side));
        const ty0: u32 = @intCast(@divFloor(@max(r[1], 0), side));
        const tx1: u32 = @min(wt, @as(u32, @intCast(@divFloor(r[2] - 1, side))) + 1);
        const ty1: u32 = @min(ht, @as(u32, @intCast(@divFloor(r[3] - 1, side))) + 1);
        for (ty0..ty1) |ty| for (tx0..tx1) |tx| {
            const i = ty * wt + tx;
            if (gpu_marks[i]) continue;
            gpu_marks[i] = true;
            if (k == gpu_tiles.len) return miss(3);
            gpu_tiles[k] = @intCast(i);
            k += 1;
        };
    }
    if (k == 0) return false;
    // The quads that reach a marked tile, lowered in order.
    var exts: [max_exts]raster.Ext = undefined;
    const pages = pagesOf(scene, atlas_ptr, &exts);
    const fw: f32 = @floatFromInt(out.width);
    const fh: f32 = @floatFromInt(out.height);
    const fs: f32 = @floatFromInt(side);
    const max = @min(gpu_prims.len, d.vtable.max_prims);
    var n: usize = 0;
    var used: usize = 0;
    const kept = keptFrame();
    for (scene.quads.items) |*q| {
        const x0 = @max(@max(q.clip[0], q.rect[0]), 0);
        const y0 = @max(@max(q.clip[1], q.rect[1]), 0);
        const x1 = @min(@min(q.clip[0] + q.clip[2], q.rect[0] + q.rect[2]), fw);
        const y1 = @min(@min(q.clip[1] + q.clip[3], q.rect[1] + q.rect[3]), fh);
        if (!(x1 > x0 and y1 > y0) and q.kind != @backingInt(scene_mod.Kind.mesh)) continue;
        if (q.kind != @backingInt(scene_mod.Kind.mesh)) {
            const a0: u32 = @intFromFloat(@floor(x0 / fs));
            const b0: u32 = @intFromFloat(@floor(y0 / fs));
            const a1: u32 = @min(wt, @as(u32, @intFromFloat(@ceil(x1 / fs))));
            const b1: u32 = @min(ht, @as(u32, @intFromFloat(@ceil(y1 / fs))));
            var hit = false;
            outer: for (b0..b1) |ty| for (a0..a1) |tx| if (gpu_marks[ty * wt + tx]) {
                hit = true;
                break :outer;
            };
            if (!hit) continue;
        }
        if (!lowerQuad(kept, q, pages, out.*, arena, &used, &n, max)) return false;
    }
    const cl = scene.clear;
    const clear = [4]u8{ raster.byte(cl[0] * 255), raster.byte(cl[1] * 255), raster.byte(cl[2] * 255), 255 };
    // A frame with a kind of primitive that `gpu_kinds` leaves out draws
    // on the CPU: a test on the board finds the kind of a job that does
    // not end.
    for (gpu_prims[0..n]) |p| if (gpu_kinds & (@as(u32, 1) << @intCast(@backingInt(p.kind))) == 0) return miss(6);
    if (!tiles_fn(d.ptr, out.*, clear, gpu_prims[0..n], gpu_tiles[0..k], false)) return miss(6);
    gpu.frames += 1;
    if (wait_fn(d.ptr)) return true;
    // The device failed: the CPU draws the areas.
    missed(.failed);
    return false;
}

/// The tiles of `gpuAreas`, marked once each.
var gpu_marks: [4096]bool = undefined;

/// One band of the rows of a region, for a core of `cores.run`.
const Band = struct {
    quads: []const scene_mod.Quad,
    boxes: []const raster.Box,
    clear: [4]f32,
    cleared: bool,
    pages: raster.Pages,
    out: Image,
    region: raster.Rect,
    /// The rows and the columns of the grid of tiles. A tile, not a band
    /// of the full width, lets the occluder of the raster find a box that
    /// covers it: in a slide of two views, most tiles are inside one.
    count: u32,
    cols: u32 = 1,

    fn draw(ctx: *anyopaque, i: u32) void {
        const b: *const Band = @ptrCast(@alignCast(ctx));
        const r = b.region;
        const row = i / b.cols;
        const col = i % b.cols;
        const h: i64 = r[3] - r[1];
        const w: i64 = r[2] - r[0];
        const y0: i32 = @intCast(r[1] + @divTrunc(h * row, b.count));
        const y1: i32 = @intCast(r[1] + @divTrunc(h * (row + 1), b.count));
        const x0: i32 = @intCast(r[0] + @divTrunc(w * col, b.cols));
        const x1: i32 = @intCast(r[0] + @divTrunc(w * (col + 1), b.cols));
        raster.renderRegionBoxes(b.quads, b.boxes, b.clear, b.cleared, b.pages, b.out, .{ x0, y0, x1, y1 });
    }
};
var gpu_fills: [gpu.max_fills]gpu.Fill = undefined;

/// Draws the pixels of REGION (x0, y0, x1, y1) of the scene. The other
/// pixels keep their values.
pub fn renderRegion(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image, region: raster.Rect) void {
    drawQuads(scene, &.{}, atlas_ptr, out, region, 0, true);
}

/// The pages that the quads of SCENE read. EXTS holds the external images.
fn pagesOf(scene: *const Scene, atlas_ptr: ?*const anyopaque, exts: *[max_exts]raster.Ext) raster.Pages {
    const atlas: ?*const Atlas = if (atlas_ptr) |p| @ptrCast(@alignCast(p)) else null;
    var pages: raster.Pages = if (atlas) |a| .{ .glyphs = a.page(), .images = a.imagePage(), .size = Atlas.page_size } else .{};
    pages.mesh_pts = scene.mesh_pts.items;
    pages.mesh_idx = scene.mesh_idx.items;
    // The external images of the atlas (`text/external.zig`), for the quads
    if (atlas) |a| {
        // The copies of a render side, or the pixels that the owners gave on
        // the UI side, for a draw of the UI thread such as `ztk::snapshot`.
        var n: usize = 0;
        for (a.ext.images.items) |im| if (n < max_exts) {
            exts[n] = .{ .id = im.id, .w = im.w, .h = im.h, .pixels = im.pixels.ptr };
            n += 1;
        };
        for (a.ext.live.items) |im| if (n < max_exts) {
            exts[n] = .{ .id = im.id, .w = im.w, .h = im.h, .pixels = im.pixels.ptr };
            n += 1;
        };
        pages.exts = exts[0..n];
    }
    return pages;
}

/// The tiles of the areas of a frame, for the cores of `cores.run`.
const Tiles = struct {
    const most = 512;
    const width = 160;
    const height = 32;

    quads: []const scene_mod.Quad,
    boxes: []const raster.Box,
    clear: [4]f32,
    pages: raster.Pages,
    out: Image,
    list: [most]raster.Rect = undefined,
    n: u32 = 0,

    /// Adds the tiles of R, and keeps a place for each of the LEFT areas
    /// that follow.
    fn add(t: *Tiles, r: raster.Rect, left: usize) void {
        var rows: i32 = @max(1, @divTrunc(r[3] - r[1], height));
        var cols: i32 = @max(1, @divTrunc(r[2] - r[0], width));
        if (t.n + @as(usize, @intCast(rows * cols)) + left > most) {
            rows = 1;
            cols = 1;
        }
        var row: i32 = 0;
        while (row < rows) : (row += 1) {
            var col: i32 = 0;
            while (col < cols) : (col += 1) {
                t.list[t.n] = .{
                    r[0] + @divTrunc((r[2] - r[0]) * col, cols),
                    r[1] + @divTrunc((r[3] - r[1]) * row, rows),
                    r[0] + @divTrunc((r[2] - r[0]) * (col + 1), cols),
                    r[1] + @divTrunc((r[3] - r[1]) * (row + 1), rows),
                };
                t.n += 1;
            }
        }
    }

    fn draw(ctx: *anyopaque, i: u32) void {
        const t: *const Tiles = @ptrCast(@alignCast(ctx));
        raster.renderRegionBoxes(t.quads, t.boxes, t.clear, true, t.pages, t.out, t.list[i]);
    }
};

/// Draws all areas of a frame as one job of the cores, so that a core
/// that ends one small area takes the next one. AREAS have no common
/// pixel (`Damage.parts`). Gives false when the platform has no cores for
/// it: the caller then draws each area alone.
pub fn renderAreas(scene: *const Scene, boxes: []const raster.Box, atlas_ptr: ?*const anyopaque, out: *Image, areas: []const raster.Rect) bool {
    if (raster_lib) return false;
    const run = cores.run orelse return false;
    if (areas.len > Tiles.most) return false;
    var exts: [max_exts]raster.Ext = undefined;
    var t: Tiles = .{ .quads = scene.quads.items, .boxes = boxes, .clear = scene.clear, .pages = pagesOf(scene, atlas_ptr, &exts), .out = out.* };
    for (areas, 0..) |r, i| t.add(r, areas.len - i - 1);
    run(&t, Tiles.draw, t.n);
    return true;
}

/// Draws the quads of the scene from index FIRST into REGION, after the
/// clear when `cleared`.
fn drawQuads(scene: *const Scene, all_boxes: []const raster.Box, atlas_ptr: ?*const anyopaque, out: *Image, region: raster.Rect, first: usize, cleared: bool) void {
    var exts: [max_exts]raster.Ext = undefined;
    const pages = pagesOf(scene, atlas_ptr, &exts);
    if (raster_lib) {
        const q = scene.quads.items;
        std.debug.assert(first == 0 and cleared);
        ztk_raster_render(q.ptr, q.len, &scene.clear, pages.glyphs.ptr, pages.glyphs.len, pages.images.ptr, pages.images.len, pages.size, pages.mesh_pts.ptr, pages.mesh_pts.len, pages.mesh_idx.ptr, pages.mesh_idx.len, pages.exts.ptr, pages.exts.len, out.pixels.ptr, out.width, out.height, &region);
    } else {
        const quads = scene.quads.items[first..];
        const boxes = if (all_boxes.len > 0) all_boxes[first..] else all_boxes;
        const h = region[3] - region[1];
        if (cores.run) |run| if (cores.bands > 1 and h >= 32) {
            // Columns of at least 128 pixels, at most 4.
            const cols: u32 = @intCast(std.math.clamp(@divTrunc(region[2] - region[0], 128), 1, 4));
            var job: Band = .{ .quads = quads, .boxes = boxes, .clear = scene.clear, .cleared = cleared, .pages = pages, .out = out.*, .region = region, .count = cores.bands, .cols = cols };
            return run(&job, Band.draw, cores.bands * cols);
        };
        raster.renderRegionBoxes(quads, boxes, scene.clear, cleared, pages, out.*, region);
    }
}

/// The most external images of one draw.
const max_exts = 32;

/// The most threads of `renderBands`.
pub const max_bands = 8;

/// The least count of pixels of a draw or a copy in bands on several threads.
pub const band_pixels = 256 * 1024;

/// The count of threads of a large CPU draw: the count of CPUs, at most `max_bands`.
pub fn cpuThreads() u32 {
    if (comptime @import("builtin").single_threaded) return 1;
    const n = std.Thread.getCpuCount() catch 1;
    return @intCast(@min(n, max_bands));
}

/// As `renderRegion`, with the rows of REGION split into bands, one
/// thread for each band. A band has at least 64 rows, and the caller's
/// thread draws the first band. A thread that does not start leaves its
/// band to the caller's thread. Each pixel gets the value of a draw on
/// one thread. BOXES has the box of each quad of the scene
/// (`raster.boxOf`), or is empty.
pub fn renderBands(scene: *const Scene, boxes: []const raster.Box, atlas_ptr: ?*const anyopaque, out: *Image, region: raster.Rect, threads: u32) void {
    // A build with no threads (the Pi with no OS) draws the bands on the
    // cores of `cores.run`, and a whole image with the GPU device.
    if (comptime @import("builtin").single_threaded) {
        if (region[0] == 0 and region[1] == 0 and region[2] == out.width and region[3] == out.height) return renderFull(scene, boxes, atlas_ptr, out);
        return drawQuads(scene, boxes, atlas_ptr, out, region, 0, true);
    }
    const rows: u32 = @intCast(@max(region[3] - region[1], 0));
    const n: u32 = @max(1, @min(@min(threads, max_bands), rows / 64));
    if (n <= 1) return drawQuads(scene, boxes, atlas_ptr, out, region, 0, true);
    var handles: [max_bands]?std.Thread = @splat(null);
    var bands: [max_bands]raster.Rect = undefined;
    for (0..n) |i| {
        const y0 = region[1] + @as(i32, @intCast(rows * i / n));
        const y1 = region[1] + @as(i32, @intCast(rows * (i + 1) / n));
        bands[i] = .{ region[0], y0, region[2], y1 };
    }
    for (1..n) |i| handles[i] = std.Thread.spawn(.{}, drawQuads, .{ scene, boxes, atlas_ptr, out, bands[i], 0, true }) catch null;
    drawQuads(scene, boxes, atlas_ptr, out, bands[0], 0, true);
    for (1..n) |i| {
        if (handles[i]) |h| h.join() else drawQuads(scene, boxes, atlas_ptr, out, bands[i], 0, true);
    }
}

/// True: the build links the loops as a library of their own
/// (render/raster/export.zig), in another optimize mode.
const raster_lib = @hasDecl(@import("build_options"), "raster_lib") and @import("build_options").raster_lib;

extern fn ztk_raster_render(
    quads: [*]const raster.Quad,
    n: usize,
    clear: *const [4]f32,
    glyphs: [*]const u8,
    glyphs_len: usize,
    images: [*]const u8,
    images_len: usize,
    page_size: usize,
    mesh_pts: [*]const [6]f32,
    mesh_pts_len: usize,
    mesh_idx: [*]const u32,
    mesh_idx_len: usize,
    exts: [*]const raster.Ext,
    exts_len: usize,
    pixels: [*]u8,
    width: u32,
    height: u32,
    region: *const [4]i32,
) void;

test "cpu: the pixel helpers of raster equal those of num" {
    const vals = [_]f64{ 0, 0.5, -0.5, 1.49999, 254.5, 255.5, -3.7, 1e9, -1e9, std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64) };
    for (vals) |v| {
        try std.testing.expectEqual(num.pxCeil(v), raster.pxCeil(v));
        try std.testing.expectEqual(num.pxFloor(v), raster.pxFloor(v));
        const f: f32 = @floatCast(v);
        try std.testing.expectEqual(num.byte(f), raster.byte(f));
    }
}

test "cpu: a region with an opaque box over it equals a draw of each quad" {
    // Random boxes: small ones, large opaque ones with a radius and a
    // border, a gradient, and alpha. The draw with the core of the last
    // large box skipped (raster.occluder) must give the same bytes as
    // the clear and each quad.
    const gpa = std.testing.allocator;
    const w: u32 = 160;
    const h: u32 = 120;
    const wf: f32 = 160;
    const hf: f32 = 120;
    var prng = std.Random.DefaultPrng.init(0x5eed);
    const rnd = prng.random();
    const a = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(a);
    const b = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(b);
    var quads: [24]raster.Quad = undefined;
    var hits: usize = 0;
    for (0..200) |round| {
        for (&quads, 0..) |*q, i| {
            q.* = std.mem.zeroes(raster.Quad);
            const big = i % 6 == 0;
            const x = rnd.float(f32) * @as(f32, if (big) 40 else wf) - 10;
            const y = rnd.float(f32) * @as(f32, if (big) 30 else hf) - 10;
            const qw = if (big) wf - x + rnd.float(f32) * 20 - 10 else rnd.float(f32) * 40;
            const qh = if (big) hf - y + rnd.float(f32) * 20 - 10 else rnd.float(f32) * 40;
            q.rect = .{ x, y, qw, qh };
            q.clip = if (rnd.boolean()) .{ 0, 0, wf, hf } else .{ @floor(rnd.float(f32) * 20), @floor(rnd.float(f32) * 20), wf - 20, hf - 10 };
            const r: f32 = if (rnd.boolean()) rnd.float(f32) * 8 else 0;
            q.radii = .{ r, r * 0.5, r, 0 };
            const bw: f32 = if (rnd.boolean()) @floor(rnd.float(f32) * 3) else 0;
            q.border = .{ bw, bw, bw, bw };
            q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), if (big or rnd.boolean()) 1 else rnd.float(f32) };
            q.fill2 = if (rnd.intRangeLessThan(u8, 0, 5) == 0) .{ 0.2, 0.9, 0.1, 1 } else q.fill;
            q.border_color = .{ 0.9, 0.8, 0.1, 1 };
            q.params = .{ 0, 0, 0, if (rnd.intRangeLessThan(u8, 0, 4) == 0) 0.6 else 1 };
            q.kind = @backingInt(raster.Kind.box);
        }
        const clear: [4]f32 = if (round % 3 == 0) .{ 0.1, 0.1, 0.2, 0.5 } else .{ 0.1, 0.1, 0.2, 1 };
        const region: raster.Rect = .{ rnd.intRangeLessThan(i32, 0, 30), rnd.intRangeLessThan(i32, 0, 30), rnd.intRangeLessThan(i32, 100, @intCast(w + 1)), rnd.intRangeLessThan(i32, 80, @intCast(h + 1)) };
        if (raster.occluder(&quads, .{ .width = w, .height = h, .pixels = a }, region) != null) hits += 1;
        @memset(a, 7);
        @memset(b, 7);
        // With the boxes of the quads in one half of the rounds.
        var boxes: [quads.len]raster.Box = undefined;
        for (&boxes, &quads) |*bx, *q| bx.* = raster.boxOf(q, w, h);
        raster.renderRegionBoxes(&quads, if (round % 2 == 0) &boxes else &.{}, clear, true, .{}, .{ .width = w, .height = h, .pixels = a }, region);
        raster.renderRegionEach(&quads, clear, .{}, .{ .width = w, .height = h, .pixels = b }, region);
        try std.testing.expectEqualSlices(u8, b, a);
    }
    try std.testing.expect(hits > 50);
}

test "cpu: fillPixels sets each pixel as a memset of the 4 bytes" {
    var a: [4 * 37]u8 = undefined;
    var b: [4 * 37]u8 = undefined;
    for ([_]usize{ 0, 1, 7, 8, 9, 16, 37 }) |n| {
        @memset(&a, 3);
        @memset(&b, 3);
        raster.fillPixels(a[4..][0 .. (n -| 1) * 4], .{ 10, 20, 30, 255 });
        @memset(std.mem.bytesAsSlice([4]u8, b[4..][0 .. (n -| 1) * 4]), .{ 10, 20, 30, 255 });
        try std.testing.expectEqualSlices(u8, &b, &a);
    }
}

test "cpu: a gradient box with windows and a photo at its size equal the math of each pixel" {
    const gpa = std.testing.allocator;
    const w: u32 = 83;
    const h: u32 = 41;
    const buf = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(buf);
    const want = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(want);
    // A page of 16 by 16 texels with one translucent row.
    var page: [16 * 16 * 4]u8 = undefined;
    for (&page, 0..) |*c, i| c.* = @truncate(i * 37 + i / 64);
    for (0..16) |i| page[(16 * 3 + i) * 4 + 3] = 255;
    const sets = [_][2]f32{ .{ 1, 1 }, .{ -1, 0.5 }, .{ 0, 1 }, .{ 1, 0 }, .{ 0.3, -0.9 } };
    for (sets, 0..) |dir, n| {
        for ([_]f32{ 1, 0.7 }) |opacity| {
            for ([_][4]f32{ .{ 0, 1, 1, 1 }, .{ 0.2, 0.6, 1, 1 }, .{ 0, 0.4, 0, 1 } }) |win| {
                var q = std.mem.zeroes(raster.Quad);
                q.rect = .{ 3, 2, 70, 36 };
                q.clip = .{ 0, 0, @floatFromInt(w), @floatFromInt(h) };
                q.fill = .{ 0.9, 0.1, 0.3, if (n == 4) 0.8 else 1 };
                q.fill2 = .{ 0.1, 0.8, 0.5, 1 };
                q.params = .{ dir[0], dir[1], 0, opacity };
                q.uv = .{ win[0], win[1], win[2], win[3] };
                const quads = [_]raster.Quad{q};
                const clear: [4]f32 = .{ 0.2, 0.3, 0.4, 1 };
                @memset(buf, 9);
                raster.render(&quads, clear, .{}, .{ .width = w, .height = h, .pixels = buf });
                for (0..h) |y| for (0..w) |x| {
                    const px = @as(f32, @floatFromInt(x)) + 0.5;
                    const py = @as(f32, @floatFromInt(y)) + 0.5;
                    const o = want[(y * w + x) * 4 ..][0..4];
                    const inside = px >= q.rect[0] and px <= q.rect[0] + q.rect[2] and py >= q.rect[1] and py <= q.rect[1] + q.rect[3];
                    const col: [4]f32 = if (inside) raster.boxColor(&q, px, py) else .{ 0, 0, 0, 0 };
                    const a = col[3] * opacity;
                    for (0..3) |i| {
                        const d: f32 = @round(clear[i] * 255);
                        const v = if (a > 0) col[i] * 255 * a + d * (1 - a) else d;
                        o[i] = @intFromFloat(std.math.clamp(@round(v), 0, 255));
                    }
                    o[3] = 255;
                };
                try std.testing.expectEqualSlices(u8, want, buf);
            }
        }
    }
    // A photo at its size: the texel of each pixel, blended with its alpha.
    var q = std.mem.zeroes(raster.Quad);
    q.rect = .{ 5, 4, 12, 9 };
    q.clip = .{ 0, 0, @floatFromInt(w), @floatFromInt(h) };
    q.uv = .{ 2, 1, 12, 9 };
    q.params = .{ 0, 0, 0, 1 };
    q.kind = @backingInt(raster.Kind.image);
    const quads = [_]raster.Quad{q};
    @memset(buf, 40);
    raster.render(&quads, .{ 0, 0, 0, 1 }, .{ .images = &page, .size = 16 }, .{ .width = w, .height = h, .pixels = buf });
    // A region that has no column of the photo draws nothing of it.
    @memset(buf, 40);
    raster.renderRegion(&quads, .{ 0, 0, 0, 1 }, .{ .images = &page, .size = 16 }, .{ .width = w, .height = h, .pixels = buf }, .{ 0, 0, 3, @intCast(h) });
    try std.testing.expectEqual(@as(u8, 40), buf[(6 * w + 8) * 4]);
    @memset(buf, 40);
    raster.render(&quads, .{ 0, 0, 0, 1 }, .{ .images = &page, .size = 16 }, .{ .width = w, .height = h, .pixels = buf });
    for (4..13) |y| for (5..17) |x| {
        const t = page[((y - 4 + 1) * 16 + (x - 5 + 2)) * 4 ..][0..4];
        const px = buf[(y * w + x) * 4 ..][0..4];
        const a = @as(f32, @floatFromInt(t[3])) / 255;
        for (0..3) |i| {
            const c = @as(f32, @floatFromInt(t[i])) / 255;
            const v = if (a > 0) c * 255 * a else 0;
            try std.testing.expectEqual(@as(u8, @intFromFloat(std.math.clamp(@round(v), 0, 255))), px[i]);
        }
    };
}

test "cpu: a mesh with more triangles than one list holds equals the sum of its parts" {
    // 600 triangles in the same rows: `drawMesh` makes its lists for
    // smaller parts of the rows, and reads a row with too many from the
    // mesh. A draw of one row at a time must give the same bytes.
    const gpa = std.testing.allocator;
    const w: u32 = 96;
    const h: u32 = 64;
    var prng = std.Random.DefaultPrng.init(0x7e57);
    const rnd = prng.random();
    const pts = try gpa.alloc([6]f32, 1800);
    defer gpa.free(pts);
    const idx = try gpa.alloc(u32, 1800);
    defer gpa.free(idx);
    for (pts, idx, 0..) |*p, *i, k| {
        // Half of them cross each row, the rest are small.
        const tall = k < 900;
        const cy: f32 = @floatFromInt(k / 3 % h);
        p.* = .{ rnd.float(f32) * w, if (tall) (if (k % 3 == 0) -1 else h + 1) else cy + rnd.float(f32) * 5, 0, 0, 0, 0 };
        i.* = @intCast(k);
    }
    var q = std.mem.zeroes(raster.Quad);
    q.kind = @backingInt(raster.Kind.mesh);
    q.rect = .{ 0, 0, w, h };
    q.clip = q.rect;
    q.fill = .{ 0.3, 0.7, 0.9, 0.5 };
    q.fill2 = q.fill;
    q.params = .{ 0, 0, 0, 1 };
    const a = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(a);
    const b = try gpa.alloc(u8, w * h * 4);
    defer gpa.free(b);
    for ([_]u32{ 1800, 891, 90, 3 }) |n| {
        q.mesh = .{ 1800 - n, n };
        const pages: raster.Pages = .{ .mesh_pts = pts, .mesh_idx = idx };
        raster.renderRegion(&.{q}, .{ 0, 0, 0, 1 }, pages, .{ .width = w, .height = h, .pixels = a }, .{ 0, 0, w, h });
        for (0..h) |y| raster.renderRegion(&.{q}, .{ 0, 0, 0, 1 }, pages, .{ .width = w, .height = h, .pixels = b }, .{ 0, @intCast(y), w, @intCast(y + 1) });
        try std.testing.expectEqualSlices(u8, b, a);
    }
}

test "cpu: the tiles of the areas cover each pixel of them one time" {
    var t: Tiles = .{ .quads = &.{}, .boxes = &.{}, .clear = @splat(0), .pages = .{}, .out = undefined };
    // More tall areas than tiles: the last ones stay whole.
    const areas = 100;
    for (0..areas) |i| {
        const x: i32 = @intCast(i * 5);
        t.add(.{ x, 3, x + 4, 483 }, areas - i - 1);
    }
    t.add(.{ 500, 0, 1300, 470 }, 0);
    try std.testing.expect(t.n <= Tiles.most);
    var sum: i64 = 0;
    for (t.list[0..t.n], 0..) |a, i| {
        sum += @as(i64, a[2] - a[0]) * (a[3] - a[1]);
        for (t.list[0..i]) |b| try std.testing.expect(a[2] <= b[0] or b[2] <= a[0] or a[3] <= b[1] or b[3] <= a[1]);
    }
    try std.testing.expectEqual(@as(i64, areas * 4 * 480 + 800 * 470), sum);
}

test "cpu: a scene drawn with the boxes of its quads equals one drawn with none" {
    // Small boxes with radii, borders, and alpha, some of them over the
    // edges, with the clip of the whole image as a canvas gives it.
    const gpa = std.testing.allocator;
    var scene: Scene = .{};
    defer scene.deinit(gpa);
    scene.reset(300, 200);
    var b = scene_mod.Builder.init(gpa, &scene, 1);
    var prng = std.Random.DefaultPrng.init(3);
    const rnd = prng.random();
    for (0..400) |i| try b.box(.{
        .x = rnd.intRangeLessThan(i32, -20, 300),
        .y = rnd.intRangeLessThan(i32, -20, 200),
        .w = rnd.intRangeLessThan(i32, 1, 40),
        .h = rnd.intRangeLessThan(i32, 1, 30),
    }, .{
        .fill = .{ .r = @truncate(i), .g = @truncate(i * 7), .b = 90, .a = @truncate(60 + i * 5) },
        .radii = @splat(@floatFromInt(i % 5)),
        .border = @splat(@floatFromInt(i % 3)),
        .border_color = .{ .r = 9, .g = @truncate(i), .b = 200 },
    });
    try std.testing.expect(scene.quads.items.len >= min_boxed);
    const n = 300 * 200 * 4;
    const p1 = try gpa.alloc(u8, n);
    defer gpa.free(p1);
    const p2 = try gpa.alloc(u8, n);
    defer gpa.free(p2);
    var one: Image = .{ .width = 300, .height = 200, .pixels = p1 };
    var two: Image = .{ .width = 300, .height = 200, .pixels = p2 };
    renderFull(&scene, &.{}, null, &one);
    render(&scene, null, &two);
    try std.testing.expectEqualSlices(u8, p1, p2);
}
