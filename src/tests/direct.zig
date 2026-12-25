//! Tests of the direct backend on a framebuffer in memory and on pipes in
//! place of the input devices. No test opens a real display or a real
//! input device.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const direct = @import("../platform/direct.zig");
const fbdev = @import("../platform/fbdev.zig");
const sys = @import("../sys/linux.zig");
const cpu = @import("../render/cpu.zig");
const Image = @import("../render/renderer.zig").Image;
const atlas_mod = @import("../text/atlas.zig");
const scene_mod = @import("../scene.zig");
const external = @import("../text/external.zig");
const build_options = @import("build_options");
const t = std.testing;

const World = struct {
    it: ztcl.Interp,
    mem: []u8,
    fb: *fbdev.Fbdev,
    be: *direct.Direct,
    app: *App,
    pipe_kbd: [2]i32,
    pipe_touch: [2]i32,

    fn init(w: *World) !void {
        // A tap ends at once: the debounce has its own tests (evdev.zig).
        try w.initWith(.{ .touch_debounce_ms = 0 });
    }

    fn initWith(w: *World, opts: direct.Options) !void {
        const pw: u32 = 480;
        const ph: u32 = 800;
        w.mem = try t.allocator.alloc(u8, pw * ph * 4);
        @memset(w.mem, 0);
        w.fb = try fbdev.Fbdev.initMemory(t.allocator, w.mem, pw, ph, pw * 4, .xrgb8888, .r0);
        w.be = try direct.Direct.initMemory(t.allocator, w.fb, opts);
        w.pipe_kbd = try sys.pipeNonblocking();
        w.pipe_touch = try sys.pipeNonblocking();
        try w.be.input.addFd(w.pipe_kbd[0], .keyboard, null);
        try w.be.input.addFd(w.pipe_touch[0], .touch, .{ .{ .min = 0, .max = 479 }, .{ .min = 0, .max = 799 } });
        try w.it.init(t.allocator);
        var dir: [512]u8 = undefined;
        const root = try std.fmt.bufPrint(&dir, "{s}/examples", .{build_options.repo_root});
        w.app = try App.init(t.allocator, &w.it, .{ .platform = w.be.platform(), .io = t.io, .animations = false, .style_root = root });
        var path: [512]u8 = undefined;
        const demo = try std.fmt.bufPrint(&path, "{s}/examples/demo.tcl", .{build_options.repo_root});
        const text = try std.Io.Dir.cwd().readFileAlloc(t.io, demo, t.allocator, .limited(1 << 20));
        defer t.allocator.free(text);
        // The demo puts the focus in an entry: on the direct backend the
        // on-screen keyboard would show. The tests count the rows of the
        // demo alone.
        _ = try w.it.eval("ztk::keyboard configure -mode off");
        _ = try w.it.eval(text);
        _ = try w.it.eval("update");
    }

    fn deinit(w: *World) void {
        w.app.deinit();
        w.be.deinit();
        w.it.deinit();
        for (w.pipe_kbd) |fd| _ = std.os.linux.close(fd);
        for (w.pipe_touch) |fd| _ = std.os.linux.close(fd);
        t.allocator.free(w.mem);
    }

    fn eval(w: *World, text: []const u8) ![]const u8 {
        const v = try w.it.eval(text);
        return w.it.str(v);
    }

    fn rec(fd: i32, ty: u16, code: u16, value: i32) !void {
        const e: sys.InputEvent = .{ .sec = 0, .usec = 0, .type = ty, .code = code, .value = value };
        try sys.writeAll(fd, std.mem.asBytes(&e));
    }

    fn key(w: *World, code: u16) !void {
        try rec(w.pipe_kbd[1], sys.EV_KEY, code, 1);
        try rec(w.pipe_kbd[1], sys.EV_KEY, code, 0);
    }
};

