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
//! `::titlebar-close-hover`, and `::titlebar-backdrop` (the bar of a
//! window that is not active) of the class `Toplevel` (and `:root` for
//! "."). The `border-radius` of `::frame` rounds the top corners of a
//! window with a margin.
//!
//! The surface can have a margin around the window geometry
//! (`Decorations.margin`): the frame paints the `box-shadow` of the part
//! `::frame` into it, and the content starts at the margin. The core
//! counts from the corner of the geometry, so a point in the margin has a
//! negative coordinate or one past the size.
//!
//! `hitIn` is a pure function of the window size, the bar height, the
//! margin, and the state. The margin and a band of `edge` logical pixels
//! inside each side of the window start a resize, and a corner zone of
//! `corner` pixels, or of the margin when it is larger, along each edge
//! starts a resize of two edges. A maximized or full screen window, or a
//! window with `wm resizable` off, has no band, and a tiled edge has none.
//! A drag on the rest of the bar starts a move once it passes
//! `drag_threshold`. A double click, a middle click, and a right click
//! run the actions of the desktop (`plat.TitlebarPrefs`: by default the
//! maximized state, nothing, and the window menu of the compositor), and
//! a button acts at the release over the same button. `pointer` handles
//! each pointer event of the bar and the band before the widgets see it.
//!
//! The order of the buttons at each end, the font of the title, and the
//! time of a double click also come from the desktop (`Layout.ofPrefs`).
//! A title that does not fit ends with an ellipsis (`elide`).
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
/// The distance of a drag on the title before the move starts, as the
/// drag threshold of GTK.
pub const drag_threshold: f32 = 8;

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
    /// The point of a press of button 1 on the title, until a drag past
    /// `drag_threshold` starts the move or the release ends it.
    drag_from: ?[2]f32 = null,
    /// The preferences of the desktop at the last check.
    prefs: plat.TitlebarPrefs = .{},
    /// The decorations at the last check, to see a change.
    last: plat.Decorations = .{},
    /// The smallest and the largest size at the last send to the backend.
    limits: ?Limits = null,
};

/// The smallest and the largest size of a window, the drawn bar included.
pub const Limits = struct { min: geom.Size, max: geom.Size };

/// The limits of a window from `wm minsize`, `wm maxsize`, and `wm
/// resizable`, with the height of a drawn bar added: a compositor counts
/// the bar in the size of the window. An axis that is not resizable has
/// the current size as both limits. `bar` is 0 for a window with no
/// drawn bar.
pub fn limitsOf(minsize: geom.Size, maxsize: geom.Size, resizable_: [2]bool, size: geom.Size, bar: i32) Limits {
    var l: Limits = .{
        .min = .{ .w = minsize.w, .h = minsize.h +| bar },
        .max = .{ .w = maxsize.w, .h = maxsize.h +| bar },
    };
    if (!resizable_[0]) {
        l.min.w = size.w;
        l.max.w = size.w;
    }
    if (!resizable_[1]) {
        l.min.h = size.h;
        l.max.h = size.h;
    }
    return l;
}

/// Sends the limits of a toplevel to its backend when they changed. A
/// backend with no `setMaxSize` gets only the smallest size of `wm
/// minsize`, as before: it handles `wm resizable` itself.
pub fn applyLimits(app: *App, top: *Widget) void {
    const win = app.winOf(top) orelse return;
    const wms = app.wmOf(top);
    const vt = app.platform.vtable;
    const l: Limits = if (vt.setMaxSize != null)
        limitsOf(wms.minsize, wms.maxsize, wms.resizable, .{ .w = top.geom.w, .h = top.geom.h }, height(top))
    else
        .{ .min = wms.minsize, .max = .{} };
    if (wms.titlebar.limits) |old| if (std.meta.eql(old, l)) return;
    wms.titlebar.limits = l;
    vt.setMinSize(app.platform.ptr, win, l.min);
    if (vt.setMaxSize) |f| f(app.platform.ptr, win, l.max);
}

