//! The direct backend: the display of a Linux device with no display
//! server, drawn with the CPU renderer. The output is a connector of a DRM
//! card through KMS (`Kms`: any HDMI or DSI port, a flip at each vertical
//! blank), or the kernel framebuffer (`Fbdev`); `auto` tries KMS first.
//! The rows that changed go to the display. The input comes from the
//! event devices (`Input`). The framebuffer has no
//! frame signal, so `requestFrame` gives a `frame` event 16 666
//! microseconds after the last one, and the wait of the backend is the
//! timer. With no request, no timer runs. One window exists. It has the
//! display size after the rotation, divided by the scale. The Vulkan
//! output on a display (`VK_KHR_display`) is not part of this file: see
//! docs/dev/tasks/BLOCKED.md.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const sys = @import("../sys/linux.zig");
const fbdev = @import("fbdev.zig");
const kms_mod = @import("kms.zig");
const vulkan = @import("../ztk.zig").vulkan;
const console = @import("console.zig");
const num = @import("../base/num.zig");
const evdev = @import("evdev.zig");
const cpu = @import("../render/cpu.zig");
const renderer = @import("../render/renderer.zig");
const Image = renderer.Image;
const Quad = @import("../scene.zig").Quad;
const Frame = @import("../scene.zig").Frame;
const Scene = @import("../scene.zig").Scene;

/// The ways that the GPU draws into a display, from the best one:
/// buffers of the CMA heap that both import (a display that scans out only
/// contiguous memory, such as the DSI and HDMI of a Raspberry Pi), the
/// dumb buffers of the display, and buffers of the GPU that the display
/// imports (a display that is part of the GPU).
pub const GpuWay = enum { cma, dumb, gpu_export };

/// Why each output that `init` tried before the one it took failed, for
/// the log: "cma: NoExport (why); ...". It lives until the next `init`.
var notes_buf: [768]u8 = undefined;
var notes_len: usize = 0;

pub fn outputNotes() []const u8 {
    return notes_buf[0..notes_len];
}

fn note(step: []const u8, e: anyerror, why: []const u8) void {
    var w: std.Io.Writer = .fixed(notes_buf[notes_len..]);
    if (why.len > 0) w.print("{s}: {s} ({s}); ", .{ step, @errorName(e), why }) catch {} else w.print("{s}: {s}; ", .{ step, @errorName(e) }) catch {};
    notes_len += w.end;
}
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const Platform = plat.Platform;
const Window = plat.Window;
const Event = event.Event;

pub const Output = enum { auto, vulkan, kms, framebuffer };
/// What starts a frame with KMS: the vertical blank (the default), or a
/// timer of 16 666 us, as the framebuffer does (for a driver with wrong times of a flip).
pub const FrameClock = enum { vblank, timer };
pub const Rotation = fbdev.Rotation;

pub const Options = struct {
    output: Output = .auto,
    fb_device: []const u8 = "/dev/fb0",
    /// The connector of the KMS output, as `HDMI-A-1`. Null: the first that is connected.
    connector: ?[]const u8 = null,
    frame_clock: FrameClock = .vblank,
    rotation: ?Rotation = null,
    scale: f32 = 1,
    /// The input devices. Empty: find them in /dev/input.
    input: []const []const u8 = &.{},
    /// Null: 150 ms for a touch panel with no slots (resistive), else 0.
    touch_debounce_ms: ?u32 = null,
    /// The variables of the environment that name a display server. `init` refuses to run when one is set.
    session: console.Session = .{},
    /// The VT to use. Null: the terminal of the standard input.
    tty: ?[]const u8 = null,
    /// The system calls for the console. A test gives a fake.
    host: *const console.Host = &console.real_host,
    /// The system calls for the framebuffer. A test gives a fake.
    fb_host: *const fbdev.Host = &fbdev.real_host,
    /// `init` runs only with this flag. ztk does not own the VT yet: it has
    /// no `KDSKBMODE`, termios, or `VT_SETMODE` handling, and no VT switch.
    unsafe_test_device: bool = false,
    /// Prints the damage of the first GPU frames (ZTK_GPU_TRACE=1).
    gpu_trace: bool = false,
};

