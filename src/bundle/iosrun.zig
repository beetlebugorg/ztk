//! `ztk --ios [--device NAME] main.tcl [files]` on macOS: runs a script
//! as an iOS app in the iOS Simulator, in the shape of `ztk --android`
//! (`android_run.zig`). It makes the app with `bundle.run` for the
//! simulator target of the Mac (`aarch64-ios-simulator` or
//! `x86_64-ios-simulator`), with the script, the files, `--allow`, and
//! `--tcl`, in the temporary folder. Then it picks a simulator: the one of
//! --device (a name or a UDID), else `ZTK_IOS_SIMULATOR`, else a booted
//! iPhone, else the first iPhone of the newest iOS runtime, which it
//! boots. It opens the Simulator app, installs the app, and starts it with
//! `simctl launch --console-pty`, so the output of the app comes to the
//! terminal until the app ends. The app stays installed.
//!
//! With no script, `ztk --ios`, `ztk --ios run [ARG ...]`, and `ztk run
//! --ios [ARG ...]` run the project of the current folder (ztk#1921):
//! `bundle.run` with no script reads `ztcl.project`, its main, files,
//! data, allow, and targets. `--allow` adds to the key allow. The words
//! after `run` go to the script, as with `ztk run`.
//!
//! The commands of `xcrun simctl` need Xcode. When `DEVELOPER_DIR` is
//! not set and `xcode-select` gives the command line tools, the commands
//! get `DEVELOPER_DIR` of `/Applications/Xcode.app`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const builtin = @import("builtin");
const bundle = @import("../bundle.zig");
const ztcl = @import("ztcl");
const Io = std.Io;

pub const Options = struct {
    /// The main script, or null for the project of the current folder.
    script: ?[]const u8,
    /// The words of the script, for the project (`ztk --ios run ARG ...`).
    args: []const []const u8 = &.{},
    /// More files of the app, as for `ztk bundle`.
    files: []const [:0]const u8 = &.{},
    /// The simulator, a name or a UDID (--device).
    device: ?[]const u8 = null,
    /// More capabilities (--allow), after file, channels, and clock.
    allow: ?[]const u8 = null,
    /// The Tcl release (--tcl).
    tcl: ?[]const u8 = null,
    /// A missing runtime downloads with no question (--yes).
    yes: bool = false,
};

const xcode_developer = "/Applications/Xcode.app/Contents/Developer";

/// Runs the script in the simulator. Gives the exit code.
pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, o: Options, err: *Io.Writer) !u8 {
    if (builtin.os.tag != .macos) {
        try err.print("ztk: --ios runs the iOS Simulator, which needs macOS and Xcode\n", .{});
        return 1;
    }
    const target = if (builtin.cpu.arch == .aarch64) "aarch64-ios-simulator" else "x86_64-ios-simulator";
    var cmd_env = try env.clone(a);
    try developerDir(io, a, &cmd_env);

    const cwd = Io.Dir.cwd();
    // The project gives the name and its key allow; --allow adds to it.
    var allow: ?[]const u8 = if (o.allow) |v| try std.fmt.allocPrint(a, "file,channels,clock,{s}", .{v}) else null;
    const stem = if (o.script) |script| appName(std.fs.path.stem(script)) else blk: {
        cwd.access(io, "ztcl.project", .{}) catch {
            try err.print("ztk --ios: needs a script, or a ztcl.project in this folder\n", .{});
            return 1;
        };
        const proj = try ztcl.runcmd.readProject(io, a, cwd, "ztk --ios", err) orelse return 1;
        if (o.allow) |v| allow = if (proj.allow.len == 0) v else try std.fmt.allocPrint(a, "{s},{s}", .{ try std.mem.join(a, ",", proj.allow), v });
        break :blk appName(proj.name orelse std.fs.path.stem(proj.main orelse ""));
    };
    const id = try std.fmt.allocPrint(a, "org.ztk.run.{s}", .{try idPart(a, stem)});
    const tmp = env.get("TMPDIR") orelse "/tmp";
    const out_dir = try bundle.privateTemp(io, a, tmp, "ztk-ios");
    const app_path = try std.fs.path.join(a, &.{ out_dir, try std.fmt.allocPrint(a, "{s}.app", .{stem}) });
    cwd.deleteTree(io, app_path) catch {};

    var bargs: std.ArrayList([:0]const u8) = .empty;
    for ([_][]const u8{ "-o", app_path, "--target", target, "--id", id, "--name", stem }) |w| try bargs.append(a, try a.dupeSentinel(u8, w, 0));
    if (allow) |v| try bargs.appendSlice(a, &.{ "--allow", try a.dupeSentinel(u8, v, 0) });
    if (o.tcl) |v| try bargs.appendSlice(a, &.{ "--tcl", try a.dupeSentinel(u8, v, 0) });
    if (o.yes) try bargs.append(a, "--yes");
    if (o.script) |script| {
        try bargs.append(a, try a.dupeSentinel(u8, script, 0));
        try bargs.appendSlice(a, o.files);
    }
    const made = try bundle.run(io, a, env, bargs.items, err);
    if (made != 0) return made;

    const udid = (try pickSimulator(io, a, &cmd_env, o.device orelse env.get("ZTK_IOS_SIMULATOR"), err)) orelse return 1;
    if (env.get("ZTK_IOS_NO_OPEN") == null) {
        _ = std.process.run(a, io, .{ .argv = &.{ "open", "-g", "-a", "Simulator" }, .environ_map = &cmd_env }) catch {};
    }
    if (!try simctl(io, a, &cmd_env, &.{ "install", udid, app_path }, err)) return 1;
    try err.print("ztk: {s} runs in the simulator {s}; its output follows. Ctrl-C stops the output.\n", .{ id, udid });
    try err.flush();
    var launch: std.ArrayList([]const u8) = .empty;
    try launch.appendSlice(a, &.{ "xcrun", "simctl", "launch", "--console-pty", "--terminate-running-process", udid, id });
    try launch.appendSlice(a, o.args);
    var child = std.process.spawn(io, .{
        .argv = launch.items,
        .environ_map = &cmd_env,
    }) catch |e| {
        try err.print("ztk: xcrun simctl launch: {s}\n", .{@errorName(e)});
        return 1;
    };
    const term = try child.wait(io);
    try err.print("ztk: {s} ended\n", .{id});
    return switch (term) {
        .exited => |c| c,
        else => 1,
    };
}

