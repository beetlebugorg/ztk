//! The lowering of the quads of a scene to the primitives of the integer
//! raster spec (docs/dev/raster-spec.md). Each kind of quad becomes a few
//! primitives (`prim.Prim`) over its pixels, cut to its clip. The float
//! math of a quad (positions, colors, opacity) runs here, once for each
//! quad; the primitives then run in integer math on the CPU or on the
//! QPU, with the same bytes.
//!
//! This file has the glyphs (`mask`), the subpixel glyphs (`lcd`), the
//! images of the page and the external images (`tex` for the nearest
//! filter, else `bilin`), and the boxes of one color: a `fill` of the
//! solid core, and around it four strips with a mask of the fill and a
//! mask of the border, from the coverage of the float raster. `lower` returns null for a kind with no
//! lowering yet: the caller draws that quad with the float raster.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster.zig");
const prim = @import("prim.zig");

const Quad = raster.Quad;
const Prim = prim.Prim;
const byte = raster.byte;

/// The primitives of one quad.
pub const Out = struct {
    buf: [12]Prim = undefined,
    n: usize = 0,
    /// The memory of the masks that the lowering makes.
    mem: []u8 = &.{},
    used: usize = 0,

    /// N bytes, at an address that is a multiple of 4: the QPU reads a
    /// texture in words of 4 bytes at their bus addresses.
    fn bytes(o: *Out, n: usize) ?[]u8 {
        const base = @intFromPtr(o.mem.ptr);
        const at = std.mem.alignForward(usize, base + o.used, 4) - base;
        if (at + n > o.mem.len) return null;
        o.used = at + n;
        return o.mem[at..][0..n];
    }

    fn add(o: *Out, p: Prim) void {
        o.buf[o.n] = p;
        o.n += 1;
    }

    pub fn slice(o: *const Out) []const Prim {
        return o.buf[0..o.n];
    }
};

fn rgb(c: [4]f32) [4]u8 {
    return .{ byte(c[0] * 255), byte(c[1] * 255), byte(c[2] * 255), 0 };
}

/// The step in 16.16 fixed point of a float step.
fn step(v: f64) prim.Step {
    const f = @round(@abs(v) * 65536);
    return .{ .mag = @intFromFloat(@min(f, 0x7fff_ffff)), .neg = @intFromBool(v < 0) };
}

/// The signed value of a step.
fn signed(s: prim.Step) i64 {
    return if (s.neg == 1) -@as(i64, s.mag) else s.mag;
}

/// The 16.16 position at the pixel (X, Y): the position A, rounded one
/// time at the anchor pixel (AX, AY), plus the steps SX and SY for each
/// pixel. The position of a pixel then does not depend on the tile or
/// the clip that starts a primitive there.
fn fromAnchor(a: i32, ax: i32, ay: i32, sx: prim.Step, sy: prim.Step, x: i32, y: i32) i32 {
    const v = @as(i64, a) + signed(sx) * (x - ax) + signed(sy) * (y - ay);
    return @intCast(std.math.clamp(v, -0x7fff_ffff, 0x7fff_ffff));
}

fn fixed(v: f64) i32 {
    return @intFromFloat(std.math.clamp(@round(v * 65536), -0x7fff_ffff, 0x7fff_ffff));
}

/// The primitives of Q over the image IMG, in OUT. False when the kind
/// has no lowering yet.
pub fn lower(q: *const Quad, pages: raster.Pages, img: raster.Image, out: *Out) bool {
    out.n = 0;
    out.used = 0;
    const kind: raster.Kind = @fromBackingInt(@intCast(q.kind));
    switch (kind) {
        .box => return box(q, img, out),
        .shadow => return shadow(q, img, out),
        .hole => return hole(q, img, out),
        .ramp => return pages.images.len == 0 or ramp(q, pages, img, out),
        .mesh => return pages.mesh_idx.len == 0 or mesh(q, pages, img, out),
        .glyph => glyph(q, pages, img, out),
        .image => if (pages.images.len > 0) image(q, @intFromPtr(pages.images.ptr), pages.size, pages.imageTex().h, false, q.mesh[1] == 1, img, out),
        .ext => if (pages.ext(q.mesh[0])) |e| image(q, @intFromPtr(e.pixels.ptr), e.w, e.h, true, false, img, out),
    }
    return true;
}

/// The texels of the color table of a gradient.
const table_n = 256;

/// The color table of the gradient of Q in OUT, and the primitive of the
/// rectangle R that reads it: a `tex` with the position along the
/// gradient line. With a window of the line (uv[3] > 0), the table has a
/// texel of alpha 0 at each end, for the pixels outside the window.
fn gradient(q: *const Quad, r: [4]i32, out: *Out) ?Prim {
    const win = q.uv[3] > 0;
    const n: usize = if (win) table_n + 2 else table_n;
    const tab = out.bytes(n * 4) orelse return null;
    @memset(tab, 0);
    for (0..table_n) |k| {
        const t = (@as(f32, @floatFromInt(k)) + 0.5) / table_n;
        const c = raster.lerpColor(q.fill, q.fill2, t);
        const at = if (win) k + 1 else k;
        tab[at * 4 ..][0..4].* = .{ byte(c[0] * 255), byte(c[1] * 255), byte(c[2] * 255), byte(c[3] * 255) };
    }
    // The position along the line, t in 0 to 1, and its step for each
    // pixel, as in `gradientT`; then in texels of the table.
    const dx: f64 = q.params[0];
    const dy: f64 = q.params[1];
    const len: f64 = @abs(q.rect[2] * dx) + @abs(q.rect[3] * dy);
    const cx: f64 = q.rect[0] + q.rect[2] * 0.5;
    const cy: f64 = q.rect[1] + q.rect[3] * 0.5;
    const px: f64 = @as(f64, @floatFromInt(r[0])) + 0.5;
    const py: f64 = @as(f64, @floatFromInt(r[1])) + 0.5;
    var t0: f64 = 0.5;
    var tx: f64 = 0;
    var ty: f64 = 0;
    if (len > 0) {
        t0 = ((px - cx) * dx + (py - cy) * dy) / len + 0.5;
        tx = dx / len;
        ty = dy / len;
    }
    // The texels: t, or with a window (t - w0) / (w1 - w0), plus 1.
    var scale: f64 = table_n;
    var off: f64 = 0;
    if (win) {
        const w0: f64 = q.uv[0];
        const w1: f64 = q.uv[1];
        if (!(w1 > w0)) return null;
        scale = table_n / (w1 - w0);
        off = 1 - w0 * scale;
        // A t out of 0 to 1 clamps first in `gradientT`: the table has no
        // such clamp inside a window. The corners give the range of t.
        const ex: f64 = @floatFromInt(r[2] - r[0] - 1);
        const ey: f64 = @floatFromInt(r[3] - r[1] - 1);
        for ([4]f64{ t0, t0 + tx * ex, t0 + ty * ey, t0 + tx * ex + ty * ey }) |t| {
            if (t < 0 or t > 1) return null;
        }
    }
    return .{
        .x0 = @intCast(r[0]),
        .y0 = @intCast(r[1]),
        .x1 = @intCast(r[2]),
        .y1 = @intCast(r[3]),
        .kind = .tex,
        .a = 0,
        .t_addr = @intFromPtr(tab.ptr),
        .t_w = @intCast(n),
        .t_h = 1,
        .t_stride = @intCast(n * 4),
        .tu0 = blk: {
            // The anchor: the pixel of the top left corner of the rect.
            const ax = raster.pxFloor(q.rect[0]);
            const ay = raster.pxFloor(q.rect[1]);
            var ta: f64 = 0.5;
            if (len > 0) ta = (((@as(f64, @floatFromInt(ax)) + 0.5) - cx) * dx + ((@as(f64, @floatFromInt(ay)) + 0.5) - cy) * dy) / len + 0.5;
            break :blk fromAnchor(fixed(ta * scale + off), ax, ay, step(tx * scale), step(ty * scale), r[0], r[1]);
        },
        .ux = step(tx * scale),
        .uy = step(ty * scale),
    };
}

