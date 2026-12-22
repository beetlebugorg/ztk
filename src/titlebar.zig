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
//! the bar starts a move after a drag of `drag_threshold` pixels, as
//! GTK does. A double click, button 2, and button 3 do the actions of
//! the settings of the desktop (`plat.TitlebarPrefs`): by default the
//! double click toggles the maximized state and button 3 shows the
//! window menu of the compositor. A button acts at the release over the
//! same button. The `button-layout` text of the desktop (`left:right`)
//! places the buttons, and the actions that the compositor lacks
//! (`plat.WmCaps`) hide theirs. A long title ends with an ellipsis. The
//! design follows the gtk plugin of libdecor 0.2.5 (MIT); no code is
//! copied. `pointer` handles each pointer event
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
const font = @import("text/font.zig");

/// The width of the resize band inside each side, in logical pixels.
pub const edge: i32 = 4;
/// The length of a corner zone along each edge, in logical pixels.
pub const corner: i32 = 14;
/// The side of a button and the gap between the buttons.
const button_side: i32 = 24;
const button_gap: i32 = 8;
/// The distance of a drag on the title before the move starts (GTK).
pub const drag_threshold: i32 = 8;
/// The layout of the buttons with no setting of the desktop.
pub const default_layout = ":minimize,maximize,close";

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
    /// The point of a press of button 1 on the title, until the drag
    /// starts the move or the release ends it.
    drag_from: ?geom.Point = null,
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

    /// `caps` are the actions of the compositor: a button with no action
    /// is hidden. `bl` places the buttons at the left and the right.
    pub fn of(width: i32, bar_h: i32, maximize: bool, caps: plat.WmCaps, bl: ButtonLayout) Layout {
        var l: Layout = .{ .width = width, .height = bar_h, .buttons = .{ null, null, null }, .title = .{} };
        const side = @min(button_side, @max(bar_h - 4, 1));
        const y = @divTrunc(bar_h - side, 2);
        const pad = @divTrunc(bar_h - side, 2);
        const shown = struct {
            fn f(s: Slot, mx: bool, c: plat.WmCaps) bool {
                return switch (s) {
                    .maximize => mx and c.maximize,
                    .minimize => c.minimize,
                    else => true,
                };
            }
        }.f;
        // The left side from the left edge, in its order.
        var x = pad;
        var left_end: i32 = 0;
        for (bl.left[0..bl.nl]) |s| {
            if (!shown(s, maximize, caps)) continue;
            if (s == .spacer) {
                x += @divTrunc(side, 2);
                continue;
            }
            l.buttons[@backingInt(s.button())] = .{ .x = x, .y = y, .w = side, .h = side };
            left_end = x + side;
            x += side + button_gap;
        }
        // The right side from the right edge, from its last name.
        x = width - pad - side;
        var right_start = width;
        var i = bl.nr;
        while (i > 0) {
            i -= 1;
            const s = bl.right[i];
            if (!shown(s, maximize, caps)) continue;
            if (s == .spacer) {
                x -= @divTrunc(side, 2);
                continue;
            }
            l.buttons[@backingInt(s.button())] = .{ .x = x, .y = y, .w = side, .h = side };
            right_start = x;
            x -= side + button_gap;
        }
        // The title is in the middle of the bar, with room for the buttons on each side.
        const room = @max(left_end, width - right_start) + button_gap;
        l.title = .{ .x = room, .y = 0, .w = @max(width - 2 * room, 0), .h = bar_h };
        return l;
    }
};

/// A name of `button-layout` that ztk draws: the three buttons and a gap.
pub const Slot = enum {
    minimize,
    maximize,
    close,
    spacer,

    fn button(s: Slot) Button {
        return switch (s) {
            .minimize => .minimize,
            .maximize => .maximize,
            else => .close,
        };
    }
};

