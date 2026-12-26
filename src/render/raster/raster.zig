//! The pixel loops of the CPU renderer (render/cpu.zig) and the math of
//! the coverage of a quad, which the GPU shaders also follow. It is a
//! module of its own, with no import but std, so that a build can give
//! it its own optimize mode: the web build is ReleaseSmall, and this
//! module is ReleaseFast (ztk#845). Each pixel of a quad gets "source
//! over" on 8-bit sRGB values: out = src * a + dst * (1 - a), rounded to
//! the nearest integer. With an alpha target (a popup surface), the
//! image has premultiplied alpha, and each blend also sets the alpha
//! byte to a + dst * (1 - a). A pixel in the solid core of a box skips
//! the distance math.
//!
//! `renderRegion` draws only the pixels of one rectangle: it clears the
//! rectangle and draws each quad with its clip cut to the rectangle. Each
//! pixel gets the same value as in a full draw, because the color of a
//! pixel depends only on its position and on the quads. The Wayland
//! backend uses it for the damage of a frame and for the bands of the
//! threads of a large draw. `quadBounds` gives the pixels that a quad can
//! change, for the damage.
//!
//! An opaque box of one color sets each pixel of its core to its color,
//! whatever the pixel had. When the core of such a box covers at least
//! half of the region (`occluder`), the core gets only that box and the
//! quads after it, with no clear, and the strips around the core get
//! each quad. A window with a large background, such as a canvas or a
//! page, so skips the clear and the boxes under the background.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// `hole` erases: each pixel under the rounded rect keeps 1 - coverage of
/// itself, so a material of the system under the window shows there.
///
/// `ext` is an image of its own texture, not of the image page: an
/// external image (`Ext`), such as the frame of a web view. `mesh[0]` has
/// its id, and `uv` is in its texels. It draws as `image` does.
pub const Kind = enum(u32) { box = 0, shadow = 1, glyph = 2, image = 3, hole = 4, mesh = 5, ramp = 6, ext = 7 };

/// An external image: the texels of the quads of kind `ext` with its id,
/// `w * h * 4` bytes of RGBA. Extern: the C ABI of the module takes it.
pub const Ext = extern struct { id: u32, w: u32, h: u32, pixels: [*]const u8 };

pub const Quad = extern struct {
    /// x, y, w, h
    rect: [4]f32,
    /// x, y, w, h. A pixel outside gets no color.
    clip: [4]f32,
    /// top-left, top-right, bottom-right, bottom-left
    radii: [4]f32,
    /// widths: top, right, bottom, left
    border: [4]f32,
    /// r, g, b, a in 0..1, sRGB, straight alpha
    fill: [4]f32,
    /// The end color of a gradient. Equal to fill for one color.
    fill2: [4]f32,
    border_color: [4]f32,
    /// x, y, w, h in the atlas, in texels (glyph, image)
    uv: [4]f32,
    /// gradient direction x, y; shadow blur (the half width of a stroke
    /// for a mesh, 0 for a fill); opacity
    params: [4]f32,
    kind: u32,
    /// The shape of the corners of a box: 0 round, 1 smooth (a
    /// superellipse of degree 4; `corner-shape: squircle`), 2 stepped
    /// (`corner-shape: step`) with the step in device pixels in the
    /// high 8 bits.
    shape: u16 = 0,
    /// The index of the node of the quad in the node table of the scene
    /// (`Scene.nodes`). Node 0 is the root, with no change. A shader reads
    /// `shape` and `node` as one 32-bit word, the shape in its low 16 bits.
    node: u16 = 0,
    /// A glyph: `mesh[0]` 1 for a subpixel glyph, with three texels
    /// (red, green, and blue coverage) for each pixel.
    /// A mesh: the first index and the count of indices of its triangles
    /// in `Pages.mesh_idx`. `uv[0]` has the bits of a hash of its points,
    /// so two meshes with other points are two other quads.
    mesh: [2]u32 = .{ 0, 0 },
};

/// The largest pixel value, as base/num.zig has it.
const max_px: i32 = 1 << 24;

/// num.pxCeil, num.pxFloor, and num.byte: this module imports no file of
/// the core, and a test of render/cpu.zig checks that they are equal.
/// The primitives of the integer raster spec (docs/dev/raster-spec.md).
pub const prim = @import("prim.zig");
const triangles = @import("triangle_index.zig");

pub const lowering = @import("lower.zig");

test {
    _ = prim;
    _ = lowering;
}

pub fn pxCeil(v: f64) i32 {
    if (std.math.isNan(v)) return 0;
    return @intFromFloat(std.math.clamp(@ceil(v), -@as(f64, max_px), @as(f64, max_px)));
}

pub fn pxFloor(v: f64) i32 {
    if (std.math.isNan(v)) return 0;
    return @intFromFloat(std.math.clamp(@floor(v), -@as(f64, max_px), @as(f64, max_px)));
}

pub fn byte(v: f32) u8 {
    if (std.math.isNan(v)) return 0;
    return @intFromFloat(@round(std.math.clamp(v, 0, 255)));
}

/// The image of a draw: RGBA, 8 bits, sRGB, rows from the top.
pub const Image = struct {
    width: u32,
    height: u32,
    pixels: []u8,
};

/// The pages of the atlas: the coverage of the glyphs, one byte for each
/// texel, and the RGBA images. A row of a page is `size` texels.
pub const Pages = struct {
    glyphs: []const u8 = &.{},
    images: []const u8 = &.{},
    size: usize = 0,
    /// The points of the triangles of the mesh quads, in device pixels:
    /// an anchor, an offset, and an end offset (x, y, ox, oy, ex, ey).
    /// Three indices into them for each triangle.
    mesh_pts: []const [6]f32 = &.{},
    mesh_idx: []const u32 = &.{},
    /// The external images, for the quads of kind `ext`.
    exts: []const Ext = &.{},

    /// The image page: `size` texels in a row, and as many rows as it has.
    pub fn imageTex(p: Pages) Tex {
        return .{ .pixels = p.images, .w = p.size, .h = if (p.size == 0) 0 else p.images.len / (p.size * 4) };
    }

    pub fn ext(p: Pages, id: u32) ?Tex {
        for (p.exts) |e| if (e.id == id) return .{ .pixels = e.pixels[0 .. @as(usize, e.w) * e.h * 4], .w = e.w, .h = e.h, .edge = true };
        return null;
    }
};

/// The distance from a point to a rounded rectangle. Negative inside.
/// Each radius is limited to half of the smaller side.
pub fn roundedDistance(px: f32, py: f32, rect: [4]f32, radii: [4]f32) f32 {
    return shapedDistance(px, py, rect, radii, 0);
}

/// The length of the part of a point past the start of a corner: a
/// circle for a round corner, a superellipse of degree 4 for a smooth
/// one. A stepped corner (shape 2) is a test in `shapedDistance`. Each renderer has the same function.
fn cornerLen(mx: f32, my: f32, shape: u32) f32 {
    if (shape == 1) {
        const a = mx * mx;
        const b = my * my;
        return @sqrt(@sqrt(a * a + b * b));
    }
    return @sqrt(mx * mx + my * my);
}

/// `roundedDistance` with the corners of `shape` (Quad.shape).
pub fn shapedDistance(px: f32, py: f32, rect: [4]f32, radii: [4]f32, shape: u32) f32 {
    const hw = rect[2] * 0.5;
    const hh = rect[3] * 0.5;
    const cx = rect[0] + hw;
    const cy = rect[1] + hh;
    const dx = px - cx;
    const dy = py - cy;
    const limit = @min(hw, hh);
    const idx: usize = if (dy < 0) (if (dx < 0) 0 else 1) else (if (dx < 0) 3 else 2);
    const r = @min(radii[idx], limit);
    const qx = @abs(dx) - hw + r;
    const qy = @abs(dy) - hh + r;
    const mx = @max(qx, 0);
    const my = @max(qy, 0);
    // A stepped corner (corner-shape: step): cells of s device pixels,
    // in or out by the circle at the center of the cell.
    if (shape & 0xff == 2 and mx > 0 and my > 0) {
        const s: f32 = @floatFromInt((shape >> 8) & 0xff);
        const sx = (@floor(mx / s) + 0.5) * s;
        const sy = (@floor(my / s) + 0.5) * s;
        return if (sx * sx + sy * sy <= r * r) -1 else 1;
    }
    return @min(@max(qx, qy), 0) + cornerLen(mx, my, shape) - r;
}

fn clamp01(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}

/// The coverage of a pixel center for one quad: fill alpha and border alpha.
pub const Coverage = struct { fill: f32, border: f32 };

pub fn boxCoverage(q: *const Quad, px: f32, py: f32) Coverage {
    const outer = clamp01(0.5 - shapedDistance(px, py, q.rect, q.radii, q.shape));
    const bt = q.border[0];
    const br = q.border[1];
    const bb = q.border[2];
    const bl = q.border[3];
    if (bt == 0 and br == 0 and bb == 0 and bl == 0) return .{ .fill = outer, .border = 0 };
    const inner_rect = [4]f32{ q.rect[0] + bl, q.rect[1] + bt, q.rect[2] - bl - br, q.rect[3] - bt - bb };
    if (inner_rect[2] <= 0 or inner_rect[3] <= 0) return .{ .fill = 0, .border = outer };
    const inner_radii = [4]f32{
        @max(q.radii[0] - @max(bt, bl), 0),
        @max(q.radii[1] - @max(bt, br), 0),
        @max(q.radii[2] - @max(bb, br), 0),
        @max(q.radii[3] - @max(bb, bl), 0),
    };
    const inner = clamp01(0.5 - shapedDistance(px, py, inner_rect, inner_radii, q.shape));
    return .{ .fill = inner, .border = @max(outer - inner, 0) };
}

/// The coverage of a shadow quad: a smooth step over the blur width. An
/// inset shadow (params[0] = 1) covers the padding box (rect, radii) less
/// the blurred hole (uv, fill2), so it follows the inside of the corners.
pub fn shadowCoverage(q: *const Quad, px: f32, py: f32) f32 {
    const blur = @max(q.params[2], 1);
    if (q.params[0] > 1.5) {
        // A band of a flare: from uv.z to uv.w (no end when < 0) away from
        // the center uv.xy, with 1 px of edge on each side.
        const d = @sqrt((px - q.uv[0]) * (px - q.uv[0]) + (py - q.uv[1]) * (py - q.uv[1]));
        const in0 = clamp01(d - q.uv[2] + 0.5);
        const in1 = if (q.uv[3] < 0) 1 else clamp01(q.uv[3] - d + 0.5);
        return in0 * in1;
    }
    if (q.params[0] > 0.5) {
        const mask = clamp01(0.5 - shapedDistance(px, py, q.rect, q.radii, q.shape));
        const t = clamp01(0.5 - shapedDistance(px, py, q.uv, q.fill2, q.shape) / blur);
        return mask * (1 - t * t * (3 - 2 * t));
    }
    const d = shapedDistance(px, py, q.rect, q.radii, q.shape);
    const t = clamp01(0.5 - d / blur);
    return t * t * (3 - 2 * t);
}

/// The position of a pixel along the gradient line, 0 to 1. The line
/// length follows the CSS rule: |w sin a| + |h cos a|.
pub fn gradientT(q: *const Quad, px: f32, py: f32) f32 {
    const dx = q.params[0];
    const dy = q.params[1];
    const len = @abs(q.rect[2] * dx) + @abs(q.rect[3] * dy);
    if (len <= 0) return 0;
    const cx = q.rect[0] + q.rect[2] * 0.5;
    const cy = q.rect[1] + q.rect[3] * 0.5;
    return clamp01(((px - cx) * dx + (py - cy) * dy) / len + 0.5);
}

inline fn blend(comptime alpha: bool, dst: []u8, rgb: [3]f32, a: f32) void {
    // The test is also false for NaN.
    if (!(a > 0)) return;
    const ia = 1 - a;
    inline for (0..3) |i| {
        const d: f32 = @floatFromInt(dst[i]);
        const o = rgb[i] * 255 * a + d * ia;
        dst[i] = @intFromFloat(std.math.clamp(@round(o), 0, 255));
    }
    if (alpha) {
        const d: f32 = @floatFromInt(dst[3]);
        dst[3] = @intFromFloat(std.math.clamp(@round(255 * a + d * ia), 0, 255));
    }
}

fn rgbOf(c: [4]f32) [3]f32 {
    return .{ c[0], c[1], c[2] };
}

pub fn lerpColor(a: [4]f32, b: [4]f32, t: f32) [4]f32 {
    var o: [4]f32 = undefined;
    inline for (0..4) |i| o[i] = a[i] + (b[i] - a[i]) * t;
    return o;
}

/// A box with one color: no gradient and no window of a gradient.
pub fn sameColor(q: *const Quad) bool {
    return !(q.uv[3] > 0) and std.mem.eql(f32, &q.fill, &q.fill2);
}

/// The fill color of a box at a pixel. A box with a window of the
/// gradient line (uv: start, end, 1 for the last part, 1) has no fill
/// outside the window (#753). Each part shows [start, end), and the
/// last part also shows its end.
pub fn boxColor(q: *const Quad, px: f32, py: f32) [4]f32 {
    const t = gradientT(q, px, py);
    if (!(q.uv[3] > 0)) return lerpColor(q.fill, q.fill2, t);
    const t0 = q.uv[0];
    const t1 = q.uv[1];
    if (t < t0 or t > t1 or (t == t1 and !(q.uv[2] > 0))) return .{ 0, 0, 0, 0 };
    return lerpColor(q.fill, q.fill2, if (t1 > t0) (t - t0) / (t1 - t0) else 0);
}

/// Pixel bounds [x0, x1) x [y0, y1) of a quad, with `pad` on each side.
pub fn bounds(q: *const Quad, pad: f32, img: Image) [4]i32 {
    const x0 = @max(q.rect[0] - pad, q.clip[0], 0);
    const y0 = @max(q.rect[1] - pad, q.clip[1], 0);
    const x1 = @min(q.rect[0] + q.rect[2] + pad, q.clip[0] + q.clip[2], @as(f32, @floatFromInt(img.width)));
    const y1 = @min(q.rect[1] + q.rect[3] + pad, q.clip[1] + q.clip[3], @as(f32, @floatFromInt(img.height)));
    const w: i32 = @intCast(img.width);
    const h: i32 = @intCast(img.height);
    return .{ std.math.clamp(pxFloor(x0), 0, w), std.math.clamp(pxFloor(y0), 0, h), std.math.clamp(pxCeil(x1), 0, w), std.math.clamp(pxCeil(y1), 0, h) };
}

/// One pixel of a box on the slow path: the coverage comes from the distance math.
inline fn boxPixel(comptime alpha: bool, q: *const Quad, dst: []u8, x: i32, y: i32, flat: bool) void {
    const px = @as(f32, @floatFromInt(x)) + 0.5;
    const py = @as(f32, @floatFromInt(y)) + 0.5;
    const c = boxCoverage(q, px, py);
    const opacity = q.params[3];
    if (c.fill > 0 and !(flat and !(q.fill[3] * opacity > 0))) {
        const col = if (flat) q.fill else boxColor(q, px, py);
        blend(alpha, dst, rgbOf(col), col[3] * c.fill * opacity);
    }
    if (c.border > 0 and q.border_color[3] * opacity > 0) blend(alpha, dst, rgbOf(q.border_color), q.border_color[3] * c.border * opacity);
}

/// The rows far from the top and bottom edges ("core rows") have no
/// corner and no horizontal border. A pixel there that is more than one
/// pixel plus the largest border from the side edges has full fill
/// coverage. In the other rows, the pixels farther than one pixel plus
/// the largest radius and border from the side edges share one coverage
/// value, because the distance there depends only on y. Both facts let
/// the renderer skip the distance math for most pixels of a box.
///
/// The clip edges are whole numbers (the Builder rounds them), so each
/// pixel of the bounds has its center in the clip.
/// Erases the pixels of the rounded rect of a hole: "destination out",
/// with the coverage of the edge at the center of each pixel.
fn drawHole(q: *const Quad, img: Image) void {
    const b = bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const stride: usize = @as(usize, img.width) * 4;
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        var x = b[0];
        while (x < b[2]) : (x += 1) {
            const d = roundedDistance(@as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5, q.rect, q.radii);
            const cov = std.math.clamp(0.5 - d, 0, 1);
            if (cov <= 0) continue;
            const i = @as(usize, @intCast(y)) * stride + @as(usize, @intCast(x)) * 4;
            for (img.pixels[i..][0..4]) |*c| c.* = byte(@as(f32, @floatFromInt(c.*)) * (1 - cov));
        }
    }
}

/// The position along the gradient line at the pixel column X of a row.
inline fn gradientAt(q: *const Quad, x: i32, py: f32) f32 {
    return gradientT(q, @as(f32, @floatFromInt(x)) + 0.5, py);
}