test "direct: the demo on a memory framebuffer equals the CPU renderer" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    const sc = w.app.lastScene();
    try t.expectEqual(@as(u32, 480), sc.width);
    const img: Image = .{ .width = sc.width, .height = sc.height, .pixels = try t.allocator.alloc(u8, w.mem.len) };
    defer t.allocator.free(img.pixels);
    cpu.render(sc, &w.be.atlas, &@constCast(&img).*);
    var i: usize = 0;
    while (i < w.mem.len) : (i += 4) {
        try t.expectEqual(img.pixels[i], w.mem[i + 2]);
        try t.expectEqual(img.pixels[i + 1], w.mem[i + 1]);
        try t.expectEqual(img.pixels[i + 2], w.mem[i]);
    }
}

test "direct: a change of the message writes few rows, and an idle window writes none" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    // The first frame writes the whole panel. A later frame with no
    // change writes none, so the count is the sum of the frames.
    try t.expectEqual(@as(u64, 800), w.be.rows_sum);
    _ = try w.eval("set msg {Hello, Ada!}; update");
    try t.expect(w.be.last_rows > 0);
    try t.expect(w.be.last_rows * 10 < 800);
    const frames = w.be.frames;
    _ = try w.eval("update; update");
    try t.expectEqual(frames, w.be.frames);
}

test "direct: after a change, the panel equals a full draw of the new scene" {
    // The backend draws only the damage of the change; the rest of the image keeps the last frame.
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    _ = try w.eval("set msg {Hello, Ada!}; update");
    _ = try w.eval("set msg {Good night, Ada.}; update");
    const sc = w.app.lastScene();
    const img: Image = .{ .width = sc.width, .height = sc.height, .pixels = try t.allocator.alloc(u8, w.mem.len) };
    defer t.allocator.free(img.pixels);
    cpu.render(sc, &w.be.atlas, &@constCast(&img).*);
    var i: usize = 0;
    while (i < w.mem.len) : (i += 4) {
        try t.expectEqual(img.pixels[i], w.mem[i + 2]);
        try t.expectEqual(img.pixels[i + 1], w.mem[i + 1]);
        try t.expectEqual(img.pixels[i + 2], w.mem[i]);
    }
}

test "direct: a moved pointer leaves no copy where it was" {
    // The pointer of a mouse draws over the damage of the scene: when it
    // moves, the scene under its old place draws again.
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    w.be.ptr_x.store(10, .monotonic);
    w.be.ptr_y.store(10, .monotonic);
    _ = try w.eval("set msg {Hello, Ada!}; update");
    w.be.ptr_x.store(200, .monotonic);
    w.be.ptr_y.store(100, .monotonic);
    _ = try w.eval("set msg {Good night, Ada.}; update");
    const sc = w.app.lastScene();
    const img: Image = .{ .width = sc.width, .height = sc.height, .pixels = try t.allocator.alloc(u8, w.mem.len) };
    defer t.allocator.free(img.pixels);
    cpu.render(sc, &w.be.atlas, &@constCast(&img).*);
    direct.Direct.drawPointer(img, 200, 100);
    var i: usize = 0;
    while (i < w.mem.len) : (i += 4) {
        try t.expectEqual(img.pixels[i], w.mem[i + 2]);
        try t.expectEqual(img.pixels[i + 1], w.mem[i + 1]);
        try t.expectEqual(img.pixels[i + 2], w.mem[i]);
    }
}

test "direct: the cursor none hides the pointer, and its box draws again (ztk#2259)" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    w.be.ptr_x.store(200, .monotonic);
    w.be.ptr_y.store(100, .monotonic);
    _ = try w.eval("set msg {Hello, Ada!}; update");
    try t.expect(try fbDiff(&w) > 0);
    // The core sends `none` when the pointer is over a window with the cursor none.
    // The core sends `none` when the pointer is over a window with the
    // cursor none, and paints the window again (dispatch.syncCursor).
    const paint: @import("../widget.zig").Dirty = .{ .style = false, .measure = false, .layout = false, .paint = true };
    w.be.platform().setCursor(w.be.window.?, .none);
    w.app.root.?.invalidate(paint);
    _ = try w.eval("update");
    try t.expectEqual(@as(u8, 0), try fbDiff(&w));
    // A move of the mouse while hidden draws no pointer.
    w.be.input.has_mouse = true;
    w.be.input.px = 50;
    w.be.input.py = 50;
    _ = try w.eval("set msg {Good night, Ada.}; update");
    try t.expectEqual(@as(u8, 0), try fbDiff(&w));
    // Another shape shows the arrow again.
    w.be.platform().setCursor(w.be.window.?, .default);
    w.app.root.?.invalidate(paint);
    _ = try w.eval("update");
    try t.expect(try fbDiff(&w) > 0);
}

