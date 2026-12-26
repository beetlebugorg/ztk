//! The gestures of the fingers of a phone (Android, iOS): from the
//! `touch` events of the backend to the pointer events of the core and
//! to the scroll of a view.
//!
//! The first finger down is the pointer until it ends. At its start the
//! core looks for a widget that a drag scrolls: from the widget under the
//! finger up to the toplevel, the first one whose class has the hook
//! `pan` and whose content is larger than its window (a text, a listbox,
//! a treeview, a canvas with `-scrollregion`). The walk stops at a widget
//! whose drag has a meaning of its own: a scrollbar, a scale, a
//! menubutton, a paned window, a widget with a
//! binding of its own for `<B1-Motion>`, `<<TouchBegan>>`, or
//! `<<TouchMoved>>`, and an item of a canvas with a binding for a press
//! or a drag of button 1.
//!
//! It also looks at the widget under the finger for a binding of a press
//! of button 3 in its tags (a context menu of `tk_popup`).
//!
//! With no view and no such binding, the finger is a mouse at once: a
//! `motion` to the point and a press of button 1, as on a desktop. Else
//! the press waits:
//!
//! - A move of more than `slop` pixels on a view is a pan: the view
//!   follows the finger, with no press, and the lift gives the view the
//!   speed of the last 100 ms of the finger. The view glides on
//!   (`fling_tau`) from a speed of `fling_min` pixels in each second. With
//!   no view, the move makes the finger a mouse from its start. On an
//!   entry, a spinbox, a combobox, or a text with no view, the move ends
//!   the finger with no press: the field takes the focus at a tap, and
//!   not at the start of a drag (ztk#2584).
//! - A lift before that is a tap: the press and the release of button 1
//!   at that time, so a tap selects a row or sets the insert cursor.
//! - A finger that stays for `hold_us` is a long press. With a binding of
//!   button 3, it is a press of button 3, and the lift is its release.
//!   With none, it is the press of button 1 at its start, so the drag
//!   after it selects, as with a mouse. On an entry, a spinbox, a
//!   combobox, or a text it shows the magnifier (lens.zig): the drag moves
//!   the insertion cursor, and the lift leaves it there.
//!
//! A pan starts on the view that scrolls the way the finger goes: a drag
//! down that begins on a list that only scrolls across moves the page
//! around the list.
//!
//! A finger on a view that glides stops the glide and gives no click. A
//! second finger on a widget with a binding for a pinch ends the wait or
//! the pan with no click. On each other widget it ends nothing: a pan, a
//! drag, the magnifier, and a held menu go on with the first finger. A
//! finger that comes down then on a control holds it: the control has the
//! press of button 1 of that finger until the finger ends, so two fingers
//! move two scales, or hold two buttons with a binding for the press. A
//! first finger that is still a tap on a widget with no binding for a
//! drag, a press, or a release ends as a tap at once, and the new
//! finger is the first one, so two thumbs can tap one key after the
//! other with no lift between. A
//! cancel (a gesture of the system, a call) ends a press with a release
//! and a `leave`, so a grab ends.
//!
//! Two fingers on the screen give `<<PinchBegan>>`, `<<PinchMoved>>`, and
//! `<<PinchEnded>>` to the widget under the first one, with `%x` and `%y`
//! the point between the fingers in that widget and `%d` the distance of
//! the fingers over their distance at the start (1.0 at the start). A
//! third finger has no part in it. When one of the two lifts, the finger
//! that is left moves the view again, with no click.
//!
//! While the first finger is on the content of a view, a finger on the
//! content of another view moves that view (`Sides`), so two hands scroll
//! two lists. A finger on the view of the first finger rests, and moves
//! the view when the first finger is up (`handOver`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const event = @import("base/event.zig");
const bind = @import("bind.zig");
const dispatch = @import("dispatch.zig");
const lens_mod = @import("lens.zig");
const scroll = @import("scroll.zig");
const flex = @import("flex.zig");
const widget_mod = @import("widget.zig");
const Window = @import("platform/platform.zig").Window;
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Event = event.Event;
const TouchEvent = @FieldType(Event, "touch");

/// The move of a finger, in logical pixels, that makes a wait a pan.
pub const slop: f32 = 10;
/// The time of a long press.
pub const hold_us: i64 = 500_000;
/// The slowest finger, in pixels in each second, that gives a glide.
const fling_min: f64 = 250;
/// The glide goes the speed times this time, in seconds.
const fling_tau: f64 = 0.35;
/// The time of the glide. The ease-out curve starts at 1.72 times its
/// mean speed, so the glide starts at the speed of the finger.
const fling_us: i64 = 600_000;
/// The samples of the finger in this time give its speed at the lift.
const sample_ms: u32 = 100;

pub const Mode = enum {
    /// No finger.
    none,
    /// The press waits for a move, a lift, or the time of a long press.
    wait,
    /// The finger moves a view.
    pan,
    /// The finger is a mouse with button 1 down.
    direct,
    /// A long press: the finger is a mouse with button 3 down.
    hold,
    /// A long press on a text widget: the finger moves its insertion
    /// cursor under the magnifier (lens.zig).
    lens,
    /// The finger gives no more events until it ends.
    dead,
};

pub const Sample = struct { ms: u32, x: f32, y: f32 };