/// The first x of [lo, hi) where `pred` differs from its value at lo,
/// or hi. T is monotone in x, so `pred` flips at most once.
fn flipAt(q: *const Quad, py: f32, lo: i32, hi: i32, comptime lower: bool) i32 {
    const first = pred(q, gradientAt(q, lo, py), lower);
    var a = lo;
    var b = hi;
    while (a < b) {
        const m = a + @divFloor(b - a, 2);
        if (pred(q, gradientAt(q, m, py), lower) == first) a = m + 1 else b = m;
    }
    return a;
}

inline fn pred(q: *const Quad, t: f32, comptime lower: bool) bool {
    return if (lower) !(t < q.uv[0]) else !(t > q.uv[1] or (t == q.uv[1] and !(q.uv[2] > 0)));
}

/// The columns of [s0, s1) in the window of the gradient line, as
/// `boxColor` has them. T is monotone in x, so each of the two limits is
/// one flip of a test, found by bisection with the same math per pixel.
fn windowSpan(q: *const Quad, py: f32, s0: i32, s1: i32) [2]i32 {
    if (!(q.uv[3] > 0)) return .{ s0, s1 };
    var lo = s0;
    var hi = s1;
    inline for (.{ true, false }) |lower| {
        const first = pred(q, gradientAt(q, s0, py), lower);
        const f = flipAt(q, py, s0, s1, lower);
        if (first) hi = @min(hi, f) else lo = @max(lo, f);
    }
    return .{ lo, @max(lo, hi) };
}

const V8 = @Vector(8, f32);

/// The pixels [s0, s1) of a row of a gradient box with the coverage
/// FILL_COV and OPACITY. The arithmetic of each pixel is
/// `boxColor` and `blend`, on 8 pixels at a time, so the bytes are equal
/// to the scalar path. Pixels outside the window of the gradient line
/// get no fill.
fn gradientSpan(comptime alpha: bool, q: *const Quad, row: []u8, s0: i32, s1: i32, py: f32, fill_cov: f32, opacity: f32) void {
    const w = windowSpan(q, py, s0, s1);
    if (w[1] <= w[0]) return;
    const dx = q.params[0];
    const dy = q.params[1];
    const len = @abs(q.rect[2] * dx) + @abs(q.rect[3] * dy);
    const cx = q.rect[0] + q.rect[2] * 0.5;
    const cy = q.rect[1] + q.rect[3] * 0.5;
    const windowed = q.uv[3] > 0;
    const t0 = q.uv[0];
    const t1 = q.uv[1];
    const lane: V8 = .{ 0, 1, 2, 3, 4, 5, 6, 7 };
    var x = w[0];
    while (x < w[1]) {
        const n: usize = @intCast(@min(w[1] - x, 8));
        const px: V8 = @as(V8, @splat(@floatFromInt(x))) + lane + @as(V8, @splat(0.5));
        var t: V8 = undefined;
        if (len <= 0) {
            t = @splat(0);
        } else {
            const e = (px - @as(V8, @splat(cx))) * @as(V8, @splat(dx)) + @as(V8, @splat((py - cy) * dy));
            t = @min(@max(e / @as(V8, @splat(len)) + @as(V8, @splat(0.5)), @as(V8, @splat(0))), @as(V8, @splat(1)));
        }
        if (windowed) t = if (t1 > t0) (t - @as(V8, @splat(t0))) / @as(V8, @splat(t1 - t0)) else @as(V8, @splat(0));
        var col: [4]V8 = undefined;
        inline for (0..4) |i| col[i] = @as(V8, @splat(q.fill[i])) + @as(V8, @splat(q.fill2[i] - q.fill[i])) * t;
        const a = col[3] * @as(V8, @splat(fill_cov)) * @as(V8, @splat(opacity));
        const ia = @as(V8, @splat(1)) - a;
        const live = a > @as(V8, @splat(0));
        const dst = row[@as(usize, @intCast(x)) * 4 ..][0 .. n * 4];
        const old = Pixels8.load(dst, n);
        var out: [4]V8 = undefined;
        if (!alpha) out[3] = Pixels8.channel(old, 3);
        inline for (0..(if (alpha) 4 else 3)) |i| {
            const d = Pixels8.channel(old, i);
            const src = if (i == 3) @as(V8, @splat(255)) * a else col[i] * @as(V8, @splat(255)) * a;
            const o = @round(src + d * ia);
            out[i] = @min(@max(o, @as(V8, @splat(0))), @as(V8, @splat(255)));
            out[i] = @select(f32, live, out[i], d);
        }
        Pixels8.store(dst, n, Pixels8.join(out));
        x += @intCast(n);
    }
}

/// The shapes of the gradient of a ramp quad, in `fill2[2]`.
pub const RampShape = enum(u32) { linear = 0, radial = 1, conic = 2 };
/// The spreads of a ramp quad, in `fill2[3]`.
pub const RampSpread = enum(u32) { pad = 0, repeat = 1, reflect = 2 };

/// The value t of a ramp quad at the device point (PX, PY), 0 to 1 after
/// the spread. The point goes to the space of the paint with the matrix
/// (fill[0], fill[1], fill[2], fill[3], fill2[0], fill2[1]); then
/// `border_color` is the line from (x0, y0) to (x1, y1) of a linear
/// gradient, or the center, the radius, and the angle in degrees of a
/// radial or a conic one, and `params` has the focus of a radial one
/// (fx, fy, 1 when it has one). The math is that of the paints of a
/// canvas, in f32, and each shader has the same steps.
pub fn rampT(q: *const Quad, px: f32, py: f32) f32 {
    const x = q.fill[0] * px + q.fill[2] * py + q.fill2[0];
    const y = q.fill[1] * px + q.fill[3] * py + q.fill2[1];
    const g = q.border_color;
    const raw: f32 = switch (@as(u32, @intFromFloat(@max(q.fill2[2], 0)))) {
        0 => blk: {
            const dx = g[2] - g[0];
            const dy = g[3] - g[1];
            const l2 = dx * dx + dy * dy;
            if (l2 == 0) break :blk 0;
            break :blk ((x - g[0]) * dx + (y - g[1]) * dy) / l2;
        },
        1 => blk: {
            if (!(g[2] > 0)) break :blk 1;
            if (!(q.params[2] > 0)) break :blk @sqrt((x - g[0]) * (x - g[0]) + (y - g[1]) * (y - g[1])) / g[2];
            // The circle through the point on the ray from the focus:
            // |F + s Q| = r, a quadratic in s = 1 / t.
            const qx = x - q.params[0];
            const qy = y - q.params[1];
            const fx = q.params[0] - g[0];
            const fy = q.params[1] - g[1];
            const a = qx * qx + qy * qy;
            if (a == 0) break :blk 0;
            const b = 2 * (fx * qx + fy * qy);
            const c = fx * fx + fy * fy - g[2] * g[2];
            const disc = b * b - 4 * a * c;
            if (disc < 0) break :blk 1;
            const s = (-b + @sqrt(disc)) / (2 * a);
            if (s <= 0) break :blk 1;
            break :blk 1 / s;
        },
        else => blk: {
            const ang = std.math.atan2(y - g[1], x - g[0]) * (180.0 / std.math.pi) - g[2];
            break :blk @mod(ang, 360) / 360;
        },
    };
    if (!std.math.isFinite(raw)) return 0;
    return switch (@as(u32, @intFromFloat(@max(q.fill2[3], 0)))) {
        0 => clamp01(raw),
        1 => raw - @floor(raw),
        else => blk: {
            const m = @mod(raw, 2);
            break :blk if (m > 1) 2 - m else m;
        },
    };
}

/// The color of a ramp quad at T: the row of `uv[2]` texels at (uv[0],
/// uv[1]) of the image page, read at t (width - 1) between two texels.
pub fn rampColor(q: *const Quad, pages: Pages, t: f32) [4]f32 {
    const w = @max(q.uv[2], 1);
    const pos = t * (w - 1);
    const lo = @floor(pos);
    const f = pos - lo;
    const hi = @min(lo + 1, w - 1);
    const row = (@as(usize, @intFromFloat(q.uv[1])) * pages.size + @as(usize, @intFromFloat(q.uv[0]))) * 4;
    const a = pages.images[row + @as(usize, @intFromFloat(lo)) * 4 ..][0..4];
    const b = pages.images[row + @as(usize, @intFromFloat(hi)) * 4 ..][0..4];
    var o: [4]f32 = undefined;
    inline for (0..4) |k| {
        const ca: f32 = @as(f32, @floatFromInt(a[k])) / 255;
        const cb: f32 = @as(f32, @floatFromInt(b[k])) / 255;
        o[k] = ca + (cb - ca) * f;
    }
    return o;
}

/// The pixels [s0, s1) of a row of a ramp quad with full coverage. The t
/// of each pixel is `rampT`, and the color and the blend are those of
/// `rampColor` and `blend`, 8 pixels at a time.
fn rampSpan(comptime alpha: bool, q: *const Quad, table: []const [4]f32, row: []u8, s0: i32, s1: i32, py: f32, opacity: f32) void {
    const w = @max(q.uv[2], 1);
    // A linear ramp: along a row, t before the spread is A x + B.
    const g = q.border_color;
    const gdx = g[2] - g[0];
    const gdy = g[3] - g[1];
    const l2 = gdx * gdx + gdy * gdy;
    const linear = q.fill2[2] == 0 and l2 != 0;
    const la = (q.fill[0] * gdx + q.fill[1] * gdy) / l2;
    const lb = ((q.fill[2] * py + q.fill2[0] - g[0]) * gdx + (q.fill[3] * py + q.fill2[1] - g[1]) * gdy) / l2;
    const spread = q.fill2[3];
    const lane: V8 = .{ 0, 1, 2, 3, 4, 5, 6, 7 };
    var x = s0;
    while (x < s1) {
        const n: usize = @intCast(@min(s1 - x, 8));
        var col: [4][8]f32 = @splat(@splat(0));
        var tv: [8]f32 = undefined;
        if (linear) {
            const px: V8 = @as(V8, @splat(@floatFromInt(x))) + lane + @as(V8, @splat(0.5));
            const raw = px * @as(V8, @splat(la)) + @as(V8, @splat(lb));
            const one: V8 = @splat(1);
            const zero: V8 = @splat(0);
            tv = if (spread == 0)
                @min(@max(raw, zero), one)
            else if (spread == 1)
                raw - @floor(raw)
            else blk: {
                const m = raw - @as(V8, @splat(2)) * @floor(raw / @as(V8, @splat(2)));
                break :blk @select(f32, m > one, @as(V8, @splat(2)) - m, m);
            };
        } else for (0..n) |k| {
            tv[k] = rampT(q, @as(f32, @floatFromInt(x + @as(i32, @intCast(k)))) + 0.5, py);
        }
        for (0..n) |k| {
            const t = tv[k];
            const pos = t * (w - 1);
            const lo = @floor(pos);
            const f = pos - lo;
            const hi = @min(lo + 1, w - 1);
            const ta = table[@intFromFloat(lo)];
            const tb = table[@intFromFloat(hi)];
            inline for (0..4) |i| col[i][k] = ta[i] + (tb[i] - ta[i]) * f;
        }
        const cv: [4]V8 = .{ col[0], col[1], col[2], col[3] };
        const a = cv[3] * @as(V8, @splat(1)) * @as(V8, @splat(opacity));
        const ia = @as(V8, @splat(1)) - a;
        const live = a > @as(V8, @splat(0));
        const dst = row[@as(usize, @intCast(x)) * 4 ..][0 .. n * 4];
        inline for (0..(if (alpha) 4 else 3)) |i| {
            var da: [8]f32 = @splat(0);
            for (0..n) |k| da[k] = @floatFromInt(dst[k * 4 + i]);
            const d: V8 = da;
            const src = if (i == 3) @as(V8, @splat(255)) * a else cv[i] * @as(V8, @splat(255)) * a;
            var o = @round(src + d * ia);
            o = @min(@max(o, @as(V8, @splat(0))), @as(V8, @splat(255)));
            const oa: [8]f32 = @select(f32, live, o, d);
            for (0..n) |k| dst[k * 4 + i] = @intFromFloat(oa[k]);
        }
        x += @intCast(n);
    }
}

/// A ramp quad: the shape of a box with no border, each pixel with the
/// color of the ramp at its t. The pixels inside the corners have full
/// coverage; the others get the coverage of the box.
fn drawRamp(comptime alpha: bool, q: *const Quad, pages: Pages, img: Image) void {
    const b = bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    var maxr: f32 = 0;
    for (q.radii) |v| maxr = @max(maxr, v);
    const m = 1 + maxr;
    const stride: usize = @as(usize, img.width) * 4;
    const opacity = q.params[3];
    // The row of the ramp as colors, each byte / 255 as `rampColor` has it.
    var table: [256][4]f32 = undefined;
    const tw: usize = @intFromFloat(std.math.clamp(q.uv[2], 1, 256));
    const base = (@as(usize, @intFromFloat(q.uv[1])) * pages.size + @as(usize, @intFromFloat(q.uv[0]))) * 4;
    for (0..tw) |i| inline for (0..4) |k| {
        table[i][k] = @as(f32, @floatFromInt(pages.images[base + i * 4 + k])) / 255;
    };
    const fast = q.uv[2] <= 256;
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const py = @as(f32, @floatFromInt(y)) + 0.5;
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const core_row = fast and py >= q.rect[1] + m and py < q.rect[1] + q.rect[3] - m;
        // The columns whose pixels are inside the corners: full coverage.
        const c0: i32 = if (core_row) std.math.clamp(pxCeil(q.rect[0] + m - 0.5), b[0], b[2]) else b[2];
        const c1: i32 = if (core_row) std.math.clamp(pxCeil(q.rect[0] + q.rect[2] - m - 0.5), c0, b[2]) else b[2];
        var x = b[0];
        while (x < b[2]) : (x += 1) {
            if (x == c0 and c1 > c0) {
                rampSpan(alpha, q, table[0..tw], row, c0, c1, py, opacity);
                x = c1 - 1;
                continue;
            }
            const px = @as(f32, @floatFromInt(x)) + 0.5;
            const cov = boxCoverage(q, px, py).fill;
            if (!(cov > 0)) continue;
            const col = rampColor(q, pages, rampT(q, px, py));
            blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(col), col[3] * cov * opacity);
        }
    }
}

/// The bytes of 8 pixels as a vector for each channel, and back.
const Pixels8 = struct {
    const Bytes = @Vector(32, u8);

    fn load(row: []const u8, n: usize) Bytes {
        if (n == 8) return row[0..32].*;
        var b: [32]u8 = @splat(0);
        @memcpy(b[0 .. n * 4], row[0 .. n * 4]);
        return b;
    }

    fn store(row: []u8, n: usize, v: Bytes) void {
        if (n == 8) {
            row[0..32].* = v;
            return;
        }
        const b: [32]u8 = v;
        @memcpy(row[0 .. n * 4], b[0 .. n * 4]);
    }

    inline fn channel(v: Bytes, comptime i: i32) V8 {
        const c: @Vector(8, u8) = @shuffle(u8, v, undefined, @Vector(8, i32){ i, i + 4, i + 8, i + 12, i + 16, i + 20, i + 24, i + 28 });
        return @floatFromInt(c);
    }

    /// The channels of whole values from 0 to 255 as pixels.
    inline fn join(c: [4]V8) Bytes {
        const r: @Vector(8, u8) = @intFromFloat(c[0]);
        const g: @Vector(8, u8) = @intFromFloat(c[1]);
        const b: @Vector(8, u8) = @intFromFloat(c[2]);
        const a: @Vector(8, u8) = @intFromFloat(c[3]);
        return std.simd.interlace(.{ r, g, b, a });
    }
};

/// `blend` of one color on each pixel of SPAN (4 bytes for each pixel),
/// 8 pixels at a time, with the arithmetic of `blend`, so the bytes are equal.
fn flatSpan(comptime alpha: bool, span: []u8, rgb: [3]f32, a: f32) void {
    if (!(a > 0)) return;
    const ia: V8 = @splat(1 - a);
    var src: [4]V8 = undefined;
    inline for (0..3) |i| src[i] = @splat(rgb[i] * 255 * a);
    src[3] = @splat(255 * a);
    const n_px = span.len / 4;
    var x: usize = 0;
    while (x < n_px) {
        const n: usize = @min(n_px - x, 8);
        const dst = span[x * 4 ..][0 .. n * 4];
        const old = Pixels8.load(dst, n);
        var out: [4]V8 = undefined;
        inline for (0..4) |i| {
            const d = Pixels8.channel(old, i);
            out[i] = if (i < 3 or alpha) @min(@max(@round(src[i] + d * ia), @as(V8, @splat(0))), @as(V8, @splat(255))) else d;
        }
        Pixels8.store(dst, n, Pixels8.join(out));
        x += n;
    }
}

