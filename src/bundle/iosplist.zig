//! The `Info.plist` and the privacy manifest of an iOS app of
//! `ztk bundle`.
//!
//! `info` writes the keys of the program: the name, the identifier, the
//! version, the platform of the device or of the simulator, the iPhone
//! and the iPad, the four orientations, full screen on an iPad, and an
//! empty launch screen of the background color. Then come the keys of the
//! icon (`iosicon.zig`) and the keys of `--ios-plist`, such as the usage
//! text of a permission. `checkExtra` refuses a key of `--ios-plist` that
//! `info` writes, because a plist with a key two times is invalid.
//!
//! Each iOS app has a privacy manifest, `PrivacyInfo.xcprivacy`, which the
//! App Store needs. `privacy_manifest` declares the one API of the list of
//! Apple with a required reason that the runtime calls: `fstat` and
//! `fstatat` (file timestamps), for the file commands of ztcl in the
//! container of the app (reason C617.1). It declares no tracking and no
//! collected data. An app that collects data, or reads the files that the
//! user picks, gives its own manifest with `--ios-privacy`.
//!
//! With `microphone` (the capability `mic`), `info` writes
//! `NSMicrophoneUsageDescription` with a plain text, unless `--ios-plist`
//! gives the key with the text of the app: iOS ends an app that uses the
//! microphone with no such key.
//!
//! With `bonjour` (`--bonjour TYPE`, ztcl#2183), `info` writes
//! `NSBonjourServices` with the DNS-SD types that the app browses, and
//! `NSLocalNetworkUsageDescription` with a plain text, unless
//! `--ios-plist` gives either key: iOS refuses a browse of a type that
//! the list does not have.
//!
//! With `background_audio`, `info` writes `UIBackgroundModes` `audio`, so
//! iOS keeps the sound of the app in the background (ztcl#1141). App
//! Review rejects the key for an app that plays no sound there, so
//! `ztk bundle` writes it only when the project asks.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const plist = @import("plist.zig");

/// The facts of the app for `info`.
pub const Info = struct {
    name: []const u8,
    id: []const u8,
    version: []const u8 = "1.0",
    /// `UIBackgroundModes` `audio`: the sound goes on in the background.
    background_audio: bool = false,
    /// `NSMicrophoneUsageDescription`, for the capability `mic`.
    microphone: bool = false,
    /// The DNS-SD types of `--bonjour`, for `NSBonjourServices`.
    bonjour: []const []const u8 = &.{},
};

/// The text of the prompt for the local network, when `--ios-plist`
/// gives none.
pub const local_network_text = "The app finds devices and servers on the local network.";

/// The text of the prompt for the microphone, when `--ios-plist` gives
/// none: iOS and macOS show it under the question of the system.
pub const mic_text = "The app listens to the microphone.";

/// The keys that `info` writes. A key of the icon comes from `actool`.
const own_keys = [_][]const u8{
    "CFBundleName",        "CFBundleDisplayName",        "CFBundleIdentifier",               "CFBundleExecutable",
    "CFBundlePackageType", "CFBundleShortVersionString", "CFBundleVersion",                  "CFBundleInfoDictionaryVersion",
    "MinimumOSVersion",    "CFBundleSupportedPlatforms", "LSRequiresIPhoneOS",               "UIDeviceFamily",
    "UILaunchScreen",      "UIRequiresFullScreen",       "UISupportedInterfaceOrientations", "UIApplicationSceneManifest",
    "CFBundleIcons",       "CFBundleIcons~ipad",
};

/// The privacy manifest of an app with no manifest of its own.
pub const privacy_manifest =
    \\<?xml version="1.0" encoding="UTF-8"?>
    \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    \\<plist version="1.0">
    \\<dict>
    \\    <key>NSPrivacyTracking</key>
    \\    <false/>
    \\    <key>NSPrivacyTrackingDomains</key>
    \\    <array/>
    \\    <key>NSPrivacyCollectedDataTypes</key>
    \\    <array/>
    \\    <key>NSPrivacyAccessedAPITypes</key>
    \\    <array>
    \\        <dict>
    \\            <key>NSPrivacyAccessedAPIType</key>
    \\            <string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
    \\            <key>NSPrivacyAccessedAPITypeReasons</key>
    \\            <array>
    \\                <string>C617.1</string>
    \\            </array>
    \\        </dict>
    \\    </array>
    \\</dict>
    \\</plist>
    \\
;

/// The first key of `extra` (the inside of a dictionary) that `info`
/// writes, or null.
pub fn checkExtra(extra: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    _ = plist.topKeys(extra, &found, struct {
        fn f(out: *?[]const u8, name: []const u8) bool {
            for (own_keys) |k| if (std.mem.eql(u8, k, name)) {
                out.* = name;
                return false;
            };
            return true;
        }
    }.f);
    return found;
}

