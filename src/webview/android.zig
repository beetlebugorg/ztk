//! The engine of `ztk::webview` on Android: `android.webkit.WebView`
//! through JNI (ztk#1809).
//!
//! A WebView lives only on the main thread of Android, and ztk runs Tcl
//! on a thread of its own. So each call of the widget puts a command in
//! `queue` and asks the main thread for a pass (`Android.requestWeb`);
//! the main thread runs the commands in order (`runQueue`).
//!
//! The page shows in a window of its own over the Tk surface: a panel
//! (`TYPE_APPLICATION_PANEL`) that the window manager of the activity
//! adds, with a `FrameLayout` that holds the WebView. The window of
//! `NativeActivity` belongs to the surface of Tk, so the views cannot go
//! into it, as for the native screens (`platform/android/views`). After
//! each frame the widget gives the place of its content box and the part
//! of it that its parents show (`place`, from `widget.places`): the panel
//! is that part, and the WebView moves in the panel by the cut, so the
//! panel cuts the page as the parents of the widget do. A widget that is
//! not viewable removes its panel.
//!
//! The panel has `FLAG_NOT_TOUCH_MODAL`, so a touch outside it goes to the
//! Tk surface, and the page gets its own touches, with the gestures and
//! the selection of the system. A panel with the focus also gets
//! the keys of Tk, so the panel starts with `FLAG_NOT_FOCUSABLE`: a touch
//! in the page makes the panel focusable, so a field of the page opens
//! the soft keyboard, and a touch outside it (`FLAG_WATCH_OUTSIDE_TOUCH`)
//! or the focus of another widget of Tk ends it. The `OnTouchListener` of
//! the WebView and of the frame is an `org.ztk.Listener` with the bit
//! `web_id` in its id (`views.zig`).
//!
//! The classes `org.ztk.WebClient` and `org.ztk.WebChrome` of the dex
//! (`bundle/dexztk.zig`) give the start and the end of a load, the URL,
//! the title, a navigation for `-navigate`, and the end of the web process.
//! The bridge of the page sends each message with `prompt("ztk:bridge",
//! TEXT)`, which `onJsPrompt` reads and answers at once, so the message
//! needs no class with an annotation. The bridge script goes at the start
//! of a page of `-html`, and into each page of `-url` at the start and at
//! the end of its load (`evaluateJavascript`): Android has no script at
//! the start of a document with no library, so the scripts of a page of
//! `-url` can run before the bridge.
//!
//! Each command and each message goes to `hub.zig` as in the other engines.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const hub = @import("hub.zig");

pub const supported = builtin.abi.isAndroid();

const platform = if (supported) @import("../platform/android.zig") else struct {};
const jni = @import("../platform/android/views/jni.zig");
const views = if (supported) @import("../platform/android/views/views.zig") else struct {};
const J = jni.J;
const Obj = jni.Obj;

const gpa = std.heap.c_allocator;

pub fn reason() []const u8 {
    return "no web view: the APK has no classes of the web view (an old ztk bundle)";
}

pub fn name() []const u8 {
    return "android-webview";
}

pub fn open() error{Unavailable}!void {
    if (comptime !supported) return error.Unavailable;
    if (views.web_client_cls == null or views.web_chrome_cls == null) return error.Unavailable;
    platform.web_run = runQueue;
    views.web_touch = touched;
}

pub const View = struct { id: u32 };
pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};
pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

// ---- The commands, from the thread of ztk ----

const Op = enum { create, destroy, load, html, run, back, forward, reload, stop, intercept, devtools, decide, place, unfocus };

const Cmd = struct {
    op: Op,
    id: u32,
    text: []u8 = &.{},
    base: []u8 = &.{},
    flag: bool = false,
    token: u64 = 0,
    color: u32 = 0,
    /// The place: x, y, w, h, and the part x, y, w, h, in device pixels.
    rect: [8]i32 = @splat(0),
};

