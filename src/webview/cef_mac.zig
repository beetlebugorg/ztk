//! The host of the Chromium engine (`cef.zig`) on macOS: what CEF needs
//! of the program there, apart from its C API.
//!
//!   - CEF runs its UI thread on the main thread of the program: macOS
//!     has no `multi_threaded_message_loop`. With `external_message_pump`
//!     CEF asks for work with `on_schedule_message_pump_work`, and
//!     `schedule` runs `cef_do_message_loop_work` after that delay on the
//!     main queue of dispatch. The main loop of ztk serves that queue
//!     when it runs the run loop of macOS: the AppKit backend does, and
//!     the headless backend does through `hostloop` (`open` sets the hook
//!     when no other engine did). Each work also asks for the next in
//!     `max_delay_ms`, so the engine moves on when CEF asks for nothing.
//!   - Chromium asks the application object if it is in `sendEvent:`
//!     (`CrAppProtocol`). `open` gives the class of NSApp the methods
//!     `isHandlingSendEvent` and `setHandlingSendEvent:`, and makes NSApp
//!     first in a headless run, with no icon in the Dock.
//!
//! The functions of CoreFoundation and dispatch come from `dlsym`: the
//! stubs of the macOS SDK of the build list only the symbols that ztk
//! links.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../sys/objc.zig");
const hostloop = @import("../sys/hostloop.zig");

const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) ?*anyopaque;

fn rtldDefault() ?*anyopaque {
    // RTLD_DEFAULT is (void *)-2 on macOS.
    return @ptrFromInt(@as(usize, @bitCast(@as(isize, -2))));
}

const Fns = struct {
    CFRunLoopRunInMode: *const fn (mode: *const anyopaque, seconds: f64, return_after_source: u8) callconv(.c) i32,
    CFRunLoopGetMain: *const fn () callconv(.c) *anyopaque,
    CFRunLoopWakeUp: *const fn (rl: *anyopaque) callconv(.c) void,
    dispatch_after_f: *const fn (when: u64, queue: *anyopaque, ctx: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) callconv(.c) void,
    dispatch_time: *const fn (when: u64, delta: i64) callconv(.c) u64,
};

var f: Fns = undefined;
var main_queue: *anyopaque = undefined;
var default_mode: *const anyopaque = undefined;
var ready = false;

/// The work of CEF: `cef_do_message_loop_work`.
var pump: ?*const fn () callconv(.c) void = null;
/// The time of the next work that `schedule` asked for, in ns of
/// `std.time`, or 0 with none.
var next_ns: i64 = 0;
/// The longest wait between two works.
const max_delay_ms = 33;

/// Loads the functions, sets up NSApp and the run loop, and keeps
/// `work`. False when the system lacks a function.
pub fn open(work: *const fn () callconv(.c) void) bool {
    if (ready) return true;
    inline for (@typeInfo(Fns).@"struct".field_names) |n| {
        @field(f, n) = @ptrCast(@alignCast(dlsym(rtldDefault(), n) orelse return false));
    }
    main_queue = dlsym(rtldDefault(), "_dispatch_main_q") orelse return false;
    const dm: *const *const anyopaque = @ptrCast(@alignCast(dlsym(rtldDefault(), "kCFRunLoopDefaultMode") orelse return false));
    default_mode = dm.*;
    if (!appProtocol()) return false;
    if (hostloop.loop == null) hostloop.loop = .{ .run = runLoop, .wake = wakeLoop };
    pump = work;
    ready = true;
    schedule(0);
    return true;
}

fn runLoop(timeout_us: i64) bool {
    const pool = objc.Pool.push();
    defer pool.pop();
    // kCFRunLoopRunFinished (1): the mode has no source or timer.
    return f.CFRunLoopRunInMode(default_mode, @as(f64, @floatFromInt(timeout_us)) / 1e6, 1) != 1;
}

fn wakeLoop() void {
    f.CFRunLoopWakeUp(f.CFRunLoopGetMain());
}

/// Asks for a work in `delay_ms`, from any thread. A work that comes
/// sooner than the one that waits replaces it; a later one is dropped.
pub fn schedule(delay_ms: i64) void {
    if (!ready) return;
    const d = std.math.clamp(delay_ms, 0, max_delay_ms);
    const at = nowNs() + d * std.time.ns_per_ms;
    const cur = @atomicLoad(i64, &next_ns, .acquire);
    if (cur != 0 and cur <= at) return;
    @atomicStore(i64, &next_ns, at, .release);
    // DISPATCH_TIME_NOW is 0.
    f.dispatch_after_f(f.dispatch_time(0, d * std.time.ns_per_ms), main_queue, null, onWork);
    wakeLoop();
}

