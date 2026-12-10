//! The motion sensors of `ztcl::motion` on Android, with the sensors of
//! the NDK: the accelerometer, the gyroscope, and the rotation vector,
//! whose units are the ones of ztcl (docs/dev/device-apis.md of ztcl,
//! section 5): m/s² with gravity, rad/s, and a quaternion in the frame
//! east, north, up.
//!
//! The heading is the azimuth of the rotation vector, as
//! `SensorManager.getOrientation` gives it: atan2(R[1], R[4]) of its
//! matrix, in degrees from magnetic north. Its accuracy is the fifth
//! value of the rotation vector in degrees, or -1 when the sensor gives
//! none. `true` stays null: it needs the declination of a location.
//!
//! Each watch has a thread with a looper and a queue of events of its
//! sensor. The thread waits on the looper at most `tick_ms`, reads the
//! events, and posts a reading when `interval` milliseconds passed since
//! the last one. `stop` sets a flag and joins the thread, which ends its
//! queue.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztcl = @import("ztcl");
const a = @import("../../sys/android.zig");
const dev = ztcl.device;

const tick_ms = 100;

fn manager() ?*a.ASensorManager {
    return a.ASensorManager_getInstanceForPackage(null);
}

fn sensorType(kind: dev.MotionKind) c_int {
    return switch (kind) {
        .accelerometer => a.ASENSOR_TYPE_ACCELEROMETER,
        .gyroscope => a.ASENSOR_TYPE_GYROSCOPE,
        .rotation, .heading => a.ASENSOR_TYPE_ROTATION_VECTOR,
    };
}

fn sensor(kind: dev.MotionKind) ?*const a.ASensor {
    const m = manager() orelse return null;
    // The heading also needs the magnetometer, which the rotation
    // vector uses.
    if (kind == .heading and a.ASensorManager_getDefaultSensor(m, a.ASENSOR_TYPE_MAGNETIC_FIELD) == null) return null;
    return a.ASensorManager_getDefaultSensor(m, sensorType(kind));
}

pub fn has(_: ?*anyopaque, kind: dev.MotionKind) bool {
    return sensor(kind) != null;
}

/// The reading of `kind` in an event of its sensor.
pub fn reading(kind: dev.MotionKind, e: *const a.ASensorEvent) dev.Motion {
    const d = e.data;
    const time = @divTrunc(e.timestamp, std.time.ns_per_ms);
    const v: dev.Vector = .{ .x = d[0], .y = d[1], .z = d[2] };
    return .{ .time = time, .value = switch (kind) {
        .accelerometer => .{ .accelerometer = v },
        .gyroscope => .{ .gyroscope = v },
        .rotation => .{ .rotation = .{ .x = d[0], .y = d[1], .z = d[2], .w = d[3] } },
        .heading => .{ .heading = heading(d[0], d[1], d[2], d[3], d[4]) },
    } };
}

/// The azimuth of the quaternion (x, y, z, w), in degrees from 0 to 360,
/// and the accuracy `acc` of the sensor in radians.
pub fn heading(x: f64, y: f64, z: f64, w: f64, acc: f64) dev.Heading {
    const r1 = 2 * (x * y - z * w);
    const r4 = 1 - 2 * (x * x + z * z);
    var deg = std.math.radiansToDegrees(std.math.atan2(r1, r4));
    if (deg < 0) deg += 360;
    return .{ .magnetic = deg, .accuracy = if (acc > 0) std.math.radiansToDegrees(acc) else -1 };
}

const Watch = struct {
    handle: u32,
    kind: dev.MotionKind,
    interval: u32,
    sink: *dev.Sink,
    done: std.atomic.Value(bool) = .init(false),
    thread: std.Thread = undefined,
};

/// The watches; only the thread of ztk changes the list.
var watches: std.ArrayList(*Watch) = .empty;

pub fn start(gpa: std.mem.Allocator, sink: *dev.Sink, handle: u32, kind: dev.MotionKind, interval: u32) bool {
    if (sensor(kind) == null) return false;
    const w = gpa.create(Watch) catch return false;
    w.* = .{ .handle = handle, .kind = kind, .interval = interval, .sink = sink };
    watches.append(gpa, w) catch {
        gpa.destroy(w);
        return false;
    };
    w.thread = std.Thread.spawn(.{}, follow, .{w}) catch {
        _ = watches.pop();
        gpa.destroy(w);
        return false;
    };
    return true;
}

fn follow(w: *Watch) void {
    const m = manager() orelse return;
    const s = sensor(w.kind) orelse return;
    const looper = a.ALooper_prepare(0);
    const q = a.ASensorManager_createEventQueue(m, looper, 1, null, null) orelse return;
    defer _ = a.ASensorManager_destroyEventQueue(m, q);
    if (a.ASensorEventQueue_enableSensor(q, s) < 0) return;
    defer _ = a.ASensorEventQueue_disableSensor(q, s);
    _ = a.ASensorEventQueue_setEventRate(q, s, @intCast(@as(u64, @min(w.interval, 1000)) * 1000));
    var last: ?i64 = null;
    var events: [16]a.ASensorEvent = undefined;
    while (!w.done.load(.acquire)) {
        _ = a.ALooper_pollOnce(tick_ms, null, null, null);
        while (true) {
            const n = a.ASensorEventQueue_getEvents(q, &events, events.len);
            if (n <= 0) break;
            for (events[0..@intCast(n)]) |*e| {
                const r = reading(w.kind, e);
                if (last) |t| if (r.time - t < w.interval) continue;
                last = r.time;
                w.sink.post(w.handle, .{ .motion = r });
            }
        }
    }
}

/// Stops the watch of `handle`. False when it is no motion watch.
pub fn stop(gpa: std.mem.Allocator, handle: u32) bool {
    for (watches.items, 0..) |w, i| {
        if (w.handle != handle) continue;
        w.done.store(true, .release);
        w.thread.join();
        _ = watches.swapRemove(i);
        gpa.destroy(w);
        return true;
    }
    return false;
}

test "motion: the heading of a quaternion" {
    // No rotation: the top of the phone points north.
    try std.testing.expectApproxEqAbs(@as(f64, 0), heading(0, 0, 0, 1, -1).magnetic, 1e-9);
    // A turn of 90° about up (z): the top points west, an azimuth of 270.
    const s = @sqrt(0.5);
    try std.testing.expectApproxEqAbs(@as(f64, 270), heading(0, 0, s, s, 0.1).magnetic, 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, -1), heading(0, 0, 0, 1, -1).accuracy, 1e-9);
}
