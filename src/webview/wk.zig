//! The engine of `ztk::webview` on macOS: WKWebView, loaded at run time
//! through the runtime of Objective-C (ztk#1809). The program links no
//! WebKit: `open` loads WebKit.framework with `dlopen` and finds its
//! classes by name.
//!
//! WKWebView works only on the main thread, in the main run loop of
//! CoreFoundation, so the engine has no thread of its own. Each call of
//! the widget runs in place. The AppKit backend runs the run loop in its
//! wait; the headless backend runs it through `sys/hostloop.zig`.
//!
//! The view draws offscreen, as the engine of WebKitGTK does:
//!
//!   - Each view is a WKWebView in a borderless window far off the
//!     screen, which takes no mouse and is in no menu or cycle of the
//!     windows. WebKit stops the rendering and the timers of a page in a
//!     window that it takes to be hidden, so the engine turns off its
//!     detection of occlusion (`_setWindowOcclusionDetectionEnabled:`,
//!     when WebKit has it).
//!   - A timer of the run loop takes a snapshot of the page 60 times a
//!     second (`takeSnapshotWithConfiguration:completionHandler:`), at
//!     most one at a time. The handler draws the image into an RGBA
//!     buffer of the size of the view in device pixels, over the
//!     background color of the widget. A frame that changed goes to the
//!     view, and one `.frame` message goes to the hub until the main
//!     thread takes it, as in `gtk.zig`.
//!   - The content size of the window is the size of the widget in
//!     logical pixels, so a CSS pixel of the page is a logical pixel of
//!     ztk; the snapshot has the width in device pixels.
//!   - The input of the widget goes to the page as `NSEvent`s that the
//!     window sends to the web view. The window says that it is the key
//!     window while the widget has the focus, so the page has the focus
//!     and takes keys, and the key window of the app does not change.
//!   - A delegate class made at run time (`ZtkWebViewHandler`) gets the
//!     messages of the bridge (the handler `ztk` of the user content
//!     controller), the end of a load, a navigation that waits for
//!     `-navigate`, and the end of the web process; key-value observing
//!     gives the title and the URL. Each goes to `hub.push`.
//!
//! iOS has the same engine, with three changes:
//!
//!   - The web view is a subview of the first window of the app, under
//!     the view of ztk, which hides it. iOS has no window off the screen
//!     and no detection of occlusion of a covered view, so the page runs
//!     its timers and draws, and the snapshots show it. The web view
//!     takes no touch.
//!   - iOS has no API that makes a touch or a key, so the engine gives
//!     each pointer, wheel, and key event of the widget to `input.js`,
//!     a script of the page, which makes the DOM events and does their
//!     default action: the focus of a field, a click, a scroll, an edit.
//!   - The image of a snapshot is a `UIImage`, and the scale is the scale
//!     of the screen.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const hub = @import("hub.zig");
const objc = @import("../sys/objc.zig");
const block = @import("../sys/block.zig");
const hostloop = @import("../sys/hostloop.zig");

const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

pub const supported = builtin.os.tag == .macos or builtin.os.tag == .ios;
const is_ios = builtin.os.tag == .ios;

const input_js: [:0]const u8 = @embedFile("input.js");

const gpa = std.heap.c_allocator;

const Point = extern struct { x: f64, y: f64 };
const Size = extern struct { w: f64, h: f64 };
const Rect = extern struct { origin: Point, size: Size };

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
extern "c" fn _Block_copy(b: *const anyopaque) ?*anyopaque;
extern "c" fn _Block_release(b: *const anyopaque) void;

/// The functions of CoreFoundation and CoreGraphics, found at `open`
/// with `dlsym`: the stubs of the build list only the symbols that the
/// rest of ztk links.
const Fns = struct {
    CFRunLoopRunInMode: *const fn (mode: *const anyopaque, seconds: f64, return_after_source: u8) callconv(.c) i32,
    CFRunLoopGetMain: *const fn () callconv(.c) *anyopaque,
    CFRunLoopWakeUp: *const fn (rl: *anyopaque) callconv(.c) void,
    CFRelease: *const fn (obj: *anyopaque) callconv(.c) void,
    CGColorSpaceCreateWithName: *const fn (name: *const anyopaque) callconv(.c) ?*anyopaque,
    CGColorSpaceRelease: *const fn (space: *anyopaque) callconv(.c) void,
    CGBitmapContextCreate: *const fn (data: ?*anyopaque, w: usize, h: usize, bits: usize, row: usize, space: *anyopaque, info: u32) callconv(.c) ?*anyopaque,
    CGContextRelease: *const fn (ctx: *anyopaque) callconv(.c) void,
    CGContextSetRGBFillColor: *const fn (ctx: *anyopaque, r: f64, g: f64, b: f64, a: f64) callconv(.c) void,
    CGContextFillRect: *const fn (ctx: *anyopaque, r: Rect) callconv(.c) void,
    CGContextDrawImage: *const fn (ctx: *anyopaque, r: Rect, img: *anyopaque) callconv(.c) void,
};

/// The events of CoreGraphics, which only macOS has.
const MacFns = struct {
    CGEventCreateScrollWheelEvent2: *const fn (source: ?*anyopaque, units: u32, count: u32, wheel1: i32, wheel2: i32, wheel3: i32) callconv(.c) ?*anyopaque,
    CGEventSetLocation: *const fn (ev: *anyopaque, p: Point) callconv(.c) void,
    CGEventSetFlags: *const fn (ev: *anyopaque, flags: u64) callconv(.c) void,
};

var f: Fns = undefined;
/// kCGColorSpaceSRGB.
var srgb_name: *const anyopaque = undefined;
var mf: MacFns = undefined;
/// `kCFRunLoopDefaultMode` and `kCFRunLoopCommonModes`.
var default_mode: *const anyopaque = undefined;
var common_modes: *const anyopaque = undefined;

/// `RTLD_DEFAULT`: each image of the program.
fn rtldDefault() ?*anyopaque {
    return @ptrFromInt(@as(usize, @bitCast(@as(isize, -2))));
}

