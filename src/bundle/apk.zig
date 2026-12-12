//! An Android app for `ztk bundle -o Name.apk` (ztk#438). The APK is a
//! zip with these entries, in this order:
//!
//!   AndroidManifest.xml        binary XML (`axml.zig`)
//!   lib/ABI/libNAME.so         the native library, stored, 16 KiB aligned
//!   classes.dex                the listener classes of `dexztk.zig`
//!   assets/ztk.conf            the main script and the capabilities
//!   assets/app/...             the scripts and the files of the app
//!
//! and a v2 signature (`apksign.zig`). The activity is the
//! `android.app.NativeActivity` of the system. Its meta-data
//! `android.app.lib_name` names the library, which exports
//! `ANativeActivity_onCreate`. The library is stored, so the system maps
//! it from the APK with no copy (`extractNativeLibs="false"`). The
//! scripts are in `assets/`, which the app reads through the asset
//! manager of the activity.
//!
//! `classes.dex` has the few Java classes that let a view of Android
//! call ztk back (`hasCode="true"`). With it, the theme of the app is
//! `Theme.DeviceDefault.DayNight`, so the views of the framework have the
//! look of the device in light and dark; the surface of ztk draws over
//! the whole window, so the theme changes nothing of a Tk app. With no
//! dex, the app has no Java code and the theme with no title bar.
//!
//! The activity keeps itself on a change of the orientation, the size,
//! the keyboard, the density, and the night mode (`configChanges`), so
//! ztk gets each change as an event and the window stays.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;
const axml = @import("axml.zig");
const zipw = @import("zipw.zig");
const apksign = @import("apksign.zig");
const opentypes = @import("opentypes.zig");

pub const min_sdk = 29;
pub const target_sdk = 36;

/// The values of `android:configChanges`: orientation, keyboardHidden,
/// keyboard, screenSize, smallestScreenSize, screenLayout, uiMode,
/// density, and fontScale: the activity gets the change, and Android does
/// not make a new one.
const config_changes: u32 = 0x80 | 0x20 | 0x10 | 0x400 | 0x800 | 0x100 | 0x200 | 0x1000 | 0x40000000;
/// `@android:style/Theme.NoTitleBar`.
const theme_no_title: u32 = 0x01030006;
/// android:style/Theme.DeviceDefault.DayNight (API 29): the views of the
/// framework in the look of the device, light or dark with the system.
const theme_day_night: u32 = 0x010302e3;
/// `@android:style/Theme.Translucent.NoTitleBar`: the photo picker
/// activity of `classes.dex` shows the app under it.
const theme_translucent: u32 = 0x01030010;

pub const Icon = @import("apkicon.zig").Icon;

pub const Options = struct {
    /// The label of the app on the launcher.
    label: []const u8,
    /// The package name, such as org.ztk.demo.
    id: []const u8,
    version_name: []const u8 = "1.0",
    version_code: u32 = 1,
    /// The ABI folder of the library: arm64-v8a or x86_64.
    abi: []const u8,
    /// NAME of lib/ABI/libNAME.so.
    lib_name: []const u8 = "ztk",
    /// The bytes of the native library.
    lib: []const u8,
    /// The permissions of the manifest, such as android.permission.INTERNET.
    permissions: []const []const u8 = &.{},
    debuggable: bool = false,
    /// The bytes of classes.dex (`dexztk.zig`), or null for an APK with no
    /// Java code (`hasCode` false).
    dex: ?[]const u8 = null,
    /// The icon of the app (`icon`), or null for the icon of Android.
    icon: ?Icon = null,
    /// The other entries, such as assets/app/main.tcl.
    files: []const zipw.Entry = &.{},
    /// The URL schemes of `--url-scheme` and the file types of
    /// `--file-type` (ztk#904). With one, the activity is `org.ztk.Main`
    /// of the dex, with the launch mode `singleTask`, and has an intent
    /// filter of VIEW for each. A document type (ztk#2346) with the role
    /// `editor` gets EDIT too, and a type with the role `none` gets no
    /// filter.
    schemes: []const []const u8 = &.{},
    types: []const opentypes.DocType = &.{},
    /// `--background audio` (ztcl#1141): the service `org.ztk.Playback` of
    /// the dex, of the type `mediaPlayback`, and its permissions.
    background_audio: bool = false,
};

/// The permissions of the foreground service of `background_audio`.
/// `POST_NOTIFICATIONS` lets the notification of the service show from
/// Android 13; with no grant, the service plays and its notification is
/// hidden.
pub const background_permissions = [_][]const u8{
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    "android.permission.POST_NOTIFICATIONS",
};

/// The value `mediaPlayback` of `android:foregroundServiceType`.
const service_type_media_playback = 0x2;