fn drawBox(comptime alpha: bool, q: *const Quad, img: Image) void {
    const b = bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    var maxr: f32 = 0;
    var maxb: f32 = 0;
    for (q.radii) |v| maxr = @max(maxr, v);
    for (q.border) |v| maxb = @max(maxb, v);
    const m = 1 + maxr + maxb;
    const core_y0 = q.rect[1] + m;
    const core_y1 = q.rect[1] + q.rect[3] - m;
    const flat = sameColor(q);
    const stride: usize = @as(usize, img.width) * 4;
    const left = q.rect[0];
    const right = q.rect[0] + q.rect[2];
    // The pixel columns of the shared spans: [a0, a1) for core rows and [m0, m1) for the others.
    const a0: i32 = std.math.clamp(pxCeil(left + 1 + maxb - 0.5), b[0], b[2]);
    const a1: i32 = std.math.clamp(pxCeil(right - 1 - maxb - 0.5), a0, b[2]);
    const m0: i32 = std.math.clamp(pxCeil(left + m - 0.5), b[0], b[2]);
    const m1: i32 = std.math.clamp(pxCeil(right - m - 0.5), m0, b[2]);
    var y = b[1];
    if (RoundRows.of(q)) |rr| {
        while (y < b[3]) : (y += 1) {
            const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
            rr.row(alpha, q, row, b[0], b[2], y, flat);
        }
        return;
    }
    while (y < b[3]) : (y += 1) {
        const py = @as(f32, @floatFromInt(y)) + 0.5;
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const core_row = py >= core_y0 and py < core_y1;
        const s0 = if (core_row) a0 else m0;
        const s1 = if (core_row) a1 else m1;
        var x = b[0];
        edgeSpan(alpha, q, row, x, s0, y, flat);
        if (s1 > s0) {
            // One coverage for the span.
            const c: Coverage = if (core_row)
                .{ .fill = 1, .border = 0 }
            else
                boxCoverage(q, @as(f32, @floatFromInt(s0)) + 0.5, py);
            evenSpan(alpha, q, row, s0, s1, py, c, flat);
        }
        x = s1;
        edgeSpan(alpha, q, row, x, b[2], y, flat);
    }
}

/// The rows of a box with round corners of one radius and a border of one
/// width, such as a circle or a ring. For each row, the half widths of
/// the outer and the inner shape, grown and shrunk by a pixel, give the
/// pixels whose coverage is whole: in the inner shape less a pixel the
/// fill is 1; outside the outer shape and a pixel there is nothing; in
/// the outer shape less a pixel and out of the inner shape and a pixel
/// the border is 1. One span draws each run of those; only the pixels
/// near an edge find their distance. The margin of a pixel is twice the
/// half pixel that a whole coverage needs, so the rounding of the floats
/// cannot change a pixel.
const RoundRows = struct {
    cx: f32,
    cy: f32,
    // Half width, half height, and radius of the outer and inner shape.
    o: [3]f32,
    i: [3]f32,
    has_inner: bool,

    fn of(q: *const Quad) ?RoundRows {
        if (q.shape != 0) return null;
        const rad = q.radii[0];
        if (q.radii[1] != rad or q.radii[2] != rad or q.radii[3] != rad) return null;
        const bw = q.border[0];
        if (q.border[1] != bw or q.border[2] != bw or q.border[3] != bw) return null;
        if (!(q.rect[2] > 0 and q.rect[3] > 0) or !(rad >= 0) or !(bw >= 0) or !std.math.isFinite(rad) or !std.math.isFinite(bw)) return null;
        const hw = q.rect[2] * 0.5;
        const hh = q.rect[3] * 0.5;
        var rr: RoundRows = .{
            .cx = q.rect[0] + hw,
            .cy = q.rect[1] + hh,
            .o = .{ hw, hh, @min(rad, @min(hw, hh)) },
            .i = undefined,
            .has_inner = true,
        };
        if (bw == 0) {
            rr.i = rr.o;
        } else {
            const iw = q.rect[2] - 2 * bw;
            const ih = q.rect[3] - 2 * bw;
            if (iw <= 0 or ih <= 0) {
                rr.has_inner = false;
                rr.i = .{ 0, 0, 0 };
            } else rr.i = .{ iw * 0.5, ih * 0.5, @min(@max(rad - bw, 0), @min(iw * 0.5, ih * 0.5)) };
        }
        return rr;
    }

    /// The half width at the distance DY from the center of the shape S
    /// grown by G (shrunk for a negative G), or -1 for none.
    fn half(sh: [3]f32, dy: f32, g: f32) f32 {
        const hw = sh[0] + g;
        const hh = sh[1] + g;
        const r = @max(sh[2] + g, 0);
        if (hw <= 0 or hh <= 0 or dy >= hh) return -1;
        if (dy <= hh - r) return hw;
        const qy = dy - (hh - r);
        return hw - r + @sqrt(@max(r * r - qy * qy, 0));
    }

    /// The pixels whose centers are within E of the center column.
    fn span(rr: *const RoundRows, e: f32, x0: i32, x1: i32) [2]i32 {
        if (!(e > 0)) return .{ x0, x0 };
        const lo: i32 = @intFromFloat(@max(@floor(rr.cx - e - 0.5) + 1, @as(f32, @floatFromInt(x0))));
        const hi: i32 = @intFromFloat(@min(@ceil(rr.cx + e - 0.5), @as(f32, @floatFromInt(x1))));
        return if (hi > lo) .{ lo, hi } else .{ x0, x0 };
    }

    fn in(s: [2]i32, x: i32) bool {
        return x >= s[0] and x < s[1];
    }

    fn row(rr: *const RoundRows, comptime alpha: bool, q: *const Quad, dst: []u8, x0: i32, x1: i32, y: i32, flat: bool) void {
        const py = @as(f32, @floatFromInt(y)) + 0.5;
        const dy = @abs(py - rr.cy);
        const o_full = rr.span(half(rr.o, dy, -1), x0, x1);
        const o_any = rr.span(half(rr.o, dy, 1), x0, x1);
        const i_full = if (rr.has_inner) rr.span(half(rr.i, dy, -1), x0, x1) else [2]i32{ x0, x0 };
        const i_any = if (rr.has_inner) rr.span(half(rr.i, dy, 1), x0, x1) else [2]i32{ x0, x0 };
        var cuts = [_]i32{ o_any[0], o_full[0], i_any[0], i_full[0], i_full[1], i_any[1], o_full[1], o_any[1], x1 };
        std.mem.sort(i32, &cuts, {}, std.sort.asc(i32));
        var x = x0;
        for (cuts) |end| {
            const e = @min(end, x1);
            if (e <= x) continue;
            if (!in(o_any, x)) {
                // No coverage: nothing to draw.
            } else if (in(i_full, x)) {
                evenSpan(alpha, q, dst, x, e, py, .{ .fill = 1, .border = 0 }, flat);
            } else if (in(o_full, x) and !in(i_any, x)) {
                evenSpan(alpha, q, dst, x, e, py, .{ .fill = 0, .border = 1 }, flat);
            } else {
                var k = x;
                while (k < e) : (k += 1) boxPixel(alpha, q, dst[@as(usize, @intCast(k)) * 4 ..][0..4], k, y, flat);
            }
            x = e;
        }
    }
};

/// The pixels [s0, s1) of a row of a box, which all have the coverage C.
fn evenSpan(comptime alpha: bool, q: *const Quad, row: []u8, s0: i32, s1: i32, py: f32, c: Coverage, flat: bool) void {
    const opacity = q.params[3];
    const span = row[@as(usize, @intCast(s0)) * 4 .. @as(usize, @intCast(s1)) * 4];
    // A color of no alpha changes no pixel: the inside of a ring.
    if (c.fill > 0 and !(flat and !(q.fill[3] * opacity > 0))) {
        if (!flat) {
            gradientSpan(alpha, q, row, s0, s1, py, c.fill, opacity);
        } else if (c.fill >= 1 and q.fill[3] * opacity >= 1) {
            fillPixels(span, opaquePixel(q.fill));
        } else flatSpan(alpha, span, rgbOf(q.fill), q.fill[3] * c.fill * opacity);
    }
    if (c.border > 0 and q.border_color[3] * opacity > 0) {
        if (c.border >= 1 and q.border_color[3] * opacity >= 1) {
            fillPixels(span, opaquePixel(q.border_color));
        } else flatSpan(alpha, span, rgbOf(q.border_color), q.border_color[3] * c.border * opacity);
    }
}

fn opaquePixel(c: [4]f32) [4]u8 {
    return .{ byte(c[0] * 255), byte(c[1] * 255), byte(c[2] * 255), 255 };
}

/// The least pixels for which the search of `edgeHalf` costs less than
/// the distance of each pixel.
const edge_search = 24;

/// The pixels [x0, x1) of row Y of a box, outside the shared span of the
/// row. In a circle, that is each pixel. From a side of the box to its
/// center column the coverage only rises, so each half of a long span has
/// few changes, which `edgeHalf` finds.
fn edgeSpan(comptime alpha: bool, q: *const Quad, row: []u8, x0: i32, x1: i32, y: i32, flat: bool) void {
    var x = x0;
    // A stepped corner goes in and out, and borders of two widths give the
    // inner box a center of its own.
    if (x1 - x0 >= edge_search and q.shape & 0xff != 2 and q.border[1] == q.border[3]) {
        // The two pixels at the center can be on either side of it, by the
        // rounding of the inner box.
        const mid = pxCeil(q.rect[0] + q.rect[2] * 0.5 - 0.5);
        const l1 = std.math.clamp(mid - 1, x0, x1);
        const r0 = std.math.clamp(mid + 1, l1, x1);
        edgeHalf(alpha, q, row, x0, l1, y, flat);
        x = l1;
        while (x < r0) : (x += 1) boxPixel(alpha, q, row[@as(usize, @intCast(x)) * 4 ..][0..4], x, y, flat);
        edgeHalf(alpha, q, row, r0, x1, y, flat);
        return;
    }
    while (x < x1) : (x += 1) boxPixel(alpha, q, row[@as(usize, @intCast(x)) * 4 ..][0..4], x, y, flat);
}

/// The pixels [x0, x1) of a row on one side of the center of the box. The
/// outer and the inner coverage change in one direction, so the places
/// where each one leaves 0 or reaches 1 cut the row into at most five
/// spans. A span with whole coverages has one value for all its pixels.
fn edgeHalf(comptime alpha: bool, q: *const Quad, row: []u8, x0: i32, x1: i32, y: i32, flat: bool) void {
    const py = @as(f32, @floatFromInt(y)) + 0.5;
    var cuts = [5]i32{ x1, x1, x1, x1, x1 };
    if (x1 - x0 >= edge_search) {
        inline for (.{ Level.outer_some, Level.outer_full, Level.inner_some, Level.inner_full }, 0..) |l, k| {
            cuts[k] = levelFlip(q, py, x0, x1, l);
        }
        std.mem.sort(i32, cuts[0..4], {}, std.sort.asc(i32));
    }
    var x = x0;
    for (cuts) |end| {
        if (end <= x) continue;
        const c = boxCoverage(q, @as(f32, @floatFromInt(x)) + 0.5, py);
        const whole = (c.fill == 0 or c.fill == 1) and (c.border == 0 or c.border == 1);
        if (whole and end - x > 1 and x1 - x0 >= edge_search) {
            evenSpan(alpha, q, row, x, end, py, c, flat);
            x = end;
        } else while (x < end) : (x += 1) boxPixel(alpha, q, row[@as(usize, @intCast(x)) * 4 ..][0..4], x, y, flat);
    }
}

/// A test of the coverage of a pixel: the outer coverage, or the inner
/// one (the fill inside the border), is above 0, or is 1.
const Level = enum { outer_some, outer_full, inner_some, inner_full };

/// The first x of [lo, hi) where the test L differs from its value at LO,
/// or HI, by bisection.
fn levelFlip(q: *const Quad, py: f32, lo: i32, hi: i32, comptime l: Level) i32 {
    const at = struct {
        fn f(qd: *const Quad, x: i32, y: f32) bool {
            const px = @as(f32, @floatFromInt(x)) + 0.5;
            // The outer coverage from its distance: the sum of the fill and
            // the border can round to less than 1.
            return switch (l) {
                .outer_some => 0.5 - shapedDistance(px, y, qd.rect, qd.radii, qd.shape) > 0,
                .outer_full => 0.5 - shapedDistance(px, y, qd.rect, qd.radii, qd.shape) >= 1,
                .inner_some => boxCoverage(qd, px, y).fill > 0,
                .inner_full => boxCoverage(qd, px, y).fill >= 1,
            };
        }
    }.f;
    const first = at(q, lo, py);
    var a = lo + 1;
    var b = hi;
    while (a < b) {
        const m = a + @divFloor(b - a, 2);
        if (at(q, m, py) == first) a = m + 1 else b = m;
    }
    return a;
}

/// The pixels of `rect` where the distance of `roundedDistance` is at
/// most `-m` for each pixel center: x0, y0, x1, y1, empty when x1 <= x0.
/// Inside the rect, past each corner circle, the distance is the
/// distance to the nearest edge, so a margin of the largest radius and
/// `m` keeps each pixel of the span there.
pub fn deepSpan(rect: [4]f32, radii: [4]f32, m: f32) [4]i32 {
    const r = @max(@max(radii[0], radii[1]), @max(radii[2], radii[3]));
    const e = @max(r, m) + 1;
    const big: f32 = 1 << 20;
    const x0 = std.math.clamp(@ceil(rect[0] + e - 0.5), -big, big);
    const y0 = std.math.clamp(@ceil(rect[1] + e - 0.5), -big, big);
    const x1 = std.math.clamp(@floor(rect[0] + rect[2] - e - 0.5) + 1, -big, big);
    const y1 = std.math.clamp(@floor(rect[1] + rect[3] - e - 0.5) + 1, -big, big);
    return .{ @intFromFloat(x0), @intFromFloat(y0), @intFromFloat(x1), @intFromFloat(y1) };
}

/// Draws a shadow quad. Deep inside the box of an outer shadow the
/// coverage is exactly 1, and deep inside the hole of an inset shadow it
/// is exactly 0: the smooth step clamps there. Those spans skip the
/// distance of each pixel, with the same bytes as the full loop.
fn drawShadow(comptime alpha: bool, q: *const Quad, img: Image) void {
    drawShadowWith(alpha, true, q, img);
}

/// The same shadow with the spans (`fast`) or with the coverage of each
/// pixel. A test compares the two, byte for byte.
pub fn drawShadowWith(comptime alpha: bool, comptime fast: bool, q: *const Quad, img: Image) void {
    const blur = @max(q.params[2], 1);
    // An inset shadow has a mask of exactly 0 at each pixel center half a
    // pixel or more outside its rect, so its bounds need no blur pad.
    const pad = if (fast and q.params[0] > 0.5 and q.params[0] <= 1.5) 1 else blur + 1;
    const b = bounds(q, pad, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const stride: usize = @as(usize, img.width) * 4;
    const kind = q.params[0];
    // The span of one coverage: 1 for an outer shadow, 0 for an inset one.
    const deep: ?[4]i32 = if (!fast or kind > 1.5) null else if (kind > 0.5) deepSpan(q.uv, q.fill2, blur) else deepSpan(q.rect, q.radii, blur);
    const full_a = q.fill[3] * q.params[3];
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const py = @as(f32, @floatFromInt(y)) + 0.5;
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        var s0 = b[2];
        var s1 = b[2];
        if (deep) |d| if (y >= d[1] and y < d[3] and d[2] > d[0]) {
            s0 = std.math.clamp(d[0], b[0], b[2]);
            s1 = std.math.clamp(d[2], s0, b[2]);
        };
        var x = b[0];
        while (x < s0) : (x += 1) {
            const px = @as(f32, @floatFromInt(x)) + 0.5;
            blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(q.fill), q.fill[3] * shadowCoverage(q, px, py) * q.params[3]);
        }
        if (kind <= 0.5) {
            while (x < s1) : (x += 1) blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(q.fill), full_a);
        }
        x = s1;
        while (x < b[2]) : (x += 1) {
            const px = @as(f32, @floatFromInt(x)) + 0.5;
            blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(q.fill), q.fill[3] * shadowCoverage(q, px, py) * q.params[3]);
        }
    }
}

/// Draws a glyph quad: the coverage is the texel of the atlas at the
/// pixel. The quad has whole device pixel positions, so no filter applies.
fn drawGlyph(comptime alpha: bool, q: *const Quad, pages: Pages, img: Image) void {
    const page = pages.glyphs;
    if (page.len == 0) return;
    const b = bounds(q, 0, img);
    const stride: usize = @as(usize, img.width) * 4;
    const ux: i32 = @intFromFloat(q.uv[0]);
    const uy: i32 = @intFromFloat(q.uv[1]);
    const rx = pxFloor(q.rect[0]);
    const ry = pxFloor(q.rect[1]);
    const color = rgbOf(q.fill);
    if (q.mesh[0] == 1) return drawLcdGlyph(alpha, q, pages, img, b);
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const trow: usize = @as(usize, @intCast(uy + y - ry)) * pages.size;
        var x = b[0];
        while (x < b[2]) : (x += 1) {
            const cov = page[trow + @as(usize, @intCast(ux + x - rx))];
            if (cov == 0) continue;
            blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], color, q.fill[3] * (@as(f32, @floatFromInt(cov)) / 255) * q.params[3]);
        }
    }
}

