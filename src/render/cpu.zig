//! The CPU renderer. It draws a scene to an RGBA image with the math of
//! renderer.zig. It clears the image, then draws each quad in order with
//! "source over" on 8-bit sRGB values: out = src * a + dst * (1 - a),
//! rounded to the nearest integer. The target is opaque, unless the clear
//! color has an alpha under 1 (a popup surface): then the image has
//! premultiplied alpha, and each blend also sets the alpha byte to
//! a + dst * (1 - a). A pixel outside
//! the clip of a quad gets no color. A pixel in the solid core of a box
//! (farther from each edge than the largest radius and border) skips the
//! distance math.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const scene_mod = @import("../scene.zig");
const raster = @import("raster");
const Scene = scene_mod.Scene;
const Image = @import("renderer.zig").Image;
const Atlas = @import("../text/atlas.zig").Atlas;

/// Draws the scene. `atlas` is the glyph atlas, or null for a scene
/// with no glyphs. The pixel loops are in the module raster
/// (render/raster/raster.zig).
pub fn render(scene: *const Scene, atlas_ptr: ?*const anyopaque, out: *Image) void {
    const atlas: ?*const Atlas = if (atlas_ptr) |p| @ptrCast(@alignCast(p)) else null;
    const pages: raster.Pages = if (atlas) |a| .{ .glyphs = a.page(), .images = a.imagePage(), .size = Atlas.page_size } else .{};
    if (raster_lib) {
        const q = scene.quads.items;
        ztk_raster_render(q.ptr, q.len, &scene.clear, pages.glyphs.ptr, pages.glyphs.len, pages.images.ptr, pages.images.len, pages.size, out.pixels.ptr, out.width, out.height);
    } else {
        raster.render(scene.quads.items, scene.clear, pages, out.*);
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
    pixels: [*]u8,
    width: u32,
    height: u32,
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
