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

const built_script = @embedFile("pi_script");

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
const frame_us: i64 = 16_666;
/// The GPU device of the board, which `tclos::gpu` turns on and off.
var gpu_dev: ?ztk.gpu.Device = null;

/// The frame of the back image that the screen shows.
var presented_seq: u64 = 0;

var it: ztcl.Interp = undefined;
var head: *Headless = undefined;
var app: *ztk.App = undefined;
var fb: *fbdev.Fbdev = undefined;

fn write(_: ?*anyopaque, text: []const u8) void {
    pi.uart.write(text);
    if (!asking) return;
    const n = @min(text.len, asked_out.len - asked_len);
    @memcpy(asked_out[asked_len..][0..n], text[0..n]);
    asked_len += n;
}

/// The output of the script of a question of the host (`ask`).
var asked_out: [64 * 1024]u8 = undefined;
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
    const good = if (app.runScript(copy)) |_| true else |_| false;
    pi.wifi.net.doneEval(good, asked_out[0..asked_len], it.str(it.result) catch "no text of the result");
}

/// One drawn frame: each time is in microseconds.
const Row = struct {
    n: u32,
    at_ms: u32,
    /// The time from the end of the last frame to the end of this one.
    gap: u32,
    script: u32,
    /// The stages of the app in this step (`stats.zig`).
    stage: [5]u32,
    draw: u32,
    present: u32,
    pixels: u32,
    areas: u32,
    quads: u32,
    heap_kb: u32,
    tcl_kb: u32,
    gcs: u32,
    gc_us: u32,
    gpu_us: u32,
};
/// The last 4,096 frames: more than two minutes at 30 frames a second.
var rows_ring: [4096]Row = undefined;
var rows_n: u64 = 0;
var row_end: i64 = 0;
var row_stage: [5]i64 = @splat(0);
var row_gcs: u64 = 0;
var row_gc_ns: u64 = 0;
var row_script: i64 = 0;

fn u(v: anytype) u32 {
    return std.math.cast(u32, v) orelse if (v < 0) 0 else std.math.maxInt(u32);
}

/// Notes the frame that this step drew. The time of the steps with no
/// frame before it goes into `script`.
fn noteFrame(draw: i64, present: i64) void {
    const t = now();
    const st = app.stats.stage_total;
    var r: Row = .{
        .n = head.frames_drawn,
        .at_ms = u(@divTrunc(t, 1000)),
        .gap = u(t - row_end),
        .script = u(script_us - row_script),
        .stage = undefined,
        .draw = u(draw),
        .present = u(present),
        .pixels = u(head.last_draw.pixels),
        .areas = head.last_draw.areas,
        .quads = head.last_draw.quads,
        .heap_kb = u(pi.heap.used / 1024),
        .tcl_kb = u(it.heap.bytes / 1024),
        .gcs = u(it.heap.collections - row_gcs),
        .gc_us = u((it.heap.stats.gc_ns - row_gc_ns) / 1000),
        .gpu_us = u(pi.v3d.last_us),
    };
    for (0..5) |k| {
        r.stage[k] = u(st[k] - row_stage[k]);
        row_stage[k] = st[k];
    }
    rows_ring[@intCast(rows_n % rows_ring.len)] = r;
    rows_n += 1;
    row_end = t;
    row_gcs = it.heap.collections;
    row_gc_ns = it.heap.stats.gc_ns;
    row_script = script_us;
}

/// `tclos::frames ?since?`: the frames with a number above SINCE that the
/// ring still has: a line of names, then a line of numbers for each.
fn cmdFrames(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::frames ?since?");
    const since: f64 = if (argv.len == 2) try i.real(argv[1]) else 0;
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    const w = &out.writer;
    w.writeAll("n at_ms gap script ev style layout paint render draw copy pixels areas quads heap_kb tcl_kb gcs gc_us gpu_us") catch return error.OutOfMemory;
    var k = rows_n -| rows_ring.len;
    while (k < rows_n) : (k += 1) {
        const r = rows_ring[@intCast(k % rows_ring.len)];
        if (@as(f64, @floatFromInt(r.n)) <= since) continue;
        w.print("\n{d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d} {d}", .{ r.n, r.at_ms, r.gap, r.script, r.stage[0], r.stage[1], r.stage[2], r.stage[3], r.stage[4], r.draw, r.present, r.pixels, r.areas, r.quads, r.heap_kb, r.tcl_kb, r.gcs, r.gc_us, r.gpu_us }) catch return error.OutOfMemory;
    }
    return .{ .str = out.written() };
}

