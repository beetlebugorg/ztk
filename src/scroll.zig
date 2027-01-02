//! The scroll protocol of Tk, shared by each widget that scrolls: the
//! subcommands `xview` and `yview` (`moveto fraction`, `scroll number
//! units|pages|pixels`), the fractions for `-xscrollcommand` and
//! `-yscrollcommand`, the smooth scroll, and the momentum.
//!
//! A `View` keeps the offset of one axis in logical pixels. `pos` is the
//! offset that the view goes to, and `xview` and the scroll command give
//! its fractions at once. The paint shows `shown`, which eases from the
//! offset at the start of a move to `pos`. The paint notes the move with
//! `App.notePartMove`, so the render thread moves the view while the UI
//! thread is busy. A step with a fraction of a unit (a touchpad or a wheel
//! with fine steps) adds momentum: the view glides on by the speed of the
//! last steps and slows down. When the system gives the momentum in the
//! steps (`Platform.systemMomentum`: a browser, AppKit), a fine step
//! moves the view at once, and the view adds no glide.
//!
//! Only a move that an input event asks for glides (`App.input`): the
//! wheel, a key, a finger, or the pointer on a scrollbar. A move of a
//! script, of `event generate`, or of a timer is at once, as in Tk, so
//! the geometry is final when the command returns.
//!
//! A view with `elastic` (a list, a text, a tree, a canvas, a flex container) stretches past
//! an end under the pixel steps of a trackpad whose system gives the
//! momentum (`<TouchpadScroll>`, or pixels as a `<MouseWheel>`), as the elastic edge of AppKit does: `stretch` sums the pixels
//! past the end, and the view shows `band(stretch)`, which grows slower
//! than the stretch and never reaches the length of the window. When no
//! step comes for `settle_us`, the band springs back to the end in
//! `spring_us`. With the phases of the system (AppKit), the band holds
//! while the fingers stay on the trackpad (`App.touch_held`), up to
//! `hold_us` after the last event of the gesture, and the wait of
//! `settle_us` starts when they lift. With no phases (the web), the
//! momentum after a lift comes as more steps: the stretch is bound by the
//! speed of the step that reached the end (`bounce_k`), and a step that
//! is slower than half of the fastest step of the stretch does not start
//! the wait of `settle_us` again, so the band springs back soon after
//! the speed falls (ztk#2378). Reduce motion turns the band off.
//!
//! After the band springs back, the late steps of the same momentum do not
//! stretch the view again: a flick bounces one time. The stretch starts
//! again with the fingers on the trackpad, after `rest_us` with no step,
//! or, with no phases, with a step that is faster than the slowest one.
//!
//! On a system that gives the momentum, a step in lines is the wheel of a
//! mouse (`App.wheel_step`), and it eases for a part of a line too.
//!
//! A drag of a scrollbar thumb sets `App.scroll_link`. The view that the
//! thumb scrolls jumps with no ease during the drag, and its paint adds
//! its quads to the frame as a drag (`scene.FrameDrag`) with a negative
//! gain, so the render thread moves the content against the thumb with
//! the pointer.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("widget.zig");
const options = @import("options.zig");
const anim = @import("anim.zig");
const easing = @import("base/easing.zig");
const scene = @import("scene.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;
const Value = ztcl.Value;

/// The time of a move by `moveto` or by a wheel step.
pub const step_us: i64 = 160_000;
/// The time of a glide after the steps of a touchpad.
pub const glide_us: i64 = 450_000;
/// The glide is the speed times this time, in seconds.
const glide_s: f64 = 0.18;
/// The elastic edge: the band is (1 - 1 / (s * band_k / d + 1)) * d for a
/// stretch s in a window of length d. The band springs back when no step
/// came for `settle_us`, in `spring_us`.
const band_k: f64 = 0.55;
pub const settle_us: i64 = 80_000;
/// The stretch is at most this count of the pixels of the fastest step
/// of the stretch: a flick gives a short bounce, as a native view does.
pub const bounce_k: f64 = 6;
pub const spring_us: i64 = 300_000;
/// The steps of one momentum come closer together than this.
const rest_us: i64 = 200_000;
/// The longest hold of the band with the fingers down and no event: an
/// end of the gesture that never comes does not keep the band.
pub const hold_us: i64 = 5_000_000;

/// A drag of a scrollbar thumb. `base` is the pointer position on the
/// axis in logical pixels of the window when the UI thread last moved the
/// view, and the pointer can move from `lo` to `hi` from it before the
/// thumb is at an end. `travel` is the length that the thumb moves on.
pub const Link = struct {
    target: *Widget,
    axis: u1,
    base: f32,
    lo: f32,
    hi: f32,
    travel: f32,
};

pub const View = struct {
    pos: f64 = 0,
    from: f64 = 0,
    start_us: i64 = 0,
    len_us: i64 = step_us,
    moving: bool = false,
    /// The momentum: the time of the last fine step, the speed in pixels
    /// in each second, and the glide that `pos` has after the steps.
    last_us: i64 = -1,
    speed: f64 = 0,
    glide: f64 = 0,
    /// The length of the content and of the window on it.
    total: f64 = 0,
    visible: f64 = 0,
    /// The fractions that the scroll command got last.
    reported: [2]f64 = .{ -1, -1 },
    /// Fractions that a widget counts in its own units, such as the
    /// characters of an entry, in place of the pixels; null for pixels.
    units: ?[2]f64 = null,

    /// The view stretches past an end (the elastic edge of AppKit).
    elastic: bool = false,
    /// The pixels past the end, and the time of the last step that
    /// changed them.
    stretch: f64 = 0,
    stretch_us: i64 = 0,
    /// The pixels of the fastest step of the stretch.
    stretch_peak: f64 = 0,
    /// The fingers are on the trackpad (`App.touch_held`): the band follows
    /// them with no bound.
    held: bool = false,
    /// The way of the momentum whose band sprang back: -1, 1, or 0 for none.
    bounced: f64 = 0,
    /// The time of the last step of `stretchBy`, and the pixels of the
    /// slowest step since the band sprang back. Whole pixels round the slow
    /// steps up and down, so only a step that is clearly faster counts.
    step_last_us: i64 = 0,
    step_least: f64 = 0,

    /// True for the view of a canvas: content shorter than the window
    /// can move inside the window, as in wish, so `pos` can be negative.
    /// How far the offset can go past each end: a canvas keeps a part of
    /// its scroll increment there, as Tk does (`canvas/view.zig`).
    slack: f64 = 0,
    fit_inside: bool = false,

    pub fn maxPos(v: *const View) f64 {
        return @max(v.total - v.visible, 0);
    }

    pub fn clampPos(v: *const View, p: f64) f64 {
        const room = v.total - v.visible;
        if (v.fit_inside and room < 0) return std.math.clamp(p, room - v.slack, v.slack);
        return std.math.clamp(p, -v.slack, v.maxPos() + v.slack);
    }

    /// The first and the last fraction of the content in the window.
    pub fn fractions(v: *const View) [2]f64 {
        if (v.units) |f| return f;
        // A view that can leave its content, of a canvas, gives the part
        // of the content in the window, as in Tk: 0.35 and 1 for content
        // that is cut at its start, and 3 and 3 for none of it.
        if (v.fit_inside and v.total > 0) {
            const start = @max(v.pos / v.total, 0);
            return .{ start, @max(start, @min((v.pos + v.visible) / v.total, 1)) };
        }
        if (v.total <= 0 or v.visible >= v.total) return .{ 0, 1 };
        const first = std.math.clamp(v.pos / v.total, 0, 1);
        const last = std.math.clamp((v.pos + v.visible) / v.total, 0, 1);
        return .{ first, last };
    }

    /// Sets the sizes. The offset stays within the content.
    pub fn setSize(v: *View, total: f64, visible: f64) void {
        v.total = @max(total, 0);
        v.visible = @max(visible, 0);
        const p = v.clampPos(v.pos);
        if (p != v.pos) {
            v.pos = p;
            v.moving = false;
        }
    }

    /// The offset that the paint shows now: the eased offset, and the
    /// band of the elastic edge.
    pub fn shown(v: *View, w: *Widget) f64 {
        const p = v.eased(w);
        if (v.stretch == 0) return p;
        const app = w.app;
        const now = app.platform.nowUs();
        if (app.touch_held and now - app.touch_held_us < hold_us) v.stretch_us = now;
        const since = now - v.stretch_us - settle_us;
        app.anim_more = true;
        if (since <= 0) return p + v.band();
        if (since >= spring_us) {
            v.bounced = std.math.sign(v.stretch);
            v.stretch = 0;
            return p;
        }
        const k = easing.Timing.ease_out.eval(@as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(spring_us)));
        return p + v.band() * (1 - k);
    }

    /// The pixels that the view shows past the end for its stretch.
    pub fn band(v: *const View) f64 {
        const d = @max(v.visible, 1);
        const s = @abs(v.stretch);
        const b = (1 - 1 / (s * band_k / d + 1)) * d;
        return if (v.stretch < 0) -b else b;
    }

    fn eased(v: *View, w: *Widget) f64 {
        if (!v.moving) return v.pos;
        const app = w.app;
        const since = app.platform.nowUs() - v.start_us;
        if (since >= v.len_us) {
            v.moving = false;
            return v.pos;
        }
        if (app.part_end) return v.pos;
        app.anim_more = true;
        const timing = easing.Timing.ease_out;
        const p = timing.eval(@as(f32, @floatFromInt(@max(since, 0))) / @as(f32, @floatFromInt(v.len_us)));
        app.notePartMove(v.start_us, .{ .duration_ms = @intCast(@divTrunc(v.len_us, 1000)), .timing = timing }, p);
        return v.from + (v.pos - v.from) * p;
    }

    /// Moves the view to `p` at once.
    pub fn jump(v: *View, p: f64) void {
        v.pos = v.clampPos(p);
        v.moving = false;
        v.glide = 0;
        v.stretch = 0;
    }

    /// Moves the view to `p` with an ease from the shown offset, in `len_us`.
    pub fn moveTo(v: *View, w: *Widget, p: f64, len_us: i64) void {
        const to = v.clampPos(p);
        // A move that no input event asked for, such as `yview` of a
        // script, is at once, as in Tk.
        if (anim.reduced(w.app) or w.app.input == 0) return v.jump(to);
        const from = v.shown(w);
        if (to == v.pos and v.moving) return;
        if (to == from) return v.jump(to);
        v.from = from;
        v.stretch = 0;
        v.start_us = w.app.platform.nowUs();
        v.len_us = len_us;
        v.moving = true;
        v.pos = to;
    }

    /// Moves the view by `d` pixels at once, with no glide: the pixels
    /// of a trackpad, whose system gives the momentum in its steps (#830).
    pub fn scrollPixels(v: *View, w: *Widget, d: f64) void {
        _ = v.shown(w);
        const base = if (v.moving) v.pos - v.glide else v.pos;
        v.glide = 0;
        v.last_us = -1;
        v.speed = 0;
        const app = w.app;
        if (v.elastic and app.in_touchpad and app.platform.systemMomentum() and !anim.reduced(app))
            return v.stretchStep(app, base, d);
        v.jump(v.clampPos(base + d));
    }

    fn stretchStep(v: *View, app: *App, base: f64, d: f64) void {
        v.held = app.touch_held;
        stretchBy(v, base, d, app.platform.nowUs());
    }

    /// Scrolls by `d` pixels. A fine step adds momentum.
    pub fn scrollBy(v: *View, w: *Widget, d: f64, part: bool) void {
        const lines = if (w.app.wheel_step) |s| !s.fine else false;
        const fine = part and !(lines and w.app.platform.systemMomentum());
        const now = w.app.platform.nowUs();
        _ = v.shown(w);
        // A fine step during a glide counts from the end of the steps.
        const base = if (v.moving and fine) v.pos - v.glide else v.pos;
        v.glide = 0;
        if (!fine or w.app.input == 0) {
            v.last_us = -1;
            v.speed = 0;
            return v.moveTo(w, base + d, step_us);
        }
        // The system gives the momentum in the steps (a browser, AppKit):
        // the view follows each step at once, as a native view does, and
        // adds no glide of its own on top (ztk#824).
        if (w.app.platform.systemMomentum()) {
            v.last_us = -1;
            v.speed = 0;
            if (!v.elastic or anim.reduced(w.app)) return v.jump(base + d);
            return v.stretchStep(w.app, base, d);
        }
        const dt = now - v.last_us;
        const inst = if (v.last_us >= 0 and dt > 0 and dt < 100_000) d / (@as(f64, @floatFromInt(dt)) / 1e6) else d / 0.016;
        v.speed = if (v.last_us >= 0 and dt < 100_000) 0.5 * v.speed + 0.5 * inst else inst;
        v.last_us = now;
        const to = v.clampPos(base + d);
        var g = v.speed * glide_s;
        const lim = @max(v.visible, 1);
        g = std.math.clamp(g, -lim, lim);
        const end = v.clampPos(to + g);
        v.moveTo(w, end, glide_us);
        v.glide = end - to;
    }
};