test "direct: the cursor none set at once hides a pointer at the corner (ztk#2403)" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    // A mouse is plugged in and has sent no motion: the arrow shows at (0, 0).
    w.be.input.has_mouse = true;
    _ = try w.eval("set msg {Hello, Ada!}; update");
    try t.expect(try fbDiff(&w) > 0);
    // No motion follows, so the core has no hover to send the cursor from.
    _ = try w.eval(". configure -cursor none; update");
    try t.expectEqual(@as(u8, 0), try fbDiff(&w));
}

test "direct: typing Ada and Return through a pipe greets" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    try w.key(30 + 0); // KEY_A needs shift for a capital letter.
    _ = try w.eval("update");
    try t.expectEqualStrings("a", try w.eval("set name"));
    _ = try w.eval(".name delete 0 end");
    try World.rec(w.pipe_kbd[1], sys.EV_KEY, 42, 1);
    try w.key(30);
    try World.rec(w.pipe_kbd[1], sys.EV_KEY, 42, 0);
    try w.key(32); // d
    try w.key(30); // a
    try w.key(28); // Return
    _ = try w.eval("update");
    try t.expectEqualStrings("Hello, Ada!", try w.eval("set msg"));
}

test "direct: a tap on Count through the touch pipe runs its command" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    const c = w.app.find(".count").?;
    const x: i32 = c.geom.x + @divTrunc(c.geom.w, 2);
    const y: i32 = c.geom.y + @divTrunc(c.geom.h, 2);
    try World.rec(w.pipe_touch[1], sys.EV_ABS, sys.ABS_X, x);
    try World.rec(w.pipe_touch[1], sys.EV_ABS, sys.ABS_Y, y);
    try World.rec(w.pipe_touch[1], sys.EV_KEY, sys.BTN_TOUCH, 1);
    try World.rec(w.pipe_touch[1], sys.EV_SYN, sys.SYN_REPORT, 0);
    try World.rec(w.pipe_touch[1], sys.EV_KEY, sys.BTN_TOUCH, 0);
    try World.rec(w.pipe_touch[1], sys.EV_SYN, sys.SYN_REPORT, 0);
    _ = try w.eval("update");
    try t.expectEqualStrings("Clicks: 1", try w.eval("set msg"));
}

test "direct: a tap from an absolute pointer with BTN_LEFT runs its command" {
    // Some HID panels send BTN_LEFT and no BTN_TOUCH. The direct backend
    // treats that panel as touch, not as a mouse button.
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    const c = w.app.find(".count").?;
    const x: i32 = c.geom.x + @divTrunc(c.geom.w, 2);
    const y: i32 = c.geom.y + @divTrunc(c.geom.h, 2);
    try World.rec(w.pipe_touch[1], sys.EV_ABS, sys.ABS_X, x);
    try World.rec(w.pipe_touch[1], sys.EV_ABS, sys.ABS_Y, y);
    try World.rec(w.pipe_touch[1], sys.EV_KEY, sys.BTN_LEFT, 1);
    try World.rec(w.pipe_touch[1], sys.EV_SYN, sys.SYN_REPORT, 0);
    try World.rec(w.pipe_touch[1], sys.EV_KEY, sys.BTN_LEFT, 0);
    try World.rec(w.pipe_touch[1], sys.EV_SYN, sys.SYN_REPORT, 0);
    _ = try w.eval("update");
    try t.expectEqualStrings("Clicks: 1", try w.eval("set msg"));
}

// ---- The console and the failure paths. A fake host stands in for the terminal. ----

const console = @import("../platform/console.zig");

