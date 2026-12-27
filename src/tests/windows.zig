//! Tests of the Win32 backend. They run only with `ZTK_TEST_WINDOWS=1`,
//! which CI sets, and print `SKIP:` otherwise. Each window is hidden
//! (`visible = false`), so no window shows on the desktop. The tests send
//! messages to the window procedure with `SendMessageW` and read the
//! events of `poll`. The App tests draw a label with the CPU output and
//! with Direct3D 12 into the swapchain of a hidden window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const ztcl = @import("ztcl");
const w32 = @import("../platform/win32.zig");
const be = @import("../platform/windows.zig");
const App = @import("../app.zig").App;
const event = @import("../base/event.zig");
const Event = event.Event;
const host = @import("../sys/host.zig");
const t = std.testing;

fn enabled() bool {
    if (t.environ.contains(t.allocator, "ZTK_TEST_WINDOWS") catch false) return true;
    tst.note("SKIP: set ZTK_TEST_WINDOWS=1 to run the Win32 backend tests", .{});
    return false;
}

fn pollAll(b: *be.Win32, out: *std.ArrayListUnmanaged(Event)) !void {
    out.clearRetainingCapacity();
    try b.platform().poll(t.allocator, out);
}

fn has(events: []const Event, comptime tag: std.meta.Tag(Event)) ?Event {
    for (events) |e| if (e == tag) return e;
    return null;
}

test "windows: messages become resize, scale, close, and focus events" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    const p = b.platform();
    const w = try p.createWindow(.{ .title = "ztk test", .size = .{ .w = 200, .h = 100 } });
    const hwnd = b.hwndOf(w).?;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    try pollAll(b, &events);

    // The client area has the logical size times the scale.
    var r: w32.RECT = .{};
    _ = w32.GetClientRect(hwnd, &r);
    try t.expectEqual(@as(i32, @intFromFloat(@round(200 * w.scale))), r.right);
    try t.expectEqual(@as(i32, @intFromFloat(@round(100 * w.scale))), r.bottom);

    const pw: u32 = @intFromFloat(@round(400 * w.scale));
    const ph: u32 = @intFromFloat(@round(300 * w.scale));
    _ = w32.SendMessageW(hwnd, w32.WM_SIZE, 0, @intCast((ph << 16) | pw));
    try pollAll(b, &events);
    const rs = has(events.items, .resize) orelse return error.NoResize;
    try t.expectEqual(@as(i32, 400), rs.resize.size.w);
    try t.expectEqual(@as(i32, 300), rs.resize.size.h);

    _ = w32.SendMessageW(hwnd, w32.WM_CLOSE, 0, 0);
    try pollAll(b, &events);
    try t.expect(has(events.items, .close) != null);
    // The window stays after a close request.
    try t.expect(b.hwndOf(w) != null);

    var suggested: w32.RECT = .{ .left = 10, .top = 10, .right = 810, .bottom = 610 };
    _ = w32.SendMessageW(hwnd, w32.WM_DPICHANGED, (192 << 16) | 192, @bitCast(@intFromPtr(&suggested)));
    try pollAll(b, &events);
    const sc = has(events.items, .scale) orelse return error.NoScale;
    try t.expectEqual(@as(f32, 2), sc.scale.scale);
    try t.expectEqual(@as(f32, 2), w.scale);

    _ = w32.SendMessageW(hwnd, w32.WM_SETFOCUS, 0, 0);
    _ = w32.SendMessageW(hwnd, w32.WM_KILLFOCUS, 0, 0);
    try pollAll(b, &events);
    var focus_in = false;
    var focus_out = false;
    for (events.items) |e| if (e == .focus) {
        if (e.focus.focused) focus_in = true else focus_out = true;
    };
    try t.expect(focus_in and focus_out);
}

test "windows: a frame request gives one frame event at the next tick" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    const p = b.platform();
    const w = try p.createWindow(.{ .size = .{ .w = 50, .h = 50 } });
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    try pollAll(b, &events);
    const t0 = host.nowUs();
    p.requestFrame(w);
    var frames: u32 = 0;
    while (host.nowUs() - t0 < 200_000 and frames == 0) {
        p.wait(50_000);
        try pollAll(b, &events);
        for (events.items) |e| if (e == .frame) {
            frames += 1;
        };
    }
    try t.expectEqual(@as(u32, 1), frames);
    // A second request after the tick gives one more frame.
    p.requestFrame(w);
    frames = 0;
    const t1 = host.nowUs();
    while (host.nowUs() - t1 < 200_000 and frames == 0) {
        p.wait(50_000);
        try pollAll(b, &events);
        for (events.items) |e| if (e == .frame) {
            frames += 1;
        };
    }
    try t.expectEqual(@as(u32, 1), frames);
}

fn drawLabel(renderer: be.Renderer) !?u32 {
    const b = be.Win32.init(t.allocator, .{ .visible = false, .renderer = renderer }) catch |e| {
        tst.note("SKIP: no Win32 backend ({s})", .{@errorName(e)});
        return null;
    };
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = App.init(t.allocator, &it, .{
        .platform = b.platform(),
        .io = t.io,
        .render_mode = .threaded,
        .animations = false,
    }) catch |e| {
        tst.note("SKIP: no window with the {s} output ({s})", .{ @tagName(renderer), @errorName(e) });
        return null;
    };
    defer app.deinit();
    _ = try it.eval("label .l -text {Hello from Win32}; pack .l; update");
    app.render.flush();
    tst.note("windows: output {s}", .{b.outputName(app.window.?)});
    return if (renderer == .cpu) b.cpu_frames.load(.monotonic) else b.gpu_frames.load(.monotonic);
}

test "windows: the App draws a label with the CPU output" {
    if (!enabled()) return;
    const n = try drawLabel(.cpu) orelse return;
    try t.expect(n >= 1);
}

test "windows: the App draws a label with Direct3D 12 into a swapchain" {
    if (!enabled()) return;
    const n = try drawLabel(.d3d12) orelse return;
    try t.expect(n >= 1);
}

test "windows: a window of Direct3D 12 shows its swapchain through DirectComposition" {
    if (!enabled()) return;
    const b = be.Win32.init(t.allocator, .{ .visible = false, .renderer = .d3d12 }) catch |e| {
        tst.note("SKIP: no Win32 backend with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .threaded, .animations = false }) catch |e| {
        tst.note("SKIP: no window with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer app.deinit();
    // A clear toplevel: the backdrop of the system shows there.
    _ = try it.eval("ztk::style add {:root { background-color: transparent }}; label .l -text Mica; pack .l; update");
    app.render.flush();
    const hwnd = b.hwndOf(app.window.?).?;
    const ex: u32 = @truncate(@as(usize, @bitCast(w32.GetWindowLongPtrW(hwnd, w32.GWL_EXSTYLE))));
    // The window keeps its redirection bitmap, where GDI draws the menu bar.
    try t.expect(ex & w32.WS_EX_NOREDIRECTIONBITMAP == 0);
    try t.expect(b.composed(app.window.?));
    try t.expect(b.gpu_frames.load(.monotonic) >= 1);
}

// A drag of the edge of a window: between `WM_ENTERSIZEMOVE` and
// `WM_EXITSIZEMOVE` the loop of ztk does not run, so each `WM_SIZE`
// lays out and draws the window at once. The frame at the new size has
// shown when `SendMessageW` returns, and the swapchain has its size. The
// sizes of the drag queue no resize event. Outside the drag a `WM_SIZE`
// only queues the resize event.
test "windows: a drag of the edge draws each new size before WM_SIZE returns" {
    if (!enabled()) return;
    const b = be.Win32.init(t.allocator, .{ .visible = false, .renderer = .d3d12 }) catch |e| {
        tst.note("SKIP: no Win32 backend with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .threaded, .animations = false }) catch |e| {
        tst.note("SKIP: no window with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer app.deinit();
    _ = try it.eval("wm geometry . 200x100; label .l -text Edge; pack .l -fill both -expand 1; update");
    app.render.flush();
    const w = app.window.?;
    const hwnd = b.hwndOf(w).?;
    const sizes = [_][2]u32{ .{ 260, 140 }, .{ 330, 170 }, .{ 240, 120 } };

    // Outside a drag: the resize waits for the loop of ztk.
    const before = b.gpu_frames.load(.monotonic);
    const lp0 = @as(u32, @intFromFloat(@round(300 * w.scale))) | (@as(u32, @intFromFloat(@round(150 * w.scale))) << 16);
    _ = w32.SendMessageW(hwnd, w32.WM_SIZE, 0, @intCast(lp0));
    app.render.flush();
    try t.expectEqual(before, b.gpu_frames.load(.monotonic));
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    try pollAll(b, &events);
    try t.expect(has(events.items, .resize) != null);

    _ = w32.SendMessageW(hwnd, w32.WM_ENTERSIZEMOVE, 0, 0);
    for (sizes) |sz| {
        const pw: u32 = @intFromFloat(@round(@as(f32, @floatFromInt(sz[0])) * w.scale));
        const ph: u32 = @intFromFloat(@round(@as(f32, @floatFromInt(sz[1])) * w.scale));
        const n = b.gpu_frames.load(.monotonic);
        _ = w32.SendMessageW(hwnd, w32.WM_SIZE, 0, @intCast((ph << 16) | pw));
        // No flush here: the frame showed before the message returned.
        try t.expect(b.gpu_frames.load(.monotonic) > n);
        const f = app.render.lastFrame();
        try t.expectEqual(pw, f.scene.width);
        try t.expectEqual(ph, f.scene.height);
        // The layout ran at the new size too.
        try t.expectEqual(@as(i64, sz[0]), @as(i64, try it.int(try it.eval("winfo width .l"))));
    }
    _ = w32.SendMessageW(hwnd, w32.WM_EXITSIZEMOVE, 0, 0);
    try t.expectEqual(@as(u32, 0), app.render.errors.load(.monotonic));
    // The hook handled each size of the drag: no old size waits in the queue.
    try pollAll(b, &events);
    try t.expect(has(events.items, .resize) == null);
}

/// The drain hook of the tick test: the work that a thread posted, as a
/// new frame of a web view, changes the text of the label.
var tick_drains: u32 = 0;
fn tickDrain(app: *App) bool {
    tick_drains += 1;
    _ = app.it.eval(".l configure -text Posted") catch {};
    return true;
}

/// Pumps the messages of the thread for about `ms`, as the modal loop of
/// a drag does: the timer of the live resize runs in it.
fn pumpFor(ms: i64) void {
    const t0 = host.nowUs();
    while (host.nowUs() - t0 < ms * 1000) {
        var msg: w32.MSG = undefined;
        while (w32.PeekMessageW(&msg, null, 0, 0, w32.PM_REMOVE) != 0) {
            _ = w32.TranslateMessage(&msg);
            _ = w32.DispatchMessageW(&msg);
        }
        t.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
}

// During a drag the loop of ztk waits, so the work that other threads
// post waits too, such as the new frames of a web view. The timer of the
// live resize runs it, and draws the window, from `WM_ENTERSIZEMOVE` to
// `WM_EXITSIZEMOVE`, also while the mouse stays still.
test "windows: during a drag of the edge a timer runs the posted work and draws it" {
    if (!enabled()) return;
    const b = be.Win32.init(t.allocator, .{ .visible = false, .renderer = .d3d12 }) catch |e| {
        tst.note("SKIP: no Win32 backend with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .threaded, .animations = false }) catch |e| {
        tst.note("SKIP: no window with Direct3D 12 ({s})", .{@errorName(e)});
        return;
    };
    defer app.deinit();
    _ = try it.eval("label .l -text Start; pack .l; update");
    app.render.flush();
    const hwnd = b.hwndOf(app.window.?).?;
    const old_drain = app.inbox_drain;
    defer app.inbox_drain = old_drain;
    app.inbox_drain = tickDrain;
    tick_drains = 0;

    _ = w32.SendMessageW(hwnd, w32.WM_ENTERSIZEMOVE, 0, 0);
    const n = b.gpu_frames.load(.monotonic);
    app.post();
    pumpFor(100);
    try t.expectEqual(@as(u32, 1), tick_drains);
    try t.expectEqualStrings("Posted", try it.str(try it.eval(".l cget -text")));
    // The frame of the new text showed in the modal loop.
    try t.expect(b.gpu_frames.load(.monotonic) > n);

    // After the drag the timer stops: the loop of ztk runs the work again.
    _ = w32.SendMessageW(hwnd, w32.WM_EXITSIZEMOVE, 0, 0);
    app.post();
    pumpFor(100);
    try t.expectEqual(@as(u32, 1), tick_drains);
}

fn openHidden(out: *std.ArrayListUnmanaged(Event)) !struct { b: *be.Win32, w: *@import("../platform/platform.zig").Window, hwnd: w32.HWND } {
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    errdefer b.deinit();
    const w = try b.platform().createWindow(.{ .size = .{ .w = 200, .h = 100 } });
    try pollAll(b, out);
    return .{ .b = b, .w = w, .hwnd = b.hwndOf(w).? };
}

fn lparamXY(x: u32, y: u32) w32.LPARAM {
    return @intCast((y << 16) | x);
}

test "windows: pointer messages become motion, button, wheel, and leave events" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const s = o.w.scale;
    const px: u32 = @intFromFloat(@round(40 * s));
    const py: u32 = @intFromFloat(@round(20 * s));
    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSEMOVE, 0, lparamXY(px, py));
    try pollAll(o.b, &events);
    const m = has(events.items, .motion) orelse return error.NoMotion;
    try t.expectApproxEqAbs(@as(f32, 40), m.motion.x, 0.5);
    try t.expectApproxEqAbs(@as(f32, 20), m.motion.y, 0.5);

    _ = w32.SendMessageW(o.hwnd, w32.WM_LBUTTONDOWN, 1, lparamXY(px, py));
    _ = w32.SendMessageW(o.hwnd, w32.WM_LBUTTONUP, 0, lparamXY(px, py));
    try pollAll(o.b, &events);
    try t.expectEqual(@as(usize, 2), events.items.len);
    try t.expect(events.items[0].button.pressed and events.items[0].button.button == 1);
    try t.expect(!events.items[0].button.mods.button1);
    // The release has the button that was down before it.
    try t.expect(!events.items[1].button.pressed and events.items[1].button.mods.button1);

    _ = w32.SendMessageW(o.hwnd, w32.WM_RBUTTONDOWN, 2, lparamXY(px, py));
    _ = w32.SendMessageW(o.hwnd, w32.WM_RBUTTONUP, 0, lparamXY(px, py));
    try pollAll(o.b, &events);
    try t.expectEqual(@as(u8, 3), events.items[0].button.button);

    // One step of the wheel away from the user scrolls up.
    var pt: w32.POINT = .{ .x = @intCast(px), .y = @intCast(py) };
    _ = w32.ClientToScreen(o.hwnd, &pt);
    const screen: w32.LPARAM = @intCast((@as(u32, @bitCast(@as(i32, pt.y))) & 0xffff) << 16 | (@as(u32, @bitCast(@as(i32, pt.x))) & 0xffff));
    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSEWHEEL, 120 << 16, screen);
    try pollAll(o.b, &events);
    const sc = has(events.items, .scroll) orelse return error.NoScroll;
    try t.expectEqual(@as(f32, -1), sc.scroll.dy);
    try t.expectApproxEqAbs(@as(f32, 40), sc.scroll.x, 0.5);

    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSELEAVE, 0, 0);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .leave) != null);
}

test "windows: a wheel of a touchpad with MK_CONTROL and a fine step is a pinch" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const s = o.w.scale;
    var pt: w32.POINT = .{ .x = @intFromFloat(@round(40 * s)), .y = @intFromFloat(@round(20 * s)) };
    _ = w32.ClientToScreen(o.hwnd, &pt);
    const screen: w32.LPARAM = @intCast((@as(u32, @bitCast(@as(i32, pt.y))) & 0xffff) << 16 | (@as(u32, @bitCast(@as(i32, pt.x))) & 0xffff));
    // Two steps of 36 away from the user: the fingers move apart.
    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSEWHEEL, 36 << 16 | w32.MK_CONTROL, screen);
    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSEWHEEL, 36 << 16 | w32.MK_CONTROL, screen);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .scroll) == null);
    try t.expectEqual(@as(usize, 3), events.items.len);
    try t.expectEqual(event.TouchPhase.began, events.items[0].pinch.phase);
    try t.expectEqual(@as(f32, 1), events.items[0].pinch.scale);
    try t.expectApproxEqAbs(@as(f32, 40), events.items[0].pinch.x, 0.5);
    try t.expectEqual(event.TouchPhase.moved, events.items[2].pinch.phase);
    try t.expectApproxEqAbs(@exp(@as(f32, 72) / 360), events.items[2].pinch.scale, 0.001);
    // 150 ms with no step end the pinch: the timer of the end.
    _ = w32.SendMessageW(o.hwnd, w32.WM_TIMER, 0x7a6d, 0);
    try pollAll(o.b, &events);
    try t.expectEqual(event.TouchPhase.ended, events.items[0].pinch.phase);
    try t.expectApproxEqAbs(@exp(@as(f32, 72) / 360), events.items[0].pinch.scale, 0.001);
}

