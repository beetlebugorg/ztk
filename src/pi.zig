//! The entry of the image of ztk for the Raspberry Pi with no operating
//! system (ztcl#2440). The board layer of ztcl (`ztcl.pi`) starts the
//! core, the UART, the MMU, the heap, and the timer, and allocates the
//! framebuffer through the mailbox of the firmware. This file keeps an
//! interpreter, an App, and the headless backend, as the web build
//! (`web.zig`) does. The CPU renderer of the headless backend draws the
//! window, and `fbdev.zig` writes the changed rows of each frame into the
//! framebuffer through the host of `platform/pi_fb.zig`.
//!
//! The work of a frame is a pipeline over the cores:
//!
//! - Core 0 runs the script, the layout, and the paint of frame N + 1. It
//!   gives the list of quads to the render thread (`render/thread.zig`).
//! - Core 1 is the render thread. It draws frame N and copies the changed
//!   rows to the screen.
//! - Core 2 helps to draw. Core 0 and core 1 help too when they wait, so a
//!   frame with much to draw and a short script gets three cores.
//! - Core 3 runs the driver of the Wi-Fi.
//!
//! Core 0 starts the next frame when core 1 took the last one. So at most
//! one frame waits, and the slower of the two steps sets the frame rate.
//!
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
const chrome = @import("chrome.zig");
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
        pi.smp.rest(us);
    }

    /// The lock of the frames, for short work.
    pub const Mutex = struct {
        spin: pi.pool.Spin = .{},

        pub const init: Mutex = .{};

        pub fn lockUncancelable(m: *Mutex, _: std.Io) void {
            m.spin.lock();
        }
        pub fn unlock(m: *Mutex, _: std.Io) void {
            m.spin.unlock();
        }
    };

    /// A wait ends with each wake of the cores, so the caller checks its
    /// condition again. The core takes drawing jobs in the wait.
    pub const Condition = struct {
        pub const init: Condition = .{};

        pub fn waitUncancelable(_: *Condition, _: std.Io, m: *Mutex) void {
            m.spin.unlock();
            pi.smp.idle();
            m.spin.lock();
        }
        pub fn signal(_: *Condition, _: std.Io) void {
            pi.smp.wake();
        }
        pub fn broadcast(_: *Condition, _: std.Io) void {
            pi.smp.wake();
        }
    };

    pub fn spawn(ctx: *anyopaque, run_task: *const fn (ctx: *anyopaque) void) bool {
        return pi.smp.spawn(ctx, run_task);
    }

    pub fn writeStderr(text: []const u8) void {
        pi.uart.write(text);
    }
};

const built_script = @embedFile("pi_script");
/// The zip payload of an app (`zig build pi -Dpi-app=ZIP`), or empty.
const built_app = @embedFile("pi_app");

/// The files that the kernel reads from the boot partition, by their 8.3
/// names in its root folder (`ztk bundle --target pi-zero2`, ztk#2446).
/// The names are fixed at compile time and no Tcl command takes a name
/// of the card, so the app reaches none of them: its files are those of
/// the zip, in the memory file system.
const card_app = "APP.ZIP";
const card_wifi_fw = "WIFIFW.BIN";
const card_wifi_nvram = "WIFINV.TXT";
const card_wifi_clm = "WIFICLM.BIN";
/// The largest file that the kernel reads from the card.
const card_max = 48 << 20;

/// The zip of the app: `APP.ZIP` of the card, or the one of the build.
var app_zip: []const u8 = built_app;

/// The files of the card that the kernel keeps in memory: one attach of
/// the card at the start reads each of them, so no later step needs the
/// card again for them. The card and the Wi-Fi chip share the SD host,
/// and each attach after a detach costs a start of the card (in QEMU
/// raspi3b only the first one works).
const CardFiles = struct {
    app: ?[]u8 = null,
    wifi_fw: ?[]u8 = null,
    wifi_nvram: ?[]u8 = null,
    wifi_clm: ?[]u8 = null,
    net: ?pi.wifiset.Net = null,
    /// The card answered and its partition mounted.
    read: bool = false,

    fn run(ctx: ?*anyopaque) void {
        const job: *CardFiles = @ptrCast(@alignCast(ctx.?));
        const dev = pi.bootfile.sdDev();
        const v = pi.bootfile.mount(dev) catch return;
        job.read = true;
        job.app = readOne(dev, v, card_app);
        job.wifi_fw = readOne(dev, v, card_wifi_fw);
        job.wifi_nvram = readOne(dev, v, card_wifi_nvram);
        job.wifi_clm = readOne(dev, v, card_wifi_clm);
        var text: [pi.wifiset.file_size]u8 = undefined;
        pi.bootfile.readPart(dev, pi.wifiset.file_name, &text) catch return;
        job.net = pi.wifiset.parse(&text);
    }

    fn readOne(dev: pi.bootfile.Dev, v: pi.bootfile.Volume, comptime name: []const u8) ?[]u8 {
        const f = pi.bootfile.find(v, name) catch return null;
        if (f.size == 0 or f.size > card_max) return null;
        const buf = gpa.alloc(u8, f.size) catch return null;
        const n = pi.bootfile.readFile(dev, name, buf) catch {
            gpa.free(buf);
            return null;
        };
        return buf[0..n];
    }
};

var card_files: CardFiles = .{};

/// The slot of the script: a tool of the build host writes a new script
/// into the image file, after the magic, with no build (tools in the
/// folder of the film: `patch-script`). Its layout: 16 bytes of magic,
/// the length as a u32 (little-endian), the bytes, and 16 bytes of an end
/// marker at the end of the slot. A length of 0
/// keeps the script of the build.
const slot_size = 1024 * 1024;
const slot_magic = "ZTK-SCRIPT-SLOT!";
const slot_end = "ZTK-SLOT-END-!!!";
// The slot in assembly: a value of 1 MB built at compile time costs the
// compiler much memory.
comptime {
    asm (
        \\.section .data.tclos_slot,"aw"
        \\.balign 16
        \\.globl tclos_script_slot
        \\tclos_script_slot:
        \\.ascii "ZTK-SCRIPT-SLOT!"
        \\.zero 1048560 - 16
        \\.ascii "ZTK-SLOT-END-!!!"
        \\.text
    );
}
extern var tclos_script_slot: [slot_size]u8;

fn script() []const u8 {
    const slot: *volatile [slot_size]u8 = &tclos_script_slot;
    const n = std.mem.readInt(u32, @volatileCast(slot)[16..20], .little);
    if (n == 0 or n > slot_size - 36) return built_script;
    return @volatileCast(slot)[20..][0..n];
}
const gpa = pi.heap.allocator;
/// The longest sleep of the main loop.
const idle_us: i64 = 1000;
/// The GPU device of the board, which `tclos::gpu` turns on and off.
var gpu_dev: ?ztk.gpu.Device = null;

/// The frame of the back image that the screen shows.
var presented_seq: u64 = 0;

var it: ztcl.Interp = undefined;
var head: *Headless = undefined;
var app: *ztk.App = undefined;
var fb: *fbdev.Fbdev = undefined;

fn write(_: ?*anyopaque, text: []const u8) void {
    // The answer goes to the host alone: the UART takes 0.1 ms for a byte.
    if (!asking) return pi.uart.write(text);
    const n = @min(text.len, asked_out.len - asked_len);
    @memcpy(asked_out[asked_len..][0..n], text[0..n]);
    asked_len += n;
}

/// The output of the script of a question of the host (`ask`).
var asked_out: [512 * 1024]u8 = undefined;
var asked_len: usize = 0;
var asking = false;

/// Evaluates a question of the host in the running interp, and gives its
/// output and its result back. The app runs on after it.
fn ask(src: []const u8) void {
    asked_len = 0;
    asking = true;
    defer asking = false;
    const copy = gpa.dupe(u8, src) catch return pi.wifi.net.doneEval(false, "", "no memory for the script");
    defer gpa.free(copy);
    const v = it.eval(copy) catch |e| {
        const why = if (e == error.TclError) it.str(it.result) catch "out of memory" else @errorName(e);
        return pi.wifi.net.doneEval(false, asked_out[0..asked_len], why);
    };
    pi.wifi.net.doneEval(true, asked_out[0..asked_len], it.str(v) catch "no text of the result");
}

/// What core 0 did for a frame. Each time is in microseconds.
const Made = struct {
    n: u64 = 0,
    at_ms: u32 = 0,
    /// From the start of the last frame of core 0 to the start of this one.
    gap: u32 = 0,
    /// The wait for the render thread; core 0 helped to draw in it.
    wait: u32 = 0,
    script: u32 = 0,
    /// The events, the style, the layout, and the paint (`stats.zig`).
    stage: [4]u32 = @splat(0),
    heap_kb: u32 = 0,
    tcl_kb: u32 = 0,
    gcs: u32 = 0,
    gc_us: u32 = 0,
};
/// What the render thread did for a frame.
const Shown = struct {
    n: u64 = 0,
    /// The time from the end of the last draw to the start of this one.
    idle: u32 = 0,
    draw: u32 = 0,
    copy: u32 = 0,
    pixels: u32 = 0,
    areas: u32 = 0,
    quads: u32 = 0,
    gpu_us: u32 = 0,
    /// The draws of the frame: more than 1 when an animation moves it.
    draws: u32 = 0,
    /// The counters of core 1 in the draw, in thousands.
    kcycles: u32 = 0,
    kinstr: u32 = 0,
    l2_miss: u32 = 0,
};
/// The last 4,096 frames: more than a minute at 60 frames a second. Each
/// core writes its own ring. A row of the two has the number of its frame.
const rows_len = 4096;
var made: [rows_len]Made = @splat(.{});
var shown: [rows_len]Shown = @splat(.{});
var made_last: u64 = 0;
var made_start: i64 = 0;
var made_stage: [4]i64 = @splat(0);
var made_gcs: u64 = 0;
var made_gc_ns: u64 = 0;
/// The times since the last frame of core 0, over the steps with no frame.
var made_wait: i64 = 0;
var made_script: i64 = 0;

/// The totals of the render thread since the start.
var render_us: i64 = 0;
var copy_us: i64 = 0;
var fresh: u32 = 0;
var show_end: i64 = 0;

fn u(v: anytype) u32 {
    return std.math.cast(u32, v) orelse if (v < 0) 0 else std.math.maxInt(u32);
}

/// Notes the frame that core 0 gave to the render thread.
fn noteMade(t0: i64) void {
    const st = app.stats.stage_total;
    var m: Made = .{
        .n = app.render.serial,
        .at_ms = u(@divTrunc(t0, 1000)),
        .gap = u(t0 - made_start),
        .wait = u(made_wait),
        .script = u(made_script),
        .heap_kb = u(pi.heap.used / 1024),
        .tcl_kb = u(it.heap.bytes / 1024),
        .gcs = u(it.heap.collections - made_gcs),
        .gc_us = u((it.heap.stats.gc_ns - made_gc_ns) / 1000),
    };
    for (&m.stage, &made_stage, st[0..4]) |*out, *old, v| {
        out.* = u(v - old.*);
        old.* = v;
    }
    made[@intCast(m.n % rows_len)] = m;
    made_last = m.n;
    made_start = t0;
    made_gcs = it.heap.collections;
    made_gc_ns = it.heap.stats.gc_ns;
    made_wait = 0;
    made_script = 0;
}

/// The target of the window as the backend made it.
var window_target: ztk.render_thread.Target = undefined;

