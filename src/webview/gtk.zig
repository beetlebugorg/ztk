//! The engine of `ztk::webview` on Linux: WebKitGTK, opened at run time
//! with `dlopen` (ztk#1809). The program links no library of GTK or
//! WebKit, so a system with no WebKitGTK still runs ztk, and the
//! widget gives an error at its create.
//!
//! The backends of ztk on Linux (Wayland, X11, the direct backend) run
//! no main loop of GLib, and a Wayland surface of GTK cannot be a child
//! of a surface of ztk. So WebKit draws each page into a
//! `GtkOffscreenWindow`, on a thread of its own that runs the main loop
//! of GLib:
//!
//!   - `open` loads `libwebkit2gtk-4.1.so.0` (or 4.0) and its symbols,
//!     and starts the thread at the first view. The thread calls
//!     `gtk_init_check` and `g_main_loop_run`.
//!   - Each call of the main thread is a command that
//!     `g_main_context_invoke` gives to the loop of GLib. A command
//!     owns its copies of the texts.
//!   - Each signal of WebKit (the messages of the bridge, the load, the
//!     title, the URL, a navigation) goes to `hub.push`, which wakes the
//!     main thread of the app at once.
//!   - At each damage of the offscreen window an idle source of a lower
//!     priority than the redraw of GTK copies the surface of cairo into
//!     the frame of the view, with the colors of premultiplied BGRA
//!     turned into straight RGBA. One `.frame` message goes to the hub
//!     until the main thread takes the frame, so a run of damages gives
//!     one paint of ztk.
//!   - The input of the widget goes to the page as `GdkEvent`s that
//!     `gtk_main_do_event` delivers, with the window of the web view.
//!
//! The page draws at the scale of ztk: the offscreen window has the
//! size in device pixels, and the zoom level of WebKit is the scale,
//! so a CSS pixel of the page is a logical pixel of ztk.
//!
//! A static program of musl has no `dlopen` of a glibc library, so
//! `open` fails there.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const hub = @import("hub.zig");

pub const supported = builtin.os.tag == .linux and builtin.abi.isGnu() and !builtin.cpu.arch.isWasm();

const gpa = std.heap.c_allocator;

const P = ?*anyopaque;
const GCallback = *const anyopaque;