/// A box. False when the memory of the masks is too small, or for a
/// window of a gradient that the table cannot show.
fn box(q: *const Quad, img: raster.Image, out: *Out) bool {
    const b = raster.bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return true;
    const op = q.params[3];
    const flat = raster.sameColor(q);
    const fa = if (flat) byte(q.fill[3] * op * 255) else byte(op * 255);
    const ba = byte(q.border_color[3] * op * 255);
    // A sharp box of one color with no border, on whole pixels: a pixel
    // is in it or not, so the box is one fill of its pixels. This is the
    // run of a photo that the page cannot hold.
    if (flat and q.shape == 0 and wholeBox(q)) {
        const f = raster.bounds(q, 0, img);
        if (f[2] > f[0] and f[3] > f[1] and fa > 0) out.add(.{
            .x0 = @intCast(f[0]),
            .y0 = @intCast(f[1]),
            .x1 = @intCast(f[2]),
            .y1 = @intCast(f[3]),
            .kind = .fill,
            .a = fa,
            .color = rgb(q.fill),
        });
        return true;
    }
    // A part of a gradient (a window of its line) that no pixel of the
    // bounds reaches: the box has no pixel. The line is straight, so the
    // corners give the range of t.
    if (!flat and q.uv[3] > 0 and q.border[0] == 0 and q.border[1] == 0 and q.border[2] == 0 and q.border[3] == 0) {
        var lo: f32 = 2;
        var hi: f32 = -1;
        for ([2]i32{ b[0], b[2] - 1 }) |x| for ([2]i32{ b[1], b[3] - 1 }) |y| {
            const t = raster.gradientT(q, @as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5);
            lo = @min(lo, t);
            hi = @max(hi, t);
        };
        // A margin for the rounding of the float steps.
        if (hi < q.uv[0] - 0.01 or lo > q.uv[1] + 0.01) return true;
    }
    // A box of one color with one radius and one border width: one rbox,
    // whose shader gives each pixel its coverage from the shape.
    // The fill covers its solid core; the rbox runs only on the strips
    // around it, where the edge, the corners, and the border are.
    if (flat and q.shape == 0) if (rboxOf(q, b, fa, ba)) |p| {
        const core = raster.solidCore(q, img);
        const has_core = core[2] > core[0] and core[3] > core[1];
        if (has_core and fa > 0) out.add(.{
            .x0 = @intCast(core[0]),
            .y0 = @intCast(core[1]),
            .x1 = @intCast(core[2]),
            .y1 = @intCast(core[3]),
            .kind = .fill,
            .a = fa,
            .color = rgb(q.fill),
        });
        const c: [4]i32 = if (has_core) core else .{ b[0], b[3], b[0], b[3] };
        for (strips(b, c)) |r| {
            if (r[2] <= r[0] or r[3] <= r[1]) continue;
            var e = p;
            e.x0 = @intCast(r[0]);
            e.y0 = @intCast(r[1]);
            e.x1 = @intCast(r[2]);
            e.y1 = @intCast(r[3]);
            out.add(e);
        }
        return true;
    };
    // The table of a gradient, over the bounds: each primitive of the
    // fill reads it at its own first pixel.
    var grad: Prim = undefined;
    if (!flat) grad = gradient(q, b, out) orelse return false;
    const core = raster.solidCore(q, img);
    const has_core = core[2] > core[0] and core[3] > core[1];
    if (has_core and fa > 0) {
        if (flat) out.add(.{
            .x0 = @intCast(core[0]),
            .y0 = @intCast(core[1]),
            .x1 = @intCast(core[2]),
            .y1 = @intCast(core[3]),
            .kind = .fill,
            .a = fa,
            .color = rgb(q.fill),
        }) else out.add(gradientAt(grad, core, fa));
    }
    // The strips around the core: the rows above it and below it, and
    // the columns at its left and right.
    const c: [4]i32 = if (has_core) core else .{ b[0], b[3], b[0], b[3] };
    for (strips(b, c)) |s| {
        if (s[2] <= s[0] or s[3] <= s[1]) continue;
        const w: usize = @intCast(s[2] - s[0]);
        const h: usize = @intCast(s[3] - s[1]);
        const fm = out.bytes(w * h) orelse return false;
        const bm = out.bytes(w * h) orelse return false;
        var f_or: u8 = 0;
        var f_and: u8 = 255;
        var b_or: u8 = 0;
        var b_and: u8 = 255;
        for (0..h) |j| for (0..w) |i| {
            const px = @as(f32, @floatFromInt(s[0] + @as(i32, @intCast(i)))) + 0.5;
            const py = @as(f32, @floatFromInt(s[1] + @as(i32, @intCast(j)))) + 0.5;
            const cov = raster.boxCoverage(q, px, py);
            const k = j * w + i;
            fm[k] = byte(cov.fill * 255);
            bm[k] = byte(cov.border * 255);
            f_or |= fm[k];
            f_and &= fm[k];
            b_or |= bm[k];
            b_and &= bm[k];
        };
        const rect: Prim = .{ .x0 = @intCast(s[0]), .y0 = @intCast(s[1]), .x1 = @intCast(s[2]), .y1 = @intCast(s[3]), .kind = .fill, .a = 0 };
        if (!flat and f_or != 0 and fa > 0) {
            var p = gradientAt(grad, s, fa);
            if (f_and != 255) {
                p.kind = .texmask;
                p.m_addr = @intFromPtr(fm.ptr);
                p.m_sx = 1;
                p.m_sy = @intCast(w);
            }
            out.add(p);
        }
        inline for (.{ .{ fm, f_or, f_and, fa, q.fill, flat }, .{ bm, b_or, b_and, ba, q.border_color, true } }) |m| {
            if (m[5] and m[1] != 0 and m[3] > 0) {
                var p = rect;
                p.a = m[3];
                p.color = rgb(m[4]);
                if (m[2] != 255) {
                    p.kind = .mask;
                    p.m_addr = @intFromPtr(m[0].ptr);
                    p.m_sx = 1;
                    p.m_sy = @intCast(w);
                }
                out.add(p);
            }
        }
    }
    return true;
}

