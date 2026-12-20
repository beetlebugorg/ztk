//! The magnifier of the text cursor for touch input (ztk#2436).
//!
//! A long press of a finger on an entry, a spinbox, a combobox, or a text
//! shows a lens above the finger: the widget painted again at two times
//! the scale of the window, clipped to a rounded frame with a border of
//! one pixel in the colors of the theme. The point under the finger is the
//! center of the lens. While the finger moves, the insertion cursor
//! follows it (`::ztk::priv::lensTo`), and the lens follows the finger.
//! The lift hides the lens; the cursor stays where it is.
//!
//! The lens is at least 120 by 48 logical pixels, and as high as the
//! line under it at two times its size, with a margin of 8 pixels above
//! and below: a large font fits (ztk#2461). It is 2.5 times as wide as
//! it is high.
//!
//! While a finger drags a handle of the selection, the lens shows the
//! line of the end that the handle moves, not the knob under the
//! finger (ztk#2460).
//!
//! The lens shows above the finger, out of its way. Near the top of the
//! window it shows below the finger, and it stays inside the window on
//! the left and on the right.
//!
//! The mouse and the pen never start it: only the gestures of a finger
//! (`gesture.zig`) call `start`. The variable `::ztk::magnifier` set to 0
//! turns it off for an app.
//!
//! The paint is one more layer of the frame, after the widgets
//! (`paintLayer`). The widget paints with the scale of the builder set to
//! two times the scale of the window, so its text gets glyphs of that
//! size and stays sharp.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const scene = @import("scene.zig");
const num = @import("base/num.zig");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

/// The least size of the lens in logical pixels.
pub const width: f32 = 120;
pub const height: f32 = 48;
/// The margin above and below the line in the lens, in logical pixels.
const margin: f32 = 8;
/// The scale of the lens over the window.
pub const zoom: f32 = 2;
/// The gap between the finger and the near edge of the lens, in logical
/// pixels: a finger covers about 40 pixels above its point.
pub const lift: f32 = 56;
const radius: f32 = 10;

pub const State = struct {
    /// The widget under the finger, while the lens shows.
    widget: ?*Widget = null,
    top: ?*Widget = null,
    /// The point of the finger in the toplevel, in logical pixels.
    x: f32 = 0,
    y: f32 = 0,
    /// The widget whose selection shows handles: a finger left it last.
    handles: ?*Widget = null,
    /// The ends of that selection in the widget (`::ztk::priv::selEnds`):
    /// x, top y, and height of the start, then of the end. Null with no
    /// selection.
    ends: ?[6]f32 = null,
    /// The end that the finger drags: 0 the start, 1 the end.
    drag: ?u1 = null,
    /// The height of the line under the lens in logical pixels, or 0.
    line_h: f32 = 0,

    pub fn forget(s: *State, w: *const Widget) void {
        if (s.widget == w or s.top == w) {
            s.widget = null;
            s.top = null;
            s.drag = null;
        }
        if (s.handles == w) {
            s.handles = null;
            s.ends = null;
        }
    }
};

/// The radius of the knob of a handle, and the reach of a finger to it.
const knob: f32 = 6;
const reach: f32 = 22;

/// True for a widget whose insertion cursor the lens moves.
pub fn takes(w: *const Widget) bool {
    const names = [_][]const u8{ "Entry", "TEntry", "Spinbox", "TSpinbox", "TCombobox", "Text" };
    for (names) |n| if (std.mem.eql(u8, w.class.tk_class, n)) return true;
    return false;
}

/// True unless the app set `::ztk::magnifier` to a false value.
pub fn enabled(app: *App) bool {
    const v = (app.it.getVarQuiet("::ztk::magnifier") catch return true) orelse return true;
    const t = app.it.str(v) catch return true;
    const off = [_][]const u8{ "0", "false", "no", "off" };
    for (off) |o| if (std.ascii.eqlIgnoreCase(t, o)) return false;
    return true;
}