test "windows: a fine step of a wheel with no MK_CONTROL is a scroll and no pinch" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    var pt: w32.POINT = .{ .x = 40, .y = 20 };
    _ = w32.ClientToScreen(o.hwnd, &pt);
    const screen: w32.LPARAM = @intCast((@as(u32, @bitCast(@as(i32, pt.y))) & 0xffff) << 16 | (@as(u32, @bitCast(@as(i32, pt.x))) & 0xffff));
    // The scroll of two fingers on a precision touchpad.
    _ = w32.SendMessageW(o.hwnd, w32.WM_MOUSEWHEEL, 36 << 16, screen);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .pinch) == null);
    const sc = has(events.items, .scroll) orelse return error.NoScroll;
    try t.expect(sc.scroll.pixels and sc.scroll.dy < 0);
}

/// The finger of the stand-in of GetPointerTouchInfo: id 7 is a finger
/// at the screen point `finger_pt` with `finger_flags`; other ids are no
/// finger, as a mouse or a pen.
var finger_pt: w32.POINT = .{};
var finger_flags: w32.DWORD = 0;
fn fakeTouchInfo(id: u32, info: *w32.POINTER_TOUCH_INFO) bool {
    if (id != 7) return false;
    info.* = .{ .pointerInfo = .{ .pointerType = w32.PT_TOUCH, .pointerId = id, .pointerFlags = finger_flags, .ptPixelLocation = finger_pt }, .touchMask = w32.TOUCH_MASK_PRESSURE, .pressure = 512 };
    return true;
}

test "windows: the pointer messages of a finger become touch events" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    be.Win32.touch_info = fakeTouchInfo;
    defer be.Win32.touch_info = be.Win32.systemTouchInfo;
    const s = o.w.scale;
    finger_pt = .{ .x = @intFromFloat(@round(40 * s)), .y = @intFromFloat(@round(20 * s)) };
    _ = w32.ClientToScreen(o.hwnd, &finger_pt);
    finger_flags = w32.POINTER_FLAG_INCONTACT;
    try t.expectEqual(@as(w32.LRESULT, 0), w32.SendMessageW(o.hwnd, w32.WM_POINTERDOWN, 7, 0));
    finger_pt.x += @intFromFloat(@round(10 * s));
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERUPDATE, 7, 0);
    // A finger that hovers gives no event.
    finger_flags = 0;
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERUPDATE, 7, 0);
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERUP, 7, 0);
    try pollAll(o.b, &events);
    var touches: [4]event.TouchPhase = undefined;
    var n: usize = 0;
    for (events.items) |e| if (e == .touch) {
        try t.expect(n < touches.len);
        touches[n] = e.touch.phase;
        n += 1;
        try t.expectEqual(@as(u32, 7), e.touch.id);
        try t.expectApproxEqAbs(@as(f32, 20), e.touch.y, 0.5);
        try t.expectApproxEqAbs(@as(f32, 0.5), e.touch.pressure, 0.001);
    };
    try t.expectEqualSlices(event.TouchPhase, &.{ .began, .moved, .ended }, touches[0..n]);
    try t.expect(has(events.items, .button) == null);
    const m = for (events.items) |e| (if (e == .touch and e.touch.phase == .moved) break e) else return error.NoMove;
    try t.expectApproxEqAbs(@as(f32, 50), m.touch.x, 0.5);

    // A cancelled contact ends as cancelled.
    finger_flags = w32.POINTER_FLAG_INCONTACT;
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERDOWN, 7, 0);
    finger_flags = w32.POINTER_FLAG_CANCELED;
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERUP, 7, 0);
    try pollAll(o.b, &events);
    const last = events.items[events.items.len - 1];
    try t.expectEqual(event.TouchPhase.cancelled, last.touch.phase);

    // A pointer that is no finger gives no touch event.
    _ = w32.SendMessageW(o.hwnd, w32.WM_POINTERDOWN, 8, 0);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .touch) == null);
}

test "windows: the CPU output draws a change of the bottom row, and no row past the image (ztk#2599)" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const target = o.b.platform().target(o.w);
    const scene_mod = @import("../scene.zig");
    const before = o.b.cpu_frames.load(.monotonic);
    // A first frame, then two that change only the bottom row, and only the top row.
    for ([_]?i32{ null, 39, 0 }) |row| {
        var frame: scene_mod.Frame = .{};
        defer frame.scene.deinit(t.allocator);
        frame.scene.reset(60, 40);
        var bld = scene_mod.Builder.init(t.allocator, &frame.scene, 1);
        try bld.box(.{ .x = 0, .y = 0, .w = 60, .h = 40 }, .{ .fill = .{ .r = 255, .g = 255, .b = 255, .a = 255 } });
        if (row) |y| try bld.box(.{ .x = 0, .y = y, .w = 60, .h = 1 }, .{ .fill = .{ .r = 0, .g = 0, .b = 0, .a = 255 } });
        try target.draw(target.ctx, &frame);
    }
    try t.expectEqual(before + 3, o.b.cpu_frames.load(.monotonic));
}

test "windows: a popup goes below its anchor, above it with no room, and into the work area" {
    const work: w32.RECT = .{ .left = 0, .top = 0, .right = 1000, .bottom = 800 };
    const a: w32.RECT = .{ .left = 100, .top = 100, .right = 300, .bottom = 130 };
    var p = be.Win32.placePopup(a, 200, 150, .below, .{ .x = 0, .y = 6 }, work);
    try t.expectEqual(@as(c_int, 100), p.x);
    try t.expectEqual(@as(c_int, 136), p.y);
    // No room below: above the anchor, with the offset.
    const low: w32.RECT = .{ .left = 900, .top = 700, .right = 980, .bottom = 730 };
    p = be.Win32.placePopup(low, 200, 150, .below, .{ .x = 0, .y = 6 }, work);
    try t.expectEqual(@as(c_int, 700 - 6 - 150), p.y);
    // The right edge of the work area keeps it.
    try t.expectEqual(@as(c_int, 800), p.x);
}

test "windows: a frame moves into the work area, and no larger than it (ztk#2597)" {
    const work: w32.RECT = .{ .left = 0, .top = 0, .right = 1504, .bottom = 955 };
    // The window of the issue: from 203 to 1040, under the taskbar.
    var f = be.Win32.fitWork(.{ .left = 203, .top = 203, .right = 1498, .bottom = 1040 }, work);
    try t.expectEqual(w32.RECT{ .left = 203, .top = 118, .right = 1498, .bottom = 955 }, f);
    // One that lies in the work area stays.
    f = be.Win32.fitWork(.{ .left = 10, .top = 20, .right = 410, .bottom = 320 }, work);
    try t.expectEqual(w32.RECT{ .left = 10, .top = 20, .right = 410, .bottom = 320 }, f);
    // Larger than the work area: as large as it.
    f = be.Win32.fitWork(.{ .left = 100, .top = 100, .right = 2100, .bottom = 1300 }, work);
    try t.expectEqual(work, f);
    // Left of a second monitor at -1920: into that work area.
    const left: w32.RECT = .{ .left = -1920, .top = 0, .right = 0, .bottom = 1040 };
    f = be.Win32.fitWork(.{ .left = -300, .top = 900, .right = 100, .bottom = 1200 }, left);
    try t.expectEqual(w32.RECT{ .left = -400, .top = 740, .right = 0, .bottom = 1040 }, f);
    // A taskbar at the left, 60 wide: the frame starts right of it.
    const bar: w32.RECT = .{ .left = 60, .top = 0, .right = 1920, .bottom = 1080 };
    f = be.Win32.fitWork(.{ .left = 0, .top = 100, .right = 500, .bottom = 400 }, bar);
    try t.expectEqual(w32.RECT{ .left = 60, .top = 100, .right = 560, .bottom = 400 }, f);
}

test "windows: a window with a size and no place lies in the work area, and a placed one stays (ztk#2597)" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    const app = try menuApp(b, &it);
    defer it.deinit();
    defer app.deinit();
    const win = app.window.?;
    const hwnd = b.hwndOf(win).?;
    var mi: MonitorInfo = .{};
    try t.expect(GetMonitorInfoW(MonitorFromWindow(hwnd, 2), &mi) != 0);
    // Taller than the work area, so Windows' own place cannot hold it.
    const tall: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(mi.work.bottom - mi.work.top)) / win.scale + 200));
    var buf: [64]u8 = undefined;
    _ = try it.eval(try std.fmt.bufPrint(&buf, "wm geometry . 400x{d}; update", .{tall}));
    var r: w32.RECT = .{};
    _ = w32.GetWindowRect(hwnd, &r);
    try t.expect(r.top >= mi.work.top and r.bottom <= mi.work.bottom);
    try t.expect(r.left >= mi.work.left and r.right <= mi.work.right);
    // A place from the script: a new size keeps it, as in Tk.
    _ = try it.eval("wm geometry . 300x200+120+90; update");
    _ = w32.GetWindowRect(hwnd, &r);
    const top = r.top;
    _ = try it.eval(try std.fmt.bufPrint(&buf, "wm geometry . 400x{d}; update", .{tall}));
    _ = w32.GetWindowRect(hwnd, &r);
    try t.expectEqual(top, r.top);
}

test "windows: a popup of a popover is a window with no activation that a press outside closes" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    try t.expect(p.popups and p.popovers and !p.popover_margin);
    const pw = try p.createWindow(.{ .size = .{ .w = 120, .h = 80 }, .popup = .{ .parent = o.w, .anchor = .{ .x = 10, .y = 20, .w = 100, .h = 24 }, .offset = .{ .x = 0, .y = 2 } } });
    const ph = o.b.hwndOf(pw).?;
    const ex: usize = @bitCast(w32.GetWindowLongPtrW(ph, w32.GWL_EXSTYLE));
    try t.expect(ex & w32.WS_EX_NOACTIVATE != 0 and ex & w32.WS_EX_TOOLWINDOW != 0);
    try t.expectEqual(ph, w32.GetCapture().?);
    // The place in the parent: below the anchor, unless the work area moved it.
    try t.expectEqual(@as(i32, 10), pw.pos.x);
    try t.expect(pw.pos.y == 46 or pw.pos.y < 20);
    try t.expectEqual(w32.MA_NOACTIVATE, w32.SendMessageW(ph, w32.WM_MOUSEACTIVATE, 0, 0));
    // A press inside is a press of the popup.
    _ = w32.SendMessageW(ph, w32.WM_LBUTTONDOWN, 1, lparamXY(5, 5));
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .button) != null and has(events.items, .close) == null);
    // A press outside ends the grab and closes the popup, with no press.
    const outside: w32.LPARAM = @bitCast(@as(usize, (@as(u32, @as(u16, @bitCast(@as(i16, -5)))) << 16) | 5));
    _ = w32.SendMessageW(ph, w32.WM_LBUTTONDOWN, 1, outside);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .button) == null);
    const c = has(events.items, .close) orelse return error.NoClose;
    try t.expectEqual(pw, c.close.window);
    p.destroyWindow(pw);
}

