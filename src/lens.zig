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

/// The size of the lens in logical pixels.
pub const width: f32 = 120;
pub const height: f32 = 48;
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

    pub fn forget(s: *State, w: *const Widget) void {
        if (s.widget == w or s.top == w) s.* = .{};
    }
};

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
    app.lens = .{ .widget = w, .top = top, .x = x, .y = y };
    moveCursor(app, w, x, y);
    app.requestFrame();
}

/// Moves the lens and the insertion cursor with the finger.
pub fn move(app: *App, x: f32, y: f32) void {
    const w = app.lens.widget orelse return;
    app.lens.x = x;
    app.lens.y = y;
    moveCursor(app, w, x, y);
    app.requestFrame();
}

/// Hides the lens.
pub fn stop(app: *App) void {
    if (app.lens.widget == null) return;
    app.lens = .{};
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

/// The frame of the lens in the toplevel, in logical pixels: x, y, w, h.
pub fn frame(s: *const State, top_w: f32, top_h: f32) [4]f32 {
    var fx = s.x - width / 2;
    fx = std.math.clamp(fx, 4, @max(top_w - width - 4, 4));
    var fy = s.y - lift - height;
    // Near the top the lens shows below the finger.
    if (fy < 4) fy = @min(s.y + lift, @max(top_h - height - 4, 4));
    return .{ fx, fy, width, height };
}

/// Paints the lens over the widgets of `top`.
pub fn paintLayer(app: *App, top: *Widget, b: *scene.Builder) !void {
    const s = &app.lens;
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
    const dx = num.pxRound(cx / zoom - s.x) + (o[0] - w.geom.x);
    const dy = num.pxRound(cy / zoom - s.y) + (o[1] - w.geom.y);
    b.pushOffset(dx, dy);
    defer b.popOffset();
    try app.paintNode(w, b);
}