var state: enum { closed, ready, failed } = .closed;
var why: []const u8 = "no web view: WebKit did not load";
var version_buf: [64]u8 = undefined;
var version_len: usize = 0;
var handler_class: ?Class = null;
var window_class: ?Class = null;

pub fn reason() []const u8 {
    return why;
}

/// The name and the version of the engine, after `open`.
pub fn name() []const u8 {
    return version_buf[0..version_len];
}

fn cls(n: [*:0]const u8) Class {
    return objc.class(n).?;
}

/// Loads WebKit, makes the classes of the engine, and gives the main run
/// loop to the headless backend. Safe to call again.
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
    // RTLD_LAZY
    if (dlopen("/System/Library/Frameworks/WebKit.framework/WebKit", 1) == null) {
        why = "no web view on this system: WebKit.framework did not load";
        return error.Unavailable;
    }
    const needed = [_][*:0]const u8{ "WKWebView", "WKWebViewConfiguration", "WKUserScript", "WKSnapshotConfiguration" } ++ if (is_ios) [_][*:0]const u8{ "UIApplication", "UIImage" } else [_][*:0]const u8{ "NSWindow", "NSApplication" };
    for (needed) |n| {
        if (objc.class(n) == null) {
            why = "no web view: WebKit has no class it needs";
            return error.Unavailable;
        }
    }
    inline for (@typeInfo(Fns).@"struct".field_names) |fname| {
        @field(f, fname) = @ptrCast(@alignCast(dlsym(rtldDefault(), fname) orelse {
            why = "no web view: the system has no " ++ fname;
            return error.Unavailable;
        }));
    }
    if (!is_ios) inline for (@typeInfo(MacFns).@"struct".field_names) |fname| {
        @field(mf, fname) = @ptrCast(@alignCast(dlsym(rtldDefault(), fname) orelse {
            why = "no web view: the system has no " ++ fname;
            return error.Unavailable;
        }));
    };
    const dm: ?*const *const anyopaque = @ptrCast(@alignCast(dlsym(rtldDefault(), "kCFRunLoopDefaultMode")));
    const cm: ?*const *const anyopaque = @ptrCast(@alignCast(dlsym(rtldDefault(), "kCFRunLoopCommonModes")));
    if (dm == null or cm == null) {
        why = "no web view: the system has no modes of the run loop";
        return error.Unavailable;
    }
    const sn: ?*const *const anyopaque = @ptrCast(@alignCast(dlsym(rtldDefault(), "kCGColorSpaceSRGB")));
    if (sn == null) {
        why = "no web view: the system has no sRGB color space";
        return error.Unavailable;
    }
    srgb_name = sn.?.*;
    default_mode = dm.?.*;
    common_modes = cm.?.*;
    const pool = objc.Pool.push();
    defer pool.pop();
    // A headless run has no app of AppKit yet; a window of WebKit needs
    // one. It shows no icon in the Dock. On iOS the app of UIKit runs.
    if (!is_ios) openApp();
    if (!makeClasses()) {
        why = "no web view: the classes of the engine did not register";
        return error.Unavailable;
    }
    const bundle = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, cls("NSBundle"), "bundleWithIdentifier:", .{objc.tempString("com.apple.WebKit")});
    var ver: []const u8 = "";
    if (bundle) |b| if (objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, b, "objectForInfoDictionaryKey:", .{objc.tempString("CFBundleVersion")})) |s| {
        ver = objc.utf8(s);
    };
    const text = std.fmt.bufPrint(&version_buf, "wkwebview {s}", .{ver}) catch version_buf[0..0];
    version_len = text.len;
    hostloop.loop = .{ .run = runLoop, .wake = wakeLoop };
    state = .ready;
}

fn openApp() void {
    const nsapp: ?*?Id = @ptrCast(@alignCast(dlsym(rtldDefault(), "NSApp")));
    const had_app = if (nsapp) |p| p.* != null else false;
    const app = objc.call(fn (Class, Sel) callconv(.c) Id, cls("NSApplication"), "sharedApplication", .{});
    // NSApplicationActivationPolicyProhibited
    if (!had_app) _ = objc.call(fn (Id, Sel, isize) callconv(.c) bool, app, "setActivationPolicy:", .{2});
}

fn runLoop(timeout_us: i64) bool {
    const pool = objc.Pool.push();
    defer pool.pop();
    // kCFRunLoopRunFinished: the mode has no source or timer.
    return f.CFRunLoopRunInMode(default_mode, @as(f64, @floatFromInt(timeout_us)) / 1e6, 1) != 1;
}

fn wakeLoop() void {
    f.CFRunLoopWakeUp(f.CFRunLoopGetMain());
}

fn makeClasses() bool {
    if (handler_class != null) return true;
    const h = objc.ClassBuilder.begin("NSObject", "ZtkWebViewHandler") orelse return false;
    h.method("userContentController:didReceiveScriptMessage:", @ptrCast(&onMessage), "v@:@@");
    h.method("webView:didFinishNavigation:", @ptrCast(&onFinish), "v@:@@");
    h.method("webView:decidePolicyForNavigationAction:decisionHandler:", @ptrCast(&onPolicy), "v@:@@@?");
    h.method("webViewWebContentProcessDidTerminate:", @ptrCast(&onCrash), "v@:@");
    h.method("observeValueForKeyPath:ofObject:change:context:", @ptrCast(&onObserve), "v@:@@@^v");
    h.method("tick:", @ptrCast(&onTick), "v@:@");
    _ = h.protocol("WKScriptMessageHandler");
    _ = h.protocol("WKNavigationDelegate");
    handler_class = h.finish();
    if (is_ios) return true;
    const w = objc.ClassBuilder.begin("NSWindow", "ZtkWebViewWindow") orelse return false;
    w.method("isKeyWindow", @ptrCast(&windowIsKey), "c@:");
    w.method("canBecomeKeyWindow", @ptrCast(&windowNo), "c@:");
    w.method("canBecomeMainWindow", @ptrCast(&windowNo), "c@:");
    window_class = w.finish();
    return true;
}