pub const State = struct {
    mode: Mode = .none,
    id: u32 = 0,
    window: ?*Window = null,
    top: ?*Widget = null,
    /// The widget whose views the finger moves.
    target: ?*Widget = null,
    views: [2]?*scroll.View = .{ null, null },
    layout: bool = false,
    /// The units of the views for each pixel of the finger (`scroll.Pan`).
    unit: f64 = 1,
    /// The offsets of the views at the start of the pan.
    base: [2]f64 = .{ 0, 0 },
    start: [2]f32 = .{ 0, 0 },
    /// Where the press of a tap goes: the start, or a point in the control
    /// next to it when the finger landed on no control (`snap`).
    aim: [2]f32 = .{ 0, 0 },
    last: [2]f32 = .{ 0, 0 },
    start_ms: u32 = 0,
    samples: [8]Sample = undefined,
    n: usize = 0,
    timer: ?u64 = null,
    /// The widget under the first finger has a binding of button 3.
    menu: bool = false,
    /// The widget under the first finger at its start, for the pinch.
    under: ?*Widget = null,
    /// The text widget under the first finger, when a long press shows
    /// the magnifier (lens.zig).
    lens: ?*Widget = null,
    /// The second finger, its point, and the distance of the two fingers
    /// at the start of the pinch.
    second: ?u32 = null,
    second_pt: [2]f32 = .{ 0, 0 },
    pinch_d0: f32 = 1,
    /// The pinch took the view from the first finger, which was on its way
    /// or still waited. The finger that is left after the pinch has it again.
    pinch_took: bool = false,
    /// A finger that came down on the view of the first finger while that
    /// one waited or moved it, and its point. It moves nothing. When the
    /// first finger lifts, this one moves the view (`handOver`).
    rest: ?u32 = null,
    rest_pt: [2]f32 = .{ 0, 0 },
    rest_start: [2]f32 = .{ 0, 0 },
    /// The widget of a pinch of a trackpad, from its start (`trackpad`).
    pad: ?*Widget = null,
    /// The finger is up, and the scripts of its end run. A script can wait
    /// in `vwait`, and a touch that begins then is a new first finger.
    ending: bool = false,
    /// The number of the first finger: it tells the end of one finger
    /// that another one began in its scripts.
    seq: u32 = 0,

    /// A widget that is deleted must not stay in the state.
    pub fn forget(s: *State, w: *const Widget) void {
        if (s.under == w) s.under = null;
        if (s.lens == w) {
            s.lens = null;
            if (s.mode == .lens) s.mode = .dead;
        }
        if (s.target == w) {
            s.target = null;
            s.views = .{ null, null };
            s.pinch_took = false;
        }
        if (s.top == w) {
            s.top = null;
            s.window = null;
            if (s.mode != .none) s.mode = .dead;
        }
    }
};

/// The fingers beside the first one that move a view of their own, so two
/// hands scroll two lists. Such a finger is no pointer: it gives no press
/// and no tap, only the pan and the glide of its view.
pub const Sides = [2]State;

fn sideOf(app: *App, id: u32) ?*State {
    for (&app.dispatch.sides) |*sd| if (sd.mode != .none and sd.id == id) return sd;
    return null;
}

/// True when a finger beside the first one moves the view `w`.
fn sideHas(app: *App, w: *const Widget) bool {
    for (&app.dispatch.sides) |*sd| if (sd.mode != .none and sd.target == w) return true;
    return false;
}

/// True when another finger moves the view of `self` already. A view has
/// one finger: the one that comes second gives up.
fn taken(app: *App, self: *const State) bool {
    const w = self.target orelse return false;
    const main = &app.dispatch.gesture;
    if (main != self and main.mode == .pan and main.target == w) return true;
    for (&app.dispatch.sides) |*sd| if (sd != self and sd.mode == .pan and sd.target == w) return true;
    return false;
}

/// Starts a side finger on the view `p`. False with no free place.
fn sideBegin(app: *App, t: TouchEvent, top: *Widget, p: Found) bool {
    for (&app.dispatch.sides) |*sd| if (sd.mode == .none) {
        sd.* = .{ .mode = .wait, .id = t.id, .window = t.window, .top = top, .start = .{ t.x, t.y }, .aim = .{ t.x, t.y }, .last = .{ t.x, t.y }, .start_ms = t.time_ms };
        sd.samples[0] = .{ .ms = t.time_ms, .x = t.x, .y = t.y };
        sd.n = 1;
        aimAt(sd, p);
        return true;
    };
    return false;
}

fn sideFeed(app: *App, sd: *State, t: TouchEvent) void {
    switch (t.phase) {
        .began => {},
        .moved => {
            sd.last = .{ t.x, t.y };
            addSample(sd, t);
            if (sd.mode == .wait) {
                if (std.math.hypot(t.x - sd.start[0], t.y - sd.start[1]) <= slop) return;
                sd.mode = .pan;
                retarget(app, sd, t);
                // The view that scrolls the way of the finger can be one
                // that another finger moves, as the page around a table.
                if (taken(app, sd)) {
                    sd.* = .{};
                    return;
                }
                for (sd.views, 0..) |v, a| sd.base[a] = if (v) |view| view.pos else 0;
            }
            if (sd.mode == .pan) pan(sd);
        },
        .ended, .cancelled => {
            if (sd.mode == .pan and t.phase == .ended) {
                sd.last = .{ t.x, t.y };
                addSample(sd, t);
                fling(sd);
            }
            sd.* = .{};
        },
    }
}

/// The finger `id` at `pt`, which was down beside the first one, is the
/// first finger from now on. It moves the same view on from where the view
/// is, with no jump and no glide between. It gives no press, so its lift
/// is no tap.
fn handOver(s: *State, id: u32, pt: [2]f32, ms: u32) void {
    s.id = id;
    s.start = pt;
    s.aim = pt;
    s.last = pt;
    s.start_ms = ms;
    s.samples[0] = .{ .ms = ms, .x = pt[0], .y = pt[1] };
    s.n = 1;
    s.lens = null;
    s.menu = false;
    s.mode = .pan;
    for (s.views, 0..) |v, a| s.base[a] = if (v) |view| view.pos else 0;
}

