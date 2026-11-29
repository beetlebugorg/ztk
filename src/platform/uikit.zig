//! The UIKit backend of iOS. `run` starts `UIApplicationMain` with an
//! application delegate and a scene delegate that the backend makes at
//! run time. When the first `UIWindowScene` connects, the scene delegate
//! runs the body of the program (the script and its event loop) from the
//! main run loop, and the process ends with the exit code of the body.
//!
//! Each ztk window is a `UIWindow` of that scene, with a view controller
//! and a view of a class that the backend makes. The view has a
//! `CAMetalLayer` as a sublayer, and the render thread of the window
//! draws into its drawables with the Metal renderer of macOS. The window
//! fills the scene: its size is the bounds of the view in points, and
//! `layoutSubviews` gives a `resize` event when they change. The frame
//! clock is a `CADisplayLink`, which runs only between a `requestFrame`
//! and the `frame` event that answers it.
//!
//! UIKit runs on the main thread, and the body runs on it inside the run
//! loop. `wait` runs the main run loop with a time limit, and a callback
//! that adds an event during a wait stops that run of the loop. `poll`
//! runs the loop with no wait for up to 256 sources.
//!
//! The first finger of a view goes through `touch.zig`: a `motion` to the
//! point and a press of button 1, a `motion` for each move, then a
//! release and a `leave`. Other fingers give no events yet. In the
//! background the window draws no frame, because the system stops an app
//! that sends work to the GPU there.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../sys/objc.zig");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const loop = @import("../loop.zig");
const metal = @import("../render/metal.zig");
const touch = @import("touch.zig");
const Event = event.Event;
const Window = plat.Window;
const Platform = plat.Platform;
const Frame = @import("../scene.zig").Frame;
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

const CGPoint = extern struct { x: f64, y: f64 };
const CGSize = extern struct { w: f64, h: f64 };
const CGRect = extern struct { origin: CGPoint, size: CGSize };

extern "c" fn UIApplicationMain(argc: c_int, argv: ?[*]?[*:0]u8, principal: ?Id, delegate: ?Id) c_int;
extern "c" fn CFRunLoopGetMain() *anyopaque;
extern "c" fn CFRunLoopRunInMode(mode: *const anyopaque, seconds: f64, return_after_source: bool) i32;
extern "c" fn CFRunLoopStop(rl: *anyopaque) void;
extern "c" const kCFRunLoopDefaultMode: *const anyopaque;
extern "c" const NSRunLoopCommonModes: Id;
extern "c" fn CGColorSpaceCreateWithName(name: *const anyopaque) ?*anyopaque;
extern "c" fn CGColorSpaceRelease(space: *anyopaque) void;
extern "c" const kCGColorSpaceSRGB: *const anyopaque;

/// `kCFRunLoopRunHandledSource` of `CFRunLoopRunInMode`.
const run_handled_source: i32 = 4;

/// The body of the program, the scene of its windows, and its state in
/// the background. The delegates of UIKit reach them here.
var start_body: ?*const fn () u8 = null;
var scene: ?Id = null;
var in_background = false;
var backend: ?*UIKit = null;

/// Starts UIKit and runs `body` when the first scene connects. It does
/// not return: the process ends with the exit code of `body`.
pub fn run(body: *const fn () u8) noreturn {
    start_body = body;
    _ = sceneDelegateClass();
    const name = objc.nsString("ZtkAppDelegate");
    _ = appDelegateClass();
    const code = UIApplicationMain(0, null, null, name);
    std.process.exit(@intCast(code & 0xff));
}

pub const Win = struct {
    owner: *UIKit,
    window: Window,
    ui_window: Id,
    controller: Id,
    view: Id,
    layer: Id,
    link: Id,
    frame_wanted: bool = false,
    renderer: *metal.Metal,
    atlas: Atlas,
    /// The first finger on the view, and its state as pointer events.
    finger: ?Id = null,
    touch: touch.Touch,
};