const FakeVt = struct {
    opened: u32 = 0,
    closed: u32 = 0,
    mode: u32 = sys.KD_TEXT,
    sets: u32 = 0,
    /// True: a change to graphics mode fails.
    refuse_graphics: bool = false,

    fn host(f: *FakeVt) console.Host {
        return .{ .ctx = f, .activeVt = active, .ownTty = own, .open = open, .getMode = getMode, .setMode = setMode, .close = close };
    }
    fn me(ctx: ?*anyopaque) *FakeVt {
        return @ptrCast(@alignCast(ctx.?));
    }
    fn active(_: ?*anyopaque, buf: []u8) ?[]const u8 {
        @memcpy(buf[0..4], "tty2");
        return buf[0..4];
    }
    fn own(_: ?*anyopaque, buf: []u8) ?[]const u8 {
        @memcpy(buf[0..9], "/dev/tty2");
        return buf[0..9];
    }
    fn open(ctx: ?*anyopaque, _: []const u8) ?i32 {
        me(ctx).opened += 1;
        return 42;
    }
    fn getMode(ctx: ?*anyopaque, _: i32) ?u32 {
        return me(ctx).mode;
    }
    fn setMode(ctx: ?*anyopaque, _: i32, mode: u32) bool {
        const f = me(ctx);
        if (mode == sys.KD_GRAPHICS and f.refuse_graphics) return false;
        f.mode = mode;
        f.sets += 1;
        return true;
    }
    fn close(ctx: ?*anyopaque, _: i32) void {
        me(ctx).closed += 1;
    }
};

fn memFb(mem: []u8) !*fbdev.Fbdev {
    return fbdev.Fbdev.initMemory(t.allocator, mem, 64, 32, 256, .xrgb8888, .r0);
}

test "direct: a display server stops init before it opens the console or the input" {
    var vt: FakeVt = .{};
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    const fb = try memFb(mem);
    const e = direct.Direct.initOn(t.allocator, fb, .{ .host = &host, .session = .{ .wayland_display = "wayland-0" }, .input = &.{"/dev/null"} });
    try t.expectError(error.DisplayServerRunning, e);
    try t.expectEqual(@as(u32, 0), vt.opened);
    try t.expectEqual(@as(u32, 0), vt.sets);
}

test "direct: a failed input open frees the framebuffer once and gives the console back" {
    var vt: FakeVt = .{};
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    const fb = try memFb(mem);
    // The testing allocator reports a double free of the framebuffer, and a leak.
    const e = direct.Direct.initOn(t.allocator, fb, .{ .host = &host, .input = &.{"/nonexistent/event0"} });
    try t.expectError(error.OpenFailed, e);
    try t.expectEqual(vt.opened, vt.closed);
    try t.expectEqual(sys.KD_TEXT, vt.mode);
    try t.expectEqual(@as(u32, 0), vt.sets);
}

test "direct: init puts the console in graphics mode and deinit gives it back" {
    var vt: FakeVt = .{};
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    const fb = try memFb(mem);
    const d = try direct.Direct.initOn(t.allocator, fb, .{ .host = &host, .input = &.{"/dev/null"} });
    try t.expectEqual(sys.KD_GRAPHICS, vt.mode);
    d.deinit();
    try t.expectEqual(sys.KD_TEXT, vt.mode);
    try t.expectEqual(vt.opened, vt.closed);
}

test "direct M-D: a failed KDSETMODE stops init before any drawing" {
    var vt: FakeVt = .{ .refuse_graphics = true };
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    @memset(mem, 0x5a);
    const fb = try memFb(mem);
    const e = direct.Direct.initOn(t.allocator, fb, .{ .host = &host, .input = &.{"/dev/null"} });
    // A backend that started must go away, so that its signal handlers do not stay.
    if (e) |d| {
        d.deinit();
        return error.TestUnexpectedResult;
    } else |err| try t.expectEqual(error.CannotSetGraphicsMode, err);
    try t.expectEqual(sys.KD_TEXT, vt.mode);
    try t.expectEqual(@as(u32, 0), vt.sets);
    try t.expectEqual(vt.opened, vt.closed);
    for (mem) |b| try t.expectEqual(@as(u8, 0x5a), b);
}