/// With no first finger, a finger that moves a view beside it is the
/// first one. So a new finger on that view rests, and is no tap on a list
/// that moves under it.
fn promote(app: *App, s: *State) void {
    if (s.mode != .none or s.ending) return;
    for (&app.dispatch.sides) |*sd| if (sd.mode == .pan and sd.target != null) {
        const seq = s.seq +% 1;
        s.* = sd.*;
        s.seq = seq;
        s.under = sd.target;
        sd.* = .{};
        return;
    };
}

/// True when the first finger is on the content of its view, and on no
/// control inside of it: a second finger on a view then scrolls with it or
/// beside it. A key in a page that scrolls is a control, and two thumbs
/// tap two keys.
fn onView(app: *App, s: *const State) bool {
    if (s.target == null) return false;
    if (s.mode == .pan) return true;
    if (s.mode != .wait) return false;
    const u = s.under orelse return false;
    return u == s.target.? or !isControl(app, u);
}

/// Gives one `touch` event of the backend to the gestures of the first finger.
pub fn feed(app: *App, t: TouchEvent, top: *Widget) void {
    const s = &app.dispatch.gesture;
    if (sideOf(app, t.id)) |sd| return sideFeed(app, sd, t);
    switch (t.phase) {
        .began => {
            if (dispatch.holdOf(app, t.id) != null) return;
            if (s.mode == .none or s.ending) {
                // A control that another finger holds has its press.
                const px = @import("base/num.zig").pxFloor;
                if (dispatch.held(app, dispatch.widgetAt(top, px(t.x), px(t.y)))) return;
                return begin(app, s, t, top);
            }
            if (t.id == s.id) return;
            // A second finger. Where a script waits for a pinch, the two
            // fingers are the pinch: no tap and no pan.
            const pinches = if (s.under) |u| u.alive() and bindsPinch(app, u) else false;
            if (!pinches and s.rest == null and onView(app, s)) {
                // A second finger on the content of a view. On the view of
                // the first finger it rests, and that view goes on with
                // the first finger. On another view it moves that one.
                const num = @import("base/num.zig");
                const px = num.pxFloor(t.x);
                const py = num.pxFloor(t.y);
                const under2 = @import("grab.zig").redirect(app, dispatch.widgetAt(top, px, py));
                if (app.menu_root == null and under2.alive()) if (scroller(app, under2, px, py, null)) |p| if (under2 == p.w or !isControl(app, under2)) {
                    if (p.w == s.target.?) {
                        s.rest = t.id;
                        s.rest_pt = .{ t.x, t.y };
                        s.rest_start = s.rest_pt;
                        return;
                    }
                    // A finger beside the first one has this view: the
                    // new finger gets nothing.
                    if (sideHas(app, p.w)) return;
                    _ = stopGlides(under2);
                    if (sideBegin(app, t, top, p)) return;
                };
            }
            if (!pinches) {
                // The view goes on with the first finger, and so does a
                // drag, the magnifier, and a held menu: a second finger
                // that rests on the screen ends nothing.
                // The new finger can hold a control of its own then, as
                // a second scale or a button.
                const still = std.math.hypot(s.last[0] - s.start[0], s.last[1] - s.start[1]) <= slop;
                if (s.mode == .pan or s.mode == .lens or s.mode == .hold or (s.mode == .direct and !still)) return hold(app, s, t, top);
                // A pressed widget that follows a drag, such as a page
                // to draw on or a scale, keeps its finger too. So does a
                // widget with a binding of its own for the press or the
                // release: its script wants to know how long it is held.
                if (s.mode == .direct) if (s.under) |u| if (u.alive() and (followsDrag(app, u) or bindsPress(app, u))) return hold(app, s, t, top);
                // The first finger is a tap that has not ended, as with
                // two thumbs on the keys of a calculator: it ends now,
                // and the new finger is the first one.
                if (s.mode == .wait or s.mode == .direct) {
                    end(app, s, .{ .window = t.window, .id = s.id, .phase = .ended, .x = s.last[0], .y = s.last[1], .time_ms = t.time_ms }, false);
                }
                if (s.mode == .none or s.mode == .dead or s.ending) begin(app, s, t, top);
                return;
            }
            if (s.mode == .wait or s.mode == .pan) {
                cancelTimer(app, s);
                s.pinch_took = s.target != null;
                s.mode = .dead;
            }
            if (s.second == null) {
                s.second = t.id;
                s.second_pt = .{ t.x, t.y };
                s.pinch_d0 = @max(distance(s), 1);
                pinch(app, s, "PinchBegan");
            }
        },
        .moved => {
            if (dispatch.holdOf(app, t.id) != null) return dispatch.holdMove(app, t.id, t.x, t.y, t.time_ms);
            if (s.ending and s.second == t.id) s.second_pt = .{ t.x, t.y };
            if (s.mode == .none or s.ending) return;
            if (s.rest == t.id) {
                s.rest_pt = .{ t.x, t.y };
                // The first finger still waits, and this one drags: this
                // one moves the view, and the first one rests. So a drag
                // of the second of two fingers is no tap of the first.
                if (s.mode == .wait and s.target != null and std.math.hypot(t.x - s.rest_start[0], t.y - s.rest_start[1]) > slop) {
                    cancelTimer(app, s);
                    const first = s.id;
                    const first_pt = s.last;
                    handOver(s, t.id, s.rest_start, t.time_ms);
                    s.rest = first;
                    s.rest_pt = first_pt;
                    s.rest_start = first_pt;
                    retarget(app, s, t);
                    for (s.views, 0..) |v, a| s.base[a] = if (v) |view| view.pos else 0;
                    move(app, s, t);
                }
                return;
            }
            if (t.id == s.id) {
                move(app, s, t);
            } else if (s.second == t.id) {
                s.second_pt = .{ t.x, t.y };
            } else return;
            if (s.second != null) pinch(app, s, "PinchMoved");
        },
        .ended, .cancelled => {
            if (dispatch.holdOf(app, t.id)) |h| {
                // A cancel ends the press where the finger was last.
                const at: [2]f32 = if (t.phase == .ended) .{ t.x, t.y } else h.last;
                return dispatch.holdEnd(app, t.id, at[0], at[1], t.time_ms);
            }
            // The second finger lifts while the script of the end of the
            // pinch runs: the view must not go on with a finger that is gone.
            if (s.ending and s.second == t.id) s.second = null;
            if (s.mode == .none or s.ending) return;
            if (s.rest == t.id) {
                s.rest = null;
                return;
            }
            const pinched = s.second != null and (t.id == s.id or s.second == t.id);
            if (s.second == t.id) s.second_pt = .{ t.x, t.y };
            if (t.id == s.id) {
                if (t.phase == .ended and !pinched and s.mode == .pan) if (s.rest) |id| {
                    // The view goes on with the finger that rests on it.
                    s.rest = null;
                    return handOver(s, id, s.rest_pt, t.time_ms);
                };
                if (t.phase == .ended and pinched and s.pinch_took and s.mode == .dead) {
                    // The pinch ends, and the view goes on with the
                    // second finger. A script of the end can wait, and a
                    // touch that begins then takes the state.
                    const seq = s.seq;
                    s.last = .{ t.x, t.y };
                    s.ending = true;
                    pinch(app, s, "PinchEnded");
                    if (s.seq != seq) return;
                    s.ending = false;
                    // The second finger can lift or move while the script
                    // runs, so its state is read after the script.
                    const second = s.second;
                    const pt = s.second_pt;
                    s.second = null;
                    s.pinch_took = false;
                    if (second) |id| if (s.target != null) return handOver(s, id, pt, t.time_ms);
                    end(app, s, t, false);
                    return promote(app, s);
                }
                if (pinched) s.second = null;
                end(app, s, t, pinched);
                return promote(app, s);
            }
            if (pinched) s.second = null;
            if (pinched) {
                // A script of the end can wait, and a touch that begins then
                // takes the state, as above.
                const seq = s.seq;
                pinch(app, s, "PinchEnded");
                if (s.seq != seq) return;
                // The first finger is left: it moves its view again, from
                // where the finger and the view are now.
                if (s.pinch_took and s.mode == .dead and s.target != null) {
                    s.pinch_took = false;
                    s.mode = .pan;
                    s.start = s.last;
                    s.samples[0] = .{ .ms = t.time_ms, .x = s.last[0], .y = s.last[1] };
                    s.n = 1;
                    for (s.views, 0..) |v, a| s.base[a] = if (v) |view| view.pos else 0;
                }
            }
        },
    }
}