/// True when the inside of a dictionary has the key `name` at its top level.
fn hasKey(inside: []const u8, name: []const u8) bool {
    const Ctx = struct { name: []const u8, found: bool = false };
    var c: Ctx = .{ .name = name };
    _ = plist.topKeys(inside, &c, struct {
        fn f(x: *Ctx, k: []const u8) bool {
            if (std.mem.eql(u8, k, x.name)) x.found = true;
            return !x.found;
        }
    }.f);
    return c.found;
}

/// The Info.plist of an iOS app. `icon_keys` are the keys of the icon of
/// `actool`, and `extra` the keys of `--ios-plist`; each one can be empty.
pub fn info(gpa: std.mem.Allocator, o: Info, simulator: bool, icon_keys: []const u8, extra: []const u8) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        \\<plist version="1.0">
        \\<dict>
        \\
    );
    try plist.key(w, "CFBundleName", o.name);
    try plist.key(w, "CFBundleDisplayName", o.name);
    try plist.key(w, "CFBundleIdentifier", o.id);
    try plist.key(w, "CFBundleExecutable", o.name);
    try plist.key(w, "CFBundlePackageType", "APPL");
    try plist.key(w, "CFBundleShortVersionString", o.version);
    try plist.key(w, "CFBundleVersion", o.version);
    try plist.key(w, "CFBundleInfoDictionaryVersion", "6.0");
    // The language of the app; iOS warns at the start of an app with no
    // such key. A key of --ios-plist replaces it.
    if (!hasKey(extra, "CFBundleDevelopmentRegion")) try plist.key(w, "CFBundleDevelopmentRegion", "en");
    try plist.key(w, "MinimumOSVersion", "18.0");
    try w.print("\t<key>CFBundleSupportedPlatforms</key>\n\t<array><string>{s}</string></array>\n", .{if (simulator) "iPhoneSimulator" else "iPhoneOS"});
    try w.writeAll(icon_keys);
    try w.writeAll(extra);
    if (o.microphone and !hasKey(extra, "NSMicrophoneUsageDescription")) try plist.key(w, "NSMicrophoneUsageDescription", mic_text);
    if (o.bonjour.len > 0) {
        if (!hasKey(extra, "NSBonjourServices")) {
            try w.writeAll("\t<key>NSBonjourServices</key>\n\t<array>");
            for (o.bonjour) |t| try w.print("<string>{s}</string>", .{t});
            try w.writeAll("</array>\n");
        }
        if (!hasKey(extra, "NSLocalNetworkUsageDescription")) try plist.key(w, "NSLocalNetworkUsageDescription", local_network_text);
    }
    if (o.background_audio) try w.writeAll("\t<key>UIBackgroundModes</key>\n\t<array><string>audio</string></array>\n");
    try w.writeAll(
        \\    <key>LSRequiresIPhoneOS</key>
        \\    <true/>
        \\    <key>UIDeviceFamily</key>
        \\    <array><integer>1</integer><integer>2</integer></array>
        \\    <key>UILaunchScreen</key>
        \\    <dict/>
        \\    <key>UIRequiresFullScreen</key>
        \\    <true/>
        \\    <key>UISupportedInterfaceOrientations</key>
        \\    <array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
        \\    <key>UIApplicationSceneManifest</key>
        \\    <dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
        \\</dict>
        \\</plist>
        \\
    );
    return out.toOwnedSlice();
}

test "iosplist: the Info.plist names the program, the platform, and the orientations" {
    const tt = std.testing;
    const text = try info(tt.allocator, .{ .name = "Snake", .id = "org.ztk.snake" }, true, "", "");
    defer tt.allocator.free(text);
    try tt.expect(std.mem.indexOf(u8, text, "<key>CFBundleExecutable</key>\n\t<string>Snake</string>") != null);
    try tt.expect(std.mem.indexOf(u8, text, "<string>iPhoneSimulator</string>") != null);
    const dev = try info(tt.allocator, .{ .name = "Snake", .id = "org.ztk.snake" }, false, "", "");
    defer tt.allocator.free(dev);
    try tt.expect(std.mem.indexOf(u8, dev, "<string>iPhoneOS</string>") != null);
}

test "iosplist: the Info.plist has the keys of the icon and of --ios-plist" {
    const tt = std.testing;
    const icon = "\n\t<key>CFBundleIcons</key>\n\t<dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconName</key><string>AppIcon</string></dict></dict>\n";
    const extra = "\n\t<key>NSCameraUsageDescription</key>\n\t<string>Scan a code.</string>\n";
    const text = try info(tt.allocator, .{ .name = "Snake", .id = "org.ztk.snake" }, false, icon, extra);
    defer tt.allocator.free(text);
    try tt.expect(std.mem.indexOf(u8, text, "<key>CFBundleIconName</key><string>AppIcon</string>") != null);
    try tt.expect(std.mem.indexOf(u8, text, "<key>NSCameraUsageDescription</key>") != null);
    try tt.expect(std.mem.endsWith(u8, text, "</dict>\n</plist>\n"));
}