pub const UIKit = struct {
    gpa: std.mem.Allocator,
    view_class: Class,
    events: std.ArrayListUnmanaged(Event) = .empty,
    /// True while `wait` runs the run loop.
    waiting: bool = false,
    wins: std.ArrayListUnmanaged(*Win) = .empty,

    /// Gives the backend of the scene of `run`. It fails before the first
    /// scene connects, or off the main thread.
    pub fn init(gpa: std.mem.Allocator) !*UIKit {
        if (pthread_main_np() == 0) return error.NotMainThread;
        if (scene == null) return error.NoScene;
        const a = try gpa.create(UIKit);
        a.* = .{ .gpa = gpa, .view_class = viewClass() };
        backend = a;
        return a;
    }

    pub fn deinit(a: *UIKit) void {
        backend = null;
        a.wins.deinit(a.gpa);
        a.events.deinit(a.gpa);
        a.gpa.destroy(a);
    }

    pub fn platform(a: *UIKit) Platform {
        return .{ .ptr = a, .vtable = &vtable, .live = true, .thread_safe_draw = true };
    }

    const vtable: Platform.VTable = .{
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
        .appearance = vAppearance,
    };

    fn self(ptr: *anyopaque) *UIKit {
        return @ptrCast(@alignCast(ptr));
    }

    /// Adds an event. During a wait, it stops the run of the run loop.
    fn push(a: *UIKit, e: Event) void {
        a.events.append(a.gpa, e) catch return;
        if (a.waiting) CFRunLoopStop(CFRunLoopGetMain());
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    // ---- Windows ----

    fn vCreateWindow(ptr: *anyopaque, opts: plat.WindowOptions) anyerror!*Window {
        _ = opts;
        const a = self(ptr);
        const pool = objc.Pool.push();
        defer pool.pop();
        const renderer = try metal.Metal.init(a.gpa, .{});
        errdefer renderer.deinit();
        const w = try a.gpa.create(Win);
        errdefer a.gpa.destroy(w);

        const ui_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIWindow").?, "alloc", .{});
        const ui_window = objc.call(fn (Id, Sel, Id) callconv(.c) Id, ui_alloc, "initWithWindowScene:", .{scene.?});
        const bounds = objc.call(fn (Id, Sel) callconv(.c) CGRect, ui_window, "bounds", .{});
        const controller = objc.new(objc.class("UIViewController").?);
        const view_alloc = objc.call(fn (Class, Sel) callconv(.c) Id, a.view_class, "alloc", .{});
        const view = objc.call(fn (Id, Sel, CGRect) callconv(.c) Id, view_alloc, "initWithFrame:", .{bounds});
        send(view, "setMultipleTouchEnabled:", .{true});
        send(controller, "setView:", .{view});

        const layer = objc.new(objc.class("CAMetalLayer").?);
        send(layer, "setDevice:", .{renderer.device});
        send(layer, "setPixelFormat:", .{@as(usize, metal.pixel_bgra8)});
        send(layer, "setFramebufferOnly:", .{true});
        send(layer, "setOpaque:", .{true});
        if (CGColorSpaceCreateWithName(kCGColorSpaceSRGB)) |space| {
            send(layer, "setColorspace:", .{space});
            CGColorSpaceRelease(space);
        }
        const view_layer = objc.call(fn (Id, Sel) callconv(.c) Id, view, "layer", .{});
        send(view_layer, "addSublayer:", .{layer});

        const screen = objc.call(fn (Id, Sel) callconv(.c) Id, scene.?, "screen", .{});
        const scale: f32 = @floatCast(objc.call(fn (Id, Sel) callconv(.c) f64, screen, "scale", .{}));
        const size = sizeOf(bounds);
        const link = objc.call(fn (Class, Sel, Id, Sel) callconv(.c) Id, objc.class("CADisplayLink").?, "displayLinkWithTarget:selector:", .{ view, objc.sel("ztkTick:") });
        _ = objc.call(fn (Id, Sel) callconv(.c) Id, link, "retain", .{});
        send(link, "setPaused:", .{true});
        const run_loop = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSRunLoop").?, "mainRunLoop", .{});
        objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, link, "addToRunLoop:forMode:", .{ run_loop, NSRunLoopCommonModes });

        w.* = .{
            .owner = a,
            .window = .{ .size = size, .scale = scale },
            .ui_window = ui_window,
            .controller = controller,
            .view = view,
            .layer = layer,
            .link = link,
            .renderer = renderer,
            .atlas = Atlas.init(a.gpa),
            .touch = .init(.{}, size),
        };
        w.window.impl = w;
        objc.setData(view, w);
        placeLayer(w, bounds);
        send(ui_window, "setRootViewController:", .{controller});
        send(ui_window, "makeKeyAndVisible", .{});
        a.wins.append(a.gpa, w) catch {};
        a.push(.{ .resize = .{ .window = &w.window, .size = size } });
        a.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
        return &w.window;
    }

    fn vDestroyWindow(ptr: *anyopaque, win: *Window) void {
        const a = self(ptr);
        const w = winOf(win);
        const pool = objc.Pool.push();
        defer pool.pop();
        var i: usize = 0;
        while (i < a.events.items.len) {
            if (a.events.items[i].window() == win) _ = a.events.orderedRemove(i) else i += 1;
        }
        send(w.link, "invalidate", .{});
        objc.release(w.link);
        objc.setData(w.view, null);
        send(w.ui_window, "setHidden:", .{true});
        objc.release(w.ui_window);
        objc.release(w.controller);
        objc.release(w.view);
        objc.release(w.layer);
        w.renderer.deinit();
        w.atlas.deinit();
        a.gpa.destroy(w);
        for (a.wins.items, 0..) |x, k| if (x == w) {
            _ = a.wins.swapRemove(k);
            break;
        };
    }

    /// A window on iOS has no title, and it fills the scene.
    fn vSetTitle(_: *anyopaque, _: *Window, _: []const u8) void {}

    fn vRequestSize(ptr: *anyopaque, win: *Window, _: geom.Size) void {
        // The size stays the size of the scene: the answer is a resize to it.
        self(ptr).push(.{ .resize = .{ .window = win, .size = win.size } });
    }

    fn vSetMinSize(_: *anyopaque, _: *Window, _: geom.Size) void {}

    fn vNowUs(_: *anyopaque) i64 {
        return nowUs();
    }

    fn nowUs() i64 {
        return loop.system_clock.now(null);
    }

    fn vAppearance(_: *anyopaque) plat.Appearance {
        const traits = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UITraitCollection").?, "currentTraitCollection", .{});
        // UIUserInterfaceStyleDark is 2.
        const style = objc.call(fn (Id, Sel) callconv(.c) isize, traits, "userInterfaceStyle", .{});
        return .{ .dark = style == 2 };
    }

    // ---- The frame clock ----

    fn vRequestFrame(_: *anyopaque, win: *Window) void {
        const w = winOf(win);
        if (w.frame_wanted) return;
        w.frame_wanted = true;
        if (!in_background) send(w.link, "setPaused:", .{false});
    }

    fn tick(w: *Win) void {
        send(w.link, "setPaused:", .{true});
        if (!w.frame_wanted or in_background) return;
        w.frame_wanted = false;
        w.owner.push(.{ .frame = .{ .window = &w.window, .time_us = nowUs() } });
    }

    // ---- The wait and the poll ----

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const a = self(ptr);
        if (a.events.items.len > 0) return;
        const seconds: f64 = if (timeout_us) |us| @as(f64, @floatFromInt(@max(us, 0))) / 1e6 else 1e10;
        a.waiting = true;
        _ = CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, true);
        a.waiting = false;
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const a = self(ptr);
        var n: u32 = 0;
        while (n < 256) : (n += 1) {
            if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, true) != run_handled_source) break;
        }
        try out.appendSlice(gpa, a.events.items);
        a.events.clearRetainingCapacity();
    }

    // ---- Drawing ----

    fn vTarget(_: *anyopaque, win: *Window) Target {
        return .{ .ctx = winOf(win), .draw = drawFrame };
    }

    /// Draws one frame on the render thread of the window. Metal and the
    /// drawables of a `CAMetalLayer` work from any thread.
    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const w: *Win = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try w.atlas.applyPatch(p);
        if (in_background) return;
        try w.renderer.drawLayer(w.layer, &frame.scene, &w.atlas);
    }

    fn placeLayer(w: *Win, bounds: CGRect) void {
        const s: f64 = w.window.scale;
        objc.call(fn (Id, Sel, CGRect) callconv(.c) void, w.layer, "setFrame:", .{bounds});
        send(w.layer, "setContentsScale:", .{s});
        objc.call(fn (Id, Sel, CGSize) callconv(.c) void, w.layer, "setDrawableSize:", .{CGSize{ .w = bounds.size.w * s, .h = bounds.size.h * s }});
    }

    // ---- Touch ----

    fn touchEvent(w: *Win, touches: Id, kind: enum { began, moved, ended }) void {
        const list = objc.call(fn (Id, Sel) callconv(.c) Id, touches, "allObjects", .{});
        const n = objc.call(fn (Id, Sel) callconv(.c) usize, list, "count", .{});
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const t = objc.call(fn (Id, Sel, usize) callconv(.c) Id, list, "objectAtIndex:", .{i});
            switch (kind) {
                .began => if (w.finger == null) {
                    w.finger = t;
                } else continue,
                else => if (w.finger != t) continue,
            }
            const p = objc.call(fn (Id, Sel, Id) callconv(.c) CGPoint, t, "locationInView:", .{w.view});
            const stamp = objc.call(fn (Id, Sel) callconv(.c) f64, t, "timestamp", .{});
            const width: f64 = @floatFromInt(@max(w.window.size.w, 1));
            const height: f64 = @floatFromInt(@max(w.window.size.h, 1));
            const raw: touch.Raw = .{
                .kind = switch (kind) {
                    .began => .down,
                    .moved => .move,
                    .ended => .up,
                },
                .x = @floatCast(p.x / width),
                .y = @floatCast(p.y / height),
                .time_ms = @intFromFloat(@max(stamp, 0) * 1000),
            };
            const a = w.owner;
            const before = a.events.items.len;
            w.touch.feed(raw, &a.events, a.gpa, &w.window) catch {};
            if (a.events.items.len > before and a.waiting) CFRunLoopStop(CFRunLoopGetMain());
            if (kind == .ended) w.finger = null;
        }
    }

    // ---- The classes of the run time ----

    fn winOf(win: *Window) *Win {
        return @ptrCast(@alignCast(win.impl.?));
    }

    fn dataOf(obj: Id) ?*Win {
        return @ptrCast(@alignCast(objc.getData(obj) orelse return null));
    }

    fn viewClass() Class {
        if (objc.class("ZtkView")) |c| return c;
        const b = objc.ClassBuilder.begin("UIView", "ZtkView").?;
        b.method("ztkTick:", @ptrCast(&onTick), "v@:@");
        b.method("layoutSubviews", @ptrCast(&onLayout), "v@:");
        b.method("touchesBegan:withEvent:", @ptrCast(&onBegan), "v@:@@");
        b.method("touchesMoved:withEvent:", @ptrCast(&onMoved), "v@:@@");
        b.method("touchesEnded:withEvent:", @ptrCast(&onEnded), "v@:@@");
        b.method("touchesCancelled:withEvent:", @ptrCast(&onEnded), "v@:@@");
        return b.finish();
    }

    fn onTick(view: Id, _: Sel, _: Id) callconv(.c) void {
        if (dataOf(view)) |w| tick(w);
    }

    fn onLayout(view: Id, _: Sel) callconv(.c) void {
        const w = dataOf(view) orelse return;
        const bounds = objc.call(fn (Id, Sel) callconv(.c) CGRect, view, "bounds", .{});
        placeLayer(w, bounds);
        const size = sizeOf(bounds);
        if (size.w == w.window.size.w and size.h == w.window.size.h) return;
        w.touch.size = size;
        w.owner.push(.{ .resize = .{ .window = &w.window, .size = size } });
    }

    fn onBegan(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .began);
    }

    fn onMoved(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .moved);
    }

    fn onEnded(view: Id, _: Sel, touches: Id, _: ?Id) callconv(.c) void {
        if (dataOf(view)) |w| touchEvent(w, touches, .ended);
    }
};

