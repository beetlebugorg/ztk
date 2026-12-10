//! The icon of an Android app from one PNG (`ztk bundle --icon` for an
//! APK): the files under `res/` and the resource table that names them.
//!
//! Two icons, as an app of Android Studio has:
//!
//! - The legacy icon, `mipmap/ic_launcher`, for Android 7 and before: the
//!   image at 48 dp in each density, from mdpi (48 pixels) to xxxhdpi
//!   (192 pixels).
//! - The adaptive icon of Android 8 and later: `mipmap-anydpi-v26/
//!   ic_launcher.xml`, a binary XML `<adaptive-icon>` with a white
//!   background (`@android:color/white`) and the foreground
//!   `mipmap/ic_launcher_foreground`. The foreground is a layer of 108 dp
//!   with the image at 72 dp in its middle: the launcher masks the layer
//!   to a circle or a rounded square of 72 dp, and moves it a little.
//!
//! The resource IDs come from `arsc.zig`: `ic_launcher` is 0x7f010000.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const arsc = @import("arsc.zig");
const axml = @import("axml.zig");
const zipw = @import("zipw.zig");
const png = @import("../base/png.zig");
const bundle = @import("../bundle.zig");
const Image = @import("../render/renderer.zig").Image;

pub const Icon = struct {
    files: []const zipw.Entry,
    arsc: []const u8,
    /// The resource ID of the icon, for `android:icon` of the manifest.
    id: u32,
};

/// The densities of Android, their names, and the size of 48 dp in each.
const densities = [_]struct { name: []const u8, dpi: u16, px: u32 }{
    .{ .name = "mdpi", .dpi = 160, .px = 48 },
    .{ .name = "hdpi", .dpi = 240, .px = 72 },
    .{ .name = "xhdpi", .dpi = 320, .px = 96 },
    .{ .name = "xxhdpi", .dpi = 480, .px = 144 },
    .{ .name = "xxxhdpi", .dpi = 640, .px = 192 },
};

/// `@android:color/white`.
const color_white: u32 = 0x0106000b;

/// The files and the table of the icon of the package `name`, from the
/// image `src`, a PNG or an SVG. The memory comes from `a`, an arena of
/// the caller.
pub fn make(a: std.mem.Allocator, name: []const u8, src: bundle.IconSource) !Icon {
    var files: std.ArrayList(zipw.Entry) = .empty;
    var legacy: std.ArrayList(arsc.Value) = .empty;
    var fore: std.ArrayList(arsc.Value) = .empty;
    for (densities) |d| {
        const cfg: arsc.Config = .{ .density = d.dpi, .sdk = 4 };
        const icon_path = try std.fmt.allocPrint(a, "res/mipmap-{s}-v4/ic_launcher.png", .{d.name});
        const icon_img = try src.at(a, d.px);
        try files.append(a, .{ .name = icon_path, .data = try png.encode(a, icon_img), .method = .store });
        try legacy.append(a, .{ .config = cfg, .file = icon_path });
        // The layer of 108 dp with the image at 72 dp in the middle.
        const layer = d.px * 108 / 48;
        const fg_path = try std.fmt.allocPrint(a, "res/mipmap-{s}-v4/ic_launcher_foreground.png", .{d.name});
        const fg_img = try center(a, try src.at(a, d.px * 72 / 48), layer);
        try files.append(a, .{ .name = fg_path, .data = try png.encode(a, fg_img), .method = .store });
        try fore.append(a, .{ .config = cfg, .file = fg_path });
    }
    const xml_path = "res/mipmap-anydpi-v26/ic_launcher.xml";
    const fg_id = arsc.id(0, 1);
    const xml = try axml.encode(a, .{ .name = "adaptive-icon", .children = &.{
        .{ .name = "background", .attrs = &.{.{ .name = "drawable", .value = .{ .ref = color_white } }} },
        .{ .name = "foreground", .attrs = &.{.{ .name = "drawable", .value = .{ .ref = fg_id } }} },
    } });
    try files.append(a, .{ .name = xml_path, .data = xml });
    try legacy.append(a, .{ .config = .{ .density = arsc.density_any, .sdk = 26 }, .file = xml_path });
    const table = try arsc.write(a, name, &.{.{ .name = "mipmap", .entries = &.{
        .{ .name = "ic_launcher", .values = legacy.items },
        .{ .name = "ic_launcher_foreground", .values = fore.items },
    } }});
    return .{ .files = files.items, .arsc = table, .id = arsc.id(0, 0) };
}

/// A clear square of `size` pixels with `img` in its middle.
fn center(a: std.mem.Allocator, img: Image, size: u32) !Image {
    const px = try a.alloc(u8, @as(usize, size) * size * 4);
    @memset(px, 0);
    const x0 = (size - img.width) / 2;
    const y0 = (size - img.height) / 2;
    var y: u32 = 0;
    while (y < img.height) : (y += 1) {
        const from = @as(usize, y) * img.width * 4;
        const to = (@as(usize, y0 + y) * size + x0) * 4;
        @memcpy(px[to..][0 .. img.width * 4], img.pixels[from..][0 .. img.width * 4]);
    }
    return .{ .width = size, .height = size, .pixels = px };
}

test "apkicon: the legacy icon, the layer, and the adaptive icon of each density" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const px = try a.alloc(u8, 64 * 64 * 4);
    @memset(px, 0xff);
    const ic = try make(a, "org.ztk.demo", .{ .raster = .{ .width = 64, .height = 64, .pixels = px } });
    try std.testing.expectEqual(@as(u32, 0x7f010000), ic.id);
    try std.testing.expectEqual(@as(usize, 11), ic.files.len);
    const fg = try png.decode(a, ic.files[9].data);
    try std.testing.expectEqual(@as(u32, 432), fg.width);
    // The corner of the layer is clear, and its middle has the image.
    try std.testing.expectEqual(@as(u8, 0), fg.pixels[3]);
    try std.testing.expectEqual(@as(u8, 0xff), fg.pixels[(216 * 432 + 216) * 4 + 3]);
    try std.testing.expectEqualStrings("res/mipmap-anydpi-v26/ic_launcher.xml", ic.files[10].name);
}