/// Draws a subpixel glyph: each channel of the pixel blends with the
/// coverage of its own texel. An image with alpha has no order of
/// subpixels, so it takes the mean of the three as one coverage.
fn drawLcdGlyph(comptime alpha: bool, q: *const Quad, pages: Pages, img: Image, b: [4]i32) void {
    const page = pages.glyphs;
    const stride: usize = @as(usize, img.width) * 4;
    const ux: i32 = @intFromFloat(q.uv[0]);
    const uy: i32 = @intFromFloat(q.uv[1]);
    const rx = pxFloor(q.rect[0]);
    const ry = pxFloor(q.rect[1]);
    const color = rgbOf(q.fill);
    const a = q.fill[3] * q.params[3];
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const trow: usize = @as(usize, @intCast(uy + y - ry)) * pages.size;
        var x = b[0];
        while (x < b[2]) : (x += 1) {
            const t = page[trow + @as(usize, @intCast(ux + (x - rx) * 3)) ..][0..3];
            if (t[0] == 0 and t[1] == 0 and t[2] == 0) continue;
            const dst = row[@as(usize, @intCast(x)) * 4 ..][0..4];
            if (alpha) {
                const mean = (@as(f32, @floatFromInt(t[0])) + @as(f32, @floatFromInt(t[1])) + @as(f32, @floatFromInt(t[2]))) / (3 * 255);
                blend(alpha, dst, color, a * mean);
                continue;
            }
            inline for (0..3) |i| {
                const ca = a * @as(f32, @floatFromInt(t[i])) / 255;
                const d: f32 = @floatFromInt(dst[i]);
                dst[i] = @intFromFloat(std.math.clamp(@round(color[i] * 255 * ca + d * (1 - ca)), 0, 255));
            }
        }
    }
}

/// The most columns of one pass of `drawMesh`.
const mesh_cols = 1024;

/// Draws the triangles of a mesh quad with the color of a box (a flat
/// color or the gradient of `boxColor`). For each row of pixels, each
/// edge of each triangle adds its signed area to a row of cells, and a
/// running sum along the row gives the coverage of each pixel, as in
/// the glyph rasterizer (text/raster.zig). Each triangle counts as
/// counterclockwise, so an edge between two triangles of a mesh adds
/// nothing, and the coverage of a pixel under two triangles that
/// overlap (the joins of a stroke) is at most 1.
fn drawMesh(comptime alpha: bool, q: *const Quad, pages: Pages, img: Image) void {
    const b = bounds(q, 0, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const first: usize = q.mesh[0];
    const count: usize = q.mesh[1];
    if (first + count > pages.mesh_idx.len) return;
    const idx = pages.mesh_idx[first..][0..count];
    const pts = pages.mesh_pts;
    // The triangles that cross the rows of the bounds, with the points in
    // the order of a positive area. A mesh with more of them than the list
    // holds gets its triangles in parts of the rows.
    var tris: [mesh_tris]Tri = undefined;
    var y0 = b[1];
    while (y0 < b[3]) {
        var y1 = b[3];
        var n: ?usize = listTris(&tris, idx, pts, y0, y1, b[0], b[2], null);
        while (n == null and y1 - y0 > 1) {
            y1 = y0 + @divTrunc(y1 - y0 + 1, 2);
            n = listTris(&tris, idx, pts, y0, y1, b[0], b[2], null);
        }
        if (n) |k| {
            drawMeshRows(alpha, q, pages, img, .{ b[0], y0, b[2], y1 }, tris[0..k]);
        } else {
            // One row with too many triangles: each from the mesh.
            drawMeshRows(alpha, q, pages, img, .{ b[0], y0, b[2], y1 }, null);
        }
        y0 = y1;
    }
}

const Tri = struct { p: [3][2]f32, top: f32, bot: f32, left: f32, right: f32 };
const mesh_tris = 192;

/// Inline: each tile reads each triangle, and the result of a call goes
/// through memory, which costs more than the test of the triangle.
inline fn triOf(idx: []const u32, pts: []const [6]f32, t: usize) ?Tri {
    return triIn(idx, pts, t, null);
}
const Tile = @Vector(4, f32);
inline fn pointBox(p: [2]f32) Tile {
    return .{ p[0], p[1], -p[0], -p[1] };
}
inline fn triIn(idx: []const u32, pts: []const [6]f32, t: usize, tile: ?Tile) ?Tri {
    if (idx[t] >= pts.len or idx[t + 1] >= pts.len or idx[t + 2] >= pts.len) return null;
    const p0 = meshPos(pts[idx[t]]);
    const p1 = meshPos(pts[idx[t + 1]]);
    const p2 = meshPos(pts[idx[t + 2]]);
    const bounds4 = @min(pointBox(p0), pointBox(p1), pointBox(p2));
    if (tile) |clip| if (@reduce(.Or, bounds4 >= clip)) return null;
    const cross = (p1[0] - p0[0]) * (p2[1] - p0[1]) - (p2[0] - p0[0]) * (p1[1] - p0[1]);
    if (cross == 0) return null;
    return .{ .p = if (cross < 0) .{ p1, p0, p2 } else .{ p0, p1, p2 }, .top = bounds4[1], .bot = -bounds4[3], .left = bounds4[0], .right = -bounds4[2] };
}

/// Puts the triangles that cross the rows Y0 to Y1 into TRIS, in the order
/// of the mesh, and only those that cross the columns X0 to X1: the edges
/// of a closed triangle left of X0 add a sum of 0 to the first cell, so a
/// tile of a mesh of many triangles lists the few at its pixels.
fn listTris(tris: *[mesh_tris]Tri, idx: []const u32, pts: []const [6]f32, y0: i32, y1: i32, x0: i32, x1: i32, groups: ?*const triangles.Groups) ?usize {
    const fy0: f32 = @floatFromInt(y0);
    const fy1: f32 = @floatFromInt(y1);
    const fx0: f32 = @floatFromInt(x0);
    const fx1: f32 = @floatFromInt(x1);
    var n: usize = 0;
    var runs = triangles.Runs.init(groups, idx, fx0, fy0, fx1, fy1);
    while (runs.next()) |run| {
        var t: usize = 0;
        while (t + 2 < run.len) : (t += 3) {
            const tri = triIn(run, pts, t, .{ fx1, fy1, -fx0, -fy0 }) orelse continue;
            if (n == tris.len) return null;
            tris[n] = tri;
            n += 1;
        }
    }
    return n;
}

/// The rows of a mesh in B, from the triangles of LIST, or from the mesh
/// when LIST is null.
fn drawMeshRows(comptime alpha: bool, q: *const Quad, pages: Pages, img: Image, b: [4]i32, list: ?[]const Tri) void {
    const idx = pages.mesh_idx[q.mesh[0]..][0..q.mesh[1]];
    const pts = pages.mesh_pts;
    const stride: usize = @as(usize, img.width) * 4;
    const flat = q.shape == @backingInt(MeshPaint.solid) and sameColor(q);
    // A tile that repeats along the axes has one row of texels for each
    // row of pixels (`tileSpan`).
    const tiled = q.shape == @backingInt(MeshPaint.tile) and q.radii[1] == 0;
    var cells: [mesh_cols + 2]f32 = undefined;
    const count = if (list) |l| l.len else idx.len / 3;
    var x0 = b[0];
    while (x0 < b[2]) : (x0 += mesh_cols) {
        const x1 = @min(x0 + mesh_cols, b[2]);
        const w: usize = @intCast(x1 - x0);
        const fx0: f32 = @floatFromInt(x0);
        var y = b[1];
        while (y < b[3]) : (y += 1) {
            const fy: f32 = @floatFromInt(y);
            @memset(cells[0 .. w + 2], 0);
            var any = false;
            for (0..count) |k| {
                const tri = if (list) |l| l[k] else triOf(idx, pts, k * 3) orelse continue;
                if (tri.top >= fy + 1 or tri.bot <= fy or tri.right <= fx0 or tri.left >= fx0 + @as(f32, @floatFromInt(w))) continue;
                any = true;
                _ = meshEdge(&cells, w, fx0, fy, tri.p[0], tri.p[1]);
                _ = meshEdge(&cells, w, fx0, fy, tri.p[1], tri.p[2]);
                _ = meshEdge(&cells, w, fx0, fy, tri.p[2], tri.p[0]);
            }
            if (!any) continue;
            const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
            var sum: f32 = cells[0];
            var i: usize = 0;
            while (i < w) : (i += 1) {
                sum += cells[i + 1];
                const cov = @min(@abs(sum), 1);
                const x: i32 = x0 + @as(i32, @intCast(i));
                const none = cov < 1.0 / 512.0;
                if (flat or none or tiled) {
                    // No edge is in a cell of 0, so the coverage stays.
                    var end = i + 1;
                    while (end < w and cells[end + 1] == 0) end += 1;
                    const n = end - i;
                    if (none or n >= 4 or tiled) {
                        if (none) {} else if (tiled) {
                            tileSpan(alpha, q, pages, row, x, x + @as(i32, @intCast(n)), fy + 0.5, cov);
                        } else flatSpan(alpha, row[@as(usize, @intCast(x)) * 4 ..][0 .. n * 4], rgbOf(q.fill), q.fill[3] * cov * q.params[3]);
                        i = end - 1;
                        continue;
                    }
                }
                const px = @as(f32, @floatFromInt(x)) + 0.5;
                const col = if (flat) q.fill else meshColor(q, pages, px, fy + 0.5);
                blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(col), col[3] * cov * q.params[3]);
            }
        }
    }
}

/// The coverage of the mesh of Q in the pixels B, a byte for each pixel
/// in MASK (rows of the width of B): the sums of `drawMeshRows`, with the
/// same triangles and edges. Gives the box of the pixels that are not 0,
/// or null when each pixel is 0.
///
/// The bounds of a slanted shape are mostly outside it (ztk#2474), so the
/// work follows the shape: a box that no triangle comes near has no rows,
/// and in a row the sums run only over the cells that an edge changed.
/// The sum is the same on both sides of these cells, so each byte is that
/// of a sum over the full row.
pub fn meshCoverage(q: *const Quad, pages: Pages, b: [4]i32, mask: []u8) ?[4]i32 {
    return meshCoverageGrouped(q, pages, b, mask, null);
}

pub fn meshCoverageGrouped(q: *const Quad, pages: Pages, b: [4]i32, mask: []u8, groups: ?*const triangles.Groups) ?[4]i32 {
    @memset(mask, 0);
    var got: ?[4]i32 = null;
    const first: usize = q.mesh[0];
    const count: usize = q.mesh[1];
    if (first + count > pages.mesh_idx.len) return null;
    const idx = pages.mesh_idx[first..][0..count];
    const pts = pages.mesh_pts;
    const bw: usize = @intCast(b[2] - b[0]);
    var tris: [mesh_tris]Tri = undefined;
    var cells: [mesh_cols + 2]f32 = undefined;
    const n = listTris(&tris, idx, pts, b[1], b[3], b[0], b[2], groups) orelse return sweepCoverage(idx, pts, b, mask, groups, null);
    const list = tris[0..n];
    // All the triangles or none: a part of them would change the last bits
    // of the sums.
    for (list) |*tri| {
        if (!clearOf(tri, b)) break;
    } else return null;
    if (bw <= sweep_side and b[3] - b[1] <= sweep_side and n >= 2) return sweepCoverage(idx, pts, b, mask, groups, list);
    var x0 = b[0];
    while (x0 < b[2]) : (x0 += mesh_cols) {
        const x1 = @min(x0 + mesh_cols, b[2]);
        const w: usize = @intCast(x1 - x0);
        const fx0: f32 = @floatFromInt(x0);
        var y = b[1];
        while (y < b[3]) : (y += 1) {
            const fy: f32 = @floatFromInt(y);
            @memset(cells[0 .. w + 2], 0);
            // The columns whose cells an edge can change.
            var lo: f32 = std.math.inf(f32);
            var hi: f32 = -std.math.inf(f32);
            for (list) |tri| {
                if (tri.top >= fy + 1 or tri.bot <= fy or tri.right <= fx0 or tri.left >= fx0 + @as(f32, @floatFromInt(w))) continue;
                inline for (.{ .{ 0, 1 }, .{ 1, 2 }, .{ 2, 0 } }) |e| {
                    if (meshEdge(&cells, w, fx0, fy, tri.p[e[0]], tri.p[e[1]])) |x| {
                        lo = @min(lo, x[0]);
                        hi = @max(hi, x[1]);
                    }
                }
            }
            const row = mask[@as(usize, @intCast(y - b[1])) * bw + @as(usize, @intCast(x0 - b[0])) ..][0..w];
            got = joinRow(got, x0, y, coverRow(&cells, w, lo, hi, row));
        }
    }
    return got;
}

/// Visit each edge once and accumulate only the rows that it touches.
/// The additions to each cell stay in the order of the mesh.
fn sweepTriangle(tri: *const Tri, w: usize, fx0: f32, fy0: f32, fy1: f32, cells: *[sweep_side][sweep_side + 2]f32, span: *[sweep_side][2]f32) void {
    for (0..3) |k| {
        const u = tri.p[k];
        const v = tri.p[(k + 1) % 3];
        const down = u[1] < v[1];
        const a = if (down) u else v;
        const z = if (down) v else u;
        const first = @max(a[1], fy0);
        const last = @min(z[1], fy1);
        if (!(last > first)) continue;
        const dir: f32 = if (down) 1 else -1;
        const slope = (z[0] - a[0]) / (z[1] - a[1]);
        const r0: usize = @intFromFloat(@floor(first) - fy0);
        const r1: usize = @intFromFloat(@ceil(last) - fy0);
        // The bottom of a clipped row is the top of the next. Evaluate
        // that intersection once, from the anchor, without stepping x by
        // successive additions (which would change the rounding).
        var top = first;
        var xa = a[0] + (top - a[1]) * slope - fx0;
        for (cells[r0..r1], span[r0..r1], r0..) |*c, *e, j| {
            const fy = fy0 + @as(f32, @floatFromInt(j));
            const bot = @min(z[1], fy + 1);
            if (bot <= top) continue;
            const xb = a[0] + (bot - a[1]) * slope - fx0;
            const dy = dir * (bot - top);
            const start = xa;
            top = bot;
            xa = xb;
            if (edgeRow(c, w, dy, start, xb)) |x| {
                e[0] = @min(e[0], x[0]);
                e[1] = @max(e[1], x[1]);
            }
        }
    }
}

/// Sweep one tile from its short list of triangles. A mesh that
/// overflows the list uses the same loop over the original indices,
/// in parts of at most one tile. Each row gets its edges in the same
/// order as a scan of the mesh for that row.
fn sweepCoverage(idx: []const u32, pts: []const [6]f32, b: [4]i32, mask: []u8, groups: ?*const triangles.Groups, list: ?[]const Tri) ?[4]i32 {
    const inf = std.math.inf(f32);
    const bw: usize = @intCast(b[2] - b[0]);
    var got: ?[4]i32 = null;
    var cells: [sweep_side][sweep_side + 2]f32 = undefined;
    // The columns of each row whose cells an edge can change.
    var span: [sweep_side][2]f32 = undefined;
    var y0 = b[1];
    while (y0 < b[3]) : (y0 += sweep_side) {
        const y1 = @min(y0 + sweep_side, b[3]);
        const h: usize = @intCast(y1 - y0);
        const fy0: f32 = @floatFromInt(y0);
        const fy1: f32 = @floatFromInt(y1);
        var x0 = b[0];
        while (x0 < b[2]) : (x0 += sweep_side) {
            const w: usize = @intCast(@min(x0 + sweep_side, b[2]) - x0);
            const fx0: f32 = @floatFromInt(x0);
            const fx1 = fx0 + @as(f32, @floatFromInt(w));
            for (cells[0..h], span[0..h]) |*c, *e| {
                @memset(c[0 .. w + 2], 0);
                e.* = .{ inf, -inf };
            }
            if (list) |tris| {
                for (tris) |*tri| sweepTriangle(tri, w, fx0, fy0, fy1, &cells, &span);
            } else {
                var runs = triangles.Runs.init(groups, idx, fx0, fy0, fx1, fy1);
                while (runs.next()) |run| {
                    var t: usize = 0;
                    while (t + 2 < run.len) : (t += 3) {
                        const tri = triIn(run, pts, t, .{ fx1, fy1, -fx0, -fy0 }) orelse continue;
                        sweepTriangle(&tri, w, fx0, fy0, fy1, &cells, &span);
                    }
                }
            }
            for (cells[0..h], span[0..h], 0..) |*c, e, r| {
                const y = y0 + @as(i32, @intCast(r));
                const row = mask[@as(usize, @intCast(y - b[1])) * bw + @as(usize, @intCast(x0 - b[0])) ..][0..w];
                got = joinRow(got, x0, y, coverRow(c, w, e[0], e[1], row));
            }
        }
    }
    return got;
}