fn distance(s: *const State) f32 {
    return std.math.hypot(s.second_pt[0] - s.last[0], s.second_pt[1] - s.last[1]);
}

/// Sends a virtual event of the pinch to the widget under the first finger.
fn pinch(app: *App, s: *State, name: []const u8) void {
    const w = s.under orelse return;
    sendPinch(app, w, name, distance(s) / s.pinch_d0, (s.last[0] + s.second_pt[0]) / 2, (s.last[1] + s.second_pt[1]) / 2);
}

/// A pinch of a trackpad (#2422), with the phases and the scale that the
/// backend gives: the widget under the point at `began` gets the same
/// three events as for two fingers on a touch screen.
pub fn trackpad(app: *App, p: @FieldType(@import("base/event.zig").Event, "pinch"), top: *Widget) void {
    const s = &app.dispatch.gesture;
    if (p.phase == .began) {
        const num = @import("base/num.zig");
        s.pad = dispatch.widgetAt(top, num.pxFloor(p.x), num.pxFloor(p.y));
    }
    const w = s.pad orelse return;
    const name = switch (p.phase) {
        .began => "PinchBegan",
        .moved => "PinchMoved",
        .ended, .cancelled => "PinchEnded",
    };
    if (p.phase == .ended or p.phase == .cancelled) s.pad = null;
    sendPinch(app, w, name, p.scale, p.x, p.y);
}

/// Sends `<<name>>` with `%d` the scale and `%x %y` the point (`cx` `cy`
/// in the toplevel).
fn sendPinch(app: *App, w: *Widget, name: []const u8, scale: f32, cx: f32, cy: f32) void {
    if (!w.alive()) return;
    var buf: [32]u8 = undefined;
    const data = std.fmt.bufPrint(&buf, "{d:.3}", .{scale}) catch return;
    const o = dispatch.rootOrigin(w);
    const num = @import("base/num.zig");
    const ev: bind.WidgetEvent = .{
        .type = .virtual,
        .widget = w,
        .virtual = name,
        .data = data,
        .x = num.pxFloor(cx) - o.x,
        .y = num.pxFloor(cy) - o.y,
        .serial = dispatch.nextSerial(app),
    };
    bind.deliver(app, &ev);
}

