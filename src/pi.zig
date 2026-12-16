//! The entry of the image of ztk for the Raspberry Pi with no operating
//! system (ztcl#2440). The board layer of ztcl (`ztcl.pi`) starts the
//! core, the UART, the MMU, the heap, and the timer, and allocates the
//! framebuffer through the mailbox of the firmware. This file keeps an
//! interpreter, an App, and the headless backend, as the web build
//! (`web.zig`) does. The CPU renderer of the headless backend draws the
//! window, and `fbdev.zig` writes the changed rows of each frame into the
//! framebuffer through the host of `platform/pi_fb.zig`.
//!
//! The loop runs the events and the timers that are due, draws a frame,
//! and sleeps on the generic timer for the time of one display frame.
//! The clock of the backend is the monotonic clock of the board. A
//! `vwait` in the script runs the same step in each turn of its wait.
//!
//! The image runs the script that the build embeds (`-Dpi-script`). The
//! UART has the output of `puts` and the errors.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const pi = ztcl.pi;
const ztk = @import("ztk.zig");
const Headless = @import("platform/headless.zig").Headless;
const fbdev = @import("platform/fbdev.zig");
const pi_fb = @import("platform/pi_fb.zig");
const build_options = @import("build_options");

pub const panic = std.debug.FullPanic(pi.panic);
pub const std_options: std.Options = .{ .logFn = pi.log, .page_size_min = 4096, .page_size_max = 4096 };
pub const os = pi.os;

comptime {
    _ = pi;
}

/// The clock, the sleep, and the output of `sys/host.zig`.
pub const ztk_host = struct {
    pub fn nowUs() i64 {
        return pi.timer.monoNow(null);
    }
    pub fn sleepUs(us: i64) void {
        pi.timer.event.sleep.?(null, us);
    }
    pub fn writeStderr(text: []const u8) void {
        pi.uart.write(text);
    }
};

const script = @embedFile("pi_script");
const gpa = pi.heap.allocator;
const frame_us: i64 = 16_666;

var it: ztcl.Interp = undefined;
var head: *Headless = undefined;
var app: *ztk.App = undefined;
var fb: *fbdev.Fbdev = undefined;

fn write(_: ?*anyopaque, text: []const u8) void {
    pi.uart.write(text);
}

fn now() i64 {
    return pi.timer.monoNow(null);
}

/// Runs the events and the timers that are due, and writes the changed
/// rows of the window into the framebuffer.
fn step() void {
    head.now_us = now();
    _ = app.doOneEvent(false) catch {};
    app.flush() catch {};
    const win = app.window orelse return;
    const img = head.image(win) orelse return;
    if (img.width == fb.width and img.height == fb.height) _ = fb.present(img);
}

/// A turn of a `vwait` or a `tkwait`: one step, then a sleep of one
/// display frame.
fn waitStep(_: *ztk.App) ztcl.Error!bool {
    step();
    pi.timer.event.sleep.?(null, frame_us);
    return true;
}

export fn tclos_main() callconv(.c) noreturn {
    pi.qemu_exit = false;
    pi.init("tclos: ztk " ++ build_options.version ++ " on " ++ @tagName(pi.board.board) ++ "\n");
    const code = run();
    pi.halt(code);
}

fn fail(msg: []const u8) u32 {
    pi.printf("tclos: {s}\n", .{msg});
    return 1;
}

fn run() u32 {
    const f = pi.fb.open(build_options.pi_width, build_options.pi_height) orelse return fail("no framebuffer");
    pi_fb.buffer = .{ .base = f.base, .size = f.size, .width = f.width, .height = f.height, .pitch = f.pitch, .xrgb = f.format == .xrgb8888 };
    fb = fbdev.Fbdev.open(gpa, "pi", .r0, &pi_fb.host) catch |e| return fail(@errorName(e));
    it.init(gpa) catch return fail("no memory for the interpreter");
    it.setTclVersion(ztcl.interp.TclVersion.host_default) catch return fail("no memory");
    it.output = .{ .ctx = null, .write = write };
    it.hosts.clock = pi.timer.clock;
    it.hosts.event = pi.timer.event;
    it.allow(@backingInt(ztcl.interp.Capability.clock) | @backingInt(ztcl.interp.Capability.event)) catch return fail("no memory");
    head = Headless.init(gpa) catch return fail("no memory for the backend");
    head.now_us = now();
    app = ztk.App.init(gpa, &it, .{ .platform = head.platform(), .err_output = .{ .ctx = null, .write = write } }) catch |e| return fail(@errorName(e));
    app.wait_step = waitStep;
    const win = app.window orelse return fail("no window");
    head.fixed_size = true;
    head.resize(win, .{ .w = @intCast(f.width), .h = @intCast(f.height) });
    app.runScript(script) catch {
        pi.printf("tclos: error: {s}\n", .{it.str(it.result) catch "out of memory"});
    };
    pi.uart.write("tclos: ztk running\n");
    while (true) {
        step();
        pi.timer.event.sleep.?(null, frame_us);
    }
}