/// A view: the window and the web view, and the last frame. The main
/// thread owns all of it.
pub const View = struct {
    id: u32,
    web: ?Id = null,
    win: ?Id = null,
    /// iOS: the window of the app that holds the web view. The view does
    /// not own it.
    host: ?Id = null,
    handler: ?Id = null,
    timer: ?Id = null,
    /// The size in device pixels and the zoom (the scale of ztk).
    w: u32 = 1,
    h: u32 = 1,
    zoom: f64 = 1,
    background: [4]u8 = .{ 255, 255, 255, 255 },
    intercept: bool = false,
    focused: bool = false,
    /// A snapshot runs; the view waits for its end before it frees.
    busy: bool = false,
    dead: bool = false,
    /// The buttons that are down, bits 1 to 3.
    buttons: u8 = 0,
    /// The decision handlers of `-navigate` that wait for `decide`.
    pending: std.ArrayListUnmanaged(*anyopaque) = .empty,
    /// The last frame in straight RGBA, `fw` by `fh`, and the buffer of
    /// the next snapshot.
    frame: []u8 = &.{},
    next: []u8 = &.{},
    fw: u32 = 0,
    fh: u32 = 0,
    frame_new: bool = false,
    frame_sent: bool = false,
};

pub const Options = struct {
    bridge: [:0]const u8,
    devtools: bool = false,
    intercept: bool = false,
    background: [4]u8 = .{ 255, 255, 255, 255 },
};

pub const Mods = packed struct(u8) { shift: bool = false, lock: bool = false, control: bool = false, alt: bool = false, super: bool = false, _pad: u3 = 0 };
pub const PointerKind = enum(u8) { motion, press, release, enter, leave };

/// Far off each screen, so no part of the window shows.
const offscreen: f64 = -30000;

fn logical(v: *const View) Size {
    return .{ .w = @as(f64, @floatFromInt(v.w)) / v.zoom, .h = @as(f64, @floatFromInt(v.h)) / v.zoom };
}

/// A new view; its messages go to the hub with the id `id`.
pub fn create(id: u32, o: Options) !*View {
    if (comptime !supported) return error.Unavailable;
    const v = try gpa.create(View);
    v.* = .{ .id = id, .intercept = o.intercept, .background = o.background };
    const pool = objc.Pool.push();
    defer pool.pop();
    const cfg = objc.new(cls("WKWebViewConfiguration"));
    defer objc.release(cfg);
    const ucc = objc.call(fn (Id, Sel) callconv(.c) Id, cfg, "userContentController", .{});
    const handler = objc.new(handler_class.?);
    objc.setData(handler, v);
    v.handler = handler;
    objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, ucc, "addScriptMessageHandler:name:", .{ handler, objc.tempString("ztk") });
    // iOS: `input.js` tells when a field of the page takes the focus.
    if (is_ios) objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, ucc, "addScriptMessageHandler:name:", .{ handler, objc.tempString("ztkInput") });
    const script_obj = objc.call(fn (Class, Sel) callconv(.c) Id, cls("WKUserScript"), "alloc", .{});
    // WKUserScriptInjectionTimeAtDocumentStart, the main frame only.
    const script = objc.call(fn (Id, Sel, Id, isize, bool) callconv(.c) Id, script_obj, "initWithSource:injectionTime:forMainFrameOnly:", .{ objc.tempString(o.bridge), 0, true });
    objc.call(fn (Id, Sel, Id) callconv(.c) void, ucc, "addUserScript:", .{script});
    objc.release(script);
    if (is_ios) {
        const in_obj = objc.call(fn (Class, Sel) callconv(.c) Id, cls("WKUserScript"), "alloc", .{});
        const in_script = objc.call(fn (Id, Sel, Id, isize, bool) callconv(.c) Id, in_obj, "initWithSource:injectionTime:forMainFrameOnly:", .{ objc.tempString(input_js), 0, true });
        objc.call(fn (Id, Sel, Id) callconv(.c) void, ucc, "addUserScript:", .{in_script});
        objc.release(in_script);
    }
    const frame: Rect = .{ .origin = .{ .x = 0, .y = 0 }, .size = logical(v) };
    const web_obj = objc.call(fn (Class, Sel) callconv(.c) Id, cls("WKWebView"), "alloc", .{});
    const web = objc.call(fn (Id, Sel, Rect, Id) callconv(.c) Id, web_obj, "initWithFrame:configuration:", .{ frame, cfg });
    v.web = web;
    objc.call(fn (Id, Sel, ?Id) callconv(.c) void, web, "setNavigationDelegate:", .{handler});
    // The page draws on the background of the widget (`toRgba`).
    if (is_ios) {
        objc.call(fn (Id, Sel, bool) callconv(.c) void, web, "setOpaque:", .{false});
        const clear = objc.call(fn (Class, Sel) callconv(.c) Id, cls("UIColor"), "clearColor", .{});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, web, "setBackgroundColor:", .{clear});
        objc.call(fn (Id, Sel, bool) callconv(.c) void, web, "setUserInteractionEnabled:", .{false});
        // The web view is at the top of the window, under the status bar:
        // with no inset of the safe area, the page starts at the top of
        // the frame. (UIScrollViewContentInsetAdjustmentNever)
        const sv = objc.call(fn (Id, Sel) callconv(.c) Id, web, "scrollView", .{});
        objc.call(fn (Id, Sel, isize) callconv(.c) void, sv, "setContentInsetAdjustmentBehavior:", .{2});
    } else {
        objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, web, "setValue:forKey:", .{ boolNumber(false), objc.tempString("drawsBackground") });
    }
    for ([_][]const u8{ "title", "URL" }) |k| {
        // NSKeyValueObservingOptionNew
        objc.call(fn (Id, Sel, Id, Id, usize, ?*anyopaque) callconv(.c) void, web, "addObserver:forKeyPath:options:context:", .{ handler, objc.tempString(k), 1, null });
    }
    if (responds(web, "_setWindowOcclusionDetectionEnabled:")) objc.call(fn (Id, Sel, bool) callconv(.c) void, web, "_setWindowOcclusionDetectionEnabled:", .{false});
    setDevtools(v, o.devtools);
    if (is_ios) {
        attach(v);
    } else makeWindow(v, web, frame.size);
    const timer = objc.call(fn (Class, Sel, f64, Id, Sel, ?Id, bool) callconv(.c) Id, cls("NSTimer"), "timerWithTimeInterval:target:selector:userInfo:repeats:", .{ 1.0 / 60.0, handler, objc.sel("tick:"), null, true });
    v.timer = objc.call(fn (Id, Sel) callconv(.c) Id, timer, "retain", .{});
    const rl = objc.call(fn (Class, Sel) callconv(.c) Id, cls("NSRunLoop"), "mainRunLoop", .{});
    objc.call(fn (Id, Sel, Id, *const anyopaque) callconv(.c) void, rl, "addTimer:forMode:", .{ timer, common_modes });
    return v;
}

