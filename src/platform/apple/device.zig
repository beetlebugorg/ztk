//! The host of the device APIs of ztcl on iOS and macOS
//! (`Interp.device_host`, docs/dev/device-apis.md in ztcl): the battery,
//! the network state, haptics, and vibration of `ztcl::device` here; the
//! position of `ztcl::location` and the heading of `ztcl::motion` from
//! `location.zig` (CoreLocation); and the other sensors of
//! `ztcl::motion` from `ios/motion.zig` (CoreMotion, iOS only). Their
//! events come on the main thread and go to the sink of the
//! interpreter.
//!
//! - The network state comes from one `nw_path_monitor` of
//!   Network.framework, made at the first call, on its own serial queue.
//!   Its handler keeps the newest state in one atomic word, and posts it
//!   to each network watch. `network` waits up to 200 ms for the first
//!   state. The list of the watches changes only on that queue
//!   (`dispatch_sync_f`), so it needs no lock.
//! - iOS: the battery comes from `UIDevice`, with its monitor turned on.
//!   iOS gives the level in steps of 5%, and the Simulator gives -1 and
//!   `unknown`. A battery watch observes the two notifications of
//!   `UIDevice` on the main thread. `haptic` plays a
//!   `UIImpactFeedbackGenerator` or a `UINotificationFeedbackGenerator`.
//!   `vibrate` plays a pattern of Core Haptics: one continuous event for
//!   each time "on", after the time "off" before it. With no haptic
//!   hardware (an iPhone before the 8, an iPad, the Simulator) it gives
//!   false, so the command gives `unavailable`.
//! - macOS has the network state only, so far.
//!
//! Network.framework and CoreHaptics load with `dlopen` at the first
//! call, so a program that never asks links neither.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const objc = @import("../../sys/objc.zig");
const block = @import("../../sys/block.zig");
const location = @import("location.zig");
const motion = if (is_ios) @import("../ios/motion.zig") else struct {};

const dev = ztcl.device;
const is_ios = builtin.os.tag == .ios;
const Id = objc.Id;
const Sel = objc.Sel;
const Class = objc.Class;


/// The table for `Interp.device_host`.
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

extern "c" fn dlopen(path: [*:0]const u8, mode: c_int) ?*anyopaque;
extern "c" fn dlsym(handle: ?*anyopaque, name: [*:0]const u8) ?*anyopaque;
const rtld_now: c_int = 2;

// ---- The network state ----

extern "c" fn dispatch_queue_create(label: [*:0]const u8, attr: ?*anyopaque) ?*anyopaque;
extern "c" fn dispatch_sync_f(queue: *anyopaque, ctx: ?*anyopaque, work: *const fn (?*anyopaque) callconv(.c) void) void;
extern "c" fn dispatch_semaphore_create(value: c_long) ?*anyopaque;
extern "c" fn dispatch_semaphore_signal(sem: *anyopaque) c_long;
extern "c" fn dispatch_semaphore_wait(sem: *anyopaque, timeout: u64) c_long;
extern "c" fn dispatch_time(when: u64, delta: i64) u64;

const Nw = struct {
    create: *const fn () callconv(.c) ?*anyopaque,
    set_queue: *const fn (*anyopaque, *anyopaque) callconv(.c) void,
    set_handler: *const fn (*anyopaque, *anyopaque) callconv(.c) void,
    start: *const fn (*anyopaque) callconv(.c) void,
    status: *const fn (*anyopaque) callconv(.c) c_int,
    uses: *const fn (*anyopaque, c_int) callconv(.c) bool,
    expensive: *const fn (*anyopaque) callconv(.c) bool,
    constrained: *const fn (*anyopaque) callconv(.c) bool,
};

/// `nw_path_status_satisfied`, and the values of `nw_interface_type_t`.
const nw_satisfied: c_int = 1;
const nw_wifi: c_int = 1;
const nw_cellular: c_int = 2;
const nw_wired: c_int = 3;

const PathHandler = fn (*anyopaque, *anyopaque) callconv(.c) void;
const PathBlock = block.Block(void, PathHandler);
const path_descriptor: block.Descriptor = .{ .size = @sizeOf(PathBlock), .signature = "v@?@" };

