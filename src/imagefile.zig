//! The decode of an image file for the photo images of Tk (`image.zig`):
//! the format comes from the first bytes of the file, and each decoder
//! gives 8-bit RGBA.
//!
//!   PNG   base/png.zig, the decoder of ztk
//!   GIF   base/gif.zig, the decoder of ztk (one frame, on its screen)
//!   PPM   base/gif.zig, the decoder of ztk (P5 and P6)
//!   JPEG  libjpeg-turbo, compiled in (base/codecs/decode.c)
//!   WebP  libwebp, compiled in (base/codecs/decode.c), a still image
//!   SVG   base/svg.zig, the reader of ztk (the subset of icons), at the
//!         size of the options of `-format {svg ...}`
//!   HEIF  the decoder of the system (base/codecs/heif.zig): ImageIO on
//!         macOS and iOS, AImageDecoder on Android 11 and later, WIC on
//!         Windows with the HEIF extensions (sys/wic.zig); then, in a
//!         build with -Dheif, libheif with libde265, compiled in
//!         (base/codecs/heif_lib.c); else `error.Unsupported`
//!
//!   AVIF  only through `host_decode`
//!
//! libjpeg-turbo and libwebp are C and need a C library, so a build with
//! none (the WebAssembly build for the browser, `image_codecs` off) has no
//! decoder of its own for JPEG, WebP, HEIF, and AVIF. It gives these
//! formats to `host_decode`: the web build sets it to the decoders of the
//! browser (web.zig, ztk#851). With no such decoder, the result is
//! `error.Unsupported`. The C decoders give their pixels
//! in memory of malloc; `decode` copies them into memory of `gpa`. An
//! image of more than `max_pixels` pixels is an error before any pixel
//! memory is taken.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const build_options = @import("build_options");
const png = @import("base/png.zig");
const webp_enc = @import("base/webp.zig");
pub const gif = @import("base/gif.zig");
const heif = @import("base/codecs/heif.zig");
pub const svg = @import("base/svg.zig");
const windows = @import("builtin").os.tag == .windows;
const wic = if (windows) @import("sys/wic.zig") else struct {};
const Image = @import("render/renderer.zig").Image;

/// The most pixels of one decoded JPEG or WebP image: 16384 by 16384,
/// 1 GiB of RGBA.
pub const max_pixels: c_ulong = 16384 * 16384;

const codecs_on = build_options.image_codecs;

extern fn ztk_jpeg_decode(data: [*]const u8, len: usize, max: c_ulong, out: *?[*]u8, width: *c_uint, height: *c_uint) c_int;
extern fn ztk_webp_decode(data: [*]const u8, len: usize, max: c_ulong, out: *?[*]u8, width: *c_uint, height: *c_uint) c_int;
extern fn ztk_image_free(pixels: ?[*]u8) void;
extern fn ztk_heif_decode(data: [*]const u8, len: usize, max: c_ulong, out: *?[*]u8, width: *c_uint, height: *c_uint) c_int;

/// The build has libheif (-Dheif).
const heif_lib = build_options.heif;

/// The decoder of the host, for a build with no decoder of its own for
/// JPEG, WebP, HEIF, and AVIF. It gives the image in memory of `gpa`, and
/// `error.TooLarge` for more than `max` pixels.
pub const HostDecode = *const fn (gpa: std.mem.Allocator, bytes: []const u8, max: u64) error{ OutOfMemory, BadImage, TooLarge, Unsupported }!Image;
pub var host_decode: ?HostDecode = null;

fn viaHost(gpa: std.mem.Allocator, bytes: []const u8) !Image {
    const f = host_decode orelse return error.Unsupported;
    return f(gpa, bytes, max_pixels);
}

/// An AVIF file: an ISO box "ftyp" with the brand avif or avis.
pub fn isAvif(bytes: []const u8) bool {
    if (bytes.len < 12 or !std.mem.eql(u8, bytes[4..8], "ftyp")) return false;
    return std.mem.eql(u8, bytes[8..12], "avif") or std.mem.eql(u8, bytes[8..12], "avis");
}

