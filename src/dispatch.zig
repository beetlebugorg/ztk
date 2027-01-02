//! From a backend `Event` to widget events. The pointer goes to the
//! widget under it. A press gives that widget the pointer until all
//! buttons are up, so `Motion` and `ButtonRelease` go to it. The state
//! bits `hover` and `pressed` follow the pointer. Several `motion` events
//! in a row for one window collapse to the last one. Each other event is
//! kept in order, so no key or button event is lost when a frame is slow.
//! The holder of the pointer is valid only while the backend reports a
//! button down. A motion or a press with no button down ends a hold whose
//! release never came.
//! `event generate` builds a widget event and delivers it at once.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const flex = @import("flex.zig");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const bind = @import("bind.zig");
const focus_mod = @import("focus.zig");
const grab = @import("grab.zig");
const event = @import("base/event.zig");
const keysym = @import("base/keysym.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Cursor = @import("platform/platform.zig").Cursor;
const options = @import("options.zig");
const WidgetEvent = bind.WidgetEvent;
const Value = ztcl.Value;

/// The last event of one kind, a press or a release of a button or of a
/// key: its window (the serial of the widget), its button or key code,
/// its place on the screen, its time, its count, and the count of the
/// events of its kind for any button.
const Last = struct { win: u64 = 0, detail: u32 = 0, x: i32 = 0, y: i32 = 0, time_ms: u32 = 0, count: u8 = 0, any: u8 = 0 };

/// The widget of a scroll gesture with phases (AppKit). The gesture and its
/// momentum stay with the widget where the first step came, also when the
/// pointer or the content moves, as in a native view. A touch of the
/// trackpad starts a new one.
pub const Latch = struct {
    /// True while a step with a phase runs.
    live: bool = false,
    taken: bool = false,
    /// Null when the widget and all above it are deleted.
    target: ?*Widget = null,
    /// The flex or grid container that scrolls, across and down.
    pages: [2]Page = .{ .{}, .{} },

    /// `widget` is null for a container that was deleted: the rest of the
    /// gesture moves nothing.
    pub const Page = struct { taken: bool = false, widget: ?*Widget = null };
};

pub const State = struct {
    /// The gesture of a trackpad that scrolls now.
    latch: Latch = .{},
    /// The widget that has the hover bit.
    hover: ?*Widget = null,
    /// The widget that holds the pointer during a press.
    grab: ?*Widget = null,
    /// The drag of the thumb of a flex or grid container that scrolls:
    /// it takes the motion and the release of the press (ztk#2281).
    thumb: ?flex.ThumbDrag = null,
    /// The last press and release of a button and of a key, for the count
    /// of Double and Triple (`countEvent`).
    last: [4]Last = @splat(.{}),
    serial: u32 = 0,
    /// The pointer shape that the backend shows. Null before the first motion.
    cursor: ?Cursor = null,
    /// The window of that shape.
    cursor_win: ?*const anyopaque = null,
    /// The last position of the pointer, in the coordinates of its toplevel.
    pointer: struct { x: i32 = 0, y: i32 = 0 } = .{},
    /// The toplevel whose window got the input that runs now. A grab or a
    /// posted menu can send it to a widget of another toplevel.
    input_top: ?*Widget = null,
    /// The place of the pointer on the screen, for the Leave and Enter
    /// of the idle time: after a warp, after the hovered window is
    /// deleted, and after a toplevel maps or unmaps under the pointer.
    root_ptr: struct { x: i32 = 0, y: i32 = 0 } = .{},
    ptr_known: bool = false,
    rehover_pending: bool = false,
    /// A warp or a deleted window fixed `root_ptr` and `ptr_top`, the
    /// toplevel of `pointer`. An input of the pointer clears it.
    root_fixed: bool = false,
    ptr_top: [256]u8 = undefined,
    ptr_top_len: usize = 0,
    /// The hovered window was deleted: the path of its parent, for the
    /// crossing from it (TkPointerDeadWindow of tkPointer.c). An empty
    /// parent: the window was a toplevel.
    lost: bool = false,
    lost_parent: [256]u8 = undefined,
    lost_parent_len: usize = 0,
    /// The fingers on a touch screen and the widget where each began, for
    /// `<<TouchBegan>>`, `<<TouchMoved>>`, and `<<TouchEnded>>`.
    fingers: [10]Finger = @splat(.{}),

    /// The first finger: the pointer, a tap, or a scroll (`gesture.zig`).
    gesture: @import("gesture.zig").State = .{},
    /// The fingers that move a view of their own beside the first finger.
    sides: @import("gesture.zig").Sides = .{ .{}, .{} },

    /// The fingers after the first one that hold a control of their own
    /// (`gesture.zig`, `holdBegin`).
    holds: [9]Hold = @splat(.{}),

    pub const Finger = struct { id: u32 = 0, widget: ?*Widget = null };

    /// A finger after the first one on a control: the control has the
    /// press of button 1 of this finger until the finger ends, as the
    /// widget of a press has the pointer of a mouse. `inside` is true
    /// while the finger is over the control. `ending` is true while the
    /// release of the finger runs: the script of the release can wait, and
    /// a new finger with the same number is then not this hold.
    pub const Hold = struct { id: u32 = 0, widget: ?*Widget = null, top: ?*Widget = null, inside: bool = false, ending: bool = false, last: [2]f32 = .{ 0, 0 } };

    /// A widget that is deleted must not stay in the state.
    pub fn forget(s: *State, w: *const Widget) void {
        s.gesture.forget(w);
        for (&s.sides) |*sd| if (sd.target == w or sd.top == w) {
            sd.* = .{};
        };
        if (s.latch.target == w) s.latch.target = heir(w);
        for (&s.latch.pages) |*p| if (p.widget == w) {
            p.widget = null;
        };
        if (s.hover == w) s.hover = null;
        if (s.grab == w) s.grab = null;
        if (s.input_top == w) s.input_top = null;
        if (s.thumb) |t| if (t.w == w) {
            s.thumb = null;
        };
        for (&s.fingers) |*f| if (f.widget == w) {
            f.widget = heir(w);
        };
        for (&s.holds) |*h| if (h.widget == w or h.top == w) {
            h.* = .{};
        };
    }

    /// The widget that gets the rest of a finger when `w` is deleted under
    /// it: the nearest one above that stays, as the release of a mouse
    /// button goes on to the window under the pointer. So the end of each
    /// finger arrives (ztk#2538). Null when the window of the finger goes.
    fn heir(w: *const Widget) ?*Widget {
        var cur = w;
        while (!cur.isToplevel()) {
            const p = cur.parent orelse return null;
            if (p.alive()) return p;
            cur = p;
        }
        return null;
    }
};

/// Sends the virtual event of one finger to the widget where the finger
/// began: `<<TouchBegan>>`, `<<TouchMoved>>`, or `<<TouchEnded>>` (also
/// for a cancel), with `%x` and `%y` in that widget, `%d` the ID of the
/// finger, and `%t` the time of the event. When that widget is deleted, the
/// nearest one above it that stays gets the rest. Each finger gives them, the
/// first one too, beside its pointer events. At most 10 fingers at a time.
pub fn touchFinger(app: *App, t: @FieldType(event.Event, "touch"), top: *Widget) void {
    const s = &app.dispatch;
    const px: i32 = @intFromFloat(@floor(std.math.clamp(t.x, -1e6, 1e6)));
    const py: i32 = @intFromFloat(@floor(std.math.clamp(t.y, -1e6, 1e6)));
    var slot: ?*State.Finger = null;
    for (&s.fingers) |*f| if (f.widget != null and f.id == t.id) {
        slot = f;
    };
    if (t.phase == .began) {
        if (slot == null) for (&s.fingers) |*f| if (f.widget == null) {
            slot = f;
            break;
        };
        const f = slot orelse return;
        f.* = .{ .id = t.id, .widget = widgetAt(top, px, py) };
    }
    const f = slot orelse return;
    const w = f.widget orelse return;
    const name: []const u8 = switch (t.phase) {
        .began => "TouchBegan",
        .moved => "TouchMoved",
        .ended, .cancelled => "TouchEnded",
    };
    if (t.phase == .ended or t.phase == .cancelled) f.widget = null;
    var buf: [16]u8 = undefined;
    const data = std.fmt.bufPrint(&buf, "{d}", .{t.id}) catch return;
    const o = rootOrigin(w);
    const ev: WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name, .data = data, .x = px - o.x, .y = py - o.y, .time_ms = t.time_ms, .serial = nextSerial(app) };
    bind.deliver(app, &ev);
}

/// The widget at a point of a toplevel: the top mapped widget that has it.
pub fn widgetAt(top: *Widget, x: i32, y: i32) *Widget {
    // The row of a drawn menu bar is the menu widget of the bar.
    if (@import("widgets/menudraw.zig").barAt(top, x, y)) |m| return m;
    var cur = top;
    var px = x;
    var py = y;
    while (true) {
        // A deep tree can have a sum of offsets beyond `i32`.
        if (cur != top) {
            px -|= cur.geom.x;
            py -|= cur.geom.y;
        }
        var found: ?*Widget = null;
        var i = cur.children.items.len;
        while (i > 0) {
            i -= 1;
            const c = cur.children.items[i];
            // A child toplevel is a window of its own.
            if (!c.mapped or c.isToplevel()) continue;
            if (px >= c.geom.x and py >= c.geom.y and px < c.geom.x +| c.geom.w and py < c.geom.y +| c.geom.h) {
                found = c;
                break;
            }
        }
        cur = found orelse return cur;
    }
}

pub fn rootOrigin(w: *const Widget) struct { x: i32, y: i32 } {
    var x: i32 = 0;
    var y: i32 = 0;
    var p: ?*const Widget = w;
    while (p) |n| : (p = n.parent) {
        if (n.parent == null or n.isToplevel()) break;
        x +|= n.geom.x;
        y +|= n.geom.y;
    }
    return .{ .x = x, .y = y };
}

