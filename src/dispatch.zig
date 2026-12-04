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
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const bind = @import("bind.zig");
const grab = @import("grab.zig");
const event = @import("base/event.zig");
const keysym = @import("base/keysym.zig");
const keymap = @import("platform/keymap.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Cursor = @import("platform/platform.zig").Cursor;
const options = @import("options.zig");
const WidgetEvent = bind.WidgetEvent;
const Value = ztcl.Value;

/// The click that the count follows.
const Click = struct { button: u8 = 0, x: i32 = 0, y: i32 = 0, time_ms: u32 = 0, count: u8 = 0 };

pub const State = struct {
    /// The widget that has the hover bit.
    hover: ?*Widget = null,
    /// The widget that holds the pointer during a press.
    grab: ?*Widget = null,
    click: Click = .{},
    serial: u32 = 0,
    /// The pointer shape that the backend shows. Null before the first motion.
    cursor: ?Cursor = null,
    /// The window of that shape.
    cursor_win: ?*const anyopaque = null,
    /// The last position of the pointer, in the coordinates of its toplevel.
    pointer: struct { x: i32 = 0, y: i32 = 0 } = .{},
    /// The fingers on a touch screen and the widget where each began, for
    /// `<<TouchBegan>>`, `<<TouchMoved>>`, and `<<TouchEnded>>`.
    fingers: [10]Finger = @splat(.{}),

    /// The first finger: the pointer, a tap, or a scroll (`gesture.zig`).
    gesture: @import("gesture.zig").State = .{},

    pub const Finger = struct { id: u32 = 0, widget: ?*Widget = null };

    /// A widget that is deleted must not stay in the state.
    pub fn forget(s: *State, w: *const Widget) void {
        s.gesture.forget(w);
        if (s.hover == w) s.hover = null;
        if (s.grab == w) s.grab = null;
        for (&s.fingers) |*f| if (f.widget == w) {
            f.widget = null;
        };
    }
};

/// Sends the virtual event of one finger to the widget where the finger
/// began: `<<TouchBegan>>`, `<<TouchMoved>>`, or `<<TouchEnded>>` (also
/// for a cancel), with `%x` and `%y` in that widget and `%d` the ID of the
/// finger. Each finger gives them, the first one too, beside its pointer
/// events. At most 10 fingers at a time.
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
    const ev: WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name, .data = data, .x = px - o.x, .y = py - o.y, .serial = nextSerial(app) };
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
    if (w.state.hover == on) return;
    w.state.hover = on;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    _ = app;
}

fn setPressed(w: *Widget, on: bool) void {
    if (w.state.pressed == on) return;
    w.state.pressed = on;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
}

