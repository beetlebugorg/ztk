//! The entry of the image of ztk for the Raspberry Pi 5 with no operating
//! system. It is smaller than the one of the Pi Zero 2 (`pi.zig`): one core, a
//! picture on HDMI, the GPU, and a touch panel on a USB plug. It has no network
//! and no card yet.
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
/// The screen at its own size, with two pictures. Null: the picture of the
/// firmware, `screen`, stays.
var full: ?pi5.hdmi.Picture = null;
var end_us: i64 = 0;

fn now() i64 {
    return pi5.timer.monoNow(null);
}

fn write(_: ?*anyopaque, text: []const u8) void {
    pi5.board.write(text);
}

/// The frames since the last line of the log, and their times.
const Times = struct { frames: u32 = 0, draw: i64 = 0, copy: i64 = 0, step: i64 = 0, worst: i64 = 0, chip: i64 = 0, jobs: u64 = 0, wait: i64 = 0 };
var times: Times = .{};
var window_target: ztk.render_thread.Target = undefined;
/// The frame that each of the two pictures has, and the one to fill next.
var seen: [2]u64 = .{ 0, 0 };
var next_picture: u1 = 1;

fn drawAndShow(ctx: *anyopaque, frame: *const ztk.scene.Frame) anyerror!void {
    const t0 = now();
    try window_target.draw(ctx, frame);
    times.frames += 1;
    times.draw += now() - t0;
    due = ctx;
    // A script that works for long shows how far it is.
    if (now() - shown_at > 250_000) showDue();
}

/// The window with a picture that the screen does not show yet. An app draws
/// some pictures only to measure, with `update idletasks` in a script: a card in
/// its place, then outside, and then on its way in. Here each picture on the
/// screen stays for 15 ms, so all of them showed as a flicker. Only the last one
/// of a step goes to the screen.
var due: ?*anyopaque = null;
var shown_at: i64 = 0;
fn showDue() void {
    const ctx = due orelse return;
    due = null;
    const t0 = now();
    show(ctx);
    shown_at = now();
    times.copy += shown_at - t0;
}

// ---- The windows above the view ----
//
// The board has one screen and no window system. Each toplevel other than ".",
// such as the question of `tk_messageBox`, stands above the view, in the order of
// `app.tops`. One with no place from the script goes in the middle.

/// The pictures that have windows above the view in them
var layered: [2]bool = .{ false, false };
/// The window that has the finger until it lifts
var touched: ?*ztk.platform.Window = null;

fn layerOf(t: *ztk.widget.Widget) ?*ztk.platform.Window {
    if (app.wmOf(t).withdrawn) return null;
    const win = app.winOf(t) orelse return null;
    return if (win == app.window) null else win;
}

/// Gives each window its scale and its place. True when there is one.
fn placeLayers() bool {
    const main = app.window orelse return false;
    var any = false;
    for (app.tops.items) |t| {
        const win = layerOf(t) orelse continue;
        any = true;
        if (win.scale != main.scale) head.setScale(win, main.scale);
        const wms = app.wmOf(t);
        var at = wms.pos;
        if (!wms.pos_set and at.x == 0 and at.y == 0) at = .{ .x = @divTrunc(main.size.w - win.size.w, 2), .y = @divTrunc(main.size.h - win.size.h, 2) };
        win.pos = .{
            .x = std.math.clamp(at.x, 0, @max(main.size.w - win.size.w, 0)),
            .y = std.math.clamp(at.y, 0, @max(main.size.h - win.size.h, 0)),
        };
    }
    return any;
}

/// Draws the windows above the view into a picture with 32 bits for each pixel.
fn drawLayers(to: []u8, width: u32, height: u32) bool {
    const main = app.window orelse return false;
    if (!placeLayers()) return false;
    var any = false;
    for (app.tops.items) |t| {
        const win = layerOf(t) orelse continue;
        const im = head.image(win) orelse continue;
        any = true;
        const left: usize = @intFromFloat(@round(@as(f32, @floatFromInt(win.pos.x)) * main.scale));
        const top: usize = @intFromFloat(@round(@as(f32, @floatFromInt(win.pos.y)) * main.scale));
        // A line of 2 pixels around it, as there is no title bar.
        for (top -| 2..@min(top + im.height + 2, height)) |y| for (left -| 2..@min(left + im.width + 2, width)) |x| {
            const d = to[(y * width + x) * 4 ..][0..4];
            if (y < top or x < left or y >= top + im.height or x >= left + im.width) {
                d.* = .{ 0x60, 0x60, 0x60, 0xff };
                continue;
            }
            const s = im.pixels[((y - top) * im.width + (x - left)) * 4 ..][0..4];
            const rest: u32 = 255 - @as(u32, s[3]);
            inline for (.{ 2, 1, 0 }, 0..) |from, i| d[i] = @intCast(@min(255, s[from] + @as(u32, d[i]) * rest / 255));
        };
    }
    return any;
}

