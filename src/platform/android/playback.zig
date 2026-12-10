//! The foreground service that keeps the sound of the audio engine in the
//! background on Android (ztcl#1141, docs/dev/audio-engine.md section 7
//! of ztcl). Android freezes the process of an app in the background, so
//! a sound of `ztcl::audio configure -device default` stops there unless
//! the app runs a foreground service of the type `mediaPlayback` with a
//! notification.
//!
//! An app of `ztk bundle --background audio` has the service
//! `org.ztk.Playback` of the dex in its manifest, and `background=audio`
//! in ztk.conf, which sets `enabled`. While the engine has a device open,
//! the service runs: `start` asks for it when the device opens, and
//! `stop` ends it when the device closes. The class calls `started` from
//! its `onCreate`, which makes the notification channel and the
//! notification (the label of the app and the play icon of Android) and
//! calls `startForeground` within the time that Android gives.
//!
//! The notification needs the permission `POST_NOTIFICATIONS` from
//! Android 13. With no grant the service still runs, and the notification
//! is hidden. The lock screen controls of a media session come later.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const a = @import("../../sys/android.zig");
const jni = @import("views/jni.zig");
const J = jni.J;
const Obj = jni.Obj;

/// True for an app with `background=audio` in ztk.conf.
pub var enabled = false;
/// The class `org.ztk.Playback`, a global reference, or null.
pub var cls: Obj = null;
/// True between `start` and `stop`.
var running = false;

const channel_id = "ztk-playback";
/// `NotificationManager.IMPORTANCE_LOW`: no sound and no pop-up.
const importance_low = 2;
/// `android.R.drawable.ic_media_play`.
const ic_media_play = 0x01080024;
/// `ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK`.
const type_media_playback = 2;
const notification_id = 1;

/// The natives of the class, for `RegisterNatives`.
pub const natives = [_]jni.Native{
    .{ .name = "started", .sig = "(Landroid/app/Service;)V", .f = @ptrCast(&started) },
    .{ .name = "stopped", .sig = "(Landroid/app/Service;)V", .f = @ptrCast(&stopped) },
};

/// An intent for the service from the context `cx`.
fn intent(j: J, cx: Obj) Obj {
    return j.new("android/content/Intent", "(Landroid/content/Context;Ljava/lang/Class;)V", &.{ .{ .l = cx }, .{ .l = cls } });
}

/// Starts the service, when the app has it, from the activity `cx`.
pub fn start(j: J, cx: Obj) void {
    if (!enabled or running or cls == null or cx == null) return;
    const in = intent(j, cx);
    defer j.drop(in);
    if (in == null) return;
    j.drop(j.object(cx, "startForegroundService", "(Landroid/content/Intent;)Landroid/content/ComponentName;", &.{.{ .l = in }}));
    running = !j.failed();
}

/// Ends the service of `start`.
pub fn stop(j: J, cx: Obj) void {
    if (!running or cx == null) return;
    running = false;
    const in = intent(j, cx);
    defer j.drop(in);
    if (in == null) return;
    _ = j.boolean(cx, "stopService", "(Landroid/content/Intent;)Z", &.{.{ .l = in }});
}

fn started(env: *a.JNIEnv, _: Obj, service: Obj) callconv(.c) void {
    const j: J = .{ .env = env };
    if (!j.pushFrame(16)) return;
    defer j.popFrame();
    const gpa = std.heap.page_allocator;
    const pm = j.object(service, "getPackageManager", "()Landroid/content/pm/PackageManager;", &.{});
    const info = j.object(service, "getApplicationInfo", "()Landroid/content/pm/ApplicationInfo;", &.{});
    const label = j.object(pm, "getApplicationLabel", "(Landroid/content/pm/ApplicationInfo;)Ljava/lang/CharSequence;", &.{.{ .l = info }});
    const id = j.string(gpa, channel_id);
    const kind = j.string(gpa, "notification");
    const nm = j.object(service, "getSystemService", "(Ljava/lang/String;)Ljava/lang/Object;", &.{.{ .l = kind }});
    const channel = j.new("android/app/NotificationChannel", "(Ljava/lang/String;Ljava/lang/CharSequence;I)V", &.{ .{ .l = id }, .{ .l = label }, .{ .i = importance_low } });
    if (nm != null and channel != null) j.call(nm, "createNotificationChannel", "(Landroid/app/NotificationChannel;)V", &.{.{ .l = channel }});
    const b = j.new("android/app/Notification$Builder", "(Landroid/content/Context;Ljava/lang/String;)V", &.{ .{ .l = service }, .{ .l = id } });
    if (b == null) return;
    j.drop(j.object(b, "setSmallIcon", "(I)Landroid/app/Notification$Builder;", &.{.{ .i = ic_media_play }}));
    j.drop(j.object(b, "setContentTitle", "(Ljava/lang/CharSequence;)Landroid/app/Notification$Builder;", &.{.{ .l = label }}));
    j.drop(j.object(b, "setOngoing", "(Z)Landroid/app/Notification$Builder;", &.{.{ .i = 1 }}));
    const n = j.object(b, "build", "()Landroid/app/Notification;", &.{});
    if (n == null) return;
    j.call(service, "startForeground", "(ILandroid/app/Notification;I)V", &.{ .{ .i = notification_id }, .{ .l = n }, .{ .i = type_media_playback } });
}

fn stopped(_: *a.JNIEnv, _: Obj, _: Obj) callconv(.c) void {
    running = false;
}