var mutex: std.atomic.Mutex = .unlocked;
var queue: std.ArrayListUnmanaged(Cmd) = .empty;

fn lock() void {
    while (!mutex.tryLock()) std.atomic.spinLoopHint();
}

fn send(c: Cmd) void {
    lock();
    queue.append(gpa, c) catch {
        mutex.unlock();
        gpa.free(c.text);
        gpa.free(c.base);
        return;
    };
    mutex.unlock();
    platform.Android.requestWeb();
}

fn dupe(s: []const u8) []u8 {
    return gpa.dupe(u8, s) catch &.{};
}

/// The bridge script, kept at the first create: the same text for each view.
var bridge: []u8 = &.{};

pub fn create(id: u32, o: Options) !*View {
    if (bridge.len == 0) bridge = try gpa.dupe(u8, o.bridge);
    const v = try gpa.create(View);
    v.* = .{ .id = id };
    const bg = o.background;
    send(.{ .op = .create, .id = id, .flag = o.intercept, .token = @intFromBool(o.devtools), .color = 0xff000000 | @as(u32, bg[0]) << 16 | @as(u32, bg[1]) << 8 | bg[2] });
    return v;
}

pub fn destroy(v: *View) void {
    _ = sent_places.remove(v.id);
    send(.{ .op = .destroy, .id = v.id });
    gpa.destroy(v);
}

pub fn load(v: *View, url: []const u8) void {
    send(.{ .op = .load, .id = v.id, .text = dupe(url) });
}

pub fn html(v: *View, text: []const u8, base: []const u8) void {
    send(.{ .op = .html, .id = v.id, .text = dupe(text), .base = dupe(base) });
}

pub fn run(v: *View, js: []const u8) void {
    send(.{ .op = .run, .id = v.id, .text = dupe(js) });
}

pub fn back(v: *View) void {
    send(.{ .op = .back, .id = v.id });
}
pub fn forward(v: *View) void {
    send(.{ .op = .forward, .id = v.id });
}
pub fn reload(v: *View) void {
    send(.{ .op = .reload, .id = v.id });
}
pub fn stop(v: *View) void {
    send(.{ .op = .stop, .id = v.id });
}
pub fn setIntercept(v: *View, on: bool) void {
    send(.{ .op = .intercept, .id = v.id, .flag = on });
}
pub fn setDevtools(v: *View, on: bool) void {
    send(.{ .op = .devtools, .id = v.id, .flag = on });
}
pub fn decide(v: *View, token: u64, allow: bool) void {
    send(.{ .op = .decide, .id = v.id, .token = token, .flag = allow });
}

/// The last place that each view sent, so a frame with no move sends no command.
var sent_places: std.AutoHashMapUnmanaged(u32, [8]i32) = .empty;

/// The place of the content box in the window of `.` and the part that
/// the parents show, in logical pixels (`widget.Place` with no id), at
/// `scale` device pixels for each.
pub fn place(v: *View, p: [8]i32, scale: f32) void {
    var r: [8]i32 = undefined;
    for (p, 0..) |x, i| r[i] = @intFromFloat(@round(@as(f32, @floatFromInt(x)) * scale));
    const old = sent_places.get(v.id);
    if (old != null and std.mem.eql(i32, &old.?, &r)) return;
    sent_places.put(gpa, v.id, r) catch return;
    send(.{ .op = .place, .id = v.id, .rect = r });
}

pub fn resize(_: *View, _: u32, _: u32, _: f32) void {}
pub fn pointer(_: *View, _: PointerKind, _: f32, _: f32, _: u8, _: u8, _: Mods) void {}
pub fn scroll(_: *View, _: f32, _: f32, _: f32, _: f32, _: Mods) void {}
pub fn key(_: *View, _: bool, _: u32, _: []const u8, _: Mods) void {}

