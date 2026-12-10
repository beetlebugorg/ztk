//! The decode of a HEIF image (HEIC) on macOS and iOS with ImageIO, the
//! decoder of the system (`heif.zig`).
//!
//! The image source reads the bytes of the file (`CFData`). Its
//! properties give the width and the height before any decode, so an
//! image of more pixels than the limit is an error with no pixel memory.
//! `CGImageSourceCreateThumbnailAtIndex` with a maximum of the longer
//! side gives the whole image with the transforms of the file applied
//! (the rotation and the mirror of HEIF, `irot` and `imir`), as a photo
//! app shows it. A bitmap context of 8-bit sRGB with the alpha last
//! draws it, so a photo in Display P3 comes out in sRGB. The context
//! gives premultiplied alpha, and the copy divides it out, because a
//! photo of Tk has straight alpha.
//!
//! On iOS the HEVC decoder of the system writes the line "unrecognised
//! property key" to stderr at the first decode of a process, with any
//! call of ImageIO that decodes the pixels; ztk cannot turn it off.
//!
//! The functions of CoreFoundation, ImageIO, and CoreGraphics are C
//! functions, declared here with opaque pointers, so the build needs no
//! header of the SDK. On macOS the link goes through the stubs of
//! `src/sys/macos-stubs`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const CFTypeRef = *const anyopaque;
const CFDataRef = *const opaque {};
const CFDictionaryRef = *const opaque {};
const CFStringRef = *const opaque {};
const CFNumberRef = *const opaque {};
const CGImageSourceRef = *opaque {};
const CGImageRef = *opaque {};
const CGContextRef = *opaque {};
const CGColorSpaceRef = *opaque {};
const CGRect = extern struct { x: f64, y: f64, w: f64, h: f64 };

/// `kCFNumberSInt64Type`.
const cf_number_i64: c_long = 4;
/// `kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big`: R, G, B,
/// A in this order in memory.
const rgba_premultiplied: u32 = 1 | (4 << 12);

const CFDictionaryKeyCallBacks = extern struct { v: c_long, f: [5]?*const anyopaque };
const CFDictionaryValueCallBacks = extern struct { v: c_long, f: [4]?*const anyopaque };

extern fn CFDataCreate(alloc: ?*const anyopaque, bytes: [*]const u8, len: c_long) ?CFDataRef;
extern fn CFRelease(cf: CFTypeRef) void;
extern fn CFDictionaryCreate(alloc: ?*const anyopaque, keys: [*]const ?*const anyopaque, values: [*]const ?*const anyopaque, n: c_long, kcb: *const CFDictionaryKeyCallBacks, vcb: *const CFDictionaryValueCallBacks) ?CFDictionaryRef;
extern fn CFDictionaryGetValue(d: CFDictionaryRef, key: ?*const anyopaque) ?*const anyopaque;
extern fn CFNumberCreate(alloc: ?*const anyopaque, t: c_long, value: *const anyopaque) ?CFNumberRef;
extern fn CFNumberGetValue(n: CFNumberRef, t: c_long, value: *anyopaque) bool;
extern const kCFBooleanTrue: CFTypeRef;
extern const kCFTypeDictionaryKeyCallBacks: CFDictionaryKeyCallBacks;
extern const kCFTypeDictionaryValueCallBacks: CFDictionaryValueCallBacks;

extern fn CGImageSourceCreateWithData(data: CFDataRef, options: ?CFDictionaryRef) ?CGImageSourceRef;
extern fn CGImageSourceCopyPropertiesAtIndex(src: CGImageSourceRef, index: usize, options: ?CFDictionaryRef) ?CFDictionaryRef;
extern fn CGImageSourceCreateThumbnailAtIndex(src: CGImageSourceRef, index: usize, options: ?CFDictionaryRef) ?CGImageRef;
extern const kCGImagePropertyPixelWidth: CFStringRef;
extern const kCGImagePropertyPixelHeight: CFStringRef;
extern const kCGImageSourceCreateThumbnailFromImageAlways: CFStringRef;
extern const kCGImageSourceCreateThumbnailWithTransform: CFStringRef;
extern const kCGImageSourceThumbnailMaxPixelSize: CFStringRef;