/// Draws Q over IMG, cut to the region R, when it is a sharp flat box on
/// whole pixels (`wholeBox`): the pixels of the one fill that `box` makes.
/// False, with no pixel drawn, for any other quad.
pub fn fillWhole(comptime alpha: bool, q: *const Quad, img: raster.Image, r: [4]i32) bool {
    if (@as(raster.Kind, @fromBackingInt(@intCast(q.kind))) != .box) return false;
    if (q.shape != 0 or !raster.sameColor(q) or !wholeBox(q)) return false;
    const fa = byte(q.fill[3] * q.params[3] * 255);
    if (fa == 0) return true;
    const b = raster.bounds(q, 0, img);
    const x0 = @max(b[0], r[0]);
    const y0 = @max(b[1], r[1]);
    const x1 = @min(b[2], r[2]);
    const y1 = @min(b[3], r[3]);
    if (x1 <= x0 or y1 <= y0) return true;
    const c = rgb(q.fill);
    const stride = @as(usize, img.width) * 4;
    var y: usize = @intCast(y0);
    while (y < y1) : (y += 1) {
        const row = img.pixels[y * stride ..];
        var x: usize = @intCast(x0);
        while (x < x1) : (x += 1) {
            const dst: *[4]u8 = row[x * 4 ..][0..4];
            prim.blend(alpha, dst, .{ c[0], c[1], c[2] }, fa);
            if (!alpha) dst[3] = 255;
        }
    }
    return true;
}

/// True when Q has square corners, no border, and an edge of each side at
/// a whole pixel.
fn wholeBox(q: *const Quad) bool {
    for (q.radii) |v| if (v != 0) return false;
    for (q.border) |v| if (v != 0) return false;
    for (q.rect) |v| if (v != @floor(v)) return false;
    return true;
}

/// The rbox of the box Q over the pixels B, with the fill weight FA and
/// the border weight BA, or null when its corners or its sides differ,
/// or its radius is too large for the integer distance of the shader.
fn rboxOf(q: *const Quad, b: [4]i32, fa: u8, ba: u8) ?Prim {
    if (q.radii[1] != q.radii[0] or q.radii[2] != q.radii[0] or q.radii[3] != q.radii[0]) return null;
    // A radius stops at half the short side, as in the float raster.
    const r = @min(q.radii[0], @min(q.rect[2], q.rect[3]) * 0.5);
    const w = q.border[0];
    if (q.border[1] != w or q.border[2] != w or q.border[3] != w) return null;
    if (r > 120 or w < 0) return null;
    if (fa == 0 and (ba == 0 or w == 0)) return null;
    const x0 = fixed256(q.rect[0]);
    const y0 = fixed256(q.rect[1]);
    const x1 = fixed256(q.rect[0] + q.rect[2]);
    const y1 = fixed256(q.rect[1] + q.rect[3]);
    const ro = fixed256(r);
    // With no room inside the border, the inner box moves out of reach:
    // the box is all border, as in the float raster.
    const empty = q.rect[2] - 2 * w <= 0 or q.rect[3] - 2 * w <= 0;
    const bw = if (empty) fixed256(@max(q.rect[2], q.rect[3])) + 512 else fixed256(w);
    const fc = rgb(q.fill);
    const bc = rgb(q.border_color);
    return .{
        .x0 = @intCast(b[0]),
        .y0 = @intCast(b[1]),
        .x1 = @intCast(b[2]),
        .y1 = @intCast(b[3]),
        .kind = .rbox,
        .a = @max(fa, ba),
        .color = .{ fc[0], fc[1], fc[2], fa },
        .m_sx = @as(u32, bc[0]) | @as(u32, bc[1]) << 8 | @as(u32, bc[2]) << 16 | @as(u32, if (w > 0) ba else 0) << 24,
        .tu0 = x0,
        .tv0 = y0,
        .ux = .{ .mag = @bitCast(x1), .neg = @bitCast(y1) },
        .uy = .{ .mag = @bitCast(ro), .neg = @bitCast(bw) },
        .vx = .{ .mag = @bitCast(@as(i32, @max(ro - bw, 0))) },
    };
}

/// V in 256ths of a pixel, rounded to the nearest.
fn fixed256(v: f32) i32 {
    return @intFromFloat(@round(std.math.clamp(v, -8e5, 8e5) * 256));
}