/// The functions of GLib, GTK 3, cairo, and WebKitGTK, by their names.
const Fns = struct {
    g_main_context_invoke: *const fn (P, *const fn (P) callconv(.c) c_int, P) callconv(.c) void,
    g_main_loop_new: *const fn (P, c_int) callconv(.c) P,
    g_main_context_default: *const fn () callconv(.c) P,
    g_main_context_acquire: *const fn (P) callconv(.c) c_int,
    g_main_loop_run: *const fn (P) callconv(.c) void,
    g_idle_add_full: *const fn (c_int, *const fn (P) callconv(.c) c_int, P, P) callconv(.c) c_uint,
    g_signal_connect_data: *const fn (P, [*:0]const u8, GCallback, P, P, c_int) callconv(.c) c_ulong,
    g_object_ref: *const fn (P) callconv(.c) P,
    g_object_unref: *const fn (P) callconv(.c) void,
    g_free: *const fn (P) callconv(.c) void,
    gtk_init_check: *const fn (?*c_int, P) callconv(.c) c_int,
    gtk_offscreen_window_new: *const fn () callconv(.c) P,
    gtk_offscreen_window_get_surface: *const fn (P) callconv(.c) P,
    gtk_window_resize: *const fn (P, c_int, c_int) callconv(.c) void,
    gtk_widget_set_size_request: *const fn (P, c_int, c_int) callconv(.c) void,
    gtk_container_add: *const fn (P, P) callconv(.c) void,
    gtk_widget_show_all: *const fn (P) callconv(.c) void,
    gtk_widget_destroy: *const fn (P) callconv(.c) void,
    gtk_widget_get_window: *const fn (P) callconv(.c) P,
    gtk_widget_grab_focus: *const fn (P) callconv(.c) void,
    gtk_main_do_event: *const fn (P) callconv(.c) void,
    gdk_event_new: *const fn (c_int) callconv(.c) P,
    gdk_event_free: *const fn (P) callconv(.c) void,
    gdk_event_set_device: *const fn (P, P) callconv(.c) void,
    gdk_display_get_default: *const fn () callconv(.c) P,
    gdk_display_get_default_seat: *const fn (P) callconv(.c) P,
    gdk_seat_get_pointer: *const fn (P) callconv(.c) P,
    gdk_seat_get_keyboard: *const fn (P) callconv(.c) P,
    gdk_keymap_get_for_display: *const fn (P) callconv(.c) P,
    gdk_keymap_get_entries_for_keyval: *const fn (P, c_uint, *?[*]KeymapKey, *c_int) callconv(.c) c_int,
    cairo_surface_flush: *const fn (P) callconv(.c) void,
    cairo_image_surface_get_data: *const fn (P) callconv(.c) ?[*]u8,
    cairo_image_surface_get_width: *const fn (P) callconv(.c) c_int,
    cairo_image_surface_get_height: *const fn (P) callconv(.c) c_int,
    cairo_image_surface_get_stride: *const fn (P) callconv(.c) c_int,
    webkit_get_major_version: *const fn () callconv(.c) c_uint,
    webkit_get_minor_version: *const fn () callconv(.c) c_uint,
    webkit_get_micro_version: *const fn () callconv(.c) c_uint,
    webkit_user_content_manager_new: *const fn () callconv(.c) P,
    webkit_user_content_manager_register_script_message_handler: *const fn (P, [*:0]const u8) callconv(.c) c_int,
    webkit_user_content_manager_add_script: *const fn (P, P) callconv(.c) void,
    webkit_user_script_new: *const fn ([*:0]const u8, c_int, c_int, P, P) callconv(.c) P,
    webkit_user_script_unref: *const fn (P) callconv(.c) void,
    webkit_web_view_new_with_user_content_manager: *const fn (P) callconv(.c) P,
    webkit_web_view_load_uri: *const fn (P, [*:0]const u8) callconv(.c) void,
    webkit_web_view_load_html: *const fn (P, [*:0]const u8, ?[*:0]const u8) callconv(.c) void,
    webkit_web_view_run_javascript: *const fn (P, [*:0]const u8, P, P, P) callconv(.c) void,
    webkit_web_view_go_back: *const fn (P) callconv(.c) void,
    webkit_web_view_go_forward: *const fn (P) callconv(.c) void,
    webkit_web_view_reload: *const fn (P) callconv(.c) void,
    webkit_web_view_stop_loading: *const fn (P) callconv(.c) void,
    webkit_web_view_get_uri: *const fn (P) callconv(.c) ?[*:0]const u8,
    webkit_web_view_get_title: *const fn (P) callconv(.c) ?[*:0]const u8,
    webkit_web_view_set_zoom_level: *const fn (P, f64) callconv(.c) void,
    webkit_web_view_get_settings: *const fn (P) callconv(.c) P,
    webkit_web_view_set_background_color: *const fn (P, *const Rgba) callconv(.c) void,
    webkit_settings_set_enable_developer_extras: *const fn (P, c_int) callconv(.c) void,
    webkit_javascript_result_get_js_value: *const fn (P) callconv(.c) P,
    jsc_value_to_string: *const fn (P) callconv(.c) ?[*:0]u8,
    webkit_navigation_policy_decision_get_navigation_action: *const fn (P) callconv(.c) P,
    webkit_navigation_action_get_request: *const fn (P) callconv(.c) P,
    webkit_uri_request_get_uri: *const fn (P) callconv(.c) ?[*:0]const u8,
    webkit_policy_decision_use: *const fn (P) callconv(.c) void,
    webkit_policy_decision_ignore: *const fn (P) callconv(.c) void,
};

/// `webkit_web_view_evaluate_javascript` of WebKitGTK 2.40, in place of
/// the older `run_javascript` when the library has it.
const EvalFn = *const fn (P, [*]const u8, isize, P, P, P, P, P) callconv(.c) void;

const KeymapKey = extern struct { keycode: c_uint, group: c_int, level: c_int };
const Rgba = extern struct { r: f64, g: f64, b: f64, a: f64 };

