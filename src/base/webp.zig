//! Lossless WebP (VP8L) encoder for 8-bit RGBA images (ztk#1448), after
//! RFC 9649. The output is the same bytes for the same image.
//!
//! The encoder writes two transforms, then the pixels:
//!
//! 1. Subtract green: red and blue less green, modulo 256.
//! 2. Predictor: the image is cut into tiles of 16 by 16 pixels, and each
//!    tile takes the one of the 14 predictors of the format whose
//!    residuals have the smallest sum of absolute values, on every other
//!    row of the tile. The modes of the
//!    tiles are a small image of their own, coded as in step 3.
//! 3. The residuals as an entropy-coded image with no color cache and one
//!    group of five prefix codes (green with the lengths, red, blue,
//!    alpha, distance). A greedy LZ77 search looks for a match at the
//!    pixel to the left, the pixel above, and the last places of the same
//!    two pixels in a hash table; a match of 3 pixels or more is a back
//!    reference. The distances 1 and the width use the short codes of
//!    the format for the left and the upper pixel.
//!
//! The Huffman lengths and the canonical codes come from deflate.zig.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const deflate = @import("deflate.zig");
const Image = @import("../render/renderer.zig").Image;

const tile_bits = 4;
const max_len = 4096;
/// The largest distance code: the 40 prefix codes of a distance reach a
/// value of 1 << 20 (dist + 120 for a long copy).
const max_dist_code = 1 << 20;
const min_match = 3;
const hash_bits = 16;
const ways = 4;
const green_size = 256 + 24;

const BitWriter = deflate.BitWriter;

/// The WebP file of `img`, in `gpa`.
pub fn encode(gpa: std.mem.Allocator, img: Image) ![]u8 {
    const w: usize = img.width;
    const h: usize = img.height;
    if (w == 0 or h == 0 or w > 1 << 14 or h > 1 << 14) return error.ImageTooLarge;
    const n = w * h;
    const argb = try gpa.alloc(u32, n);
    defer gpa.free(argb);
    var alpha = false;
    for (argb, 0..) |*p, i| {
        const px = img.pixels[i * 4 ..][0..4];
        if (px[3] != 255) alpha = true;
        // Subtract green.
        const g = px[1];
        p.* = @as(u32, px[3]) << 24 | @as(u32, px[0] -% g) << 16 | @as(u32, g) << 8 | (px[2] -% g);
    }

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, "RIFF\x00\x00\x00\x00WEBPVP8L\x00\x00\x00\x00\x2f");
    var bw: BitWriter = .{ .out = &out, .gpa = gpa };
    try bw.put(@intCast(w - 1), 14);
    try bw.put(@intCast(h - 1), 14);
    try bw.put(@intFromBool(alpha), 1);
    try bw.put(0, 3);

    // Transform: subtract green (type 2).
    try bw.put(1, 1);
    try bw.put(2, 2);

    // Transform: predictor (type 0).
    const tw = (w + (1 << tile_bits) - 1) >> tile_bits;
    const th = (h + (1 << tile_bits) - 1) >> tile_bits;
    const modes = try gpa.alloc(u32, tw * th);
    defer gpa.free(modes);
    const resid = try gpa.alloc(u32, n);
    defer gpa.free(resid);
    predict(argb, w, h, tw, modes, resid);
    try bw.put(1, 1);
    try bw.put(0, 2);
    try bw.put(tile_bits - 2, 3);
    try writeImage(gpa, &bw, modes, tw, false);

    try bw.put(0, 1); // no more transforms
    try writeImage(gpa, &bw, resid, w, true);
    try bw.flushByte();

    const data_len = out.items.len - 20;
    if (data_len % 2 == 1) try out.append(gpa, 0);
    std.mem.writeInt(u32, out.items[4..8], @intCast(out.items.len - 8), .little);
    std.mem.writeInt(u32, out.items[16..20], @intCast(data_len), .little);
    return out.toOwnedSlice(gpa);
}

// The predictors of the format, on ARGB pixels. A pixel is a vector of
// its four channels, so each step works on the four at once.