pub fn nextSerial(app: *App) u32 {
    app.dispatch.serial += 1;
    return app.dispatch.serial;
}

fn setHover(app: *App, w: *Widget, on: bool) void {
    // A pointer over a widget that a script made active makes it hover too.
    const forced = w.state.active_only;
    w.state.active_only = false;
    if (w.state.hover == on and !forced) return;
    w.state.hover = on;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    _ = app;
}

fn setPressed(w: *Widget, on: bool) void {
    if (w.state.pressed == on) return;
    w.state.pressed = on;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
}

fn pointerEvent(app: *App, kind: bind.EventType, w: *Widget, x: f32, y: f32, mods: event.Mods, time_ms: u32) WidgetEvent {
    const o = rootOrigin(w);
    var ix: i32 = num.pxFloor(x);
    var iy: i32 = num.pxFloor(y);
    // The place is in the window that got the input. A widget of another
    // toplevel has it in its own window.
    if (app.dispatch.input_top) |t| if (t != w.toplevel()) {
        const wm = @import("wm.zig");
        const from = wm.rootOffset(app, t);
        const to = wm.rootOffset(app, w);
        ix = ix +| from.x -| to.x;
        iy = iy +| from.y -| to.y;
    };
    app.dispatch.pointer = .{ .x = ix, .y = iy };
    return .{
        .type = kind,
        .widget = w,
        .x = num.px(@as(i64, ix) - o.x),
        .y = num.px(@as(i64, iy) - o.y),
        .root_x = ix,
        .root_y = iy,
        .mods = mods,
        .time_ms = time_ms,
        .serial = nextSerial(app),
    };
}

/// Gives one pointer event of a finger after the first one to the control
/// that it holds. The place of the pointer of the app stays the one of the
/// first finger or the mouse.
fn holdEvent(app: *App, kind: bind.EventType, h: *const State.Hold, x: f32, y: f32, mods: event.Mods, time_ms: u32) void {
    const w = h.widget orelse return;
    const top = h.top orelse return;
    if (!w.alive() or !top.alive()) return;
    const d = &app.dispatch;
    const outer = d.input_top;
    const was = d.pointer;
    d.input_top = top;
    var e = pointerEvent(app, kind, w, x, y, mods, time_ms);
    if (kind == .button_press or kind == .button_release) e.button = 1;
    d.pointer = was;
    bind.deliver(app, &e);
    d.input_top = if (outer) |t| (if (t.alive()) t else null) else null;
}

/// The hold with the finger `id`, or null.
pub fn holdOf(app: *App, id: u32) ?*State.Hold {
    for (&app.dispatch.holds) |*h| if (h.widget != null and !h.ending and h.id == id) return h;
    return null;
}

/// True when a finger after the first one holds `w`.
pub fn held(app: *App, w: *const Widget) bool {
    for (&app.dispatch.holds) |*h| if (h.widget == w) return true;
    return false;
}

/// A finger after the first one comes down on the control `w` of `top`:
/// the control gets Enter and the press of button 1. False when nine
/// such fingers hold controls already.
pub fn holdBegin(app: *App, id: u32, w: *Widget, top: *Widget, x: f32, y: f32, time_ms: u32) bool {
    const slot = for (&app.dispatch.holds) |*h| {
        if (h.widget == null) break h;
    } else return false;
    slot.* = .{ .id = id, .widget = w, .top = top, .inside = true, .last = .{ x, y } };
    setHover(app, w, true);
    holdEvent(app, .enter, slot, x, y, .{}, time_ms);
    if (holdOf(app, id) == null) return true;
    setPressed(w, true);
    holdEvent(app, .button_press, slot, x, y, .{}, time_ms);
    return true;
}

/// The finger of a hold moves: the control gets Leave and Enter as the
/// finger leaves it and comes back, and the drag of button 1.
pub fn holdMove(app: *App, id: u32, x: f32, y: f32, time_ms: u32) void {
    const h = holdOf(app, id) orelse return;
    const w = h.widget.?;
    const top = h.top.?;
    h.last = .{ x, y };
    const mods: event.Mods = .{ .button1 = true };
    const inside = top.alive() and widgetAt(top, num.pxFloor(x), num.pxFloor(y)) == w;
    if (inside != h.inside) {
        h.inside = inside;
        setHover(app, w, inside);
        setPressed(w, inside);
        holdEvent(app, if (inside) .enter else .leave, h, x, y, mods, time_ms);
        if (holdOf(app, id) == null) return;
    }
    holdEvent(app, .motion, h, x, y, mods, time_ms);
}

/// The finger of a hold ends: the control gets the release of button 1,
/// and Leave when the finger was over it.
pub fn holdEnd(app: *App, id: u32, x: f32, y: f32, time_ms: u32) void {
    const h = holdOf(app, id) orelse return;
    const w = h.widget.?;
    const mods: event.Mods = .{ .button1 = true };
    setPressed(w, false);
    // The slot stays taken while the release runs, so `forget` still
    // finds it, and no finger with the same number is this hold.
    h.ending = true;
    holdEvent(app, .button_release, h, x, y, mods, time_ms);
    // The script of the release can destroy the control and wait: `forget`
    // then freed the slot, and a new finger can have it by now.
    if (h.widget != w or !h.ending) return;
    const was = h.*;
    h.* = .{};
    if (!w.alive()) return;
    setHover(app, w, false);
    if (was.inside) holdEvent(app, .leave, &was, x, y, .{}, time_ms);
}

/// A widget and a place in the coordinates of its toplevel.
pub const Hit = struct { widget: *Widget, x: i32, y: i32 };

/// The widget at a point of the screen: the toplevel on the screen that
/// is highest in the stacking order of `wm stackorder` and has the point,
/// as Tk_CoordsToWindow of tkWindow.c.
pub fn widgetAtRoot(app: *App, rx: i64, ry: i64) ?Hit {
    const wm = @import("wm.zig");
    var best: ?Hit = null;
    var best_top: ?*Widget = null;
    // The toplevels of each app of the hub share the screen: the top one
    // at the point wins, and a window of another app, or the frame of
    // the window manager, gives no widget.
    const single = [1]*App{app};
    const apps: []const *App = if (app.hub.apps.items.len > 0) app.hub.apps.items else &single;
    for (apps) |a| {
        const root: [1]*Widget = if (a.root) |r| .{r} else undefined;
        const lists = [_][]const *Widget{ if (a.root != null) &root else &.{}, a.tops.items };
        for (lists) |list| for (list) |t| {
            if (!shown(a, t) or wm.embedded(a.wmOf(t))) continue;
            if (best_top) |b| if (wm.stackLessAny(t, b)) continue;
            if (hitIn(a, t, rx, ry)) |h| {
                best = if (a == app) h else null;
                best_top = t;
            } else if (inFrame(a, t, rx, ry)) {
                best = null;
                best_top = t;
            }
        };
    }
    // An embedded toplevel covers its container: it wins over the
    // toplevel of the container, or alone when its container is in
    // another app.
    for (app.tops.items) |t| {
        const c = app.wmOf(t).embed orelse continue;
        if (!shown(app, t)) continue;
        if (best_top) |b| if (c.toplevel() != b) continue;
        if (hitIn(app, t, rx, ry)) |h| return h;
    }
    return best;
}

/// The frame of the window manager of the headless screen around a
/// toplevel without override-redirect, as an X11 window manager draws
/// it: a border of `frame_border` pixels and a title bar of
/// `frame_title` pixels above the client area. The client area stays at
/// the place of `wm geometry`. A point on it is on no widget
/// (unixWm-50.1 of the Tk suite).
const frame_border = 1;
const frame_title = 20;

fn inFrame(app: *App, top: *Widget, rx: i64, ry: i64) bool {
    if (!headless(app)) return false;
    if (options.parseBool(app.wmOf(top).prop("overrideredirect")) orelse false) return false;
    const off = @import("wm.zig").rootOffset(app, top);
    const x = rx - off.x;
    const y = ry - off.y;
    const w: i64 = top.geom.w;
    const h: i64 = top.geom.h;
    // A window of macOS has a title bar and no border (unixWm-50.1 of
    // Tk 9.1 with aqua, ztk#1851).
    const b: i64 = if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "aqua")) 0 else frame_border;
    return x >= -b and x < w + b and y >= -b - frame_title and y < h + b;
}

fn headless(app: *App) bool {
    const n = app.platform.backendName();
    return n.len == 0 or std.mem.eql(u8, n, "headless");
}

/// True when a toplevel is on the screen: alive, mapped, and neither
/// withdrawn nor iconic.
fn shown(app: *App, t: *Widget) bool {
    const wm = @import("wm.zig");
    return t.alive() and t.mapped and t.cfg_mapped and !app.wmOf(t).withdrawn and !wm.iconicNow(app, t);
}

fn hitIn(app: *App, top: *Widget, rx: i64, ry: i64) ?Hit {
    const off = @import("wm.zig").rootOffset(app, top);
    const x = rx - off.x;
    const y = ry - off.y;
    if (x < 0 or y < 0 or x >= top.geom.w or y >= top.geom.h) return null;
    return .{ .widget = widgetAt(top, @intCast(x), @intCast(y)), .x = @intCast(x), .y = @intCast(y) };
}

/// After a toplevel with the pointer goes away, the window under the
/// pointer gets Enter, as in Tk (bug b1d115fa60, event-9.1 of event.test).
/// Moves the hover to `under`: Leave for the old widget, Enter for the new one.
fn updateHover(app: *App, under: ?*Widget, x: f32, y: f32, mods: event.Mods, time_ms: u32) void {
    if (app.dispatch.hover == under) return;
    moveHover(app, .{ .from = app.dispatch.hover }, under, x, y, mods, time_ms);
}

