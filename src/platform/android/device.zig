//! The host of `ztcl::device` on Android (ztcl docs/dev/device-apis.md):
//! the battery from `BatteryManager`, the network from
//! `ConnectivityManager`, and vibration and haptics from `Vibrator`,
//! through JNI on the thread of ztk, which runs the script.
//!
//! A watch has no Java class: a thread attached to the Java VM reads the
//! battery or the network each `poll_ms` with the application context,
//! and posts a reading to the sink of ztcl when it differs from the last
//! one. The watch posts the first reading at once. `stop` sets a flag
//! that the thread reads between its naps, and joins it.
//!
//! `ztcl::motion` reads the sensors of the NDK (`motion.zig`), and
//! `ztcl::location` the LocationManager (`location.zig`).
//!
//! The manifest needs `VIBRATE` for vibration and haptics, and
//! `ACCESS_NETWORK_STATE` for the network; `ztk bundle` writes both for
//! the capability `device`. Without one of them, the subcommand is
//! unavailable. The haptics are the predefined effects of API 29: `light`
//! is a tick, `medium` and `success` a click, `heavy` and `error` a heavy
//! click, and `warning` a double click.
//!
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztcl = @import("ztcl");
const a = @import("../../sys/android.zig");
const J = @import("views/jni.zig").J;
const Android = @import("../android.zig").Android;
const dev = ztcl.device;
const motion = @import("motion.zig");
const location = @import("location.zig");

/// The time between two readings of a watch.
pub const poll_ms = 2000;
/// The nap of a watch thread, so `stop` waits at most this long.
const nap_ms = 50;

/// The table of `Interp.device_host`, with the backend as its context.
pub fn host(s: *Android) dev.Host {
    return .{ .ctx = s, .battery = battery, .network = network, .vibrate = vibrate, .haptic = haptic, .watch = watch, .stop = stop, .motion_has = motion.has, .motion = motionStart, .location_status = location.status, .locate = location.locate };
}

/// The JNI env of the ztk thread and the activity, or null between two
/// activities.
const Here = struct { j: J, cx: a.jobject, s: *Android };

fn here(ctx: ?*anyopaque) ?Here {
    const s: *Android = @ptrCast(@alignCast(ctx.?));
    const env = s.env orelse return null;
    const act = s.activity orelse return null;
    return .{ .j = .{ .env = @ptrCast(@alignCast(env)) }, .cx = act.clazz, .s = s };
}

/// True when the app has the permission `name`.
fn granted(j: J, gpa: std.mem.Allocator, cx: a.jobject, name: []const u8) bool {
    const n = j.string(gpa, name);
    defer j.drop(n);
    if (n == null) return false;
    return j.int(cx, "checkSelfPermission", "(Ljava/lang/String;)I", &.{.{ .l = n }}) == 0;
}

fn service(j: J, gpa: std.mem.Allocator, cx: a.jobject, name: []const u8) a.jobject {
    const n = j.string(gpa, name);
    defer j.drop(n);
    if (n == null) return null;
    return j.object(cx, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = n }});
}

/// BATTERY_PROPERTY_CAPACITY (4) and BATTERY_PROPERTY_STATUS (6). The
/// status NOT_CHARGING (4) is a plugged battery that does not charge,
/// which is no state of ztcl, so it is `unknown`.
fn readBattery(j: J, gpa: std.mem.Allocator, cx: a.jobject) ?dev.Battery {
    const bm = service(j, gpa, cx, "batterymanager");
    defer j.drop(bm);
    if (bm == null) return null;
    const level = j.int(bm, "getIntProperty", "(I)I", &.{.{ .i = 4 }});
    const status = j.int(bm, "getIntProperty", "(I)I", &.{.{ .i = 6 }});
    return .{
        .level = if (level >= 0 and level <= 100) level else -1,
        .state = switch (status) {
            2 => .charging,
            3 => .unplugged,
            5 => .full,
            else => .unknown,
        },
    };
}