/// iOS: puts the web view in the first window of the app, under the
/// view of ztk. A view made before the app has a window waits for the
/// next tick.
fn attach(v: *View) void {
    if (v.host != null) return;
    const web = v.web orelse return;
    const app = objc.call(fn (Class, Sel) callconv(.c) Id, cls("UIApplication"), "sharedApplication", .{});
    const windows = objc.call(fn (Id, Sel) callconv(.c) Id, app, "windows", .{});
    const win = objc.call(fn (Id, Sel) callconv(.c) ?Id, windows, "firstObject", .{}) orelse return;
    objc.call(fn (Id, Sel, Id, isize) callconv(.c) void, win, "insertSubview:atIndex:", .{ web, 0 });
    v.host = win;
}

/// macOS: the borderless window off the screen that holds the web view.
fn makeWindow(v: *View, web: Id, size: Size) void {
    const win_obj = objc.call(fn (Class, Sel) callconv(.c) Id, window_class.?, "alloc", .{});
    // NSWindowStyleMaskBorderless, NSBackingStoreBuffered.
    const win = objc.call(fn (Id, Sel, Rect, usize, usize, bool) callconv(.c) Id, win_obj, "initWithContentRect:styleMask:backing:defer:", .{ Rect{ .origin = .{ .x = offscreen, .y = offscreen }, .size = size }, 0, 2, false });
    v.win = win;
    objc.setData(win, null);
    objc.call(fn (Id, Sel, bool) callconv(.c) void, win, "setReleasedWhenClosed:", .{false});
    objc.call(fn (Id, Sel, bool) callconv(.c) void, win, "setExcludedFromWindowsMenu:", .{true});
    objc.call(fn (Id, Sel, bool) callconv(.c) void, win, "setIgnoresMouseEvents:", .{true});
    objc.call(fn (Id, Sel, bool) callconv(.c) void, win, "setAcceptsMouseMovedEvents:", .{true});
    // NSWindowCollectionBehaviorTransient | IgnoresCycle
    objc.call(fn (Id, Sel, usize) callconv(.c) void, win, "setCollectionBehavior:", .{(1 << 3) | (1 << 6)});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, win, "setContentView:", .{web});
    objc.call(fn (Id, Sel) callconv(.c) void, win, "orderFrontRegardless", .{});
    objc.setData(win, v);
}

fn responds(obj: Id, selector: [*:0]const u8) bool {
    return objc.call(fn (Id, Sel, Sel) callconv(.c) bool, obj, "respondsToSelector:", .{objc.sel(selector)});
}

fn boolNumber(b: bool) Id {
    return objc.call(fn (Class, Sel, bool) callconv(.c) Id, cls("NSNumber"), "numberWithBool:", .{b});
}

/// Closes the window, stops the timer and the observers, and frees the
/// view, or leaves that to the end of a snapshot that runs. The caller
/// does not use `v` after.
pub fn destroy(v: *View) void {
    const pool = objc.Pool.push();
    defer pool.pop();
    if (v.timer) |t| {
        objc.call(fn (Id, Sel) callconv(.c) void, t, "invalidate", .{});
        objc.release(t);
    }
    // WebKit wants an answer for each decision handler.
    for (v.pending.items) |b| {
        block.call(void, b, .{@as(isize, 0)});
        _Block_release(b);
    }
    v.pending.deinit(gpa);
    if (v.web) |web| {
        const handler = v.handler.?;
        for ([_][]const u8{ "title", "URL" }) |k| objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, web, "removeObserver:forKeyPath:", .{ handler, objc.tempString(k) });
        objc.call(fn (Id, Sel, ?Id) callconv(.c) void, web, "setNavigationDelegate:", .{null});
        objc.call(fn (Id, Sel) callconv(.c) void, web, "stopLoading", .{});
        const cfg = objc.call(fn (Id, Sel) callconv(.c) Id, web, "configuration", .{});
        const ucc = objc.call(fn (Id, Sel) callconv(.c) Id, cfg, "userContentController", .{});
        objc.call(fn (Id, Sel, Id) callconv(.c) void, ucc, "removeScriptMessageHandlerForName:", .{objc.tempString("ztk")});
        if (is_ios) objc.call(fn (Id, Sel, Id) callconv(.c) void, ucc, "removeScriptMessageHandlerForName:", .{objc.tempString("ztkInput")});
    }
    if (is_ios) if (v.web) |web| objc.call(fn (Id, Sel) callconv(.c) void, web, "removeFromSuperview", .{});
    if (v.win) |win| {
        objc.setData(win, null);
        objc.call(fn (Id, Sel) callconv(.c) void, win, "close", .{});
        objc.release(win);
    }
    if (v.web) |web| objc.release(web);
    if (v.handler) |h| {
        objc.setData(h, null);
        objc.release(h);
    }
    v.dead = true;
    gpa.free(v.frame);
    gpa.free(v.next);
    v.frame = &.{};
    v.next = &.{};
    if (!v.busy) gpa.destroy(v);
}

