//! The `ttk` widgets for a value in a range: `ttk::scale`,
//! `ttk::scrollbar`, and `ttk::spinbox` on the code of their classic
//! classes, and `ttk::progressbar`.
//!
//! A progress bar draws a track (part `::trough`) and a bar (part
//! `::bar`). In the determinate mode the bar fills `-value / -maximum` of
//! the track, and a change of the value eases from the shown length. In
//! the indeterminate mode a short bar moves along the track. While
//! `start` runs, the bar moves back and forth as a frame animation with
//! no end, so the render thread moves it and the UI thread paints no
//! frame for it. Without `start`, the place of the bar follows the value.
//! `start` and `stop` are the procedures of `ttk::progressbar` of Tk: a
//! timer of `after` runs `step` at each interval.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const style_mod = @import("../style.zig");
const varlink = @import("../varlink.zig");
const ttk = @import("widgets.zig");
const scale = @import("../widgets/scale.zig");
const path = @import("../path.zig");
const scrollbar = @import("../widgets/scrollbar.zig");
const spinbox = @import("../widgets/spinbox.zig");
const entry = @import("../widgets/entry.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const s = ttk.s;

const orient_words = [_][]const u8{ "horizontal", "vertical" };
const mode_words = [_][]const u8{ "determinate", "indeterminate" };

fn orient(comptime def: []const u8) Spec {
    return .{ .name = "-orient", .db_name = "orient", .db_class = "Orient", .type = .word, .default = def, .words = &orient_words };
}

fn hidden(comptime name: []const u8, comptime ty: options.Type, comptime def: []const u8) Spec {
    return .{ .name = name, .type = ty, .default = def, .hidden = true };
}

// ---- ttk::scale ----

const scale_specs = options.withHidden(&([_]Spec{
    s("-command", "command", "Command", .script, ""),
    s("-variable", "variable", "Variable", .variable, ""),
    orient("horizontal"),
    .{ .name = "-from", .db_name = "from", .db_class = "From", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-to", .db_name = "to", .db_class = "To", .type = .double, .default = "1.0" },
    .{ .name = "-value", .db_name = "value", .db_class = "Value", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-length", .db_name = "length", .db_class = "Length", .type = .pixels, .default = "100", .now9 = "75p" },
    s("-state", "state", "State", .string, "normal"),
    ttk.takefocus,
} ++ ttk.tail ++ [_]Spec{
    // A `ttk::scale` has no resolution and shows no value text.
    hidden("-resolution", .double, "0"),
    hidden("-showvalue", .boolean, "0"),
}), &scale.specs);

const scale_subs = [_][]const u8{ "configure", "cget", "state", "instate", "identify", "set", "get", "coords" };
pub const scale_class = ttk.derive(scale.class, "ttk::scale", "TScale", scale_specs, &scale_subs, "");

// ---- ttk::scrollbar ----

const scrollbar_specs = options.withHidden(&([_]Spec{
    s("-command", "command", "Command", .script, ""),
    orient("vertical"),
    ttk.takefocus_none,
} ++ ttk.tail), &scrollbar.specs);

const scrollbar_subs = [_][]const u8{ "configure", "cget", "delta", "fraction", "get", "identify", "instate", "set", "state" };
pub const scrollbar_class = ttk.derive(scrollbar.class, "ttk::scrollbar", "TScrollbar", scrollbar_specs, &scrollbar_subs, "");

// ---- ttk::spinbox ----

fn spinPick(comptime name: []const u8) Spec {
    return ttk.pickFrom(&spinbox.specs, name);
}

/// A number option of ttk::spinbox, whose default Tk 9.1 gives as a
/// double.
fn spinDouble(comptime name: []const u8, comptime d9: []const u8) Spec {
    var sp = spinPick(name);
    sp.default9 = d9;
    return sp;
}

const spinbox_specs = options.withHidden(&([_]Spec{
    spinPick("-values"), spinDouble("-from", "0.0"), spinDouble("-to", "0.0"), spinDouble("-increment", "1.0"),
    spinPick("-format"), spinPick("-command"),       spinPick("-wrap"),
} ++ ttk.entry_common ++ entry.ttk_addition_specs), &spinbox.specs);

const spinbox_subs = [_][]const u8{ "bbox", "cget", "configure", "delete", "get", "icursor", "identify", "index", "insert", "instate", "selection", "state", "set", "validate", "xview" };
pub const spinbox_class = blk: {
    var c = ttk.ordered9(ttk.derive(spinbox.class, "ttk::spinbox", "TSpinbox", spinbox_specs, &spinbox_subs, ""), &.{ "-values", "-from", "-to", "-increment", "-format", "-command", "-wrap", "-exportselection", "-font", "-invalidcommand", "-justify", "-locale", "-placeholder", "-show", "-state", "-textvariable", "-validate", "-validatecommand", "-width", "-xscrollcommand", "-background", "-foreground", "-placeholderforeground", "-takefocus", "-cursor", "-style", "-class" });
    c.idle_wheel = idleWheel;
    break :blk c;
};

/// The class binding of the wheel: it keeps the value in the modern look.
const wheel_script = "::ztk::priv::spin %W wheel %D";

fn idleWheel(w: *Widget, script: []const u8) bool {
    return w.app.tk_look == null and std.mem.eql(u8, script, wheel_script);
}

// ---- ttk::progressbar ----

const progress_specs = [_]Spec{
    // The text of a horizontal bar of Tk 9.1 (TIP 442): only in Tcl 9.
    .{ .name = "-anchor", .db_name = "anchor", .db_class = "Anchor", .type = .anchor, .default = "", .allow_empty = true, .tk9 = true },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "", .allow_empty = true, .tk9 = true },
    .{ .name = "-foreground", .db_name = "textColor", .db_class = "TextColor", .type = .color, .default = "", .allow_empty = true, .tk9 = true },
    .{ .name = "-justify", .db_name = "justify", .db_class = "Justify", .type = .justify, .default = "", .allow_empty = true, .tk9 = true },
    .{ .name = "-text", .db_name = "text", .db_class = "Text", .type = .string, .default = "", .tk9 = true },
    .{ .name = "-wraplength", .db_name = "wrapLength", .db_class = "WrapLength", .type = .pixels, .default = "", .allow_empty = true, .tk9 = true },
    orient("horizontal"),
    .{ .name = "-length", .db_name = "length", .db_class = "Length", .type = .pixels, .default = "100", .default9 = "75p" },
    .{ .name = "-mode", .db_name = "mode", .db_class = "ProgressMode", .type = .word, .default = "determinate", .words = &mode_words },
    .{ .name = "-maximum", .db_name = "maximum", .db_class = "Maximum", .type = .double, .default = "100", .default9 = "100.0" },
    s("-variable", "variable", "Variable", .variable, ""),
    .{ .name = "-value", .db_name = "value", .db_class = "Value", .type = .double, .default = "0.0" },
    .{ .name = "-phase", .db_name = "phase", .db_class = "Phase", .type = .int, .default = "0" },
    ttk.takefocus_none,
} ++ ttk.tail;

const progress_trace = "::ztk::priv::progressvar";

const progress_base: widget.Class = .{
    .command = "",
    .tk_class = "",
    .role = "progress bar",
    .access = access,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .retrace = retrace,
    .trace_command = progress_trace,
    .traced_var = tracedVar,
    .configured = configured,
    .measure = measure,
    .paint = paintProgress,
    .subcommand = subcommand,
};

const progress_subs = [_][]const u8{ "configure", "cget", "identify", "instate", "start", "state", "step", "stop" };
pub const progress_class = ttk.ordered9(ttk.derive(progress_base, "ttk::progressbar", "TProgressbar", &progress_specs, &progress_subs, ""), &.{ "-anchor", "-font", "-foreground", "-justify", "-length", "-maximum", "-mode", "-orient", "-phase", "-text", "-value", "-variable", "-wraplength", "-takefocus", "-cursor", "-style", "-class" });

const Data = struct {
    var_name: []u8 = &.{},
    /// The ease of the determinate bar: the shown value at the start, the
    /// value that it goes to, and the time.
    anim_from: f64 = 0,
    anim_to: f64 = 0,
    anim_start: i64 = 0,
    moving: bool = false,
    /// The timing of the ease: the transition of `min-width` of the part
    /// `bar`, or `move` when the style has none.
    move: style_mod.TransSpec = default_move,
    /// True while `start` runs, and the time when it started.
    running: bool = false,
    /// The bar is disabled because its variable does not exist.
    unset_disabled: bool = false,
    run_start: i64 = 0,
    trough: paint.PartAnim = .{},
    bar: paint.PartAnim = .{},
};

/// The time of one move of the indeterminate bar from one end to the other.
const sweep_us: i64 = 1_200_000;
/// The ease of the determinate bar to a new value, when the style of the
/// part `bar` has no transition of `min-width`: AppKit has its own
/// (`transition: min-width 500ms ease-in-out` in aqua-macos.css).
const default_move: style_mod.TransSpec = .{ .duration_ms = 200, .timing = easing.Timing.ease_out };

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn tracedVar(w: *const Widget) []const u8 {
    return data(w).var_name;
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn deinit(w: *Widget) void {
    const d = data(w);
    w.app.gpa.free(d.var_name);
    w.app.gpa.destroy(d);
    w.data = null;
}

fn teardown(w: *Widget) void {
    const d = data(w);
    varlink.remove(w, d.var_name, progress_trace);
    w.app.gpa.free(d.var_name);
    d.var_name = &.{};
}

fn retrace(w: *Widget) void {
    const d = data(w);
    varlink.remove(w, d.var_name, progress_trace);
    varlink.add(w, d.var_name, progress_trace) catch {};
}

fn dbl(w: *const Widget, comptime name: []const u8) f64 {
    const v = options.get(w, name).value;
    return if (v == .double) v.double else 0;
}

fn horizontal(w: *const Widget) bool {
    const v = options.get(w, "-orient").value;
    return v == .word and v.word == 0;
}

fn indeterminate(w: *const Widget) bool {
    const v = options.get(w, "-mode").value;
    return v == .word and v.word == 1;
}

/// An indeterminate bar has no value.
fn access(w: *Widget, _: std.mem.Allocator, d: *@import("../a11y.zig").Detail) anyerror!void {
    d.vertical = !horizontal(w);
    if (indeterminate(w)) return;
    d.min = 0;
    d.max = dbl(w, "-maximum");
    d.now = std.math.clamp(dbl(w, "-value"), 0, @max(d.max.?, 0));
}

/// Starts the ease of the bar to its value, from the value that it shows
/// now. A bar that is not on the screen takes its value at once.
fn startMove(w: *Widget) void {
    const d = data(w);
    const from = if (d.moving) shownValue(w) else d.anim_to;
    const to = dbl(w, "-value");
    const same = to == d.anim_to;
    d.anim_to = to;
    if (indeterminate(w) and d.running) return;
    if (!w.mapped or indeterminate(w) or anim.reduced(w.app)) {
        d.moving = false;
    } else if (!same) {
        d.anim_from = from;
        d.anim_start = w.app.platform.nowUs();
        d.moving = true;
        const bar = w.app.styles.compute(w, "bar", &w.style, w.app.env);
        const t = bar.transition.props[@backingInt(style_mod.AnimProp.min_size)];
        d.move = if (t.active() and t.timing != .spring) t else default_move;
    }
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// Sets the value from a number, and writes the variable.
fn setValue(w: *Widget, v: f64) ztcl.Error!void {
    const text = try options.formatDouble(w.app.it.alloc(), v);
    try options.store(w, options.index(w, "-value"), text, .{ .double = v });
    startMove(w);
    const d = data(w);
    if (d.var_name.len > 0) try varlink.writeValue(w, d.var_name, try options.valueOf(w, w.app.it, options.index(w, "-value")));
}

/// Reads the linked variable. A number becomes the value, and other text
/// sets the state `invalid`.
fn readVariable(w: *Widget) ztcl.Error!void {
    const d = data(w);
    // A variable that does not exist disables the bar until it exists
    // again (progressbar.test 1.6).
    const t = varlink.read(w, d.var_name) orelse {
        if (!w.state.disabled) {
            w.state.disabled = true;
            d.unset_disabled = true;
            w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
        }
        return;
    };
    if (d.unset_disabled) {
        w.state.disabled = false;
        d.unset_disabled = false;
        w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    }
    const v = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch {
        w.state.invalid = true;
        w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
        return;
    };
    w.state.invalid = false;
    try options.store(w, options.index(w, "-value"), t, .{ .double = v });
    startMove(w);
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const d = data(w);
    for (changed) |i| {
        if (!w.alive()) return;
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-variable")) {
            try varlink.rename(w, &d.var_name, w.opts[i].text, progress_trace);
            if (w.alive() and d.var_name.len > 0) try readVariable(w);
        } else if (std.mem.eql(u8, name, "-value")) {
            startMove(w);
            if (d.var_name.len > 0) try varlink.writeValue(w, d.var_name, try options.valueOf(w, w.app.it, i));
        }
    }
}

/// The value that the bar shows now: the value, or a point of its ease.
pub fn shownValue(w: *Widget) f64 {
    const d = data(w);
    if (!d.moving) return dbl(w, "-value");
    const v = d.anim_to;
    const since = w.app.platform.nowUs() - d.anim_start;
    const move_us = d.move.totalUs();
    if (since >= move_us) {
        d.moving = false;
        return v;
    }
    if (w.app.part_end) return v;
    w.app.anim_more = true;
    const p = d.move.progress(since);
    w.app.notePartMove(d.anim_start + @as(i64, d.move.delay_ms) * 1000, .{ .duration_ms = d.move.duration_ms, .timing = d.move.timing }, p);
    return d.anim_from + (v - d.anim_from) * p;
}

/// The thickness of the track and the bar.
fn thickness(w: *const Widget) i32 {
    return @max(num.pxRound(@as(f64, w.style.font.size) * 0.45), 4);
}

fn measure(w: *Widget) geom.Size {
    w.app.ensureStyle(w);
    const ins = paint.insets(&w.style);
    const v = options.get(w, "-length").value;
    const length: i32 = if (v == .pixels) @max(v.pixels, 0) else 100;
    switch (kindOf(w)) {
        // `-length` is the diameter of a ring and a spinner.
        .ring, .spinner => return .{ .w = length, .h = length },
        .line => {
            const th = styleThickness(w) orelse 2;
            if (horizontal(w)) return .{ .w = length, .h = num.add(th, ins.vertical()) };
            return .{ .w = num.add(th, ins.horizontal()), .h = length };
        },
        .bar, .segments => {},
    }
    // An image element of the bar of Tk 9.1 (`ttk::style element create
    // Horizontal.Progressbar.pbar image IMG`) sets the height: the image,
    // or the line of the text, in the border of the trough (2 pixels).
    if (w.app.it.tcl9() and horizontal(w)) if (@import("style.zig").elementImageSize(w.app, "Horizontal.Progressbar.pbar")) |img| {
        var h = img.h;
        if (barText(w, &w.style)) |t| {
            defer if (t.owned) w.app.gpa.free(t.text);
            h = @max(h, paint.lineHeight(w.app, w.style.font));
        }
        return .{ .w = num.add(length, 2), .h = num.add(h, 2) };
    };
    var th = thickness(w);
    // A horizontal bar of Tk 9.1 is as high as its text too: the text
    // element is beside the bar in the trough (ttkProgress.c).
    if (horizontal(w)) if (barText(w, &w.style)) |t| {
        defer if (t.owned) w.app.gpa.free(t.text);
        th = @max(th, paint.textSize(w.app, t.text, w.style.font).h);
    };
    // `-length` is the whole length of the widget, its border included,
    // as in Tk.
    if (horizontal(w)) return .{ .w = length, .h = num.add(th, ins.vertical()) };
    return .{ .w = num.add(th, ins.horizontal()), .h = length };
}

/// The rectangle of the track in the widget.
fn track(w: *Widget, st: *const @import("../style.zig").Style) geom.Rect {
    const r = paint.contentRect(w, st);
    const th = @min(thickness(w), if (horizontal(w)) r.h else r.w);
    if (horizontal(w)) return .{ .x = r.x, .y = r.y + @divTrunc(r.h - th, 2), .w = r.w, .h = th };
    return .{ .x = r.x + @divTrunc(r.w - th, 2), .y = r.y, .w = th, .h = r.h };
}

/// The rectangle of the bar: `start` and `len` along the track, from the
/// left end, or from the bottom end of a vertical bar.
fn barRect(w: *const Widget, t: geom.Rect, start: i32, len: i32) geom.Rect {
    if (horizontal(w)) return .{ .x = t.x + start, .y = t.y, .w = len, .h = t.h };
    return .{ .x = t.x, .y = t.y + t.h - start - len, .w = t.w, .h = len };
}

/// The rectangle of a part of a progress bar: the track, or the track
/// thinned to the `height` (a horizontal bar) or `width` (a vertical bar)
/// of the part's style and centered across the track (ztk#1643).
fn thin(w: *const Widget, t: geom.Rect, part: *const style_mod.Style) geom.Rect {
    if (horizontal(w)) {
        const h = part.flex.height;
        if (h < 0 or h >= t.h) return t;
        return .{ .x = t.x, .y = t.y + @divTrunc(t.h - h, 2), .w = t.w, .h = h };
    }
    const v = part.flex.width;
    if (v < 0 or v >= t.w) return t;
    return .{ .x = t.x + @divTrunc(t.w - v, 2), .y = t.y, .w = v, .h = t.h };
}

/// The text of a horizontal bar with Tcl 9, wrapped at `-wraplength`, or
/// null for none.
fn barText(w: *const Widget, st: *const style_mod.Style) ?struct { text: []const u8, owned: bool } {
    if (!w.app.it.tcl9()) return null;
    const t = options.get(w, "-text").text;
    if (t.len == 0) return null;
    const limit: i32 = switch (options.get(w, "-wraplength").value) {
        .pixels => |px| px,
        else => 0,
    };
    if (limit <= 0) return .{ .text = t, .owned = false };
    const out = paint.wrapText(w.app, w.app.gpa, t, st.font, limit) catch return .{ .text = t, .owned = false };
    return .{ .text = out, .owned = true };
}

fn paintProgress(w: *Widget, b: *scene.Builder) anyerror!void {
    const st = anim.shown(w.app, w);
    const kind = kindOf(w);
    if (kind != .bar) return paintKind(w, b, st, kind);
    try paint.box(w, b, st);
    const t = track(w, st);
    try paintBar(w, b, t);
    if (!horizontal(w)) return;
    const shown = barText(w, st) orelse return;
    defer if (shown.owned) w.app.gpa.free(shown.text);
    // An empty -anchor or -justify takes the place of the text element of
    // Tk: the center, and the left.
    const an = options.get(w, "-anchor").value;
    const ju = options.get(w, "-justify").value;
    const anchor: options.Anchor = if (an == .anchor) an.anchor else .center;
    const justify: options.Justify = if (ju == .justify) ju.justify else .left;
    try paint.label(w, b, t, shown.text, st, anchor, justify);
}

/// The types of progress bar of ztk, from the `-style` (#2447). A style
/// with no type is the bar of Tk.
const Kind = enum { bar, ring, spinner, segments, line };

fn kindOf(w: *const Widget) Kind {
    var parts = std.mem.splitScalar(u8, options.get(w, "-style").text, '.');
    while (parts.next()) |p| {
        inline for (.{ .{ "Ring", Kind.ring }, .{ "Spinner", Kind.spinner }, .{ "Segments", Kind.segments }, .{ "Line", Kind.line } }) |k| {
            if (std.mem.eql(u8, p, k[0])) return k[1];
        }
    }
    return .bar;
}

/// The `-thickness` of the style of the widget, or null.
fn styleThickness(w: *Widget) ?i32 {
    const name = options.get(w, "-style").text;
    if (name.len == 0) return null;
    const t = (@import("style.zig").lookup(w.app, name, "-thickness", 0) catch return null) orelse return null;
    const n = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return null;
    if (n < 1) return null;
    return num.pxRound(n);
}

/// The place of the moving part of an indeterminate bar, from 0 to 1: from
/// the clock while `start` runs, or else from the value. `turn` gives a
/// place that goes round (a ring); else it goes to the end and back.
fn phase(w: *Widget, turn: bool) f64 {
    const d = data(w);
    const app = w.app;
    if (d.running and !anim.reduced(app)) {
        const now = if (app.anim_frame) |fr| fr.time_us else app.platform.nowUs();
        app.anim_more = true;
        const t = @as(f64, @floatFromInt(@mod(now - d.run_start, 2 * sweep_us))) / @as(f64, @floatFromInt(sweep_us));
        if (turn) return t / 2;
        return easing.Timing.ease_in_out.eval(@floatCast(if (t <= 1) t else 2 - t));
    }
    const max = dbl(w, "-maximum");
    const m = if (max > 0) max else 100;
    if (turn) return @mod(dbl(w, "-value"), m) / m;
    const q = @mod(dbl(w, "-value"), 2 * m) / m;
    return if (q <= 1) q else 2 - q;
}

/// Draws a ring, a spinner, the segments, or a line. The track has the
/// color of the part `trough`, and the lit part the color of `bar`.
fn paintKind(w: *Widget, b: *scene.Builder, st: *const style_mod.Style, kind: Kind) anyerror!void {
    const d = data(w);
    const gpa = w.app.gpa;
    const r = paint.contentRect(w, st);
    if (r.w <= 0 or r.h <= 0) return;
    const trough = paint.partStyle(w, "trough", &d.trough).style;
    const bar = paint.partStyle(w, "bar", &d.bar).style;
    const dim = if (trough.background.a > 0) trough.background else st.background;
    const lit = bar.background;
    const max = dbl(w, "-maximum");
    const f: f64 = if (max > 0) std.math.clamp(shownValue(w) / max, 0, 1) else 0;
    const ind = indeterminate(w);
    const fx: f32 = @floatFromInt(r.x);
    const fy: f32 = @floatFromInt(r.y);
    const fw: f32 = @floatFromInt(r.w);
    const fh: f32 = @floatFromInt(r.h);
    switch (kind) {
        .bar => unreachable,
        .ring => {
            const rad = @min(fw, fh) / 2;
            const wd: f32 = @floatFromInt(styleThickness(w) orelse @max(num.pxRound(rad / 5), 2));
            const cx = fx + fw / 2;
            const cy = fy + fh / 2;
            var sh: path.Shape = .{};
            defer sh.deinit(gpa);
            try sh.arc(gpa, cx, cy, rad, wd, 0, std.math.tau);
            try paint.fillShape(b, &sh, dim, 1);
            var on: path.Shape = .{};
            defer on.deinit(gpa);
            if (ind) {
                try on.arc(gpa, cx, cy, rad, wd, @floatCast(phase(w, true) * std.math.tau), std.math.tau / 4.0);
            } else try on.arc(gpa, cx, cy, rad, wd, 0, @floatCast(f * std.math.tau));
            try paint.fillShape(b, &on, lit, 1);
        },
        .spinner => {
            const ticks: f64 = 12;
            const rad = @min(fw, fh) / 2;
            const wd: f32 = @floatFromInt(styleThickness(w) orelse @max(num.pxRound(rad / 6), 2));
            const cx = fx + fw / 2;
            const cy = fy + fh / 2;
            const head: f64 = phase(w, true) * ticks;
            for (0..12) |i| {
                const fi: f64 = @floatFromInt(i);
                const a: f32 = @floatCast(fi / ticks * std.math.tau);
                var alpha: f32 = 0;
                if (ind) {
                    // The lit tick and a tail that fades over half the ticks.
                    const back = @mod(@floor(head) - fi, ticks);
                    if (back < ticks / 2) alpha = @floatCast(1 - back / (ticks / 2));
                } else if (fi < @round(f * ticks)) alpha = 1;
                const p0 = path.Pt{ .x = cx + rad * 0.5 * @sin(a), .y = cy - rad * 0.5 * @cos(a) };
                const p1 = path.Pt{ .x = cx + (rad - wd / 2) * @sin(a), .y = cy - (rad - wd / 2) * @cos(a) };
                // fillShape moves the points to device pixels: one shape
                // for each fill.
                for ([_]f32{ 1, alpha }, [_]geom.Color{ dim, lit }) |op, c| {
                    if (op <= 0) continue;
                    var sh: path.Shape = .{};
                    defer sh.deinit(gpa);
                    try sh.stroke(gpa, &.{ p0, p1 }, wd, true);
                    try paint.fillShape(b, &sh, c, op);
                }
            }
        },
        .segments => {
            const t = track(w, st);
            const along = if (horizontal(w)) t.w else t.h;
            const across = if (horizontal(w)) t.h else t.w;
            const gap = @max(@divTrunc(across, 4), 1);
            const cell = @max(@divTrunc(across * 3, 4), 2);
            const n: i32 = @max(@divTrunc(along + gap, cell + gap), 1);
            // The cells fill the track: the spare pixels go to the gaps.
            const spare = along - (n * cell + (n - 1) * gap);
            const lit_n: i32 = if (ind) -1 else num.pxRound(f * @as(f64, @floatFromInt(n)));
            const one: i32 = if (ind) @min(@as(i32, @intFromFloat(phase(w, false) * @as(f64, @floatFromInt(n)))), n - 1) else -1;
            var i: i32 = 0;
            while (i < n) : (i += 1) {
                const at = i * (cell + gap) + if (n > 1) @divTrunc(spare * i, n - 1) else 0;
                const cr = barRect(w, t, at, cell);
                const on = if (ind) i == one else i < lit_n;
                try b.box(cr, .{ .fill = if (on) lit else dim });
            }
        },
        .line => {
            const th = @min(styleThickness(w) orelse 2, if (horizontal(w)) r.h else r.w);
            const t: geom.Rect = if (horizontal(w)) .{ .x = r.x, .y = r.y, .w = r.w, .h = th } else .{ .x = r.x, .y = r.y, .w = th, .h = r.h };
            const along = if (horizontal(w)) t.w else t.h;
            try b.box(t, .{ .fill = dim });
            if (ind) {
                const len = @max(@divTrunc(along, 4), 1);
                const at = num.pxRound(phase(w, false) * @as(f64, @floatFromInt(along - len)));
                try b.box(barRect(w, t, at, len), .{ .fill = lit });
            } else {
                const len = num.pxRound(f * @as(f64, @floatFromInt(along)));
                if (len > 0) try b.box(barRect(w, t, 0, len), .{ .fill = lit });
            }
        },
    }
}

fn paintBar(w: *Widget, b: *scene.Builder, t: geom.Rect) anyerror!void {
    const app = w.app;
    const d = data(w);
    const along = if (horizontal(w)) t.w else t.h;
    if (along <= 0) return;
    const trough = paint.partStyle(w, "trough", &d.trough).style;
    const bar = paint.partStyle(w, "bar", &d.bar).style;
    try paint.styledBox(b, thin(w, t, &trough), &trough);
    const bt = thin(w, t, &bar);
    const max = dbl(w, "-maximum");
    if (!indeterminate(w)) {
        const f = if (max > 0) std.math.clamp(shownValue(w) / max, 0, 1) else 0;
        const len = num.pxRound(f * @as(f64, @floatFromInt(along)));
        if (len > 0) try paint.styledBox(b, barRect(w, bt, 0, len), &bar);
        return;
    }
    const blen = @min(@max(@divTrunc(along, 4), (if (horizontal(w)) t.h else t.w) * 2), along);
    const room: f64 = @floatFromInt(along - blen);
    if (!d.running or anim.reduced(app)) {
        // The place follows the value: the bar goes to the end and back in each `-maximum`.
        const m = if (max > 0) max else 100;
        const q = @mod(dbl(w, "-value"), 2 * m) / m;
        const f = if (q <= 1) q else 2 - q;
        try paint.styledBox(b, barRect(w, bt, num.pxRound(f * room), blen), &bar);
        return;
    }
    const loop_anim: scene.FrameAnim = .{ .first = 0, .count = 0, .from = 0, .start_us = d.run_start, .delay_us = 0, .len_us = sweep_us, .timing = easing.Timing.ease_in_out, .iterations = 0, .direction = .alternate };
    const now = if (app.anim_frame) |fr| fr.time_us else app.platform.nowUs();
    const p = loop_anim.sample(now).p orelse 0;
    const quads = &b.scene.quads;
    const at = quads.items.len;
    try paint.styledBox(b, barRect(w, bt, num.pxRound(p * room), blen), &bar);
    const fr = app.anim_frame orelse {
        app.anim_more = true;
        return;
    };
    const n = quads.items.len - at;
    try paint.styledBox(b, barRect(w, bt, 0, blen), &bar);
    try paint.styledBox(b, barRect(w, bt, num.pxRound(room), blen), &bar);
    if (quads.items.len - at != 3 * n or n == 0) {
        quads.shrinkRetainingCapacity(at + n);
        app.anim_more = true;
        return;
    }
    const mark = fr.anim_quads.items.len;
    try fr.anim_quads.appendSlice(b.gpa, quads.items[at + n .. at + 3 * n]);
    quads.shrinkRetainingCapacity(at + n);
    const off_at = fr.anim_offsets.items.len;
    try fr.anim_offsets.appendSlice(b.gpa, &.{ 0, 1 });
    var a = loop_anim;
    a.first = @intCast(at);
    a.count = @intCast(n);
    a.from = @intCast(mark);
    a.offsets = @intCast(off_at);
    try fr.anims.append(b.gpa, a);
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "step")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} step {s}\"", .{ w.path, if (it.tcl9()) "?amount?" else "?stepAmount?" });
        var amount: f64 = 1;
        if (argv.len == 3) {
            const t = try it.str(argv[2]);
            amount = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        }
        var v = dbl(w, "-value") + amount;
        const max = dbl(w, "-maximum");
        // Only the determinate mode wraps (progressbar.test 2.3).
        if (!indeterminate(w) and max > 0 and v >= max) v = @mod(v, max);
        try setValue(w, v);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "start") or std.mem.eql(u8, sub, "stop")) {
        var words: [4]Value = undefined;
        words[0] = .{ .str = if (sub[2] == 'a') "::ttk::progressbar::start" else "::ttk::progressbar::stop" };
        words[1] = .{ .str = w.path };
        const extra = argv[2..];
        if (extra.len > 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} ?interval?\"", .{ w.path, sub });
        for (extra, 0..) |e, k| words[2 + k] = e;
        return try it.callWords(words[0 .. 2 + extra.len]);
    }
    if (std.mem.eql(u8, sub, "identify")) {
        const x = try it.int(argv[2]);
        const y = try it.int(argv[3]);
        if (x < 0 or y < 0 or x >= w.geom.w or y >= w.geom.h) return Value.empty;
        return .{ .str = "pbar" };
    }
    return null;
}

