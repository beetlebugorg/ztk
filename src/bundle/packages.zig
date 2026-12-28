//! The packages of `ztk get` (ztk#1871): large parts of ztk that the
//! program does not hold, such as the Chromium engine of `ztk::webview`.
//! Each package has a repository of its own, with releases of its own
//! versions. A release has the signed manifest of the runtimes of ztk
//! (`NAME-runtimes-VERSION.json` and its `.sig`, ztcl#2066), with one zip
//! for each target: the folder of the package for that computer.
//!
//! A package installs into the cache of the user, one folder for each
//! version: `~/.cache/ztk/packages/NAME/VERSION/TARGET/` on Linux,
//! `~/Library/Caches/ztk/packages/...` on macOS, and
//! `%LOCALAPPDATA%\ztk\packages\...` on Windows. The file `package.json`
//! of the zip is in each folder of a package: its name, its version, and
//! the version of the API of ztk that it needs. Its presence marks a
//! complete install, as the release code writes the folder through
//! `FOLDER.part` and a rename.
//!
//! The key of the signature is the key of the runtimes of ztk: one key for
//! the projects of beetlebugorg. `ZTK_PACKAGE_URL` gives another folder of
//! the release, for a mirror or the tests; the signature still checks.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const builtin = @import("builtin");
const build_options = @import("build_options");
const release = @import("ztcl").release;
const Io = std.Io;

/// The file that each folder of a package has.
pub const marker = "package.json";

/// A package: its name for `ztk get`, its repository, and what it is.
pub const Info = struct {
    name: []const u8,
    repo: []const u8,
    what: []const u8,
};

/// The targets of a package: the desktop systems of the runtimes. The
/// phones have no package: an app store forbids a download of code.
const package_targets = [_]release.Target{
    .{ .name = "x86_64-linux", .file = marker, .kind = "Linux" },
    .{ .name = "aarch64-linux", .file = marker, .kind = "Linux" },
    .{ .name = "x86_64-macos", .file = marker, .kind = "macOS" },
    .{ .name = "aarch64-macos", .file = marker, .kind = "macOS" },
    .{ .name = "x86_64-windows", .file = marker, .kind = "Windows" },
};

pub const all = [_]Info{
    .{ .name = "chromium", .repo = "beetlebugorg/ztk-chromium", .what = "the Chromium engine of ztk::webview (CEF)" },
    .{ .name = "chromium-codecs", .repo = "beetlebugorg/ztk-chromium-codecs", .what = "the Chromium engine with H.264 and AAC (CEF)" },
};

/// The release code of the package `p`.
pub fn Of(comptime p: Info) type {
    return release.Release(.{
        .name = "ztk",
        .repo = p.repo,
        .version = build_options.version,
        .key_hex = build_options.runtime_key,
        .targets = &package_targets,
        .folder = "packages/" ++ p.name,
        .env = "ZTK_PACKAGE",
    });
}

pub fn find(name: []const u8) ?Info {
    for (all) |p| if (std.mem.eql(u8, p.name, name)) return p;
    return null;
}

/// The target of this computer, or null on a system with no packages.
pub fn hostTarget() ?[]const u8 {
    const arch = switch (builtin.cpu.arch) {
        .x86_64 => "x86_64",
        .aarch64 => "aarch64",
        else => return null,
    };
    const os = switch (builtin.os.tag) {
        .linux => if (builtin.abi.isAndroid()) return null else "linux",
        .macos => "macos",
        .windows => if (builtin.cpu.arch == .x86_64) "windows" else return null,
        else => return null,
    };
    return arch ++ "-" ++ os;
}

/// `NAME` or `NAME@VERSION`.
pub const Spec = struct { name: []const u8, version: ?[]const u8 };

pub fn parseSpec(word: []const u8) Spec {
    if (std.mem.indexOfScalar(u8, word, '@')) |i| {
        const v = std.mem.trimStart(u8, word[i + 1 ..], "v");
        return .{ .name = word[0..i], .version = if (v.len == 0) null else v };
    }
    return .{ .name = word, .version = null };
}