test "windows: a popup near the bottom of the work area keeps its place when it grows (ztk#2597)" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    const pw = try p.createWindow(.{ .size = .{ .w = 120, .h = 80 }, .popup = .{ .parent = o.w, .anchor = .{ .x = 10, .y = 20, .w = 100, .h = 24 }, .offset = .{ .x = 0, .y = 2 } } });
    defer p.destroyWindow(pw);
    const ph = o.b.hwndOf(pw).?;
    var mi: MonitorInfo = .{};
    try t.expect(GetMonitorInfoW(MonitorFromWindow(ph, 2), &mi) != 0);
    // As the list of a combobox at the bottom of the screen.
    const x = mi.work.left + 40;
    const y = mi.work.bottom - 100;
    _ = w32.SetWindowPos(ph, null, x, y, 120, 80, w32.SWP_NOZORDER | w32.SWP_NOACTIVATE);
    p.requestSize(pw, .{ .w = 120, .h = 300 });
    var r: w32.RECT = .{};
    _ = w32.GetWindowRect(ph, &r);
    try t.expectEqual(x, r.left);
    try t.expectEqual(y, r.top);
}

fn keyLparam(scan: u32, extended: bool, up: bool) w32.LPARAM {
    var v: u32 = 1 | (scan << 16);
    if (extended) v |= 1 << 24;
    if (up) v |= (1 << 30) | (1 << 31);
    return @bitCast(@as(usize, v));
}

test "windows: a key press gets the character that follows it" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();

    // TranslateMessage posts WM_CHAR before the dispatch of WM_KEYDOWN. The test posts it the same way.
    _ = w32.PostMessageW(o.hwnd, w32.WM_CHAR, 'a', keyLparam(0x1e, false, false));
    _ = w32.SendMessageW(o.hwnd, w32.WM_KEYDOWN, 'A', keyLparam(0x1e, false, false));
    _ = w32.SendMessageW(o.hwnd, w32.WM_KEYUP, 'A', keyLparam(0x1e, false, true));
    try pollAll(o.b, &events);
    try t.expectEqual(@as(usize, 2), events.items.len);
    const k = events.items[0].key;
    try t.expect(k.pressed);
    try t.expectEqual(@as(u32, 'a'), k.keysym);
    try t.expectEqualStrings("a", k.text[0..k.text_len]);
    try t.expectEqual(@as(u32, 'a'), events.items[1].key.keysym);
    try t.expect(!events.items[1].key.pressed);
    // %k is the virtual key on Windows, as in wish (#2415).
    try t.expectEqual(@as(u32, 'A'), k.keycode);
    try t.expectEqual(@as(u32, 'A'), events.items[1].key.keycode);

    _ = w32.PostMessageW(o.hwnd, w32.WM_CHAR, 13, keyLparam(0x1c, false, false));
    _ = w32.SendMessageW(o.hwnd, w32.WM_KEYDOWN, 0x0D, keyLparam(0x1c, false, false));
    _ = w32.SendMessageW(o.hwnd, w32.WM_KEYDOWN, 0x25, keyLparam(0x4b, true, false));
    try pollAll(o.b, &events);
    try t.expectEqual(@as(u32, 0xff0d), events.items[0].key.keysym);
    try t.expectEqualStrings("\r", events.items[0].key.text[0..events.items[0].key.text_len]);
    try t.expectEqual(@as(u32, 0xff51), events.items[1].key.keysym);
    try t.expectEqual(@as(u8, 0), events.items[1].key.text_len);

    // A character outside the first plane comes as a surrogate pair.
    _ = w32.PostMessageW(o.hwnd, w32.WM_CHAR, 0xD83D, 0);
    _ = w32.PostMessageW(o.hwnd, w32.WM_CHAR, 0xDE00, 0);
    _ = w32.SendMessageW(o.hwnd, w32.WM_KEYDOWN, 0xE7, keyLparam(0, false, false));
    try pollAll(o.b, &events);
    try t.expectEqualStrings("\u{1F600}", events.items[0].key.text[0..events.items[0].key.text_len]);

    // A character with no key message gives a press and a release.
    _ = w32.SendMessageW(o.hwnd, w32.WM_CHAR, 0xE9, 0);
    try pollAll(o.b, &events);
    try t.expectEqual(@as(usize, 2), events.items.len);
    try t.expectEqualStrings("\u{E9}", events.items[0].key.text[0..events.items[0].key.text_len]);
}

test "windows: setCursor loads the shape of the system" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    o.b.platform().setCursor(o.w, .text);
    try t.expectEqual(w32.LoadCursorW(null, w32.IDC_IBEAM), o.b.cursorHandle(o.w));
    o.b.platform().setCursor(o.w, .ew_resize);
    try t.expectEqual(w32.LoadCursorW(null, w32.IDC_SIZEWE), o.b.cursorHandle(o.w));
}

test "windows: grab and grabbing are hands of ztk, apart from pointer and the arrow" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    o.b.platform().setCursor(o.w, .grab);
    const grab = o.b.cursorHandle(o.w) orelse return error.NoCursor;
    o.b.platform().setCursor(o.w, .grabbing);
    const grabbing = o.b.cursorHandle(o.w) orelse return error.NoCursor;
    const others = [_]usize{ w32.IDC_HAND, w32.IDC_ARROW, w32.IDC_SIZEALL };
    for (others) |id| {
        try t.expect(w32.LoadCursorW(null, id) != grab);
        try t.expect(w32.LoadCursorW(null, id) != grabbing);
    }
    try t.expect(grab != grabbing);
    // The second use gives the cursor made at the first.
    o.b.platform().setCursor(o.w, .grab);
    try t.expectEqual(grab, o.b.cursorHandle(o.w).?);
}

test "windows: the clipboard of the system round-trips text with CRLF line ends" {
    if (!enabled()) return;
    // The test changes the clipboard of the machine, so it has its own
    // variable. It puts the text that was there back at the end.
    if (!(t.environ.contains(t.allocator, "ZTK_TEST_CLIPBOARD") catch false)) {
        return tst.skip("set ZTK_TEST_CLIPBOARD=1 to run the clipboard test", .{});
    }
    // A process with no clipboard access to its window station (a service,
    // or a session with no desktop) gets 0 here, and OpenClipboard fails.
    if (w32.GetClipboardSequenceNumber() == 0) {
        return tst.skip("this process has no access to the clipboard", .{});
    }
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const a = try openHidden(&events);
    defer a.b.deinit();
    const other = try openHidden(&events);
    defer other.b.deinit();
    const pa = a.b.platform();
    const po = other.b.platform();

    const saved = pa.clipboardGet(t.allocator, "STRING");
    defer if (saved) |s| t.allocator.free(s);
    defer pa.clipboardSet("STRING", saved orelse "");

    const text = "line one\nzwei \u{FC} \u{1F600}";
    pa.clipboardSet("STRING", text);
    // The text of the App is the latest, so the store of the App answers.
    try t.expect(pa.clipboardGet(t.allocator, "STRING") == null);
    // A second backend reads it in the place of another program.
    const read = po.clipboardGet(t.allocator, "STRING") orelse return error.NoText;
    defer t.allocator.free(read);
    try t.expectEqualStrings(text, read);

    po.clipboardSet("STRING", "from the other one");
    const back = pa.clipboardGet(t.allocator, "STRING") orelse return error.NoText;
    defer t.allocator.free(back);
    try t.expectEqualStrings("from the other one", back);
}

test "windows: an entry with the focus gets the text store, and a commit inserts text" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .inline_draw, .animations = false });
    defer app.deinit();
    const store = b.storeOf(app.window.?) orelse {
        return tst.skip("no TSF in this session", .{});
    };
    _ = try it.eval("entry .e; pack .e; focus -force .e; update");
    const e = app.find(".e").?;
    try t.expectEqual(e.geom.w, store.rect.w);
    // The store gives a commit as it does at the end of a composition.
    var word = "\u{65E5}\u{672C}".*;
    store.owner.emit(store.owner.ctx, &.{.{ .commit = &word }});
    _ = try it.eval("update");
    try t.expectEqualStrings("\u{65E5}\u{672C}", try it.str(try it.eval(".e get")));
    // The store has the text of the entry around its cursor.
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("\u{65E5}\u{672C}"), store.base.items);
    try t.expectEqual(@as(usize, 2), store.base_caret);
    // A move and a delete before the cursor reach the entry as keys.
    store.owner.emit(store.owner.ctx, &.{ .{ .move = -1 }, .{ .delete = 1 } });
    _ = try it.eval("update");
    try t.expectEqualStrings("\u{672C}", try it.str(try it.eval(".e get")));
}

test "windows: the text store has the box of the insert cursor of a text" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .inline_draw, .animations = false });
    defer app.deinit();
    const store = b.storeOf(app.window.?) orelse {
        return tst.skip("no TSF in this session", .{});
    };
    _ = try it.eval("text .t -width 20 -height 5; pack .t; .t insert end \"one\\ntwo\\nthree\"; focus -force .t; update");
    const tw = app.find(".t").?;
    // The cursor is at the end of the third line.
    const end = store.caret orelse return error.NoCaret;
    try t.expect(end.h > 0);
    try t.expect(end.y > tw.geom.y + end.h);
    try t.expect(end.x > tw.geom.x);
    // A move of the cursor to the start moves the box up and left.
    _ = try it.eval(".t mark set insert 1.0; update");
    const start = store.caret orelse return error.NoCaret;
    try t.expect(start.y < end.y);
    try t.expect(start.x < end.x);
}

test "windows: the appearance of the system and its change message" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const a = o.b.appearanceNow();
    tst.note("windows: dark {}, accent {any}, contrast {}, transparency off {}, text {d}", .{ a.dark, a.accent, a.more_contrast, a.less_transparency, a.font_scale });
    // The backend reads the settings of accessibility (ztk#1226).
    try t.expect(a.reads.contrast and a.reads.transparency and a.reads.text_scale);
    try t.expect(a.font_scale >= 1 and a.font_scale <= 2.25);
    const name = std.unicode.utf8ToUtf16LeStringLiteral("ImmersiveColorSet");
    _ = w32.SendMessageW(o.hwnd, w32.WM_SETTINGCHANGE, 0, @bitCast(@intFromPtr(name)));
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .appearance) != null);
    const other = std.unicode.utf8ToUtf16LeStringLiteral("intl");
    _ = w32.SendMessageW(o.hwnd, w32.WM_SETTINGCHANGE, 0, @bitCast(@intFromPtr(other)));
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .appearance) == null);
    // High contrast (SPI_SETHIGHCONTRAST) sends no name.
    _ = w32.SendMessageW(o.hwnd, w32.WM_SETTINGCHANGE, 0x43, 0);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .appearance) != null);
}

test "windows: a COLORREF gives red, green, and blue" {
    const c = @import("../platform/winstate.zig").fromColorref(0x00332211);
    try t.expectEqual(@as(u8, 0x11), c.r);
    try t.expectEqual(@as(u8, 0x22), c.g);
    try t.expectEqual(@as(u8, 0x33), c.b);
}

test "windows: a setting change outside the appearance is ignored" {
    const L = std.unicode.utf8ToUtf16LeStringLiteral;
    const lp = struct {
        fn of(s: [*:0]const u16) w32.LPARAM {
            return @bitCast(@intFromPtr(s));
        }
    }.of;
    try t.expect(be.Win32.settingIgnored(0, lp(L("intl"))));
    try t.expect(be.Win32.settingIgnored(0, lp(L("Environment"))));
    try t.expect(be.Win32.settingIgnored(0, lp(L("Policy"))));
    try t.expect(!be.Win32.settingIgnored(0, lp(L("ImmersiveColorSet"))));
    try t.expect(!be.Win32.settingIgnored(0, 0));
    // With an SPI_ code, lParam is not read.
    try t.expect(!be.Win32.settingIgnored(0x43, lp(L("intl"))));
    try t.expect(!be.Win32.settingIgnored(0x43, 1));
}

const plat = @import("../platform/platform.zig");

fn itemText(h: w32.HMENU, pos: u32, buf: []u16) []const u16 {
    var info: w32.MENUITEMINFOW = .{ .fMask = w32.MIIM_STRING, .dwTypeData = @ptrCast(buf.ptr), .cch = @intCast(buf.len) };
    _ = w32.GetMenuItemInfoW(h, pos, 1, &info);
    return buf[0..info.cch];
}

fn itemInfo(h: w32.HMENU, pos: u32) w32.MENUITEMINFOW {
    var info: w32.MENUITEMINFOW = .{ .fMask = w32.MIIM_FTYPE | w32.MIIM_STATE | w32.MIIM_SUBMENU | w32.MIIM_ID };
    _ = w32.GetMenuItemInfoW(h, pos, 1, &info);
    return info;
}