/// The size of the page in device pixels, and the zoom (the scale of ztk).
pub fn resize(v: *View, w: u32, h: u32, zoom: f32) void {
    v.w = @max(w, 1);
    v.h = @max(h, 1);
    v.zoom = if (zoom > 0) zoom else 1;
    if (is_ios) {
        const web = v.web orelse return;
        objc.call(fn (Id, Sel, Rect) callconv(.c) void, web, "setFrame:", .{Rect{ .origin = .{ .x = 0, .y = 0 }, .size = logical(v) }});
        return;
    }
    const win = v.win orelse return;
    objc.call(fn (Id, Sel, Size) callconv(.c) void, win, "setContentSize:", .{logical(v)});
    objc.call(fn (Id, Sel, Point) callconv(.c) void, win, "setFrameOrigin:", .{Point{ .x = offscreen, .y = offscreen }});
}

pub fn load(v: *View, url: []const u8) void {
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    const u = objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, cls("NSURL"), "URLWithString:", .{objc.tempString(url)}) orelse return;
    const req = objc.call(fn (Class, Sel, Id) callconv(.c) Id, cls("NSURLRequest"), "requestWithURL:", .{u});
    _ = objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, web, "loadRequest:", .{req});
}

pub fn html(v: *View, text: []const u8, base: []const u8) void {
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    const b: ?Id = if (base.len > 0) objc.call(fn (Class, Sel, Id) callconv(.c) ?Id, cls("NSURL"), "URLWithString:", .{objc.tempString(base)}) else null;
    _ = objc.call(fn (Id, Sel, Id, ?Id) callconv(.c) ?Id, web, "loadHTMLString:baseURL:", .{ objc.tempString(text), b });
}

/// Runs a script in the page, with no answer. The bridge sends the answer.
pub fn run(v: *View, js: []const u8) void {
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    objc.call(fn (Id, Sel, Id, ?*anyopaque) callconv(.c) void, web, "evaluateJavaScript:completionHandler:", .{ objc.tempString(js), null });
}

fn sendWeb(v: *View, selector: [*:0]const u8) void {
    const web = v.web orelse return;
    _ = objc.call(fn (Id, Sel) callconv(.c) ?Id, web, selector, .{});
}

pub fn back(v: *View) void {
    sendWeb(v, "goBack");
}
pub fn forward(v: *View) void {
    sendWeb(v, "goForward");
}
pub fn reload(v: *View) void {
    sendWeb(v, "reload");
}
pub fn stop(v: *View) void {
    sendWeb(v, "stopLoading");
}

/// True: each navigation of the main frame waits for `decide`.
pub fn setIntercept(v: *View, on: bool) void {
    v.intercept = on;
}

/// The Web Inspector of Safari can open the page (macOS 13.3 and later).
pub fn setDevtools(v: *View, on: bool) void {
    const web = v.web orelse return;
    if (responds(web, "setInspectable:")) objc.call(fn (Id, Sel, bool) callconv(.c) void, web, "setInspectable:", .{on});
}

/// The answer of `-navigate` for the request `token` of a `.navigate` message.
pub fn decide(v: *View, token: u64, allow: bool) void {
    for (v.pending.items, 0..) |b, i| if (@intFromPtr(b) == token) {
        _ = v.pending.swapRemove(i);
        // WKNavigationActionPolicyCancel 0, Allow 1.
        block.call(void, b, .{@as(isize, @intFromBool(allow))});
        _Block_release(b);
        return;
    };
}

// ---- Input ----

const flag_lock: u64 = 1 << 16;
const flag_shift: u64 = 1 << 17;
const flag_control: u64 = 1 << 18;
const flag_option: u64 = 1 << 19;
const flag_command: u64 = 1 << 20;

fn flags(m: Mods) u64 {
    var bits: u64 = 0;
    if (m.lock) bits |= flag_lock;
    if (m.shift) bits |= flag_shift;
    if (m.control) bits |= flag_control;
    if (m.alt) bits |= flag_option;
    if (m.super) bits |= flag_command;
    return bits;
}

fn windowNumber(win: Id) isize {
    return objc.call(fn (Id, Sel) callconv(.c) isize, win, "windowNumber", .{});
}

fn now() f64 {
    const info = objc.call(fn (Class, Sel) callconv(.c) Id, cls("NSProcessInfo"), "processInfo", .{});
    return objc.call(fn (Id, Sel) callconv(.c) f64, info, "systemUptime", .{});
}

/// A point of the page in the coordinates of the window: up from the
/// bottom.
fn inWindow(v: *const View, x: f32, y: f32) Point {
    return .{ .x = x, .y = logical(v).h - y };
}

/// A pointer event at `x`, `y` in logical pixels of the page.
pub fn pointer(v: *View, kind: PointerKind, x: f32, y: f32, button: u8, count: u8, mods: Mods) void {
    if (is_ios) return pageCall(v, "__ztkIn.p({d},{d},{d},{d},{d},{d})", .{ @intFromEnum(kind), x, y, button, count, @as(u8, @bitCast(mods)) });
    const win = v.win orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    // NSEventType: LeftMouseDown 1, Up 2, RightMouseDown 3, Up 4,
    // MouseMoved 5, LeftMouseDragged 6, RightMouseDragged 7,
    // OtherMouseDown 25, Up 26, OtherMouseDragged 27.
    const t: usize = switch (kind) {
        .press => switch (button) {
            1 => 1,
            3 => 3,
            else => 25,
        },
        .release => switch (button) {
            1 => 2,
            3 => 4,
            else => 26,
        },
        .motion, .enter, .leave => if (v.buttons & 2 != 0) 6 else if (v.buttons & 8 != 0) 7 else if (v.buttons & 4 != 0) 27 else 5,
    };
    if (kind == .press and button < 4) v.buttons |= @as(u8, 1) << @intCast(button);
    if (kind == .release and button < 4) v.buttons &= ~(@as(u8, 1) << @intCast(button));
    const ev = objc.call(fn (Class, Sel, usize, Point, u64, f64, isize, ?Id, isize, isize, f32) callconv(.c) ?Id, cls("NSEvent"), "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:", .{
        t, inWindow(v, x, y), flags(mods), now(), windowNumber(win), null, 0, @as(isize, if (kind == .press or kind == .release) @max(count, 1) else 0), @as(f32, if (kind == .press) 1.0 else 0.0),
    }) orelse return;
    objc.call(fn (Id, Sel, Id) callconv(.c) void, win, "sendEvent:", .{ev});
}

