//! The progress, the badge, and the request for attention of an app on
//! Linux: the signal `Update` of `com.canonical.Unity.LauncherEntry` on the
//! session bus (`dbus.zig`). The first argument is the URI of the desktop
//! entry of the app, `application://APP_ID.desktop`, and the second one is
//! a dictionary of the properties that changed. The dock or the task
//! manager of the desktop (the task manager of KDE Plasma, Dash to Dock,
//! Plank) finds the button of the app from the URI and shows the values.
//! A desktop with no such dock ignores the signal.
//!
//! Each update sends all the properties: `count` (x) and `count-visible`
//! (b) for the badge, `progress` (d, 0 to 1) and `progress-visible` (b)
//! for the bar, and `urgent` (b) for the request for attention. The
//! interface has no paused or error state of the bar, and an
//! indeterminate bar shows as an empty bar.
//!
//! The source of the interface is the description of the Unity launcher
//! API of Ubuntu (docs/references/dbus.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const dbus = @import("dbus.zig");
const plat = @import("platform.zig");

/// The object path of the signal. The docks read only the interface, the
/// member, and the URI.
pub const path = "/com/canonical/unity/launcherentry/ztk";
pub const iface = "com.canonical.Unity.LauncherEntry";

/// Writes the body of `Update` (signature `sa{sv}`).
pub fn writeUpdate(w: *dbus.Writer, app_id: []const u8, state: plat.Taskbar, urgent: bool) !void {
    var buf: [300]u8 = undefined;
    const uri = std.fmt.bufPrint(&buf, "application://{s}.desktop", .{app_id}) catch return error.NameTooLong;
    w.string(uri);
    const a = w.beginArray(8);
    w.beginStruct();
    w.string("count");
    w.variant("x");
    w.alignTo(8);
    w.raw(&@as([8]u8, @bitCast(@as(i64, state.badge))));
    w.dictBool("count-visible", state.badge > 0);
    const value: f64 = switch (state.progress) {
        .none, .indeterminate => 0,
        else => std.math.clamp(state.value, 0, 1),
    };
    w.beginStruct();
    w.string("progress");
    w.variant("d");
    w.alignTo(8);
    w.raw(&@as([8]u8, @bitCast(value)));
    w.dictBool("progress-visible", state.progress != .none);
    w.dictBool("urgent", urgent);
    w.endArray(a);
}

/// Sends the signal `Update` for the app.
pub fn send(gpa: std.mem.Allocator, conn: *dbus.Conn, app_id: []const u8, state: plat.Taskbar, urgent: bool) !void {
    var w: dbus.Writer = .{ .gpa = gpa };
    defer w.deinit();
    try writeUpdate(&w, app_id, state, urgent);
    _ = try conn.send(.{ .type = .signal, .path = path, .interface = iface, .member = "Update", .signature = "sa{sv}", .body = try w.bytes() });
}

const t = std.testing;

/// The values of an `Update` body, for the tests.
const Read = struct { uri: []const u8, count: i64 = -1, count_visible: ?bool = null, progress: f64 = -1, progress_visible: ?bool = null, urgent: ?bool = null };

fn readUpdate(body: []const u8) !Read {
    var r: dbus.Reader = .{ .data = body };
    var out: Read = .{ .uri = try r.string() };
    const end = try r.beginArray(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.signature();
        if (std.mem.eql(u8, sig, "x")) {
            try r.alignTo(8);
            const b = r.data[r.pos..][0..8];
            r.pos += 8;
            out.count = @bitCast(b.*);
        } else if (std.mem.eql(u8, sig, "d")) {
            out.progress = try r.double();
        } else if (std.mem.eql(u8, sig, "b")) {
            const v = try r.boolean();
            if (std.mem.eql(u8, key, "count-visible")) out.count_visible = v;
            if (std.mem.eql(u8, key, "progress-visible")) out.progress_visible = v;
            if (std.mem.eql(u8, key, "urgent")) out.urgent = v;
        } else return error.BadMessage;
    }
    return out;
}

test "launcher: an update has the URI, the badge, the progress, and urgent" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    try writeUpdate(&w, "notes", .{ .progress = .normal, .value = 0.25, .badge = 3 }, true);
    const got = try readUpdate(try w.bytes());
    try t.expectEqualStrings("application://notes.desktop", got.uri);
    try t.expectEqual(@as(i64, 3), got.count);
    try t.expectEqual(@as(?bool, true), got.count_visible);
    try t.expectEqual(@as(f64, 0.25), got.progress);
    try t.expectEqual(@as(?bool, true), got.progress_visible);
    try t.expectEqual(@as(?bool, true), got.urgent);
}

test "launcher: no badge and no bar hide both" {
    var w: dbus.Writer = .{ .gpa = t.allocator };
    defer w.deinit();
    try writeUpdate(&w, "ztk", .{}, false);
    const got = try readUpdate(try w.bytes());
    try t.expectEqual(@as(?bool, false), got.count_visible);
    try t.expectEqual(@as(?bool, false), got.progress_visible);
    try t.expectEqual(@as(?bool, false), got.urgent);
    var w2: dbus.Writer = .{ .gpa = t.allocator };
    defer w2.deinit();
    try writeUpdate(&w2, "ztk", .{ .progress = .indeterminate, .value = 0.7 }, false);
    const got2 = try readUpdate(try w2.bytes());
    try t.expectEqual(@as(f64, 0), got2.progress);
    try t.expectEqual(@as(?bool, true), got2.progress_visible);
}
