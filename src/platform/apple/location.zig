//! The position of the device on iOS and macOS with CoreLocation, for
//! `ztcl::location` (ztcl docs/dev/device-apis.md): the status of the
//! permission, a request of the permission, one reading, and a watch.
//!
//! CoreLocation loads with `dlopen` at the first call, so a program that
//! never asks for a position does not load it, and the link needs no
//! stub of it. Each request has its own `CLLocationManager` and one
//! delegate object of the class `ZtkLocationDelegate`, made here with the
//! runtime of Objective-C. The delegate keeps the slot of its request in
//! its ivar `ztk`.
//!
//! CoreLocation calls the delegate on the run loop of the thread that
//! made the manager, so each function here runs on the main thread of
//! the app, which runs the main run loop: the UIKit and AppKit backends
//! of ztk. A program with no main run loop (the headless backend) gets no
//! reading.
//!
//! The flow of one request:
//!
//! - `request` asks for the permission "when in use", when the user has
//!   not answered yet, and reports the answer.
//! - `get` asks for one reading (`requestLocation`), and `watch` for each
//!   reading (`startUpdatingLocation`). When the user has not answered,
//!   each asks for the permission first, and starts when the answer is
//!   yes. A no gives `denied`.
//! - `heading` asks for each change of the heading of the compass
//!   (`startUpdatingHeading`), with no permission, for `ztcl::motion`.
//! - `cancel` stops the request; its sink gets no other event.
//!
//! The sink gets each event on the main thread. The `-timeout` of `get`
//! is a timer of ztcl, which cancels the request. An error
//! `kCLErrorLocationUnknown` of a watch is transient, so the watch goes
//! on; for `get` it ends the request as `unavailable`.
//!
//! The values of the readings follow section 5 of the design: degrees,
//! meters, meters per second, and milliseconds of the epoch, with a
//! value that CoreLocation marks as not valid (a negative accuracy,
//! speed, or course) left out.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../sys/objc.zig");
const Id = objc.Id;
const Sel = objc.Sel;

pub const Accuracy = enum { best, balanced, low };
pub const Permission = enum { undetermined, granted, denied };
pub const Failure = enum { denied, unavailable };

pub const Reading = struct {
    latitude: f64,
    longitude: f64,
    /// Meters, or null when the vertical accuracy is not valid.
    altitude: ?f64,
    /// The radius in meters.
    accuracy: f64,
    vaccuracy: ?f64,
    speed: ?f64,
    course: ?f64,
    /// Milliseconds since the epoch.
    time: i64,
};

/// Degrees from north; `true` is null while CoreLocation knows no
/// position. `time` is milliseconds of the uptime of the device.
pub const Heading = struct { magnetic: f64, accuracy: f64, true: ?f64, time: i64 };

pub const Event = union(enum) {
    reading: Reading,
    failed: Failure,
    permission: Permission,
    heading: Heading,
};

/// Gets each event of the request `id`, on the main thread.
pub const Sink = *const fn (ctx: ?*anyopaque, id: u32, ev: Event) void;

const Kind = enum { request, get, watch, heading };

const Slot = struct {
    used: bool = false,
    id: u32 = 0,
    kind: Kind = .get,
    accuracy: Accuracy = .best,
    distance: f64 = -1,
    sink: Sink = undefined,
    ctx: ?*anyopaque = null,
    manager: ?Id = null,
    delegate: ?Id = null,
    started: bool = false,
};

/// The most requests at one time.
pub const max_requests = 32;
var slots: [max_requests]Slot = @splat(.{});
var loaded: ?bool = null;
var delegate_class: ?objc.Class = null;

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;

/// True when CoreLocation is on the system and loads.
fn load() bool {
    if (loaded) |l| return l;
    const ok = dlopen("/System/Library/Frameworks/CoreLocation.framework/CoreLocation", 2) != null and
        objc.class("CLLocationManager") != null;
    loaded = ok and makeDelegateClass();
    return loaded.?;
}

fn makeDelegateClass() bool {
    const b = objc.ClassBuilder.begin("NSObject", "ZtkLocationDelegate") orelse return objc.class("ZtkLocationDelegate") != null;
    _ = b.protocol("CLLocationManagerDelegate");
    b.method("locationManager:didUpdateLocations:", &didUpdate, "v@:@@");
    b.method("locationManager:didFailWithError:", &didFail, "v@:@@");
    b.method("locationManagerDidChangeAuthorization:", &didChange, "v@:@");
    b.method("locationManager:didUpdateHeading:", &didHeading, "v@:@@");
    delegate_class = b.finish();
    return true;
}

/// The permission of the app, from `authorizationStatus`: 0 not
/// determined, 1 restricted, 2 denied, 3 always, 4 when in use.
fn permissionOf(manager: Id) Permission {
    const s = objc.call(fn (Id, Sel) callconv(.c) i32, manager, "authorizationStatus", .{});
    return switch (s) {
        0 => .undetermined,
        3, 4 => .granted,
        else => .denied,
    };
}