/// The focus of Tk: a widget of Tk that gets the focus ends the focus of
/// the page. The page gets the focus with a touch (`touched`).
pub fn focus(v: *View, on: bool) void {
    if (!on) send(.{ .op = .unfocus, .id = v.id });
}

pub fn takeFrame(_: *View, _: *std.ArrayListUnmanaged(u8), _: std.mem.Allocator) ?[2]u32 {
    return null;
}

// ---- The main thread ----

/// A view on the main thread: global references.
const Live = struct {
    id: u32,
    web: Obj,
    frame: Obj,
    params: Obj,
    /// The panel is in the window manager.
    shown: bool = false,
    focusable: bool = false,
    intercept: bool = false,
    /// The URLs of the navigations that wait for `-navigate`, by token.
    waiting: std.AutoHashMapUnmanaged(u64, []u8) = .empty,
    /// A URL that `-navigate` allowed: its next `nav` goes on.
    allowed: []u8 = &.{},
};

var lives: std.ArrayListUnmanaged(*Live) = .empty;
var next_token: u64 = 1;
var registered = false;

fn find(id: u32) ?*Live {
    for (lives.items) |l| if (l.id == id) return l;
    return null;
}

const flag_not_focusable: i32 = 0x8;
const flag_not_touch_modal: i32 = 0x20;
const flag_layout_no_limits: i32 = 0x200;
const flag_watch_outside_touch: i32 = 0x40000;
const type_application_panel: i32 = 1000;
const pixel_format_translucent: i32 = -3;
const gravity_top_left: i32 = 0x33;

fn runQueue(j: J, activity: Obj) void {
    if (!registered) {
        registered = true;
        const natives = [_]jni.Native{
            .{ .name = "page", .sig = "(JILjava/lang/String;)V", .f = @ptrCast(&pageNative) },
            .{ .name = "nav", .sig = "(JLjava/lang/String;)Z", .f = @ptrCast(&navNative) },
            .{ .name = "prompt", .sig = "(JLjava/lang/String;Ljava/lang/String;Landroid/webkit/JsPromptResult;)Z", .f = @ptrCast(&promptNative) },
        };
        _ = j.register(views.web_client_cls, &natives);
    }
    lock();
    var cmds = queue;
    queue = .empty;
    mutex.unlock();
    defer cmds.deinit(gpa);
    for (cmds.items) |c| {
        defer {
            gpa.free(c.text);
            gpa.free(c.base);
        }
        if (!j.pushFrame(16)) continue;
        defer j.popFrame();
        if (c.op == .create) {
            make(j, activity, c);
            continue;
        }
        const l = find(c.id) orelse continue;
        switch (c.op) {
            .create => {},
            .destroy => drop(j, activity, l),
            .load => {
                j.call(l.web, "loadUrl", "(Ljava/lang/String;)V", &.{.{ .l = j.string(gpa, c.text) }});
            },
            .html => {
                const page = withBridge(c.text) catch continue;
                defer gpa.free(page);
                const base = if (c.base.len > 0) j.string(gpa, c.base) else null;
                j.call(l.web, "loadDataWithBaseURL", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V", &.{
                    .{ .l = base }, .{ .l = j.string(gpa, page) }, .{ .l = j.string(gpa, "text/html") }, .{ .l = j.string(gpa, "utf-8") }, .{ .l = null },
                });
            },
            .run => evaluate(j, l, c.text),
            .back => j.call(l.web, "goBack", "()V", &.{}),
            .forward => j.call(l.web, "goForward", "()V", &.{}),
            .reload => j.call(l.web, "reload", "()V", &.{}),
            .stop => j.call(l.web, "stopLoading", "()V", &.{}),
            .intercept => l.intercept = c.flag,
            .devtools => j.staticCall("android/webkit/WebView", "setWebContentsDebuggingEnabled", "(Z)V", &.{.{ .i = @intFromBool(c.flag) }}),
            .decide => if (l.waiting.fetchRemove(c.token)) |e| {
                if (c.flag) {
                    gpa.free(l.allowed);
                    l.allowed = e.value;
                    j.call(l.web, "loadUrl", "(Ljava/lang/String;)V", &.{.{ .l = j.string(gpa, e.value) }});
                } else gpa.free(e.value);
            },
            .place => placeLive(j, activity, l, c.rect),
            .unfocus => setFocusable(j, activity, l, false),
        }
        _ = j.failed();
    }
}

