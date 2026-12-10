//! The host of `ztcl::location` on Android (docs/dev/device-apis.md of
//! ztcl): the permission, and the fixes of the LocationManager.
//!
//! The permission: `status` reads `checkSelfPermission` of the fine and
//! the coarse location. Android does not say whether the user answered,
//! so the app keeps a flag in its SharedPreferences: before the first
//! request the state is `undetermined`, after it `denied`. A request
//! starts `org.ztk.Permit` of the dex, a translucent activity that asks
//! for both permissions; its `onRequestPermissionsResult` calls
//! `permitResult` on the main thread, which reads the permission again
//! and answers each handle that waits. A `get` or a `watch` asks only
//! when the state is `undetermined`; after a denial it gives `denied`.
//!
//! A fix: `requestLocationUpdates` with an `org.ztk.Listener` whose id is
//! the negative handle, on the main looper. `onLocationChanged` comes to
//! `fix` through `Listener.fire` on the main thread, which posts the
//! reading; a `get` then ends. The provider follows `-accuracy`: `best`
//! takes the GPS first, `balanced` the fused provider, and `low` the
//! network; each falls back to the others that are on. With the service
//! of the location off, or no provider on, the handle gets `unavailable`.
//!
//! The ztk thread calls `locate` and `stop`, and the main thread `fix`
//! and `permitResult`, so the list of the handles is under a lock.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztcl = @import("ztcl");
const a = @import("../../sys/android.zig");
const J = @import("views/jni.zig").J;
const views = @import("views/views.zig");
const Android = @import("../android.zig").Android;
const dev = ztcl.device;
const Obj = a.jobject;

const fine = "android.permission.ACCESS_FINE_LOCATION";
const coarse = "android.permission.ACCESS_COARSE_LOCATION";

/// The class `org.ztk.Permit`, from `views.registerNatives`.
pub var permit_cls: Obj = null;

/// A handle of `locate`.
const Fix = struct {
    handle: u32,
    sink: *dev.Sink,
    what: dev.Locate,
    /// The Listener of the updates, a global reference, or null while
    /// the handle waits for the answer of the dialog.
    listener: Obj = null,
};

var lock: ztcl.thread.Lock = .{};
var fixes: std.ArrayList(*Fix) = .empty;
var gpa: std.mem.Allocator = undefined;
/// The application context, a global reference, for the main thread.
var app: Obj = null;
/// True from the start of org.ztk.Permit to its answer.
var asking = false;

fn find(handle: u32) ?usize {
    for (fixes.items, 0..) |f, i| if (f.handle == handle) return i;
    return null;
}

fn granted(j: J, cx: Obj) bool {
    for ([_][]const u8{ fine, coarse }) |name| {
        const n = j.string(gpa, name);
        defer j.drop(n);
        if (n != null and j.int(cx, "checkSelfPermission", "(Ljava/lang/String;)I", &.{.{ .l = n }}) == 0) return true;
    }
    return false;
}

fn prefs(j: J, cx: Obj) Obj {
    const n = j.string(gpa, "ztk");
    defer j.drop(n);
    return j.object(cx, "getSharedPreferences", "(Ljava/lang/String;I)Landroid/content/SharedPreferences;", &.{ .{ .l = n }, .{ .i = 0 } });
}

/// True when the app asked for the permission before.
fn asked(j: J, cx: Obj) bool {
    const p = prefs(j, cx);
    defer j.drop(p);
    const key = j.string(gpa, "location_asked");
    defer j.drop(key);
    return j.boolean(p, "getBoolean", "(Ljava/lang/String;Z)Z", &.{ .{ .l = key }, .{ .i = 0 } });
}

fn setAsked(j: J, cx: Obj) void {
    const p = prefs(j, cx);
    defer j.drop(p);
    const e = j.object(p, "edit", "()Landroid/content/SharedPreferences$Editor;", &.{});
    defer j.drop(e);
    const key = j.string(gpa, "location_asked");
    defer j.drop(key);
    const e2 = j.object(e, "putBoolean", "(Ljava/lang/String;Z)Landroid/content/SharedPreferences$Editor;", &.{ .{ .l = key }, .{ .i = 1 } });
    j.drop(e2);
    j.call(e, "apply", "()V", &.{});
}

fn manager(j: J, cx: Obj) Obj {
    const n = j.string(gpa, "location");
    defer j.drop(n);
    return j.object(cx, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = n }});
}

fn permission(j: J, cx: Obj) dev.Permission {
    if (granted(j, cx)) return .granted;
    return if (asked(j, cx)) .denied else .undetermined;
}