test "direct: init without the test device flag touches no device" {
    var vt: FakeVt = .{};
    const host = vt.host();
    // The path does not exist. The flag check runs before any use of it.
    try t.expectError(error.DirectNotEnabled, direct.Direct.init(t.allocator, .{ .host = &host, .fb_device = "/nonexistent/fb", .input = &.{"/nonexistent/event0"} }));
    try t.expectEqual(@as(u32, 0), vt.opened);
    try t.expectEqual(@as(u32, 0), vt.sets);
}

test "direct: init takes the panel from the framebuffer host, with no real device" {
    var vt: FakeVt = .{};
    const host = vt.host();
    var mem: [64 * 4 * 32]u8 = @splat(0);
    var fake: FbFake = .{ .mem = &mem };
    const fb_host = fake.host();
    const d = try direct.Direct.init(t.allocator, .{ .host = &host, .fb_host = &fb_host, .fb_device = "/fake/fb0", .rotation = .r0, .input = &.{"/dev/null"}, .unsafe_test_device = true });
    try t.expectEqual(@as(u32, 64), d.fb.?.width);
    try t.expectEqual(@as(u32, 32), d.fb.?.height);
    d.deinit();
    try t.expectEqual(@as(u32, 1), fake.unmaps);
    try t.expectEqual(sys.KD_TEXT, vt.mode);
}

const FbFake = struct {
    mem: []u8,
    unmaps: u32 = 0,

    fn host(f: *FbFake) fbdev.Host {
        return .{ .ctx = f, .open = open, .varInfo = varInfo, .fixInfo = fixInfo, .map = map, .unmap = unmap, .close = close };
    }
    fn me(c: ?*anyopaque) *FbFake {
        return @ptrCast(@alignCast(c.?));
    }
    fn open(_: ?*anyopaque, _: []const u8) ?i32 {
        return 9;
    }
    fn varInfo(_: ?*anyopaque, _: i32, out: *fbdev.VarInfo) bool {
        out.* = .{ .xres = 64, .yres = 32, .xres_virtual = 64, .yres_virtual = 64, .bits_per_pixel = 32, .red = .{ .offset = 16, .length = 8, .msb_right = 0 }, .green = .{ .offset = 8, .length = 8, .msb_right = 0 }, .blue = .{ .offset = 0, .length = 8, .msb_right = 0 } };
        return true;
    }
    fn fixInfo(c: ?*anyopaque, _: i32, out: *fbdev.FixInfo) bool {
        out.* = .{ .line_length = 256, .smem_len = @intCast(me(c).mem.len) };
        return true;
    }
    fn map(c: ?*anyopaque, _: i32, len: usize) ?[]u8 {
        return me(c).mem[0..len];
    }
    fn unmap(c: ?*anyopaque, _: []u8) void {
        me(c).unmaps += 1;
    }
    fn close(_: ?*anyopaque, _: i32) void {}
};

test "direct: a failed add of an input device closes its descriptor" {
    var vt: FakeVt = .{};
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    const probe = try sys.open("/dev/null", .{ .ACCMODE = .RDONLY });
    _ = std.os.linux.close(probe);
    var index: usize = 0;
    while (index < 16) : (index += 1) {
        const fb = try memFb(mem);
        var failing = std.testing.FailingAllocator.init(t.allocator, .{ .fail_index = index });
        if (direct.Direct.initOn(failing.allocator(), fb, .{ .host = &host, .input = &.{"/dev/null"} })) |d| {
            d.deinit();
            break;
        } else |_| {}
        const next = try sys.open("/dev/null", .{ .ACCMODE = .RDONLY });
        _ = std.os.linux.close(next);
        try t.expectEqual(probe, next);
    }
}

test "direct: a bad scale is an error and the framebuffer is closed" {
    var vt: FakeVt = .{};
    const host = vt.host();
    const mem = try t.allocator.alloc(u8, 256 * 32);
    defer t.allocator.free(mem);
    const fb = try memFb(mem);
    try t.expectError(error.BadScale, direct.Direct.initOn(t.allocator, fb, .{ .host = &host, .scale = 0, .input = &.{"/dev/null"} }));
    const fb2 = try memFb(mem);
    try t.expectError(error.BadScale, direct.Direct.initOn(t.allocator, fb2, .{ .host = &host, .scale = std.math.nan(f32), .input = &.{"/dev/null"} }));
}

