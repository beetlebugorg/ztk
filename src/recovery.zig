//! The recovery files of the documents of an app, for `-autosave` of
//! `ztk::document` and `ztk::documents recover` (ztk#2346).
//!
//! The files keep to the folder `recovery` in the data folder of the app
//! (`tk appdata` on a desktop, the folder of the app on a phone). Each
//! document that autosaves has a base name, `doc-N` with the first N
//! that no file has, and two files: the data that `-write` gave, with
//! the extension of the document (`doc-N.txt`), and `doc-N.info`, which
//! names the data file and the path of the document. The info file is
//! written after the data, through a temporary file and a rename, so an
//! info file always names whole data.
//!
//! A save point and a clean close delete both files. So the files that
//! stay after a run are those of a run that crashed, and `recover` lists
//! the info files that no document of this run owns.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
// The web build has no folders: no recovery file is written or found.
const no_fs = @import("builtin").os.tag == .freestanding;
/// The errors of the calls that write: the same in each build.
pub const Error = error{ Io, OutOfMemory };
const Io = std.Io;

pub const folder = "recovery";
const header = "ztk recovery 1\n";
const info_ext = ".info";
const max_bytes = 64 * 1024;

pub const Entry = struct {
    /// The base name, such as `doc-3`.
    base: []const u8,
    /// The name of the data file in the folder.
    data: []const u8,
    /// The path of the document, or empty for an untitled document.
    path: []const u8,
};

/// The text of an info file. Null when a name has a line break.
pub fn format(gpa: std.mem.Allocator, data: []const u8, path: []const u8) !?[]u8 {
    if (std.mem.indexOfAny(u8, data, "\r\n") != null or std.mem.indexOfAny(u8, path, "\r\n") != null) return null;
    return try std.fmt.allocPrint(gpa, header ++ "{s}\n{s}\n", .{ data, path });
}

/// Reads an info file: null when it is not one. The fields point into `text`.
pub fn parse(base: []const u8, text: []const u8) ?Entry {
    if (!std.mem.startsWith(u8, text, header)) return null;
    var lines = std.mem.splitScalar(u8, text[header.len..], '\n');
    const data = lines.next() orelse return null;
    const path = lines.next() orelse return null;
    if (data.len == 0 or std.mem.indexOfScalar(u8, data, '/') != null or std.mem.indexOfScalar(u8, data, '\\') != null) return null;
    return .{ .base = base, .data = data, .path = path };
}

/// The data file name of a base with the extension `ext` (with its dot, or empty).
pub fn dataName(gpa: std.mem.Allocator, base: []const u8, ext: []const u8) ![]u8 {
    if (ext.len > 0 and ext[0] != '.') return std.fmt.allocPrint(gpa, "{s}.{s}", .{ base, ext });
    return std.fmt.allocPrint(gpa, "{s}{s}", .{ base, ext });
}

/// Makes the folder `dir/recovery` and gives a base name that no info
/// file has, and that `taken` does not hold.
pub fn newBase(gpa: std.mem.Allocator, io: Io, dir: []const u8, taken: []const []const u8) Error![]u8 {
    if (comptime no_fs) return error.Io;
    const d = Io.Dir.cwd().createDirPathOpen(io, dir, .{}) catch return error.Io;
    defer d.close(io);
    const r = d.createDirPathOpen(io, folder, .{}) catch return error.Io;
    defer r.close(io);
    var n: u32 = 1;
    while (true) : (n += 1) {
        const base = try std.fmt.allocPrint(gpa, "doc-{d}", .{n});
        const used = for (taken) |t| {
            if (std.mem.eql(u8, t, base)) break true;
        } else blk: {
            var buf: [64]u8 = undefined;
            const info = std.fmt.bufPrint(&buf, "{s}" ++ info_ext, .{base}) catch unreachable;
            r.access(io, info, .{}) catch break :blk false;
            break :blk true;
        };
        if (!used) return base;
        gpa.free(base);
    }
}

/// The full path of a file of the folder.
pub fn filePath(gpa: std.mem.Allocator, dir: []const u8, name: []const u8) ![]u8 {
    return std.fs.path.join(gpa, &.{ dir, folder, name });
}