/// The window at a place of the view: the last one above it, or the view itself.
fn windowAt(x: f32, y: f32) *ztk.platform.Window {
    var found = head.windows.items[0].win;
    for (app.tops.items) |t| {
        const win = layerOf(t) orelse continue;
        const dx = x - @as(f32, @floatFromInt(win.pos.x));
        const dy = y - @as(f32, @floatFromInt(win.pos.y));
        if (dx >= 0 and dy >= 0 and dx < @as(f32, @floatFromInt(win.size.w)) and dy < @as(f32, @floatFromInt(win.size.h))) found = win;
    }
    return found;
}

/// Waits a moment, and takes the reports of the glass meanwhile: a report has the
/// time at which it is taken, and the speed of the finger comes from that.
fn waitForChip() void {
    pi5.usb.poll();
    pi5.lan.poll();
    asm volatile ("wfe");
}

/// Copies the changed parts to the screen, with its 16 or 32 bits a pixel.
fn show(ctx: *anyopaque) void {
    if (full) |p| {
        // The picture to fill is free when the screen shows the other one.
        const t0 = now();
        while (!p.shows(next_picture ^ 1) and now() - t0 < 50_000) waitForChip();
        times.wait += now() - t0;
        const len = @as(usize, p.width) * p.height * 4;
        const to = @as([*]u8, @ptrFromInt(p.base[next_picture]))[0..len];
        // The windows above changed this picture, so it needs the whole view again.
        if (layered[next_picture]) seen[next_picture] = 0;
        _ = Headless.copyTo(ctx, to, p.width, p.height, &seen[next_picture]);
        layered[next_picture] = drawLayers(to, p.width, p.height);
        p.show(next_picture);
        next_picture ^= 1;
        if (touch_first != 0) touch_worst = @max(touch_worst, now() - touch_first);
        touch_first = 0;
        return;
    }
    const f = screen;
    if (f.depth == 32 and f.pitch == f.width * 4) {
        _ = Headless.copyTo(ctx, @as([*]u8, @ptrFromInt(f.base))[0 .. f.pitch * f.height], f.width, f.height, &seen[0]);
    } else if (Headless.drawn(ctx, &seen[0])) |d| {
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

/// The touches of a panel on a USB plug: 0 to 4095 on each axis of its glass.
const touch = @import("pi_touch.zig");
var touches: touch.Filter = .{};
/// The glass does not lie exactly over the picture: the scale and the shift in
/// pixels of X, then of Y. `tclos::touch map` sets them.
var touch_map: [4]f32 = .{ 1, 0, 1, 0 };
/// The reports since the last line of the log, and the longest time from a
/// report to the frame that shows it.
var touch_reports: u32 = 0;
var touch_first: i64 = 0;
var touch_worst: i64 = 0;

fn note(comptime fmt: []const u8, args: anytype) void {
    var b: [120]u8 = undefined;
    pi5.board.note(std.fmt.bufPrint(&b, fmt, args) catch return);
}
fn pollInput() void {
    pi5.usb.poll();
    pi5.lan.poll();
    // A move that a newer one follows has no work.
    var last: ?touch.Filter.Out = null;
    while (pi5.usb.take()) |r| {
        const b = r.bytes[0..r.len];
        if (b.len < 6) continue;
        touch_reports += 1;
        const at: i64 = @intCast(r.us);
        const x = @min(std.mem.readInt(u16, b[2..4], .little), 4095);
        const y = @min(std.mem.readInt(u16, b[4..6], .little), 4095);
        // One line for each report: ms, tip, place. `log.py` gives them back.
        if (build_options.pi5_touch_log) note("r {d} {d} {d} {d}\n", .{ @divTrunc(at, 100), b[0], x, y });
        for (touches.sample(.{ .t = at, .tip = b[0] & 1 != 0, .x = @floatFromInt(x), .y = @floatFromInt(y) })) |o| {
            if (last) |l| if (o.phase != .moved) giveTouch(l);
            if (o.phase == .moved) last = o else {
                last = null;
                giveTouch(o);
            }
        }
    }
    if (last) |l| giveTouch(l);
    touches.tick(now());
    for (touches.out[0..touches.n]) |o| giveTouch(o);
}
fn giveTouch(o: touch.Filter.Out) void {
    if (head.windows.items.len == 0) return;
    if (build_options.pi5_touch_log) note("t {d} {s} {d:.0} {d:.0} now {d}\n", .{ @divTrunc(o.t, 100), @tagName(o.phase), o.x, o.y, @divTrunc(now(), 100) });
    if (touch_first == 0 and o.phase != .ended) touch_first = o.t;
    const sw: f32 = @floatFromInt(screen.width);
    const sh: f32 = @floatFromInt(screen.height);
    const sx = std.math.clamp(o.x * sw / 4096.0 * touch_map[0] + touch_map[1], 0, sw - 1);
    const sy = std.math.clamp(o.y * sh / 4096.0 * touch_map[2] + touch_map[3], 0, sh - 1);
    const k: f32 = sw / @as(f32, @floatFromInt(view_width));
    // A window can go while the finger is on it.
    if (touched) |old| {
        for (head.windows.items) |rec| {
            if (rec.win == old) break;
        } else touched = null;
    }
    if (touched == null or o.phase == .began) touched = windowAt(sx / k, sy / k);
    const w = touched.?;
    if (o.phase == .ended) touched = null;
    const at: ztk.geom.Point = if (w == app.window) .{} else w.pos;
    // With the time of the report: a lift comes later than it was.
    head.push(.{ .touch = .{ .window = w, .id = 0, .phase = switch (o.phase) {
        .began => .began,
        .moved => .moved,
        .ended => .ended,
    }, .x = sx / k - @as(f32, @floatFromInt(at.x)), .y = sy / k - @as(f32, @floatFromInt(at.y)), .time_ms = @truncate(@as(u64, @intCast(@max(o.t, 0))) / 1000) } });
}
fn cmdTouch(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len == 6 and std.mem.eql(u8, try i.str(argv[1]), "map")) {
        for (&touch_map, argv[2..6]) |*m, v| m.* = @floatCast(try i.real(v));
        return .{ .str = "" };
    }
    return i.wrongArgs("tclos::touch map XSCALE XSHIFT YSCALE YSHIFT");
}

/// True when the screen shows the newest picture, so that the other one is free.
/// The work of a frame begins only then, with the newest place of the finger.
fn pictureFree() bool {
    return if (full) |p| p.shows(next_picture ^ 1) else true;
}

fn step() void {
    if (now() < end_us) pi5.board.watchdog(10_000_000);
    const t0 = now();
    head.now_us = t0;
    pollInput();
    _ = app.doOneEvent(false) catch {};
    // One frame, and not `flush`: that draws up to 8 frames of an animation, and
    // each of them waits for the screen, so a finger had no answer for 122 ms.
    _ = app.frameAll();
    @import("textinput.zig").sync(app);
    // A window above the view draws for itself. While there is one, and for the two
    // pictures after it, each step shows a picture.
    if (placeLayers() or layered[0] or layered[1]) due = window_target.ctx;
    showDue();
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

/// The app that the firmware put into memory with the line
/// `initramfs ztk5.app 0x38000000` of its settings, or null. So another version
/// of an app needs no new image. The file is "TCLOSAPP", the count of bytes as 8
/// bytes, and the zip. A second start finds the old bytes, so the word goes.
fn loadedApp() ?[]const u8 {
    const m: [*]volatile u64 = @ptrFromInt(0x3800_0000);
    if (m[0] != std.mem.readInt(u64, "TCLOSAPP", .little)) return null;
    m[0] = 0;
    const len = m[1];
    if (len < 22 or len > 32 << 20) return null;
    const out = gpa.alignedAlloc(u8, .@"8", (len + 7) & ~@as(usize, 7)) catch return null;
    for (@as([]u64, @ptrCast(out)), 0..) |*w, i| w.* = m[2 + i];
    pi5.printf("tclos: app from the file, {d} bytes\n", .{len});
    return out[0..len];
}

/// HTTPS to the servers of NOAA with chart files, and to nothing else.
const https_only = [_]ztcl.sock.Rule{
    .{ .host = "charts.noaa.gov", .port_lo = 443, .port_hi = 443 },
    .{ .host = "www.charts.noaa.gov", .port_lo = 443, .port_hi = 443 },
};

fn randomFill(_: ?*anyopaque, buf: []u8) bool {
    pi5.rng.fill(buf);
    return true;
}

/// `tclos::net`: the state of the network, in words.
fn cmdNet(i: *ztcl.Interp, _: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    var b: [120]u8 = undefined;
    return .{ .str = try i.alloc().dupe(u8, pi5.lan.describe(&b)) };
}

/// `tclos::picture`: writes the picture on the screen to the log, one pixel of
/// four, as lines of base64 with 3 bytes for each pixel. So a test on the board
/// sees what a person sees.
fn cmdPicture(_: *ztcl.Interp, _: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const p = full orelse return .{ .str = "" };
    const px: [*]const [4]u8 = @ptrFromInt(p.base[next_picture ^ 1]);
    var row: [120 * 3]u8 = undefined;
    var text: [120 * 4]u8 = undefined;
    var y: usize = 0;
    while (y < p.height) : (y += 2) {
        var x: usize = 0;
        while (x < p.width) {
            var n: usize = 0;
            while (n < row.len and x < p.width) : (x += 2) {
                const c = px[y * p.width + x];
                row[n..][0..3].* = .{ c[2], c[1], c[0] };
                n += 3;
            }
            // Only in memory: the serial line needs longer than the watchdog waits.
            pi5.board.note("P ");
            pi5.board.note(std.base64.standard.Encoder.encode(&text, row[0..n]));
            pi5.board.note("\n");
        }
    }
    return .{ .str = "" };
}

fn startFull() !void {
    const data = pi5.hdmi.edid() orelse return error.NoData;
    const t = pi5.hdmi.Timing.of(&data) orelse return error.NoTiming;
    // The size comes from the screen. A picture that is larger than its room would
    // go over the memory behind it.
    if (t.width * t.height * 4 > pi5.pictures[1] - pi5.pictures[0]) return error.TooLarge;
    for (pi5.pictures) |a| @memset(@as([*]volatile u8, @ptrFromInt(a))[0 .. t.width * t.height * 4], 0);
    full = try pi5.hdmi.start(t, screen, pi5.pictures);
    screen = .{ .base = pi5.pictures[0], .width = t.width, .height = t.height, .pitch = t.width * 4, .depth = 32 };
}

/// The seconds of a trial, as a text that a script can change in the image.
const end_text: *const [13]u8 = std.fmt.comptimePrint("SECONDS={d:0>5}", .{@as(u32, seconds)});

/// The points of the view from left to right, in the same way. 0 is one point for
/// each pixel. With fewer points, all of the app is larger.
const view_text: *const [10]u8 = std.fmt.comptimePrint("VIEW={d:0>5}", .{@as(u32, build_options.pi_view_width)});
var view_width: u32 = 1;

fn run() !void {
    const end: [13]u8 = @as(*const volatile [13]u8, end_text).*;
    end_us = now() + (std.fmt.parseInt(i64, end[8..], 10) catch seconds) * 1_000_000;
    screen = pi5.board.screen() orelse return error.NoPicture;
    @memset(@as([*]volatile u8, @ptrFromInt(screen.base))[0 .. screen.pitch * screen.height], 0);
    startFull() catch |e| pi5.printf("tclos: the screen stays at the size of the firmware: {s}\n", .{@errorName(e)});
    pi5.printf("tclos: picture {d} by {d}, {d} bits, ARM at {d} MHz\n", .{ screen.width, screen.height, screen.depth, pi5.board.clockMax(3) / 1_000_000 });
    if (pi5.usb.init()) |_| pi5.printf("tclos: usb device {x:0>8}\n", .{pi5.usb.id}) else |e| pi5.printf("tclos: usb: {s}\n", .{@errorName(e)});
    // After the way to the RP1 is open, and before the first interpreter.
    pi5.lan.init() catch |e| pi5.printf("tclos: no network: {s}\n", .{@errorName(e)});
    try it.init(gpa);
    try it.setTclVersion(ztcl.interp.TclVersion.host_default);
    it.output = .{ .ctx = null, .write = write };
    it.hosts.clock = pi5.timer.clock;
    it.hosts.event = pi5.event;
    if (pi5.lan.on) {
        it.hosts.random = .{ .fill = &randomFill };
        it.hosts.net = .{ .allow = &https_only };
    }
    const Cap = ztcl.interp.Capability;
    // `file` reaches only the files in memory and those of the app.
    try it.allow(@backingInt(Cap.clock) | @backingInt(Cap.event) | @backingInt(Cap.channels) | @backingInt(Cap.file));
    if (pi5.lan.on) try it.allow(@backingInt(Cap.socket) | @backingInt(Cap.random));
    head = try Headless.init(gpa);
    head.popups = false;
    head.now_us = now();
    head.real_clock = true;
    app = try ztk.App.init(gpa, &it, .{ .platform = head.platform(), .io = @as(std.Io, undefined), .render_mode = .inline_draw, .err_output = .{ .ctx = null, .write = write } });
    app.wait_step = waitStep;
    if (build_options.pi5_gpu) ztk.gpu.device = gpu.open();
    pi5.printf("tclos: gpu: {s}, {d} MHz\n", .{ gpu.status, pi5.v3d.clock_hz / 1_000_000 });
    try it.register("tclos::gpu", cmdGpu);
    try it.register("tclos::touch", cmdTouch);
    try it.register("tclos::picture", cmdPicture);
    try it.register("tclos::net", cmdNet);
    const win = app.window orelse return error.NoWindow;
    head.fixed_size = true;
    head.damage_only = true;
    window_target = app.render.target;
    app.render.retarget(.{ .ctx = window_target.ctx, .draw = drawAndShow });
    // A view wider than the picture draws at a scale below 1.
    const wide: [10]u8 = @as(*const volatile [10]u8, view_text).*;
    const asked = std.fmt.parseInt(u32, wide[5..], 10) catch 0;
    view_width = if (asked == 0) screen.width else asked;
    const vw = view_width;
    const k = @as(f32, @floatFromInt(screen.width)) / @as(f32, @floatFromInt(vw));
    head.setScale(win, k);
    head.resize(win, .{ .w = @intCast(vw), .h = @intFromFloat(@round(@as(f32, @floatFromInt(screen.height)) / k)) });
    runScript("ztk::style theme deck; ztk::style scheme dark");
    step();
    const t0 = now();
    const zip = loadedApp() orelse app_zip;
    if (zip.len > 0) {
        const m = try ztk.appbin.mount(&it, gpa, zip);
        for (m.before) |path| try sourceApp(path);
        try sourceApp(m.main);
    } else runScript(script);
    pi5.printf("tclos: the script ran in {d} ms\n", .{@divTrunc(now() - t0, 1000)});
    var next = now() + 5_000_000;
    while (true) {
        const free = now() + 50_000;
        while (!pictureFree() and now() < free) {
            waitForChip();
        }
        step();
        if (now() > next) {
            const t = times;
            const n = @max(t.frames, 1);
            pi5.printf("{d} s: {d} frames, each: draw {d} us (chip {d} us), copy {d} us (wait {d} us); longest step {d} us; gpu {s}, {d} jobs, not taken {any}; heap {d} MB; {d} touch reports, to the picture at most {d} us\n", .{
                @divTrunc(now(), 1_000_000), t.frames, @divTrunc(t.draw, n), @divTrunc(gpu.chip_us - t.chip, n), @divTrunc(t.copy, n), @divTrunc(t.wait, n), t.worst, gpu.status, gpu.jobs - t.jobs, @import("render/cpu.zig").split_miss, pi5.heap.used >> 20, touch_reports, touch_worst,
            });
            times = .{ .chip = gpu.chip_us, .jobs = gpu.jobs };
            touch_reports = 0;
            touch_worst = 0;
            next = now() + 5_000_000;
        }
        pi5.sleep(null, @min(app.loop.nextTimeoutUs() orelse 1000, 1000));
    }
}
