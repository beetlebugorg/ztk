//! Color glyphs: the image of a glyph of a face with color bitmaps
//! (`ttf.Face.colorImage`: the `sbix` table, or `CBDT` and `CBLC`), at
//! the size of a font.
//!
//! A color face has a PNG file for each glyph in a few strikes, each
//! with its pixels in one em. `place` reads the size of the PNG of the
//! smallest strike that is large enough and gives the rectangle of the
//! glyph in device pixels from its origin. `render` decodes that PNG
//! and, when the strike is larger than the font, makes each target pixel
//! the mean of the source pixels under it, with the colors weighted by
//! alpha. A font above the largest strike keeps the pixels of the
//! strike, and the renderer scales them up.
//!
//! The image goes in the image page of the atlas under `key`, and the
//! scene draws it as an image quad. The color of the text does not
//! apply. Its alpha does.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const png = @import("../base/png.zig");
const ttf = @import("ttf.zig");
const Font = @import("font.zig").Font;
const Image = @import("../render/renderer.zig").Image;

/// The place of a color glyph: the rectangle from the glyph origin in
/// device pixels (y down), the size of the image in the atlas, and the
/// key of that image.
pub const Place = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    /// The pixels of the image that `render` gives.
    image_w: u32,
    image_h: u32,
    key: u64,
    source: ttf.Face.ColorImage,
};

/// The width and the height in the IHDR chunk of a PNG file.
fn pngSize(bytes: []const u8) ?[2]u32 {
    if (bytes.len < 24 or !std.mem.eql(u8, bytes[12..16], "IHDR")) return null;
    const w = std.mem.readInt(u32, bytes[16..20], .big);
    const h = std.mem.readInt(u32, bytes[20..24], .big);
    if (w == 0 or h == 0 or w > 1024 or h > 1024) return null;
    return .{ w, h };
}

/// The place of the color image of `glyph` at the size of `font`, or
/// null when the glyph has none.
pub fn place(font: *const Font, glyph: u16) ?Place {
    const em = font.size * font.scale;
    if (!(em >= 1)) return null;
    const want: u16 = @intFromFloat(@min(@ceil(em), 4096));
    const src = font.face.colorImage(glyph, want) orelse return null;
    const size = pngSize(src.png) orelse return null;
    const s = em / @as(f32, @floatFromInt(src.ppem));
    const w = @as(f32, @floatFromInt(size[0])) * s;
    const h = @as(f32, @floatFromInt(size[1])) * s;
    // A strike below the size of the font keeps its pixels.
    const iw: u32 = if (s >= 1) size[0] else @max(1, @as(u32, @intFromFloat(@round(w))));
    const ih: u32 = if (s >= 1) size[1] else @max(1, @as(u32, @intFromFloat(@round(h))));
    var hash = std.hash.Wyhash.init(0x636f6c72);
    hash.update(std.mem.asBytes(&@intFromPtr(font.face)));
    hash.update(std.mem.asBytes(&glyph));
    hash.update(std.mem.asBytes(&src.ppem));
    hash.update(std.mem.asBytes(&iw));
    hash.update(std.mem.asBytes(&ih));
    return .{
        .x = @as(f32, @floatFromInt(src.x)) * s,
        .y = -@as(f32, @floatFromInt(src.y)) * s - h,
        .w = w,
        .h = h,
        .image_w = iw,
        .image_h = ih,
        .key = hash.final(),
        .source = src,
    };
}

/// The RGBA image of a place, with straight alpha. The caller frees
/// `pixels` with `gpa`.
pub fn render(gpa: std.mem.Allocator, p: Place) !Image {
    const src = try png.decode(gpa, p.source.png);
    if (src.width == p.image_w and src.height == p.image_h) return src;
    defer gpa.free(src.pixels);
    return resize(gpa, src, p.image_w, p.image_h);
}

/// An image of `w` by `h` pixels from `src`: each target pixel is the
/// mean of the source pixels under it, with the colors weighted by alpha.
pub fn resize(gpa: std.mem.Allocator, src: Image, w: u32, h: u32) !Image {
    const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
    @memset(px, 0);
    const fx = @as(f64, @floatFromInt(src.width)) / @as(f64, @floatFromInt(w));
    const fy = @as(f64, @floatFromInt(src.height)) / @as(f64, @floatFromInt(h));
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        const sy0: u32 = @intFromFloat(@floor(@as(f64, @floatFromInt(y)) * fy));
        const sy1: u32 = @min(src.height, @max(sy0 + 1, @as(u32, @intFromFloat(@ceil(@as(f64, @floatFromInt(y + 1)) * fy)))));
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            const sx0: u32 = @intFromFloat(@floor(@as(f64, @floatFromInt(x)) * fx));
            const sx1: u32 = @min(src.width, @max(sx0 + 1, @as(u32, @intFromFloat(@ceil(@as(f64, @floatFromInt(x + 1)) * fx)))));
            var acc: [4]u64 = @splat(0);
            var n: u64 = 0;
            var sy = sy0;
            while (sy < sy1) : (sy += 1) {
                var sx = sx0;
                while (sx < sx1) : (sx += 1) {
                    const i: usize = (@as(usize, sy) * src.width + sx) * 4;
                    const a: u64 = src.pixels[i + 3];
                    for (0..3) |c| acc[c] += @as(u64, src.pixels[i + c]) * a;
                    acc[3] += a;
                    n += 1;
                }
            }
            if (acc[3] == 0 or n == 0) continue;
            const o: usize = (@as(usize, y) * w + x) * 4;
            for (0..3) |c| px[o + c] = @intCast((acc[c] + acc[3] / 2) / acc[3]);
            px[o + 3] = @intCast((acc[3] + n / 2) / n);
        }
    }
    return .{ .width = w, .height = h, .pixels = px };
}

test "resize gives the mean of the source pixels, weighted by alpha" {
    const t = std.testing;
    // 2 by 2: red, clear, clear, blue at half alpha.
    var px = [_]u8{ 255, 0, 0, 255, 9, 9, 9, 0, 9, 9, 9, 0, 0, 0, 255, 127 };
    const out = try resize(t.allocator, .{ .width = 2, .height = 2, .pixels = &px }, 1, 1);
    defer t.allocator.free(out.pixels);
    // Alpha: (255 + 127) / 4. Red: 255 * 255 / 382, blue: 255 * 127 / 382.
    try t.expectEqualSlices(u8, &.{ 170, 0, 85, 96 }, out.pixels);
}
