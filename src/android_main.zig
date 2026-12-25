//! The root of `libztk.so`, the ztk runtime of an Android app
//! (`ztk bundle -o Name.apk`, ztk#305). The `NativeActivity` of the system
//! loads the library and calls `ANativeActivity_onCreate` on the main
//! thread. It sets the callbacks of the activity, makes the Android
//! backend, and starts the ztk thread, which:
//!
//! 1. copies the files of `assets/app` (the list in `assets/ztk.files`)
//!    to `app` in the internal folder of the app, the root folder of the
//!    file commands;
//! 2. reads the main script, the capabilities, and the Tcl release from
//!    `assets/ztk.conf`, as the `ztk` program does in a macOS app;
//! 3. runs the main script and the event loop of ztk;
//! 4. ends the activity when the loop ends.
//!
//! `puts` and the errors go to the log of the system with the tag `ztk`.
//! The callbacks send commands to the backend (`platform/android.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztk = @import("ztk");
const ztcl = @import("ztcl");
/// The native commands of a program (`androidRuntime` of build.zig), or
/// none (src/web_ext_none.zig).
const android_extensions = @import("android_extensions");
const a = ztk.android_sys;
const Android = ztk.android.Android;

pub const std_options: std.Options = .{ .page_size_max = ztcl.sys.page_size_max, .logFn = log };

fn log(comptime level: std.log.Level, comptime scope: @EnumLiteral(), comptime format: []const u8, args: anytype) void {
    _ = scope;
    var buf: [512]u8 = undefined;
    const text = std.fmt.bufPrintSentinel(&buf, format, args, 0) catch return;
    _ = a.__android_log_write(if (level == .err) a.ANDROID_LOG_ERROR else a.ANDROID_LOG_INFO, "ztk", text);
}

const gpa = std.heap.c_allocator;

var threaded: std.Io.Threaded = undefined;
var backend: ?*Android = null;

fn logText(prio: c_int, text: []const u8) void {
    var buf: [1024]u8 = undefined;
    var rest = text;
    while (rest.len > 0) {
        const n = @min(rest.len, buf.len - 1);
        @memcpy(buf[0..n], rest[0..n]);
        buf[n] = 0;
        _ = a.__android_log_write(prio, "ztk", @ptrCast(&buf));
        rest = rest[n..];
    }
}

fn output(_: ?*anyopaque, bytes: []const u8) void {
    logText(a.ANDROID_LOG_INFO, std.mem.trimEnd(u8, bytes, "\n"));
}

export fn ANativeActivity_onCreate(activity: *a.ANativeActivity, state: ?*anyopaque, size: usize) callconv(.c) void {
    _ = state;
    _ = size;
    const cb = activity.callbacks;
    cb.onStart = onStart;
    cb.onResume = onResume;
    cb.onPause = onPause;
    cb.onStop = onStop;
    cb.onDestroy = onDestroy;
    cb.onWindowFocusChanged = onFocus;
    cb.onNativeWindowCreated = onWindowCreated;
    cb.onNativeWindowResized = onWindowResized;
    cb.onNativeWindowRedrawNeeded = onWindowRedraw;
    cb.onNativeWindowDestroyed = onWindowDestroyed;
    cb.onInputQueueCreated = onInputCreated;
    cb.onInputQueueDestroyed = onInputDestroyed;
    cb.onContentRectChanged = onContentRect;
    cb.onConfigurationChanged = onConfig;
    cb.onLowMemory = onLowMemory;
    // A new activity in a process that runs the script (after Back, or a
    // change of the configuration that the manifest does not list): the
    // script goes on with it. One thread of ztk and one interpreter for
    // each process.
    if (backend) |s| if (s.alive()) {
        activity.instance = s;
        s.adopt(activity);
        return;
    };
    threaded = std.Io.Threaded.init(gpa, .{});
    const s = Android.init(gpa, threaded.io(), activity) catch {
        logText(a.ANDROID_LOG_ERROR, "ztk: cannot start the backend");
        a.ANativeActivity_finish(activity);
        return;
    };
    backend = s;
    activity.instance = s;
    const t = std.Thread.spawn(.{ .stack_size = 16 << 20 }, appThread, .{s}) catch {
        logText(a.ANDROID_LOG_ERROR, "ztk: cannot start the thread of ztk");
        a.ANativeActivity_finish(activity);
        return;
    };
    t.detach();
}

fn of(act: *a.ANativeActivity) ?*Android {
    return @ptrCast(@alignCast(act.instance orelse return null));
}