// The events of GDK 3 (gdk/gdkevents.h), with the layout of C.
const EvButton = extern struct { type: c_int, window: P, send_event: i8, time: u32, x: f64, y: f64, axes: ?*f64, state: c_uint, button: c_uint, device: P, x_root: f64, y_root: f64 };
const EvMotion = extern struct { type: c_int, window: P, send_event: i8, time: u32, x: f64, y: f64, axes: ?*f64, state: c_uint, is_hint: i16, device: P, x_root: f64, y_root: f64 };
const EvScroll = extern struct { type: c_int, window: P, send_event: i8, time: u32, x: f64, y: f64, state: c_uint, direction: c_int, device: P, x_root: f64, y_root: f64, delta_x: f64, delta_y: f64, is_stop: c_uint };
const EvKey = extern struct { type: c_int, window: P, send_event: i8, time: u32, state: c_uint, keyval: c_uint, length: c_int, string: ?[*:0]u8, hardware_keycode: u16, group: u8, is_modifier: u8 };
const EvCrossing = extern struct { type: c_int, window: P, send_event: i8, subwindow: P, time: u32, x: f64, y: f64, x_root: f64, y_root: f64, mode: c_int, detail: c_int, focus: c_int, state: c_uint };
const EvFocus = extern struct { type: c_int, window: P, send_event: i8, in: i16 };

const GDK_MOTION_NOTIFY = 3;
const GDK_BUTTON_PRESS = 4;
const GDK_2BUTTON_PRESS = 5;
const GDK_3BUTTON_PRESS = 6;
const GDK_BUTTON_RELEASE = 7;
const GDK_KEY_PRESS = 8;
const GDK_KEY_RELEASE = 9;
const GDK_ENTER_NOTIFY = 10;
const GDK_LEAVE_NOTIFY = 11;
const GDK_FOCUS_CHANGE = 12;
const GDK_SCROLL = 31;
const GDK_SCROLL_SMOOTH = 4;

var f: Fns = undefined;
var eval_fn: ?EvalFn = null;
var lib: ?std.DynLib = null;
var state: enum { closed, failed, ready } = .closed;
var why: []const u8 = "";
var version_buf: [48]u8 = undefined;
var version_len: usize = 0;
var thread_state = std.atomic.Value(u8).init(0);

/// Why `open` failed.
pub fn reason() []const u8 {
    return why;
}

/// The name and the version of the engine, after `open`.
pub fn name() []const u8 {
    return version_buf[0..version_len];
}

/// Loads WebKitGTK and starts the thread of GTK. Safe to call again.
pub fn open() error{Unavailable}!void {
    if (comptime !supported) {
        why = "no web view in this build";
        return error.Unavailable;
    }
    switch (state) {
        .ready => return,
        .failed => return error.Unavailable,
        .closed => {},
    }
    state = .failed;
    const names = [_][]const u8{ "libwebkit2gtk-4.1.so.0", "libwebkit2gtk-4.0.so.37" };
    var d: ?std.DynLib = null;
    for (names) |n| {
        d = std.DynLib.open(n) catch continue;
        break;
    }
    if (d == null) {
        why = "no web view on this system (install webkit2gtk)";
        return error.Unavailable;
    }
    lib = d;
    const info = @typeInfo(Fns).@"struct";
    inline for (info.field_names, info.field_types) |fname, ftype| {
        @field(f, fname) = lib.?.lookup(ftype, fname) orelse {
            why = "the WebKitGTK of this system has no " ++ fname;
            return error.Unavailable;
        };
    }
    eval_fn = lib.?.lookup(EvalFn, "webkit_web_view_evaluate_javascript");
    const ver = std.fmt.bufPrint(&version_buf, "webkitgtk {d}.{d}.{d}", .{ f.webkit_get_major_version(), f.webkit_get_minor_version(), f.webkit_get_micro_version() }) catch version_buf[0..0];
    version_len = ver.len;
    _ = std.Thread.spawn(.{}, loop, .{}) catch {
        why = "no thread for the web view";
        return error.Unavailable;
    };
    // The thread gives 1 when GTK opened a display and 2 when it did not.
    while (thread_state.load(.acquire) == 0) std.Thread.yield() catch {};
    if (thread_state.load(.acquire) != 1) {
        why = "no web view: GTK found no display (set WAYLAND_DISPLAY or DISPLAY)";
        return error.Unavailable;
    }
    state = .ready;
}

fn loop() void {
    if (f.gtk_init_check(null, null) == 0) {
        thread_state.store(2, .release);
        return;
    }
    // The thread owns the default context before the first command, so
    // `g_main_context_invoke` of the main thread always queues the
    // command for this thread and never runs it in place.
    _ = f.g_main_context_acquire(f.g_main_context_default());
    const ml = f.g_main_loop_new(null, 0);
    thread_state.store(1, .release);
    f.g_main_loop_run(ml);
}