/// Shows the lens for `w` at the point of the finger in `top`, and puts
/// the insertion cursor there.
pub fn start(app: *App, top: *Widget, w: *Widget, x: f32, y: f32) void {
    app.lens.widget = w;
    app.lens.top = top;
    app.lens.x = x;
    app.lens.y = y;
    app.lens.drag = null;
    moveCursor(app, w, x, y);
    app.lens.line_h = lineHeight(app, w);
    app.requestFrame();
}

/// Moves the lens and the insertion cursor with the finger.
pub fn move(app: *App, x: f32, y: f32) void {
    const w = app.lens.widget orelse return;
    app.lens.x = x;
    app.lens.y = y;
    if (app.lens.drag) |which| moveEnd(app, w, which, x, y) else moveCursor(app, w, x, y);
    app.lens.line_h = lineHeight(app, w);
    app.requestFrame();
}

/// The end of the selection of `top` whose handle is under the finger at
/// x y of the toplevel, or null.
pub fn handleAt(app: *App, top: *Widget, x: f32, y: f32) ?u1 {
    const w = app.lens.handles orelse return null;
    if (!w.alive() or !w.mapped or w.toplevel() != top) return null;
    const e = app.lens.ends orelse return null;
    const o = origin(w);
    var best: ?u1 = null;
    var dist = reach;
    for (0..2) |i| {
        if (e[i * 3 + 2] <= 0) continue;
        const kx = @as(f32, @floatFromInt(o[0])) + e[i * 3];
        const ky = @as(f32, @floatFromInt(o[1])) + e[i * 3 + 1] + e[i * 3 + 2] + knob;
        const d = std.math.hypot(x - kx, y - ky);
        if (d <= dist) {
            dist = d;
            best = @intCast(i);
        }
    }
    return best;
}

/// Starts the drag of the handle `which`: the lens shows at once.
pub fn startHandle(app: *App, top: *Widget, which: u1, x: f32, y: f32) void {
    const w = app.lens.handles orelse return;
    app.lens.widget = w;
    app.lens.top = top;
    app.lens.x = x;
    app.lens.y = y;
    app.lens.drag = which;
    app.lens.line_h = lineHeight(app, w);
    app.requestFrame();
}

/// Shows the handles of the selection of `w` after a finger left it.
pub fn showHandles(app: *App, w: *Widget) void {
    if (!takes(w) or !enabled(app)) return;
    app.lens.handles = w;
    app.lens.ends = null;
    app.requestFrame();
}

/// Hides the handles, as at a press of the mouse.
pub fn hideHandles(app: *App) void {
    if (app.lens.handles == null) return;
    app.lens.handles = null;
    app.lens.ends = null;
    app.requestFrame();
}

/// Reads the ends of the selection of the widget with handles before a
/// paint of `top`. With no selection they hide; they go when the widget
/// loses the focus.
pub fn sync(app: *App, top: *Widget) void {
    const w = app.lens.handles orelse return;
    if (w.toplevel() != top) return;
    const was = app.lens.ends;
    if (!hasFocus(app, w)) {
        app.lens.handles = null;
        app.lens.ends = null;
    } else app.lens.ends = readEnds(app, w);
    if (!std.meta.eql(was, app.lens.ends)) top.dirty.paint = true;
}

fn hasFocus(app: *App, w: *Widget) bool {
    if (!w.alive() or !w.mapped) return false;
    const f = app.it.evalWords(&.{.{ .str = "focus" }}) catch return false;
    return std.mem.eql(u8, app.it.str(f) catch return false, w.path);
}

fn readEnds(app: *App, w: *Widget) ?[6]f32 {
    if (!w.alive() or !w.mapped) return null;
    const v = app.it.evalWords(&.{ .{ .str = "::ztk::priv::selEnds" }, .{ .str = w.path } }) catch return null;
    const text = app.it.str(v) catch return null;
    var out: [6]f32 = undefined;
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    for (&out) |*o| o.* = std.fmt.parseFloat(f32, it.next() orelse return null) catch return null;
    return out;
}

