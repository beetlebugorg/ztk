//! The layers of `transform` for the renderers: after the paint of a
//! frame, each run of quads of one layer (`scene.Xform`, the map of CSS
//! `rotate`, `scale`, and `transform`) becomes one external image
//! (`text/external.zig`) and one quad of kind `ext` over the box that the
//! map covers. The CPU raster draws the run and maps it
//! (`cpu.drawLayerOf`), so each renderer, the CPU one and each GPU one,
//! draws the same pixels, with no shader of its own for a map. The scene
//! of the frame is then flat: its nodes are applied. The images have the
//! ids from `first_id` up, one for each layer of the frame. Each id has
//! an owner, the window of the frame, so the frames of two windows keep
//! their own images; the images that a frame of a window no longer uses
//! are dropped.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene_mod = @import("scene.zig");
const cpu = @import("render/cpu.zig");
const Atlas = @import("text/atlas.zig").Atlas;
const Kind = scene_mod.Kind;

/// The first id of a layer image; the web views take the ids below.
pub const first_id: u32 = @import("text/external.zig").max_id - 255;
/// The most layers of one frame; a layer past them is left out.
pub const max_layers: usize = 256;

/// The pixels of each layer image, kept until the next frame: the atlas
/// keeps the slice of `set` until then (straight alpha).
pub const Cache = struct {
    pixels: [max_layers]std.ArrayListUnmanaged(u8) = @splat(.empty),
    /// The window of each id, or 0 for a free id.
    owner: [max_layers]usize = @splat(0),

    pub fn deinit(c: *Cache, gpa: std.mem.Allocator) void {
        for (&c.pixels) |*p| p.deinit(gpa);
    }
};

/// Drops the images of a window that is deleted.
pub fn release(gpa: std.mem.Allocator, atlas: *Atlas, cache: *Cache, owner: usize) void {
    for (&cache.owner, 0..) |*w, i| if (w.* == owner) {
        w.* = 0;
        atlas.ext.drop(gpa, first_id + @as(u32, @intCast(i))) catch {};
    };
}

fn layerOf(s: *const scene_mod.Scene, q: *const scene_mod.Quad) u16 {
    return if (s.xformOf(q.node)) |x| x.layer else 0;
}

/// Turns each layer of SCENE into an external image and its quad (see
/// the top of the file). A scene with no layer stays as it is.
/// OWNER is a key of the window, not 0.
pub fn bake(gpa: std.mem.Allocator, scene: *scene_mod.Scene, atlas: *Atlas, cache: *Cache, owner: usize) !void {
    // The ids of the last frame of the window are free again; the ids
    // that this frame does not take again are dropped at the end.
    var old: [max_layers]bool = undefined;
    for (&old, cache.owner) |*o, w| o.* = w == owner;
    for (&cache.owner) |*w| if (w.* == owner) {
        w.* = 0;
    };
    defer for (old, 0..) |o, i| if (o and cache.owner[i] == 0) {
        atlas.ext.drop(gpa, first_id + @as(u32, @intCast(i))) catch {};
    };
    if (!scene.hasXforms()) return;
    var scratch: scene_mod.Scene.Flat = .{};
    defer scratch.deinit(gpa);
    const flat = try scene.flattened(gpa, &scratch);
    var out: std.ArrayListUnmanaged(scene_mod.Quad) = .empty;
    defer out.deinit(gpa);
    const quads = flat.quads.items;
    var i: usize = 0;
    while (i < quads.len) {
        const layer = layerOf(&flat, &quads[i]);
        var j = i + 1;
        while (j < quads.len and layerOf(&flat, &quads[j]) == layer) j += 1;
        defer i = j;
        if (layer == 0) {
            try out.appendSlice(gpa, quads[i..j]);
            continue;
        }
        const n = std.mem.indexOfScalar(usize, &cache.owner, 0) orelse continue;
        const x = flat.xformOf(quads[i].node).?;
        const box = cpu.layerBox(quads[i..j], x, flat.width, flat.height) orelse continue;
        const w: u32 = @intCast(box[2] - box[0]);
        const h: u32 = @intCast(box[3] - box[1]);
        const px = &cache.pixels[n];
        try px.resize(gpa, @as(usize, w) * h * 4);
        @memset(px.items, 0);
        var img: cpu.Image = .{ .width = w, .height = h, .pixels = px.items };
        cpu.drawLayerOf(&flat, atlas, quads[i..j], x, &img, .{ box[0], box[1] }, true);
        // The atlas has straight alpha.
        var k: usize = 0;
        while (k < px.items.len) : (k += 4) {
            const a = px.items[k + 3];
            if (a == 0 or a == 255) continue;
            for (0..3) |c| px.items[k + c] = @intCast(@min(255, (@as(u32, px.items[k + c]) * 255 + a / 2) / a));
        }
        const id = first_id + @as(u32, @intCast(n));
        try atlas.ext.set(gpa, id, w, h, px.items);
        try atlas.ext.mark(gpa, id, .{ 0, 0, w, h });
        cache.owner[n] = owner;
        const rect: [4]f32 = .{ @floatFromInt(box[0]), @floatFromInt(box[1]), @floatFromInt(w), @floatFromInt(h) };
        try out.append(gpa, .{
            .rect = rect,
            .clip = rect,
            .radii = .{ 0, 0, 0, 0 },
            .border = .{ 0, 0, 0, 0 },
            .fill = .{ 0, 0, 0, 0 },
            .fill2 = .{ 0, 0, 0, 0 },
            .border_color = .{ 0, 0, 0, 0 },
            .uv = .{ 0, 0, @floatFromInt(w), @floatFromInt(h) },
            .params = .{ 0, 0, 0, 1 },
            .kind = @backingInt(Kind.ext),
            .mesh = .{ id, 0 },
        });
    }
    // The scene of the frame is now flat.
    if (flat.mesh_pts.items.ptr != scene.mesh_pts.items.ptr) {
        scene.mesh_pts.clearRetainingCapacity();
        try scene.mesh_pts.appendSlice(gpa, flat.mesh_pts.items);
    }
    scene.quads.clearRetainingCapacity();
    try scene.quads.appendSlice(gpa, out.items);
    scene.nodes.clearRetainingCapacity();
    scene.xforms.clearRetainingCapacity();
}