fn begin(app: *App, s: *State, t: TouchEvent, top: *Widget) void {
    s.* = .{ .mode = .dead, .seq = s.seq +% 1, .id = t.id, .window = t.window, .top = top, .start = .{ t.x, t.y }, .last = .{ t.x, t.y }, .start_ms = t.time_ms };
    s.samples[0] = .{ .ms = t.time_ms, .x = t.x, .y = t.y };
    s.n = 1;
    s.aim = s.start;
    // A finger on a handle of the selection drags that end at once.
    if (lens_mod.handleAt(app, top, t.x, t.y)) |which| {
        s.lens = app.lens.handles;
        s.mode = .lens;
        lens_mod.startHandle(app, top, which, t.x, t.y);
        return;
    }
    var px = @import("base/num.zig").pxFloor(t.x);
    var py = @import("base/num.zig").pxFloor(t.y);
    var under = dispatch.widgetAt(top, px, py);
    if (!isControl(app, under)) {
        if (snap(app, top, px, py)) |p| {
            px = p[0];
            py = p[1];
            s.aim = .{ @floatFromInt(px), @floatFromInt(py) };
            under = dispatch.widgetAt(top, px, py);
        }
    }
    s.under = under;
    const stopped = stopGlides(under);
    send(app, s, .{ .motion = .{ .window = t.window, .x = s.aim[0], .y = s.aim[1], .mods = .{}, .time_ms = t.time_ms } });
    // A touch that stops a glide is no click.
    if (stopped) return;
    s.menu = bindsMenu(app, @import("grab.zig").redirect(app, under));
    const found = scroller(app, under, px, py, null);
    if (found) |p| aimAt(s, p);
    // A text widget waits too: a long press shows the magnifier.
    if (!s.menu and lens_mod.takes(under) and lens_mod.enabled(app)) s.lens = under;
    if (found != null or s.menu or s.lens != null) {
        s.mode = .wait;
        s.timer = app.loop.addNative(hold_us, holdFire, app) catch null;
        return;
    }
    s.mode = .direct;
    press(app, s, s.aim, t.time_ms);
}

/// The finger moves the views of `p` from now on.
fn aimAt(s: *State, p: Found) void {
    s.target = p.w;
    s.views = .{ p.pan.x, p.pan.y };
    s.layout = p.pan.layout;
    s.unit = p.pan.unit;
}

/// At the start of a pan: when the view of the finger does not scroll the
/// way the finger goes, the pan takes the next view around it that does.
/// So a drag down on a line of a page scrolls the page, also when the
/// finger began on a list or an entry that only scrolls across.
fn retarget(app: *App, s: *State, t: TouchEvent) void {
    const axis: u1 = if (@abs(t.x - s.start[0]) > @abs(t.y - s.start[1])) 0 else 1;
    if (s.views[axis]) |v| if (v.total > v.visible) return;
    const from = (s.target orelse return).parent orelse return;
    if (s.target.?.isToplevel()) return;
    const num = @import("base/num.zig");
    if (scroller(app, from, num.pxFloor(s.aim[0]), num.pxFloor(s.aim[1]), axis)) |p| aimAt(s, p);
}

fn move(app: *App, s: *State, t: TouchEvent) void {
    s.last = .{ t.x, t.y };
    addSample(s, t);
    switch (s.mode) {
        .wait => {
            if (std.math.hypot(t.x - s.start[0], t.y - s.start[1]) <= slop) return;
            cancelTimer(app, s);
            if (s.target == null and s.lens != null) {
                // A drag from a text field with no view to scroll: no
                // press, so the field takes no focus and no keyboard
                // opens (ztk#2584). A tap gives the focus, and a long
                // press moves the cursor.
                s.mode = .dead;
                return;
            }
            if (s.target == null) {
                // No view: the drag of a mouse from the start of the finger.
                s.mode = .direct;
                press(app, s, s.aim, s.start_ms);
                if (s.mode == .direct) send(app, s, .{ .motion = .{ .window = s.window.?, .x = t.x, .y = t.y, .mods = .{ .button1 = true }, .time_ms = t.time_ms } });
                return;
            }
            s.mode = .pan;
            retarget(app, s, t);
            if (taken(app, s)) {
                s.mode = .dead;
                return;
            }
            for (s.views, 0..) |v, a| s.base[a] = if (v) |view| view.pos else 0;
            pan(s);
        },
        .pan => pan(s),
        .direct => send(app, s, .{ .motion = .{ .window = s.window.?, .x = t.x, .y = t.y, .mods = .{ .button1 = true }, .time_ms = t.time_ms } }),
        .hold => send(app, s, .{ .motion = .{ .window = s.window.?, .x = t.x, .y = t.y, .mods = .{ .button3 = true }, .time_ms = t.time_ms } }),
        .lens => lens_mod.move(app, t.x, t.y),
        .dead, .none => {},
    }
}

/// The end of the first finger. Its scripts can wait in `vwait`, where
/// another touch can begin and take the state (ztk#2560). So the rest of
/// the events of this finger comes from a copy of its state.
fn end(app: *App, state: *State, t: TouchEvent, pinched: bool) void {
    cancelTimer(app, state);
    if (t.phase == .ended) state.last = .{ t.x, t.y };
    state.ending = true;
    var own = state.*;
    const s = &own;
    if (pinched) pinch(app, s, "PinchEnded");
    switch (s.mode) {
        .wait => if (t.phase == .ended) {
            // A tap: the press waited until now.
            press(app, s, s.aim, s.start_ms);
            release(app, s, t.time_ms);
        },
        .pan => if (t.phase == .ended) {
            addSample(s, t);
            fling(s);
        },
        .direct => {
            dropStreak(app, s, t.time_ms);
            release(app, s, t.time_ms);
        },
        .hold => if (s.window) |win| send(app, s, .{ .button = .{ .window = win, .button = 3, .pressed = false, .x = s.last[0], .y = s.last[1], .mods = .{ .button3 = true }, .time_ms = t.time_ms } }),
        .lens => lens_mod.stop(app),
        .dead, .none => {},
    }
    // Another finger has the pointer now: this one sends no leave.
    if (state.seq != s.seq) return;
    // The selection that a finger made or changed shows its handles.
    if (t.phase == .ended) if (state.lens orelse state.under) |w| if (w.alive()) lens_mod.showHandles(app, w);
    if (state.window) |win| send(app, state, .{ .leave = .{ .window = win } });
    if (state.seq == s.seq) state.* = .{ .seq = s.seq };
}

