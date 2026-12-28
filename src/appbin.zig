//! A ztk app in one file: a copy of the `ztk` program with the app as a
//! zip payload, in the form of `ztcl build` (docs/dev/static-build.md of
//! the ztcl repository).
//!
//! The `ztk` program has the slot `ztcl_app_slot` of
//! `ztcl.buildnative`. `build` makes the payload (the files of the app
//! and the manifest `.ztcl/manifest`) and gives it to
//! `buildnative.bundle`, which adds it to a copy of a runtime and writes
//! the offset and the length into the slot of the copy. The runtime of a
//! target is the `ztk` program of that target.
//!
//! At the start, `own` reads the slot of this program, then only the
//! bytes of the payload from the program file. With a payload, `mount`
//! mounts it at `//zipfs:/app` and gives the main script, the
//! capabilities, and the root of the manifest. `payload` and `build` use
//! only byte slices, so the browser build also runs them.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const Io = std.Io;
const ztcl = @import("ztcl");
const bn = ztcl.buildnative;
const Capability = ztcl.interp.Capability;
const TclVersion = ztcl.interp.TclVersion;

pub const File = struct { name: []const u8, data: []const u8 };

/// The name of the payload of the app in the bundle slot of a ztk.wasm
/// (`ztk bundle --target wasm`, src/web.zig).
pub const wasm_entry = "ztk-app.zip";

pub const Error = error{ NoFiles, Duplicate, BadName, BadCapability } || ztcl.zipwrite.Error;

/// True for a name of the app that stays in the app: relative, with no
/// `..`, `.`, or empty part.
fn safeName(name: []const u8) bool {
    if (name.len == 0 or name[0] == '/' or std.mem.indexOfScalar(u8, name, '\\') != null) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |p| if (p.len == 0 or std.mem.eql(u8, p, ".") or std.mem.eql(u8, p, "..")) return false;
    return true;
}

fn lessThan(_: void, x: ztcl.zipwrite.Entry, y: ztcl.zipwrite.Entry) bool {
    return std.mem.lessThan(u8, x.name, y.name);
}

/// The zip payload of an app. The first file is the main script. The
/// entries are in the order of their names, so the same files give the
/// same bytes.
pub fn payload(a: std.mem.Allocator, files: []const File, allow: []const u8, root: ?[]const u8) Error![]u8 {
    return payloadFor(a, files, allow, root, TclVersion.host_default, "", null);
}

/// `payload` for the Tcl release `tcl` and the limit flags of threads
/// `limits`. The manifest names a release other than the default
/// (`tcl 8.6`) and the limits, as the one of `ztcl build` does. `exec_env`
/// has the variables that a program of `exec` gets, a name or `NAME=VALUE`
/// (the key `exec_env` of a project). Null gives it each variable.
pub fn payloadFor(a: std.mem.Allocator, files: []const File, allow: []const u8, root: ?[]const u8, tcl: TclVersion, limits: []const u8, exec_env: ?[]const []const u8) Error![]u8 {
    if (files.len == 0) return error.NoFiles;
    if (allow.len > 0 and Capability.parse(allow) == null) return error.BadCapability;
    var zips: std.ArrayList(ztcl.zipwrite.Entry) = .empty;
    for (files) |f| {
        if (!safeName(f.name)) return error.BadName;
        for (zips.items) |z| if (std.mem.eql(u8, z.name, f.name)) return error.Duplicate;
        try zips.append(a, .{ .name = f.name, .data = f.data });
    }
    // The loader of the extensions of a project runs before the main
    // script (ztcl#2379).
    var has_loader = false;
    for (files) |f| if (std.mem.eql(u8, f.name, ztcl.extensions.loader_name)) {
        has_loader = true;
    };
    const scripts: []const []const u8 = if (has_loader) &.{ ztcl.extensions.loader_name, files[0].name } else &.{files[0].name};
    const manifest: bn.Manifest = .{ .scripts = scripts, .allow = allow, .root = root, .tcl = tcl, .limits = limits, .exec_env = exec_env };
    try zips.append(a, .{ .name = bn.manifest_name, .data = try manifest.write(a) });
    sort.stable(ztcl.zipwrite.Entry, zips.items, {}, lessThan);
    return ztcl.zipwrite.write(a, zips.items, false);
}

/// A copy of `runtime` with the app in it. `ident` is the identifier of
/// the code signature of a Mach-O file.
pub fn build(a: std.mem.Allocator, runtime: []const u8, files: []const File, allow: []const u8, root: ?[]const u8, ident: []const u8) (Error || bn.Error)![]u8 {
    return buildFor(a, runtime, files, allow, root, ident, TclVersion.host_default, "", null);
}