fn moveEnd(app: *App, w: *Widget, which: u1, x: f32, y: f32) void {
    const o = origin(w);
    var bx: [16]u8 = undefined;
    var by: [16]u8 = undefined;
    // The knob hangs below the end: the finger aims at the line above it.
    const e = app.lens.ends orelse @as([6]f32, @splat(0));
    const up = e[@as(usize, which) * 3 + 2] / 2 + knob;
    const sx = std.fmt.bufPrint(&bx, "{d}", .{num.pxFloor(x) - o[0]}) catch return;
    const sy = std.fmt.bufPrint(&by, "{d}", .{num.pxFloor(y - up) - o[1]}) catch return;
    const sw: []const u8 = if (which == 1) "1" else "0";
    _ = app.it.evalWords(&.{ .{ .str = "::ztk::priv::lensHandle" }, .{ .str = w.path }, .{ .str = sw }, .{ .str = sx }, .{ .str = sy } }) catch |e2| app.backgroundError(e2);
}

/// Paints the handles: a bar at each end of the selection and a knob
/// below it, in the color of the border of the focused widget.
fn paintHandles(app: *App, top: *Widget, b: *scene.Builder) !void {
    const w = app.lens.handles orelse return;
    if (!w.alive() or !w.mapped or w.toplevel() != top) return;
    const e = app.lens.ends orelse return;
    const o = origin(w);
    const c = w.style.border_color;
    for (0..2) |i| {
        const h = e[i * 3 + 2];
        if (h <= 0) continue;
        const x = @as(f32, @floatFromInt(o[0])) + e[i * 3];
        const y = @as(f32, @floatFromInt(o[1])) + e[i * 3 + 1];
        try b.box(.{ .x = num.pxRound(x - 1), .y = num.pxRound(y), .w = 2, .h = num.pxRound(h) }, .{ .fill = c });
        const d = knob * 2;
        const rr: [4]f32 = .{ knob, knob, knob, knob };
        try b.box(.{ .x = num.pxRound(x - knob), .y = num.pxRound(y + h), .w = num.pxRound(d), .h = num.pxRound(d) }, .{ .fill = c, .radii = rr });
    }
}

/// Hides the lens.
pub fn stop(app: *App) void {
    if (app.lens.widget == null) return;
    app.lens.widget = null;
    app.lens.top = null;
    app.lens.drag = null;
    app.requestFrame();
}

/// The place of `w` in its toplevel, in logical pixels.
fn origin(w: *const Widget) [2]i32 {
    var x: i32 = 0;
    var y: i32 = 0;
    var c: ?*const Widget = w;
    while (c) |n| : (c = n.parent) {
        if (n.isToplevel()) break;
        x += n.geom.x;
        y += n.geom.y;
    }
    return .{ x, y };
}

fn moveCursor(app: *App, w: *Widget, x: f32, y: f32) void {
    const o = origin(w);
    var bx: [16]u8 = undefined;
    var by: [16]u8 = undefined;
    const sx = std.fmt.bufPrint(&bx, "{d}", .{num.pxFloor(x) - o[0]}) catch return;
    const sy = std.fmt.bufPrint(&by, "{d}", .{num.pxFloor(y) - o[1]}) catch return;
    _ = app.it.evalWords(&.{ .{ .str = "::ztk::priv::lensTo" }, .{ .str = w.path }, .{ .str = sx }, .{ .str = sy } }) catch |e| app.backgroundError(e);
}

/// The height of the line of the insertion cursor of `w`, in logical
/// pixels, or 0.
fn lineHeight(app: *App, w: *Widget) f32 {
    const v = app.it.evalWords(&.{ .{ .str = "::ztk::priv::lensLine" }, .{ .str = w.path } }) catch return 0;
    const t = app.it.str(v) catch return 0;
    return std.fmt.parseFloat(f32, std.mem.trim(u8, t, " ")) catch 0;
}