/// Where the pointer comes from: a window, a window that is gone with
/// `from` as its nearest parent that is left, or the root of the screen.
const From = struct { from: ?*Widget, gone: bool = false };

/// The details of crossing events of X (XCrossingEvent).
const Detail = enum {
    ancestor,
    virtual,
    inferior,
    nonlinear,
    nonlinear_virtual,
    fn name(d: Detail) []const u8 {
        return switch (d) {
            .ancestor => "NotifyAncestor",
            .virtual => "NotifyVirtual",
            .inferior => "NotifyInferior",
            .nonlinear => "NotifyNonlinear",
            .nonlinear_virtual => "NotifyNonlinearVirtual",
        };
    }
};

/// A window and its parents, up to its toplevel: the windows that a
/// crossing event can reach.
fn chain(w: ?*Widget, buf: []*Widget) []*Widget {
    var n: usize = 0;
    var p = w;
    while (p) |x| : (p = x.parent) {
        if (n == buf.len) break;
        buf[n] = x;
        n += 1;
        if (x.class.is_toplevel) break;
    }
    return buf[0..n];
}

/// Moves the hover from `src` to `under` with the Leave and Enter events
/// of the X server: the old window, the windows between it and the
/// common parent, then the windows from there down to the new one, each
/// with its detail (the Xlib manual, "Window Entry/Exit Events", and
/// GenerateEnterLeave of tkPointer.c). A window that is gone gets no
/// event.
fn moveHover(app: *App, src: From, under: ?*Widget, x: f32, y: f32, mods: event.Mods, time_ms: u32) void {
    const d = &app.dispatch;
    grab.hover(app, under);
    var abuf: [64]*Widget = undefined;
    var bbuf: [64]*Widget = undefined;
    const ca = chain(src.from, &abuf);
    const to: ?*Widget = if (under) |u| (if (u.alive()) u else null) else null;
    const cb = chain(to, &bbuf);
    // The index in each chain of the common window, if any. A window that
    // is gone sits under ca[0], so its chain is ca shifted by one.
    var ci: ?usize = null;
    var cj: ?usize = null;
    outer: for (ca, 0..) |a, i| for (cb, 0..) |b, j| if (a == b) {
        ci = i;
        cj = j;
        break :outer;
    };
    const off: usize = @intFromBool(src.gone);
    const from_root = src.from == null and !src.gone;
    // The old window is a parent of the new one, or the reverse.
    const down = from_root or (ci != null and ci.? + off == 0);
    const up = to == null or (cj != null and cj.? == 0);
    if (src.from) |old| if (d.hover == old) {
        d.hover = null;
        setHover(app, old, false);
    };
    // The Leave events, from the old window up.
    if (!down) {
        const stop = ci orelse ca.len;
        for (ca[0..stop], 0..) |w, i| {
            const det: Detail = if (up) (if (i + off == 0) .ancestor else .virtual) else if (i + off == 0) .nonlinear else .nonlinear_virtual;
            crossEvent(app, .leave, w, det, x, y, mods, time_ms);
        }
    } else if (!from_root) {
        crossEvent(app, .leave, ca[0], .inferior, x, y, mods, time_ms);
    }
    const nw = to orelse return;
    if (!nw.alive()) return;
    d.hover = nw;
    setHover(app, nw, true);
    // The Enter events, from the top down to the new window.
    if (up) {
        crossEvent(app, .enter, nw, .inferior, x, y, mods, time_ms);
        return;
    }
    const stop = if (from_root) cb.len else cj orelse cb.len;
    var j = stop;
    while (j > 0) {
        j -= 1;
        const det: Detail = if (down) (if (j == 0) .ancestor else .virtual) else if (j == 0) .nonlinear else .nonlinear_virtual;
        crossEvent(app, .enter, cb[j], det, x, y, mods, time_ms);
    }
}

fn crossEvent(app: *App, t: bind.EventType, w: *Widget, det: Detail, x: f32, y: f32, mods: event.Mods, time_ms: u32) void {
    if (!w.alive()) return;
    var ev = pointerEvent(app, t, w, x, y, mods, time_ms);
    ev.detail = det.name();
    bind.deliver(app, &ev);
}

/// The hovered window `w` is being deleted: the window under the pointer
/// gets the Enter events at the idle time, as from a window that is gone.
pub fn hoverGone(app: *App, w: *Widget) void {
    const d = &app.dispatch;
    d.lost = false;
    if (!fixPointer(app, w.toplevel())) return;
    const parent: []const u8 = if (w.class.is_toplevel) "" else if (w.parent) |p| p.path else "";
    if (parent.len > d.lost_parent.len) return;
    @memcpy(d.lost_parent[0..parent.len], parent);
    d.lost_parent_len = parent.len;
    d.lost = true;
    queueRehover(app);
}

/// Keeps the place of the pointer, in `pointer` of the toplevel `top`, for
/// the idle step.
fn fixPointer(app: *App, top: *Widget) bool {
    const d = &app.dispatch;
    if (top.path.len > d.ptr_top.len) return false;
    const o = @import("wm.zig").rootOffset(app, top);
    d.root_ptr = .{ .x = o.x +| d.pointer.x, .y = o.y +| d.pointer.y };
    d.ptr_known = true;
    @memcpy(d.ptr_top[0..top.path.len], top.path);
    d.ptr_top_len = top.path.len;
    d.root_fixed = true;
    return true;
}

/// Finds the window under the pointer again at the idle time.
pub fn queueRehover(app: *App) void {
    const d = &app.dispatch;
    if (d.rehover_pending) return;
    if (!d.ptr_known and d.hover == null) return;
    d.rehover_pending = true;
    _ = app.loop.addNativeIdle(fireRehover, app) catch {
        d.rehover_pending = false;
    };
}

/// The nearest parent of the deleted window that is left, inside its
/// toplevel.
fn lostParent(app: *App) ?*Widget {
    const d = &app.dispatch;
    var path = d.lost_parent[0..d.lost_parent_len];
    const top = d.ptr_top[0..d.ptr_top_len];
    while (path.len > 0) {
        if (app.find(path)) |w| return w;
        if (std.mem.eql(u8, path, top)) return null;
        const cut = std.mem.lastIndexOfScalar(u8, path, '.') orelse return null;
        path = path[0..@max(cut, 1)];
        if (cut == 0 and !std.mem.eql(u8, top, ".")) return null;
    }
    return null;
}

fn fireRehover(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const d = &app.dispatch;
    d.rehover_pending = false;
    const lost = d.lost;
    d.lost = false;
    const fixed = d.root_fixed;
    d.root_fixed = false;
    if (app.closing) return;
    // The toplevel of `pointer`.
    var top: ?*Widget = null;
    if (fixed) {
        top = app.find(d.ptr_top[0..d.ptr_top_len]);
    } else if (d.hover) |h| {
        if (h.alive()) top = h.toplevel();
    }
    var under: ?*Widget = null;
    var x: f32 = 0;
    var y: f32 = 0;
    if (headless(app)) {
        // ztk keeps the screen of the headless backend: the toplevel on
        // top at the point gets the pointer.
        if (!fixed) {
            if (top) |t| {
                const o = @import("wm.zig").rootOffset(app, t);
                d.root_ptr = .{ .x = o.x +| d.pointer.x, .y = o.y +| d.pointer.y };
                d.ptr_known = true;
            } else if (!d.ptr_known) return;
        }
        if (widgetAtRoot(app, d.root_ptr.x, d.root_ptr.y)) |h| {
            under = h.widget;
            x = @floatFromInt(h.x);
            y = @floatFromInt(h.y);
        }
    } else {
        // Another backend gives the Leave and Enter of its windows: only
        // the windows inside the toplevel of the pointer change here.
        const t = top orelse return;
        const at = d.pointer;
        if (at.x >= 0 and at.y >= 0 and at.x < t.geom.w and at.y < t.geom.h) under = widgetAt(t, at.x, at.y);
        x = @floatFromInt(at.x);
        y = @floatFromInt(at.y);
    }
    // The events of the move set `pointer` to their place; the headless
    // screen keeps the place of the pointer, in the coordinates of the
    // toplevel that `winfo pointerxy` reads.
    defer if (headless(app) and d.ptr_known) {
        const base = if (d.hover) |h| h.toplevel() else app.root;
        if (base) |b| {
            const o = @import("wm.zig").rootOffset(app, b);
            d.pointer = .{ .x = d.root_ptr.x -| o.x, .y = d.root_ptr.y -| o.y };
        }
    };
    // `x` and `y` are in the window of `under`.
    const outer = d.input_top;
    d.input_top = if (under) |u| u.toplevel() else null;
    defer d.input_top = if (outer) |t| (if (t.alive()) t else null) else null;
    if (lost and d.hover == null) {
        moveHover(app, .{ .from = lostParent(app), .gone = true }, under, x, y, .{}, 0);
        return;
    }
    if (under == d.hover) return;
    moveHover(app, .{ .from = d.hover }, under, x, y, .{}, 0);
}

/// How far apart, in logical pixels on each axis, two taps of a finger are
/// still one double tap.
const touch_click_slop: u32 = 24;