test "windows: a native menu has the entries, the marks, and the cascade" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    try t.expect(p.hasNativeMenus());
    p.menuSet(&.{ .id = 2, .entries = &.{.{ .label = "Recent" }} });
    p.menuSet(&.{ .id = 1, .title = "File", .entries = &.{
        .{ .label = "Open", .accelerator = "Ctrl+O", .underline = 0 },
        .{ .kind = .separator },
        .{ .kind = .checkbutton, .label = "Wrap", .selected = true },
        .{ .kind = .radiobutton, .label = "Small" },
        .{ .label = "Gone", .enabled = false },
        .{ .kind = .cascade, .label = "More", .submenu = 2 },
    } });
    const h = o.b.menus.handleOf(1).?;
    try t.expectEqual(@as(c_int, 6), w32.GetMenuItemCount(h));
    var buf: [64]u16 = undefined;
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("&Open\tCtrl+O"), itemText(h, 0, &buf));
    try t.expect(itemInfo(h, 1).fType & w32.MFT_SEPARATOR != 0);
    try t.expect(itemInfo(h, 2).fState & w32.MFS_CHECKED != 0);
    try t.expect(itemInfo(h, 3).fType & w32.MFT_RADIOCHECK != 0);
    try t.expect(itemInfo(h, 4).fState & w32.MFS_GRAYED != 0);
    try t.expectEqual(o.b.menus.handleOf(2), itemInfo(h, 5).hSubMenu);
    // One entry changes in place.
    p.menuEntrySet(1, 2, &.{ .kind = .checkbutton, .label = "Wrap lines", .selected = false });
    try t.expect(itemInfo(h, 2).fState & w32.MFS_CHECKED == 0);
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Wrap lines"), itemText(h, 2, &buf));
    p.menuDrop(2);
    try t.expect(o.b.menus.handleOf(2) == null);
}

const Seen = struct {
    p: plat.Platform,
    opened: u32 = 0,
    selected: i32 = -2,

    fn call(ctx: ?*anyopaque, id: plat.MenuId, entry: i32, action: @import("../base/event.zig").MenuAction) void {
        const s: *Seen = @ptrCast(@alignCast(ctx.?));
        switch (action) {
            .opening => {
                s.opened += 1;
                // The core runs -postcommand here and gives the new entries.
                s.p.menuSet(&.{ .id = id, .entries = &.{ .{ .label = "A" }, .{ .label = "B" }, .{ .label = "C" } } });
            },
            .select => s.selected = entry,
            else => {},
        }
    }
};

test "windows: a menu bar keeps the client size, and the menu messages reach the core" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    var seen: Seen = .{ .p = p };
    p.setMenuHandler(.{ .ctx = &seen, .call = Seen.call });
    p.menuSet(&.{ .id = 1, .title = "File", .entries = &.{.{ .label = "Open" }} });
    p.menuSet(&.{ .id = 3, .title = "Help", .role = .help, .entries = &.{.{ .label = "About" }} });
    p.menuSet(&.{ .id = 10, .entries = &.{ .{ .kind = .cascade, .label = "File", .underline = 0, .submenu = 1 }, .{ .kind = .cascade, .label = "Help", .submenu = 3 } } });
    p.setMenuBar(o.w, 10);
    const bar = w32.GetMenu(o.hwnd) orelse return error.NoBar;
    try t.expectEqual(@as(c_int, 2), w32.GetMenuItemCount(bar));
    try t.expect(itemInfo(bar, 1).fType & w32.MFT_RIGHTJUSTIFY != 0);
    var r: w32.RECT = .{};
    _ = w32.GetClientRect(o.hwnd, &r);
    try t.expectEqual(@as(i32, @intFromFloat(@round(100 * o.w.scale))), r.bottom);

    const h1 = o.b.menus.handleOf(1).?;
    _ = w32.SendMessageW(o.hwnd, w32.WM_INITMENUPOPUP, @intFromPtr(h1), 0);
    try t.expectEqual(@as(u32, 1), seen.opened);
    // The handler gave three entries before the message returned.
    try t.expectEqual(@as(c_int, 3), w32.GetMenuItemCount(h1));
    // The item of entry 1 has the ID 2.
    _ = w32.SendMessageW(o.hwnd, w32.WM_MENUSELECT, 2, @bitCast(@intFromPtr(h1)));
    try t.expectEqual(@as(i32, 1), seen.selected);
    try pollAll(o.b, &events);
    _ = w32.SendMessageW(o.hwnd, w32.WM_MENUCOMMAND, 2, @bitCast(@intFromPtr(h1)));
    _ = w32.SendMessageW(o.hwnd, w32.WM_UNINITMENUPOPUP, @intFromPtr(h1), 0);
    try pollAll(o.b, &events);
    try t.expectEqual(@as(usize, 2), events.items.len);
    const inv = events.items[0].menu;
    try t.expectEqual(@as(u32, 1), inv.menu);
    try t.expectEqual(@as(i32, 2), inv.entry);
    try t.expect(inv.action == .invoke);
    try t.expect(events.items[1].menu.action == .closed);

    p.setMenuBar(o.w, 0);
    try t.expect(w32.GetMenu(o.hwnd) == null);
}

extern "user32" fn SetTimer(hwnd: ?w32.HWND, id: usize, ms: u32, f: ?*const fn (?w32.HWND, u32, usize, u32) callconv(.winapi) void) callconv(.winapi) usize;
extern "user32" fn KillTimer(hwnd: ?w32.HWND, id: usize) callconv(.winapi) w32.BOOL;

fn endMenu(_: ?w32.HWND, _: u32, _: usize, _: u32) callconv(.winapi) void {
    _ = w32.EndMenu();
}

test "windows: a posted menu runs its loop and returns when the menu ends" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    p.menuSet(&.{ .id = 1, .entries = &.{ .{ .label = "Cut" }, .{ .label = "Copy" } } });
    // A timer of the thread runs inside the menu loop and ends the menu.
    const timer = SetTimer(null, 0, 100, endMenu);
    defer _ = KillTimer(null, timer);
    const t0 = host.nowUs();
    p.postMenu(o.w, 1, .{ .x = 10, .y = 10 }, -1);
    try t.expect(host.nowUs() - t0 < 2_000_000);
}

fn menuApp(b: *be.Win32, it: *ztcl.Interp) !*App {
    try it.init(t.allocator);
    errdefer it.deinit();
    return App.init(t.allocator, it, .{ .platform = b.platform(), .io = t.io, .render_mode = .inline_draw, .animations = false });
}

test "windows: a Tk menu bar, its cascade, -postcommand, and a command" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    const app = try menuApp(b, &it);
    defer it.deinit();
    defer app.deinit();
    _ = try it.eval(
        \\set ::hit 0
        \\set ::posts 0
        \\menu .mb -tearoff 0
        \\menu .mb.file -tearoff 0 -postcommand {incr ::posts; .mb.file add command -label Late}
        \\.mb.file add command -label Open -accelerator Ctrl+O -underline 0 -command {set ::hit 1}
        \\.mb.file add checkbutton -label Wrap -variable ::wrap
        \\.mb add cascade -label File -underline 0 -menu .mb.file
        \\menu .mb.help -tearoff 0
        \\.mb.help add command -label About
        \\.mb add cascade -label Help -menu .mb.help
        \\. configure -menu .mb
        \\update
    );
    const hwnd = b.hwndOf(app.window.?).?;
    const bar = w32.GetMenu(hwnd) orelse return error.NoBar;
    try t.expectEqual(@as(c_int, 2), w32.GetMenuItemCount(bar));
    var buf: [64]u16 = undefined;
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("&File"), itemText(bar, 0, &buf));
    try t.expect(itemInfo(bar, 1).fType & w32.MFT_RIGHTJUSTIFY != 0);
    const file = itemInfo(bar, 0).hSubMenu orelse return error.NoCascade;
    try t.expectEqual(@as(c_int, 2), w32.GetMenuItemCount(file));
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("&Open\tCtrl+O"), itemText(file, 0, &buf));

    // The menu loop of Windows: -postcommand runs before the menu shows, and its entry is there.
    _ = w32.SendMessageW(hwnd, w32.WM_INITMENUPOPUP, @intFromPtr(file), 0);
    try t.expectEqualStrings("1", try it.str(try it.eval("set ::posts")));
    try t.expectEqual(@as(c_int, 3), w32.GetMenuItemCount(file));

    // A choice of Open runs its -command.
    _ = w32.SendMessageW(hwnd, w32.WM_MENUCOMMAND, 0, @bitCast(@intFromPtr(file)));
    _ = w32.SendMessageW(hwnd, w32.WM_UNINITMENUPOPUP, @intFromPtr(file), 0);
    _ = try it.eval("update");
    try t.expectEqualStrings("1", try it.str(try it.eval("set ::hit")));

    // A choice of the check entry sets its variable. The core sends the
    // entries again when the menu opens, so the mark shows at the next open.
    _ = w32.SendMessageW(hwnd, w32.WM_MENUCOMMAND, 1, @bitCast(@intFromPtr(file)));
    _ = try it.eval("update");
    try t.expectEqualStrings("1", try it.str(try it.eval("set ::wrap")));
    _ = w32.SendMessageW(hwnd, w32.WM_INITMENUPOPUP, @intFromPtr(file), 0);
    try t.expect(itemInfo(file, 1).fState & w32.MFS_CHECKED != 0);

    _ = try it.eval(". configure -menu {}; update");
    try t.expect(w32.GetMenu(hwnd) == null);
}

test "windows: tk_popup runs the menu loop of Windows and returns" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    const app = try menuApp(b, &it);
    defer it.deinit();
    defer app.deinit();
    _ = try it.eval("menu .pop -tearoff 0; .pop add command -label Cut; .pop add command -label Copy; update");
    const timer = SetTimer(null, 0, 100, endMenu);
    defer _ = KillTimer(null, timer);
    const t0 = host.nowUs();
    _ = try it.eval("tk_popup .pop 20 20; update");
    try t.expect(host.nowUs() - t0 < 2_000_000);
}

test "windows: a tray icon in the notification area, its actions, and its menu" {
    if (!enabled()) return;
    // A tray icon shows in the notification area of the desktop, so the
    // test has its own variable, which CI sets (AGENTS.md, rule 12).
    if (!(t.environ.contains(t.allocator, "ZTK_TEST_TRAY") catch false)) {
        return tst.skip("set ZTK_TEST_TRAY=1 to run the tray test", .{});
    }
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    var px: [16 * 16 * 4]u8 = @splat(0xC0);
    const icon: plat.TrayIcon = .{ .width = 16, .height = 16, .pixels = &px };
    const id = p.trayCreate(o.w, icon, false, "ztk test");
    if (id == 0) {
        return tst.skip("the shell of this session has no notification area", .{});
    }
    defer p.trayDrop(id);
    p.menuSet(&.{ .id = 7, .entries = &.{ .{ .label = "Show" }, .{ .label = "Quit" } } });
    p.traySet(id, icon, false, "ztk test", 7);
    try t.expectEqual(@as(?plat.MenuId, 7), o.b.trayMenu(id));
    const lp_click: w32.LPARAM = @intCast((id << 16) | w32.NIN_SELECT);
    _ = w32.SendMessageW(o.hwnd, @import("../platform/wintray.zig").callback_msg, 0, lp_click);
    try pollAll(o.b, &events);
    const ev = has(events.items, .tray) orelse return error.NoTray;
    try t.expectEqual(id, ev.tray.id);
    try t.expect(ev.tray.action == .click);
    // The menu shows in the menu loop, which a timer ends.
    const timer = SetTimer(null, 0, 100, endMenu);
    defer _ = KillTimer(null, timer);
    const lp_menu: w32.LPARAM = @intCast((id << 16) | w32.WM_CONTEXTMENU);
    _ = w32.SendMessageW(o.hwnd, @import("../platform/wintray.zig").callback_msg, (20 << 16) | 20, lp_menu);
    try pollAll(o.b, &events);
    try t.expect(has(events.items, .tray).?.tray.action == .menu);
}

test "windows: the thumbnail buttons keep their slots, and a click gives a thumb event" {
    if (!enabled()) return;
    const tb = @import("../platform/wintaskbar.zig");
    try t.expectEqual(@as(usize, 552), @sizeOf(tb.THUMBBUTTON));
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    var px: [16 * 16 * 4]u8 = @splat(0xff);
    p.vtable.winThumbBar.?(p.ptr, o.w, &.{
        .{ .icon = .{ .width = 16, .height = 16, .pixels = &px }, .tooltip = "Play" },
        .{ .icon = .{ .width = 16, .height = 16, .pixels = &px }, .tooltip = "Next", .enabled = false },
    });
    const r = o.b.recOf(o.w).?;
    // The shell of some Windows releases refuses the buttons of a hidden
    // window, and the shell of Windows 11 25H2 accepts them, so `added`
    // has no fixed value here.
    try t.expect(r.thumbs.buttons[0].hIcon != null);
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Next"), std.mem.sliceTo(&r.thumbs.buttons[1].szTip, 0));
    try t.expectEqual(tb.THBF_DISABLED, r.thumbs.buttons[1].dwFlags);
    try t.expectEqual(tb.THBF_HIDDEN, r.thumbs.buttons[2].dwFlags);
    // WM_COMMAND with THBN_CLICKED for the button 1.
    _ = w32.SendMessageW(o.hwnd, 0x0111, (tb.THBN_CLICKED << 16) | 1, 0);
    try pollAll(o.b, &events);
    try t.expectEqual(@as(u32, 1), has(events.items, .thumb).?.thumb.index);
}

