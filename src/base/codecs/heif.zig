//! HEIF images (HEIC, the photos of an iPhone) through the decoder of
//! the system (`imagefile.zig`):
//!
//!   macOS, iOS   ImageIO (heif_apple.zig)
//!   Android      AImageDecoder of Android 11 and later (heif_android.zig)
//!   others       none: error.Unsupported
//!
//! A HEIF file starts with a box `ftyp` (ISO/IEC 14496-12): a 32-bit
//! size, the type `ftyp`, the major brand, a minor version, and a list
//! of compatible brands. A file is HEIF when the major brand or one of
//! the compatible brands is a brand of HEIF or HEIC: `heic`, `heix`,
//! `heim`, `heis`, `hevc`, `hevx`, `hevm`, `hevs`, `mif1`, or `msf1`.
//! An AVIF file has `mif1` too, so a major brand `avif` or `avis` makes
//! a file not HEIF: ztk reads no AVIF yet.
//!
//! ztk has no HEVC decoder of its own: HEVC has patents, and the free
//! decoders have the license LGPL. The decoder of the system has its
//! own license for HEVC. Each decoder gives 8-bit RGBA with straight
//! alpha in sRGB, with the rotation and the mirror of the file applied.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");

pub const Decoded = struct { width: u32, height: u32, pixels: []u8 };

const brands = [_]*const [4]u8{ "heic", "heix", "heim", "heis", "hevc", "hevx", "hevm", "hevs", "mif1", "msf1" };

fn isBrand(b: *const [4]u8) bool {
    for (brands) |x| if (std.mem.eql(u8, x, b)) return true;
    return false;
}

/// True when `bytes` start with a box `ftyp` with a brand of HEIF.
pub fn isHeif(bytes: []const u8) bool {
    if (bytes.len < 16 or !std.mem.eql(u8, bytes[4..8], "ftyp")) return false;
    const size = std.mem.readInt(u32, bytes[0..4], .big);
    if (size < 16 or size > bytes.len or size % 4 != 0) return false;
    if (std.mem.eql(u8, bytes[8..12], "avif") or std.mem.eql(u8, bytes[8..12], "avis")) return false;
    if (isBrand(bytes[8..12])) return true;
    var i: usize = 16;
    while (i + 4 <= size) : (i += 4) if (isBrand(bytes[i..][0..4])) return true;
    return false;
}

const apple = builtin.os.tag == .macos or builtin.os.tag == .ios;
const android = builtin.abi.isAndroid();

/// The system has a decoder of HEIF for ztk.
pub const system = apple or android;

const impl = if (apple) @import("heif_apple.zig") else if (android) @import("heif_android.zig") else struct {};

/// Decodes the HEIF file in `bytes` into RGBA in memory of `gpa`, with
/// at most `max_pixels` pixels.
pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, max_pixels: u64) !Decoded {
    if (comptime !system) return error.Unsupported;
    const d = try impl.decode(gpa, bytes, max_pixels);
    return .{ .width = d.width, .height = d.height, .pixels = d.pixels };
}

test "heif: the brands of the box ftyp" {
    // An iPhone photo: major brand heic, compatible mif1 heic.
    const iphone = "\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic";
    try std.testing.expect(isHeif(iphone));
    // Major brand mif1 with heic compatible.
    try std.testing.expect(isHeif("\x00\x00\x00\x18ftypmif1\x00\x00\x00\x00heicmiaf"));
    // AVIF, an MP4 video, and a box size past the end.
    try std.testing.expect(!isHeif("\x00\x00\x00\x1cftypavif\x00\x00\x00\x00avifmif1miaf"));
    try std.testing.expect(!isHeif("\x00\x00\x00\x18ftypisom\x00\x00\x02\x00isomiso2"));
    try std.testing.expect(!isHeif("\x00\x00\x01\x00ftypheic\x00\x00\x00\x00mif1heic"));
    try std.testing.expect(!isHeif("\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR"));
}