test "direct: a scene of another size than the panel still shows" {
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    // 481 by 799 pixels at scale 2 gives a window of 241 by 400, so the scene is 482 by 800.
    const mem = try t.allocator.alloc(u8, 481 * 799 * 4);
    defer t.allocator.free(mem);
    @memset(mem, 0);
    const fb = try fbdev.Fbdev.initMemory(t.allocator, mem, 481, 799, 481 * 4, .xrgb8888, .r0);
    const be = try direct.Direct.initMemory(t.allocator, fb, .{ .scale = 2 });
    defer be.deinit();
    const app = try App.init(t.allocator, &it, .{ .platform = be.platform(), .io = t.io, .animations = false });
    defer app.deinit();
    _ = try it.eval("label .l -text hello -background #ff0000; grid .l -sticky nsew; grid columnconfigure . 0 -weight 1; grid rowconfigure . 0 -weight 1; update");
    try t.expect(be.frames > 0);
    var red: usize = 0;
    var i: usize = 0;
    while (i < mem.len) : (i += 4) {
        if (mem[i + 2] > 200 and mem[i + 1] < 50) red += 1;
    }
    try t.expect(red > 1000);
}

/// The largest difference of a channel between the memory framebuffer (xrgb8888) and the CPU render of a scene.
fn fbDiff(w: *World) !u8 {
    const sc = w.app.lastScene();
    const img: Image = .{ .width = sc.width, .height = sc.height, .pixels = try t.allocator.alloc(u8, w.mem.len) };
    defer t.allocator.free(img.pixels);
    cpu.render(sc, &w.be.atlas, &@constCast(&img).*);
    var worst: u8 = 0;
    var i: usize = 0;
    while (i < w.mem.len) : (i += 4) {
        for ([_]usize{ 0, 1, 2 }) |ch| {
            const a = img.pixels[i + ch];
            const b = w.mem[i + 2 - ch];
            worst = @max(worst, if (a > b) a - b else b - a);
        }
    }
    return worst;
}

test "direct: the GPU renderer shows what the CPU renderer draws, within 2 of 255" {
    var w: World = undefined;
    try w.initWith(.{ .touch_debounce_ms = 0, .renderer = .vulkan });
    defer w.deinit();
    if (std.mem.eql(u8, w.be.rendererName(), "cpu")) {
        try t.expect(w.be.gpu_note.len > 0);
        return error.SkipZigTest;
    }
    try t.expectEqualStrings("vulkan", w.be.rendererName());
    try t.expect(try fbDiff(&w) <= 2);
    // A change draws the whole scene on the GPU again, and the pointer-free panel still matches.
    _ = try w.eval("set msg {Hello, Ada!}; update");
    try t.expect(try fbDiff(&w) <= 2);
    const frames = w.be.frames;
    _ = try w.eval("update; update");
    try t.expectEqual(frames, w.be.frames);
}

/// Shows what `ui` has as image 4 on the whole screen of `be`.
fn drawExternal(be: *direct.Direct, ui: *atlas_mod.Atlas, seen: *u32) !void {
    return drawExternalIf(be, ui, seen, true);
}

fn drawExternalIf(be: *direct.Direct, ui: *atlas_mod.Atlas, seen: *u32, shows: bool) !void {
    var frame: scene_mod.Frame = .{};
    defer {
        frame.reset(t.allocator);
        frame.patches.deinit(t.allocator);
        frame.scene.deinit(t.allocator);
    }
    frame.scene.reset(480, 800);
    var b = scene_mod.Builder.init(t.allocator, &frame.scene, 1);
    if (shows) try b.external(.{ .x = 0, .y = 0, .w = 480, .h = 800 }, 4, 480, 800, 1);
    try ui.takePatchesFor(t.allocator, &frame.patches, seen);
    // The fake backend reads only `guest` of the window.
    var none: @import("../platform/platform.zig").Window = undefined;
    none.guest = null;
    const target = be.platform().target(&none);
    try target.draw(target.ctx, &frame);
}

