//! The entry of the image of ztk for the Raspberry Pi 5 with no operating
//! system. It is smaller than the one of the Pi Zero 2 (`pi.zig`): one core, a
//! picture on HDMI, and the GPU. It has no touch, no network, and no card yet.
//! The image runs the script or the app that the build puts in it, and the
//! watchdog ends it after `-Dpi5-seconds`: the board then starts its usual
//! system again.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const pi5 = ztcl.pi5;
const ztk = @import("ztk.zig");
const Headless = @import("platform/headless.zig").Headless;
const gpu = @import("render/gpu/v3d7/device.zig");
const build_options = @import("build_options");

pub const panic = std.debug.FullPanic(pi5.panic);
pub const std_options: std.Options = .{ .logFn = pi5.log, .page_size_min = 4096, .page_size_max = 4096 };
pub const os = pi5.os;

/// The calls of `sys/host.zig`, for one core.
pub const ztk_host = struct {
    pub fn nowUs() i64 {
        return now();
    }
    pub fn sleepUs(us: i64) void {
        pi5.sleep(null, us);
    }
    pub const Mutex = struct {
        pub const init: Mutex = .{};
        pub fn lockUncancelable(_: *Mutex, _: std.Io) void {}
        pub fn unlock(_: *Mutex, _: std.Io) void {}
    };
    pub const Condition = struct {
        pub const init: Condition = .{};
        pub fn waitUncancelable(_: *Condition, _: std.Io, _: *Mutex) void {}
        pub fn signal(_: *Condition, _: std.Io) void {}
        pub fn broadcast(_: *Condition, _: std.Io) void {}
    };
    pub fn spawn(_: *anyopaque, _: *const fn (ctx: *anyopaque) void) bool {
        return false;
    }
    pub fn writeStderr(text: []const u8) void {
        pi5.board.write(text);
    }
};

const script = @embedFile("pi_script");
const app_zip = @embedFile("pi_app");
const gpa = pi5.heap.allocator;
const seconds: i64 = build_options.pi5_seconds;

var it: ztcl.Interp = undefined;
var head: *Headless = undefined;
var app: *ztk.App = undefined;
var screen: pi5.board.Screen = undefined;
var end_us: i64 = 0;

fn now() i64 {
    return pi5.timer.monoNow(null);
}

fn write(_: ?*anyopaque, text: []const u8) void {
    pi5.board.write(text);
}

/// The frames since the last line of the log, and their times.
const Times = struct { frames: u32 = 0, draw: i64 = 0, copy: i64 = 0, step: i64 = 0, worst: i64 = 0, chip: i64 = 0, jobs: u64 = 0 };
var times: Times = .{};
var window_target: ztk.render_thread.Target = undefined;
var seen: u64 = 0;

fn drawAndShow(ctx: *anyopaque, frame: *const ztk.scene.Frame) anyerror!void {
    const t0 = now();
    try window_target.draw(ctx, frame);
    const t1 = now();
    show(ctx);
    times.frames += 1;
    times.draw += t1 - t0;
    times.copy += now() - t1;
}

/// Copies the changed parts to the screen, with its 16 or 32 bits a pixel.
fn show(ctx: *anyopaque) void {
    const f = screen;
    if (f.depth == 32 and f.pitch == f.width * 4) {
        _ = Headless.copyTo(ctx, @as([*]u8, @ptrFromInt(f.base))[0 .. f.pitch * f.height], f.width, f.height, &seen);
    } else if (Headless.drawn(ctx, &seen)) |d| {
        const im = d.image;
        if (im.width != f.width or im.height != f.height) return;
        const src: [*]const [4]u8 = @ptrCast(im.pixels.ptr);
        for (d.rows[0]..@max(d.rows[0], d.rows[1])) |y| {
            const from = src[y * im.width ..][0..im.width];
            if (f.depth == 32) {
                const to: [*]u32 = @ptrFromInt(f.base + y * f.pitch);
                for (from, 0..) |c, x| to[x] = @as(u32, c[0]) << 16 | @as(u32, c[1]) << 8 | c[2];
            } else {
                const to: [*]u16 = @ptrFromInt(f.base + y * f.pitch);
                for (from, 0..) |c, x| to[x] = @as(u16, c[0] >> 3) << 11 | @as(u16, c[1] >> 2) << 5 | c[2] >> 3;
            }
        }
    }
    pi5.board.barrier();
}

fn step() void {
    if (now() < end_us) pi5.board.watchdog(10_000_000);
    const t0 = now();
    head.now_us = t0;
    _ = app.doOneEvent(false) catch {};
    app.flush() catch {};
    const t = now() - t0;
    times.step += t;
    times.worst = @max(times.worst, t);
}

fn waitStep(_: *ztk.App) ztcl.Error!bool {
    step();
    pi5.sleep(null, 1000);
    return true;
}