const V = @Vector(4, u8);
const W = @Vector(4, i16);

fn vec(p: u32) V {
    return @bitCast(p);
}

fn wide(v: V) W {
    return @intCast(v);
}

fn avg2(a: V, b: V) V {
    return (a & b) + ((a ^ b) >> @splat(1));
}

fn select(l: V, t: V, tl: V) V {
    const pl = @reduce(.Add, @abs(wide(t) - wide(tl)));
    const pt = @reduce(.Add, @abs(wide(l) - wide(tl)));
    return if (pl < pt) l else t;
}

fn clamp(v: W) V {
    return @intCast(@min(@max(v, @as(W, @splat(0))), @as(W, @splat(255))));
}

fn pred(comptime mode: u32, l: V, t: V, tr: V, tl: V) V {
    return switch (mode) {
        0 => vec(0xff000000),
        1 => l,
        2 => t,
        3 => tr,
        4 => tl,
        5 => avg2(avg2(l, tr), t),
        6 => avg2(l, tl),
        7 => avg2(l, t),
        8 => avg2(tl, t),
        9 => avg2(t, tr),
        10 => avg2(avg2(l, tl), avg2(t, tr)),
        11 => select(l, t, tl),
        12 => clamp(wide(l) + wide(t) - wide(tl)),
        else => blk: {
            const a = wide(avg2(l, t));
            break :blk clamp(a + @divTrunc(a - wide(tl), @as(W, @splat(2))));
        },
    };
}

/// The residual of the pixel at (x, y) with `mode`. The first pixel uses
/// mode 0, the first row mode 1, and the first column mode 2.
fn residual(comptime mode: u32, px: []const u32, w: usize, x: usize, y: usize) u32 {
    const i = y * w + x;
    const p = vec(px[i]);
    if (y == 0) return @bitCast(p -% if (x == 0) vec(0xff000000) else vec(px[i - 1]));
    if (x == 0) return @bitCast(p -% vec(px[i - w]));
    // TR of the last column is the first pixel of the row: px[i - w + 1].
    return @bitCast(p -% pred(mode, vec(px[i - 1]), vec(px[i - w]), vec(px[i - w + 1]), vec(px[i - w - 1])));
}

fn cost(r: u32) u32 {
    const s: @Vector(4, i8) = @bitCast(r);
    return @reduce(.Add, @as(@Vector(4, u32), @abs(s)));
}

/// The cost of `mode` on every other row of a tile.
fn tileCost(comptime mode: u32, px: []const u32, w: usize, x0: usize, x1: usize, y0: usize, y1: usize) u64 {
    var c: u64 = 0;
    var y = y0;
    while (y < y1) : (y += 2) {
        for (x0..x1) |x| c += cost(residual(mode, px, w, x, y));
    }
    return c;
}

fn fill(comptime mode: u32, px: []const u32, w: usize, x0: usize, x1: usize, y0: usize, y1: usize, out: []u32) void {
    for (y0..y1) |y| {
        for (x0..x1) |x| out[y * w + x] = residual(mode, px, w, x, y);
    }
}

fn predict(px: []const u32, w: usize, h: usize, tw: usize, modes: []u32, out: []u32) void {
    const ts = @as(usize, 1) << tile_bits;
    for (modes, 0..) |*m, ti| {
        const x0 = (ti % tw) * ts;
        const y0 = (ti / tw) * ts;
        const x1 = @min(x0 + ts, w);
        const y1 = @min(y0 + ts, h);
        var best: u32 = 0;
        var best_cost: u64 = std.math.maxInt(u64);
        inline for (0..14) |mode| {
            const c = tileCost(mode, px, w, x0, x1, y0, y1);
            if (c < best_cost) {
                best_cost = c;
                best = mode;
            }
        }
        m.* = 0xff000000 | best << 8;
        switch (best) {
            inline 0...13 => |mode| fill(mode, px, w, x0, x1, y0, y1, out),
            else => unreachable,
        }
    }
}

// The entropy-coded image.

/// A pixel or a back reference: `len` 0 is the literal `v`, else a copy
/// of `len` pixels from `v` pixels back.
const Token = struct { v: u32, len: u32 };