/// The JNI env of the ztk thread and the activity, after the first
/// call keeps the allocator and the application context.
fn here(ctx: ?*anyopaque) ?struct { j: J, cx: Obj, s: *Android } {
    const s: *Android = @ptrCast(@alignCast(ctx.?));
    const env = s.env orelse return null;
    const act = s.activity orelse return null;
    const j: J = .{ .env = @ptrCast(@alignCast(env)) };
    if (app == null) {
        gpa = s.gpa;
        app = j.keep(j.object(act.clazz, "getApplicationContext", "()Landroid/content/Context;", &.{}));
        if (app == null) return null;
    }
    return .{ .j = j, .cx = act.clazz, .s = s };
}

pub fn status(ctx: ?*anyopaque) ?dev.LocationStatus {
    const h = here(ctx) orelse return null;
    const lm = manager(h.j, h.cx);
    defer h.j.drop(lm);
    return .{ .permission = permission(h.j, h.cx), .enabled = lm != null and h.j.boolean(lm, "isLocationEnabled", "()Z", &.{}) };
}

pub fn locate(ctx: ?*anyopaque, sink: *dev.Sink, handle: u32, what: dev.Locate) bool {
    const h = here(ctx) orelse return false;
    const perm = permission(h.j, h.cx);
    if (perm == .granted and what.kind == .request) {
        sink.post(handle, .{ .permission = .granted });
        return true;
    }
    if (perm == .denied and what.kind != .request) {
        sink.post(handle, .{ .failure = .denied });
        return true;
    }
    const f = gpa.create(Fix) catch return false;
    f.* = .{ .handle = handle, .sink = sink, .what = what };
    lock.lock();
    fixes.append(gpa, f) catch {
        lock.unlock();
        gpa.destroy(f);
        return false;
    };
    lock.unlock();
    if (perm == .granted) {
        start(h.j, f);
        return true;
    }
    // The dialog: one at a time; a handle that comes during it waits for
    // the same answer.
    if (!asking) {
        if (!ask(h.j, h.cx)) {
            _ = stopWith(h.j, handle);
            return false;
        }
    }
    return true;
}

/// Starts org.ztk.Permit over the app.
fn ask(j: J, act: Obj) bool {
    if (permit_cls == null) return false;
    const intent = j.new("android/content/Intent", "(Landroid/content/Context;Ljava/lang/Class;)V", &.{ .{ .l = act }, .{ .l = permit_cls } });
    defer j.drop(intent);
    if (intent == null) return false;
    setAsked(j, act);
    asking = true;
    if (!j.tried(act, "startActivity", "(Landroid/content/Intent;)V", &.{.{ .l = intent }})) {
        asking = false;
        return false;
    }
    return true;
}

/// `Permit.start`, on the main thread: the dialog of the system.
pub fn permitStart(env: *a.JNIEnv, _: Obj, act: Obj) callconv(.c) void {
    const j: J = .{ .env = env };
    const arr = j.strings(std.heap.page_allocator, &.{ fine, coarse });
    defer j.drop(arr);
    if (arr == null or !j.tried(act, "requestPermissions", "([Ljava/lang/String;I)V", &.{ .{ .l = arr }, .{ .i = 1 } })) permitResult(env, null, act);
}

/// `Permit.onRequestPermissionsResult`, on the main thread: answers each
/// handle that waits, and ends the activity.
pub fn permitResult(env: *a.JNIEnv, _: Obj, act: Obj) callconv(.c) void {
    const j: J = .{ .env = env };
    defer j.call(act, "finish", "()V", &.{});
    if (app == null) return;
    const ok = granted(j, app);
    lock.lock();
    asking = false;
    var i: usize = 0;
    var done: std.ArrayList(*Fix) = .empty;
    defer done.deinit(gpa);
    while (i < fixes.items.len) {
        const f = fixes.items[i];
        if (f.listener != null) {
            i += 1;
            continue;
        }
        if (f.what.kind == .request) {
            f.sink.post(f.handle, .{ .permission = if (ok) .granted else .denied });
        } else if (!ok) {
            f.sink.post(f.handle, .{ .failure = .denied });
        } else {
            i += 1;
            continue;
        }
        _ = fixes.swapRemove(i);
        done.append(gpa, f) catch {};
    }
    // The handles of get and watch start their updates.
    var starts: std.ArrayList(*Fix) = .empty;
    defer starts.deinit(gpa);
    if (ok) for (fixes.items) |f| if (f.listener == null) starts.append(gpa, f) catch {};
    lock.unlock();
    for (done.items) |f| gpa.destroy(f);
    for (starts.items) |f| start(j, f);
}

