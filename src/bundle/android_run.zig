//! `ztk --android main.tcl [files]`: runs a script as an app on an Android
//! emulator or device, through `adb`. It finds adb (ADB, else
//! platform-tools of ANDROID_HOME or ANDROID_SDK_ROOT, else the PATH),
//! picks the device (--device, else ANDROID_SERIAL, else the one device of
//! `adb devices` in the state `device`), reads its ABI, and bundles the
//! script and the files into an APK in the temporary folder with
//! `bundle.run` and the runtime of that ABI. It installs the APK, starts
//! its activity, and runs `adb logcat --pid` with the output of this
//! program, so `puts` and the errors of the app come to the terminal. Each
//! half second it asks the device for the process of the app, and it ends
//! the log when the process is gone. The app stays installed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const bundle = @import("../bundle.zig");

pub const Options = struct {
    script: []const u8,
    /// More files of the app, as for `ztk bundle`.
    files: []const [:0]const u8 = &.{},
    /// The serial of the device (--device).
    device: ?[]const u8 = null,
    /// More capabilities (--allow), after file, channels, and clock.
    allow: ?[]const u8 = null,
    /// The Tcl release (--tcl).
    tcl: ?[]const u8 = null,
    /// A missing runtime downloads with no question (--yes).
    yes: bool = false,
};

/// The target of the runtime for an ABI of Android.
fn targetOf(abi: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, abi, "arm64-v8a")) return "aarch64-linux-android";
    if (std.mem.eql(u8, abi, "x86_64")) return "x86_64-linux-android";
    return null;
}

/// The adb program: ADB, else platform-tools of the SDK, else adb of the PATH.
fn adbPath(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map) ![]const u8 {
    if (env.get("ADB")) |p| return p;
    const exe = if (builtin.os.tag == .windows) "adb.exe" else "adb";
    for ([_][]const u8{ "ANDROID_HOME", "ANDROID_SDK_ROOT" }) |name| {
        const sdk = env.get(name) orelse continue;
        const p = try std.fs.path.join(a, &.{ sdk, "platform-tools", exe });
        Io.Dir.cwd().access(io, p, .{}) catch continue;
        return p;
    }
    return "adb";
}

const Adb = struct {
    io: Io,
    a: std.mem.Allocator,
    path: []const u8,
    serial: ?[]const u8 = null,

    /// Runs adb with `args` and gives its output, or null when adb did not run.
    fn run(d: Adb, args: []const []const u8) ?std.process.RunResult {
        var argv: std.ArrayList([]const u8) = .empty;
        argv.append(d.a, d.path) catch return null;
        if (d.serial) |s| argv.appendSlice(d.a, &.{ "-s", s }) catch return null;
        argv.appendSlice(d.a, args) catch return null;
        return std.process.run(d.a, d.io, .{ .argv = argv.items }) catch null;
    }

    /// The output of a command on the device, with no white space at the ends.
    fn shell(d: Adb, args: []const []const u8) []const u8 {
        var all: std.ArrayList([]const u8) = .empty;
        all.append(d.a, "shell") catch return "";
        all.appendSlice(d.a, args) catch return "";
        const r = d.run(all.items) orelse return "";
        return std.mem.trim(u8, r.stdout, " \t\r\n");
    }
};

/// The serial of the one ready device of `adb devices`, or null with a message.
fn pickDevice(d: Adb, err: *Io.Writer) ?[]const u8 {
    const r = d.run(&.{"devices"}) orelse {
        err.print("ztk: adb did not run: set ADB or ANDROID_HOME, or put adb on the PATH ({s})\n", .{d.path}) catch {};
        return null;
    };
    return readyDevice(r.stdout, err);
}

/// The serial of the one device in the state `device` of the output of
/// `adb devices`, or null with a message for each other case.
fn readyDevice(list: []const u8, err: *Io.Writer) ?[]const u8 {
    var ready: ?[]const u8 = null;
    var n_ready: usize = 0;
    var lines = std.mem.tokenizeAny(u8, list, "\r\n");
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "List of devices") or std.mem.startsWith(u8, line, "*")) continue;
        var f = std.mem.tokenizeAny(u8, line, " \t");
        const serial = f.next() orelse continue;
        const state = f.next() orelse continue;
        if (std.mem.eql(u8, state, "device")) {
            ready = serial;
            n_ready += 1;
        } else {
            err.print("ztk: a device is {s}{s}\n", .{ state, if (std.mem.eql(u8, state, "unauthorized")) ": accept the prompt of USB debugging on it" else "" }) catch {};
        }
    }
    if (n_ready == 1) return ready;
    if (n_ready == 0) {
        err.writeAll("ztk: no Android device: start an emulator, or connect a device with USB debugging on\n") catch {};
    } else {
        err.print("ztk: {d} devices: name one with --device SERIAL or ANDROID_SERIAL (adb devices)\n", .{n_ready}) catch {};
    }
    return null;
}

