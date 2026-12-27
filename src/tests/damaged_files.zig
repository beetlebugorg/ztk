//! The damaged pictures and fonts of the tests (`damaged.zig`) and of the
//! long run (`tools/damaged.zig`). A program makes each file, so no file
//! has a license of its own.
//!
//! `small` gives right files of each format, and files that differ from a
//! right one in one way each: cut short, a size or a count that lies, an
//! offset out of the file, data that unpacks to a thousand times its size,
//! and elements that nest deeply or name themselves. Each file has the
//! answer that a right decoder gives: `ok`, `bad`, or `any` when the
//! format leaves it open and only the safety counts. `mutate` changes a
//! file by chance: the same seed gives the same bytes.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const deflate = @import("../base/deflate.zig");
const png = @import("../base/png.zig");
const webp = @import("../base/webp.zig");
const gif = @import("../base/gif.zig");
const Allocator = std.mem.Allocator;
const List = std.ArrayListUnmanaged(u8);

/// The reader of a file: a photo (`imagefile.decode`), the shapes of an
/// SVG (`svgread.read`), or a font.
pub const Kind = enum { picture, shapes, font };
pub const Want = enum { ok, bad, any };
pub const File = struct { name: []const u8, kind: Kind, bytes: []const u8, want: Want };

const Set = struct {
    a: Allocator,
    out: std.ArrayListUnmanaged(File) = .empty,

    fn add(s: *Set, kind: Kind, want: Want, name: []const u8, bytes: []const u8) !void {
        try s.out.append(s.a, .{ .name = name, .kind = kind, .bytes = bytes, .want = want });
    }

    /// The file cut at `n` places over its length.
    fn cuts(s: *Set, kind: Kind, name: []const u8, bytes: []const u8, n: usize) !void {
        for (0..n) |k| {
            const len = bytes.len * k / n;
            try s.add(kind, .any, try std.fmt.allocPrint(s.a, "{s}-cut-{d}", .{ name, len }), bytes[0..len]);
        }
    }

    /// `bytes` with `with` in place of the bytes at `at`.
    fn patched(s: *Set, bytes: []const u8, at: usize, with: []const u8) ![]u8 {
        const c = try s.a.dupe(u8, bytes);
        @memcpy(c[at..][0..with.len], with);
        return c;
    }
};

/// All the files of the small set, in memory of the arena `a`.
/// `jpeg` and `jpeg_prog` are a right baseline and a right progressive file.
pub fn small(a: Allocator, jpeg: []const u8, jpeg_prog: []const u8) ![]const File {
    var s: Set = .{ .a = a };
    try pngs(&s);
    try gifs(&s);
    try ppms(&s);
    try jpegs(&s, jpeg, jpeg_prog);
    try webps(&s);
    try svgs(&s);
    try shapes(&s);
    try fonts(&s);
    return s.out.items;
}

fn be32(v: u32) [4]u8 {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .big);
    return b;
}

fn be16(v: u16) [2]u8 {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .big);
    return b;
}

fn le16(v: u16) [2]u8 {
    var b: [2]u8 = undefined;
    std.mem.writeInt(u16, &b, v, .little);
    return b;
}

fn repeat(a: Allocator, text: []const u8, n: usize) ![]u8 {
    const out = try a.alloc(u8, text.len * n);
    for (0..n) |i| @memcpy(out[i * text.len ..][0..text.len], text);
    return out;
}

// ---- PNG ----

const png_sig = "\x89PNG\r\n\x1a\n";