/// The boxes of the bar of a window of one width.
pub const Layout = struct {
    width: i32,
    height: i32,
    /// The boxes of the buttons, or null for a button that the window does not show.
    buttons: [3]?geom.Rect,
    /// The box of the title text.
    title: geom.Rect,

    /// `maximize` and `minimize` say which of those buttons the bar shows.
    pub fn of(width: i32, bar_h: i32, maximize: bool, minimize: bool) Layout {
        return ofPrefs(width, bar_h, .{}, maximize, minimize);
    }

    /// The boxes with the button layout of the desktop: the buttons of
    /// `prefs.left` from the left end and those of `prefs.right` at the
    /// right end, in their order. A spacer is a gap of one button.
    pub fn ofPrefs(width: i32, bar_h: i32, prefs: plat.TitlebarPrefs, maximize: bool, minimize: bool) Layout {
        var l: Layout = .{ .width = width, .height = bar_h, .buttons = .{ null, null, null }, .title = .{} };
        const side = @min(button_side, @max(bar_h - 4, 1));
        const y = @divTrunc(bar_h - side, 2);
        const pad = @divTrunc(bar_h - side, 2);
        // The ends of the buttons at each side, as the room of the title.
        var used: [2]i32 = .{ 0, 0 };
        for ([_]*const plat.TitlebarPrefs.Side{ &prefs.left, &prefs.right }, 0..) |s, k| {
            const items = s.slice();
            var x: i32 = pad;
            var n: usize = 0;
            while (n < items.len) : (n += 1) {
                // The right end counts from the right, so it goes in reverse.
                const it = if (k == 0) items[n] else items[items.len - 1 - n];
                const b: ?Button = switch (it) {
                    .spacer => null,
                    .minimize => if (minimize) .minimize else continue,
                    .maximize => if (maximize) .maximize else continue,
                    .close => .close,
                };
                if (b) |which| {
                    const bx = if (k == 0) x else width - x - side;
                    l.buttons[@backingInt(which)] = .{ .x = bx, .y = y, .w = side, .h = side };
                }
                used[k] = x + side;
                x += side + button_gap;
            }
        }
        // The title is in the middle of the bar, with room for the buttons on each side.
        const room = @max(used[0], used[1]) + button_gap;
        l.title = .{ .x = room, .y = 0, .w = @max(width - 2 * room, 0), .h = bar_h };
        return l;
    }
};

/// The part of the frame at a point of the window. `edges` is false for a
/// window with no resize band.
pub fn hit(l: Layout, window_h: i32, edges: bool, x: i32, y: i32) Hit {
    return hitIn(l, window_h, edges, .{}, x, y);
}

/// The part of the frame at a point, with the margin `m` of the surface
/// around the window geometry. The point counts from the corner of the
/// geometry, so a point in the margin has a negative coordinate or one
/// past the size. The margin is the outer part of the resize area, and a
/// corner zone reaches as far as the margin along each edge, at least
/// `corner`. A point in the margin of a window with no edges is `none`.
pub fn hitIn(l: Layout, window_h: i32, edges: bool, m: geom.Insets, x: i32, y: i32) Hit {
    if (x < -m.left or y < -m.top or x >= l.width + m.right or y >= window_h + m.bottom) return .none;
    const inside = x >= 0 and y >= 0 and x < l.width and y < window_h;
    if (edges) {
        var e: plat.Edges = .{};
        const near_l = x < edge;
        const near_r = x >= l.width - edge;
        const near_t = y < edge;
        const near_b = y >= window_h - edge;
        if (near_l or near_r or near_t or near_b) {
            const cl = @max(corner, m.left);
            const cr = @max(corner, m.right);
            const ct = @max(corner, m.top);
            const cb = @max(corner, m.bottom);
            e.left = near_l or ((near_t or near_b) and x < cl);
            e.right = near_r or ((near_t or near_b) and x >= l.width - cr);
            e.top = near_t or ((near_l or near_r) and y < ct);
            e.bottom = near_b or ((near_l or near_r) and y >= window_h - cb);
            return .{ .edge = e };
        }
    }
    if (!inside or y >= l.height) return .none;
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
    // The font of the title from the desktop: points to logical pixels.
    const p = &app.wmOf(top).titlebar.prefs;
    if (p.font_family_len > 0) {
        bar.font.family = p.family();
        if (p.font_points > 0) bar.font.size = p.font_points * 96.0 / 72.0;
        bar.font.weight = p.font_weight;
        bar.font.italic = p.font_italic;
    }
    return bar;
}

const Parts = struct {
    bar: Style,
    button: Style,
    hover: Style,
    close_hover: Style,
    backdrop: Style,

    fn of(top: *Widget) Parts {
        const app = top.app;
        const bar = barStyle(top);
        return .{
            .bar = bar,
            .button = app.styles.compute(top, "titlebar-button", &bar, app.env),
            .hover = app.styles.compute(top, "titlebar-button-hover", &bar, app.env),
            .close_hover = app.styles.compute(top, "titlebar-close-hover", &bar, app.env),
            .backdrop = app.styles.compute(top, "titlebar-backdrop", &bar, app.env),
        };
    }
};

fn barHeight(top: *Widget, bar: *const Style) i32 {
    const h = paint.lineHeight(top.app, bar.font) + paint.insets(bar).vertical();
    return @max(h, bar.min_height, button_side + 4);
}