/// The rows and the columns of a part in `sweepCoverage`: the side of a
/// tile of the renderer.
const sweep_side = 64;

/// Writes the bytes of a row from its cells. An edge changed only the
/// columns LO to HI. Gives the columns that are not 0, or null.
fn coverRow(cells: [*]const f32, w: usize, lo: f32, hi: f32, row: []u8) ?[2]usize {
    // An edge changes the cells of its columns and the next.
    const wf: f32 = @floatFromInt(w);
    const c0: usize = @intFromFloat(std.math.clamp(@floor(lo), 0, wf));
    const c1: usize = @intFromFloat(std.math.clamp(@floor(hi) + 2, 0, wf));
    var sum: f32 = cells[0];
    var x_lo: usize = w;
    var x_hi: usize = 0;
    const left = coverByte(sum);
    if (left != 0 and c0 > 0) {
        @memset(row[0..c0], left);
        x_lo = 0;
        x_hi = c0;
    }
    if (c0 < c1) for (row[c0..c1], c0..) |*m, i| {
        sum += cells[i + 1];
        m.* = coverByte(sum);
        if (m.* == 0) continue;
        x_lo = @min(x_lo, i);
        x_hi = i + 1;
    };
    const at = @max(c0, c1);
    const right = coverByte(sum);
    if (right != 0 and at < w) {
        @memset(row[at..], right);
        x_lo = @min(x_lo, at);
        x_hi = w;
    }
    return if (x_hi <= x_lo) null else .{ x_lo, x_hi };
}

/// The box GOT with the columns COLS of the row Y, from the column X0.
fn joinRow(got: ?[4]i32, x0: i32, y: i32, cols: ?[2]usize) ?[4]i32 {
    const c = cols orelse return got;
    const nx0 = x0 + @as(i32, @intCast(c[0]));
    const nx1 = x0 + @as(i32, @intCast(c[1]));
    const g = got orelse return .{ nx0, y, nx1, y + 1 };
    return .{ @min(g[0], nx0), @min(g[1], y), @max(g[2], nx1), @max(g[3], y + 1) };
}

inline fn coverByte(sum: f32) u8 {
    const cov = @min(@abs(sum), 1);
    return if (cov < 1.0 / 512.0) 0 else byte(cov * 255);
}

/// Whether each pixel of the box B is a pixel or more outside one edge of
/// the triangle. The coverage there is 0: the rounding of a sum is far
/// below the least coverage that counts, for points of a usual size.
fn clearOf(tri: *const Tri, b: [4]i32) bool {
    const max = 1 << 16;
    if (!(tri.left > -max and tri.right < max and tri.top > -max and tri.bot < max)) return false;
    const x0: f64 = @floatFromInt(b[0]);
    const y0: f64 = @floatFromInt(b[1]);
    const x1: f64 = @floatFromInt(b[2]);
    const y1: f64 = @floatFromInt(b[3]);
    for (0..3) |i| {
        const p = tri.p[i];
        const n = tri.p[(i + 1) % 3];
        const dx = @as(f64, n[0]) - p[0];
        const dy = @as(f64, n[1]) - p[1];
        // The triangle is on the side where dx * (y - py) - dy * (x - px)
        // is positive. The corner of B that is nearest to that side:
        const x = if (dy > 0) x0 else x1;
        const y = if (dx > 0) y1 else y0;
        const d = dx * (y - p[1]) - dy * (x - p[0]);
        if (d < 0 and d * d >= dx * dx + dy * dy) return true;
    }
    return false;
}

/// The paint of a mesh quad, in `Quad.shape` (docs/dev/drawing-api.md,
/// step 6): a solid color or a gradient of two colors (`boxColor`), a
/// ramp, or a tile. A mesh fills with no stroke width, so the fields of a
/// box that a mesh does not read hold the paint:
///
/// - ramp: `radii` a, b, c, d and `border` e, f, shape, spread of the
///   ramp (the `fill` and `fill2` of a ramp quad), `border_color` its
///   geometry, `uv[1]` and `uv[2]` the row in the image page of
///   `mesh_ramp_texels` texels, and a focus in `params[0]`, `params[1]`
///   when `uv[3]` is 1. `uv[0]` keeps the hash of the mesh.
/// - tile: `radii` and `border[0..2]` the matrix from a device point to
///   a texel of the tile, which repeats, and `border_color` the place of
///   the tile in the image page: x, y, w, h.
///
/// The color of the paint is multiplied by `fill`: white for a gradient
/// or a pattern, the color of the item for a stipple tile.
pub const MeshPaint = enum(u16) { solid = 0, ramp = 1, tile = 2 };

/// The texels of the row of a ramp mesh.
pub const mesh_ramp_texels = 256;

/// The color of a mesh quad at the device point (px, py), with straight
/// alpha.
pub fn meshColor(q: *const Quad, pages: Pages, px: f32, py: f32) [4]f32 {
    const c = switch (q.shape) {
        @backingInt(MeshPaint.ramp) => blk: {
            if (pages.images.len == 0) break :blk [4]f32{ 0, 0, 0, 0 };
            var r = q.*;
            r.fill = q.radii;
            r.fill2 = q.border;
            r.uv = .{ q.uv[1], q.uv[2], mesh_ramp_texels, 1 };
            r.params = .{ q.params[0], q.params[1], q.uv[3], q.params[3] };
            break :blk rampColor(&r, pages, rampT(&r, px, py));
        },
        @backingInt(MeshPaint.tile) => tileColor(q, pages, px, py),
        else => return boxColor(q, px, py),
    };
    return .{ c[0] * q.fill[0], c[1] * q.fill[1], c[2] * q.fill[2], c[3] * q.fill[3] };
}

/// The pixels [x0, x1) of row PY of a tile mesh quad whose tile repeats
/// along the axes, at the coverage COV: the math of `meshColor` and
/// `blend` for each pixel, with the row of the tile found once.
fn tileSpan(comptime alpha: bool, q: *const Quad, pages: Pages, row: []u8, x0: i32, x1: i32, py: f32, cov: f32) void {
    const t = q.border_color;
    if (pages.images.len == 0 or !(t[2] >= 1) or !(t[3] >= 1)) return;
    // radii[1] is 0, so the place in the tile does not change along the row.
    const px0 = @as(f32, @floatFromInt(x0)) + 0.5;
    const v = q.radii[1] * px0 + q.radii[3] * py + q.border[1];
    if (!std.math.isFinite(v)) return;
    const ty = @as(usize, @intFromFloat(t[1])) + wrap(v, t[3]);
    const tx0: usize = @intFromFloat(t[0]);
    var x = x0;
    while (x < x1) : (x += 1) {
        const px = @as(f32, @floatFromInt(x)) + 0.5;
        const u = q.radii[0] * px + q.radii[2] * py + q.border[0];
        if (!std.math.isFinite(u)) continue;
        const o = (ty * pages.size + tx0 + wrap(u, t[2])) * 4;
        if (o + 4 > pages.images.len) continue;
        const p = pages.images[o..][0..4];
        // A texel of no alpha changes nothing.
        if (p[3] == 0) continue;
        var c: [4]f32 = undefined;
        inline for (0..4) |k| c[k] = @as(f32, @floatFromInt(p[k])) / 255 * q.fill[k];
        blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], rgbOf(c), c[3] * cov * q.params[3]);
    }
}

/// The texel of the tile of a mesh quad at a device point: nearest, and
/// repeated.
fn tileColor(q: *const Quad, pages: Pages, px: f32, py: f32) [4]f32 {
    const t = q.border_color;
    if (pages.images.len == 0 or !(t[2] >= 1) or !(t[3] >= 1)) return .{ 0, 0, 0, 0 };
    const u = q.radii[0] * px + q.radii[2] * py + q.border[0];
    const v = q.radii[1] * px + q.radii[3] * py + q.border[1];
    if (!std.math.isFinite(u) or !std.math.isFinite(v)) return .{ 0, 0, 0, 0 };
    const iu = wrap(u, t[2]);
    const iv = wrap(v, t[3]);
    const x = @as(usize, @intFromFloat(t[0])) + iu;
    const y = @as(usize, @intFromFloat(t[1])) + iv;
    const o = (y * pages.size + x) * 4;
    if (o + 4 > pages.images.len) return .{ 0, 0, 0, 0 };
    const p = pages.images[o..][0..4];
    return .{ @as(f32, @floatFromInt(p[0])) / 255, @as(f32, @floatFromInt(p[1])) / 255, @as(f32, @floatFromInt(p[2])) / 255, @as(f32, @floatFromInt(p[3])) / 255 };
}

/// The texel of the place V in a tile of SIZE texels that repeats: the
/// remainder of two whole numbers. The remainder of two floats is a call
/// with a loop on a CPU with no instruction for it.
fn wrap(v: f32, size: f32) usize {
    const f = @floor(v);
    const big = 1 << 30;
    if (@abs(f) < big and size < big and @floor(size) == size) {
        return @intCast(@mod(@as(i32, @intFromFloat(f)), @as(i32, @intFromFloat(size))));
    }
    return @intFromFloat(@mod(f, size));
}

pub const meshPos = triangles.position;

/// Adds the signed area of the edge from `a` to `b` inside the row from
/// `fy` to `fy + 1` to the cells. Cell 0 is the sum of all that is left
/// of the first column, and cell i + 1 is column i. Gives the least and
/// the largest x of the edge in the row when it changes other cells.
inline fn meshEdge(cells: [*]f32, w: usize, fx0: f32, fy: f32, a0: [2]f32, b0: [2]f32) ?[2]f32 {
    if (a0[1] == b0[1]) return null;
    const dir: f32 = if (a0[1] < b0[1]) 1 else -1;
    const a = if (a0[1] < b0[1]) a0 else b0;
    const b = if (a0[1] < b0[1]) b0 else a0;
    const top = @max(a[1], fy);
    const bot = @min(b[1], fy + 1);
    if (bot <= top) return null;
    const slope = (b[0] - a[0]) / (b[1] - a[1]);
    const xa = a[0] + (top - a[1]) * slope - fx0;
    const xb = a[0] + (bot - a[1]) * slope - fx0;
    return edgeRow(cells, w, dir * (bot - top), xa, xb);
}

inline fn edgeRow(cells: [*]f32, w: usize, dy: f32, xa: f32, xb: f32) ?[2]f32 {
    const lo = @min(xa, xb);
    const hi = @max(xa, xb);
    const wf: f32 = @floatFromInt(w);
    if (hi <= 0) {
        cells[0] += dy;
        return null;
    }
    if (lo >= wf) return null;
    // Clip first: signed deltas can span trillions of pixels, but
    // positive in-tile coordinates truncate directly to the column.
    const first_f = @floor(@max(lo, 0));
    const end_f = @floor(@min(hi, wf));
    if (first_f == end_f and lo >= 0) {
        const c: usize = @intFromFloat(first_f);
        const frac = (lo + hi) * 0.5 - first_f;
        cells[c + 1] += dy * (1 - frac);
        cells[c + 2] += dy * frac;
        return .{ lo, hi };
    }
    if (hi - lo < 1e-6) {
        const xm = (lo + hi) * 0.5;
        meshCell(cells, w, @intFromFloat(@floor(xm)), dy, xm - @floor(xm));
        return .{ lo, hi };
    }
    if (lo < 0) cells[0] += dy * -lo / (hi - lo);
    // Only the end columns can be partial. Across all whole
    // columns the step is one and the midpoint fraction is 1/2.
    var first: usize = @intFromFloat(first_f);
    const end: usize = @intFromFloat(end_f);
    const f = first_f;
    if (lo > f) {
        const h = f + 1;
        const xm = (lo + h) * 0.5;
        meshCell(cells, w, @intCast(first), dy * (h - lo) / (hi - lo), xm - f);
        first += 1;
    }
    if (first < end) {
        // Preserve both additions to a shared cell, including their
        // rounding. Adjacent columns use exactly the same half.
        const half = dy / (hi - lo) * 0.5;
        for (cells[first + 1 .. end + 1]) |*v| v.* += half;
        for (cells[first + 2 .. end + 2]) |*v| v.* += half;
    }
    const l = end_f;
    if (end < w and hi > l) {
        const xm = (l + hi) * 0.5;
        meshCell(cells, w, @intCast(end), dy * (hi - l) / (hi - lo), xm - l);
    }
    return .{ lo, hi };
}

/// Puts `dy` in column `c`: the part `1 - frac` covers column c, and the
/// rest starts at column c + 1.
fn meshCell(cells: [*]f32, w: usize, c: i64, dy: f32, frac: f32) void {
    if (c < 0) {
        cells[0] += dy;
        return;
    }
    const u: usize = @intCast(c);
    if (u >= w) return;
    cells[u + 1] += dy * (1 - frac);
    cells[u + 2] += dy * frac;
}

fn isWhole(v: f32) bool {
    return @floor(v) == v and @abs(v) < 1 << 20;
}

/// For each u8 value T, whether `blend` of the texel T/255 with full alpha
/// gives T again, as the opaque fast path of `imageRow` needs.
const texel_exact = blk: {
    @setEvalBranchQuota(10000);
    var ok = true;
    for (0..256) |i| {
        const c: f32 = @as(f32, @floatFromInt(i)) / 255;
        const o: f32 = std.math.clamp(@round(c * 255 * 1 + 0 * 1), 0, 255);
        if (@as(u8, @intFromFloat(o)) != i) ok = false;
    }
    break :blk ok;
};

/// A row of pixels from the texels SRC, as `drawImage` draws each pixel
/// with the taps (1, 0, 0, 0). An opaque texel under full opacity is a
/// copy; the other texels go through `blend`.
fn imageRow(comptime alpha: bool, dst: []u8, src: []const u8, opacity: f32) void {
    const n = dst.len / 4;
    const copy = texel_exact and opacity == 1;
    for (0..n) |i| {
        const t = src[i * 4 ..][0..4];
        const d = dst[i * 4 ..][0..4];
        if (copy and t[3] == 255) {
            d[0] = t[0];
            d[1] = t[1];
            d[2] = t[2];
            if (alpha) d[3] = 255;
            continue;
        }
        var c: [4]f32 = undefined;
        inline for (0..4) |k| c[k] = @as(f32, @floatFromInt(t[k])) / 255;
        blend(alpha, d, .{ c[0], c[1], c[2] }, c[3] * opacity);
    }
}

/// Draws an image quad: a bilinear sample of the image page of the
/// atlas at each pixel center, with the straight average of the four
/// texels, as the filter of a GPU does it. The border of each image in
/// the page keeps the sample inside the image.
/// The texels that an image quad reads: the image page, or an external
/// image (`Ext`). Rows of `w` texels of RGBA. An image of the page has a
/// border of one texel that repeats its edge, so the reads of the page
/// stay one texel inside it. An external image has no border (`edge`):
/// its reads clamp to its last texel.
pub const Tex = struct { pixels: []const u8, w: usize, h: usize, edge: bool = false };

