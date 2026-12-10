//! The motion sensors of iOS with CoreMotion, for `ztcl::motion` (ztcl
//! docs/dev/device-apis.md): the accelerometer, the gyroscope, and the
//! rotation. The heading comes from CoreLocation (`apple/location.zig`).
//!
//! One `CMMotionManager` serves the app, as Apple advises, made at the
//! first watch. CoreMotion has one handler for each sensor, so the
//! watches of one sensor share it: the first watch starts the updates,
//! the last `cancel` stops them, and the interval of the updates is the
//! shortest interval of its watches. The handlers run on the main
//! operation queue, the thread of the watches, so the lists need no lock.
//!
//! The readings follow section 5 of the design:
//!
//! - CoreMotion gives the acceleration in g, -1 on z with the phone flat
//!   and face up; the design has m/s² and +9.81 there, as Android, so
//!   each axis is multiplied by -9.80665.
//! - The gyroscope gives rad/s in the axes of the device, as the design.
//! - The rotation is the attitude in the frame
//!   `CMAttitudeReferenceFrameXMagneticNorthZVertical`: x north, y west,
//!   z up. The design has the frame east, north, up, so the quaternion is
//!   turned by 90° about z (`toEnu`).
//! - `time` is the timestamp of CoreMotion, seconds of the uptime of the
//!   device, in milliseconds.
//!
//! CoreMotion loads with `dlopen` at the first call. The Simulator has no
//! motion sensors, so each `has` gives false there.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const block = @import("../../sys/block.zig");

const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;

pub const Kind = enum { accelerometer, gyroscope, rotation };
pub const Vector = struct { x: f64, y: f64, z: f64 };
pub const Quaternion = struct { x: f64, y: f64, z: f64, w: f64 };
pub const Value = union(Kind) { accelerometer: Vector, gyroscope: Vector, rotation: Quaternion };
pub const Reading = struct { time: i64, value: Value };

/// Gets each reading of the watch `id`, on the main thread.
pub const Sink = *const fn (ctx: ?*anyopaque, id: u32, r: Reading) void;

const Watch = struct { id: u32, interval: u32, sink: Sink, ctx: ?*anyopaque };
pub const max_watches = 32;

const Sensor = struct {
    watches: [max_watches]Watch = undefined,
    count: usize = 0,
};
var sensors: [3]Sensor = @splat(.{});
var manager: ?Id = null;
var tried = false;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;

/// `CMAttitudeReferenceFrameXMagneticNorthZVertical`.
const frame_north_up: usize = 1 << 2;
/// `-9.80665`: g to m/s², with the sign of the design.
const g_to_ms2 = -9.80665;

fn motionManager() ?Id {
    if (manager) |m| return m;
    if (tried) return null;
    tried = true;
    if (dlopen("/System/Library/Frameworks/CoreMotion.framework/CoreMotion", 2) == null) return null;
    manager = objc.new(objc.class("CMMotionManager") orelse return null);
    return manager;
}

fn flag(m: Id, name: [*:0]const u8) bool {
    return objc.call(fn (Id, Sel) callconv(.c) bool, m, name, .{});
}

/// True when the device has the sensor `kind`.
pub fn has(kind: Kind) bool {
    const m = motionManager() orelse return false;
    return switch (kind) {
        .accelerometer => flag(m, "isAccelerometerAvailable"),
        .gyroscope => flag(m, "isGyroAvailable"),
        .rotation => flag(m, "isDeviceMotionAvailable") and
            objc.call(fn (Class, Sel) callconv(.c) usize, objc.class("CMMotionManager").?, "availableAttitudeReferenceFrames", .{}) & frame_north_up != 0,
    };
}

pub const Error = error{ Unavailable, TooMany };

/// Starts the watch `id` of `kind`, about each `interval` milliseconds.
pub fn watch(id: u32, kind: Kind, interval: u32, sink: Sink, ctx: ?*anyopaque) Error!void {
    if (!has(kind)) return error.Unavailable;
    const s = &sensors[@backingInt(kind)];
    if (s.count == max_watches) return error.TooMany;
    s.watches[s.count] = .{ .id = id, .interval = interval, .sink = sink, .ctx = ctx };
    s.count += 1;
    setInterval(kind);
    if (s.count == 1) startUpdates(kind);
}

/// Stops the watch `id`. An id that ended is no error.
pub fn cancel(id: u32) void {
    for (&sensors, 0..) |*s, k| {
        for (s.watches[0..s.count], 0..) |w, i| {
            if (w.id != id) continue;
            s.count -= 1;
            s.watches[i] = s.watches[s.count];
            const kind: Kind = @fromBackingInt(@intCast(k));
            if (s.count == 0) stopUpdates(kind) else setInterval(kind);
            return;
        }
    }
}

fn setInterval(kind: Kind) void {
    const s = &sensors[@backingInt(kind)];
    var ms: u32 = std.math.maxInt(u32);
    for (s.watches[0..s.count]) |w| ms = @min(ms, w.interval);
    const secs = @as(f64, @floatFromInt(ms)) / 1000;
    const name: [*:0]const u8 = switch (kind) {
        .accelerometer => "setAccelerometerUpdateInterval:",
        .gyroscope => "setGyroUpdateInterval:",
        .rotation => "setDeviceMotionUpdateInterval:",
    };
    objc.call(fn (Id, Sel, f64) callconv(.c) void, manager.?, name, .{secs});
}

