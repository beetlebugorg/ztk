//! PNG encode and decode for 8-bit RGBA images. The encoder writes filter
//! type 0 for each row and a zlib stream from `deflate.zig`, a fast
//! encoder for pictures of the screen (ztk#2457). The
//! decoder reads each color type and bit depth with no interlace and the
//! five filter types, and gives 8-bit RGBA.
//! A chunk has a length, a type, the data, and a CRC-32 of the type and
//! the data. The decoder checks the CRC of each chunk it reads.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The most pixels of one decoded image, for PNG and GIF: 8,192 by
/// 8,192, the largest photo of `ztk::photo` (src/photo_ops.zig), so 256
/// MiB of RGBA at most.
pub const max_pixels: u64 = 8192 * 8192;
const Io = std.Io;
const flate = std.compress.flate;
const deflate = @import("deflate.zig");
const Image = @import("../render/renderer.zig").Image;

const signature = [8]u8{ 0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a };

fn chunk(w: *Io.Writer, kind: *const [4]u8, data: []const u8) !void {
    var len: [4]u8 = undefined;
    std.mem.writeInt(u32, &len, @intCast(data.len), .big);
    try w.writeAll(&len);
    try w.writeAll(kind);
    try w.writeAll(data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    var c: [4]u8 = undefined;
    std.mem.writeInt(u32, &c, crc.final(), .big);
    try w.writeAll(&c);
}

/// The pHYs chunk: the pixels per unit on each axis; the unit 1 is the
/// meter, 0 gives only the aspect.
pub const Phys = struct { unit: u8, x: u32, y: u32 };

/// The pHYs chunk of a PNG file, if it has one before its first IDAT.
pub fn readPhys(bytes: []const u8) ?Phys {
    if (bytes.len < 8 or !std.mem.eql(u8, bytes[0..8], &signature)) return null;
    var at: usize = 8;
    while (at + 12 <= bytes.len) {
        const len = std.mem.readInt(u32, bytes[at..][0..4], .big);
        const kind = bytes[at + 4 ..][0..4];
        if (len > bytes.len - at - 12) return null;
        const body = bytes[at + 8 ..][0..len];
        if (std.mem.eql(u8, kind, "IDAT")) return null;
        if (std.mem.eql(u8, kind, "pHYs") and len == 9) return .{
            .x = std.mem.readInt(u32, body[0..4], .big),
            .y = std.mem.readInt(u32, body[4..8], .big),
            .unit = body[8],
        };
        at += 12 + len;
    }
    return null;
}

pub fn encode(gpa: std.mem.Allocator, img: Image) ![]u8 {
    return encodePhys(gpa, img, null);
}

/// A PNG file of the image, with a pHYs chunk when `phys` is given.
pub fn encodePhys(gpa: std.mem.Allocator, img: Image, phys: ?Phys) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll(&signature);
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], img.width, .big);
    std.mem.writeInt(u32, ihdr[4..8], img.height, .big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = 6; // RGBA
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    try chunk(w, "IHDR", &ihdr);
    if (phys) |ph| {
        var b: [9]u8 = undefined;
        std.mem.writeInt(u32, b[0..4], ph.x, .big);
        std.mem.writeInt(u32, b[4..8], ph.y, .big);
        b[8] = ph.unit;
        try chunk(w, "pHYs", &b);
    }

    // The zlib stream of the filtered rows.
    const stride = @as(usize, img.width) * 4;
    const rows = try gpa.alloc(u8, (stride + 1) * img.height);
    defer gpa.free(rows);
    for (0..img.height) |y| {
        rows[y * (stride + 1)] = 0;
        @memcpy(rows[y * (stride + 1) + 1 ..][0..stride], img.pixels[y * stride ..][0..stride]);
    }
    const z = try deflate.zlib(gpa, rows, stride + 1, 4);
    defer gpa.free(z);
    try chunk(w, "IDAT", z);
    try chunk(w, "IEND", "");
    return out.toOwnedSlice();
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p: i32 = @as(i32, a) + b - c;
    const pa = @abs(p - a);
    const pb = @abs(p - b);
    const pc = @abs(p - c);
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

/// The caller frees `pixels` with `gpa`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8) !Image {
    if (bytes.len < 8 or !std.mem.eql(u8, bytes[0..8], &signature)) return error.NotPng;
    var pos: usize = 8;
    var width: u32 = 0;
    var height: u32 = 0;
    var depth: u8 = 8;
    var color: u8 = 6;
    var palette: []const u8 = &.{};
    var trns: []const u8 = &.{};
    var idat: std.ArrayListUnmanaged(u8) = .empty;
    defer idat.deinit(gpa);
    var have_header = false;
    while (pos + 12 <= bytes.len) {
        const len = std.mem.readInt(u32, bytes[pos..][0..4], .big);
        const kind = bytes[pos + 4 ..][0..4];
        if (pos + 12 + @as(usize, len) > bytes.len) return error.Truncated;
        const data = bytes[pos + 8 ..][0..len];
        var crc = std.hash.Crc32.init();
        crc.update(kind);
        crc.update(data);
        if (crc.final() != std.mem.readInt(u32, bytes[pos + 8 + len ..][0..4], .big)) return error.BadCrc;
        pos += 12 + len;
        if (std.mem.eql(u8, kind, "IHDR")) {
            // One header only: the size that a caller read from the first
            // one (`text/color.zig`) is the size of the image.
            if (len != 13 or have_header) return error.BadHeader;
            width = std.mem.readInt(u32, data[0..4], .big);
            height = std.mem.readInt(u32, data[4..8], .big);
            depth = data[8];
            color = data[9];
            // No interlace. The depths of the PNG specification for each color type.
            if (data[12] != 0) return error.Unsupported;
            const ok = switch (color) {
                0 => depth == 1 or depth == 2 or depth == 4 or depth == 8 or depth == 16,
                3 => depth == 1 or depth == 2 or depth == 4 or depth == 8,
                2, 4, 6 => depth == 8 or depth == 16,
                else => false,
            };
            if (!ok) return error.Unsupported;
            if (width == 0 or height == 0 or width > 1 << 15 or height > 1 << 15) return error.BadHeader;
            // A small file of uniform data can name a huge image: the
            // pixels of a decode stay under one limit (F-07 of the
            // review of 2026-12-18).
            if (@as(u64, width) * height > max_pixels) return error.BadHeader;
            have_header = true;
        } else if (std.mem.eql(u8, kind, "PLTE")) {
            palette = data;
        } else if (std.mem.eql(u8, kind, "tRNS")) {
            trns = data;
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            try idat.appendSlice(gpa, data);
        } else if (std.mem.eql(u8, kind, "IEND")) break;
    }
    if (!have_header) return error.BadHeader;
    const channels: usize = switch (color) {
        0, 3 => 1,
        4 => 2,
        2 => 3,
        else => 4,
    };
    const bits = channels * depth;
    // The bytes of one row and the bytes of one pixel for the filters.
    const stride = (@as(usize, width) * bits + 7) / 8;
    const bpp = @max(1, bits / 8);
    const raw_len = (stride + 1) * height;
    const raw = try gpa.alloc(u8, raw_len);
    defer gpa.free(raw);
    var in: Io.Reader = .fixed(idat.items);
    const wbuf = try gpa.alloc(u8, flate.max_window_len);
    defer gpa.free(wbuf);
    var dec = flate.Decompress.init(&in, .zlib, wbuf);
    dec.reader.readSliceAll(raw) catch return error.BadData;
    // The stream ends with its last block, as Tk wants: a stream that the
    // data ends in the middle of is "unfinalized" (imgPNG-2.1).
    if (dec.reader.takeByte()) |_| {} else |e| if (e != error.EndOfStream) return error.Unfinalized;
    const rows = try gpa.alloc(u8, stride * height);
    defer gpa.free(rows);
    var y: usize = 0;
    while (y < height) : (y += 1) {
        const ft = raw[y * (stride + 1)];
        const src = raw[y * (stride + 1) + 1 ..][0..stride];
        const dst = rows[y * stride ..][0..stride];
        const up: ?[]const u8 = if (y > 0) rows[(y - 1) * stride ..][0..stride] else null;
        for (dst, 0..) |*d, i| {
            const a: u8 = if (i >= bpp) dst[i - bpp] else 0;
            const b: u8 = if (up) |u| u[i] else 0;
            const c: u8 = if (up != null and i >= bpp) up.?[i - bpp] else 0;
            d.* = switch (ft) {
                0 => src[i],
                1 => src[i] +% a,
                2 => src[i] +% b,
                3 => src[i] +% @as(u8, @intCast((@as(u16, a) + b) / 2)),
                4 => src[i] +% paeth(a, b, c),
                else => return error.BadFilter,
            };
        }
    }
    const pixels = try gpa.alloc(u8, @as(usize, width) * height * 4);
    errdefer gpa.free(pixels);
    y = 0;
    while (y < height) : (y += 1) {
        const row = rows[y * stride ..][0..stride];
        var x: usize = 0;
        while (x < width) : (x += 1) {
            const o = (y * width + x) * 4;
            const px = pixels[o..][0..4];
            switch (color) {
                0, 3 => {
                    // A sample of 1, 2, 4, or 8 bits, or the high byte of 16 bits.
                    var v: u16 = undefined;
                    if (depth == 16) {
                        v = @as(u16, row[x * 2]) << 8 | row[x * 2 + 1];
                    } else {
                        const bit = x * depth;
                        const shift: u3 = @intCast(8 - depth - (bit % 8));
                        const mask: u8 = @intCast((@as(u16, 1) << @intCast(depth)) - 1);
                        v = (row[bit / 8] >> shift) & mask;
                    }
                    if (color == 3) {
                        const k: usize = v;
                        if (k * 3 + 2 < palette.len) {
                            px[0] = palette[k * 3];
                            px[1] = palette[k * 3 + 1];
                            px[2] = palette[k * 3 + 2];
                        } else @memset(px[0..3], 0);
                        px[3] = if (k < trns.len) trns[k] else 255;
                    } else {
                        const g: u8 = if (depth == 16) @intCast(v >> 8) else @intCast(v * 255 / ((@as(u16, 1) << @intCast(depth)) - 1));
                        @memset(px[0..3], g);
                        // tRNS of a gray image: the one sample that is clear.
                        px[3] = if (trns.len >= 2 and v == (@as(u16, trns[0]) << 8 | trns[1])) 0 else 255;
                    }
                },
                else => {
                    const step: usize = if (depth == 16) 2 else 1;
                    const at = x * channels * step;
                    var ch: [4]u8 = undefined;
                    // The full samples, for the key of tRNS.
                    var full: [4]u16 = undefined;
                    for (0..channels) |k| {
                        ch[k] = row[at + k * step];
                        full[k] = if (depth == 16) @as(u16, ch[k]) << 8 | row[at + k * step + 1] else ch[k];
                    }
                    switch (color) {
                        4 => px.* = .{ ch[0], ch[0], ch[0], ch[1] },
                        2 => {
                            // tRNS of an RGB image: the one color that is clear.
                            var clear = trns.len >= 6;
                            if (clear) for (0..3) |k| {
                                if (full[k] != (@as(u16, trns[2 * k]) << 8 | trns[2 * k + 1])) clear = false;
                            };
                            px.* = .{ ch[0], ch[1], ch[2], if (clear) 0 else 255 };
                        },
                        else => px.* = ch,
                    }
                },
            }
        }
    }
    return .{ .width = width, .height = height, .pixels = pixels };
}