fn chunk(a: Allocator, out: *List, kind: *const [4]u8, data: []const u8) !void {
    try out.appendSlice(a, &be32(@intCast(data.len)));
    try out.appendSlice(a, kind);
    try out.appendSlice(a, data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    try out.appendSlice(a, &be32(crc.final()));
}

fn ihdr(w: u32, h: u32, depth: u8, color: u8, lace: u8) [13]u8 {
    return be32(w) ++ be32(h) ++ [5]u8{ depth, color, 0, 0, lace };
}

/// A PNG of the header, the chunks `extra` of PLTE and tRNS, and `raw`, the
/// filtered rows.
fn pngOf(a: Allocator, head: []const u8, plte: ?[]const u8, trns: ?[]const u8, raw: []const u8) ![]u8 {
    var out: List = .empty;
    try out.appendSlice(a, png_sig);
    try chunk(a, &out, "IHDR", head);
    if (plte) |p| try chunk(a, &out, "PLTE", p);
    if (trns) |t| try chunk(a, &out, "tRNS", t);
    try chunk(a, &out, "IDAT", try deflate.zlib(a, raw, @max(raw.len / 4, 1), 1));
    try chunk(a, &out, "IEND", "");
    return out.items;
}

fn pngs(s: *Set) !void {
    const a = s.a;
    // Each color type and depth, 5 by 4, with each filter.
    const types = [_][3]u8{ .{ 0, 1, 1 }, .{ 0, 2, 1 }, .{ 0, 4, 1 }, .{ 0, 8, 1 }, .{ 0, 16, 1 }, .{ 2, 8, 3 }, .{ 2, 16, 3 }, .{ 3, 1, 1 }, .{ 3, 2, 1 }, .{ 3, 4, 1 }, .{ 3, 8, 1 }, .{ 4, 8, 2 }, .{ 4, 16, 2 }, .{ 6, 8, 4 }, .{ 6, 16, 4 } };
    for (types) |ty| {
        const stride = (5 * @as(usize, ty[1]) * ty[2] + 7) / 8;
        const raw = try a.alloc(u8, (stride + 1) * 4);
        for (raw, 0..) |*b, i| b.* = if (i % (stride + 1) == 0) @intCast(i / (stride + 1) + 1) else @truncate(i * 37);
        const f = try pngOf(a, &ihdr(5, 4, ty[1], ty[0], 0), if (ty[0] == 3) "\xff\x00\x00\x00\xff\x00" else null, if (ty[0] == 3) "\x80" else null, raw);
        try s.add(.picture, .ok, try std.fmt.allocPrint(a, "png-color{d}-depth{d}", .{ ty[0], ty[1] }), f);
    }
    var px: [16 * 16 * 4]u8 = undefined;
    for (&px, 0..) |*b, i| b.* = @truncate(i * 13 + i / 64);
    const good = try png.encode(a, .{ .width = 16, .height = 16, .pixels = &px });
    try s.add(.picture, .ok, "png-right", good);
    try s.cuts(.picture, "png", good, 24);
    const row1 = "\x00\x00\x00\x00\x00";
    const heads = [_]struct { []const u8, [13]u8 }{
        .{ "png-size-0", ihdr(0, 1, 8, 6, 0) },
        .{ "png-size-2G", ihdr(0x7fffffff, 0x7fffffff, 8, 6, 0) },
        .{ "png-size-4G", ihdr(0xffffffff, 1, 8, 6, 0) },
        .{ "png-size-over-limit", ihdr(8192, 8193, 1, 0, 0) },
        .{ "png-size-lies", ihdr(300, 300, 8, 6, 0) },
        .{ "png-depth-3", ihdr(1, 1, 3, 0, 0) },
        .{ "png-color-5", ihdr(1, 1, 8, 5, 0) },
        .{ "png-interlace", ihdr(1, 1, 8, 6, 1) },
    };
    for (heads) |h| try s.add(.picture, .bad, h[0], try pngOf(a, &h[1], null, null, row1));
    try s.add(.picture, .bad, "png-short-ihdr", try pngOf(a, "\x00\x00\x00\x01", null, null, row1));
    try s.add(.picture, .bad, "png-filter-9", try pngOf(a, &ihdr(1, 1, 8, 6, 0), null, null, "\x09\x00\x00\x00\x00"));
    try s.add(.picture, .any, "png-no-palette", try pngOf(a, &ihdr(4, 1, 8, 3, 0), null, "\x01\x02\x03\x04\x05", "\x00\x00\x01\x02\xff"));
    try s.add(.picture, .any, "png-odd-palette", try pngOf(a, &ihdr(4, 1, 8, 3, 0), "\x01\x02\x03\x04", null, "\x00\x00\x01\x02\xff"));
    try s.add(.picture, .bad, "png-bad-crc", try s.patched(good, 29, "\x00\x00\x00\x00"));
    try s.add(.picture, .bad, "png-chunk-4G", try s.patched(good, 33, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "png-chunk-2G", try s.patched(good, 33, "\x7f\xff\xff\xff"));
    {
        // Two headers: the second one is larger than the data.
        var out: List = .empty;
        try out.appendSlice(a, png_sig);
        try chunk(a, &out, "IHDR", &ihdr(1, 1, 8, 6, 0));
        try chunk(a, &out, "IHDR", &ihdr(4096, 4096, 8, 6, 0));
        try chunk(a, &out, "IDAT", try deflate.zlib(a, row1, 5, 4));
        try chunk(a, &out, "IEND", "");
        try s.add(.picture, .bad, "png-two-headers", out.items);
        var none: List = .empty;
        try none.appendSlice(a, png_sig);
        try chunk(a, &none, "IHDR", &ihdr(1, 1, 8, 6, 0));
        try chunk(a, &none, "IEND", "");
        try s.add(.picture, .bad, "png-no-data", none.items);
    }
    // 32 MB of zeros in a file of a few KB: for an image of one pixel, and
    // for an image that has that many bytes.
    const zeros = try a.alloc(u8, 32 << 20);
    @memset(zeros, 0);
    try s.add(.picture, .any, "png-bomb-one-pixel", try pngOf(a, &ihdr(1, 1, 8, 6, 0), null, null, zeros));
    try s.add(.picture, .any, "png-bomb-gray", try pngOf(a, &ihdr(2048, 2048, 8, 0, 0), null, null, zeros[0 .. 2049 * 2048]));
}

// ---- GIF and PPM ----

fn gifs(s: *Set) !void {
    const a = s.a;
    var idx: [16 * 16]u8 = undefined;
    for (&idx, 0..) |*b, i| b.* = @truncate(i % 4);
    const pal = [_][3]u8{ .{ 255, 0, 0 }, .{ 0, 255, 0 }, .{ 0, 0, 255 }, .{ 9, 9, 9 } };
    const good = try gif.encode(a, .{ .width = 16, .height = 16, .indices = &idx, .palette = &pal, .transparent = null });
    try s.add(.picture, .ok, "gif-right", good);
    try s.cuts(.picture, "gif", good, 24);
    // The image block starts after the header and the table of 4 colors.
    const block = std.mem.indexOfScalarPos(u8, good, 13 + 12, 0x2c).?;
    try s.add(.picture, .bad, "gif-screen-0", try s.patched(good, 6, "\x00\x00\x00\x00"));
    try s.add(.picture, .bad, "gif-screen-65535", try s.patched(good, 6, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "gif-frame-65535", try s.patched(good, block + 5, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "gif-frame-8192-no-data", try s.patched(good, block + 5, "\x00\x20\x00\x20"));
    try s.add(.picture, .any, "gif-frame-out-of-screen", try s.patched(good, block + 1, "\xf0\xff\xf0\xff"));
    try s.add(.picture, .any, "gif-interlaced", try s.patched(good, block + 9, "\x40"));
    for ([_]u8{ 0, 1, 11, 12, 255 }) |m| {
        try s.add(.picture, .any, try std.fmt.allocPrint(a, "gif-code-size-{d}", .{m}), try s.patched(good, block + 10, &.{m}));
    }
    // Codes that the table does not have, and only clear codes.
    const head = "GIF89a\x10\x00\x10\x00\x00\x00\x00";
    const img = "\x2c\x00\x00\x00\x00\x10\x00\x10\x00\x00\x02";
    try s.add(.picture, .any, "gif-codes-ff", head ++ img ++ "\x04\xff\xff\xff\xff\x00;");
    try s.add(.picture, .any, "gif-codes-clear", head ++ img ++ "\x03\x24\x49\x92\x00;");
    try s.add(.picture, .bad, "gif-only-comments", try std.mem.concat(a, u8, &.{ head, try repeat(a, "\x21\xfe\x01x\x00", 20000), ";" }));
    try s.add(.picture, .bad, "gif-control-short", head ++ "\x21\xf9\xff\x01");
}

fn ppms(s: *Set) !void {
    const a = s.a;
    try s.add(.picture, .ok, "ppm-right", "P6\n2 1\n255\nabcdef");
    try s.add(.picture, .ok, "ppm-gray-16", "P5\n1 1\n65535\nab");
    const bad = [_][]const u8{
        "P6\n2 2\n255\nabcdef",       "P6\n-2 2\n255\nabcdef",                           "P6\n0 2\n255\n",
        "P6\n2 1\n0\nabcdef",         "P6\n2 1\n70000\nabcdef",                          "P6\n999999999999999999 999999999999999999\n255\n",
        "P6\n4294967297 1\n255\nabc", "P6\n99999999999999999999999999 1\n255\nabcdefgh", "P5\n100000 100000\n255\n",
    };
    for (bad, 0..) |b, i| try s.add(.picture, .bad, try std.fmt.allocPrint(a, "ppm-bad-{d}", .{i}), b);
    try s.add(.picture, .bad, "ppm-comment", try std.mem.concat(a, u8, &.{ "P6\n#", try repeat(a, "x", 100000) }));
}

// ---- JPEG and WebP ----

/// The place of the marker 0xff `m` in a JPEG file.
fn marker(f: []const u8, m: u8) ?usize {
    var at: usize = 2;
    while (at + 4 <= f.len and f[at] == 0xff) {
        if (f[at + 1] == m) return at;
        at += 2 + std.mem.readInt(u16, f[at + 2 ..][0..2], .big);
    }
    return null;
}

fn jpegs(s: *Set, base: []const u8, prog: []const u8) !void {
    const a = s.a;
    try s.add(.picture, .ok, "jpeg-right", base);
    try s.add(.picture, .ok, "jpeg-progressive", prog);
    try s.cuts(.picture, "jpeg", base, 24);
    try s.cuts(.picture, "jpeg-progressive", prog, 12);
    const sof = marker(base, 0xc0).?;
    try s.add(.picture, .bad, "jpeg-size-65535", try s.patched(base, sof + 5, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "jpeg-size-0", try s.patched(base, sof + 5, "\x00\x00\x00\x00"));
    try s.add(.picture, .any, "jpeg-size-2048", try s.patched(base, sof + 5, "\x08\x00\x08\x00"));
    try s.add(.picture, .any, "jpeg-parts-255", try s.patched(base, sof + 9, "\xff"));
    try s.add(.picture, .any, "jpeg-sampling-f", try s.patched(base, sof + 11, "\xff"));
    for ([_]u8{ 0xc4, 0xdb, 0xda }) |m| if (marker(base, m)) |at| {
        try s.add(.picture, .any, try std.fmt.allocPrint(a, "jpeg-length-{x}", .{m}), try s.patched(base, at + 2, "\xff\xff"));
        try s.add(.picture, .any, try std.fmt.allocPrint(a, "jpeg-ff-{x}", .{m}), try s.patched(base, at + 4, "\xff\xff\xff\xff"));
    };
    // Many scans: each one is a whole walk over the blocks of the image.
    if (marker(prog, 0xc2)) |at| if (marker(prog, 0xda)) |sos| {
        const large = try s.patched(prog, at + 5, "\x08\x00\x08\x00");
        const scan = large[sos .. large.len - 2];
        try s.add(.picture, .any, "jpeg-many-scans", try std.mem.concat(a, u8, &.{ large[0..sos], try repeat(a, scan, 1000), "\xff\xd9" }));
    };
}

fn webps(s: *Set) !void {
    const a = s.a;
    var px: [32 * 32 * 4]u8 = undefined;
    for (&px, 0..) |*b, i| b.* = @truncate(i * 7 + i / 128);
    const good = try webp.encode(a, .{ .width = 32, .height = 32, .pixels = &px });
    try s.add(.picture, .ok, "webp-right", good);
    try s.cuts(.picture, "webp", good, 24);
    try s.add(.picture, .any, "webp-riff-4G", try s.patched(good, 4, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "webp-chunk-4G", try s.patched(good, 16, "\xff\xff\xff\xff"));
    try s.add(.picture, .bad, "webp-chunk-0", try s.patched(good, 16, "\x00\x00\x00\x00"));
    // 14 bits of the width less 1 and 14 bits of the height less 1.
    try s.add(.picture, .bad, "webp-size-4096", try s.patched(good, 21, "\xff\xcf\xff\x03"));
    for (25..41) |at| try s.add(.picture, .any, try std.fmt.allocPrint(a, "webp-ff-{d}", .{at}), try s.patched(good, at, "\xff"));
}

// ---- SVG ----

fn svgs(s: *Set) !void {
    const a = s.a;
    const good = "<svg width='32' height='32' viewBox='0 0 16 16'><g fill='red' transform='rotate(10 8 8)'><path d='M1 1h9v9H1zM3 3a2 2 0 0 1 4 4q1 1 2 2t1 1c1 1 2 2 3 1s1 1 2 2'/></g><circle cx='8' cy='8' r='4' stroke='blue' stroke-dasharray='1 2' stroke-linecap='round'/></svg>";
    try s.add(.picture, .ok, "svg-right", good);
    try s.cuts(.picture, "svg", good, 40);
    try s.add(.picture, .bad, "svg-size-1e30", "<svg width='1e30' height='1e30'/>");
    try s.add(.picture, .bad, "svg-size-negative", "<svg width='-5' height='5'/>");
    try s.add(.picture, .any, "svg-size-nan", "<svg width='nan' height='inf'/>");
    try s.add(.picture, .any, "svg-viewbox-small", "<svg width='9' height='9' viewBox='0 0 1e-38 1e-38'><rect width='1' height='1'/><circle r='1e-38' stroke='red'/></svg>");
    const attrs = [_][]const u8{ "1e38", "-1e38", "3e38in", "1e-45", "9e999", ".", "-", "1e", "+.e1" };
    for (attrs) |v| {
        const d = try std.fmt.allocPrint(a, "<svg width='64' height='64'><g transform='scale({0s}) rotate({0s}) translate({0s},{0s}) skewX({0s})'><rect x='{0s}' y='{0s}' width='{0s}' height='{0s}' rx='{0s}' stroke='red' stroke-width='{0s}'/></g><g stroke='red' stroke-width='{0s}' stroke-dasharray='{0s} 1' stroke-dashoffset='{0s}' stroke-linejoin='round'><line x1='{0s}' y2='{0s}'/><path d='M0 0L{0s} {0s}A{0s} {0s} {0s} 1 1 5 5C{0s} 0 0 {0s} 5 5z'/><ellipse rx='{0s}' ry='4'/><polygon points='0 0 {0s} 5 5 {0s}'/></g><path stroke='red' stroke-width='3' stroke-dasharray='3 1' stroke-linecap='square' d='M0 0L{0s} {0s}L 3 9z'/></svg>", .{v});
        try s.add(.picture, .any, try std.fmt.allocPrint(a, "svg-number-{s}", .{v}), d);
    }
    try s.add(.picture, .any, "svg-deep-groups", try std.mem.concat(a, u8, &.{ "<svg width='4' height='4'>", try repeat(a, "<g>", 100000), "<rect width='4' height='4'/></svg>" }));
    try s.add(.picture, .any, "svg-deep-skipped", try std.mem.concat(a, u8, &.{ "<svg width='4' height='4'>", try repeat(a, "<a>", 100000), "</svg>" }));
    try s.add(.picture, .any, "svg-many-attributes", try std.mem.concat(a, u8, &.{ "<svg width='4' height='4'><rect ", try repeat(a, "a='1' ", 1000), "/></svg>" }));
    // A little text that asks for much work: shapes over the whole image,
    // tall edges, and wide strokes.
    try s.add(.picture, .any, "svg-work-shapes", try std.mem.concat(a, u8, &.{ "<svg width='2048' height='2048'>", try repeat(a, "<rect width='9999' height='9999'/>", 3000), "</svg>" }));
    try s.add(.picture, .any, "svg-work-edges", try std.mem.concat(a, u8, &.{ "<svg width='2048' height='2048'><path d='M0 0", try repeat(a, "V9999H9V0H1", 8000), "'/></svg>" }));
    try s.add(.picture, .any, "svg-work-strokes", try std.mem.concat(a, u8, &.{ "<svg width='2048' height='2048'><path stroke='red' stroke-width='900' stroke-linejoin='round' d='M0 0", try repeat(a, "L2048 2048L0 9", 4000), "'/></svg>" }));
    try s.add(.picture, .any, "svg-work-dashes", "<svg width='2048' height='2048'><g stroke='red' stroke-width='2000' stroke-dasharray='.3'><path d='M0 0L2048 2048L0 2048L2048 0z'/><path d='M0 0L2048 2048L0 2048L2048 0z'/></g></svg>");
}

fn shapes(s: *Set) !void {
    const a = s.a;
    const good = "<svg width='9' height='9'><defs><linearGradient id='g'><stop offset='0'/><stop offset='1' stop-color='red'/></linearGradient><g id='b'><rect width='4' height='4' rx='1'/></g></defs><use href='#b' x='2'/><circle r='3' fill='url(#g)'/><text x='1' font-size='4'>a &amp; b</text></svg>";
    try s.add(.shapes, .ok, "shapes-right", good);
    try s.cuts(.shapes, "shapes", good, 40);
    try s.add(.shapes, .any, "shapes-use-self", "<svg><g id='a'><use href='#a'/><use href='#a'/><rect width='1' height='1'/></g><use href='#a'/></svg>");
    // Each group draws the group before it 40 times: 40^7 shapes.
    var wide: List = .empty;
    try wide.appendSlice(a, "<svg><defs><g id='x0'><rect width='1' height='1'/></g>");
    for (1..8) |k| {
        try wide.print(a, "<g id='x{d}'>", .{k});
        for (0..40) |_| try wide.print(a, "<use href='#x{d}'/>", .{k - 1});
        try wide.appendSlice(a, "</g>");
    }
    try wide.appendSlice(a, "</defs><use href='#x7'/></svg>");
    try s.add(.shapes, .any, "shapes-use-wide", wide.items);
    var empty: List = .empty;
    try empty.appendSlice(a, "<svg><defs>");
    for (1..8) |k| {
        try empty.print(a, "<g id='x{d}'>", .{k});
        for (0..40) |_| try empty.print(a, "<use href='#x{d}'/>", .{k - 1});
        try empty.appendSlice(a, "</g>");
    }
    try empty.appendSlice(a, "</defs><use href='#x7'/></svg>");
    try s.add(.shapes, .any, "shapes-use-wide-empty", empty.items);
    // Text that each item copies.
    try s.add(.shapes, .any, "shapes-stops-copied", try std.mem.concat(a, u8, &.{ "<svg><linearGradient id='s'>", try repeat(a, "<stop/>", 12000), "</linearGradient>", try repeat(a, "<linearGradient href='#s'/>", 8000), "</svg>" }));
    try s.add(.shapes, .any, "shapes-text-copied", try std.mem.concat(a, u8, &.{ "<svg>", try repeat(a, "<text>aaaaaaaaaa</b>", 10000), "</text></svg>" }));
    try s.add(.shapes, .any, "shapes-layer-copied", try std.mem.concat(a, u8, &.{ "<svg><g inkscape:groupmode='layer' id='", try repeat(a, "x", 100000), "'>", try repeat(a, "<line/>", 15000), "</g></svg>" }));
    try s.add(.shapes, .any, "shapes-entities", try std.mem.concat(a, u8, &.{ "<svg><text>", try repeat(a, "&", 200000), ";</text></svg>" }));
    try s.add(.shapes, .any, "shapes-gradient-loop", "<svg><linearGradient id='a' href='#b'/><linearGradient id='b' href='#a'/><rect width='1' height='1' fill='url(#a)'/></svg>");
    try s.add(.shapes, .any, "shapes-deep", try std.mem.concat(a, u8, &.{ "<svg>", try repeat(a, "<g id='a'>", 100000), "</svg>" }));
    try s.add(.shapes, .any, "shapes-image", "<svg><image href='data:image/png;base64,AAA'/><image href='data:;base64,===='/><image href='data:image/png;base64,iVBORw=='/></svg>");
}

// ---- Fonts ----

/// The tables of a small right font: glyph 0 is empty, glyph 1 is a
/// triangle for 'A', and glyph 2 has glyph 1 as its part, for 'B'.
const Table = struct { *const [4]u8, []const u8 };

const Ttf = struct {
    head: []const u8,
    hhea: []const u8,
    maxp: []const u8 = be32s(0x00010000) ++ be16s(3),
    hmtx: []const u8 = "\x02\x00\x00\x00\x02\x00\x00\x00\x02\x00\x00\x00",
    cmap: []const u8,
    loca: []const u8,
    glyf: []const u8,
    more: []const Table = &.{},

    fn be32s(comptime v: u32) *const [4]u8 {
        const b = comptime be32(v);
        return &b;
    }
    fn be16s(comptime v: u16) *const [2]u8 {
        const b = comptime be16(v);
        return &b;
    }

    fn file(t: Ttf, a: Allocator) ![]u8 {
        var tabs: std.ArrayListUnmanaged(Table) = .empty;
        try tabs.appendSlice(a, &.{ .{ "head", t.head }, .{ "hhea", t.hhea }, .{ "maxp", t.maxp }, .{ "hmtx", t.hmtx }, .{ "cmap", t.cmap }, .{ "loca", t.loca }, .{ "glyf", t.glyf }, .{ "name", name_table } });
        try tabs.appendSlice(a, t.more);
        var out: List = .empty;
        try out.appendSlice(a, &be32(0x00010000));
        try out.appendSlice(a, &be16(@intCast(tabs.items.len)));
        try out.appendSlice(a, "\x00\x00\x00\x00\x00\x00");
        var at: u32 = @intCast(12 + 16 * tabs.items.len);
        for (tabs.items) |x| {
            try out.appendSlice(a, x[0]);
            try out.appendSlice(a, &be32(0));
            try out.appendSlice(a, &be32(at));
            try out.appendSlice(a, &be32(@intCast(x[1].len)));
            at += @intCast(x[1].len);
        }
        for (tabs.items) |x| try out.appendSlice(a, x[1]);
        return out.items;
    }
};

/// One Windows name 1: "T".
const name_table = "\x00\x00\x00\x01\x00\x12" ++ "\x00\x03\x00\x01\x04\x09\x00\x01\x00\x02\x00\x00" ++ "\x00T";

/// A triangle, or with other corners a larger one.
fn triangle(a: Allocator, x: i16, y: i16) ![]u8 {
    var g: List = .empty;
    try g.appendSlice(a, &be16(1));
    try g.appendSlice(a, &@as([8]u8, @splat(0)));
    try g.appendSlice(a, &be16(2)); // the last point
    try g.appendSlice(a, &be16(0)); // no instructions
    try g.appendSlice(a, "\x01\x01\x01");
    for ([_]i16{ 0, x, 0, 0, 0, y }) |v| try g.appendSlice(a, &be16(@bitCast(v)));
    try g.append(a, 0);
    return g.items;
}

fn composite(a: Allocator, parts: []const u16) ![]u8 {
    var g: List = .empty;
    try g.appendSlice(a, &be16(0xffff));
    try g.appendSlice(a, &@as([8]u8, @splat(0)));
    for (parts, 0..) |p, i| {
        try g.appendSlice(a, &be16(if (i + 1 < parts.len) 0x0022 else 0x0002));
        try g.appendSlice(a, &be16(p));
        try g.appendSlice(a, "\x01\x01");
    }
    return g.items;
}

fn cmap4(a: Allocator, segments: []const [4]u16) ![]u8 {
    var c: List = .empty;
    try c.appendSlice(a, "\x00\x00\x00\x01\x00\x03\x00\x01\x00\x00\x00\x0c");
    try c.appendSlice(a, &be16(4));
    try c.appendSlice(a, &be16(@intCast(16 + 8 * segments.len)));
    try c.appendSlice(a, &be16(0));
    try c.appendSlice(a, &be16(@intCast(2 * segments.len)));
    try c.appendSlice(a, "\x00\x00\x00\x00\x00\x00");
    for (segments) |x| try c.appendSlice(a, &be16(x[1]));
    try c.appendSlice(a, &be16(0));
    for (segments) |x| try c.appendSlice(a, &be16(x[0]));
    for (segments) |x| try c.appendSlice(a, &be16(x[2]));
    for (segments) |x| try c.appendSlice(a, &be16(x[3]));
    return c.items;
}

fn fontOf(a: Allocator, g1: []const u8, g2: []const u8) !Ttf {
    var head: [54]u8 = @splat(0);
    head[18..20].* = be16(1000);
    head[50..52].* = be16(1); // long offsets
    var hhea: [36]u8 = @splat(0);
    hhea[4..6].* = be16(800);
    hhea[6..8].* = be16(@bitCast(@as(i16, -200)));
    hhea[34..36].* = be16(3);
    var loca: List = .empty;
    for ([_]usize{ 0, 0, g1.len, g1.len + g2.len }) |o| try loca.appendSlice(a, &be32(@intCast(o)));
    return .{
        .head = try a.dupe(u8, &head),
        .hhea = try a.dupe(u8, &hhea),
        .cmap = try cmap4(a, &.{ .{ 'A', 'B', 0xffc0, 0 }, .{ 0xffff, 0xffff, 1, 0 } }),
        .loca = loca.items,
        .glyf = try std.mem.concat(a, u8, &.{ g1, g2 }),
    };
}

fn fonts(s: *Set) !void {
    const a = s.a;
    const tri = try triangle(a, 500, 700);
    const comp = try composite(a, &.{1});
    const right = try fontOf(a, tri, comp);
    const good = try right.file(a);
    try s.add(.font, .ok, "font-right", good);
    try s.cuts(.font, "font", good, 40);
    const ntab = std.mem.readInt(u16, good[4..6], .big);
    for (0..ntab) |i| {
        const rec = 12 + 16 * i;
        for ([_][]const u8{ "\xff\xff\xff\xff", "\x00\x00\x00\x00", "\x7f\xff\xff\xf0" }, 0..) |v, k| {
            try s.add(.font, .any, try std.fmt.allocPrint(a, "font-{s}-offset-{d}", .{ good[rec..][0..4], k }), try s.patched(good, rec + 8, v));
            try s.add(.font, .any, try std.fmt.allocPrint(a, "font-{s}-length-{d}", .{ good[rec..][0..4], k }), try s.patched(good, rec + 12, v));
        }
    }
    try s.add(.font, .any, "font-65535-tables", try s.patched(good, 4, "\xff\xff"));
    // Glyphs that name themselves, and glyphs with many parts.
    try s.add(.font, .any, "font-part-self", try (try fontOf(a, tri, try composite(a, &.{2}))).file(a));
    try s.add(.font, .any, "font-parts-self-wide", try (try fontOf(a, tri, try composite(a, &@as([60]u16, @splat(2))))).file(a));
    try s.add(.font, .any, "font-parts-loop", try (try fontOf(a, try composite(a, &@as([9]u16, @splat(2))), try composite(a, &@as([9]u16, @splat(1))))).file(a));
    try s.add(.font, .any, "font-part-none", try (try fontOf(a, tri, try composite(a, &.{0xffff}))).file(a));
    // Large glyphs, and the most points.
    try s.add(.font, .any, "font-glyph-32767", try (try fontOf(a, try triangle(a, 32767, -32768), comp)).file(a));
    var many: List = .empty;
    try many.appendSlice(a, &be16(1));
    try many.appendSlice(a, &@as([8]u8, @splat(0)));
    try many.appendSlice(a, &be16(16383));
    try many.appendSlice(a, &be16(0));
    try many.appendSlice(a, try repeat(a, "\x09\xff", 64));
    // Up and down over 28,000 units with each point.
    for (0..16384) |i| try many.appendSlice(a, &be16(if (i % 2 == 0) 4 else 0));
    for (0..16384) |i| try many.appendSlice(a, &be16(@bitCast(@as(i16, if (i % 2 == 0) 28000 else -28000))));
    var tall = try fontOf(a, many.items, comp);
    try s.add(.font, .any, "font-tall-16384-points", try tall.file(a));
    const small_em = try s.patched(tall.head, 18, "\x00\x64");
    tall.head = small_em;
    try s.add(.font, .any, "font-tall-em-100", try tall.file(a));
    // The metrics at the ends of their range.
    var m = right;
    m.hhea = try s.patched(right.hhea, 4, "\x80\x00\x80\x00\x7f\xff");
    m.head = try s.patched(right.head, 18, "\x00\x10");
    try s.add(.font, .any, "font-metrics", try m.file(a));
    var c = right;
    c.cmap = try cmap4(a, &.{ .{ 0, 0xffff, 0, 0xfffe }, .{ 0xffff, 0xffff, 1, 0 } });
    try s.add(.font, .any, "font-cmap-range-out", try c.file(a));
    // One group of format 12 over each code, and a count that lies.
    c.cmap = "\x00\x00\x00\x01\x00\x03\x00\x0a\x00\x00\x00\x0c" ++ "\x00\x0c\x00\x00\x00\x00\x00\x1c\x00\x00\x00\x00\xff\xff\xff\xff" ++ "\x00\x00\x00\x00\xff\xff\xff\xff\xff\xff\xff\xf0";
    try s.add(.font, .any, "font-cmap-12", try c.file(a));
    // A collection whose fonts are the collection.
    try s.add(.font, .bad, "font-ttc-self", try std.mem.concat(a, u8, &.{ "ttcf\x00\x01\x00\x00\xff\xff\xff\xff", try repeat(a, "\x00", 64) }));
    try s.add(.font, .bad, "font-ttc-out", "ttcf\x00\x01\x00\x00\x00\x00\x00\x02\xff\xff\xff\xff\xff\xff\xff\xff");
    // Lookups that name each other, with counts of 65535.
    const lists = "\x00\x01\x00\x00\x00\x0a\x00\x0a\x00\x0a" ++ "\xff\xff" ++ @as([128]u8, @splat(0));
    var l = right;
    l.more = &.{ .{ "GPOS", lists }, .{ "GSUB", lists } };
    try s.add(.font, .any, "font-lookups-loop", try l.file(a));
    l.more = &.{ .{ "GPOS", try repeat(a, "\x00\x04", 4096) }, .{ "GSUB", try repeat(a, "\x00\x04", 4096) }, .{ "morx", try repeat(a, "\x00\x02", 4096) } };
    try s.add(.font, .any, "font-lookups-4", try l.file(a));
    // Color bitmaps: the first header of the PNG says 100 by 100, and the
    // second one is much larger.
    var pic: List = .empty;
    try pic.appendSlice(a, png_sig);
    try chunk(a, &pic, "IHDR", &ihdr(100, 100, 8, 0, 0));
    try chunk(a, &pic, "IHDR", &ihdr(8192, 8192, 1, 0, 0));
    const rows = try a.alloc(u8, 1025 * 8192);
    @memset(rows, 0);
    try chunk(a, &pic, "IDAT", try deflate.zlib(a, rows, 1025, 1));
    try chunk(a, &pic, "IEND", "");
    try sbix(s, right, "font-sbix-two-headers", pic.items, null);
    var px: [100 * 100 * 4]u8 = undefined;
    @memset(&px, 200);
    const fine = try png.encode(a, .{ .width = 100, .height = 100, .pixels = &px });
    try sbix(s, right, "font-sbix-right", fine, null);
    // On 32 bits, the offset of the strike and the end of the glyph wrap.
    try sbix(s, right, "font-sbix-end-wraps", fine, 0xfffffffc);
    // The same for the length of a PNG in CBDT: the sum with its place is
    // small again.
    var cblc: List = .empty;
    try cblc.appendSlice(a, "\x00\x03\x00\x00\x00\x00\x00\x01" ++ "\x00\x00\x00\x38" ++ "\x00\x00\x00\x00" ++ "\x00\x00\x00\x01");
    try cblc.appendSlice(a, &@as([28]u8, @splat(0)));
    try cblc.appendSlice(a, "\x00\x01\x00\x01\x64\x64\x20\x01"); // glyph 1, 100 pixels
    try cblc.appendSlice(a, "\x00\x01\x00\x01\x00\x00\x00\x08"); // the array: one subtable
    try cblc.appendSlice(a, "\x00\x01\x00\x11" ++ "\x00\x00\x00\x04" ++ "\x00\x00\x00\x00" ++ "\x00\x00\x00\x09");
    for ([_]struct { []const u8, u32 }{ .{ "font-cbdt-right", @intCast(fine.len) }, .{ "font-cbdt-length-wraps", 0xfffffff8 } }) |x| {
        var f = right;
        const cbdt = try std.mem.concat(a, u8, &.{ "\x00\x03\x00\x00" ++ "\x64\x64\x00\x64\x64", &be32(x[1]), fine });
        f.more = try a.dupe(Table, &.{ .{ "CBLC", cblc.items }, .{ "CBDT", cbdt } });
        try s.add(.font, .any, x[0], try f.file(a));
    }
}

/// The font with an `sbix` table whose glyph 1 has the file `pic`. `end`
/// replaces the end offset of the glyph.
fn sbix(s: *Set, right: Ttf, name: []const u8, pic: []const u8, end: ?u32) !void {
    const a = s.a;
    var t: List = .empty;
    try t.appendSlice(a, "\x00\x01\x00\x01\x00\x00\x00\x01\x00\x00\x00\x0c");
    try t.appendSlice(a, "\x00\x64\x00\x48"); // 100 pixels in one em
    const first: u32 = 4 + 4 * 4;
    const last: u32 = first + 8 + @as(u32, @intCast(pic.len));
    for ([_]u32{ first, first, end orelse last, last }) |o| try t.appendSlice(a, &be32(o));
    try t.appendSlice(a, "\x00\x00\x00\x00png ");
    try t.appendSlice(a, pic);
    var f = right;
    f.more = &.{.{ "sbix", t.items }};
    try s.add(.font, .any, name, try f.file(a));
}

// ---- Changes by chance ----

/// A copy of `bytes` with 1 to 8 changes by chance: a byte, a run of 0xff
/// or 0, a number at an end of its range, a cut, or a part of the file
/// over another part. The same seed gives the same file.
pub fn mutate(a: Allocator, bytes: []const u8, seed: u64) ![]u8 {
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var out = try a.dupe(u8, bytes);
    if (out.len == 0) return out;
    // Half of the files change in their first bytes, where the headers are.
    const span = if (r.boolean()) @min(out.len, 128) else out.len;
    for (0..r.intRangeAtMost(usize, 1, 8)) |_| {
        const at = r.uintLessThan(usize, @min(span, out.len));
        const left = out.len - at;
        switch (r.uintLessThan(u8, 8)) {
            0, 1 => out[at] = r.int(u8),
            2 => out[at] ^= @as(u8, 1) << r.int(u3),
            3 => @memset(out[at..][0..@min(left, r.intRangeAtMost(usize, 1, 4))], 0xff),
            4 => @memset(out[at..][0..@min(left, r.intRangeAtMost(usize, 1, 4))], 0),
            5 => if (left >= 4) {
                const vals = [_]u32{ 0x7fffffff, 0x80000000, 0xfffffffe, 0x10000, 0x7fff, 1 };
                out[at..][0..4].* = be32(vals[r.uintLessThan(usize, vals.len)]);
            },
            6 => if (left > 1 and r.uintLessThan(u8, 4) == 0) {
                out = out[0 .. at + 1];
            },
            else => {
                const n = @min(left, r.intRangeAtMost(usize, 1, 32));
                const from = r.uintAtMost(usize, out.len - n);
                std.mem.copyForwards(u8, out[at..][0..n], out[from..][0..n]);
            },
        }
    }
    return out;
}