pub fn isJpeg(bytes: []const u8) bool {
    return bytes.len >= 3 and bytes[0] == 0xff and bytes[1] == 0xd8 and bytes[2] == 0xff;
}

pub fn isWebp(bytes: []const u8) bool {
    return bytes.len >= 12 and std.mem.eql(u8, bytes[0..4], "RIFF") and std.mem.eql(u8, bytes[8..12], "WEBP");
}

/// The image of the bytes of a file. The caller frees `pixels` with `gpa`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8) !Image {
    return decodeWith(gpa, bytes, .{});
}

/// As `decode`, with the options of an SVG image.
pub fn decodeWith(gpa: std.mem.Allocator, bytes: []const u8, svg_opts: svg.Options) !Image {
    if (svg.isSvg(bytes)) return svg.decode(gpa, bytes, svg_opts);
    if (gif.isGif(bytes)) return gif.decodeGif(gpa, bytes);
    if (gif.isPpm(bytes)) return gif.decodePpm(gpa, bytes);
    if (isJpeg(bytes)) return viaC(gpa, bytes, .jpeg);
    if (isWebp(bytes)) return viaC(gpa, bytes, .webp);
    if (heif.isHeif(bytes)) return viaHeif(gpa, bytes);
    if (isAvif(bytes)) return viaHost(gpa, bytes);
    return png.decode(gpa, bytes);
}

/// HEIF: the decoder of the system, then libheif when the system has none.
fn viaHeif(gpa: std.mem.Allocator, bytes: []const u8) !Image {
    if (comptime !codecs_on) return viaHost(gpa, bytes);
    if (windows) {
        if (wic.decode(gpa, bytes, max_pixels)) |d| return .{ .width = d.width, .height = d.height, .pixels = d.pixels } else |e| {
            if (!(heif_lib and e == error.Unsupported)) return e;
        }
    } else if (heif.decode(gpa, bytes, max_pixels)) |d| {
        return .{ .width = d.width, .height = d.height, .pixels = d.pixels };
    } else |e| {
        if (!(heif_lib and e == error.Unsupported)) return e;
    }
    return viaC(gpa, bytes, .heif);
}

fn viaC(gpa: std.mem.Allocator, bytes: []const u8, comptime kind: enum { jpeg, webp, heif }) !Image {
    if (comptime !codecs_on) return viaHost(gpa, bytes);
    if (comptime kind == .heif and !heif_lib) return error.Unsupported;
    var out: ?[*]u8 = null;
    var w: c_uint = 0;
    var h: c_uint = 0;
    const f = switch (kind) {
        .jpeg => ztk_jpeg_decode,
        .webp => ztk_webp_decode,
        .heif => ztk_heif_decode,
    };
    if (f(bytes.ptr, bytes.len, max_pixels, &out, &w, &h) != 0) return error.BadImage;
    const src = out orelse return error.BadImage;
    defer ztk_image_free(src);
    const n = @as(usize, w) * @as(usize, h) * 4;
    const pixels = try gpa.alloc(u8, n);
    @memcpy(pixels, src[0..n]);
    return .{ .width = w, .height = h, .pixels = pixels };
}

fn pixel(img: Image, x: usize, y: usize) [4]u8 {
    const i = (y * img.width + x) * 4;
    return img.pixels[i..][0..4].*;
}

fn near(got: [4]u8, want: [3]u8) bool {
    return within(got, want, 8);
}

/// True when each channel of `got` is within `tol` of `want`, with no
/// transparency.
fn within(got: [4]u8, want: [3]u8, tol: i16) bool {
    for (0..3) |k| if (@abs(@as(i16, got[k]) - want[k]) > tol) return false;
    return got[3] == 255;
}

/// The HEVC decoders differ in the chroma of the 4:2:0 blocks of a small
/// image: the decoder of Windows gives 255 24 0 for the red of
/// red-blue.heic, and 0 15 255 for its blue.
const heic_tol = 40;