fn onWork(_: ?*anyopaque) callconv(.c) void {
    const due = @atomicLoad(i64, &next_ns, .acquire);
    // An older work, which a sooner one replaced: that one runs.
    if (due != 0 and nowNs() + std.time.ns_per_ms < due) return;
    @atomicStore(i64, &next_ns, 0, .release);
    const p = pump orelse return;
    p();
    // CEF asks for its next work when it has one; the longest wait
    // keeps timers of the page going when it does not.
    if (@atomicLoad(i64, &next_ns, .acquire) == 0) schedule(max_delay_ms);
}

/// A monotonic clock in nanoseconds. Windows has no clock_gettime: it
/// counts with QueryPerformanceCounter.
pub fn nowNs() i64 {
    if (@import("builtin").os.tag == .windows) {
        const k32 = struct {
            extern "kernel32" fn QueryPerformanceCounter(count: *i64) callconv(.winapi) c_int;
            extern "kernel32" fn QueryPerformanceFrequency(freq: *i64) callconv(.winapi) c_int;
        };
        var count: i64 = 0;
        var freq: i64 = 1;
        _ = k32.QueryPerformanceCounter(&count);
        _ = k32.QueryPerformanceFrequency(&freq);
        return @intCast(@divTrunc(@as(i128, count) * std.time.ns_per_s, freq));
    }
    var ts: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.MONOTONIC, &ts);
    return @as(i64, ts.sec) * std.time.ns_per_s + @as(i64, ts.nsec);
}

// ---- NSApp ----

var handling: bool = false;

fn isHandling(_: Id, _: Sel) callconv(.c) bool {
    return handling;
}

fn setHandling(_: Id, _: Sel, on: bool) callconv(.c) void {
    handling = on;
}

extern "c" fn class_addMethod(cls: Class, name: Sel, imp: *const anyopaque, types: [*:0]const u8) bool;
extern "c" fn object_getClass(obj: Id) Class;

/// Makes NSApp when the program has none (a headless run), with the
/// activation policy Prohibited, and gives its class the methods of
/// `CrAppProtocol`.
fn appProtocol() bool {
    const nsapp: ?*?Id = @ptrCast(@alignCast(dlsym(rtldDefault(), "NSApp")));
    const had_app = if (nsapp) |p| p.* != null else false;
    const app_class = objc.class("NSApplication") orelse return false;
    const app = objc.call(fn (Class, Sel) callconv(.c) Id, app_class, "sharedApplication", .{});
    if (!had_app) _ = objc.call(fn (Id, Sel, isize) callconv(.c) bool, app, "setActivationPolicy:", .{2});
    const cls = object_getClass(app);
    // class_addMethod keeps a method that the class has already.
    _ = class_addMethod(cls, objc.sel("isHandlingSendEvent"), @ptrCast(&isHandling), "c@:");
    _ = class_addMethod(cls, objc.sel("setHandlingSendEvent:"), @ptrCast(&setHandling), "v@:c");
    return true;
}

// ---- The copy of a frame of shared textures (ztk#2402) ----