/// The draw of the render thread: the target of the window, then the copy
/// of the changed rows to the screen.
/// The period of the screen: 60 frames a second. A frame that comes
/// sooner waits, so the board draws no frame that the screen cannot show.
const frame_us: i64 = 16_667;
var last_shown: i64 = 0;
/// The longest gap between two shown frames since the chrome last read
/// it: what a viewer sees as a stutter.
var gap_max: i64 = 0;

fn drawAndShow(ctx: *anyopaque, frame: *const ztk.scene.Frame) anyerror!void {
    const early = last_shown + frame_us - now();
    if (early > 0) pi.smp.rest(early);
    const t0 = now();
    const c0 = pi.probe.counters();
    const gpu0 = ztk.gpu.frames;
    try window_target.draw(ctx, frame);
    const t1 = now();
    // The areas that changed go straight to a screen of the same layout.
    const same = fb.rotation == .r0 and fb.format == .xrgb8888 and fb.stride == fb.width * 4;
    // The dot stays on the screen through the copy (`dotRepair`).
    smokeLock();
    if (same) {
        _ = Headless.copyTo(ctx, fb.mem, fb.width, fb.height, &presented_seq);
    } else if (Headless.drawn(ctx, &presented_seq)) |d| {
        const im = d.image;
        if (im.width == fb.width and im.height == fb.height and d.rows[1] > d.rows[0]) _ = fb.presentRows(im, d.rows[0], d.rows[1]);
    }
    smokeRepair();
    smokeUnlock();
    const t2 = now();
    last_damage = Headless.lastDamage(ctx);
    const c1 = pi.probe.counters();
    render_us += t1 - t0;
    copy_us += t2 - t1;
    const s = &shown[@intCast(frame.serial % rows_len)];
    if (s.n != frame.serial) {
        s.* = .{ .n = frame.serial, .idle = u(t0 - show_end) };
        fresh += 1;
        if (last_shown != 0) gap_max = @max(gap_max, t2 - last_shown);
        last_shown = t2;
    }
    s.draw += u(t1 - t0);
    s.copy += u(t2 - t1);
    s.draws += 1;
    s.pixels +|= u(head.last_draw.pixels);
    s.areas = head.last_draw.areas;
    s.quads = head.last_draw.quads;
    if (ztk.gpu.frames != gpu0) s.gpu_us += u(pi.v3d.last_us);
    s.kcycles += u((c1[0] -% c0[0]) / 1000);
    s.kinstr += u(((c1[1] -% c0[1]) & 0xffff_ffff) / 1000);
    s.l2_miss += u((c1[4] -% c0[4]) & 0xffff_ffff);
    show_end = t2;
}

/// The changed areas of the last frame, for `tclos::damage`.
var last_damage: ztk.renderer.Damage = .{};

/// `tclos::damage`: the changed areas of the last frame, a list of x0 y0
/// x1 y1 for each.
fn cmdDamage(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::damage");
    const d = last_damage;
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    for (d.items(), 0..) |r, k| out.writer.print("{s}{{{d} {d} {d} {d}}}", .{ if (k == 0) "" else " ", r[0], r[1], r[2], r[3] }) catch return error.OutOfMemory;
    return .{ .str = out.written() };
}

/// `tclos::frames ?since?`: the frames with a number above SINCE that the
/// rings still have and that the screen showed: a line of names, then a
/// line of numbers for each.
fn cmdFrames(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::frames ?since?");
    const since: u64 = if (argv.len == 2) @intFromFloat(std.math.clamp(try i.real(argv[1]), 0, 1e15)) else 0;
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    const w = &out.writer;
    w.writeAll("n at_ms gap wait script ev style layout paint idle draw copy pixels areas quads draws gpu_us kcycles kinstr l2_miss heap_kb tcl_kb gcs gc_us") catch return error.OutOfMemory;
    var n = @max(since + 1, made_last -| (rows_len - 8));
    while (n <= made_last) : (n += 1) {
        const m = made[@intCast(n % rows_len)];
        const s = shown[@intCast(n % rows_len)];
        if (m.n != n or s.n != n) continue;
        w.print("\n{d} {d} {d} {d} {d} {d} {d} {d} {d}", .{ n, m.at_ms, m.gap, m.wait, m.script, m.stage[0], m.stage[1], m.stage[2], m.stage[3] }) catch return error.OutOfMemory;
        w.print(" {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d}", .{ s.idle, s.draw, s.copy, s.pixels, s.areas, s.quads, s.draws, s.gpu_us, s.kcycles, s.kinstr, s.l2_miss }) catch return error.OutOfMemory;
        w.print(" {d} {d} {d} {d}", .{ m.heap_kb, m.tcl_kb, m.gcs, m.gc_us }) catch return error.OutOfMemory;
    }
    return .{ .str = out.written() };
}

/// `tclos::profile ?since? ?core?`: the count of the samples of core 0, 1,
/// or 2, then for each code address of the samples after SINCE a line "PC LR COUNT" in hex, hex,
/// and decimal. The host finds the names in kernel8.elf.
fn cmdProfile(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 4) return i.wrongArgs("tclos::profile ?since? ?core? ?until?");
    const core: u32 = if (argv.len == 3) @intFromFloat(std.math.clamp(try i.real(argv[2]), 0, pi.probe.cores - 1)) else 0;
    const now_n = pi.probe.samples(core);
    const last: u64 = if (argv.len == 4) @min(now_n, @as(u64, @intFromFloat(std.math.clamp(try i.real(argv[3]), 0, 1e15)))) else now_n;
    const asked: u64 = if (argv.len >= 2) @intFromFloat(std.math.clamp(try i.real(argv[1]), 0, 1e15)) else 0;
    const from = @max(asked, now_n -| (pi.probe.ring_len - 1));
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    const w = &out.writer;
    w.print("{d}", .{last}) catch return error.OutOfMemory;
    if (from >= last) return .{ .str = out.written() };
    const list = try gpa.alloc(pi.probe.Sample, @intCast(last - from));
    defer gpa.free(list);
    for (list, 0..) |*s, k| s.* = pi.probe.sample(core, from + k);
    std.mem.sortUnstable(pi.probe.Sample, list, {}, struct {
        fn less(_: void, a: pi.probe.Sample, b: pi.probe.Sample) bool {
            return if (a.pc != b.pc) a.pc < b.pc else a.lr < b.lr;
        }
    }.less);
    var k: usize = 0;
    while (k < list.len) {
        var e = k + 1;
        while (e < list.len and list[e].pc == list[k].pc and list[e].lr == list[k].lr) e += 1;
        w.print("\n{x} {x} {d}", .{ list[k].pc, list[k].lr, e - k }) catch return error.OutOfMemory;
        k = e;
    }
    return .{ .str = out.written() };
}

/// `tclos::counters`: a dict of the counts of the CPU since the start:
/// cycles, then the events of `probe.events`.
fn cmdCounters(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::counters");
    const c = pi.probe.counters();
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    out.writer.print("cycles {d}", .{c[0]}) catch return error.OutOfMemory;
    for (pi.probe.events, c[1..]) |e, v| out.writer.print(" {s} {d}", .{ e.name, v }) catch return error.OutOfMemory;
    return .{ .str = out.written() };
}

fn now() i64 {
    return pi.timer.monoNow(null);
}

/// The delays from a report of the panel to its event in the app, in
/// microseconds: the last 256, for `tclos::touch`.
var touch_delays: [256]u32 = @splat(0);
var touch_n: u32 = 0;

fn noteTouchDelay(us: i64) void {
    touch_delays[touch_n % touch_delays.len] = @intCast(std.math.clamp(us, 0, std.math.maxInt(u32)));
    touch_n +%= 1;
}

/// `tclos::touch`: the count of reports, and the median, the 99th
/// percentile, and the most of their delays to the app, in microseconds.
/// `tclos::hvs read OFF ?N?` and `tclos::hvs write OFF VALUE`: the
/// registers and the display list memory of the HVS, the block that
/// builds the picture of the screen from its planes, at offset 0x400000
/// of the peripherals. Only the window of the HVS (0x0 to 0x8000), and
/// 32-bit words. It is a tool to learn the HVS on the board: no driver
/// that we may read documents it.
fn cmdHvs(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 3 or argv.len > 4) return i.wrongArgs("tclos::hvs read OFF ?N? | write OFF VALUE");
    const sub = try i.str(argv[1]);
    const off: u32 = @intFromFloat(std.math.clamp(try i.real(argv[2]), 0, 0x8000));
    if (off % 4 != 0 or off >= 0x8000) return i.fail("bad offset: a word of 0x0 to 0x7ffc", .{});
    // `tclos::hvs pv ...`: the window of pixel valve 2 (0x807000), which
    // drives the HDMI, for its registers (0x0 to 0x100).
    const pv = std.mem.eql(u8, try i.str(argv[0]), "tclos::pv");
    const base: usize = pi.board.peri_base + @as(usize, if (pv) 0x80_7000 else 0x40_0000);
    if (pv and off >= 0x100) return i.fail("bad offset: a word of 0x0 to 0xfc", .{});
    if (std.mem.eql(u8, sub, "write")) {
        if (argv.len != 4) return i.wrongArgs("tclos::hvs write OFF VALUE");
        const v: u32 = @intFromFloat(std.math.clamp(try i.real(argv[3]), 0, 0xffff_ffff));
        @as(*volatile u32, @ptrFromInt(base + off)).* = v;
        return .{ .str = "" };
    }
    if (!std.mem.eql(u8, sub, "read")) return i.fail("bad subcommand \"{s}\": must be read or write", .{sub});
    const n: u32 = if (argv.len == 4) @intFromFloat(std.math.clamp(try i.real(argv[3]), 1, 512)) else 1;
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    var k: u32 = 0;
    while (k < n and off + k * 4 < 0x8000) : (k += 1) {
        const v = @as(*volatile u32, @ptrFromInt(base + off + k * 4)).*;
        out.writer.print("{s}{x:0>8}", .{ if (k == 0) "" else " ", v }) catch return error.OutOfMemory;
    }
    return .{ .str = out.written() };
}

fn cmdTouch(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::touch");
    const k = @min(touch_n, touch_delays.len);
    var d: [256]u32 = undefined;
    @memcpy(d[0..k], touch_delays[0..k]);
    std.mem.sort(u32, d[0..k], {}, std.sort.asc(u32));
    const at = struct {
        fn f(xs: []const u32, q: usize) u32 {
            if (xs.len == 0) return 0;
            return xs[@min(xs.len - 1, xs.len * q / 100)];
        }
    }.f;
    return .{ .str = try std.fmt.allocPrint(i.alloc(), "n {d} med {d} p99 {d} max {d} drops {d}", .{ touch_n, at(d[0..k], 50), at(d[0..k], 99), if (k == 0) 0 else d[k - 1], touch_drops }) };
}

/// The state of the touch panel on the USB port, for `pollInput`.
var touch_down = false;

/// One report of the touch panel: the tip bit (a finger on the glass),
/// and X and Y from 0 to 4095. This is the layout of the report
/// descriptor of the panel of the board (Digitizer, Touch Screen: tip
/// and in-range bits, 14 bits of padding, X and Y of 16 bits).
const TouchReport = struct { tip: bool, x: u16, y: u16 };

fn parseTouch(r: []const u8) ?TouchReport {
    if (r.len < 6) return null;
    return .{ .tip = r[0] & 1 != 0, .x = @as(u16, r[2]) | @as(u16, r[3]) << 8, .y = @as(u16, r[4]) | @as(u16, r[5]) << 8 };
}