fn drawImage(comptime alpha: bool, q: *const Quad, tex: Tex, img: Image) void {
    const page = tex.pixels;
    if (page.len == 0 or tex.w < 2 or tex.h < 2) return;
    const b = bounds(q, 0, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const stride: usize = @as(usize, img.width) * 4;
    const sx = q.uv[2] / q.rect[2];
    const sy = q.uv[3] / q.rect[3];
    const tw: f32 = @floatFromInt(tex.w);
    const th: f32 = @floatFromInt(tex.h);
    // The last texel that a read starts at, and the end of a 1:1 read.
    const lx: f32 = if (tex.edge) tw - 1 else tw - 2;
    const ly: f32 = if (tex.edge) th - 1 else th - 2;
    const ex: f32 = if (tex.edge) tw else tw - 2;
    const ey: f32 = if (tex.edge) th else th - 2;
    // A quad at whole positions and sizes that shows the image at its own size
    // reads the texel under each pixel and no other, inside the page.
    const whole = sx == 1 and sy == 1 and isWhole(q.uv[0]) and isWhole(q.uv[1]) and
        isWhole(q.rect[0]) and isWhole(q.rect[1]) and isWhole(q.rect[2]) and isWhole(q.rect[3]) and
        q.uv[0] + (@as(f32, @floatFromInt(b[0])) - q.rect[0]) >= 0 and
        q.uv[0] + (@as(f32, @floatFromInt(b[2])) - q.rect[0]) <= ex and
        q.uv[1] + (@as(f32, @floatFromInt(b[1])) - q.rect[1]) >= 0 and
        q.uv[1] + (@as(f32, @floatFromInt(b[3])) - q.rect[1]) <= ey;
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const v = q.uv[1] + (@as(f32, @floatFromInt(y)) + 0.5 - q.rect[1]) * sy - 0.5;
        const ty = std.math.clamp(v, 0, ly);
        const y0: usize = @intFromFloat(@floor(ty));
        const y1: usize = @min(y0 + 1, tex.h - 1);
        const fy = ty - @floor(ty);
        var x = b[0];
        if (whole) {
            // One texel for each pixel: the weights are 1, 0, 0, 0.
            const trow = page[y0 * tex.w * 4 ..];
            const ox: usize = @intFromFloat(q.uv[0] + (@as(f32, @floatFromInt(x)) + 0.5 - q.rect[0]) - 0.5);
            imageRow(alpha, row[@as(usize, @intCast(x)) * 4 ..][0 .. @as(usize, @intCast(b[2] - x)) * 4], trow[ox * 4 ..], q.params[3]);
            continue;
        }
        if (q.params[0] > 0.5) {
            // Nearest: the one texel under the center of each pixel.
            const ny: usize = @intFromFloat(std.math.clamp(@floor(q.uv[1] + (@as(f32, @floatFromInt(y)) + 0.5 - q.rect[1]) * sy), 0, th - 1));
            while (x < b[2]) : (x += 1) {
                const nx: usize = @intFromFloat(std.math.clamp(@floor(q.uv[0] + (@as(f32, @floatFromInt(x)) + 0.5 - q.rect[0]) * sx), 0, tw - 1));
                const t = page[(ny * tex.w + nx) * 4 ..][0..4];
                if (t[3] == 0) continue;
                if (t[3] == 255 and q.params[3] == 1) {
                    // An opaque texel: the blend gives its bytes. An opaque
                    // target keeps its alpha, as in `blend`.
                    const d = row[@as(usize, @intCast(x)) * 4 ..][0..4];
                    d.* = .{ t[0], t[1], t[2], if (alpha) 255 else d[3] };
                    continue;
                }
                const c: [4]f32 = .{ @as(f32, @floatFromInt(t[0])) / 255, @as(f32, @floatFromInt(t[1])) / 255, @as(f32, @floatFromInt(t[2])) / 255, @as(f32, @floatFromInt(t[3])) / 255 };
                blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], .{ c[0], c[1], c[2] }, c[3] * q.params[3]);
            }
            continue;
        }
        while (x < b[2]) : (x += 1) {
            const u = q.uv[0] + (@as(f32, @floatFromInt(x)) + 0.5 - q.rect[0]) * sx - 0.5;
            const tx = std.math.clamp(u, 0, lx);
            const x0: usize = @intFromFloat(@floor(tx));
            const fx = tx - @floor(tx);
            const x1: usize = @min(x0 + 1, tex.w - 1);
            var c: [4]f32 = .{ 0, 0, 0, 0 };
            const taps = [_]struct { usize, usize, f32 }{
                .{ x0, y0, (1 - fx) * (1 - fy) }, .{ x1, y0, fx * (1 - fy) },
                .{ x0, y1, (1 - fx) * fy },       .{ x1, y1, fx * fy },
            };
            for (taps) |tap| {
                const t = page[(tap[1] * tex.w + tap[0]) * 4 ..][0..4];
                inline for (0..4) |k| c[k] += @as(f32, @floatFromInt(t[k])) / 255 * tap[2];
            }
            blend(alpha, row[@as(usize, @intCast(x)) * 4 ..][0..4], .{ c[0], c[1], c[2] }, c[3] * q.params[3]);
        }
    }
}

/// Draws QUADS over an image of the color CLEAR (straight alpha, 0 to
/// 1). An image with a clear alpha under 1 gets premultiplied alpha.
pub fn render(quads: []const Quad, clear: [4]f32, pages: Pages, out: Image) void {
    renderRegion(quads, clear, pages, out, .{ 0, 0, @intCast(out.width), @intCast(out.height) });
}

/// A rectangle of pixels: x0, y0, x1, y1, with x1 and y1 outside.
pub const Rect = [4]i32;

/// As `render`, for the pixels of REGION only. The other pixels keep their values.
pub fn renderRegion(quads: []const Quad, clear: [4]f32, pages: Pages, out: Image, region: Rect) void {
    renderRegionFrom(quads, clear, true, pages, out, region);
}

/// As `renderRegion`, with no clear when `cleared` is false: the quads
/// go over the pixels that REGION has, such as those that a GPU device
/// drew (`render/gpu/device.zig`). CLEAR still chooses the blend.
pub fn renderRegionFrom(quads: []const Quad, clear: [4]f32, cleared: bool, pages: Pages, out: Image, region: Rect) void {
    renderRegionBoxes(quads, &.{}, clear, cleared, pages, out, region);
}

/// The pixels that a quad can change, as `quadBounds` gives them, in 8
/// bytes. The list of them for a scene is small enough for the first cache
/// of a small CPU. The quads are not: each has `@sizeOf(Quad)` bytes.
pub const Box = [4]i16;

/// The box of a quad for an image of WIDTH by HEIGHT pixels.
pub fn boxOf(q: *const Quad, width: u32, height: u32) Box {
    const b = quadBounds(q, width, height);
    var out: Box = undefined;
    for (&out, b) |*o, v| o.* = std.math.lossyCast(i16, v);
    return out;
}

fn misses(b: Box, r: Rect) bool {
    return b[0] >= r[2] or b[2] <= r[0] or b[1] >= r[3] or b[3] <= r[1] or b[0] >= b[2] or b[1] >= b[3];
}

/// As `renderRegionFrom`, with the box of each quad in BOXES, or with an
/// empty BOXES. A renderer that cuts an image into many regions computes
/// the boxes once: then a region costs little for a quad outside it. An
/// image wider or higher than an i16 gets no boxes.
pub fn renderRegionBoxes(quads: []const Quad, boxes: []const Box, clear: [4]f32, cleared: bool, pages: Pages, out: Image, region: Rect) void {
    std.debug.assert(boxes.len == 0 or boxes.len == quads.len);
    const r: Rect = .{
        std.math.clamp(region[0], 0, @as(i32, @intCast(out.width))),
        std.math.clamp(region[1], 0, @as(i32, @intCast(out.height))),
        std.math.clamp(region[2], 0, @as(i32, @intCast(out.width))),
        std.math.clamp(region[3], 0, @as(i32, @intCast(out.height))),
    };
    if (r[2] <= r[0] or r[3] <= r[1]) return;
    if (occluderIn(quads, boxes, out, r)) |o| {
        // The pixels of the core get their color from the quad at o.at
        // and the quads after it. The four strips around the core get
        // each quad.
        const c = o.core;
        renderPart(quads[o.at..], if (boxes.len > 0) boxes[o.at..] else boxes, clear, false, pages, out, c);
        const strips = [4]Rect{ .{ r[0], r[1], r[2], c[1] }, .{ r[0], c[3], r[2], r[3] }, .{ r[0], c[1], c[0], c[3] }, .{ c[2], c[1], r[2], c[3] } };
        for (strips) |p| if (p[2] > p[0] and p[3] > p[1]) renderPart(quads, boxes, clear, cleared, pages, out, p);
        return;
    }
    renderPart(quads, boxes, clear, cleared, pages, out, r);
}

/// As `renderRegion`, with no quad left out: the clear and each quad. The
/// tests compare it with `renderRegion`.
pub fn renderRegionEach(quads: []const Quad, clear: [4]f32, pages: Pages, out: Image, region: Rect) void {
    const r: Rect = .{
        std.math.clamp(region[0], 0, @as(i32, @intCast(out.width))),
        std.math.clamp(region[1], 0, @as(i32, @intCast(out.height))),
        std.math.clamp(region[2], 0, @as(i32, @intCast(out.width))),
        std.math.clamp(region[3], 0, @as(i32, @intCast(out.height))),
    };
    if (r[2] <= r[0] or r[3] <= r[1]) return;
    renderPart(quads, &.{}, clear, true, pages, out, r);
}

/// Draws the quads into R, after a clear of R to CLEAR when `cleared`.
/// The alpha of CLEAR chooses the blend of an opaque or an alpha target.
fn renderPart(quads: []const Quad, boxes: []const Box, clear: [4]f32, cleared: bool, pages: Pages, out: Image, r: Rect) void {
    const cl: ?[4]f32 = if (cleared) clear else null;
    if (clear[3] >= 1) return renderWith(false, quads, boxes, cl, pages, out, r);
    renderWith(true, quads, boxes, cl, pages, out, r);
}

/// A box quad that sets each pixel of a part of a region to one color,
/// whatever the pixel had: `at` is its index, and `core` (inside the
/// region) has the pixels.
pub const Occluder = struct { at: usize, core: Rect };

/// The last quad whose solid core covers at least half of the region R,
/// or null. A quad before it changes no pixel of its core. The core is
/// the pixels that `drawBox` fills with `fillPixels`: an opaque box of one
/// color, the core rows, and the columns past the border and the radius.
pub fn occluder(quads: []const Quad, img: Image, r: Rect) ?Occluder {
    return occluderIn(quads, &.{}, img, r);
}

fn occluderIn(quads: []const Quad, boxes: []const Box, img: Image, r: Rect) ?Occluder {
    const need = @as(i64, r[2] - r[0]) * @as(i64, r[3] - r[1]);
    var i = quads.len;
    while (i > 0) {
        i -= 1;
        if (boxes.len > 0) {
            // The core is inside the box.
            const b = boxes[i];
            const w = @min(b[2], r[2]) - @max(b[0], r[0]);
            const h = @min(b[3], r[3]) - @max(b[1], r[1]);
            if (w <= 0 or h <= 0 or @as(i64, w) * @as(i64, h) * 2 < need) continue;
        }
        const q = &quads[i];
        if (q.kind != @backingInt(Kind.box)) continue;
        if (!sameColor(q) or !(q.fill[3] * q.params[3] >= 1)) continue;
        // The size first: most quads are small.
        if (@as(f64, q.rect[2]) * @as(f64, q.rect[3]) * 2 < @as(f64, @floatFromInt(need))) continue;
        const c = solidCore(q, img);
        const x0 = @max(c[0], r[0]);
        const y0 = @max(c[1], r[1]);
        const x1 = @min(c[2], r[2]);
        const y1 = @min(c[3], r[3]);
        if (x1 <= x0 or y1 <= y0) continue;
        if (@as(i64, x1 - x0) * @as(i64, y1 - y0) * 2 < need) continue;
        return .{ .at = i, .core = .{ x0, y0, x1, y1 } };
    }
    return null;
}

/// The pixels that `drawBox` sets with the color of an opaque flat box
/// alone: the core rows, in the columns [a0, a1) of `drawBox`.
pub fn solidCore(q: *const Quad, img: Image) Rect {
    const b = bounds(q, 1, img);
    var maxr: f32 = 0;
    var maxb: f32 = 0;
    for (q.radii) |v| maxr = @max(maxr, v);
    for (q.border) |v| maxb = @max(maxb, v);
    const m = 1 + maxr + maxb;
    const core_y0 = q.rect[1] + m;
    const core_y1 = q.rect[1] + q.rect[3] - m;
    const a0: i32 = std.math.clamp(pxCeil(q.rect[0] + 1 + maxb - 0.5), b[0], b[2]);
    const a1: i32 = std.math.clamp(pxCeil(q.rect[0] + q.rect[2] - 1 - maxb - 0.5), a0, b[2]);
    // The rows with the test of `drawBox`, from a first guess.
    var y0: i32 = std.math.clamp(pxCeil(core_y0 - 0.5), b[1], b[3]);
    var y1: i32 = std.math.clamp(pxCeil(core_y1 - 0.5), y0, b[3]);
    const core = struct {
        fn row(y: i32, c0: f32, c1: f32) bool {
            const py = @as(f32, @floatFromInt(y)) + 0.5;
            return py >= c0 and py < c1;
        }
    }.row;
    while (y0 < y1 and !core(y0, core_y0, core_y1)) y0 += 1;
    while (y1 > y0 and !core(y1 - 1, core_y0, core_y1)) y1 -= 1;
    return .{ a0, y0, a1, y1 };
}

fn renderWith(comptime alpha: bool, quads: []const Quad, boxes: []const Box, clear: ?[4]f32, pages: Pages, out: Image, r: Rect) void {
    const stride: usize = @as(usize, out.width) * 4;
    if (clear) |cl| {
        const ca: f32 = if (alpha) std.math.clamp(cl[3], 0, 1) else 1;
        const px = [4]u8{ byte(cl[0] * ca * 255), byte(cl[1] * ca * 255), byte(cl[2] * ca * 255), byte(ca * 255) };
        var y = r[1];
        while (y < r[3]) : (y += 1) {
            const row = out.pixels[@as(usize, @intCast(y)) * stride ..][@as(usize, @intCast(r[0])) * 4 .. @as(usize, @intCast(r[2])) * 4];
            fillPixels(row, px);
        }
    }
    // The integer raster (docs/dev/raster-spec.md): each tile of the
    // region, each quad cut to it, lowered to primitives and run. A quad
    // whose lowering does not fit the scratch memory draws with the float
    // code below, for that tile.
    //
    // The loop goes over bands of one row of tiles. In a band, each quad
    // is tested once, then cut to each tile that it covers: a scene of
    // many small quads costs no test of each quad in each tile. The tiles
    // do not overlap, so each tile still takes its quads in the order of
    // the scene, and the pixels are the same as with a loop over tiles.
    var scratch: [tile_scratch]u8 align(4) = undefined;
    const t: prim.Target = .{ .pixels = out.pixels, .width = out.width, .height = out.height };
    for (quads, 0..) |*q0, i| {
        if (boxes.len > 0 and misses(boxes[i], r)) continue;
        // A sharp box of one color on whole pixels is one fill of its
        // pixels: no lowering, no tiles.
        if (lowering.fillWhole(alpha, q0, out, r)) continue;
        // The columns and the rows of the quad in the region: its clip,
        // and its box when the boxes are known.
        var cx0 = q0.clip[0];
        var cx1 = q0.clip[0] + q0.clip[2];
        var cy0 = q0.clip[1];
        var cy1 = q0.clip[1] + q0.clip[3];
        if (boxes.len > 0) {
            cx0 = @max(cx0, @as(f32, @floatFromInt(boxes[i][0])));
            cx1 = @min(cx1, @as(f32, @floatFromInt(boxes[i][2])));
            cy0 = @max(cy0, @as(f32, @floatFromInt(boxes[i][1])));
            cy1 = @min(cy1, @as(f32, @floatFromInt(boxes[i][3])));
        }
        cy0 = @max(cy0, @as(f32, @floatFromInt(r[1])));
        cy1 = @min(cy1, @as(f32, @floatFromInt(r[3])));
        if (!(cy1 > cy0)) continue;
        // Build the bounds only for a mesh that spans several tiles.
        var index: triangles.Groups = undefined;
        const groups = blk: {
            if (q0.kind != @backingInt(Kind.mesh) or q0.mesh[1] < 96) break :blk null;
            const width = @min(cx1, @as(f32, @floatFromInt(r[2]))) - @max(cx0, @as(f32, @floatFromInt(r[0])));
            if (width <= 2 * tile_side and cy1 - cy0 <= 2 * tile_side) break :blk null;
            const first: usize = q0.mesh[0];
            if (first > pages.mesh_idx.len or q0.mesh[1] > pages.mesh_idx.len - first) break :blk null;
            break :blk index.build(pages.mesh_idx[first..][0..q0.mesh[1]], pages.mesh_pts);
        };
        // Each band of one row of tiles that the quad covers.
        var ty = r[1] + @divFloor(@as(i32, @intFromFloat(@floor(cy0))) - r[1], tile_side) * tile_side;
        while (ty < r[3] and @as(f32, @floatFromInt(ty)) < cy1) : (ty += tile_side) {
            const band: Rect = .{ r[0], ty, r[2], @min(ty + tile_side, r[3]) };
            const fy0: f32 = @floatFromInt(band[1]);
            const fy1: f32 = @floatFromInt(band[3]);
            const lo = @max(cx0, @as(f32, @floatFromInt(band[0])));
            const hi = @min(cx1, @as(f32, @floatFromInt(band[2])));
            if (!(hi > lo) or !(@min(q0.clip[1] + q0.clip[3], fy1) > @max(q0.clip[1], fy0))) continue;
            const k0: i32 = @divFloor(@as(i32, @intFromFloat(@floor(lo))) - band[0], tile_side);
            const k1: i32 = @divFloor(@as(i32, @intFromFloat(@ceil(hi))) - 1 - band[0], tile_side);
            var k = k0;
            while (k <= k1) : (k += 1) {
                const tx = band[0] + k * tile_side;
                const tr: Rect = .{ tx, band[1], @min(tx + tile_side, band[2]), band[3] };
                if (boxes.len > 0 and misses(boxes[i], tr)) continue;
                const fx0: f32 = @floatFromInt(tr[0]);
                const fx1: f32 = @floatFromInt(tr[2]);
                const x0 = @max(q0.clip[0], fx0);
                const y0 = @max(q0.clip[1], fy0);
                const x1 = @min(q0.clip[0] + q0.clip[2], fx1);
                const y1 = @min(q0.clip[1] + q0.clip[3], fy1);
                if (!(x1 > x0 and y1 > y0)) continue;
                var cut = q0.*;
                cut.clip = .{ x0, y0, x1 - x0, y1 - y0 };
                var o: lowering.Out = .{ .mem = &scratch, .groups = groups };
                if (lowering.lower(&cut, pages, out, &o)) {
                    prim.runAll(alpha, o.slice(), t, tr);
                } else drawFloat(alpha, &cut, pages, out);
            }
        }
    }
}