/// Sets the count of a press or a release of a button or a key, for
/// Double, Triple, and Quadruple, as in Tk. An event counts on from the
/// last event of its kind in the same window at most 500 ms before it,
/// up to 4: of the same key, or of the same button in the same place. So
/// a release counts the releases before it, and not the presses. A pattern
/// with no button counts the events of each button, and one with no key
/// needs the same key. An event of a button ends the counts of the keys,
/// and an event of a key that is no modifier ends the counts of the
/// buttons. The times wrap at 32 bits.
fn countEvent(app: *App, ev: *WidgetEvent) void {
    const last = &app.dispatch.last;
    const kind: usize = switch (ev.type) {
        .button_press => 0,
        .button_release => 1,
        .key_press => 2,
        .key_release => 3,
        else => return,
    };
    const button = kind < 2;
    if (button) {
        last[2] = .{};
        last[3] = .{};
    } else if (!bind.isModifierKey(ev.keysym)) {
        last[0] = .{};
        last[1] = .{};
    }
    // Two taps of a finger land farther apart than two clicks of a mouse:
    // 11 to 16 pixels in recorded double taps on two touch panels.
    const slop: u32 = if (app.dispatch.gesture.mode != .none) touch_click_slop else 5;
    const c = &last[kind];
    // `a` and `A` are one key: Tk compares the key codes. An event with no
    // key code has its key symbol. The high bit keeps the two apart.
    const detail: u32 = if (button) ev.button else if (ev.keycode != 0) ev.keycode | 1 << 31 else ev.keysym;
    const near = c.win == ev.widget.serial and ev.time_ms -% c.time_ms <= 500 and
        (!button or (@abs(ev.root_x -| c.x) <= slop and @abs(ev.root_y -| c.y) <= slop));
    ev.count = if (near and c.detail == detail) @min(c.count + 1, 4) else 1;
    const any: u8 = if (near) @min(c.any + 1, 4) else 1;
    if (button) ev.count_any = any;
    c.* = .{ .win = ev.widget.serial, .detail = detail, .x = ev.root_x, .y = ev.root_y, .time_ms = ev.time_ms, .count = ev.count, .any = any };
}

/// True when a button is down after the release of `button`: the mods of
/// the release have the buttons before it.
pub fn buttonsLeft(m: event.Mods, button: u8) bool {
    var rest = m;
    switch (button) {
        1 => rest.button1 = false,
        2 => rest.button2 = false,
        3 => rest.button3 = false,
        4 => rest.button4 = false,
        5 => rest.button5 = false,
        else => {},
    }
    return buttonsDown(rest);
}

fn buttonsDown(m: event.Mods) bool {
    return m.button1 or m.button2 or m.button3 or m.button4 or m.button5;
}

/// Ends a hold of the pointer whose button release never arrived.
fn dropStaleGrab(app: *App, mods: event.Mods) void {
    if (buttonsDown(mods)) return;
    const g = app.dispatch.grab orelse return;
    app.dispatch.grab = null;
    if (g.alive()) setPressed(g, false);
}

/// The pointer shape over a widget: the shape of the part under the
/// pointer from the class, then the first `-cursor` option that is set
/// on the widget or an ancestor, as in Tk, and else the `cursor` style of
/// the widget.
pub fn cursorOf(w: *const Widget) Cursor {
    if (w.class.cursor) |f| if (f(w)) |shape| return shape;
    var cur: ?*const Widget = w;
    while (cur) |c| : (cur = c.parent) {
        const slot = options.maybe(c, "-cursor") orelse continue;
        const name = switch (slot.value) {
            .text => |s| s,
            else => slot.text,
        };
        if (name.len > 0) if (Cursor.fromTk(name)) |shape| return shape;
    }
    return Cursor.fromCss(w.style.cursor);
}

/// Gives the backend the shape of the widget that holds or has the pointer, when it changed.
fn syncCursor(app: *App, root: *Widget) void {
    syncCursorFor(app, root, .default);
}

/// The frame gives the backend the cursor of the toplevel when no widget holds
/// or has the pointer: a backend with a pointer that no motion has moved (a
/// mouse of `--direct` before its first move) still gets `-cursor none`
/// (ztk#2403).
pub fn syncCursorIdle(app: *App, root: *Widget) void {
    const d = &app.dispatch;
    if (d.hover != null or d.grab != null or app.dnd.session != null) return;
    syncCursorFor(app, root, cursorOf(root));
}

fn syncCursorFor(app: *App, root: *Widget, idle: Cursor) void {
    const d = &app.dispatch;
    // An in-app drag shows whether the target under the pointer takes it.
    const shape: Cursor = if (app.dnd.session != null)
        (if (app.dnd.over.len > 0) .grabbing else .not_allowed)
    else if (d.grab orelse d.hover) |w| (if (w.alive()) cursorOf(w) else .default) else idle;
    const win = app.winOf(root) orelse return;
    if (d.cursor) |c| if (c == shape and d.cursor_win == @as(*const anyopaque, win)) return;
    // A backend that draws the pointer in the scene (`--direct`) draws it
    // or hides it at the next frame: the window paints again.
    if ((shape == .none) != (d.cursor != null and d.cursor.? == .none))
        root.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    d.cursor = shape;
    d.cursor_win = win;
    app.platform.setCursor(win, shape);
}

/// Turns one backend event of the window of "." into widget events and delivers them.
pub fn handle(app: *App, ev: event.Event) void {
    const root = app.root orelse return;
    handleIn(app, ev, root);
}

/// Turns one backend event of the window of a toplevel into widget events and delivers them.
/// A gap with no step that ends the gesture of a trackpad, in ms.
const gesture_gap_ms = 200;

/// The axis of a gesture of a trackpad, for the direction lock of AppKit
/// (its `usesPredominantAxisScrolling`): the first step of a gesture picks
/// the axis with the larger delta, until the gesture ends, momentum
/// included. With the phases of the system, a gesture starts at a touch
/// or at its first step (`notePhase`); with none, it ends after
/// `gesture_gap_ms` with no step. A first step with equal deltas picks no
/// axis yet. `<TouchpadScroll>` keeps both
/// deltas, as in Tk 9, so a binding can pan freely; the pixel scroll of a
/// view drops the other axis (`scroll.zig`), so a vertical gesture whose
/// fingers drift a little does not scroll a list sideways (ztk#1957).
fn noteAxis(app: *App, dx: f32, dy: f32, time_ms: u32, phase: event.ScrollPhase) void {
    if (phase == .none and app.touch_axis != 0 and time_ms -% app.touch_last_ms > gesture_gap_ms) app.touch_axis = 0;
    app.touch_last_ms = time_ms;
    if (app.touch_axis == 0) {
        if (@abs(dx) > @abs(dy)) app.touch_axis = 1 else if (@abs(dy) > @abs(dx)) app.touch_axis = 2;
    }
}

/// Notes the phase of a scroll of a trackpad: a touch or a first step
/// starts a gesture, with no axis yet, and holds the fingers down until a
/// lift, a cancel, or the momentum (ztk#1957).
fn notePhase(app: *App, phase: event.ScrollPhase) void {
    switch (phase) {
        .none => {},
        .may_begin, .began, .changed => {
            if (phase != .changed) {
                app.touch_axis = 0;
                app.dispatch.latch = .{};
            }
            app.touch_held = true;
            app.touch_held_us = app.platform.nowUs();
        },
        .ended, .cancelled, .momentum, .momentum_ended => app.touch_held = false,
    }
}

/// Runs the bindings of a wheel event of the system. With no binding, a
/// flex container with `overflow` scrolls.
fn deliverWheel(app: *App, e: *const WidgetEvent, step: flex.Step) void {
    if (!bind.bound(app, e) and flex.wheel(e.widget, step.axis, step.px, step.fine)) return;
    const saved = .{ app.wheel_step, app.wheel_alone };
    app.wheel_step = step;
    app.wheel_alone = !bind.boundBeside(app, e, "TNotebook");
    defer app.wheel_step, app.wheel_alone = saved;
    bind.deliver(app, e);
}

