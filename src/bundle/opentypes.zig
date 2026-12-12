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
//! A document type (`DocType`, ztk#2346) comes from the key `documents` of
//! `ztcl.project`, a list of dicts, or from `--file-type EXT`, which is a
//! type with the role `viewer`. `parseDocType` checks a dict: `name`,
//! `ext` (one or more extensions), and the optional `mime`, `uti`,
//! `icon`, and `role` (`editor`, `viewer`, or `none`). The identifier of a
//! type is its `uti`, or `ID.EXT` of its first extension. A type whose
//! identifier starts with `public.` or `com.apple.` is a type of the
//! system and gets no declaration; a type whose identifier starts with
//! the bundle identifier, or has no `uti`, is a type of the app
//! (`UTExportedTypeDeclarations`, rank `Owner`); any other is a type of
//! another app (`UTImportedTypeDeclarations`, rank `Default`). A type with
//! the role `none` gets a declaration and no `CFBundleDocumentTypes`
//! entry: the app only exports it.
//!
//! `mimeOf` gives the MIME type of a type: its `mime`, or a known type of
//! its first extension, or `application/x-EXT`. `sharedMimeInfo` writes
//! the XML of shared-mime-info for the types of the app, and the desktop
//! entry lists the MIME type of each type with a role (`bundle.zig`).
//!
//! The manifest of Android is in `apk.zig`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const plist = @import("plist.zig");

pub const Opens = struct {
    schemes: []const []const u8 = &.{},
    types: []const DocType = &.{},
    /// The Files app shows the folder `Documents` of an iOS app.
    documents: bool = false,

    pub fn any(o: Opens) bool {
        return o.schemes.len > 0 or o.types.len > 0;
    }
};

/// What the app does with the files of a type.
pub const Role = enum { editor, viewer, none };

/// A type of document of the app (ztk#2346).
pub const DocType = struct {
    name: []const u8,
    /// The extensions, with no dot. The first one names a new file.
    exts: []const []const u8,
    mime: ?[]const u8 = null,
    uti: ?[]const u8 = null,
    /// A PNG for the files of the type, relative to the project.
    icon: ?[]const u8 = null,
    role: Role = .viewer,

    /// The type of `--file-type EXT`.
    pub fn ofExt(a: std.mem.Allocator, ext: []const u8) !DocType {
        return .{ .name = ext, .exts = try a.dupe([]const u8, &.{ext}) };
    }

    /// The Uniform Type Identifier of the type in the app `id`.
    pub fn identifier(t: DocType, a: std.mem.Allocator, id: []const u8) ![]const u8 {
        return t.uti orelse try std.fmt.allocPrint(a, "{s}.{s}", .{ id, t.exts[0] });
    }

    /// The MIME type: `mime`, a known type of the first extension, or
    /// `application/x-EXT`.
    pub fn mimeOf(t: DocType, a: std.mem.Allocator) ![]const u8 {
        if (t.mime) |m| return m;
        if (knownMime(t.exts[0])) |m| return m;
        return std.fmt.allocPrint(a, "application/x-{s}", .{t.exts[0]});
    }
};

/// A pair of a dict of `ztcl.project`.
pub const Pair = struct { key: []const u8, value: []const u8 };