/// The bridge, then the page: after a doctype, so the page keeps its mode.
fn withBridge(page: []const u8) ![]u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(gpa);
    var rest = page;
    const trimmed = std.mem.trimStart(u8, page, " \t\r\n");
    if (trimmed.len > 9 and std.ascii.eqlIgnoreCase(trimmed[0..9], "<!doctype")) {
        if (std.mem.indexOfScalar(u8, trimmed, '>')) |end| {
            try out.appendSlice(gpa, trimmed[0 .. end + 1]);
            rest = trimmed[end + 1 ..];
        }
    }
    try out.appendSlice(gpa, "<script>");
    try appendBridge(&out);
    try out.appendSlice(gpa, "</script>");
    try out.appendSlice(gpa, rest);
    return out.toOwnedSlice(gpa);
}

/// The object `ztkAndroid` of the bridge, then the bridge, with each
/// `</script` cut, so the text stays one script.
fn appendBridge(out: *std.ArrayListUnmanaged(u8)) !void {
    try out.appendSlice(gpa, "window.ztkAndroid=window.ztkAndroid||{post:function(s){prompt('ztk:bridge',s);}};");
    var rest: []const u8 = bridge;
    while (std.ascii.findIgnoreCase(rest, "</script")) |i| {
        try out.appendSlice(gpa, rest[0..i]);
        try out.appendSlice(gpa, "<\\/script");
        rest = rest[i + 8 ..];
    }
    try out.appendSlice(gpa, rest);
}

fn evaluate(j: J, l: *Live, js: []const u8) void {
    j.call(l.web, "evaluateJavascript", "(Ljava/lang/String;Landroid/webkit/ValueCallback;)V", &.{ .{ .l = j.string(gpa, js) }, .{ .l = null } });
}

fn injectBridge(j: J, l: *Live) void {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    defer out.deinit(gpa);
    appendBridge(&out) catch return;
    evaluate(j, l, out.items);
}

fn make(j: J, activity: Obj, c: Cmd) void {
    const web = j.new("android/webkit/WebView", "(Landroid/content/Context;)V", &.{.{ .l = activity }});
    if (web == null) return hub.push(c.id, .crashed, "no WebView on this device", 0);
    const settings = j.object(web, "getSettings", "()Landroid/webkit/WebSettings;", &.{});
    j.call(settings, "setJavaScriptEnabled", "(Z)V", &.{.{ .i = 1 }});
    j.call(settings, "setDomStorageEnabled", "(Z)V", &.{.{ .i = 1 }});
    j.call(web, "setBackgroundColor", "(I)V", &.{.{ .i = @bitCast(c.color) }});
    const client = j.newOf(views.web_client_cls, "(J)V", &.{.{ .j = c.id }});
    j.call(web, "setWebViewClient", "(Landroid/webkit/WebViewClient;)V", &.{.{ .l = client }});
    const chrome = j.newOf(views.web_chrome_cls, "(J)V", &.{.{ .j = c.id }});
    j.call(web, "setWebChromeClient", "(Landroid/webkit/WebChromeClient;)V", &.{.{ .l = chrome }});
    if (c.token != 0) j.staticCall("android/webkit/WebView", "setWebContentsDebuggingEnabled", "(Z)V", &.{.{ .i = 1 }});
    const frame = j.new("android/widget/FrameLayout", "(Landroid/content/Context;)V", &.{.{ .l = activity }});
    const lp = j.new("android/widget/FrameLayout$LayoutParams", "(II)V", &.{ .{ .i = 1 }, .{ .i = 1 } });
    j.call(frame, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = web }, .{ .l = lp } });
    // The touches of the page and of the frame (an outside touch).
    const listener = j.newOf(views.listener_cls, "(J)V", &.{.{ .j = views.web_id | c.id }});
    j.call(web, "setOnTouchListener", "(Landroid/view/View$OnTouchListener;)V", &.{.{ .l = listener }});
    j.call(frame, "setOnTouchListener", "(Landroid/view/View$OnTouchListener;)V", &.{.{ .l = listener }});
    const params = j.new("android/view/WindowManager$LayoutParams", "(IIIIIII)V", &.{
        .{ .i = 1 },                                                                                            .{ .i = 1 },                        .{ .i = 0 }, .{ .i = 0 }, .{ .i = type_application_panel },
        .{ .i = flag_not_focusable | flag_not_touch_modal | flag_layout_no_limits | flag_watch_outside_touch }, .{ .i = pixel_format_translucent },
    });
    if (j.failed() or frame == null or params == null) return hub.push(c.id, .crashed, "no window for the web view", 0);
    j.setField(params, "gravity", gravity_top_left);
    const l = gpa.create(Live) catch return;
    l.* = .{ .id = c.id, .web = j.keep(web), .frame = j.keep(frame), .params = j.keep(params), .intercept = c.flag };
    lives.append(gpa, l) catch {
        gpa.destroy(l);
        return;
    };
}