/// The prefix code and the extra bits of a length or a distance of 1 or
/// more.
fn prefix(value: u32) struct { code: u32, bits: u5, extra: u32 } {
    const d = value - 1;
    if (d < 4) return .{ .code = d, .bits = 0, .extra = 0 };
    const hb: u5 = @intCast(31 - @clz(d));
    const second = (d >> (hb - 1)) & 1;
    const bits = hb - 1;
    return .{ .code = 2 * @as(u32, hb) + second, .bits = bits, .extra = d & ((@as(u32, 1) << bits) - 1) };
}

/// The distance code of a copy from `dist` pixels back: the short codes
/// 1 (the pixel above) and 2 (the pixel to the left), else dist + 120.
fn distCode(dist: u32, w: usize) u32 {
    if (dist == w) return 1;
    if (dist == 1) return 2;
    return dist + 120;
}

fn hash(a: u32, b: u32) u32 {
    return ((a *% 0x9E3779B1) ^ (b *% 0x85EBCA77)) >> (32 - hash_bits);
}

fn matchLen(px: []const u32, i: usize, j: usize) u32 {
    var k: usize = 0;
    const lim = @min(max_len, px.len - i);
    while (k < lim and px[i + k] == px[j + k]) k += 1;
    return @intCast(k);
}

fn tokenize(gpa: std.mem.Allocator, px: []const u32, w: usize) ![]Token {
    var toks: std.ArrayList(Token) = .empty;
    errdefer toks.deinit(gpa);
    const table = try gpa.alloc(u32, (1 << hash_bits) * ways);
    defer gpa.free(table);
    @memset(table, std.math.maxInt(u32));
    var i: usize = 0;
    while (i < px.len) {
        var best_len: u32 = 0;
        var best_dist: u32 = 0;
        if (i + 1 < px.len) {
            const slot = table[hash(px[i], px[i + 1]) * ways ..][0..ways];
            var cands: [ways + 2]usize = undefined;
            var nc: usize = 0;
            if (i >= 1) {
                cands[nc] = i - 1;
                nc += 1;
            }
            if (i >= w) {
                cands[nc] = i - w;
                nc += 1;
            }
            for (slot) |s| if (s != std.math.maxInt(u32)) {
                cands[nc] = s;
                nc += 1;
            };
            for (cands[0..nc]) |j| {
                const l = matchLen(px, i, j);
                const d: u32 = @intCast(i - j);
                if (distCode(d, w) > max_dist_code) continue;
                // At the same length, the shorter code wins.
                if (l > best_len or (l == best_len and l > 0 and distCode(d, w) < distCode(best_dist, w))) {
                    best_len = l;
                    best_dist = d;
                }
            }
            std.mem.copyBackwards(u32, slot[1..], slot[0 .. ways - 1]);
            slot[0] = @intCast(i);
        }
        if (best_len >= min_match) {
            try toks.append(gpa, .{ .v = best_dist, .len = best_len });
            // Insert the inner places of a short match.
            if (best_len <= 32) {
                var k: usize = i + 1;
                while (k < i + best_len and k + 1 < px.len) : (k += 1) {
                    const slot = table[hash(px[k], px[k + 1]) * ways ..][0..ways];
                    std.mem.copyBackwards(u32, slot[1..], slot[0 .. ways - 1]);
                    slot[0] = @intCast(k);
                }
            }
            i += best_len;
        } else {
            try toks.append(gpa, .{ .v = px[i], .len = 0 });
            i += 1;
        }
    }
    return toks.toOwnedSlice(gpa);
}

const Code = struct {
    lens: []u8,
    codes: []u16,
    /// The one used symbol, which takes no bits, or null.
    single: ?u32,

    fn put(c: Code, bw: *BitWriter, sym: u32) !void {
        if (c.single != null) return;
        try bw.put(c.codes[sym], @intCast(c.lens[sym]));
    }
};