fn pointerEvent(app: *App, t: bind.EventType, w: *Widget, x: f32, y: f32, mods: event.Mods, time_ms: u32) WidgetEvent {
    const o = rootOrigin(w);
    const ix: i32 = num.pxFloor(x);
    const iy: i32 = num.pxFloor(y);
    app.dispatch.pointer = .{ .x = ix, .y = iy };
    return .{
        .type = t,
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

/// Moves the hover to `under`: Leave for the old widget, Enter for the new one.
fn updateHover(app: *App, under: ?*Widget, x: f32, y: f32, mods: event.Mods, time_ms: u32) void {
    const d = &app.dispatch;
    if (d.hover == under) return;
    grab.hover(app, under);
    if (d.hover) |old| {
        d.hover = null;
        setHover(app, old, false);
        var ev = pointerEvent(app, .leave, old, x, y, mods, time_ms);
        bind.deliver(app, &ev);
    }
    if (under) |nw| {
        if (!nw.alive()) return;
        d.hover = nw;
        setHover(app, nw, true);
        var ev = pointerEvent(app, .enter, nw, x, y, mods, time_ms);
        bind.deliver(app, &ev);
    }
}

fn clickCount(app: *App, button: u8, x: i32, y: i32, time_ms: u32) u8 {
    const c = &app.dispatch.click;
    const dx = @abs(x - c.x);
    const dy = @abs(y - c.y);
    const near = c.button == button and dx <= 5 and dy <= 5 and time_ms >= c.time_ms and time_ms - c.time_ms <= 500;
    const count: u8 = if (near and c.count < 4) c.count + 1 else if (near) 4 else 1;
    c.* = .{ .button = button, .x = x, .y = y, .time_ms = time_ms, .count = count };
    return count;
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
    const d = &app.dispatch;
    // An in-app drag shows whether the target under the pointer takes it.
    const shape: Cursor = if (app.dnd.session != null)
        (if (app.dnd.over.len > 0) .grabbing else .not_allowed)
    else if (d.grab orelse d.hover) |w| (if (w.alive()) cursorOf(w) else .default) else .default;
    const win = app.winOf(root) orelse return;
    if (d.cursor) |c| if (c == shape and d.cursor_win == @as(*const anyopaque, win)) return;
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
pub fn handleIn(app: *App, ev: event.Event, root: *Widget) void {
    const d = &app.dispatch;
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
            var e = pointerEvent(app, .motion, under, m.x, m.y, m.mods, m.time_ms);
            bind.deliver(app, &e);
        },
        .button => |b| {
            if (b.pressed) {
                grab.press(app);
                // The mods have the buttons that were down before this press.
                dropStaleGrab(app, b.mods);
                const under = grab.redirect(app, widgetAt(root, num.pxFloor(b.x), num.pxFloor(b.y)));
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
                e.count = clickCount(app, b.button, e.root_x, e.root_y, b.time_ms);
                bind.deliver(app, &e);
            } else {
                const target = d.grab orelse grab.redirect(app, widgetAt(root, num.pxFloor(b.x), num.pxFloor(b.y)));
                if (target.alive()) {
                    var e = pointerEvent(app, .button_release, target, b.x, b.y, b.mods, b.time_ms);
                    e.button = b.button;
                    e.count = d.click.count;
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
            // A wheel event goes to the widget under the pointer, or to the grab.
            const target = d.grab orelse grab.redirect(app, widgetAt(root, num.pxFloor(sc.x), num.pxFloor(sc.y)));
            if (!target.alive()) return;
            // A vertical step and a horizontal step are two events. A
            // horizontal step is Shift with the wheel, as in Tk 8.7.
            if (sc.pixels) {
                // Tk 9: one event with both deltas, toward the start of the
                // view positive. The fraction of a pixel waits for the next event.
                const rest = &app.touch_rest;
                rest[0] -= sc.dx;
                rest[1] -= sc.dy;
                const px = [2]i32{ @intFromFloat(@trunc(rest[0])), @intFromFloat(@trunc(rest[1])) };
                rest[0] -= @floatFromInt(px[0]);
                rest[1] -= @floatFromInt(px[1]);
                var e = pointerEvent(app, .touchpad_scroll, target, sc.x, sc.y, sc.mods, sc.time_ms);
                e.touch = bind.packTouch(px[0], px[1]);
                if (bind.bound(app, &e)) {
                    if (px[0] != 0 or px[1] != 0) bind.deliver(app, &e);
                    return;
                }
                // A script for Tk 8.6 gets MouseWheel: 120 for each 100
                // pixels, as a browser counts a step of a wheel.
                for ([2]f32{ sc.dy, sc.dx }, 0..) |s, i| {
                    if (s == 0 or !target.alive()) continue;
                    var w = pointerEvent(app, .mouse_wheel, target, sc.x, sc.y, sc.mods, sc.time_ms);
                    if (i == 1) w.mods.shift = true;
                    w.delta = -s * 120 / 100;
                    bind.deliver(app, &w);
                }
                return;
            }
            const steps = [2]f32{ sc.dy, sc.dx };
            for (steps, 0..) |s, i| {
                if (s == 0 or !target.alive()) continue;
                var e = pointerEvent(app, .mouse_wheel, target, sc.x, sc.y, sc.mods, sc.time_ms);
                if (i == 1) e.mods.shift = true;
                e.delta = -s * 120;
                bind.deliver(app, &e);
            }
        },
        .leave => {
            if (d.grab != null) return;
            updateHover(app, null, 0, 0, .{}, 0);
        },
        .key => |k| {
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

/// The options of `event generate`, in the order of its error message.
const GenOpt = enum { when, above, borderwidth, button, count, data, delta, detail, focus, height, keycode, keysym, mode, override, place, root, rootx, rooty, sendevent, serial, state, subwindow, time, warp, width, window, x, y };
const gen_names = blk: {
    const vals = std.enums.values(GenOpt);
    var out: [vals.len][]const u8 = undefined;
    for (vals, 0..) |v, k| out[k] = "-" ++ @tagName(v);
    break :blk out;
};

/// The options that an event type takes, as `wish` 8.6.16 takes them.
/// `-when` goes with each type.
fn takes(t: bind.EventType, o: GenOpt) bool {
    const Set = std.EnumSet(GenOpt);
    const pointer = Set.initMany(&.{ .root, .rootx, .rooty, .sendevent, .serial, .state, .subwindow, .time, .warp, .x, .y });
    const window = Set.initMany(&.{ .sendevent, .serial, .window });
    const set: Set = switch (t) {
        .key_press, .key_release => pointer.unionWith(Set.initMany(&.{ .keycode, .keysym })),
        .button_press, .button_release => pointer.unionWith(Set.initOne(.button)),
        .motion => pointer,
        .mouse_wheel, .touchpad_scroll => pointer.unionWith(Set.initOne(.delta)),
        .enter, .leave => pointer.differenceWith(Set.initOne(.warp)).unionWith(Set.initMany(&.{ .detail, .focus, .mode })),
        .focus_in, .focus_out => Set.initMany(&.{ .detail, .mode, .sendevent, .serial }),
        .expose => Set.initMany(&.{ .count, .height, .sendevent, .serial, .width, .x, .y }),
        .visibility => Set.initMany(&.{ .sendevent, .serial, .state }),
        .create => window.unionWith(Set.initMany(&.{ .borderwidth, .override, .width, .x, .y })),
        .unmap => window,
        .map => window.unionWith(Set.initOne(.override)),
        .reparent => window.unionWith(Set.initMany(&.{ .override, .x, .y })),
        .configure => window.unionWith(Set.initMany(&.{ .above, .borderwidth, .height, .override, .width, .x, .y })),
        .gravity => window.unionWith(Set.initMany(&.{ .x, .y })),
        .circulate => window.unionWith(Set.initOne(.place)),
        .property => Set.initMany(&.{ .sendevent, .serial, .time }),
        .colormap, .activate, .deactivate, .configure_request, .map_request, .resize_request => Set.initMany(&.{ .sendevent, .serial }),
        .virtual => pointer.differenceWith(Set.initOne(.warp)).unionWith(Set.initOne(.data)),
        // Tk takes any option for a Destroy event and reads none of them.
        .destroy => Set.full,
    };
    return o == .when or set.contains(o);
}

/// A value of a fixed list of an option of `event generate`, by its full
/// name, with the error of Tk: "bad -detail value ...".
fn genWord(it: *ztcl.Interp, comptime opt: []const u8, names: []const []const u8, text: []const u8) ztcl.Error!u8 {
    for (names, 0..) |n, k| if (std.mem.eql(u8, n, text)) return @intCast(k);
    var list: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    for (names, 0..) |n, k| {
        if (k > 0) try list.appendSlice(a, ", ");
        if (k + 1 == names.len) try list.appendSlice(a, "or ");
        try list.appendSlice(a, n);
    }
    return options.failCode(it, "TK LOOKUP " ++ opt, text, "bad " ++ opt ++ " value \"{s}\": must be {s}", .{ text, list.items });
}

/// The id of a window that an option names by its path or its id.
fn genWindow(it: *ztcl.Interp, app: *App, text: []const u8) ztcl.Error!u32 {
    if (text.len > 0 and text[0] == '.') return (app.lookup(text) orelse return options.badWindow(it, text)).windowId();
    if ((Value{ .str = text }).asInt()) |n| {
        if (std.math.cast(u32, n)) |id| if (app.ofId(id) != null) return id;
    }
    return options.failCode(it, "TK LOOKUP WINDOW_ID", text, "bad window name/identifier \"{s}\"", .{text});
}

/// A key symbol by its name or as a hexadecimal number "0x...".
fn genKeysym(it: *ztcl.Interp, text: []const u8) ztcl.Error!u32 {
    if (keysym.fromName(text)) |k| return k;
    if (text.len > 2 and std.mem.startsWith(u8, text, "0x")) {
        if (std.fmt.parseInt(u32, text[2..], 16)) |k| return k else |_| {}
    }
    return options.failCode(it, "TK LOOKUP KEYSYM", text, "unknown keysym \"{s}\"", .{text});
}

/// The key code of a key symbol in the US layout: the evdev code plus 8,
/// as a key code of X. 0 for a symbol on no key.
fn keycodeOf(sym: u32) u32 {
    var code: u16 = 1;
    while (code < 256) : (code += 1) {
        const l = keymap.lookup(code) orelse continue;
        if (l.plain == sym or l.shift == sym) return code + 8;
    }
    return 0;
}

/// The place of a widget on the screen, as `winfo rootx` and `rooty`.
fn rootOf(w: *Widget) [2]i32 {
    var p: [2]i32 = .{ 0, 0 };
    var x: ?*Widget = w;
    while (x) |q| : (x = q.parent) {
        p[0] +|= q.geom.x;
        p[1] +|= q.geom.y;
    }
    return p;
}

/// The text of `%A` of a generated key press: the character of the key
/// symbol, or the control character of Return, Tab, BackSpace, Escape,
/// and Delete.
fn keyText(it: *ztcl.Interp, sym: u32) ztcl.Error![]const u8 {
    const cp: u21 = switch (sym) {
        0x20...0x7e, 0xa0...0xff => @intCast(sym),
        0xff0d => '\r',
        0xff09 => '\t',
        0xff08 => 0x08,
        0xff1b => 0x1b,
        0xffff => 0x7f,
        0x0100_0000...0x0110_ffff => std.math.cast(u21, sym - 0x0100_0000) orelse return "",
        else => return "",
    };
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(cp, &buf) catch return "";
    return it.alloc().dupe(u8, buf[0..n]);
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
            for (list.items) |d| if (std.mem.eql(u8, d.name, name)) try out.append(a, .{ .str = try a.dupe(u8, d.text) });
        }
        return ztcl.value.wrapList(a, out.items);
    }
    if (args.len < 1 or (args.len < 2 and std.mem.eql(u8, sub, "add"))) {
        if (std.mem.eql(u8, sub, "add")) return it.wrongArgs("event add virtual sequence ?sequence ...?");
        return it.wrongArgs("event delete virtual ?sequence ...?");
    }
    const name = try virtualName(it, try it.str(args[0]));
    if (std.mem.eql(u8, sub, "delete")) {
        var k: usize = 0;
        while (k < list.items.len) {
            const d = list.items[k];
            var hit = std.mem.eql(u8, d.name, name);
            if (hit and args.len > 1) {
                hit = false;
                for (args[1..]) |v| {
                    var buf: [128]u8 = undefined;
                    const text = bind.formatPattern(try bind.parsePattern(it, try it.str(v)), &buf);
                    if (std.mem.eql(u8, text, d.text)) hit = true;
                }
            }
            if (hit) {
                bind.freeVirtual(gpa, d);
                _ = list.orderedRemove(k);
            } else k += 1;
        }
        return Value.empty;
    }
    for (args[1..]) |v| {
        // `event info` gives each sequence in the form of `bind`, as in wish: <1> is <Button-1>.
        const pat = try bind.parsePattern(it, try it.str(v));
        var buf: [128]u8 = undefined;
        const text = bind.formatPattern(pat, &buf);
        if (pat.type == .virtual) return options.failCode(it, "TK EVENT VIRTUAL INNER", null, "virtual event not allowed in definition of another virtual event", .{});
        var dup = false;
        for (list.items) |d| if (std.mem.eql(u8, d.name, name) and std.mem.eql(u8, d.text, text)) {
            dup = true;
        };
        if (dup) continue;
        const n = try gpa.dupe(u8, name);
        errdefer gpa.free(n);
        const t = try gpa.dupe(u8, text);
        errdefer gpa.free(t);
        const p = try pat.dupe(gpa);
        errdefer p.free(gpa);
        try list.append(gpa, .{ .name = n, .pattern = p, .text = t });
    }
    return Value.empty;
}

fn virtualName(it: *ztcl.Interp, text: []const u8) ztcl.Error![]const u8 {
    if (text.len < 5 or !std.mem.startsWith(u8, text, "<<") or !std.mem.endsWith(u8, text, ">>"))
        return options.failCode(it, "TK EVENT VIRTUAL MALFORMED", null, "virtual event \"{s}\" is badly formed", .{text});
    return text[2 .. text.len - 2];
}

/// `event option ?arg ...?`: generate, and the virtual events of
/// `virtualCmd`.
pub fn cmdEvent(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("event option ?arg?");
    const subs = [_][]const u8{ "add", "delete", "generate", "info" };
    const which = try options.lookup(it, "option", &subs, try it.str(argv[1]), .prefix);
    if (which != 2) return virtualCmd(app, it, subs[which], argv[2..]);
    if (argv.len < 4) return it.wrongArgs("event generate window event ?-option value ...?");
    const path = try it.str(argv[2]);
    const w = app.lookup(path) orelse return options.badWindow(it, path);
    const ptext = try it.str(argv[3]);
    const pat = try bind.parsePattern(it, ptext);
    if (pat.prefix.len > 0) return it.failCode("TK EVENT MULTIPLE", "only one event specification allowed", .{});
    if (pat.count > 1) return it.failCode("TK EVENT BAD_MODIFIER", "Double, Triple, or Quadruple modifier not allowed", .{});
    // `wish` delivers no event to a widget that is being deleted.
    if (!w.alive()) return Value.empty;
    var ev: WidgetEvent = .{ .type = pat.type, .widget = w, .mods = pat.mods, .virtual = pat.virtual, .serial = nextSerial(app) };
    if (pat.type == .key_press or pat.type == .key_release) ev.keysym = pat.detail;
    if (pat.type == .button_press or pat.type == .button_release) ev.button = std.math.cast(u8, pat.detail) orelse 0;
    var state_bits: ?u16 = null;
    var keycode_given = false;
    var x_given = false;
    var y_given = false;
    var rootx_given = false;
    var rooty_given = false;
    var i: usize = 4;
    // Tk reads no option of a Destroy event.
    if (pat.type == .destroy) i = argv.len;
    while (i < argv.len) : (i += 2) {
        const name = try it.str(argv[i]);
        const opt: GenOpt = @fromBackingInt(@intCast(try options.lookup(it, "option", &gen_names, name, .exact)));
        if (i == 4 and (argv.len - 4) % 2 != 0) return options.failCode(it, "TK EVENT MISSING_VALUE", null, "value for \"{s}\" missing", .{name});
        // As in wish, the value of an option is checked before the type
        // of the event, but for -data and -state.
        const refused = !takes(pat.type, opt);
        if (refused and (opt == .data or opt == .state))
            return it.failCode("TK EVENT BAD_OPTION", "{s} event doesn't accept \"{s}\" option", .{ ptext, name });
        const v = argv[i + 1];
        const val = try it.str(v);
        switch (opt) {
            .when => {
                const k = try genWord(it, "-when", &.{ "now", "head", "mark", "tail" }, val);
                if (k != 0) return it.fail("event generate option \"-when {s}\" is not supported in this stage", .{val});
            },
            .above => ev.above = try genWindow(it, app, val),
            .root => ev.root = try genWindow(it, app, val),
            .subwindow => ev.subwindow = try genWindow(it, app, val),
            .window => _ = try genWindow(it, app, val),
            .borderwidth => ev.border = try options.pixelsArg(it, app.scaling, val),
            .width => ev.width = try options.pixelsArg(it, app.scaling, val),
            .height => ev.height = try options.pixelsArg(it, app.scaling, val),
            .x => {
                ev.x = try options.pixelsArg(it, app.scaling, val);
                x_given = true;
            },
            .y => {
                ev.y = try options.pixelsArg(it, app.scaling, val);
                y_given = true;
            },
            .rootx => {
                ev.root_x = try options.pixelsArg(it, app.scaling, val);
                rootx_given = true;
            },
            .rooty => {
                ev.root_y = try options.pixelsArg(it, app.scaling, val);
                rooty_given = true;
            },
            .button => ev.button = @intCast(std.math.clamp(try options.intArg(it, v), 0, 255)),
            .count => ev.expose_count = @intCast(std.math.clamp(try options.intArg(it, v), std.math.minInt(i32), std.math.maxInt(i32))),
            .keycode => {
                ev.keycode = @intCast(std.math.clamp(try options.intArg(it, v), 0, 1 << 30));
                keycode_given = true;
            },
            .serial => ev.serial = @truncate(@as(u64, @bitCast(try options.intArg(it, v)))),
            .time => ev.time_ms = @truncate(@as(u64, @bitCast(try options.intArg(it, v)))),
            .state => if (pat.type == .visibility) {
                ev.visibility = try genWord(it, "-state", &bind.visibilities, val);
            } else {
                state_bits = @intCast(std.math.clamp(try options.intArg(it, v), 0, 0xffff));
            },
            .delta => {
                const d = try options.intArg(it, v);
                ev.delta = @floatFromInt(d);
                // The packed deltas of <TouchpadScroll>.
                ev.touch = @truncate(std.math.clamp(d, std.math.minInt(i32), std.math.maxInt(i32)));
            },
            .data => ev.data = try it.alloc().dupe(u8, val),
            .detail => ev.notify_detail = try genWord(it, "-detail", &bind.notify_details, val),
            .mode => ev.notify_mode = try genWord(it, "-mode", &bind.notify_modes, val),
            .place => ev.place = try genWord(it, "-place", &bind.places, val),
            .focus => ev.focus = try options.boolArg(it, v),
            .override => ev.override = try options.boolArg(it, v),
            .sendevent => ev.send_event = try options.boolArg(it, v),
            // ztk moves no pointer of the system.
            .warp => _ = try options.boolArg(it, v),
            .keysym => ev.keysym = try genKeysym(it, val),
        }
        if (refused) return it.failCode("TK EVENT BAD_OPTION", "{s} event doesn't accept \"{s}\" option", .{ ptext, name });
    }
    if (state_bits) |st| {
        const given: event.Mods = @bitCast(st);
        ev.mods = @bitCast(@as(u16, @bitCast(given)) | @as(u16, @bitCast(ev.mods)));
    }
    // A point in the window without a point on the screen gives the
    // point on the screen, as in Tk.
    if (takes(pat.type, .rootx) and pat.type != .destroy) {
        const r = rootOf(w);
        if (x_given and !rootx_given) ev.root_x = ev.x +| r[0];
        if (y_given and !rooty_given) ev.root_y = ev.y +| r[1];
        // A key event without a point in the window takes it from the
        // point on the screen, -1 when the script gives none.
        if (ev.type == .key_press or ev.type == .key_release) {
            if (!x_given) ev.x = ev.root_x -| r[0];
            if (!y_given) ev.y = ev.root_y -| r[1];
        }
    }
    if (ev.type == .key_press or ev.type == .key_release) {
        if (!keycode_given) ev.keycode = keycodeOf(ev.keysym);
        // A key release has no text, as in Tk.
        if (ev.type == .key_press) ev.text = try keyText(it, ev.keysym);
    }
    if (ev.type == .button_press or ev.type == .button_release or ev.type == .key_press or ev.type == .key_release) {
        ev.count = if (ev.type == .button_press) clickCount(app, ev.button, ev.x, ev.y, ev.time_ms) else app.dispatch.click.count;
        if (ev.count == 0) ev.count = 1;
    }
    bind.deliver(app, &ev);
    return Value.empty;
}