/// The type of a dict of the key `documents`, or the message of its fault.
pub fn parseDocType(a: std.mem.Allocator, pairs: anytype) !union(enum) { ok: DocType, err: []const u8 } {
    var t: DocType = .{ .name = "", .exts = &.{} };
    var exts: std.ArrayList([]const u8) = .empty;
    for (pairs) |p| {
        if (std.mem.eql(u8, p.key, "name")) {
            t.name = p.value;
        } else if (std.mem.eql(u8, p.key, "ext")) {
            var it = std.mem.tokenizeAny(u8, p.value, " \t");
            while (it.next()) |e| {
                const ext = if (e[0] == '.') e[1..] else e;
                if (!checkType(ext)) return .{ .err = try std.fmt.allocPrint(a, "bad extension \"{s}\": use letters and digits", .{e}) };
                try exts.append(a, ext);
            }
        } else if (std.mem.eql(u8, p.key, "mime")) {
            if (std.mem.indexOfScalar(u8, p.value, '/') == null or std.mem.indexOfAny(u8, p.value, " <>&\"") != null)
                return .{ .err = try std.fmt.allocPrint(a, "bad MIME type \"{s}\": use type/subtype", .{p.value}) };
            t.mime = p.value;
        } else if (std.mem.eql(u8, p.key, "uti")) {
            if (!checkUti(p.value)) return .{ .err = try std.fmt.allocPrint(a, "bad uti \"{s}\": use letters, digits, '.', and '-'", .{p.value}) };
            t.uti = p.value;
        } else if (std.mem.eql(u8, p.key, "icon")) {
            t.icon = p.value;
        } else if (std.mem.eql(u8, p.key, "role")) {
            t.role = std.meta.stringToEnum(Role, p.value) orelse
                return .{ .err = try std.fmt.allocPrint(a, "bad role \"{s}\": must be editor, viewer, or none", .{p.value}) };
        } else return .{ .err = try std.fmt.allocPrint(a, "unknown key \"{s}\" of a document type: must be name, ext, mime, uti, icon, or role", .{p.key}) };
    }
    if (exts.items.len == 0) return .{ .err = try a.dupe(u8, "a document type needs ext") };
    t.exts = try exts.toOwnedSlice(a);
    if (t.name.len == 0) t.name = t.exts[0];
    return .{ .ok = t };
}

fn checkUti(u: []const u8) bool {
    if (u.len == 0 or u.len > 128) return false;
    for (u) |c| if (!(std.ascii.isAlphanumeric(c) or c == '.' or c == '-')) return false;
    return true;
}

/// A type of the system: no app declares it.
fn systemType(uti: []const u8) bool {
    return std.mem.startsWith(u8, uti, "public.") or std.mem.startsWith(u8, uti, "com.apple.");
}

/// A type of the app `id`: no `uti`, or a `uti` below the identifier of
/// the app.
pub fn ownType(t: DocType, id: []const u8) bool {
    const u = t.uti orelse return true;
    return std.mem.startsWith(u8, u, id) and u.len > id.len and u[id.len] == '.';
}

/// The MIME type of a file extension that the systems know, or null.
pub fn knownMime(ext: []const u8) ?[]const u8 {
    const known = [_][2][]const u8{
        .{ "pdf", "application/pdf" }, .{ "json", "application/json" }, .{ "zip", "application/zip" },
        .{ "txt", "text/plain" },      .{ "csv", "text/csv" },          .{ "html", "text/html" },
        .{ "md", "text/markdown" },    .{ "xml", "text/xml" },          .{ "png", "image/png" },
        .{ "jpg", "image/jpeg" },      .{ "jpeg", "image/jpeg" },       .{ "gif", "image/gif" },
        .{ "webp", "image/webp" },     .{ "svg", "image/svg+xml" },     .{ "mp3", "audio/mpeg" },
        .{ "mp4", "video/mp4" },       .{ "tcl", "text/x-tcl" },
    };
    for (known) |k| if (std.ascii.eqlIgnoreCase(k[0], ext)) return k[1];
    return null;
}