/// The touch smoke in the frame buffer: a puff of the smoke of Bit (the
/// presence of the Workshop) under the finger, and a trail of puffs that
/// fade behind it in 0.7 s. It lives in a box of at most `box_max` pixels a side:
/// the box keeps the pixels of the app under it (`under`) and the pixels
/// that the smoke wrote (`drawn`). A new box goes on the screen in one
/// pass, and the old box gets its pixels back where the new box does not
/// cover it, so no moment of the screen shows no smoke. After the copy of
/// a frame, a pixel of the box that the copy wrote over is a new pixel of
/// the app (`smokeRepair`). A lock keeps the copy (`drawAndShow`) and an
/// update (`pollInput`, `smokeTick`) apart.
const puff_side = 32;
const puff_n = puff_side * puff_side;
const puff_frames = 6;
const trail_max = 14;
const trail_life_us: i64 = 700_000;
const trail_gap = 10; // pixels of the frame buffer between two puffs
const box_max = 256;
const Puff = struct { x: i32, y: i32, frame: u8, born: i64 };

/// The burst of a press: a vortex ring of smoke (`ringOver`) that grows
/// to `ring_r` pixels, slows as it grows, and fades in `ring_life_us`.
const ring_r: f32 = 110;
const ring_life_us: i64 = 900_000;
/// The rings on the screen: each tap starts one, so quick taps send a
/// wave of rings out. The oldest goes when a new one has no room.
const rings_max = 4;
const Ring = struct { x: i32, y: i32, born: i64 };
var rings: [rings_max]Ring = undefined;
var rings_len: usize = 0;

/// The pixel of a ring over C: a vortex ring of smoke, as a ring of air
/// that a diver blows. The band grows from the press, thins as it grows,
/// and fades. Light bands run across its thickness, so it rolls; its edge
/// wobbles with the angle, so it is smoke and not a circle.
fn ringOver(r0: Ring, x: u32, y: u32, c: u32, t: i64) u32 {
    const age = t - r0.born;
    if (age >= ring_life_us or age < 0) return c;
    const q = @as(f32, @floatFromInt(age)) / @as(f32, @floatFromInt(ring_life_us));
    const grow = 1 - (1 - q) * (1 - q);
    const big = 10 + (ring_r - 14) * grow;
    const thick = 13 - 6 * grow;
    const dx = @as(f32, @floatFromInt(@as(i64, x) - r0.x)) + 0.5;
    const dy = @as(f32, @floatFromInt(@as(i64, y) - r0.y)) + 0.5;
    const d = @sqrt(dx * dx + dy * dy);
    if (@abs(d - big) > thick + 3) return c;
    const th = std.math.atan2(dy, dx);
    const wob = 1.6 * @sin(5 * th + q * 5) + 1.1 * @sin(7 * th - q * 3);
    const sd = (d - big - wob) / thick;
    if (@abs(sd) >= 1) return c;
    const body = (1 - sd * sd) * (1 - sd * sd);
    // The roll: bands that run from the outer edge over to the inner.
    const roll = 0.62 + 0.38 * @cos(sd * 3.4 - @as(f32, @floatFromInt(age)) * 0.000022 + 0.5 * @sin(3 * th));
    const fade = std.math.pow(f32, 1 - q, 1.3);
    const a = std.math.clamp(body * fade * (0.55 + 0.45 * roll), 0, 1);
    // Pale where it rolls toward the light, amber in the shade.
    const k = 1 - roll;
    const r: u32 = 255;
    const g: u32 = @intFromFloat(@round(236 + (0x9a - 236.0) * k));
    const bl: u32 = @intFromFloat(@round(214 + (0x5a - 214.0) * k));
    return blend(r << 16 | g << 8 | bl, @intFromFloat(@round(a * 255)), c);
}

var puff_imgs: [puff_frames][puff_n]u32 = undefined;
var puff_ok = false;
var head_puff: ?Puff = null;
var trail: [trail_max]Puff = undefined;
var trail_len: usize = 0;
var smoke_moves: u32 = 0;
/// The time of the touch that the head puff follows.
var touch_began: i64 = 0;
var smoke_lock = std.atomic.Value(bool).init(false);
var screen_h: u32 = 0;

const Box = struct { x: u32 = 0, y: u32 = 0, w: u32 = 0, h: u32 = 0 };
var box: Box = .{};
var box_under: [2][box_max * box_max]u32 = undefined;
var box_drawn: [box_max * box_max]u32 = undefined;
var box_cur: u1 = 0;

fn smokeLock() void {
    while (smoke_lock.swap(true, .acquire)) std.atomic.spinLoopHint();
}

fn smokeUnlock() void {
    smoke_lock.store(false, .release);
}

fn fbPx(x: u32, y: u32) *u32 {
    const row: [*]u32 = @ptrCast(@alignCast(chrome_rows.mem.ptr + @as(usize, y) * chrome_rows.pitch));
    return &row[x];
}

fn blend(c: u32, a: u32, under: u32) u32 {
    if (a == 0) return under;
    var o: u32 = 0;
    inline for (.{ 0, 8, 16 }) |sh| {
        const f = (c >> sh) & 0xff;
        const b = (under >> sh) & 0xff;
        o |= ((f * a + b * (255 - a) + 127) / 255) << sh;
    }
    return o;
}

fn smokeReady() bool {
    if (!(if (pi_fb.buffer) |b| b.xrgb else false) or chrome_rows.width < box_max or screen_h < box_max) return false;
    if (!puff_ok) {
        for (&puff_imgs, 0..) |*img, f| smokeFrame(@intCast(f), img);
        puff_ok = true;
    }
    return true;
}

/// One frame of a puff: the smoke of Bit (examples/workshop/lib/face.tcl)
/// in small. Five soft motes, each dense in its middle and clear at its
/// edge, sit around the center; each frame turns them a step, so the puff
/// swirls as the finger moves. The middle is pale and the edge has the
/// amber of Bit (#ff9a5a).
fn smokeFrame(f: u32, out: *[puff_n]u32) void {
    const h: f32 = puff_side / 2;
    const turn = @as(f32, @floatFromInt(f)) * (std.math.tau / @as(f32, puff_frames)) / 5;
    var motes: [5][3]f32 = undefined;
    for (&motes, 0..) |*m, i| {
        const fi: f32 = @floatFromInt(i);
        const ang = turn * (1 + 0.3 * fi) + fi * 2.4;
        const off = if (i == 0) 0 else h * (0.22 + 0.06 * @as(f32, @floatFromInt(i % 3)));
        m.* = .{ h + off * @cos(ang), h + off * @sin(ang), h * @as(f32, if (i == 0) 0.62 else 0.42) };
    }
    for (0..puff_side) |y| for (0..puff_side) |x| {
        const px = @as(f32, @floatFromInt(x)) + 0.5;
        const py = @as(f32, @floatFromInt(y)) + 0.5;
        var clear: f32 = 1;
        for (motes) |m| {
            const d = @sqrt((px - m[0]) * (px - m[0]) + (py - m[1]) * (py - m[1])) / m[2];
            if (d < 1) clear *= 1 - 0.7 * (1 - d) * (1 - d);
        }
        const t = std.math.clamp(@sqrt((px - h) * (px - h) + (py - h) * (py - h)) / h, 0, 1);
        const mix = struct {
            fn c(pale: f32, amber: f32, k: f32) u32 {
                return @intFromFloat(@round(pale + (amber - pale) * k));
            }
        }.c;
        const al: u32 = @intFromFloat(@round(std.math.clamp(1 - clear, 0, 1) * 255));
        out[y * puff_side + x] = al << 24 | mix(255, 0xff, t) << 16 | mix(236, 0x9a, t) << 8 | mix(214, 0x5a, t);
    };
}

/// The opacity of a trail puff of AGE, out of 255: 0.7 at birth, then a
/// fall to 0 at `trail_life_us`.
fn trailAlpha(age: i64) u32 {
    if (age >= trail_life_us) return 0;
    const k = 1 - @as(f32, @floatFromInt(@max(age, 0))) / @as(f32, @floatFromInt(trail_life_us));
    return @intFromFloat(@round(178 * k * k));
}

/// The pixel of the smoke over BASE at the point (X, Y) of the screen:
/// the trail from the oldest puff, then the head puff.
fn smokeAt(x: u32, y: u32, base: u32, t: i64) u32 {
    var c = base;
    for (rings[0..rings_len]) |r0| c = ringOver(r0, x, y, c, t);
    for (trail[0..trail_len]) |p| c = puffOver(p, trailAlpha(t - p.born), x, y, c);
    if (head_puff) |p| c = puffOver(p, 255, x, y, c);
    return c;
}

fn puffOver(p: Puff, fade: u32, x: u32, y: u32, c: u32) u32 {
    const lx = @as(i64, x) - p.x;
    const ly = @as(i64, y) - p.y;
    if (lx < 0 or ly < 0 or lx >= puff_side or ly >= puff_side or fade == 0) return c;
    const px = puff_imgs[p.frame][@intCast(ly * puff_side + lx)];
    return blend(px, (px >> 24) * fade / 255, c);
}

/// The box that holds the rings, the head, and the trail, clipped to the
/// screen. It is at most `box_max` a side: the rings come first, from
/// the newest; then the head; then the trail puffs, from the newest. A
/// thing that does not fit is dropped.
fn smokeBox() Box {
    const t = now();
    // The rings that still fade, kept in order.
    var live: usize = 0;
    for (rings[0..rings_len]) |r0| {
        if (t - r0.born < ring_life_us) {
            rings[live] = r0;
            live += 1;
        }
    }
    rings_len = live;
    var b: [4]i32 = .{ std.math.maxInt(i32), std.math.maxInt(i32), std.math.minInt(i32), std.math.minInt(i32) };
    const Fit = struct {
        fn grow(bb: *[4]i32, x0: i32, y0: i32, x1: i32, y1: i32) bool {
            const n: [4]i32 = .{ @min(bb[0], x0), @min(bb[1], y0), @max(bb[2], x1), @max(bb[3], y1) };
            if (n[2] - n[0] > box_max or n[3] - n[1] > box_max) return false;
            bb.* = n;
            return true;
        }
    };
    const e: i32 = @intFromFloat(ring_r + puff_side / 2 + 1);
    var kept_rings: [rings_max]Ring = undefined;
    var nk: usize = 0;
    var i = rings_len;
    while (i > 0) {
        i -= 1;
        const r0 = rings[i];
        if (!Fit.grow(&b, r0.x - e, r0.y - e, r0.x + e, r0.y + e)) break;
        kept_rings[nk] = r0;
        nk += 1;
    }
    for (0..nk) |k| rings[k] = kept_rings[nk - 1 - k];
    rings_len = nk;
    if (head_puff) |h| {
        if (!Fit.grow(&b, h.x, h.y, h.x + puff_side, h.y + puff_side)) head_puff = null;
    }
    var kept: [trail_max]Puff = undefined;
    var keep: usize = 0;
    i = trail_len;
    while (i > 0) {
        i -= 1;
        const p = trail[i];
        if (!Fit.grow(&b, p.x, p.y, p.x + puff_side, p.y + puff_side)) break;
        kept[keep] = p;
        keep += 1;
    }
    for (0..keep) |k| trail[k] = kept[keep - 1 - k];
    trail_len = keep;
    if (b[2] < b[0]) return .{};
    return clipBox(b[0], b[1], b[2], b[3]);
}

