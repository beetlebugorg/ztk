//! The recent documents of an app, for `ztk::documents recent`
//! (ztk#2346): a list of paths, the newest first, with no path twice and
//! at most `max` paths.
//!
//! The list keeps to the file `recent-documents.txt` in the data folder
//! of the app (`tk appdata` on a desktop, the folder of the app on a
//! phone): a header line, then one path on each line. A path with a
//! line break is not kept. The first use reads the file; each change
//! writes it again to a temporary file and renames that over the file,
//! so a crash leaves the old list or the new one. An app with no data
//! folder keeps the list in memory for the run.
//!
//! The paths are those of the script, so `ztk::documents open` takes
//! them as they are. The list of the system (`ztk::recent`, recent.zig)
//! gets each path too, as the host path.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;

pub const max = 10;
pub const file_name = "recent-documents.txt";
const header = "ztk recent documents 1\n";
const max_bytes = 64 * 1024;
const has_fs = @import("builtin").os.tag != .freestanding;

pub const Recents = struct {
    /// The paths, the newest first. Each is owned.
    paths: std.ArrayListUnmanaged([]u8) = .empty,
    /// True after the first read of the file.
    loaded: bool = false,
    /// The menus that `recent menu` fills, by path name. Each is owned.
    menus: std.ArrayListUnmanaged([]u8) = .empty,

    pub fn deinit(r: *Recents, gpa: std.mem.Allocator) void {
        for (r.paths.items) |p| gpa.free(p);
        r.paths.deinit(gpa);
        for (r.menus.items) |m| gpa.free(m);
        r.menus.deinit(gpa);
        r.* = .{};
    }

    /// Puts `path` first. A path that is in the list moves up.
    pub fn add(r: *Recents, gpa: std.mem.Allocator, path: []const u8) !void {
        if (path.len == 0 or std.mem.indexOfAny(u8, path, "\r\n") != null) return;
        for (r.paths.items, 0..) |p, i| if (std.mem.eql(u8, p, path)) {
            const moved = r.paths.orderedRemove(i);
            try r.paths.insert(gpa, 0, moved);
            return;
        };
        const copy = try gpa.dupe(u8, path);
        errdefer gpa.free(copy);
        try r.paths.insert(gpa, 0, copy);
        while (r.paths.items.len > max) gpa.free(r.paths.pop().?);
    }

    pub fn remove(r: *Recents, gpa: std.mem.Allocator, path: []const u8) bool {
        for (r.paths.items, 0..) |p, i| if (std.mem.eql(u8, p, path)) {
            gpa.free(r.paths.orderedRemove(i));
            return true;
        };
        return false;
    }

    pub fn clear(r: *Recents, gpa: std.mem.Allocator) void {
        for (r.paths.items) |p| gpa.free(p);
        r.paths.clearRetainingCapacity();
    }

    /// The text of the file.
    pub fn text(r: *const Recents, gpa: std.mem.Allocator) ![]u8 {
        var out: std.ArrayListUnmanaged(u8) = .empty;
        errdefer out.deinit(gpa);
        try out.appendSlice(gpa, header);
        for (r.paths.items) |p| {
            try out.appendSlice(gpa, p);
            try out.append(gpa, '\n');
        }
        return out.toOwnedSlice(gpa);
    }

    /// Takes the paths of the text of a file, after the paths of the list.
    /// A text with no header gives no path.
    pub fn parse(r: *Recents, gpa: std.mem.Allocator, data: []const u8) !void {
        if (!std.mem.startsWith(u8, data, header)) return;
        var lines = std.mem.splitScalar(u8, data[header.len..], '\n');
        while (lines.next()) |line| {
            const p = std.mem.trimEnd(u8, line, "\r");
            if (p.len == 0 or r.paths.items.len >= max) continue;
            var dup = false;
            for (r.paths.items) |q| dup = dup or std.mem.eql(u8, q, p);
            if (dup) continue;
            try r.paths.append(gpa, try gpa.dupe(u8, p));
        }
    }

    /// Reads the file in `dir` once. No `io` or no file: the list stays.
    pub fn load(r: *Recents, gpa: std.mem.Allocator, io: ?Io, dir: []const u8) void {
        if (r.loaded) return;
        r.loaded = true;
        const fs = (if (comptime has_fs) io else null) orelse return;
        if (dir.len == 0) return;
        const d = Io.Dir.cwd().openDir(fs, dir, .{}) catch return;
        defer d.close(fs);
        const data = d.readFileAlloc(fs, file_name, gpa, .limited(max_bytes)) catch return;
        defer gpa.free(data);
        r.parse(gpa, data) catch {};
    }

    /// Writes the list to the file in `dir`, which it makes when needed.
    pub fn save(r: *const Recents, gpa: std.mem.Allocator, io: ?Io, dir: []const u8) !void {
        const fs = (if (comptime has_fs) io else null) orelse return;
        if (dir.len == 0) return;
        const data = try r.text(gpa);
        defer gpa.free(data);
        const d = Io.Dir.cwd().createDirPathOpen(fs, dir, .{}) catch return error.Io;
        defer d.close(fs);
        const tmp = file_name ++ ".tmp";
        d.writeFile(fs, .{ .sub_path = tmp, .data = data }) catch return error.Io;
        d.rename(tmp, d, file_name, fs) catch {
            d.deleteFile(fs, tmp) catch {};
            return error.Io;
        };
    }
};

test "recents: the newest first, no path twice, and at most max" {
    const gpa = std.testing.allocator;
    var r: Recents = .{};
    defer r.deinit(gpa);
    try r.add(gpa, "/a");
    try r.add(gpa, "/b");
    try r.add(gpa, "/a");
    try std.testing.expectEqual(@as(usize, 2), r.paths.items.len);
    try std.testing.expectEqualStrings("/a", r.paths.items[0]);
    try r.add(gpa, "/bad\nname");
    try std.testing.expectEqual(@as(usize, 2), r.paths.items.len);
    var buf: [8]u8 = undefined;
    for (0..12) |i| try r.add(gpa, std.fmt.bufPrint(&buf, "/{d}", .{i}) catch unreachable);
    try std.testing.expectEqual(@as(usize, max), r.paths.items.len);
    try std.testing.expectEqualStrings("/11", r.paths.items[0]);
    try std.testing.expect(r.remove(gpa, "/11"));
    try std.testing.expect(!r.remove(gpa, "/11"));
}

test "recents: the file keeps the list" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const base = path_buf[0..try tmp.dir.realPath(io, &path_buf)];
    const dir = try std.fs.path.join(gpa, &.{ base, "app" });
    defer gpa.free(dir);
    var r: Recents = .{};
    defer r.deinit(gpa);
    r.load(gpa, io, dir);
    try r.add(gpa, "/w/a.txt");
    try r.add(gpa, "/w/b.txt");
    try r.save(gpa, io, dir);
    var s: Recents = .{};
    defer s.deinit(gpa);
    s.load(gpa, io, dir);
    try std.testing.expectEqual(@as(usize, 2), s.paths.items.len);
    try std.testing.expectEqualStrings("/w/b.txt", s.paths.items[0]);
    // No temporary file stays, and a file with no header gives no path.
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, "app/" ++ file_name ++ ".tmp", .{}));
    try tmp.dir.writeFile(io, .{ .sub_path = "app/" ++ file_name, .data = "/x\n" });
    var u: Recents = .{};
    defer u.deinit(gpa);
    u.load(gpa, io, dir);
    try std.testing.expectEqual(@as(usize, 0), u.paths.items.len);
}