pub fn handleIn(app: *App, ev: event.Event, root: *Widget) void {
    // The splash takes the input while it shows: a press of a key, a
    // button, or a finger starts its fade (`splash.zig`).
    if (app.splash != null) switch (ev) {
        .key, .button, .touch, .motion, .scroll => {
            const pressed = switch (ev) {
                .key => |k| k.pressed,
                .button => |bt| bt.pressed,
                .touch => |t| t.phase == .began,
                else => false,
            };
            if (pressed) app.skipSplash();
            return;
        },
        else => {},
    };
    const d = &app.dispatch;
    const outer = d.input_top;
    d.input_top = root;
    // A binding can run the loop, and an input in it comes back here. The
    // toplevel of the outer one can be gone then.
    defer d.input_top = if (outer) |t| (if (t.alive()) t else null) else null;
    // The title bar that the core draws and its resize edges take the
    // pointer first, unless a widget or a posted menu holds the pointer.
    if ((ev == .motion or ev == .button or ev == .leave) and d.grab == null and app.menu_root == null) {
        if (@import("titlebar.zig").pointer(app, ev, root)) {
            updateHover(app, null, 0, 0, .{}, 0);
            return;
        }
    }
    // A binding can destroy the toplevel of the event. Its window is then
    // gone, so each step after a binding reads `root` only while it is alive.
    defer if ((ev == .motion or ev == .leave) and root.alive()) syncCursor(app, root);
    switch (ev) {
        .motion => |m| {
            // A move of the pointer of the system wins over the place of a
            // warp or of a deleted window.
            d.root_fixed = false;
            if (d.thumb) |t| {
                flex.thumbMove(t, m.x, m.y);
                return;
            }
            dropStaleGrab(app, m.mods);
            if (d.grab) |g| {
                if (!g.alive()) {
                    d.grab = null;
                } else {
                    const under = grab.redirect(app, widgetAt(root, num.pxFloor(m.x), num.pxFloor(m.y)));
                    // The grabbing widget gets Leave and Enter, and no other widget does.
                    if ((under == g) != g.state.hover) {
                        if (under == g) {
                            d.hover = g;
                            setHover(app, g, true);
                            setPressed(g, m.mods.button1);
                            var e1 = pointerEvent(app, .enter, g, m.x, m.y, m.mods, m.time_ms);
                            bind.deliver(app, &e1);
                        } else {
                            if (d.hover == g) d.hover = null;
                            setHover(app, g, false);
                            setPressed(g, false);
                            var e1 = pointerEvent(app, .leave, g, m.x, m.y, m.mods, m.time_ms);
                            bind.deliver(app, &e1);
                        }
                    }
                    if (!g.alive()) return;
                    var e2 = pointerEvent(app, .motion, g, m.x, m.y, m.mods, m.time_ms);
                    bind.deliver(app, &e2);
                    return;
                }
            }
            const under = grab.redirect(app, widgetAt(root, num.pxFloor(m.x), num.pxFloor(m.y)));
            updateHover(app, under, m.x, m.y, m.mods, m.time_ms);
            if (!under.alive()) return;
            flex.hover(under, m.x, m.y);
            var e = pointerEvent(app, .motion, under, m.x, m.y, m.mods, m.time_ms);
            bind.deliver(app, &e);
        },
        .button => |b| {
            if (b.pressed) {
                focus_mod.pointerInput(app);
                grab.press(app);
                // The mods have the buttons that were down before this press.
                dropStaleGrab(app, b.mods);
                const under = grab.redirect(app, widgetAt(root, num.pxFloor(b.x), num.pxFloor(b.y)));
                // A press of button 1 on a thumb that shows drags it, and
                // no widget gets the press.
                if (b.button == 1 and d.grab == null and d.thumb == null and under.alive()) if (flex.thumbPress(under, b.x, b.y)) |t| {
                    d.thumb = t;
                    return;
                };
                if (d.grab == null) updateHover(app, under, b.x, b.y, b.mods, b.time_ms);
                const target = d.grab orelse under;
                if (!target.alive()) return;
                if (d.grab == null) d.grab = target;
                if (b.button == 1 and !target.state.pressed) {
                    target.state.pressed = true;
                    target.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
                }
                var e = pointerEvent(app, .button_press, target, b.x, b.y, b.mods, b.time_ms);
                e.button = b.button;
                countEvent(app, &e);
                bind.deliver(app, &e);
            } else {
                if (d.thumb != null and b.button == 1) {
                    d.thumb = null;
                    return;
                }
                const target = d.grab orelse grab.redirect(app, widgetAt(root, num.pxFloor(b.x), num.pxFloor(b.y)));
                if (target.alive()) {
                    var e = pointerEvent(app, .button_release, target, b.x, b.y, b.mods, b.time_ms);
                    e.button = b.button;
                    countEvent(app, &e);
                    if (b.button == 1 and target.state.pressed) {
                        target.state.pressed = false;
                        target.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
                    }
                    bind.deliver(app, &e);
                }
                // The binding destroyed the toplevel: no hit test in it.
                if (!root.alive()) {
                    if (d.grab) |g| if (!g.alive()) {
                        d.grab = null;
                    };
                    return;
                }
                // The event mods have the buttons that were down before the event.
                var rest = b.mods;
                switch (b.button) {
                    1 => rest.button1 = false,
                    2 => rest.button2 = false,
                    3 => rest.button3 = false,
                    4 => rest.button4 = false,
                    5 => rest.button5 = false,
                    else => {},
                }
                if (!buttonsDown(rest)) {
                    d.grab = null;
                    const under = grab.redirect(app, widgetAt(root, num.pxFloor(b.x), num.pxFloor(b.y)));
                    updateHover(app, under, b.x, b.y, rest, b.time_ms);
                }
            }
        },
        .scroll => |sc| {
            notePhase(app, sc.phase);
            if (sc.dx == 0 and sc.dy == 0) return;
            // A wheel event goes to the widget under the pointer, or to the grab.
            // A gesture with phases stays with the widget of its first step.
            const latch = &d.latch;
            const phased = sc.phase != .none;
            const target = if (phased and latch.taken) blk: {
                const w = latch.target orelse return;
                // A grab of another window stops the rest of the gesture.
                if (!w.alive() or (d.grab == null and grab.redirect(app, w) != w)) return;
                break :blk w;
            } else d.grab orelse grab.redirect(app, widgetAt(root, num.pxFloor(sc.x), num.pxFloor(sc.y)));
            if (!target.alive()) return;
            if (phased and !latch.taken) {
                latch.taken = true;
                latch.target = target;
            }
            latch.live = phased;
            defer latch.live = false;
            // A vertical step and a horizontal step are two events. A
            // horizontal step is Shift with the wheel, as in Tk 8.7.
            if (sc.pixels) {
                var dx = sc.dx;
                var dy = sc.dy;
                if (phased) for ([2]*f32{ &dx, &dy }, 0..) |s, a| if (latch.pages[a].taken) {
                    if (latch.pages[a].widget) |w| flex.wheelOn(w, @intCast(a), s.*);
                    s.* = 0;
                };
                if (dx == 0 and dy == 0) return;
                // Tk 9: one event with both deltas, toward the start of the
                // view positive. The fraction of a pixel waits for the next event.
                noteAxis(app, sc.dx, sc.dy, sc.time_ms, sc.phase);
                const rest = &app.touch_rest;
                rest[0] -= dx;
                rest[1] -= dy;
                const px = [2]i32{ @intFromFloat(@trunc(rest[0])), @intFromFloat(@trunc(rest[1])) };
                rest[0] -= @floatFromInt(px[0]);
                rest[1] -= @floatFromInt(px[1]);
                var e = pointerEvent(app, .touchpad_scroll, target, sc.x, sc.y, sc.mods, sc.time_ms);
                e.touch = bind.packTouch(px[0], px[1]);
                // The first tag that binds one of the two forms decides
                // (ztk#2426): a <MouseWheel> zoom of the widget comes
                // before the <TouchpadScroll> of the class Canvas.
                var probe = pointerEvent(app, .mouse_wheel, target, sc.x, sc.y, sc.mods, sc.time_ms);
                probe.delta = if (dy != 0) -dy else -dx;
                if (dy == 0) probe.mods.shift = true;
                if (bind.scrollForm(app, &e, &probe) == .touch) {
                    if (px[0] != 0 or px[1] != 0) {
                        app.in_touchpad = true;
                        defer app.in_touchpad = false;
                        const alone = app.wheel_alone;
                        app.wheel_alone = !bind.boundBeside(app, &e, "TNotebook");
                        defer app.wheel_alone = alone;
                        bind.deliver(app, &e);
                    }
                    return;
                }
                // A script for Tk 8.6 gets MouseWheel: 120 for each 100
                // pixels, as a browser counts a step of a wheel.
                for ([2]f32{ dy, dx }, 0..) |s, i| {
                    if (s == 0 or !target.alive()) continue;
                    var w = pointerEvent(app, .mouse_wheel, target, sc.x, sc.y, sc.mods, sc.time_ms);
                    if (i == 1) w.mods.shift = true;
                    w.delta = -s * 120 / 100;
                    deliverWheel(app, &w, .{ .axis = if (i == 1) 0 else 1, .px = s, .fine = true });
                }
                return;
            }
            const steps = [2]f32{ sc.dy, sc.dx };
            for (steps, 0..) |s, i| {
                if (s == 0 or !target.alive()) continue;
                var e = pointerEvent(app, .mouse_wheel, target, sc.x, sc.y, sc.mods, sc.time_ms);
                if (i == 1) e.mods.shift = true;
                e.delta = -s * 120;
                deliverWheel(app, &e, .{ .axis = if (i == 1 or sc.mods.shift) 0 else 1, .px = @as(f64, s) * flex.wheelStep(app.platform.wheelLines()), .fine = s != @trunc(s) and !app.platform.systemMomentum() });
            }
        },
        .leave => {
            if (d.grab != null) return;
            updateHover(app, null, 0, 0, .{}, 0);
        },
        .key => |k| {
            if (k.pressed) focus_mod.keyInput(app, k.keysym, k.mods);
            const target = app.keyTarget() orelse root;
            var e: WidgetEvent = .{
                .type = if (k.pressed) .key_press else .key_release,
                .widget = target,
                .keysym = k.keysym,
                .keycode = k.keycode,
                .text = k.text[0..k.text_len],
                .mods = k.mods,
                .time_ms = k.time_ms,
                .serial = nextSerial(app),
            };
            countEvent(app, &e);
            // Up, Down, Prior, and Next with no binding scroll the flex
            // container with `overflow` around the focus, or under the pointer.
            if (k.pressed and !bind.bound(app, &e)) {
                if (flex.key(target, k.keysym)) return;
                if (target.isToplevel()) if (d.hover) |h| if (h.alive() and flex.key(h, k.keysym)) return;
            }
            bind.deliver(app, &e);
        },
        .commit => |c| {
            // Each character of the text is a press and a release of its
            // keysym, as typed keys give, so the bindings of the entry insert it.
            @import("textinput.zig").setPreedit(app, "", 0);
            var it = std.unicode.Utf8View.init(c.text) catch return;
            var cps = it.iterator();
            while (cps.nextCodepointSlice()) |s| {
                const cp = std.unicode.utf8Decode(s) catch continue;
                var k: event.Event = .{ .key = .{ .window = c.window, .keysym = keysym.fromCodepoint(cp), .keycode = 0, .pressed = true, .repeat = false, .mods = .{}, .time_ms = 0 } };
                @memcpy(k.key.text[0..s.len], s);
                k.key.text_len = @intCast(s.len);
                handleIn(app, k, root);
                k.key.pressed = false;
                k.key.text_len = 0;
                handleIn(app, k, root);
            }
        },
        .preedit => |p| @import("textinput.zig").setPreedit(app, p.text, p.caret),
        // The edits of a soft keyboard are presses of BackSpace, Delete,
        // Left, and Right, so the bindings of the widget do them.
        .delete_surrounding => |ds| {
            pressKeys(app, ds.window, 0xff08, ds.before, root);
            pressKeys(app, ds.window, 0xffff, ds.after, root);
        },
        .cursor_move => |m| pressKeys(app, m.window, if (m.offset < 0) 0xff51 else 0xff53, @abs(m.offset), root),
        else => {},
    }
}

