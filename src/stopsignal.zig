//! SIGTERM and SIGINT for a program that ends its event loop first.
//!
//! The handler only sets a flag, and a thread wakes the loop: a signal
//! handler cannot call the wake of each backend safely. The first two
//! signals end the loop, and the third ends the process at once. The
//! handler replaces the one of the console (`platform/console.zig`), so
//! it gives the console back before it ends the process (ztk#2509).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const App = @import("app.zig").App;
const console = if (builtin.os.tag == .linux) @import("platform/console.zig") else @import("platform/console_off.zig");

/// The app that a stop signal ends, for `watch`. Null after the end of
/// the app.
var stop_app: std.atomic.Value(?*App) = .init(null);
/// Set by `onSignal`.
var flag: std.atomic.Value(bool) = .init(false);
/// The count of stop signals.
var count: std.atomic.Value(u8) = .init(0);

/// A tool such as `timeout` sends a signal to the process and to its
/// group, so the second signal also only sets the flag.
fn onSignal(sig: std.posix.SIG) callconv(.c) void {
    flag.store(true, .release);
    if (count.fetchAdd(1, .monotonic) < 2) return;
    console.restoreNow();
    const code: u8 = @intCast(128 + @backingInt(sig));
    if (comptime builtin.os.tag == .linux) std.os.linux.exit_group(code) else std.c._exit(code);
}

/// Wakes the wait of the main thread after a stop signal. It looks at the
/// flag each 20 ms.
fn watch(io: std.Io) void {
    while (!flag.load(.acquire)) std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
    const app = stop_app.load(.acquire) orelse return;
    app.stop_signal.store(true, .release);
    app.platform.wake();
}

/// Ends the event loop of `app` at a stop signal, on Linux and macOS.
/// Call it after the platform of the app takes the console.
pub fn install(app: *App, io: std.Io) void {
    if (comptime !(builtin.os.tag == .linux or builtin.os.tag.isDarwin())) return;
    stop_app.store(app, .release);
    const t = std.Thread.spawn(.{}, watch, .{io}) catch return;
    t.detach();
    setHandlers();
}

/// The handlers without an app, for `install` and for a test.
pub fn setHandlers() void {
    const act: std.posix.Sigaction = .{
        .handler = .{ .handler = onSignal },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(.TERM, &act, null);
    std.posix.sigaction(.INT, &act, null);
}

/// The watcher thread leaves a freed app alone. Call it before the end of
/// the app.
pub fn forget() void {
    stop_app.store(null, .release);
}