fn clipBox(x0: i32, y0: i32, x1: i32, y1: i32) Box {
    const sw: i32 = @intCast(chrome_rows.width);
    const sh: i32 = @intCast(screen_h);
    const cx0 = std.math.clamp(x0, 0, sw);
    const cy0 = std.math.clamp(y0, 0, sh);
    const cx1 = std.math.clamp(x1, 0, sw);
    const cy1 = std.math.clamp(y1, 0, sh);
    return .{ .x = @intCast(cx0), .y = @intCast(cy0), .w = @intCast(cx1 - cx0), .h = @intCast(cy1 - cy0) };
}

fn inBox(b: Box, x: u32, y: u32) bool {
    return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h;
}

/// Writes the smoke of the current puffs to the screen: the new box first,
/// then the pixels of the app back on the rest of the old box.
fn smokeShow() void {
    const t = now();
    const old = box;
    const old_under = &box_under[box_cur];
    const nb = smokeBox();
    const new_under = &box_under[box_cur ^ 1];
    for (0..nb.h) |j| for (0..nb.w) |i| {
        const x = nb.x + @as(u32, @intCast(i));
        const y = nb.y + @as(u32, @intCast(j));
        const p = fbPx(x, y);
        const base = if (inBox(old, x, y)) old_under[(y - old.y) * old.w + (x - old.x)] else p.*;
        const k = j * nb.w + i;
        new_under[k] = base;
        box_drawn[k] = smokeAt(x, y, base, t);
        p.* = box_drawn[k];
    };
    for (0..old.h) |j| for (0..old.w) |i| {
        const x = old.x + @as(u32, @intCast(i));
        const y = old.y + @as(u32, @intCast(j));
        if (inBox(nb, x, y)) continue;
        fbPx(x, y).* = old_under[j * old.w + i];
    };
    box = nb;
    box_cur ^= 1;
}

/// After the copy of a frame: a pixel of the box that the copy wrote over
/// is a new pixel of the app. Keep it as the pixel under the smoke, and
/// draw the smoke over it again.
fn smokeRepair() void {
    const t = now();
    const under = &box_under[box_cur];
    for (0..box.h) |j| for (0..box.w) |i| {
        const k = j * box.w + i;
        const x = box.x + @as(u32, @intCast(i));
        const y = box.y + @as(u32, @intCast(j));
        const p = fbPx(x, y);
        if (p.* != box_drawn[k]) {
            under[k] = p.*;
            box_drawn[k] = smokeAt(x, y, p.*, t);
            p.* = box_drawn[k];
        }
    };
}

/// Moves the head puff to WANT, a point of the frame buffer, or lifts it.
/// A move of `trail_gap` pixels or more leaves a trail puff at the old
/// place.
fn smokeMove(want: ?[2]u32) void {
    smokeLock();
    defer smokeUnlock();
    if (!smokeReady()) return;
    const t = now();
    if (want) |w| {
        smoke_moves +%= 1;
        const np: Puff = .{ .x = @as(i32, @intCast(w[0])) - puff_side / 2, .y = @as(i32, @intCast(w[1])) - puff_side / 2, .frame = @intCast((smoke_moves / 2) % puff_frames), .born = t };
        // The distance from the last trail puff, not from the last
        // report: reports come each 2 ms, so one step is a few pixels.
        if (head_puff) |h| {
            const last = if (trail_len > 0 and trail[trail_len - 1].born >= touch_began) trail[trail_len - 1] else h;
            const dx = np.x - last.x;
            const dy = np.y - last.y;
            if (dx * dx + dy * dy >= trail_gap * trail_gap) pushTrail(.{ .x = h.x, .y = h.y, .frame = h.frame, .born = t });
        } else {
            touch_began = t;
            if (rings_len == rings_max) {
                std.mem.copyForwards(Ring, rings[0 .. rings_max - 1], rings[1..rings_max]);
                rings_len -= 1;
            }
            rings[rings_len] = .{ .x = @intCast(w[0]), .y = @intCast(w[1]), .born = t };
            rings_len += 1;
        }
        head_puff = np;
    } else if (head_puff) |h| {
        // The lift leaves the last puff to fade as the trail does.
        pushTrail(.{ .x = h.x, .y = h.y, .frame = h.frame, .born = t });
        head_puff = null;
    }
    smokeShow();
}

fn pushTrail(p: Puff) void {
    if (trail_len == trail_max) {
        std.mem.copyForwards(Puff, trail[0 .. trail_max - 1], trail[1..trail_max]);
        trail_len -= 1;
    }
    trail[trail_len] = p;
    trail_len += 1;
}

/// The fade of the trail: core 0 calls it at each step. It drops the
/// puffs that faded out, and draws the rest each 16 ms while a trail is
/// on the screen.
var smoke_tick_at: i64 = 0;
fn smokeTick() void {
    if (trail_len == 0 and rings_len == 0) return;
    const t = now();
    if (t - smoke_tick_at < 16_000) return;
    smoke_tick_at = t;
    smokeLock();
    defer smokeUnlock();
    var k: usize = 0;
    for (trail[0..trail_len]) |p| {
        if (t - p.born < trail_life_us) {
            trail[k] = p;
            k += 1;
        }
    }
    trail_len = k;
    smokeShow();
}

/// The hardware cursor under the finger: on by default, and
/// `tclos::cursor on|off` turns it on or off.
var cursor_on = true;

fn cmdCursor(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("tclos::cursor on|off|status");
    const a = try i.str(argv[1]);
    if (std.mem.startsWith(u8, a, "flags")) {
        pi.cursor.flags = if (std.mem.endsWith(u8, a, "0")) 0 else 1;
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, a, "dot")) {
        _ = pi.cursor.setDot(40, 0xff7a45);
        _ = pi.cursor.show(true, 400, 240);
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, a, "drag")) {
        // A test of the touch smoke with no touch: a drag across the
        // screen with a report each 2 ms, then a lift and the fade.
        var k: u32 = 0;
        while (k < 300) : (k += 1) {
            smokeMove(.{ 200 + k * 4, 200 + k });
            smokeTick();
            const t0 = now();
            while (now() - t0 < 2000) {}
        }
        smokeMove(null);
        const t0 = now();
        while (now() - t0 < trail_life_us + 100_000) smokeTick();
        return .{ .str = try std.fmt.allocPrint(i.alloc(), "trail {d} box {d}x{d}", .{ trail_len, box.w, box.h }) };
    }
    if (std.mem.eql(u8, a, "status")) {
        const f = pi.cursor.info_answer;
        const g = pi.cursor.state_answer;
        return .{ .str = try std.fmt.allocPrint(i.alloc(), "info {d} {x} {x} {d} state {d} {x} {x} {d}", .{ f[0], f[1], f[2], f[3], g[0], g[1], g[2], g[3] }) };
    }
    if (std.mem.eql(u8, a, "on")) cursor_on = true else if (std.mem.eql(u8, a, "off")) {
        cursor_on = false;
        smokeMove(null);
    } else return i.fail("bad state \"{s}\": must be on or off", .{a});
    return .{ .str = "" };
}

/// Reads the USB port and gives each new report of the touch panel to
/// the first window as a touch: began when the tip goes down, moved
/// while it stays down, and ended when it goes up.
/// A lift of the finger waits `lift_hold_us`: the panel sends a short
/// "up" report now and then in the middle of a drag, and a touch that
/// comes back within the hold goes on as the same drag.
const lift_hold_us: i64 = 40_000;
var lift_at: ?struct { t: i64, x: f32, y: f32 } = null;
var touch_drops: u32 = 0;

/// The entropy of `ztcl::crypto random`: the RNG of the Pi, which any
/// core can call (`rng.fill` holds a lock).
fn randomFill(_: ?*anyopaque, buf: []u8) bool {
    pi.rng.fill(buf);
    return true;
}

fn pollInput() void {
    if (!pi.usb.isReportDevice()) return;
    if (lift_at) |l| if (now() - l.t >= lift_hold_us) {
        lift_at = null;
        if (head.windows.items.len > 0) head.touch(head.windows.items[0].win, 0, .ended, l.x, l.y);
        touch_down = false;
        smokeMove(null);
    };
    // The Wi-Fi core polls the port (`usb.pollReports`); this core takes
    // the newest report only.
    var buf: [64]u8 = undefined;
    const n = pi.usb.takeReport(&buf);
    if (n == 0) return;
    noteTouchDelay(now() - @atomicLoad(i64, &pi.usb.pub_us, .monotonic));
    const r = parseTouch(buf[0..n]) orelse return;
    if (head.windows.items.len == 0) return;
    const w = head.windows.items[0].win;
    // The panel covers the whole screen; the app has the rows above the
    // status bar, at the scale of its view (see `run`).
    const sw: f32 = @floatFromInt(fb.width);
    const sx = @as(f32, @floatFromInt(@min(r.x, 4095))) * sw / 4096.0;
    const sy = @as(f32, @floatFromInt(@min(r.y, 4095))) * @as(f32, @floatFromInt(fb.height)) / 4096.0;
    const vw = build_options.pi_view_width;
    const k: f32 = if (vw != 0) sw / @as(f32, @floatFromInt(vw)) else 1;
    const app_h: f32 = @floatFromInt(chrome_rows.y0);
    const x = sx / k;
    const y = @min(sy, app_h - 1) / k;
    // The dot follows the finger at once, before the app draws its next
    // frame. The firmware cursor (`pi.cursor`) takes the calls but this
    // display shows nothing of it (measured on the board), so the dot
    // goes into the frame buffer here.
    if (r.tip) {
        if (lift_at != null) {
            lift_at = null;
            touch_drops +%= 1;
        }
        if (cursor_on) smokeMove(.{ @intFromFloat(sx), @intFromFloat(sy) });
        head.touch(w, 0, if (touch_down) .moved else .began, x, y);
        touch_down = true;
    } else if (touch_down and lift_at == null) {
        lift_at = .{ .t = now(), .x = x, .y = y };
    }
}

test "the report of the touch panel" {
    const r = parseTouch(&.{ 0x03, 0x00, 0xdc, 0x06, 0xa4, 0x0a }).?;
    try std.testing.expect(r.tip);
    try std.testing.expectEqual(@as(u16, 0x06dc), r.x);
    try std.testing.expectEqual(@as(u16, 0x0aa4), r.y);
    try std.testing.expect(!parseTouch(&.{ 0x02, 0x00, 0x3e, 0x06, 0x0c, 0x0e }).?.tip);
    try std.testing.expect(parseTouch(&.{ 0x03, 0x00 }) == null);
}

/// Runs the events and the timers that are due, and writes the changed
/// rows of the window into the framebuffer.
fn step() void {
    pi.watchdog.beat();
    pollInput();
    smokeTick();
    const t = now();
    app.render.waitRoom();
    const t0 = now();
    made_wait += t0 - t;
    head.now_us = t0;
    _ = app.doOneEvent(false) catch {};
    const t1 = now();
    const s0 = pi.probe.samples(0);
    app.flush() catch {};
    const t2 = now();
    if (t2 - t1 > stall_us) noteStall(t1, t2, s0, pi.probe.samples(0));
    made_script += t1 - t0;
    script_us += t1 - t0;
    paint_us += t2 - t1;
    wait_us += t0 - t;
    if (app.render.serial != made_last) noteMade(t0);
}

/// A paint of a frame longer than this is a stall: `tclos::stalls` keeps
/// it, with the range of the samples of core 0 that it took.
const stall_us = 20_000;
const Stall = struct { serial: u64, at_ms: u64, paint_us: u64, s0: u64, s1: u64 };
var stalls: [256]Stall = undefined;
var stall_n: u64 = 0;

