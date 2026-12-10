//! The pixels of a frame of an engine that draws offscreen (ztk#1809):
//! the premultiplied BGRA of cairo (WebKitGTK) and of a Direct3D texture
//! (WebView2) to the straight RGBA of the image page.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// Premultiplied BGRA (ARGB32 in the byte order of a little endian host)
/// to straight RGBA. `dst` and `src` have the same length.
pub fn toRgba(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 4) {
        const a = src[i + 3];
        if (a == 255) {
            dst[i] = src[i + 2];
            dst[i + 1] = src[i + 1];
            dst[i + 2] = src[i];
            dst[i + 3] = 255;
        } else if (a == 0) {
            @memset(dst[i..][0..4], 0);
        } else {
            const k: u32 = a;
            dst[i] = @intCast(@min(255, (@as(u32, src[i + 2]) * 255 + k / 2) / k));
            dst[i + 1] = @intCast(@min(255, (@as(u32, src[i + 1]) * 255 + k / 2) / k));
            dst[i + 2] = @intCast(@min(255, (@as(u32, src[i]) * 255 + k / 2) / k));
            dst[i + 3] = a;
        }
    }
}

test "frame: premultiplied BGRA to straight RGBA" {
    var out: [12]u8 = undefined;
    toRgba(&out, &.{ 10, 20, 30, 255, 0, 0, 0, 0, 0, 0, 64, 128 });
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 0, 0, 0, 0, 128, 0, 0, 128 }, &out);
}
