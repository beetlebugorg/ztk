//! Haptics and vibration of iOS for `ztcl::device haptic` and
//! `vibrate` (`apple/device.zig`).
//!
//! `haptic` plays a `UIImpactFeedbackGenerator` or a
//! `UINotificationFeedbackGenerator`. `vibrate` plays a pattern of Core
//! Haptics: one continuous event for each time "on", after the time
//! "off" before it. With no haptic hardware (an iPhone before the 8, an
//! iPad, the Simulator) it gives false, so the command gives
//! `unavailable`. CoreHaptics loads with `dlopen` at the first
//! vibration.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");
const objc = @import("../../sys/objc.zig");

const dev = ztcl.device;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
const rtld_now: c_int = 2;

/// Plays the feedback `kind` of UIKit.
pub fn haptic(kind: dev.Haptic) bool {
    const pool = objc.Pool.push();
    defer pool.pop();
    switch (kind) {
        .light, .medium, .heavy => {
            // `UIImpactFeedbackStyle`: light 0, medium 1, heavy 2.
            const cls = objc.class("UIImpactFeedbackGenerator") orelse return false;
            const a = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
            const g = objc.call(fn (Id, Sel, isize) callconv(.c) Id, a, "initWithStyle:", .{@as(isize, @backingInt(kind))});
            defer objc.release(g);
            objc.call(fn (Id, Sel) callconv(.c) void, g, "impactOccurred", .{});
        },
        .success, .warning, .@"error" => {
            // `UINotificationFeedbackType`: success 0, warning 1, error 2.
            const g = objc.new(objc.class("UINotificationFeedbackGenerator") orelse return false);
            defer objc.release(g);
            const t: isize = @backingInt(kind) - @backingInt(dev.Haptic.success);
            objc.call(fn (Id, Sel, isize) callconv(.c) void, g, "notificationOccurred:", .{t});
        },
    }
    return true;
}

/// The engine of Core Haptics, made at the first vibration and kept.
var engine: ?Id = null;
var haptics_tried = false;
var continuous: ?Id = null;

fn hapticEngine() ?Id {
    if (engine) |e| return e;
    if (haptics_tried) return null;
    haptics_tried = true;
    const lib = dlopen("/System/Library/Frameworks/CoreHaptics.framework/CoreHaptics", rtld_now) orelse return null;
    const t: *const Id = @ptrCast(@alignCast(dlsym(lib, "CHHapticEventTypeHapticContinuous") orelse return null));
    const cls = objc.class("CHHapticEngine") orelse return null;
    const caps = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "capabilitiesForHardware", .{});
    if (!objc.call(fn (Id, Sel) callconv(.c) bool, caps, "supportsHaptics", .{})) return null;
    const a = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
    const e = objc.call(fn (Id, Sel, ?*?Id) callconv(.c) ?Id, a, "initAndReturnError:", .{null}) orelse return null;
    continuous = t.*;
    engine = e;
    return e;
}

/// Plays `pattern` with Core Haptics. False with no haptic hardware.
pub fn vibrate(pattern: []const u32) bool {
    const e = hapticEngine() orelse return false;
    const pool = objc.Pool.push();
    defer pool.pop();
    if (!objc.call(fn (Id, Sel, ?*?Id) callconv(.c) bool, e, "startAndReturnError:", .{null})) return false;
    const empty = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSArray").?, "array", .{});
    var events: [dev.max_pattern]Id = undefined;
    var n: usize = 0;
    var at: f64 = 0;
    for (pattern, 0..) |ms, i| {
        const secs = @as(f64, @floatFromInt(ms)) / 1000;
        if (i % 2 == 0 and ms > 0) {
            const a = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("CHHapticEvent").?, "alloc", .{});
            const ev = objc.call(fn (Id, Sel, Id, Id, f64, f64) callconv(.c) Id, a, "initWithEventType:parameters:relativeTime:duration:", .{ continuous.?, empty, at, secs });
            events[n] = ev;
            n += 1;
        }
        at += secs;
    }
    defer for (events[0..n]) |ev| objc.release(ev);
    if (n == 0) return true;
    const list = objc.call(fn (Class, Sel, [*]const Id, usize) callconv(.c) Id, objc.class("NSArray").?, "arrayWithObjects:count:", .{ &events, n });
    const pa = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("CHHapticPattern").?, "alloc", .{});
    const pat = objc.call(fn (Id, Sel, Id, Id, ?*?Id) callconv(.c) ?Id, pa, "initWithEvents:parameters:error:", .{ list, empty, null }) orelse return false;
    defer objc.release(pat);
    const player = objc.call(fn (Id, Sel, Id, ?*?Id) callconv(.c) ?Id, e, "createPlayerWithPattern:error:", .{ pat, null }) orelse return false;
    // `CHHapticTimeImmediate` is 0.
    return objc.call(fn (Id, Sel, f64, ?*?Id) callconv(.c) bool, player, "startAtTime:error:", .{ 0, null });
}
