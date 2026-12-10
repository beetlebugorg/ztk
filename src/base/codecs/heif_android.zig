//! The decode of a HEIF image (HEIC) on Android with `AImageDecoder` of
//! libjnigraphics, the decoder of the system (`heif.zig`).
//!
//! `AImageDecoder` came in Android 11 (API 30), and an app of ztk starts
//! on Android 10 (API 29), so the functions come from `dlopen` and
//! `dlsym` at the first decode. With no such function, a HEIC file is
//! `error.Unsupported`, as on a system with no decoder. A device with
//! no HEVC decoder gives an error at the decode.
//!
//! The header gives the width and the height before any decode, so an
//! image of more pixels than the limit is an error with no pixel memory.
//! The decoder applies the rotation of the file, and the header gives the
//! sides after it. The output is RGBA_8888 with straight alpha
//! (`setUnpremultipliedRequired`) in sRGB (`setDataSpace`), so a photo in
//! Display P3 comes out in sRGB, with rows of 4 bytes for each pixel.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Decoded = struct { width: u32, height: u32, pixels: []u8 };

const Decoder = opaque {};
const Header = opaque {};

/// `ANDROID_BITMAP_FORMAT_RGBA_8888`.
const rgba_8888: i32 = 1;
/// `ADATASPACE_SRGB`.
const dataspace_srgb: i32 = 142671872;

const Fns = struct {
    create: *const fn (buf: *const anyopaque, len: usize, out: *?*Decoder) callconv(.c) c_int,
    header: *const fn (d: *Decoder) callconv(.c) *const Header,
    width: *const fn (h: *const Header) callconv(.c) i32,
    height: *const fn (h: *const Header) callconv(.c) i32,
    format: *const fn (d: *Decoder, f: i32) callconv(.c) c_int,
    unpremul: *const fn (d: *Decoder, on: bool) callconv(.c) c_int,
    dataspace: *const fn (d: *Decoder, ds: i32) callconv(.c) c_int,
    stride: *const fn (d: *Decoder) callconv(.c) usize,
    decode: *const fn (d: *Decoder, px: *anyopaque, stride: usize, size: usize) callconv(.c) c_int,
    delete: *const fn (d: *Decoder) callconv(.c) void,
};

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(h: *anyopaque, name: [*:0]const u8) ?*anyopaque;

/// `RTLD_NOW`.
const rtld_now: c_int = 2;

var fns: ?Fns = null;
var tried = false;
var lock: std.atomic.Mutex = .unlocked;

fn load() ?Fns {
    while (!lock.tryLock()) std.atomic.spinLoopHint();
    defer lock.unlock();
    if (tried) return fns;
    tried = true;
    const h = dlopen("libjnigraphics.so", rtld_now) orelse return null;
    var f: Fns = undefined;
    inline for (.{
        .{ "create", "AImageDecoder_createFromBuffer" },
        .{ "header", "AImageDecoder_getHeaderInfo" },
        .{ "width", "AImageDecoderHeaderInfo_getWidth" },
        .{ "height", "AImageDecoderHeaderInfo_getHeight" },
        .{ "format", "AImageDecoder_setAndroidBitmapFormat" },
        .{ "unpremul", "AImageDecoder_setUnpremultipliedRequired" },
        .{ "dataspace", "AImageDecoder_setDataSpace" },
        .{ "stride", "AImageDecoder_getMinimumStride" },
        .{ "decode", "AImageDecoder_decodeImage" },
        .{ "delete", "AImageDecoder_delete" },
    }) |e| {
        @field(f, e[0]) = @ptrCast(@alignCast(dlsym(h, e[1]) orelse return null));
    }
    fns = f;
    return fns;
}

/// Decodes the HEIF file in `bytes` into 8-bit RGBA with straight alpha,
/// in memory of `gpa`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, max_pixels: u64) !Decoded {
    const f = load() orelse return error.Unsupported;
    var d: ?*Decoder = null;
    if (f.create(bytes.ptr, bytes.len, &d) != 0) return error.BadImage;
    const dec = d orelse return error.BadImage;
    defer f.delete(dec);
    const hdr = f.header(dec);
    const w = f.width(hdr);
    const h = f.height(hdr);
    if (w <= 0 or h <= 0 or w > 65535 or h > 65535) return error.BadImage;
    if (@as(u64, @intCast(w)) * @as(u64, @intCast(h)) > max_pixels) return error.BadImage;
    if (f.format(dec, rgba_8888) != 0) return error.BadImage;
    if (f.unpremul(dec, true) != 0) return error.BadImage;
    // A decoder that cannot convert keeps the space of the file.
    _ = f.dataspace(dec, dataspace_srgb);
    const wu: usize = @intCast(w);
    const hu: usize = @intCast(h);
    const row = wu * 4;
    if (f.stride(dec) > row) return error.BadImage;
    const pixels = try gpa.alloc(u8, row * hu);
    errdefer gpa.free(pixels);
    if (f.decode(dec, pixels.ptr, row, pixels.len) != 0) return error.BadImage;
    return .{ .width = @intCast(w), .height = @intCast(h), .pixels = pixels };
}