/// `build` for the Tcl release `tcl`, the limit flags `limits`, and the
/// variables `exec_env` of `payloadFor`.
pub fn buildFor(a: std.mem.Allocator, runtime: []const u8, files: []const File, allow: []const u8, root: ?[]const u8, ident: []const u8, tcl: TclVersion, limits: []const u8, exec_env: ?[]const []const u8) (Error || bn.Error)![]u8 {
    return bn.bundle(a, runtime, try payloadFor(a, files, allow, root, tcl, limits, exec_env), ident, &.{});
}

/// The text of an error of `build` for a person.
pub fn describe(e: anyerror) []const u8 {
    return switch (e) {
        error.NoFiles => "no main script",
        error.Duplicate => "a file is in the input twice",
        error.BadName => "a file name leaves the app",
        error.BadCapability => "unknown capability",
        error.UnknownFormat => "the runtime is not an ELF, PE, or Mach-O file",
        error.NoSlot => "the runtime has no app slot: use a ztk program of this version",
        error.TwoSlots => "the runtime has two app slots",
        error.AlreadyBundle => "the runtime is an app already",
        error.BadMachO => "a Mach-O file with a form that the build does not read",
        error.NoRoom => "no space for a code signature after the load commands of the runtime",
        error.TooLarge => "the app is too large for a zip file",
        error.OutOfMemory => "out of memory",
        else => @errorName(e),
    };
}

/// The payload of this program, or null for the plain `ztk` program.
pub fn own(io: Io, a: std.mem.Allocator) !?[]const u8 {
    const r = bn.payloadRange() orelse return null;
    const exe = try std.process.executablePathAlloc(io, a);
    // Only the bytes of the payload: the runtime before it is most of
    // the file, and it would stay in memory for the whole run.
    const f = try Io.Dir.cwd().openFile(io, exe, .{});
    defer f.close(io);
    const buf = try a.alloc(u8, @intCast(r.len));
    const n = try f.readPositionalAll(io, buf, r.off);
    if (n != buf.len) return error.PayloadPastEnd;
    return buf;
}

/// The start of an app of a payload.
pub const App = struct {
    /// The path of the main script, below `//zipfs:/app/`: the last
    /// script of the manifest.
    main: []const u8,
    /// The scripts that run before main, such as the loader of the
    /// extensions of a project (`ext/load.tcl`), below `//zipfs:/app/`.
    before: []const []const u8 = &.{},
    /// The capabilities of the manifest and `embedded`.
    allow: u64,
    root: ?[]const u8,
    /// The limit flags of threads of the manifest, or "".
    limits: []const u8 = "",
    /// The variables that a program of `exec` gets, or null for each one.
    exec_env: ?[]const []const u8 = null,
};

/// Mounts `bytes` at `//zipfs:/app` in `it` and reads the manifest.
pub fn mount(it: *ztcl.Interp, a: std.mem.Allocator, bytes: []const u8) !App {
    try ztcl.vfs.mountBytes(it, "app", "", bytes);
    const z = &it.vfs.mounts.items[it.vfs.mounts.items.len - 1].z;
    const entry = z.find(bn.manifest_name) orelse return error.NoManifest;
    const m = try bn.Manifest.parse(a, try z.extract(a, entry));
    if (m.scripts.len == 0) return error.NoManifest;
    const bits = if (m.allow.len == 0) 0 else Capability.parse(m.allow) orelse return error.BadCapability;
    // The release of the app: 9.1, or the `tcl 8.6` of its manifest.
    try it.setTclVersion(m.tcl);
    const before = try a.alloc([]const u8, m.scripts.len - 1);
    for (m.scripts[0 .. m.scripts.len - 1], before) |s, *b| b.* = try std.fmt.allocPrint(a, "//zipfs:/app/{s}", .{s});
    return .{
        .main = try std.fmt.allocPrint(a, "//zipfs:/app/{s}", .{m.scripts[m.scripts.len - 1]}),
        .before = before,
        .allow = bits | @backingInt(Capability.embedded),
        .root = m.root,
        .limits = m.limits,
        .exec_env = m.exec_env,
    };
}

const t = std.testing;

test "appbin: a payload has the files and the manifest in name order" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const zip = try payload(a, &.{ .{ .name = "main.tcl", .data = "button .b" }, .{ .name = "lib/a.tcl", .data = "set x 1" } }, "file", null);
    const z = try ztcl.zipread.Archive.parse(a, zip);
    try t.expectEqualStrings("script main.tcl\nallow file\n", try z.extract(a, z.find(bn.manifest_name).?));
    try t.expectEqualStrings("set x 1", try z.extract(a, z.find("lib/a.tcl").?));
    try t.expectEqualSlices(u8, zip, try payload(a, &.{ .{ .name = "main.tcl", .data = "button .b" }, .{ .name = "lib/a.tcl", .data = "set x 1" } }, "file", null));
    try t.expectError(error.BadName, payload(a, &.{.{ .name = "../x.tcl", .data = "" }}, "", null));
    try t.expectError(error.Duplicate, payload(a, &.{ .{ .name = "a.tcl", .data = "" }, .{ .name = "a.tcl", .data = "" } }, "", null));
    try t.expectError(error.BadCapability, payload(a, &.{.{ .name = "a.tcl", .data = "" }}, "nope", null));
}