/// A press and a release of `sym`, `count` times, at most 4,096.
fn pressKeys(app: *App, window: *@import("platform/platform.zig").Window, sym: u32, count: u32, root: *Widget) void {
    var k: event.Event = .{ .key = .{ .window = window, .keysym = sym, .keycode = 0, .pressed = true, .repeat = false, .mods = .{}, .time_ms = 0 } };
    for (0..@min(count, 4096)) |_| {
        k.key.pressed = true;
        handleIn(app, k, root);
        k.key.pressed = false;
        handleIn(app, k, root);
    }
}

/// Drops each `motion` event at or after `start` that another `motion`
/// event of the same window follows with no other event between them.
pub fn collapse(list: *std.ArrayListUnmanaged(event.Event), start: usize) void {
    var out: usize = start;
    var i: usize = start;
    while (i < list.items.len) : (i += 1) {
        const cur = list.items[i];
        if (cur == .motion and i + 1 < list.items.len) {
            const next = list.items[i + 1];
            if (next == .motion and next.motion.window == cur.motion.window) continue;
        }
        list.items[out] = cur;
        out += 1;
    }
    list.shrinkRetainingCapacity(out);
}

// ---- event generate ----

const gen_options = [_][]const u8{ "-when", "-above", "-borderwidth", "-button", "-count", "-data", "-delta", "-detail", "-focus", "-height", "-keycode", "-keysym", "-mode", "-override", "-place", "-root", "-rootx", "-rooty", "-sendevent", "-serial", "-state", "-subwindow", "-time", "-warp", "-width", "-window", "-x", "-y" };
const gen_list = "-when, -above, -borderwidth, -button, -count, -data, -delta, -detail, -focus, -height, -keycode, -keysym, -mode, -override, -place, -root, -rootx, -rooty, -sendevent, -serial, -state, -subwindow, -time, -warp, -width, -window, -x, or -y";

fn genOption(name: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (gen_options) |o| {
        if (std.mem.eql(u8, o, name)) return o;
        if (std.mem.startsWith(u8, o, name)) {
            if (found != null) return null;
            found = o;
        }
    }
    return found;
}

/// `event add|delete|info`: the sequences of the virtual events. A
/// sequence is one event pattern, as in `bind`.
fn virtualCmd(app: *App, it: *ztcl.Interp, sub: []const u8, args: []const Value) ztcl.Error!Value {
    const gpa = app.gpa;
    const a = it.alloc();
    const list = &app.virtual_events;
    if (std.mem.eql(u8, sub, "info")) {
        if (args.len > 1) return it.wrongArgs("event info ?virtual?");
        var out: std.ArrayListUnmanaged(Value) = .empty;
        if (args.len == 0) {
            for (list.items) |d| {
                var seen = false;
                for (out.items) |v| if (std.mem.eql(u8, v.str[2 .. v.str.len - 2], d.name)) {
                    seen = true;
                };
                if (!seen) try out.append(a, .{ .str = try std.fmt.allocPrint(a, "<<{s}>>", .{d.name}) });
            }
        } else {
            const name = try virtualName(it, try it.str(args[0]));
            for (list.items) |d| if (std.mem.eql(u8, d.name, name)) {
                // In the form of `bind`, as in wish: <1> is <Button-1>.
                var buf: [128]u8 = undefined;
                var p = d.pattern;
                p.tcl9 = it.tcl9();
                try out.append(a, .{ .str = try a.dupe(u8, bind.formatPattern(p, &buf)) });
            };
        }
        return ztcl.value.wrapList(a, out.items);
    }
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"event {s} virtual {s}?sequence ...?\"", .{ sub, if (std.mem.eql(u8, sub, "add")) "sequence " else "" });
    // Tk counts the words of `event add` before it reads the name.
    if (std.mem.eql(u8, sub, "add") and args.len < 2) return it.wrongArgs("event add virtual sequence ?sequence ...?");
    const name = try virtualName(it, try it.str(args[0]));
    if (std.mem.eql(u8, sub, "delete")) {
        var k: usize = 0;
        while (k < list.items.len) {
            const d = list.items[k];
            var hit = std.mem.eql(u8, d.name, name);
            if (hit and args.len > 1) {
                hit = false;
                for (args[1..]) |v| {
                    const pat = try bind.parsePattern(it, try it.str(v));
                    if (pat.type == .virtual) return it.fail("virtual event not allowed in definition of another virtual event", .{});
                    if (pat.eql(d.pattern)) hit = true;
                }
            }
            if (hit) {
                bind.freeVirtual(gpa, d);
                _ = list.orderedRemove(k);
            } else k += 1;
        }
        return Value.empty;
    }
    if (args.len < 2) return it.wrongArgs("event add virtual sequence ?sequence ...?");
    for (args[1..]) |v| {
        const pat = try bind.parsePattern(it, try it.str(v));
        if (pat.type == .virtual) return it.fail("virtual event not allowed in definition of another virtual event", .{});
        var dup = false;
        for (list.items) |d| if (std.mem.eql(u8, d.name, name) and pat.eql(d.pattern)) {
            dup = true;
        };
        if (dup) continue;
        const n = try gpa.dupe(u8, name);
        errdefer gpa.free(n);
        const p = try pat.dupe(gpa);
        errdefer p.free(gpa);
        try list.append(gpa, .{ .name = n, .pattern = p });
    }
    return Value.empty;
}

fn virtualName(it: *ztcl.Interp, text: []const u8) ztcl.Error![]const u8 {
    if (text.len < 5 or !std.mem.startsWith(u8, text, "<<") or !std.mem.endsWith(u8, text, ">>"))
        return it.failCode("TK EVENT VIRTUAL MALFORMED", "virtual event \"{s}\" is badly formed", .{text});
    return text[2 .. text.len - 2];
}

