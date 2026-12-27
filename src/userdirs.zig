//! The folders of the user that the `ztk` program gives to an app, and
//! the parse of its flag --size.
//!
//! Each function takes the system and the variables of the environment as
//! arguments, so a test on one system covers each other one. No function
//! reads the environment or makes a folder. `main.zig` has the values.
//! The file is part of the module `ztk` and not of `main.zig`, because
//! the unit tests compile only this module.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");

/// Parses the WIDTHxHEIGHT of --size, each from 1 to 16384.
pub fn parseSize(text: []const u8) ?geom.Size {
    const x = std.mem.indexOfScalar(u8, text, 'x') orelse return null;
    const w = std.fmt.parseInt(i32, text[0..x], 10) catch return null;
    const h = std.fmt.parseInt(i32, text[x + 1 ..], 10) catch return null;
    if (w < 1 or h < 1 or w > 16384 or h > 16384) return null;
    return .{ .w = w, .h = h };
}

test "userdirs: parseSize" {
    try std.testing.expectEqual(geom.Size{ .w = 390, .h = 844 }, parseSize("390x844").?);
    try std.testing.expect(parseSize("390") == null);
    try std.testing.expect(parseSize("0x844") == null);
    try std.testing.expect(parseSize("390x+") == null);
    try std.testing.expect(parseSize("20000x10") == null);
}

/// The variables and the known folders of a system. Null for one that is
/// not set.
pub const DataEnv = struct { home: ?[]const u8 = null, xdg_data_home: ?[]const u8 = null, appdata: ?[]const u8 = null, saved_games: ?[]const u8 = null, xdg_documents_dir: ?[]const u8 = null, documents: ?[]const u8 = null };

/// The documents folder of the user on a desktop (`tk documents`,
/// ztk#2149): the known folder Documents on Windows, `~/Documents` on
/// macOS, and `$XDG_DOCUMENTS_DIR` or `~/Documents` on Linux and the BSDs.
/// A relative XDG_DOCUMENTS_DIR is ignored. Null when the system gives no
/// folder. The folder is not made here.
pub fn documentsDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv) !?[]const u8 {
    switch (os) {
        .windows => return env.documents,
        .ios, .freestanding, .wasi => return null,
        else => {
            if (os != .macos) if (env.xdg_documents_dir) |x| if (x.len > 0 and x[0] == '/') return x;
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/Documents", .{home});
        },
    }
}

test "userdirs: documentsDir gives the documents folder of each system" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/h/u/Documents", (try documentsDir(a, .linux, .{ .home = "/h/u" })).?);
    try eq("/x/docs", (try documentsDir(a, .linux, .{ .home = "/h/u", .xdg_documents_dir = "/x/docs" })).?);
    try eq("/h/u/Documents", (try documentsDir(a, .linux, .{ .home = "/h/u", .xdg_documents_dir = "rel" })).?);
    try eq("/u/me/Documents", (try documentsDir(a, .macos, .{ .home = "/u/me", .xdg_documents_dir = "/x" })).?);
    try eq("C:\\Users\\u\\Documents", (try documentsDir(a, .windows, .{ .documents = "C:\\Users\\u\\Documents" })).?);
    try std.testing.expect((try documentsDir(a, .windows, .{ .home = "/h/u" })) == null);
    try std.testing.expect((try documentsDir(a, .linux, .{})) == null);
}

/// The folder of the saves of a game on a desktop (`game save`, ztk#946):
/// the folder of `tk appdata` on Linux, the BSDs, and macOS, and the known
/// folder Saved Games on Windows, each with the name of the app. With no
/// such folder, the error gives the cause.
pub fn gameDataDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv, name: []const u8) !union(enum) { dir: []const u8, missing: []const u8 } {
    if (os == .windows) {
        const base = env.saved_games orelse return .{ .missing = "the system gives no folder Saved Games" };
        if (base.len == 0) return .{ .missing = "the system gives no folder Saved Games" };
        const stem = name[0 .. name.len - std.fs.path.extension(name).len];
        return .{ .dir = try std.fmt.allocPrint(a, "{s}\\{s}", .{ base, if (stem.len == 0) name else stem }) };
    }
    if (try appDataDir(a, os, env, name)) |d| return .{ .dir = d };
    return .{ .missing = "HOME is not set, so the data folder of the user is not known" };
}