test "appbin: mount gives the main script and adds embedded" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const zip = try payload(a, &.{.{ .name = "app.tcl", .data = "set n 1" }}, "", null);
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try mount(&it, a, zip);
    try t.expectEqualStrings("//zipfs:/app/app.tcl", app.main);
    try t.expectEqual(@as(u64, @backingInt(Capability.embedded)), app.allow);
    try it.allow(app.allow);
    const v = try it.eval("source //zipfs:/app/app.tcl; set n");
    try t.expectEqualStrings("1", try it.str(v));
}

test "appbin: the scripts of the manifest before the last one run before main" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const manifest: bn.Manifest = .{ .scripts = &.{ "ext/load.tcl", "main.tcl" } };
    const zip = try ztcl.zipwrite.write(a, &.{
        .{ .name = "main.tcl", .data = "set n 1" },
        .{ .name = "ext/load.tcl", .data = "set m 2" },
        .{ .name = bn.manifest_name, .data = try manifest.write(a) },
    }, false);
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try mount(&it, a, zip);
    try t.expectEqualStrings("//zipfs:/app/main.tcl", app.main);
    try t.expectEqual(@as(usize, 1), app.before.len);
    try t.expectEqualStrings("//zipfs:/app/ext/load.tcl", app.before[0]);
}

test "appbin: a payload with the loader of the extensions runs it before main" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const zip = try payloadFor(a, &.{
        .{ .name = "main.tcl", .data = "set n 1" },
        .{ .name = "ext/load.tcl", .data = "set m 2" },
    }, "", null, TclVersion.host_default, "", null);
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try mount(&it, a, zip);
    try t.expectEqualStrings("//zipfs:/app/main.tcl", app.main);
    try t.expectEqual(@as(usize, 1), app.before.len);
    try t.expectEqualStrings("//zipfs:/app/ext/load.tcl", app.before[0]);
    const plain = try payloadFor(a, &.{.{ .name = "main.tcl", .data = "" }}, "", null, TclVersion.host_default, "", null);
    var it2: ztcl.Interp = undefined;
    try it2.init(t.allocator);
    defer it2.deinit();
    try t.expectEqual(@as(usize, 0), (try mount(&it2, a, plain)).before.len);
}

test "appbin: ztk::style load reads a style sheet of the app" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const zip = try payload(a, &.{ .{ .name = "app.tcl", .data = "" }, .{ .name = "look.css", .data = "Button { color: #ff0000 }" } }, "", null);
    const Harness = @import("testing.zig").Harness;
    var h: Harness = .unset;
    h.render_mode = .inline_draw;
    h.animations = false;
    h.dark = false;
    try h.initWith("//zipfs:/app");
    defer h.deinit();
    const app = try mount(&h.it, a, zip);
    try h.it.allow(app.allow);
    try t.expect(std.mem.startsWith(u8, try h.eval("ztk::style load look.css"), "style"));
    // ztk#952: the full path from `info script` in the app.
    try t.expect(std.mem.startsWith(u8, try h.eval("ztk::style load [file join [file dirname //zipfs:/app/app.tcl] look.css]"), "style"));
    try t.expectEqualStrings("file \"//zipfs:/other/look.css\" is outside the style folder", try h.evalError("ztk::style load //zipfs:/other/look.css"));
    try t.expectEqualStrings("file \"//zipfs:/application/look.css\" is outside the style folder", try h.evalError("ztk::style load //zipfs:/application/look.css"));
}

test "appbin: an app runs on Tcl 9.1, or on the release of its manifest" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]TclVersion{ .v9_1, .v8_6 }) |release| {
        const zip = try payloadFor(a, &.{.{ .name = "app.tcl", .data = "" }}, "", null, release, "--threads 16", &.{ "PATH", "A=b c" });
        var it: ztcl.Interp = undefined;
        try it.init(t.allocator);
        defer it.deinit();
        // The limit flags of threads and the variables of `exec` come back.
        const app = try mount(&it, a, zip);
        try t.expectEqualStrings("--threads 16", app.limits);
        try t.expectEqual(2, app.exec_env.?.len);
        try t.expectEqualStrings("PATH", app.exec_env.?[0]);
        try t.expectEqualStrings("A=b c", app.exec_env.?[1]);
        try t.expectEqualStrings(release.version(), try it.str(try it.eval("info tclversion")));
    }
}