/// `event option ?arg ...?`: generate, and the virtual events of
/// `virtualCmd`.
pub fn cmdEvent(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("event option ?arg?");
    const word = try it.str(argv[1]);
    // A start of a subcommand names it, as in Tk: each one starts with
    // another letter.
    const subs = [_][]const u8{ "add", "delete", "generate", "info" };
    const sub = for (subs) |n| {
        if (word.len > 0 and std.mem.startsWith(u8, n, word)) break n;
    } else return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", word }, "{s} option \"{s}\": must be add, delete, generate, or info", .{ if (word.len == 0) "ambiguous" else "bad", word });
    if (!std.mem.eql(u8, sub, "generate")) return virtualCmd(app, it, sub, argv[2..]);
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"event generate window event ?-option value ...?\"", .{});
    const path = try it.str(argv[2]);
    // The window {} is the screen: Tk moves the pointer with -warp and
    // gives the event to no window.
    if (path.len == 0) return warpScreen(app, it, argv[3..]);
    const w = try nameToWindow(app, it, path);
    const ptext = try it.str(argv[3]);
    const pat = try bind.parsePattern(it, ptext);
    if (pat.prefix.len > 0) return it.fail("only one event specification allowed", .{});
    if (pat.count > 1) return it.fail("Double, Triple, or Quadruple modifier not allowed", .{});
    var ev: WidgetEvent = .{ .type = pat.type, .widget = w, .mods = pat.mods, .virtual = pat.virtual, .serial = nextSerial(app) };
    if (pat.type == .key_press or pat.type == .key_release) ev.keysym = pat.detail;
    if (pat.type == .button_press or pat.type == .button_release) ev.button = std.math.cast(u8, pat.detail) orelse 0;
    var state_bits: ?u32 = null;
    // The place on the screen of -rootx and -rooty, and the axes of -x and -y.
    var root: [2]?i32 = .{ null, null };
    var given: [2]bool = .{ false, false };
    var warp = false;
    var when: []const u8 = "now";
    var i: usize = 4;
    while (i < argv.len) : (i += 1) {
        const name = try it.str(argv[i]);
        const opt = genOption(name) orelse return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", name }, "bad option \"{s}\": must be " ++ gen_list, .{name});
        if (i + 1 >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        i += 1;
        const val = try it.str(argv[i]);
        if (!accepts(opt, pat.type)) return it.fail("<{s}> event doesn't accept \"{s}\" option", .{ if (pat.type == .virtual) pat.virtual else bind.typeName(pat.type), opt });
        if (std.mem.eql(u8, opt, "-x")) {
            ev.x = try distance(app, it, val);
            given[0] = true;
        } else if (std.mem.eql(u8, opt, "-y")) {
            ev.y = try distance(app, it, val);
            given[1] = true;
        } else if (std.mem.eql(u8, opt, "-rootx")) {
            root[0] = try distance(app, it, val);
        } else if (std.mem.eql(u8, opt, "-rooty")) {
            root[1] = try distance(app, it, val);
        } else if (std.mem.eql(u8, opt, "-button")) {
            ev.button = @intCast(std.math.clamp(try it.int(argv[i]), 0, 255));
        } else if (std.mem.eql(u8, opt, "-keycode")) {
            ev.keycode = @intCast(std.math.clamp(try it.int(argv[i]), 0, 1 << 30));
        } else if (std.mem.eql(u8, opt, "-keysym")) {
            ev.keysym = keysym.fromName(val) orelse blk: {
                const view = std.unicode.Utf8View.init(val) catch break :blk null;
                var cps = view.iterator();
                const cp = cps.nextCodepoint() orelse break :blk null;
                if (cps.nextCodepoint() != null) break :blk null;
                break :blk keysym.fromCodepoint(cp);
            } orelse return it.failWords(&.{ "TK", "LOOKUP", "KEYSYM", val }, "unknown keysym \"{s}\"", .{val});
        } else if (std.mem.eql(u8, opt, "-state")) {
            if (pat.type == .visibility) {
                const names = [_][]const u8{ "VisibilityUnobscured", "VisibilityPartiallyObscured", "VisibilityFullyObscured" };
                ev.state_name = try oneOf(it, &names, val) orelse return it.fail("bad -state value \"{s}\": must be VisibilityUnobscured, VisibilityPartiallyObscured, or VisibilityFullyObscured", .{val});
            } else state_bits = @truncate(@as(u64, @bitCast(@as(i64, try it.int(argv[i])))));
        } else if (std.mem.eql(u8, opt, "-time")) {
            // The time is an unsigned number of 32 bits: -100 wraps, as in Tk.
            ev.time_ms = if (std.mem.eql(u8, val, "current")) @truncate(@as(u64, @intCast(@max(app.loop.clock.now(app.loop.clock.ctx), 0))) / 1000) else @truncate(@as(u64, @bitCast(@as(i64, try it.int(argv[i])))));
        } else if (std.mem.eql(u8, opt, "-data")) {
            ev.data = try it.alloc().dupe(u8, val);
        } else if (std.mem.eql(u8, opt, "-delta")) {
            ev.delta = @floatCast(std.fmt.parseFloat(f64, val) catch return options.notInt(it, val));
            // The packed deltas of <TouchpadScroll>.
            ev.touch = @truncate(std.math.clamp(@as(i64, @intFromFloat(@trunc(ev.delta))), std.math.minInt(i32), std.math.maxInt(i32)));
        } else if (std.mem.eql(u8, opt, "-width")) {
            ev.width = try distance(app, it, val);
        } else if (std.mem.eql(u8, opt, "-height")) {
            ev.height = try distance(app, it, val);
        } else if (std.mem.eql(u8, opt, "-borderwidth")) {
            ev.border = try distance(app, it, val);
        } else if (std.mem.eql(u8, opt, "-count")) {
            ev.expose_count = @intCast(std.math.clamp(try it.int(argv[i]), std.math.minInt(i32), std.math.maxInt(i32)));
        } else if (std.mem.eql(u8, opt, "-serial")) {
            ev.serial = @truncate(@as(u64, @bitCast(try it.int(argv[i]))));
        } else if (std.mem.eql(u8, opt, "-sendevent")) {
            ev.send_event = try boolValue(it, argv[i]);
        } else if (std.mem.eql(u8, opt, "-focus")) {
            ev.focus = try boolValue(it, argv[i]);
        } else if (std.mem.eql(u8, opt, "-override")) {
            ev.override = try boolValue(it, argv[i]);
        } else if (std.mem.eql(u8, opt, "-detail")) {
            const names = [_][]const u8{ "NotifyAncestor", "NotifyVirtual", "NotifyInferior", "NotifyNonlinear", "NotifyNonlinearVirtual", "NotifyPointer", "NotifyPointerRoot", "NotifyDetailNone" };
            ev.detail = try oneOf(it, &names, val) orelse return it.fail("bad -detail value \"{s}\": must be NotifyAncestor, NotifyVirtual, NotifyInferior, NotifyNonlinear, NotifyNonlinearVirtual, NotifyPointer, NotifyPointerRoot, or NotifyDetailNone", .{val});
        } else if (std.mem.eql(u8, opt, "-mode")) {
            const names = [_][]const u8{ "NotifyNormal", "NotifyGrab", "NotifyUngrab", "NotifyWhileGrabbed" };
            ev.mode = try oneOf(it, &names, val) orelse return it.fail("bad -mode value \"{s}\": must be NotifyNormal, NotifyGrab, NotifyUngrab, or NotifyWhileGrabbed", .{val});
        } else if (std.mem.eql(u8, opt, "-place")) {
            const names = [_][]const u8{ "PlaceOnTop", "PlaceOnBottom" };
            ev.place = try oneOf(it, &names, val) orelse return it.fail("bad -place value \"{s}\": must be PlaceOnTop, or PlaceOnBottom", .{val});
        } else if (std.mem.eql(u8, opt, "-above")) {
            ev.above = try windowId(it, try nameToWindow(app, it, val));
        } else if (std.mem.eql(u8, opt, "-root")) {
            ev.root_id = try windowId(it, try nameToWindow(app, it, val));
        } else if (std.mem.eql(u8, opt, "-subwindow")) {
            ev.sub_id = try windowId(it, try nameToWindow(app, it, val));
        } else if (std.mem.eql(u8, opt, "-window")) {
            _ = try nameToWindow(app, it, val);
        } else if (std.mem.eql(u8, opt, "-when")) {
            const names = [_][]const u8{ "now", "head", "mark", "tail" };
            when = try oneOf(it, &names, val) orelse return it.fail("bad -when value \"{s}\": must be now, head, mark, or tail", .{val});
        } else if (std.mem.eql(u8, opt, "-warp")) {
            warp = try boolValue(it, argv[i]);
        }
    }
    // Tk gives a key event with no `-keycode` the key code of its
    // symbol in the keyboard map: 38 for `a` on a US keyboard (#699).
    if ((ev.type == .key_press or ev.type == .key_release) and ev.keycode == 0)
        ev.keycode = generatedKeycode(app, ev.keysym);
    // The place on the screen follows -x and -y when -rootx and -rooty do
    // not give it. An axis with neither is -1, as in Tk. The core keeps the
    // place in the coordinates of the toplevel.
    const top_at = @import("wm.zig").rootOffset(app, w);
    const at = rootOrigin(w);
    ev.root_x = if (root[0]) |v| v -| top_at.x else if (given[0]) num.px(@as(i64, at.x) + ev.x) else -1 -| top_at.x;
    ev.root_y = if (root[1]) |v| v -| top_at.y else if (given[1]) num.px(@as(i64, at.y) + ev.y) else -1 -| top_at.y;
    // `wish` delivers no event to a widget that is being deleted, or to
    // a widget that has no window yet: one never mapped (#1105). It
    // checks the options first.
    if (!w.alive() or !w.has_window) return Value.empty;
    // An Expose draws the widget again, as Tk redraws its window: a node
    // of a ttk layout whose image changed draws again (`paintElements`).
    if (ev.type == .expose) {
        w.exposed = true;
        w.invalidate(.{ .measure = false, .layout = false, .paint = true });
    }
    // -when head, mark, or tail: the next pass of the loop gives the
    // event (App.runQueued), as the queue of Tcl does in Tk.
    if (!std.mem.eql(u8, when, "now")) {
        try queueGenerate(app, argv, when);
        return Value.empty;
    }
    const is_key = ev.type == .key_press or ev.type == .key_release;
    const lower = ev.keysym >= 'a' and ev.keysym <= 'z';
    const upper = ev.keysym >= 'A' and ev.keysym <= 'Z';
    if (state_bits) |s| {
        // `-state` is the whole state, also without the modifiers of the
        // pattern. The Alt and the Meta of Tk are Mod1 here.
        ev.mods = @bitCast(@as(u16, @truncate(s)));
        if (s & (3 << 16) != 0) ev.mods.mod1 = true;
        ev.state = s;
    } else {
        // An upper case letter is on the shifted level of its key: Tk sets
        // Shift in the state of the event, as the key gives it.
        if (is_key and upper) ev.mods.shift = true;
        ev.state = bind.stateBits(ev.mods, pat.own_mods);
    }
    // The state gives the case of a letter: Shift or Lock gives the upper
    // case, and the two together the lower case.
    if (is_key and (lower or upper)) {
        ev.keysym = if (ev.mods.shift != ev.mods.lock) ev.keysym & ~@as(u32, 0x20) else ev.keysym | 0x20;
    }
    if ((ev.type == .key_press or ev.type == .key_release) and ev.keysym >= 0x20 and ev.keysym < 0x7f) {
        const ch = try it.alloc().alloc(u8, 1);
        ch[0] = @intCast(ev.keysym);
        // A key with Control gives its control character, as the keyboard
        // map of X11 does: 0x1a for Control-z.
        if (ev.mods.control and ch[0] >= '@' and ch[0] != 0x7f) ch[0] &= 0x1f;
        // Control-space is the character 0, which ends the text.
        ev.text = if (ev.mods.control and ch[0] == ' ') "" else ch;
    }
    countEvent(app, &ev);
    // A key for a toplevel embedded in a container of another app, while
    // this app has no keyboard, goes to the focus of the app of the
    // container as a sent event: Tk redirects it the same way
    // (`unixEmbed-7.1a`).
    if ((ev.type == .key_press or ev.type == .key_release) and !app.focus.window_focused) {
        if (@import("xembed.zig").key(ev.widget.toplevel(), ev.type == .key_press, ev.keysym)) return Value.empty;
        if (app.wmOf(ev.widget.toplevel()).embed) |c| if (c.app != app and c.alive()) {
            ev.widget = c.app.keyTarget() orelse c;
            ev.send_event = true;
            c.app.synthetic += 1;
            defer c.app.synthetic -= 1;
            bind.deliver(c.app, &ev);
            return Value.empty;
        };
    }
    // An event of a script stands for an input, as in a test of an app. One
    // that a binding makes while it handles an input does not: a button
    // that types a key into an entry stays a click.
    const alone = app.input == 0 and app.synthetic == 0;
    if (alone and ev.type == .button_press) focus_mod.pointerInput(app);
    // As in Tk, a key goes to the focus widget of the app, and to no
    // widget while the app has no focus widget (#1105).
    if (ev.type == .key_press or ev.type == .key_release) {
        const menu: ?*Widget = if (app.menu_root) |m| (if (m.alive()) m else null) else null;
        ev.widget = menu orelse app.focus.current orelse return Value.empty;
        if (!ev.widget.alive()) return Value.empty;
        if (alone and ev.type == .key_press) focus_mod.keyInput(app, ev.keysym, ev.mods);
        // Tk computes %x and %y of a key from its place on the screen, for
        // the window with the focus.
        const from = @import("wm.zig").rootOffset(app, ev.widget);
        const o = rootOrigin(ev.widget);
        const sx = ev.root_x +| top_at.x;
        const sy = ev.root_y +| top_at.y;
        ev.root_x = sx -| from.x;
        ev.root_y = sy -| from.y;
        ev.x = ev.root_x -| o.x;
        ev.y = ev.root_y -| o.y;
    }
    app.synthetic += 1;
    defer app.synthetic -= 1;
    bind.deliver(app, &ev);
    // -warp moves the pointer of ztk to the event, in the coordinates of
    // the screen, as `winfo pointerxy` gives them. The pointer of the
    // system stays: a script moves only the pointer that ztk reports.
    // The binding can destroy the widget, and then the pointer stays.
    if (w.alive() and warp and (ev.type == .motion or ev.type == .button_press or ev.type == .button_release)) {
        var rx: i32 = 0;
        var ry: i32 = 0;
        var p: ?*Widget = w;
        while (p) |n| : (p = n.parent) {
            rx +|= n.geom.x;
            ry +|= n.geom.y;
        }
        app.dispatch.pointer = .{ .x = rx +| ev.x, .y = ry +| ev.y };
        // The widget under the new place gets the hover, with Leave and
        // Enter, as a move of the pointer of the system gives in Tk: at
        // the idle time, after a script binds to them.
        if (fixPointer(app, w.toplevel())) queueRehover(app);
    }
    return Value.empty;
}

