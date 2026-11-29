//! The icon of an iOS app of `ztk bundle --icon`.
//!
//! iOS reads the icon of an app from an asset catalog: `Assets.car` in the
//! app, with the keys `CFBundleIcons` and `CFBundleIcons~ipad` in
//! `Info.plist`. Only `actool` of Xcode writes `Assets.car`, so this file
//! makes a small catalog in a folder next to the app, with one icon of
//! 1024 pixels (the one size that Xcode 14 and later need), runs `actool`
//! on it, and gives the keys of its partial `Info.plist`.
//!
//! The App Store refuses an icon with transparency, so `flatten` puts the
//! icon on white and keeps no alpha. A smaller source is scaled up to
//! 1024 pixels, with a note: the App Store wants 1024.
//!
//! `actool` is in `usr/bin` of the developer folder: `DEVELOPER_DIR`, else
//! the folder of `xcode-select -p`, else Xcode in /Applications. A path
//! of the command line tools has no `actool`.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;

const size = 1024;
const xcode_actool = "/Applications/Xcode.app/Contents/Developer/usr/bin/actool";

const contents_json =
    \\{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"ztk","version":1}}
;

/// Puts RGBA pixels on white and drops their alpha, in place.
pub fn flatten(pixels: []u8) void {
    var i: usize = 0;
    while (i + 3 < pixels.len) : (i += 4) {
        const alpha: u32 = pixels[i + 3];
        for (0..3) |c| {
            const v: u32 = pixels[i + c];
            pixels[i + c] = @intCast((v * alpha + 255 * (255 - alpha) + 127) / 255);
        }
        pixels[i + 3] = 255;
    }
}

/// The path of `actool`, or null with no Xcode.
fn actoolPath(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map) ?[]const u8 {
    const cwd = Io.Dir.cwd();
    if (env.get("DEVELOPER_DIR")) |dir| {
        const p = std.fs.path.join(a, &.{ dir, "usr/bin/actool" }) catch return null;
        if (cwd.access(io, p, .{})) |_| return p else |_| {}
    }
    if (std.process.run(a, io, .{ .argv = &.{ "xcode-select", "-p" } })) |r| {
        const dir = std.mem.trim(u8, r.stdout, " \n");
        const p = std.fs.path.join(a, &.{ dir, "usr/bin/actool" }) catch return null;
        if (cwd.access(io, p, .{})) |_| return p else |_| {}
    } else |_| {}
    if (cwd.access(io, xcode_actool, .{})) |_| return xcode_actool else |_| {}
    return null;
}

/// Writes `Assets.car` and the icon files into the app `app_path` from
/// the PNG of an opaque icon of 1024 pixels, and gives the keys of the
/// icons for `Info.plist`. Null after an error, which goes to `err`.
pub fn compile(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, err: *Io.Writer, icon_png: []const u8, app_path: []const u8, simulator: bool) !?[]const u8 {
    const actool = actoolPath(io, a, env) orelse {
        try err.print("ztk bundle: the icon of an iOS app needs actool of Xcode: install Xcode, or set DEVELOPER_DIR\n", .{});
        return null;
    };
    const cwd = Io.Dir.cwd();
    const work = try std.fmt.allocPrint(a, "{s}.icon", .{std.mem.trimEnd(u8, app_path, "/")});
    defer cwd.deleteTree(io, work) catch {};
    const set = try std.fs.path.join(a, &.{ work, "Assets.xcassets", "AppIcon.appiconset" });
    try cwd.createDirPath(io, set);
    var set_dir = try cwd.openDir(io, set, .{});
    defer set_dir.close(io);
    try set_dir.writeFile(io, .{ .sub_path = "icon.png", .data = icon_png });
    try set_dir.writeFile(io, .{ .sub_path = "Contents.json", .data = contents_json });
    const partial = try std.fs.path.join(a, &.{ work, "partial.plist" });
    const catalog = try std.fs.path.join(a, &.{ work, "Assets.xcassets" });
    const r = std.process.run(a, io, .{ .argv = &.{
        actool,                        "--compile",                                      app_path,
        "--platform",                  if (simulator) "iphonesimulator" else "iphoneos", "--minimum-deployment-target",
        "18.0",                        "--app-icon",                                     "AppIcon",
        "--output-partial-info-plist", partial,                                          "--target-device",
        "iphone",                      "--target-device",                                "ipad",
        "--output-format",             "human-readable-text",                            catalog,
    } }) catch |e| {
        try err.print("ztk bundle: actool: {s}\n", .{@errorName(e)});
        return null;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk bundle: actool failed: {s}{s}", .{ r.stdout, r.stderr });
        return null;
    }
    const text = cwd.readFileAlloc(io, partial, a, .limited(1 << 20)) catch |e| {
        try err.print("ztk bundle: actool wrote no partial Info.plist: {s}\n", .{@errorName(e)});
        return null;
    };
    return keys(text) orelse {
        try err.print("ztk bundle: the partial Info.plist of actool has no dictionary\n", .{});
        return null;
    };
}

/// The keys of the top dictionary of a plist in XML: the text between its
/// `<dict>` and its last `</dict>`.
pub fn keys(plist: []const u8) ?[]const u8 {
    const start = std.mem.indexOf(u8, plist, "<dict>") orelse return null;
    const end = std.mem.lastIndexOf(u8, plist, "</dict>") orelse return null;
    if (end < start + 6) return null;
    return plist[start + 6 .. end];
}

test "iosicon: flatten puts a transparent pixel on white" {
    var px = [_]u8{ 0, 0, 0, 0, 255, 0, 0, 255, 0, 0, 255, 128 };
    flatten(&px);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255, 255, 0, 0, 255, 127, 127, 255, 255 }, &px);
}

test "iosicon: keys gives the inside of the top dictionary" {
    const text = "<?xml?>\n<plist>\n<dict>\n\t<key>CFBundleIcons</key>\n\t<dict><key>A</key></dict>\n</dict>\n</plist>\n";
    try std.testing.expectEqualStrings("\n\t<key>CFBundleIcons</key>\n\t<dict><key>A</key></dict>\n", keys(text).?);
}
