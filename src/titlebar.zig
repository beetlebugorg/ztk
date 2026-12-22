//! The title bar that the core draws for a window with no frame of the
//! system (client-side decorations). A backend asks for it through
//! `Platform.decorations`: the Wayland backend does so on a compositor
//! with no `zxdg_decoration_manager_v1` (GNOME, weston), or when the
//! compositor answers `client_side`.
//!
//! The bar is a row at the top of the toplevel, above the drawn menu bar,
//! so the content of the toplevel goes below it (`height` is part of the
//! extra insets of the toplevel). The bar paints with the scene of the
//! toplevel, so the Vulkan and the CPU renderer draw it with the same
//! quads. It has the `wm title` text in the middle and the buttons
//! minimize, maximize, and close on the right. The style comes from the
//! parts `::titlebar`, `::titlebar-button`, `::titlebar-button-hover`,
//! and `::titlebar-close-hover` of the class `Toplevel` (and `:root` for ".").
//!
//! `hit` is a pure function of the window size, the bar height, and the
//! state. A band of `edge` logical pixels inside each side of the window
//! starts a resize, and a corner zone of `corner` pixels along each edge
//! starts a resize of two edges. A maximized, full screen, or tiled
//! window, or a window with `wm resizable` off, has no band. The rest of
//! the bar starts a move. A double click toggles the maximized state,
//! button 3 shows the window menu of the compositor, and a button acts at
//! the release over the same button. `pointer` handles each pointer event
//! of the bar and the band before the widgets see it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const event = @import("base/event.zig");
const plat = @import("platform/platform.zig");
const paint = @import("paint.zig");
const path = @import("path.zig");
const scene = @import("scene.zig");
const widget = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;
const Style = @import("style.zig").Style;

/// The width of the resize band inside each side, in logical pixels.
pub const edge: i32 = 4;
/// The length of a corner zone along each edge, in logical pixels.
pub const corner: i32 = 14;
/// The side of a button and the gap between the buttons.
const button_side: i32 = 24;
const button_gap: i32 = 8;
/// The longest time between the presses of a double click.
const double_ms: u32 = 400;

pub const Button = enum { minimize, maximize, close };

/// The part of the frame at a point.
pub const Hit = union(enum) {
    none,
    title,
    button: Button,
    edge: plat.Edges,
};

/// The state of the bar of one toplevel, in its `wm` state.
pub const State = struct {
    hover: ?Button = null,
    pressed: ?Button = null,
    last_press_ms: ?u32 = null,
    /// The decorations at the last check, to see a change.
    last: plat.Decorations = .{},
};

/// The boxes of the bar of a window of one width.
pub const Layout = struct {
    width: i32,
    height: i32,
    /// The boxes of the buttons, or null for a button that the window does not show.
    buttons: [3]?geom.Rect,
    /// The box of the title text.
    title: geom.Rect,

    /// `caps` are the actions of the compositor: a button with no action is hidden.
    pub fn of(width: i32, bar_h: i32, maximize: bool, caps: plat.WmCaps) Layout {
        var l: Layout = .{ .width = width, .height = bar_h, .buttons = .{ null, null, null }, .title = .{} };
        const side = @min(button_side, @max(bar_h - 4, 1));
        const y = @divTrunc(bar_h - side, 2);
        var x = width - @divTrunc(bar_h - side, 2) - side;
        var left = width;
        const order = [_]Button{ .close, .maximize, .minimize };
        for (order) |b| {
            if (b == .maximize and !(maximize and caps.maximize)) continue;
            if (b == .minimize and !caps.minimize) continue;
            l.buttons[@backingInt(b)] = .{ .x = x, .y = y, .w = side, .h = side };
            left = x;
            x -= side + button_gap;
        }
        // The title is in the middle of the bar, with room for the buttons on each side.
        const room = width - left + button_gap;
        l.title = .{ .x = room, .y = 0, .w = @max(width - 2 * room, 0), .h = bar_h };
        return l;
    }
};