/// Writes the prefix code of `freq` and gives it.
fn writeCode(a: std.mem.Allocator, bw: *BitWriter, freq: []const u32) !Code {
    const lens = try a.alloc(u8, freq.len);
    const cs = try a.alloc(u16, freq.len);
    @memset(cs, 0);
    var used: usize = 0;
    var syms: [2]u32 = .{ 0, 0 };
    for (freq, 0..) |f, s| if (f > 0) {
        if (used < 2) syms[used] = @intCast(s);
        used += 1;
    };
    // A simple code: one or two symbols below 256.
    if (used <= 2 and syms[0] < 256 and syms[1] < 256) {
        try bw.put(1, 1);
        try bw.put(@intCast(@max(used, 1) - 1), 1);
        try bw.put(1, 1); // 8 bits for the first symbol
        try bw.put(syms[0], 8);
        if (used == 2) {
            try bw.put(syms[1], 8);
            @memset(lens, 0);
            lens[syms[0]] = 1;
            lens[syms[1]] = 1;
            cs[syms[0]] = 0;
            cs[syms[1]] = 1;
            return .{ .lens = lens, .codes = cs, .single = null };
        }
        return .{ .lens = lens, .codes = cs, .single = syms[0] };
    }
    deflate.buildLengths(freq, lens, 15);
    deflate.codes(lens, cs);
    // The code lengths, with the codes 16 (repeat), 17, and 18 (zeros).
    const Cl = struct { sym: u8, extra: u8, bits: u3 };
    var cl: std.ArrayList(Cl) = .empty;
    var i: usize = 0;
    var prev: u8 = 8;
    while (i < lens.len) {
        const l = lens[i];
        var run: usize = 1;
        while (i + run < lens.len and lens[i + run] == l) run += 1;
        var left = run;
        if (l == 0) {
            while (left >= 11) {
                const k = @min(left, 138);
                try cl.append(a, .{ .sym = 18, .extra = @intCast(k - 11), .bits = 7 });
                left -= k;
            }
            if (left >= 3) {
                try cl.append(a, .{ .sym = 17, .extra = @intCast(left - 3), .bits = 3 });
                left = 0;
            }
            while (left > 0) : (left -= 1) try cl.append(a, .{ .sym = 0, .extra = 0, .bits = 0 });
        } else {
            if (l != prev) {
                try cl.append(a, .{ .sym = l, .extra = 0, .bits = 0 });
                left -= 1;
                prev = l;
            }
            while (left >= 3) {
                const k = @min(left, 6);
                try cl.append(a, .{ .sym = 16, .extra = @intCast(k - 3), .bits = 2 });
                left -= k;
            }
            while (left > 0) : (left -= 1) try cl.append(a, .{ .sym = l, .extra = 0, .bits = 0 });
        }
        i += run;
    }
    var clf: [19]u32 = @splat(0);
    for (cl.items) |c| clf[c.sym] += 1;
    var cll: [19]u8 = undefined;
    var clc: [19]u16 = @splat(0);
    deflate.buildLengths(&clf, &cll, 7);
    // One used code length symbol: give it a second, unused, so that the
    // code has a bit for each symbol as the decoder reads it.
    var cl_used: usize = 0;
    for (cll) |x| cl_used += @intFromBool(x > 0);
    if (cl_used == 1) {
        for (&cll, 0..) |*x, s| {
            if (x.* == 0) {
                x.* = 1;
                _ = s;
                break;
            }
        }
    }
    deflate.codes(&cll, &clc);
    const order = [19]u8{ 17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
    var ncl: usize = 19;
    while (ncl > 4 and cll[order[ncl - 1]] == 0) ncl -= 1;
    try bw.put(0, 1); // normal code
    try bw.put(@intCast(ncl - 4), 4);
    for (order[0..ncl]) |s| try bw.put(cll[s], 3);
    try bw.put(0, 1); // all the symbols
    for (cl.items) |c| {
        try bw.put(clc[c.sym], @intCast(cll[c.sym]));
        if (c.bits > 0) try bw.put(c.extra, c.bits);
    }
    if (used == 1) {
        // One symbol of 256 or more: the decoder reads no bits for it.
        for (freq, 0..) |f, s| if (f > 0) return .{ .lens = lens, .codes = cs, .single = @intCast(s) };
    }
    return .{ .lens = lens, .codes = cs, .single = null };
}

/// Writes an entropy-coded image of `px`, `w` pixels wide. The main image
/// has the bit of the meta prefix codes; a sub-image does not.
fn writeImage(gpa: std.mem.Allocator, bw: *BitWriter, px: []const u32, w: usize, main: bool) !void {
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try bw.put(0, 1); // no color cache
    if (main) try bw.put(0, 1); // one group of prefix codes
    const toks = try tokenize(gpa, px, w);
    defer gpa.free(toks);
    var fg: [green_size]u32 = @splat(0);
    var fr: [256]u32 = @splat(0);
    var fb: [256]u32 = @splat(0);
    var fa: [256]u32 = @splat(0);
    var fd: [40]u32 = @splat(0);
    for (toks) |t| {
        if (t.len == 0) {
            fg[(t.v >> 8) & 0xff] += 1;
            fr[(t.v >> 16) & 0xff] += 1;
            fb[t.v & 0xff] += 1;
            fa[t.v >> 24] += 1;
        } else {
            fg[256 + prefix(t.len).code] += 1;
            fd[prefix(distCode(t.v, w)).code] += 1;
        }
    }
    const cg = try writeCode(a, bw, &fg);
    const cr = try writeCode(a, bw, &fr);
    const cb = try writeCode(a, bw, &fb);
    const ca = try writeCode(a, bw, &fa);
    const cd = try writeCode(a, bw, &fd);
    for (toks) |t| {
        if (t.len == 0) {
            try cg.put(bw, (t.v >> 8) & 0xff);
            try cr.put(bw, (t.v >> 16) & 0xff);
            try cb.put(bw, t.v & 0xff);
            try ca.put(bw, t.v >> 24);
        } else {
            const l = prefix(t.len);
            try cg.put(bw, 256 + l.code);
            if (l.bits > 0) try bw.put(l.extra, l.bits);
            const d = prefix(distCode(t.v, w));
            try cd.put(bw, d.code);
            if (d.bits > 0) try bw.put(d.extra, d.bits);
        }
    }
}

test "the prefix codes of the lengths and distances" {
    // The decoder: a code below 4 is the value less 1; else
    // extra = (code - 2) >> 1 and offset = (2 + (code & 1)) << extra.
    var v: u32 = 1;
    while (v < 1 << 20) : (v += 1) {
        const p = prefix(v);
        const got = if (p.code < 4) p.code + 1 else blk: {
            const eb: u5 = @intCast((p.code - 2) >> 1);
            try std.testing.expectEqual(eb, p.bits);
            break :blk ((2 + (p.code & 1)) << eb) + p.extra + 1;
        };
        try std.testing.expectEqual(v, got);
    }
    try std.testing.expectEqual(@as(u32, 39), prefix(1 << 20).code + 0 * 1);
}

test "a copy from more than the reach of a distance code is not made" {
    // A run of 64 pixels, then rising values whose pairs never fall in the
    // hash slot of the run, then the run again 1,100,000 pixels later: the
    // slot keeps the far copy, whose distance has no prefix code.
    const gpa = std.testing.allocator;
    const w = 1100;
    const h = 1001;
    const px = try gpa.alloc(u32, w * h);
    defer gpa.free(px);
    for (px[0..64], 0..) |*p, k| p.* = 0x10000000 + @as(u32, @intCast(k)) * 7919;
    const target = hash(px[0], px[1]);
    var v: u32 = 0xff000000;
    for (px[64..1_100_000], 64..) |*p, k| {
        v += 1;
        while (hash(px[k - 1], v) == target) v += 1;
        p.* = v;
    }
    @memcpy(px[1_100_000..][0..64], px[0..64]);
    for (px[1_100_064..], 0..) |*p, k| p.* = 0x20000000 + @as(u32, @intCast(k));
    const toks = try tokenize(gpa, px, w);
    defer gpa.free(toks);
    for (toks) |t| if (t.len > 0) try std.testing.expect(prefix(distCode(t.v, w)).code < 40);
}