extern fn CGImageGetWidth(img: CGImageRef) usize;
extern fn CGImageGetHeight(img: CGImageRef) usize;
extern fn CGImageRelease(img: CGImageRef) void;
extern fn CGColorSpaceCreateWithName(name: CFStringRef) ?CGColorSpaceRef;
extern fn CGColorSpaceRelease(cs: CGColorSpaceRef) void;
extern const kCGColorSpaceSRGB: CFStringRef;
extern fn CGBitmapContextCreate(data: ?*anyopaque, w: usize, h: usize, bits: usize, row: usize, cs: CGColorSpaceRef, info: u32) ?CGContextRef;
extern fn CGContextDrawImage(ctx: CGContextRef, rect: CGRect, img: CGImageRef) void;
extern fn CGContextRelease(ctx: CGContextRef) void;

pub const Decoded = struct { width: u32, height: u32, pixels: []u8 };

fn number(props: CFDictionaryRef, key: CFStringRef) ?i64 {
    const v = CFDictionaryGetValue(props, key) orelse return null;
    var out: i64 = 0;
    if (!CFNumberGetValue(@ptrCast(v), cf_number_i64, &out)) return null;
    return out;
}

/// Decodes the HEIF file in `bytes` into 8-bit RGBA with straight alpha,
/// in memory of `gpa`.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, max_pixels: u64) !Decoded {
    const data = CFDataCreate(null, bytes.ptr, @intCast(bytes.len)) orelse return error.OutOfMemory;
    defer CFRelease(data);
    const src = CGImageSourceCreateWithData(data, null) orelse return error.BadImage;
    defer CFRelease(src);
    const props = CGImageSourceCopyPropertiesAtIndex(src, 0, null) orelse return error.BadImage;
    const pw = number(props, kCGImagePropertyPixelWidth);
    const ph = number(props, kCGImagePropertyPixelHeight);
    CFRelease(props);
    const w0 = pw orelse return error.BadImage;
    const h0 = ph orelse return error.BadImage;
    if (w0 <= 0 or h0 <= 0 or w0 > 65535 or h0 > 65535) return error.BadImage;
    if (@as(u64, @intCast(w0)) * @as(u64, @intCast(h0)) > max_pixels) return error.BadImage;

    const side: i64 = @max(w0, h0);
    const side_num = CFNumberCreate(null, cf_number_i64, &side) orelse return error.OutOfMemory;
    defer CFRelease(side_num);
    const keys = [_]?*const anyopaque{ kCGImageSourceCreateThumbnailFromImageAlways, kCGImageSourceCreateThumbnailWithTransform, kCGImageSourceThumbnailMaxPixelSize };
    const values = [_]?*const anyopaque{ kCFBooleanTrue, kCFBooleanTrue, side_num };
    const opts = CFDictionaryCreate(null, &keys, &values, keys.len, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) orelse return error.OutOfMemory;
    defer CFRelease(opts);
    const img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) orelse return error.BadImage;
    defer CGImageRelease(img);

    // The transform can swap the sides; the count of pixels stays.
    const w = CGImageGetWidth(img);
    const h = CGImageGetHeight(img);
    if (w == 0 or h == 0 or @as(u64, w) * h > max_pixels) return error.BadImage;
    const pixels = try gpa.alloc(u8, w * h * 4);
    errdefer gpa.free(pixels);
    @memset(pixels, 0);
    const cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB) orelse return error.BadImage;
    defer CGColorSpaceRelease(cs);
    const ctx = CGBitmapContextCreate(pixels.ptr, w, h, 8, w * 4, cs, rgba_premultiplied) orelse return error.BadImage;
    CGContextDrawImage(ctx, .{ .x = 0, .y = 0, .w = @floatFromInt(w), .h = @floatFromInt(h) }, img);
    CGContextRelease(ctx);
    unpremultiply(pixels);
    return .{ .width = @intCast(w), .height = @intCast(h), .pixels = pixels };
}

/// Divides the alpha out of premultiplied RGBA, in place.
pub fn unpremultiply(px: []u8) void {
    var i: usize = 0;
    while (i + 4 <= px.len) : (i += 4) {
        const a: u32 = px[i + 3];
        if (a == 255 or a == 0) continue;
        for (0..3) |k| px[i + k] = @intCast(@min(255, (@as(u32, px[i + k]) * 255 + a / 2) / a));
    }
}

test "heif_apple: unpremultiply" {
    var px = [_]u8{ 64, 32, 0, 128, 10, 20, 30, 255, 0, 0, 0, 0 };
    unpremultiply(&px);
    try std.testing.expectEqualSlices(u8, &.{ 128, 64, 0, 128, 10, 20, 30, 255, 0, 0, 0, 0 }, &px);
}