test "userdirs: gameDataDir gives the folder of the saves of a game" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/x/data/jumper", (try gameDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "/x/data" }, "jumper.tcl")).dir);
    try eq("/h/u/.local/share/jumper", (try gameDataDir(a, .linux, .{ .home = "/h/u" }, "jumper.tcl")).dir);
    try eq("/h/u/Library/Application Support/jumper", (try gameDataDir(a, .macos, .{ .home = "/h/u" }, "jumper")).dir);
    try eq("C:\\Users\\u\\Saved Games\\jumper", (try gameDataDir(a, .windows, .{ .appdata = "C:\\Users\\u\\AppData\\Roaming", .saved_games = "C:\\Users\\u\\Saved Games" }, "jumper.tcl")).dir);
    try eq("HOME is not set, so the data folder of the user is not known", (try gameDataDir(a, .linux, .{}, "jumper")).missing);
    try eq("the system gives no folder Saved Games", (try gameDataDir(a, .windows, .{ .appdata = "C:\\x" }, "jumper")).missing);
}

/// The data folder of the user for the app `name` (`tk appdata` on a
/// desktop): `$XDG_DATA_HOME/NAME`, or `~/.local/share/NAME`, on Linux and
/// the BSDs, `~/Library/Application Support/NAME` on macOS, and
/// `%APPDATA%\NAME` on Windows. NAME is the name of the app with no
/// extension, so `notes.tcl` keeps its data in `notes`. A relative
/// XDG_DATA_HOME is ignored, as the base directory specification says.
/// Null when the variables are not set. The folder is not made here.
pub fn appDataDir(a: std.mem.Allocator, os: std.Target.Os.Tag, env: DataEnv, name: []const u8) !?[]const u8 {
    const stem = name[0 .. name.len - std.fs.path.extension(name).len];
    const n = if (stem.len == 0) name else stem;
    switch (os) {
        .windows => {
            const base = env.appdata orelse return null;
            if (base.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}\\{s}", .{ base, n });
        },
        .macos => {
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/Library/Application Support/{s}", .{ home, n });
        },
        .ios, .freestanding, .wasi => return null,
        else => {
            if (env.xdg_data_home) |x| if (x.len > 0 and x[0] == '/') return try std.fmt.allocPrint(a, "{s}/{s}", .{ x, n });
            const home = env.home orelse return null;
            if (home.len == 0) return null;
            return try std.fmt.allocPrint(a, "{s}/.local/share/{s}", .{ home, n });
        },
    }
}

test "userdirs: appDataDir gives the data folder of each system" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const eq = std.testing.expectEqualStrings;
    try eq("/x/data/notes", (try appDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "/x/data" }, "notes.tcl")).?);
    try eq("/h/u/.local/share/notes", (try appDataDir(a, .linux, .{ .home = "/h/u" }, "notes.tcl")).?);
    try eq("/h/u/.local/share/notes", (try appDataDir(a, .linux, .{ .home = "/h/u", .xdg_data_home = "rel" }, "notes")).?);
    try eq("/u/me/Library/Application Support/notes", (try appDataDir(a, .macos, .{ .home = "/u/me" }, "notes.tcl")).?);
    try eq("C:\\Users\\u\\AppData\\Roaming\\notes", (try appDataDir(a, .windows, .{ .appdata = "C:\\Users\\u\\AppData\\Roaming" }, "notes")).?);
    try eq("/h/u/.local/share/ztk", (try appDataDir(a, .freebsd, .{ .home = "/h/u" }, "ztk")).?);
    try std.testing.expect((try appDataDir(a, .linux, .{}, "notes")) == null);
    try std.testing.expect((try appDataDir(a, .windows, .{ .home = "/h/u" }, "notes")) == null);
}