/// A view: the offscreen window and the web view, which the thread of
/// GTK owns, and the last frame, which the lock guards.
pub const View = struct {
    id: u32,
    win: P = null,
    web: P = null,
    ucm: P = null,
    /// The size in device pixels and the zoom level.
    w: c_int = 1,
    h: c_int = 1,
    zoom: f64 = 1,
    intercept: bool = false,
    /// Set on the thread of GTK when the view is gone.
    dead: bool = false,
    idle_set: bool = false,
    mutex: std.atomic.Mutex = .unlocked,
    /// The last frame in straight RGBA, `fw` by `fh`.
    frame: []u8 = &.{},
    fw: u32 = 0,
    fh: u32 = 0,
    frame_new: bool = false,
    frame_sent: bool = false,
    /// The buttons that are down, as GDK state bits.
    buttons: c_uint = 0,

    fn lock(v: *View) void {
        while (!v.mutex.tryLock()) std.atomic.spinLoopHint();
    }
};

pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};

const Op = enum { create, destroy, resize, load, html, run, back, forward, reload, stop, intercept, devtools, decide, pointer, scroll, key, focus };

const Cmd = struct {
    v: *View,
    op: Op,
    a: [:0]u8 = @constCast(""),
    b: ?[:0]u8 = null,
    i: [6]i64 = @splat(0),
    x: f64 = 0,
    y: f64 = 0,
    bridge: [:0]const u8 = "",
    bg: [4]u8 = .{ 0, 0, 0, 0 },
};

fn send(c: Cmd) void {
    const p = gpa.create(Cmd) catch return;
    p.* = c;
    f.g_main_context_invoke(null, onCmd, p);
}

fn dupZ(s: []const u8) [:0]u8 {
    return gpa.dupeSentinel(u8, s, 0) catch @constCast("");
}

/// A new view. The thread of GTK makes its windows; the messages of the
/// view go to the hub with the id `id`.
pub fn create(id: u32, o: Options) !*View {
    const v = try gpa.create(View);
    v.* = .{ .id = id, .intercept = o.intercept };
    send(.{ .v = v, .op = .create, .bridge = o.bridge, .bg = o.background, .i = .{ @intFromBool(o.devtools), 0, 0, 0, 0, 0 } });
    return v;
}

/// Destroys the windows of the view and frees it on the thread of GTK.
/// The caller does not use `v` after.
pub fn destroy(v: *View) void {
    send(.{ .v = v, .op = .destroy });
}

/// The size of the page in device pixels, and the zoom (the scale of ztk).
pub fn resize(v: *View, w: u32, h: u32, zoom: f32) void {
    send(.{ .v = v, .op = .resize, .i = .{ @max(w, 1), @max(h, 1), 0, 0, 0, 0 }, .x = zoom });
}

pub fn load(v: *View, url: []const u8) void {
    send(.{ .v = v, .op = .load, .a = dupZ(url) });
}

pub fn html(v: *View, text: []const u8, base: []const u8) void {
    send(.{ .v = v, .op = .html, .a = dupZ(text), .b = if (base.len > 0) dupZ(base) else null });
}

/// Runs a script in the page, with no answer. The bridge sends the answer.
pub fn run(v: *View, js: []const u8) void {
    send(.{ .v = v, .op = .run, .a = dupZ(js) });
}

pub fn back(v: *View) void {
    send(.{ .v = v, .op = .back });
}
pub fn forward(v: *View) void {
    send(.{ .v = v, .op = .forward });
}
pub fn reload(v: *View) void {
    send(.{ .v = v, .op = .reload });
}
pub fn stop(v: *View) void {
    send(.{ .v = v, .op = .stop });
}