/// A wheel or a touchpad scroll: `dx`, `dy` in steps of the wheel, down
/// and right positive.
pub fn scroll(v: *View, x: f32, y: f32, dx: f32, dy: f32, mods: Mods) void {
    if (is_ios) return pageCall(v, "__ztkIn.w({d},{d},{d},{d},{d})", .{ x, y, dx * 40, dy * 40, @as(u8, @bitCast(mods)) });
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    // kCGScrollEventUnitPixel: 40 pixels for a step of the wheel; up and
    // left are positive in CoreGraphics.
    const cg = mf.CGEventCreateScrollWheelEvent2(null, 0, 2, @intFromFloat(-dy * 40), @intFromFloat(-dx * 40), 0) orelse return;
    defer f.CFRelease(cg);
    // An event that CoreGraphics makes has no window, so its location in
    // the window is its location on the screen: the engine gives it the
    // point in the window, turned into the global coordinates of
    // CoreGraphics (down from the top of the main screen), and sends it
    // to the web view itself.
    const p = inWindow(v, x, y);
    const screen = objc.call(fn (Class, Sel) callconv(.c) ?Id, cls("NSScreen"), "mainScreen", .{});
    const top: f64 = if (screen) |sc| objc.callStruct(Rect, sc, "frame").size.h else 0;
    mf.CGEventSetLocation(cg, .{ .x = p.x, .y = top - p.y });
    mf.CGEventSetFlags(cg, flags(mods));
    const ev = objc.call(fn (Class, Sel, *anyopaque) callconv(.c) ?Id, cls("NSEvent"), "eventWithCGEvent:", .{cg}) orelse return;
    objc.call(fn (Id, Sel, Id) callconv(.c) void, web, "scrollWheel:", .{ev});
}

/// The key code of a Mac keyboard and the character of `NSEvent` for a
/// keysym with no text, such as an arrow (the function keys of
/// NSEvent.h).
/// A key with no text: its X keysym, its key code of macOS, and the
/// character of NSEvent for it. The Chromium engine uses it too.
pub const Special = struct { sym: u32, code: u16, char: u16 };
const specials = [_]Special{
    .{ .sym = 0xff0d, .code = 0x24, .char = 0x0d }, // Return
    .{ .sym = 0xff8d, .code = 0x4c, .char = 0x03 }, // KP_Enter
    .{ .sym = 0xff09, .code = 0x30, .char = 0x09 }, // Tab
    .{ .sym = 0xfe20, .code = 0x30, .char = 0x19 }, // ISO_Left_Tab
    .{ .sym = 0xff08, .code = 0x33, .char = 0x7f }, // BackSpace
    .{ .sym = 0xff1b, .code = 0x35, .char = 0x1b }, // Escape
    .{ .sym = 0xffff, .code = 0x75, .char = 0xf728 }, // Delete
    .{ .sym = 0xff50, .code = 0x73, .char = 0xf729 }, // Home
    .{ .sym = 0xff57, .code = 0x77, .char = 0xf72b }, // End
    .{ .sym = 0xff55, .code = 0x74, .char = 0xf72c }, // Prior
    .{ .sym = 0xff56, .code = 0x79, .char = 0xf72d }, // Next
    .{ .sym = 0xff51, .code = 0x7b, .char = 0xf702 }, // Left
    .{ .sym = 0xff53, .code = 0x7c, .char = 0xf703 }, // Right
    .{ .sym = 0xff52, .code = 0x7e, .char = 0xf700 }, // Up
    .{ .sym = 0xff54, .code = 0x7d, .char = 0xf701 }, // Down
};

pub fn special(sym: u32) ?Special {
    for (specials) |s| if (s.sym == sym) return s;
    // F1 to F12: 0xffbe and up, the characters 0xf704 and up.
    const fcodes = [_]u16{ 0x7a, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6d, 0x67, 0x6f };
    if (sym >= 0xffbe and sym < 0xffbe + fcodes.len) return .{ .sym = sym, .code = fcodes[sym - 0xffbe], .char = @intCast(0xf704 + (sym - 0xffbe)) };
    return null;
}

/// A key: `keysym` is an X keysym; `text` is what the key types.
pub fn key(v: *View, press: bool, keysym: u32, text: []const u8, mods: Mods) void {
    if (is_ios) {
        const k = keyName(keysym) orelse if (text.len > 0) text else return;
        const t = if (keyName(keysym) != null) "" else text;
        var kb: std.Io.Writer.Allocating = .init(gpa);
        defer kb.deinit();
        var tb: std.Io.Writer.Allocating = .init(gpa);
        defer tb.deinit();
        std.json.Stringify.value(k, .{}, &kb.writer) catch return;
        std.json.Stringify.value(t, .{}, &tb.writer) catch return;
        return pageCall(v, "__ztkIn.k({d},{s},{s},{d})", .{ @intFromBool(press), kb.written(), tb.written(), @as(u8, @bitCast(mods)) });
    }
    const win = v.win orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    var code: u16 = 0;
    var chars: Id = undefined;
    if (special(keysym)) |s| {
        code = s.code;
        const one = [1]u16{s.char};
        chars = objc.call(fn (Class, Sel, [*]const u16, usize) callconv(.c) Id, cls("NSString"), "stringWithCharacters:length:", .{ &one, 1 });
    } else if (text.len > 0) {
        chars = objc.tempString(text);
    } else return; // A modifier alone: the flags of the next key carry it.
    // NSEventTypeKeyDown 10, KeyUp 11.
    const ev = objc.call(fn (Class, Sel, usize, Point, u64, f64, isize, ?Id, Id, Id, bool, u16) callconv(.c) ?Id, cls("NSEvent"), "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:", .{
        @as(usize, if (press) 10 else 11), Point{ .x = 0, .y = 0 }, flags(mods), now(), windowNumber(win), null, chars, chars, false, code,
    }) orelse return;
    objc.call(fn (Id, Sel, Id) callconv(.c) void, win, "sendEvent:", .{ev});
}