/// The part of the frame at a point of the window. `edges` is false for a
/// window with no resize band.
pub fn hit(l: Layout, window_h: i32, edges: bool, x: i32, y: i32) Hit {
    if (x < 0 or y < 0 or x >= l.width or y >= window_h) return .none;
    if (edges) {
        var e: plat.Edges = .{};
        const near_l = x < edge;
        const near_r = x >= l.width - edge;
        const near_t = y < edge;
        const near_b = y >= window_h - edge;
        if (near_l or near_r or near_t or near_b) {
            e.left = near_l or ((near_t or near_b) and x < corner);
            e.right = near_r or ((near_t or near_b) and x >= l.width - corner);
            e.top = near_t or ((near_l or near_r) and y < corner);
            e.bottom = near_b or ((near_l or near_r) and y >= window_h - corner);
            return .{ .edge = e };
        }
    }
    if (y >= l.height) return .none;
    for (l.buttons, 0..) |r, i| if (r) |b| {
        if (x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h) return .{ .button = @fromBackingInt(@intCast(i)) };
    };
    return .title;
}

/// The pointer shape of a part of the frame.
pub fn cursorOf(h: Hit) plat.Cursor {
    return switch (h) {
        .edge => |e| if ((e.top and e.left) or (e.bottom and e.right))
            .nwse_resize
        else if ((e.top and e.right) or (e.bottom and e.left))
            .nesw_resize
        else if (e.top or e.bottom)
            .ns_resize
        else
            .ew_resize,
        else => .default,
    };
}

fn decorations(app: *App, top: *Widget) ?plat.Decorations {
    const win = app.winOf(top) orelse return null;
    const d = app.platform.decorations(win);
    if (!d.client or d.fullscreen) return null;
    if (std.mem.eql(u8, app.wmOf(top).prop("overrideredirect"), "1")) return null;
    return d;
}

fn resizable(app: *App, top: *Widget) bool {
    const r = app.wmOf(top).resizable;
    return r[0] or r[1];
}

/// The style of the row of the bar. A theme with no rule for the bar
/// gives the background of the toplevel.
fn barStyle(top: *Widget) Style {
    const app = top.app;
    app.ensureStyle(top);
    var bar = app.styles.compute(top, "titlebar", &top.style, app.env);
    if (bar.background.a == 0) bar.background = top.style.background;
    return bar;
}

const Parts = struct {
    bar: Style,
    button: Style,
    hover: Style,
    close_hover: Style,

    fn of(top: *Widget) Parts {
        const app = top.app;
        const bar = barStyle(top);
        return .{
            .bar = bar,
            .button = app.styles.compute(top, "titlebar-button", &bar, app.env),
            .hover = app.styles.compute(top, "titlebar-button-hover", &bar, app.env),
            .close_hover = app.styles.compute(top, "titlebar-close-hover", &bar, app.env),
        };
    }
};

fn barHeight(top: *Widget, bar: *const Style) i32 {
    const h = paint.lineHeight(top.app, bar.font) + paint.insets(bar).vertical();
    return @max(h, bar.min_height, button_side + 4);
}

/// The height of the bar of a toplevel, or 0 when the toplevel has none.
/// With widgets in the bar (`ztk::titlebar`), the bar has their height
/// when it is the larger.
pub fn height(top: *Widget) i32 {
    const app = top.app;
    _ = decorations(app, top) orelse return 0;
    const bar = barStyle(top);
    const own = barHeight(top, &bar);
    const cb = app.wmOf(top).content.bar orelse return own;
    return @max(own, cb.req.h);
}

/// True when the core draws the bar of the toplevel.
pub fn active(top: *Widget) bool {
    return decorations(top.app, top) != null;
}

/// The room of the widgets of `ztk::titlebar` in the bar that the core
/// draws: the height of the bar, and at the right the buttons.
pub fn slots(top: *Widget) plat.TitlebarSlots {
    const lo = layoutOf(top) orelse return .{};
    var left = lo.l.width;
    for (lo.l.buttons) |r| if (r) |b| {
        left = @min(left, b.x);
    };
    const bar = barStyle(top);
    return .{
        .height = @floatFromInt(barHeight(top, &bar)),
        .left = 0,
        .right = @floatFromInt(lo.l.width - left + button_gap),
    };
}