/// The long press: a press of button 3 for a widget with a binding of
/// it, else the press of button 1 at the start of the finger.
fn holdFire(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const s = &app.dispatch.gesture;
    s.timer = null;
    if (s.mode != .wait) return;
    const win = s.window orelse return;
    const ms = s.start_ms +% @as(u32, @intCast(@divTrunc(hold_us, 1000)));
    if (s.lens) |w| if (s.top) |top| {
        s.mode = .lens;
        lens_mod.start(app, top, w, s.last[0], s.last[1]);
        return;
    };
    if (s.menu) {
        s.mode = .hold;
        send(app, s, .{ .button = .{ .window = win, .button = 3, .pressed = true, .x = s.last[0], .y = s.last[1], .mods = .{}, .time_ms = ms } });
        return;
    }
    s.mode = .direct;
    press(app, s, s.aim, ms);
    if (s.mode == .direct and (s.last[0] != s.start[0] or s.last[1] != s.start[1]))
        send(app, s, .{ .motion = .{ .window = win, .x = s.last[0], .y = s.last[1], .mods = .{ .button1 = true }, .time_ms = ms } });
}

fn cancelTimer(app: *App, s: *State) void {
    if (s.timer) |id| _ = app.loop.cancel(id);
    s.timer = null;
}

fn press(app: *App, s: *State, p: [2]f32, ms: u32) void {
    const win = s.window orelse return;
    send(app, s, .{ .button = .{ .window = win, .button = 1, .pressed = true, .x = p[0], .y = p[1], .mods = .{}, .time_ms = ms } });
}

fn release(app: *App, s: *State, ms: u32) void {
    const win = s.window orelse return;
    send(app, s, .{ .button = .{ .window = win, .button = 1, .pressed = false, .x = s.last[0], .y = s.last[1], .mods = .{ .button1 = true }, .time_ms = ms } });
}

/// How far, in logical pixels, a tap that lands on no control reaches
/// for the nearest one. Recorded taps that missed landed 0 to 15 pixels
/// out of the button they were meant for.
pub const snap_reach: i32 = 12;

/// A control: a widget that takes the focus (a button, a check, an entry,
/// a scale) or that has a binding of its own for a press of button 1.
fn isControl(app: *App, w: *Widget) bool {
    if (w.class.focusable) return true;
    var buf: [4][]const u8 = undefined;
    const ev: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .button = 1 };
    for (bind.tagsOf(w, &buf)) |tag| {
        if (std.mem.eql(u8, tag, "all")) continue;
        if (app.bindings.match(tag, &ev) != null) return true;
    }
    return false;
}

/// The point in the control nearest to (x, y), within `snap_reach`, or
/// null. The point is 2 pixels inside the edge of the control.
pub fn snap(app: *App, top: *Widget, x: i32, y: i32) ?[2]i32 {
    var best: ?*Widget = null;
    var best_d: i64 = std.math.maxInt(i64);
    var bx: i32 = 0;
    var by: i32 = 0;
    nearest(app, top, 0, 0, x, y, &best, &best_d, &bx, &by);
    const w = best orelse return null;
    if (best_d > @as(i64, snap_reach) * snap_reach) return null;
    return .{
        std.math.clamp(x, bx +| @min(2, @divTrunc(w.geom.w, 2)), bx +| @max(w.geom.w - 3, @divTrunc(w.geom.w, 2))),
        std.math.clamp(y, by +| @min(2, @divTrunc(w.geom.h, 2)), by +| @max(w.geom.h - 3, @divTrunc(w.geom.h, 2))),
    };
}

fn nearest(app: *App, w: *Widget, ox: i32, oy: i32, x: i32, y: i32, best: *?*Widget, best_d: *i64, bx: *i32, by: *i32) void {
    for (w.children.items) |c| {
        if (!c.mapped or c.isToplevel()) continue;
        const cx = ox +| c.geom.x;
        const cy = oy +| c.geom.y;
        if (c.geom.w > 0 and c.geom.h > 0 and isControl(app, c)) {
            const ex: i64 = @max(@as(i64, cx) - x, 0, @as(i64, x) - (@as(i64, cx) + c.geom.w - 1));
            const ey: i64 = @max(@as(i64, cy) - y, 0, @as(i64, y) - (@as(i64, cy) + c.geom.h - 1));
            const d = ex * ex + ey * ey;
            if (d < best_d.*) {
                best_d.* = d;
                best.* = c;
                bx.* = cx;
                by.* = cy;
            }
        }
        nearest(app, c, cx, cy, x, y, best, best_d, bx, by);
    }
}