test "windows: a drag out gives the files and the text, and a cancel ends DoDragDrop" {
    if (!enabled()) return;
    const drag = @import("../platform/windrag.zig");
    const drop = @import("../platform/windrop.zig");
    const gpa = t.allocator;
    const o = try drag.DataObject.create(&gpa, .{ .files = &.{ "C:/a/b.txt", "C:/c d.txt" }, .text = "hi" });
    defer _ = o.vtbl.Release(o);
    const files = (try drag.readFormat(gpa, o, drop.CF_HDROP)).?;
    defer gpa.free(files);
    // DROPFILES: pFiles 20 and fWide 1, then the paths with `\`.
    try t.expectEqual(@as(u32, 20), std.mem.readInt(u32, files[0..4], .little));
    try t.expectEqual(@as(u32, 1), std.mem.readInt(u32, files[16..20], .little));
    const want = std.unicode.utf8ToUtf16LeStringLiteral("C:\\a\\b.txt\x00C:\\c d.txt\x00\x00");
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(want), files[20..]);
    const text = (try drag.readFormat(gpa, o, drop.CF_UNICODETEXT)).?;
    defer gpa.free(text);
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(std.unicode.utf8ToUtf16LeStringLiteral("hi\x00")), text);
    // CF_TEXT is not a format of the drag.
    var f: drop.FORMATETC = .{ .cfFormat = 1 };
    try t.expect(o.vtbl.QueryGetData(o, &f) < 0);
    var e: ?*anyopaque = null;
    try t.expectEqual(@as(i32, 0), o.vtbl.EnumFormatEtc(o, 1, &e));
    defer @import("../sys/com.zig").release(e.?);
    var got: [4]drop.FORMATETC = undefined;
    var n: u32 = 0;
    _ = @import("../sys/com.zig").call(i32, e.?, 3, .{ @as(u32, 4), &got, &n });
    try t.expectEqual(@as(u32, 2), n);
    // A source that cancels at once: DoDragDrop ends with no drop.
    // DoDragDrop asks the source after a message of the mouse or a change
    // of a button. On a desktop with no input it asked no question, and
    // the test did not end. The posted mouse move gives it one message.
    _ = w32.PostMessageW(null, 0x0200, 0, 0); // WM_MOUSEMOVE
    var src: drag.DropSource = .{ .cancel_now = true };
    try t.expectEqual(@import("../platform/platform.zig").DragAction.none, drag.runWith(&gpa, .{ .text = "x" }, &src));
}

test "windows: a drag picture goes to the helper of the shell, which stores it on the data object" {
    if (!enabled()) return;
    const drag = @import("../platform/windrag.zig");
    const drop = @import("../platform/windrop.zig");
    const Fmt = struct {
        extern "user32" fn RegisterClipboardFormatW(name: [*:0]const u16) callconv(.winapi) u32;
        extern "ole32" fn OleInitialize(reserved: ?*anyopaque) callconv(.winapi) i32;
    };
    _ = Fmt.OleInitialize(null);
    const gpa = t.allocator;
    const o = try drag.DataObject.create(&gpa, .{ .text = "hi" });
    defer _ = o.vtbl.Release(o);
    // A picture of 8 by 4 device pixels, half opaque blue.
    var px: [8 * 4 * 4]u8 = undefined;
    var i: usize = 0;
    while (i < px.len) : (i += 4) px[i..][0..4].* = .{ 0x80, 0x10, 0x10, 0x80 };
    const helper = drag.setImage(o, .{ .width = 8, .height = 4, .pixels = &px, .hot_x = 2, .hot_y = 1, .scale = 1 }) orelse return error.NoHelper;
    defer @import("../sys/com.zig").release(helper);
    // The helper keeps the picture in the format DragImageBits.
    const cf: u16 = @intCast(Fmt.RegisterClipboardFormatW(std.unicode.utf8ToUtf16LeStringLiteral("DragImageBits")));
    try t.expect(cf != 0);
    const bits = (try drag.readFormat(gpa, o, cf)) orelse return error.NoImage;
    defer gpa.free(bits);
    try t.expect(bits.len > 0);
    // The formats of the drag stay.
    const text = (try drag.readFormat(gpa, o, drop.CF_UNICODETEXT)).?;
    defer gpa.free(text);
    try t.expectEqualSlices(u8, std.mem.sliceAsBytes(std.unicode.utf8ToUtf16LeStringLiteral("hi\x00")), text);
    // A picture with too few pixels is no picture.
    try t.expect(drag.setImage(o, .{ .width = 8, .height = 4, .pixels = px[0..8], .hot_x = 0, .hot_y = 0, .scale = 1 }) == null);
}

test "windows: a file association writes its values under a key of the test, and the test deletes the key" {
    if (!enabled()) return;
    const assoc = @import("../platform/winassoc.zig");
    const Reg = struct {
        extern "advapi32" fn RegGetValueW(key: assoc.HKEY, sub: [*:0]const u16, name: ?[*:0]const u16, flags: u32, kind: ?*u32, data: ?*anyopaque, size: ?*u32) callconv(.winapi) i32;
        extern "advapi32" fn RegDeleteTreeW(key: assoc.HKEY, sub: [*:0]const u16) callconv(.winapi) i32;
        extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;

        /// The text of a value, or null when the value does not exist.
        fn text(a: std.mem.Allocator, base: []const u8, key: []const u8, name: []const u8) !?[]u8 {
            const path = try std.unicode.utf8ToUtf16LeAllocZ(a, try std.fmt.allocPrint(a, "{s}\\{s}", .{ base, key }));
            const wname = try std.unicode.utf8ToUtf16LeAllocZ(a, name);
            var buf: [512]u16 = undefined;
            var size: u32 = @sizeOf(@TypeOf(buf));
            // RRF_RT_REG_SZ
            if (RegGetValueW(assoc.current_user, path.ptr, wname.ptr, 2, null, &buf, &size) != 0) return null;
            return try std.unicode.utf16LeToUtf8Alloc(a, std.mem.sliceTo(buf[0 .. size / 2], 0));
        }
    };
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The real keys are under Software\Classes. The test writes under a
    // key of its own process and deletes it, so the associations of the
    // user do not change.
    const base = try std.fmt.allocPrint(a, "Software\\ztk-test-assoc-{d}", .{Reg.GetCurrentProcessId()});
    const wbase = try std.unicode.utf8ToUtf16LeAllocZ(a, base);
    defer _ = Reg.RegDeleteTreeW(assoc.current_user, wbase.ptr);
    const entries = try assoc.plan(a, .{ .ext = ".ztknote", .name = "Note file", .args = "--open" }, "C:\\Apps\\notes.exe");
    try assoc.write(a, assoc.current_user, base, &entries);
    for (entries) |e| try t.expectEqualStrings(e.data, (try Reg.text(a, base, e.key, e.name)).?);
    try t.expectEqualStrings("\"C:\\Apps\\notes.exe\" --open \"%1\"", (try Reg.text(a, base, "ztk.notes.ztknote\\shell\\open\\command", "")).?);
    // The removal takes the value of the extension and the key of the
    // ProgID, and a second removal is no error.
    try assoc.erase(a, assoc.current_user, base, &entries);
    for (entries) |e| try t.expect((try Reg.text(a, base, e.key, e.name)) == null);
    try assoc.erase(a, assoc.current_user, base, &entries);
    // The key of the test is gone at the end.
    try t.expectEqual(@as(i32, 0), Reg.RegDeleteTreeW(assoc.current_user, wbase.ptr));
    try t.expect((try Reg.text(a, base, ".ztknote\\OpenWithProgids", "ztk.notes.ztknote")) == null);
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    try t.expect(o.b.platform().vtable.winFileAssoc != null);
}

test "windows: the zoomed state maximizes a window that shows, and a hidden window keeps the state" {
    if (!enabled()) return;
    const Z = struct {
        extern "user32" fn IsZoomed(hwnd: w32.HWND) callconv(.winapi) i32;
        extern "user32" fn IsWindowVisible(hwnd: w32.HWND) callconv(.winapi) i32;
    };
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    // A hidden window keeps the state and stays hidden.
    {
        const o = try openHidden(&events);
        defer o.b.deinit();
        const p = o.b.platform();
        try t.expectEqual(false, p.windowZoomed(o.w).?);
        p.setWindowState(o.w, .{ .zoomed = true });
        try t.expectEqual(true, p.windowZoomed(o.w).?);
        try t.expectEqual(@as(i32, 0), Z.IsWindowVisible(o.hwnd));
        try t.expectEqual(@as(i32, 0), Z.IsZoomed(o.hwnd));
        p.setWindowState(o.w, .{});
        try t.expectEqual(false, p.windowZoomed(o.w).?);
    }
    // A window that shows: this part opens a window on the desktop for
    // the time of the test.
    const b = try be.Win32.init(t.allocator, .{ .visible = true, .renderer = .cpu });
    defer b.deinit();
    const p = b.platform();
    const w = try p.createWindow(.{ .size = .{ .w = 200, .h = 100 } });
    try pollAll(b, &events);
    const hwnd = b.hwndOf(w).?;
    try t.expect(Z.IsWindowVisible(hwnd) != 0);
    try t.expectEqual(false, p.windowZoomed(w).?);
    p.setWindowState(w, .{ .zoomed = true });
    try pollAll(b, &events);
    try t.expect(Z.IsZoomed(hwnd) != 0);
    try t.expectEqual(true, p.windowZoomed(w).?);
    // The resize event has the size of the maximized window.
    try t.expect(has(events.items, .resize) != null);
    p.setWindowState(w, .{});
    try pollAll(b, &events);
    try t.expectEqual(@as(i32, 0), Z.IsZoomed(hwnd));
    try t.expectEqual(false, p.windowZoomed(w).?);
}