/// The focus of the widget: the window says that it is key, and WebKit
/// hears of the change.
pub fn focus(v: *View, on: bool) void {
    if (is_ios) {
        v.focused = on;
        if (!on) pageCall(v, "__ztkIn.blur()", .{});
        return;
    }
    const win = v.win orelse return;
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    if (v.focused == on) return;
    v.focused = on;
    if (on) _ = objc.call(fn (Id, Sel, Id) callconv(.c) bool, win, "makeFirstResponder:", .{web});
    const center = objc.call(fn (Class, Sel) callconv(.c) Id, cls("NSNotificationCenter"), "defaultCenter", .{});
    const note = objc.tempString(if (on) "NSWindowDidBecomeKeyNotification" else "NSWindowDidResignKeyNotification");
    objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, center, "postNotificationName:object:", .{ note, win });
}

/// iOS: runs a call of `input.js` in the page.
fn pageCall(v: *View, comptime fmt: []const u8, args: anytype) void {
    var buf: [512]u8 = undefined;
    const js = std.fmt.bufPrint(&buf, fmt, args) catch {
        const big = std.fmt.allocPrint(gpa, fmt, args) catch return;
        defer gpa.free(big);
        return run(v, big);
    };
    run(v, js);
}

/// The key of a KeyboardEvent for a keysym with no text, or null.
fn keyName(sym: u32) ?[]const u8 {
    return switch (sym) {
        0xff08 => "Backspace",
        0xff09, 0xfe20 => "Tab",
        0xff0d, 0xff8d => "Enter",
        0xff1b => "Escape",
        0xffff => "Delete",
        0xff50 => "Home",
        0xff57 => "End",
        0xff55 => "PageUp",
        0xff56 => "PageDown",
        0xff51 => "ArrowLeft",
        0xff52 => "ArrowUp",
        0xff53 => "ArrowRight",
        0xff54 => "ArrowDown",
        0xffbe...0xffc9 => ([_][]const u8{ "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12" })[sym - 0xffbe],
        else => null,
    };
}

/// Copies the last frame into `out` (resized to `w * h * 4`) when it is
/// new. Gives the size, or null when no new frame exists.
pub fn takeFrame(v: *View, out: *std.ArrayListUnmanaged(u8), alloc: std.mem.Allocator) ?[2]u32 {
    v.frame_sent = false;
    if (!v.frame_new) return null;
    v.frame_new = false;
    out.resize(alloc, v.frame.len) catch return null;
    @memcpy(out.items, v.frame);
    return .{ v.fw, v.fh };
}

// ---- The methods of the classes of the engine ----

fn windowIsKey(self: Id, _: Sel) callconv(.c) bool {
    const v: *View = @ptrCast(@alignCast(objc.getData(self) orelse return false));
    return v.focused;
}

fn windowNo(_: Id, _: Sel) callconv(.c) bool {
    return false;
}

fn viewOf(handler: Id) ?*View {
    return @ptrCast(@alignCast(objc.getData(handler) orelse return null));
}

fn urlOf(web: Id) []const u8 {
    const u = objc.call(fn (Id, Sel) callconv(.c) ?Id, web, "URL", .{}) orelse return "";
    const s = objc.call(fn (Id, Sel) callconv(.c) ?Id, u, "absoluteString", .{}) orelse return "";
    return objc.utf8(s);
}

fn onMessage(self: Id, _: Sel, _: Id, msg: Id) callconv(.c) void {
    const v = viewOf(self) orelse return;
    const body = objc.call(fn (Id, Sel) callconv(.c) ?Id, msg, "body", .{}) orelse return;
    // The bridge sends strings; another value goes as its description.
    const is_string = objc.call(fn (Id, Sel, Class) callconv(.c) bool, body, "isKindOfClass:", .{cls("NSString")});
    const s = if (is_string) body else objc.call(fn (Id, Sel) callconv(.c) Id, body, "description", .{});
    const handler_name = objc.utf8(objc.call(fn (Id, Sel) callconv(.c) Id, msg, "name", .{}));
    hub.push(v.id, if (std.mem.eql(u8, handler_name, "ztkInput")) .editing else .message, objc.utf8(s), 0);
}

fn onFinish(self: Id, _: Sel, web: Id, _: ?Id) callconv(.c) void {
    const v = viewOf(self) orelse return;
    hub.push(v.id, .loaded, urlOf(web), 0);
}

fn onCrash(self: Id, _: Sel, _: Id) callconv(.c) void {
    const v = viewOf(self) orelse return;
    hub.push(v.id, .crashed, "crash", 0);
}

fn onObserve(self: Id, _: Sel, path: Id, obj: Id, _: ?Id, _: ?*anyopaque) callconv(.c) void {
    const v = viewOf(self) orelse return;
    const p = objc.utf8(path);
    if (std.mem.eql(u8, p, "title")) {
        const t = objc.call(fn (Id, Sel) callconv(.c) ?Id, obj, "title", .{});
        hub.push(v.id, .title, if (t) |s| objc.utf8(s) else "", 0);
    } else if (std.mem.eql(u8, p, "URL")) {
        hub.push(v.id, .url, urlOf(obj), 0);
    }
}