/// A pixel step at an end goes into the stretch, up to `bounce_k` times
/// the fastest step of the stretch. A step back toward the content uses
/// up the stretch first, and the rest moves the view. Only a step that is
/// not slower than half of the fastest step starts the wait of
/// `settle_us` again: the steps of a momentum slow down.
pub fn stretchBy(v: *View, base: f64, d: f64, now: i64) void {
    if (v.held or std.math.sign(d) != v.bounced or now - v.step_last_us > rest_us or @abs(d) > v.step_least * 1.5 + 2) v.bounced = 0;
    v.step_last_us = now;
    v.step_least = if (v.bounced != 0) @min(v.step_least, @abs(d)) else @abs(d);
    if (v.stretch != 0) {
        // The band shows now: the step changes it.
        const s = v.stretch + d;
        if (std.math.sign(s) == std.math.sign(v.stretch)) {
            const a = @abs(d);
            if (a * 2 >= v.stretch_peak) v.stretch_us = now;
            v.stretch_peak = @max(v.stretch_peak, a);
            // The pull of the fingers can be past the bound of a flick.
            const bound = if (v.held) std.math.inf(f64) else @max(v.stretch_peak * bounce_k, @abs(v.stretch));
            v.stretch = std.math.clamp(s, -bound, bound);
            return;
        }
        v.stretch = 0;
        v.jump(base + s);
        return;
    }
    const to = base + d;
    v.jump(to);
    const past = to - v.pos;
    if (past != 0 and v.bounced == 0) {
        v.stretch_peak = @abs(d);
        const bound = v.stretch_peak * bounce_k;
        v.stretch = std.math.clamp(past, -bound, bound);
        v.stretch_us = now;
    }
}