test "windows: the UI Automation provider gives the nodes of a window, their types, names, and places" {
    if (!enabled()) return;
    const uia = @import("../platform/winuia.zig");
    const plat_ = @import("../platform/platform.zig");
    const Ole = struct {
        extern "oleaut32" fn SysFreeString(s: ?[*:0]u16) callconv(.winapi) void;
        extern "oleaut32" fn SafeArrayDestroy(a: *anyopaque) callconv(.winapi) i32;
        extern "oleaut32" fn SafeArrayGetUBound(a: *anyopaque, dim: u32, out: *i32) callconv(.winapi) i32;
    };
    // The tree of the test: a window, a button, and a disabled check box
    // with the focus. `short` drops the button.
    const Fake = struct {
        short: bool = false,
        /// The id of the last action, and the count of the actions.
        acted: u64 = 0,
        actions: u32 = 0,
        /// The text of the test node 4, a text field.
        text: []const u8 = "hello",
        fn act(ctx: *anyopaque, _: *plat_.Window, id: u64) bool {
            const f: *@This() = @ptrCast(@alignCast(ctx));
            f.acted = id;
            f.actions += 1;
            return true;
        }
        fn value(ctx: *anyopaque, _: *plat_.Window, id: u64, gpa: std.mem.Allocator) ?plat_.AccessValue {
            const f: *@This() = @ptrCast(@alignCast(ctx));
            if (id != 4) return null;
            return .{ .text = gpa.dupe(u8, f.text) catch return null };
        }
        fn setValue(ctx: *anyopaque, _: *plat_.Window, id: u64, text: []const u8) bool {
            const f: *@This() = @ptrCast(@alignCast(ctx));
            if (id != 4) return false;
            f.text = if (std.mem.eql(u8, text, "new text")) "new text" else "other";
            return true;
        }
        fn tree(ctx: *anyopaque, _: *plat_.Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(plat_.AccessNode)) void {
            const f: *@This() = @ptrCast(@alignCast(ctx));
            out.append(gpa, .{ .id = 1, .role = "window", .name = "", .rect = .{ .w = 200, .h = 100 }, .parent = null }) catch return;
            if (!f.short) out.append(gpa, .{ .id = 0x1_0000_0002, .role = "button", .name = "OK", .description = "Not connected", .rect = .{ .x = 10, .y = 20, .w = 30, .h = 40 }, .parent = 0 }) catch return;
            out.append(gpa, .{ .id = 3, .role = "check box", .name = "Wrap", .rect = .{ .x = 50, .y = 20, .w = 60, .h = 40 }, .parent = 0, .disabled = true, .selected = true, .focused = true }) catch return;
            out.append(gpa, .{ .id = 4, .role = "text field", .name = "", .rect = .{ .x = 10, .y = 70, .w = 100, .h = 20 }, .parent = 0 }) catch return;
        }
        fn name(s: *uia.Simple) ![]u8 {
            var v: uia.VARIANT = .{};
            try t.expectEqual(@as(i32, 0), s.vtbl.GetPropertyValue(s, uia.prop.name, &v));
            try t.expectEqual(@as(u16, 8), v.vt);
            defer Ole.SysFreeString(v.val.bstr);
            return std.unicode.utf16LeToUtf8Alloc(t.allocator, std.mem.sliceTo(v.val.bstr.?, 0));
        }
        fn int(s: *uia.Simple, id: i32) !i32 {
            var v: uia.VARIANT = .{};
            try t.expectEqual(@as(i32, 0), s.vtbl.GetPropertyValue(s, id, &v));
            return switch (v.vt) {
                3 => v.val.int,
                11 => v.val.boolean,
                else => error.TestUnexpectedResult,
            };
        }
    };
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    var fake: Fake = .{};
    const tree: plat_.AccessTree = .{ .ctx = &fake, .call = Fake.tree, .act = Fake.act, .value = Fake.value, .set_value = Fake.setValue };
    try t.expect(o.b.platform().vtable.setAccessTree != null);
    o.b.platform().setAccessTree(tree);
    try t.expectEqual(@as(i32, 50000), uia.controlType("button"));
    try t.expectEqual(@as(i32, 50025), uia.controlType("no such role"));

    const root = uia.Provider.create(t.allocator, o.hwnd, o.w, tree, 1, true).?;
    defer _ = root.release();
    try t.expectEqual(@as(i32, 50032), try Fake.int(&root.simple, uia.prop.control_type));
    // The window has the root interface, and the host provider of its handle.
    var unknown: ?*anyopaque = null;
    const iid_root = @import("../sys/com.zig").GUID.parse("620ce2a5-ab8f-40a9-86cb-de3c75599b58");
    try t.expectEqual(@as(i32, 0), root.simple.vtbl.QueryInterface(&root.simple, &iid_root, &unknown));
    _ = root.root.vtbl.Release(&root.root);
    var host_provider: ?*anyopaque = null;
    try t.expectEqual(@as(i32, 0), root.simple.vtbl.get_HostRawElementProvider(&root.simple, &host_provider));
    try t.expect(host_provider != null);
    @import("../sys/com.zig").release(host_provider.?);
    var ids: ?*anyopaque = null;
    try t.expectEqual(@as(i32, 0), root.fragment.vtbl.GetRuntimeId(&root.fragment, &ids));
    try t.expect(ids == null);

    // The first child is the button.
    var first: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), root.fragment.vtbl.Navigate(&root.fragment, uia.nav.first_child, &first));
    const button: *uia.Provider = @fieldParentPtr("fragment", first.?);
    defer _ = button.release();
    const button_name = try Fake.name(&button.simple);
    defer t.allocator.free(button_name);
    try t.expectEqualStrings("OK", button_name);
    // The description is the full description, and a node with none gives no text.
    var full: uia.VARIANT = .{};
    try t.expectEqual(@as(i32, 0), button.simple.vtbl.GetPropertyValue(&button.simple, uia.prop.full_description, &full));
    try t.expectEqual(@as(u16, 8), full.vt);
    defer Ole.SysFreeString(full.val.bstr);
    const full_text = try std.unicode.utf16LeToUtf8Alloc(t.allocator, std.mem.sliceTo(full.val.bstr.?, 0));
    defer t.allocator.free(full_text);
    try t.expectEqualStrings("Not connected", full_text);
    var no_text: uia.VARIANT = .{};
    try t.expectEqual(@as(i32, 0), root.simple.vtbl.GetPropertyValue(&root.simple, uia.prop.full_description, &no_text));
    try t.expectEqual(@as(u16, 0), no_text.vt);
    try t.expectEqual(@as(i32, 50000), try Fake.int(&button.simple, uia.prop.control_type));
    try t.expectEqual(@as(i32, -1), try Fake.int(&button.simple, uia.prop.is_enabled));
    try t.expectEqual(@as(i32, 0), try Fake.int(&button.simple, uia.prop.has_keyboard_focus));
    try t.expect(root.simple.vtbl.QueryInterface(&button.simple, &iid_root, &unknown) < 0);
    // The runtime id has 3 numbers.
    try t.expectEqual(@as(i32, 0), button.fragment.vtbl.GetRuntimeId(&button.fragment, &ids));
    var upper: i32 = 0;
    _ = Ole.SafeArrayGetUBound(ids.?, 1, &upper);
    try t.expectEqual(@as(i32, 2), upper);
    _ = Ole.SafeArrayDestroy(ids.?);
    // The rectangle: the client origin of the window on the screen, and
    // the logical pixels times the scale.
    var rect: uia.UiaRect = .{};
    try t.expectEqual(@as(i32, 0), button.fragment.vtbl.get_BoundingRectangle(&button.fragment, &rect));
    const scale: f64 = @as(f64, @floatFromInt(w32.GetDpiForWindow(o.hwnd))) / 96.0;
    var origin: w32.POINT = .{ .x = 0, .y = 0 };
    _ = w32.ClientToScreen(o.hwnd, &origin);
    try t.expectEqual(@as(f64, @floatFromInt(origin.x)) + 10 * scale, rect.left);
    try t.expectEqual(@as(f64, @floatFromInt(origin.y)) + 20 * scale, rect.top);
    try t.expectEqual(30 * scale, rect.width);
    try t.expectEqual(40 * scale, rect.height);

    // The next sibling is the check box: disabled, with the focus. It has
    // no next sibling, its previous sibling is the button, and its parent
    // is the window.
    var next: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), button.fragment.vtbl.Navigate(&button.fragment, uia.nav.next_sibling, &next));
    const check: *uia.Provider = @fieldParentPtr("fragment", next.?);
    defer _ = check.release();
    try t.expectEqual(@as(i32, 50002), try Fake.int(&check.simple, uia.prop.control_type));
    try t.expectEqual(@as(i32, 0), try Fake.int(&check.simple, uia.prop.is_enabled));
    try t.expectEqual(@as(i32, -1), try Fake.int(&check.simple, uia.prop.has_keyboard_focus));
    var after: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), check.fragment.vtbl.Navigate(&check.fragment, uia.nav.next_sibling, &after));
    const field: *uia.Provider = @fieldParentPtr("fragment", after.?);
    defer _ = field.release();
    var none: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), field.fragment.vtbl.Navigate(&field.fragment, uia.nav.next_sibling, &none));
    try t.expect(none == null);
    var back: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), check.fragment.vtbl.Navigate(&check.fragment, uia.nav.previous_sibling, &back));
    const again: *uia.Provider = @fieldParentPtr("fragment", back.?);
    try t.expectEqual(button.id, again.id);
    _ = again.release();
    var up: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), check.fragment.vtbl.Navigate(&check.fragment, uia.nav.parent, &up));
    const parent: *uia.Provider = @fieldParentPtr("fragment", up.?);
    try t.expect(parent.is_root);
    _ = parent.release();
    var last: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), root.fragment.vtbl.Navigate(&root.fragment, uia.nav.last_child, &last));
    const tail: *uia.Provider = @fieldParentPtr("fragment", last.?);
    try t.expectEqual(field.id, tail.id);
    _ = tail.release();

    // The node at the middle of the button, and the node with the focus.
    var hit: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), root.root.vtbl.ElementProviderFromPoint(&root.root, rect.left + rect.width / 2, rect.top + rect.height / 2, &hit));
    const at: *uia.Provider = @fieldParentPtr("fragment", hit.?);
    try t.expectEqual(button.id, at.id);
    _ = at.release();
    var focus: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), root.root.vtbl.GetFocus(&root.root, &focus));
    const focused: *uia.Provider = @fieldParentPtr("fragment", focus.?);
    try t.expectEqual(check.id, focused.id);
    _ = focused.release();

    // The button has the pattern Invoke and no Toggle. Invoke posts the
    // action to the window, and the window procedure calls the core.
    var pat: ?*anyopaque = null;
    try t.expectEqual(@as(i32, 0), button.simple.vtbl.GetPatternProvider(&button.simple, uia.pattern.toggle, &pat));
    try t.expect(pat == null);
    try t.expectEqual(@as(i32, 0), button.simple.vtbl.GetPatternProvider(&button.simple, uia.pattern.invoke, &pat));
    const invoke: *uia.Invoke = @ptrCast(@alignCast(pat.?));
    try t.expectEqual(@as(i32, 0), invoke.vtbl.Invoke(invoke));
    try t.expectEqual(@as(u32, 0), fake.actions);
    try pollAll(o.b, &events);
    try t.expectEqual(@as(u32, 1), fake.actions);
    try t.expectEqual(button.id, fake.acted);
    _ = invoke.vtbl.Release(invoke);
    // The check box has Toggle with its state. It is disabled, so Toggle
    // gives UIA_E_ELEMENTNOTENABLED and posts no action.
    try t.expectEqual(@as(i32, 0), check.simple.vtbl.GetPatternProvider(&check.simple, uia.pattern.invoke, &pat));
    try t.expect(pat == null);
    try t.expectEqual(@as(i32, 0), check.simple.vtbl.GetPatternProvider(&check.simple, uia.pattern.toggle, &pat));
    const toggle: *uia.Toggle = @ptrCast(@alignCast(pat.?));
    var on: i32 = 0;
    try t.expectEqual(@as(i32, 0), toggle.vtbl.get_ToggleState(toggle, &on));
    try t.expectEqual(@as(i32, 1), on);
    try t.expectEqual(@as(i32, @bitCast(@as(u32, 0x80040200))), toggle.vtbl.Toggle(toggle));
    try pollAll(o.b, &events);
    try t.expectEqual(@as(u32, 1), fake.actions);
    _ = toggle.vtbl.Release(toggle);
    // The text field has the pattern Value: its text, and a new text.
    try t.expectEqual(@as(i32, 50004), try Fake.int(&field.simple, uia.prop.control_type));
    try t.expectEqual(@as(i32, 0), button.simple.vtbl.GetPatternProvider(&button.simple, uia.pattern.value, &pat));
    try t.expect(pat == null);
    try t.expectEqual(@as(i32, 0), field.simple.vtbl.GetPatternProvider(&field.simple, uia.pattern.value, &pat));
    const value: *uia.ValueIface = @ptrCast(@alignCast(pat.?));
    var text: ?[*:0]u16 = null;
    try t.expectEqual(@as(i32, 0), value.vtbl.get_Value(value, &text));
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("hello"), std.mem.sliceTo(text.?, 0));
    Ole.SysFreeString(text);
    var read_only: i32 = 1;
    try t.expectEqual(@as(i32, 0), value.vtbl.get_IsReadOnly(value, &read_only));
    try t.expectEqual(@as(i32, 0), read_only);
    try t.expectEqual(@as(i32, 0), value.vtbl.SetValue(value, std.unicode.utf8ToUtf16LeStringLiteral("new text")));
    try t.expectEqualStrings("new text", fake.text);
    _ = value.vtbl.Release(value);
    // The properties of the value: not a password, and the text.
    try t.expectEqual(@as(i32, 0), try Fake.int(&field.simple, uia.prop.is_password));
    var vv: uia.VARIANT = .{};
    try t.expectEqual(@as(i32, 0), field.simple.vtbl.GetPropertyValue(&field.simple, uia.prop.value, &vv));
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("new text"), std.mem.sliceTo(vv.val.bstr.?, 0));
    Ole.SysFreeString(vv.val.bstr);

    // The notice of the focus runs with or without a client that listens.
    o.b.platform().accessFocus(o.w, button.id);

    // A widget that is gone: its provider gives UIA_E_ELEMENTNOTAVAILABLE,
    // and the check box is the first child now.
    fake.short = true;
    var v: uia.VARIANT = .{};
    try t.expectEqual(@as(i32, @bitCast(@as(u32, 0x80040201))), button.simple.vtbl.GetPropertyValue(&button.simple, uia.prop.name, &v));
    var first2: ?*uia.Fragment = null;
    try t.expectEqual(@as(i32, 0), root.fragment.vtbl.Navigate(&root.fragment, uia.nav.first_child, &first2));
    const now: *uia.Provider = @fieldParentPtr("fragment", first2.?);
    try t.expectEqual(check.id, now.id);
    _ = now.release();
}

test "windows: a jump list of tasks builds, and the test drops it with no commit" {
    if (!enabled()) return;
    const jump = @import("../platform/winjump.zig");
    // A commit changes the shell state of the user for this program, so
    // the test aborts the list it built.
    const l = jump.build(t.allocator, &.{
        .{ .title = "New window", .args = "--new", .description = "Opens a new window" },
        .{ .title = "Open", .args = "--open", .icon = "C:/Windows/System32/shell32.dll", .icon_index = 3 },
    }) catch |e| {
        return tst.skip("no jump list in this session ({s})", .{@errorName(e)});
    };
    try t.expectEqual(@as(usize, 2), l.count);
    l.abort();
}

test "windows: ztk::win::backdrop sets the system backdrop of a hidden window" {
    if (!enabled()) return;
    const ws = @import("../platform/winstate.zig");
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    try t.expect(o.b.platform().vtable.winBackdrop != null);
    // Windows 11 22H2 and later have the attribute; an older system gives
    // false.
    if (!ws.setBackdrop(o.hwnd, .mica)) {
        return tst.skip("no system backdrop on this Windows", .{});
    }
    try t.expect(ws.setBackdrop(o.hwnd, .acrylic));
    try t.expect(ws.setBackdrop(o.hwnd, .auto));
}

test "windows: a backdrop that the app chose stays over the materials of the frames" {
    if (!enabled()) return;
    const ws = @import("../platform/winstate.zig");
    const scene = @import("../scene.zig");
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    // Mica Alt for a window with tabs (ztk#1078): a frame with the
    // material of a window keeps the choice of the app.
    if (!p.vtable.winBackdrop.?(p.ptr, o.w, .tabbed)) {
        return tst.skip("no system backdrop on this Windows", .{});
    }
    const list = [_]scene.Backdrop{.{ .rect = .{ 0, 0, 10, 10 }, .clip = .{ 0, 0, 10, 10 }, .radii = .{ 0, 0, 0, 0 }, .material = .window }};
    p.vtable.setMaterials.?(p.ptr, o.w, &list);
    try t.expectEqual(@as(?u32, 4), ws.backdropOf(o.hwnd));
    p.vtable.setMaterials.?(p.ptr, o.w, &.{});
    try t.expectEqual(@as(?u32, 4), ws.backdropOf(o.hwnd));
    // auto gives the backdrop back to the theme: the next frame with the
    // material of a window sets Mica.
    try t.expect(p.vtable.winBackdrop.?(p.ptr, o.w, .auto));
    p.vtable.setMaterials.?(p.ptr, o.w, &list);
    try t.expectEqual(@as(?u32, 2), ws.backdropOf(o.hwnd));
}

test "windows: the backend gives the lines of a notch of the wheel from the settings" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const n = o.b.platform().wheelLines() orelse return error.TestUnexpectedResult;
    try t.expect(n >= 0 and n <= 100);
}

test "windows: the title bar of the system follows the dark scheme of the app" {
    if (!enabled()) return;
    const ws = @import("../platform/winstate.zig");
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    const p = b.platform();
    const w = try p.createWindow(.{ .size = .{ .w = 200, .h = 100 }, .dark = true });
    try pollAll(b, &events);
    const hwnd = b.hwndOf(w).?;
    // Windows 10 before 20H1 has no such attribute.
    const first = ws.isDark(hwnd) orelse {
        return tst.skip("no dark title bar on this Windows", .{});
    };
    try t.expect(first);
    p.setWindowDark(w, false);
    try t.expectEqual(@as(?bool, false), ws.isDark(hwnd));
    p.setWindowDark(w, true);
    try t.expectEqual(@as(?bool, true), ws.isDark(hwnd));
}