/// A shadow: a `fill` of the pixels of coverage 1 (the deep span of an
/// outer shadow), and masks of `shadowCoverage` around them. The deep
/// span of an inset shadow has coverage 0: no primitive. False when the
/// memory of the masks is too small.
fn shadow(q: *const Quad, img: raster.Image, out: *Out) bool {
    const blur = @max(q.params[2], 1);
    const kind = q.params[0];
    const pad: f32 = if (kind > 0.5 and kind <= 1.5) 1 else blur + 1;
    const b = raster.bounds(q, pad, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return true;
    const a = byte(q.fill[3] * q.params[3] * 255);
    if (a == 0) return true;
    const color = rgb(q.fill);
    var c: [4]i32 = .{ b[0], b[3], b[0], b[3] };
    if (kind <= 1.5) {
        const d = if (kind > 0.5) raster.deepSpan(q.uv, q.fill2, blur) else raster.deepSpan(q.rect, q.radii, blur);
        const x0 = std.math.clamp(d[0], b[0], b[2]);
        const x1 = std.math.clamp(d[2], x0, b[2]);
        const y0 = std.math.clamp(d[1], b[1], b[3]);
        const y1 = std.math.clamp(d[3], y0, b[3]);
        if (x1 > x0 and y1 > y0) {
            c = .{ x0, y0, x1, y1 };
            if (kind <= 0.5) out.add(.{ .x0 = @intCast(x0), .y0 = @intCast(y0), .x1 = @intCast(x1), .y1 = @intCast(y1), .kind = .fill, .a = a, .color = color });
        }
    }
    for (strips(b, c)) |s| {
        if (s[2] <= s[0] or s[3] <= s[1]) continue;
        const w: usize = @intCast(s[2] - s[0]);
        const h: usize = @intCast(s[3] - s[1]);
        const m = out.bytes(w * h) orelse return false;
        var m_or: u8 = 0;
        var m_and: u8 = 255;
        for (0..h) |j| for (0..w) |i| {
            const px = @as(f32, @floatFromInt(s[0] + @as(i32, @intCast(i)))) + 0.5;
            const py = @as(f32, @floatFromInt(s[1] + @as(i32, @intCast(j)))) + 0.5;
            const v = byte(raster.shadowCoverage(q, px, py) * 255);
            m[j * w + i] = v;
            m_or |= v;
            m_and &= v;
        };
        if (m_or == 0) continue;
        var p: Prim = .{ .x0 = @intCast(s[0]), .y0 = @intCast(s[1]), .x1 = @intCast(s[2]), .y1 = @intCast(s[3]), .kind = .fill, .a = a, .color = color };
        if (m_and != 255) {
            p.kind = .mask;
            p.m_addr = @intFromPtr(m.ptr);
            p.m_sx = 1;
            p.m_sy = @intCast(w);
        }
        out.add(p);
    }
    return true;
}

/// The mask of one byte 255, for an `erase` of whole pixels.
const full: [4]u8 align(4) = .{ 255, 255, 255, 255 };

/// A hole: an `erase` of the pixels of its rounded rect, with the
/// coverage of `drawHole` (the distance to the rounded rect). The pixels
/// of the solid core erase in whole, with the mask `full`.
fn hole(q: *const Quad, img: raster.Image, out: *Out) bool {
    const b = raster.bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return true;
    var c: [4]i32 = .{ b[0], b[3], b[0], b[3] };
    var nb = q.*;
    nb.border = .{ 0, 0, 0, 0 };
    const core = raster.solidCore(&nb, img);
    if (core[2] > core[0] and core[3] > core[1]) {
        c = core;
        out.add(.{ .x0 = @intCast(c[0]), .y0 = @intCast(c[1]), .x1 = @intCast(c[2]), .y1 = @intCast(c[3]), .kind = .erase, .a = 255, .m_addr = @intFromPtr(&full) });
    }
    for (strips(b, c)) |s| {
        if (s[2] <= s[0] or s[3] <= s[1]) continue;
        const w: usize = @intCast(s[2] - s[0]);
        const h: usize = @intCast(s[3] - s[1]);
        const m = out.bytes(w * h) orelse return false;
        var m_or: u8 = 0;
        for (0..h) |j| for (0..w) |i| {
            const px = @as(f32, @floatFromInt(s[0] + @as(i32, @intCast(i)))) + 0.5;
            const py = @as(f32, @floatFromInt(s[1] + @as(i32, @intCast(j)))) + 0.5;
            const d = raster.roundedDistance(px, py, q.rect, q.radii);
            const v = byte(std.math.clamp(0.5 - d, 0, 1) * 255);
            m[j * w + i] = v;
            m_or |= v;
        };
        if (m_or == 0) continue;
        out.add(.{ .x0 = @intCast(s[0]), .y0 = @intCast(s[1]), .x1 = @intCast(s[2]), .y1 = @intCast(s[3]), .kind = .erase, .a = 255, .m_addr = @intFromPtr(m.ptr), .m_sx = 1, .m_sy = @intCast(w) });
    }
    return true;
}

/// A ramp: a texture of the color of each pixel of the bounds (the ramp
/// row of the page at the position `rampT`, as `rampColor` gives it), a
/// `tex` of it over the pixels of full coverage, and a `texmask` with
/// the coverage of the fill on the strips around them.
fn ramp(q: *const Quad, pages: raster.Pages, img: raster.Image, out: *Out) bool {
    const b = raster.bounds(q, 1, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return true;
    const bw: usize = @intCast(b[2] - b[0]);
    const bh: usize = @intCast(b[3] - b[1]);
    const tex = out.bytes(bw * bh * 4) orelse return false;
    for (0..bh) |j| for (0..bw) |i| {
        const px = @as(f32, @floatFromInt(b[0] + @as(i32, @intCast(i)))) + 0.5;
        const py = @as(f32, @floatFromInt(b[1] + @as(i32, @intCast(j)))) + 0.5;
        const c = raster.rampColor(q, pages, raster.rampT(q, px, py));
        tex[(j * bw + i) * 4 ..][0..4].* = .{ byte(c[0] * 255), byte(c[1] * 255), byte(c[2] * 255), byte(c[3] * 255) };
    };
    const a = byte(q.params[3] * 255);
    if (a == 0) return true;
    const whole: Prim = .{
        .x0 = @intCast(b[0]),
        .y0 = @intCast(b[1]),
        .x1 = @intCast(b[2]),
        .y1 = @intCast(b[3]),
        .kind = .tex,
        .a = a,
        .edge = 1,
        .t_addr = @intFromPtr(tex.ptr),
        .t_w = @intCast(bw),
        .t_h = @intCast(bh),
        .t_stride = @intCast(bw * 4),
        .tu0 = 0x8000,
        .tv0 = 0x8000,
        .ux = .{ .mag = 1 << 16 },
        .vy = .{ .mag = 1 << 16 },
    };
    var nb = q.*;
    nb.border = .{ 0, 0, 0, 0 };
    var c: [4]i32 = .{ b[0], b[3], b[0], b[3] };
    const core = raster.solidCore(&nb, img);
    if (core[2] > core[0] and core[3] > core[1]) {
        c = core;
        out.add(texAt(whole, c));
    }
    for (strips(b, c)) |s| {
        if (s[2] <= s[0] or s[3] <= s[1]) continue;
        const w: usize = @intCast(s[2] - s[0]);
        const h: usize = @intCast(s[3] - s[1]);
        const m = out.bytes(w * h) orelse return false;
        var m_or: u8 = 0;
        var m_and: u8 = 255;
        for (0..h) |j| for (0..w) |i| {
            const px = @as(f32, @floatFromInt(s[0] + @as(i32, @intCast(i)))) + 0.5;
            const py = @as(f32, @floatFromInt(s[1] + @as(i32, @intCast(j)))) + 0.5;
            const v = byte(raster.boxCoverage(&nb, px, py).fill * 255);
            m[j * w + i] = v;
            m_or |= v;
            m_and &= v;
        };
        if (m_or == 0) continue;
        var p = texAt(whole, s);
        if (m_and != 255) {
            p.kind = .texmask;
            p.m_addr = @intFromPtr(m.ptr);
            p.m_sx = 1;
            p.m_sy = @intCast(w);
        }
        out.add(p);
    }
    return true;
}

/// A mesh: the coverage of its triangles (`meshCoverage`) as a mask. A
/// solid paint is a `mask` of its color; a ramp, a tile, or a gradient is
/// a `texmask` of a texture of `meshColor` at each pixel.
fn mesh(q: *const Quad, pages: raster.Pages, img: raster.Image, out: *Out) bool {
    const b = raster.bounds(q, 0, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return true;
    const bw: usize = @intCast(b[2] - b[0]);
    const whole = out.bytes(bw * @as(usize, @intCast(b[3] - b[1]))) orelse return false;
    // Only the box of the pixels that the mesh covers is a primitive.
    const c = raster.meshCoverage(q, pages, b, whole) orelse return true;
    const m = whole[@as(usize, @intCast(c[1] - b[1])) * bw + @as(usize, @intCast(c[0] - b[0])) ..];
    const cw: usize = @intCast(c[2] - c[0]);
    const ch: usize = @intCast(c[3] - c[1]);
    const flat = q.shape == @backingInt(raster.MeshPaint.solid) and raster.sameColor(q);
    var p: Prim = .{
        .x0 = @intCast(c[0]),
        .y0 = @intCast(c[1]),
        .x1 = @intCast(c[2]),
        .y1 = @intCast(c[3]),
        .kind = .mask,
        .a = if (flat) byte(q.fill[3] * q.params[3] * 255) else byte(q.params[3] * 255),
        .color = rgb(q.fill),
        .m_addr = @intFromPtr(m.ptr),
        .m_sx = 1,
        .m_sy = @intCast(bw),
    };
    if (!flat) {
        const tex = out.bytes(cw * ch * 4) orelse return false;
        for (0..ch) |j| for (0..cw) |i| {
            if (m[j * bw + i] == 0) continue;
            const px = @as(f32, @floatFromInt(c[0] + @as(i32, @intCast(i)))) + 0.5;
            const py = @as(f32, @floatFromInt(c[1] + @as(i32, @intCast(j)))) + 0.5;
            const col = raster.meshColor(q, pages, px, py);
            tex[(j * cw + i) * 4 ..][0..4].* = .{ byte(col[0] * 255), byte(col[1] * 255), byte(col[2] * 255), byte(col[3] * 255) };
        };
        p.kind = .texmask;
        p.edge = 1;
        p.t_addr = @intFromPtr(tex.ptr);
        p.t_w = @intCast(cw);
        p.t_h = @intCast(ch);
        p.t_stride = @intCast(cw * 4);
        p.tu0 = 0x8000;
        p.tv0 = 0x8000;
        p.ux = .{ .mag = 1 << 16 };
        p.vy = .{ .mag = 1 << 16 };
    }
    if (p.a > 0) out.add(p);
    return true;
}

/// The primitive T of a texture read 1:1 over its bounds, on the
/// rectangle R inside them.
fn texAt(t: Prim, r: [4]i32) Prim {
    var p = t;
    p.x0 = @intCast(r[0]);
    p.y0 = @intCast(r[1]);
    p.x1 = @intCast(r[2]);
    p.y1 = @intCast(r[3]);
    p.tu0 = t.tu0 + ((r[0] - @as(i32, t.x0)) << 16);
    p.tv0 = t.tv0 + ((r[1] - @as(i32, t.y0)) << 16);
    return p;
}

/// The four strips of the bounds B around the inner rectangle C: the
/// rows above it and below it, and the columns at its left and right.
fn strips(b: [4]i32, c: [4]i32) [4][4]i32 {
    return .{
        .{ b[0], b[1], b[2], c[1] },
        .{ b[0], c[3], b[2], b[3] },
        .{ b[0], c[1], c[0], c[3] },
        .{ c[2], c[1], b[2], c[3] },
    };
}

/// The primitive of the gradient G (over the bounds of its box) on the
/// rectangle R, with the weight A.
fn gradientAt(g: Prim, r: [4]i32, a: u8) Prim {
    var p = g;
    p.x0 = @intCast(r[0]);
    p.y0 = @intCast(r[1]);
    p.x1 = @intCast(r[2]);
    p.y1 = @intCast(r[3]);
    p.a = a;
    const ddx: i64 = r[0] - @as(i64, g.x0);
    const ddy: i64 = r[1] - @as(i64, g.y0);
    const sx: i64 = if (g.ux.neg == 1) -@as(i64, g.ux.mag) else g.ux.mag;
    const sy: i64 = if (g.uy.neg == 1) -@as(i64, g.uy.mag) else g.uy.mag;
    p.tu0 = @intCast(std.math.clamp(@as(i64, g.tu0) + sx * ddx + sy * ddy, -0x7fff_ffff, 0x7fff_ffff));
    return p;
}

fn glyph(q: *const Quad, pages: raster.Pages, img: raster.Image, out: *Out) void {
    if (pages.glyphs.len == 0) return;
    const b = raster.bounds(q, 0, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const ux: i32 = @intFromFloat(q.uv[0]);
    const uy: i32 = @intFromFloat(q.uv[1]);
    const rx = raster.pxFloor(q.rect[0]);
    const ry = raster.pxFloor(q.rect[1]);
    const lcd = q.mesh[0] == 1;
    const sx: u32 = if (lcd) 3 else 1;
    // The texel of the first pixel of the bounds.
    const at: usize = @as(usize, @intCast(uy + b[1] - ry)) * pages.size + @as(usize, @intCast(ux + (b[0] - rx) * @as(i32, @intCast(sx))));
    out.add(.{
        .x0 = @intCast(b[0]),
        .y0 = @intCast(b[1]),
        .x1 = @intCast(b[2]),
        .y1 = @intCast(b[3]),
        .kind = if (lcd) .lcd else .mask,
        .a = byte(q.fill[3] * q.params[3] * 255),
        .color = rgb(q.fill),
        .m_addr = @intFromPtr(pages.glyphs.ptr) + at,
        .m_sx = sx,
        .m_sy = @intCast(pages.size),
    });
}

/// An image quad: the texture TEX of W by H texels; EDGE when it has no
/// border texel (an external image).
fn image(q: *const Quad, tex: usize, w: usize, h: usize, edge: bool, solid: bool, img: raster.Image, out: *Out) void {
    if (w < 2 or h < 2) return;
    const b = raster.imageBounds(q, img);
    if (b[2] <= b[0] or b[3] <= b[1]) return;
    const sx: f64 = q.uv[2] / q.rect[2];
    const sy: f64 = q.uv[3] / q.rect[3];
    const nearest = q.params[0] > 0.5;
    // The texel position at the center of the first pixel; a bilinear
    // read starts half a texel before it.
    const half: f64 = if (nearest) 0 else 0.5;
    // The anchor: the pixel of the top left corner of the rect.
    const ax = raster.pxFloor(q.rect[0]);
    const ay = raster.pxFloor(q.rect[1]);
    const ua = fixed(q.uv[0] + (@as(f64, @floatFromInt(ax)) + 0.5 - q.rect[0]) * sx - half);
    const va = fixed(q.uv[1] + (@as(f64, @floatFromInt(ay)) + 0.5 - q.rect[1]) * sy - half);
    const tu0 = fromAnchor(ua, ax, 0, step(sx), .{}, b[0], 0);
    const tv0 = fromAnchor(va, 0, ay, .{}, step(sy), 0, b[1]);
    // A picture at its own size, on whole pixels: the bilinear sample is
    // the texel, so one read gives it. The last texel stays before the
    // place where a bilinear read stops.
    const own = step(sx).mag == 1 << 16 and step(sy).mag == 1 << 16 and sx > 0 and sy > 0;
    const last: i64 = if (edge) 1 else 2;
    const inside = tu0 >= 0 and tv0 >= 0 and (tu0 >> 16) + (b[2] - b[0] - 1) <= @as(i64, @intCast(w)) - last and (tv0 >> 16) + (b[3] - b[1] - 1) <= @as(i64, @intCast(h)) - last;
    const whole = own and inside and tu0 & 0xffff == 0 and tv0 & 0xffff == 0;
    out.add(.{
        .x0 = @intCast(b[0]),
        .y0 = @intCast(b[1]),
        .x1 = @intCast(b[2]),
        .y1 = @intCast(b[3]),
        .kind = if (nearest or whole) .tex else .bilin,
        .a = byte(q.params[3] * 255),
        .edge = @intFromBool(edge),
        .solid = @intFromBool(solid and own and inside and (nearest or whole)),
        .t_addr = tex,
        .t_w = @intCast(w),
        .t_h = @intCast(h),
        .t_stride = @intCast(w * 4),
        .tu0 = tu0,
        .tv0 = tv0,
        .ux = step(sx),
        .vy = step(sy),
    });
}

/// Draws QUADS over IMG: the lowered quads with the primitives, the
/// others with the float raster.
pub fn render(comptime alpha: bool, quads: []const Quad, pages: raster.Pages, img: raster.Image, scratch: []u8) void {
    const t: prim.Target = .{ .pixels = img.pixels, .width = img.width, .height = img.height };
    const all: [4]i32 = .{ 0, 0, @intCast(img.width), @intCast(img.height) };
    for (quads) |*q| {
        var o: Out = .{ .mem = scratch };
        if (lower(q, pages, img, &o)) {
            prim.runAll(alpha, o.slice(), t, all);
        } else {
            raster.renderFloat(alpha, q[0..1], &.{}, pages, img, all);
        }
    }
}

fn quadOf(kind: raster.Kind) Quad {
    return .{
        .rect = .{ 0, 0, 0, 0 },
        .clip = .{ 0, 0, 1e9, 1e9 },
        .radii = .{ 0, 0, 0, 0 },
        .border = .{ 0, 0, 0, 0 },
        .fill = .{ 0, 0, 0, 1 },
        .fill2 = .{ 0, 0, 0, 0 },
        .border_color = .{ 0, 0, 0, 0 },
        .uv = .{ 0, 0, 0, 0 },
        .params = .{ 0, 0, 0, 1 },
        .kind = @backingInt(kind),
    };
}

/// The largest difference of a color byte of A and B. The alpha byte of
/// an opaque target has no meaning: the fast spans of the float raster
/// set it to 255, and a blend keeps it.
fn maxDiff(a: []const u8, b: []const u8) u8 {
    var m: u8 = 0;
    for (a, b, 0..) |x, y, i| {
        if (i % 4 != 3) m = @max(m, if (x > y) x - y else y - x);
    }
    return m;
}

test "the lowered glyphs and images are within 2 levels of the float raster" {
    const S = 64;
    var page_g: [S * S]u8 = undefined;
    var page_i: [S * S * 4]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2437);
    const rnd = prng.random();
    rnd.bytes(&page_g);
    rnd.bytes(&page_i);
    for (&page_g) |*g| if (rnd.boolean()) {
        g.* = if (rnd.boolean()) 0 else 255;
    };
    // Smooth images: a sharp edge under a fractional scale moves with
    // the 16.16 position, not with the filter.
    for (0..S) |y| for (0..S) |x| {
        const v: u8 = @intCast((x * 3 + y * 2) & 255);
        page_i[(y * S + x) * 4 ..][0..4].* = .{ v, 255 - v, @intCast((x * y) & 255), @intCast(128 + (x & 127)) };
    };
    const ext_px = page_i[0 .. 20 * 16 * 4];
    const exts = [_]raster.Ext{.{ .id = 7, .w = 20, .h = 16, .pixels = ext_px }};
    const pages: raster.Pages = .{ .glyphs = &page_g, .images = &page_i, .size = S, .exts = &exts };
    const W = 48;
    const H = 32;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var worst: u8 = 0;
    var scratch: [1 << 16]u8 = undefined;
    for (0..500) |n| {
        rnd.bytes(&a);
        b = a;
        const kind: raster.Kind = switch (n % 4) {
            0, 1 => .glyph,
            2 => .image,
            else => .ext,
        };
        var q = quadOf(kind);
        const w = rnd.float(f32) * 30 + 1;
        const h = rnd.float(f32) * 20 + 1;
        q.rect = .{ @floor(rnd.float(f32) * 30), @floor(rnd.float(f32) * 20), @ceil(w), @ceil(h) };
        q.clip = .{ @floor(rnd.float(f32) * 10), @floor(rnd.float(f32) * 10), 40, 30 };
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), rnd.float(f32) };
        q.params[3] = if (n % 3 == 0) 1 else rnd.float(f32);
        switch (kind) {
            .glyph => {
                q.mesh[0] = @intFromBool(n % 2 == 1);
                q.uv = .{ @floor(rnd.float(f32) * 2), @floor(rnd.float(f32) * 30), 0, 0 };
            },
            else => {
                q.mesh[0] = 7;
                q.params[0] = if (rnd.boolean()) 1 else 0;
                const tw: f32 = if (kind == .ext) 20 else 30;
                q.uv = .{ rnd.float(f32) * 4 + 1, rnd.float(f32) * 4 + 1, rnd.float(f32) * (tw - 6) + 1, rnd.float(f32) * 10 + 1 };
                if (n % 5 == 0) q.uv[2] = q.rect[2];
                if (n % 5 == 0) q.uv[3] = q.rect[3];
            },
        }
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        raster.renderFloat(false, &.{q}, &.{}, pages, img_a, .{ 0, 0, W, H });
        render(false, &.{q}, pages, img_b, &scratch);
        const d = maxDiff(&a, &b);
        if (d > 2) {
            std.debug.print("case {d} kind {s} lcd {d} nearest {d}: diff {d}\n", .{ n, @tagName(kind), q.mesh[0], q.params[0], d });
            for (0..W * H * 4) |i| if (a[i] != b[i]) {
                var o: Out = .{};
                _ = lower(&q, pages, img_a, &o);
                std.debug.print("px {d},{d} ch {d}: float {d} prim {d}; rect {any} clip {any} uv {any} prims {any}\n", .{ i / 4 % W, i / 4 / W, i % 4, a[i], b[i], q.rect, q.clip, q.uv, o.slice() });
                break;
            };
            return error.TestUnexpectedResult;
        }
        worst = @max(worst, d);
    }
}

test "the lowered boxes are within 2 levels of the float raster" {
    const W = 64;
    const H = 48;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2438);
    const rnd = prng.random();
    for (0..2000) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.box);
        const frac = n % 3 != 0;
        const x = rnd.float(f32) * 40 - 4;
        const y = rnd.float(f32) * 30 - 4;
        const w = rnd.float(f32) * 50 + 0.5;
        const h = rnd.float(f32) * 30 + 0.5;
        q.rect = if (frac) .{ x, y, w, h } else .{ @floor(x), @floor(y), @ceil(w), @ceil(h) };
        q.clip = .{ @floor(rnd.float(f32) * 8), @floor(rnd.float(f32) * 8), 60, 44 };
        if (n % 2 == 1) {
            const r = rnd.float(f32) * 14;
            q.radii = if (n % 4 == 1) .{ r, r, r, r } else .{ rnd.float(f32) * 14, rnd.float(f32) * 14, rnd.float(f32) * 14, rnd.float(f32) * 14 };
        }
        if (n % 5 < 2) {
            const bw = rnd.float(f32) * 4;
            q.border = if (n % 5 == 0) .{ bw, bw, bw, bw } else .{ rnd.float(f32) * 4, rnd.float(f32) * 4, rnd.float(f32) * 4, rnd.float(f32) * 4 };
            q.border_color = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), rnd.float(f32) };
        }
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), if (n % 7 == 0) 1 else rnd.float(f32) };
        q.fill2 = q.fill;
        if (n % 4 >= 2) {
            // A gradient, at times with a window of its line.
            q.fill2 = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), rnd.float(f32) };
            const ang = rnd.float(f32) * std.math.tau;
            q.params[0] = @cos(ang);
            q.params[1] = @sin(ang);
            if (n % 8 == 6) {
                const w0 = rnd.float(f32) * 0.6;
                q.uv = .{ w0, w0 + 0.1 + rnd.float(f32) * 0.3, @floatFromInt(rnd.int(u1)), 1 };
            }
        }
        q.params[3] = if (n % 3 == 0) 1 else rnd.float(f32);
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        raster.renderFloat(false, &.{q}, &.{}, .{}, img_a, .{ 0, 0, W, H });
        var o: Out = .{ .mem = &scratch };
        if (!lower(&q, .{}, img_b, &o)) {
            // A window that the table cannot show: the float raster.
            try std.testing.expect(q.uv[3] > 0);
            continue;
        }
        prim.runAll(false, o.slice(), .{ .pixels = &b, .width = W, .height = H }, .{ 0, 0, W, H });
        const d = maxDiff(&a, &b);
        if (d > 2) {
            for (0..W * H * 4) |i| if (i % 4 != 3 and a[i] != b[i] and (if (a[i] > b[i]) a[i] - b[i] else b[i] - a[i]) > 2) {
                std.debug.print("case {d}: diff {d} at {d},{d} ch {d}: float {d} prim {d}; rect {any} radii {any} border {any} prims {d}\n", .{ n, d, i / 4 % W, i / 4 / W, i % 4, a[i], b[i], q.rect, q.radii, q.border, o.n });
                break;
            };
            return error.TestUnexpectedResult;
        }
    }
}

