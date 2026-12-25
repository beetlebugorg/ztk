//! The direct backend: the display of a Linux device with no display
//! server, drawn with the CPU renderer, or with Vulkan (`Renderer`). On KMS
//! the GPU draws into two images that the screen shows in turn, turned by
//! the rotation of the screen, with no copy; elsewhere it draws into an
//! offscreen image that is read back. The output is a connector of a DRM
//! card through KMS (`Kms`: any HDMI or DSI port, a flip at each vertical
//! blank), or the kernel framebuffer (`Fbdev`); `auto` tries KMS first.
//! The rows that changed go to the display. The input comes from the
//! event devices (`Input`). The framebuffer has no
//! frame signal, so `requestFrame` gives a `frame` event 16 666
//! microseconds after the last one, and the wait of the backend is the
//! timer. With no request, no timer runs. One window exists. It has the
//! display size after the rotation, divided by the scale. A swapchain on a
//! display plane (`VK_KHR_display`) is not used: the images of the GPU on
//! KMS give the same frames with the flips and the clock of KMS (ztk#1338).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const sys = @import("../sys/linux.zig");
const fbdev = @import("fbdev.zig");
const kms_mod = @import("kms.zig");
const console = @import("console.zig");
const num = @import("../base/num.zig");
const evdev = @import("evdev.zig");
const cpu = @import("../render/cpu.zig");
const renderer = @import("../render/renderer.zig");
const Image = renderer.Image;
const vk_on = @import("build_options").vulkan;
const vulkan = if (vk_on) @import("../render/vulkan.zig") else @import("../render/vulkan_off.zig");
const Quad = @import("../scene.zig").Quad;
const Scene = @import("../scene.zig").Scene;
const Frame = @import("../scene.zig").Frame;
const Target = @import("../render/thread.zig").Target;
const Atlas = @import("../text/atlas.zig").Atlas;
const Platform = plat.Platform;
const Window = plat.Window;
const Event = event.Event;

/// The output. `vulkan` is KMS, where the GPU draws into the images that the
/// screen shows, turned by the rotation; `init` fails when the GPU cannot.
/// `auto` is KMS, else the framebuffer.
pub const Output = enum { auto, vulkan, kms, framebuffer };
/// What draws the scene. `cpu` uses the CPU renderer. `auto` uses the GPU on
/// KMS when the screen takes the images of the GPU, else the CPU renderer.
/// `vulkan` draws on the GPU, into the images of the screen on KMS, else
/// into an offscreen image whose pixels are read back into the image of the
/// output. When Vulkan cannot start, the CPU renderer draws and
/// `Direct.gpu_note` has the cause.
pub const Renderer = enum { auto, cpu, vulkan };
/// What starts a frame with KMS: the vertical blank (the default), or a
/// timer of 16 666 us, as the framebuffer does (for a driver with wrong times of a flip).
pub const FrameClock = enum { vblank, timer };
pub const Rotation = fbdev.Rotation;

pub const Options = struct {
    output: Output = .auto,
    renderer: Renderer = .auto,
    /// The Vulkan loader of `renderer = .vulkan`. Tests give another name.
    vulkan_library: []const u8 = "libvulkan.so.1",
    fb_device: []const u8 = "/dev/fb0",
    /// The connector of the KMS output, as `HDMI-A-1`. Null: the first that is connected.
    connector: ?[]const u8 = null,
    frame_clock: FrameClock = .vblank,
    rotation: ?Rotation = null,
    scale: f32 = 1,
    /// True: `--scale` was not given, and a display that gives its size in
    /// millimetres sets the scale (`kms.autoScale`).
    scale_auto: bool = false,
    /// The input devices. Empty: find them in /dev/input.
    input: []const []const u8 = &.{},
    /// Null: 150 ms for a touch panel with no slots (resistive), else 0.
    touch_debounce_ms: ?u32 = null,
    /// The turn of the touch panel against the display, added to `rotation`
    /// (`--touch-rotate`): a panel whose touch layer is mounted turned.
    touch_rotation: Rotation = .r0,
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
};

const frame_us: i64 = 16_666;