/// The providers for an accuracy, in their order.
fn providers(acc: dev.Accuracy) []const []const u8 {
    return switch (acc) {
        .best => &.{ "gps", "fused", "network" },
        .balanced => &.{ "fused", "network", "gps" },
        .low => &.{ "network", "fused", "gps" },
    };
}

/// Starts the updates of `f`, or posts `unavailable` and drops it.
fn start(j: J, f: *Fix) void {
    const lm = manager(j, app);
    defer j.drop(lm);
    const ok = blk: {
        if (lm == null or !j.boolean(lm, "isLocationEnabled", "()Z", &.{})) break :blk false;
        for (providers(f.what.accuracy)) |name| {
            const p = j.string(gpa, name);
            defer j.drop(p);
            if (!j.boolean(lm, "isProviderEnabled", "(Ljava/lang/String;)Z", &.{.{ .l = p }})) continue;
            const l = j.keep(views.listenerOf(j, -@as(i64, f.handle)));
            if (l == null) break :blk false;
            const looper = j.staticObject("android/os/Looper", "getMainLooper", "()Landroid/os/Looper;", &.{});
            defer j.drop(looper);
            const interval: i64 = if (f.what.kind == .watch) f.what.interval orelse 0 else 0;
            const distance: f32 = if (f.what.kind == .watch) @floatCast(f.what.distance orelse 0) else 0;
            lock.lock();
            f.listener = l;
            lock.unlock();
            if (j.tried(lm, "requestLocationUpdates", "(Ljava/lang/String;JFLandroid/location/LocationListener;Landroid/os/Looper;)V", &.{ .{ .l = p }, .{ .j = interval }, .{ .f = distance }, .{ .l = l }, .{ .l = looper } })) break :blk true;
            lock.lock();
            f.listener = null;
            lock.unlock();
            j.dropGlobal(l);
        }
        break :blk false;
    };
    if (ok) return;
    f.sink.post(f.handle, .{ .failure = .unavailable });
    _ = stopWith(j, f.handle);
}

/// A reading of a `android.location.Location`.
fn reading(j: J, loc: Obj) dev.Location {
    var l: dev.Location = .{
        .latitude = j.double(loc, "getLatitude", "()D", &.{}),
        .longitude = j.double(loc, "getLongitude", "()D", &.{}),
        .accuracy = j.float(loc, "getAccuracy", "()F", &.{}),
        .time = j.long(loc, "getTime", "()J", &.{}),
    };
    if (j.boolean(loc, "hasAltitude", "()Z", &.{})) l.altitude = j.double(loc, "getAltitude", "()D", &.{});
    if (j.boolean(loc, "hasVerticalAccuracy", "()Z", &.{})) l.vaccuracy = j.float(loc, "getVerticalAccuracyMeters", "()F", &.{});
    if (j.boolean(loc, "hasSpeed", "()Z", &.{})) l.speed = j.float(loc, "getSpeed", "()F", &.{});
    if (j.boolean(loc, "hasBearing", "()Z", &.{})) l.course = j.float(loc, "getBearing", "()F", &.{});
    return l;
}

/// `onLocationChanged` of the Listener with the id `-handle`, on the
/// main thread.
pub fn fix(j: J, id: i64, loc: Obj) void {
    if (loc == null or id < -std.math.maxInt(u32)) return;
    const handle: u32 = @intCast(-id);
    lock.lock();
    const i = find(handle) orelse {
        lock.unlock();
        return;
    };
    const f = fixes.items[i];
    f.sink.post(handle, .{ .location = reading(j, loc) });
    const once = f.what.kind == .get;
    lock.unlock();
    if (once) _ = stopWith(j, handle);
}

/// Ends the handle: its updates and its memory. False when it is no
/// handle of the location.
pub fn stop(s: *Android, handle: u32) bool {
    if (app == null) return false;
    const env = s.env orelse return false;
    return stopWith(.{ .env = @ptrCast(@alignCast(env)) }, handle);
}

fn stopWith(j: J, handle: u32) bool {
    lock.lock();
    const i = find(handle) orelse {
        lock.unlock();
        return false;
    };
    const f = fixes.swapRemove(i);
    lock.unlock();
    if (f.listener != null) {
        const lm = manager(j, app);
        defer j.drop(lm);
        j.call(lm, "removeUpdates", "(Landroid/location/LocationListener;)V", &.{.{ .l = f.listener }});
        j.dropGlobal(f.listener);
    }
    gpa.destroy(f);
    return true;
}

test "location: the providers of each accuracy" {
    try std.testing.expectEqualStrings("gps", providers(.best)[0]);
    try std.testing.expectEqualStrings("fused", providers(.balanced)[0]);
    try std.testing.expectEqualStrings("network", providers(.low)[0]);
}