test "direct: the GPU shows an external image, and refuses a texture that it cannot read" {
    const mem = try t.allocator.alloc(u8, 480 * 800 * 4);
    defer t.allocator.free(mem);
    @memset(mem, 0);
    const fb = try fbdev.Fbdev.initMemory(t.allocator, mem, 480, 800, 480 * 4, .xrgb8888, .r0);
    const be = try direct.Direct.initMemory(t.allocator, fb, .{ .renderer = .vulkan });
    defer be.deinit();
    if (std.mem.eql(u8, be.rendererName(), "cpu")) return error.SkipZigTest;
    var ui = atlas_mod.Atlas.init(t.allocator);
    defer ui.deinit();
    var seen: u32 = atlas_mod.Atlas.seen_none;
    const px = try t.allocator.alloc(u8, 480 * 800 * 4);
    defer t.allocator.free(px);
    for (0..480 * 800) |i| px[i * 4 ..][0..4].* = .{ 200, 100, 50, 255 };
    try ui.ext.set(t.allocator, 4, 480, 800, px);
    try drawExternal(be, &ui, &seen);
    // The framebuffer has blue first.
    try t.expectEqualSlices(u8, &.{ 50, 100, 200 }, mem[(400 * 480 + 240) * 4 ..][0..3]);

    const Nothing = struct {
        fn destroy(_: *external.Texture) void {}
    };
    // A texture of Metal, which Vulkan does not read.
    var tex: external.Texture = .init(480, 800, .{ .metal = @ptrFromInt(16) }, Nothing.destroy);
    try ui.ext.show(t.allocator, 4, &tex);
    try drawExternal(be, &ui, &seen);
    try t.expect(tex.refused.load(.acquire));
}

test "direct: the GPU shows an external image that came in a frame before it shows" {
    const mem = try t.allocator.alloc(u8, 480 * 800 * 4);
    defer t.allocator.free(mem);
    @memset(mem, 0);
    const fb = try fbdev.Fbdev.initMemory(t.allocator, mem, 480, 800, 480 * 4, .xrgb8888, .r0);
    const be = try direct.Direct.initMemory(t.allocator, fb, .{ .renderer = .vulkan });
    defer be.deinit();
    if (std.mem.eql(u8, be.rendererName(), "cpu")) return error.SkipZigTest;
    var ui = atlas_mod.Atlas.init(t.allocator);
    defer ui.deinit();
    var seen: u32 = atlas_mod.Atlas.seen_none;
    const px = try t.allocator.alloc(u8, 480 * 800 * 4);
    defer t.allocator.free(px);
    for (0..480 * 800) |i| px[i * 4 ..][0..4].* = .{ 200, 100, 50, 255 };
    // Two empty frames, the image in the second one, and then its quad.
    for (0..3) |step| {
        if (step == 1) try ui.ext.set(t.allocator, 4, 480, 800, px);
        try drawExternalIf(be, &ui, &seen, step == 2);
    }
    try t.expectEqualSlices(u8, &.{ 50, 100, 200 }, mem[(400 * 480 + 240) * 4 ..][0..3]);
}

test "direct: Vulkan that cannot start falls back to the CPU renderer with a reason" {
    var w: World = undefined;
    try w.initWith(.{ .touch_debounce_ms = 0, .renderer = .vulkan, .vulkan_library = "libno-such-vulkan.so.9" });
    defer w.deinit();
    try t.expectEqualStrings("cpu", w.be.rendererName());
    try t.expect(w.be.gpu_note.len > 0);
    try t.expect(std.mem.indexOfScalar(u8, w.be.gpu_note, '\n') == null);
    // The CPU renderer drew the demo: it equals the CPU render exactly.
    try t.expectEqual(@as(u8, 0), try fbDiff(&w));
}

test "direct: the default renderer is the CPU renderer and has no note" {
    var w: World = undefined;
    try w.init();
    defer w.deinit();
    try t.expectEqualStrings("cpu", w.be.rendererName());
    try t.expectEqual(@as(usize, 0), w.be.gpu_note.len);
}

