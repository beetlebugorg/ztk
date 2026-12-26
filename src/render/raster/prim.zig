//! The primitives of the integer raster spec (docs/dev/raster-spec.md):
//! the rules that give each pixel its bytes with integer math only. The
//! lowering turns each quad into a list of primitives; the CPU runs them
//! here, and the QPU runs the same rules in the shaders of
//! `shaders/prim_*.tcl`, so the two give the same bytes.
//!
//! The arithmetic: bytes, weights of 0 to 255, and `div255`, the
//! quotient by 255 rounded to the nearest, with no division. The blend
//! of a color byte `c` with the weight `w` over the byte `d` is
//! `div255(c * w + d * (255 - w))`.
//!
//! A primitive has a rectangle of whole pixels, `x0, y0` to `x1, y1`, x1
//! and y1 not included. A mask or a texture address is the address of
//! the texel of the pixel `(x0, y0)`; the pixel `(x, y)` reads the texel
//! at `(x - x0) * sx + (y - y0) * sy` bytes from it, so no address goes
//! below its buffer. A texture of `tex` has an affine texel position in
//! 16.16 fixed point, each step given as a magnitude and a sign, which
//! the 24-bit multiply of the QPU needs.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// `x / 255`, rounded to the nearest, for `0 <= x <= 255 * 255`.
pub inline fn div255(x: u32) u32 {
    const t = x + 128;
    return (t + (t >> 8)) >> 8;
}

/// The product of two weights.
pub inline fn mul8(a: u32, b: u32) u32 {
    return div255(a * b);
}

/// The blend of the color byte C with the weight W over the byte D.
pub inline fn mix(c: u32, d: u32, w: u32) u8 {
    return @intCast(div255(c * w + d * (255 - w)));
}

/// One pixel: the color bytes RGB with the weight W over DST. An opaque
/// target keeps its alpha byte.
pub inline fn blend(comptime alpha: bool, dst: *[4]u8, rgb: [3]u8, w: u32) void {
    if (w == 0) return;
    if (w == 255) {
        dst[0] = rgb[0];
        dst[1] = rgb[1];
        dst[2] = rgb[2];
        if (alpha) dst[3] = 255;
        return;
    }
    inline for (0..3) |i| dst[i] = mix(rgb[i], dst[i], w);
    if (alpha) dst[3] = mix(255, dst[3], w);
}

pub const Kind = enum(u8) { fill, mask, lcd, tex, texmask, bilin, erase, rbox };

/// The step of an affine position: `sign` 1 for a step down.
pub const Step = extern struct { mag: u32 = 0, neg: u32 = 0 };

/// One primitive: on the Pi, one item of a tile job of the V3D driver of
/// ztcl (`render/gpu/v3d.zig`).
pub const Prim = extern struct {
    x0: u16,
    y0: u16,
    x1: u16,
    y1: u16,
    kind: Kind,
    /// The weight of the whole primitive: fill alpha times opacity, as a
    /// byte.
    a: u8,
    /// tex, bilin: 0 for an image of the atlas page, with a border texel
    /// that repeats its edge (a bilinear read starts at most 2 texels
    /// before the end); 1 for a texture with no border.
    edge: u8 = 0,
    _pad: u8 = 0,
    /// The color bytes of fill, mask, and lcd. The fourth is not used.
    color: [4]u8 = .{ 0, 0, 0, 0 },
    /// mask, lcd, texmask: the address of the texel of (x0, y0), and the
    /// bytes from one pixel to the next in x and in y. An lcd mask has 3
    /// bytes for each pixel.
    m_addr: u64 = 0,
    m_sx: u32 = 0,
    m_sy: u32 = 0,
    /// tex, texmask: the address of texel (0, 0) of an RGBA texture, its
    /// size, and the bytes of a row.
    t_addr: u64 = 0,
    t_w: u16 = 0,
    t_h: u16 = 0,
    t_stride: u32 = 0,
    /// The texel position of (x0, y0) in 16.16, and its steps for one
    /// pixel in x and in y: u = tu0 + ux*(x - x0) + uy*(y - y0).
    tu0: i32 = 0,
    tv0: i32 = 0,
    ux: Step = .{},
    uy: Step = .{},
    vx: Step = .{},
    vy: Step = .{},

    pub const texels = texelsOf;
};

/// The target of the primitives: RGBA bytes, rows of `width` pixels.
pub const Target = struct { pixels: []u8, width: u32, height: u32 };

inline fn byteAt(addr: u64) u8 {
    const p: *const u8 = @ptrFromInt(@as(usize, @intCast(addr)));
    return p.*;
}

/// The step S times N, with its sign. N is at most 2**11, and the
/// magnitude below 2**20, as the 24-bit multiply needs.
inline fn stepTimes(s: Step, n: u32) i32 {
    const p: i32 = @intCast(s.mag * n);
    return if (s.neg != 0) -p else p;
}

fn texel(p: *const Prim, dx: u32, dy: u32) [4]u8 {
    const u = p.tu0 + stepTimes(p.ux, dx) + stepTimes(p.uy, dy);
    const v = p.tv0 + stepTimes(p.vx, dx) + stepTimes(p.vy, dy);
    const tu: u32 = @intCast(std.math.clamp(u >> 16, 0, @as(i32, p.t_w) - 1));
    const tv: u32 = @intCast(std.math.clamp(v >> 16, 0, @as(i32, p.t_h) - 1));
    const q: *const [4]u8 = @ptrFromInt(@as(usize, @intCast(p.t_addr + tv * p.t_stride + tu * 4)));
    return q.*;
}