/// A frame of CEF in an IOSurface is valid only during its paint call:
/// Chromium draws the next frames into the same few surfaces. `Copier`
/// copies each frame on the GPU into one of three IOSurfaces of its own,
/// and the window shows only those. The copy picks a surface that is
/// neither on the screen (`shown`) nor the last copy, so a frame that the
/// window has not taken yet is not drawn over either.
pub const Copier = struct {
    surf: [3]?Id = .{ null, null, null },
    tex: [3]?Id = .{ null, null, null },
    w: usize = 0,
    h: usize = 0,
    last: usize = 0,
    shown: ?usize = null,

    /// Copies the frame in `src` (an IOSurfaceRef) and gives the surface
    /// of the copy, or null when Metal fails. The copy is done on return.
    pub fn copy(cp: *Copier, src: *anyopaque) ?*anyopaque {
        const g = gpu() orelse return null;
        const pool = objc.Pool.push();
        defer pool.pop();
        const w = g.width(src);
        const h = g.height(src);
        if (w == 0 or h == 0) return null;
        if (w != cp.w or h != cp.h) {
            cp.free();
            for (0..3) |i| {
                cp.surf[i] = newSurface(w, h) orelse return null;
                cp.tex[i] = texture(g.device, cp.surf[i].?, w, h) orelse return null;
            }
            cp.w = w;
            cp.h = h;
            cp.shown = null;
        }
        var i: usize = 0;
        while (i == cp.last or (cp.shown != null and i == cp.shown.?)) i += 1;
        const from = texture(g.device, @ptrCast(src), w, h) orelse return null;
        defer objc.release(from);
        const cb = objc.call(fn (Id, Sel) callconv(.c) ?Id, g.queue, "commandBuffer", .{}) orelse return null;
        const enc = objc.call(fn (Id, Sel) callconv(.c) ?Id, cb, "blitCommandEncoder", .{}) orelse return null;
        objc.call(fn (Id, Sel, Id, Id) callconv(.c) void, enc, "copyFromTexture:toTexture:", .{ from, cp.tex[i].? });
        objc.send(enc, "endEncoding", .{});
        objc.send(cb, "commit", .{});
        objc.send(cb, "waitUntilCompleted", .{});
        cp.last = i;
        return @ptrCast(cp.surf[i].?);
    }

    /// The window took surface `s` of this copier for the screen.
    pub fn show(cp: *Copier, s: *anyopaque) void {
        for (cp.surf, 0..) |x, i| if (x != null and @as(*anyopaque, @ptrCast(x.?)) == s) {
            cp.shown = i;
        };
    }

    pub fn free(cp: *Copier) void {
        for (&cp.surf, &cp.tex) |*s, *t| {
            if (t.*) |x| objc.release(x);
            if (s.*) |x| objc.release(x);
            s.* = null;
            t.* = null;
        }
        cp.w = 0;
        cp.h = 0;
    }
};

const Gpu = struct {
    device: Id,
    queue: Id,
    width: *const fn (*anyopaque) callconv(.c) usize,
    height: *const fn (*anyopaque) callconv(.c) usize,
};
var gpu_state: ?Gpu = null;
var gpu_tried = false;

fn gpu() ?Gpu {
    if (gpu_tried) return gpu_state;
    gpu_tried = true;
    const create: *const fn () callconv(.c) ?Id = @ptrCast(@alignCast(dlsym(rtldDefault(), "MTLCreateSystemDefaultDevice") orelse return null));
    const device = create() orelse return null;
    const queue = objc.call(fn (Id, Sel) callconv(.c) ?Id, device, "newCommandQueue", .{}) orelse return null;
    gpu_state = .{
        .device = device,
        .queue = queue,
        .width = @ptrCast(@alignCast(dlsym(rtldDefault(), "IOSurfaceGetWidth") orelse return null)),
        .height = @ptrCast(@alignCast(dlsym(rtldDefault(), "IOSurfaceGetHeight") orelse return null)),
    };
    return gpu_state;
}

/// A new IOSurface of BGRA pixels, `w` by `h`.
fn newSurface(w: usize, h: usize) ?Id {
    const num = objc.class("NSNumber") orelse return null;
    const n = struct {
        fn of(cls: Class, v: u64) Id {
            return objc.call(fn (Class, Sel, u64) callconv(.c) Id, cls, "numberWithUnsignedLongLong:", .{v});
        }
    };
    const keys = [_]Id{ objc.tempString("IOSurfaceWidth"), objc.tempString("IOSurfaceHeight"), objc.tempString("IOSurfaceBytesPerElement"), objc.tempString("IOSurfacePixelFormat") };
    // 'BGRA'.
    const vals = [_]Id{ n.of(num, w), n.of(num, h), n.of(num, 4), n.of(num, 0x42475241) };
    const dict = objc.call(fn (Class, Sel, [*]const Id, [*]const Id, usize) callconv(.c) Id, objc.class("NSDictionary").?, "dictionaryWithObjects:forKeys:count:", .{ &vals, &keys, keys.len });
    const cls = objc.class("IOSurface") orelse return null;
    const s = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
    return objc.call(fn (Id, Sel, Id) callconv(.c) ?Id, s, "initWithProperties:", .{dict});
}

/// A Metal texture over the IOSurface `s` (MTLPixelFormatBGRA8Unorm 80).
fn texture(device: Id, s: Id, w: usize, h: usize) ?Id {
    const desc = objc.call(fn (Class, Sel, usize, usize, usize, bool) callconv(.c) Id, objc.class("MTLTextureDescriptor") orelse return null, "texture2DDescriptorWithPixelFormat:width:height:mipmapped:", .{ 80, w, h, false });
    // MTLTextureUsageShaderRead 1 | RenderTarget 4.
    objc.send(desc, "setUsage:", .{@as(usize, 5)});
    return objc.call(fn (Id, Sel, Id, Id, usize) callconv(.c) ?Id, device, "newTextureWithDescriptor:iosurface:plane:", .{ desc, s, 0 });
}