test "the lowered shadows are within 2 levels of the float raster" {
    const W = 64;
    const H = 48;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2439);
    const rnd = prng.random();
    for (0..1500) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.shadow);
        const x = rnd.float(f32) * 40;
        const y = rnd.float(f32) * 30;
        q.rect = .{ x, y, rnd.float(f32) * 30 + 1, rnd.float(f32) * 20 + 1 };
        const r = rnd.float(f32) * 8;
        q.radii = .{ r, r, r, r };
        q.clip = .{ 0, 0, W, H };
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), rnd.float(f32) };
        q.params = .{ 0, 0, rnd.float(f32) * 12, if (n % 3 == 0) 1 else rnd.float(f32) };
        switch (n % 3) {
            0 => {},
            1 => {
                // Inset: the hole in uv with its radii in fill2.
                q.params[0] = 1;
                const ix = q.rect[2] * 0.2;
                const iy = q.rect[3] * 0.2;
                q.uv = .{ q.rect[0] + ix, q.rect[1] + iy, q.rect[2] - 2 * ix, q.rect[3] - 2 * iy };
                q.fill2 = .{ r * 0.5, r * 0.5, r * 0.5, r * 0.5 };
            },
            else => {
                // A band of a flare.
                q.params[0] = 2;
                q.uv = .{ x, y, rnd.float(f32) * 6, if (rnd.boolean()) -1 else rnd.float(f32) * 6 + 8 };
            },
        }
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        raster.renderFloat(false, &.{q}, &.{}, .{}, img_a, .{ 0, 0, W, H });
        var o: Out = .{ .mem = &scratch };
        try std.testing.expect(lower(&q, .{}, img_b, &o));
        prim.runAll(false, o.slice(), .{ .pixels = &b, .width = W, .height = H }, .{ 0, 0, W, H });
        const d = maxDiff(&a, &b);
        if (d > 2) {
            std.debug.print("case {d} kind {d}: diff {d}, prims {d}\n", .{ n, q.params[0], d, o.n });
            return error.TestUnexpectedResult;
        }
    }
}