/// The height of the bar of a toplevel, or 0 when the toplevel has none.
pub fn height(top: *Widget) i32 {
    const app = top.app;
    _ = decorations(app, top) orelse return 0;
    const bar = barStyle(top);
    return barHeight(top, &bar);
}

fn layoutOf(top: *Widget) ?struct { l: Layout, d: plat.Decorations } {
    const app = top.app;
    const d = decorations(app, top) orelse return null;
    const bar = barStyle(top);
    const prefs = &app.wmOf(top).titlebar.prefs;
    return .{ .l = Layout.ofPrefs(top.geom.w, barHeight(top, &bar), prefs.*, resizable(app, top) and d.caps.maximize, d.caps.minimize), .d = d };
}

fn hasEdges(app: *App, top: *Widget, d: plat.Decorations) bool {
    return !d.maximized and resizable(app, top);
}

/// The part of the frame at a point of a toplevel. A tiled edge does not
/// resize: the compositor places it.
fn hitTop(top: *Widget, lo: anytype, edges: bool, x: i32, y: i32) Hit {
    const h = hitIn(lo.l, top.geom.h, edges, lo.d.margin, x, y);
    if (h != .edge) return h;
    const e: u4 = @as(u4, @bitCast(h.edge)) & ~@as(u4, @bitCast(lo.d.tiled_edges));
    if (e == 0) return hitIn(lo.l, top.geom.h, false, lo.d.margin, x, y);
    return .{ .edge = @bitCast(e) };
}

fn inGeometry(top: *Widget, x: i32, y: i32) bool {
    return x >= 0 and y >= 0 and x < top.geom.w and y < top.geom.h;
}

/// The margin of the surface of a toplevel around its geometry, or none
/// when the core draws no frame for it.
pub fn margin(app: *App, top: *Widget) geom.Insets {
    const d = decorations(app, top) orelse return .{};
    return d.margin;
}

/// Paints the shadow of the frame of a toplevel into the margin `m`: the
/// `box-shadow` of the part `::frame`. A tiled window has no shadow. The
/// background of the toplevel fills the geometry, as the clear color
/// does for a window with no margin.
pub fn paintFrame(app: *App, top: *Widget, b: *scene.Builder, m: geom.Insets) !void {
    const d = decorations(app, top) orelse return;
    const r: geom.Rect = .{ .x = m.left, .y = m.top, .w = top.geom.w, .h = top.geom.h };
    const rad = topRadii(app, top);
    const radii = [4]f32{ rad[0], rad[1], 0, 0 };
    if (!d.tiled) {
        const fs = frameStyle(app, top);
        if (fs.shadow) |sh| try b.shadow(r, radii, sh);
    }
    try b.box(r, .{ .fill = top.style.background, .radii = radii });
}

fn frameStyle(app: *App, top: *Widget) Style {
    app.ensureStyle(top);
    return app.styles.compute(top, "frame", &top.style, app.env);
}

/// The radii of the top corners of a window with a drawn frame: the
/// `border-radius` of the part `::frame`, at the top left and the top
/// right. A window with no margin (maximized, tiled, or with no alpha)
/// has square corners: the corners outside the radius would show the
/// clear color.
pub fn topRadii(app: *App, top: *Widget) [2]f32 {
    if (std.meta.eql(margin(app, top), geom.Insets{})) return .{ 0, 0 };
    const fs = frameStyle(app, top);
    return .{ @max(fs.radius[0], 0), @max(fs.radius[1], 0) };
}

