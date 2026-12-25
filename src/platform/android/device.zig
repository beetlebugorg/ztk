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
//! `ztcl::audio` plays a sound with a `MediaPlayer`. The player reads a
//! path, so the host writes the bytes to a file of the cache folder of
//! the app, and deletes it after `prepare`, while the player keeps it
//! open. A thread asks the player each `tick_ms` whether it plays: at
//! the end of a play it starts the next one of `-loop`, or posts `done`.
//! `stop` and the next `play` free the players that ended. The session
//! `solo` holds the audio focus (`AudioFocusRequest`), and `ambient` and
//! `playback` give it back: Android has no silent switch for an app.
//!
//! The manifest needs `VIBRATE` for vibration and haptics, and
//! `ACCESS_NETWORK_STATE` for the network; `ztk bundle` writes both for
//! the capability `device`. Without one of them, the subcommand is
//! unavailable. The haptics are the predefined effects of API 29: `light`
//! is a tick, `medium` and `success` a click, `heavy` and `error` a heavy
//! click, and `warning` a double click.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const playback = @import("playback.zig");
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

/// The table of `Interp.hosts.device`, with the backend as its context.
pub fn host(s: *Android) dev.Host {
    aout = .{ .gpa = s.gpa };
    aout_table = .{};
    aout.fill(&aout_table);
    return .{ .ctx = s, .battery = battery, .network = network, .vibrate = vibrate, .haptic = haptic, .watch = watch, .stop = stop, .motion_has = motion.has, .motion = motionStart, .location_status = location.status, .locate = location.locate, .session = session, .play = play, .volume = volume, .audio_open = audioOpen, .audio_close = audioClose, .audio_late = audioLate, .audio_pause = audioPause, .audio_resume = audioResume, .audio_category = audioCategory, .mic_open = micOpen, .mic_close = micClose, .mic_inputs = micInputs };
}

// ---- The sound output of the audio engine ----

/// The AAudio output of ztcl (ztcl#1140) for `ztcl::audio configure
/// -device default`, and its input for `ztcl::audio listen`. Its table
/// has the output as its context, and the table of this file has the
/// backend, so the functions below pass each call of the table on: the
/// category of `-category alarm` (ztcl#2668), the late buffers of the
/// `xrun` event, and the microphone, as well as the output.
var aout: ztcl.aaudio.HostOutput = undefined;
var aout_table: dev.Host = .{};

fn audioOpen(ctx: ?*anyopaque, st: *const dev.AudioStream, rate: u32, latency_ms: u32) ?dev.AudioInfo {
    const f = aout_table.audio_open orelse return null;
    const info = f(aout_table.ctx, st, rate, latency_ms) orelse return null;
    // The service of the sound in the background, in an app of
    // `ztk bundle --background audio` (playback.zig).
    if (here(ctx)) |h| playback.start(h.j, h.cx);
    return info;
}

fn audioClose(ctx: ?*anyopaque) void {
    if (aout_table.audio_close) |f| f(aout_table.ctx);
    if (here(ctx)) |h| playback.stop(h.j, h.cx);
}

fn audioLate(_: ?*anyopaque) u32 {
    const f = aout_table.audio_late orelse return 0;
    return f(aout_table.ctx);
}

fn audioCategory(_: ?*anyopaque, c: dev.AudioCategory) void {
    if (aout_table.audio_category) |f| f(aout_table.ctx, c);
}

fn micOpen(_: ?*anyopaque, ring: *dev.MicRing, rate: u32, name: ?[]const u8) u32 {
    const f = aout_table.mic_open orelse return 0;
    return f(aout_table.ctx, ring, rate, name);
}

fn micClose(_: ?*anyopaque) void {
    if (aout_table.mic_close) |f| f(aout_table.ctx);
}

fn micInputs(_: ?*anyopaque, gpa: std.mem.Allocator, out: *std.ArrayList(u8)) bool {
    const f = aout_table.mic_inputs orelse return false;
    return f(aout_table.ctx, gpa, out);
}

fn audioPause(_: ?*anyopaque) void {
    if (aout_table.audio_pause) |f| f(aout_table.ctx);
}