/// The side of a tile of the integer raster, as the tiles of the V3D.
pub const tile_side = 64;
/// The scratch memory of the lowering of one quad in one tile: a texture
/// of the tile and two masks, and a table of a gradient.
const tile_scratch = tile_side * tile_side * 6 + 4096;

/// Draws Q with the float code of its kind.
fn drawFloat(comptime alpha: bool, q: *const Quad, pages: Pages, out: Image) void {
    switch (@as(Kind, @fromBackingInt(@intCast(q.kind)))) {
        .box => drawBox(alpha, q, out),
        .shadow => drawShadow(alpha, q, out),
        .glyph => if (pages.glyphs.len > 0) drawGlyph(alpha, q, pages, out),
        .image => if (pages.images.len > 0) drawImage(alpha, q, pages.imageTex(), out),
        .ext => if (pages.ext(q.mesh[0])) |e| drawImage(alpha, q, e, out),
        .hole => drawHole(q, out),
        .mesh => if (pages.mesh_idx.len > 0) drawMesh(alpha, q, pages, out),
        .ramp => if (pages.images.len > 0) drawRamp(alpha, q, pages, out),
    }
}

/// The float raster of the quads, kept for the tests that compare the
/// integer raster with it.
pub fn renderFloat(comptime alpha: bool, quads: []const Quad, boxes: []const Box, pages: Pages, out: Image, r: Rect) void {
    const whole = r[0] == 0 and r[1] == 0 and r[2] == out.width and r[3] == out.height;
    const rx0: f32 = @floatFromInt(r[0]);
    const ry0: f32 = @floatFromInt(r[1]);
    const rx1: f32 = @floatFromInt(r[2]);
    const ry1: f32 = @floatFromInt(r[3]);
    for (quads, 0..) |*q0, i| {
        if (boxes.len > 0 and misses(boxes[i], r)) continue;
        var cut: Quad = undefined;
        const q: *const Quad = if (whole) q0 else blk: {
            // The clip cut to the region. The clip edges are whole numbers.
            const x0 = @max(q0.clip[0], rx0);
            const y0 = @max(q0.clip[1], ry0);
            const x1 = @min(q0.clip[0] + q0.clip[2], rx1);
            const y1 = @min(q0.clip[1] + q0.clip[3], ry1);
            if (!(x1 > x0 and y1 > y0)) continue;
            cut = q0.*;
            cut.clip = .{ x0, y0, x1 - x0, y1 - y0 };
            break :blk &cut;
        };
        drawFloat(alpha, q, pages, out);
    }
}

pub const fillPixels = prim.fillPixels;

/// Whether two quads have the same bytes.
pub fn sameQuad(a: *const Quad, b: *const Quad) bool {
    return std.mem.eql(u8, std.mem.asBytes(a), std.mem.asBytes(b));
}

/// The pixels that a quad can change in an image of WIDTH by HEIGHT, as
/// x0, y0, x1, y1. An empty rectangle has x1 <= x0 or y1 <= y0.
pub fn quadBounds(q: *const Quad, width: u32, height: u32) Rect {
    const img: Image = .{ .width = width, .height = height, .pixels = &.{} };
    return switch (@as(Kind, @fromBackingInt(@intCast(q.kind)))) {
        .box => bounds(q, 1, img),
        .shadow => bounds(q, @max(q.params[2], 1) + 1, img),
        .glyph, .image, .ext => bounds(q, 0, img),
        .hole => bounds(q, 1, img),
        .mesh => bounds(q, 1, img),
        .ramp => bounds(q, 1, img),
    };
}

test "raster: a round box in spans equals the coverage of each pixel" {
    const w = 260;
    const h = 200;
    var prng = std.Random.DefaultPrng.init(0xc1);
    const rnd = prng.random();
    const a = try std.testing.allocator.alloc(u8, w * h * 4);
    defer std.testing.allocator.free(a);
    const b = try std.testing.allocator.alloc(u8, w * h * 4);
    defer std.testing.allocator.free(b);
    for (0..300) |round| {
        var q = std.mem.zeroes(Quad);
        q.kind = @backingInt(Kind.box);
        const size = 30 + rnd.float(f32) * 200;
        // Circles, capsules, and boxes with one radius for each corner, at
        // whole, half, and free places.
        const steps: f32 = if (round % 3 == 0) 1 else 2;
        const free = round % 3 == 2;
        const x = rnd.float(f32) * 60 - 20;
        const y = rnd.float(f32) * 40 - 20;
        q.rect = .{ x, y, size, if (round % 4 == 3) size * 0.6 else size };
        if (!free) for (&q.rect) |*v| {
            v.* = @round(v.* * steps) / steps;
        };
        for (&q.radii) |*v| v.* = if (round % 5 == 4) rnd.float(f32) * size * 0.5 else size * 0.5;
        const bw = @floor(rnd.float(f32) * 5);
        q.border = .{ bw, bw, bw, bw };
        if (round % 7 == 6) q.border[3] += 2;
        q.shape = if (round % 6 == 5) 1 else 0;
        q.clip = .{ 10, 5, w - 20, h - 10 };
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), if (round % 2 == 0) 1 else rnd.float(f32) };
        q.fill2 = if (round % 8 == 7) .{ 0.1, 0.9, 0.4, 1 } else q.fill;
        q.border_color = .{ 0.9, 0.2, 0.3, if (round % 3 == 0) 0.5 else 1 };
        q.params = .{ 0.6, 0.8, 0, 1 };
        const alpha = round % 2 == 1;
        rnd.bytes(a);
        // An opaque target has 255 in each alpha byte.
        if (!alpha) for (0..w * h) |i| {
            a[i * 4 + 3] = 255;
        };
        @memcpy(b, a);
        const flat = sameColor(&q);
        const img: Image = .{ .width = w, .height = h, .pixels = a };
        if (alpha) drawBox(true, &q, img) else drawBox(false, &q, img);
        const r = bounds(&q, 1, img);
        var py = r[1];
        while (py < r[3]) : (py += 1) {
            var px = r[0];
            while (px < r[2]) : (px += 1) {
                const dst = b[(@as(usize, @intCast(py)) * w + @as(usize, @intCast(px))) * 4 ..][0..4];
                if (alpha) boxPixel(true, &q, dst, px, py, flat) else boxPixel(false, &q, dst, px, py, flat);
            }
        }
        try std.testing.expectEqualSlices(u8, b, a);
    }
}

/// The point (x, y) through the affine map M: a, b, c, d, e, f as in CSS,
/// x' = a x + c y + e and y' = b x + d y + f.
pub fn mapPoint(m: [6]f32, x: f32, y: f32) [2]f32 {
    return .{ m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5] };
}

/// Draws Q through the affine map FWD (from the space of the quad to the
/// target), whose inverse is INV, cut to CLIP in the target: for each
/// pixel of the box of the mapped quad, the center goes back through INV,
/// and the code of the kind gives the color at that point of the quad. The
/// clip of the quad applies before the map. The GPU path of a node with
/// a map (shaders/quad.frag) does the same. A ramp and a mesh have no
/// point form and draw nothing here; `mappedKind` says which kinds draw.
pub fn drawMapped(comptime alpha: bool, q: *const Quad, fwd: [6]f32, inv: [6]f32, clip: [4]f32, pages: Pages, img: Image) void {
    const pad: f32 = if (q.kind == @backingInt(Kind.shadow)) @max(q.params[2], 1) + 1 else 1;
    const x0 = @max(q.rect[0] - pad, q.clip[0]);
    const y0 = @max(q.rect[1] - pad, q.clip[1]);
    const x1 = @min(q.rect[0] + q.rect[2] + pad, q.clip[0] + q.clip[2]);
    const y1 = @min(q.rect[1] + q.rect[3] + pad, q.clip[1] + q.clip[3]);
    if (!(x1 > x0 and y1 > y0)) return;
    var lo: [2]f32 = .{ std.math.inf(f32), std.math.inf(f32) };
    var hi: [2]f32 = .{ -std.math.inf(f32), -std.math.inf(f32) };
    for ([4][2]f32{ .{ x0, y0 }, .{ x1, y0 }, .{ x1, y1 }, .{ x0, y1 } }) |c| {
        const p = mapPoint(fwd, c[0], c[1]);
        lo = .{ @min(lo[0], p[0]), @min(lo[1], p[1]) };
        hi = .{ @max(hi[0], p[0]), @max(hi[1], p[1]) };
    }
    const w: i32 = @intCast(img.width);
    const h: i32 = @intCast(img.height);
    const bx0 = std.math.clamp(pxFloor(@max(lo[0], clip[0])), 0, w);
    const by0 = std.math.clamp(pxFloor(@max(lo[1], clip[1])), 0, h);
    const bx1 = std.math.clamp(pxCeil(@min(hi[0], clip[0] + clip[2])), 0, w);
    const by1 = std.math.clamp(pxCeil(@min(hi[1], clip[1] + clip[3])), 0, h);
    const stride: usize = @as(usize, img.width) * 4;
    var y = by0;
    while (y < by1) : (y += 1) {
        const row = img.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        var x = bx0;
        while (x < bx1) : (x += 1) {
            const p = mapPoint(inv, @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5);
            if (!(p[0] >= q.clip[0] and p[0] < q.clip[0] + q.clip[2] and p[1] >= q.clip[1] and p[1] < q.clip[1] + q.clip[3])) continue;
            mappedPixel(alpha, q, pages, row[@as(usize, @intCast(x)) * 4 ..][0..4], p[0], p[1]);
        }
    }
}

/// Whether `drawMapped` draws a quad of kind K.
pub fn mappedKind(k: u32) bool {
    return switch (@as(Kind, @fromBackingInt(@intCast(k)))) {
        .box, .shadow, .hole, .glyph, .image, .ext => true,
        .mesh, .ramp => false,
    };
}

/// The color of Q at the point (px, py) of its space, blended into DST.
fn mappedPixel(comptime alpha: bool, q: *const Quad, pages: Pages, dst: []u8, px: f32, py: f32) void {
    switch (@as(Kind, @fromBackingInt(@intCast(q.kind)))) {
        .box => {
            const c = boxCoverage(q, px, py);
            const opacity = q.params[3];
            if (c.fill > 0) {
                const col = boxColor(q, px, py);
                blend(alpha, dst, rgbOf(col), col[3] * c.fill * opacity);
            }
            if (c.border > 0) blend(alpha, dst, rgbOf(q.border_color), q.border_color[3] * c.border * opacity);
        },
        .shadow => blend(alpha, dst, rgbOf(q.fill), q.fill[3] * shadowCoverage(q, px, py) * q.params[3]),
        .hole => {
            const cov = clamp01(0.5 - roundedDistance(px, py, q.rect, q.radii));
            if (!(cov > 0)) return;
            const k = 1 - cov;
            for (dst[0..4]) |*c| c.* = byte(@as(f32, @floatFromInt(c.*)) * k);
        },
        .glyph => {
            if (pages.glyphs.len == 0) return;
            // The texel under the point; a subpixel glyph gives the mean
            // of its three texels, as on a target with alpha.
            const tx = @floor(px - q.rect[0]);
            const ty = @floor(py - q.rect[1]);
            if (tx < 0 or ty < 0 or tx >= q.uv[2] or ty >= q.uv[3]) return;
            const row: usize = @as(usize, @intFromFloat(q.uv[1] + ty)) * pages.size;
            const cov: f32 = if (q.mesh[0] == 1) blk: {
                const t = pages.glyphs[row + @as(usize, @intFromFloat(q.uv[0] + tx * 3)) ..][0..3];
                break :blk (@as(f32, @floatFromInt(t[0])) + @as(f32, @floatFromInt(t[1])) + @as(f32, @floatFromInt(t[2]))) / (3 * 255);
            } else @as(f32, @floatFromInt(pages.glyphs[row + @as(usize, @intFromFloat(q.uv[0] + tx))])) / 255;
            blend(alpha, dst, rgbOf(q.fill), q.fill[3] * cov * q.params[3]);
        },
        .image, .ext => {
            const tex: Tex = if (q.kind == @backingInt(Kind.ext))
                (pages.ext(q.mesh[0]) orelse return)
            else
                pages.imageTex();
            if (tex.pixels.len == 0 or tex.w < 2 or tex.h < 2) return;
            if (px < q.rect[0] or py < q.rect[1] or px >= q.rect[0] + q.rect[2] or py >= q.rect[1] + q.rect[3]) return;
            const c = texelAt(q, tex, px, py);
            blend(alpha, dst, .{ c[0], c[1], c[2] }, c[3] * q.params[3]);
        },
        .mesh, .ramp => {},
    }
}

/// The color of the image of Q at the point (px, py), straight alpha in
/// 0..1: the nearest texel when params[0] is set, else a bilinear read,
/// as `drawImage` reads.
fn texelAt(q: *const Quad, tex: Tex, px: f32, py: f32) [4]f32 {
    const sx = q.uv[2] / q.rect[2];
    const sy = q.uv[3] / q.rect[3];
    const tw: f32 = @floatFromInt(tex.w);
    const th: f32 = @floatFromInt(tex.h);
    const u = q.uv[0] + (px - q.rect[0]) * sx;
    const v = q.uv[1] + (py - q.rect[1]) * sy;
    var c: [4]f32 = .{ 0, 0, 0, 0 };
    if (q.params[0] > 0.5) {
        const nx: usize = @intFromFloat(std.math.clamp(@floor(u), 0, tw - 1));
        const ny: usize = @intFromFloat(std.math.clamp(@floor(v), 0, th - 1));
        const t = tex.pixels[(ny * tex.w + nx) * 4 ..][0..4];
        inline for (0..4) |k| c[k] = @as(f32, @floatFromInt(t[k])) / 255;
        return c;
    }
    const lx: f32 = if (tex.edge) tw - 1 else tw - 2;
    const ly: f32 = if (tex.edge) th - 1 else th - 2;
    const tx = std.math.clamp(u - 0.5, 0, lx);
    const ty = std.math.clamp(v - 0.5, 0, ly);
    const x0: usize = @intFromFloat(@floor(tx));
    const y0: usize = @intFromFloat(@floor(ty));
    const x1: usize = @min(x0 + 1, tex.w - 1);
    const y1: usize = @min(y0 + 1, tex.h - 1);
    const fx = tx - @floor(tx);
    const fy = ty - @floor(ty);
    const taps = [_]struct { usize, usize, f32 }{
        .{ x0, y0, (1 - fx) * (1 - fy) }, .{ x1, y0, fx * (1 - fy) },
        .{ x0, y1, (1 - fx) * fy },       .{ x1, y1, fx * fy },
    };
    for (taps) |tap| {
        const t = tex.pixels[(tap[1] * tex.w + tap[0]) * 4 ..][0..4];
        inline for (0..4) |k| c[k] += @as(f32, @floatFromInt(t[k])) / 255 * tap[2];
    }
    return c;
}

test "raster: a tile of a mesh of many triangles has the coverage of the same columns of the whole mesh" {
    // 600 thin triangles across 128 columns: each row has more than a
    // list holds, so the whole mesh takes the rows one by one, and a
    // tile lists only the triangles at its columns.
    const n = 600;
    var pts: [n * 3][6]f32 = undefined;
    var idx: [n * 3]u32 = undefined;
    for (0..n) |t| {
        const x: f32 = @as(f32, @floatFromInt(t)) * 128.0 / n;
        const y: f32 = @floatFromInt(t % 7);
        pts[t * 3] = .{ x, y, 0, 0, 0, 0 };
        pts[t * 3 + 1] = .{ x + 0.9, y + 0.3, 0, 0, 0, 0 };
        pts[t * 3 + 2] = .{ x + 0.4, y + 9.5, 0, 0, 0, 0 };
        for (0..3) |k| idx[t * 3 + k] = @intCast(t * 3 + k);
    }
    const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &idx };
    var q = std.mem.zeroes(Quad);
    q.kind = @backingInt(Kind.mesh);
    q.mesh = .{ 0, n * 3 };
    var whole: [128 * 16]u8 = undefined;
    _ = meshCoverage(&q, pages, .{ 0, 0, 128, 16 }, &whole);
    var tile: [64 * 16]u8 = undefined;
    _ = meshCoverage(&q, pages, .{ 64, 0, 128, 16 }, &tile);
    var some = false;
    for (0..16) |y| for (0..64) |x| {
        try std.testing.expectEqual(whole[y * 128 + 64 + x], tile[y * 64 + x]);
        some = some or tile[y * 64 + x] != 0;
    };
    try std.testing.expect(some);
}

