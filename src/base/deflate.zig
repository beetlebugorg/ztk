//! A fast zlib encoder for pictures of the screen, as in `ztk::snapshot`.
//! The data of a PNG has one filter byte and then the bytes of the
//! pixels of each row, so a flat run repeats at a distance of one pixel,
//! a row repeats at a distance of one row, and a diagonal edge or
//! gradient repeats at one row plus or minus one pixel. At each place
//! the matcher tries these distances and the last place with the same
//! four bytes (8 places for each of 2^15 hashes), and takes the longest
//! match of 3 to 258 bytes; else it writes a literal. It does not look
//! inside a match, so a picture with long runs takes few steps.
//! Each block of up to 2^16 tokens gets the Huffman codes of its own
//! counts (a dynamic block of RFC 1951), with lengths of at most 15 bits:
//! when a tree is deeper, the counts are halved and the tree is made
//! again. The stream is a zlib stream (RFC 1950) with Adler-32.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("sort.zig");

const min_match = 3;
const max_match = 258;
const max_dist = 32768;
const hash_bits = 15;
const block_tokens = 1 << 16;
/// The places of each hash in the table, newest first.
const ways = 8;
/// A match shorter than this puts its inner places in the table.
const short_match = 32;

const len_base = [29]u16{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
const len_extra = [29]u4{ 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 };
const dist_base = [30]u16{ 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 };
const dist_extra = [30]u4{ 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 };
/// The order of the lengths of the code length codes in a block header.
const cl_order = [19]u8{ 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };

/// The length code (0 to 28) of each match length from 3 to 258.
const len_code: [max_match + 1]u8 = blk: {
    var t: [max_match + 1]u8 = @splat(0);
    for (0..29) |c| {
        const hi = if (c == 28) 258 else len_base[c] + (1 << len_extra[c]) - 1;
        var l: usize = len_base[c];
        while (l <= hi and l <= max_match) : (l += 1) t[l] = c;
    }
    t[258] = 28;
    break :blk t;
};

fn distCode(d: u32) u8 {
    var c: u8 = 0;
    while (c + 1 < 30 and dist_base[c + 1] <= d) c += 1;
    return c;
}

/// A token: a literal byte, or a match of `len` bytes at `dist` back.
const Token = packed struct(u32) { dist: u16, len: u9, lit: u7 = 0 };

pub const BitWriter = struct {
    out: *std.ArrayList(u8),
    gpa: std.mem.Allocator,
    acc: u64 = 0,
    n: u6 = 0,

    pub fn put(b: *BitWriter, bits: u32, count: u6) !void {
        b.acc |= @as(u64, bits) << b.n;
        b.n += count;
        if (b.n >= 32) {
            var w: [4]u8 = undefined;
            std.mem.writeInt(u32, &w, @truncate(b.acc), .little);
            try b.out.appendSlice(b.gpa, &w);
            b.acc >>= 32;
            b.n -= 32;
        }
    }

    pub fn flushByte(b: *BitWriter) !void {
        while (b.n > 0) {
            try b.out.append(b.gpa, @truncate(b.acc));
            b.acc >>= 8;
            b.n = if (b.n > 8) b.n - 8 else 0;
        }
    }
};

/// Huffman code lengths of at most `limit` bits for `freq`. A symbol
/// with no count gets 0. One used symbol gets the length 1.
pub fn buildLengths(freq: []const u32, lens: []u8, limit: u8) void {
    var f: [288]u32 = undefined;
    @memcpy(f[0..freq.len], freq);
    while (true) {
        if (tryLengths(f[0..freq.len], lens) <= limit) return;
        for (f[0..freq.len]) |*x| {
            if (x.* > 0) x.* = (x.* >> 1) | 1;
        }
    }
}

/// Makes the lengths of the Huffman tree of `f`, and gives the deepest.
fn tryLengths(f: []const u32, lens: []u8) u8 {
    const n = f.len;
    @memset(lens, 0);
    // Nodes: the leaves, then the inner nodes. A sorted list of the
    // leaves and a queue of the inner nodes give the two smallest.
    var weight: [2 * 288]u64 = undefined;
    var parent: [2 * 288]u16 = undefined;
    var leaves: [288]u16 = undefined;
    var nl: usize = 0;
    for (f, 0..) |x, i| if (x > 0) {
        leaves[nl] = @intCast(i);
        nl += 1;
    };
    if (nl == 0) return 0;
    if (nl == 1) {
        lens[leaves[0]] = 1;
        return 1;
    }
    const Ctx = struct {
        f: []const u32,
        fn lt(c: @This(), a: u16, b: u16) bool {
            return c.f[a] < c.f[b] or (c.f[a] == c.f[b] and a < b);
        }
    };
    sort.stable(u16, leaves[0..nl], Ctx{ .f = f }, Ctx.lt);
    for (leaves[0..nl], 0..) |s, i| weight[i] = f[s];
    var li: usize = 0; // next leaf
    var qi: usize = nl; // next inner node
    var next: usize = nl; // next free node
    while (next < 2 * nl - 1) : (next += 1) {
        var pick: [2]usize = undefined;
        for (&pick) |*p| {
            if (li < nl and (qi >= next or weight[li] <= weight[qi])) {
                p.* = li;
                li += 1;
            } else {
                p.* = qi;
                qi += 1;
            }
        }
        weight[next] = weight[pick[0]] + weight[pick[1]];
        parent[pick[0]] = @intCast(next);
        parent[pick[1]] = @intCast(next);
    }
    // Depths from the root down.
    var depth: [2 * 288]u8 = undefined;
    const root = 2 * nl - 2;
    depth[root] = 0;
    var i = root;
    var deepest: u8 = 0;
    while (i > 0) {
        i -= 1;
        depth[i] = depth[parent[i]] + 1;
        if (i < nl) {
            lens[leaves[i]] = depth[i];
            deepest = @max(deepest, depth[i]);
        }
    }
    _ = n;
    return deepest;
}

/// Canonical codes of `lens`, bit-reversed for the LSB-first stream.
pub fn codes(lens: []const u8, out: []u16) void {
    var count: [16]u16 = @splat(0);
    for (lens) |l| count[l] += 1;
    count[0] = 0;
    var next: [16]u16 = undefined;
    var code: u16 = 0;
    for (1..16) |b| {
        code = (code + count[b - 1]) << 1;
        next[b] = code;
    }
    for (lens, out) |l, *o| {
        if (l == 0) continue;
        o.* = @bitReverse(next[l]) >> @intCast(16 - @as(u16, l));
        next[l] += 1;
    }
}

fn writeBlock(bw: *BitWriter, data: []const u8, tokens: []const Token, last: bool) !void {
    var lf: [286]u32 = @splat(0);
    var df: [30]u32 = @splat(0);
    for (tokens) |t| {
        if (t.len == 0) {
            lf[t.dist] += 1;
        } else {
            lf[257 + @as(usize, len_code[t.len])] += 1;
            df[distCode(t.dist)] += 1;
        }
    }
    _ = data;
    lf[256] = 1;
    var any_dist = false;
    for (df) |x| any_dist = any_dist or x > 0;
    if (!any_dist) df[0] = 1;
    var ll: [286]u8 = undefined;
    var dl: [30]u8 = undefined;
    buildLengths(&lf, &ll, 15);
    buildLengths(&df, &dl, 15);
    var hlit: usize = 286;
    while (hlit > 257 and ll[hlit - 1] == 0) hlit -= 1;
    var hdist: usize = 30;
    while (hdist > 1 and dl[hdist - 1] == 0) hdist -= 1;

    // The lengths of both codes, with the runs of 16, 17, and 18.
    var all: [316]u8 = undefined;
    @memcpy(all[0..hlit], ll[0..hlit]);
    @memcpy(all[hlit..][0..hdist], dl[0..hdist]);
    const total = hlit + hdist;
    var rle: [316]struct { sym: u8, extra: u8 } = undefined;
    var nr: usize = 0;
    var i: usize = 0;
    while (i < total) {
        const v = all[i];
        var run: usize = 1;
        while (i + run < total and all[i + run] == v) run += 1;
        if (v == 0 and run >= 3) {
            const r = @min(run, 138);
            rle[nr] = if (r >= 11) .{ .sym = 18, .extra = @intCast(r - 11) } else .{ .sym = 17, .extra = @intCast(r - 3) };
            nr += 1;
            i += r;
        } else if (v != 0 and run >= 4) {
            rle[nr] = .{ .sym = v, .extra = 0 };
            nr += 1;
            const r = @min(run - 1, 6);
            rle[nr] = .{ .sym = 16, .extra = @intCast(r - 3) };
            nr += 1;
            i += 1 + r;
        } else {
            rle[nr] = .{ .sym = v, .extra = 0 };
            nr += 1;
            i += 1;
        }
    }
    var cf: [19]u32 = @splat(0);
    for (rle[0..nr]) |r| cf[r.sym] += 1;
    var cl: [19]u8 = undefined;
    buildLengths(&cf, &cl, 7);
    var hclen: usize = 19;
    while (hclen > 4 and cl[cl_order[hclen - 1]] == 0) hclen -= 1;

    try bw.put(@intFromBool(last), 1);
    try bw.put(2, 2);
    try bw.put(@intCast(hlit - 257), 5);
    try bw.put(@intCast(hdist - 1), 5);
    try bw.put(@intCast(hclen - 4), 4);
    for (cl_order[0..hclen]) |o| try bw.put(cl[o], 3);
    var cc: [19]u16 = undefined;
    codes(&cl, &cc);
    for (rle[0..nr]) |r| {
        try bw.put(cc[r.sym], @intCast(cl[r.sym]));
        switch (r.sym) {
            16 => try bw.put(r.extra, 2),
            17 => try bw.put(r.extra, 3),
            18 => try bw.put(r.extra, 7),
            else => {},
        }
    }
    var lc: [286]u16 = undefined;
    var dc: [30]u16 = undefined;
    codes(&ll, &lc);
    codes(&dl, &dc);
    for (tokens) |t| {
        if (t.len == 0) {
            try bw.put(lc[t.dist], @intCast(ll[t.dist]));
            continue;
        }
        const c = len_code[t.len];
        try bw.put(lc[257 + @as(usize, c)], @intCast(ll[257 + @as(usize, c)]));
        if (len_extra[c] > 0) try bw.put(t.len - len_base[c], len_extra[c]);
        const d = distCode(t.dist);
        try bw.put(dc[d], @intCast(dl[d]));
        if (dist_extra[d] > 0) try bw.put(t.dist - dist_base[d], dist_extra[d]);
    }
    try bw.put(lc[256], @intCast(ll[256]));
}

inline fn hashAt(data: []const u8, i: usize) usize {
    return (std.mem.readInt(u32, data[i..][0..4], .little) *% 2654435761) >> (32 - hash_bits);
}

/// Puts the place `i` first in a bucket of the table.
inline fn insert(bucket: *[ways]u32, i: usize) void {
    var k: usize = ways - 1;
    while (k > 0) : (k -= 1) bucket[k] = bucket[k - 1];
    bucket[0] = @intCast(i);
}

/// The length of the common start of `data[a..]` and `data[b..]`, at
/// most `max`.
inline fn matchLen(data: []const u8, a: usize, b: usize, max: usize) usize {
    var n: usize = 0;
    while (n + 8 <= max) {
        const x = std.mem.readInt(u64, data[a + n ..][0..8], .little) ^ std.mem.readInt(u64, data[b + n ..][0..8], .little);
        if (x != 0) return n + @ctz(x) / 8;
        n += 8;
    }
    while (n < max and data[a + n] == data[b + n]) n += 1;
    return n;
}

const Match = struct { len: usize, dist: usize };

/// The longest match at `i`: at the distances of `cands`, then at the
/// places of the bucket of its hash.
fn best(data: []const u8, table: []const u32, cands: []const usize, i: usize) Match {
    const left = data.len - i;
    var m: Match = .{ .len = 0, .dist = 0 };
    if (left < min_match) return m;
    const max = @min(left, max_match);
    for (cands) |d| {
        if (d == 0 or d > i or d > max_dist) continue;
        const l = matchLen(data, i, i - d, max);
        if (l > m.len) {
            m = .{ .len = l, .dist = d };
            if (l == max) return m;
        }
    }
    if (left < 4) return m;
    for (table[hashAt(data, i) * ways ..][0..ways]) |p| {
        if (p == std.math.maxInt(u32) or i - p > max_dist) continue;
        const l = matchLen(data, i, p, max);
        if (l > m.len) m = .{ .len = l, .dist = i - p };
    }
    return m;
}

/// A zlib stream of `data`, whose rows of `row` bytes repeat at the
/// distances of a pixel of `pixel` bytes. The caller frees it.
pub fn zlib(gpa: std.mem.Allocator, data: []const u8, row: usize, pixel: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.ensureTotalCapacity(gpa, data.len / 64 + 64);
    try out.appendSlice(gpa, &.{ 0x78, 0x01 });
    var bw: BitWriter = .{ .out = &out, .gpa = gpa };
    const table = try gpa.alloc(u32, ways << hash_bits);
    defer gpa.free(table);
    @memset(table, std.math.maxInt(u32));
    var tokens = try gpa.alloc(Token, block_tokens);
    defer gpa.free(tokens);
    var nt: usize = 0;
    // An empty row gives no distance of a row: `best` skips 0.
    const cands = [_]usize{ pixel, row, row -| pixel, row + pixel };
    var i: usize = 0;
    var wrote = false;
    while (i < data.len) {
        const m = best(data, table, &cands, i);
        if (i + 4 <= data.len) insert(table[hashAt(data, i) * ways ..][0..ways], i);
        if (m.len >= min_match) {
            tokens[nt] = .{ .dist = @intCast(m.dist), .len = @intCast(m.len) };
            // The places inside a short match go in the table too: text
            // repeats in short pieces. A long run is skipped.
            if (m.len < short_match) {
                var k = i + 1;
                while (k < i + m.len and k + 4 <= data.len) : (k += 1) insert(table[hashAt(data, k) * ways ..][0..ways], k);
            }
            i += m.len;
        } else {
            tokens[nt] = .{ .dist = data[i], .len = 0 };
            i += 1;
        }
        nt += 1;
        if (nt == block_tokens) {
            try writeBlock(&bw, data, tokens[0..nt], i == data.len);
            wrote = i == data.len;
            nt = 0;
        }
    }
    if (!wrote) try writeBlock(&bw, data, tokens[0..nt], true);
    try bw.flushByte();
    var adler: [4]u8 = undefined;
    std.mem.writeInt(u32, &adler, std.hash.Adler32.hash(data), .big);
    try out.appendSlice(gpa, &adler);
    return out.toOwnedSlice(gpa);
}

const testing = std.testing;

fn roundTrip(data: []const u8, row: usize, pixel: usize) !usize {
    const z = try zlib(testing.allocator, data, row, pixel);
    defer testing.allocator.free(z);
    var in: std.Io.Reader = .fixed(z);
    const wbuf = try testing.allocator.alloc(u8, std.compress.flate.max_window_len);
    defer testing.allocator.free(wbuf);
    var dec = std.compress.flate.Decompress.init(&in, .zlib, wbuf);
    const back = try dec.reader.allocRemaining(testing.allocator, .unlimited);
    defer testing.allocator.free(back);
    try testing.expectEqualSlices(u8, data, back);
    return z.len;
}

test "deflate: flat, gradient, random, and empty data come back the same" {
    const gpa = testing.allocator;
    const w = 97;
    const row = w * 4 + 1;
    const data = try gpa.alloc(u8, row * 61);
    defer gpa.free(data);
    // Flat.
    @memset(data, 0x33);
    for (0..61) |y| data[y * row] = 0;
    const flat = try roundTrip(data, row, 4);
    try testing.expect(flat < 200);
    // A diagonal gradient.
    for (0..61) |y| for (0..w) |x| for (0..4) |c| {
        data[y * row + 1 + x * 4 + c] = @truncate(x + y + c * 7);
    };
    _ = try roundTrip(data, row, 4);
    // Noise, with literals of each value.
    var prng: std.Random.DefaultPrng = .init(7);
    prng.random().bytes(data);
    _ = try roundTrip(data, row, 4);
    _ = try roundTrip(data[0..0], row, 4);
    _ = try roundTrip(data[0..2], row, 4);
}

test "deflate: the rows of an empty photo, shorter than a pixel (#2464)" {
    // Width 0: each row is its filter byte.
    const rows: [5]u8 = @splat(0);
    _ = try roundTrip(&rows, 1, 4);
    _ = try roundTrip(rows[0..0], 1, 4);
    _ = try roundTrip(rows[0..0], 21, 4);
}

test "deflate: matches at the largest distance, long runs, and block edges come back the same" {
    const gpa = testing.allocator;
    var prng: std.Random.DefaultPrng = .init(11);
    const r = prng.random();
    // A random piece of 300 bytes, repeated at exactly 32768 bytes back,
    // then at 32769 (too far: it must not match there).
    const data = try gpa.alloc(u8, 32768 * 3 + 600);
    defer gpa.free(data);
    r.bytes(data);
    @memcpy(data[32768..][0..300], data[0..300]);
    @memcpy(data[2 * 32768 + 1 ..][0..300], data[32768..][0..300]);
    _ = try roundTrip(data, 4097, 4);
    // Runs of each length near the limits of a match: 3, 257, 258, 259.
    var k: usize = 0;
    for ([_]usize{ 3, 257, 258, 259, 516, 1000 }) |n| {
        @memset(data[k..][0..n], @truncate(n));
        k += n;
        data[k] = 0xEE;
        k += 1;
    }
    _ = try roundTrip(data[0..k], 7, 1);
    // More tokens than a block holds: noise of literals over many blocks.
    const big = try gpa.alloc(u8, 3 * (1 << 16) + 5);
    defer gpa.free(big);
    r.bytes(big);
    _ = try roundTrip(big, 1001, 4);
    // Rows of one pixel and of one byte.
    for ([_]usize{ 1, 5 }) |row| _ = try roundTrip(data[0..1000], row, 1);
}