fn windowManager(j: J, activity: Obj) Obj {
    return j.object(activity, "getWindowManager", "()Landroid/view/WindowManager;", &.{});
}

fn drop(j: J, activity: Obj, l: *Live) void {
    if (l.shown) j.call(windowManager(j, activity), "removeViewImmediate", "(Landroid/view/View;)V", &.{.{ .l = l.frame }});
    _ = j.failed();
    j.call(l.web, "destroy", "()V", &.{});
    _ = j.failed();
    j.dropGlobal(l.web);
    j.dropGlobal(l.frame);
    j.dropGlobal(l.params);
    var it = l.waiting.valueIterator();
    while (it.next()) |u| gpa.free(u.*);
    l.waiting.deinit(gpa);
    gpa.free(l.allowed);
    for (lives.items, 0..) |x, i| if (x == l) {
        _ = lives.swapRemove(i);
        break;
    };
    gpa.destroy(l);
}

fn placeLive(j: J, activity: Obj, l: *Live, r: [8]i32) void {
    const wm = windowManager(j, activity);
    if (r[6] <= 0 or r[7] <= 0) {
        if (l.shown) j.call(wm, "removeViewImmediate", "(Landroid/view/View;)V", &.{.{ .l = l.frame }});
        l.shown = false;
        return;
    }
    // The WebView has the size of the content box, moved by the cut.
    const lp = j.object(l.web, "getLayoutParams", "()Landroid/view/ViewGroup$LayoutParams;", &.{});
    j.setField(lp, "width", r[2]);
    j.setField(lp, "height", r[3]);
    j.call(l.web, "setLayoutParams", "(Landroid/view/ViewGroup$LayoutParams;)V", &.{.{ .l = lp }});
    j.call(l.web, "setTranslationX", "(F)V", &.{.{ .f = @floatFromInt(r[0] - r[4]) }});
    j.call(l.web, "setTranslationY", "(F)V", &.{.{ .f = @floatFromInt(r[1] - r[5]) }});
    j.setField(l.params, "x", r[4]);
    j.setField(l.params, "y", r[5]);
    j.setField(l.params, "width", r[6]);
    j.setField(l.params, "height", r[7]);
    if (l.shown) {
        j.call(wm, "updateViewLayout", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = l.frame }, .{ .l = l.params } });
    } else {
        j.call(wm, "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = l.frame }, .{ .l = l.params } });
        l.shown = !j.failed();
    }
}