/// The size of the lens: at least `width` by `height`, and the line at
/// `zoom` times with a margin.
pub fn size(s: *const State) [2]f32 {
    const h = @max(height, s.line_h * zoom + 2 * margin);
    return .{ @max(width, h * 2.5), h };
}

/// The point of the toplevel at the center of the lens: the finger, or
/// with a handle in the drag, the middle of the line of its end.
fn center(s: *const State, w: *const Widget) [2]f32 {
    if (s.drag) |which| if (s.ends) |e| {
        const i = @as(usize, which) * 3;
        if (e[i + 2] > 0) {
            const o = origin(w);
            return .{ s.x, @as(f32, @floatFromInt(o[1])) + e[i + 1] + e[i + 2] / 2 };
        }
    };
    return .{ s.x, s.y };
}

/// The frame of the lens in the toplevel, in logical pixels: x, y, w, h.
pub fn frame(s: *const State, top_w: f32, top_h: f32) [4]f32 {
    const sz = size(s);
    const width_ = sz[0];
    const height_ = sz[1];
    var fx = s.x - width_ / 2;
    fx = std.math.clamp(fx, 4, @max(top_w - width_ - 4, 4));
    var fy = s.y - lift - height_;
    // Near the top the lens shows below the finger.
    if (fy < 4) fy = @min(s.y + lift, @max(top_h - height_ - 4, 4));
    return .{ fx, fy, width_, height_ };
}

/// Paints the lens over the widgets of `top`.
pub fn paintLayer(app: *App, top: *Widget, b: *scene.Builder) !void {
    const s = &app.lens;
    try paintHandles(app, top, b);
    if (s.top != top) return;
    const w = s.widget orelse return;
    if (!w.alive() or !w.mapped) return;
    const fr = frame(s, @floatFromInt(top.geom.w), @floatFromInt(top.geom.h));
    const r: @import("base/geom.zig").Rect = .{ .x = num.pxRound(fr[0]), .y = num.pxRound(fr[1]), .w = num.pxRound(fr[2]), .h = num.pxRound(fr[3]) };
    // The fill has the background of the widget, and the content is
    // clipped inside the curve of the corners: the clip is a rectangle,
    // and its corners then stay under the border, which paints last.
    const rr: [4]f32 = .{ radius, radius, radius, radius };
    try b.box(r, .{ .fill = w.style.background, .radii = rr });
    const inset: i32 = @intFromFloat(@ceil(radius * (1 - std.math.sqrt1_2)));
    const scale = b.scale;
    {
        b.pushClip(.{ .x = r.x + inset, .y = r.y + inset, .w = r.w - 2 * inset, .h = r.h - 2 * inset });
        defer b.popClip();
        b.scale = scale * zoom;
        defer b.scale = scale;
        try paintContent(app, s, w, fr, b);
    }
    var line = w.style.color;
    line.a = 160;
    try b.box(r, .{ .border = .{ 1, 1, 1, 1 }, .border_color = line, .radii = rr });
}

/// The widget at `zoom` times the scale: the point of the finger goes to
/// the center of the frame `fr`. A logical point p of the toplevel paints
/// at (p + off) * scale * zoom, which must be (c + (p - finger) * zoom) *
/// scale; paintNode adds the place of the widget in its parent. The
/// offsets of the builder are whole logical pixels of the lens.
fn paintContent(app: *App, s: *const State, w: *Widget, fr: [4]f32, b: *scene.Builder) !void {
    const o = origin(w);
    const cx = fr[0] + fr[2] / 2;
    const cy = fr[1] + fr[3] / 2;
    const at = center(s, w);
    const dx = num.pxRound(cx / zoom - at[0]) + (o[0] - w.geom.x);
    const dy = num.pxRound(cy / zoom - at[1]) + (o[1] - w.geom.y);
    b.pushOffset(dx, dy);
    defer b.popOffset();
    try app.paintNode(w, b);
}