test "the lowered holes are within 2 levels of the float raster" {
    const W = 64;
    const H = 48;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2441);
    const rnd = prng.random();
    for (0..1000) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.hole);
        q.rect = .{ rnd.float(f32) * 40 - 4, rnd.float(f32) * 30 - 4, rnd.float(f32) * 40 + 0.5, rnd.float(f32) * 30 + 0.5 };
        if (n % 2 == 0) q.rect = .{ @floor(q.rect[0]), @floor(q.rect[1]), @ceil(q.rect[2]), @ceil(q.rect[3]) };
        q.radii = .{ rnd.float(f32) * 10, rnd.float(f32) * 10, rnd.float(f32) * 10, rnd.float(f32) * 10 };
        q.clip = .{ @floor(rnd.float(f32) * 8), @floor(rnd.float(f32) * 8), 60, 44 };
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        // A hole erases the alpha byte too: a target with alpha.
        raster.renderFloat(true, &.{q}, &.{}, .{}, img_a, .{ 0, 0, W, H });
        var o: Out = .{ .mem = &scratch };
        try std.testing.expect(lower(&q, .{}, img_b, &o));
        prim.runAll(true, o.slice(), .{ .pixels = &b, .width = W, .height = H }, .{ 0, 0, W, H });
        var d: u8 = 0;
        for (a, b) |x, y| d = @max(d, if (x > y) x - y else y - x);
        if (d > 2) {
            std.debug.print("case {d}: diff {d}, prims {d}\n", .{ n, d, o.n });
            return error.TestUnexpectedResult;
        }
    }
}