/// The texels that the primitive P of a texture reads: the first and the
/// last column and row. A texture can be a page with many pictures, and
/// only this part of it has to be in memory for the V3D.
fn texelsOf(p: *const Prim) struct { x0: u32, y0: u32, x1: u32, y1: u32 } {
    const w: u32 = p.x1 - p.x0 - 1;
    const h: u32 = p.y1 - p.y0 - 1;
    // The position is affine, so its ends are at the corners.
    const u = ends(p.tu0, stepTimes(p.ux, w), stepTimes(p.uy, h));
    const v = ends(p.tv0, stepTimes(p.vx, w), stepTimes(p.vy, h));
    const more: i32 = @intFromBool(p.kind == .bilin);
    const lx = @as(i32, p.t_w) - 1;
    const ly = @as(i32, p.t_h) - 1;
    // A bilinear read past the end starts 2 texels before it.
    return .{
        .x0 = @intCast(std.math.clamp(u[0], 0, @max(lx - more, 0))),
        .y0 = @intCast(std.math.clamp(v[0], 0, @max(ly - more, 0))),
        .x1 = @intCast(std.math.clamp(u[1] + more, 0, lx)),
        .y1 = @intCast(std.math.clamp(v[1] + more, 0, ly)),
    };
}

/// The first and the last texel from START with the steps A and B.
fn ends(start: i32, a: i32, b: i32) [2]i32 {
    return .{ (start + @min(a, 0) + @min(b, 0)) >> 16, (start + @max(a, 0) + @max(b, 0)) >> 16 };
}

/// The bilinear sample of the texture of P at the pixel DX, DY: the four
/// texels around the position, mixed with 8-bit fractions.
fn bilinear(p: *const Prim, dx: u32, dy: u32) [4]u8 {
    const u = p.tu0 + stepTimes(p.ux, dx) + stepTimes(p.uy, dy);
    const v = p.tv0 + stepTimes(p.vx, dx) + stepTimes(p.vy, dy);
    const lx: i32 = @as(i32, p.t_w) - 2 + p.edge;
    const ly: i32 = @as(i32, p.t_h) - 2 + p.edge;
    const cu = std.math.clamp(u, 0, @max(lx, 0) << 16);
    const cv = std.math.clamp(v, 0, @max(ly, 0) << 16);
    const x0: u32 = @intCast(cu >> 16);
    const y0: u32 = @intCast(cv >> 16);
    const fx: u32 = @intCast((cu >> 8) & 255);
    const fy: u32 = @intCast((cv >> 8) & 255);
    const x1 = @min(x0 + 1, @as(u32, p.t_w) - 1);
    const y1 = @min(y0 + 1, @as(u32, p.t_h) - 1);
    const at = struct {
        fn f(q: *const Prim, x: u32, y: u32) *const [4]u8 {
            return @ptrFromInt(@as(usize, @intCast(q.t_addr + y * q.t_stride + x * 4)));
        }
    }.f;
    const c00 = at(p, x0, y0);
    const c10 = at(p, x1, y0);
    const c01 = at(p, x0, y1);
    const c11 = at(p, x1, y1);
    var out: [4]u8 = undefined;
    inline for (0..4) |k| {
        const top = @as(u32, c00[k]) * (256 - fx) + @as(u32, c10[k]) * fx;
        const bot = @as(u32, c01[k]) * (256 - fx) + @as(u32, c11[k]) * fx;
        out[k] = @intCast((top * (256 - fy) + bot * fy + 32768) >> 16);
    }
    return out;
}

/// Runs one primitive over the rows Y0 to Y1 of its rectangle, cut to
/// REGION (x0, y0, x1, y1).
/// The reference of the spec: the same bytes as `run`, a pixel at a
/// time, written from the spec by hand. The tests compare the code from
/// the shaders with it.
pub fn refRun(comptime alpha: bool, p: *const Prim, t: Target, region: [4]i32) void {
    const x0: i32 = @max(p.x0, region[0]);
    const y0: i32 = @max(p.y0, region[1]);
    const x1: i32 = @min(@min(p.x1, region[2]), @as(i32, @intCast(t.width)));
    const y1: i32 = @min(@min(p.y1, region[3]), @as(i32, @intCast(t.height)));
    if (x1 <= x0 or y1 <= y0 or p.a == 0) return;
    const stride = @as(usize, t.width) * 4;
    var y = y0;
    while (y < y1) : (y += 1) {
        const row = t.pixels[@as(usize, @intCast(y)) * stride ..][0..stride];
        const dy: u32 = @intCast(y - p.y0);
        var x = x0;
        while (x < x1) : (x += 1) {
            const dst: *[4]u8 = row[@as(usize, @intCast(x)) * 4 ..][0..4];
            const dx: u32 = @intCast(x - p.x0);
            const rgb = [3]u8{ p.color[0], p.color[1], p.color[2] };
            switch (p.kind) {
                .fill => blend(alpha, dst, rgb, p.a),
                .mask => blend(alpha, dst, rgb, mul8(byteAt(p.m_addr + dx * p.m_sx + dy * p.m_sy), p.a)),
                .lcd => {
                    const at = p.m_addr + dx * p.m_sx + dy * p.m_sy;
                    const m = [3]u32{ byteAt(at), byteAt(at + 1), byteAt(at + 2) };
                    if (alpha) {
                        // A target with alpha has no order of subpixels:
                        // the mean of the three.
                        blend(true, dst, rgb, mul8(div255((m[0] + m[1] + m[2]) * 85), p.a));
                    } else inline for (0..3) |i| {
                        dst[i] = mix(rgb[i], dst[i], mul8(m[i], p.a));
                    }
                },
                .tex => {
                    const c = texel(p, dx, dy);
                    blend(alpha, dst, .{ c[0], c[1], c[2] }, mul8(c[3], p.a));
                },
                .erase => {
                    const k = 255 - mul8(byteAt(p.m_addr + dx * p.m_sx + dy * p.m_sy), p.a);
                    for (dst) |*c| c.* = @intCast(div255(@as(u32, c.*) * k));
                },
                .bilin => {
                    const c = bilinear(p, dx, dy);
                    blend(alpha, dst, .{ c[0], c[1], c[2] }, mul8(c[3], p.a));
                },
                .texmask => {
                    const c = texel(p, dx, dy);
                    const m = byteAt(p.m_addr + dx * p.m_sx + dy * p.m_sy);
                    blend(alpha, dst, .{ c[0], c[1], c[2] }, mul8(mul8(c[3], m), p.a));
                },
                .rbox => {
                    const b = rboxOf(p);
                    const px = (x << 8) + 128;
                    const py = (y << 8) + 128;
                    const co = cover(px, py, b.x0, b.y0, b.x1, b.y1, b.ro);
                    const ci = cover(px, py, b.x0 + b.bw, b.y0 + b.bw, b.x1 - b.bw, b.y1 - b.bw, b.ri);
                    blend(alpha, dst, rgb, mul8(ci, p.color[3]));
                    const bc: [4]u8 = @bitCast(p.m_sx);
                    blend(alpha, dst, .{ bc[0], bc[1], bc[2] }, mul8(co -| ci, bc[3]));
                },
            }
            // An opaque target: the alpha byte of each pixel of a primitive
            // is 255. An erase takes it away as any other byte.
            if (!alpha and p.kind != .erase) dst[3] = 255;
        }
    }
}