/// `::ztk::priv::progress run path 0|1`: `start` and `stop` turn the
/// moving bar on and off.
fn cmdProgress(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len != 4) return it.wrongArgs("::ztk::priv::progress run window flag");
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (w.class != &progress_class) return Value.empty;
    const d = data(w);
    const on = try it.int(argv[3]) != 0;
    if (on == d.running) return Value.empty;
    d.running = on;
    d.run_start = app.platform.nowUs();
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    return Value.empty;
}

/// `::ztk::priv::progressvar path`: the variable of a progress bar changed.
fn cmdProgressvar(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return Value.empty;
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    if (w.class != &progress_class) return Value.empty;
    try readVariable(w);
    return Value.empty;
}

pub fn register(app: *App) !void {
    const it = app.it;
    const list = [_]*const widget.Class{ &scale_class, &scrollbar_class, &spinbox_class, &progress_class };
    inline for (list) |c| {
        try it.register(c.command, widget.classCommand(c));
        try app.classes.put(app.gpa, c.command, c);
    }
    try it.register("ztk::priv::progress", cmdProgress);
    try it.register("ztk::priv::progressvar", cmdProgressvar);
    try entry.bindClass(app, "TSpinbox");
    _ = try it.eval(
        \\foreach ttk_event [bind Scale] {bind TScale $ttk_event [bind Scale $ttk_event]}
        \\foreach ttk_event [bind Scrollbar] {bind TScrollbar $ttk_event [bind Scrollbar $ttk_event]}
        \\unset ttk_event
        \\bind TSpinbox <Key-Up> {event generate %W <<Increment>>}
        \\bind TSpinbox <Key-Down> {event generate %W <<Decrement>>}
        \\bind TSpinbox <<Increment>> {::ttk::spinbox::Spin %W +1}
        \\bind TSpinbox <<Decrement>> {::ttk::spinbox::Spin %W -1}
        \\namespace eval ::ttk::spinbox {}
        \\proc ::ttk::spinbox::Spin {w dir} {
        \\    ::ztk::priv::spin $w [expr {$dir > 0 ? "up" : "down"}]
        \\    if {[winfo exists $w]} {$w selection range 0 end}
        \\}
        \\namespace eval ::ttk::progressbar {variable Timers; array set Timers {}}
        \\proc ::ttk::progressbar::start {pb {steptime 50} {stepsize 1}} {
        \\    variable Timers
        \\    if {![info exists Timers($pb)]} {
        \\        Autoincrement $pb $steptime $stepsize
        \\        ::ztk::priv::progress run $pb 1
        \\    }
        \\}
        \\proc ::ttk::progressbar::stop {pb} {
        \\    variable Timers
        \\    if {[info exists Timers($pb)]} {
        \\        after cancel $Timers($pb)
        \\        unset Timers($pb)
        \\    }
        \\    ::ztk::priv::progress run $pb 0
        \\    $pb configure -value 0
        \\}
        \\proc ::ttk::progressbar::Autoincrement {pb steptime stepsize} {
        \\    variable Timers
        \\    if {![winfo exists $pb]} {
        \\        unset -nocomplain Timers($pb)
        \\        return
        \\    }
        \\    set Timers($pb) [after $steptime [list ::ttk::progressbar::Autoincrement $pb $steptime $stepsize]]
        \\    $pb step $stepsize
        \\}
    );
    _ = try it.eval("bind TSpinbox <MouseWheel> {" ++ wheel_script ++ "}");
    try it.register("ztk::priv::spin", cmdSpin);
}

