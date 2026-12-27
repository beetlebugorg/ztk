//! The Android backend (ztk#305): a `NativeActivity` with no Java code.
//!
//! The system calls the callbacks of the activity on the main thread of
//! the app. ztk runs on a thread of its own (`android_main.zig`), so each
//! callback writes one command byte to a pipe and returns. The ztk thread
//! waits in `ALooper_pollOnce` on that pipe and on the input queue. Two
//! commands wait for the ztk thread: the end of a window and the end of
//! an input queue, because the system frees them when the callback
//! returns. The start of a window and of a queue also wait, so the ztk
//! thread has them before the next callback.
//!
//! The events:
//! - Touch: each pointer of an `AMotionEvent` gives a `touch` event with
//!   its pointer ID, in logical pixels (pixels / density × 160).
//! - Keys of a hardware keyboard give `key` events, with the keysyms of
//!   the keys of `android_keys.zig`. The Back key goes to the system.
//! - The lifecycle: `onResume` gives `foreground`, `onStop` gives
//!   `background`, `onDestroy` gives `terminate`, `onLowMemory` gives
//!   `low_memory`. `onPause` stops the draws with no event. The end and
//!   the start of the native window give `surface_lost` and
//!   `surface_ready`.
//! - `onContentRectChanged` gives `insets`: the part of the window out of
//!   the content rectangle, with the bottom as the soft keyboard.
//!
//! The drawing: at the first frame the backend opens Vulkan
//! (`libvulkan.so`, at run time) with a surface of the native window, and
//! each frame draws into its swapchain (`src/render/vulkan.zig`, with the
//! turn of the display). When Vulkan does not open, or a Vulkan draw
//! fails, the CPU renderer draws the scene into an image, and each frame
//! copies it into the buffer of the native window (`RGBA_8888`) with
//! `ANativeWindow_lock`. The system property `debug.ztk.renderer`
//! (`auto`, `cpu`, or `vulkan`) forces a renderer at the start of the app;
//! the log gets the renderer and the cause of the CPU path. The swapchain
//! and the surface go away before the native window does, and come again
//! with the next window. With `debug.ztk.stats` at 1, the log gets the
//! time of the draw each 120 frames. A frame comes at most each 16 ms
//! while the core asks for one and the app draws.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a = @import("../sys/android.zig");
const plat = @import("platform.zig");
const android_share = @import("android/share.zig");
const android_views = @import("android/views/views.zig");
const android_menus = @import("android/menus.zig");
const views_jni = @import("android/views/jni.zig");
const imc = @import("android/ime.zig");
const textdoc = @import("textdoc.zig");
const opened = @import("android/opened.zig");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const keysym = @import("../base/keysym.zig");
const cpu = @import("../render/cpu.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const Image = @import("../render/renderer.zig").Image;
const rthread = @import("../render/thread.zig");
const vk_on = @import("build_options").vulkan;
const vulkan = if (vk_on) @import("../render/vulkan.zig") else @import("../render/vulkan_off.zig");
const Platform = plat.Platform;

/// The renderer that `debug.ztk.renderer` asks for.
const Pref = enum { auto, cpu, vulkan };
const Window = plat.Window;
const Event = event.Event;

/// The commands of the main thread to the ztk thread.
/// The commands from the main thread. `readCmds` takes each byte up to the
/// last one, so a new command goes at the end.
const Cmd = enum(u8) { start, resume_, pause, stop, destroy, adopt, focus_on, focus_off, window_created, window_destroyed, window_resized, redraw, input_created, input_destroyed, content_rect, config, low_memory, native, query };

const ident_cmd = 1;
const ident_input = 2;
const frame_us = 16_000;

/// The backend of the app, for the web views of `ztk::webview`.
var instance: ?*Android = null;

/// The work of the web views of `ztk::webview` on the main thread, with
/// the activity (src/webview/android.zig sets it). `requestWeb` asks for it.
pub var web_run: ?*const fn (j: views_jni.J, activity: views_jni.Obj) void = null;

pub const Android = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    /// The activity of now, owned by the ztk thread: null from its
    /// `onDestroy` to the `onCreate` of the next one (`adopt`).
    activity: ?*a.ANativeActivity,
    /// The Java VM of the process, for the thread of ztk.
    vm: ?*anyopaque,
    /// The activity of `adopt`, from the main thread, under `mutex`.
    next_activity: ?*a.ANativeActivity = null,
    /// The last orientation of `wm attributes`, for each new activity.
    orientation: plat.Orientation = .any,
    looper: ?*a.ALooper = null,
    /// The pipe of the commands: the main thread writes [1], ztk reads [0].
    pipe: [2]c_int,

    // Shared with the main thread, under `mutex`.
    mutex: std.Io.Mutex = .init,
    cond: std.Io.Condition = .init,
    pending_window: ?*a.ANativeWindow = null,
    pending_input: ?*a.AInputQueue = null,
    pending_rect: a.ARect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 },
    /// The ztk thread did the last command that waits.
    done: bool = false,
    /// False after the ztk thread ends: the callbacks no longer wait.
    running: bool = true,

    // Owned by the ztk thread.
    native: ?*a.ANativeWindow = null,
    input: ?*a.AInputQueue = null,
    window: ?*Window = null,
    /// Pixels for each logical pixel: density / 160.
    scale: f32 = 1,
    /// The density / 160, and the factor of `wm attributes -zoom`: `scale` is their product.
    base_scale: f32 = 1,
    zoom: f32 = 1,
    paused: bool = false,
    queue: std.ArrayListUnmanaged(Event) = .empty,
    /// The texts of the `commit` and `preedit` events of the soft
    /// keyboard, freed at the next poll (in the allocator of android/ime.zig).
    ime_texts: std.ArrayListUnmanaged([]u8) = .empty,
    frame_wanted: bool = false,
    last_frame_us: i64 = 0,
    atlas: Atlas,
    image: ?Image = null,
    /// The Vulkan renderer, after the first frame that opened it.
    gpu: ?*vulkan.Vulkan = null,
    /// Vulkan did not open, or a draw failed: the CPU renderer draws.
    gpu_off: bool = false,
    pref: ?Pref = null,
    /// The time of the draw (`debug.ztk.stats`): frames, sum, and most, in µs.
    stats_on: bool = false,
    stat_n: u32 = 0,
    stat_sum: i64 = 0,
    stat_max: i64 = 0,
    dark: bool = false,
    /// The font scale of the system (Configuration.fontScale), for the core.
    font_scale: f32 = 1,
    /// The root folder of the app, writable (`tk appdata`).
    app_data: []const u8 = "",
    /// The JNI environment of the ztk thread, for `WindowInsets`.
    env: ?*a.JNIEnv = null,
    /// The texts of the `open` events (ztk#904), freed at the end.
    opens: std.ArrayListUnmanaged([]u8) = .empty,
    /// The last insets that went to the core, in pixels.
    last_insets: [5]i32 = .{ -1, -1, -1, -1, -1 },
    /// The polls send the insets until this time, after a change of the keyboard.
    insets_until_us: i64 = 0,
    /// The pipe of the requests to the main thread: the soft keyboard and the system bars.
    ui_pipe: [2]c_int = .{ -1, -1 },
    /// The dark mode of the window from the core (`setWindowDark`), for
    /// the color of the icons of the system bars; null before the core
    /// gives it, and then the dark mode of the system counts. Under `mutex`.
    bars_dark: ?bool = null,
    /// The requests for the main thread: `ui_keyboard` and `ui_bars`. Under `mutex`.
    ui_want: u8 = 0,
    /// The native views of `ztk::android` (`android/views/`). Only the
    /// main thread touches them.
    views: android_views.Views = undefined,
    /// The request of `ztk::android::_view` that waits for the main
    /// thread, under `mutex`.
    view_req: ?*ViewReq = null,
    /// The answer function of the script (`Platform.nativeQuery`), and the
    /// question of a view from the main thread that waits, under `mutex`.
    query_fn: ?plat.NativeQuery = null,
    query_req: ?*QueryReq = null,
    /// The list whose question had no answer in time (0 for none): the
    /// thread of ztk reloads it when it is free again.
    late_list: u32 = 0,
    /// The events of the views from the main thread, under `mutex`.
    native_events: std.ArrayListUnmanaged(NativeEv) = .empty,
    /// The soft keyboard that the core wants: shown or hidden. Under `mutex`.
    keyboard_on: bool = false,
    /// The menus of `menuSet`, on the ztk thread.
    menu_store: android_menus.Store = undefined,
    /// The menu to show and the menu to close, for the main thread. Under `mutex`.
    menu_post: ?*android_menus.Post = null,
    menu_unpost: plat.MenuId = 0,
    /// The events of the menus from the main thread, under `mutex`.
    menu_events: std.ArrayListUnmanaged(android_menus.Ev) = .empty,

    /// The activity, on the main thread, or null.
    pub fn activityObject() views_jni.Obj {
        const s = instance orelse return null;
        const x = s.activity orelse return null;
        return x.clazz;
    }

    /// Asks the main thread to run `web_run`, from any thread.
    pub fn requestWeb() void {
        if (instance) |s| s.requestUi(ui_web);
    }

    pub fn init(gpa: std.mem.Allocator, io: std.Io, activity: *a.ANativeActivity) !*Android {
        const s = try gpa.create(Android);
        errdefer gpa.destroy(s);
        var fds: [2]c_int = undefined;
        if (std.c.pipe(&fds) != 0) return error.NoPipe;
        s.* = .{ .gpa = gpa, .io = io, .activity = activity, .vm = activity.vm, .pipe = fds, .atlas = Atlas.init(gpa) };
        s.views = .{ .gpa = gpa, .sink = .{ .f = viewEvent, .ctx = s } };
        s.menu_store = .{ .gpa = gpa };
        s.views.init();
        // The root folder of the file commands, as android_main.zig makes
        // it: the photo picker writes its files there.
        if (activity.internalDataPath) |base| s.views.photo_root = std.fs.path.join(gpa, &.{ std.mem.span(base), "app" }) catch null;
        // The native methods of the listeners of classes.dex, once for the process.
        if (activity.env) |env| {
            if (!android_views.registerNatives(.{ .env = @ptrCast(@alignCast(env)) }, activity.clazz)) std.log.info("native views: no classes.dex in the APK", .{});
        }
        s.readConfig();
        // The soft keyboard needs the views of the activity, which only the
        // main thread may touch: the ztk thread asks through `ui_pipe`.
        var ui: [2]c_int = undefined;
        if (std.c.pipe(&ui) == 0) if (a.ALooper_forThread()) |main| {
            s.ui_pipe = ui;
            _ = a.ALooper_addFd(main, ui[0], 0, a.ALOOPER_EVENT_INPUT, @ptrCast(&uiCallback), s);
        };
        instance = s;
        return s;
    }

    /// The ztk thread calls it first: it makes the looper of the thread
    /// and adds the pipe of the commands.
    pub fn attach(s: *Android) void {
        s.looper = a.ALooper_prepare(a.ALOOPER_PREPARE_ALLOW_NON_CALLBACKS);
        imc.looper = s.looper;
        _ = a.ALooper_addFd(s.looper.?, s.pipe[0], ident_cmd, a.ALOOPER_EVENT_INPUT, null, null);
        // The thread of ztk calls Java for the insets.
        if (s.vm) |p| {
            const vm: *a.JavaVM = @ptrCast(@alignCast(p));
            const f: *const fn (*a.JavaVM, *?*a.JNIEnv, ?*anyopaque) callconv(.c) i32 = @ptrCast(@alignCast(vm.*[a.jni.AttachCurrentThread].?));
            var env: ?*a.JNIEnv = null;
            if (f(vm, &env, null) == 0) s.env = env;
            // The font scale needs Java.
            s.readConfig();
            // The icons of the system bars follow the window from the start.
            s.requestUi(ui_bars);
        }
    }

    /// The ztk thread runs.
    pub fn alive(s: *Android) bool {
        s.mutex.lockUncancelable(s.io);
        defer s.mutex.unlock(s.io);
        return s.running;
    }

    /// The ztk thread ended: the callbacks no longer wait for it.
    pub fn detach(s: *Android) void {
        if (s.env != null) if (s.vm) |p| {
            const vm: *a.JavaVM = @ptrCast(@alignCast(p));
            const f: *const fn (*a.JavaVM) callconv(.c) i32 = @ptrCast(@alignCast(vm.*[a.jni.DetachCurrentThread].?));
            _ = f(vm);
            s.env = null;
        };
        s.mutex.lockUncancelable(s.io);
        defer s.mutex.unlock(s.io);
        s.running = false;
        s.cond.broadcast(s.io);
    }

    pub fn platform(s: *Android) Platform {
        // The menus are native when the listeners of classes.dex loaded.
        return .{ .ptr = s, .vtable = &vtable, .live = true, .touch = true, .app_data = s.app_data, .native_menus = android_views.ready(), .native_lists = android_views.ready() };
    }

    fn self(ptr: *anyopaque) *Android {
        return @ptrCast(@alignCast(ptr));
    }

    /// Reads the density, the night mode, and (with Java) the font scale.
    /// A new night mode or font scale goes to the core as `appearance`.
    fn readConfig(s: *Android) void {
        const c = a.AConfiguration_new();
        defer a.AConfiguration_delete(c);
        a.AConfiguration_fromAssetManager(c, (s.activity orelse return).assetManager);
        const d = a.AConfiguration_getDensity(c);
        s.base_scale = if (d > 0 and d < 0xfffe) @as(f32, @floatFromInt(d)) / 160 else 1;
        s.scale = s.base_scale * s.zoom;
        // The night mode of the asset manager stays as it was at the start
        // of the process, so Java gives it when the thread has Java.
        const java = s.readJavaConfig();
        const dark = if (java) |j| j.dark else a.AConfiguration_getUiModeNight(c) == a.ACONFIGURATION_UI_MODE_NIGHT_YES;
        const fs = if (java) |j| j.font_scale else s.font_scale;
        const changed = dark != s.dark or fs != s.font_scale;
        s.dark = dark;
        s.font_scale = fs;
        if (changed) std.log.info("config: dark {}, font scale {d:.2}, density {d}", .{ dark, fs, d });
        if (changed) if (s.window) |w| s.push(.{ .appearance = .{ .window = w } });
    }

    /// `fontScale` and the night bits of `uiMode` of
    /// `getResources().getConfiguration()` of the activity, on the ztk thread.
    fn readJavaConfig(s: *Android) ?struct { font_scale: f32, dark: bool } {
        const env = s.env orelse return null;
        const act = s.activity orelse return null;
        const res = s.jcallObject(act.clazz, "getResources", "()Landroid/content/res/Resources;", &.{.{ .i = 0 }});
        defer s.jdelete(res);
        const conf = s.jcallObject(res, "getConfiguration", "()Landroid/content/res/Configuration;", &.{.{ .i = 0 }});
        defer s.jdelete(conf);
        if (conf == null) return null;
        const cls = s.jfn(*const fn (*a.JNIEnv, a.jobject) callconv(.c) a.jobject, a.jni.GetObjectClass)(env, conf);
        defer s.jdelete(cls);
        const fid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetFieldID)(env, cls, "fontScale", "F");
        if (s.jfailed() or fid == null) return null;
        const v = s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jfieldID) callconv(.c) f32, a.jni.GetFloatField)(env, conf, fid);
        if (s.jfailed() or !(v > 0)) return null;
        const uid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetFieldID)(env, cls, "uiMode", "I");
        if (s.jfailed() or uid == null) return null;
        const ui = s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jfieldID) callconv(.c) i32, a.jni.GetIntField)(env, conf, uid);
        if (s.jfailed()) return null;
        // UI_MODE_NIGHT_MASK (0x30) and UI_MODE_NIGHT_YES (0x20).
        return .{ .font_scale = v, .dark = ui & 0x30 == 0x20 };
    }

    // ---- The main thread ----

    /// Sends a command to the ztk thread. `wait`: returns when the ztk
    /// thread did it.
    pub fn send(s: *Android, cmd: Cmd, wait: bool) void {
        s.mutex.lockUncancelable(s.io);
        defer s.mutex.unlock(s.io);
        if (!s.running) return;
        s.done = false;
        const b = [1]u8{@backingInt(cmd)};
        _ = std.c.write(s.pipe[1], &b, 1);
        if (!wait) return;
        while (!s.done and s.running) {
            // The ztk thread can wait for a request of the views from this
            // thread: run it here, or both threads wait for each other.
            if (s.view_req != null) {
                s.mutex.unlock(s.io);
                s.runViewRequest();
                s.mutex.lockUncancelable(s.io);
                continue;
            }
            s.cond.waitUncancelable(s.io, &s.mutex);
        }
    }

    pub fn setWindow(s: *Android, w: ?*a.ANativeWindow) void {
        s.mutex.lockUncancelable(s.io);
        s.pending_window = w;
        s.mutex.unlock(s.io);
        s.send(if (w != null) .window_created else .window_destroyed, true);
    }

    /// A new activity of the same process: the ztk thread gets it, and the
    /// script goes on.
    pub fn adopt(s: *Android, act: *a.ANativeActivity) void {
        s.mutex.lockUncancelable(s.io);
        s.next_activity = act;
        s.mutex.unlock(s.io);
        s.send(.adopt, true);
    }

    pub fn setInput(s: *Android, q: ?*a.AInputQueue) void {
        s.mutex.lockUncancelable(s.io);
        s.pending_input = q;
        s.mutex.unlock(s.io);
        s.send(if (q != null) .input_created else .input_destroyed, true);
    }

    pub fn setRect(s: *Android, r: a.ARect) void {
        s.mutex.lockUncancelable(s.io);
        s.pending_rect = r;
        s.mutex.unlock(s.io);
        s.send(.content_rect, false);
    }

    // ---- The ztk thread ----

    fn ack(s: *Android) void {
        s.mutex.lockUncancelable(s.io);
        s.done = true;
        s.cond.broadcast(s.io);
        s.mutex.unlock(s.io);
    }

    fn push(s: *Android, e: Event) void {
        s.queue.append(s.gpa, e) catch {};
    }

    fn logicalSize(s: *const Android) geom.Size {
        const n = s.native orelse return .{ .w = 1, .h = 1 };
        const w: f32 = @floatFromInt(a.ANativeWindow_getWidth(n));
        const h: f32 = @floatFromInt(a.ANativeWindow_getHeight(n));
        return .{ .w = @max(1, @as(i32, @intFromFloat(@round(w / s.scale)))), .h = @max(1, @as(i32, @intFromFloat(@round(h / s.scale)))) };
    }

    // ---- JNI ----

    fn jfn(s: *const Android, comptime T: type, comptime index: usize) T {
        return @ptrCast(@alignCast(s.env.?.*[index].?));
    }

    /// True after a Java exception, which it clears.
    fn jfailed(s: *const Android) bool {
        const check = s.jfn(*const fn (*a.JNIEnv) callconv(.c) u8, a.jni.ExceptionCheck);
        if (check(s.env.?) == 0) return false;
        s.jfn(*const fn (*a.JNIEnv) callconv(.c) void, a.jni.ExceptionClear)(s.env.?);
        return true;
    }

    fn jdelete(s: *const Android, o: a.jobject) void {
        if (o != null) s.jfn(*const fn (*a.JNIEnv, a.jobject) callconv(.c) void, a.jni.DeleteLocalRef)(s.env.?, o);
    }

    /// `obj.name(args)` of the signature `sig`, which gives an object.
    fn jcallObject(s: *const Android, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) a.jobject {
        const env = s.env.?;
        if (obj == null) return null;
        const cls = s.jfn(*const fn (*a.JNIEnv, a.jobject) callconv(.c) a.jobject, a.jni.GetObjectClass)(env, obj);
        defer s.jdelete(cls);
        const mid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetMethodID)(env, cls, name, sig);
        if (s.jfailed() or mid == null) return null;
        const r = s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) a.jobject, a.jni.CallObjectMethodA)(env, obj, mid, args.ptr);
        if (s.jfailed()) return null;
        return r;
    }

    /// A static `int name()` of the class `cls`.
    fn jstaticInt(s: *const Android, cls: a.jobject, name: [*:0]const u8) ?i32 {
        const env = s.env.?;
        const mid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetStaticMethodID)(env, cls, name, "()I");
        if (s.jfailed() or mid == null) return null;
        const none = [1]a.jvalue{.{ .i = 0 }};
        const r = s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) i32, a.jni.CallStaticIntMethodA)(env, cls, mid, &none);
        if (s.jfailed()) return null;
        return r;
    }

    /// The fields left, top, right, and bottom of an `android.graphics.Insets`.
    fn jinsets(s: *const Android, ins: a.jobject) ?[4]i32 {
        const env = s.env.?;
        if (ins == null) return null;
        const cls = s.jfn(*const fn (*a.JNIEnv, a.jobject) callconv(.c) a.jobject, a.jni.GetObjectClass)(env, ins);
        defer s.jdelete(cls);
        var out: [4]i32 = undefined;
        for ([_][*:0]const u8{ "left", "top", "right", "bottom" }, 0..) |name, i| {
            const fid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jfieldID, a.jni.GetFieldID)(env, cls, name, "I");
            if (s.jfailed() or fid == null) return null;
            out[i] = s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jfieldID) callconv(.c) i32, a.jni.GetIntField)(env, ins, fid);
        }
        return out;
    }

    /// The insets of the window in pixels, from Java: the system bars
    /// and the display cutout (left, top, right, bottom), and the bottom
    /// of the soft keyboard. Android 11 (API 30) or later.
    fn windowInsets(s: *Android) ?[5]i32 {
        const act = s.activity orelse return null;
        if (s.env == null or act.sdkVersion < 30) return null;
        const env = s.env.?;
        const win = s.jcallObject(act.clazz, "getWindow", "()Landroid/view/Window;", &.{.{ .i = 0 }});
        defer s.jdelete(win);
        const decor = s.jcallObject(win, "getDecorView", "()Landroid/view/View;", &.{.{ .i = 0 }});
        defer s.jdelete(decor);
        const ins = s.jcallObject(decor, "getRootWindowInsets", "()Landroid/view/WindowInsets;", &.{.{ .i = 0 }});
        defer s.jdelete(ins);
        if (ins == null) return null;
        const tcls = s.jfn(*const fn (*a.JNIEnv, [*:0]const u8) callconv(.c) a.jobject, a.jni.FindClass)(env, "android/view/WindowInsets$Type");
        defer s.jdelete(tcls);
        if (s.jfailed() or tcls == null) return null;
        const bars = (s.jstaticInt(tcls, "systemBars") orelse return null) | (s.jstaticInt(tcls, "displayCutout") orelse 0);
        const ime = s.jstaticInt(tcls, "ime") orelse return null;
        const sig = "(I)Landroid/graphics/Insets;";
        const bi = s.jcallObject(ins, "getInsets", sig, &.{.{ .i = bars }});
        defer s.jdelete(bi);
        const ii = s.jcallObject(ins, "getInsets", sig, &.{.{ .i = ime }});
        defer s.jdelete(ii);
        const b = s.jinsets(bi) orelse return null;
        const k = s.jinsets(ii) orelse return null;
        return .{ b[0], b[1], b[2], b[3], k[3] };
    }

    /// Sends the insets of the window when they changed.
    fn sendInsets(s: *Android) void {
        const win = s.window orelse return;
        const v = s.windowInsets() orelse return;
        if (std.mem.eql(i32, &v, &s.last_insets)) return;
        s.last_insets = v;
        const px = struct {
            fn f(x: i32, sc: f32) i32 {
                return @intFromFloat(@ceil(@as(f32, @floatFromInt(@max(x, 0))) / sc));
            }
        }.f;
        s.push(.{ .insets = .{
            .window = win,
            .safe = .{ .left = px(v[0], s.scale), .top = px(v[1], s.scale), .right = px(v[2], s.scale), .bottom = px(v[3], s.scale) },
            .keyboard = px(v[4], s.scale),
        } });
    }

    fn resized(s: *Android) void {
        defer s.sendInsets();
        const win = s.window orelse return;
        const size = s.logicalSize();
        win.scale = s.scale;
        if (!std.meta.eql(win.size, size)) {
            win.size = size;
            s.push(.{ .resize = .{ .window = win, .size = size } });
        }
        s.frame_wanted = true;
    }

    /// The URL or the file of a VIEW intent of the activity, as an `open`
    /// event (`android/opened.zig`).
    fn takeOpen(s: *Android) void {
        const env = s.env orelse return;
        const act = s.activity orelse return;
        const root = s.views.photo_root orelse return;
        const o = opened.take(.{ .env = env }, s.gpa, act.clazz, root) orelse return;
        s.opens.append(s.gpa, o.text) catch return s.gpa.free(o.text);
        s.push(.{ .open = .{ .text = o.text, .file = o.file } });
    }

    fn doCmd(s: *Android, cmd: Cmd) void {
        switch (cmd) {
            .start => {},
            .resume_ => {
                s.paused = false;
                s.push(.{ .lifecycle = .{ .state = .foreground } });
                s.takeOpen();
                s.frame_wanted = true;
            },
            .pause => {
                s.paused = true;
                s.ack();
            },
            .stop => s.push(.{ .lifecycle = .{ .state = .background } }),
            // The activity goes (Back, a change that Android does not give
            // to the app): the process and the script stay, as after Home,
            // and the next activity of the process comes with `adopt`.
            .destroy => {
                // No `terminate` goes to the core: the process and the
                // script stay after Back, and the next launch adopts the
                // new activity. A kill of the process gives no event at
                // all, so a script saves its state at `<<AppBackground>>`,
                // and Android sends no `<<AppTerminate>>`.
                s.mutex.lockUncancelable(s.io);
                s.activity = null;
                s.mutex.unlock(s.io);
                s.ack();
            },
            .adopt => {
                s.mutex.lockUncancelable(s.io);
                s.activity = s.next_activity;
                s.next_activity = null;
                s.mutex.unlock(s.io);
                s.readConfig();
                s.applyOrientation();
                s.requestUi(ui_bars);
                s.ack();
            },
            .focus_on, .focus_off => if (s.window) |w| s.push(.{ .focus = .{ .window = w, .focused = cmd == .focus_on } }),
            .window_created => {
                s.mutex.lockUncancelable(s.io);
                const w = s.pending_window;
                s.mutex.unlock(s.io);
                if (w) |n| {
                    a.ANativeWindow_acquire(n);
                    s.native = n;
                }
                s.resized();
                s.push(.{ .lifecycle = .{ .state = .surface_ready } });
                s.ack();
            },
            .window_destroyed => {
                // The swapchain and the surface go before the window.
                if (s.gpu) |v| v.detach();
                if (s.native) |n| a.ANativeWindow_release(n);
                s.native = null;
                s.push(.{ .lifecycle = .{ .state = .surface_lost } });
                s.ack();
            },
            .window_resized, .redraw, .config => {
                if (cmd == .config) s.readConfig();
                s.resized();
            },
            .input_created => {
                s.mutex.lockUncancelable(s.io);
                const q = s.pending_input;
                s.mutex.unlock(s.io);
                if (q) |queue| a.AInputQueue_attachLooper(queue, s.looper.?, ident_input, null, null);
                s.input = q;
                s.ack();
            },
            .input_destroyed => {
                if (s.input) |q| a.AInputQueue_detachLooper(q);
                s.input = null;
                s.ack();
            },
            .content_rect => {
                s.mutex.lockUncancelable(s.io);
                const r = s.pending_rect;
                s.mutex.unlock(s.io);
                // Android 11 and later: the insets of WindowInsets. The content
                // rectangle is the whole window of an app that is edge to edge.
                if (s.env != null and s.activity != null and s.activity.?.sdkVersion >= 30) return s.sendInsets();
                const n = s.native orelse return;
                const win = s.window orelse return;
                const w = a.ANativeWindow_getWidth(n);
                const h = a.ANativeWindow_getHeight(n);
                const px = struct {
                    fn f(v: i32, sc: f32) i32 {
                        return @intFromFloat(@round(@as(f32, @floatFromInt(@max(v, 0))) / sc));
                    }
                }.f;
                s.push(.{ .insets = .{
                    .window = win,
                    .safe = .{ .top = px(r.top, s.scale), .left = px(r.left, s.scale), .right = px(w - r.right, s.scale), .bottom = 0 },
                    .keyboard = px(h - r.bottom, s.scale),
                } });
            },
            .low_memory => s.push(.{ .lifecycle = .{ .state = .low_memory } }),
            .query => s.runQuery(),
            .native => {
                s.mutex.lockUncancelable(s.io);
                const evs = s.native_events.toOwnedSlice(s.gpa) catch &.{};
                s.mutex.unlock(s.io);
                defer s.gpa.free(evs);
                for (evs) |e| s.push(.{ .native = .{ .handle = e.handle, .kind = e.kind } });
                s.mutex.lockUncancelable(s.io);
                const mevs = s.menu_events.toOwnedSlice(s.gpa) catch &.{};
                s.mutex.unlock(s.io);
                defer s.gpa.free(mevs);
                for (mevs) |e| s.push(.{ .menu = .{ .window = e.window, .menu = e.menu, .entry = e.entry, .action = e.action } });
            },
        }
    }

    fn readCmds(s: *Android) void {
        var buf: [64]u8 = undefined;
        while (true) {
            var fds = [1]std.posix.pollfd{.{ .fd = s.pipe[0], .events = std.posix.POLL.IN, .revents = 0 }};
            if (std.c.poll(&fds, 1, 0) <= 0) return;
            const n = std.c.read(s.pipe[0], &buf, buf.len);
            if (n <= 0) return;
            for (buf[0..@intCast(n)]) |b| if (b <= @backingInt(Cmd.query)) s.doCmd(@fromBackingInt(b));
        }
    }

    fn readInput(s: *Android) void {
        const q = s.input orelse return;
        var e: ?*a.AInputEvent = null;
        while (a.AInputQueue_getEvent(q, &e) >= 0) {
            const ev = e orelse break;
            if (a.AInputQueue_preDispatchEvent(q, ev) != 0) continue;
            const handled = s.inputEvent(ev);
            a.AInputQueue_finishEvent(q, ev, @intFromBool(handled));
        }
    }

    fn inputEvent(s: *Android, e: *a.AInputEvent) bool {
        const win = s.window orelse return false;
        switch (a.AInputEvent_getType(e)) {
            a.AINPUT_EVENT_TYPE_MOTION => {
                const action = a.AMotionEvent_getAction(e);
                const kind = action & a.AMOTION_EVENT_ACTION_MASK;
                const index: usize = @intCast((action & a.AMOTION_EVENT_ACTION_POINTER_INDEX_MASK) >> a.AMOTION_EVENT_ACTION_POINTER_INDEX_SHIFT);
                const ms: u32 = @truncate(@as(u64, @intCast(@max(@divTrunc(a.AMotionEvent_getEventTime(e), 1_000_000), 0))));
                const count = a.AMotionEvent_getPointerCount(e);
                for (0..count) |i| {
                    const phase: event.TouchPhase = switch (kind) {
                        a.AMOTION_EVENT_ACTION_DOWN, a.AMOTION_EVENT_ACTION_POINTER_DOWN => if (i == index) .began else continue,
                        a.AMOTION_EVENT_ACTION_UP, a.AMOTION_EVENT_ACTION_POINTER_UP => if (i == index) .ended else continue,
                        a.AMOTION_EVENT_ACTION_MOVE => .moved,
                        a.AMOTION_EVENT_ACTION_CANCEL => .cancelled,
                        else => return false,
                    };
                    s.push(.{ .touch = .{
                        .window = win,
                        .id = @bitCast(a.AMotionEvent_getPointerId(e, i)),
                        .phase = phase,
                        .x = a.AMotionEvent_getX(e, i) / s.scale,
                        .y = a.AMotionEvent_getY(e, i) / s.scale,
                        .pressure = a.AMotionEvent_getPressure(e, i),
                        .time_ms = ms,
                    } });
                }
                return true;
            },
            a.AINPUT_EVENT_TYPE_KEY => {
                const code = a.AKeyEvent_getKeyCode(e);
                const meta = a.AKeyEvent_getMetaState(e);
                const shift = meta & 1 != 0;
                const k = @import("android_keys.zig").keysymOf(code, shift) orelse return false;
                var ev: Event = .{ .key = .{
                    .window = win,
                    .keysym = k.sym,
                    .keycode = @bitCast(code),
                    .pressed = a.AKeyEvent_getAction(e) == a.AKEY_EVENT_ACTION_DOWN,
                    .repeat = a.AKeyEvent_getRepeatCount(e) > 0,
                    .mods = .{ .shift = shift, .control = meta & 0x1000 != 0 },
                    .time_ms = 0,
                } };
                if (k.text != 0 and ev.key.pressed) {
                    ev.key.text[0] = k.text;
                    ev.key.text_len = 1;
                }
                s.push(ev);
                return true;
            },
            else => return false,
        }
    }

    // ---- The table of the backend ----

    const vtable: Platform.VTable = .{
        .name = "android",
        .deinit = vDeinit,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
        .textInput = vTextInput,
        .textContext = vTextContext,
        .setOrientation = vSetOrientation,
        .setWindowDark = vSetWindowDark,
        .native = vNative,
        .nativeQuery = vNativeQuery,
        .shareShow = vShareShow,
        .setZoom = vSetZoom,
        .appearance = vAppearance,
        .menuSet = vMenuSet,
        .menuEntrySet = vMenuEntrySet,
        .menuDrop = vMenuDrop,
        .postMenu = vPostMenu,
        .unpostMenu = vUnpostMenu,
    };

    fn vDeinit(ptr: *anyopaque) void {
        const s = self(ptr);
        if (s.gpu) |v| v.deinit();
        s.gpu = null;
        if (s.image) |im| s.gpa.free(im.pixels);
        s.atlas.deinit();
        for (s.opens.items) |t| s.gpa.free(t);
        s.freeImeTexts();
        s.ime_texts.deinit(s.gpa);
        s.opens.deinit(s.gpa);
        s.queue.deinit(s.gpa);
        s.menu_store.deinit();
        if (s.native) |n| a.ANativeWindow_release(n);
    }

    /// The first window is the window of the activity. Another toplevel
    /// gets a window object with no surface: an Android activity has one
    /// window.
    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        const s = self(ptr);
        const w = try s.gpa.create(Window);
        w.* = .{ .size = opts.size, .scale = s.scale };
        if (s.window == null) {
            s.window = w;
            if (s.native != null) {
                w.size = s.logicalSize();
                s.sendInsets();
            }
            s.frame_wanted = true;
        }
        return w;
    }

    fn vDestroyWindow(ptr: *anyopaque, w: *Window) void {
        const s = self(ptr);
        if (s.window == w) s.window = null;
        s.gpa.destroy(w);
    }

    fn vSetTitle(_: *anyopaque, _: *Window, _: []const u8) void {}

    /// The window of the activity has the size of the screen. A request
    /// gives the real size back.
    fn vRequestSize(ptr: *anyopaque, w: *Window, _: geom.Size) void {
        const s = self(ptr);
        if (s.window != w or s.native == null) return;
        const size = s.logicalSize();
        s.push(.{ .resize = .{ .window = w, .size = size } });
    }

    fn vSetMinSize(_: *anyopaque, _: *Window, _: geom.Size) void {}

    fn vRequestFrame(ptr: *anyopaque, w: *Window) void {
        const s = self(ptr);
        if (s.window == w) s.frame_wanted = true;
    }

    fn nowUs(s: *const Android) i64 {
        const t = std.Io.Clock.awake.now(s.io);
        return @intCast(@divFloor(t.toNanoseconds(), 1000));
    }

    fn vNowUs(ptr: *anyopaque) i64 {
        return self(ptr).nowUs();
    }

    fn canDraw(s: *const Android) bool {
        return s.frame_wanted and s.native != null and !s.paused and s.window != null;
    }

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const s = self(ptr);
        if (s.queue.items.len > 0) return;
        var t = timeout_us;
        if (s.canDraw()) {
            const next = s.last_frame_us + frame_us - s.nowUs();
            t = @max(0, if (t) |x| @min(x, next) else next);
        }
        const ms: c_int = if (t) |x| @intCast(@min(@divTrunc(x + 999, 1000), std.math.maxInt(c_int))) else -1;
        s.drain(ms);
    }

    /// Waits for the first native window, at most 5 seconds, so the main
    /// script sees the size of the screen. The ztk thread calls it before
    /// the script.
    pub fn waitWindow(s: *Android) void {
        var n: u32 = 0;
        while (s.native == null and n < 50) : (n += 1) s.drain(100);
    }

    /// Reads the commands and the input that are ready, after a wait of
    /// at most `ms` (-1: no limit) for the first one.
    fn drain(s: *Android, ms: c_int) void {
        var r = a.ALooper_pollOnce(ms, null, null, null);
        while (r >= 0) : (r = a.ALooper_pollOnce(0, null, null, null)) {
            if (r == ident_cmd) s.readCmds() else if (r == ident_input) s.readInput();
        }
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const s = self(ptr);
        // A loop with timers always due runs no wait: the input and the
        // commands are read here too, or the system finds the app stuck.
        s.drain(0);
        s.takeIme();
        try out.appendSlice(gpa, s.queue.items);
        s.queue.clearRetainingCapacity();
        if (s.insets_until_us > s.nowUs()) s.sendInsets();
        if (s.canDraw()) {
            const now = s.nowUs();
            if (now - s.last_frame_us >= frame_us) {
                s.frame_wanted = false;
                s.last_frame_us = now;
                try out.append(gpa, .{ .frame = .{ .window = s.window.?, .time_us = now } });
            }
        }
    }

    fn vTarget(ptr: *anyopaque, _: *Window) rthread.Target {
        return .{ .ctx = self(ptr), .draw = drawFrame, .maps = true };
    }

    /// A system property, or "" when it is not set.
    fn property(name: [*:0]const u8, buf: *[a.prop_value_max]u8) []const u8 {
        const len = a.__system_property_get(name, buf);
        return buf[0..@intCast(@max(len, 0))];
    }

    fn readPrefs(s: *Android) void {
        var buf: [a.prop_value_max]u8 = undefined;
        const r = property("debug.ztk.renderer", &buf);
        s.pref = std.meta.stringToEnum(Pref, r) orelse .auto;
        s.stats_on = std.mem.eql(u8, property("debug.ztk.stats", &buf), "1");
    }

    /// The CPU renderer draws from now on; the log gets the cause.
    fn cpuPath(s: *Android, comptime fmt: []const u8, args: anytype) void {
        s.gpu_off = true;
        if (s.pref == .vulkan) {
            std.log.err("renderer cpu: debug.ztk.renderer is vulkan, and " ++ fmt, args);
        } else {
            std.log.info("renderer cpu: " ++ fmt, args);
        }
    }

    /// The Vulkan renderer with a surface of the window `n`, or null for the CPU path.
    fn useGpu(s: *Android, n: *a.ANativeWindow) ?*vulkan.Vulkan {
        if (!vk_on) {
            if (!s.gpu_off) s.cpuPath("the build has no Vulkan renderer", .{});
            return null;
        }
        if (s.gpu_off) return null;
        if (s.pref == .cpu) {
            s.cpuPath("debug.ztk.renderer is cpu", .{});
            return null;
        }
        if (s.gpu == null) {
            const exts = [_][*:0]const u8{ "VK_KHR_surface", "VK_KHR_android_surface" };
            s.gpu = vulkan.Vulkan.init(s.gpa, .{ .library_name = "libvulkan.so", .instance_extensions = &exts, .swapchain = true }) catch |e| {
                s.cpuPath("Vulkan: {s}: {s}", .{ @errorName(e), vulkan.reason() });
                return null;
            };
            std.log.info("renderer vulkan: {s}", .{s.gpu.?.deviceName()});
        }
        const v = s.gpu.?;
        if (!v.attached()) v.attachAndroid(n) catch |e| {
            s.stopGpu(e);
            return null;
        };
        return v;
    }

    /// Closes Vulkan after a failure: the CPU renderer draws the next frames.
    fn stopGpu(s: *Android, e: anyerror) void {
        s.cpuPath("Vulkan failed: {s}: {s}", .{ @errorName(e), vulkan.reason() });
        if (s.gpu) |v| v.deinit();
        s.gpu = null;
    }

    fn countFrame(s: *Android, t0: i64) void {
        if (!s.stats_on) return;
        const dt = s.nowUs() - t0;
        s.stat_n += 1;
        s.stat_sum += dt;
        s.stat_max = @max(s.stat_max, dt);
        if (s.stat_n < 120) return;
        const mean = @as(f64, @floatFromInt(s.stat_sum)) / @as(f64, @floatFromInt(s.stat_n)) / 1000.0;
        const most = @as(f64, @floatFromInt(s.stat_max)) / 1000.0;
        const r = if (s.gpu != null) "vulkan" else "cpu";
        const turns = if (s.gpu) |v| v.turns() else 0;
        std.log.info("frames: {s}, {d} frames, draw {d:.2} ms mean, {d:.2} ms most, turns {d}", .{ r, s.stat_n, mean, most, turns });
        s.stat_n = 0;
        s.stat_sum = 0;
        s.stat_max = 0;
    }

    /// Draws the scene with Vulkan into the swapchain of the native window,
    /// or with the CPU renderer into the buffer of the window. It runs on
    /// the ztk thread (inline draws).
    fn drawFrame(ctx: *anyopaque, frame: *const @import("../scene.zig").Frame) anyerror!void {
        const s: *Android = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try s.atlas.applyPatch(p);
        const n = s.native orelse return;
        if (s.paused) return;
        const sc = &frame.scene;
        if (sc.width == 0 or sc.height == 0) return;
        if (s.pref == null) s.readPrefs();
        const t0 = s.nowUs();
        defer s.countFrame(t0);
        if (s.useGpu(n)) |v| {
            v.syncExternals(&s.atlas);
            if (v.present(sc, &s.atlas)) |_| return else |e| s.stopGpu(e);
        }
        const need = @as(usize, sc.width) * sc.height * 4;
        if (s.image == null or s.image.?.pixels.len != need or s.image.?.width != sc.width) {
            if (s.image) |im| s.gpa.free(im.pixels);
            s.image = null;
            s.image = .{ .width = sc.width, .height = sc.height, .pixels = try s.gpa.alloc(u8, need) };
        }
        cpu.render(sc, &s.atlas, &s.image.?);
        _ = a.ANativeWindow_setBuffersGeometry(n, @intCast(sc.width), @intCast(sc.height), a.WINDOW_FORMAT_RGBA_8888);
        var buf: a.ANativeWindow_Buffer = undefined;
        if (a.ANativeWindow_lock(n, &buf, null) != 0) return;
        defer _ = a.ANativeWindow_unlockAndPost(n);
        const bits: [*]u8 = @ptrCast(buf.bits orelse return);
        const rows: usize = @intCast(@min(buf.height, @as(i32, @intCast(sc.height))));
        const cols: usize = @intCast(@min(buf.width, @as(i32, @intCast(sc.width))));
        const src = s.image.?.pixels;
        for (0..rows) |y| {
            @memcpy(bits[y * @as(usize, @intCast(buf.stride)) * 4 ..][0 .. cols * 4], src[y * sc.width * 4 ..][0 .. cols * 4]);
        }
    }

    /// `wm attributes -zoom`: the window keeps its pixels, and its scale
    /// is the density times the factor, so its logical size divides by
    /// the factor. The insets go to the core again in the new units.
    fn vSetZoom(ptr: *anyopaque, w: *Window, f: f32) void {
        const s = self(ptr);
        if (s.window != w) return;
        // With no surface yet, the zoom waits for `resized`.
        if (s.native == null) {
            s.zoom = f;
            s.scale = s.base_scale * f;
            w.scale = s.scale;
            return;
        }
        s.zoom = f;
        s.scale = s.base_scale * f;
        s.resized();
        s.push(.{ .scale = .{ .window = w, .scale = s.scale } });
        s.last_insets = .{ -1, -1, -1, -1, -1 };
        s.sendInsets();
    }

    /// The core gives the dark mode of the window: the icons of the system
    /// bars follow it.
    fn vSetWindowDark(ptr: *anyopaque, _: *Window, dark: bool) void {
        const s = self(ptr);
        s.mutex.lockUncancelable(s.io);
        s.bars_dark = dark;
        s.mutex.unlock(s.io);
        s.requestUi(ui_bars);
    }

    /// `Activity.setRequestedOrientation` through JNI: unspecified (-1),
    /// sensorLandscape (6), or sensorPortrait (7).
    fn vSetOrientation(ptr: *anyopaque, _: *Window, o: plat.Orientation) void {
        const s = self(ptr);
        s.orientation = o;
        s.applyOrientation();
    }

    /// Gives the activity of now the orientation of `wm attributes`; a
    /// new activity (`adopt`) gets it again.
    fn applyOrientation(s: *Android) void {
        const env = s.env orelse return;
        const value: i32 = switch (s.orientation) {
            .any => -1,
            .landscape => 6,
            .portrait => 7,
        };
        const act = (s.activity orelse return).clazz;
        const cls = s.jfn(*const fn (*a.JNIEnv, a.jobject) callconv(.c) a.jobject, a.jni.GetObjectClass)(env, act);
        defer s.jdelete(cls);
        const mid = s.jfn(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetMethodID)(env, cls, "setRequestedOrientation", "(I)V");
        if (s.jfailed() or mid == null) return;
        const args = [1]a.jvalue{.{ .i = value }};
        s.jfn(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) void, a.jni.CallVoidMethodA)(env, act, mid, &args);
        _ = s.jfailed();
    }

    const ui_keyboard: u8 = 1;
    const ui_bars: u8 = 2;
    const ui_views: u8 = 4;
    const ui_menu: u8 = 8;
    /// The text of the focused widget changed: the keyboard reads it again.
    const ui_text: u8 = 16;
    /// The web views of `ztk::webview` have work (`web_run`).
    const ui_web: u8 = 32;

    /// A request of `ztk::android::_view` from the ztk thread to the main
    /// thread. The main thread fills `out` and `ok` and sets `done`.
    const ViewReq = struct {
        args: []const []const u8,
        out: std.ArrayListUnmanaged(u8) = .empty,
        ok: bool = false,
        done: bool = false,
        taken: bool = false,
    };

    /// A question of a view from the main thread to the script on the ztk
    /// thread. The ztk thread fills `out` and `ok` and sets `done`.
    const QueryReq = struct {
        handle: u32,
        args: []const []const u8,
        out: std.ArrayListUnmanaged(u8) = .empty,
        ok: bool = false,
        done: bool = false,
        taken: bool = false,
    };

    /// `Platform.shareShow`: the chooser of the system, on the ztk thread.
    fn vShareShow(ptr: *anyopaque, _: ?*Window, _: geom.Rect, items: plat.ShareItems) plat.ShareResult {
        const s = self(ptr);
        const env = s.env orelse return .failed;
        const act = s.activity orelse return .failed;
        const r = android_share.show(.{ .env = env }, s.gpa, act.clazz, items);
        if (r == .ok) s.push(.{ .shared = .{ .status = .shown } });
        return r;
    }

    /// `Platform.nativeQuery`: the answer function of the script, which
    /// the views ask through the ztk thread.
    fn vNativeQuery(ptr: *anyopaque, q: plat.NativeQuery) void {
        const s = self(ptr);
        s.query_fn = q;
        s.views.asker = .{ .f = askScript, .ctx = s };
    }

    /// The main thread: asks the script a question of a view and waits.
    /// While it waits it runs the requests of the views that the script
    /// makes in its answer (the cell of a row), or both threads would wait.
    fn askScript(ctx: *anyopaque, gpa: std.mem.Allocator, handle: u32, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const s: *Android = @ptrCast(@alignCast(ctx));
        if (s.query_fn == null) return false;
        var req: QueryReq = .{ .handle = handle, .args = args };
        defer req.out.deinit(s.gpa);
        // A question of the adapter waits 250 ms for the thread of ztk, so
        // a busy script makes the rows late and Android shows no "isn't
        // responding". While a list waits for its late reload, the next
        // questions of the adapter do not wait.
        const limit = s.views.limit;
        const deadline: std.Io.Clock.Timestamp = .fromNow(s.io, .{ .raw = .fromMilliseconds(250), .clock = .awake });
        s.mutex.lockUncancelable(s.io);
        if (!s.running or (limit and s.late_list != 0)) {
            if (limit and s.late_list != 0) s.views.missed = true;
            s.mutex.unlock(s.io);
            return false;
        }
        s.query_req = &req;
        // The ztk thread can wait on the condition for a request of this
        // thread: it wakes and answers there.
        s.cond.broadcast(s.io);
        s.mutex.unlock(s.io);
        const b = [1]u8{@backingInt(Cmd.query)};
        _ = std.c.write(s.pipe[1], &b, 1);
        s.mutex.lockUncancelable(s.io);
        while (!req.done) {
            if (s.view_req) |r| if (!r.taken) {
                s.mutex.unlock(s.io);
                s.runViewRequest();
                s.mutex.lockUncancelable(s.io);
                continue;
            };
            // Once the thread of ztk takes the question, the answer runs
            // in the limits of the script, and this thread waits for it.
            if (limit and !req.taken) {
                s.cond.waitTimeout(s.io, &s.mutex, .{ .deadline = deadline }) catch {
                    if (!req.taken and !req.done) {
                        s.query_req = null;
                        s.late_list = handle;
                        s.views.missed = true;
                        s.mutex.unlock(s.io);
                        return false;
                    }
                };
                continue;
            }
            s.cond.waitUncancelable(s.io, &s.mutex);
        }
        s.mutex.unlock(s.io);
        out.appendSlice(gpa, req.out.items) catch return false;
        return req.ok;
    }

    /// The ztk thread: answers the question that waits, if any.
    fn runQuery(s: *Android) void {
        // The question and the late list in one look, so a question that
        // the main thread takes back at that moment leaves its list here.
        // The reload of a late list is a request of this thread, so it
        // waits while a request of this thread waits for the main thread
        // (this function runs in that wait too); the byte of the question
        // stays in the pipe for the event loop.
        s.mutex.lockUncancelable(s.io);
        var late: u32 = 0;
        if (s.view_req == null) {
            late = s.late_list;
            s.late_list = 0;
        }
        var req = s.query_req;
        if (req) |r| {
            if (r.taken) req = null else r.taken = true;
        }
        s.mutex.unlock(s.io);
        if (req) |r| {
            const q = s.query_fn.?;
            r.ok = q.f(q.ctx, s.gpa, r.handle, r.args, &r.out);
            s.mutex.lockUncancelable(s.io);
            r.done = true;
            if (s.query_req == r) s.query_req = null;
            s.cond.broadcast(s.io);
            s.mutex.unlock(s.io);
        }
        if (late != 0) {
            // The list asked when this thread was busy: it asks again now.
            var b: [16]u8 = undefined;
            var out: std.ArrayListUnmanaged(u8) = .empty;
            defer out.deinit(s.gpa);
            _ = vNative(s, s.gpa, &.{ "reload", std.fmt.bufPrint(&b, "{d}", .{late}) catch unreachable }, &out);
        }
    }

    /// An event of a native view, from the main thread to the ztk thread.
    const NativeEv = struct { handle: u32, kind: @import("../base/event.zig").NativeEvent };

    /// `Platform.native`, on the ztk thread: the main thread runs the
    /// request, and this thread waits for it.
    fn vNative(ptr: *anyopaque, gpa: std.mem.Allocator, args: []const []const u8, out: *std.ArrayListUnmanaged(u8)) bool {
        const s = self(ptr);
        if (s.ui_pipe[1] < 0) {
            out.appendSlice(gpa, "no main thread for the native views") catch {};
            return false;
        }
        var req: ViewReq = .{ .args = args };
        defer req.out.deinit(s.gpa);
        s.mutex.lockUncancelable(s.io);
        // A request of this thread can wait already: the answer to a
        // question (the cell of a row) makes requests while the main thread
        // has not taken the first one yet. The main thread runs the new one
        // first, and the first one comes back after it.
        const prev = s.view_req;
        s.view_req = &req;
        // The main thread can wait on the condition for an answer of this
        // thread: it wakes and runs the request there.
        s.cond.broadcast(s.io);
        s.ui_want |= ui_views;
        s.mutex.unlock(s.io);
        const b = [1]u8{1};
        _ = std.c.write(s.ui_pipe[1], &b, 1);
        s.mutex.lockUncancelable(s.io);
        while (!req.done) {
            // The main thread can ask this thread a question while it runs
            // the request (a list asks for its rows): answer it here.
            if (s.query_req) |q| if (!q.taken) {
                s.mutex.unlock(s.io);
                s.runQuery();
                s.mutex.lockUncancelable(s.io);
                continue;
            };
            s.cond.waitUncancelable(s.io, &s.mutex);
        }
        if (prev) |p| if (!p.done and s.view_req == null) {
            s.view_req = p;
            s.cond.broadcast(s.io);
        };
        s.mutex.unlock(s.io);
        out.appendSlice(gpa, req.out.items) catch return false;
        return req.ok;
    }

    /// A change of the configuration, on the main thread: the native views
    /// take the colors of a new dark mode.
    pub fn viewsConfig(s: *Android, act: *a.ANativeActivity) void {
        const env = act.env orelse return;
        s.views.schemeChanged(.{ .env = @ptrCast(@alignCast(env)) });
    }

    /// The main thread: runs the request of the views that waits, if any.
    fn runViewRequest(s: *Android) void {
        s.mutex.lockUncancelable(s.io);
        const req = s.view_req;
        if (req) |r| {
            if (r.taken) {
                s.mutex.unlock(s.io);
                return;
            }
            r.taken = true;
        }
        const act = s.activity;
        s.mutex.unlock(s.io);
        const r = req orelse return;
        if (act) |x| {
            const j: views_jni.J = .{ .env = @ptrCast(@alignCast(x.env.?)) };
            r.ok = s.views.request(j, x.clazz, r.args, &r.out);
        } else {
            r.out.appendSlice(s.gpa, "the app has no activity now") catch {};
            r.ok = false;
        }
        s.mutex.lockUncancelable(s.io);
        r.done = true;
        // A request of the answer to a question can come during this one.
        if (s.view_req == r) s.view_req = null;
        s.cond.broadcast(s.io);
        s.mutex.unlock(s.io);
    }

    /// The sink of the views, on the main thread: the event goes to the
    /// ztk thread, which gives it to the core.
    fn viewEvent(ctx: *anyopaque, handle: u32, kind: @import("../base/event.zig").NativeEvent) void {
        const s: *Android = @ptrCast(@alignCast(ctx));
        s.mutex.lockUncancelable(s.io);
        s.native_events.append(s.gpa, .{ .handle = handle, .kind = kind }) catch {};
        const running = s.running;
        s.mutex.unlock(s.io);
        // The byte goes with no change of `done`: this can run inside a
        // `send` that waits for the ack of another command.
        if (running) {
            const b = [1]u8{@backingInt(Cmd.native)};
            _ = std.c.write(s.pipe[1], &b, 1);
        }
    }

    /// Asks the main thread for a change of the views of the activity.
    fn requestUi(s: *Android, what: u8) void {
        if (s.ui_pipe[1] < 0) return;
        s.mutex.lockUncancelable(s.io);
        s.ui_want |= what;
        s.mutex.unlock(s.io);
        const b = [1]u8{1};
        _ = std.c.write(s.ui_pipe[1], &b, 1);
    }

    /// The main thread: a request for the soft keyboard or the system bars
    /// came on `ui_pipe`.
    fn uiCallback(fd: c_int, _: c_int, data: ?*anyopaque) callconv(.c) c_int {
        const s: *Android = @ptrCast(@alignCast(data orelse return 0));
        var b: [16]u8 = undefined;
        _ = std.c.read(fd, &b, b.len);
        s.mutex.lockUncancelable(s.io);
        const want = s.ui_want;
        s.ui_want = 0;
        const on = s.keyboard_on;
        const dark = s.bars_dark orelse s.dark;
        const act = s.activity;
        s.mutex.unlock(s.io);
        if (want & ui_views != 0) s.runViewRequest();
        const x = act orelse return 1;
        if (want & ui_menu != 0) s.runMenus(x);
        if (want & ui_keyboard != 0) showKeyboard(x, on);
        if (want & ui_text != 0) notifyKeyboard(x);
        if (want & ui_bars != 0) applyBars(x, dark);
        if (want & ui_web != 0) if (web_run) |f| f(.{ .env = @ptrCast(@alignCast(x.env.?)) }, x.clazz);
        return 1;
    }

    /// Gives the status bar and the navigation bar dark icons over a
    /// light window, and light icons over a dark one, on the main thread:
    /// the flags SYSTEM_UI_FLAG_LIGHT_STATUS_BAR (0x2000) and
    /// SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR (0x10) of the decor view. The
    /// app draws under the bars, so their icons are over its background.
    fn applyBars(act: *a.ANativeActivity, dark: bool) void {
        const j: MainJni = .{ .env = @ptrCast(@alignCast(act.env orelse return)) };
        const win = j.object(act.clazz, "getWindow", "()Landroid/view/Window;", &.{});
        defer j.delete(win);
        const decor = j.object(win, "getDecorView", "()Landroid/view/View;", &.{});
        defer j.delete(decor);
        if (decor == null) return;
        const light: i32 = 0x2000 | 0x10;
        const flags = j.int(decor, "getSystemUiVisibility", "()I", &.{});
        const new = if (dark) flags & ~light else flags | light;
        if (new != flags) j.call(decor, "setSystemUiVisibility", "(I)V", &.{.{ .i = new }});
    }

    /// Shows or hides the soft keyboard for the view of the window, on the
    /// main thread. `ANativeActivity_showSoftInput` has no effect on Android
    /// 13 and later, because no view of the activity has the focus. So the
    /// decor view of the window gets the focus in touch mode, and
    /// `InputMethodManager.showSoftInput` shows the keyboard for it. The
    /// view is no text editor, so the keyboard sends key events.
    fn showKeyboard(act: *a.ANativeActivity, on: bool) void {
        const j: MainJni = .{ .env = @ptrCast(@alignCast(act.env orelse return)) };
        const win = j.object(act.clazz, "getWindow", "()Landroid/view/Window;", &.{});
        defer j.delete(win);
        const decor = j.object(win, "getDecorView", "()Landroid/view/View;", &.{});
        defer j.delete(decor);
        const name = j.fun(*const fn (*a.JNIEnv, [*:0]const u8) callconv(.c) a.jobject, a.jni.NewStringUTF)(j.env, "input_method");
        defer j.delete(name);
        const imm = j.object(act.clazz, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = name }});
        defer j.delete(imm);
        if (decor == null or imm == null) return;
        // The native views cover the Tk surface: the focus of Tk is hidden.
        if (on and android_views.coversTk()) return;
        if (on) {
            // The view of the keyboard (android/ime.zig) is a text editor;
            // the decor view, for an APK with no dex, gives key events only.
            const v = imc.fieldView(.{ .env = @ptrCast(j.env) }, act.clazz) orelse decor;
            j.call(v, "setFocusableInTouchMode", "(Z)V", &.{.{ .i = 1 }});
            _ = j.boolean(v, "requestFocus", "()Z", &.{});
            j.call(imm, "restartInput", "(Landroid/view/View;)V", &.{.{ .l = v }});
            _ = j.boolean(imm, "showSoftInput", "(Landroid/view/View;I)Z", &.{ .{ .l = v }, .{ .i = 0 } });
        } else {
            const token = j.object(decor, "getWindowToken", "()Landroid/os/IBinder;", &.{});
            defer j.delete(token);
            _ = j.boolean(imm, "hideSoftInputFromWindow", "(Landroid/os/IBinder;I)Z", &.{ .{ .l = token }, .{ .i = 0 } });
        }
    }

    /// Gives the keyboard the cursor of the new text, on the main thread.
    fn notifyKeyboard(act: *a.ANativeActivity) void {
        const j: MainJni = .{ .env = @ptrCast(@alignCast(act.env orelse return)) };
        const name = j.fun(*const fn (*a.JNIEnv, [*:0]const u8) callconv(.c) a.jobject, a.jni.NewStringUTF)(j.env, "input_method");
        defer j.delete(name);
        const imm = j.object(act.clazz, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = name }});
        defer j.delete(imm);
        if (imm != null) imc.notify(.{ .env = @ptrCast(j.env) }, imm);
    }

    /// Calls of Java with the JNIEnv of the main thread. A Java exception
    /// is cleared and gives null or false.
    const MainJni = struct {
        env: *a.JNIEnv,

        fn fun(j: MainJni, comptime T: type, comptime index: usize) T {
            return @ptrCast(@alignCast(j.env.*[index].?));
        }
        fn failed(j: MainJni) bool {
            if (j.fun(*const fn (*a.JNIEnv) callconv(.c) u8, a.jni.ExceptionCheck)(j.env) == 0) return false;
            j.fun(*const fn (*a.JNIEnv) callconv(.c) void, a.jni.ExceptionClear)(j.env);
            return true;
        }
        fn delete(j: MainJni, o: a.jobject) void {
            if (o != null) j.fun(*const fn (*a.JNIEnv, a.jobject) callconv(.c) void, a.jni.DeleteLocalRef)(j.env, o);
        }
        fn method(j: MainJni, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8) a.jmethodID {
            if (obj == null) return null;
            const cls = j.fun(*const fn (*a.JNIEnv, a.jobject) callconv(.c) a.jobject, a.jni.GetObjectClass)(j.env, obj);
            defer j.delete(cls);
            const mid = j.fun(*const fn (*a.JNIEnv, a.jobject, [*:0]const u8, [*:0]const u8) callconv(.c) a.jmethodID, a.jni.GetMethodID)(j.env, cls, name, sig);
            if (j.failed()) return null;
            return mid;
        }
        fn object(j: MainJni, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) a.jobject {
            const mid = j.method(obj, name, sig) orelse return null;
            const r = j.fun(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) a.jobject, a.jni.CallObjectMethodA)(j.env, obj, mid, args.ptr);
            if (j.failed()) return null;
            return r;
        }
        fn boolean(j: MainJni, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) bool {
            const mid = j.method(obj, name, sig) orelse return false;
            const r = j.fun(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) u8, a.jni.CallBooleanMethodA)(j.env, obj, mid, args.ptr);
            return !j.failed() and r != 0;
        }
        fn int(j: MainJni, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) i32 {
            const mid = j.method(obj, name, sig) orelse return 0;
            const r = j.fun(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) i32, a.jni.CallIntMethodA)(j.env, obj, mid, args.ptr);
            return if (j.failed()) 0 else r;
        }
        fn call(j: MainJni, obj: a.jobject, name: [*:0]const u8, sig: [*:0]const u8, args: []const a.jvalue) void {
            const mid = j.method(obj, name, sig) orelse return;
            j.fun(*const fn (*a.JNIEnv, a.jobject, a.jmethodID, [*]const a.jvalue) callconv(.c) void, a.jni.CallVoidMethodA)(j.env, obj, mid, args.ptr);
            _ = j.failed();
        }
    };

    fn vTextContext(ptr: *anyopaque, _: *Window, before: []const u8, after: []const u8) void {
        const s = self(ptr);
        if (imc.setContext(before, after)) s.requestUi(ui_text);
    }

    /// The edits of the soft keyboard (android/ime.zig) as events. Their
    /// texts live until the next poll.
    fn takeIme(s: *Android) void {
        const win = s.window orelse return;
        s.freeImeTexts();
        var acts: std.ArrayListUnmanaged(textdoc.Action) = .empty;
        defer acts.deinit(imc.allocator);
        const returns = imc.take(&acts);
        for (acts.items) |act| switch (act) {
            .commit => |t| {
                s.ime_texts.append(s.gpa, t) catch continue;
                s.push(.{ .commit = .{ .window = win, .text = t } });
            },
            .preedit => |p| {
                s.ime_texts.append(s.gpa, p.text) catch continue;
                s.push(.{ .preedit = .{ .window = win, .text = p.text, .caret = p.caret } });
            },
            .delete => |n| s.push(.{ .delete_surrounding = .{ .window = win, .before = n, .after = 0 } }),
            .move => |n| s.push(.{ .cursor_move = .{ .window = win, .offset = n } }),
        };
        var r: u32 = 0;
        while (r < returns) : (r += 1) {
            var ev: Event = .{ .key = .{ .window = win, .keysym = 0xff0d, .keycode = 66, .pressed = true, .repeat = false, .mods = .{}, .time_ms = 0 } };
            ev.key.text[0] = '\r';
            ev.key.text_len = 1;
            s.push(ev);
            ev.key.pressed = false;
            ev.key.text_len = 0;
            s.push(ev);
        }
    }

    fn freeImeTexts(s: *Android) void {
        for (s.ime_texts.items) |t| imc.allocator.free(t);
        s.ime_texts.clearRetainingCapacity();
    }

    fn vTextInput(ptr: *anyopaque, _: *Window, on: bool, _: geom.Rect) void {
        const s = self(ptr);
        // The view of a native activity is no text editor, so the show is
        // forced (ANATIVEACTIVITY_SHOW_SOFT_INPUT_FORCED).
        if (s.ui_pipe[1] < 0) {
            const act = s.activity orelse return;
            if (on) a.ANativeActivity_showSoftInput(act, 2) else a.ANativeActivity_hideSoftInput(act, 0);
        } else {
            s.mutex.lockUncancelable(s.io);
            s.keyboard_on = on;
            s.mutex.unlock(s.io);
            s.requestUi(ui_keyboard);
        }
        // The window keeps its size when the keyboard opens: the insets
        // go to the core from the next polls.
        s.insets_until_us = s.nowUs() + 1_000_000;
    }

    fn vAppearance(ptr: *anyopaque) plat.Appearance {
        return .{ .dark = self(ptr).dark, .font_scale = self(ptr).font_scale };
    }

    // ---- The native menus (`android/menus.zig`) ----

    fn vMenuSet(ptr: *anyopaque, menu: *const plat.Menu) void {
        self(ptr).menu_store.set(menu);
    }

    fn vMenuEntrySet(ptr: *anyopaque, id: plat.MenuId, index: u32, entry: *const plat.MenuEntry) void {
        self(ptr).menu_store.setEntry(id, index, entry);
    }

    fn vMenuDrop(ptr: *anyopaque, id: plat.MenuId) void {
        self(ptr).menu_store.drop(id);
    }

    /// The entry hint is ignored, as on Windows: `PopupMenu` puts its
    /// first item at the point.
    fn vPostMenu(ptr: *anyopaque, w: *Window, id: plat.MenuId, at: geom.Point, _: i32) void {
        const s = self(ptr);
        const x = @as(f32, @floatFromInt(at.x)) * s.scale;
        const y = @as(f32, @floatFromInt(at.y)) * s.scale;
        const p = s.menu_store.post(w, id, x, y) orelse return;
        s.mutex.lockUncancelable(s.io);
        const old = s.menu_post;
        s.menu_post = p;
        if (s.menu_unpost == id) s.menu_unpost = 0;
        s.mutex.unlock(s.io);
        if (old) |o| o.deinit();
        s.requestUi(ui_menu);
    }

    fn vUnpostMenu(ptr: *anyopaque, id: plat.MenuId) void {
        const s = self(ptr);
        s.mutex.lockUncancelable(s.io);
        // A post that the main thread has not shown yet goes away.
        var gone: ?*android_menus.Post = null;
        if (s.menu_post) |p| if (p.root == id) {
            gone = p;
            s.menu_post = null;
        };
        if (gone == null) s.menu_unpost = id;
        s.mutex.unlock(s.io);
        if (gone) |p| p.deinit() else s.requestUi(ui_menu);
    }

    /// The main thread: closes and shows the menus that the ztk thread asked for.
    fn runMenus(s: *Android, act: *a.ANativeActivity) void {
        s.mutex.lockUncancelable(s.io);
        const p = s.menu_post;
        const gone = s.menu_unpost;
        s.menu_post = null;
        s.menu_unpost = 0;
        s.mutex.unlock(s.io);
        const env = act.env orelse {
            if (p) |x| x.deinit();
            return;
        };
        const j: views_jni.J = .{ .env = @ptrCast(@alignCast(env)) };
        if (gone != 0) android_menus.hide(j, gone);
        if (p) |x| android_menus.show(j, act.clazz, x, .{ .ctx = s, .f = menuEvent });
    }

    /// The sink of the menus, on the main thread.
    fn menuEvent(ctx: *anyopaque, ev: android_menus.Ev) void {
        const s: *Android = @ptrCast(@alignCast(ctx));
        s.mutex.lockUncancelable(s.io);
        s.menu_events.append(s.gpa, ev) catch {};
        const running = s.running;
        s.mutex.unlock(s.io);
        if (running) {
            const b = [1]u8{@backingInt(Cmd.native)};
            _ = std.c.write(s.pipe[1], &b, 1);
        }
    }
};