/// The shape of an rbox: the outer box and its radius, the border width,
/// and the inner radius, in 256ths of a pixel.
const RBox = struct { x0: i32, y0: i32, x1: i32, y1: i32, ro: i32, bw: i32, ri: i32 };

/// An rbox keeps its shape in the fields of the textures: tu0 tv0 the
/// top left, ux the bottom right, uy the outer radius and the border
/// width, vx.mag the inner radius. `color` is the fill with its alpha in
/// the fourth byte, and m_sx the border as 4 bytes.
pub fn rboxOf(p: *const Prim) RBox {
    return .{ .x0 = p.tu0, .y0 = p.tv0, .x1 = @bitCast(p.ux.mag), .y1 = @bitCast(p.ux.neg), .ro = @bitCast(p.uy.mag), .bw = @bitCast(p.uy.neg), .ri = @bitCast(p.vx.mag) };
}

/// The floor of the square root of N, for 0 <= N < 2**31, as the proc
/// isqrt of the shaders: one bit at a time, each step at most 46340.
fn isqrt(n: i32) i32 {
    var r: i32 = 0;
    var bit: i32 = 1 << 15;
    while (bit > 0) : (bit >>= 1) {
        const t = @min(r + bit, 46340);
        if (t * t <= n) r = t;
    }
    return r;
}

/// The coverage (0 to 255) of the pixel center PX PY by a box with round
/// corners, all in 256ths of a pixel, as the proc cover of the shaders.
fn cover(px: i32, py: i32, x0: i32, y0: i32, x1: i32, y1: i32, r: i32) u32 {
    const dx = @max(x0 + r - px, px - x1 + r);
    const dy = @max(y0 + r - py, py - y1 + r);
    const ox = @min(@max(dx, 0), r + 256);
    const oy = @min(@max(dy, 0), r + 256);
    const sd = if (@min(dx, dy) > 0) isqrt(ox * ox + oy * oy) - r else @max(dx, dy) - r;
    const c: u32 = @intCast(std.math.clamp(128 - sd, 0, 256));
    return (c * 255 + 128) >> 8;
}

/// Runs the primitives in order over REGION.
/// The functions of the primitives that tools/prim-gen writes from the
/// QPU shaders: 16 pixels at a time, with the bits of the QPU.
pub const lanes = @import("prim_lanes");

pub const max_uniforms = 26;

/// The shaders of the primitives (`shaders/prim_*.tcl`), each after the
/// procs of `shaders/prim.tcl`: the source of the code of the QPU and of
/// the lanes of the CPU (`tools/prim-gen`).
pub const texts = struct {
    const prelude = @embedFile("shaders/prim.tcl");
    pub const fill = prelude ++ @embedFile("shaders/prim_fill.tcl");
    pub const mask = prelude ++ @embedFile("shaders/prim_mask.tcl");
    pub const lcd = prelude ++ @embedFile("shaders/prim_lcd.tcl");
    pub const tex = prelude ++ @embedFile("shaders/prim_tex.tcl");
    pub const texmask = prelude ++ @embedFile("shaders/prim_texmask.tcl");
    pub const bilin = prelude ++ @embedFile("shaders/prim_bilin.tcl");
    pub const erase = prelude ++ @embedFile("shaders/prim_erase.tcl");
    pub const rbox = prelude ++ @embedFile("shaders/prim_rbox.tcl");
};

/// The shader of each kind, in the order of `Kind`: the programs of the
/// GPU.
pub const programs = blk: {
    const names = @typeInfo(Kind).@"enum".field_names;
    var list: [names.len][]const u8 = undefined;
    for (names, 0..) |n, k| list[k] = @field(texts, n);
    break :blk list;
};

