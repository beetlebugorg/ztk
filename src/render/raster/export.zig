//! The C ABI of the module raster, for a build that compiles it apart:
//! the web build links it as a static library in ReleaseFast, and the
//! rest of the module in ReleaseSmall (ztk#845). Zig optimizes one
//! compilation at one level, so only a compilation of its own gives
//! these loops another optimize mode. render/cpu.zig calls
//! ztk_raster_render when the build option raster_lib is set. A native
//! Debug build links it in ReleaseFast too, so the CPU renderer of a
//! Debug build draws at the speed of a release build.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const raster = @import("raster.zig");

export fn ztk_raster_render(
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
) void {
    raster.renderRegion(quads[0..n], clear.*, .{
        .glyphs = glyphs[0..glyphs_len],
        .images = images[0..images_len],
        .size = page_size,
        .mesh_pts = mesh_pts[0..mesh_pts_len],
        .mesh_idx = mesh_idx[0..mesh_idx_len],
        .exts = exts[0..exts_len],
    }, .{ .width = width, .height = height, .pixels = pixels[0 .. @as(usize, width) * height * 4] }, region.*);
}

export fn ztk_raster_same_quad(a: *const raster.Quad, b: *const raster.Quad) bool {
    return raster.sameQuad(a, b);
}