/// The size of one unit, one page, and one window pixel of a view, for
/// `scroll N units|pages|pixels`: `pixel` is 1 / zoom for a canvas view.
pub const Steps = struct { unit: f64, page: f64, pixel: f64 = 1 };

/// The views that a finger drags, from the hook `pan` of a class
/// (`gesture.zig`). `layout`: a move needs a layout, as for the
/// embedded windows of a text. `own`: the point has a drag of its own,
/// such as a canvas item with a binding, and no view moves. `unit`: the
/// units of the views for each pixel of the finger, as 1 / zoom of a
/// canvas view.
pub const Pan = struct { x: *View, y: *View, layout: bool = false, own: bool = false, unit: f64 = 1 };

/// `path xview|yview ?args?` for a widget with a view. An index form
/// (`xview index`) is for the caller, and the function
/// returns null for it. Returns the fractions for no argument.
/// The subcommand of `xview` or `yview` that a word names: a start of
/// `moveto` or `scroll` names it, as in Tk.
pub fn viewOp(op: []const u8) []const u8 {
    if (op.len > 0 and std.mem.startsWith(u8, "moveto", op)) return "moveto";
    if (op.len > 0 and std.mem.startsWith(u8, "scroll", op)) return "scroll";
    return op;
}

pub fn command(w: *Widget, it: *ztcl.Interp, argv: []const Value, v: *View, steps: Steps, index_form: bool) ztcl.Error!?Value {
    const a = it.alloc();
    if (argv.len == 2) return try fractionsValue(a, v.fractions());
    const op = viewOp(try it.str(argv[2]));
    if (std.mem.eql(u8, op, "moveto")) {
        if (argv.len != 4) {
            if (index_form and argv.len == 3) return null;
            return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} moveto fraction\"", .{ w.path, try it.str(argv[1]) });
        }
        const t = try it.str(argv[3]);
        const f = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        if (!std.math.isFinite(f)) return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        // A canvas view can move its content inside a larger window, so
        // its fraction can be below 0, as in wish.
        const p = (if (v.fit_inside) f else std.math.clamp(f, 0, 1)) * v.total;
        if (dragged(w)) v.jump(p) else v.moveTo(w, p, step_us);
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, op, "scroll")) {
        // Tk 9 has other words in its messages.
        const t9 = it.tcl9();
        if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} scroll number {s}\"", .{ w.path, try it.str(argv[1]), if (t9) "pages|units" else "units|pages" });
        const t = try it.str(argv[3]);
        const n = try scrollCount(it, t);
        const what = try it.str(argv[4]);
        const d = (try scrollUnit(it, what, steps)) * n;
        const pixels = what.len > 1 and std.mem.startsWith(u8, "pixels", what);
        // The direction lock: during a gesture of a trackpad on one axis,
        // the view of the other axis stays (`dispatch.noteAxis`).
        if (pixels and w.app.in_touchpad and w.app.touch_axis != 0) {
            const across = (try it.str(argv[1]))[0] == 'x';
            if (across != (w.app.touch_axis == 1)) return Value.empty;
        }
        if (pixels) v.scrollPixels(w, d) else v.scrollBy(w, d, n != @trunc(n));
        changed(w);
        return Value.empty;
    }
    if (index_form and argv.len == 3) return null;
    // Tk 9.1 counts the words first: one word that is no index form is a
    // usage error.
    if (it.tcl9() and argv.len == 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} moveto|scroll args\"", .{ w.path, try it.str(argv[1]) });
    return options.failCode(it, "TCL LOOKUP INDEX option", op, "unknown option \"{s}\": must be moveto or scroll", .{op});
}