/// The uniforms of the shader of P, and their count. BUS gives the
/// address that a shader reads for an address of memory: the address of
/// the bus on the QPU, or an offset with a tag on the CPU (`lanes.Mem`).
/// SH is the bit of each channel in the word of a pixel (r, g, b, a),
/// and AF 1 for a target with alpha.
pub fn uniforms(p: *const Prim, bus: anytype, sh: [4]u32, af: u32, out: *[max_uniforms]u32) usize {
    const c = p.color;
    const v: []const u32 = switch (p.kind) {
        .erase => &.{ p.a, bus.of(p.m_addr), p.m_sx, p.m_sy, p.x0, p.y0 },
        .fill => &.{ c[0], c[1], c[2], p.a, sh[0], sh[1], sh[2], sh[3], af },
        .rbox => &.{ c[0], c[1], c[2], c[3], p.m_sx & 255, (p.m_sx >> 8) & 255, (p.m_sx >> 16) & 255, p.m_sx >> 24, sh[0], sh[1], sh[2], sh[3], af, @bitCast(p.tu0), @bitCast(p.tv0), p.ux.mag, p.ux.neg, p.uy.mag, p.uy.neg, p.vx.mag },
        .mask, .lcd => &.{ c[0], c[1], c[2], p.a, sh[0], sh[1], sh[2], sh[3], af, bus.of(p.m_addr), p.m_sx, p.m_sy, p.x0, p.y0 },
        .tex, .texmask, .bilin => &.{
            p.a,              sh[0],    sh[1],    sh[2],      sh[3],           af,              p.x0,                                                               p.y0,
            bus.of(p.t_addr), p.t_w,    p.t_h,    p.t_stride, @bitCast(p.tu0), @bitCast(p.tv0), p.ux.mag,                                                           p.ux.neg,
            p.uy.mag,         p.uy.neg, p.vx.mag, p.vx.neg,   p.vy.mag,        p.vy.neg,        if (p.kind == .bilin) p.edge else @intFromBool(p.kind == .texmask), if (p.kind == .texmask) bus.of(p.m_addr) else 0,
            p.m_sx,           p.m_sy,
        },
    };
    @memcpy(out[0..v.len], v);
    return v.len;
}

/// The addresses of the CPU: the texture from base 0, the mask from base
/// 1 (bit 31 set).
const CpuBus = struct {
    t: u64,
    m: u64,
    fn of(b: CpuBus, addr: u64) u32 {
        if (addr == b.m and addr != b.t) return 1 << 31;
        return 0;
    }
};

/// Sets each pixel of ROW (4 bytes for each pixel) to PX, 8 pixels at a
/// time. A `@memset` of [4]u8 values compiles to a store of each byte.
pub fn fillPixels(row: []u8, px: [4]u8) void {
    const V = @Vector(8, u32);
    const v: u32 = @bitCast(px);
    const sv: V = @splat(v);
    const n = row.len / 4;
    var i: usize = 0;
    while (i + 8 <= n) : (i += 8) {
        const dst: *align(1) V = @ptrCast(row[i * 4 ..][0..32]);
        dst.* = sv;
    }
    while (i < n) : (i += 1) {
        const dst: *align(1) u32 = @ptrCast(row[i * 4 ..][0..4]);
        dst.* = v;
    }
}

/// Each source channel replaces the destination when the weight is 255.
pub fn fillOpaque(t: Target, color: [4]u8, x0: i32, y0: i32, x1: i32, y1: i32) void {
    const stride = @as(usize, t.width) * 4;
    const start = @as(usize, @intCast(x0)) * 4;
    const end = @as(usize, @intCast(x1)) * 4;
    var y: usize = @intCast(y0);
    while (y < y1) : (y += 1) fillPixels(t.pixels[y * stride ..][start..end], color);
}