/// Sets `DEVELOPER_DIR` to Xcode when the developer folder of
/// `xcode-select` is the folder of the command line tools.
fn developerDir(io: Io, a: std.mem.Allocator, env: *std.process.Environ.Map) !void {
    if (env.get("DEVELOPER_DIR") != null) return;
    const r = std.process.run(a, io, .{ .argv = &.{ "xcode-select", "-p" } }) catch return;
    const path = std.mem.trim(u8, r.stdout, " \n");
    if (std.mem.endsWith(u8, path, ".app/Contents/Developer")) return;
    Io.Dir.cwd().access(io, xcode_developer, .{}) catch return;
    try env.put("DEVELOPER_DIR", xcode_developer);
}

/// The name of the app: the stem of the script, or `App` for an empty stem.
fn appName(stem: []const u8) []const u8 {
    return if (stem.len == 0) "App" else stem;
}

/// The last part of the bundle id: the letters and digits of the name,
/// in lower case, and `-` for each other byte.
fn idPart(a: std.mem.Allocator, name: []const u8) ![]u8 {
    const out = try a.alloc(u8, name.len);
    for (name, out) |c, *o| o.* = if (std.ascii.isAlphanumeric(c)) std.ascii.toLower(c) else '-';
    return out;
}

fn simctl(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, args: []const []const u8, err: *Io.Writer) !bool {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(a, &.{ "xcrun", "simctl" });
    try argv.appendSlice(a, args);
    const r = std.process.run(a, io, .{ .argv = argv.items, .environ_map = env }) catch |e| {
        try err.print("ztk: xcrun simctl {s}: {s}. The iOS Simulator needs Xcode.\n", .{ args[0], @errorName(e) });
        return false;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk: xcrun simctl {s} failed: {s}", .{ args[0], r.stderr });
        return false;
    }
    return true;
}

const Device = struct { udid: []const u8, name: []const u8, state: []const u8 = "", isAvailable: bool = true };