/// The number of `xview scroll` and `yview scroll`. ztk accepts a fraction
/// of a unit, for a touchpad. Tk 8.6 accepts an integer.
pub fn scrollCount(it: *ztcl.Interp, t: []const u8) ztcl.Error!f64 {
    const n = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch std.math.nan(f64);
    if (std.math.isFinite(n)) return n;
    if (it.tcl9()) return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
    return options.notInt(it, t);
}

/// The pixels of one unit of `xview scroll` and `yview scroll`: units,
/// pages, or pixels (#830), each by a prefix as in Tk.
pub fn scrollUnit(it: *ztcl.Interp, what: []const u8, steps: Steps) ztcl.Error!f64 {
    if (what.len > 0 and std.mem.startsWith(u8, "units", what)) return steps.unit;
    if (what.len > 0 and std.mem.startsWith(u8, "pages", what)) return steps.page;
    if (what.len > 1 and std.mem.startsWith(u8, "pixels", what)) return steps.pixel;
    return it.failCode("TK VALUE SCROLL_UNITS", "bad argument \"{s}\": must be {s}", .{ what, if (it.tcl9()) "pages or units" else "units or pages" });
}

fn changed(w: *Widget) void {
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true, .scroll = true });
}

/// True while a scrollbar thumb drags the view of `w`.
pub fn dragged(w: *const Widget) bool {
    const l = w.app.scroll_link orelse return false;
    return l.target == w;
}