/// The XML of shared-mime-info for the types of the app `id` that are not
/// types of the system, or null when it has none.
pub fn sharedMimeInfo(a: std.mem.Allocator, id: []const u8, types: []const DocType) !?[]u8 {
    var out: Io.Writer.Allocating = .init(a);
    errdefer out.deinit();
    const w = &out.writer;
    var n: usize = 0;
    for (types) |t| {
        if (!ownType(t, id) or (t.mime == null and knownMime(t.exts[0]) != null)) continue;
        if (n == 0) try w.writeAll("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<mime-info xmlns=\"http://www.freedesktop.org/standards/shared-mime-info\">\n");
        n += 1;
        try w.print("  <mime-type type=\"{s}\">\n    <comment>", .{try t.mimeOf(a)});
        try plist.xmlText(w, t.name);
        try w.writeAll("</comment>\n");
        for (t.exts) |e| try w.print("    <glob pattern=\"*.{s}\"/>\n", .{e});
        try w.writeAll("  </mime-type>\n");
    }
    if (n == 0) {
        out.deinit();
        return null;
    }
    try w.writeAll("</mime-info>\n");
    return try out.toOwnedSlice();
}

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
    if (o.types.len > 0) {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // The declarations: the types of the app, then the types of other
        // apps. A type of the system needs none.
        for ([_]bool{ true, false }) |own| {
            var n: usize = 0;
            for (o.types) |t| {
                const uti = try t.identifier(a, id);
                if (systemType(uti) or ownType(t, id) != own) continue;
                if (n == 0) try w.print("\t<key>{s}</key>\n\t<array>", .{if (own) "UTExportedTypeDeclarations" else "UTImportedTypeDeclarations"});
                n += 1;
                try w.writeAll("<dict><key>UTTypeIdentifier</key><string>");
                try plist.xmlText(w, uti);
                try w.writeAll("</string><key>UTTypeDescription</key><string>");
                try plist.xmlText(w, t.name);
                try w.writeAll("</string><key>UTTypeConformsTo</key><array><string>public.data</string><string>public.content</string></array>");
                try w.writeAll("<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array>");
                for (t.exts) |e| try w.print("<string>{s}</string>", .{e});
                try w.writeAll("</array>");
                if (t.mime) |m| {
                    try w.writeAll("<key>public.mime-type</key><array><string>");
                    try plist.xmlText(w, m);
                    try w.writeAll("</string></array>");
                }
                try w.writeAll("</dict></dict>");
            }
            if (n > 0) try w.writeAll("</array>\n");
        }
        var n: usize = 0;
        for (o.types) |t| {
            if (t.role == .none) continue;
            if (n == 0) try w.writeAll("\t<key>CFBundleDocumentTypes</key>\n\t<array>");
            n += 1;
            const uti = try t.identifier(a, id);
            try w.writeAll("<dict><key>CFBundleTypeName</key><string>");
            try plist.xmlText(w, t.name);
            try w.print("</string><key>CFBundleTypeRole</key><string>{s}</string><key>LSHandlerRank</key><string>{s}</string><key>LSItemContentTypes</key><array><string>", .{
                if (t.role == .editor) "Editor" else "Viewer",
                if (!systemType(uti) and ownType(t, id)) "Owner" else "Default",
            });
            try plist.xmlText(w, uti);
            try w.writeAll("</string></array></dict>");
        }
        if (n > 0) try w.writeAll("</array>\n");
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
    const cards: []const DocType = &.{.{ .name = "cards", .exts = &.{"cards"} }};
    const keys = try appleKeys(t.allocator, "org.ztk.cards", .{ .schemes = &.{"cards"}, .types = cards });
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
    const keys = try appleKeys(t.allocator, "org.ztk.cards", .{ .types = &.{.{ .name = "cards", .exts = &.{"cards"} }}, .documents = true });
    defer t.allocator.free(keys);
    try t.expect(std.mem.indexOf(u8, keys, "<key>UIFileSharingEnabled</key>\n\t<true/>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<true/>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<false/>") == null);
    const only = try appleKeys(t.allocator, "org.ztk.cards", .{ .documents = true });
    defer t.allocator.free(only);
    try t.expect(std.mem.indexOf(u8, only, "UIFileSharingEnabled") != null);
}