/// The UDID of the simulator to use, booted. Null after an error.
fn pickSimulator(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, want: ?[]const u8, err: *Io.Writer) !?[]const u8 {
    const r = std.process.run(a, io, .{ .argv = &.{ "xcrun", "simctl", "list", "devices", "available", "-j" }, .environ_map = env }) catch |e| {
        try err.print("ztk: xcrun simctl list: {s}. The iOS Simulator needs Xcode.\n", .{@errorName(e)});
        return null;
    };
    if (r.term != .exited or r.term.exited != 0) {
        try err.print("ztk: xcrun simctl list failed: {s}", .{r.stderr});
        return null;
    }
    const List = struct { devices: std.json.ArrayHashMap([]const Device) };
    const parsed = std.json.parseFromSliceLeaky(List, a, r.stdout, .{ .ignore_unknown_fields = true }) catch {
        try err.print("ztk: the list of simulators of simctl has an unknown form\n", .{});
        return null;
    };
    const pick = choose(a, parsed.devices.map, want) catch null;
    const d = pick orelse {
        if (want) |w| {
            try err.print("ztk: no available simulator \"{s}\" (--device or ZTK_IOS_SIMULATOR; xcrun simctl list devices)\n", .{w});
        } else {
            try err.print("ztk: no available iPhone simulator. Add one in Xcode: Window > Devices and Simulators.\n", .{});
        }
        return null;
    };
    if (!std.mem.eql(u8, d.state, "Booted")) {
        try err.print("ztk: starting the simulator {s}\n", .{d.name});
        try err.flush();
        if (!try simctl(io, a, env, &.{ "boot", d.udid }, err)) return null;
        if (!try simctl(io, a, env, &.{ "bootstatus", d.udid }, err)) return null;
    }
    return d.udid;
}

/// The device of `want` (a name or a UDID), else a booted iPhone, else
/// the first iPhone of the last iOS runtime in the order of the names.
fn choose(a: std.mem.Allocator, runtimes: std.StringArrayHashMapUnmanaged([]const Device), want: ?[]const u8) !?Device {
    var keys: std.ArrayList([]const u8) = .empty;
    for (runtimes.keys()) |k| if (std.mem.indexOf(u8, k, ".iOS-") != null) try keys.append(a, k);
    sort.stable([]const u8, keys.items, {}, lessRuntime);
    var first: ?Device = null;
    var i = keys.items.len;
    while (i > 0) {
        i -= 1;
        for (runtimes.get(keys.items[i]).?) |d| {
            if (!d.isAvailable) continue;
            if (want) |w| {
                if (std.mem.eql(u8, d.name, w) or std.mem.eql(u8, d.udid, w)) return d;
                continue;
            }
            if (!std.mem.startsWith(u8, d.name, "iPhone")) continue;
            if (std.mem.eql(u8, d.state, "Booted")) return d;
            if (first == null) first = d;
        }
    }
    return first;
}

/// Orders runtime ids such as `com.apple.CoreSimulator.SimRuntime.iOS-9-0`
/// and `...iOS-27-0` by the numbers of the version.
fn lessRuntime(_: void, x: []const u8, y: []const u8) bool {
    const vx = versionOf(x);
    const vy = versionOf(y);
    return vx[0] < vy[0] or (vx[0] == vy[0] and vx[1] < vy[1]);
}

fn versionOf(id: []const u8) [2]u32 {
    const at = std.mem.lastIndexOf(u8, id, ".iOS-") orelse return .{ 0, 0 };
    var it = std.mem.splitScalar(u8, id[at + 5 ..], '-');
    const major = std.fmt.parseInt(u32, it.next() orelse "0", 10) catch 0;
    const minor = std.fmt.parseInt(u32, it.next() orelse "0", 10) catch 0;
    return .{ major, minor };
}

test "the newest iOS runtime first, and a booted iPhone before it" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var m: std.StringArrayHashMapUnmanaged([]const Device) = .empty;
    try m.put(a, "com.apple.CoreSimulator.SimRuntime.iOS-9-3", &.{.{ .udid = "A", .name = "iPhone 6" }});
    try m.put(a, "com.apple.CoreSimulator.SimRuntime.iOS-27-0", &.{ .{ .udid = "B", .name = "iPad Pro" }, .{ .udid = "C", .name = "iPhone 18" } });
    try m.put(a, "com.apple.CoreSimulator.SimRuntime.watchOS-12-0", &.{.{ .udid = "D", .name = "iPhone-like watch" }});
    try std.testing.expectEqualStrings("C", (try choose(a, m, null)).?.udid);
    try std.testing.expectEqualStrings("B", (try choose(a, m, "iPad Pro")).?.udid);
    try std.testing.expectEqualStrings("A", (try choose(a, m, "A")).?.udid);
    try std.testing.expect((try choose(a, m, "none")) == null);
    try m.put(a, "com.apple.CoreSimulator.SimRuntime.iOS-9-3", &.{.{ .udid = "A", .name = "iPhone 6", .state = "Booted" }});
    try std.testing.expectEqualStrings("A", (try choose(a, m, null)).?.udid);
}

test "the id of the app" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("my-app-2", try idPart(arena.allocator(), "My App_2"));
    try std.testing.expectEqualStrings("App", appName(""));
}
