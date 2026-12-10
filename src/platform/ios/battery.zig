//! The battery of iOS for `ztcl::device battery` and its watch
//! (`apple/device.zig`).
//!
//! The level and the state come from `UIDevice`, with its monitor turned
//! on. iOS gives the level in steps of 5%, and the Simulator gives -1
//! and `unknown`. A watch observes the two notifications of `UIDevice`
//! on the main thread, and gets the state now first.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const objc = @import("../../sys/objc.zig");
const watches = @import("../apple/watches.zig");

const dev = ztcl.device;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

/// `UIDeviceBatteryState`: unknown, unplugged, charging, full.
fn batteryState(s: isize) dev.BatteryState {
    return switch (s) {
        1 => .unplugged,
        2 => .charging,
        3 => .full,
        else => .unknown,
    };
}

fn uiDevice() Id {
    return objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("UIDevice").?, "currentDevice", .{});
}

/// The level and the state of the battery now.
pub fn read() dev.Battery {
    const d = uiDevice();
    objc.call(fn (Id, Sel, bool) callconv(.c) void, d, "setBatteryMonitoringEnabled:", .{true});
    const level = objc.call(fn (Id, Sel) callconv(.c) f32, d, "batteryLevel", .{});
    const s = objc.call(fn (Id, Sel) callconv(.c) isize, d, "batteryState", .{});
    return .{ .level = if (level < 0) -1 else @intFromFloat(@round(level * 100)), .state = batteryState(s) };
}

/// The battery watches, on the main thread.
var bat_watches: [watches.max]watches.Watch = undefined;
var bat_count: usize = 0;
var observer: ?Id = null;

extern const UIDeviceBatteryLevelDidChangeNotification: Id;
extern const UIDeviceBatteryStateDidChangeNotification: Id;

fn batteryChanged(_: Id, _: Sel, _: Id) callconv(.c) void {
    const b = read();
    for (bat_watches[0..bat_count]) |x| x.sink.post(x.handle, .{ .battery = b });
}

/// Observes the two notifications of the battery at the first watch.
fn observeBattery() bool {
    if (observer != null) return true;
    const b = objc.ClassBuilder.begin("NSObject", "ZtkBatteryObserver") orelse return false;
    b.method("batteryChanged:", @ptrCast(&batteryChanged), "v@:@");
    const obj = objc.new(b.finish());
    const center = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSNotificationCenter").?, "defaultCenter", .{});
    const add = fn (Id, Sel, Id, Sel, Id, ?Id) callconv(.c) void;
    objc.call(add, center, "addObserver:selector:name:object:", .{ obj, objc.sel("batteryChanged:"), UIDeviceBatteryLevelDidChangeNotification, null });
    objc.call(add, center, "addObserver:selector:name:object:", .{ obj, objc.sel("batteryChanged:"), UIDeviceBatteryStateDidChangeNotification, null });
    observer = obj;
    return true;
}

/// Sends each change of the battery to `sink` for `handle`.
pub fn watch(sink: *dev.Sink, handle: u32) bool {
    if (bat_count == watches.max or !observeBattery()) return false;
    bat_watches[bat_count] = .{ .sink = sink, .handle = handle };
    bat_count += 1;
    // The first reading comes at once.
    sink.post(handle, .{ .battery = read() });
    return true;
}

/// Ends the watch `handle`. False when it is no battery watch.
pub fn stop(handle: u32) bool {
    return watches.remove(&bat_watches, &bat_count, handle);
}

test "battery: the states of UIDevice" {
    try std.testing.expectEqual(dev.BatteryState.full, batteryState(3));
    try std.testing.expectEqual(dev.BatteryState.unknown, batteryState(0));
}
