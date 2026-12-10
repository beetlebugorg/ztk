//! The URL schemes and the file types that an app of `ztk bundle` opens
//! (ztk#904): `--url-scheme NAME` and `--file-type EXT`.
//!
//! `checkScheme` accepts a scheme of lowercase letters, digits, `+`, `-`,
//! and `.` that starts with a letter, and `checkType` an extension of
//! letters and digits, so each one goes as it is into a plist and into the
//! manifest of Android.
//!
//! `appleKeys` gives the keys of the Info.plist of a macOS or iOS app:
//!
//! - `CFBundleURLTypes` with one URL type of the schemes;
//! - for each extension, a type that the app exports
//!   (`UTExportedTypeDeclarations`): the identifier `ID.EXT`, which
//!   conforms to `public.data` and `public.content`, with the extension as
//!   its tag; and a document type (`CFBundleDocumentTypes`) of it, which
//!   the app owns with the role `Viewer`;
//! - `LSSupportsOpeningDocumentsInPlace` false, so iOS gives the app a
//!   copy of a file in `Documents/Inbox`.
//!
//! With `documents` (`--documents` of an iOS app, ztk#2149) the keys are
//! `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` true:
//! the Files app shows the folder `Documents` of the app, and iOS opens a
//! file in place, with security-scoped access (`uikit.zig`).
//!
//! The manifest of Android is in `apk.zig`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const plist = @import("plist.zig");

pub const Opens = struct {
    schemes: []const []const u8 = &.{},
    file_types: []const []const u8 = &.{},
    /// The Files app shows the folder `Documents` of an iOS app.
    documents: bool = false,

    pub fn any(o: Opens) bool {
        return o.schemes.len > 0 or o.file_types.len > 0;
    }
};

pub fn checkScheme(s: []const u8) bool {
    if (s.len == 0 or s.len > 64 or !std.ascii.isLower(s[0])) return false;
    for (s) |c| if (!(std.ascii.isLower(c) or std.ascii.isDigit(c) or c == '+' or c == '-' or c == '.')) return false;
    return true;
}

pub fn checkType(ext: []const u8) bool {
    if (ext.len == 0 or ext.len > 32) return false;
    for (ext) |c| if (!std.ascii.isAlphanumeric(c)) return false;
    return true;
}

/// The keys of `o` for the Info.plist of the app `id`, or "" for none.
pub fn appleKeys(gpa: std.mem.Allocator, id: []const u8, o: Opens) ![]u8 {
    var out: Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    if (o.schemes.len > 0) {
        try w.writeAll("\t<key>CFBundleURLTypes</key>\n\t<array><dict><key>CFBundleURLName</key><string>");
        try plist.xmlText(w, id);
        try w.writeAll("</string><key>CFBundleURLSchemes</key><array>");
        for (o.schemes) |s| try w.print("<string>{s}</string>", .{s});
        try w.writeAll("</array></dict></array>\n");
    }
    if (o.file_types.len > 0) {
        try w.writeAll("\t<key>UTExportedTypeDeclarations</key>\n\t<array>");
        for (o.file_types) |ext| {
            try w.writeAll("<dict><key>UTTypeIdentifier</key><string>");
            try plist.xmlText(w, id);
            try w.print(".{s}</string><key>UTTypeDescription</key><string>{s}</string>", .{ ext, ext });
            try w.writeAll("<key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>");
            try w.print("<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>{s}</string></array></dict></dict>", .{ext});
        }
        try w.writeAll("</array>\n\t<key>CFBundleDocumentTypes</key>\n\t<array>");
        for (o.file_types) |ext| {
            try w.print("<dict><key>CFBundleTypeName</key><string>{s}</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Owner</string><key>LSItemContentTypes</key><array><string>", .{ext});
            try plist.xmlText(w, id);
            try w.print(".{s}</string></array></dict>", .{ext});
        }
        try w.writeAll("</array>\n");
        if (!o.documents) try w.writeAll("\t<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<false/>\n");
    }
    if (o.documents) try w.writeAll("\t<key>UIFileSharingEnabled</key>\n\t<true/>\n\t<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<true/>\n");
    return out.toOwnedSlice();
}

test "opentypes: the checks of a scheme and an extension" {
    const t = std.testing;
    try t.expect(checkScheme("cards"));
    try t.expect(checkScheme("x-cards+v2.app"));
    try t.expect(!checkScheme("Cards"));
    try t.expect(!checkScheme("2cards"));
    try t.expect(!checkScheme("a b"));
    try t.expect(!checkScheme(""));
    try t.expect(checkType("cards"));
    try t.expect(!checkType(".cards"));
    try t.expect(!checkType("a<b"));
}

test "opentypes: the keys of the Info.plist" {
    const t = std.testing;
    const none = try appleKeys(t.allocator, "org.ztk.cards", .{});
    defer t.allocator.free(none);
    try t.expectEqualStrings("", none);
    const keys = try appleKeys(t.allocator, "org.ztk.cards", .{ .schemes = &.{"cards"}, .file_types = &.{"cards"} });
    defer t.allocator.free(keys);
    try t.expect(std.mem.indexOf(u8, keys, "<key>CFBundleURLSchemes</key><array><string>cards</string></array>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>UTTypeIdentifier</key><string>org.ztk.cards.cards</string>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>LSItemContentTypes</key><array><string>org.ztk.cards.cards</string></array>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>public.filename-extension</key><array><string>cards</string></array>") != null);
    // Each key is a key of the Info.plist: none of them is in the list of
    // the keys that `ztk bundle` writes itself.
    try t.expectEqual(@as(?[]const u8, null), @import("iosplist.zig").checkExtra(keys));
    try t.expect(std.mem.indexOf(u8, keys, "<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<false/>") != null);
}

test "opentypes: documents shows the folder in the Files app (ztk#2149)" {
    const t = std.testing;
    const keys = try appleKeys(t.allocator, "org.ztk.cards", .{ .file_types = &.{"cards"}, .documents = true });
    defer t.allocator.free(keys);
    try t.expect(std.mem.indexOf(u8, keys, "<key>UIFileSharingEnabled</key>\n\t<true/>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<true/>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<false/>") == null);
    const only = try appleKeys(t.allocator, "org.ztk.cards", .{ .documents = true });
    defer t.allocator.free(only);
    try t.expect(std.mem.indexOf(u8, only, "UIFileSharingEnabled") != null);
}