fn noteStall(t1: i64, t2: i64, s0: u64, s1: u64) void {
    stalls[@intCast(stall_n % stalls.len)] = .{ .serial = app.render.serial, .at_ms = u(@divTrunc(t1, 1000)), .paint_us = u(t2 - t1), .s0 = s0, .s1 = s1 };
    stall_n += 1;
}

/// `tclos::stalls ?since?`: the stalls with a number at or above SINCE, a
/// line for each: number, frame, time in ms, paint in us, and the first
/// and the end sample of core 0 (`tclos::profile FIRST 0 END`). The
/// first line is the count of all stalls.
fn cmdStalls(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::stalls ?since?");
    const asked: u64 = if (argv.len == 2) @intFromFloat(std.math.clamp(try i.real(argv[1]), 0, 1e15)) else 0;
    const from = @max(asked, stall_n -| stalls.len);
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    const w = &out.writer;
    w.print("{d}", .{stall_n}) catch return error.OutOfMemory;
    var k = from;
    while (k < stall_n) : (k += 1) {
        const st = stalls[@intCast(k % stalls.len)];
        w.print("\n{d} {d} {d} {d} {d} {d}", .{ k, st.serial, st.at_ms, st.paint_us, st.s0, st.s1 }) catch return error.OutOfMemory;
    }
    return .{ .str = out.written() };
}

/// Set by `tclos::keep`: the next kernel from the host goes to the card.
var keep_next = false;

/// `tclos::keep ?0|1?`: with 1 (the default), the next kernel that the
/// host sends goes to NEXT.IMG of the card, and the board boots it from
/// the card, with the image of the card as the fallback (`abboot.zig`).
fn cmdKeep(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::keep ?0|1?");
    keep_next = if (argv.len == 2) (try i.real(argv[1])) != 0 else true;
    return .{ .str = if (keep_next) "1" else "0" };
}

/// `tclos::store status|names ?PREFIX?|get NAME|put NAME DATA|delete NAME`:
/// the store of TclOS on the card. Only the shell and the Workshop have
/// it: a program reaches its own files through `open` (ztcl#2530).
fn cmdStore(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const usage = "tclos::store status|names ?PREFIX?|get NAME|put NAME DATA|delete NAME";
    if (argv.len < 2) return i.wrongArgs(usage);
    const sub = try i.str(argv[1]);
    if (std.mem.eql(u8, sub, "status") and argv.len == 2) return .{ .str = pi.osstore.status };
    const st = &(pi.osstore.main orelse return i.fail("the store is not open: {s}", .{pi.osstore.status}));
    if (std.mem.eql(u8, sub, "names") and argv.len <= 3) {
        const prefix = if (argv.len == 3) try i.str(argv[2]) else "";
        var list: std.ArrayList(ztcl.Value) = .empty;
        var it2 = st.names();
        while (it2.next()) |k| if (std.mem.startsWith(u8, k.*, prefix)) try list.append(i.alloc(), .{ .str = try i.alloc().dupe(u8, k.*) });
        return ztcl.value.newList(i.alloc(), list.items);
    }
    if (std.mem.eql(u8, sub, "get") and argv.len == 3) {
        const name = try i.str(argv[2]);
        const n = pi.osstore.size(name) orelse return i.fail("no file \"{s}\" in the store", .{name});
        const buf = try i.alloc().alloc(u8, n);
        _ = pi.osstore.read(name, buf) catch |e| return i.fail("the store: {s}", .{@errorName(e)});
        return .{ .str = buf };
    }
    if (std.mem.eql(u8, sub, "put") and argv.len == 4) {
        pi.osstore.put(try i.str(argv[2]), try i.str(argv[3])) catch |e| return i.fail("the store: {s}", .{@errorName(e)});
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, sub, "delete") and argv.len == 3) {
        pi.osstore.remove(try i.str(argv[2])) catch |e| return i.fail("the store: {s}", .{@errorName(e)});
        return .{ .str = "" };
    }
    return i.wrongArgs(usage);
}

/// `tclos::boot`: what the A/B boot did at the start.
/// `tclos::cpu isar0`: ID_AA64ISAR0_EL1 in hex, the instruction sets
/// of the core (Arm ARM, D19.2.61): bits 7:4 AES, 11:8 SHA1, 15:12 SHA2.
/// `tclos::usb init|status|poll|alias ?N?`: the USB host of the board
/// (`pi/usb.zig`). `poll` gives the key events since the last poll as a
/// list of {down usage mods ascii}. `alias` reads or sets the bus alias
/// of the DMA addresses, an open item of docs/dev/research/usb-dwc2.md.
/// The name of the network that the board joins, for `tclos::wifi status`.
var wifi_ssid: [pi.wifiset.max_ssid]u8 = undefined;
var wifi_ssid_len: usize = 0;
/// Where the network came from: "card" (`WIFI.TXT`), "build", or "none".
var wifi_from: []const u8 = "none";

/// Writes NET to `WIFI.TXT` of the card, and makes the file first when the
/// card has none. Run it with `pi.wifi.withCard`.
fn saveNet(net: ?pi.wifiset.Net) void {
    var text: [pi.wifiset.file_size]u8 = undefined;
    pi.wifiset.format(net, &text);
    const dev = pi.bootfile.sdDev();
    _ = pi.bootfile.create(dev, pi.wifiset.file_name, pi.wifiset.file_size) catch return;
    pi.bootfile.writeInPlace(dev, pi.wifiset.file_name, &text) catch {};
}

const SaveJob = struct {
    net: ?pi.wifiset.Net,
    fn run(ctx: ?*anyopaque) void {
        const job: *SaveJob = @ptrCast(@alignCast(ctx.?));
        saveNet(job.net);
    }
};

/// `tclos::wifi status|join SSID PASSWORD|forget`. Only the parent
/// interpreter of TclOS has it: a program never sees the password, and
/// no subcommand gives the password back. `join` and `forget` write the
/// card and start the board again, so the Wi-Fi core joins the new
/// network from its first step.
fn cmdWifi(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2) return i.wrongArgs("tclos::wifi status|scan|join SSID PASSWORD|forget");
    const sub = try i.str(argv[1]);
    if (std.mem.eql(u8, sub, "status")) {
        if (argv.len != 2) return i.wrongArgs("tclos::wifi status");
        const text = pi.wifi.statusText();
        const state: []const u8 = if (pi.wifi.link()) "up" else if (wifi_ssid_len == 0) "off" else if (std.mem.indexOf(u8, text, "fail") != null or std.mem.indexOf(u8, text, "no network") != null) "failed" else "joining";
        const ip = pi.wifi.net.ip;
        const items = [_]ztcl.Value{
            .{ .str = "state" }, .{ .str = state },
            .{ .str = "ssid" },  .{ .str = try i.alloc().dupe(u8, wifi_ssid[0..wifi_ssid_len]) },
            .{ .str = "ip" },    .{ .str = try std.fmt.allocPrint(i.alloc(), "{d}.{d}.{d}.{d}", .{ ip[0], ip[1], ip[2], ip[3] }) },
            .{ .str = "rssi" },  .{ .str = try std.fmt.allocPrint(i.alloc(), "{d}", .{pi.wifi.rssi}) },
            .{ .str = "from" },  .{ .str = wifi_from },
            .{ .str = "why" },   .{ .str = try i.alloc().dupe(u8, text) },
        };
        return ztcl.value.newList(i.alloc(), &items);
    }
    if (std.mem.eql(u8, sub, "scan")) {
        // The Wi-Fi core sends the escan and keeps the results; this core
        // waits at most 8 s for the end of the scan.
        if (argv.len != 2) return i.wrongArgs("tclos::wifi scan");
        if (!pi.wifi.scanStart() and !pi.wifi.scanRunning()) return i.fail("tclos::wifi scan: the chip does not take a scan now", .{});
        const t0 = pi.timer.monoNow(null);
        while (pi.wifi.scanRunning()) {
            if (pi.timer.monoNow(null) - t0 > 8_000_000) return i.fail("tclos::wifi scan: no end of the scan in 8 s", .{});
            std.atomic.spinLoopHint();
        }
        var found: [24]pi.wifi.Bss = undefined;
        const n = pi.wifi.scanResults(&found);
        var nets: std.ArrayList(ztcl.Value) = .empty;
        for (found[0..n]) |b| {
            const items = [_]ztcl.Value{
                .{ .str = "ssid" },     .{ .str = try i.alloc().dupe(u8, b.ssid_buf[0..b.ssid_len]) },
                .{ .str = "rssi" },     .{ .str = try std.fmt.allocPrint(i.alloc(), "{d}", .{b.rssi}) },
                .{ .str = "secure" },   .{ .str = if (b.security == .open) "0" else "1" },
                .{ .str = "security" }, .{ .str = @tagName(b.security) },
                .{ .str = "channel" },  .{ .str = try std.fmt.allocPrint(i.alloc(), "{d}", .{b.channel}) },
            };
            try nets.append(i.alloc(), try ztcl.value.newList(i.alloc(), &items));
        }
        return ztcl.value.newList(i.alloc(), nets.items);
    }
    if (std.mem.eql(u8, sub, "join") or std.mem.eql(u8, sub, "forget")) {
        const join = std.mem.eql(u8, sub, "join");
        if (join and argv.len != 4) return i.wrongArgs("tclos::wifi join SSID PASSWORD");
        if (!join and argv.len != 2) return i.wrongArgs("tclos::wifi forget");
        var job: SaveJob = .{ .net = null };
        if (join) {
            const s = try i.str(argv[2]);
            const p = try i.str(argv[3]);
            if (p.len != 0 and p.len < 8) return i.fail("a WPA2 password has 8 to 63 characters", .{});
            job.net = pi.wifiset.Net.init(s, p) orelse return i.fail("the name has 1 to 32 bytes, and the password at most 63", .{});
        }
        pi.wifi.withCard(SaveJob.run, &job);
        pi.watchdog.reset();
    }
    return i.fail("bad subcommand \"{s}\": must be status, scan, join, or forget", .{sub});
}

fn cmdUsb(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len < 2) return i.wrongArgs("tclos::usb init|status|poll|alias ?N?");
    const sub = try i.str(argv[1]);
    var buf: [128]u8 = undefined;
    if (std.mem.eql(u8, sub, "init")) {
        pi.usb.init() catch {};
        return .{ .str = try i.alloc().dupe(u8, pi.usb.status(&buf)) };
    }
    if (std.mem.eql(u8, sub, "status")) return .{ .str = try i.alloc().dupe(u8, pi.usb.status(&buf)) };
    if (std.mem.eql(u8, sub, "raw")) {
        var big: [700]u8 = undefined;
        _ = pi.usb.poll();
        return .{ .str = try i.alloc().dupe(u8, pi.usb.rawText(&big)) };
    }
    if (std.mem.eql(u8, sub, "desc")) {
        var big: [400]u8 = undefined;
        return .{ .str = try i.alloc().dupe(u8, pi.usb.descText(&big)) };
    }
    if (std.mem.eql(u8, sub, "alias")) {
        if (argv.len == 3) pi.usb.dma_alias = std.fmt.parseInt(usize, try i.str(argv[2]), 0) catch return i.fail("bad alias", .{});
        return .{ .str = try std.fmt.allocPrint(i.alloc(), "0x{x}", .{pi.usb.dma_alias}) };
    }
    if (std.mem.eql(u8, sub, "poll")) {
        var out: std.ArrayList(u8) = .empty;
        while (pi.usb.poll()) |e| {
            try out.print(i.alloc(), "{{{d} {d} {d} {d}}} ", .{ @intFromBool(e.down), e.usage, e.mods, e.ascii });
        }
        return .{ .str = out.items };
    }
    return i.fail("bad subcommand \"{s}\": must be init, status, poll, or alias", .{sub});
}