test "raster: a line of a very large length costs its columns in the tile" {
    // A band from x = 10 to the far point, 2 pixels high at the start. With
    // a step for each column of the line, the test does not end.
    var last: [64 * 16]u8 = undefined;
    for ([_]f32{ 1e5, 1e12, 1e30 }, 0..) |far, n| {
        for ([_]bool{ false, true }) |left| {
            const x0: f32 = if (left) 54 else 10;
            const x1: f32 = if (left) -far else far;
            const pts = [_][6]f32{ .{ x0, 4, 0, 0, 0, 0 }, .{ x0, 6, 0, 0, 0, 0 }, .{ x1, 5, 0, 0, 0, 0 } };
            const idx = [_]u32{ 0, 1, 2 };
            const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &idx };
            var q = std.mem.zeroes(Quad);
            q.kind = @backingInt(Kind.mesh);
            q.mesh = .{ 0, 3 };
            var mask: [64 * 16]u8 = undefined;
            _ = meshCoverage(&q, pages, .{ 0, 0, 64, 16 }, &mask);
            // The rows 4 and 5 are full from the start of the band on.
            for (4..6) |y| for (0..64) |x| {
                const in = if (left) x < 54 else x >= 10;
                const m = mask[y * 64 + x];
                try std.testing.expect(if (in) m >= 254 else m == 0);
            };
            if (n == 0 and left) last = mask;
            if (n > 0 and left) try std.testing.expectEqualSlices(u8, &last, &mask);
        }
    }
}

/// The coverage of `meshCoverage` with a sum over each full row, as its
/// reference.
fn fullCoverage(q: *const Quad, pages: Pages, b: [4]i32, mask: []u8) void {
    const idx = pages.mesh_idx[q.mesh[0]..][0..q.mesh[1]];
    const w: usize = @intCast(b[2] - b[0]);
    const fx0: f32 = @floatFromInt(b[0]);
    var cells: [mesh_cols + 2]f32 = undefined;
    var y = b[1];
    while (y < b[3]) : (y += 1) {
        const fy: f32 = @floatFromInt(y);
        @memset(cells[0 .. w + 2], 0);
        var t: usize = 0;
        while (t + 2 < idx.len) : (t += 3) {
            const tri = triOf(idx, pages.mesh_pts, t) orelse continue;
            if (tri.top >= fy + 1 or tri.bot <= fy or tri.right <= fx0 or tri.left >= fx0 + @as(f32, @floatFromInt(w))) continue;
            _ = meshEdge(&cells, w, fx0, fy, tri.p[0], tri.p[1]);
            _ = meshEdge(&cells, w, fx0, fy, tri.p[1], tri.p[2]);
            _ = meshEdge(&cells, w, fx0, fy, tri.p[2], tri.p[0]);
        }
        var sum: f32 = cells[0];
        for (mask[@as(usize, @intCast(y - b[1])) * w ..][0..w], 0..) |*m, i| {
            sum += cells[i + 1];
            m.* = coverByte(sum);
        }
    }
}

fn meshQuad(rect: [4]f32, count: u32) Quad {
    return .{ .rect = rect, .clip = rect, .radii = @splat(0), .border = @splat(0), .fill = .{ 0, 0, 0, 1 }, .fill2 = .{ 0, 0, 0, 1 }, .border_color = @splat(0), .uv = @splat(0), .params = .{ 0, 0, 0, 1 }, .kind = @backingInt(Kind.mesh), .mesh = .{ 0, count } };
}

test "raster: the coverage of a mesh by spans equals a sum over each full row" {
    var prng = std.Random.DefaultPrng.init(2474);
    const rnd = prng.random();
    var pts: [12][6]f32 = undefined;
    var idx: [18]u32 = undefined;
    var got: [tile_side * tile_side]u8 = undefined;
    var want: [tile_side * tile_side]u8 = undefined;
    var empty: usize = 0;
    for (0..20000) |n| {
        // From small triangles to bands far larger than the tile, some
        // with points on whole pixels.
        const size: f32 = switch (n % 4) {
            0 => 20,
            1 => 100,
            2 => 700,
            else => 5000,
        };
        for (&pts) |*p| {
            p.* = @splat(0);
            p[0] = (rnd.float(f32) - 0.5) * size + 232;
            p[1] = (rnd.float(f32) - 0.5) * size + 160;
            if (n % 5 == 0) p.* = .{ @round(p[0]), @round(p[1]), 0, 0, 0, 0 };
        }
        for (&idx) |*i| i.* = rnd.uintLessThan(u32, pts.len);
        const count: u32 = 3 * rnd.intRangeAtMost(u32, 1, 6);
        const q = meshQuad(.{ 0, 0, 512, 512 }, count);
        const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &idx };
        const w = rnd.intRangeAtMost(i32, 1, tile_side);
        const b: [4]i32 = .{ 200, 130, 200 + w, 130 + tile_side };
        const len: usize = @intCast(w * tile_side);
        const box = meshCoverage(&q, pages, b, &got);
        fullCoverage(&q, pages, b, &want);
        try std.testing.expectEqualSlices(u8, want[0..len], got[0..len]);
        // The box holds each pixel that is not 0, and touches one on each
        // side.
        var c: ?[4]i32 = null;
        for (want[0..len], 0..) |v, i| if (v != 0) {
            const x = b[0] + @as(i32, @intCast(i % @as(usize, @intCast(w))));
            const y = b[1] + @as(i32, @intCast(i / @as(usize, @intCast(w))));
            c = if (c) |o| .{ @min(o[0], x), @min(o[1], y), @max(o[2], x + 1), @max(o[3], y + 1) } else .{ x, y, x + 1, y + 1 };
        };
        try std.testing.expectEqual(c, box);
        if (c == null) empty += 1;
    }
    try std.testing.expect(empty > 1000 and empty < 19000);
}

test "raster: a slanted band costs the tiles that it crosses, not its bounds" {
    // A band 19 pixels wide from corner to corner of 1024 by 1024 pixels.
    const pts = [_][6]f32{ .{ 1024, 0, 0, 0, 0, 0 }, .{ 1024, 27, 0, 0, 0, 0 }, .{ 27, 1024, 0, 0, 0, 0 }, .{ 0, 1024, 0, 0, 0, 0 } };
    const idx = [_]u32{ 0, 1, 2, 0, 2, 3 };
    const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &idx };
    const n = 1024 / tile_side;
    var scratch: [tile_scratch]u8 align(4) = undefined;
    var pixels: [4]u8 = undefined;
    const img: Image = .{ .width = 1024, .height = 1024, .pixels = &pixels };
    var tiles: usize = 0;
    var area: usize = 0;
    var walked: usize = 0;
    for (0..n) |ty| for (0..n) |tx| {
        var q = meshQuad(.{ 0, 0, 1024, 1024 }, idx.len);
        q.clip = .{ @floatFromInt(tx * tile_side), @floatFromInt(ty * tile_side), tile_side, tile_side };
        // A tile that the band does not come near stops before its rows.
        const b: Rect = .{ @intCast(tx * tile_side), @intCast(ty * tile_side), @intCast((tx + 1) * tile_side), @intCast((ty + 1) * tile_side) };
        const t0 = triOf(&idx, &pts, 0).?;
        const t1 = triOf(&idx, &pts, 3).?;
        if (!clearOf(&t0, b) or !clearOf(&t1, b)) walked += 1;
        var o: lowering.Out = .{ .mem = &scratch };
        try std.testing.expect(lowering.lower(&q, pages, img, &o));
        if (o.slice().len > 0) tiles += 1;
        for (o.slice()) |p| area += @as(usize, p.x1 - p.x0) * (p.y1 - p.y0);
    };
    // The diagonal has 16 tiles, and the band also crosses the 15 next to
    // them. The bounds have 256 tiles and 1048576 pixels.
    try std.testing.expectEqual(2 * n - 1, tiles);
    try std.testing.expect(walked <= 3 * n);
    try std.testing.expect(area < 1024 * 1024 / 12);
}

/// Draws random meshes with triangles that overlap, translucent fills, and
/// an opacity, on a target of 256 by 192 pixels, and compares each pixel
/// with a full mask of each tile and the reference blend.
fn overlapCase(comptime alpha: bool, seed: u64) !void {
    const W = 256;
    const H = 192;
    var prng = std.Random.DefaultPrng.init(seed);
    const rnd = prng.random();
    const a = try std.testing.allocator.alloc(u8, W * H * 4);
    defer std.testing.allocator.free(a);
    const b = try std.testing.allocator.alloc(u8, W * H * 4);
    defer std.testing.allocator.free(b);
    rnd.bytes(a);
    // An opaque target has the alpha 255 from its clear.
    if (!alpha) for (0..W * H) |i| {
        a[i * 4 + 3] = 255;
    };
    @memcpy(b, a);
    const img: Image = .{ .width = W, .height = H, .pixels = b };
    var pts: [12][6]f32 = undefined;
    var idx: [18]u32 = undefined;
    var mask: [tile_side * tile_side]u8 = undefined;
    for (0..60) |n| {
        const size: f32 = if (n % 3 == 0) 60 else if (n % 3 == 1) 400 else 3000;
        for (&pts) |*p| p.* = .{ (rnd.float(f32) - 0.5) * size + 128, (rnd.float(f32) - 0.5) * size + 96, 0, 0, 0, 0 };
        for (&idx) |*i| i.* = rnd.uintLessThan(u32, pts.len);
        var q = meshQuad(.{ 0, 0, W, H }, idx.len);
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), if (n % 4 == 0) 1 else rnd.float(f32) };
        q.fill2 = q.fill;
        q.params[3] = if (n % 2 == 0) 1 else rnd.float(f32);
        const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &idx };
        renderWith(alpha, &.{q}, &.{}, null, pages, img, .{ 0, 0, W, H });
        var y: i32 = 0;
        while (y < H) : (y += tile_side) {
            var x: i32 = 0;
            while (x < W) : (x += tile_side) {
                const r: Rect = .{ x, y, x + tile_side, y + tile_side };
                fullCoverage(&q, pages, r, &mask);
                const p: prim.Prim = .{
                    .x0 = @intCast(r[0]),
                    .y0 = @intCast(r[1]),
                    .x1 = @intCast(r[2]),
                    .y1 = @intCast(r[3]),
                    .kind = .mask,
                    .a = byte(q.fill[3] * q.params[3] * 255),
                    .color = .{ byte(q.fill[0] * 255), byte(q.fill[1] * 255), byte(q.fill[2] * 255), 0 },
                    .m_addr = @intFromPtr(&mask),
                    .m_sx = 1,
                    .m_sy = tile_side,
                };
                prim.refRun(alpha, &p, .{ .pixels = a, .width = W, .height = H }, r);
            }
        }
        try std.testing.expectEqualSlices(u8, a, b);
    }
}

test "raster: a tile with more triangles than a list holds equals a sum over each full row" {
    // A dense line: its triangles go once to all their rows.
    const n = 3500;
    const gpa = std.testing.allocator;
    const pts = try gpa.alloc([6]f32, n * 3);
    defer gpa.free(pts);
    const idx = try gpa.alloc(u32, n * 3);
    defer gpa.free(idx);
    var prng = std.Random.DefaultPrng.init(2470);
    const rnd = prng.random();
    for (0..n) |t| {
        const x = 190 + rnd.float(f32) * 90;
        const y = 120 + rnd.float(f32) * 80;
        const tall: f32 = if (t % 3 == 0) 300 else 4;
        for (pts[t * 3 ..][0..3]) |*p| {
            p.* = @splat(0);
            p[0] = x + rnd.float(f32) * 2;
            p[1] = y + (rnd.float(f32) - 0.5) * tall;
        }
        for (0..3) |k| idx[t * 3 + k] = @intCast(t * 3 + k);
    }
    const q = meshQuad(.{ 0, 0, 512, 512 }, n * 3);
    const pages: Pages = .{ .mesh_pts = pts, .mesh_idx = idx };
    var got: [130 * 100]u8 = undefined;
    var want: [130 * 100]u8 = undefined;
    for ([_][4]i32{ .{ 200, 130, 200 + tile_side, 130 + tile_side }, .{ 201, 131, 230, 190 }, .{ 180, 100, 180 + tile_side, 124 }, .{ 170, 105, 300, 205 } }) |b| {
        const len: usize = @intCast((b[2] - b[0]) * (b[3] - b[1]));
        const box = meshCoverage(&q, pages, b, &got).?;
        fullCoverage(&q, pages, b, &want);
        try std.testing.expectEqualSlices(u8, want[0..len], got[0..len]);
        // The box holds each pixel that is not 0, and no smaller one does.
        var full: [4]i32 = .{ b[2], b[3], b[0], b[1] };
        const w: usize = @intCast(b[2] - b[0]);
        for (want[0..len], 0..) |v, k| if (v != 0) {
            const x = b[0] + @as(i32, @intCast(k % w));
            const y = b[1] + @as(i32, @intCast(k / w));
            full = .{ @min(full[0], x), @min(full[1], y), @max(full[2], x + 1), @max(full[3], y + 1) };
        };
        try std.testing.expectEqualSlices(i32, &full, &box);
    }
}

test "raster: meshes that overlap with alpha have the pixels of full masks" {
    for (0..8) |seed| {
        try overlapCase(false, seed);
        try overlapCase(true, seed);
    }
}
test "raster: grouping a large mesh preserves every coverage byte and its box" {
    var prng = std.Random.DefaultPrng.init(5320);
    const rnd = prng.random();
    var pts: [257][6]f32 = undefined;
    var indices: [3 * 257 * 9 + 4]u32 = undefined;
    var got: [tile_side * tile_side]u8 = undefined;
    var want: [tile_side * tile_side]u8 = undefined;
    var groups: triangles.Groups = undefined;
    const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &indices };
    // The offset and trailing indices are outside the mesh. Include
    // partial groups, more than 256 minimum-size groups, and tiles
    // whose triangles overflow the short list and need the sweep.
    @memset(&indices, std.math.maxInt(u32));
    for (0..64) |n| {
        for (&pts, 0..) |*p, i| {
            const x: f32 = if (i < 128) 200 else 1100;
            p.* = .{ x, 100, rnd.float(f32) * 86, rnd.float(f32) * 86, -9.5, -9.5 };
        }
        const count: u32 = switch (n % 4) {
            0 => 32 * 3,
            1 => 97 * 3,
            2 => 313 * 3,
            else => 257 * 9 * 3,
        };
        const idx = indices[2..][0..count];
        for (idx, 0..) |*v, i| {
            v.* = rnd.uintLessThan(u32, 128);
            if (i / (3 * 32) % 2 == 1) v.* += 128;
        }
        const b: [4]i32 = .{ 200, 100, 200 + rnd.intRangeAtMost(i32, 1, tile_side), 100 + rnd.intRangeAtMost(i32, 1, tile_side) };
        var q = meshQuad(.{ 0, 0, 1400, 200 }, count);
        q.mesh[0] = 2;
        const g = groups.build(idx, &pts) orelse return error.MissingBounds;
        const a = meshCoverage(&q, pages, b, &want);
        const z = meshCoverageGrouped(&q, pages, b, &got, g);
        try std.testing.expectEqual(a, z);
        try std.testing.expectEqualSlices(u8, &want, &got);
        // Also compare a scan of every row. Both calls above can
        // overflow the short triangle list and use the same sweep.
        if (n < 12) {
            fullCoverage(&q, pages, b, &want);
            try std.testing.expectEqualSlices(u8, &want, &got);
        }
    }
}

test "raster: clipped row intersections match individual edges on pixel boundaries" {
    const pts = [_][6]f32{
        .{ -0.25, -4096.75, 0, 0, 0, 0 }, .{ 29.999998, 34.01, 0, 0, 0, 0 }, .{ 66, 4096.25, 0, 0, 0, 0 },
        .{ 0, 0, 0, 0, 0, 0 },            .{ 0.0000001, 64, 0, 0, 0, 0 },    .{ 64, 64, 0, 0, 0, 0 },
        .{ 31.5, -2, 0, 0, 0, 0 },        .{ 32.5, 65, 0, 0, 0, 0 },         .{ 31.5, 43.5, 0, 0, 0, 0 },
    };
    const indices = [_]u32{ 0, 1, 2, 3, 4, 5, 8, 7, 6 };
    const pages: Pages = .{ .mesh_pts = &pts, .mesh_idx = &indices };
    const q = meshQuad(.{ 0, 0, 64, 64 }, indices.len);
    var want: [4096]u8 = undefined;
    var got: [4096]u8 = undefined;
    for ([_][4]i32{ .{ 0, 0, 64, 64 }, .{ 1, 0, 33, 64 }, .{ 0, 20, 64, 40 }, .{ 31, 31, 32, 32 } }) |b| {
        const n: usize = @intCast((b[2] - b[0]) * (b[3] - b[1]));
        fullCoverage(&q, pages, b, want[0..n]);
        _ = meshCoverage(&q, pages, b, got[0..n]);
        try std.testing.expectEqualSlices(u8, want[0..n], got[0..n]);
    }
}