pub const Direct = struct {
    gpa: std.mem.Allocator,
    /// The output: the framebuffer, or KMS when `kms` is set (then `fb` is null).
    fb: ?*fbdev.Fbdev,
    kms: ?*kms_mod.Kms = null,
    input: evdev.Input,
    console: console.Console = .{},
    window: ?*Window = null,
    /// The size of the screen in logical pixels: the image of the output,
    /// turned, over the scale (`winfo screenwidth`).
    logical: geom.Size,
    scale: f32,
    events: std.ArrayListUnmanaged(Event) = .empty,
    /// The eventfd of `vWake` (ztk#2439): another thread writes it, and
    /// `vWait` polls it with the input devices, so the wait ends at once.
    /// -1 when the kernel gave none: the loop then ends each wait after 5 ms.
    wake_fd: i32 = -1,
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
    /// The last frame had a map (CSS `transform`).
    prev_mapped: bool = false,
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
    /// The cursor of the window is `none` (a kiosk on a touch panel): the
    /// frames draw no pointer.
    ptr_hidden: bool = false,
    touch_only: bool = true,
    memory_mode: bool = false,
    /// The Vulkan renderer and its offscreen image, for `Renderer.vulkan`. The render thread uses them.
    gpu: if (vk_on) ?*vulkan.Vulkan else void = if (vk_on) null else {},
    /// The GPU draws. The UI thread reads it, and the render thread clears
    /// it when a draw fails, so a frame with a map can still come after.
    gpu_on: std.atomic.Value(bool) = .init(false),
    gpu_target: if (vk_on) ?*vulkan.Target else void = if (vk_on) null else {},
    /// With KMS: two targets of the GPU that the screen shows in turn, with
    /// no copy, and their framebuffers. The GPU draws into the one that is
    /// not shown. Each target keeps what it holds, so only the damage draws.
    scan: if (vk_on) [2]?*vulkan.Target else void = if (vk_on) .{ null, null } else {},
    scan_fb: [2]u32 = .{ 0, 0 },
    scan_back: u1 = 0,
    /// The screen took no image of the GPU: the GPU draws to `gpu_target`
    /// and the rows are copied to the screen.
    scan_off: bool = false,
    /// Frames that the screen showed from the GPU with no copy.
    scan_frames: u64 = 0,
    /// Why the CPU renderer draws when `Renderer.vulkan` was asked for: one line, or empty.
    gpu_note: []const u8 = "",
    gpu_note_buf: [256]u8 = undefined,

    /// Checks that no display server or other VT owns the display, and then opens
    /// the framebuffer and the input devices. It fails closed: the checks run before
    /// any device of the framebuffer or of the input opens. No test calls it with the real host.
    pub fn init(gpa: std.mem.Allocator, opts: Options) !*Direct {
        if (!opts.unsafe_test_device) return error.DirectNotEnabled;
        var con: console.Console = .{ .host = opts.host };
        try con.prepare(opts.session, opts.tty);
        if (opts.output == .kms or opts.output == .vulkan or (opts.output == .auto and opts.fb_host == &fbdev.real_host)) {
            if (kms_mod.Kms.open(gpa, opts.connector, opts.rotation)) |k| {
                return finishOut(gpa, null, k, con, opts);
            } else |e| if (opts.output != .auto or opts.connector != null) {
                con.text();
                return e;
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
            // The touch panel of this screen only: the one on its bus or
            // the one whose ranges fit its size.
            if (k) |x| d.input.touch_bus = evdev.busOfConnector(x.name()) else if (opts.connector) |name| d.input.touch_bus = evdev.busOfConnector(name);
            try d.input.discover();
        } else for (opts.input) |path| {
            d.input.addPath(path) catch |e| {
                // The tests of a failed add check the error; the build
                // runner of Zig fails a test that writes to stderr.
                if (!@import("builtin").is_test) std.debug.print("ztk: cannot use the input {s}: {s}\n", .{ path, @errorName(e) });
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
        const scale: f32 = if (opts.scale_auto) (if (k) |x| kms_mod.autoScale(x.width, x.mm[0]) else 1) else opts.scale;
        if (!(scale >= 0.25 and scale <= 16)) return error.BadScale;
        const d = try gpa.create(Direct);
        errdefer gpa.destroy(d);
        const size = if (k) |x| x.imageSize() else fb.?.imageSize();
        const native: [2]u32 = if (k) |x| .{ x.width, x.height } else .{ fb.?.width, fb.?.height };
        const rotation = if (k) |x| x.rotation else fb.?.rotation;
        const logical: geom.Size = .{
            .w = @max(num.pxRound(@as(f64, @floatFromInt(size[0])) / scale), 1),
            .h = @max(num.pxRound(@as(f64, @floatFromInt(size[1])) / scale), 1),
        };
        var input = evdev.Input.init(gpa, .{ .rotation = addRotation(rotation, opts.touch_rotation), .debounce_ms = opts.touch_debounce_ms }, logical);
        input.output_px = native;
        d.* = .{
            .gpa = gpa,
            .fb = fb,
            .kms = k,
            .input = input,
            .logical = logical,
            .scale = scale,
            .frame_clock = opts.frame_clock,
            .atlas = Atlas.init(gpa),
            .threads = @intCast(@min(std.Thread.getCpuCount() catch 1, cpu.max_bands)),
        };
        d.wake_fd = openWake();
        // On KMS, `Output.vulkan` and the auto renderer want the GPU to
        // draw into the images that the screen shows. The auto renderer
        // takes the CPU when that does not work: a read back of each frame
        // costs more than the CPU renderer saves (ztk#1338).
        const scan_wanted = k != null and opts.renderer != .cpu and (opts.output == .vulkan or opts.renderer == .auto);
        if (opts.renderer == .vulkan or scan_wanted) d.startGpu(opts.vulkan_library);
        if (scan_wanted) d.startScan() catch |e| {
            if (opts.output == .vulkan) {
                std.debug.print("ztk: --output vulkan: {s}: {s}\n", .{ @errorName(e), d.gpu_note });
                d.endGpu();
                gpa.destroy(d);
                return error.VulkanOutputNotAvailable;
            }
            if (opts.renderer == .auto) d.endGpu();
        };
        return d;
    }

    /// Makes the two images of the GPU that KMS shows, for `Output.vulkan`
    /// and the auto renderer. On an error `gpu_note` has the cause.
    fn startScan(d: *Direct) !void {
        if (!vk_on) return error.NoVulkan;
        const v = d.gpu orelse return error.NoVulkan;
        d.makeScan(v, d.kms.?) catch |e| {
            d.setNote("{s}: the screen takes no image of the GPU: {s}", .{ v.deviceName(), @errorName(e) });
            d.dropScan(v);
            return e;
        };
    }

    /// Closes the GPU: the CPU renderer draws.
    fn endGpu(d: *Direct) void {
        if (!vk_on) return;
        const v = d.gpu orelse return;
        if (d.gpu_target) |t| v.destroyTarget(t);
        d.gpu_target = null;
        d.dropScan(v);
        v.deinit();
        d.gpu = null;
        d.gpu_on.store(false, .release);
    }

    fn setNote(d: *Direct, comptime fmt: []const u8, args: anytype) void {
        d.gpu_note = std.fmt.bufPrint(&d.gpu_note_buf, fmt, args) catch &d.gpu_note_buf;
    }

    /// Opens Vulkan and keeps it when the device can draw. Else the CPU
    /// renderer draws, and `gpu_note` has the cause.
    fn startGpu(d: *Direct, library: []const u8) void {
        if (!vk_on) return d.setNote("{s}", .{vulkan.reason()});
        const v = vulkan.Vulkan.init(d.gpa, .{ .library_name = library }) catch |e| {
            const r = vulkan.reason();
            if (r.len > 0) return d.setNote("Vulkan: {s}: {s}", .{ @errorName(e), r });
            return d.setNote("Vulkan: {s}", .{@errorName(e)});
        };
        // A device can start and still fail to make an image: probe with a small one.
        const probe = v.createOffscreen(16, 16) catch |e| {
            d.setNote("{s}: cannot make an image: {s}", .{ v.deviceName(), @errorName(e) });
            v.deinit();
            return;
        };
        v.destroyTarget(probe);
        d.gpu = v;
        d.gpu_on.store(true, .release);
    }

    /// Stops the GPU path after a failed draw. The next frames use the CPU renderer.
    fn stopGpu(d: *Direct, e: anyerror) void {
        if (!vk_on) return;
        const v = d.gpu orelse return;
        d.setNote("a Vulkan draw failed: {s}", .{@errorName(e)});
        std.debug.print("ztk: a Vulkan draw failed: {s}; the CPU renderer draws\n", .{@errorName(e)});
        _ = v;
        d.endGpu();
        d.scan_off = true;
    }

    /// Frees the targets of `scan`. Their framebuffers stay with KMS, which
    /// frees them at its close: one may be on the screen.
    fn dropScan(d: *Direct, v: *vulkan.Vulkan) void {
        for (&d.scan) |*t| if (t.*) |tg| {
            v.destroyTarget(tg);
            t.* = null;
        };
    }

    /// True when the GPU can draw S straight into the image that the screen
    /// shows: KMS, a scene of the size of the mode after the rotation, and
    /// no pointer, which the CPU draws. The targets have the size of the
    /// mode, and the GPU turns the scene by the rotation of the screen.
    /// Makes the two targets the first time.
    fn scanReady(d: *Direct, v: *vulkan.Vulkan, k: *kms_mod.Kms, s: *const Scene, px: i32) bool {
        const size = k.imageSize();
        if (d.scan_off or px >= 0 or s.width != size[0] or s.height != size[1]) return false;
        if (d.scan[0] != null) return true;
        d.makeScan(v, k) catch |e| return d.noScan(v, e);
        return true;
    }

    /// Makes the two targets of `scan` and their framebuffers on K.
    fn makeScan(d: *Direct, v: *vulkan.Vulkan, k: *kms_mod.Kms) !void {
        for (&d.scan, &d.scan_fb) |*t, *fb| {
            const tg = try v.createExported(k.width, k.height, &.{});
            tg.turns = @as(u32, @backingInt(k.rotation)) / 90;
            t.* = tg;
            fb.* = try k.importFb(tg.fd, tg.width, tg.height, vulkan.drm_format_xbgr8888, tg.stride, tg.offset, tg.modifier);
        }
    }

    fn noScan(d: *Direct, v: *vulkan.Vulkan, e: anyerror) bool {
        std.debug.print("ztk: the screen does not show an image of the GPU ({s}): the rows are copied\n", .{@errorName(e)});
        d.dropScan(v);
        d.scan_off = true;
        return false;
    }

    /// Draws the scene on the GPU and reads into `d.image` the pixels that
    /// changed: the target keeps what it holds, so only the damage draws.
    fn drawGpu(d: *Direct, v: *vulkan.Vulkan, s: *const Scene) !void {
        if (d.gpu_target) |t| if (t.width != s.width or t.height != s.height) {
            v.destroyTarget(t);
            d.gpu_target = null;
        };
        if (d.gpu_target == null) d.gpu_target = try v.createOffscreen(s.width, s.height);
        v.setTarget(d.gpu_target.?);
        try v.draw(s, &d.atlas);
        try v.readDamage(d.gpu_target.?, &d.image.?);
    }

    pub fn deinit(d: *Direct) void {
        d.console.text();
        if (vk_on) if (d.gpu) |v| {
            if (d.gpu_target) |t| v.destroyTarget(t);
            d.dropScan(v);
            v.deinit();
        };
        d.input.deinit();
        if (d.wake_fd >= 0) _ = std.os.linux.close(d.wake_fd);
        d.events.deinit(d.gpa);
        if (d.image) |im| d.gpa.free(im.pixels);
        if (d.panel) |im| d.gpa.free(im.pixels);
        d.prev_quads.deinit(d.gpa);
        d.atlas.deinit();
        if (d.fb) |f| f.close();
        if (d.kms) |k| k.close();
        d.gpa.destroy(d);
    }

    /// "kms" or "framebuffer", for the log and the statistics.
    pub fn outputName(d: *const Direct) []const u8 {
        return if (d.kms != null) "kms" else "framebuffer";
    }

    /// "vulkan" when the GPU draws, else "cpu".
    pub fn rendererName(d: *const Direct) []const u8 {
        if (vk_on) if (d.gpu != null) return "vulkan";
        return "cpu";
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
        .setCursor = vSetCursor,
        .wait = vWait,
        .wake = vWake,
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

    /// The cursor `none` hides the pointer: the next frame draws the scene
    /// in its box. Each other shape shows the arrow.
    fn vSetCursor(ptr: *anyopaque, _: *Window, shape: plat.Cursor) void {
        const d = self(ptr);
        const hide = shape == .none;
        if (hide == d.ptr_hidden) return;
        d.ptr_hidden = hide;
        if (hide) {
            d.ptr_x.store(-1, .monotonic);
            d.ptr_y.store(-1, .monotonic);
        } else d.storePointer();
        d.frame_wanted = true;
    }

    /// Gives the render thread the place of the mouse, or none.
    fn storePointer(d: *Direct) void {
        if (!d.input.has_mouse or d.ptr_hidden) return;
        d.ptr_x.store(num.pxFloor(@as(f64, d.input.px) * d.scale), .monotonic);
        d.ptr_y.store(num.pxFloor(@as(f64, d.input.py) * d.scale), .monotonic);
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
        var fds: [evdev.max_devices + 1]std.posix.pollfd = undefined;
        var n = d.input.pollFds(fds[0..evdev.max_devices]).len;
        if (d.wake_fd >= 0) {
            fds[n] = .{ .fd = d.wake_fd, .events = std.posix.POLL.IN, .revents = 0 };
            n += 1;
        }
        const ms: i32 = if (limit) |l| @intCast(@min(@divFloor(l +| 999, 1000), std.math.maxInt(i32))) else -1;
        _ = std.posix.poll(fds[0..n], ms) catch {};
        drainWake(d.wake_fd);
    }

    /// Ends the current or the next `vWait`. Safe from any thread: it only
    /// adds 1 to the counter of the eventfd.
    fn vWake(ptr: *anyopaque) void {
        const fd = self(ptr).wake_fd;
        if (fd < 0) return;
        const one: u64 = 1;
        _ = std.os.linux.write(fd, std.mem.asBytes(&one), 8);
    }

    fn openWake() i32 {
        const rc = std.os.linux.eventfd(0, std.os.linux.EFD.CLOEXEC | std.os.linux.EFD.NONBLOCK);
        const fd: isize = @bitCast(rc);
        return if (fd < 0) -1 else @intCast(fd);
    }

    /// Reads the counter to zero, so the next wait blocks again.
    fn drainWake(fd: i32) void {
        if (fd < 0) return;
        var n: u64 = 0;
        _ = std.os.linux.read(fd, std.mem.asBytes(&n), 8);
    }

    fn vPoll(ptr: *anyopaque, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Event)) anyerror!void {
        const d = self(ptr);
        const win = d.window orelse return;
        try d.input.read(nowMs(), &d.events, win);
        try d.input.tick(nowMs(), &d.events, win);
        d.storePointer();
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
        const d = self(ptr);
        // The GPU maps the quads of a `transform` (ztk#2508). The CPU
        // renderer gets pictures of the layers: it then draws only the
        // damage, and a scene with a map draws each pixel.
        return .{ .ctx = d, .draw = drawFrame, .maps = d.gpu_on.load(.acquire) };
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

    /// The lead: the time of this frame from its start, without the wait for
    /// a flip, with a margin. It grows at once and shrinks by an eighth of the gap.
    /// The first frames lay out the whole scene, and say nothing of the rest.
    fn noteLead(d: *Direct, k: *kms_mod.Kms, frame: *const Frame) void {
        if (d.frames < 3) return;
        const busy = vNowUs(undefined) - frame.time_us - k.waited_us;
        const period = k.period_us.load(.monotonic);
        const want = std.math.clamp(@divTrunc(busy * 5, 4) + 1500, 2000, @max(period - 1000, 2000));
        const old = d.lead_us.load(.monotonic);
        d.lead_us.store(if (want > old) want else old - @max(@divTrunc(old - want, 8), 50), .monotonic);
    }

    /// Runs on the render thread: applies the atlas patches, draws the scene with the CPU
    /// renderer, and writes the changed rows to the panel.
    fn drawFrame(ctx: *anyopaque, frame: *const Frame) anyerror!void {
        const d: *Direct = @ptrCast(@alignCast(ctx));
        for (frame.patches.items) |p| try d.atlas.applyPatch(p);
        var flat_quads: Scene.Flat = .{};
        defer flat_quads.deinit(d.gpa);
        const flat = try frame.scene.flattened(d.gpa, &flat_quads);
        // The CPU renderer reads the flat list. The GPU gets the scene of the
        // frame: it maps a quad with the table of the nodes.
        const s = &flat;
        const need = @as(usize, s.width) * s.height * 4;
        const px = d.ptr_x.load(.monotonic);
        // Only the damage draws again: the quads that changed since the last
        // frame and those that read a changed patch of the atlas, and the box
        // of the pointer of the last frame when it moved. A new size, a new
        // clear color, or a map, now or in the last frame, draws all.
        const mapped = s.hasXforms();
        var damage: renderer.Damage = .{};
        const whole: renderer.Rect = .{ 0, 0, @intCast(s.width), @intCast(s.height) };
        if (d.image == null or d.image.?.pixels.len != need or d.image.?.width != s.width) {
            if (d.image) |im| d.gpa.free(im.pixels);
            d.image = null;
            d.image = .{ .width = s.width, .height = s.height, .pixels = try d.gpa.alloc(u8, need) };
            damage.add(whole);
        } else if (mapped or d.prev_mapped or !std.mem.eql(f32, &d.prev_clear, &s.clear)) {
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
        d.prev_mapped = mapped;
        const size = d.outSize();
        const t0 = vNowUs(undefined);
        // A frame that draws nothing leaves the changed pixels for the next one.
        if (vk_on and damage.n > 0) if (d.gpu) |v| v.syncExternals(&d.atlas);
        // The GPU draws into the image that the screen shows next: no copy.
        if (vk_on) if (d.gpu) |v| if (d.kms) |k| if (d.scanReady(v, k, s, px)) {
            if (damage.n == 0 and d.frames >= 2) {
                d.last_rows = 0;
                d.frames += 1;
                return;
            }
            // The flip under way ends first: until then the target drawn
            // two frames ago may be on the screen.
            k.waitShown();
            const i = d.scan_back;
            v.setTarget(d.scan[i].?);
            if (v.draw(&frame.scene, &d.atlas)) {
                const t1 = vNowUs(undefined);
                try k.showFb(d.scan_fb[i], frame.input_us);
                d.ptr_drawn = .{ -1, -1 };
                d.scan_back ^= 1;
                d.scan_frames += 1;
                d.noteLead(k, frame);
                const at = d.part_count % d.part_us[0].len;
                d.part_us[0][at] = t1 - t0 - k.waited_us;
                d.part_us[1][at] = k.waited_us;
                d.part_us[2][at] = vNowUs(undefined) - t1;
                d.part_count += 1;
                d.last_rows = 0;
                d.frames += 1;
                return;
            } else |e| {
                d.stopGpu(e);
                damage = .{};
                damage.add(whole);
            }
        };
        var on_gpu = false;
        if (vk_on) if (d.gpu) |v| {
            // The GPU draws the whole scene, and only when something changed.
            if (damage.n == 0) {
                on_gpu = true;
            } else if (d.drawGpu(v, &frame.scene)) {
                on_gpu = true;
            } else |e| {
                d.stopGpu(e);
                damage = .{};
                damage.add(whole);
            }
            // The image keeps the pointer of the last frame where the GPU
            // drew nothing: its box comes back from the target.
            const old = d.ptr_drawn;
            if (on_gpu and d.gpu_target != null and old[0] >= 0 and (old[0] != px or old[1] != d.ptr_y.load(.monotonic))) {
                const box: renderer.Rect = .{ old[0], old[1], old[0] + pointer_box, old[1] + pointer_box };
                d.gpu.?.readBoxes(d.gpu_target.?, &d.image.?, &.{box}) catch |e| d.stopGpu(e);
                if (d.gpu == null) {
                    on_gpu = false;
                    damage = .{};
                    damage.add(whole);
                }
            }
        };
        if (!on_gpu and mapped) {
            cpu.renderLayers(s, &d.atlas, &d.image.?);
        } else if (!on_gpu) {
            for (damage.items()) |r| {
                // A large damage draws in bands on several threads.
                const area: u64 = @as(u64, @intCast(r[2] - r[0])) * @as(u64, @intCast(r[3] - r[1]));
                cpu.renderBands(s, &.{}, &d.atlas, &d.image.?, r, if (area >= 128 * 1024) d.threads else 1);
            }
        }
        const t1 = vNowUs(undefined);
        var moved = false;
        if (px >= 0) {
            const py = d.ptr_y.load(.monotonic);
            drawPointer(d.image.?, px, py);
            moved = d.ptr_drawn[0] != px or d.ptr_drawn[1] != py;
            d.ptr_drawn = .{ px, py };
        } else if (d.ptr_drawn[0] >= 0) {
            // The pointer was hidden: the damage drew its old box again.
            moved = true;
            d.ptr_drawn = .{ -1, -1 };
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
            d.noteLead(k, frame);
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

/// The sum of two turns.
pub fn addRotation(a: Rotation, b: Rotation) Rotation {
    const deg = (@backingInt(a) + @backingInt(b)) % 360;
    return @fromBackingInt(@intCast(deg));
}

test "direct: a touch rotation adds to the rotation of the display" {
    try std.testing.expectEqual(Rotation.r90, addRotation(.r270, .r180));
    try std.testing.expectEqual(Rotation.r180, addRotation(.r0, .r180));
    try std.testing.expectEqual(Rotation.r0, addRotation(.r90, .r270));
}

/// `ztk direct list`: the screens of the cards and the input devices, with a
/// command for each connected screen. It sets no mode and grabs no device.
pub fn list(gpa: std.mem.Allocator, out: *std.Io.Writer) !void {
    var scr: std.ArrayListUnmanaged(kms_mod.Screen) = .empty;
    defer scr.deinit(gpa);
    try kms_mod.screens(gpa, &scr);
    try out.writeAll("Screens\n");
    if (scr.items.len == 0) try out.writeAll("  none: no card in /dev/dri, or no access (the group video)\n");
    for (scr.items) |*s| {
        try out.print("  {s:<10} card{d}  ", .{ s.name(), s.card });
        if (!s.connected) {
            try out.writeAll("not connected\n");
            continue;
        }
        try out.print("{d}x{d} {d} Hz", .{ s.width, s.height, s.hz });
        if (s.mm[0] > 0) {
            try out.print(", {d}x{d} mm, scale {d}", .{ s.mm[0], s.mm[1], kms_mod.autoScale(s.width, s.mm[0]) });
        } else try out.writeAll(", no size (scale 1)");
        try out.print(", touch on {s}\n", .{if (evdev.busOfConnector(s.name())) |b| @tagName(b) else "any bus"});
    }
    try out.writeAll("Input devices\n");
    var any = false;
    var n: u32 = 0;
    while (n < evdev.max_devices) : (n += 1) {
        const kind = evdev.Input.kindOfEvent(n) catch continue;
        var p: [64]u8 = undefined;
        var buf: [128]u8 = undefined;
        const name = readText(try std.fmt.bufPrint(&p, "/sys/class/input/event{d}/device/name", .{n}), &buf);
        try out.print("  /dev/input/event{d:<3} {s:<8} {s:<5} {s}", .{ n, @tagName(kind), @tagName(evdev.busOf(n)), name });
        if (evdev.Input.eventRanges(n)) |r| {
            try out.print("  x {d}..{d}, y {d}..{d}", .{ r[0].min, r[0].max, r[1].min, r[1].max });
        }
        try out.writeAll("\n");
        any = true;
    }
    if (!any) try out.writeAll("  none: no device in /dev/input, or no access (the group input)\n");
    try out.writeAll("Commands (each takes the touch panel whose bus and ranges fit its screen; --input DEVICE chooses one)\n");
    var first = true;
    for (scr.items) |*s| {
        if (!s.connected) continue;
        try out.print("  ztk --direct --direct-unsafe-test-device --connector {s}{s} app.tcl\n", .{ s.name(), if (first) "" else " --tty none" });
        first = false;
    }
}

fn readText(path: []const u8, buf: []u8) []const u8 {
    const fd = sys.open(path, .{ .ACCMODE = .RDONLY }) catch return "?";
    defer _ = std.os.linux.close(fd);
    const len = std.posix.read(fd, buf) catch return "?";
    return std.mem.trim(u8, buf[0..len], " \n");
}
