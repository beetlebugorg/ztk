//! The decode of a HEIF image (HEIC) on Windows with the Windows Imaging
//! Component (WIC), the decoder of the system (`base/codecs/heif.zig`).
//!
//! WIC reads HEIC when the extensions "HEIF Image Extensions" and "HEVC
//! Video Extensions" of the Microsoft Store are on the computer. With
//! no decoder for the file, the decode is `error.Unsupported`.
//!
//! The steps, each a COM call by its slot (`com.zig`): the factory of
//! WIC, a stream of WIC on the bytes in memory, the decoder of the
//! stream, and its first frame. The size of the frame comes before any
//! decode, so an image of more pixels than the limit is an error with
//! no pixel memory. The orientation of the frame
//! (`System.Photo.Orientation`, 1 to 8 as in EXIF) goes to a flip and
//! rotate step, and a format converter gives 32-bit RGBA with straight
//! alpha (`GUID_WICPixelFormat32bppRGBA`).
//!
//! COM starts on the thread with `CoInitializeEx` and stops after the
//! decode, unless the thread had it in another mode already
//! (`RPC_E_CHANGED_MODE`): WIC works in both modes.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const com = @import("com.zig");
const GUID = com.GUID;
const HRESULT = com.HRESULT;

pub const Decoded = struct { width: u32, height: u32, pixels: []u8 };

extern "ole32" fn CoInitializeEx(reserved: ?*anyopaque, flags: u32) callconv(.winapi) HRESULT;
extern "ole32" fn CoUninitialize() callconv(.winapi) void;
extern "ole32" fn CoCreateInstance(clsid: *const GUID, outer: ?*anyopaque, ctx: u32, iid: *const GUID, out: *?*anyopaque) callconv(.winapi) HRESULT;

const clsid_factory = GUID.parse("cacaf262-9370-4615-a13b-9f5539da4c0a");
const iid_factory = GUID.parse("ec5ec8a9-c395-4314-9c77-54d7a935ff70");
const format_rgba = GUID.parse("f5c7ad2d-6a8d-43dd-a7a8-a29935261ae9");

const clsctx_inproc_server: u32 = 1;
const rpc_e_changed_mode: HRESULT = @bitCast(@as(u32, 0x80010106));
/// `WINCODEC_ERR_COMPONENTNOTFOUND`: no decoder for the file.
const vt_ui2: u16 = 18;

// The slots of the methods, after the 3 of IUnknown.
const factory_create_decoder_from_stream = 4;
const factory_create_format_converter = 10;
const factory_create_bitmap_flip_rotator = 13;
const factory_create_stream = 14;
const stream_initialize_from_memory = 16;
const decoder_get_frame = 13;
const source_get_size = 3;
const source_copy_pixels = 7;
const frame_get_metadata_query_reader = 8;
const query_get_metadata_by_name = 5;
const converter_initialize = 8;
const flip_rotator_initialize = 8;

/// A PROPVARIANT of 24 bytes, the size on 64-bit Windows; 32-bit
/// Windows uses the first 16.
const PropVariant = extern struct { vt: u16, r: [3]u16 = .{ 0, 0, 0 }, val: u64 = 0, more: u64 = 0 };

/// The flip and rotate step of `WICBitmapTransformOptions` for an
/// orientation of EXIF: 0 for 1 or a value out of range.
pub fn transformOf(orientation: u16) u32 {
    const rotate90: u32 = 1;
    const rotate180: u32 = 2;
    const rotate270: u32 = 3;
    const flip_h: u32 = 8;
    const flip_v: u32 = 0x10;
    return switch (orientation) {
        2 => flip_h,
        3 => rotate180,
        4 => flip_v,
        5 => rotate90 | flip_h,
        6 => rotate90,
        7 => rotate270 | flip_h,
        8 => rotate270,
        else => 0,
    };
}

fn orientationOf(frame: *anyopaque) u16 {
    var q: ?*anyopaque = null;
    if (com.call(HRESULT, frame, frame_get_metadata_query_reader, .{&q}) < 0) return 1;
    const reader = q orelse return 1;
    defer com.release(reader);
    var v: PropVariant = .{ .vt = 0 };
    const name = std.unicode.utf8ToUtf16LeStringLiteral("System.Photo.Orientation");
    if (com.call(HRESULT, reader, query_get_metadata_by_name, .{ name.ptr, &v }) < 0) return 1;
    if (v.vt != vt_ui2) return 1;
    return @truncate(v.val);
}