fn audioResume(_: ?*anyopaque) bool {
    const f = aout_table.audio_resume orelse return false;
    return f(aout_table.ctx);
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

fn buzz(h: Here, vib: a.jobject, effect: a.jobject) bool {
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
        return buzz(h, vib, h.j.staticObject(cls, "createOneShot", "(JI)Landroid/os/VibrationEffect;", &.{ .{ .j = pattern[0] }, .{ .i = -1 } }));
    }
    var times: [dev.max_pattern + 1]i64 = undefined;
    times[0] = 0;
    for (pattern, 1..) |t, i| times[i] = t;
    const arr = h.j.longArray(times[0 .. pattern.len + 1]);
    defer h.j.drop(arr);
    if (arr == null) return false;
    return buzz(h, vib, h.j.staticObject(cls, "createWaveform", "([JI)Landroid/os/VibrationEffect;", &.{ .{ .l = arr }, .{ .i = -1 } }));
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
    return buzz(h, vib, h.j.staticObject("android/os/VibrationEffect", "createPredefined", "(I)Landroid/os/VibrationEffect;", &.{.{ .i = id }}));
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
    reap(s);
    for (players.items, 0..) |p, i| {
        if (p.handle != handle) continue;
        _ = players.swapRemove(i);
        free(s, p);
        return;
    }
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

// ---- ztcl::audio ----

/// The time between two questions of a sound thread to its player.
const tick_ms = 50;

/// A sound and its thread. Only the ztk thread changes the list.
const Player = struct {
    handle: u32,
    sink: *dev.Sink,
    vm: *a.JavaVM,
    /// A global reference to the MediaPlayer.
    mp: a.jobject,
    plays: u32,
    io: std.Io,
    done: std.atomic.Value(bool) = .init(false),
    /// The thread ended: the sound ended, and `reap` frees it.
    ended: std.atomic.Value(bool) = .init(false),
    thread: std.Thread = undefined,
};

var players: std.ArrayList(*Player) = .empty;
/// The AudioFocusRequest of the session `solo`, while the app holds it.
var focus: a.jobject = null;

/// Stops the thread and the player of `p`, and frees it.
fn free(s: *Android, p: *Player) void {
    p.done.store(true, .release);
    p.thread.join();
    if (s.env) |env| {
        const j: J = .{ .env = @ptrCast(@alignCast(env)) };
        j.call(p.mp, "stop", "()V", &.{});
        j.call(p.mp, "release", "()V", &.{});
        j.dropGlobal(p.mp);
    }
    s.gpa.destroy(p);
}

/// Frees the players whose sound ended.
fn reap(s: *Android) void {
    var i: usize = 0;
    while (i < players.items.len) {
        const p = players.items[i];
        if (!p.ended.load(.acquire)) {
            i += 1;
            continue;
        }
        _ = players.swapRemove(i);
        free(s, p);
    }
}

/// AUDIOFOCUS_GAIN (1) for `solo`; the other sessions give the focus
/// back.
fn session(ctx: ?*anyopaque, kind: dev.Session) bool {
    const h = here(ctx) orelse return false;
    const am = service(h.j, h.s.gpa, h.cx, "audio");
    defer h.j.drop(am);
    if (am == null) return false;
    if (kind != .solo) {
        if (focus != null) {
            _ = h.j.int(am, "abandonAudioFocusRequest", "(Landroid/media/AudioFocusRequest;)I", &.{.{ .l = focus }});
            h.j.dropGlobal(focus);
            focus = null;
        }
        return true;
    }
    if (focus != null) return true;
    const b = h.j.new("android/media/AudioFocusRequest$Builder", "(I)V", &.{.{ .i = 1 }});
    defer h.j.drop(b);
    const req = h.j.keep(h.j.object(b, "build", "()Landroid/media/AudioFocusRequest;", &.{}));
    if (req == null) return false;
    // AUDIOFOCUS_REQUEST_GRANTED is 1.
    if (h.j.int(am, "requestAudioFocus", "(Landroid/media/AudioFocusRequest;)I", &.{.{ .l = req }}) != 1) {
        h.j.dropGlobal(req);
        return false;
    }
    focus = req;
    return true;
}

/// Writes the bytes to a file of the cache folder, and gives its path.
fn soundFile(h: Here, handle: u32, bytes: []const u8) ?[]u8 {
    const dir = h.j.object(h.cx, "getCacheDir", "()Ljava/io/File;", &.{});
    defer h.j.drop(dir);
    var text: std.ArrayListUnmanaged(u8) = .empty;
    h.j.utf8(h.s.gpa, dir, &text) catch {
        text.deinit(h.s.gpa);
        return null;
    };
    defer text.deinit(h.s.gpa);
    if (text.items.len == 0) return null;
    const path = std.fmt.allocPrint(h.s.gpa, "{s}/ztcl-sound-{d}", .{ text.items, handle }) catch return null;
    std.Io.Dir.cwd().writeFile(h.s.io, .{ .sub_path = path, .data = bytes }) catch {
        h.s.gpa.free(path);
        return null;
    };
    return path;
}

/// A MediaPlayer of the file, prepared, with USAGE_GAME (14) and
/// CONTENT_TYPE_SONIFICATION (4).
fn player(h: Here, path: []const u8) a.jobject {
    const mp = h.j.new("android/media/MediaPlayer", "()V", &.{});
    if (mp == null) return null;
    const b = h.j.new("android/media/AudioAttributes$Builder", "()V", &.{});
    defer h.j.drop(b);
    const b1 = h.j.object(b, "setUsage", "(I)Landroid/media/AudioAttributes$Builder;", &.{.{ .i = 14 }});
    h.j.drop(b1);
    const b2 = h.j.object(b, "setContentType", "(I)Landroid/media/AudioAttributes$Builder;", &.{.{ .i = 4 }});
    h.j.drop(b2);
    const attrs = h.j.object(b, "build", "()Landroid/media/AudioAttributes;", &.{});
    defer h.j.drop(attrs);
    const p = h.j.string(h.s.gpa, path);
    defer h.j.drop(p);
    const ok = attrs != null and p != null and
        h.j.tried(mp, "setAudioAttributes", "(Landroid/media/AudioAttributes;)V", &.{.{ .l = attrs }}) and
        h.j.tried(mp, "setDataSource", "(Ljava/lang/String;)V", &.{.{ .l = p }}) and
        h.j.tried(mp, "prepare", "()V", &.{});
    if (!ok) {
        h.j.call(mp, "release", "()V", &.{});
        h.j.drop(mp);
        return null;
    }
    return mp;
}

fn play(ctx: ?*anyopaque, sink: *dev.Sink, handle: u32, sound: *const dev.Sound) bool {
    const h = here(ctx) orelse return false;
    reap(h.s);
    const vm: *a.JavaVM = @ptrCast(@alignCast(h.s.vm orelse return false));
    const path = soundFile(h, handle, sound.bytes) orelse return false;
    defer h.s.gpa.free(path);
    const mp = player(h, path);
    // The player keeps the file open, and a failed one has no use of it.
    std.Io.Dir.cwd().deleteFile(h.s.io, path) catch {};
    if (mp == null) return false;
    h.j.call(mp, "setVolume", "(FF)V", &.{ .{ .f = sound.volume }, .{ .f = sound.volume } });
    if (sound.plays == 0) h.j.call(mp, "setLooping", "(Z)V", &.{.{ .i = 1 }});
    const g = h.j.keep(mp);
    if (g == null or !h.j.tried(g, "start", "()V", &.{})) {
        if (g != null) {
            h.j.call(g, "release", "()V", &.{});
            h.j.dropGlobal(g);
        }
        return false;
    }
    const p = h.s.gpa.create(Player) catch return halt(h, g);
    p.* = .{ .handle = handle, .sink = sink, .vm = vm, .mp = g, .plays = sound.plays, .io = h.s.io };
    players.append(h.s.gpa, p) catch {
        h.s.gpa.destroy(p);
        return halt(h, g);
    };
    p.thread = std.Thread.spawn(.{}, follow, .{p}) catch {
        _ = players.pop();
        h.s.gpa.destroy(p);
        return halt(h, g);
    };
    return true;
}

fn halt(h: Here, mp: a.jobject) bool {
    h.j.call(mp, "stop", "()V", &.{});
    h.j.call(mp, "release", "()V", &.{});
    h.j.dropGlobal(mp);
    return false;
}

/// The thread of a sound: at the end of each play, the next one, and at
/// the end of the last, `done`.
fn follow(p: *Player) void {
    defer p.ended.store(true, .release);
    const attach: *const fn (*a.JavaVM, *?*a.JNIEnv, ?*anyopaque) callconv(.c) i32 = @ptrCast(@alignCast(p.vm.*[a.jni.AttachCurrentThread].?));
    const detach: *const fn (*a.JavaVM) callconv(.c) i32 = @ptrCast(@alignCast(p.vm.*[a.jni.DetachCurrentThread].?));
    var env: ?*a.JNIEnv = null;
    if (attach(p.vm, &env, null) != 0 or env == null) return;
    defer _ = detach(p.vm);
    const j: J = .{ .env = env.? };
    var played: u32 = 0;
    while (!p.done.load(.acquire)) {
        std.Io.sleep(p.io, .fromMilliseconds(tick_ms), .awake) catch {};
        if (p.done.load(.acquire)) return;
        if (j.boolean(p.mp, "isPlaying", "()Z", &.{})) continue;
        played += 1;
        if (p.plays == 0 or played < p.plays) {
            j.call(p.mp, "seekTo", "(I)V", &.{.{ .i = 0 }});
            if (j.tried(p.mp, "start", "()V", &.{})) continue;
            p.sink.post(p.handle, .{ .sound = .@"error" });
            return;
        }
        p.sink.post(p.handle, .{ .sound = .done });
        return;
    }
}

fn volume(ctx: ?*anyopaque, handle: u32, level: f32) bool {
    const h = here(ctx) orelse return false;
    for (players.items) |p| {
        if (p.handle != handle) continue;
        return h.j.tried(p.mp, "setVolume", "(FF)V", &.{ .{ .f = level }, .{ .f = level } });
    }
    return false;
}