test "opentypes: the document types of a project (ztk#2346)" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const ok = try parseDocType(a, &[_]Pair{
        .{ .key = "name", .value = "Drawing" },                      .{ .key = "ext", .value = "vsvg .vsvgz" },
        .{ .key = "mime", .value = "application/x-vector-drawing" }, .{ .key = "role", .value = "editor" },
    });
    const drawing = ok.ok;
    try t.expectEqualStrings("Drawing", drawing.name);
    try t.expectEqual(@as(usize, 2), drawing.exts.len);
    try t.expectEqualStrings("vsvgz", drawing.exts[1]);
    try t.expectEqual(Role.editor, drawing.role);
    const svg = (try parseDocType(a, &[_]Pair{ .{ .key = "name", .value = "SVG" }, .{ .key = "ext", .value = "svg" }, .{ .key = "uti", .value = "public.svg-image" } })).ok;
    const other = (try parseDocType(a, &[_]Pair{ .{ .key = "ext", .value = "sketch" }, .{ .key = "uti", .value = "com.example.sketch" }, .{ .key = "role", .value = "none" } })).ok;
    try t.expectEqualStrings("sketch", other.name);
    try t.expectEqualStrings("bad role \"owner\": must be editor, viewer, or none", (try parseDocType(a, &[_]Pair{ .{ .key = "ext", .value = "a" }, .{ .key = "role", .value = "owner" } })).err);
    try t.expectEqualStrings("a document type needs ext", (try parseDocType(a, &[_]Pair{.{ .key = "name", .value = "A" }})).err);
    try t.expect((try parseDocType(a, &[_]Pair{.{ .key = "ext", .value = "a b/c" }})) == .err);
    try t.expect((try parseDocType(a, &[_]Pair{ .{ .key = "ext", .value = "a" }, .{ .key = "mimes", .value = "x" } })) == .err);

    const keys = try appleKeys(a, "org.ztk.vector", .{ .types = &.{ drawing, svg, other } });
    // The type of the app is exported and owned, with its MIME type.
    try t.expect(std.mem.indexOf(u8, keys, "<key>UTExportedTypeDeclarations</key>\n\t<array><dict><key>UTTypeIdentifier</key><string>org.ztk.vector.vsvg</string><key>UTTypeDescription</key><string>Drawing</string>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<array><string>vsvg</string><string>vsvgz</string></array><key>public.mime-type</key><array><string>application/x-vector-drawing</string></array>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<string>Drawing</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSHandlerRank</key><string>Owner</string>") != null);
    // A type of another app is imported; a type of the system is not declared.
    try t.expect(std.mem.indexOf(u8, keys, "<key>UTImportedTypeDeclarations</key>\n\t<array><dict><key>UTTypeIdentifier</key><string>com.example.sketch</string>") != null);
    try t.expect(std.mem.indexOf(u8, keys, "<key>UTTypeIdentifier</key><string>public.svg-image</string>") == null);
    try t.expect(std.mem.indexOf(u8, keys, "<string>SVG</string><key>CFBundleTypeRole</key><string>Viewer</string><key>LSHandlerRank</key><string>Default</string><key>LSItemContentTypes</key><array><string>public.svg-image</string>") != null);
    // A type with the role none is exported only.
    try t.expect(std.mem.indexOf(u8, keys, "<key>CFBundleTypeName</key><string>sketch</string>") == null);
    try t.expectEqual(@as(?[]const u8, null), @import("iosplist.zig").checkExtra(keys));

    const xml = (try sharedMimeInfo(a, "org.ztk.vector", &.{ drawing, svg, other })).?;
    try t.expectEqualStrings(
        \\<?xml version="1.0" encoding="UTF-8"?>
        \\<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
        \\  <mime-type type="application/x-vector-drawing">
        \\    <comment>Drawing</comment>
        \\    <glob pattern="*.vsvg"/>
        \\    <glob pattern="*.vsvgz"/>
        \\  </mime-type>
        \\</mime-info>
        \\
    , xml);
    try t.expectEqual(@as(?[]u8, null), try sharedMimeInfo(a, "org.ztk.vector", &.{svg}));
    try t.expectEqualStrings("image/svg+xml", try svg.mimeOf(a));
    try t.expectEqualStrings("application/x-sketch", try other.mimeOf(a));
}