/// Checks the decorations of the window of a toplevel. A change lays out
/// and paints the toplevel again: the content moves below the bar.
pub fn sync(app: *App, top: *Widget) void {
    const win = app.winOf(top) orelse return;
    // A backend with no `setMaxSize` gets the limits only from `wm`.
    if (app.platform.vtable.setMaxSize != null) applyLimits(app, top);
    const d = app.platform.decorations(win);
    const st = &app.wmOf(top).titlebar;
    // The preferences of the desktop: the buttons, the font, and the clicks.
    if (d.client) {
        const p = app.platform.titlebarPrefs();
        if (!std.meta.eql(st.prefs, p)) {
            st.prefs = p;
            top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            // The height of the bar follows the font.
            setGeometry(app, top);
        }
    }
    if (std.meta.eql(st.last, d)) return;
    const bar_changed = (st.last.client and !st.last.fullscreen) != (d.client and !d.fullscreen);
    st.last = d;
    top.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    if (bar_changed) setGeometry(app, top);
    // The height of the bar is in the limits.
    if (app.platform.vtable.setMaxSize != null) applyLimits(app, top);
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
            // A drag on the title starts the move past the threshold, as
            // the gesture of the gtk plugin of libdecor.
            if (st.drag_from) |from| {
                if (!m.mods.button1) {
                    st.drag_from = null;
                } else {
                    if (@abs(m.x - from[0]) >= drag_threshold or @abs(m.y - from[1]) >= drag_threshold) {
                        st.drag_from = null;
                        app.platform.windowAction(win, .move);
                    }
                    return true;
                }
            }
            const h = hitTop(top, lo, edges, floor(m.x), floor(m.y));
            if (st.pressed != null) {
                setHover(top, st, if (h == .button and h.button == st.pressed.?) st.pressed else null);
                return true;
            }
            if (h == .none) {
                setHover(top, st, null);
                // The margin outside the geometry has no widget.
                if (inGeometry(top, floor(m.x), floor(m.y))) return false;
                setShape(app, win, .default);
                return true;
            }
            setHover(top, st, if (h == .button) h.button else null);
            setShape(app, win, cursorOf(h));
            return true;
        },
        .button => |b| {
            const h = hitTop(top, lo, edges, floor(b.x), floor(b.y));
            const outside = !inGeometry(top, floor(b.x), floor(b.y));
            if (!b.pressed) {
                if (b.button == 1 and st.drag_from != null) {
                    st.drag_from = null;
                    return true;
                }
                const p = st.pressed orelse return h != .none or outside;
                st.pressed = null;
                repaint(top);
                if (b.button == 1 and h == .button and h.button == p) act(app, top, win, lo.d, p);
                return true;
            }
            switch (h) {
                .none => return outside,
                .edge => |e| if (b.button == 1) app.platform.windowAction(win, .{ .resize = e }),
                .button => |which| if (b.button == 1) {
                    st.pressed = which;
                    repaint(top);
                },
                .title => {
                    const action: plat.TitlebarPrefs.Action = switch (b.button) {
                        1 => blk: {
                            const double = if (st.last_press_ms) |last| b.time_ms -% last <= st.prefs.double_ms else false;
                            if (double) {
                                st.last_press_ms = null;
                                st.drag_from = null;
                                break :blk st.prefs.double_click;
                            }
                            st.last_press_ms = b.time_ms;
                            st.drag_from = .{ b.x, b.y };
                            break :blk .none;
                        },
                        2 => st.prefs.middle_click,
                        3 => st.prefs.right_click,
                        else => .none,
                    };
                    runAction(app, top, win, lo.d, action, floor(b.x), floor(b.y));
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

/// An action of a click on the title, from the preferences of the
/// desktop. An action that the compositor does not offer does nothing.
fn runAction(app: *App, top: *Widget, win: *plat.Window, d: plat.Decorations, a: plat.TitlebarPrefs.Action, x: i32, y: i32) void {
    switch (a) {
        .none => {},
        .toggle_maximize => if (resizable(app, top) and d.caps.maximize) {
            app.platform.windowAction(win, if (d.maximized) .unmaximize else .maximize);
        },
        .minimize => if (d.caps.minimize) app.platform.windowAction(win, .minimize),
        .menu => if (d.caps.window_menu) app.platform.windowAction(win, .{ .menu = .{ .x = x, .y = y } }),
    }
}

fn setShape(app: *App, win: *plat.Window, shape: plat.Cursor) void {
    const ds = &app.dispatch;
    if (ds.cursor == null or ds.cursor.? != shape or ds.cursor_win != @as(*const anyopaque, win)) {
        ds.cursor = shape;
        ds.cursor_win = win;
        app.platform.setCursor(win, shape);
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
/// The bytes of a title that `elide` measures; a longer title is cut there.
const max_title = 512;

/// A title that fits a width: the title, or its longest start with an
/// ellipsis at the end. The start ends at a character, and its spaces at
/// the end go.
fn elide(app: *App, title: []const u8, font: anytype, width: i32, buf: *[max_title + 3]u8) []const u8 {
    if (paint.textSize(app, title, font).w <= width) return title;
    const text = title[0..@min(title.len, max_title)];
    // The ends of the characters, for a search of the longest start that fits.
    var ends: [max_title + 1]usize = undefined;
    var n: usize = 0;
    var i: usize = 0;
    ends[n] = 0;
    n += 1;
    while (i < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        i = @min(i + len, text.len);
        ends[n] = i;
        n += 1;
    }
    var lo: usize = 0;
    var hi: usize = n - 1;
    while (lo < hi) {
        const mid = (lo + hi + 1) / 2;
        if (paint.textSize(app, withEllipsis(buf, text[0..ends[mid]]), font).w <= width) lo = mid else hi = mid - 1;
    }
    return withEllipsis(buf, text[0..ends[lo]]);
}

/// The title that the bar of a toplevel shows, for the tests. It lives
/// until the next call.
pub fn elidedForTest(top: *Widget) []const u8 {
    const S = struct {
        var buf: [max_title + 3]u8 = undefined;
    };
    const lo = layoutOf(top) orelse return "";
    const bar = barStyle(top);
    return elide(top.app, titleOf(top.app, top), bar.font, lo.l.title.w, &S.buf);
}

fn withEllipsis(buf: *[max_title + 3]u8, start: []const u8) []const u8 {
    const s = std.mem.trimEnd(u8, start, " ");
    @memcpy(buf[0..s.len], s);
    @memcpy(buf[s.len..][0..3], "\u{2026}");
    return buf[0 .. s.len + 3];
}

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
    // The bar has the top corners of the window, and the colors of the
    // part `::titlebar-backdrop` when the window is not active.
    var bar = ps.bar;
    const rad = topRadii(app, top);
    bar.radius = .{ rad[0], rad[1], 0, 0 };
    if (!lo.d.active and ps.backdrop.background.a != 0) bar.background = ps.backdrop.background;
    try paint.styledBox(b, .{ .x = 0, .y = 0, .w = l.width, .h = l.height }, &bar);
    var text = ps.bar;
    if (!lo.d.active) text.color.a = @intFromFloat(@as(f32, @floatFromInt(text.color.a)) * 0.55);
    var buf: [max_title + 3]u8 = undefined;
    const title = elide(app, titleOf(app, top), text.font, l.title.w, &buf);
    b.pushClip(l.title);
    try paint.label(top, b, l.title, title, &text, .center, .left);
    b.popClip();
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
    const l = Layout.of(400, 36, true, true);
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
    const fixed = Layout.of(400, 36, false, true);
    try t.expect(fixed.buttons[@backingInt(Button.maximize)] == null);
    try t.expect(fixed.buttons[@backingInt(Button.minimize)] != null);
    // A compositor with no minimize in wm_capabilities: only the close button.
    const bare = Layout.of(400, 36, false, false);
    try t.expect(bare.buttons[@backingInt(Button.minimize)] == null);
    try t.expect(bare.buttons[@backingInt(Button.close)] != null);
    try t.expect(bare.title.w > fixed.title.w);
}

test "titlebar: the limits of a window count the bar" {
    const t = std.testing;
    const l = limitsOf(.{ .w = 300, .h = 200 }, .{ .w = 800, .h = 600 }, .{ true, true }, .{ .w = 400, .h = 336 }, 36);
    try t.expectEqual(Limits{ .min = .{ .w = 300, .h = 236 }, .max = .{ .w = 800, .h = 636 } }, l);
    // No drawn bar: the limits of wm.
    const n = limitsOf(.{ .w = 300, .h = 200 }, .{ .w = 800, .h = 600 }, .{ true, true }, .{ .w = 400, .h = 300 }, 0);
    try t.expectEqual(Limits{ .min = .{ .w = 300, .h = 200 }, .max = .{ .w = 800, .h = 600 } }, n);
    // wm resizable . 0 0: both limits are the current size.
    const f = limitsOf(.{ .w = 1, .h = 1 }, .{ .w = 10000, .h = 10000 }, .{ false, false }, .{ .w = 400, .h = 336 }, 36);
    try t.expectEqual(Limits{ .min = .{ .w = 400, .h = 336 }, .max = .{ .w = 400, .h = 336 } }, f);
    // One axis.
    const h = limitsOf(.{ .w = 1, .h = 1 }, .{ .w = 10000, .h = 10000 }, .{ true, false }, .{ .w = 400, .h = 336 }, 36);
    try t.expectEqual(Limits{ .min = .{ .w = 1, .h = 336 }, .max = .{ .w = 10000, .h = 336 } }, h);
}

test "titlebar: the cursor of each edge" {
    const t = std.testing;
    try t.expectEqual(plat.Cursor.nwse_resize, cursorOf(.{ .edge = .{ .top = true, .left = true } }));
    try t.expectEqual(plat.Cursor.nesw_resize, cursorOf(.{ .edge = .{ .bottom = true, .left = true } }));
    try t.expectEqual(plat.Cursor.ns_resize, cursorOf(.{ .edge = .{ .bottom = true } }));
    try t.expectEqual(plat.Cursor.ew_resize, cursorOf(.{ .edge = .{ .right = true } }));
    try t.expectEqual(plat.Cursor.default, cursorOf(.title));
}