/// Decodes the HEIF file in `bytes` into 8-bit RGBA with straight alpha,
/// in memory of `gpa`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, max_pixels: u64) !Decoded {
    const init = CoInitializeEx(null, 0x2);
    if (init < 0 and init != rpc_e_changed_mode) return error.Unsupported;
    defer if (init >= 0) CoUninitialize();

    var f: ?*anyopaque = null;
    if (CoCreateInstance(&clsid_factory, null, clsctx_inproc_server, &iid_factory, &f) < 0) return error.Unsupported;
    const factory = f orelse return error.Unsupported;
    defer com.release(factory);

    var s: ?*anyopaque = null;
    if (com.call(HRESULT, factory, factory_create_stream, .{&s}) < 0) return error.OutOfMemory;
    const stream = s orelse return error.OutOfMemory;
    defer com.release(stream);
    if (bytes.len > std.math.maxInt(u32)) return error.BadImage;
    if (com.call(HRESULT, stream, stream_initialize_from_memory, .{ bytes.ptr, @as(u32, @intCast(bytes.len)) }) < 0) return error.BadImage;

    var d: ?*anyopaque = null;
    // WICDecodeMetadataCacheOnDemand.
    const hr = com.call(HRESULT, factory, factory_create_decoder_from_stream, .{ stream, @as(?*const GUID, null), @as(u32, 0), &d });
    // The caller checked the box ftyp of HEIF. A system with no decoder of
    // HEIF gives WINCODEC_ERR_COMPONENTNOTFOUND here, and the Windows
    // Server of CI gave another error. Each failure here means that the
    // system has no decoder for the file.
    if (hr < 0) return error.Unsupported;
    const dec = d orelse return error.BadImage;
    defer com.release(dec);

    var fr: ?*anyopaque = null;
    if (com.call(HRESULT, dec, decoder_get_frame, .{ @as(u32, 0), &fr }) < 0) return error.BadImage;
    const frame = fr orelse return error.BadImage;
    defer com.release(frame);
    var w0: u32 = 0;
    var h0: u32 = 0;
    if (com.call(HRESULT, frame, source_get_size, .{ &w0, &h0 }) < 0) return error.BadImage;
    if (w0 == 0 or h0 == 0 or w0 > 65535 or h0 > 65535) return error.BadImage;
    if (@as(u64, w0) * h0 > max_pixels) return error.BadImage;

    // The source of the converter: the frame, or the frame turned.
    var src: *anyopaque = frame;
    var rot: ?*anyopaque = null;
    defer if (rot) |r| com.release(r);
    const t = transformOf(orientationOf(frame));
    if (t != 0) {
        if (com.call(HRESULT, factory, factory_create_bitmap_flip_rotator, .{&rot}) < 0) return error.BadImage;
        const r = rot orelse return error.BadImage;
        if (com.call(HRESULT, r, flip_rotator_initialize, .{ frame, t }) < 0) return error.BadImage;
        src = r;
    }

    var c: ?*anyopaque = null;
    if (com.call(HRESULT, factory, factory_create_format_converter, .{&c}) < 0) return error.BadImage;
    const conv = c orelse return error.BadImage;
    defer com.release(conv);
    // WICBitmapDitherTypeNone, no palette, WICBitmapPaletteTypeCustom.
    if (com.call(HRESULT, conv, converter_initialize, .{ src, &format_rgba, @as(u32, 0), @as(?*anyopaque, null), @as(f64, 0), @as(u32, 0) }) < 0) return error.BadImage;
    var w: u32 = 0;
    var h: u32 = 0;
    if (com.call(HRESULT, conv, source_get_size, .{ &w, &h }) < 0) return error.BadImage;
    if (@as(u64, w) * h != @as(u64, w0) * h0) return error.BadImage;
    const stride = w * 4;
    const pixels = try gpa.alloc(u8, @as(usize, stride) * h);
    errdefer gpa.free(pixels);
    if (com.call(HRESULT, conv, source_copy_pixels, .{ @as(?*const anyopaque, null), stride, @as(u32, @intCast(pixels.len)), pixels.ptr }) < 0) return error.BadImage;
    return .{ .width = w, .height = h, .pixels = pixels };
}

test "wic: the flip and rotate step of each orientation" {
    try std.testing.expectEqual(@as(u32, 0), transformOf(1));
    try std.testing.expectEqual(@as(u32, 1), transformOf(6));
    try std.testing.expectEqual(@as(u32, 3), transformOf(8));
    try std.testing.expectEqual(@as(u32, 2), transformOf(3));
    try std.testing.expectEqual(@as(u32, 9), transformOf(5));
    try std.testing.expectEqual(@as(u32, 0), transformOf(9));
}