/// Writes the info file of `base`, after its data file.
pub fn writeInfo(gpa: std.mem.Allocator, io: Io, dir: []const u8, base: []const u8, data: []const u8, path: []const u8) Error!void {
    if (comptime no_fs) return error.Io;
    const text = try format(gpa, data, path) orelse return error.Io;
    defer gpa.free(text);
    const d = Io.Dir.cwd().openDir(io, dir, .{}) catch return error.Io;
    defer d.close(io);
    const r = d.openDir(io, folder, .{}) catch return error.Io;
    defer r.close(io);
    const info = try std.fmt.allocPrint(gpa, "{s}" ++ info_ext, .{base});
    defer gpa.free(info);
    const tmp = try std.fmt.allocPrint(gpa, "{s}.tmp", .{info});
    defer gpa.free(tmp);
    r.writeFile(io, .{ .sub_path = tmp, .data = text }) catch return error.Io;
    r.rename(tmp, r, info, io) catch {
        r.deleteFile(io, tmp) catch {};
        return error.Io;
    };
}

/// Deletes the info file of `base`, then its data file.
pub fn delete(gpa: std.mem.Allocator, io: Io, dir: []const u8, base: []const u8, data: []const u8) void {
    if (comptime no_fs) return;
    const d = Io.Dir.cwd().openDir(io, dir, .{}) catch return;
    defer d.close(io);
    const r = d.openDir(io, folder, .{}) catch return;
    defer r.close(io);
    const info = std.fmt.allocPrint(gpa, "{s}" ++ info_ext, .{base}) catch return;
    defer gpa.free(info);
    r.deleteFile(io, info) catch {};
    if (data.len > 0) r.deleteFile(io, data) catch {};
}

/// The entries of the folder, by base name, with no base of `taken`. The
/// strings are allocated with `a`.
pub fn list(a: std.mem.Allocator, io: Io, dir: []const u8, taken: []const []const u8) ![]Entry {
    if (comptime no_fs) return &.{};
    var out: std.ArrayListUnmanaged(Entry) = .empty;
    const d = Io.Dir.cwd().openDir(io, dir, .{}) catch return out.items;
    defer d.close(io);
    var r = d.openDir(io, folder, .{ .iterate = true }) catch return out.items;
    defer r.close(io);
    var walk = r.iterate();
    while (walk.next(io) catch null) |e| {
        if (e.kind != .file or !std.mem.endsWith(u8, e.name, info_ext)) continue;
        const base = e.name[0 .. e.name.len - info_ext.len];
        const skip = for (taken) |t| {
            if (std.mem.eql(u8, t, base)) break true;
        } else false;
        if (skip) continue;
        const text = r.readFileAlloc(io, e.name, a, .limited(max_bytes)) catch continue;
        const entry = parse(try a.dupe(u8, base), text) orelse continue;
        r.access(io, entry.data, .{}) catch continue;
        try out.append(a, entry);
    }
    sort.stable(Entry, out.items, {}, lessThan);
    return out.items;
}

fn lessThan(_: void, x: Entry, y: Entry) bool {
    const nx = std.fmt.parseInt(u32, x.base[@min(x.base.len, 4)..], 10) catch 0;
    const ny = std.fmt.parseInt(u32, y.base[@min(y.base.len, 4)..], 10) catch 0;
    if (nx != ny) return nx < ny;
    return std.mem.lessThan(u8, x.base, y.base);
}

test "recovery: the info text and back" {
    const gpa = std.testing.allocator;
    const text = (try format(gpa, "doc-2.txt", "/srv/docs/note.txt")).?;
    defer gpa.free(text);
    const e = parse("doc-2", text).?;
    try std.testing.expectEqualStrings("doc-2.txt", e.data);
    try std.testing.expectEqualStrings("/srv/docs/note.txt", e.path);
    try std.testing.expect(try format(gpa, "x", "a\nb") == null);
    try std.testing.expect(parse("x", "other\n") == null);
    try std.testing.expect(parse("x", header ++ "../a\n\n") == null);
    const n = try dataName(gpa, "doc-1", "txt");
    defer gpa.free(n);
    try std.testing.expectEqualStrings("doc-1.txt", n);
}