test "imagefile: JPEG and WebP decode to RGBA" {
    if (!codecs_on) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    // 16 by 8: red on the left half, blue on the right (sips, quality 95).
    const jpg = try decode(gpa, @embedFile("base/codecs/testdata/red-blue.jpg"));
    defer gpa.free(jpg.pixels);
    try std.testing.expectEqual(@as(u32, 16), jpg.width);
    try std.testing.expectEqual(@as(u32, 8), jpg.height);
    try std.testing.expect(near(pixel(jpg, 2, 2), .{ 255, 0, 0 }));
    try std.testing.expect(near(pixel(jpg, 13, 5), .{ 0, 0, 255 }));
    // examples/test.webp of libwebp: 128 by 128, lossy.
    const webp = try decode(gpa, @embedFile("base/codecs/testdata/test.webp"));
    defer gpa.free(webp.pixels);
    try std.testing.expectEqual(@as(u32, 128), webp.width);
    try std.testing.expectEqual(@as(u32, 128), webp.height);
    try std.testing.expect(near(pixel(webp, 0, 0), .{ 202, 225, 251 }));
}

test "imagefile: a JPEG with more than 100 scans is an error" {
    if (!codecs_on) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    // 16 by 8, gray, with 7 scans. Its first AC scan is at 135..168, with
    // the Huffman table before it.
    const jpg = @embedFile("base/codecs/testdata/progressive.jpg");
    for ([_]usize{ 0, 90, 100 }) |n| {
        var bytes: std.ArrayList(u8) = .empty;
        defer bytes.deinit(gpa);
        try bytes.appendSlice(gpa, jpg[0..168]);
        for (0..n) |_| try bytes.appendSlice(gpa, jpg[135..168]);
        try bytes.appendSlice(gpa, jpg[168..]);
        if (n == 100) {
            try std.testing.expectError(error.BadImage, decode(gpa, bytes.items));
            continue;
        }
        const img = try decode(gpa, bytes.items);
        defer gpa.free(img.pixels);
        try std.testing.expect(near(pixel(img, 8, 4), .{ 128, 128, 128 }));
    }
}

test "imagefile: the WebP encoder gives the same pixels to libwebp" {
    if (!codecs_on) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(1448);
    const r = prng.random();
    const sizes = [_][2]u32{ .{ 1, 1 }, .{ 1, 37 }, .{ 37, 1 }, .{ 2, 2 }, .{ 17, 16 }, .{ 129, 77 }, .{ 300, 200 } };
    for (sizes) |sz| {
        for (0..5) |kind| {
            const n = @as(usize, sz[0]) * sz[1];
            const px = try gpa.alloc(u8, n * 4);
            defer gpa.free(px);
            for (0..n) |i| {
                const x = i % sz[0];
                const y = i / sz[0];
                const v: [4]u8 = switch (kind) {
                    0 => .{ 40, 90, 200, 255 }, // flat
                    1 => .{ r.int(u8), r.int(u8), r.int(u8), r.int(u8) }, // noise with alpha
                    2 => .{ @truncate(x * 3), @truncate(y * 5), @truncate(x + y), 255 }, // gradient
                    3 => .{ @truncate((x / 7) * 40), @truncate((y / 3) * 30), 9, if ((x + y) % 5 == 0) 0 else 255 }, // blocks
                    else => if (r.int(u8) < 8) .{ r.int(u8), 0, 0, 255 } else .{ 250, 250, 250, 255 }, // text-like
                };
                px[i * 4 ..][0..4].* = v;
            }
            const bytes = try webp_enc.encode(gpa, .{ .width = sz[0], .height = sz[1], .pixels = px });
            defer gpa.free(bytes);
            try std.testing.expect(isWebp(bytes));
            const img = try decode(gpa, bytes);
            defer gpa.free(img.pixels);
            try std.testing.expectEqual(sz[0], img.width);
            try std.testing.expectEqual(sz[1], img.height);
            try std.testing.expectEqualSlices(u8, px, img.pixels);
            // The same bytes on a second run.
            const again = try webp_enc.encode(gpa, .{ .width = sz[0], .height = sz[1], .pixels = px });
            defer gpa.free(again);
            try std.testing.expectEqualSlices(u8, bytes, again);
        }
    }
}