fn sizeOf(r: CGRect) geom.Size {
    return .{ .w = @intFromFloat(@max(r.size.w, 1)), .h = @intFromFloat(@max(r.size.h, 1)) };
}

extern "c" fn pthread_main_np() c_int;

// ---- The delegates of the application and of the scene ----

fn appDelegateClass() Class {
    if (objc.class("ZtkAppDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("UIResponder", "ZtkAppDelegate").?;
    _ = b.protocol("UIApplicationDelegate");
    b.method("application:didFinishLaunchingWithOptions:", @ptrCast(&onLaunched), "c@:@@");
    b.method("application:configurationForConnectingSceneSession:options:", @ptrCast(&onSceneConfig), "@@:@@@");
    return b.finish();
}

fn onLaunched(_: Id, _: Sel, _: Id, _: ?Id) callconv(.c) bool {
    return true;
}

/// The configuration of each scene: the role of the session and the
/// scene delegate of the backend.
fn onSceneConfig(_: Id, _: Sel, _: Id, session: Id, _: Id) callconv(.c) Id {
    const role = objc.call(fn (Id, Sel) callconv(.c) Id, session, "role", .{});
    const name = objc.nsString("Default");
    defer objc.release(name);
    const alloc = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UISceneConfiguration").?, "alloc", .{});
    const config = objc.call(fn (Id, Sel, Id, Id) callconv(.c) Id, alloc, "initWithName:sessionRole:", .{ name, role });
    objc.call(fn (Id, Sel, Class) callconv(.c) void, config, "setDelegateClass:", .{sceneDelegateClass()});
    return objc.call(fn (Id, Sel) callconv(.c) Id, config, "autorelease", .{});
}

fn sceneDelegateClass() Class {
    if (objc.class("ZtkSceneDelegate")) |c| return c;
    const b = objc.ClassBuilder.begin("UIResponder", "ZtkSceneDelegate").?;
    _ = b.protocol("UIWindowSceneDelegate");
    b.method("scene:willConnectToSession:options:", @ptrCast(&onConnect), "v@:@@@");
    b.method("sceneDidEnterBackground:", @ptrCast(&onBackground), "v@:@");
    b.method("sceneWillEnterForeground:", @ptrCast(&onForeground), "v@:@");
    b.method("ztkStart", @ptrCast(&onStart), "v@:");
    return b.finish();
}

fn onConnect(delegate: Id, _: Sel, s: Id, _: Id, _: Id) callconv(.c) void {
    if (scene != null) return;
    scene = objc.call(fn (Id, Sel) callconv(.c) Id, s, "retain", .{});
    // The body runs after this callback, from the run loop, so the scene
    // is ready for its first window.
    objc.call(fn (Id, Sel, Sel, ?Id, f64) callconv(.c) void, delegate, "performSelector:withObject:afterDelay:", .{ objc.sel("ztkStart"), null, 0 });
}

fn onStart(_: Id, _: Sel) callconv(.c) void {
    const body = start_body orelse std.process.exit(1);
    std.process.exit(body());
}

fn onBackground(_: Id, _: Sel, _: Id) callconv(.c) void {
    in_background = true;
}

fn onForeground(_: Id, _: Sel, _: Id) callconv(.c) void {
    in_background = false;
    const a = backend orelse return;
    for (a.wins.items) |w| {
        w.frame_wanted = false;
        UIKit.vRequestFrame(a, &w.window);
    }
}

fn send(target: Id, selector: [*:0]const u8, args: anytype) void {
    const fields = @typeInfo(@TypeOf(args)).@"struct".field_types;
    switch (fields.len) {
        0 => objc.call(fn (Id, Sel) callconv(.c) void, target, selector, args),
        1 => objc.call(fn (Id, Sel, fields[0]) callconv(.c) void, target, selector, args),
        else => @compileError("send has at most one argument; use objc.call for more"),
    }
}