/// A finger after the first one comes down while the first one keeps its
/// work. On a control it is the press of button 1 for that control until
/// it ends, so two fingers move two scales or hold two buttons. It holds
/// no text field, no control that a finger holds already, and nothing
/// while a menu is posted. On each other place it does nothing.
fn hold(app: *App, s: *State, t: TouchEvent, top: *Widget) void {
    if (app.menu_root != null or dispatch.holdOf(app, t.id) != null) return;
    const num = @import("base/num.zig");
    const w = @import("grab.zig").redirect(app, dispatch.widgetAt(top, num.pxFloor(t.x), num.pxFloor(t.y)));
    if (!w.alive() or !isControl(app, w) or lens_mod.takes(w)) return;
    if (w == s.under or w == s.target or w == s.lens or dispatch.held(app, w)) return;
    // A hand that rests on the view that scrolls presses nothing in it:
    // the control moves under the finger. A control beside the view, as
    // a button of a toolbar, can be held.
    // The control need not be a child of the view: a window item of a
    // canvas or a text, and `-in` of a geometry manager, show it there.
    // So the place decides too: a finger inside of the view holds nothing.
    if (s.mode == .pan) if (s.target) |view| {
        var x: ?*Widget = w;
        while (x) |p| : (x = p.parent) if (p == view) return;
        if (view.alive() and view.toplevel() == top) {
            const o = dispatch.rootOrigin(view);
            const fx = num.pxFloor(t.x) - o.x;
            const fy = num.pxFloor(t.y) - o.y;
            if (fx >= 0 and fy >= 0 and fx < view.geom.w and fy < view.geom.h) return;
        }
    };
    _ = dispatch.holdBegin(app, t.id, w, top, t.x, t.y, t.time_ms);
}

/// True when a tag of the widget, less its class and `all`, has a binding
/// for the press or the release of button 1.
fn bindsPress(app: *App, w: *Widget) bool {
    var buf: [4][]const u8 = undefined;
    for (bind.tagsOf(w, &buf)) |tag| {
        // The class has a press for each button, and `all` is for each widget.
        if (std.mem.eql(u8, tag, "all") or std.mem.eql(u8, tag, w.tk_class)) continue;
        // A press on the toplevel is for each widget in it too.
        if (!std.mem.eql(u8, tag, w.path) and std.mem.eql(u8, tag, w.toplevel().path)) continue;
        for ([_]bind.EventType{ .button_press, .button_release }) |kind| {
            const ev: bind.WidgetEvent = .{ .type = kind, .widget = w, .button = 1 };
            if (app.bindings.match(tag, &ev) != null) return true;
        }
    }
    return false;
}

/// True when a tag of the widget has a binding for a drag of button 1.
fn followsDrag(app: *App, w: *Widget) bool {
    var buf: [4][]const u8 = undefined;
    const ev: bind.WidgetEvent = .{ .type = .motion, .widget = w, .mods = .{ .button1 = true } };
    for (bind.tagsOf(w, &buf)) |tag| {
        if (app.bindings.match(tag, &ev) != null) return true;
    }
    return false;
}

/// True when a tag of the widget has a binding for a pinch.
fn bindsPinch(app: *App, w: *Widget) bool {
    var buf: [4][]const u8 = undefined;
    for (bind.tagsOf(w, &buf)) |tag| {
        for ([_][]const u8{ "PinchBegan", "PinchMoved", "PinchEnded" }) |name| {
            const ev: bind.WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name };
            if (app.bindings.match(tag, &ev) != null) return true;
        }
    }
    return false;
}

/// True when a tag of the widget has a binding for a press of button 3.
fn bindsMenu(app: *App, w: *Widget) bool {
    var buf: [4][]const u8 = undefined;
    const ev: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .button = 3 };
    for (bind.tagsOf(w, &buf)) |tag| {
        if (app.bindings.match(tag, &ev) != null) return true;
    }
    return false;
}

/// Gives a pointer event to the core, while the toplevel lives.
fn send(app: *App, s: *State, ev: Event) void {
    const top = s.top orelse return;
    if (!top.alive()) return;
    // An in-app drag sees the event first (dnd.zig).
    if (app.dnd.session != null) @import("dnd.zig").pointer(app, ev, top);
    if (top.alive()) dispatch.handleIn(app, ev, top);
}

/// Moves the views with the finger from the start of the pan.
fn pan(s: *State) void {
    const w = s.target orelse return;
    if (!w.alive()) return;
    for (s.views, 0..) |view, a| {
        const v = view orelse continue;
        if (v.total <= v.visible) continue;
        v.jump(s.base[a] - @as(f64, s.last[a] - s.start[a]) * s.unit);
    }
    w.invalidate(.{ .style = false, .measure = false, .layout = s.layout, .paint = true, .scroll = true });
}

/// The glide after the lift, from the speed of the last samples.
fn fling(s: *State) void {
    const w = s.target orelse return;
    if (!w.alive() or s.n < 2) return;
    const last = s.samples[(s.n - 1) % s.samples.len];
    var first = last;
    var k: usize = s.n - 1;
    while (k > 0) {
        k -= 1;
        const sm = s.samples[k % s.samples.len];
        if (s.n - k > s.samples.len or last.ms -% sm.ms > sample_ms) break;
        first = sm;
    }
    const dt_ms = last.ms -% first.ms;
    if (dt_ms == 0) return;
    const dt: f64 = @as(f64, @floatFromInt(dt_ms)) / 1000;
    const speed = [2]f64{ (last.x - first.x) / dt, (last.y - first.y) / dt };
    var moved = false;
    for (s.views, 0..) |view, a| {
        const v = view orelse continue;
        if (v.total <= v.visible or @abs(speed[a]) < fling_min) continue;
        // The content moves with the finger, so the offset goes the other way.
        v.moveTo(w, v.pos - speed[a] * s.unit * fling_tau, fling_us);
        moved = true;
    }
    if (moved) w.invalidate(.{ .style = false, .measure = false, .layout = s.layout, .paint = true, .scroll = true });
}

