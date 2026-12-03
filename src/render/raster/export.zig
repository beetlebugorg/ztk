//! The C ABI of the module raster, for a build that compiles it apart:
//! the web build links it as a static library in ReleaseFast, and the
//! rest of the module in ReleaseSmall (ztk#845). Zig optimizes one
//! compilation at one level, so only a compilation of its own gives
//! these loops another optimize mode. render/cpu.zig calls
//! ztk_raster_render when the build option raster_lib is set.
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
    pixels: [*]u8,
    width: u32,
    height: u32,
) void {
    raster.render(quads[0..n], clear.*, .{
        .glyphs = glyphs[0..glyphs_len],
        .images = images[0..images_len],
        .size = page_size,
    }, .{ .width = width, .height = height, .pixels = pixels[0 .. @as(usize, width) * height * 4] });
}