// The handlers: blocks of the type `void (^)(data, NSError *)`.
const Handler = fn (*anyopaque, ?Id, ?Id) callconv(.c) void;
const HandlerBlock = block.Block(void, Handler);
const descriptor: block.Descriptor = .{ .size = @sizeOf(HandlerBlock), .signature = "v@?@@" };
var blocks: [3]HandlerBlock = undefined;

fn startUpdates(kind: Kind) void {
    const m = manager.?;
    const q = objc.call(fn (Class, Sel) callconv(.c) Id, objc.class("NSOperationQueue").?, "mainQueue", .{});
    const b = &blocks[@backingInt(kind)];
    switch (kind) {
        .accelerometer => {
            b.* = HandlerBlock.make(onAccel, &descriptor, {});
            objc.call(fn (Id, Sel, Id, *anyopaque) callconv(.c) void, m, "startAccelerometerUpdatesToQueue:withHandler:", .{ q, b.id() });
        },
        .gyroscope => {
            b.* = HandlerBlock.make(onGyro, &descriptor, {});
            objc.call(fn (Id, Sel, Id, *anyopaque) callconv(.c) void, m, "startGyroUpdatesToQueue:withHandler:", .{ q, b.id() });
        },
        .rotation => {
            b.* = HandlerBlock.make(onMotion, &descriptor, {});
            objc.call(fn (Id, Sel, usize, Id, *anyopaque) callconv(.c) void, m, "startDeviceMotionUpdatesUsingReferenceFrame:toQueue:withHandler:", .{ frame_north_up, q, b.id() });
        },
    }
}

fn stopUpdates(kind: Kind) void {
    const name: [*:0]const u8 = switch (kind) {
        .accelerometer => "stopAccelerometerUpdates",
        .gyroscope => "stopGyroUpdates",
        .rotation => "stopDeviceMotionUpdates",
    };
    objc.call(fn (Id, Sel) callconv(.c) void, manager.?, name, .{});
}

fn post(kind: Kind, data: Id, value: Value) void {
    const secs = objc.call(fn (Id, Sel) callconv(.c) f64, data, "timestamp", .{});
    const r: Reading = .{ .time = @intFromFloat(@round(secs * 1000)), .value = value };
    const s = &sensors[@backingInt(kind)];
    // A sink can cancel its own watch: walk a copy.
    var copy: [max_watches]Watch = undefined;
    const n = s.count;
    @memcpy(copy[0..n], s.watches[0..n]);
    for (copy[0..n]) |w| w.sink(w.ctx, w.id, r);
}

const Triple = extern struct { x: f64, y: f64, z: f64 };
const Quad = extern struct { x: f64, y: f64, z: f64, w: f64 };

fn onAccel(_: *anyopaque, data: ?Id, _: ?Id) callconv(.c) void {
    const d = data orelse return;
    const a = objc.callStruct(Triple, d, "acceleration");
    post(.accelerometer, d, .{ .accelerometer = .{ .x = a.x * g_to_ms2, .y = a.y * g_to_ms2, .z = a.z * g_to_ms2 } });
}

fn onGyro(_: *anyopaque, data: ?Id, _: ?Id) callconv(.c) void {
    const d = data orelse return;
    const r = objc.callStruct(Triple, d, "rotationRate");
    post(.gyroscope, d, .{ .gyroscope = .{ .x = r.x, .y = r.y, .z = r.z } });
}

fn onMotion(_: *anyopaque, data: ?Id, _: ?Id) callconv(.c) void {
    const d = data orelse return;
    const att = objc.call(fn (Id, Sel) callconv(.c) Id, d, "attitude", .{});
    const q = objc.callStruct(Quad, att, "quaternion");
    post(.rotation, d, .{ .rotation = toEnu(.{ .x = q.x, .y = q.y, .z = q.z, .w = q.w }) });
}

/// Turns an attitude in the frame x north, y west, z up into the frame
/// east, north, up: the product of the turn of 90° about z and `q`.
pub fn toEnu(q: Quaternion) Quaternion {
    const s = std.math.sqrt1_2;
    return .{
        .x = s * (q.x - q.y),
        .y = s * (q.y + q.x),
        .z = s * (q.z + q.w),
        .w = s * (q.w - q.z),
    };
}

test "motion: the turn of the frame to east, north, up" {
    // The device in its rest attitude in the frame north, west, up has
    // its x axis to the north: in the frame east, north, up that is a
    // turn of 90° about z.
    const r = toEnu(.{ .x = 0, .y = 0, .z = 0, .w = 1 });
    try std.testing.expectApproxEqAbs(@as(f64, std.math.sqrt1_2), r.z, 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, std.math.sqrt1_2), r.w, 1e-12);
    // A turn of -90° about z (x of the device to the east) gives the
    // rest attitude of the frame east, north, up.
    const e = toEnu(.{ .x = 0, .y = 0, .z = -std.math.sqrt1_2, .w = std.math.sqrt1_2 });
    try std.testing.expectApproxEqAbs(@as(f64, 0), e.z, 1e-12);
    try std.testing.expectApproxEqAbs(@as(f64, 1), e.w, 1e-12);
}