fn onPolicy(self: Id, _: Sel, _: Id, action: Id, handler: *anyopaque) callconv(.c) void {
    const v = viewOf(self) orelse return block.call(void, handler, .{@as(isize, 1)});
    const target = objc.call(fn (Id, Sel) callconv(.c) ?Id, action, "targetFrame", .{});
    const main_frame = if (target) |t| objc.call(fn (Id, Sel) callconv(.c) bool, t, "isMainFrame", .{}) else true;
    if (!v.intercept or !main_frame) return block.call(void, handler, .{@as(isize, 1)});
    const req = objc.call(fn (Id, Sel) callconv(.c) Id, action, "request", .{});
    const u = objc.call(fn (Id, Sel) callconv(.c) ?Id, req, "URL", .{});
    const s = if (u) |x| objc.call(fn (Id, Sel) callconv(.c) ?Id, x, "absoluteString", .{}) else null;
    const copy = _Block_copy(handler) orelse return block.call(void, handler, .{@as(isize, 1)});
    v.pending.append(gpa, copy) catch {
        _Block_release(copy);
        return block.call(void, handler, .{@as(isize, 1)});
    };
    hub.push(v.id, .navigate, if (s) |x| objc.utf8(x) else "", @intFromPtr(copy));
}

// ---- Frames ----

const SnapData = extern struct { view: *View };
const SnapInvoke = fn (*anyopaque, ?Id, ?Id) callconv(.c) void;
const SnapBlock = block.Block(SnapData, SnapInvoke);
const snap_descriptor: block.Descriptor = .{ .size = @sizeOf(SnapBlock), .signature = "v@?@@" };

fn onTick(self: Id, _: Sel, _: Id) callconv(.c) void {
    const v = viewOf(self) orelse return;
    if (v.busy or v.dead) return;
    const web = v.web orelse return;
    const pool = objc.Pool.push();
    defer pool.pop();
    if (is_ios) {
        attach(v);
        if (v.host == null) return;
    }
    const cfg = objc.call(fn (Id, Sel) callconv(.c) Id, objc.new(cls("WKSnapshotConfiguration")), "autorelease", .{});
    // The width of the image in points: the device pixels over the
    // scale of the window or the screen, so the image has the pixels of
    // the view.
    const scale = if (is_ios)
        objc.call(fn (Id, Sel) callconv(.c) f64, objc.call(fn (Class, Sel) callconv(.c) Id, cls("UIScreen"), "mainScreen", .{}), "scale", .{})
    else
        objc.call(fn (Id, Sel) callconv(.c) f64, v.win orelse return, "backingScaleFactor", .{});
    const width = objc.call(fn (Class, Sel, f64) callconv(.c) Id, cls("NSNumber"), "numberWithDouble:", .{@as(f64, @floatFromInt(v.w)) / @max(scale, 1)});
    objc.call(fn (Id, Sel, Id) callconv(.c) void, cfg, "setSnapshotWidth:", .{width});
    const b = SnapBlock.createHeap(@ptrCast(&onSnapshot), &snap_descriptor, .{ .view = v }) catch return;
    v.busy = true;
    objc.call(fn (Id, Sel, Id, *anyopaque) callconv(.c) void, web, "takeSnapshotWithConfiguration:completionHandler:", .{ cfg, b.id() });
    b.release();
}

fn onSnapshot(p: *anyopaque, image: ?Id, _: ?Id) callconv(.c) void {
    const b: *SnapBlock = @ptrCast(@alignCast(p));
    const v = b.data.view;
    v.busy = false;
    if (v.dead) {
        gpa.destroy(v);
        return;
    }
    const img = image orelse return;
    const cg = if (is_ios)
        objc.call(fn (Id, Sel) callconv(.c) ?*anyopaque, img, "CGImage", .{}) orelse return
    else
        objc.call(fn (Id, Sel, ?*anyopaque, ?Id, ?Id) callconv(.c) ?*anyopaque, img, "CGImageForProposedRect:context:hints:", .{ null, null, null }) orelse return;
    const w: usize = v.w;
    const h: usize = v.h;
    if (v.next.len != w * h * 4) {
        gpa.free(v.next);
        v.next = gpa.alloc(u8, w * h * 4) catch {
            v.next = &.{};
            return;
        };
    }
    toRgba(v.next, w, h, cg, v.background);
    if (v.fw == v.w and v.fh == v.h and std.mem.eql(u8, v.frame, v.next)) return;
    std.mem.swap([]u8, &v.frame, &v.next);
    v.fw = v.w;
    v.fh = v.h;
    v.frame_new = true;
    if (!v.frame_sent) {
        v.frame_sent = true;
        hub.push(v.id, .frame, "", 0);
    }
}

/// Draws `img` into `dst`, `w` by `h` pixels of RGBA, over the opaque
/// color `bg`. Over an opaque color each pixel has an alpha of 255, so
/// the premultiplied pixels of CoreGraphics are straight RGBA.
fn toRgba(dst: []u8, w: usize, h: usize, img: *anyopaque, bg: [4]u8) void {
    // The colors of ztk are sRGB; a snapshot of iOS has a wider space.
    const space = f.CGColorSpaceCreateWithName(srgb_name) orelse return;
    defer f.CGColorSpaceRelease(space);
    // kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big: R G B A
    // in memory.
    const ctx = f.CGBitmapContextCreate(dst.ptr, w, h, 8, w * 4, space, 1 | (4 << 12)) orelse return;
    defer f.CGContextRelease(ctx);
    const all: Rect = .{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .w = @floatFromInt(w), .h = @floatFromInt(h) } };
    f.CGContextSetRGBFillColor(ctx, @as(f64, @floatFromInt(bg[0])) / 255, @as(f64, @floatFromInt(bg[1])) / 255, @as(f64, @floatFromInt(bg[2])) / 255, 1);
    f.CGContextFillRect(ctx, all);
    f.CGContextDrawImage(ctx, all, img);
}