/// True when the point of the window is on a widget of `ztk::titlebar`:
/// the widget gets the event, and the bar does not move the window.
fn onContent(top: *Widget, x: i32, y: i32) bool {
    const cb = top.app.wmOf(top).content.bar orelse return false;
    var buf: [64]geom.Rect = undefined;
    for (@import("titlebar_content.zig").holes(cb, &buf)) |r| {
        if (x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h) return true;
    }
    return false;
}

fn layoutOf(top: *Widget) ?struct { l: Layout, d: plat.Decorations } {
    const app = top.app;
    const d = decorations(app, top) orelse return null;
    return .{ .l = Layout.of(top.geom.w, height(top), resizable(app, top), d.caps), .d = d };
}

fn hasEdges(app: *App, top: *Widget, d: plat.Decorations) bool {
    return !d.maximized and !d.tiled and resizable(app, top);
}

/// Checks the decorations of the window of a toplevel. A change lays out
/// and paints the toplevel again: the content moves below the bar.
pub fn sync(app: *App, top: *Widget) void {
    const win = app.winOf(top) orelse return;
    const d = app.platform.decorations(win);
    const st = &app.wmOf(top).titlebar;
    if (std.meta.eql(st.last, d)) return;
    const bar_changed = (st.last.client and !st.last.fullscreen) != (d.client and !d.fullscreen);
    st.last = d;
    top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    if (bar_changed) setGeometry(app, top);
}

/// Gives the window of a toplevel the size of its `wm geometry` and the
/// height of the bar: the bar is outside that size, as a frame of the
/// system is.
pub fn setGeometry(app: *App, top: *Widget) void {
    const g = app.wmOf(top).geometry orelse return;
    app.setTopSize(top, .{ .w = g.w, .h = g.h +| height(top) });
}