fn cmdCpu(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2 or !std.mem.eql(u8, try i.str(argv[1]), "isar0")) return i.wrongArgs("tclos::cpu isar0");
    const v = asm volatile ("mrs %[v], id_aa64isar0_el1"
        : [v] "=r" (-> u64),
    );
    return .{ .str = try std.fmt.allocPrint(i.alloc(), "{x:0>16}", .{v}) };
}

fn cmdBoot(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::boot");
    if (pi.abboot.last_keep.len == 0) return .{ .str = pi.abboot.note };
    return .{ .str = try std.fmt.allocPrint(i.alloc(), "{s}; the last keep: {s}", .{ pi.abboot.note, pi.abboot.last_keep }) };
}

fn waitStep(_: *ztk.App) ztcl.Error!bool {
    pollInput();
    step();
    pi.smp.rest(idle_us);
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

/// Mounts the app of the image and sources its scripts in the order of
/// its manifest. The app keeps the capabilities of the shell: the
/// `allow` line of the manifest gives it no more.
fn runApp() void {
    const m = ztk.appbin.mount(&it, gpa, app_zip) catch |e| {
        pi.printf("tclos: the app does not mount: {s}\n", .{@errorName(e)});
        return;
    };
    for (m.before) |path| sourceApp(path);
    sourceApp(m.main);
}

fn sourceApp(path: []const u8) void {
    const cmd = std.fmt.allocPrint(gpa, "source {{{s}}}", .{path}) catch return;
    defer gpa.free(cmd);
    app.runScript(cmd) catch {
        pi.printf("tclos: error in {s}: {s}\n", .{ path, it.str(it.result) catch "out of memory" });
    };
}

fn run() u32 {
    // The files of the card, in the first attach of the card, before the
    // Wi-Fi takes the SDIO host.
    pi.wifi.withCard(CardFiles.run, &card_files);
    pi.printf("tclos: card: {s}, app {s}\n", .{ if (card_files.read) "read" else "not read", if (card_files.app != null) "from the card" else "of the build" });
    // The A/B boot, also before the Wi-Fi: the fallback may start the
    // next kernel of the card here, and not return.
    pi.abboot.atStart();
    // The store of TclOS (`TCLOS.DAT`), also before the Wi-Fi: the first
    // boot makes the file.
    pi.osstore.openAtBoot(gpa);
    if (card_files.app) |z| app_zip = z;
    const f = pi.fb.open(build_options.pi_width, build_options.pi_height) orelse return fail("no framebuffer");
    // The firmware does not clear the buffer: black at once, so the screen
    // shows no white before the first frame.
    @memset(@as([*]volatile u8, @ptrFromInt(f.base))[0..f.size], 0);
    // The app gets the rows above the chrome of the OS (`chrome.zig`).
    const app_h = f.height - chrome.height;
    pi_fb.buffer = .{ .base = f.base, .size = @as(usize, f.pitch) * app_h, .width = f.width, .height = app_h, .pitch = f.pitch, .xrgb = f.format == .xrgb8888 };
    chrome_rows = .{ .mem = @as([*]u8, @ptrFromInt(f.base))[0..f.size], .pitch = f.pitch, .width = f.width, .y0 = app_h };
    screen_h = f.height;
    chrome.init(gpa);
    fb = fbdev.Fbdev.open(gpa, "pi", .r0, &pi_fb.host) catch |e| return fail(@errorName(e));
    it.init(gpa) catch return fail("no memory for the interpreter");
    // A collection at least each 64 MB: the board has little RAM.
    it.heap.max_threshold = 64 * 1024 * 1024;
    it.setTclVersion(ztcl.interp.TclVersion.host_default) catch return fail("no memory");
    it.output = .{ .ctx = null, .write = write };
    it.hosts.clock = pi.timer.clock;
    it.hosts.event = pi.timer.event;
    it.hosts.random = .{ .fill = &randomFill };
    it.allow(@backingInt(ztcl.interp.Capability.random) | @backingInt(ztcl.interp.Capability.clock) | @backingInt(ztcl.interp.Capability.event) | @backingInt(ztcl.interp.Capability.socket) | @backingInt(ztcl.interp.Capability.channels) |
        // `file` reaches only the files in memory and the zip of the app:
        // the board has no other file system.
        @backingInt(ztcl.interp.Capability.file)) catch return fail("no memory");
    // The network of the shell: HTTP and HTTPS to any IPv4 host. Each
    // program gets only the hosts of its manifest (ztcl#2530).
    it.hosts.net = .{ .allow = &shell_net };
    // Core 3 runs the driver of the Wi-Fi on its own, so the start of the
    // chip (seconds, with the firmware) does not hold the first frame. The
    // cores run before the app, which gives core 1 its render thread.
    pi.smp.own(3, wifiTask);
    const n = pi.smp.start();
    pi.probe.start(pi.probe.rate);
    if (n > 1) {
        ztk.cores.run = runOnCores;
        ztk.cores.now_us = monoUs;
        pi.v3d.parallel = runOnCores;
        ztk.cores.bands = n * 4;
        // The areas of a frame go to the cores as one job: more of them
        // cost little, and they draw fewer pixels.
        ztk.renderer.Damage.limit = 64;
    }
    head = Headless.init(gpa) catch return fail("no memory for the backend");
    head.now_us = now();
    // The clock of the board, read at each call: a script that waits
    // (`after 200`) inside one frame sees the time go on.
    head.real_clock = true;
    app = ztk.App.init(gpa, &it, .{ .platform = head.platform(), .io = @as(std.Io, undefined), .render_mode = .threaded, .err_output = .{ .ctx = null, .write = write } }) catch |e| return fail(@errorName(e));
    app.wait_step = waitStep;
    // The USB port: the touch panel of the board, or a keyboard. A board
    // with no device gives an error here, and the app runs on.
    pi.usb.init() catch {};
    // The Wi-Fi core polls the port all the time, so a touch reaches the
    // app in a few ms, also while this core draws a frame.
    pi.wifi.extra_poll = pi.usb.pollReports;
    // The observe service in push mode: 4 snapshots a second go over the
    // Wi-Fi to a relay on the host, which serves the panel.
    ztcl.observe.clock_hook = observeClock;
    ztcl.meter.board_clock = observeClock;
    ztk.observe.startPush(&it, app, gpa, "ztk-pi", 4, pi.wifi.net.pushObserve) catch |e| pi.printf("tclos: no observe: {s}\n", .{@errorName(e)});
    // The splash of `--direct`: the lamplighter lights the lamp over the
    // first frames of the app.
    app.splash_art = .lamplighter;
    // The GPU draws the clear and the opaque boxes at the start of each
    // frame; the reason is on the UART when it cannot.
    gpu_dev = @import("render/gpu/v3d.zig").open();
    ztk.gpu.device = gpu_dev;
    pi.printf("tclos: {d} cores, ARM at {d} MHz\n", .{ n, pi.arm_hz / 1_000_000 });
    pi.printf("tclos: gpu: {s}\n", .{pi.v3d.status});
    it.register("tclos::stats", cmdStats) catch return fail("no memory for tclos::stats");
    it.register("tclos::damage", cmdDamage) catch return fail("no memory for tclos::damage");
    it.register("tclos::servo", cmdServo) catch return fail("no memory for tclos::servo");
    it.register("tclos::gpu", cmdGpu) catch return fail("no memory for tclos::gpu");
    it.register("tclos::publish", cmdPublish) catch return fail("no memory for tclos::publish");
    it.register("tclos::restart", cmdRestart) catch return fail("no memory for tclos::restart");
    it.register("tclos::bootbuf", cmdBootBuf) catch return fail("no memory for tclos::bootbuf");
    it.register("tclos::heaptop", cmdHeapTop) catch return fail("no memory for tclos::heaptop");
    it.register("tclos::frames", cmdFrames) catch return fail("no memory for tclos::frames");
    it.register("tclos::profile", cmdProfile) catch return fail("no memory for tclos::profile");
    it.register("tclos::stalls", cmdStalls) catch return fail("no memory for tclos::stalls");
    it.register("tclos::keep", cmdKeep) catch return fail("no memory for tclos::keep");
    it.register("tclos::store", cmdStore) catch return fail("no memory for tclos::store");
    it.register("tclos::boot", cmdBoot) catch return fail("no memory for tclos::boot");
    it.register("tclos::cpu", cmdCpu) catch return fail("no memory for tclos::cpu");
    it.register("tclos::usb", cmdUsb) catch return fail("no memory for tclos::usb");
    it.register("tclos::wifi", cmdWifi) catch return fail("no memory for tclos::wifi");
    it.register("tclos::touch", cmdTouch) catch return fail("no memory for tclos::touch");
    it.register("tclos::cursor", cmdCursor) catch return fail("no memory for tclos::cursor");
    it.register("tclos::hvs", cmdHvs) catch return fail("no memory for tclos::hvs");
    it.register("tclos::pv", cmdHvs) catch return fail("no memory for tclos::pv");
    it.register("tclos::linux", cmdLinux) catch return fail("no memory for tclos::linux");
    it.register("tclos::counters", cmdCounters) catch return fail("no memory for tclos::counters");
    const win = app.window orelse return fail("no window");
    head.fixed_size = true;
    head.damage_only = true;
    window_target = app.render.target;
    app.render.retarget(.{ .ctx = window_target.ctx, .draw = drawAndShow });
    pi.printf("tclos: the frames draw on {s}\n", .{if (app.render.mode == .threaded) "core 1" else "core 0"});
    // A view wider than the framebuffer draws at a scale below 1: the
    // script keeps its layout, and the CPU draws only the pixels of the
    // screen.
    const vw = build_options.pi_view_width;
    if (vw != 0 and vw != f.width) {
        const k = @as(f32, @floatFromInt(f.width)) / @as(f32, @floatFromInt(vw));
        head.setScale(win, k);
        head.resize(win, .{ .w = @intCast(vw), .h = @intFromFloat(@round(@as(f32, @floatFromInt(app_h)) / k)) });
    } else head.resize(win, .{ .w = @intCast(f.width), .h = @intCast(app_h) });
    drawChrome();
    // Each part of the screen of the OS uses the theme Deck, in its night
    // scheme. A script can set another theme for itself.
    app.runScript("ztk::style theme deck; ztk::style scheme dark") catch {};
    // The first frame of the splash before the script loads, so the screen
    // goes from black to the splash at once.
    step();
    if (app_zip.len > 0) runApp() else app.runScript(script()) catch {
        pi.printf("tclos: error: {s}\n", .{it.str(it.result) catch "out of memory"});
    };
    // The animation of the splash starts after the load of the script, so
    // it plays with no long frame in it.
    if (app.splash != null) app.splash_t0 = now();
    pi.uart.write("tclos: ztk running\n");
    trial_t0 = now();
    gpu_at_start = gpu_dev != null;
    while (true) {
        trialStep();
        if (pi.wifi.net.takeEval()) |src| ask(src);
        if (pi.wifi.net.takeKernel()) |img| {
            pi.printf("tclos: start a new kernel of {d} bytes from the host\n", .{img.len});
            // The render thread waits after it, and can leave its core.
            app.render.stopHeld();
            // `tclos::keep`: the kernel goes to the card, and the board
            // boots it from there, with this one as the fallback.
            if (keep_next) pi.abboot.keep(img, pi.smp.others(), cardProgress());
            // The new kernel runs on trial, and keeps itself on the card
            // when it works.
            pi.abboot.markPush(img);
            pi.chain.boot(img, pi.smp.others());
        }
        if (pi.wifi.net.takeScript()) |src| {
            const copy = gpa.dupe(u8, src) catch null;
            pi.wifi.net.doneScript();
            if (copy) |c| {
                if (pushed) |old| gpa.free(old);
                pushed = c;
                reload(c);
            }
        } else if (restart_asked) {
            restart_asked = false;
            reload(pushed orelse script());
        }
        const t0 = pi.timer.monoNow(null);
        const waited = wait_us;
        step();
        const t1 = pi.timer.monoNow(null);
        // Until the next timer of the script, and at most 1 ms: then the loop
        // looks for a message of the host again. The render thread sets the
        // pace of the frames (`RenderThread.waitRoom`), not this wait.
        pi.smp.rest(@min(app.loop.nextTimeoutUs() orelse idle_us, idle_us));
        busy_us += t1 - t0 - (wait_us - waited);
        total_us += pi.timer.monoNow(null) - t0;
        if (total_us - chrome_last.total >= 1_000_000) drawChrome();
    }
}

/// The rows of the framebuffer below the view of the app.
var chrome_rows: struct { mem: []u8, pitch: u32, width: u32, y0: u32 } = undefined;
/// A pushed kernel runs on trial for this time. When it works to the
/// end, it keeps its image on the card: the next boot starts it, and a
/// later push that fails falls back to it.
const trial_us: i64 = 60_000_000;
var trial_t0: i64 = 0;
var gpu_at_start = false;
/// Why the trial failed, or null.
var trial_failed: ?[]const u8 = null;

/// The end of the trial: a kernel that runs, and has its GPU when it
/// started with one, works. It then writes its image to the card, which
/// resets the board.
fn trialStep() void {
    if (pi.abboot.pushed == null or trial_failed != null) return;
    if (now() - trial_t0 < trial_us) return;
    if (gpu_at_start and (ztk.gpu.device == null or !pi.v3d.ready())) {
        trial_failed = "trial: no GPU";
        drawChrome();
        return;
    }
    const img = pi.abboot.pushedImage() orelse {
        trial_failed = "trial: image lost";
        drawChrome();
        return;
    };
    pi.printf("tclos: the trial worked: the kernel of {d} bytes goes to the card\n", .{img.len});
    app.render.stopHeld();
    pi.abboot.keep(img, pi.smp.others(), cardProgress());
}

var task_buf: [32]u8 = undefined;

/// What the OS does, for the strip: the receive of a kernel, its trial,
/// and its write to the card.
fn task() ?chrome.Task {
    if (pi.wifi.net.kernelProgress()) |p| return .{ .text = std.fmt.bufPrint(&task_buf, "receive {d}%", .{@as(u32, @intFromFloat(p * 100))}) catch "receive", .done = p };
    if (pi.abboot.pushed != null) {
        if (trial_failed) |why| return .{ .text = why, .done = 0 };
        const up = now() - trial_t0;
        const left = @max(@divTrunc(trial_us - up + 999_999, 1_000_000), 0);
        return .{ .text = std.fmt.bufPrint(&task_buf, "trial {d} s", .{left}) catch "trial", .done = @as(f32, @floatFromInt(up)) / @as(f32, @floatFromInt(trial_us)) };
    }
    if (std.mem.eql(u8, pi.abboot.note, "chained from the card") and now() - trial_t0 < 30_000_000) return .{ .text = "kept", .done = 1 };
    return null;
}

/// The strip with the share of the card write, during `abboot.keep`: the
/// other cores are parked, so core 0 draws it.
fn cardProgress() pi.bootfile.Progress {
    return .{ .ctx = undefined, .f = struct {
        fn f(_: *anyopaque, done: usize, total: usize) void {
            const k: f32 = @as(f32, @floatFromInt(done)) / @as(f32, @floatFromInt(@max(total, 1)));
            var b: [24]u8 = undefined;
            const t = std.fmt.bufPrint(&b, "card {d}%", .{@as(u32, @intFromFloat(k * 100))}) catch "card";
            const c = chrome_rows;
            chrome.draw(c.mem, c.pitch, c.width, c.y0, build_options.pi_label, .off, .{ .text = t, .done = k }, &.{}, &.{});
        }
    }.f };
}

/// The counts at the last draw of the chrome.
var chrome_last: struct { total: i64 = 0, busy: i64 = 0, frames: u32 = 0, script: i64 = 0, draw: i64 = 0, copy: i64 = 0, tx: u32 = 0, rx: u32 = 0 } = .{};

/// Draws the chrome with the counts of the last second: the frames, the
/// use of core 0, the heap, the ms of a frame (script, draw, copy), and
/// the packets of the Wi-Fi.
fn drawChrome() void {
    const l = chrome_last;
    const dt = total_us - l.total;
    const nf = fresh -% l.frames;
    const net = pi.wifi.net;
    var b: [9][16]u8 = undefined;
    const fps: f64 = if (dt > 0) 1e6 * @as(f64, @floatFromInt(nf)) / @as(f64, @floatFromInt(dt)) else 0;
    const cpu: f64 = if (dt > 0) 100 * @as(f64, @floatFromInt(busy_us - l.busy)) / @as(f64, @floatFromInt(dt)) else 0;
    const per: f64 = @floatFromInt(@max(nf, 1) * 1000);
    const draw_us = paint_us + render_us;
    const v = [8][]const u8{
        std.fmt.bufPrint(&b[0], "{d:.0}", .{fps}) catch "",
        std.fmt.bufPrint(&b[1], "{d:.0}%", .{cpu}) catch "",
        std.fmt.bufPrint(&b[2], "{d}M", .{pi.heap.used >> 20}) catch "",
        std.fmt.bufPrint(&b[3], "{d:.1}", .{@as(f64, @floatFromInt(script_us - l.script)) / per}) catch "",
        std.fmt.bufPrint(&b[4], "{d:.1}", .{@as(f64, @floatFromInt(draw_us - l.draw)) / per}) catch "",
        std.fmt.bufPrint(&b[5], "{d:.1}", .{@as(f64, @floatFromInt(copy_us - l.copy)) / per}) catch "",
        std.fmt.bufPrint(&b[6], "{d}", .{net.sent -% l.tx}) catch "",
        std.fmt.bufPrint(&b[7], "{d}", .{net.received -% l.rx}) catch "",
    };
    const worst = @divTrunc(@atomicLoad(i64, &gap_max, .monotonic), 1000);
    @atomicStore(i64, &gap_max, 0, .monotonic);
    const max_ms = std.fmt.bufPrint(&b[8], "{d}", .{@min(worst, 9999)}) catch "";
    // The LED goes by the worst gap: a stutter is what a viewer sees.
    const led: chrome.Led = if (l.total == 0 or worst <= 25) .on else if (worst <= 50) .off else .stop;
    const c = chrome_rows;
    chrome.draw(c.mem, c.pitch, c.width, c.y0, build_options.pi_label, led, task(), &.{
        .{ .key = "FPS", .value = v[0], .slot = 2 },
        .{ .key = "MAX", .value = max_ms, .slot = 4 },
        .{ .value = "ms" },
        .{ .key = "CPU", .value = v[1], .sep = true, .slot = 4 },
        .{ .key = "MEM", .value = v[2], .slot = 5 },
        .{ .key = "S", .value = v[3], .sep = true, .slot = 4 },
        .{ .key = "D", .value = v[4], .slot = 4 },
        .{ .key = "C", .value = v[5], .slot = 4 },
        .{ .value = "ms" },
    }, &.{
        .{ .key = "TX", .value = v[6], .slot = 5 },
        .{ .key = "RX", .value = v[7], .slot = 5 },
    });
    chrome_last = .{ .total = total_us, .busy = busy_us, .frames = fresh, .script = script_us, .draw = draw_us, .copy = copy_us, .tx = net.sent, .rx = net.received };
}

const shell_net = [_]ztcl.sock.Rule{
    .{ .net = .{}, .bits = 0, .port_lo = 443, .port_hi = 443 },
    .{ .net = .{}, .bits = 0, .port_lo = 80, .port_hi = 80 },
};

/// The last script from the host, which a restart runs again.
var pushed: ?[]u8 = null;
var restart_asked = false;

/// Runs SRC in place of the script that runs: the timers stop, the
/// widgets and the images go, then SRC runs in the same interp. The
/// interp keeps its globals and procs; the script sets what it needs.
fn reload(src: []const u8) void {
    pi.printf("tclos: run a script of {d} bytes again\n", .{src.len});
    app.runScript(
        \\foreach id [after info] { after cancel $id }
        \\foreach w [winfo children .] { destroy $w }
        \\foreach i [image names] { catch {image delete $i} }
    ) catch {};
    // The code that the JIT made for the old procs goes: the region frees
    // no code by itself, and each run of a script defines its procs again.
    // No script runs here.
    ztcl.jit.flush(&it);
    app.runScript(src) catch {
        pi.printf("tclos: error: {s}\n", .{it.str(it.result) catch "out of memory"});
    };
}

/// `tclos::heaptop`: in a Debug build, the code addresses that hold the
/// most heap memory: "heap ADDR:KB:BLOCKS ..." in hex addresses, for
/// addr2line on kernel8.elf. Other builds give only the counts of the
/// collector.
fn cmdHeapTop(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::heaptop");
    if (!pi.heap.track) {
        const g = i.heap;
        return .{ .str = try std.fmt.allocPrint(i.alloc(), "heap used {d}K gc {d} fail {d} tcl {d}K live {d}K thr {d}K", .{ pi.heap.used / 1024, g.collections, g.mark_fails, g.bytes / 1024, g.live_bytes / 1024, g.threshold / 1024 }) };
    }
    var top: [12]pi.heap.Site = undefined;
    const n = pi.heap.topSites(&top);
    var buf: [400]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    w.print("heap used {d}K tracked {d}K lost {d}K sites {d}", .{ pi.heap.used / 1024, pi.heap.tracked / 1024, pi.heap.lost / 1024, pi.heap.site_count }) catch {};
    const th = i.heap;
    w.print(" gc {d} fail {d} tcl {d}K live {d}K thr {d}K", .{ th.collections, th.mark_fails, th.bytes / 1024, th.live_bytes / 1024, th.threshold / 1024 }) catch {};
    for (top[0..n]) |st| w.print(" {x}:{d}:{d}", .{ st.addr, st.bytes / 1024, st.blocks }) catch break;
    return .{ .str = try i.alloc().dupe(u8, w.buffered()) };
}

/// `tclos::bootbuf LEN`: a test of `chain.boot` with no Wi-Fi. It starts
/// the first LEN bytes of the kernel buffer, which QEMU loads with
/// `-device loader`. With LEN 0 it gives the address of the buffer.
fn cmdBootBuf(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("tclos::bootbuf len");
    const n: usize = @intFromFloat(@max(0, try i.real(argv[1])));
    const buf = pi.wifi.net.kernel_buf;
    if (n == 0 or n > buf.len) return .{ .str = try std.fmt.allocPrint(i.alloc(), "0x{x}", .{@intFromPtr(buf.ptr)}) };
    pi.printf("tclos: start the kernel buffer of {d} bytes\n", .{n});
    pi.chain.boot(buf[0..n], pi.smp.others());
}

fn observeClock() u64 {
    return @intCast(pi.timer.monoNow(null) * 1000);
}

/// `tclos::restart`: after this frame, the script runs again from the
/// start (`reload`), so the film loops.
fn cmdRestart(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::restart");
    restart_asked = true;
    return .{ .str = "" };
}

/// The task of core 3: the start of the Wi-Fi chip; the status shows the step.
fn wifiTask() void {
    // The network of the card (`WIFI.TXT`) wins. The files of the build
    // are only for a board with no network on its card yet: the first
    // join writes them to the card, and a later build leaves them out.
    // The start read the file with the other files of the card
    // (`CardFiles`), so the chip keeps the SD host here.
    const card = card_files.net;
    const built: ?pi.wifiset.Net = pi.wifiset.Net.init(
        std.mem.trim(u8, @embedFile("wifi_ssid"), " \r\n"),
        std.mem.trim(u8, @embedFile("wifi_pass"), " \r\n"),
    );
    const net = card orelse built orelse {
        wifi_ssid_len = 0;
        return;
    };
    wifi_from = if (card != null) "card" else "build";
    if (card == null) {
        var job: SaveJob = .{ .net = net };
        pi.wifi.withCard(SaveJob.run, &job);
    }
    @memcpy(wifi_ssid[0..net.ssid().len], net.ssid());
    wifi_ssid_len = net.ssid().len;
    const ssid = net.ssid();
    const pass = net.pass();
    // The host that gets the stats: the file `host` of the folder.
    var parts = std.mem.tokenizeScalar(u8, std.mem.trim(u8, @embedFile("wifi_host"), " \r\n"), '.');
    var a: [4]u8 = .{ 0, 0, 0, 0 };
    var k: usize = 0;
    while (parts.next()) |part| : (k += 1) {
        if (k == 4) break;
        a[k] = std.fmt.parseInt(u8, part, 10) catch 0;
    }
    if (k == 4) pi.wifi.net.host = a;
    // The firmware of the chip: the files of the card win over those of
    // the build, so one kernel serves each card.
    var fw: []const u8 = @embedFile("wifi_fw");
    var nvram: []const u8 = @embedFile("wifi_nvram");
    var clm: []const u8 = @embedFile("wifi_clm");
    if (card_files.wifi_fw) |d| fw = d;
    if (card_files.wifi_nvram) |d| nvram = d;
    if (card_files.wifi_clm) |d| clm = d;
    pi.wifi.initJoin(fw, nvram, clm, ssid, pass);
}

fn monoUs() i64 {
    return pi.timer.monoNow(null);
}

fn runOnCores(ctx: *anyopaque, job: ztk.cores.Job, count: u32) void {
    pi.smp.run(ctx, job, count);
}

// ---- A program for Linux (`pi/linux.zig` of ztcl) ----

/// The files that a program can read, and the program itself, by name
var linux_files: std.StringArrayHashMapUnmanaged([]const u8) = .empty;
const LinuxRun = struct { job: pi.linux.Job, arena: std.heap.ArenaAllocator };
var linux_run: ?*LinuxRun = null;

fn linuxFree() void {
    const r = linux_run orelse return;
    linux_run = null;
    r.job.free();
    r.arena.deinit();
    gpa.destroy(r);
}

/// `tclos::linux file NAME BYTES` keeps a file for the programs, and no BYTES
/// removes it. `tclos::linux start OUT PROGRAM ?ARG ...?` starts the file
/// PROGRAM, which can write the file OUT. `tclos::linux result` is empty while
/// it runs. Then it gives {code N out BYTES said TEXT most BYTES us TIME} one
/// time.
fn cmdLinux(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const usage = "tclos::linux file NAME ?BYTES?|start OUT PROGRAM ?ARG ...?|result";
    if (argv.len < 2) return i.wrongArgs(usage);
    const sub = try i.str(argv[1]);
    if (std.mem.eql(u8, sub, "result") and argv.len == 2) {
        const r = linux_run orelse return i.fail("no program runs", .{});
        if (!r.job.done()) return .{ .str = "" };
        const a = i.alloc();
        const j = &r.job;
        const said = try ztcl.value.newBytes(a, try a.dupe(u8, j.said.items));
        const out = try ztcl.value.newBytes(a, try a.dupe(u8, j.out.items));
        const list = try ztcl.value.newList(a, &.{
            .{ .str = "code" }, .{ .int = j.code },
            .{ .str = "out" },  out,
            .{ .str = "said" }, said,
            .{ .str = "most" }, .{ .int = @intCast(j.most) },
            .{ .str = "us" },   .{ .int = j.us },
        });
        // Not before: with no memory for the list, the script can ask again.
        linuxFree();
        return list;
    }
    // The running program reads the files.
    if (linux_run) |r| if (!r.job.done()) return i.fail("a program runs", .{});
    if (std.mem.eql(u8, sub, "file") and (argv.len == 3 or argv.len == 4)) {
        const name = try i.str(argv[2]);
        if (linux_files.fetchSwapRemove(name)) |old| {
            gpa.free(old.key);
            gpa.free(old.value);
        }
        if (argv.len == 3) return .{ .str = "" };
        const data = try gpa.dupe(u8, try ztcl.more.bytesOf(i, argv[3]));
        errdefer gpa.free(data);
        const key = try gpa.dupe(u8, name);
        errdefer gpa.free(key);
        try linux_files.put(gpa, key, data);
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, sub, "start") and argv.len >= 4) {
        const program = linux_files.get(try i.str(argv[3])) orelse return i.fail("no file \"{s}\"", .{try i.str(argv[3])});
        linuxFree(); // a result that nobody asked for
        const r = try gpa.create(LinuxRun);
        r.* = .{ .job = .{ .elf = program, .args = &.{} }, .arena = .init(gpa) };
        linux_run = r;
        errdefer linuxFree();
        const a = r.arena.allocator();
        const args = try a.alloc([]const u8, argv.len - 3);
        for (args, argv[3..]) |*to, v| to.* = try a.dupe(u8, try i.str(v));
        const files = try a.alloc(pi.linux.File, linux_files.count());
        for (files, linux_files.keys(), linux_files.values()) |*f, name, data| f.* = .{ .name = name, .data = data };
        r.job.args = args;
        r.job.files = files;
        r.job.out_name = try a.dupe(u8, try i.str(argv[2]));
        // The script may still hold memory that it no longer uses.
        if (pi.heap.left() < r.job.memory + pi.linux.for_the_app) i.collect();
        pi.linux.start(&r.job) catch |e| return i.fail("the program does not start: {s}", .{@errorName(e)});
        return .{ .str = "" };
    }
    return i.wrongArgs(usage);
}