/// The state of the monitor. `word` is 0 before the first state, and
/// then `valid | connected | kind << 2 | metered << 4 | constrained << 5`.
var nw: ?Nw = null;
var nw_tried = false;
var queue: ?*anyopaque = null;
var first: ?*anyopaque = null;
var word = std.atomic.Value(u32).init(0);
var path_block: PathBlock = undefined;

const valid: u32 = 1;

const Watch = struct { sink: *dev.Sink, handle: u32 };
const max_watches = 32;
/// The network watches: changed and read only on `queue`.
var net_watches: [max_watches]Watch = undefined;
var net_count: usize = 0;

fn loadNw() ?Nw {
    const lib = dlopen("/System/Library/Frameworks/Network.framework/Network", rtld_now) orelse return null;
    var n: Nw = undefined;
    inline for (.{
        .{ "create", "nw_path_monitor_create" },
        .{ "set_queue", "nw_path_monitor_set_queue" },
        .{ "set_handler", "nw_path_monitor_set_update_handler" },
        .{ "start", "nw_path_monitor_start" },
        .{ "status", "nw_path_get_status" },
        .{ "uses", "nw_path_uses_interface_type" },
        .{ "expensive", "nw_path_is_expensive" },
        .{ "constrained", "nw_path_is_constrained" },
    }) |f| @field(n, f[0]) = @ptrCast(@alignCast(dlsym(lib, f[1]) orelse return null));
    return n;
}

/// Starts the monitor at the first call. False when the system has no
/// Network.framework. Main thread only.
fn startMonitor() bool {
    if (nw != null) return true;
    if (nw_tried) return false;
    nw_tried = true;
    const n = loadNw() orelse return false;
    const q = dispatch_queue_create("ztk.network", null) orelse return false;
    first = dispatch_semaphore_create(0) orelse return false;
    const m = n.create() orelse return false;
    queue = q;
    nw = n;
    path_block = PathBlock.make(onPath, &path_descriptor, {});
    n.set_queue(m, q);
    n.set_handler(m, path_block.id());
    n.start(m);
    return true;
}

/// The handler of the monitor, on `queue`.
fn onPath(_: *anyopaque, path: *anyopaque) callconv(.c) void {
    const n = nw.?;
    var w: u32 = valid;
    if (n.status(path) == nw_satisfied) {
        w |= 2;
        const kind: dev.NetKind = if (n.uses(path, nw_wifi)) .wifi else if (n.uses(path, nw_cellular)) .cellular else if (n.uses(path, nw_wired)) .ethernet else .none;
        w |= @as(u32, @intFromEnum(kind)) << 2;
        if (n.expensive(path)) w |= 1 << 4;
        if (n.constrained(path)) w |= 1 << 5;
    } else w |= @as(u32, @intFromEnum(dev.NetKind.none)) << 2;
    const old = word.swap(w, .acq_rel);
    if (old == 0) _ = dispatch_semaphore_signal(first.?);
    if (old == w) return;
    for (net_watches[0..net_count]) |x| x.sink.post(x.handle, .{ .network = decode(w) });
}

fn decode(w: u32) dev.Network {
    return .{
        .connected = w & 2 != 0,
        .kind = @enumFromInt((w >> 2) & 3),
        .metered = w & (1 << 4) != 0,
        .constrained = w & (1 << 5) != 0,
    };
}

fn network(_: ?*anyopaque) ?dev.Network {
    if (!startMonitor()) return null;
    if (word.load(.acquire) == 0) {
        if (dispatch_semaphore_wait(first.?, dispatch_time(0, 200_000_000)) != 0) return null;
        // The semaphore wakes one waiter; give it back for the next one.
        _ = dispatch_semaphore_signal(first.?);
    }
    return decode(word.load(.acquire));
}

const NetOp = struct { watch: Watch, add: bool, ok: bool = false };

fn netOp(ctx: ?*anyopaque) callconv(.c) void {
    const op: *NetOp = @ptrCast(@alignCast(ctx.?));
    if (op.add) {
        if (net_count == max_watches) return;
        net_watches[net_count] = op.watch;
        net_count += 1;
        op.ok = true;
        const w = word.load(.acquire);
        if (w != 0) op.watch.sink.post(op.watch.handle, .{ .network = decode(w) });
        return;
    }
    op.ok = remove(&net_watches, &net_count, op.watch.handle);
}

