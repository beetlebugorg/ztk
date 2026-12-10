//! The store of `game save` and `game load`. A save is one file in the
//! folder `game-saves` of a folder that `game.zig` gives: the data folder
//! of the app on a phone, the folder of the saves of a game on a desktop,
//! or the root folder of the file commands in a jail. The name of a save is 1 to 64 characters of `a-z`,
//! `0-9`, `_`, and `-`, so a name cannot leave the folder. The code checks
//! the name before it builds a path. A save has at most 1 MiB, and the
//! folder at most 64 saves.
//!
//! A write goes to `NAME.tmp` and then a rename puts it at `NAME.save`,
//! so a crash during the write leaves the old save. The file has the line
//! `ztk-game-save 1` and then the text of the dict. With no `io` (the web
//! build, an app with no file system, and an embedder that gives no
//! folder), the saves stay in memory for the run.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
/// A target with no file system, such as the web build, keeps the saves in memory.
pub const has_fs = @import("builtin").os.tag != .freestanding;

pub const max_bytes = 1 << 20;
pub const max_saves = 64;
pub const max_name = 64;
pub const folder = "game-saves";
pub const header = "ztk-game-save 1\n";

/// True for a name of 1 to 64 characters of `a-z`, `0-9`, `_`, and `-`.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name) return false;
    for (name) |c| switch (c) {
        'a'...'z', '0'...'9', '_', '-' => {},
        else => return false,
    };
    return true;
}

pub const Error = error{ BadName, TooLarge, TooMany, OutOfMemory, Io };

pub const Store = struct {
    /// The saves of a program with no file system, by name.
    memory: std.StringHashMapUnmanaged([]u8) = .empty,

    pub fn deinit(s: *Store, gpa: std.mem.Allocator) void {
        var it = s.memory.iterator();
        while (it.next()) |e| {
            gpa.free(e.key_ptr.*);
            gpa.free(e.value_ptr.*);
        }
        s.memory.deinit(gpa);
    }

    /// Writes the text of a save. `dir` is the folder of `tk appdata`,
    /// or empty for the current folder.
    pub fn write(s: *Store, gpa: std.mem.Allocator, io: ?Io, dir: []const u8, name: []const u8, text: []const u8) Error!void {
        if (!validName(name)) return error.BadName;
        if (text.len > max_bytes) return error.TooLarge;
        const fs = (if (comptime has_fs) io else null) orelse {
            if (s.memory.getPtr(name)) |v| {
                const copy = try gpa.dupe(u8, text);
                gpa.free(v.*);
                v.* = copy;
                return;
            }
            if (s.memory.count() >= max_saves) return error.TooMany;
            const k = try gpa.dupe(u8, name);
            errdefer gpa.free(k);
            const v = try gpa.dupe(u8, text);
            errdefer gpa.free(v);
            try s.memory.put(gpa, k, v);
            return;
        };
        // The first save makes the folder of the app, as `~/.local/share/NAME`.
        const base = if (dir.len == 0) Io.Dir.cwd() else Io.Dir.cwd().createDirPathOpen(fs, dir, .{}) catch return error.Io;
        defer if (dir.len > 0) base.close(fs);
        const d = base.createDirPathOpen(fs, folder, .{}) catch return error.Io;
        defer d.close(fs);
        var buf: [max_name + 8]u8 = undefined;
        const final = std.fmt.bufPrint(&buf, "{s}.save", .{name}) catch unreachable;
        var tbuf: [max_name + 8]u8 = undefined;
        const tmp = std.fmt.bufPrint(&tbuf, "{s}.tmp", .{name}) catch unreachable;
        if (!exists(fs, d, final) and try count(fs, d) >= max_saves) return error.TooMany;
        const data = try std.mem.concat(gpa, u8, &.{ header, text });
        defer gpa.free(data);
        d.writeFile(fs, .{ .sub_path = tmp, .data = data }) catch return error.Io;
        d.rename(tmp, d, final, fs) catch {
            d.deleteFile(fs, tmp) catch {};
            return error.Io;
        };
    }

    /// The text of a save, owned by `gpa`, or null when it does not exist
    /// or is not a save.
    pub fn read(s: *Store, gpa: std.mem.Allocator, io: ?Io, dir: []const u8, name: []const u8) Error!?[]u8 {
        if (!validName(name)) return error.BadName;
        const fs = (if (comptime has_fs) io else null) orelse {
            const v = s.memory.get(name) orelse return null;
            return try gpa.dupe(u8, v);
        };
        const base = openBase(fs, dir) catch return null;
        defer if (dir.len > 0) base.close(fs);
        const d = base.openDir(fs, folder, .{}) catch return null;
        defer d.close(fs);
        var buf: [max_name + 8]u8 = undefined;
        const final = std.fmt.bufPrint(&buf, "{s}.save", .{name}) catch unreachable;
        const data = d.readFileAlloc(fs, final, gpa, .limited(max_bytes + header.len + 1)) catch return null;
        if (!std.mem.startsWith(u8, data, header)) {
            gpa.free(data);
            return null;
        }
        const out = try gpa.dupe(u8, data[header.len..]);
        gpa.free(data);
        return out;
    }
};