fn repaint(top: *Widget) void {
    top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn setHover(top: *Widget, st: *State, b: ?Button) void {
    if (st.hover == b) return;
    st.hover = b;
    repaint(top);
}

/// Handles a pointer event of the window of a toplevel. True: the event
/// is on the bar or on a resize band, and the widgets do not get it.
pub fn pointer(app: *App, ev: event.Event, top: *Widget) bool {
    const st = &app.wmOf(top).titlebar;
    const lo = layoutOf(top) orelse {
        st.hover = null;
        st.pressed = null;
        return false;
    };
    const win = app.winOf(top) orelse return false;
    const edges = hasEdges(app, top, lo.d);
    switch (ev) {
        .motion => |m| {
            var h = hit(lo.l, top.geom.h, edges, floor(m.x), floor(m.y));
            if (h == .title and st.pressed == null and onContent(top, floor(m.x), floor(m.y))) h = .none;
            if (st.pressed != null) {
                setHover(top, st, if (h == .button and h.button == st.pressed.?) st.pressed else null);
                return true;
            }
            if (h == .none) {
                setHover(top, st, null);
                return false;
            }
            setHover(top, st, if (h == .button) h.button else null);
            const shape = cursorOf(h);
            const ds = &app.dispatch;
            if (ds.cursor == null or ds.cursor.? != shape or ds.cursor_win != @as(*const anyopaque, win)) {
                ds.cursor = shape;
                ds.cursor_win = win;
                app.platform.setCursor(win, shape);
            }
            return true;
        },
        .button => |b| {
            var h = hit(lo.l, top.geom.h, edges, floor(b.x), floor(b.y));
            if (h == .title and b.pressed and onContent(top, floor(b.x), floor(b.y))) h = .none;
            if (!b.pressed) {
                const p = st.pressed orelse return h != .none;
                st.pressed = null;
                repaint(top);
                if (b.button == 1 and h == .button and h.button == p) act(app, top, win, lo.d, p);
                return true;
            }
            switch (h) {
                .none => return false,
                .edge => |e| if (b.button == 1) app.platform.windowAction(win, .{ .resize = e }),
                .button => |which| if (b.button == 1) {
                    st.pressed = which;
                    repaint(top);
                },
                .title => if (b.button == 1) {
                    const double = if (st.last_press_ms) |last| b.time_ms -% last <= double_ms else false;
                    if (double and resizable(app, top)) {
                        st.last_press_ms = null;
                        app.platform.windowAction(win, if (lo.d.maximized) .unmaximize else .maximize);
                    } else {
                        st.last_press_ms = b.time_ms;
                        app.platform.windowAction(win, .move);
                    }
                } else if (b.button == 3 and lo.d.caps.window_menu) {
                    app.platform.windowAction(win, .{ .menu = .{ .x = floor(b.x), .y = floor(b.y) } });
                },
            }
            return true;
        },
        .leave => {
            setHover(top, st, null);
            return false;
        },
        else => return false,
    }
}

fn floor(v: f32) i32 {
    if (!(v > -1e6 and v < 1e6)) return -1;
    return @intFromFloat(@floor(v));
}

fn act(app: *App, top: *Widget, win: *plat.Window, d: plat.Decorations, b: Button) void {
    switch (b) {
        .minimize => app.platform.windowAction(win, .minimize),
        .maximize => app.platform.windowAction(win, if (d.maximized) .unmaximize else .maximize),
        .close => app.closeTop(top),
    }
}

/// The title text of a toplevel, as `wm title` gives it.
fn titleOf(app: *App, top: *Widget) []const u8 {
    const t = app.wmOf(top).title;
    if (t.len > 0) return t;
    return if (top == app.root) app.app_name else top.name();
}

/// Paints the bar of a toplevel at the top of its window.
pub fn paintBar(app: *App, top: *Widget, b: *scene.Builder) !void {
    const lo = layoutOf(top) orelse return;
    const st = &app.wmOf(top).titlebar;
    const ps = Parts.of(top);
    const l = lo.l;
    try paint.styledBox(b, .{ .x = 0, .y = 0, .w = l.width, .h = l.height }, &ps.bar);
    var text = ps.bar;
    if (!lo.d.active) text.color.a = @intFromFloat(@as(f32, @floatFromInt(text.color.a)) * 0.55);
    // With widgets in the bar (`ztk::titlebar`) the script has the row,
    // and the bar shows no title.
    if (app.wmOf(top).content.bar == null) {
        const title = titleOf(app, top);
        const tw = paint.textSize(app, title, text.font).w;
        // A long title starts at the left of its box, and the box clips it.
        b.pushClip(l.title);
        try paint.label(top, b, l.title, title, &text, if (tw > l.title.w) .w else .center, .left);
        b.popClip();
    }
    for (l.buttons, 0..) |r, i| if (r) |box| {
        const which: Button = @fromBackingInt(@intCast(i));
        const on = st.hover == which or st.pressed == which;
        var bs = if (!on) ps.button else if (which == .close) ps.close_hover else ps.hover;
        if (!lo.d.active and !on) bs.color.a = text.color.a;
        try paint.styledBox(b, box, &bs);
        try glyph(app, b, box, which, lo.d.maximized, bs.color);
    };
}

/// The mark of a button: a line, a square or two squares, or a cross.
fn glyph(app: *App, b: *scene.Builder, r: geom.Rect, which: Button, maximized: bool, color: geom.Color) !void {
    const cx = @as(f32, @floatFromInt(r.x)) + @as(f32, @floatFromInt(r.w)) / 2;
    const cy = @as(f32, @floatFromInt(r.y)) + @as(f32, @floatFromInt(r.h)) / 2;
    const k: f32 = 4.5;
    const lw: f32 = 1.2;
    var sh: path.Shape = .{};
    defer sh.deinit(app.gpa);
    switch (which) {
        .minimize => try sh.stroke(app.gpa, &.{ .{ .x = cx - k, .y = cy + 0.5 }, .{ .x = cx + k, .y = cy + 0.5 } }, lw, false),
        .maximize => if (maximized) {
            const s: f32 = 3.5;
            try sh.stroke(app.gpa, &.{ .{ .x = cx - k + 2, .y = cy - k }, .{ .x = cx + k, .y = cy - k }, .{ .x = cx + k, .y = cy + k - 2 } }, lw, false);
            try sh.stroke(app.gpa, &.{ .{ .x = cx - k, .y = cy - k + 2 }, .{ .x = cx + s - 1, .y = cy - k + 2 }, .{ .x = cx + s - 1, .y = cy + k }, .{ .x = cx - k, .y = cy + k }, .{ .x = cx - k, .y = cy - k + 2 } }, lw, false);
        } else {
            try sh.stroke(app.gpa, &.{ .{ .x = cx - k, .y = cy - k }, .{ .x = cx + k, .y = cy - k }, .{ .x = cx + k, .y = cy + k }, .{ .x = cx - k, .y = cy + k }, .{ .x = cx - k, .y = cy - k } }, lw, false);
        },
        .close => {
            try sh.stroke(app.gpa, &.{ .{ .x = cx - k, .y = cy - k }, .{ .x = cx + k, .y = cy + k } }, lw, true);
            try sh.stroke(app.gpa, &.{ .{ .x = cx + k, .y = cy - k }, .{ .x = cx - k, .y = cy + k } }, lw, true);
        },
    }
    try paint.fillShape(b, &sh, color, 1);
}

test "titlebar: hit finds the bar, the buttons, and the edges" {
    const t = std.testing;
    const l = Layout.of(400, 36, true, .{});
    const close = l.buttons[@backingInt(Button.close)].?;
    const max = l.buttons[@backingInt(Button.maximize)].?;
    const min = l.buttons[@backingInt(Button.minimize)].?;
    // The buttons go from the right: close, maximize, minimize.
    try t.expect(close.x > max.x and max.x > min.x);
    try t.expectEqual(@as(i32, 400), close.x + close.w + @divTrunc(36 - close.h, 2));
    try t.expectEqual(Hit{ .button = .close }, hit(l, 300, true, close.x + 3, close.y + 3));
    try t.expectEqual(Hit{ .button = .minimize }, hit(l, 300, true, min.x + min.w - 1, min.y));
    try t.expectEqual(Hit.title, hit(l, 300, true, 200, 20));
    try t.expectEqual(Hit.title, hit(l, 300, true, max.x - 1, 20));
    try t.expectEqual(Hit.none, hit(l, 300, true, 200, 36));
    try t.expectEqual(Hit.none, hit(l, 300, true, -1, 20));
    // The edges and the corners.
    try t.expectEqual(Hit{ .edge = .{ .top = true } }, hit(l, 300, true, 200, 0));
    try t.expectEqual(Hit{ .edge = .{ .left = true } }, hit(l, 300, true, 0, 150));
    try t.expectEqual(Hit{ .edge = .{ .right = true } }, hit(l, 300, true, 399, 150));
    try t.expectEqual(Hit{ .edge = .{ .bottom = true } }, hit(l, 300, true, 200, 299));
    try t.expectEqual(Hit{ .edge = .{ .top = true, .left = true } }, hit(l, 300, true, 0, 0));
    try t.expectEqual(Hit{ .edge = .{ .top = true, .left = true } }, hit(l, 300, true, 10, 2));
    try t.expectEqual(Hit{ .edge = .{ .top = true, .right = true } }, hit(l, 300, true, 398, 10));
    try t.expectEqual(Hit{ .edge = .{ .bottom = true, .right = true } }, hit(l, 300, true, 399, 299));
    try t.expectEqual(Hit{ .edge = .{ .bottom = true, .left = true } }, hit(l, 300, true, 2, 290));
    // With no band, the edge of the bar starts a move and the content has no edge.
    try t.expectEqual(Hit.title, hit(l, 300, false, 200, 0));
    try t.expectEqual(Hit.none, hit(l, 300, false, 0, 150));
    // A window that is not resizable has no maximize button.
    const fixed = Layout.of(400, 36, false, .{});
    try t.expect(fixed.buttons[@backingInt(Button.maximize)] == null);
    try t.expect(fixed.buttons[@backingInt(Button.minimize)] != null);
}

test "titlebar: the cursor of each edge" {
    const t = std.testing;
    try t.expectEqual(plat.Cursor.nwse_resize, cursorOf(.{ .edge = .{ .top = true, .left = true } }));
    try t.expectEqual(plat.Cursor.nesw_resize, cursorOf(.{ .edge = .{ .bottom = true, .left = true } }));
    try t.expectEqual(plat.Cursor.ns_resize, cursorOf(.{ .edge = .{ .bottom = true } }));
    try t.expectEqual(plat.Cursor.ew_resize, cursorOf(.{ .edge = .{ .right = true } }));
    try t.expectEqual(plat.Cursor.default, cursorOf(.title));
}

test "titlebar: the buttons follow the capabilities of the compositor" {
    const t = std.testing;
    const none = Layout.of(400, 36, true, .{ .minimize = false, .maximize = false, .window_menu = false });
    try t.expect(none.buttons[@backingInt(Button.minimize)] == null);
    try t.expect(none.buttons[@backingInt(Button.maximize)] == null);
    try t.expect(none.buttons[@backingInt(Button.close)] != null);
    const all = Layout.of(400, 36, true, .{});
    try t.expect(none.title.w > all.title.w);
    const no_min = Layout.of(400, 36, true, .{ .minimize = false });
    try t.expect(no_min.buttons[@backingInt(Button.maximize)] != null and no_min.buttons[@backingInt(Button.minimize)] == null);
}

/// The inputs of `frameLimits`. `min` and `max` are sizes of the
/// toplevel; `current` and a `min` from the content already count the bar.
pub const LimitsIn = struct {
    min: geom.Size,
    /// True: `min` is the size of `wm minsize`, with no bar.
    min_from_script: bool,
    /// The size of `wm maxsize`, with no bar, or null for no limit.
    max: ?geom.Size,
    resizable: [2]bool,
    current: geom.Size,
    bar: i32,
};

/// The least and the largest size of the window geometry, as
/// `xdg_toplevel.set_min_size` and `set_max_size` take them (0: no limit).
pub const Limits = struct { min: geom.Size, max: geom.Size };

/// The size limits of the frame, after the design of
/// `libdecor_frame_apply_limits` of libdecor 0.2.5: the sizes of the
/// script get the height of the drawn bar, and a dimension that is not
/// resizable has the current size as its least and largest size. The
/// window geometry has no shadow margin, so the limits count none.
pub fn frameLimits(in: LimitsIn) Limits {
    var min = in.min;
    if (in.min_from_script) min.h += in.bar;
    var max: geom.Size = if (in.max) |m| .{ .w = m.w, .h = m.h + in.bar } else .{};
    if (!in.resizable[0] and in.current.w > 0) {
        min.w = in.current.w;
        max.w = in.current.w;
    }
    if (!in.resizable[1] and in.current.h > 0) {
        min.h = in.current.h;
        max.h = in.current.h;
    }
    if (max.w > 0) min.w = @min(min.w, max.w);
    if (max.h > 0) min.h = @min(min.h, max.h);
    return .{ .min = min, .max = max };
}

test "titlebar: the size limits of the frame" {
    const t = std.testing;
    const base: LimitsIn = .{ .min = .{ .w = 300, .h = 200 }, .min_from_script = true, .max = null, .resizable = .{ true, true }, .current = .{ .w = 500, .h = 436 }, .bar = 36 };
    // wm minsize gets the bar; no wm maxsize is no limit.
    try t.expectEqual(Limits{ .min = .{ .w = 300, .h = 236 }, .max = .{} }, frameLimits(base));
    var in = base;
    in.max = .{ .w = 800, .h = 600 };
    try t.expectEqual(Limits{ .min = .{ .w = 300, .h = 236 }, .max = .{ .w = 800, .h = 636 } }, frameLimits(in));
    // A least size from the content counts the bar already.
    in.min_from_script = false;
    try t.expectEqual(@as(i32, 200), frameLimits(in).min.h);
    // wm resizable . 0 0: the least and the largest size are the current size.
    in = base;
    in.resizable = .{ false, false };
    try t.expectEqual(Limits{ .min = .{ .w = 500, .h = 436 }, .max = .{ .w = 500, .h = 436 } }, frameLimits(in));
    // Only the width is fixed.
    in.resizable = .{ false, true };
    try t.expectEqual(Limits{ .min = .{ .w = 500, .h = 236 }, .max = .{ .w = 500, .h = 0 } }, frameLimits(in));
    // With no drawn bar, the sizes stay.
    in = base;
    in.bar = 0;
    try t.expectEqual(@as(i32, 200), frameLimits(in).min.h);
}