pub fn fractionsValue(a: std.mem.Allocator, f: [2]f64) !Value {
    return .{ .str = try std.fmt.allocPrint(a, "{s} {s}", .{ try options.formatDouble(a, f[0]), try options.formatDouble(a, f[1]) }) };
}

/// Gives the scroll command of the option `opt` the fractions of the
/// view when they changed, as an idle callback, as Tk does.
pub fn report(w: *Widget, v: *View, comptime opt: []const u8) void {
    const f = v.fractions();
    if (!w.scroll_retry and f[0] == v.reported[0] and f[1] == v.reported[1]) return;
    w.scroll_retry = false;
    v.reported = f;
    const slot = options.get(w, opt);
    if (!slot.set or slot.text.len == 0) return;
    const a = w.app.it.alloc();
    // A command value of ztcl (ztcl#2395) has no name to put in the text
    // of the idle script, so the script gets it from `cget`, which gives
    // the value itself (ztk#2247).
    const cmd = if (options.commandOf(slot) != null) blk: {
        var c: std.ArrayList(u8) = .empty;
        ztcl.value.appendElement(a, &c, w.path, false) catch return;
        break :blk std.fmt.allocPrint(a, "{{*}}[{s} cget {s}]", .{ c.items, opt }) catch return;
    } else slot.text;
    const first = options.formatDouble(a, f[0]) catch return;
    const last = options.formatDouble(a, f[1]) catch return;
    // A command that fails marks the widget for a new try; the error
    // still goes to bgerror, with the line of Tk at the end of its
    // errorInfo.
    var path: std.ArrayList(u8) = .empty;
    ztcl.value.appendElement(a, &path, w.path, false) catch return;
    var extra: std.ArrayList(u8) = .empty;
    if (errorLine(a, w, opt)) |t| {
        extra.appendSlice(a, "dict append ztk_o -errorinfo ") catch return;
        ztcl.value.appendElement(a, &extra, t, false) catch return;
        extra.appendSlice(a, "; ") catch return;
    }
    const script = std.fmt.allocPrint(w.app.gpa, "if {{[catch {{{s} {s} {s}}} ztk_m ztk_o]}} {{::ztk::priv::scroll_retry {s}; {s}return -options $ztk_o $ztk_m}}", .{ cmd, first, last, path.items, extra.items }) catch return;
    defer w.app.gpa.free(script);
    _ = w.app.loop.addIdle(script) catch {};
}