/// The active network and its capabilities: the transports WIFI (1),
/// CELLULAR (0), and ETHERNET (3), and the capabilities INTERNET (12)
/// and NOT_METERED (11). Data Saver is RESTRICT_BACKGROUND_STATUS_ENABLED
/// (3).
fn readNetwork(j: J, gpa: std.mem.Allocator, cx: a.jobject) ?dev.Network {
    if (!granted(j, gpa, cx, "android.permission.ACCESS_NETWORK_STATE")) return null;
    const cm = service(j, gpa, cx, "connectivity");
    defer j.drop(cm);
    if (cm == null) return null;
    var n: dev.Network = .{ .constrained = j.int(cm, "getRestrictBackgroundStatus", "()I", &.{}) == 3 };
    const net = j.object(cm, "getActiveNetwork", "()Landroid/net/Network;", &.{});
    defer j.drop(net);
    if (net == null) return n;
    const caps = j.object(cm, "getNetworkCapabilities", "(Landroid/net/Network;)Landroid/net/NetworkCapabilities;", &.{.{ .l = net }});
    defer j.drop(caps);
    if (caps == null) return n;
    const has = struct {
        fn f(jj: J, c: a.jobject, name: [*:0]const u8, v: i32) bool {
            return jj.boolean(c, name, "(I)Z", &.{.{ .i = v }});
        }
    }.f;
    n.connected = has(j, caps, "hasCapability", 12);
    n.metered = !has(j, caps, "hasCapability", 11);
    n.kind = if (has(j, caps, "hasTransport", 1)) .wifi else if (has(j, caps, "hasTransport", 0)) .cellular else if (has(j, caps, "hasTransport", 3)) .ethernet else .none;
    if (!n.connected) n.kind = .none;
    return n;
}

fn battery(ctx: ?*anyopaque) ?dev.Battery {
    const h = here(ctx) orelse return null;
    return readBattery(h.j, h.s.gpa, h.cx);
}

fn network(ctx: ?*anyopaque) ?dev.Network {
    const h = here(ctx) orelse return null;
    return readNetwork(h.j, h.s.gpa, h.cx);
}

/// The vibrator, when the app has `VIBRATE` and the device has one.
fn vibrator(h: Here) a.jobject {
    if (!granted(h.j, h.s.gpa, h.cx, "android.permission.VIBRATE")) return null;
    const vib = service(h.j, h.s.gpa, h.cx, "vibrator");
    if (vib == null) return null;
    if (!h.j.boolean(vib, "hasVibrator", "()Z", &.{})) {
        h.j.drop(vib);
        return null;
    }
    return vib;
}

fn play(h: Here, vib: a.jobject, effect: a.jobject) bool {
    defer h.j.drop(effect);
    if (effect == null) return false;
    return h.j.tried(vib, "vibrate", "(Landroid/os/VibrationEffect;)V", &.{.{ .l = effect }});
}

/// A time is a one-shot effect, and a pattern a waveform: the waveform
/// of Android starts with a time off, so it gets a 0 first. Android
/// refuses an effect with no time on, so a pattern of zeros gives no
/// vibration and no error.
fn vibrate(ctx: ?*anyopaque, pattern: []const u32) bool {
    const h = here(ctx) orelse return false;
    const vib = vibrator(h);
    defer h.j.drop(vib);
    if (vib == null) return false;
    var on: u64 = 0;
    for (pattern, 0..) |t, i| {
        if (i % 2 == 0) on += t;
    }
    if (on == 0) return true;
    const cls = "android/os/VibrationEffect";
    if (pattern.len == 1) {
        // DEFAULT_AMPLITUDE is -1.
        return play(h, vib, h.j.staticObject(cls, "createOneShot", "(JI)Landroid/os/VibrationEffect;", &.{ .{ .j = pattern[0] }, .{ .i = -1 } }));
    }
    var times: [dev.max_pattern + 1]i64 = undefined;
    times[0] = 0;
    for (pattern, 1..) |t, i| times[i] = t;
    const arr = h.j.longArray(times[0 .. pattern.len + 1]);
    defer h.j.drop(arr);
    if (arr == null) return false;
    return play(h, vib, h.j.staticObject(cls, "createWaveform", "([JI)Landroid/os/VibrationEffect;", &.{ .{ .l = arr }, .{ .i = -1 } }));
}

/// EFFECT_CLICK (0), EFFECT_DOUBLE_CLICK (1), EFFECT_TICK (2), and
/// EFFECT_HEAVY_CLICK (5).
fn haptic(ctx: ?*anyopaque, kind: dev.Haptic) bool {
    const h = here(ctx) orelse return false;
    const vib = vibrator(h);
    defer h.j.drop(vib);
    if (vib == null) return false;
    const id: i32 = switch (kind) {
        .light => 2,
        .medium, .success => 0,
        .heavy, .@"error" => 5,
        .warning => 1,
    };
    return play(h, vib, h.j.staticObject("android/os/VibrationEffect", "createPredefined", "(I)Landroid/os/VibrationEffect;", &.{.{ .i = id }}));
}