/// Removes the watch `handle` from a list. False when it has none.
fn remove(list: []Watch, count: *usize, handle: u32) bool {
    for (list[0..count.*], 0..) |x, i| {
        if (x.handle != handle) continue;
        count.* -= 1;
        list[i] = list[count.*];
        return true;
    }
    return false;
}

// ---- The battery (iOS) ----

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

fn readBattery() dev.Battery {
    const d = uiDevice();
    objc.call(fn (Id, Sel, bool) callconv(.c) void, d, "setBatteryMonitoringEnabled:", .{true});
    const level = objc.call(fn (Id, Sel) callconv(.c) f32, d, "batteryLevel", .{});
    const s = objc.call(fn (Id, Sel) callconv(.c) isize, d, "batteryState", .{});
    return .{ .level = if (level < 0) -1 else @intFromFloat(@round(level * 100)), .state = batteryState(s) };
}

fn battery(_: ?*anyopaque) ?dev.Battery {
    return readBattery();
}

/// The battery watches, on the main thread.
var bat_watches: [max_watches]Watch = undefined;
var bat_count: usize = 0;
var observer: ?Id = null;

extern const UIDeviceBatteryLevelDidChangeNotification: Id;
extern const UIDeviceBatteryStateDidChangeNotification: Id;

fn batteryChanged(_: Id, _: Sel, _: Id) callconv(.c) void {
    const b = readBattery();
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

// ---- Haptics and vibration (iOS) ----

fn haptic(_: ?*anyopaque, kind: dev.Haptic) bool {
    const pool = objc.Pool.push();
    defer pool.pop();
    switch (kind) {
        .light, .medium, .heavy => {
            // `UIImpactFeedbackStyle`: light 0, medium 1, heavy 2.
            const cls = objc.class("UIImpactFeedbackGenerator") orelse return false;
            const a = objc.call(fn (Class, Sel) callconv(.c) Id, cls, "alloc", .{});
            const g = objc.call(fn (Id, Sel, isize) callconv(.c) Id, a, "initWithStyle:", .{@as(isize, @intFromEnum(kind))});
            defer objc.release(g);
            objc.call(fn (Id, Sel) callconv(.c) void, g, "impactOccurred", .{});
        },
        .success, .warning, .@"error" => {
            // `UINotificationFeedbackType`: success 0, warning 1, error 2.
            const g = objc.new(objc.class("UINotificationFeedbackGenerator") orelse return false);
            defer objc.release(g);
            const t: isize = @intFromEnum(kind) - @intFromEnum(dev.Haptic.success);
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

fn vibrate(_: ?*anyopaque, pattern: []const u32) bool {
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

// ---- Watches ----

fn watch(_: ?*anyopaque, sink: *dev.Sink, handle: u32, what: dev.Watched) bool {
    switch (what) {
        .network => {
            if (!startMonitor()) return false;
            var op: NetOp = .{ .watch = .{ .sink = sink, .handle = handle }, .add = true };
            dispatch_sync_f(queue.?, &op, netOp);
            return op.ok;
        },
        .battery => return if (comptime is_ios) watchBattery(sink, handle) else false,
    }
}

fn watchBattery(sink: *dev.Sink, handle: u32) bool {
    if (bat_count == max_watches or !observeBattery()) return false;
    bat_watches[bat_count] = .{ .sink = sink, .handle = handle };
    bat_count += 1;
    // The first reading comes at once.
    sink.post(handle, .{ .battery = readBattery() });
    return true;
}

fn stop(_: ?*anyopaque, handle: u32) void {
    location.cancel(handle);
    if (comptime is_ios) motion.cancel(handle);
    if (remove(&bat_watches, &bat_count, handle)) return;
    if (queue) |q| {
        var op: NetOp = .{ .watch = .{ .sink = undefined, .handle = handle }, .add = false };
        dispatch_sync_f(q, &op, netOp);
    }
}

test "device: the word of the network state" {
    const w: u32 = valid | 2 | (@as(u32, @intFromEnum(dev.NetKind.cellular)) << 2) | (1 << 4);
    const n = decode(w);
    try std.testing.expect(n.connected and n.metered and !n.constrained);
    try std.testing.expectEqual(dev.NetKind.cellular, n.kind);
    try std.testing.expectEqual(dev.BatteryState.full, batteryState(3));
}