export fn tclos_main() callconv(.c) noreturn {
    // First: a step that hangs brings the usual system back.
    pi5.board.watchdog(15_000_000);
    pi5.init("tclos: ztk " ++ build_options.version ++ " on a Pi 5\n");
    run() catch |e| pi5.printf("tclos: {s}\n", .{@errorName(e)});
    pi5.halt();
}

fn runScript(cmd: []const u8) void {
    app.runScript(cmd) catch pi5.printf("tclos: error: {s}\n", .{it.str(it.result) catch "out of memory"});
}

fn sourceApp(path: []const u8) !void {
    const cmd = try std.fmt.allocPrint(gpa, "source {{{s}}}", .{path});
    defer gpa.free(cmd);
    runScript(cmd);
}

/// `tclos::gpu`: the state of the GPU, its jobs, and the frames that it did not
/// take, for each reason (`cpu.split_miss`).
fn cmdGpu(i: *ztcl.Interp, _: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    return .{ .str = try std.fmt.allocPrint(i.alloc(), "state {s} jobs {d} miss {{{any}}}", .{ gpu.status, gpu.jobs, @import("render/cpu.zig").split_miss }) };
}

fn run() !void {
    end_us = now() + seconds * 1_000_000;
    screen = pi5.board.screen() orelse return error.NoPicture;
    @memset(@as([*]volatile u8, @ptrFromInt(screen.base))[0 .. screen.pitch * screen.height], 0);
    pi5.printf("tclos: picture {d} by {d}, {d} bits, ARM at {d} MHz\n", .{ screen.width, screen.height, screen.depth, pi5.board.clockMax(3) / 1_000_000 });
    try it.init(gpa);
    try it.setTclVersion(ztcl.interp.TclVersion.host_default);
    it.output = .{ .ctx = null, .write = write };
    it.hosts.clock = pi5.timer.clock;
    it.hosts.event = pi5.event;
    const Cap = ztcl.interp.Capability;
    // `file` reaches only the files in memory and those of the app.
    try it.allow(@backingInt(Cap.clock) | @backingInt(Cap.event) | @backingInt(Cap.channels) | @backingInt(Cap.file));
    head = try Headless.init(gpa);
    head.popups = false;
    head.now_us = now();
    head.real_clock = true;
    app = try ztk.App.init(gpa, &it, .{ .platform = head.platform(), .io = @as(std.Io, undefined), .render_mode = .inline_draw, .err_output = .{ .ctx = null, .write = write } });
    app.wait_step = waitStep;
    if (build_options.pi5_gpu) ztk.gpu.device = gpu.open();
    pi5.printf("tclos: gpu: {s}, {d} MHz\n", .{ gpu.status, pi5.v3d.clock_hz / 1_000_000 });
    try it.register("tclos::gpu", cmdGpu);
    const win = app.window orelse return error.NoWindow;
    head.fixed_size = true;
    head.damage_only = true;
    window_target = app.render.target;
    app.render.retarget(.{ .ctx = window_target.ctx, .draw = drawAndShow });
    // A view wider than the picture draws at a scale below 1.
    const vw: u32 = if (build_options.pi_view_width == 0) screen.width else build_options.pi_view_width;
    const k = @as(f32, @floatFromInt(screen.width)) / @as(f32, @floatFromInt(vw));
    head.setScale(win, k);
    head.resize(win, .{ .w = @intCast(vw), .h = @intFromFloat(@round(@as(f32, @floatFromInt(screen.height)) / k)) });
    runScript("ztk::style theme deck; ztk::style scheme dark");
    step();
    const t0 = now();
    if (app_zip.len > 0) {
        const m = try ztk.appbin.mount(&it, gpa, app_zip);
        for (m.before) |path| try sourceApp(path);
        try sourceApp(m.main);
    } else runScript(script);
    pi5.printf("tclos: the script ran in {d} ms\n", .{@divTrunc(now() - t0, 1000)});
    var next = now() + 5_000_000;
    while (true) {
        step();
        if (now() > next) {
            const t = times;
            const n = @max(t.frames, 1);
            pi5.printf("{d} s: {d} frames, each: draw {d} us (chip {d} us), copy {d} us; longest step {d} us; gpu {s}, {d} jobs, not taken {any}; heap {d} MB\n", .{
                @divTrunc(now(), 1_000_000), t.frames, @divTrunc(t.draw, n), @divTrunc(gpu.chip_us - t.chip, n), @divTrunc(t.copy, n), t.worst, gpu.status, gpu.jobs - t.jobs, @import("render/cpu.zig").split_miss, pi5.heap.used >> 20,
            });
            times = .{ .chip = gpu.chip_us, .jobs = gpu.jobs };
            next = now() + 5_000_000;
        }
        pi5.sleep(null, @min(app.loop.nextTimeoutUs() orelse 1000, 1000));
    }
}
