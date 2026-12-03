//! The shared math of the renderers, and the image type. The CPU renderer
//! and the shader of the Vulkan renderer use the same formulas. A pixel
//! has its center at x + 0.5, y + 0.5. The rounded-rectangle distance is
//! negative inside. Coverage is clamp(0.5 - d, 0, 1), which gives one
//! pixel of anti-aliasing. The inner shape of a box is the rectangle
//! minus the four border widths. Each inner radius is the outer radius
//! minus the larger of its two adjacent border widths, and at least 0.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene = @import("../scene.zig");
const Quad = scene.Quad;
const Atlas = @import("../text/atlas.zig").Atlas;

/// RGBA, 8 bits, sRGB, rows from the top.
pub const Image = @import("raster").Image;

/// The interface of a renderer. The CPU renderer and the Vulkan renderer
/// both fill it, so a backend does not know which one it has.
pub const Renderer = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        deinit: *const fn (ptr: *anyopaque) void,
        /// Draws a scene to the current target.
        draw: *const fn (ptr: *anyopaque, scene: *const scene.Scene, atlas: *const Atlas) anyerror!void,
    };

    pub fn deinit(r: Renderer) void {
        r.vtable.deinit(r.ptr);
    }

    pub fn draw(r: Renderer, s: *const scene.Scene, atlas: *const Atlas) !void {
        return r.vtable.draw(r.ptr, s, atlas);
    }
};

// The coverage math is in the module raster (render/raster/raster.zig),
// which the CPU renderer shares.
const raster = @import("raster");
pub const roundedDistance = raster.roundedDistance;
pub const Coverage = raster.Coverage;
pub const boxCoverage = raster.boxCoverage;
pub const shadowCoverage = raster.shadowCoverage;
pub const gradientT = raster.gradientT;

pub const RowRange = struct { first: u32, last: u32 };

/// The rows that differ between two images of equal size, as ranges in
/// order. `out` gets at most `out.len` ranges. When more ranges exist,
/// the last range covers the rest.
pub fn changedRows(prev: Image, cur: Image, out: []RowRange) []RowRange {
    std.debug.assert(prev.width == cur.width and prev.height == cur.height);
    if (out.len == 0) return out[0..0];
    const stride: usize = @as(usize, cur.width) * 4;
    var n: usize = 0;
    var first: ?u32 = null;
    var last: u32 = 0;
    var y: u32 = 0;
    while (y < cur.height) : (y += 1) {
        const a = prev.pixels[y * stride ..][0..stride];
        const b = cur.pixels[y * stride ..][0..stride];
        if (!std.mem.eql(u8, a, b)) {
            if (first == null) first = y;
            last = y;
        } else if (first) |f| {
            // The last slot stays open and grows to the last changed row.
            if (n + 1 < out.len) {
                out[n] = .{ .first = f, .last = y };
                n += 1;
                first = null;
            }
        }
    }
    if (first) |f| {
        out[n] = .{ .first = f, .last = last + 1 };
        n += 1;
    }
    return out[0..n];
}