test "the lowered ramps are within 2 levels of the float raster" {
    const W = 64;
    const H = 48;
    const S = 64;
    var page: [S * S * 4]u8 = undefined;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2442);
    const rnd = prng.random();
    rnd.bytes(&page);
    const pages: raster.Pages = .{ .images = &page, .size = S };
    for (0..1200) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.ramp);
        q.rect = .{ rnd.float(f32) * 30, rnd.float(f32) * 20, rnd.float(f32) * 30 + 1, rnd.float(f32) * 25 + 1 };
        const r = rnd.float(f32) * 8;
        q.radii = .{ r, r, r, r };
        q.clip = .{ 0, 0, W, H };
        q.fill = .{ 1, 0, 0, 1 };
        q.fill2 = .{ 0, 0, @floatFromInt(n % 3), @floatFromInt(n / 3 % 3) };
        q.border_color = .{ rnd.float(f32) * 60, rnd.float(f32) * 40, rnd.float(f32) * 60, rnd.float(f32) * 40 };
        if (n % 3 != 0) q.border_color[2] = rnd.float(f32) * 30 + 1;
        q.uv = .{ 0, @floor(rnd.float(f32) * 60), @floor(rnd.float(f32) * 60) + 2, 0 };
        q.params = .{ 0, 0, 0, if (n % 2 == 0) 1 else rnd.float(f32) };
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        raster.renderFloat(false, &.{q}, &.{}, pages, img_a, .{ 0, 0, W, H });
        var o: Out = .{ .mem = &scratch };
        try std.testing.expect(lower(&q, pages, img_b, &o));
        prim.runAll(false, o.slice(), .{ .pixels = &b, .width = W, .height = H }, .{ 0, 0, W, H });
        const d = maxDiff(&a, &b);
        if (d > 2) {
            std.debug.print("case {d} shape {d} spread {d}: diff {d}, prims {d}\n", .{ n, q.fill2[2], q.fill2[3], d, o.n });
            return error.TestUnexpectedResult;
        }
    }
}