test "windows: full screen and topmost of wm attributes change the window and come back" {
    if (!enabled()) return;
    const ws = @import("../platform/winstate.zig");
    const Vis = struct {
        extern "user32" fn IsWindowVisible(h: w32.HWND) callconv(.winapi) i32;
        extern "user32" fn GetWindowRect(h: w32.HWND, r: *w32.RECT) callconv(.winapi) i32;
    };
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    try t.expect(p.hasWindowState());
    var before: w32.RECT = .{};
    _ = Vis.GetWindowRect(o.hwnd, &before);
    const style = w32.GetWindowLongPtrW(o.hwnd, ws.GWL_STYLE);

    p.setWindowState(o.w, .{ .fullscreen = true, .topmost = true });
    const fs_style: usize = @bitCast(w32.GetWindowLongPtrW(o.hwnd, ws.GWL_STYLE));
    try t.expect(fs_style & w32.WS_POPUP != 0);
    const ex: usize = @bitCast(w32.GetWindowLongPtrW(o.hwnd, ws.GWL_EXSTYLE));
    try t.expect(ex & ws.WS_EX_TOPMOST != 0);
    var full: w32.RECT = .{};
    _ = Vis.GetWindowRect(o.hwnd, &full);
    try t.expect(full.right - full.left >= before.right - before.left);
    // No call of the state shows the window.
    try t.expectEqual(@as(i32, 0), Vis.IsWindowVisible(o.hwnd));

    p.setWindowState(o.w, .{});
    try t.expectEqual(style, w32.GetWindowLongPtrW(o.hwnd, ws.GWL_STYLE));
    const ex2: usize = @bitCast(w32.GetWindowLongPtrW(o.hwnd, ws.GWL_EXSTYLE));
    try t.expect(ex2 & ws.WS_EX_TOPMOST == 0);
    var after: w32.RECT = .{};
    _ = Vis.GetWindowRect(o.hwnd, &after);
    try t.expectEqual(before, after);
    try t.expectEqual(@as(i32, 0), Vis.IsWindowVisible(o.hwnd));
    // The setting of the system for less motion is a boolean either way.
    _ = p.reducedMotion().?;
}

test "windows: the color dialog and the message box of Windows get their options" {
    if (!enabled()) return;
    const box = @import("../platform/winbox.zig");
    const plat_ = @import("../platform/platform.zig");
    const title = std.unicode.utf8ToUtf16LeStringLiteral("Pick");
    const c = box.colorConfig(&.{ .title = "Pick", .initial = .{ .r = 0x10, .g = 0x20, .b = 0x30 } }, null, title);
    try t.expectEqual(@as(u32, 72), c.lStructSize);
    try t.expectEqual(@as(u32, 0x302010), c.rgbResult);
    try t.expect(c.Flags & box.cc.rgb_init != 0 and c.Flags & box.cc.enable_hook != 0);
    try t.expect(c.lpfnHook != null);
    const back = box.colorOf(0x302010);
    try t.expectEqual(@as(u8, 0x10), back.r);
    try t.expectEqual(@as(u8, 0x30), back.b);

    // The font dialog: 12 points are 16 pixels at 96 pixels in one inch.
    var lf: box.LOGFONTW = .{};
    const fc = box.fontConfig(&.{ .title = "Pick", .initial = .{ .family = "Segoe UI", .size = 12, .bold = true, .overstrike = true } }, null, title, &lf, 96);
    try t.expectEqual(@as(u32, 104), fc.lStructSize);
    try t.expectEqual(@as(usize, 92), @sizeOf(box.LOGFONTW));
    try t.expect(fc.lpLogFont == &lf and fc.lpfnHook != null);
    try t.expectEqual(box.cf.screen_fonts | box.cf.init_to_logfont | box.cf.effects | box.cf.enable_hook, fc.Flags);
    try t.expectEqual(@as(i32, -16), lf.lfHeight);
    try t.expectEqual(@as(i32, 700), lf.lfWeight);
    try t.expectEqual(@as(u8, 0), lf.lfItalic);
    try t.expectEqual(@as(u8, 1), lf.lfStrikeOut);
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Segoe UI"), std.mem.sliceTo(&lf.lfFaceName, 0));
    // The answer: 105 tenths of a point are 11 points.
    lf.lfItalic = 1;
    lf.lfWeight = 400;
    const font = try box.fontOf(t.allocator, &lf, 105);
    defer t.allocator.free(font.family);
    try t.expectEqualStrings("Segoe UI", font.family);
    try t.expectEqual(@as(u16, 11), font.size);
    try t.expect(!font.bold and font.italic and !font.underline and font.overstrike);
    // A family of more than 31 units stays empty.
    _ = box.fontConfig(&.{ .initial = .{ .family = "A family name that has more than 31 units" } }, null, title, &lf, 96);
    try t.expectEqual(@as(u16, 0), lf.lfFaceName[0]);

    // yesnocancel with the default no: the second button, and modal to the
    // thread with no owner.
    const q: plat_.MessageBox = .{ .buttons = .yesnocancel, .icon = .question, .default = .no, .message = "Save?", .detail = "It changed." };
    try t.expectEqual(box.mb.yesnocancel | box.mb.icon_question | box.mb.default_button2 | box.mb.task_modal | box.mb.set_foreground, box.boxFlags(&q, false));
    // A default that is not a button of the type gives the first.
    const e: plat_.MessageBox = .{ .buttons = .retrycancel, .icon = .@"error", .default = .yes };
    try t.expectEqual(box.mb.retrycancel | box.mb.icon_error, box.boxFlags(&e, true));
    try t.expectEqual(plat_.MessageBox.Button.no, box.buttonOf(7).?);
    try t.expectEqual(plat_.MessageBox.Button.cancel, box.buttonOf(2).?);
    try t.expect(box.buttonOf(0) == null);
    const text = try box.boxText(t.allocator, &q);
    defer t.allocator.free(text);
    try t.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Save?\n\nIt changed."), text);

    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    try t.expect(o.b.platform().hasColorDialog() and o.b.platform().hasMessageBox());
}

test "windows: the file dialogs of Windows get their options" {
    if (!enabled()) return;
    const dlg = @import("../platform/windialog.zig");
    const plat_ = @import("../platform/platform.zig");
    const filters = [_]plat_.FileDialog.Filter{ .{ .name = "Text", .patterns = &.{"*.txt"} }, .{ .name = "All", .patterns = &.{"*"} } };
    var open = dlg.configure(t.allocator, &.{ .kind = .open, .title = "Pick", .initial_file = "notes.txt", .filters = &filters, .multiple = true }) catch |e| {
        return tst.skip("no Common Item Dialog in this session ({s})", .{@errorName(e)});
    };
    defer open.deinit();
    const o = try dlg.readBack(&open, t.allocator);
    defer t.allocator.free(o.file_name);
    try t.expect(o.flags & dlg.flag.multiselect != 0);
    try t.expect(o.flags & dlg.flag.file_must_exist != 0);
    try t.expectEqualStrings("notes.txt", o.file_name);

    var save = try dlg.configure(t.allocator, &.{ .kind = .save, .default_ext = "csv", .confirm_overwrite = false });
    defer save.deinit();
    const s = try dlg.readBack(&save, t.allocator);
    defer t.allocator.free(s.file_name);
    try t.expect(s.flags & dlg.flag.overwrite_prompt == 0);

    var folder = try dlg.configure(t.allocator, &.{ .kind = .folder, .initial_dir = "C:/" });
    defer folder.deinit();
    const f = try dlg.readBack(&folder, t.allocator);
    defer t.allocator.free(f.file_name);
    try t.expect(f.flags & dlg.flag.pick_folders != 0);
}

test "windows: the taskbar state of a hidden window goes to ITaskbarList3" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    try t.expect(p.hasTaskbar());
    // A hidden window has no button, so the shell refuses the calls. The
    // state stays for the message of the button.
    p.taskbarSet(o.w, .{ .progress = .paused, .value = 0.5, .badge = 3 });
    try t.expect(o.b.taskbar.list != null);
    p.taskbarSet(o.w, .{});
    p.attention(o.w, false);
    p.attention(o.w, true);
}

const FakeData = extern struct {
    vtbl: *const [12]*const anyopaque,
};

extern "kernel32" fn GlobalAlloc(flags: u32, size: usize) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GlobalLock(h: *anyopaque) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GlobalUnlock(h: *anyopaque) callconv(.winapi) i32;

fn fakeStub(_: *FakeData) callconv(.winapi) i32 {
    return @bitCast(@as(u32, 0x80004001)); // E_NOTIMPL
}
fn fakeRef(_: *FakeData) callconv(.winapi) u32 {
    return 1;
}
fn fakeQuery(_: *FakeData, f: *const @import("../platform/windrop.zig").FORMATETC) callconv(.winapi) i32 {
    return if (f.cfFormat == @import("../platform/windrop.zig").CF_HDROP) 0 else 1;
}
/// A DROPFILES of two wide paths, in a new HGLOBAL for each call.
fn fakeGet(_: *FakeData, f: *const @import("../platform/windrop.zig").FORMATETC, m: *@import("../platform/windrop.zig").STGMEDIUM) callconv(.winapi) i32 {
    if (f.cfFormat != @import("../platform/windrop.zig").CF_HDROP) return @bitCast(@as(u32, 0x80040064)); // DV_E_FORMATETC
    const names = std.unicode.utf8ToUtf16LeStringLiteral("C:\\a\\one.txt\x00C:\\two.png\x00\x00");
    const size = 20 + names.len * 2;
    const g = GlobalAlloc(0x2, size) orelse return -1;
    const p: [*]u8 = @ptrCast(GlobalLock(g).?);
    @memset(p[0..20], 0);
    std.mem.writeInt(u32, p[0..4], 20, .little);
    std.mem.writeInt(u32, p[16..20], 1, .little);
    @memcpy(p[20..size], std.mem.sliceAsBytes(names));
    _ = GlobalUnlock(g);
    m.* = .{ .tymed = 1, .data = g };
    return 0;
}

test "windows: a global shortcut registers and its WM_HOTKEY is a hotkey event" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    // Control-Alt-Shift-F24: a key that no keyboard of a person has.
    const id = p.hotkeyAdd(o.w, .{ .control = true, .mod1 = true, .shift = true }, 0xffd5);
    try t.expect(id != 0);
    // The same shortcut a second time fails.
    try t.expectEqual(@as(u32, 0), p.hotkeyAdd(o.w, .{ .control = true, .mod1 = true, .shift = true }, 0xffd5));
    _ = w32.SendMessageW(o.hwnd, @import("../platform/winhotkey.zig").WM_HOTKEY, id, 0);
    try pollAll(o.b, &events);
    const ev = has(events.items, .hotkey) orelse return error.NoHotkey;
    try t.expectEqual(id, ev.hotkey.id);
    p.hotkeyRemove(id);
    try t.expectEqual(@as(usize, 0), o.b.hotkeys.items.len);
}

test "windows: an OLE drop of files on a window is a drop event" {
    if (!enabled()) return;
    var events: std.ArrayListUnmanaged(Event) = .empty;
    defer events.deinit(t.allocator);
    const o = try openHidden(&events);
    defer o.b.deinit();
    const p = o.b.platform();
    p.dropTypes(o.w, .{ .files = true });
    const target = o.b.recOf(o.w).?.drop orelse return error.NoTarget;
    // The helper of the shell draws the drag image of the source app; the
    // calls below also go to it, with a data object that has no image.
    try t.expect(target.helper != null);
    const stub: *const anyopaque = @ptrCast(&fakeStub);
    const table = [12]*const anyopaque{ stub, @ptrCast(&fakeRef), @ptrCast(&fakeRef), @ptrCast(&fakeGet), stub, @ptrCast(&fakeQuery), stub, stub, stub, stub, stub, stub };
    var data: FakeData = .{ .vtbl = &table };
    var effect: u32 = 7;
    _ = target.vtbl.DragEnter(target, &data, 0, .{ .x = 0, .y = 0 }, &effect);
    try t.expectEqual(@as(u32, 1), effect);
    effect = 7;
    _ = target.vtbl.Drop(target, &data, 0, .{ .x = 0, .y = 0 }, &effect);
    try pollAll(o.b, &events);
    var got: ?Event = null;
    for (events.items) |e| if (e == .drop and e.drop.phase == .drop) {
        got = e;
    };
    const d = (got orelse return error.NoDrop).drop;
    try t.expectEqualStrings("C:/a/one.txt\x00C:/two.png", d.files);
    // A window that accepts only text refuses the files.
    p.dropTypes(o.w, .{ .text = true });
    effect = 7;
    _ = target.vtbl.DragEnter(target, &data, 0, .{ .x = 0, .y = 0 }, &effect);
    try t.expectEqual(@as(u32, 0), effect);
    _ = target.vtbl.DragLeave(target);
    p.dropTypes(o.w, .{});
    try t.expect(o.b.recOf(o.w).?.drop == null);
}