/// `tclos::publish TEXT`: the text of the next stats datagram of the
/// Wi-Fi core (UDP port 5140, a broadcast each second).
fn cmdPublish(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("tclos::publish text");
    pi.wifi.net.publish(try i.str(argv[1]));
    return .{ .str = "" };
}

/// `tclos::gpu ?on|off|blendtest?`: uses the GPU for the full frames, or
/// not, and gives the state; `blendtest` compares the float math of the
/// QPU with the blend of the CPU. A test of the cost of the GPU path on the board.
fn cmdGpu(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 3) return i.wrongArgs("tclos::gpu ?on|off|blendtest|reset|kinds ?MASK??");
    if (argv.len >= 2 and std.mem.eql(u8, try i.str(argv[1]), "kinds")) {
        // The kinds of primitive that a frame may send to the GPU.
        if (argv.len == 3) ztk.cpu.gpu_kinds = @intFromFloat(std.math.clamp(try i.real(argv[2]), 0, 0xffff_ffff));
        return .{ .str = try std.fmt.allocPrint(i.alloc(), "{d}", .{ztk.cpu.gpu_kinds}) };
    }
    if (argv.len == 3) return i.wrongArgs("tclos::gpu ?on|off|blendtest|reset|kinds ?MASK??");
    if (argv.len == 2) {
        const w = try i.str(argv[1]);
        if (std.mem.eql(u8, w, "reset")) {
            // The V3D from the start again: the reset line, the test job,
            // and the programs. The status gives the result. The frames
            // stop their use of the V3D first: a read of its registers
            // during the pulse of the reset line hangs the bus, and the
            // watchdog then resets the board (board, 2026-12-17).
            ztk.gpu.device = null;
            gpu_dev = null;
            app.render.stopHeld();
            gpu_dev = @import("render/gpu/v3d.zig").open();
            ztk.gpu.device = gpu_dev;
            return .{ .str = pi.v3d.status };
        }
        if (std.mem.eql(u8, w, "regs")) {
            const buf = try i.alloc().alloc(u8, 1024);
            return .{ .str = pi.v3d.regsText(buf) };
        }
        if (std.mem.eql(u8, w, "blendtest")) {
            // The test of the float math of the QPU against the CPU blend.
            const buf = std.heap.page_allocator.alignedAlloc(u8, .@"64", 256 * 256 * 4) catch return .{ .str = "no memory for the test" };
            defer std.heap.page_allocator.free(buf);
            _ = ztk.gpu.claim() orelse return .{ .str = "the GPU is busy or off" };
            defer ztk.gpu.release();
            var out: [400]u8 = undefined;
            return .{ .str = try i.alloc().dupe(u8, pi.v3d.blendTest(buf, &out)) };
        }
        const on = std.mem.eql(u8, w, "on") or std.mem.eql(u8, w, "1");
        ztk.gpu.device = if (on) gpu_dev else null;
    }
    return .{ .str = if (ztk.gpu.device != null) "on" else "off" };
}