/// The options of `event generate` that each event type accepts, as in Tk:
/// "doesn't accept" for another type. A virtual event accepts the options
/// of a key or a button.
fn accepts(opt: []const u8, t: bind.EventType) bool {
    const pointer = switch (t) {
        .key_press, .key_release, .button_press, .button_release, .motion, .enter, .leave, .virtual, .mouse_wheel, .touchpad_scroll => true,
        else => false,
    };
    const crossing = t == .enter or t == .leave or t == .focus_in or t == .focus_out;
    const eq = std.mem.eql;
    if (eq(u8, opt, "-above")) return t == .configure;
    if (eq(u8, opt, "-borderwidth")) return t == .configure or t == .create;
    if (eq(u8, opt, "-button")) return t == .button_press or t == .button_release;
    if (eq(u8, opt, "-count")) return t == .expose;
    if (eq(u8, opt, "-data")) return t == .virtual;
    if (eq(u8, opt, "-detail") or eq(u8, opt, "-mode")) return crossing;
    if (eq(u8, opt, "-focus")) return t == .enter or t == .leave;
    if (eq(u8, opt, "-width") or eq(u8, opt, "-height")) return t == .configure or t == .expose or t == .create;
    if (eq(u8, opt, "-keycode") or eq(u8, opt, "-keysym")) return t == .key_press or t == .key_release;
    if (eq(u8, opt, "-override")) return t == .map or t == .reparent or t == .configure or t == .create;
    if (eq(u8, opt, "-place")) return t == .circulate;
    if (eq(u8, opt, "-root") or eq(u8, opt, "-rootx") or eq(u8, opt, "-rooty") or eq(u8, opt, "-subwindow")) return pointer;
    if (eq(u8, opt, "-state")) return pointer or t == .visibility;
    if (eq(u8, opt, "-time")) return pointer or t == .property;
    if (eq(u8, opt, "-window")) return switch (t) {
        .unmap, .map, .reparent, .configure, .gravity, .circulate, .destroy, .create => true,
        else => false,
    };
    if (eq(u8, opt, "-x") or eq(u8, opt, "-y")) return pointer or switch (t) {
        .expose, .configure, .gravity, .reparent, .create => true,
        else => false,
    };
    return true;
}

/// A screen distance such as `2i`, in pixels.
fn distance(app: *App, it: *ztcl.Interp, text: []const u8) ztcl.Error!i32 {
    const v = options.parsePixels(text, app.scaling) orelse return options.failPixels(it, null, text, false);
    return num.px(v);
}

/// TEXT when it is one of NAMES, in memory of the interpreter.
fn oneOf(it: *ztcl.Interp, names: []const []const u8, text: []const u8) ztcl.Error!?[]const u8 {
    for (names) |n| if (std.mem.eql(u8, n, text)) return try it.alloc().dupe(u8, n);
    return null;
}

/// The id of `winfo id`.
fn windowId(it: *ztcl.Interp, w: *Widget) ztcl.Error![]const u8 {
    return std.fmt.allocPrint(it.alloc(), "0x{x}", .{widget_mod.windowId(w)});
}

/// A window from a path name, or from an id of `winfo id`, as Tk: "bad
/// window path name" for a name that starts with ".", else "bad window
/// name/identifier".
fn nameToWindow(app: *App, it: *ztcl.Interp, text: []const u8) ztcl.Error!*Widget {
    if (text.len > 0 and text[0] == '.') return app.lookup(text) orelse options.badWindow(it, text);
    const id = std.fmt.parseInt(u64, text, 0) catch return it.fail("bad window name/identifier \"{s}\"", .{text});
    var wi = app.widgets.valueIterator();
    while (wi.next()) |w| if (!w.*.sealed and widget_mod.windowId(w.*) == id) return w.*;
    return it.fail("bad window name/identifier \"{s}\"", .{text});
}

/// Queues a virtual event for `w` at the tail, as `event generate -when tail`.
pub fn queueVirtual(w: *Widget, name: []const u8) ztcl.Error!void {
    try queueGenerate(w.app, &.{ .{ .str = "event" }, .{ .str = "generate" }, .{ .str = w.path }, .{ .str = name } }, "tail");
}

/// True when the words of a queued `event generate` give a Motion event.
fn isMotion(app: *App, words: []const []u8) bool {
    if (words.len < 4) return false;
    const p = bind.parsePattern(app.it, words[3]) catch return false;
    return p.type == .motion and p.prefix.len == 0;
}

/// Puts the call of `event generate` with no `-when` words on the queue
/// of the app: at the front for head, after the last mark for mark, and
/// at the end for tail.
fn queueGenerate(app: *App, argv: []const Value, when: []const u8) ztcl.Error!void {
    const gpa = app.gpa;
    var words: std.ArrayListUnmanaged([]u8) = .empty;
    errdefer {
        for (words.items) |x| gpa.free(x);
        words.deinit(gpa);
    }
    var i: usize = 0;
    while (i < argv.len) : (i += 1) {
        const t = try app.it.str(argv[i]);
        if (i >= 4 and i + 1 < argv.len and (i - 4) % 2 == 0) if (genOption(t)) |o| if (std.mem.eql(u8, o, "-when")) {
            i += 1;
            continue;
        };
        try words.append(gpa, try gpa.dupe(u8, t));
    }
    const owned = try words.toOwnedSlice(gpa);
    errdefer App.freeWords(gpa, owned);
    const q = &app.gen_queue;
    if (std.mem.eql(u8, when, "tail")) {
        // A Motion at the tail replaces a Motion of the same
        // window that is last in the queue, as Tk collapses the motions.
        if (q.items.len > 0 and isMotion(app, owned)) {
            const last = q.items[q.items.len - 1];
            if (isMotion(app, last) and std.mem.eql(u8, last[2], owned[2])) {
                App.freeWords(gpa, last);
                q.items[q.items.len - 1] = owned;
                return;
            }
        }
        try q.append(gpa, owned);
    } else if (std.mem.eql(u8, when, "head")) {
        try q.insert(gpa, 0, owned);
        if (app.gen_mark) |m| app.gen_mark = m + 1;
    } else {
        const at = if (app.gen_mark) |m| m + 1 else 0;
        try q.insert(gpa, at, owned);
        app.gen_mark = at;
    }
}

fn boolValue(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const text = try it.str(v);
    if (options.parseBool(text)) |b| return b;
    if (std.fmt.parseInt(i64, text, 0)) |n| return n != 0 else |_| {}
    return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{text});
}

/// The key code of a key event of `event generate` with no `-keycode`,
/// as wish gives it on each system (ztk#2415): on macOS the key and the
/// character (`mackeys.tkKeycode`), and else the X key code.
fn generatedKeycode(app: *App, sym: u32) u32 {
    const look = app.platform.nativeLook() orelse "";
    if (std.mem.eql(u8, look, "macos") or app.host_mac) return @import("platform/macos/mackeys.zig").tkKeycode(sym, null);
    // wish on Windows gives the virtual key: 65 for `a` (#2415).
    if (std.mem.eql(u8, look, "windows")) return @import("platform/winkeys.zig").vkOf(sym);
    return @import("platform/keymap.zig").xKeycode(sym);
}

/// `event generate {} EVENT ?-option value ...?`: with `-warp 1`, the
/// pointer goes to `-x` and `-y` of the screen. No window gets an event.
fn warpScreen(app: *App, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    _ = try bind.parsePattern(it, try it.str(args[0]));
    var x: i32 = app.dispatch.pointer.x;
    var y: i32 = app.dispatch.pointer.y;
    var warp = false;
    var i: usize = 1;
    while (i < args.len) : (i += 2) {
        const name = try it.str(args[i]);
        const opt = genOption(name) orelse return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", name }, "bad option \"{s}\": must be " ++ gen_list, .{name});
        if (i + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        if (std.mem.eql(u8, opt, "-x")) x = num.px(try it.int(args[i + 1])) else if (std.mem.eql(u8, opt, "-y")) y = num.px(try it.int(args[i + 1])) else if (std.mem.eql(u8, opt, "-warp")) warp = try boolValue(it, args[i + 1]);
    }
    if (!warp) return Value.empty;
    // -x and -y are of the screen; `pointer` is in the coordinates of a
    // toplevel: the one at the point, else the one of the hover, else `.`.
    const d = &app.dispatch;
    const top: *Widget = blk: {
        if (widgetAtRoot(app, x, y)) |h| break :blk h.widget.toplevel();
        if (d.hover) |h| if (h.alive()) break :blk h.toplevel();
        break :blk app.root orelse return Value.empty;
    };
    const o = @import("wm.zig").rootOffset(app, top);
    d.pointer = .{ .x = x -| o.x, .y = y -| o.y };
    // The window under the new place gets the hover at the idle time, as
    // for the warp of a window.
    if (fixPointer(app, top)) queueRehover(app);
    return Value.empty;
}