/// `tclos::profile ?since?`: the count of the samples, then for each code
/// address of the samples after SINCE a line "PC LR COUNT" in hex, hex,
/// and decimal. The host finds the names in kernel8.elf.
fn cmdProfile(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::profile ?since?");
    const last = pi.probe.samples();
    const asked: u64 = if (argv.len == 2) @intFromFloat(std.math.clamp(try i.real(argv[1]), 0, 1e15)) else 0;
    const from = @max(asked, last -| (pi.probe.ring_len - 1));
    var out: std.Io.Writer.Allocating = .init(i.alloc());
    const w = &out.writer;
    w.print("{d}", .{last}) catch return error.OutOfMemory;
    if (from >= last) return .{ .str = out.written() };
    const list = try gpa.alloc(pi.probe.Sample, @intCast(last - from));
    defer gpa.free(list);
    for (list, 0..) |*s, k| s.* = pi.probe.sample(from + k);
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

/// Runs the events and the timers that are due, and writes the changed
/// rows of the window into the framebuffer.
fn step() void {
    pi.watchdog.beat();
    const drawn = head.frames_drawn;
    const t0 = now();
    head.now_us = t0;
    _ = app.doOneEvent(false) catch {};
    const t1 = now();
    app.flush() catch {};
    const t2 = now();
    script_us += t1 - t0;
    draw_us += t2 - t1;
    const win = app.window orelse return;
    const img = head.image(win) orelse return;
    // Only the rows that the damage of the frames since the last present
    // touched: the rest of the screen has the same pixels.
    const rows = head.changedRows(win, &presented_seq);
    if (img.width == fb.width and img.height == fb.height and rows[1] > rows[0]) _ = fb.presentRows(img, rows[0], rows[1]);
    const t3 = now();
    present_us += t3 - t2;
    if (head.frames_drawn != drawn) noteFrame(t2 - t1, t3 - t2);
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
    // The firmware does not clear the buffer: black at once, so the screen
    // shows no white before the first frame.
    @memset(@as([*]volatile u8, @ptrFromInt(f.base))[0..f.size], 0);
    pi_fb.buffer = .{ .base = f.base, .size = f.size, .width = f.width, .height = f.height, .pitch = f.pitch, .xrgb = f.format == .xrgb8888 };
    fb = fbdev.Fbdev.open(gpa, "pi", .r0, &pi_fb.host) catch |e| return fail(@errorName(e));
    it.init(gpa) catch return fail("no memory for the interpreter");
    // A collection at least each 64 MB: the board has little RAM.
    it.heap.max_threshold = 64 * 1024 * 1024;
    it.setTclVersion(ztcl.interp.TclVersion.host_default) catch return fail("no memory");
    it.output = .{ .ctx = null, .write = write };
    it.hosts.clock = pi.timer.clock;
    it.hosts.event = pi.timer.event;
    it.allow(@backingInt(ztcl.interp.Capability.clock) | @backingInt(ztcl.interp.Capability.event)) catch return fail("no memory");
    head = Headless.init(gpa) catch return fail("no memory for the backend");
    head.now_us = now();
    app = ztk.App.init(gpa, &it, .{ .platform = head.platform(), .err_output = .{ .ctx = null, .write = write } }) catch |e| return fail(@errorName(e));
    app.wait_step = waitStep;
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
    // One fixed thread on each core; the CPU renderer draws the bands of
    // a frame on them.
    // Core 3 runs the driver of the Wi-Fi on its own, so the start of the
    // chip (seconds, with the firmware) does not hold the first frame.
    pi.smp.own(3, wifiTask);
    const n = pi.smp.start();
    if (n > 1) {
        ztk.cores.run = runOnCores;
        pi.v3d.parallel = runOnCores;
        ztk.cores.bands = n * 4;
    }
    pi.printf("tclos: {d} cores, ARM at {d} MHz\n", .{ n, pi.arm_hz / 1_000_000 });
    pi.printf("tclos: gpu: {s}\n", .{pi.v3d.status});
    it.register("tclos::stats", cmdStats) catch return fail("no memory for tclos::stats");
    it.register("tclos::servo", cmdServo) catch return fail("no memory for tclos::servo");
    it.register("tclos::gpu", cmdGpu) catch return fail("no memory for tclos::gpu");
    it.register("tclos::publish", cmdPublish) catch return fail("no memory for tclos::publish");
    it.register("tclos::restart", cmdRestart) catch return fail("no memory for tclos::restart");
    it.register("tclos::bootbuf", cmdBootBuf) catch return fail("no memory for tclos::bootbuf");
    it.register("tclos::heaptop", cmdHeapTop) catch return fail("no memory for tclos::heaptop");
    it.register("tclos::frames", cmdFrames) catch return fail("no memory for tclos::frames");
    it.register("tclos::profile", cmdProfile) catch return fail("no memory for tclos::profile");
    it.register("tclos::counters", cmdCounters) catch return fail("no memory for tclos::counters");
    const win = app.window orelse return fail("no window");
    head.fixed_size = true;
    head.damage_only = true;
    // A view wider than the framebuffer draws at a scale below 1: the
    // script keeps its layout, and the CPU draws only the pixels of the
    // screen.
    const vw = build_options.pi_view_width;
    if (vw != 0 and vw != f.width) {
        const k = @as(f32, @floatFromInt(f.width)) / @as(f32, @floatFromInt(vw));
        head.setScale(win, k);
        head.resize(win, .{ .w = @intCast(vw), .h = @intFromFloat(@round(@as(f32, @floatFromInt(f.height)) / k)) });
    } else head.resize(win, .{ .w = @intCast(f.width), .h = @intCast(f.height) });
    // The first frame of the splash before the script loads, so the screen
    // goes from black to the splash at once.
    step();
    app.runScript(script()) catch {
        pi.printf("tclos: error: {s}\n", .{it.str(it.result) catch "out of memory"});
    };
    // The animation of the splash starts after the load of the script, so
    // it plays with no long frame in it.
    if (app.splash != null) app.splash_t0 = now();
    pi.probe.start(1000);
    pi.uart.write("tclos: ztk running\n");
    while (true) {
        if (pi.wifi.net.takeEval()) |src| ask(src);
        if (pi.wifi.net.takeKernel()) |img| {
            pi.printf("tclos: start a new kernel of {d} bytes from the host\n", .{img.len});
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
        step();
        const t1 = pi.timer.monoNow(null);
        // The work of a frame takes part of its time, and the sleep the rest.
        const rest = frame_us - (t1 - t0);
        if (rest > 0) pi.timer.event.sleep.?(null, rest);
        busy_us += t1 - t0;
        total_us += pi.timer.monoNow(null) - t0;
    }
}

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
    const ssid = std.mem.trim(u8, @embedFile("wifi_ssid"), " \r\n");
    const pass = std.mem.trim(u8, @embedFile("wifi_pass"), " \r\n");
    // The host that gets the stats: the file `host` of the folder.
    var parts = std.mem.tokenizeScalar(u8, std.mem.trim(u8, @embedFile("wifi_host"), " \r\n"), '.');
    var a: [4]u8 = .{ 0, 0, 0, 0 };
    var k: usize = 0;
    while (parts.next()) |part| : (k += 1) {
        if (k == 4) break;
        a[k] = std.fmt.parseInt(u8, part, 10) catch 0;
    }
    if (k == 4) pi.wifi.net.host = a;
    pi.wifi.initJoin(@embedFile("wifi_fw"), @embedFile("wifi_nvram"), @embedFile("wifi_clm"), ssid, pass);
}

fn runOnCores(ctx: *anyopaque, job: ztk.cores.Job, count: u32) void {
    pi.smp.run(ctx, job, count);
}

/// `tclos::publish TEXT`: the text of the next stats datagram of the
/// Wi-Fi core (UDP port 5140, a broadcast each second).
fn cmdPublish(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return i.wrongArgs("tclos::publish text");
    pi.wifi.net.publish(try i.str(argv[1]));
    return .{ .str = "" };
}

/// `tclos::gpu ?on|off?`: uses the GPU for the full frames, or not, and
/// gives the state. A test of the cost of the GPU path on the board.
fn cmdGpu(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len > 2) return i.wrongArgs("tclos::gpu ?on|off?");
    if (argv.len == 2) {
        const w = try i.str(argv[1]);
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
var draw_us: i64 = 0;
var present_us: i64 = 0;
var total_us: i64 = 0;

/// `tclos::stats`: a dict of the frames that the backend drew, the busy
/// time and the whole time of the main loop in microseconds, the bytes
/// of the heap in use and at the peak, and the state of the GPU: its
/// status, its frames and fills, and the time of its last job. A script takes two calls and
/// divides the differences.
fn cmdStats(i: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return i.wrongArgs("tclos::stats");
    const st = app.stats.stage_total;
    const text = try std.fmt.allocPrint(i.alloc(), "frames {d} busy {d} total {d} used {d} peak {d} gpu {{{s}}} gpu_frames {d} gpu_fills {d} gpu_us {d} cores {d} mhz {d} script {d} draw {d} present {d} ev {d} style {d} layout {d} paint {d} render {d} wifi {{{s}}}", .{ head.frames_drawn, busy_us, total_us, pi.heap.used, pi.heap.peak, pi.v3d.status, ztk.gpu.frames, ztk.gpu.fills_drawn, pi.v3d.last_us, pi.smp.cores, pi.arm_hz / 1_000_000, script_us, draw_us, present_us, st[0], st[1], st[2], st[3], st[4], pi.wifi.statusText() });
    return .{ .str = text };
}