test "direct: a wake of another thread ends the wait at once (ztk#2439)" {
    const pw: u32 = 64;
    const ph: u32 = 64;
    const mem = try t.allocator.alloc(u8, pw * ph * 4);
    defer t.allocator.free(mem);
    const fb = try fbdev.Fbdev.initMemory(t.allocator, mem, pw, ph, pw * 4, .xrgb8888, .r0);
    const be = try direct.Direct.initMemory(t.allocator, fb, .{});
    defer be.deinit();
    const p = be.platform();
    try t.expect(p.canWake());
    // A wake before the wait ends the next wait, and the wait after it
    // blocks again until its timeout.
    p.wake();
    var t0 = p.nowUs();
    p.wait(2 * std.time.us_per_s);
    try t.expect(p.nowUs() - t0 < std.time.us_per_s);
    t0 = p.nowUs();
    p.wait(30 * std.time.us_per_ms);
    try t.expect(p.nowUs() - t0 >= 25 * std.time.us_per_ms);
    // A wake of another thread during the wait ends it.
    const th = try std.Thread.spawn(.{}, struct {
        fn run(q: @TypeOf(p)) void {
            const ts: std.os.linux.timespec = .{ .sec = 0, .nsec = 20 * std.time.ns_per_ms };
            _ = std.os.linux.nanosleep(&ts, null);
            q.wake();
        }
    }.run, .{p});
    t0 = p.nowUs();
    p.wait(5 * std.time.us_per_s);
    th.join();
    try t.expect(p.nowUs() - t0 < 2 * std.time.us_per_s);
}

/// The largest difference of a channel, and the count of pixels with a
/// difference above 8, between two panels.
fn panelDiff(a: []const u8, b: []const u8) [2]u32 {
    var out: [2]u32 = .{ 0, 0 };
    var i: usize = 0;
    while (i < a.len) : (i += 4) {
        var most: u32 = 0;
        for (a[i..][0..3], b[i..][0..3]) |x, y| most = @max(most, if (x > y) x - y else y - x);
        out[0] = @max(out[0], most);
        if (most > 8) out[1] += 1;
    }
    return out;
}

test "direct: a transform on the GPU shows what the CPU renderer shows, with no picture of the layer (ztk#2508)" {
    var g: World = undefined;
    try g.initWith(.{ .touch_debounce_ms = 0, .renderer = .vulkan });
    defer g.deinit();
    if (std.mem.eql(u8, g.be.rendererName(), "cpu")) return error.SkipZigTest;
    var c: World = undefined;
    try c.init();
    defer c.deinit();
    try t.expect(g.app.platform.target(g.app.window.?).maps);
    try t.expect(!c.app.platform.target(c.app.window.?).maps);
    const steps = [_][]const u8{
        "ztk::style add {Frame.far {transform: translateX(120px)} Frame.turn {transform: rotate(30deg)}}; " ++
            "frame .z -background #cc2200 -width 60 -height 60; frame .z.in -background #0044cc; place .z.in -x 10 -y 10 -width 20 -height 20; " ++
            "place .z -x 40 -y 300 -width 60 -height 60; update",
        "ztk::class .z add far; update",
        "ztk::class .z remove far; ztk::class .z add turn; update",
        "ztk::class .z remove turn; ztk::class .z add far; update",
        "ztk::class .z remove far; update",
    };
    for (steps, 0..) |step, i| {
        _ = try g.eval(step);
        _ = try c.eval(step);
        const d = panelDiff(g.mem, c.mem);
        // The edges of the turned box blend by another rule.
        const edges: u32 = if (i == 2) 400 else 0;
        if (d[1] > edges) std.debug.print("step {d}: most {d}, pixels {d}\n", .{ i, d[0], d[1] });
        try t.expect(d[1] <= edges);
        const mapped = i >= 1 and i <= 3;
        try t.expectEqual(mapped, g.app.lastScene().hasXforms());
        try t.expect(!c.app.lastScene().hasXforms());
    }
    // A failed draw of the GPU gives the next frame to the CPU renderer.
    g.be.gpu_on.store(false, .release);
    try t.expect(!g.app.platform.target(g.app.window.?).maps);
}