const frame_us: i64 = 16_666;

pub const Direct = struct {
    gpa: std.mem.Allocator,
    /// The output: the framebuffer, KMS when `kms` is set, or Vulkan on a
    /// display plane when `vk` is set (then `fb` is null).
    fb: ?*fbdev.Fbdev,
    kms: ?*kms_mod.Kms = null,
    vk: ?*vulkan.Vulkan = null,
    /// The two buffers of KMS as targets of the GPU, when `vk` and `kms` are set.
    vk_targets: [2]?*vulkan.Target = .{ null, null },
    /// The damage of the last frame of the GPU, and the size of its scene:
    /// a buffer holds the frame before the last, so a frame draws its own
    /// damage and that of the last.
    gpu_last: renderer.Damage = .{},
    gpu_size: [2]u32 = .{ 0, 0 },
    gpu_trace: u32 = 0,
    /// The way of the GPU path, and its failed draws in a row: three drop
    /// the GPU path for the CPU path.
    gpu_way: ?GpuWay = null,
    gpu_fails: u32 = 0,
    input: evdev.Input,
    console: console.Console = .{},
    window: ?*Window = null,
    scale: f32,
    events: std.ArrayListUnmanaged(Event) = .empty,
    frame_wanted: bool = false,
    last_frame_us: i64 = std.math.minInt(i64) / 2,
    /// With KMS: how long before a vertical blank a frame starts. The render
    /// thread learns it from the time that a frame takes; the UI thread reads it.
    lead_us: std.atomic.Value(i64) = .init(6000),
    frame_clock: FrameClock = .vblank,
    /// The start time of the wanted frame, fixed when it is first asked
    /// for, so a wake a little after it does not move it to the next blank.
    frame_due: ?i64 = null,
    /// The pieces that the render thread owns.
    atlas: Atlas,
    image: ?Image = null,
    /// The quads and the clear color of the image, for the damage of the next frame.
    prev_quads: std.ArrayListUnmanaged(Quad) = .empty,
    prev_clear: [4]f32 = .{ 0, 0, 0, 0 },
    /// The CPU threads for a large damage, at most `cpu.max_bands`.
    threads: u32 = 1,
    /// The picture at the size of the panel, when the scene has another size.
    panel: ?Image = null,
    /// The rows that the last present wrote, and the sum for the statistics.
    last_rows: u32 = 0,
    rows_sum: u64 = 0,
    frames: u64 = 0,
    /// The parts of each draw for the statistics: the CPU renderer, the wait
    /// for a flip, and the write to the display.
    part_us: [3][1024]i64 = undefined,
    part_count: u32 = 0,
    /// The pointer for the overlay of a mouse, in device pixels.
    ptr_x: std.atomic.Value(i32) = .init(-1),
    ptr_y: std.atomic.Value(i32) = .init(-1),
    /// Where the last frame drew the pointer, or -1: the scene under it
    /// draws again when the pointer moves.
    ptr_drawn: [2]i32 = .{ -1, -1 },
    touch_only: bool = true,
    memory_mode: bool = false,

    /// Checks that no display server or other VT owns the display, and then opens
    /// the framebuffer and the input devices. It fails closed: the checks run before
    /// any device of the framebuffer or of the input opens. No test calls it with the real host.
    pub fn init(gpa: std.mem.Allocator, opts: Options) !*Direct {
        if (!opts.unsafe_test_device) return error.DirectNotEnabled;
        var con: console.Console = .{ .host = opts.host };
        try con.prepare(opts.session, opts.tty);
        // The outputs from the best: the GPU into KMS buffers, the CPU into
        // KMS buffers, and the framebuffer. `--output` takes one of them.
        notes_len = 0;
        if (opts.output == .vulkan or opts.output == .kms or (opts.output == .auto and opts.fb_host == &fbdev.real_host)) {
            if (kms_mod.Kms.open(gpa, opts.connector, opts.rotation)) |k| {
                const d = try finishOut(gpa, null, k, con, opts);
                if (opts.output != .kms) d.attachGpu(gpa) catch |e| if (opts.output == .vulkan) {
                    d.deinit();
                    return e;
                };
                return d;
            } else |e| {
                note("kms", e, "");
                if (opts.output != .auto or opts.connector != null) {
                    con.text();
                    return e;
                }
            }
        }
        const fb = fbdev.Fbdev.open(gpa, opts.fb_device, opts.rotation, opts.fb_host) catch |e| {
            con.text();
            return e;
        };
        return finish(gpa, fb, con, opts);
    }

    /// Like `init`, on a framebuffer that the caller opened. The tests use it with a
    /// framebuffer in memory and a fake console. On an error the framebuffer is closed.
    pub fn initOn(gpa: std.mem.Allocator, fb: *fbdev.Fbdev, opts: Options) !*Direct {
        var con: console.Console = .{ .host = opts.host };
        con.prepare(opts.session, opts.tty) catch |e| {
            fb.close();
            return e;
        };
        return finish(gpa, fb, con, opts);
    }

    /// The GPU draws each frame into the buffer of KMS that shows next. It
    /// tries the ways of `GpuWay` in order and takes the first that shows a
    /// frame; the flips, the clock of the frames, and the statistics are
    /// those of KMS. When no way works, KMS has its dumb buffers again, for
    /// the CPU.
    fn attachGpu(d: *Direct, gpa: std.mem.Allocator) !void {
        const k = d.kms.?;
        const v = vulkan.Vulkan.init(gpa, .{}) catch |e| {
            note("vulkan", e, vulkan.reason());
            return e;
        };
        d.vk = v;
        for ([_]GpuWay{ .cma, .dumb, .gpu_export }) |way| {
            if (d.tryWay(way)) {
                d.gpu_way = way;
                return;
            } else |e| {
                note(@tagName(way), e, vulkan.reason());
                d.freeTargets();
                k.cpuBuffers() catch |e2| {
                    d.dropVulkan();
                    return e2;
                };
            }
        }
        d.dropVulkan();
        return error.NoGpuOutput;
    }

    fn tryWay(d: *Direct, way: GpuWay) !void {
        const k = d.kms.?;
        const v = d.vk.?;
        const panel = k.panelSize();
        const turns: u32 = @as(u32, @intFromEnum(k.rotation)) / 90;
        switch (way) {
            .cma, .dumb => {
                const bufs = if (way == .cma) try k.cmaBuffers() else try k.dumbGpuBuffers();
                for (&d.vk_targets, bufs, 0..) |*t, ex, i| {
                    t.* = v.importDmabuf(ex.fd, panel[0], panel[1], ex.stride, turns) catch |e| {
                        for (bufs[i..]) |rest| _ = std.os.linux.close(rest.fd);
                        return e;
                    };
                }
            },
            .gpu_export => {
                var bufs: [2]kms_mod.Kms.GpuBuffer = undefined;
                for (&d.vk_targets, &bufs) |*t, *b| {
                    const x = try v.createExported(panel[0], panel[1], &.{vulkan.drm_mod_linear});
                    x.turns = turns;
                    t.* = x;
                    b.* = .{ .fd = x.fd, .stride = x.stride };
                }
                try k.importGpuBuffers(bufs);
            },
        }
        // A black frame in each buffer and one flip: a way counts only when it shows.
        const size = k.imageSize();
        var sc: Scene = .{};
        sc.reset(size[0], size[1]);
        sc.clear = .{ 0, 0, 0, 1 };
        for (d.vk_targets) |t| {
            v.setTarget(t.?);
            try v.draw(&sc, &d.atlas);
        }
        const timeouts = k.flip_timeouts;
        _ = k.beginGpu();
        try k.showGpu(0);
        _ = k.beginGpu();
        if (k.flip_timeouts != timeouts) return error.FlipTimeout;
    }

    fn freeTargets(d: *Direct) void {
        const v = d.vk orelse return;
        for (&d.vk_targets) |*t| if (t.*) |x| {
            v.destroyTarget(x);
            t.* = null;
        };
    }

    fn dropVulkan(d: *Direct) void {
        d.freeTargets();
        if (d.vk) |v| v.deinit();
        d.vk = null;
        d.gpu_way = null;
    }

    /// After three failed draws of the GPU in a row: the CPU draws from now on.
    fn dropGpu(d: *Direct, e: anyerror) void {
        note("gpu at run time", e, vulkan.reason());
        d.dropVulkan();
        if (d.kms) |k| k.cpuBuffers() catch {};
        d.gpu_size = .{ 0, 0 };
    }

    fn finish(gpa: std.mem.Allocator, fb: *fbdev.Fbdev, con: console.Console, opts: Options) !*Direct {
        return finishOut(gpa, fb, null, con, opts);
    }

    fn finishOut(gpa: std.mem.Allocator, fb: ?*fbdev.Fbdev, k: ?*kms_mod.Kms, con: console.Console, opts: Options) !*Direct {
        var c = con;
        const d = createOut(gpa, fb, k, opts) catch |e| {
            if (fb) |f| f.close();
            if (k) |x| x.close();
            c.text();
            return e;
        };
        // The backend owns the console, the framebuffer, and the input now. `deinit` frees them.
        d.console = c;
        errdefer d.deinit();
        if (opts.input.len == 0) {
            try d.input.discover();
        } else for (opts.input) |path| {
            const fd = try sys.open(path, .{ .ACCMODE = .RDONLY, .NONBLOCK = true });
            d.input.addFd(fd, .keyboard, null) catch |e| {
                _ = std.os.linux.close(fd);
                return e;
            };
        }
        // A failed mode change stops here, before the first frame.
        try d.console.graphics();
        return d;
    }

    /// For tests: a backend on a framebuffer in memory with no device.
    pub fn initMemory(gpa: std.mem.Allocator, fb: *fbdev.Fbdev, opts: Options) !*Direct {
        const d = try create(gpa, fb, opts);
        d.memory_mode = true;
        return d;
    }

    fn create(gpa: std.mem.Allocator, fb: *fbdev.Fbdev, opts: Options) !*Direct {
        return createOut(gpa, fb, null, opts);
    }

    fn createOut(gpa: std.mem.Allocator, fb: ?*fbdev.Fbdev, k: ?*kms_mod.Kms, opts: Options) !*Direct {
        if (!(opts.scale >= 0.25 and opts.scale <= 16)) return error.BadScale;
        const d = try gpa.create(Direct);
        errdefer gpa.destroy(d);
        const size = if (k) |x| x.imageSize() else fb.?.imageSize();
        const rotation = if (k) |x| x.rotation else fb.?.rotation;
        const logical: geom.Size = .{
            .w = @max(num.pxRound(@as(f64, @floatFromInt(size[0])) / opts.scale), 1),
            .h = @max(num.pxRound(@as(f64, @floatFromInt(size[1])) / opts.scale), 1),
        };
        d.* = .{
            .gpa = gpa,
            .fb = fb,
            .kms = k,
            .input = evdev.Input.init(gpa, .{ .rotation = rotation, .debounce_ms = opts.touch_debounce_ms }, logical),
            .scale = opts.scale,
            .frame_clock = opts.frame_clock,
            .atlas = Atlas.init(gpa),
            .threads = @intCast(@min(std.Thread.getCpuCount() catch 1, cpu.max_bands)),
            .gpu_trace = if (opts.gpu_trace) 60 else 0,
        };
        return d;
    }

    pub fn deinit(d: *Direct) void {
        d.console.text();
        d.input.deinit();
        d.events.deinit(d.gpa);
        if (d.image) |im| d.gpa.free(im.pixels);
        if (d.panel) |im| d.gpa.free(im.pixels);
        d.prev_quads.deinit(d.gpa);
        d.atlas.deinit();
        // The GPU lets go of the buffers of KMS before KMS frees them.
        d.dropVulkan();
        if (d.fb) |f| f.close();
        if (d.kms) |k| k.close();
        d.gpa.destroy(d);
    }

    /// "vulkan (cma)", "kms", or "framebuffer", for the log and the statistics.
    pub fn outputName(d: *const Direct) []const u8 {
        if (d.gpu_way) |w| return switch (w) {
            .cma => "vulkan (cma)",
            .dumb => "vulkan (dumb)",
            .gpu_export => "vulkan (gpu export)",
        };
        return if (d.kms != null) "kms" else "framebuffer";
    }

    /// The size of the display in pixels, after the rotation.
    fn outSize(d: *const Direct) [2]u32 {
        return if (d.kms) |k| k.imageSize() else d.fb.?.imageSize();
    }

    pub fn platform(d: *Direct) Platform {
        return .{ .ptr = d, .vtable = &vtable, .live = true, .thread_safe_draw = true };
    }

    const vtable: Platform.VTable = .{
        .name = "direct",
        .deinit = vDeinit,
        .createWindow = vCreateWindow,
        .destroyWindow = vDestroyWindow,
        .setTitle = vSetTitle,
        .requestSize = vRequestSize,
        .setMinSize = vSetMinSize,
        .requestFrame = vRequestFrame,
        .wait = vWait,
        .poll = vPoll,
        .nowUs = vNowUs,
        .target = vTarget,
    };

    fn self(ptr: *anyopaque) *Direct {
        return @ptrCast(@alignCast(ptr));
    }

    fn vDeinit(ptr: *anyopaque) void {
        self(ptr).deinit();
    }

    fn vCreateWindow(ptr: *anyopaque, _: plat.WindowOptions) anyerror!*Window {
        const d = self(ptr);
        if (d.window != null) return error.OnlyOneWindow;
        const w = try d.gpa.create(Window);
        w.* = .{ .size = d.input.size, .scale = d.scale };
        d.window = w;
        return w;
    }

    fn vDestroyWindow(ptr: *anyopaque, w: *Window) void {
        const d = self(ptr);
        if (d.window == w) d.window = null;
        d.gpa.destroy(w);
    }

    fn vSetTitle(_: *anyopaque, _: *Window, _: []const u8) void {}
    fn vSetMinSize(_: *anyopaque, _: *Window, _: geom.Size) void {}
    /// The window has the size of the display, so a request changes nothing.
    fn vRequestSize(_: *anyopaque, _: *Window, _: geom.Size) void {}

    fn vNowUs(_: *anyopaque) i64 {
        var ts: std.os.linux.timespec = undefined;
        _ = std.os.linux.clock_gettime(.MONOTONIC, &ts);
        return @as(i64, ts.sec) * 1_000_000 + @divFloor(@as(i64, ts.nsec), 1000);
    }

    fn nowMs() u64 {
        return @intCast(@max(@divFloor(vNowUs(undefined), 1000), 0));
    }

    fn vRequestFrame(ptr: *anyopaque, _: *Window) void {
        self(ptr).frame_wanted = true;
    }

    /// The time of the next frame. With KMS and a known blank, `lead_us`
    /// before the next blank that it can reach; else 16 666 us after the last.
    fn frameAt(d: *const Direct, now: i64) i64 {
        if (d.kms) |k| if (d.frame_clock == .vblank) {
            const vb = k.vblank_us.load(.acquire);
            if (vb > 0) return kms_mod.frameStart(now, vb, k.period_us.load(.acquire), d.lead_us.load(.monotonic), d.last_frame_us);
        };
        return d.last_frame_us + frame_us;
    }

    /// The start of the wanted frame: computed once, then kept until it runs.
    fn dueAt(d: *Direct, now: i64) i64 {
        if (d.frame_due == null) d.frame_due = d.frameAt(now);
        return d.frame_due.?;
    }

    fn untilFrameUs(d: *Direct) ?i64 {
        if (!d.frame_wanted) return null;
        const now = vNowUs(undefined);
        return @max(d.dueAt(now) - now, 0);
    }

    fn vWait(ptr: *anyopaque, timeout_us: ?i64) void {
        const d = self(ptr);
        var limit = timeout_us;
        if (d.untilFrameUs()) |u| limit = if (limit) |l| @min(l, u) else u;
        if (d.input.nextDueMs()) |due| {
            const left: i64 = @intCast(@min(due -| nowMs(), std.math.maxInt(i32)) * 1000);
            limit = if (limit) |l| @min(l, left) else left;
        }
        if (d.events.items.len > 0) return;
        var fds: evdev.PollSet = undefined;
        const set = d.input.pollFds(&fds);
        const ms: i32 = if (limit) |l| @intCast(@min(@divFloor(l +| 999, 1000), std.math.maxInt(i32))) else -1;
        _ = std.posix.poll(set, ms) catch {};
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const d = self(ptr);
        const win = d.window orelse return;
        try d.input.read(nowMs(), &d.events, win);
        try d.input.tick(nowMs(), &d.events, win);
        if (d.input.has_mouse) {
            d.ptr_x.store(num.pxFloor(@as(f64, d.input.px) * d.scale), .monotonic);
            d.ptr_y.store(num.pxFloor(@as(f64, d.input.py) * d.scale), .monotonic);
        }
        const now = vNowUs(undefined);
        if (d.frame_wanted and now >= d.dueAt(now)) {
            d.frame_wanted = false;
            d.frame_due = null;
            d.last_frame_us = vNowUs(undefined);
            try d.events.append(d.gpa, .{ .frame = .{ .window = win, .time_us = d.last_frame_us } });
        }
        try out.appendSlice(gpa, d.events.items);
        d.events.clearRetainingCapacity();
    }

    fn vTarget(ptr: *anyopaque, _: *Window) Target {
        return .{ .ctx = self(ptr), .draw = drawFrame };
    }

    /// Draws a pointer of 10 by 16 pixels: a white arrow with a black edge.
    /// The pointer covers at most 8 columns and 16 rows from its point.
    const pointer_box = 16;

    pub fn drawPointer(img: Image, x0: i32, y0: i32) void {
        var row: i32 = 0;
        while (row < 16) : (row += 1) {
            const half = @divTrunc(@min(row, 10) * 10, 16) + 1;
            var col: i32 = 0;
            while (col < half + 1) : (col += 1) {
                const x = x0 + col;
                const y = y0 + row;
                if (x < 0 or y < 0 or x >= img.width or y >= img.height) continue;
                const edge = col == 0 or col == half or row == 15;
                const v: u8 = if (edge) 0 else 255;
                const p = img.pixels[(@as(usize, @intCast(y)) * img.width + @as(usize, @intCast(x))) * 4 ..][0..3];
                p[0] = v;
                p[1] = v;
                p[2] = v;
            }
        }
    }

    /// Copies the scene image into a black image of the panel size.
    fn fitToPanel(d: *Direct, size: [2]u32) !Image {
        const need = @as(usize, size[0]) * size[1] * 4;
        if (d.panel == null or d.panel.?.pixels.len != need or d.panel.?.width != size[0]) {
            if (d.panel) |im| d.gpa.free(im.pixels);
            d.panel = null;
            d.panel = .{ .width = size[0], .height = size[1], .pixels = try d.gpa.alloc(u8, need) };
        }
        const dst = d.panel.?;
        const src = d.image.?;
        @memset(dst.pixels, 0);
        const w = @min(src.width, dst.width);
        const h = @min(src.height, dst.height);
        var y: usize = 0;
        while (y < h) : (y += 1) {
            @memcpy(dst.pixels[y * dst.width * 4 ..][0 .. w * 4], src.pixels[y * src.width * 4 ..][0 .. w * 4]);
        }
        return dst;
    }

    /// Runs on the render thread: applies the atlas patches, draws the scene with the CPU
    /// renderer, and writes the changed rows to the panel.
    /// The lead: the time of this frame from its start, without the wait for
    /// a flip, with a margin. It grows at once and shrinks by an eighth of the gap.
    /// The first frames lay out the whole scene, and say nothing of the rest.
    fn learnLead(d: *Direct, k: *const kms_mod.Kms, frame: *const Frame) void {
        if (d.frames < 3) return;
        const busy = vNowUs(undefined) - frame.time_us - k.waited_us;
        const period = k.period_us.load(.monotonic);
        const want = std.math.clamp(@divTrunc(busy * 5, 4) + 1500, 2000, @max(period - 1000, 2000));
        const old = d.lead_us.load(.monotonic);
        d.lead_us.store(if (want > old) want else old - @max(@divTrunc(old - want, 8), 50), .monotonic);
    }

    fn drawGpu(d: *Direct, v: *vulkan.Vulkan, k: *kms_mod.Kms, frame: *const Frame) !void {
        const t0 = vNowUs(undefined);
        const sc = &frame.scene;
        var damage: renderer.Damage = .{};
        if (d.gpu_size[0] != sc.width or d.gpu_size[1] != sc.height or !std.mem.eql(f32, &d.prev_clear, &sc.clear)) {
            damage.add(.{ 0, 0, @intCast(sc.width), @intCast(sc.height) });
        } else {
            renderer.sceneDamage(d.prev_quads.items, sc.quads.items, sc.width, sc.height, &damage);
            renderer.patchDamage(sc.quads.items, frame.patches.items, sc.width, sc.height, &damage);
        }
        try d.prev_quads.resize(d.gpa, sc.quads.items.len);
        @memcpy(d.prev_quads.items, sc.quads.items);
        d.prev_clear = sc.clear;
        d.gpu_size = .{ sc.width, sc.height };
        if (d.gpu_trace > 0 and frame.input_us != 0) {
            d.gpu_trace -= 1;
            std.debug.print("gpu frame {d}: quads {d} hash {x}, patches {d}, last wait {d} us, damage {d}:", .{ d.frames, sc.quads.items.len, std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(sc.quads.items)) & 0xffffff, frame.patches.items.len, k.waited_us, damage.n });
            for (damage.items()) |r| std.debug.print(" {d},{d}-{d},{d}", .{ r[0], r[1], r[2], r[3] });
            std.debug.print(", last {d}\n", .{d.gpu_last.n});
        }
        if (damage.n == 0 and d.frames >= 2) {
            // Nothing changed: no draw and no flip.
            d.frames += 1;
            return;
        }
        var both = damage;
        for (d.gpu_last.items()) |r| both.add(r);
        d.gpu_last = damage;
        const i = k.beginGpu();
        const t1 = vNowUs(undefined);
        v.setTarget(d.vk_targets[i].?);
        try v.drawDamage(sc, &d.atlas, both.items());
        try k.showGpu(frame.input_us);
        d.learnLead(k, frame);
        const at = d.part_count % d.part_us[0].len;
        d.part_us[0][at] = vNowUs(undefined) - t1;
        d.part_us[1][at] = t1 - t0;
        d.part_us[2][at] = 0;
        d.part_count += 1;
        d.frames += 1;
    }

    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const d: *Direct = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try d.atlas.applyPatch(p);
        if (d.vk) |v| if (d.kms) |k| {
            // The GPU draws the damage, turned, into the buffer of KMS that flips next.
            d.drawGpu(v, k, frame) catch |e| {
                d.gpu_fails += 1;
                if (d.gpu_fails >= 3) d.dropGpu(e);
                return e;
            };
            d.gpu_fails = 0;
            return;
        };
        const s = &frame.scene;
        const need = @as(usize, s.width) * s.height * 4;
        const px = d.ptr_x.load(.monotonic);
        // Only the damage draws again: the quads that changed since the last
        // frame and those that read a changed patch of the atlas, and the box
        // of the pointer of the last frame when it moved. A new size or a new
        // clear color draws all.
        var damage: renderer.Damage = .{};
        const whole: renderer.Rect = .{ 0, 0, @intCast(s.width), @intCast(s.height) };
        if (d.image == null or d.image.?.pixels.len != need or d.image.?.width != s.width) {
            if (d.image) |im| d.gpa.free(im.pixels);
            d.image = null;
            d.image = .{ .width = s.width, .height = s.height, .pixels = try d.gpa.alloc(u8, need) };
            damage.add(whole);
        } else if (!std.mem.eql(f32, &d.prev_clear, &s.clear)) {
            damage.add(whole);
        } else {
            renderer.sceneDamage(d.prev_quads.items, s.quads.items, s.width, s.height, &damage);
            renderer.patchDamage(s.quads.items, frame.patches.items, s.width, s.height, &damage);
            const py = d.ptr_y.load(.monotonic);
            const old = d.ptr_drawn;
            if (old[0] >= 0 and (old[0] != px or old[1] != py)) {
                const box: renderer.Rect = .{ @max(old[0], 0), @max(old[1], 0), @min(old[0] + pointer_box, whole[2]), @min(old[1] + pointer_box, whole[3]) };
                if (box[0] < box[2] and box[1] < box[3]) damage.add(box);
            }
        }
        try d.prev_quads.resize(d.gpa, s.quads.items.len);
        @memcpy(d.prev_quads.items, s.quads.items);
        d.prev_clear = s.clear;
        const size = d.outSize();
        const t0 = vNowUs(undefined);
        for (damage.items()) |r| {
            // A large damage draws in bands on several threads.
            const area: u64 = @as(u64, @intCast(r[2] - r[0])) * @as(u64, @intCast(r[3] - r[1]));
            cpu.renderBands(s, &d.atlas, &d.image.?, r, if (area >= 128 * 1024) d.threads else 1);
        }
        const t1 = vNowUs(undefined);
        var moved = false;
        if (px >= 0) {
            const py = d.ptr_y.load(.monotonic);
            drawPointer(d.image.?, px, py);
            moved = d.ptr_drawn[0] != px or d.ptr_drawn[1] != py;
            d.ptr_drawn = .{ px, py };
        }
        if (d.gpu_trace > 0 and frame.input_us != 0) {
            d.gpu_trace -= 1;
            std.debug.print("cpu frame {d}: quads {d} hash {x}, px {d}, moved {}, damage {d}:", .{ d.frames, s.quads.items.len, std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(s.quads.items)) & 0xffffff, px, moved, damage.n });
            for (damage.items()) |r| std.debug.print(" {d},{d}-{d},{d}", .{ r[0], r[1], r[2], r[3] });
            std.debug.print("\n", .{});
        }
        if (damage.n == 0 and !moved and d.frames >= 2) {
            // Nothing changed: no write and no flip. An input of this frame showed nothing.
            d.last_rows = 0;
            d.frames += 1;
            return;
        }
        // A scene of another size (a scale that does not divide the panel) is cut or padded with black.
        var shown = d.image.?;
        if (s.width != size[0] or s.height != size[1]) shown = try d.fitToPanel(size);
        if (d.kms) |k| {
            d.last_rows = try k.present(shown, frame.input_us);
            d.learnLead(k, frame);
        } else d.last_rows = d.fb.?.present(shown);
        const t2 = vNowUs(undefined);
        const waited = if (d.kms) |k| k.waited_us else 0;
        const at = d.part_count % d.part_us[0].len;
        d.part_us[0][at] = t1 - t0;
        d.part_us[1][at] = waited;
        d.part_us[2][at] = t2 - t1 - waited;
        d.part_count += 1;
        d.rows_sum += d.last_rows;
        d.frames += 1;
    }
};

test "direct: the options have the defaults of the task" {
    const o: Options = .{};
    try std.testing.expectEqual(Output.auto, o.output);
    try std.testing.expectEqualStrings("/dev/fb0", o.fb_device);
}