pub const Status = struct { permission: Permission, enabled: bool };

/// The permission of the app and whether location services are on.
pub fn status() ?Status {
    if (!load()) return null;
    const cls = objc.class("CLLocationManager").?;
    const m = objc.new(cls);
    defer objc.release(m);
    const enabled = objc.call(fn (objc.Class, Sel) callconv(.c) bool, cls, "locationServicesEnabled", .{});
    return .{ .permission = permissionOf(m), .enabled = enabled };
}

pub const Error = error{ Unavailable, TooMany };

/// Asks for the permission when the user has not answered. The sink gets
/// `.permission` with the answer.
pub fn request(id: u32, sink: Sink, ctx: ?*anyopaque) Error!void {
    _ = try start(.{ .used = true, .id = id, .kind = .request, .sink = sink, .ctx = ctx });
}

/// One reading: the sink gets `.reading` or `.failed`, then no other
/// event.
pub fn get(id: u32, accuracy: Accuracy, sink: Sink, ctx: ?*anyopaque) Error!void {
    _ = try start(.{ .used = true, .id = id, .kind = .get, .accuracy = accuracy, .sink = sink, .ctx = ctx });
}

/// Each reading, after a move of `distance` meters (or each one with
/// null), until `cancel` or a `.failed`.
pub fn watch(id: u32, accuracy: Accuracy, distance: ?f64, sink: Sink, ctx: ?*anyopaque) Error!void {
    _ = try start(.{ .used = true, .id = id, .kind = .watch, .accuracy = accuracy, .distance = distance orelse -1, .sink = sink, .ctx = ctx });
}

/// True when the device has a compass. False in the Simulator.
pub fn headingAvailable() bool {
    if (!load()) return false;
    return objc.call(fn (objc.Class, Sel) callconv(.c) bool, objc.class("CLLocationManager").?, "headingAvailable", .{});
}

/// Each change of the heading, until `cancel`. It needs no permission.
pub fn heading(id: u32, sink: Sink, ctx: ?*anyopaque) Error!void {
    if (!headingAvailable()) return error.Unavailable;
    _ = try start(.{ .used = true, .id = id, .kind = .heading, .sink = sink, .ctx = ctx });
}

/// Stops the request `id`. An id that ended is no error.
pub fn cancel(id: u32) void {
    for (&slots) |*s| if (s.used and s.id == id) end(s);
}

fn start(init: Slot) Error!*Slot {
    if (!load()) return error.Unavailable;
    const s = for (&slots) |*s| {
        if (!s.used) break s;
    } else return error.TooMany;
    s.* = init;
    const m = objc.new(objc.class("CLLocationManager").?);
    const d = objc.new(delegate_class.?);
    setSlot(d, s);
    s.manager = m;
    s.delegate = d;
    objc.call(fn (Id, Sel, Id) callconv(.c) void, m, "setDelegate:", .{d});
    objc.call(fn (Id, Sel, f64) callconv(.c) void, m, "setDesiredAccuracy:", .{accuracyValue(s.accuracy)});
    objc.call(fn (Id, Sel, f64) callconv(.c) void, m, "setDistanceFilter:", .{s.distance});
    if (s.kind == .heading) {
        begin(s);
        return s;
    }
    switch (permissionOf(m)) {
        .undetermined => askPermission(m),
        .granted => if (s.kind == .request) report(s, .{ .permission = .granted }) else begin(s),
        .denied => report(s, if (s.kind == .request) .{ .permission = .denied } else .{ .failed = .denied }),
    }
    return s;
}

/// "When in use": iOS 8 and macOS 10.15 and later.
fn askPermission(m: Id) void {
    objc.call(fn (Id, Sel) callconv(.c) void, m, "requestWhenInUseAuthorization", .{});
}

/// The desired accuracy of CoreLocation: `kCLLocationAccuracyBest` (-1),
/// `kCLLocationAccuracyHundredMeters` (100), and
/// `kCLLocationAccuracyThreeKilometers` (3000).
fn accuracyValue(a: Accuracy) f64 {
    return switch (a) {
        .best => -1,
        .balanced => 100,
        .low => 3000,
    };
}

fn begin(s: *Slot) void {
    const m = s.manager orelse return;
    s.started = true;
    switch (s.kind) {
        .get => objc.call(fn (Id, Sel) callconv(.c) void, m, "requestLocation", .{}),
        .watch => objc.call(fn (Id, Sel) callconv(.c) void, m, "startUpdatingLocation", .{}),
        .heading => objc.call(fn (Id, Sel) callconv(.c) void, m, "startUpdatingHeading", .{}),
        .request => {},
    }
}

/// Gives the event to the sink. An event that ends the request frees
/// the slot first, so the sink can start a new request.
fn report(s: *Slot, ev: Event) void {
    const ends = switch (ev) {
        .failed => true,
        .permission => s.kind == .request,
        .reading => s.kind == .get,
        .heading => false,
    };
    const sink = s.sink;
    const ctx = s.ctx;
    const id = s.id;
    if (ends) end(s);
    sink(ctx, id, ev);
}