pub fn run(io: Io, a: std.mem.Allocator, env: *const std.process.Environ.Map, o: Options, err: *Io.Writer) !u8 {
    var d: Adb = .{ .io = io, .a = a, .path = try adbPath(io, a, env) };
    d.serial = o.device orelse env.get("ANDROID_SERIAL") orelse pickDevice(d, err) orelse return 1;
    const abi = d.shell(&.{ "getprop", "ro.product.cpu.abi" });
    if (abi.len == 0) {
        try err.print("ztk: the device does not answer through adb ({s})\n", .{d.path});
        return 1;
    }
    const target = targetOf(abi) orelse {
        try err.print("ztk: ztk has no Android runtime for the ABI {s} (arm64-v8a and x86_64)\n", .{abi});
        return 1;
    };
    const version = d.shell(&.{ "getprop", "ro.build.version.release" });

    // The APK, in the temporary folder.
    const base = std.fs.path.basename(o.script);
    const name = if (std.mem.endsWith(u8, base, ".tcl")) base[0 .. base.len - 4] else base;
    const id = try bundle.defaultId(a, name);
    const tmp = env.get("TMPDIR") orelse env.get("TEMP") orelse env.get("TMP") orelse "/tmp";
    const apk = try std.fs.path.join(a, &.{ try bundle.privateTemp(io, a, tmp, "ztk-android"), try std.fmt.allocPrint(a, "{s}.apk", .{name}) });
    var args: std.ArrayList([:0]const u8) = .empty;
    try args.appendSlice(a, &.{ "-o", try a.dupeSentinel(u8, apk, 0), "--target", try a.dupeSentinel(u8, target, 0), "--name", try a.dupeSentinel(u8, name, 0) });
    if (o.allow) |v| try args.appendSlice(a, &.{ "--allow", try std.fmt.allocPrintSentinel(a, "file,channels,clock,{s}", .{v}, 0) });
    if (o.tcl) |v| try args.appendSlice(a, &.{ "--tcl", try a.dupeSentinel(u8, v, 0) });
    if (o.yes) try args.append(a, "--yes");
    try args.append(a, try a.dupeSentinel(u8, o.script, 0));
    try args.appendSlice(a, o.files);
    const code = try bundle.run(io, a, env, args.items, err);
    if (code != 0) return code;

    // Install and start.
    const inst = d.run(&.{ "install", "-r", "-t", apk }) orelse return error.AdbFailed;
    if (std.mem.indexOf(u8, inst.stdout, "Success") == null) {
        try err.print("ztk: adb install failed:\n{s}{s}", .{ inst.stdout, inst.stderr });
        return 1;
    }
    _ = d.run(&.{ "logcat", "-c" });
    const activity = try std.fmt.allocPrint(a, "{s}/android.app.NativeActivity", .{id});
    _ = d.shell(&.{ "am", "start", "-W", "-n", activity });
    var pid: []const u8 = "";
    var tries: u32 = 0;
    while (pid.len == 0 and tries < 40) : (tries += 1) {
        pid = d.shell(&.{ "pidof", id });
        if (pid.len == 0) io.sleep(.fromMilliseconds(250), .awake) catch {};
    }
    if (pid.len == 0) {
        // An app that ends at its start, as after an error of its script,
        // is gone before `pidof` finds it. The log was empty before the
        // start, so the lines of the tag ztk are the lines of this app.
        var lines: std.ArrayList(u8) = .empty;
        if (d.run(&.{ "logcat", "-d", "-v", "raw", "-s", "ztk:V" })) |l| {
            var it = std.mem.splitScalar(u8, l.stdout, '\n');
            while (it.next()) |line| {
                const s = std.mem.trimEnd(u8, line, "\r");
                if (s.len == 0 or std.mem.startsWith(u8, s, "--------- ")) continue;
                try lines.appendSlice(a, s);
                try lines.append(a, '\n');
            }
        }
        if (lines.items.len > 0) {
            try err.print("ztk: {s} ended at its start; its log:\n{s}", .{ id, lines.items });
        } else try err.print("ztk: {s} did not start; the log of the system: adb logcat\n", .{id});
        return 1;
    }
    try err.print("ztk: {s} runs on Android {s} ({s}); its log follows. Ctrl-C stops the log, and the app goes on.\n", .{ id, version, abi });
    try err.flush();

    // The log of the app until its process ends: the lines of ztk (`puts`
    // and the errors) and a fatal signal of libc.
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.append(a, d.path);
    try argv.appendSlice(a, &.{ "-s", d.serial.?, "logcat", "-v", "raw", try std.fmt.allocPrint(a, "--pid={s}", .{pid}), "ztk:V", "libc:F", "AndroidRuntime:E", "*:S" });
    var log = try std.process.spawn(io, .{ .argv = argv.items, .stdin = .ignore });
    defer log.kill(io);
    while (true) {
        io.sleep(.fromMilliseconds(500), .awake) catch break;
        const now = d.shell(&.{ "pidof", id });
        if (!std.mem.eql(u8, now, pid)) break;
    }
    // The last lines of the log before the end.
    io.sleep(.fromMilliseconds(300), .awake) catch {};
    try err.print("ztk: {s} ended\n", .{id});
    return 0;
}

test "the ABI of a device gives the target of the runtime" {
    try std.testing.expectEqualStrings("aarch64-linux-android", targetOf("arm64-v8a").?);
    try std.testing.expectEqualStrings("x86_64-linux-android", targetOf("x86_64").?);
    try std.testing.expect(targetOf("armeabi-v7a") == null);
}

test "adb devices: one ready device, none, two, and a device that waits for the prompt" {
    var buf: [512]u8 = undefined;
    var w: Io.Writer = .fixed(&buf);
    try std.testing.expectEqualStrings("emulator-5554", readyDevice("List of devices attached\r\nemulator-5554\tdevice\r\n\r\n", &w).?);
    try std.testing.expectEqual(@as(usize, 0), w.end);
    try std.testing.expect(readyDevice("List of devices attached\n\n", &w) == null);
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "no Android device") != null);
    w.end = 0;
    try std.testing.expect(readyDevice("List of devices attached\nA\tdevice\nB\tdevice\n", &w) == null);
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "2 devices") != null);
    w.end = 0;
    // A device that waits for the prompt does not count, and the message says why.
    try std.testing.expectEqualStrings("C", readyDevice("* daemon started successfully\nList of devices attached\nX\tunauthorized\nC\tdevice\n", &w).?);
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "accept the prompt") != null);
}
