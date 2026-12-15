//! The host of the device APIs of ztcl on iOS and macOS
//! (`Interp.hosts.device`, docs/dev/device-apis.md in ztcl): the battery,
//! the network state, haptics, and vibration of `ztcl::device`; the
//! position of `ztcl::location` and the heading of `ztcl::motion` from
//! `location.zig` (CoreLocation); and the other sensors of
//! `ztcl::motion` from `ios/motion.zig` (CoreMotion, iOS only). Their
//! events come on the main thread and go to the sink of the
//! interpreter.
//!
//! This file is the table and its glue. The services are in a file each:
//! `network.zig` (iOS and macOS), `ios/battery.zig`, and
//! `ios/haptics.zig`. macOS has the network state of `ztcl::device` only,
//! so far.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const location = @import("location.zig");
const net = @import("network.zig");
const motion = if (is_ios) @import("../ios/motion.zig") else struct {};
const ios = if (is_ios) struct {
    const battery = @import("../ios/battery.zig");
    const haptics = @import("../ios/haptics.zig");
} else struct {};

const dev = ztcl.device;
const is_ios = builtin.os.tag == .ios;

/// The table for `Interp.hosts.device`.
pub fn host() dev.Host {
    return .{
        .battery = if (is_ios) battery else null,
        .network = network,
        .vibrate = if (is_ios) vibrate else null,
        .haptic = if (is_ios) haptic else null,
        .watch = watch,
        .stop = stop,
        .location_status = locationStatus,
        .locate = locate,
        .motion_has = motionHas,
        .motion = motionWatch,
    };
}

// ---- The location and the heading ----

fn locationStatus(_: ?*anyopaque) ?dev.LocationStatus {
    const st = location.status() orelse return null;
    return .{ .permission = switch (st.permission) {
        .undetermined => .undetermined,
        .granted => .granted,
        .denied => .denied,
    }, .enabled = st.enabled };
}

fn locate(_: ?*anyopaque, sink: *dev.Sink, handle: u32, what: dev.Locate) bool {
    const r = switch (what.kind) {
        .request => location.request(handle, onLocation, sink),
        .get => location.get(handle, accuracyOf(what.accuracy), onLocation, sink),
        .watch => location.watch(handle, accuracyOf(what.accuracy), what.distance, onLocation, sink),
    };
    r catch return false;
    return true;
}

fn accuracyOf(a: dev.Accuracy) location.Accuracy {
    return switch (a) {
        .best => .best,
        .balanced => .balanced,
        .low => .low,
    };
}

/// The sink of `location.zig`: `ctx` is the sink of the interpreter.
fn onLocation(ctx: ?*anyopaque, id: u32, ev: location.Event) void {
    const sink: *dev.Sink = @ptrCast(@alignCast(ctx.?));
    sink.post(id, switch (ev) {
        .reading => |p| .{ .location = .{ .latitude = p.latitude, .longitude = p.longitude, .accuracy = p.accuracy, .altitude = p.altitude, .vaccuracy = p.vaccuracy, .speed = p.speed, .course = p.course, .time = p.time } },
        .failed => |f| .{ .failure = switch (f) {
            .denied => .denied,
            .unavailable => .unavailable,
        } },
        .permission => |p| .{ .permission = switch (p) {
            .undetermined => .undetermined,
            .granted => .granted,
            .denied => .denied,
        } },
        .heading => |h| .{ .motion = .{ .time = h.time, .value = .{ .heading = .{ .magnetic = h.magnetic, .accuracy = h.accuracy, .true = h.true } } } },
    });
}

// ---- The motion sensors ----

fn motionHas(_: ?*anyopaque, kind: dev.MotionKind) bool {
    if (kind == .heading) return location.headingAvailable();
    if (comptime !is_ios) return false;
    return motion.has(motionKind(kind));
}

fn motionWatch(_: ?*anyopaque, sink: *dev.Sink, handle: u32, kind: dev.MotionKind, interval: u32) bool {
    if (kind == .heading) {
        location.heading(handle, onLocation, sink) catch return false;
        return true;
    }
    if (comptime !is_ios) return false;
    motion.watch(handle, motionKind(kind), interval, onMotion, sink) catch return false;
    return true;
}

fn motionKind(kind: dev.MotionKind) if (is_ios) motion.Kind else void {
    if (comptime !is_ios) return;
    return switch (kind) {
        .accelerometer => .accelerometer,
        .gyroscope => .gyroscope,
        .rotation => .rotation,
        .heading => unreachable,
    };
}

fn onMotion(ctx: ?*anyopaque, id: u32, r: if (is_ios) motion.Reading else void) void {
    if (comptime !is_ios) return;
    const sink: *dev.Sink = @ptrCast(@alignCast(ctx.?));
    sink.post(id, .{ .motion = .{ .time = r.time, .value = switch (r.value) {
        .accelerometer => |v| .{ .accelerometer = .{ .x = v.x, .y = v.y, .z = v.z } },
        .gyroscope => |v| .{ .gyroscope = .{ .x = v.x, .y = v.y, .z = v.z } },
        .rotation => |q| .{ .rotation = .{ .x = q.x, .y = q.y, .z = q.z, .w = q.w } },
    } } });
}

// ---- ztcl::device ----

fn battery(_: ?*anyopaque) ?dev.Battery {
    return ios.battery.read();
}

fn network(_: ?*anyopaque) ?dev.Network {
    return net.read();
}

fn haptic(_: ?*anyopaque, kind: dev.Haptic) bool {
    return ios.haptics.haptic(kind);
}

fn vibrate(_: ?*anyopaque, pattern: []const u32) bool {
    return ios.haptics.vibrate(pattern);
}

fn watch(_: ?*anyopaque, sink: *dev.Sink, handle: u32, what: dev.Watched) bool {
    return switch (what) {
        .network => net.watch(sink, handle),
        .battery => if (comptime is_ios) ios.battery.watch(sink, handle) else false,
    };
}

fn stop(_: ?*anyopaque, handle: u32) void {
    location.cancel(handle);
    if (comptime is_ios) {
        motion.cancel(handle);
        if (ios.battery.stop(handle)) return;
    }
    _ = net.stop(handle);
}