/// A slow drag that ends in a burst: the finger lifts and the panel gives
/// points that slide fast to one side (a capacitive panel as the contact
/// shrinks). The drag ends where the finger stopped, so a slider stays
/// where it was let go.
fn dropStreak(app: *App, s: *State, ms: u32) void {
    const k = @min(s.n, s.samples.len);
    var buf: [8]Sample = undefined;
    for (0..k) |i| buf[i] = s.samples[(s.n - k + i) % s.samples.len];
    const at = liftStreak(buf[0..k]) orelse return;
    const p = buf[at];
    s.last = .{ p.x, p.y };
    const win = s.window orelse return;
    send(app, s, .{ .motion = .{ .window = win, .x = p.x, .y = p.y, .mods = .{ .button1 = true }, .time_ms = ms } });
}

/// A segment of a burst is this many times faster than the drag before it.
const streak_factor: f32 = 3;
/// The drag before a burst is no faster than this, in pixels in each ms:
/// a fast drag ends as fast as it went.
const streak_base_max: f32 = 0.4;
/// A burst is at most this many segments and this long.
const streak_max_segments = 3;
const streak_max_ms: u32 = 80;

/// The index of the sample where a burst at the lift starts, or null. The
/// samples are in order of time, the last at the lift.
pub fn liftStreak(sm: []const Sample) ?usize {
    if (sm.len < 5) return null;
    const speed = struct {
        fn of(a: Sample, b: Sample) f32 {
            const dt: f32 = @floatFromInt(@max(b.ms -% a.ms, 1));
            return std.math.hypot(b.x - a.x, b.y - a.y) / dt;
        }
    }.of;
    var best: ?usize = null;
    var j: usize = 1;
    while (j <= streak_max_segments and sm.len - j >= 3) : (j += 1) {
        const start = sm.len - 1 - j;
        if (sm[sm.len - 1].ms -% sm[start].ms > streak_max_ms) break;
        // The mean speed of the drag before, over its segments.
        var base: f32 = 0;
        for (1..start + 1) |i| base += speed(sm[i - 1], sm[i]);
        base /= @floatFromInt(start);
        if (base > streak_base_max) break;
        var all = true;
        for (start + 1..sm.len) |i| {
            if (speed(sm[i - 1], sm[i]) < streak_factor * @max(base, 0.05)) all = false;
        }
        if (all) best = start;
    }
    return best;
}

fn addSample(s: *State, t: TouchEvent) void {
    s.samples[s.n % s.samples.len] = .{ .ms = t.time_ms, .x = t.x, .y = t.y };
    s.n += 1;
}

/// Stops each view that moves, from `w` up to its toplevel. True when one moved.
fn stopGlides(w: *Widget) bool {
    var stopped = false;
    var cur: ?*Widget = w;
    while (cur) |c| : (cur = if (c.isToplevel()) null else c.parent) {
        const p = (if (c.class.pan) |f| f(c, -1 << 20, -1 << 20) else flex.pan(c)) orelse continue;
        for ([2]*scroll.View{ p.x, p.y }) |v| if (v.moving) {
            v.jump(v.shown(c));
            stopped = true;
            c.invalidate(.{ .style = false, .measure = false, .layout = p.layout, .paint = true, .scroll = true });
        };
    }
    return stopped;
}

const Found = struct { w: *Widget, pan: scroll.Pan };

/// The widget that a drag from a point of the toplevel scrolls, or null:
/// the first one from `under` up whose content is larger than its window.
/// With `axis`, only a widget that scrolls along it (0 across, 1 down).
fn scroller(app: *App, under: *Widget, x: i32, y: i32, axis: ?u1) ?Found {
    var cur = under;
    while (true) {
        if (ownsDrag(app, cur)) return null;
        const o = dispatch.rootOrigin(cur);
        if (if (cur.class.pan) |f| f(cur, x - o.x, y - o.y) else flex.pan(cur)) |p| {
            if (p.own) return null;
            const fits = [2]bool{ p.x.total > p.x.visible, p.y.total > p.y.visible };
            if (if (axis) |a| fits[a] else fits[0] or fits[1]) return .{ .w = cur, .pan = p };
        }
        if (cur.isToplevel()) return null;
        cur = cur.parent orelse return null;
    }
}

/// The classes whose drag has a meaning of its own.
const drag_classes = [_][]const u8{ "Scrollbar", "TScrollbar", "Scale", "TScale", "Menubutton", "TMenubutton", "Panedwindow", "TPanedwindow" };
/// The text fields of one line. A drag of a mouse selects in them. A
/// finger selects with a long press and the handles (lens.zig), so its
/// drag scrolls the page around the field (ztk#2584). With the magnifier
/// off (`::ztk::magnifier`), the finger is a mouse on them, as before.
const field_classes = [_][]const u8{ "Entry", "TEntry", "Spinbox", "TSpinbox", "TCombobox" };

/// True when a drag on the widget has a meaning of its own: its class, or
/// a binding of the widget itself for a drag of button 1 or a finger.
fn ownsDrag(app: *App, w: *Widget) bool {
    for (drag_classes) |c| if (std.mem.eql(u8, w.tk_class, c)) return true;
    if (!lens_mod.enabled(app)) for (field_classes) |c| if (std.mem.eql(u8, w.tk_class, c)) return true;
    return bindsDrag(&app.bindings, w.path, w);
}

/// True when the tag of a table has a binding for a drag of button 1,
/// `<<TouchBegan>>`, or `<<TouchMoved>>`.
pub fn bindsDrag(table: *bind.Table, tag: []const u8, w: *Widget) bool {
    const evs = [_]bind.WidgetEvent{
        .{ .type = .motion, .widget = w, .mods = .{ .button1 = true } },
        .{ .type = .virtual, .widget = w, .virtual = "TouchBegan" },
        .{ .type = .virtual, .widget = w, .virtual = "TouchMoved" },
    };
    for (&evs) |*e| if (table.match(tag, e) != null) return true;
    return false;
}