test "a picture at its own size on whole pixels reads one texel, with the bytes of the bilinear sample" {
    const S = 64;
    const W = 48;
    const H = 32;
    var page: [S * S * 4]u8 = undefined;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2441);
    const rnd = prng.random();
    rnd.bytes(&page);
    const pages: raster.Pages = .{ .images = &page, .size = S };
    var one: usize = 0;
    for (0..600) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.image);
        const w: f32 = @floatFromInt(rnd.intRangeAtMost(u32, 1, 40));
        const h: f32 = @floatFromInt(rnd.intRangeAtMost(u32, 1, 40));
        q.rect = .{ @floatFromInt(rnd.intRangeAtMost(i32, -20, 30)), @floatFromInt(rnd.intRangeAtMost(i32, -20, 20)), w, h };
        q.uv = .{ @floatFromInt(rnd.intRangeAtMost(u32, 0, 30)), @floatFromInt(rnd.intRangeAtMost(u32, 0, 30)), w, h };
        q.params[3] = if (n % 3 == 0) rnd.float(f32) else 1;
        q.mesh[1] = @intCast(n % 2);
        // A half pixel, or another size: the four texels count.
        if (n % 5 == 3) q.rect[0] += 0.5;
        if (n % 5 == 4) q.uv[3] += 1;
        const img: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        var o: Out = .{};
        try std.testing.expect(lower(&q, pages, img, &o));
        if (o.n == 0) continue;
        const p = o.slice()[0];
        const fits = q.uv[0] + w <= S - 1 and q.uv[1] + h <= S - 1;
        if (n % 5 < 3 and fits) try std.testing.expectEqual(prim.Kind.tex, p.kind);
        if (n % 5 >= 3) try std.testing.expectEqual(prim.Kind.bilin, p.kind);
        try std.testing.expectEqual(p.kind == .tex and n % 2 == 1, p.solid == 1);
        var smooth = p;
        smooth.kind = .bilin;
        const all: [4]i32 = .{ 0, 0, W, H };
        prim.refRun(false, &p, .{ .pixels = &a, .width = W, .height = H }, all);
        prim.refRun(false, &smooth, .{ .pixels = &b, .width = W, .height = H }, all);
        try std.testing.expectEqualSlices(u8, &b, &a);
        one += @intFromBool(p.kind == .tex);
    }
    try std.testing.expect(one > 100);
}

test "a sharp flat box on whole pixels lowers to one fill, as the rbox gives" {
    const W = 64;
    const H = 48;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2457);
    const rnd = prng.random();
    for (0..400) |n| {
        rnd.bytes(&a);
        b = a;
        var q = quadOf(.box);
        q.rect = .{ @floor(rnd.float(f32) * 50 - 4), @floor(rnd.float(f32) * 40 - 4), @ceil(rnd.float(f32) * 40 + 1), @ceil(rnd.float(f32) * 6 + 1) };
        q.clip = .{ @floor(rnd.float(f32) * 8), @floor(rnd.float(f32) * 8), 40 + @floor(rnd.float(f32) * 20), 30 + @floor(rnd.float(f32) * 16) };
        q.fill = .{ rnd.float(f32), rnd.float(f32), rnd.float(f32), if (n % 3 == 0) 1 else rnd.float(f32) };
        q.fill2 = q.fill;
        q.params[3] = if (n % 2 == 0) 1 else rnd.float(f32);
        const img_a: raster.Image = .{ .width = W, .height = H, .pixels = &a };
        const img_b: raster.Image = .{ .width = W, .height = H, .pixels = &b };
        var c = a;
        const img_c: raster.Image = .{ .width = W, .height = H, .pixels = &c };
        try std.testing.expect(fillWhole(true, &q, img_c, .{ 0, 0, W, H }));
        var o: Out = .{ .mem = &scratch };
        try std.testing.expect(lower(&q, .{}, img_b, &o));
        try std.testing.expect(o.n <= 1);
        if (o.n == 1) try std.testing.expect(o.slice()[0].kind == .fill);
        prim.runAll(true, o.slice(), .{ .pixels = &b, .width = W, .height = H }, .{ 0, 0, W, H });
        // The route of the rbox, over the pixels of the box and one more.
        const b1 = raster.bounds(&q, 1, img_a);
        const fa = byte(q.fill[3] * q.params[3] * 255);
        if (b1[2] > b1[0] and b1[3] > b1[1] and fa > 0) {
            var p = rboxOf(&q, b1, fa, 0).?;
            p.x0 = @intCast(b1[0]);
            p.y0 = @intCast(b1[1]);
            p.x1 = @intCast(b1[2]);
            p.y1 = @intCast(b1[3]);
            prim.run(true, &p, .{ .pixels = &a, .width = W, .height = H }, .{ 0, 0, W, H });
        }
        try std.testing.expectEqualSlices(u8, &b, &c);
        for (0..W * H * 4) |i| if (a[i] != b[i]) {
            std.debug.print("case {d}: byte {d} (x {d} y {d}) rbox {d} fill {d}; rect {any} clip {any} fa {d} n {d}\n", .{ n, i, i / 4 % W, i / 4 / W, a[i], b[i], q.rect, q.clip, fa, o.n });
            return error.TestUnexpectedResult;
        };
    }
}

test "a part of a gradient lowers to nothing over pixels outside its window" {
    var a: [64 * 64 * 4]u8 = undefined;
    var scratch: [1 << 16]u8 = undefined;
    @memset(&a, 7);
    var q = quadOf(.box);
    q.rect = .{ 0, 0, 640, 640 };
    q.clip = .{ 0, 0, 64, 64 };
    q.fill = .{ 1, 0, 0, 1 };
    q.fill2 = .{ 0, 0, 1, 1 };
    q.params[0] = 1;
    q.params[1] = 0;
    // The first tenth of the line: x 0 to 64. The pixels cover t 0 to 0.1.
    q.uv = .{ 0.5, 1, 1, 1 };
    const img: raster.Image = .{ .width = 64, .height = 64, .pixels = &a };
    var o: Out = .{ .mem = &scratch };
    try std.testing.expect(lower(&q, .{}, img, &o));
    try std.testing.expectEqual(@as(usize, 0), o.n);
    q.uv = .{ 0, 0.5, 0, 1 };
    try std.testing.expect(lower(&q, .{}, img, &o));
    try std.testing.expect(o.n > 0);
}