fn openBase(io: Io, dir: []const u8) Error!Io.Dir {
    if (dir.len == 0) return Io.Dir.cwd();
    return Io.Dir.cwd().openDir(io, dir, .{}) catch error.Io;
}

fn exists(io: Io, d: Io.Dir, name: []const u8) bool {
    d.access(io, name, .{}) catch return false;
    return true;
}

/// The count of saves in the folder.
fn count(io: Io, d: Io.Dir) Error!usize {
    var it = d.openDir(io, ".", .{ .iterate = true }) catch return error.Io;
    defer it.close(io);
    var walk = it.iterate();
    var n: usize = 0;
    while (walk.next(io) catch return error.Io) |e| {
        if (std.mem.endsWith(u8, e.name, ".save")) n += 1;
    }
    return n;
}

test "store: a name is 1 to 64 characters of a-z, 0-9, _, and -" {
    try std.testing.expect(validName("best"));
    try std.testing.expect(validName("level_2-b"));
    try std.testing.expect(!validName(""));
    try std.testing.expect(!validName(".."));
    try std.testing.expect(!validName("a/b"));
    try std.testing.expect(!validName("a\\b"));
    try std.testing.expect(!validName("Best"));
    try std.testing.expect(!validName("a.save"));
    const long: [65]u8 = @splat('a');
    try std.testing.expect(validName(long[0..64]));
    try std.testing.expect(!validName(&long));
}

test "store: memory saves, the size cap, and the count cap" {
    const gpa = std.testing.allocator;
    var s: Store = .{};
    defer s.deinit(gpa);
    try s.write(gpa, null, "", "best", "score 3");
    try s.write(gpa, null, "", "best", "score 4");
    const got = (try s.read(gpa, null, "", "best")).?;
    defer gpa.free(got);
    try std.testing.expectEqualStrings("score 4", got);
    try std.testing.expectEqual(@as(?[]u8, null), try s.read(gpa, null, "", "none"));
    try std.testing.expectError(error.BadName, s.write(gpa, null, "", "../x", "a"));
    const big = try gpa.alloc(u8, max_bytes + 1);
    defer gpa.free(big);
    @memset(big, 'a');
    try std.testing.expectError(error.TooLarge, s.write(gpa, null, "", "big", big));
    var buf: [8]u8 = undefined;
    for (1..max_saves) |i| try s.write(gpa, null, "", try std.fmt.bufPrint(&buf, "s{d}", .{i}), "x");
    try std.testing.expectError(error.TooMany, s.write(gpa, null, "", "onemore", "x"));
}

test "store: a file save is atomic and reads back" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(dir);
    var s: Store = .{};
    defer s.deinit(gpa);
    try s.write(gpa, io, dir, "best", "score 3");
    const got = (try s.read(gpa, io, dir, "best")).?;
    defer gpa.free(got);
    try std.testing.expectEqualStrings("score 3", got);
    // No temporary file stays.
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(io, folder ++ "/best.tmp", .{}));
    // A file with no header is no save.
    try tmp.dir.writeFile(io, .{ .sub_path = folder ++ "/bad.save", .data = "score 9" });
    try std.testing.expectEqual(@as(?[]u8, null), try s.read(gpa, io, dir, "bad"));
}