fn onStart(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| s.send(.start, false);
}
fn onResume(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| s.send(.resume_, false);
}
fn onPause(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| s.send(.pause, true);
}
fn onStop(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| s.send(.stop, false);
}
fn onDestroy(act: *a.ANativeActivity) callconv(.c) void {
    // It waits: the thread of ztk lets go of the activity before Android frees it.
    if (of(act)) |s| s.send(.destroy, true);
}
fn onFocus(act: *a.ANativeActivity, on: c_int) callconv(.c) void {
    if (of(act)) |s| s.send(if (on != 0) .focus_on else .focus_off, false);
}
fn onWindowCreated(act: *a.ANativeActivity, w: *a.ANativeWindow) callconv(.c) void {
    if (of(act)) |s| s.setWindow(w);
}
fn onWindowResized(act: *a.ANativeActivity, _: *a.ANativeWindow) callconv(.c) void {
    if (of(act)) |s| s.send(.window_resized, false);
}
fn onWindowRedraw(act: *a.ANativeActivity, _: *a.ANativeWindow) callconv(.c) void {
    if (of(act)) |s| s.send(.redraw, false);
}
fn onWindowDestroyed(act: *a.ANativeActivity, _: *a.ANativeWindow) callconv(.c) void {
    if (of(act)) |s| s.setWindow(null);
}
fn onInputCreated(act: *a.ANativeActivity, q: *a.AInputQueue) callconv(.c) void {
    if (of(act)) |s| s.setInput(q);
}
fn onInputDestroyed(act: *a.ANativeActivity, _: *a.AInputQueue) callconv(.c) void {
    if (of(act)) |s| s.setInput(null);
}
fn onContentRect(act: *a.ANativeActivity, r: *const a.ARect) callconv(.c) void {
    if (of(act)) |s| s.setRect(r.*);
}
fn onConfig(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| {
        // The native views live on this thread: they take the colors of
        // a new dark mode here.
        s.viewsConfig(act);
        s.send(.config, false);
    }
}
fn onLowMemory(act: *a.ANativeActivity) callconv(.c) void {
    if (of(act)) |s| s.send(.low_memory, false);
}

/// The bytes of an asset, in memory of `alloc`, or null.
fn asset(s: *Android, alloc: std.mem.Allocator, name: [:0]const u8) ?[]u8 {
    const act = s.activity orelse return null;
    const as = a.AAssetManager_open(act.assetManager, name.ptr, a.AASSET_MODE_BUFFER) orelse return null;
    defer a.AAsset_close(as);
    const len: usize = @intCast(@max(a.AAsset_getLength(as), 0));
    const p: [*]const u8 = @ptrCast(a.AAsset_getBuffer(as) orelse return null);
    return alloc.dupe(u8, p[0..len]) catch null;
}

/// Copies the files of `assets/app` to `root`. A path with `..` or a
/// leading `/` is skipped.
fn copyApp(s: *Android, io: std.Io, arena: std.mem.Allocator, root: []const u8) !void {
    const list = asset(s, arena, "ztk.files") orelse return error.NoFileList;
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, root);
    var dir = try cwd.openDir(io, root, .{});
    defer dir.close(io);
    var lines = std.mem.tokenizeScalar(u8, list, '\n');
    while (lines.next()) |rel| {
        if (rel.len == 0 or rel[0] == '/' or std.mem.indexOf(u8, rel, "..") != null) continue;
        const name = try std.fmt.allocPrintSentinel(arena, "app/{s}", .{rel}, 0);
        const bytes = asset(s, arena, name) orelse continue;
        if (std.fs.path.dirname(rel)) |d| try dir.createDirPath(io, d);
        try dir.writeFile(io, .{ .sub_path = rel, .data = bytes });
    }
}

fn hostNow(_: ?*anyopaque) i64 {
    const t = std.Io.Clock.real.now(threaded.io());
    return @intCast(@divFloor(t.toNanoseconds(), 1000));
}

fn hostTicks(_: ?*anyopaque) i64 {
    const t = std.Io.Clock.awake.now(threaded.io());
    return @intCast(@divFloor(t.toNanoseconds(), 1000));
}

fn hostSleep(_: ?*anyopaque, micros: i64) void {
    std.Io.sleep(threaded.io(), .fromNanoseconds(micros * 1000), .awake) catch {};
}

/// `exit` of the script. The exit of libc runs the destructors of the
/// libraries of the system while their threads (hwui) still run, and one
/// of them aborts on a destroyed mutex, so the process ends with `_exit`.
fn onExit(code: u8) noreturn {
    if (backend) |s| if (s.activity) |act| a.ANativeActivity_finish(act);
    std.c._exit(code);
}