// Each widget of Tk and ttk gives UI Automation a node with the control
// type chosen for it and the name of its text (ztk#1227). The widgets are
// the shared list of tests/a11y.zig; the control types go by command, so
// a widget added to that list needs a row here. The disabled state of the
// nodes is a test of tests/a11y.zig, for each backend.
test "windows: each widget has its control type and its name" {
    const uia = @import("../platform/winuia.zig");
    const a11y = @import("../a11y.zig");
    const shared = @import("a11y.zig");
    // The control types of UI Automation: Button 50000, CheckBox 50002,
    // ComboBox 50003, Edit 50004, List 50008, ProgressBar 50012,
    // RadioButton 50013, ScrollBar 50014, Slider 50015, Spinner 50016,
    // Tab 50018, Text 50020, Tree 50023, Group 50026, Document 50030,
    // Pane 50033, Separator 50038.
    const types = [_]struct { []const u8, i32 }{
        .{ "button", 50000 },           .{ "checkbutton", 50002 },
        .{ "radiobutton", 50013 },      .{ "label", 50020 },
        .{ "message", 50020 },
        // A menu button is a Button, as the DropDownButton of WinUI.
                 .{ "menubutton", 50000 },
        .{ "labelframe", 50026 },       .{ "frame", 50026 },
        .{ "entry", 50004 },            .{ "spinbox", 50016 },
        .{ "scale", 50015 },            .{ "scrollbar", 50014 },
        .{ "listbox", 50008 },
        // A text has many lines, tags, and embedded windows: a Document,
        // as UI Automation advises for rich text of many lines.
                 .{ "text", 50030 },
        // A canvas draws its own items: a Pane.
        .{ "canvas", 50033 },           .{ "panedwindow", 50026 },
        .{ "ttk::button", 50000 },      .{ "ttk::checkbutton", 50002 },
        .{ "ttk::radiobutton", 50013 }, .{ "ttk::label", 50020 },
        .{ "ttk::menubutton", 50000 },  .{ "ttk::labelframe", 50026 },
        .{ "ttk::frame", 50026 },       .{ "ttk::entry", 50004 },
        .{ "ttk::spinbox", 50016 },     .{ "ttk::combobox", 50003 },
        .{ "ttk::scale", 50015 },       .{ "ttk::scrollbar", 50014 },
        .{ "ttk::progressbar", 50012 }, .{ "ttk::notebook", 50018 },
        .{ "ttk::treeview", 50023 },    .{ "ttk::separator", 50038 },
        .{ "ttk::panedwindow", 50026 },
    };
    var h: tst.Harness = undefined;
    try h.init();
    defer h.deinit();
    try shared.makeWidgets(&h);
    var nodes: std.ArrayListUnmanaged(plat.AccessNode) = .empty;
    defer nodes.deinit(t.allocator);
    try a11y.collect(t.allocator, h.app.root.?, &nodes);
    var buf: [16]u8 = undefined;
    var bad: u32 = 0;
    for (shared.widgets, 0..) |wd, i| {
        const want = for (types) |row| {
            if (std.mem.eql(u8, row[0], wd.cmd)) break row[1];
        } else {
            tst.noteIf(true, "{s}: no control type in this test", .{wd.cmd});
            bad += 1;
            continue;
        };
        const path = try std.fmt.bufPrint(&buf, ".w{d}", .{i});
        const n = for (nodes.items) |n| {
            if (n.id == a11y.idOf(path)) break n;
        } else {
            tst.noteIf(true, "no node: {s}", .{wd.cmd});
            bad += 1;
            continue;
        };
        const got = uia.controlType(n.role);
        tst.noteIf(got != want, "{s}: control type {d} (role \"{s}\"), wants {d}", .{ wd.cmd, got, n.role, want });
        if (got != want) bad += 1;
        if (wd.text) {
            var name: [16]u8 = undefined;
            try t.expectEqualStrings(try std.fmt.bufPrint(&name, "T{d}", .{i}), n.name);
        }
    }
    try t.expectEqual(@as(u32, 0), bad);
}

// ztk#1344: the time of a message is on the clock of host.nowUs, so the
// latency of ZTK_FRAME_STATS counts from the message and not from about
// 20 ms before it.
test "windows: the time of a message is its age on the tick count, back from now" {
    const inputTime = @import("../render/thread.zig").inputTime;
    // A message of this tick is from now.
    try t.expectEqual(@as(u32, 5000), be.msgTimeAt(5_000_000, 1000, 1000));
    try t.expectEqual(@as(i64, 5_000_000), inputTime(5_000_000, be.msgTimeAt(5_000_000, 1000, 1000)));
    // A message one tick old is 16 ms old, also over the wrap of the tick count.
    try t.expectEqual(@as(u32, 4984), be.msgTimeAt(5_000_000, 1000, 984));
    try t.expectEqual(@as(u32, 4979), be.msgTimeAt(5_000_000, 5, 0xFFFF_FFF0));
    try t.expectEqual(@as(i64, 4_979_000), inputTime(5_000_000, be.msgTimeAt(5_000_000, 5, 0xFFFF_FFF0)));
}

// ztk#1357: `wm geometry +X+Y` moves the frame, and `wm geometry`,
// `winfo rootx`, and `winfo rooty` give the places of the window on the
// screen, in logical pixels.
test "windows: wm geometry places the window, and winfo rootx is on the screen" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    const app = try menuApp(b, &it);
    defer it.deinit();
    defer app.deinit();
    _ = try it.eval("wm geometry . 300x200+120+90; frame .f -width 50 -height 40; place .f -x 10 -y 20; update");
    const win = app.window.?;
    const hwnd = b.hwndOf(win).?;
    var r: w32.RECT = .{};
    _ = w32.GetWindowRect(hwnd, &r);
    try t.expectEqual(@as(i32, @intFromFloat(@round(120 * win.scale))), r.left);
    try t.expectEqual(@as(i32, @intFromFloat(@round(90 * win.scale))), r.top);
    try t.expectEqualStrings("300x200+120+90", try it.str(try it.eval("wm geometry .")));
    var c: w32.POINT = .{ .x = 0, .y = 0 };
    _ = w32.ClientToScreen(hwnd, &c);
    const cx: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(c.x)) / win.scale));
    const cy: i64 = @intFromFloat(@round(@as(f32, @floatFromInt(c.y)) / win.scale));
    try t.expectEqual(cx, try it.int(try it.eval("winfo rootx .")));
    try t.expectEqual(cy + 20, try it.int(try it.eval("winfo rooty .f")));
    try t.expectEqual(cx + 10, try it.int(try it.eval("winfo rootx .f")));
    // A place from the right edge puts the window at the right edge of
    // its monitor, the one that holds it: the test reads that monitor and
    // depends on no layout of the screens.
    _ = try it.eval("wm geometry . -0+0; update");
    _ = w32.GetWindowRect(hwnd, &r);
    var mi: MonitorInfo = .{};
    try t.expect(GetMonitorInfoW(MonitorFromWindow(hwnd, 2), &mi) != 0);
    try t.expect(r.left > mi.monitor.left + @as(i32, @intFromFloat(@round(120 * win.scale))));
    // The frame of the window can reach past the edge by its invisible
    // borders for the resize.
    try t.expect(@abs(r.right - mi.monitor.right) <= @as(i32, @intFromFloat(@round(16 * win.scale))));
}

const MonitorInfo = extern struct {
    size: u32 = @sizeOf(MonitorInfo),
    monitor: w32.RECT = .{},
    work: w32.RECT = .{},
    flags: u32 = 0,
};
extern "user32" fn MonitorFromWindow(hwnd: w32.HWND, flags: u32) callconv(.winapi) ?*anyopaque;
extern "user32" fn GetMonitorInfoW(mon: ?*anyopaque, info: *MonitorInfo) callconv(.winapi) i32;

// ztk#1096: a hidden window keeps the state of wm iconify, and shows
// no window. The tests open no window that shows.
test "windows: wm iconify on a hidden window keeps the state" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    const app = try menuApp(b, &it);
    defer it.deinit();
    defer app.deinit();
    _ = try it.eval("update");
    const hwnd = b.hwndOf(app.window.?).?;
    _ = try it.eval("wm iconify .");
    try t.expectEqualStrings("iconic", try it.str(try it.eval("wm state .")));
    try t.expectEqual(@as(i32, 0), IsWindowVisible(hwnd));
    _ = try it.eval("wm deiconify .");
    try t.expectEqualStrings("normal", try it.str(try it.eval("wm state .")));
}

extern "user32" fn IsWindowVisible(hwnd: w32.HWND) callconv(.winapi) i32;

// ztk#1080: the spell check of Windows gives the misspelled words as
// UTF-8 byte ranges, suggestions for them, and a word that the session
// ignores is no more misspelled.
test "windows: the spell check of Windows finds a misspelled word and suggests" {
    if (!enabled()) return;
    const b = try be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu });
    defer b.deinit();
    const p = b.platform();
    try t.expect(p.hasSpellCheck());
    var out: std.ArrayListUnmanaged(plat.SpellRange) = .empty;
    defer out.deinit(t.allocator);
    const text = "na\u{ef}ve helo world";
    p.spellCheck("en-US", text, &out);
    // A machine with no English dictionary has no result.
    if (out.items.len == 0) return error.SkipZigTest;
    try t.expectEqual(@as(usize, 1), out.items.len);
    try t.expectEqualStrings("helo", text[out.items[0].start..][0..out.items[0].len]);
    const s = p.spellSuggest("en-US", "helo", t.allocator);
    defer {
        for (s) |x| t.allocator.free(x);
        t.allocator.free(s);
    }
    try t.expect(s.len > 0 and s.len <= 5);
    var hello = false;
    for (s) |x| hello = hello or std.mem.eql(u8, x, "hello");
    try t.expect(hello);
    p.spellLearn("en-US", "helo", false);
    out.clearRetainingCapacity();
    p.spellCheck("en-US", text, &out);
    try t.expectEqual(@as(usize, 0), out.items.len);
}

/// The `lParam` of a point of the screen, with signed coordinates.
fn lparamScreen(x: c_int, y: c_int) w32.LPARAM {
    const ux: u32 = @as(u16, @bitCast(@as(i16, @intCast(x))));
    const uy: u32 = @as(u16, @bitCast(@as(i16, @intCast(y))));
    return @intCast((uy << 16) | ux);
}

fn evalInt(it: *ztcl.Interp, script: []const u8) !c_int {
    const v = try it.eval(script);
    return std.fmt.parseInt(c_int, try it.str(v), 10);
}

test "windows: ztk::titlebar replaces the caption, and a press on the bar outside its widgets moves the window" {
    if (!enabled()) return;
    const cap = @import("../platform/wincaption.zig");
    const b = be.Win32.init(t.allocator, .{ .visible = false, .renderer = .cpu }) catch |e| {
        tst.note("SKIP: no Win32 backend ({s})", .{@errorName(e)});
        return;
    };
    defer b.deinit();
    var it: ztcl.Interp = undefined;
    try it.init(t.allocator);
    defer it.deinit();
    const app = try App.init(t.allocator, &it, .{ .platform = b.platform(), .io = t.io, .render_mode = .threaded, .animations = false });
    defer app.deinit();
    _ = try it.eval("wm geometry . 400x300; set tb [ztk::titlebar .]; ttk::button $tb.b -text New; pack $tb.b -side left -padx 8; label .l -text Body; pack .l; update");
    app.render.flush();
    const hwnd = b.hwndOf(app.window.?).?;
    const scale = app.window.?.scale;
    // The client area starts at the top of the window.
    var wr: w32.RECT = .{};
    _ = w32.GetWindowRect(hwnd, &wr);
    var origin: w32.POINT = .{ .x = wr.left, .y = wr.top };
    _ = w32.ScreenToClient(hwnd, &origin);
    try t.expectEqual(@as(c_int, 0), origin.y);
    // The bar is the top row, less the room of the buttons of the caption.
    const bar_h = try evalInt(&it, "winfo height $tb");
    try t.expect(@as(f32, @floatFromInt(bar_h)) * scale >= @as(f32, @floatFromInt(cap.systemHeight(hwnd))) - 1);
    try t.expectEqual(try evalInt(&it, "winfo width ."), try evalInt(&it, "winfo width $tb") + @as(c_int, @intFromFloat(@ceil(cap.buttonsWidth(hwnd, scale)))));
    try t.expect(try evalInt(&it, "winfo y .l") >= bar_h);
    // A point of the client area, in logical pixels, on the screen.
    const Hit = struct {
        fn at(h: w32.HWND, wr0: w32.RECT, o: w32.POINT, s: f32, x: c_int, y: c_int) w32.LRESULT {
            const sx = wr0.left - o.x + @as(c_int, @intFromFloat(@round(@as(f32, @floatFromInt(x)) * s)));
            const sy = wr0.top - o.y + @as(c_int, @intFromFloat(@round(@as(f32, @floatFromInt(y)) * s)));
            return w32.SendMessageW(h, cap.WM_NCHITTEST, 0, lparamScreen(sx, sy));
        }
    };
    const bx = try evalInt(&it, "expr {[winfo x $tb] + [winfo x $tb.b] + [winfo width $tb.b] / 2}");
    const by = try evalInt(&it, "expr {[winfo y $tb.b] + [winfo height $tb.b] / 2}");
    try t.expectEqual(w32.HTCLIENT, Hit.at(hwnd, wr, origin, scale, bx, by));
    try t.expectEqual(cap.HTCAPTION, Hit.at(hwnd, wr, origin, scale, bx + 80, by));
    try t.expectEqual(w32.HTCLIENT, Hit.at(hwnd, wr, origin, scale, bx, bar_h + 20));
    try t.expectEqual(cap.HTTOP, Hit.at(hwnd, wr, origin, scale, bx + 80, 0));
    // A taller widget makes the bar taller.
    _ = try it.eval("$tb.b configure -padding 20; update");
    try t.expect(try evalInt(&it, "winfo height $tb") > bar_h);
    // destroy gives the caption back.
    _ = try it.eval("destroy $tb; update");
    _ = w32.GetWindowRect(hwnd, &wr);
    origin = .{ .x = wr.left, .y = wr.top };
    _ = w32.ScreenToClient(hwnd, &origin);
    try t.expect(origin.y < 0);
    // The caption of the system is back above the client area.
    try t.expectEqual(cap.HTCAPTION, w32.SendMessageW(hwnd, cap.WM_NCHITTEST, 0, lparamScreen(@divTrunc(wr.left + wr.right, 2), wr.top - @divTrunc(origin.y, 2))));
}
