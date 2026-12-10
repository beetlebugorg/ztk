//! Subpixel glyph images for a screen with RGB stripes (ztk#2170).
//!
//! The rasterizer fills the outline at three times the resolution
//! across the stripes: x for `rgb` and `bgr`, y for `vrgb` and `vbgr`.
//! The filter then spreads each subpixel over its neighbors, so the
//! color fringes stay faint:
//!
//!   - `default`: the five taps 8, 77, 86, 77, 8 (of 256) along the
//!     subpixels, the default filter of FreeType.
//!   - `light`: the three taps 85, 86, 85.
//!   - `legacy`: each channel mixes only the three subpixels of its own
//!     pixel, with the weights of the old filter of libXft.
//!   - `none`: the coverage of each subpixel as it is.
//!
//! The image has three bytes for each pixel: the coverage of red, green,
//! and blue, in that order for each order of the stripes. Its `width` is
//! three times the count of pixels, and `lcd` is set.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster.zig");
const ttf = @import("ttf.zig");
const fr = @import("fontrender.zig");

/// The weights of a filter along the subpixels, of 256.
fn taps(f: fr.LcdFilter) [5]u32 {
    return switch (f) {
        .default => .{ 8, 77, 86, 77, 8 },
        .light => .{ 0, 85, 86, 85, 0 },
        .none, .legacy => .{ 0, 0, 256, 0, 0 },
    };
}

/// The legacy filter: the weight of subpixel `d` in channel `c` of one
/// pixel, of 65536.
const legacy = [3][3]u32{
    .{ 65536 * 9 / 13, 65536 * 1 / 6, 65536 * 1 / 13 },
    .{ 65536 * 3 / 13, 65536 * 4 / 6, 65536 * 3 / 13 },
    .{ 65536 * 1 / 13, 65536 * 1 / 6, 65536 * 9 / 13 },
};

/// The subpixel image of an outline in device pixels (`pts`, y down).
pub fn render(gpa: std.mem.Allocator, pts: []const ttf.Point, ends: []const u16, order: fr.Rgba, filter: fr.LcdFilter) !raster.Bitmap {
    const vertical = order == .vrgb or order == .vbgr;
    const flip = order == .bgr or order == .vbgr;
    const sub = try raster.rasterizeXf(gpa, .{ .points = pts, .contour_ends = ends }, if (vertical) .{ .a = 1, .d = 3 } else .{ .a = 3, .d = 1 });
    defer sub.deinit(gpa);
    // The size along the stripes (n subpixels from s0) and across them.
    const s0: i32 = if (vertical) sub.top else sub.left;
    const n: i32 = @intCast(if (vertical) sub.height else sub.width);
    const across: u32 = if (vertical) sub.width else sub.height;
    // The filter adds up to 2 subpixels at each side.
    const m: i32 = switch (filter) {
        .default => 2,
        .light => 1,
        .none, .legacy => 0,
    };
    const p0 = @divFloor(s0 - m, 3);
    const p1 = @divFloor(s0 + n + m - 1, 3) + 1;
    const np: u32 = @intCast(p1 - p0);
    const w: u32 = if (vertical) across else np;
    const h: u32 = if (vertical) np else across;
    const px = try gpa.alloc(u8, @as(usize, w) * h * 3);
    errdefer gpa.free(px);
    const t = taps(filter);
    const cov = struct {
        fn at(b: raster.Bitmap, vert: bool, line: u32, s: i32, first: i32) u32 {
            const i = s - first;
            const len: i32 = @intCast(if (vert) b.height else b.width);
            if (i < 0 or i >= len) return 0;
            const k: u32 = @intCast(i);
            return b.pixels[if (vert) @as(usize, k) * b.width + line else @as(usize, line) * b.width + k];
        }
    }.at;
    var line: u32 = 0;
    while (line < across) : (line += 1) {
        var p: u32 = 0;
        while (p < np) : (p += 1) {
            const base = 3 * (p0 + @as(i32, @intCast(p)));
            var c: u32 = 0;
            while (c < 3) : (c += 1) {
                var v: u32 = 0;
                if (filter == .legacy) {
                    var d: u32 = 0;
                    while (d < 3) : (d += 1) v += legacy[c][d] * cov(sub, vertical, line, base + @as(i32, @intCast(d)), s0);
                    v >>= 16;
                } else {
                    for (t, 0..) |wt, k| {
                        if (wt != 0) v += wt * cov(sub, vertical, line, base + @as(i32, @intCast(c)) + @as(i32, @intCast(k)) - 2, s0);
                    }
                    v >>= 8;
                }
                const ch = if (flip) 2 - c else c;
                const x = if (vertical) line else p;
                const y = if (vertical) p else line;
                px[(@as(usize, y) * w + x) * 3 + ch] = @intCast(@min(v, 255));
            }
        }
    }
    return .{
        .width = w * 3,
        .height = h,
        .left = if (vertical) sub.left else p0,
        .top = if (vertical) p0 else sub.top,
        .pixels = px,
        .lcd = true,
    };
}

fn square(x0: f32, y0: f32, x1: f32, y1: f32) [4]ttf.Point {
    return .{
        .{ .x = x0, .y = y0, .on_curve = true },
        .{ .x = x1, .y = y0, .on_curve = true },
        .{ .x = x1, .y = y1, .on_curve = true },
        .{ .x = x0, .y = y1, .on_curve = true },
    };
}

test "lcd: a full pixel has full coverage in each channel" {
    const gpa = std.testing.allocator;
    const pts = square(2, 0, 5, 3);
    const bm = try render(gpa, &pts, &.{3}, .rgb, .none);
    defer bm.deinit(gpa);
    try std.testing.expect(bm.lcd);
    try std.testing.expectEqual(@as(u32, 9), bm.width);
    try std.testing.expectEqual(@as(i32, 2), bm.left);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255, 255, 255, 255, 255, 255 }, bm.pixels[0..9]);
}

test "lcd: an edge on a third of a pixel covers one channel" {
    const gpa = std.testing.allocator;
    // x from 2 to 2.34: the red subpixel of pixel 2.
    const pts = square(2, 0, 2.3334, 1);
    const rgb = try render(gpa, &pts, &.{3}, .rgb, .none);
    defer rgb.deinit(gpa);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0 }, rgb.pixels[0..3]);
    // On a BGR screen the left subpixel is blue.
    const bgr = try render(gpa, &pts, &.{3}, .bgr, .none);
    defer bgr.deinit(gpa);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255 }, bgr.pixels[0..3]);
    // The default filter spreads it to the neighbors: the image gets wider.
    const f = try render(gpa, &pts, &.{3}, .rgb, .default);
    defer f.deinit(gpa);
    try std.testing.expectEqual(@as(i32, 1), f.left);
    var sum: u32 = 0;
    for (f.pixels) |v| sum += v;
    try std.testing.expect(sum >= 250 and sum <= 256);
}

test "lcd: vertical stripes split the rows" {
    const gpa = std.testing.allocator;
    const pts = square(0, 4, 1, 4.3334);
    const bm = try render(gpa, &pts, &.{3}, .vrgb, .none);
    defer bm.deinit(gpa);
    try std.testing.expectEqual(@as(u32, 3), bm.width);
    try std.testing.expectEqual(@as(i32, 4), bm.top);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0 }, bm.pixels[0..3]);
}