/// Runs the primitive P over the pixels of its rectangle in REGION, with
/// the functions that the shader compiler writes from the QPU shaders:
/// the same source and the same bits as the QPU. ALPHA for a target with
/// alpha.
pub fn run(comptime alpha: bool, p: *const Prim, t: Target, region: [4]i32) void {
    const x0: i32 = @max(p.x0, region[0]);
    const y0: i32 = @max(p.y0, region[1]);
    const x1: i32 = @min(@min(p.x1, region[2]), @as(i32, @intCast(t.width)));
    const y1: i32 = @min(@min(p.y1, region[3]), @as(i32, @intCast(t.height)));
    if (x1 <= x0 or y1 <= y0 or p.a == 0) return;
    if (p.kind == .fill and p.a == 255) {
        fillOpaque(t, .{ p.color[0], p.color[1], p.color[2], 255 }, x0, y0, x1, y1);
        return;
    }
    if (p.kind == .mask and p.m_sx == 1) return runMask(alpha, p, t, x0, y0, x1, y1);
    const bus: CpuBus = .{ .t = p.t_addr, .m = p.m_addr };
    var u: [max_uniforms]u32 = undefined;
    const nu = uniforms(p, bus, .{ 0, 8, 16, 24 }, @intFromBool(alpha), &u);
    const tb: [*]const u8 = if (p.t_addr != 0) @ptrFromInt(@as(usize, @intCast(p.t_addr))) else @ptrFromInt(@intFromPtr(&u));
    const mb: [*]const u8 = if (p.m_addr != 0) @ptrFromInt(@as(usize, @intCast(p.m_addr))) else tb;
    const mem: lanes.Mem = .{ .base = .{ tb, if (p.kind == .texmask) mb else if (p.t_addr == 0) mb else tb } };
    const mem2: lanes.Mem = if (p.kind == .mask or p.kind == .lcd or p.kind == .erase) .{ .base = .{ mb, mb } } else mem;
    const stride = @as(usize, t.width) * 4;
    const step: lanes.V = .{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
    var y = y0;
    while (y < y1) : (y += 1) {
        const row = t.pixels[@as(usize, @intCast(y)) * stride ..];
        var x = x0;
        while (x < x1) : (x += 16) {
            const n: usize = @intCast(@min(16, x1 - x));
            var tile: lanes.V = undefined;
            inline for (0..16) |l| {
                const lx: usize = @intCast(x + @as(i32, @intCast(@min(l, n - 1))));
                tile[l] = std.mem.readInt(u32, row[lx * 4 ..][0..4], .little);
            }
            const last: lanes.V = @splat(@intCast(x1 - 1));
            const xs = @min(@as(lanes.V, @splat(@intCast(x))) + step, last);
            const ys: lanes.V = @splat(@intCast(y));
            const out = switch (p.kind) {
                .fill => lanes.fill(u[0..nu], xs, ys, tile, mem),
                .mask => lanes.mask(u[0..nu], xs, ys, tile, mem2),
                .lcd => lanes.lcd(u[0..nu], xs, ys, tile, mem2),
                .tex => lanes.tex(u[0..nu], xs, ys, tile, mem),
                .texmask => lanes.texmask(u[0..nu], xs, ys, tile, mem),
                .bilin => lanes.bilin(u[0..nu], xs, ys, tile, mem),
                .erase => lanes.erase(u[0..nu], xs, ys, tile, mem2),
                .rbox => lanes.rbox(u[0..nu], xs, ys, tile, mem),
            };
            const words: [16]u32 = out;
            for (0..n) |l| {
                const lx: usize = @intCast(x + @as(i32, @intCast(l)));
                std.mem.writeInt(u32, row[lx * 4 ..][0..4], words[l], .little);
            }
        }
    }
}

/// A contiguous mask needs no address gather. Multiplying a byte by a
/// weight, adding the complementary product and rounding fit in u16.
inline fn div255v(v: anytype) @TypeOf(v) {
    const t = v + @as(@TypeOf(v), @splat(128));
    return (t + (t >> @splat(8))) >> @splat(8);
}

inline fn maskGroup(comptime alpha: bool, comptime n: usize, src: *const [n]u8, dst: *[4 * n]u8, color: [4]u8, opacity: u8) void {
    const Mask = @Vector(n, u8);
    const Wide = @Vector(n, u16);
    const Bytes = @Vector(4 * n, u8);
    const pixels = @Vector(n, u32);
    const alpha_bits: pixels = @splat(@bitCast([4]u8{ 0, 0, 0, 255 }));
    const mask: Mask = src.*;
    if (@reduce(.Or, mask) == 0) {
        if (!alpha) dst.* = @bitCast(@as(pixels, @bitCast(dst.*)) | alpha_bits);
        return;
    }
    const paint: pixels = @splat(@bitCast(color));
    if (opacity == 255 and @reduce(.And, mask) == 255) {
        dst.* = @bitCast(paint);
        return;
    }
    const weights: Wide = if (opacity == 255) mask else div255v(@as(Wide, mask) * @as(Wide, @splat(opacity)));
    const old: Bytes = dst.*;
    const ink: Bytes = @bitCast(paint);
    // Repeat a weight for RGBA. div255 rounds once for opacity and once
    // more for the blend, including alpha when the target carries it.
    const channels = comptime blk: {
        var indexes: [4 * n]i32 = undefined;
        for (&indexes, 0..) |*k, i| k.* = @intCast(i / 4);
        break :blk @as(@Vector(n * 4, i32), indexes);
    };
    const Lane = @Vector(4 * n, u16);
    const w: Lane = @shuffle(u16, weights, undefined, channels);
    const result: Bytes = @intCast(div255v(@as(Lane, ink) * w + @as(Lane, old) * (@as(Lane, @splat(255)) - w)));
    dst.* = if (alpha) @bitCast(result) else @bitCast(@as(pixels, @bitCast(result)) | alpha_bits);
}

fn runMask(comptime alpha: bool, p: *const Prim, t: Target, x0: i32, y0: i32, x1: i32, y1: i32) void {
    const first = p.m_addr + @as(u64, @intCast(x0 - p.x0)) + @as(u64, @intCast(y0 - p.y0)) * p.m_sy;
    const mask: [*]const u8 = @ptrFromInt(@as(usize, @intCast(first)));
    const color = [4]u8{ p.color[0], p.color[1], p.color[2], 255 };
    const len: usize = @intCast(x1 - x0);
    const height: usize = @intCast(y1 - y0);
    const base: usize = @as(usize, @intCast(y0)) * t.width + @as(usize, @intCast(x0));
    for (0..height) |i| {
        const src = mask[i * p.m_sy ..][0..len];
        const dst = t.pixels[(base + i * t.width) * 4 ..][0 .. 4 * len];
        var x: usize = 0;
        inline for ([_]usize{ 8, 4 }) |n| {
            while (x + n <= len) : (x += n) maskGroup(alpha, n, src[x..][0..n], dst[4 * x ..][0 .. 4 * n], color, p.a);
        }
        for (src[x..], x..) |m, k| {
            const pixel = dst[4 * k ..][0..4];
            blend(alpha, pixel, color[0..3].*, mul8(m, p.a));
            if (!alpha) pixel[3] = 255;
        }
    }
}

test "contiguous mask matches the primitive for every opacity, byte and tail" {
    const W = 265;
    var src: [W * 2]u8 = undefined;
    for (&src, 0..) |*x, i| x.* = @truncate(i);
    var rng = std.Random.DefaultPrng.init(9812);
    var expected: [W * 2 * 4]u8 = undefined;
    for (0..256) |a| {
        rng.random().bytes(&expected);
        const p: Prim = .{ .kind = .mask, .x0 = 2, .y0 = 0, .x1 = W, .y1 = 2, .color = .{ 17, 64, 221, 0 }, .m_addr = @intFromPtr(&src), .m_sx = 1, .m_sy = W, .a = @intCast(a) };
        inline for (.{ true, false }) |alpha| {
            for ([_]usize{ 256, a % 31 + 1 }) |w| {
                const region = [4]i32{ 3, 0, @intCast(w + 3), 2 };
                var actual = expected;
                refRun(alpha, &p, .{ .pixels = &expected, .width = W, .height = 2 }, region);
                run(alpha, &p, .{ .pixels = &actual, .width = W, .height = 2 }, region);
                try std.testing.expectEqualSlices(u8, &expected, &actual);
            }
        }
    }
}

test "the even groups of a mask equal the reference" {
    // Runs of 0, of 255, and of other bytes, wider than a group.
    var mem: [96 * 6]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(2474);
    const rnd = prng.random();
    const W = 90;
    var a: [W * 6 * 4]u8 = undefined;
    for (0..200) |n| {
        var i: usize = 0;
        while (i < mem.len) {
            const end = @min(mem.len, i + rnd.intRangeAtMost(usize, 1, 60));
            const v: u8 = switch (rnd.uintLessThan(u8, 5)) {
                0, 1 => 0,
                2, 3 => 255,
                else => rnd.int(u8),
            };
            @memset(mem[i..end], v);
            i = end;
        }
        rnd.bytes(&a);
        var b = a;
        const p: Prim = .{
            .x0 = rnd.uintLessThan(u16, 9),
            .y0 = 0,
            .x1 = W,
            .y1 = 5,
            .kind = .mask,
            .a = if (n % 4 < 2) 255 else rnd.int(u8),
            .color = .{ rnd.int(u8), rnd.int(u8), rnd.int(u8), 0 },
            .m_addr = @intFromPtr(&mem),
            .m_sx = 1,
            .m_sy = 91,
        };
        const region: [4]i32 = .{ rnd.uintLessThan(u8, 20), 1, W, 6 };
        if (n % 2 == 1) {
            refRun(true, &p, .{ .pixels = &a, .width = W, .height = 6 }, region);
            run(true, &p, .{ .pixels = &b, .width = W, .height = 6 }, region);
        } else {
            refRun(false, &p, .{ .pixels = &a, .width = W, .height = 6 }, region);
            run(false, &p, .{ .pixels = &b, .width = W, .height = 6 }, region);
        }
        try std.testing.expectEqualSlices(u8, &a, &b);
    }
}

test "the primitives of the shader compiler equal the reference" {
    var mem: [8192]u8 align(16) = undefined;
    var prng = std.Random.DefaultPrng.init(2440);
    const rnd = prng.random();
    rnd.bytes(&mem);
    for (mem[0..2048]) |*m| m.* = switch (rnd.uintLessThan(u8, 4)) {
        0 => 0,
        1 => 255,
        else => m.*,
    };
    const W = 40;
    const H = 12;
    var a: [W * H * 4]u8 = undefined;
    for (0..800) |n| {
        rnd.bytes(&a);
        var b = a;
        const x0 = rnd.intRangeAtMost(u16, 0, 30);
        const y0 = rnd.intRangeAtMost(u16, 0, 8);
        var p: Prim = .{
            .x0 = x0,
            .y0 = y0,
            .x1 = x0 + rnd.intRangeAtMost(u16, 1, 24),
            .y1 = y0 + rnd.intRangeAtMost(u16, 1, 6),
            .kind = @fromBackingInt(@intCast(n % 8)),
            .a = if (n % 4 == 0) 255 else rnd.int(u8),
            .color = .{ rnd.int(u8), rnd.int(u8), rnd.int(u8), 0 },
        };
        const pw: u32 = p.x1 - p.x0;
        if (p.kind == .mask or p.kind == .lcd or p.kind == .texmask or p.kind == .erase) {
            p.m_sx = if (p.kind == .lcd) 3 else rnd.intRangeAtMost(u32, 0, 1);
            p.m_sy = rnd.intRangeAtMost(u32, 0, 1) * pw * p.m_sx + rnd.intRangeAtMost(u32, 0, 3);
            p.m_addr = @intFromPtr(&mem) + rnd.intRangeAtMost(u32, 0, 600);
        }
        if (p.kind == .tex or p.kind == .texmask or p.kind == .bilin) {
            p.edge = rnd.int(u1);
            p.t_addr = @intFromPtr(&mem) + 4096;
            p.t_w = rnd.intRangeAtMost(u16, 1, 16);
            p.t_h = rnd.intRangeAtMost(u16, 1, 16);
            p.t_stride = 64;
            p.tu0 = rnd.intRangeAtMost(i32, -(4 << 16), 20 << 16);
            p.tv0 = rnd.intRangeAtMost(i32, -(4 << 16), 20 << 16);
            inline for (.{ "ux", "uy", "vx", "vy" }) |f| {
                @field(p, f) = .{ .mag = rnd.intRangeAtMost(u32, 0, 2 << 16), .neg = rnd.int(u1) };
            }
        }
        if (p.kind == .rbox) {
            // A box near the rectangle, with corners from sharp to round
            // and a border from none to thick.
            p.color[3] = if (n % 3 == 0) 255 else rnd.int(u8);
            p.m_sx = rnd.int(u32);
            const bx0: i32 = (@as(i32, p.x0) << 8) + rnd.intRangeAtMost(i32, -640, 640);
            const by0: i32 = (@as(i32, p.y0) << 8) + rnd.intRangeAtMost(i32, -640, 640);
            const bx1: i32 = bx0 + rnd.intRangeAtMost(i32, 128, 6400);
            const by1: i32 = by0 + rnd.intRangeAtMost(i32, 128, 1920);
            const ro = rnd.intRangeAtMost(i32, 0, @divTrunc(@min(bx1 - bx0, by1 - by0), 2));
            const bw = rnd.intRangeAtMost(i32, 0, @divTrunc(@min(bx1 - bx0, by1 - by0), 3));
            p.tu0 = bx0;
            p.tv0 = by0;
            p.ux = .{ .mag = @bitCast(bx1), .neg = @bitCast(by1) };
            p.uy = .{ .mag = @bitCast(ro), .neg = @bitCast(bw) };
            p.vx = .{ .mag = @bitCast(@as(i32, @max(ro - bw, 0))) };
        }
        const all: [4]i32 = .{ 0, 0, W, H };
        if (n % 2 == 1) {
            refRun(true, &p, .{ .pixels = &a, .width = W, .height = H }, all);
            run(true, &p, .{ .pixels = &b, .width = W, .height = H }, all);
        } else {
            refRun(false, &p, .{ .pixels = &a, .width = W, .height = H }, all);
            run(false, &p, .{ .pixels = &b, .width = W, .height = H }, all);
        }
        if (!std.mem.eql(u8, &a, &b)) {
            std.debug.print("case {d} kind {s}\n", .{ n, @tagName(p.kind) });
            return error.TestUnexpectedResult;
        }
    }
}

pub fn runAll(comptime alpha: bool, prims: []const Prim, t: Target, region: [4]i32) void {
    for (prims) |*p| run(alpha, p, t, region);
}

test "div255 equals the rounded quotient for each product of two bytes" {
    var x: u32 = 0;
    while (x <= 255 * 255) : (x += 1) {
        const want: u32 = @intFromFloat(@round(@as(f64, @floatFromInt(x)) / 255));
        try std.testing.expectEqual(want, div255(x));
    }
}

test "the blend keeps a pixel at weight 0 and writes the color at 255" {
    var d = [4]u8{ 10, 20, 30, 40 };
    blend(false, &d, .{ 200, 100, 50 }, 0);
    try std.testing.expectEqual([4]u8{ 10, 20, 30, 40 }, d);
    blend(false, &d, .{ 200, 100, 50 }, 255);
    try std.testing.expectEqual([4]u8{ 200, 100, 50, 40 }, d);
    blend(true, &d, .{ 0, 0, 0 }, 128);
    try std.testing.expectEqual([4]u8{ 100, 50, 25, 148 }, d);
}

test "the primitives read their texels from the first pixel" {
    var px: [8 * 4 * 4]u8 = @splat(0);
    const t: Target = .{ .pixels = &px, .width = 8, .height = 4 };
    // A mask of 2 by 2 at pixels 3 to 5, rows 1 to 3.
    const m = [_]u8{ 255, 0, 51, 102 };
    const p: Prim = .{ .x0 = 3, .y0 = 1, .x1 = 5, .y1 = 3, .kind = .mask, .a = 255, .color = .{ 255, 255, 255, 0 }, .m_addr = @intFromPtr(&m), .m_sx = 1, .m_sy = 2 };
    run(false, &p, t, .{ 0, 0, 8, 4 });
    try std.testing.expectEqual(@as(u8, 255), px[(1 * 8 + 3) * 4]);
    try std.testing.expectEqual(@as(u8, 0), px[(1 * 8 + 4) * 4]);
    try std.testing.expectEqual(@as(u8, 51), px[(2 * 8 + 3) * 4]);
    try std.testing.expectEqual(@as(u8, 102), px[(2 * 8 + 4) * 4]);
    // A texture of 2 by 1 texels stretched to 4 pixels: the nearest texel.
    const tx = [_]u8{ 9, 9, 9, 255, 7, 7, 7, 255 };
    const q: Prim = .{ .x0 = 0, .y0 = 3, .x1 = 4, .y1 = 4, .kind = .tex, .a = 255, .t_addr = @intFromPtr(&tx), .t_w = 2, .t_h = 1, .t_stride = 8, .ux = .{ .mag = 1 << 15 } };
    run(false, &q, t, .{ 0, 0, 8, 4 });
    try std.testing.expectEqual([4]u8{ 9, 9, 7, 7 }, [4]u8{ px[(3 * 8) * 4], px[(3 * 8 + 1) * 4], px[(3 * 8 + 2) * 4], px[(3 * 8 + 3) * 4] });
}

// The image page has up to 4096 rows (`ImagePage.max_rows`, ztk#2573). The
// Pi draws with these programs, and their products are of 24-bit factors.
test "the primitives read each row of an image page of 4096 rows" {
    const gpa = std.testing.allocator;
    const tw = 1024;
    const th = 4096;
    const tex = try gpa.alignedAlloc(u8, .@"4", tw * th * 4);
    defer gpa.free(tex);
    for (std.mem.bytesAsSlice(u32, tex), 0..) |*c, i| c.* = @truncate((i *% 2654435761) >> 7);
    const W = 48;
    const H = 40;
    var a: [W * H * 4]u8 = undefined;
    var b: [W * H * 4]u8 = undefined;
    var mask: [W * H]u8 = undefined;
    for (&mask, 0..) |*m, i| m.* = @truncate((i *% 2654435761) >> 11);
    const all: [4]i32 = .{ 0, 0, W, H };
    // The top, each place where the page grew, and the last rows, at the
    // size of the image, smaller, and past the end of the page.
    for ([_]i32{ 0, 1000, 2040, 3060, 4040, 4090 }) |row| for ([_]u32{ 1 << 16, 90000, 23000 }) |step| for ([_]Kind{ .tex, .texmask, .bilin }) |kind| {
        const p: Prim = .{ .x0 = 0, .y0 = 0, .x1 = W, .y1 = H, .kind = kind, .a = 255, .m_addr = if (kind == .texmask) @intFromPtr(&mask) else 0, .m_sx = 1, .m_sy = W, .t_addr = @intFromPtr(tex.ptr), .t_w = tw, .t_h = th, .t_stride = tw * 4, .tu0 = 960 << 16, .tv0 = row << 16, .ux = .{ .mag = step }, .vy = .{ .mag = step } };
        @memset(&a, 90);
        @memset(&b, 90);
        run(false, &p, .{ .pixels = &a, .width = W, .height = H }, all);
        refRun(false, &p, .{ .pixels = &b, .width = W, .height = H }, all);
        try std.testing.expectEqualSlices(u8, &b, &a);
    };
}

test "speed of the primitives: the code from the shaders and the reference" {
    if (@import("builtin").mode == .debug) return error.SkipZigTest;
    const W = 800;
    const H = 480;
    const px = try std.testing.allocator.alloc(u8, W * H * 4);
    defer std.testing.allocator.free(px);
    @memset(px, 90);
    var mask: [W * H]u8 = undefined;
    for (&mask, 0..) |*m, i| m.* = @truncate(i *% 2654435761 >> 24);
    var tex: [64 * 64 * 4]u8 = undefined;
    for (&tex, 0..) |*m, i| m.* = @truncate(i *% 40503 >> 7);
    const t: Target = .{ .pixels = px, .width = W, .height = H };
    const all: [4]i32 = .{ 0, 0, W, H };
    const kinds = [_]Prim{
        .{ .x0 = 0, .y0 = 0, .x1 = W, .y1 = H, .kind = .fill, .a = 200, .color = .{ 10, 20, 30, 0 } },
        .{ .x0 = 0, .y0 = 0, .x1 = W, .y1 = H, .kind = .mask, .a = 255, .color = .{ 10, 20, 30, 0 }, .m_addr = @intFromPtr(&mask), .m_sx = 1, .m_sy = W },
        .{ .x0 = 0, .y0 = 0, .x1 = W, .y1 = H, .kind = .bilin, .a = 255, .t_addr = @intFromPtr(&tex), .t_w = 64, .t_h = 64, .t_stride = 256, .ux = .{ .mag = 5000 }, .vy = .{ .mag = 5000 } },
    };
    for (kinds) |p| {
        var best = [2]u64{ std.math.maxInt(u64), std.math.maxInt(u64) };
        for (0..5) |_| {
            const io = std.testing.io;
            const t0 = std.Io.Clock.awake.now(io).toNanoseconds();
            refRun(false, &p, t, all);
            const t1 = std.Io.Clock.awake.now(io).toNanoseconds();
            run(false, &p, t, all);
            const t2 = std.Io.Clock.awake.now(io).toNanoseconds();
            best[0] = @min(best[0], @as(u64, @intCast(t1 - t0)));
            best[1] = @min(best[1], @as(u64, @intCast(t2 - t1)));
        }
        std.debug.print("{s}: reference {d} us, shader code {d} us\n", .{ @tagName(p.kind), best[0] / 1000, best[1] / 1000 });
    }
}

test "texels: a texture outside of them changes no pixel, and one inside is read" {
    const W = 24;
    const H = 24;
    const N = 40;
    var prng = std.Random.DefaultPrng.init(2573);
    const rnd = prng.random();
    var tex: [N * N * 4]u8 = undefined;
    var used: [N * N * 4]u8 = undefined;
    var tight: usize = 0;
    for (0..2000) |i| {
        rnd.bytes(&tex);
        const kind: Kind = if (i % 2 == 0) .tex else .bilin;
        const p: Prim = .{
            .x0 = 3,
            .y0 = 2,
            .x1 = 3 + rnd.intRangeAtMost(u16, 1, 20),
            .y1 = 2 + rnd.intRangeAtMost(u16, 1, 20),
            .kind = kind,
            .a = 255,
            .edge = rnd.int(u1),
            .t_addr = @intFromPtr(&used),
            .t_w = N,
            .t_h = N,
            .t_stride = N * 4,
            .tu0 = rnd.intRangeAtMost(i32, -4 << 16, 42 << 16),
            .tv0 = rnd.intRangeAtMost(i32, -4 << 16, 42 << 16),
            .ux = .{ .mag = rnd.intRangeAtMost(u32, 0, 3 << 16), .neg = rnd.int(u1) },
            .uy = .{ .mag = rnd.intRangeAtMost(u32, 0, 1 << 16), .neg = rnd.int(u1) },
            .vx = .{ .mag = rnd.intRangeAtMost(u32, 0, 1 << 16), .neg = rnd.int(u1) },
            .vy = .{ .mag = rnd.intRangeAtMost(u32, 0, 3 << 16), .neg = rnd.int(u1) },
        };
        const box = p.texels();
        var out: [2][W * H * 4]u8 = undefined;
        for (&out, 0..) |*o, k| {
            used = tex;
            // The second time, each texel outside of the box is another one.
            if (k == 1) for (0..N) |y| for (0..N) |x| {
                if (x >= box.x0 and x <= box.x1 and y >= box.y0 and y <= box.y1) continue;
                for (used[(y * N + x) * 4 ..][0..4]) |*c| c.* ^= 0xff;
            };
            @memset(o, 0);
            run(true, &p, .{ .pixels = o, .width = W, .height = H }, .{ 0, 0, W, H });
        }
        try std.testing.expectEqualSlices(u8, &out[0], &out[1]);
        tight += @intFromBool((box.x1 - box.x0 + 1) * (box.y1 - box.y0 + 1) < N * N / 2);
    }
    try std.testing.expect(tight > 500);
}