/// `tclos::servo DEG`: turns a hobby servo on GPIO 18 (pin 12) to DEG,
/// 0 to 180, with the hardware PWM of the board.
fn cmdServo(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("tclos::servo degrees");
    const d = try i.real(argv[1]);
    pi.pwm.servo(@floatCast(d));
    return .{ .str = "" };
}

/// The time of the main loop in work and in all, for `tclos::stats`.
var busy_us: i64 = 0;
/// The parts of the busy time: the events and the script, the draw of the
/// frame, and the copy to the framebuffer.
var script_us: i64 = 0;
/// The style, the layout, and the paint on core 0, and the time that it
/// waited for the render thread.
var paint_us: i64 = 0;
var wait_us: i64 = 0;
var total_us: i64 = 0;

/// `tclos::stats`: a dict of the frames that the backend drew, the busy
/// time and the whole time of the main loop in microseconds, the bytes
/// of the heap in use and at the peak, and the state of the GPU: its
/// status, its frames and fills, and the time of its last job. A script takes two calls and
/// divides the differences.
fn cmdStats(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::stats");
    const st = app.stats.stage_total;
    const m = ztk.cpu.split_miss;
    const text = try std.fmt.allocPrint(i.alloc(), "frames {d} draws {d} busy {d} total {d} used {d} peak {d} gpu {{{s}}} gpu_frames {d} gpu_fills {d} gpu_us {d} cores {d} mhz {d} wait {d} script {d} draw {d} present {d} ev {d} style {d} layout {d} paint {d} render {d} split_miss {{{d} {d} {d} {d} {d} {d} {d}}} wifi {{{s}}}", .{ fresh, head.frames_drawn, busy_us, total_us, pi.heap.used, pi.heap.peak, pi.v3d.status, ztk.gpu.frames, ztk.gpu.fills_drawn, pi.v3d.last_us, pi.smp.cores, pi.arm_hz / 1_000_000, wait_us, script_us, paint_us + render_us, copy_us, st[0], st[1], st[2], st[3], render_us, m[0], m[1], m[2], m[3], m[4], m[5], m[6], pi.wifi.statusText() });
    return .{ .str = text };
}