/// The steps of a wheel event of `delta` on a `ttk::spinbox`: one for
/// each event at Tcl 8.6, and one for each 120 at 9.1, as in wish. The
/// parts of a step, of a touchpad or a fine wheel, add up to one.
fn wheelSteps(d: *entry.Data, delta: f64, tcl9: bool) i64 {
    if (@abs(delta) >= 120) {
        d.wheel = 0;
        const n: i64 = if (tcl9) @intFromFloat(@min(@ceil(@abs(delta) / 120), 100)) else 1;
        return if (delta < 0) -n else n;
    }
    if (d.wheel * delta < 0) d.wheel = 0;
    d.wheel += delta;
    if (@abs(d.wheel) < 120) return 0;
    const up = d.wheel > 0;
    d.wheel -= if (up) 120 else -120;
    return if (up) 1 else -1;
}

/// The wheel over a `ttk::spinbox` steps the value in a theme of Tk. The
/// modern look keeps the value, so a scroll of a form changes no field.
fn spinWheel(w: *Widget, it: *ztcl.Interp, delta: f64) ztcl.Error!void {
    if (w.app.tk_look == null or w.state.disabled or std.math.isNan(delta)) return;
    const n = wheelSteps(entry.dataOf(w), delta, it.tcl9());
    const p: Value = .{ .str = try it.alloc().dupe(u8, w.path) };
    for (0..@as(usize, @intCast(@abs(n)))) |_| {
        if (!w.alive()) return;
        // Tk 8.6 sends the virtual event, and 9.1 calls the proc.
        if (it.tcl9()) {
            _ = try it.callWords(&.{ .{ .str = "::ttk::spinbox::Spin" }, p, .{ .int = if (n > 0) 1 else -1 } });
        } else {
            _ = try it.callWords(&.{ .{ .str = "event" }, .{ .str = "generate" }, p, .{ .str = if (n > 0) "<<Increment>>" else "<<Decrement>>" } });
        }
    }
}

/// `::ztk::priv::spin path up|down`: steps a `ttk::spinbox`.
/// `::ztk::priv::spin path wheel DELTA`: a wheel event on it.
fn cmdSpin(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len != 3 and argv.len != 4) return it.wrongArgs("::ztk::priv::spin window up|down|wheel ?delta?");
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    if (w.class != &spinbox_class) return Value.empty;
    if (argv.len == 4) {
        try spinWheel(w, it, std.fmt.parseFloat(f64, try it.str(argv[3])) catch return Value.empty);
        return Value.empty;
    }
    try spinbox.invoke(w, if (std.mem.eql(u8, try it.str(argv[2]), "up")) .buttonup else .buttondown);
    return Value.empty;
}