/// The versions of a package in the cache with a complete folder for
/// `target`, newest first.
pub fn installed(comptime p: Info, io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, target: []const u8) ![]const []const u8 {
    const R = Of(p);
    const base = try R.cacheBase(a, env);
    var out: std.ArrayList([]const u8) = .empty;
    var dir = Io.Dir.cwd().openDir(io, base, .{ .iterate = true }) catch return out.items;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.kind != .directory or std.mem.endsWith(u8, e.name, ".part")) continue;
        const m = try std.fs.path.join(a, &.{ base, e.name, target, marker });
        if (!R.exists(io, m)) continue;
        try out.append(a, try a.dupe(u8, e.name));
    }
    sort.stable([]const u8, out.items, {}, struct {
        fn lt(_: void, x: []const u8, y: []const u8) bool {
            return R.newer(x, y);
        }
    }.lt);
    return out.items;
}

/// The ABI of the packages that this ztk loads: the field `abi` of
/// `package.json`. A package with another ABI stays in the cache, and
/// ztk uses an older version with this ABI (ztk#1871).
pub const abi: i64 = 1;

/// The field `abi` of `package.json` of the folder `dir`, or null.
pub fn abiOf(io: Io, a: std.mem.Allocator, dir: []const u8) ?i64 {
    const path = std.fs.path.join(a, &.{ dir, marker }) catch return null;
    const text = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(1 << 16)) catch return null;
    const v = std.json.parseFromSliceLeaky(std.json.Value, a, text, .{}) catch return null;
    if (v != .object) return null;
    const x = v.object.get("abi") orelse return null;
    return if (x == .integer) x.integer else null;
}

test "packages: the field abi of package.json" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try tmp.dir.writeFile(io, .{ .sub_path = marker, .data = "{\"name\":\"chromium\",\"abi\":1}" });
    const dir = try tmp.dir.realPathFileAlloc(io, ".", a);
    try std.testing.expectEqual(@as(?i64, 1), abiOf(io, a, dir));
    try tmp.dir.writeFile(io, .{ .sub_path = marker, .data = "{\"name\":\"chromium\"}" });
    try std.testing.expectEqual(@as(?i64, null), abiOf(io, a, dir));
}

/// The folder of version `v` of a package for `target` in the cache.
pub fn folder(comptime p: Info, a: std.mem.Allocator, env: *const std.process.Environ.Map, v: []const u8, target: []const u8) ![]const u8 {
    return std.fs.path.join(a, &.{ try Of(p).cacheBase(a, env), v, target });
}

test "packages: a spec with and without a version" {
    const s = parseSpec("chromium@v1.2.3");
    try std.testing.expectEqualStrings("chromium", s.name);
    try std.testing.expectEqualStrings("1.2.3", s.version.?);
    try std.testing.expect(parseSpec("chromium").version == null);
    try std.testing.expect(parseSpec("chromium@").version == null);
    try std.testing.expect(find("chromium") != null);
    try std.testing.expect(find("nope") == null);
}

/// Makes the programs that `package.json` of the folder `dir` names
/// executable: a zip keeps no mode of a file. A name that leaves the
/// folder does not count. Windows has no mode bits.
pub fn setExecutables(io: Io, a: std.mem.Allocator, dir: []const u8) !void {
    if (builtin.os.tag == .windows) return;
    const text = try Io.Dir.cwd().readFileAlloc(io, try std.fs.path.join(a, &.{ dir, marker }), a, .limited(1 << 20));
    const names = try executablesOf(a, text);
    for (names) |n| {
        const p = try std.fs.path.join(a, &.{ dir, n });
        Io.Dir.cwd().setFilePermissions(io, p, .fromMode(0o755), .{}) catch {};
    }
}

/// The names of `executables` of the text of `package.json`, with each
/// name that leaves the folder taken out.
fn executablesOf(a: std.mem.Allocator, text: []const u8) ![]const []const u8 {
    const J = struct { executables: []const []const u8 = &.{} };
    const j = std.json.parseFromSliceLeaky(J, a, text, .{ .ignore_unknown_fields = true }) catch return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    for (j.executables) |n| {
        if (n.len == 0 or n[0] == '/' or n[0] == '\\' or std.mem.indexOf(u8, n, "..") != null or std.mem.indexOfScalar(u8, n, ':') != null) continue;
        try out.append(a, n);
    }
    return out.items;
}

test "packages: the programs of package.json stay in the folder" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const names = try executablesOf(arena.allocator(),
        \\{"name":"chromium","executables":["chrome-sandbox","Helpers/a b","../x","/etc/passwd","C:x",""]}
    );
    try std.testing.expectEqual(@as(usize, 2), names.len);
    try std.testing.expectEqualStrings("Helpers/a b", names[1]);
    try std.testing.expectEqual(@as(usize, 0), (try executablesOf(arena.allocator(), "not json")).len);
}