test "png: the pHYs chunk goes out and comes back" {
    const px = [_]u8{ 1, 2, 3, 255 };
    const bytes = try encodePhys(std.testing.allocator, .{ .width = 1, .height = 1, .pixels = @constCast(&px) }, .{ .unit = 1, .x = 3937, .y = 7874 });
    defer std.testing.allocator.free(bytes);
    const ph = readPhys(bytes).?;
    try std.testing.expectEqual(@as(u32, 7874), ph.y);
    try std.testing.expectEqual(@as(u8, 1), ph.unit);
    const plain = try encode(std.testing.allocator, .{ .width = 1, .height = 1, .pixels = @constCast(&px) });
    defer std.testing.allocator.free(plain);
    try std.testing.expect(readPhys(plain) == null);
}

test "png: a header past the pixel limit is refused before any allocation" {
    // A signature and an IHDR of 20,000 by 20,000, 8-bit RGBA.
    var b: [33]u8 = undefined;
    @memcpy(b[0..8], "\x89PNG\r\n\x1a\n");
    std.mem.writeInt(u32, b[8..12], 13, .big);
    @memcpy(b[12..16], "IHDR");
    std.mem.writeInt(u32, b[16..20], 20000, .big);
    std.mem.writeInt(u32, b[20..24], 20000, .big);
    @memcpy(b[24..29], &[_]u8{ 8, 6, 0, 0, 0 });
    var crc = std.hash.Crc32.init();
    crc.update(b[12..29]);
    std.mem.writeInt(u32, b[29..33], crc.final(), .big);
    try std.testing.expectError(error.BadHeader, decode(std.testing.failing_allocator, &b));
}

test "png: encode then decode gives the same pixels for edge and random images" {
    const gpa = std.testing.allocator;
    var prng: std.Random.DefaultPrng = .init(5);
    const r = prng.random();
    const sizes = [_][2]u32{ .{ 1, 1 }, .{ 1, 37 }, .{ 37, 1 }, .{ 2, 2 }, .{ 129, 77 }, .{ 300, 200 } };
    for (sizes) |s| for (0..3) |kind| {
        const px = try gpa.alloc(u8, @as(usize, s[0]) * s[1] * 4);
        defer gpa.free(px);
        switch (kind) {
            0 => @memset(px, 0x5a),
            1 => r.bytes(px),
            else => for (px, 0..) |*p, i| {
                p.* = @truncate((i / 4) % s[0] + (i / 4) / s[0] + i % 4);
            },
        }
        const img: Image = .{ .width = s[0], .height = s[1], .pixels = px };
        const file = try encode(gpa, img);
        defer gpa.free(file);
        const back = try decode(gpa, file);
        defer gpa.free(back.pixels);
        try std.testing.expectEqual(s[0], back.width);
        try std.testing.expectEqual(s[1], back.height);
        try std.testing.expectEqualSlices(u8, px, back.pixels);
    };
}