/// The buttons of each side of the bar.
pub const ButtonLayout = struct {
    left: [8]Slot = undefined,
    nl: u8 = 0,
    right: [8]Slot = undefined,
    nr: u8 = 0,

    /// Reads a `button-layout` text: the names of the left side, a colon,
    /// and the names of the right side, each list split by commas. A text
    /// with no colon is all left. A button that comes twice keeps its
    /// first place; `appmenu`, `icon`, and an unknown name are skipped.
    pub fn parse(text: []const u8) ButtonLayout {
        var bl: ButtonLayout = .{};
        var seen: [3]bool = @splat(false);
        const colon = std.mem.indexOfScalar(u8, text, ':');
        const sides = [2][]const u8{ if (colon) |c| text[0..c] else text, if (colon) |c| text[c + 1 ..] else "" };
        for (sides, 0..) |side, si| {
            var it = std.mem.tokenizeAny(u8, side, ", ");
            while (it.next()) |name| {
                const s = std.meta.stringToEnum(Slot, name) orelse continue;
                if (s != .spacer) {
                    if (seen[@backingInt(s)]) continue;
                    seen[@backingInt(s)] = true;
                }
                if (si == 0 and bl.nl < bl.left.len) {
                    bl.left[bl.nl] = s;
                    bl.nl += 1;
                } else if (si == 1 and bl.nr < bl.right.len) {
                    bl.right[bl.nr] = s;
                    bl.nr += 1;
                }
            }
        }
        return bl;
    }

    /// The layout of the settings: the default with no setting.
    pub fn ofPrefs(p: *const plat.TitlebarPrefs) ButtonLayout {
        const s = p.button_layout.get();
        return parse(if (s.len == 0) default_layout else s);
    }
};

/// The font of a Pango name, as `titlebar-font` gives it: the family,
/// the style words, and the size in points, such as `Cantarell Bold 11`.
/// The family is a part of `name`. Null: a name with no family.
pub fn pangoFont(name: []const u8, base: font.FontDesc) ?font.FontDesc {
    var f = base;
    var end = std.mem.trimEnd(u8, name, " ");
    // The size: the last word, in points.
    if (std.mem.lastIndexOfScalar(u8, end, ' ')) |sp| {
        if (std.fmt.parseFloat(f32, end[sp + 1 ..])) |pt| {
            if (pt > 0 and pt < 200) f.size = pt * 96.0 / 72.0;
            end = std.mem.trimEnd(u8, end[0..sp], " ");
        } else |_| {}
    }
    // The style words before the size.
    while (std.mem.lastIndexOfScalar(u8, end, ' ')) |sp| {
        const w = end[sp + 1 ..];
        const styles = [_]struct { n: []const u8, weight: u16 = 0, italic: bool = false }{
            .{ .n = "Bold", .weight = 700 },    .{ .n = "Semi-Bold", .weight = 600 }, .{ .n = "Semibold", .weight = 600 },
            .{ .n = "Medium", .weight = 500 },  .{ .n = "Light", .weight = 300 },     .{ .n = "Heavy", .weight = 900 },
            .{ .n = "Italic", .italic = true }, .{ .n = "Oblique", .italic = true },  .{ .n = "Regular" },
            .{ .n = "Normal" },
        };
        const st = for (styles) |s| {
            if (std.ascii.eqlIgnoreCase(s.n, w)) break s;
        } else break;
        if (st.weight != 0) f.weight = st.weight;
        if (st.italic) f.italic = true;
        end = std.mem.trimEnd(u8, end[0..sp], " ");
    }
    end = std.mem.trimEnd(u8, end, ", ");
    if (end.len == 0) return null;
    f.family = end;
    return f;
}

/// The length of the longest start of `text`, at a character boundary,
/// whose width with an ellipsis after it fits in `max_w`. `measure` gives
/// the width of a text.
pub fn ellipsisCut(text: []const u8, max_w: i32, ctx: anytype, comptime measure: fn (@TypeOf(ctx), []const u8) i32) usize {
    var buf: [512]u8 = undefined;
    var best: usize = 0;
    var i: usize = 0;
    while (i < text.len and i + ellipsis.len <= buf.len) {
        const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
        const next = @min(i + n, text.len);
        if (next + ellipsis.len > buf.len) break;
        @memcpy(buf[0..next], text[0..next]);
        @memcpy(buf[next..][0..ellipsis.len], ellipsis);
        if (measure(ctx, buf[0 .. next + ellipsis.len]) > max_w) break;
        best = next;
        i = next;
    }
    return best;
}