fn appThread(s: *Android) void {
    s.attach();
    defer {
        s.detach();
        if (s.activity) |act| a.ANativeActivity_finish(act);
    }
    run(s) catch |e| {
        // An error of the script, or of the start of the app, ends the
        // process as `exit 1` of the script does: after the error in the
        // log, the activity finishes and `_exit` skips the destructors of
        // libc that abort on a destroyed mutex (`onExit`).
        if (e != error.Reported) logText(a.ANDROID_LOG_ERROR, @errorName(e));
        s.detach();
        onExit(1);
    };
}

fn run(s: *Android) !void {
    const io = threaded.io();
    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const base = std.mem.span((s.activity orelse return error.NoDataFolder).internalDataPath orelse return error.NoDataFolder);
    const root = try std.fs.path.join(arena, &.{ base, "app" });
    try copyApp(s, io, arena, root);
    const conf_text = asset(s, arena, "ztk.conf") orelse return error.NoConf;
    const conf = ztk.bundle.parseConf(conf_text) orelse return error.BadConf;
    const main_path = try std.fs.path.join(arena, &.{ root, conf.main });
    const text = try std.Io.Dir.cwd().readFileAlloc(io, main_path, arena, .limited(64 << 20));

    var it: ztcl.Interp = undefined;
    try it.init(gpa);
    defer it.deinit();
    try it.setTclVersion(conf.tcl);
    it.output = .{ .ctx = null, .write = output };
    it.hosts.clock = .{ .now = hostNow };
    it.hosts.event = .{ .now = hostTicks, .sleep = hostSleep };
    it.hosts.random = ztk.entropy.host;
    // ztcl::device: the battery, the network, and the vibrator, by JNI.
    it.hosts.device = ztk.android_device.host(s);
    // The extensions of the project (ztcl#2379): `assets/ext.zip` mounted
    // read only, as in a macOS app. The loader runs on the first line of
    // the main script. The modules load with no capability file, and the
    // capability embedded lets `source` read the mount.
    var script_text = text;
    if (conf.ext) {
        const zip = asset(s, arena, "ext.zip") orelse return error.NoExtZip;
        try ztcl.vfs.mountBytes(&it, "app", "", zip);
        script_text = try std.mem.concat(arena, u8, &.{ "source //zipfs:/app/" ++ ztcl.extensions.loader_name ++ "; ", text });
    }
    try it.allow(if (conf.ext) conf.allow | @backingInt(ztcl.interp.Capability.embedded) else conf.allow);
    ztk.android_playback.enabled = conf.background_audio;
    // ztk.conf checked the limits line (`bundle.parseConf`).
    var lim = it.thread_limits;
    ztcl.limitflags.parseText(&lim, conf.limits) catch {};
    ztcl.thread.setLimits(&it, lim);
    const fs_bits = @backingInt(ztcl.interp.Capability.file) | @backingInt(ztcl.interp.Capability.channels);
    // The file commands run inside the root folder of the app, so the
    // script has its path in that folder, as `info script` gives it.
    const in_root = conf.allow & fs_bits != 0;
    if (in_root) try ztcl.fsroot.setRoot(&it, root);
    const script_path = if (in_root) try std.fmt.allocPrint(arena, "/{s}", .{conf.main}) else main_path;
    it.script_name = script_path;

    // The window of the activity, so the main script sees the size of the screen.
    s.waitWindow();
    // `tk appdata`: the root folder, a writable copy of the files of the
    // APK, as the file commands name it.
    s.app_data = if (in_root) "/" else root;
    const app = try ztk.App.init(gpa, &it, .{ .platform = s.platform(), .dark = s.dark, .style_root = root, .io = io, .on_exit = onExit, .render_mode = .inline_draw, .animations = true, .hotkeys = conf.hotkey, .webview = conf.webview });
    defer app.deinit();
    try it.setVar("argv", .{ .str = "" });
    try it.setVar("argc", .{ .int = 0 });
    try it.setVar("argv0", .{ .str = script_path });
    // The commands of the program, before its first script, as on the web.
    android_extensions.register(&it) catch |e| return report(&it, e);
    app.runScript(script_text) catch |e| return report(&it, e);
    app.run() catch |e| return report(&it, e);
}

/// Writes the error of the script to the log, and gives `error.Reported`
/// so the app ends with the status 1.
fn report(it: *ztcl.Interp, e: anyerror) error{Reported} {
    const msg = if (e == error.TclError) it.str(it.result) catch "error" else @errorName(e);
    logText(a.ANDROID_LOG_ERROR, msg);
    return error.Reported;
}