/// The line that Tk adds to the errorInfo of a scroll command that
/// fails: an entry and a spinbox name their path, a text, a listbox, and
/// a canvas their class. The widgets of ttk add no line.
fn errorLine(a: std.mem.Allocator, w: *const Widget, comptime opt: []const u8) ?[]const u8 {
    if (w.class.ttk) return null;
    const axis = if (comptime std.mem.eql(u8, opt, "-xscrollcommand")) "horizontal" else "vertical";
    const cmd = w.class.command;
    const who = if (std.mem.eql(u8, cmd, "entry") or std.mem.eql(u8, cmd, "spinbox")) w.path else cmd;
    return std.fmt.allocPrint(a, "\n    ({s} scrolling command executed by {s})", .{ axis, who }) catch null;
}

/// In the paint of `w`: when a thumb drags the view of `w` on `axis`,
/// adds the quads from `first` to the end of the scene to the frame as a
/// drag, so the render thread moves them against the thumb.
pub fn paintDrag(w: *Widget, b: *scene.Builder, v: *const View, first: usize, axis: u1) !void {
    const l = w.app.scroll_link orelse return;
    if (l.target != w or l.axis != axis or l.travel <= 0) return;
    const gain: f32 = @floatCast(-v.maxPos() / l.travel);
    const quads = b.scene.quads.items;
    if (first >= quads.len) return;
    const r = dragRange(quads[first..], axis, gain * b.scale, l.lo, l.hi);
    try w.app.addDragGain(b, first, axis, false, l.base, r[0], r[1], gain);
}

/// The pointer range of a content drag that keeps the view covered. The
/// render thread moves only the quads of the last paint, and a widget
/// paints only what is in its view: a text its lines in the window, from
/// a buffer of any size. With the gain of a long view, a few pixels of
/// the thumb move those quads out of the view, and the frames until the
/// next paint show the view with no content. So the quads may move only
/// as far as they reach past the clip of the view: a canvas that paints
/// all of its items moves on, and a text moves only its thumb until the
/// UI thread paints again. `k` turns pointer pixels into device pixels.
pub fn dragRange(quads: []const scene.Quad, axis: u1, k: f32, lo: f32, hi: f32) [2]f32 {
    if (k == 0) return .{ lo, hi };
    // The view: the union of the clips, as a quad of a smaller clip (a
    // cursor, an embedded window) must not let the content move more.
    var view0: f32 = std.math.inf(f32);
    var view1: f32 = -std.math.inf(f32);
    var c0: f32 = std.math.inf(f32);
    var c1: f32 = -std.math.inf(f32);
    for (quads) |q| {
        // A quad with no clip gives no view: keep the range.
        if (q.clip[2 + @as(usize, axis)] >= scene.no_clip[2 + @as(usize, axis)]) return .{ lo, hi };
        view0 = @min(view0, q.clip[axis]);
        view1 = @max(view1, q.clip[axis] + q.clip[2 + @as(usize, axis)]);
        c0 = @min(c0, q.rect[axis]);
        c1 = @max(c1, q.rect[axis] + q.rect[2 + @as(usize, axis)]);
    }
    // The moves (device pixels) that keep the content over the view; 0
    // stays in the range, so a short content does not jump.
    const m0 = @min(view1 - c1, 0);
    const m1 = @max(view0 - c0, 0);
    const p0 = m0 / k;
    const p1 = m1 / k;
    return .{ @max(lo, @min(p0, p1)), @min(hi, @max(p0, p1)) };
}

/// Drops the link of a widget that goes away.
pub fn forget(w: *const Widget) void {
    if (w.app.scroll_link) |l| if (l.target == w) {
        w.app.scroll_link = null;
    };
}

/// `ztk::priv::scroll_retry PATH`: the scroll command of PATH failed, so
/// its next report runs it again.
pub fn cmdRetry(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return ztcl.Value.empty;
    const app = @import("app.zig").App.of(it);
    const w = app.find(try it.str(argv[1])) orelse return ztcl.Value.empty;
    w.scroll_retry = true;
    return ztcl.Value.empty;
}