const ellipsis = "\u{2026}";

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
    // The `titlebar-font` of the desktop; the family is in the settings
    // of the backend, which live as long as the backend.
    if (app.platform.vtable.titlebarPrefs) |f| if (f(app.platform.ptr)) |p| {
        if (p.font.len > 0) if (pangoFont(p.font.get(), bar.font)) |ft| {
            bar.font = ft;
        };
    };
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
    const prefs = app.platform.titlebarPrefs();
    return .{ .l = Layout.of(top.geom.w, height(top), resizable(app, top), d.caps, ButtonLayout.ofPrefs(&prefs)), .d = d };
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
            if (st.drag_from) |from| {
                if (dragged(from, floor(m.x), floor(m.y))) {
                    st.drag_from = null;
                    app.platform.windowAction(win, .move);
                }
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
                if (st.drag_from != null and b.button == 1) {
                    st.drag_from = null;
                    return true;
                }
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
                .title => {
                    const prefs = app.platform.titlebarPrefs();
                    const at: geom.Point = .{ .x = floor(b.x), .y = floor(b.y) };
                    switch (b.button) {
                        1 => {
                            const double = if (st.last_press_ms) |last| b.time_ms -% last <= prefs.double_click_ms else false;
                            if (double) {
                                st.last_press_ms = null;
                                st.drag_from = null;
                                barAction(app, top, win, lo.d, prefs.double_click, at);
                            } else {
                                st.last_press_ms = b.time_ms;
                                st.drag_from = at;
                            }
                        },
                        2 => barAction(app, top, win, lo.d, prefs.middle_click, at),
                        3 => barAction(app, top, win, lo.d, prefs.right_click, at),
                        else => {},
                    }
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

/// True when the pointer went `drag_threshold` pixels or more from the press.
pub fn dragged(from: geom.Point, x: i32, y: i32) bool {
    const dx: i64 = x - from.x;
    const dy: i64 = y - from.y;
    return dx * dx + dy * dy >= @as(i64, drag_threshold) * drag_threshold;
}

/// Does an action of a click on the title, when the window and the
/// compositor have it.
fn barAction(app: *App, top: *Widget, win: *plat.Window, d: plat.Decorations, a: plat.TitlebarAction, at: geom.Point) void {
    switch (a) {
        .none => {},
        .toggle_maximize => if (resizable(app, top) and d.caps.maximize)
            app.platform.windowAction(win, if (d.maximized) .unmaximize else .maximize),
        .minimize => if (d.caps.minimize) app.platform.windowAction(win, .minimize),
        .menu => if (d.caps.window_menu) app.platform.windowAction(win, .{ .menu = at }),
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
        var title = titleOf(app, top);
        const tw = paint.textSize(app, title, text.font).w;
        // A long title ends with an ellipsis, and the box clips it.
        var buf: [512]u8 = undefined;
        if (tw > l.title.w) {
            const Ctx = struct { app: *App, font: font.FontDesc };
            const cut = ellipsisCut(title, l.title.w, Ctx{ .app = app, .font = text.font }, struct {
                fn f(c: Ctx, s: []const u8) i32 {
                    return paint.textSize(c.app, s, c.font).w;
                }
            }.f);
            if (cut + ellipsis.len <= buf.len) {
                @memcpy(buf[0..cut], title[0..cut]);
                @memcpy(buf[cut..][0..ellipsis.len], ellipsis);
                title = buf[0 .. cut + ellipsis.len];
            }
        }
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
    const l = Layout.of(400, 36, true, .{}, .parse(default_layout));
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
    const fixed = Layout.of(400, 36, false, .{}, .parse(default_layout));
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
    const none = Layout.of(400, 36, true, .{ .minimize = false, .maximize = false, .window_menu = false }, .parse(default_layout));
    try t.expect(none.buttons[@backingInt(Button.minimize)] == null);
    try t.expect(none.buttons[@backingInt(Button.maximize)] == null);
    try t.expect(none.buttons[@backingInt(Button.close)] != null);
    const all = Layout.of(400, 36, true, .{}, .parse(default_layout));
    try t.expect(none.title.w > all.title.w);
    const no_min = Layout.of(400, 36, true, .{ .minimize = false }, .parse(default_layout));
    try t.expect(no_min.buttons[@backingInt(Button.maximize)] != null and no_min.buttons[@backingInt(Button.minimize)] == null);
}

test "titlebar: the button-layout text of the desktop" {
    const t = std.testing;
    const def = ButtonLayout.parse(default_layout);
    try t.expectEqual(@as(u8, 0), def.nl);
    try t.expectEqualSlices(Slot, &.{ .minimize, .maximize, .close }, def.right[0..def.nr]);
    const c = ButtonLayout.parse(":close");
    try t.expectEqualSlices(Slot, &.{.close}, c.right[0..c.nr]);
    const lft = ButtonLayout.parse("close,minimize:");
    try t.expectEqualSlices(Slot, &.{ .close, .minimize }, lft.left[0..lft.nl]);
    try t.expectEqual(@as(u8, 0), lft.nr);
    const app = ButtonLayout.parse("appmenu:minimize,maximize,close");
    try t.expectEqual(@as(u8, 0), app.nl);
    try t.expectEqual(@as(u8, 3), app.nr);
    const empty = ButtonLayout.parse("");
    try t.expectEqual(@as(u8, 0), empty.nl + empty.nr);
    const bad = ButtonLayout.parse("icon,frob:close,close,spacer,shade");
    try t.expectEqual(@as(u8, 0), bad.nl);
    try t.expectEqualSlices(Slot, &.{ .close, .spacer }, bad.right[0..bad.nr]);
    // An empty setting is the default.
    try t.expectEqual(@as(u8, 3), ButtonLayout.ofPrefs(&.{}).nr);
}

test "titlebar: the boxes of a layout with buttons at the left" {
    const t = std.testing;
    const l = Layout.of(400, 36, true, .{}, .parse("close:minimize"));
    const close = l.buttons[@backingInt(Button.close)].?;
    const min = l.buttons[@backingInt(Button.minimize)].?;
    try t.expect(close.x < 50 and min.x > 350);
    try t.expect(l.buttons[@backingInt(Button.maximize)] == null);
    try t.expectEqual(Hit{ .button = .close }, hit(l, 300, true, close.x + 1, close.y + 1));
    // The title stays in the middle, clear of both sides.
    try t.expect(l.title.x >= close.x + close.w and l.title.x + l.title.w <= min.x);
    // The capabilities filter the layout.
    const nomin = Layout.of(400, 36, true, .{ .minimize = false }, .parse("close:minimize"));
    try t.expect(nomin.buttons[@backingInt(Button.minimize)] == null);
}

test "titlebar: the drag threshold of the move" {
    const t = std.testing;
    const p: geom.Point = .{ .x = 100, .y = 10 };
    try t.expect(!dragged(p, 105, 14));
    try t.expect(dragged(p, 108, 10));
    try t.expect(dragged(p, 94, 4));
}

test "titlebar: the ellipsis of a long title" {
    const t = std.testing;
    // Each byte is 10 pixels wide.
    const m = struct {
        fn f(_: void, s: []const u8) i32 {
            return @intCast(s.len * 10);
        }
    }.f;
    // "…" is 3 bytes: 30 pixels. 100 pixels hold 7 bytes of text.
    try t.expectEqual(@as(usize, 7), ellipsisCut("a long window title", 100, {}, m));
    try t.expectEqual(@as(usize, 0), ellipsisCut("abc", 20, {}, m));
    // The cut stays at a character boundary.
    try t.expectEqual(@as(usize, 1), ellipsisCut("a\u{e9}b", 55, {}, m));
}

test "titlebar: the font of titlebar-font" {
    const t = std.testing;
    const f = pangoFont("Cantarell Bold 11", .{}).?;
    try t.expectEqualStrings("Cantarell", f.family);
    try t.expectEqual(@as(u16, 700), f.weight);
    try t.expectApproxEqAbs(@as(f32, 14.6667), f.size, 0.01);
    const g = pangoFont("DejaVu Sans Oblique 10", .{}).?;
    try t.expectEqualStrings("DejaVu Sans", g.family);
    try t.expect(g.italic);
    try t.expectEqualStrings("Noto Sans", pangoFont("Noto Sans", .{}).?.family);
    try t.expect(pangoFont(" 11", .{}) == null);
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