/// A watch and its thread. Only the ztk thread changes the list.
const Watch = struct {
    handle: u32,
    what: dev.Watched,
    sink: *dev.Sink,
    vm: *a.JavaVM,
    /// A global reference to the application context, which outlives
    /// the activity.
    app: a.jobject,
    gpa: std.mem.Allocator,
    io: std.Io,
    last: dev.Reading,
    done: std.atomic.Value(bool) = .init(false),
    thread: std.Thread = undefined,
};

var watches: std.ArrayList(*Watch) = .empty;

fn read(j: J, gpa: std.mem.Allocator, cx: a.jobject, what: dev.Watched) ?dev.Reading {
    return switch (what) {
        .battery => .{ .battery = readBattery(j, gpa, cx) orelse return null },
        .network => .{ .network = readNetwork(j, gpa, cx) orelse return null },
    };
}

fn watch(ctx: ?*anyopaque, sink: *dev.Sink, handle: u32, what: dev.Watched) bool {
    const h = here(ctx) orelse return false;
    const vm: *a.JavaVM = @ptrCast(@alignCast(h.s.vm orelse return false));
    const first = read(h.j, h.s.gpa, h.cx, what) orelse return false;
    const app = h.j.keep(h.j.object(h.cx, "getApplicationContext", "()Landroid/content/Context;", &.{}));
    if (app == null) return false;
    const w = h.s.gpa.create(Watch) catch {
        h.j.dropGlobal(app);
        return false;
    };
    w.* = .{ .handle = handle, .what = what, .sink = sink, .vm = vm, .app = app, .gpa = h.s.gpa, .io = h.s.io, .last = first };
    watches.append(h.s.gpa, w) catch {
        h.j.dropGlobal(app);
        h.s.gpa.destroy(w);
        return false;
    };
    w.thread = std.Thread.spawn(.{}, loop, .{w}) catch {
        _ = watches.pop();
        h.j.dropGlobal(app);
        h.s.gpa.destroy(w);
        return false;
    };
    sink.post(handle, first);
    return true;
}

fn loop(w: *Watch) void {
    const attach: *const fn (*a.JavaVM, *?*a.JNIEnv, ?*anyopaque) callconv(.c) i32 = @ptrCast(@alignCast(w.vm.*[a.jni.AttachCurrentThread].?));
    const detach: *const fn (*a.JavaVM) callconv(.c) i32 = @ptrCast(@alignCast(w.vm.*[a.jni.DetachCurrentThread].?));
    var env: ?*a.JNIEnv = null;
    if (attach(w.vm, &env, null) != 0 or env == null) return;
    defer _ = detach(w.vm);
    const j: J = .{ .env = env.? };
    while (true) {
        var waited: u32 = 0;
        while (waited < poll_ms) : (waited += nap_ms) {
            if (w.done.load(.acquire)) return;
            std.Io.sleep(w.io, .fromMilliseconds(nap_ms), .awake) catch {};
        }
        const now = read(j, w.gpa, w.app, w.what) orelse continue;
        if (std.meta.eql(now, w.last)) continue;
        w.last = now;
        w.sink.post(w.handle, now);
    }
}

fn motionStart(ctx: ?*anyopaque, sink: *dev.Sink, handle: u32, kind: dev.MotionKind, interval: u32) bool {
    const s: *Android = @ptrCast(@alignCast(ctx.?));
    return motion.start(s.gpa, sink, handle, kind, interval);
}

fn stop(ctx: ?*anyopaque, handle: u32) void {
    const s: *Android = @ptrCast(@alignCast(ctx.?));
    if (motion.stop(s.gpa, handle)) return;
    if (location.stop(s, handle)) return;
    for (watches.items, 0..) |w, i| {
        if (w.handle != handle) continue;
        w.done.store(true, .release);
        w.thread.join();
        _ = watches.swapRemove(i);
        if (s.env) |env| (J{ .env = @ptrCast(@alignCast(env)) }).dropGlobal(w.app);
        w.gpa.destroy(w);
        return;
    }
}