fn setFocusable(j: J, activity: Obj, l: *Live, on: bool) void {
    if (l.focusable == on) return;
    l.focusable = on;
    const flags = flag_not_touch_modal | flag_layout_no_limits | flag_watch_outside_touch | (if (on) 0 else flag_not_focusable);
    j.setField(l.params, "flags", flags);
    if (l.shown) j.call(windowManager(j, activity), "updateViewLayout", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V", &.{ .{ .l = l.frame }, .{ .l = l.params } });
}

/// A touch of a page (`MotionEvent.ACTION_DOWN` 0) makes its panel
/// focusable; a touch outside the panel (`ACTION_OUTSIDE` 4) ends it.
fn touched(j: J, id: i64, ev: Obj) void {
    const l = find(@intCast(id & 0xffffffff)) orelse return;
    const action = j.int(ev, "getActionMasked", "()I", &.{});
    const act = activityOf();
    if (act == null) return;
    if (action == 0) setFocusable(j, act, l, true);
    if (action == 4) setFocusable(j, act, l, false);
}

/// The activity of the main thread, for a callback of Java.
fn activityOf() Obj {
    return platform.Android.activityObject();
}

fn utf8(j: J, s: Obj) []u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    if (s != null) j.utf8(gpa, s, &out) catch {};
    return out.toOwnedSlice(gpa) catch &.{};
}

/// page(id, what, text): the start (0) and the end (1) of a load, the URL
/// (2), the end of the web process (3), and the title (4).
fn pageNative(env: *anyopaque, _: Obj, id: i64, what: i32, text: Obj) callconv(.c) void {
    const j: J = .{ .env = @ptrCast(@alignCast(env)) };
    const view: u32 = @intCast(id & 0xffffffff);
    const t = utf8(j, text);
    defer gpa.free(t);
    const l = find(view);
    switch (what) {
        0 => if (l) |x| injectBridge(j, x),
        1 => {
            if (l) |x| injectBridge(j, x);
            hub.push(view, .loaded, t, 0);
        },
        2 => hub.push(view, .url, t, 0),
        3 => {
            hub.push(view, .crashed, "the web process ended", 0);
            if (l) |x| if (activityOf() != null) drop(j, activityOf(), x);
        },
        4 => hub.push(view, .title, t, 0),
        else => {},
    }
}

/// shouldOverrideUrlLoading: with `-navigate`, the navigation stops and
/// waits for `decide`, which loads the URL again when Tcl allows it.
fn navNative(env: *anyopaque, _: Obj, id: i64, url: Obj) callconv(.c) u8 {
    const j: J = .{ .env = @ptrCast(@alignCast(env)) };
    const l = find(@intCast(id & 0xffffffff)) orelse return 0;
    if (!l.intercept) return 0;
    const u = utf8(j, url);
    if (std.mem.eql(u8, u, l.allowed)) {
        gpa.free(u);
        gpa.free(l.allowed);
        l.allowed = &.{};
        return 0;
    }
    const token = next_token;
    next_token += 1;
    l.waiting.put(gpa, token, u) catch {
        gpa.free(u);
        return 0;
    };
    hub.push(l.id, .navigate, u, token);
    return 1;
}

/// onJsPrompt: a message of the bridge (`ztk:bridge`) goes to the hub, and
/// the prompt ends at once. Each other prompt shows the dialog of Android.
fn promptNative(env: *anyopaque, _: Obj, id: i64, message: Obj, value: Obj, result: Obj) callconv(.c) u8 {
    const j: J = .{ .env = @ptrCast(@alignCast(env)) };
    const m = utf8(j, message);
    defer gpa.free(m);
    if (!std.mem.eql(u8, m, "ztk:bridge")) return 0;
    const v = utf8(j, value);
    defer gpa.free(v);
    hub.push(@intCast(id & 0xffffffff), .message, v, 0);
    j.call(result, "confirm", "(Ljava/lang/String;)V", &.{.{ .l = j.string(gpa, "") }});
    return 1;
}