/// True: each navigation of the main frame waits for `decide`.
pub fn setIntercept(v: *View, on: bool) void {
    send(.{ .v = v, .op = .intercept, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

pub fn setDevtools(v: *View, on: bool) void {
    send(.{ .v = v, .op = .devtools, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

/// The answer of `-navigate` for the request `token` of a `.navigate` message.
pub fn decide(v: *View, token: u64, allow: bool) void {
    send(.{ .v = v, .op = .decide, .i = .{ @bitCast(token), @intFromBool(allow), 0, 0, 0, 0 } });
}

pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

/// A pointer event at `x`, `y` in logical pixels of the page.
pub fn pointer(v: *View, kind: PointerKind, x: f32, y: f32, button: u8, count: u8, mods: Mods) void {
    send(.{ .v = v, .op = .pointer, .x = x, .y = y, .i = .{ @intFromEnum(kind), button, count, @as(u8, @bitCast(mods)), 0, 0 } });
}

/// A wheel or a touchpad scroll: `dx`, `dy` in steps of the wheel, down
/// and right positive.
pub fn scroll(v: *View, x: f32, y: f32, dx: f32, dy: f32, mods: Mods) void {
    send(.{ .v = v, .op = .scroll, .x = x, .y = y, .i = .{ @intFromFloat(dx * 1000), @intFromFloat(dy * 1000), @as(u8, @bitCast(mods)), 0, 0, 0 } });
}

/// A key: `keysym` is an X keysym, which is the key value of GDK.
pub fn key(v: *View, press: bool, keysym: u32, text: []const u8, mods: Mods) void {
    send(.{ .v = v, .op = .key, .a = dupZ(text), .i = .{ @intFromBool(press), keysym, @as(u8, @bitCast(mods)), 0, 0, 0 } });
}

pub fn focus(v: *View, on: bool) void {
    send(.{ .v = v, .op = .focus, .i = .{ @intFromBool(on), 0, 0, 0, 0, 0 } });
}

/// Copies the last frame into `out` (resized to `w * h * 4`) when it is
/// new. Gives the size, or null when no new frame exists.
pub fn takeFrame(v: *View, out: *std.ArrayListUnmanaged(u8), alloc: std.mem.Allocator) ?[2]u32 {
    v.lock();
    defer v.mutex.unlock();
    v.frame_sent = false;
    if (!v.frame_new) return null;
    v.frame_new = false;
    out.resize(alloc, v.frame.len) catch return null;
    @memcpy(out.items, v.frame);
    return .{ v.fw, v.fh };
}

// ---- The thread of GTK ----

fn onCmd(data: P) callconv(.c) c_int {
    const c: *Cmd = @ptrCast(@alignCast(data.?));
    defer {
        if (c.a.len > 0) gpa.free(c.a);
        if (c.b) |b| gpa.free(b);
        gpa.destroy(c);
    }
    const v = c.v;
    if (c.op == .create) {
        makeView(v, c.bridge, c.bg, c.i[0] != 0);
        return 0;
    }
    if (c.op == .destroy) {
        if (v.win) |w| f.gtk_widget_destroy(w);
        if (v.ucm) |u| f.g_object_unref(u);
        v.lock();
        v.dead = true;
        gpa.free(v.frame);
        v.frame = &.{};
        v.mutex.unlock();
        // An idle copy of a frame can still hold the view: it frees it.
        if (!v.idle_set) gpa.destroy(v);
        return 0;
    }
    if (v.web == null) return 0;
    const web = v.web;
    switch (c.op) {
        .create, .destroy => {},
        .resize => {
            v.w = @intCast(c.i[0]);
            v.h = @intCast(c.i[1]);
            v.zoom = c.x;
            f.gtk_widget_set_size_request(web, v.w, v.h);
            f.gtk_window_resize(v.win, v.w, v.h);
            f.webkit_web_view_set_zoom_level(web, v.zoom);
        },
        .load => f.webkit_web_view_load_uri(web, c.a.ptr),
        .html => f.webkit_web_view_load_html(web, c.a.ptr, if (c.b) |b| b.ptr else "about:blank"),
        .run => if (eval_fn) |ev| ev(web, c.a.ptr, @intCast(c.a.len), null, null, null, null, null) else f.webkit_web_view_run_javascript(web, c.a.ptr, null, null, null),
        .back => f.webkit_web_view_go_back(web),
        .forward => f.webkit_web_view_go_forward(web),
        .reload => f.webkit_web_view_reload(web),
        .stop => f.webkit_web_view_stop_loading(web),
        .intercept => v.intercept = c.i[0] != 0,
        .devtools => f.webkit_settings_set_enable_developer_extras(f.webkit_web_view_get_settings(web), @intCast(c.i[0])),
        .decide => {
            const d: P = @ptrFromInt(@as(usize, @bitCast(@as(isize, @truncate(c.i[0])))));
            if (c.i[1] != 0) f.webkit_policy_decision_use(d) else f.webkit_policy_decision_ignore(d);
            f.g_object_unref(d);
        },
        .pointer => pointerEvent(v, c),
        .scroll => scrollEvent(v, c),
        .key => keyEvent(v, c),
        .focus => focusEvent(v, c.i[0] != 0),
    }
    return 0;
}

fn makeView(v: *View, bridge: [:0]const u8, bg: [4]u8, devtools: bool) void {
    const ucm = f.webkit_user_content_manager_new();
    _ = f.webkit_user_content_manager_register_script_message_handler(ucm, "ztk");
    // WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START.
    const script = f.webkit_user_script_new(bridge.ptr, 1, 0, null, null);
    f.webkit_user_content_manager_add_script(ucm, script);
    f.webkit_user_script_unref(script);
    _ = f.g_signal_connect_data(ucm, "script-message-received::ztk", @ptrCast(&onMessage), v, null, 0);
    const web = f.webkit_web_view_new_with_user_content_manager(ucm);
    const win = f.gtk_offscreen_window_new();
    v.ucm = ucm;
    v.web = web;
    v.win = win;
    const rgba: Rgba = .{ .r = @as(f64, @floatFromInt(bg[0])) / 255, .g = @as(f64, @floatFromInt(bg[1])) / 255, .b = @as(f64, @floatFromInt(bg[2])) / 255, .a = 1 };
    f.webkit_web_view_set_background_color(web, &rgba);
    if (devtools) f.webkit_settings_set_enable_developer_extras(f.webkit_web_view_get_settings(web), 1);
    f.gtk_widget_set_size_request(web, v.w, v.h);
    f.gtk_window_resize(win, v.w, v.h);
    f.gtk_container_add(win, web);
    _ = f.g_signal_connect_data(win, "damage-event", @ptrCast(&onDamage), v, null, 0);
    _ = f.g_signal_connect_data(web, "load-changed", @ptrCast(&onLoad), v, null, 0);
    _ = f.g_signal_connect_data(web, "notify::title", @ptrCast(&onTitle), v, null, 0);
    _ = f.g_signal_connect_data(web, "notify::uri", @ptrCast(&onUri), v, null, 0);
    _ = f.g_signal_connect_data(web, "decide-policy", @ptrCast(&onPolicy), v, null, 0);
    _ = f.g_signal_connect_data(web, "web-process-terminated", @ptrCast(&onCrash), v, null, 0);
    f.gtk_widget_show_all(win);
}

fn viewOf(data: P) *View {
    return @ptrCast(@alignCast(data.?));
}

fn onMessage(_: P, result: P, data: P) callconv(.c) void {
    const v = viewOf(data);
    const value = f.webkit_javascript_result_get_js_value(result);
    const s = f.jsc_value_to_string(value) orelse return;
    defer f.g_free(s);
    hub.push(v.id, .message, std.mem.span(s), 0);
}

fn onLoad(web: P, ev: c_int, data: P) callconv(.c) void {
    // WEBKIT_LOAD_FINISHED
    if (ev != 3) return;
    const v = viewOf(data);
    const u = f.webkit_web_view_get_uri(web);
    hub.push(v.id, .loaded, if (u) |p| std.mem.span(p) else "", 0);
}

fn onTitle(web: P, _: P, data: P) callconv(.c) void {
    const t = f.webkit_web_view_get_title(web);
    hub.push(viewOf(data).id, .title, if (t) |p| std.mem.span(p) else "", 0);
}

fn onUri(web: P, _: P, data: P) callconv(.c) void {
    const u = f.webkit_web_view_get_uri(web);
    hub.push(viewOf(data).id, .url, if (u) |p| std.mem.span(p) else "", 0);
}

fn onCrash(_: P, why_code: c_int, data: P) callconv(.c) void {
    hub.push(viewOf(data).id, .crashed, if (why_code == 1) "memory" else "crash", 0);
}

fn onPolicy(_: P, decision: P, kind: c_int, data: P) callconv(.c) c_int {
    const v = viewOf(data);
    // WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION
    if (kind != 0 or !v.intercept) return 0;
    const action = f.webkit_navigation_policy_decision_get_navigation_action(decision);
    const req = f.webkit_navigation_action_get_request(action);
    const u = f.webkit_uri_request_get_uri(req) orelse return 0;
    _ = f.g_object_ref(decision);
    hub.push(v.id, .navigate, std.mem.span(u), @intFromPtr(decision));
    return 1;
}

fn onDamage(_: P, _: P, data: P) callconv(.c) c_int {
    const v = viewOf(data);
    if (!v.idle_set) {
        v.idle_set = true;
        // G_PRIORITY_DEFAULT_IDLE + 100: after the redraw of GTK (120).
        _ = f.g_idle_add_full(300, copyFrame, v, null);
    }
    return 0;
}

fn copyFrame(data: P) callconv(.c) c_int {
    const v = viewOf(data);
    v.idle_set = false;
    if (v.dead) {
        gpa.destroy(v);
        return 0;
    }
    const s = f.gtk_offscreen_window_get_surface(v.win) orelse return 0;
    f.cairo_surface_flush(s);
    const px = f.cairo_image_surface_get_data(s) orelse return 0;
    const w: u32 = @intCast(@max(f.cairo_image_surface_get_width(s), 0));
    const h: u32 = @intCast(@max(f.cairo_image_surface_get_height(s), 0));
    const stride: usize = @intCast(@max(f.cairo_image_surface_get_stride(s), 0));
    if (w == 0 or h == 0) return 0;
    v.lock();
    defer v.mutex.unlock();
    const n = @as(usize, w) * h * 4;
    if (v.frame.len != n) {
        gpa.free(v.frame);
        v.frame = gpa.alloc(u8, n) catch {
            v.frame = &.{};
            return 0;
        };
    }
    v.fw = w;
    v.fh = h;
    var y: usize = 0;
    while (y < h) : (y += 1) {
        const src = px[y * stride ..][0 .. w * 4];
        const dst = v.frame[y * w * 4 ..][0 .. w * 4];
        toRgba(dst, src);
    }
    v.frame_new = true;
    if (!v.frame_sent) {
        v.frame_sent = true;
        hub.push(v.id, .frame, "", 0);
    }
    return 0;
}

/// Premultiplied BGRA of cairo (ARGB32 in the byte order of a little
/// endian host) to straight RGBA.
fn toRgba(dst: []u8, src: []const u8) void {
    var i: usize = 0;
    while (i < src.len) : (i += 4) {
        const a = src[i + 3];
        if (a == 255) {
            dst[i] = src[i + 2];
            dst[i + 1] = src[i + 1];
            dst[i + 2] = src[i];
            dst[i + 3] = 255;
        } else if (a == 0) {
            @memset(dst[i..][0..4], 0);
        } else {
            const k: u32 = a;
            dst[i] = @intCast(@min(255, (@as(u32, src[i + 2]) * 255 + k / 2) / k));
            dst[i + 1] = @intCast(@min(255, (@as(u32, src[i + 1]) * 255 + k / 2) / k));
            dst[i + 2] = @intCast(@min(255, (@as(u32, src[i]) * 255 + k / 2) / k));
            dst[i + 3] = a;
        }
    }
}

fn gdkState(mods: Mods, buttons: c_uint) c_uint {
    var s: c_uint = buttons;
    if (mods.shift) s |= 1;
    if (mods.lock) s |= 2;
    if (mods.control) s |= 4;
    if (mods.alt) s |= 8;
    if (mods.super) s |= 1 << 26;
    return s;
}

fn seatDevice(keyboard: bool) P {
    const d = f.gdk_display_get_default() orelse return null;
    const seat = f.gdk_display_get_default_seat(d) orelse return null;
    return if (keyboard) f.gdk_seat_get_keyboard(seat) else f.gdk_seat_get_pointer(seat);
}

/// Sends a new event to GTK and frees it. The event holds a reference
/// to its window.
fn deliver(ev: P, window: P, keyboard: bool) void {
    _ = f.g_object_ref(window);
    if (seatDevice(keyboard)) |dev| f.gdk_event_set_device(ev, dev);
    f.gtk_main_do_event(ev);
    f.gdk_event_free(ev);
}

fn pointerEvent(v: *View, c: *const Cmd) void {
    const window = f.gtk_widget_get_window(v.web) orelse return;
    const kind: PointerKind = @enumFromInt(c.i[0]);
    const button: c_uint = @intCast(c.i[1]);
    const mods: Mods = @bitCast(@as(u8, @intCast(c.i[3])));
    const x = c.x * v.zoom;
    const y = c.y * v.zoom;
    const bit: c_uint = if (button >= 1 and button <= 5) @as(c_uint, 1) << @intCast(7 + button) else 0;
    switch (kind) {
        .motion => {
            const ev = f.gdk_event_new(GDK_MOTION_NOTIFY) orelse return;
            const e: *EvMotion = @ptrCast(@alignCast(ev));
            e.window = window;
            e.x = x;
            e.y = y;
            e.x_root = x;
            e.y_root = y;
            e.state = gdkState(mods, v.buttons);
            deliver(ev, window, false);
        },
        .press, .release => {
            const press = kind == .press;
            // GTK gets a press for each click, then the double or the
            // triple press after it, as from the X server.
            const count: i64 = c.i[2];
            const types: []const c_int = if (!press) &.{GDK_BUTTON_RELEASE} else if (count == 2) &.{ GDK_BUTTON_PRESS, GDK_2BUTTON_PRESS } else if (count >= 3) &.{ GDK_BUTTON_PRESS, GDK_3BUTTON_PRESS } else &.{GDK_BUTTON_PRESS};
            for (types) |t| {
                const ev = f.gdk_event_new(t) orelse return;
                const e: *EvButton = @ptrCast(@alignCast(ev));
                e.window = window;
                e.x = x;
                e.y = y;
                e.x_root = x;
                e.y_root = y;
                e.button = button;
                e.state = gdkState(mods, v.buttons);
                deliver(ev, window, false);
            }
            if (press) v.buttons |= bit else v.buttons &= ~bit;
        },
        .enter, .leave => {
            const ev = f.gdk_event_new(if (kind == .enter) GDK_ENTER_NOTIFY else GDK_LEAVE_NOTIFY) orelse return;
            const e: *EvCrossing = @ptrCast(@alignCast(ev));
            e.window = window;
            e.x = x;
            e.y = y;
            e.x_root = x;
            e.y_root = y;
            e.state = gdkState(mods, v.buttons);
            deliver(ev, window, false);
        },
    }
}

fn scrollEvent(v: *View, c: *const Cmd) void {
    const window = f.gtk_widget_get_window(v.web) orelse return;
    const ev = f.gdk_event_new(GDK_SCROLL) orelse return;
    const e: *EvScroll = @ptrCast(@alignCast(ev));
    e.window = window;
    e.x = c.x * v.zoom;
    e.y = c.y * v.zoom;
    e.x_root = e.x;
    e.y_root = e.y;
    e.direction = GDK_SCROLL_SMOOTH;
    e.delta_x = @as(f64, @floatFromInt(c.i[0])) / 1000;
    e.delta_y = @as(f64, @floatFromInt(c.i[1])) / 1000;
    e.state = gdkState(@bitCast(@as(u8, @intCast(c.i[2]))), v.buttons);
    deliver(ev, window, false);
}

fn keyEvent(v: *View, c: *const Cmd) void {
    const window = f.gtk_widget_get_window(v.win) orelse return;
    const ev = f.gdk_event_new(if (c.i[0] != 0) GDK_KEY_PRESS else GDK_KEY_RELEASE) orelse return;
    const e: *EvKey = @ptrCast(@alignCast(ev));
    const keyval: c_uint = @intCast(c.i[1]);
    e.window = window;
    e.keyval = keyval;
    e.state = gdkState(@bitCast(@as(u8, @intCast(c.i[2]))), v.buttons);
    // gdk_event_free frees the string with g_free: a copy of GLib.
    e.string = null;
    e.length = 0;
    if (f.gdk_display_get_default()) |d| {
        const km = f.gdk_keymap_get_for_display(d);
        var keys: ?[*]KeymapKey = null;
        var n: c_int = 0;
        if (f.gdk_keymap_get_entries_for_keyval(km, keyval, &keys, &n) != 0 and n > 0) {
            e.hardware_keycode = @intCast(keys.?[0].keycode);
            e.group = @intCast(keys.?[0].group);
        }
        if (keys) |k| f.g_free(k);
    }
    deliver(ev, window, true);
}

fn focusEvent(v: *View, on: bool) void {
    const window = f.gtk_widget_get_window(v.win) orelse return;
    if (on) f.gtk_widget_grab_focus(v.web);
    const ev = f.gdk_event_new(GDK_FOCUS_CHANGE) orelse return;
    const e: *EvFocus = @ptrCast(@alignCast(ev));
    e.window = window;
    e.send_event = 1;
    e.in = @intFromBool(on);
    deliver(ev, window, true);
}

test "gtk: premultiplied BGRA to straight RGBA" {
    var out: [12]u8 = undefined;
    toRgba(&out, &.{ 10, 20, 30, 255, 0, 0, 0, 0, 0, 0, 64, 128 });
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 0, 0, 0, 0, 128, 0, 0, 128 }, &out);
}
