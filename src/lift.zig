//! The lift of a window on a touch screen: the widgets of a toplevel move
//! up, so that the widget in use stays in view above what covers the
//! bottom of the window. Two things cover it: the soft keyboard, over the
//! focused text widget, and the sheet of a combobox on a phone, over its
//! field (`combobox.lift`).
//!
//! The keyboard lift: when the keyboard (the `keyboard` of the last
//! `insets` event of the window) covers the focused text widget, the
//! widgets move up by the covered part and a gap of 8, but never so far
//! that the top of the widget goes under the top inset of the window.
//! When the keyboard closes, or the focus goes to a widget in view or to
//! no text widget, the lift goes back to 0. A change eases out over
//! 250 ms, with a paint at each frame (`update`).
//!
//! The frame paints the widgets with the larger of the two lifts
//! (`paint`). Pointer and touch events move by the keyboard lift (`shift`)
//! before the hit test, so a tap hits the widget under the finger. The
//! sheet of a combobox holds the grab and takes its events where it shows,
//! so its lift moves no event. The backend gets the box of the focused
//! text widget where it shows (`textinput.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const easing = @import("base/easing.zig");
const event = @import("base/event.zig");
const anim = @import("anim.zig");
const textinput = @import("textinput.zig");
const combobox = @import("ttk/combobox.zig");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

/// The keyboard lift of one toplevel, in its `wm` state: a move from
/// `from` to `to` that starts at `start_us`.
pub const State = struct {
    from: i32 = 0,
    to: i32 = 0,
    start_us: i64 = 0,
};

const dur_us: i64 = 250_000;
/// The room between the widget and the keyboard, and the top inset.
const gap: i32 = 8;

/// The keyboard lift that the toplevel wants now.
fn target(app: *App, top: *Widget) i32 {
    const st = app.wmOf(top);
    if (st.keyboard <= 0) return 0;
    const f = app.focus.current orelse return 0;
    if (!f.alive() or f.toplevel() != top or !textinput.isTextWidget(f)) return 0;
    const box = textinput.boxInWindow(f);
    const need = box.y + box.h + gap - (top.geom.h - st.keyboard);
    if (need <= 0) return 0;
    return @min(need, @max(box.y - gap - st.insets.top, 0));
}

/// The keyboard lift at a time.
fn at(app: *App, s: *const State, now: i64) i32 {
    if (anim.reduced(app)) return s.to;
    const t = std.math.clamp(@as(f32, @floatFromInt(now - s.start_us)) / @as(f32, @floatFromInt(dur_us)), 0, 1);
    const e = easing.Timing.ease_out.eval(t);
    const d: f32 = @floatFromInt(s.to - s.from);
    return s.from + @as(i32, @intFromFloat(@round(d * e)));
}

/// At the paint of a frame: starts a move to a new target, and asks for
/// the next frame while the lift moves.
pub fn update(app: *App, top: *Widget, now: i64) void {
    const s = &app.wmOf(top).lift;
    const want = target(app, top);
    if (want != s.to) {
        s.from = at(app, s, now);
        s.to = want;
        s.start_us = now;
    }
    if (s.from != s.to and !anim.reduced(app) and now - s.start_us < dur_us) app.anim_more = true;
}

/// The keyboard lift of a toplevel now.
pub fn keyboard(app: *App, top: *Widget) i32 {
    const now = if (app.anim_frame) |fr| fr.time_us else app.platform.nowUs();
    return at(app, &app.wmOf(top).lift, now);
}

/// How far the frame moves the widgets of a toplevel up.
pub fn paint(app: *App, top: *Widget) i32 {
    return @max(keyboard(app, top), combobox.lift(app, top));
}

/// A pointer or touch event in the coordinates of the widgets: moved down
/// by the keyboard lift.
pub fn shift(app: *App, top: *Widget, ev: event.Event) event.Event {
    if (!app.platform.touch) return ev;
    const l: f32 = @floatFromInt(keyboard(app, top));
    if (l == 0) return ev;
    var e = ev;
    switch (e) {
        .motion => |*m| m.y += l,
        .button => |*b| b.y += l,
        .scroll => |*sc| sc.y += l,
        .touch => |*t| t.y += l,
        .pinch => |*p| p.y += l,
        else => {},
    }
    return e;
}