fn end(s: *Slot) void {
    if (!s.used) return;
    if (s.manager) |m| {
        if (s.started and s.kind == .watch) objc.call(fn (Id, Sel) callconv(.c) void, m, "stopUpdatingLocation", .{});
        if (s.started and s.kind == .heading) objc.call(fn (Id, Sel) callconv(.c) void, m, "stopUpdatingHeading", .{});
        objc.call(fn (Id, Sel, ?Id) callconv(.c) void, m, "setDelegate:", .{null});
        objc.release(m);
    }
    if (s.delegate) |d| {
        setSlot(d, null);
        objc.release(d);
    }
    s.* = .{};
}

fn setSlot(d: Id, s: ?*Slot) void {
    objc.setData(d, s);
}

fn slotOf(d: Id) ?*Slot {
    return @ptrCast(@alignCast(objc.getData(d)));
}

// ---- The delegate ----

fn didChange(self: Id, _: Sel, manager: Id) callconv(.c) void {
    const s = slotOf(self) orelse return;
    if (s.manager != manager) return;
    const p = permissionOf(manager);
    switch (s.kind) {
        .heading => {},
        .request => if (p != .undetermined) report(s, .{ .permission = p }),
        .get, .watch => switch (p) {
            .undetermined => {},
            .granted => if (!s.started) begin(s),
            .denied => report(s, .{ .failed = .denied }),
        },
    }
}

const Coordinate = extern struct { latitude: f64, longitude: f64 };

fn didUpdate(self: Id, _: Sel, manager: Id, locations: Id) callconv(.c) void {
    const s = slotOf(self) orelse return;
    if (s.manager != manager) return;
    const loc = objc.call(fn (Id, Sel) callconv(.c) ?Id, locations, "lastObject", .{}) orelse return;
    report(s, .{ .reading = readingOf(loc) });
}

fn readingOf(loc: Id) Reading {
    const c = objc.callStruct(Coordinate, loc, "coordinate");
    const d = struct {
        fn get(o: Id, name: [*:0]const u8) f64 {
            return objc.call(fn (Id, Sel) callconv(.c) f64, o, name, .{});
        }
    }.get;
    const hacc = d(loc, "horizontalAccuracy");
    const vacc = d(loc, "verticalAccuracy");
    const speed = d(loc, "speed");
    const course = d(loc, "course");
    const date = objc.call(fn (Id, Sel) callconv(.c) Id, loc, "timestamp", .{});
    const secs = objc.call(fn (Id, Sel) callconv(.c) f64, date, "timeIntervalSince1970", .{});
    return .{
        .latitude = c.latitude,
        .longitude = c.longitude,
        .altitude = if (vacc >= 0) d(loc, "altitude") else null,
        .accuracy = hacc,
        .vaccuracy = if (vacc >= 0) vacc else null,
        .speed = if (speed >= 0) speed else null,
        .course = if (course >= 0) course else null,
        .time = @intFromFloat(@round(secs * 1000)),
    };
}

fn didHeading(self: Id, _: Sel, manager: Id, h: Id) callconv(.c) void {
    const s = slotOf(self) orelse return;
    if (s.manager != manager) return;
    const d = struct {
        fn get(o: Id, name: [*:0]const u8) f64 {
            return objc.call(fn (Id, Sel) callconv(.c) f64, o, name, .{});
        }
    }.get;
    // A negative accuracy: the heading is not valid now.
    const acc = d(h, "headingAccuracy");
    if (acc < 0) return;
    const t = d(h, "trueHeading");
    const info = objc.call(fn (objc.Class, Sel) callconv(.c) Id, objc.class("NSProcessInfo").?, "processInfo", .{});
    const up = d(info, "systemUptime");
    report(s, .{ .heading = .{ .magnetic = d(h, "magneticHeading"), .accuracy = acc, .true = if (t >= 0) t else null, .time = @intFromFloat(@round(up * 1000)) } });
}

/// `kCLErrorLocationUnknown` and `kCLErrorDenied` of `CLError`.
const cl_error_location_unknown = 0;
const cl_error_denied = 1;

fn didFail(self: Id, _: Sel, manager: Id, err: Id) callconv(.c) void {
    const s = slotOf(self) orelse return;
    if (s.manager != manager) return;
    const code = objc.call(fn (Id, Sel) callconv(.c) isize, err, "code", .{});
    if (code == cl_error_location_unknown and (s.kind == .watch or s.kind == .heading)) return;
    report(s, .{ .failed = if (code == cl_error_denied) .denied else .unavailable });
}

test "location: the accuracy of each option" {
    try std.testing.expectEqual(@as(f64, -1), accuracyValue(.best));
    try std.testing.expectEqual(@as(f64, 100), accuracyValue(.balanced));
    try std.testing.expectEqual(@as(f64, 3000), accuracyValue(.low));
}