/// The MIME type of a file extension for the intent filter of a file type
/// (`--file-type`): a known type, or `application/octet-stream`, which a
/// file manager gives for an extension that it does not know.
pub fn mimeOf(ext: []const u8) []const u8 {
    return opentypes.knownMime(ext) orelse "application/octet-stream";
}

/// The ABI folder of a Zig target name, or null for a target that is
/// not Android.
pub fn abiOf(target: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, target, "aarch64-linux-android")) return "arm64-v8a";
    if (std.mem.eql(u8, target, "x86_64-linux-android")) return "x86_64";
    return null;
}

/// The binary manifest of the app.
pub fn manifest(a: Allocator, o: Options) axml.Error![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const ar = arena_state.allocator();
    var children: std.ArrayList(axml.Node) = .empty;
    try children.append(ar, .{ .name = "uses-sdk", .attrs = &.{
        .{ .name = "minSdkVersion", .value = .{ .int = min_sdk } },
        .{ .name = "targetSdkVersion", .value = .{ .int = target_sdk } },
    } });
    const background = o.background_audio and o.dex != null;
    for (o.permissions) |p| {
        const attrs = try ar.dupe(axml.Attr, &.{.{ .name = "name", .value = .{ .str = p } }});
        try children.append(ar, .{ .name = "uses-permission", .attrs = attrs });
    }
    if (background) for (background_permissions) |p| {
        for (o.permissions) |q| {
            if (std.mem.eql(u8, p, q)) break;
        } else {
            const attrs = try ar.dupe(axml.Attr, &.{.{ .name = "name", .value = .{ .str = p } }});
            try children.append(ar, .{ .name = "uses-permission", .attrs = attrs });
        }
    };
    var app_attrs: std.ArrayList(axml.Attr) = .empty;
    try app_attrs.appendSlice(ar, &.{
        .{ .name = "label", .value = .{ .str = o.label } },
        .{ .name = "hasCode", .value = .{ .boolean = o.dex != null } },
        .{ .name = "extractNativeLibs", .value = .{ .boolean = false } },
        .{ .name = "theme", .value = .{ .ref = if (o.dex != null) theme_day_night else theme_no_title } },
    });
    if (o.icon) |ic| try app_attrs.appendSlice(ar, &.{
        .{ .name = "icon", .value = .{ .ref = ic.id } },
        .{ .name = "roundIcon", .value = .{ .ref = ic.id } },
    });
    if (o.debuggable) try app_attrs.append(ar, .{ .name = "debuggable", .value = .{ .boolean = true } });
    const opens = o.dex != null and (o.schemes.len > 0 or o.types.len > 0);
    var act_attrs: std.ArrayList(axml.Attr) = .empty;
    try act_attrs.appendSlice(ar, &.{
        .{ .name = "name", .value = .{ .str = if (opens) "org.ztk.Main" else "android.app.NativeActivity" } },
        .{ .name = "label", .value = .{ .str = o.label } },
        .{ .name = "exported", .value = .{ .boolean = true } },
        .{ .name = "configChanges", .value = .{ .hex = config_changes } },
    });
    // singleTask (2): a link to a running app goes to its activity.
    if (opens) try act_attrs.append(ar, .{ .name = "launchMode", .value = .{ .int = 2 } });
    var act_children: std.ArrayList(axml.Node) = .empty;
    try act_children.appendSlice(ar, &.{
        .{ .name = "meta-data", .attrs = &.{
            .{ .name = "name", .value = .{ .str = "android.app.lib_name" } },
            .{ .name = "value", .value = .{ .str = o.lib_name } },
        } },
        .{ .name = "intent-filter", .children = &.{
            .{ .name = "action", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.action.MAIN" } }} },
            .{ .name = "category", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.category.LAUNCHER" } }} },
        } },
    });
    if (opens) {
        const view: axml.Node = .{ .name = "action", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.action.VIEW" } }} };
        const default: axml.Node = .{ .name = "category", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.category.DEFAULT" } }} };
        const browsable: axml.Node = .{ .name = "category", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.category.BROWSABLE" } }} };
        for (o.schemes) |s| {
            const data = try ar.dupe(axml.Attr, &.{.{ .name = "scheme", .value = .{ .str = s } }});
            try act_children.append(ar, .{ .name = "intent-filter", .children = try ar.dupe(axml.Node, &.{ view, default, browsable, .{ .name = "data", .attrs = data } }) });
        }
        const edit: axml.Node = .{ .name = "action", .attrs = &.{.{ .name = "name", .value = .{ .str = "android.intent.action.EDIT" } }} };
        for (o.types) |t| {
            if (t.role == .none) continue;
            const mime = t.mime orelse mimeOf(t.exts[0]);
            const data = try ar.dupe(axml.Attr, &.{ .{ .name = "scheme", .value = .{ .str = "content" } }, .{ .name = "mimeType", .value = .{ .str = mime } } });
            const kids: []const axml.Node = if (t.role == .editor)
                &.{ view, edit, default, .{ .name = "data", .attrs = data } }
            else
                &.{ view, default, .{ .name = "data", .attrs = data } };
            try act_children.append(ar, .{ .name = "intent-filter", .children = try ar.dupe(axml.Node, kids) });
        }
    }
    const activity: axml.Node = .{ .name = "activity", .attrs = act_attrs.items, .children = act_children.items };
    // org.ztk.Picker of classes.dex, which gets the result of the photo
    // picker of the system for native code (dexztk.zig).
    const picker: axml.Node = .{ .name = "activity", .attrs = &.{
        .{ .name = "theme", .value = .{ .ref = theme_translucent } },
        .{ .name = "name", .value = .{ .str = "org.ztk.Picker" } },
        .{ .name = "exported", .value = .{ .boolean = false } },
        .{ .name = "configChanges", .value = .{ .hex = config_changes } },
    } };
    // org.ztk.Permit, which gets the answer of a request of a permission
    // (ztcl::location).
    const permit: axml.Node = .{ .name = "activity", .attrs = &.{
        .{ .name = "theme", .value = .{ .ref = theme_translucent } },
        .{ .name = "name", .value = .{ .str = "org.ztk.Permit" } },
        .{ .name = "exported", .value = .{ .boolean = false } },
        .{ .name = "configChanges", .value = .{ .hex = config_changes } },
    } };
    // org.ztk.Playback, the foreground service of the sound in the
    // background (dexztk.zig).
    const service: axml.Node = .{ .name = "service", .attrs = &.{
        .{ .name = "name", .value = .{ .str = "org.ztk.Playback" } },
        .{ .name = "exported", .value = .{ .boolean = false } },
        .{ .name = "foregroundServiceType", .value = .{ .hex = service_type_media_playback } },
    } };
    const activities: []const axml.Node = if (background) &.{ activity, picker, permit, service } else if (o.dex != null) &.{ activity, picker, permit } else &.{activity};
    try children.append(ar, .{ .name = "application", .attrs = app_attrs.items, .children = activities });
    return axml.encode(a, .{ .name = "manifest", .attrs = &.{
        .{ .android = false, .name = "package", .value = .{ .str = o.id } },
        .{ .name = "versionCode", .value = .{ .int = o.version_code } },
        .{ .name = "versionName", .value = .{ .str = o.version_name } },
    }, .children = children.items });
}

/// The zip of the app, with no signature.
pub fn zip(a: Allocator, o: Options) !zipw.Zip {
    var arena_state = std.heap.ArenaAllocator.init(a);
    defer arena_state.deinit();
    const ar = arena_state.allocator();
    var entries: std.ArrayList(zipw.Entry) = .empty;
    try entries.append(ar, .{ .name = "AndroidManifest.xml", .data = try manifest(ar, o) });
    try entries.append(ar, .{
        .name = try std.fmt.allocPrint(ar, "lib/{s}/lib{s}.so", .{ o.abi, o.lib_name }),
        .data = o.lib,
        .method = .store,
        .alignment = 16384,
    });
    if (o.dex) |d| try entries.append(ar, .{ .name = "classes.dex", .data = d });
    if (o.icon) |ic| {
        // Android 11 and later want the table stored and 4-byte aligned.
        try entries.append(ar, .{ .name = "resources.arsc", .data = ic.arsc, .method = .store, .alignment = 4 });
        try entries.appendSlice(ar, ic.files);
    }
    try entries.appendSlice(ar, o.files);
    return zipw.write(a, entries.items);
}

/// The signed APK of the app.
pub fn build(a: Allocator, o: Options, cert_pem: []const u8, key_pem: []const u8) ![]u8 {
    const z = try zip(a, o);
    defer a.free(z.bytes);
    return apksign.sign(a, z, cert_pem, key_pem);
}

test "apk app: the manifest names the native activity, its library, and the launcher" {
    const a = std.testing.allocator;
    const bin = try manifest(a, .{ .label = "Demo", .id = "org.ztk.demo", .abi = "x86_64", .lib = "", .permissions = &.{"android.permission.INTERNET"} });
    defer a.free(bin);
    const text = try axml.dump(a, bin);
    defer a.free(text);
    try std.testing.expectEqualStrings(
        \\<manifest android:versionCode(0x0101021b)=1 android:versionName(0x0101021c)="1.0" package="org.ztk.demo">
        \\  <uses-sdk android:minSdkVersion(0x0101020c)=29 android:targetSdkVersion(0x01010270)=36>
        \\  <uses-permission android:name(0x01010003)="android.permission.INTERNET">
        \\  <application android:theme(0x01010000)=@0x01030006 android:label(0x01010001)="Demo" android:hasCode(0x0101000c)=false android:extractNativeLibs(0x010104ea)=false>
        \\    <activity android:label(0x01010001)="Demo" android:name(0x01010003)="android.app.NativeActivity" android:exported(0x01010010)=true android:configChanges(0x0101001f)=0x40001fb0>
        \\      <meta-data android:name(0x01010003)="android.app.lib_name" android:value(0x01010024)="ztk">
        \\      <intent-filter>
        \\        <action android:name(0x01010003)="android.intent.action.MAIN">
        \\        <category android:name(0x01010003)="android.intent.category.LAUNCHER">
        \\
    , text);
}

test "apk app: the library is at lib/ABI with an alignment of 16 KiB, and the APK verifies" {
    const a = std.testing.allocator;
    const pem = try apksign.debugPemForTest(a);
    defer a.free(pem);
    const apk = try build(a, .{ .label = "Demo", .id = "org.ztk.demo", .abi = "arm64-v8a", .lib = "LIBRARY BYTES", .files = &.{
        .{ .name = "assets/ztk.conf", .data = "main=main.tcl\n" },
    } }, pem, pem);
    defer a.free(apk);
    _ = try apksign.verify(apk);
    try std.testing.expect(std.mem.indexOf(u8, apk, "lib/arm64-v8a/libztk.so") != null);
    try std.testing.expectEqual(@as(usize, 0), std.mem.indexOf(u8, apk, "LIBRARY BYTES").? % 16384);
}

test "apk app: a URL scheme and a file type give org.ztk.Main and intent filters of VIEW (#904)" {
    const a = std.testing.allocator;
    const bin = try manifest(a, .{ .label = "Cards", .id = "org.ztk.cards", .abi = "x86_64", .lib = "", .dex = "", .schemes = &.{"cards"}, .types = &.{
        .{ .name = "cards", .exts = &.{"cards"} },
        .{ .name = "pdf", .exts = &.{"pdf"} },
        .{ .name = "Deck", .exts = &.{"deck"}, .mime = "application/x-deck", .role = .editor },
        .{ .name = "Print", .exts = &.{"prn"}, .role = .none },
    } });
    defer a.free(bin);
    const text = try axml.dump(a, bin);
    defer a.free(text);
    try std.testing.expect(std.mem.indexOf(u8, text, "android:name(0x01010003)=\"org.ztk.Main\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android:launchMode(0x0101001d)=2") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "<data android:scheme(0x01010027)=\"cards\">") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android.intent.category.BROWSABLE") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android:mimeType(0x01010026)=\"application/octet-stream\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android:mimeType(0x01010026)=\"application/pdf\"") != null);
    try std.testing.expectEqualStrings("image/jpeg", mimeOf("JPG"));
    // An editor type gets EDIT, with its MIME type; a type with the role
    // none gets no filter (ztk#2346).
    try std.testing.expect(std.mem.indexOf(u8, text, "android.intent.action.EDIT") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android:mimeType(0x01010026)=\"application/x-deck\"") != null);
    try std.testing.expectEqual(@as(usize, 3), std.mem.count(u8, text, "android:scheme(0x01010027)=\"content\""));
}

test "apk app: background_audio gives the service of mediaPlayback and its permissions, and only then (ztcl#1141)" {
    const a = std.testing.allocator;
    const bin = try manifest(a, .{ .label = "Drum", .id = "org.ztk.drum", .abi = "x86_64", .lib = "", .dex = "", .background_audio = true, .permissions = &.{"android.permission.POST_NOTIFICATIONS"} });
    defer a.free(bin);
    const text = try axml.dump(a, bin);
    defer a.free(text);
    try std.testing.expect(std.mem.indexOf(u8, text, "<service android:name(0x01010003)=\"org.ztk.Playback\" android:exported(0x01010010)=false android:foregroundServiceType(0x01010599)=0x2>") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK") != null);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, text, "android.permission.POST_NOTIFICATIONS"));
    const plain = try manifest(a, .{ .label = "Drum", .id = "org.ztk.drum", .abi = "x86_64", .lib = "", .dex = "" });
    defer a.free(plain);
    const plain_text = try axml.dump(a, plain);
    defer a.free(plain_text);
    try std.testing.expect(std.mem.indexOf(u8, plain_text, "org.ztk.Playback") == null);
    try std.testing.expect(std.mem.indexOf(u8, plain_text, "FOREGROUND_SERVICE") == null);
}