test "imagefile: HEIC decodes to RGBA with the decoder of the system" {
    const gpa = std.testing.allocator;
    // 16 by 8, red on the left half and blue on the right: sips made it
    // from red-blue.jpg. red-blue-rot90.heic is the same file with the
    // angle of its box irot set to 1.
    const bytes = @embedFile("base/codecs/testdata/red-blue.heic");
    try std.testing.expect(heif.isHeif(bytes));
    if (!heif.system and !windows and !heif_lib) {
        try std.testing.expectError(error.Unsupported, decode(gpa, bytes));
        return;
    }
    // Windows reads HEIC only with the HEIF extensions of the Store.
    const img = decode(gpa, bytes) catch |e| return if (windows and !heif_lib and e == error.Unsupported) error.SkipZigTest else e;
    defer gpa.free(img.pixels);
    try std.testing.expectEqual(@as(u32, 16), img.width);
    try std.testing.expectEqual(@as(u32, 8), img.height);
    // The pixels, for a failure on a platform that CI has no decoder for.
    errdefer std.debug.print("heic pixels: (2,2) {any} (13,5) {any}\n", .{ pixel(img, 2, 2), pixel(img, 13, 5) });
    try std.testing.expect(within(pixel(img, 2, 2), .{ 255, 0, 0 }, heic_tol));
    try std.testing.expect(within(pixel(img, 13, 5), .{ 0, 0, 255 }, heic_tol));
    // The same file with the box irot at 90 degrees, counterclockwise:
    // 8 by 16, blue on top and red at the bottom.
    const rot = try decode(gpa, @embedFile("base/codecs/testdata/red-blue-rot90.heic"));
    defer gpa.free(rot.pixels);
    try std.testing.expectEqual(@as(u32, 8), rot.width);
    try std.testing.expectEqual(@as(u32, 16), rot.height);
    errdefer std.debug.print("heic pixels of rot90: (4,2) {any} (4,13) {any}\n", .{ pixel(rot, 4, 2), pixel(rot, 4, 13) });
    try std.testing.expect(within(pixel(rot, 4, 2), .{ 0, 0, 255 }, heic_tol));
    try std.testing.expect(within(pixel(rot, 4, 13), .{ 255, 0, 0 }, heic_tol));
    // The first half of the file.
    if (decode(gpa, bytes[0 .. bytes.len / 2])) |bad| gpa.free(bad.pixels) else |_| {}
}

test "imagefile: libheif of -Dheif decodes HEIC with its rotation" {
    if (!heif_lib) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    const img = try viaC(gpa, @embedFile("base/codecs/testdata/red-blue.heic"), .heif);
    defer gpa.free(img.pixels);
    try std.testing.expectEqual(@as(u32, 16), img.width);
    try std.testing.expectEqual(@as(u32, 8), img.height);
    try std.testing.expect(near(pixel(img, 2, 2), .{ 255, 0, 0 }));
    try std.testing.expect(near(pixel(img, 13, 5), .{ 0, 0, 255 }));
    const rot = try viaC(gpa, @embedFile("base/codecs/testdata/red-blue-rot90.heic"), .heif);
    defer gpa.free(rot.pixels);
    try std.testing.expectEqual(@as(u32, 8), rot.width);
    try std.testing.expectEqual(@as(u32, 16), rot.height);
    try std.testing.expect(near(pixel(rot, 4, 2), .{ 0, 0, 255 }));
    try std.testing.expectError(error.BadImage, viaC(gpa, "\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic", .heif));
}

test "imagefile: a bad JPEG or WebP is an error" {
    if (!codecs_on) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    const jpg = @embedFile("base/codecs/testdata/red-blue.jpg");
    // The first half of the file: the header, and no end of the scan.
    try std.testing.expectError(error.BadImage, decode(gpa, "\xff\xd8\xff\xe0garbage"));
    if (decode(gpa, jpg[0 .. jpg.len / 2])) |img| gpa.free(img.pixels) else |_| {}
    try std.testing.expectError(error.BadImage, decode(gpa, "RIFF\x10\x00\x00\x00WEBPVP8 junk"));
    const webp = @embedFile("base/codecs/testdata/test.webp");
    try std.testing.expectError(error.BadImage, decode(gpa, webp[0 .. webp.len / 2]));
}