test "iosplist: checkExtra finds a key of ztk bundle" {
    try std.testing.expectEqual(@as(?[]const u8, null), checkExtra("<key>NSCameraUsageDescription</key><string>x</string>"));
    try std.testing.expectEqualStrings("MinimumOSVersion", checkExtra("<key>NSCameraUsageDescription</key><string>x</string><key>MinimumOSVersion</key><string>17.0</string>").?);
    // A key of a nested dictionary is no key of the Info.plist.
    try std.testing.expectEqual(@as(?[]const u8, null), checkExtra("<key>CFBundleURLTypes</key><array><dict><key>CFBundleName</key><string>x</string></dict></array>"));
}

test "iosplist: the development region is en, or the one of --ios-plist" {
    const tt = std.testing;
    const plain = try info(tt.allocator, .{ .name = "Snake", .id = "org.ztk.snake" }, true, "", "");
    defer tt.allocator.free(plain);
    try tt.expect(std.mem.indexOf(u8, plain, "<key>CFBundleDevelopmentRegion</key>\n\t<string>en</string>") != null);
    const extra = "<key>CFBundleDevelopmentRegion</key><string>fr</string>";
    const fr = try info(tt.allocator, .{ .name = "Snake", .id = "org.ztk.snake" }, true, "", extra);
    defer tt.allocator.free(fr);
    try tt.expectEqual(@as(usize, 1), std.mem.count(u8, fr, "CFBundleDevelopmentRegion"));
}

test "iosplist: background_audio writes UIBackgroundModes audio, and only then" {
    const tt = std.testing;
    const with = try info(tt.allocator, .{ .name = "Drum", .id = "org.ztk.drum", .background_audio = true }, false, "", "");
    defer tt.allocator.free(with);
    try tt.expect(std.mem.indexOf(u8, with, "<key>UIBackgroundModes</key>\n\t<array><string>audio</string></array>") != null);
    const without = try info(tt.allocator, .{ .name = "Drum", .id = "org.ztk.drum" }, false, "", "");
    defer tt.allocator.free(without);
    try tt.expect(std.mem.indexOf(u8, without, "UIBackgroundModes") == null);
}

test "iosplist: the capability mic writes the text of the microphone once" {
    const tt = std.testing;
    const text = try info(tt.allocator, .{ .name = "Tuner", .id = "org.ztk.tuner", .microphone = true }, true, "", "");
    defer tt.allocator.free(text);
    try tt.expect(std.mem.indexOf(u8, text, "<key>NSMicrophoneUsageDescription</key>\n\t<string>" ++ mic_text) != null);
    // A text of --ios-plist stays, and the key is there one time.
    const own = try info(tt.allocator, .{ .name = "Tuner", .id = "org.ztk.tuner", .microphone = true }, true, "", "\t<key>NSMicrophoneUsageDescription</key>\n\t<string>Tune the strings.</string>\n");
    defer tt.allocator.free(own);
    try tt.expectEqual(@as(usize, 1), std.mem.count(u8, own, "NSMicrophoneUsageDescription"));
    try tt.expect(std.mem.indexOf(u8, own, "Tune the strings.") != null);
}

test "iosplist: --bonjour writes the types and the text of the local network" {
    const tt = std.testing;
    const text = try info(tt.allocator, .{ .name = "Pocket", .id = "org.ztk.pocket", .bonjour = &.{ "_stemstudio._tcp", "_http._tcp" } }, true, "", "");
    defer tt.allocator.free(text);
    try tt.expect(std.mem.indexOf(u8, text, "<key>NSBonjourServices</key>\n\t<array><string>_stemstudio._tcp</string><string>_http._tcp</string></array>") != null);
    try tt.expect(std.mem.indexOf(u8, text, local_network_text) != null);
    const own = try info(tt.allocator, .{ .name = "Pocket", .id = "org.ztk.pocket", .bonjour = &.{"_http._tcp"} }, true, "", "\t<key>NSLocalNetworkUsageDescription</key>\n\t<string>Finds the studio.</string>\n");
    defer tt.allocator.free(own);
    try tt.expectEqual(@as(usize, 1), std.mem.count(u8, own, "NSLocalNetworkUsageDescription"));
    const none = try info(tt.allocator, .{ .name = "Pocket", .id = "org.ztk.pocket" }, true, "", "");
    defer tt.allocator.free(none);
    try tt.expect(std.mem.indexOf(u8, none, "NSBonjourServices") == null);
}
