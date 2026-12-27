//! The scale class: a value between `-from` and `-to` that a slider on a
//! track shows. The value rounds to `-resolution` and shows with the
//! count of digits that `-digits` or the resolution gives. A press on the
//! slider starts a drag; a press on the track moves the value by one
//! resolution step toward the pointer; button 2 and Control with button 1
//! set the value at the pointer or at an end. The arrow keys move by one
//! step, Control with an arrow by `-bigincrement`, and Home and End go to
//! the ends. `-variable` links the value to a global variable, and
//! `-command` runs with the new value after a change by the user, and at
//! idle after `set`, as in Tk. The
//! modern theme draws a thin track (part `::trough`), the filled part
//! (`::fill`), a round slider (`::slider`), the value (`::value`), and
//! the ticks. A move of the slider by a press or a key eases from the
//! shown position.
//!
//! `ttk::scale` (in `ttk/range.zig`) uses this code with the flag `ttk`
//! of its class. Its value has no resolution and shows as a Tcl double.
//! Its option `-value` holds the value, and `get` gives the text of it.
//! `set` runs `-command`, and `-variable` does not create the variable.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const kinds = @import("../kinds.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const varlink = @import("../varlink.zig");
const style_mod = @import("../style.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const state_words = [_][]const u8{ "active", "disabled", "normal" };
const orient_words = [_][]const u8{ "horizontal", "vertical" };

/// The options of `wish` 8.6.16 for `scale`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-activebackground", .db_name = "activeBackground", .db_class = "Foreground", .type = .color, .default = "#ececec" },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bigincrement", .db_name = "bigIncrement", .db_class = "BigIncrement", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0", .from_style = true, .style_prop = .border_width, .classic = "1" },
    .{ .name = "-command", .db_name = "command", .db_class = "Command", .type = .script, .allow_empty = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-digits", .db_name = "digits", .db_class = "Digits", .type = .int, .default = "0" },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkDefaultFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-from", .db_name = "from", .db_class = "From", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "1" },
    .{ .name = "-label", .db_name = "label", .db_class = "Label", .type = .string, .allow_empty = true },
    .{ .name = "-length", .db_name = "length", .db_class = "Length", .type = .pixels, .default = "100", .now9 = "75p" },
    .{ .name = "-orient", .db_name = "orient", .db_class = "Orient", .type = .word, .default = "vertical", .words = &orient_words },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat", .from_style = true },
    .{ .name = "-repeatdelay", .db_name = "repeatDelay", .db_class = "RepeatDelay", .type = .int, .default = "300" },
    .{ .name = "-repeatinterval", .db_name = "repeatInterval", .db_class = "RepeatInterval", .type = .int, .default = "100" },
    .{ .name = "-resolution", .db_name = "resolution", .db_class = "Resolution", .type = .double, .default = "1", .default9 = "1.0" },
    .{ .name = "-showvalue", .db_name = "showValue", .db_class = "ShowValue", .type = .boolean, .default = "1" },
    .{ .name = "-sliderlength", .db_name = "sliderLength", .db_class = "SliderLength", .type = .pixels, .default = "30", .now9 = "22.5p" },
    .{ .name = "-sliderrelief", .db_name = "sliderRelief", .db_class = "SliderRelief", .type = .relief, .default = "raised" },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .state, .default = "normal", .words = &state_words },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-tickinterval", .db_name = "tickInterval", .db_class = "TickInterval", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-to", .db_name = "to", .db_class = "To", .type = .double, .default = "100", .default9 = "100.0" },
    .{ .name = "-troughcolor", .db_name = "troughColor", .db_class = "Background", .type = .color, .default = "#b3b3b3" },
    .{ .name = "-variable", .db_name = "variable", .db_class = "Variable", .type = .variable, .allow_empty = true },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .default = "15", .now9 = "11.25p" },
};

pub const trace_command = "::ztk::priv::scalevar";

pub const class: widget.Class = .{
    .command = "scale",
    .tk_class = "Scale",
    .role = "slider",
    .access = access,
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .teardown = teardown,
    .configured = configured,
    .created = created,
    .retrace = retrace,
    .trace_command = trace_command,
    .traced_var = tracedVar,
    .measure = measure,
    .paint = paintScale,
    .part_overflow = sliderOverflow,
    .subcommand = subcommand,
    .bad_option_list = "cget, configure, coords, get, identify, or set",
};

const Data = struct {
    value: f64 = 0,
    var_name: []u8 = &.{},
    /// The value at the press that started a drag, and the pointer offset from the slider center.
    dragging: bool = false,
    drag_off: i32 = 0,
    /// The motion of the slider: the shown value at the start, and the time.
    anim_from: f64 = 0,
    anim_start: i64 = 0,
    moving: bool = false,
    /// A `set` of a classic scale ran with a `-command`: it runs at idle.
    cmd_pending: bool = false,
    trough: paint.PartAnim = .{},
    slider: paint.PartAnim = .{},
};

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

/// The value for a screen reader (`a11y.rangeOf`).
pub fn valueOf(w: *const Widget) f64 {
    return data(w).value;
}

fn access(w: *Widget, _: std.mem.Allocator, d: *@import("../a11y.zig").Detail) anyerror!void {
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    d.now = data(w).value;
    d.min = @min(from, to);
    d.max = @max(from, to);
    d.vertical = !horizontal(w);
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
    varlink.remove(w, d.var_name, trace_command);
    w.app.gpa.free(d.var_name);
    d.var_name = &.{};
}

fn retrace(w: *Widget) void {
    const d = data(w);
    varlink.remove(w, d.var_name, trace_command);
    varlink.add(w, d.var_name, trace_command) catch {};
}

fn dbl(w: *const Widget, comptime name: []const u8) f64 {
    const v = options.get(w, name).value;
    return if (v == .double) v.double else 0;
}

fn int(w: *const Widget, comptime name: []const u8) i64 {
    const v = options.get(w, name).value;
    return if (v == .int) v.int else if (v == .pixels) v.pixels else 0;
}

fn horizontal(w: *const Widget) bool {
    const v = options.get(w, "-orient").value;
    return v == .word and v.word == 0;
}

/// Rounds a distance from -from to a whole count of steps of `res`: the
/// count under the quotient, and one more when the rest is half a step or
/// more. The rest of an inexact step decides a tie, as in wish: 0.75
/// with the step 0.1 gives 7 steps, and 3.7 with the step 0.2 gives 19.
fn count(x: f64, res: f64) f64 {
    var t = @floor(x / res);
    if (x - t * res >= res / 2) t += 1;
    return t * res;
}

/// Rounds a tick interval to the resolution, from the remainder of
/// fmod: half a step or more goes up (toward positive infinity). This
/// keeps 3.5 with the step 0.1, as wish does.
fn steps(x: f64, res: f64) f64 {
    const rem = @rem(x, res);
    const half = res / 2;
    if (x >= 0) return if (rem >= half) x + (res - rem) else x - rem;
    return if (-rem > half) x - (res + rem) else x - rem;
}

/// Rounds a value to the resolution and keeps it between -from and -to.
pub fn round(w: *const Widget, v: f64) f64 {
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    var x = v;
    const res = dbl(w, "-resolution");
    if (!w.class.ttk) {
        // A distance from -from, also with no resolution, as wish:
        // 0.185 from -0.75 is 0.18500000000000005.
        x = from + if (res > 0) count(x - from, res) else x - from;
    } else if (res > 0) {
        // Round to a multiple of the resolution, half away from zero.
        const q = x / res;
        x = (if (q < 0) @ceil(q - 0.5) else @floor(q + 0.5)) * res;
    }
    const lo = @min(from, to);
    const hi = @max(from, to);
    // A sum with +0 turns -0 into 0, as the value of wish.
    return std.math.clamp(x, lo, hi) + 0.0;
}

/// The count of digits after the point.
fn decimals(w: *const Widget) usize {
    const digits = int(w, "-digits");
    // More than 17 digits, the precision of a double, counts as no
    // -digits, as in Tk.
    if (digits > 0 and digits <= 17) {
        // The significant digits of the larger end.
        const m = @max(@abs(dbl(w, "-from")), @abs(dbl(w, "-to")));
        const lead: i64 = if (m > 0) @as(i64, @intFromFloat(@floor(std.math.log10(m)))) + 1 else 1;
        return @intCast(std.math.clamp(digits - lead, 0, 20));
    }
    // With no -digits, the first digit of the resolution, or with no
    // resolution, the first digit of the change of one pixel along
    // -length, and at least the first digit of the larger end, as wish
    // shows them.
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    const res = dbl(w, "-resolution");
    const step = if (res > 0) res else @abs(to - from) / @as(f64, @floatFromInt(@max(int(w, "-length"), 1)));
    return @max(firstDigit(step), firstDigit(@max(@abs(from), @abs(to))));
}

/// With a -digits of 1 to 17 and ends under 1, the digits after the
/// point of the exponent form when it is shorter than the fixed form, as
/// Tk shows a value such as 6e-05; else null. Large ends keep the fixed
/// form, as 50000000 in Tk.
fn expDigits(w: *const Widget) ?usize {
    const digits = int(w, "-digits");
    if (digits <= 0 or digits > 17) return null;
    const m = @max(@abs(dbl(w, "-from")), @abs(dbl(w, "-to")));
    if (!(m > 0) or !std.math.isFinite(m)) return null;
    const most: i64 = @intFromFloat(@floor(std.math.log10(m)));
    if (most >= 0) return null;
    const least = most - digits + 1;
    const after: i64 = @max(-least, 0);
    const fixed_len = 1 + (if (after > 0) after + 1 else 0);
    const exp_len = digits + @as(i64, if (digits > 1) 1 else 0) + 4;
    return if (exp_len < fixed_len) @intCast(digits - 1) else null;
}

/// Writes `v` as `%.*e` of C: `p` digits after the point and an exponent
/// of at least two digits, such as 6e-05.
fn exponent(buf: []u8, v: f64, p: usize) ?[]const u8 {
    if (!std.math.isFinite(v)) return null;
    var e: i32 = if (v == 0) 0 else @intFromFloat(@floor(std.math.log10(@abs(v))));
    var mb: [64]u8 = undefined;
    var mant = fixed(&mb, v / std.math.pow(f64, 10, @floatFromInt(e)), p) orelse return null;
    // A mantissa that rounds up to 10 moves the exponent.
    const digits_start: usize = if (mant[0] == '-') 1 else 0;
    if (mant.len > digits_start + 1 and std.ascii.isDigit(mant[digits_start + 1])) {
        e += 1;
        mant = fixed(&mb, v / std.math.pow(f64, 10, @floatFromInt(e)), p) orelse return null;
    }
    const sign: u8 = if (e < 0) '-' else '+';
    return std.fmt.bufPrint(buf, "{s}e{c}{d:0>2}", .{ mant, sign, @abs(e) }) catch null;
}

/// The place of the first digit of a value after the point, or 0 for a
/// value of 1 or more.
fn firstDigit(v: f64) usize {
    if (!(v > 0) or !std.math.isFinite(v)) return 0;
    return @intFromFloat(std.math.clamp(-@floor(std.math.log10(v)), 0, 20));
}

/// The value as text, with the digits of the scale.
fn format(w: *const Widget, a: std.mem.Allocator, v: f64) ![]const u8 {
    if (w.class.ttk) return options.formatDouble(a, v);
    var buf: [64]u8 = undefined;
    if (expDigits(w)) |p| if (exponent(&buf, v, p)) |t| return a.dupe(u8, t);
    const n = decimals(w);
    const t = fixed(&buf, v, n) orelse std.fmt.bufPrint(&buf, "{d:.[1]}", .{ v, n }) catch return a.dupe(u8, "0");
    return a.dupe(u8, t);
}

/// Writes a value with `n` digits after the point, rounded from its
/// exact binary value, a tie to the even digit, as `%.*f` of C does:
/// 2.5 gives 2. A double is m * 2^e, so m * 10^n fits in 128 bits for
/// n <= 20, and the bits under the point decide the rounding. Gives
/// null for a value that this cannot write.
pub fn fixed(buf: []u8, v: f64, n: usize) ?[]const u8 {
    if (!std.math.isFinite(v) or @abs(v) >= 0x1p63 or n > 20) return null;
    const bits: u64 = @bitCast(v);
    const exp: i32 = @intCast((bits >> 52) & 0x7ff);
    const frac = bits & ((@as(u64, 1) << 52) - 1);
    const m: u128 = if (exp == 0) frac else frac | (@as(u64, 1) << 52);
    const e: i32 = (if (exp == 0) 1 else exp) - 1075;
    const scaled = m * std.math.pow(u128, 10, n);
    var q: u128 = undefined;
    if (e >= 0) {
        q = scaled << @intCast(e);
    } else if (-e >= 128) {
        q = 0;
    } else {
        const s: u7 = @intCast(-e);
        q = scaled >> s;
        const r = scaled & ((@as(u128, 1) << s) - 1);
        const half = @as(u128, 1) << (s - 1);
        if (r > half or (r == half and q & 1 == 1)) q += 1;
    }
    var digits: [48]u8 = undefined;
    var dt = std.fmt.bufPrint(&digits, "{d}", .{q}) catch return null;
    var pad: [48]u8 = undefined;
    if (dt.len <= n) {
        const z = n + 1 - dt.len;
        @memset(pad[0..z], '0');
        @memcpy(pad[z..][0..dt.len], dt);
        dt = pad[0 .. z + dt.len];
    }
    const neg = bits >> 63 == 1;
    const int_part = dt[0 .. dt.len - n];
    return if (n == 0)
        std.fmt.bufPrint(buf, "{s}{s}", .{ if (neg) "-" else "", int_part }) catch null
    else
        std.fmt.bufPrint(buf, "{s}{s}.{s}", .{ if (neg) "-" else "", int_part, dt[dt.len - n ..] }) catch null;
}

/// Sets the value. With `user`, the -command runs. The variable gets the value.
fn setValue(w: *Widget, v_in: f64, user: bool, animate: bool) ztcl.Error!void {
    const d = data(w);
    const v = round(w, v_in);
    if (v == d.value) return;
    const app = w.app;
    if (animate and !anim.reduced(app)) {
        d.anim_from = shownValue(w);
        d.anim_start = app.platform.nowUs();
        d.moving = true;
    } else d.moving = false;
    d.value = v;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    const text = try format(w, app.it.alloc(), v);
    if (w.class.ttk) try options.store(w, options.index(w, "-value"), text, .{ .double = v });
    if (d.var_name.len > 0) {
        try writeVar(w, d.var_name, text);
        if (!w.alive()) return;
    }
    const cmd = options.get(w, "-command");
    if (!cmd.set or cmd.text.len == 0) return;
    if (user) {
        app.callbackWith(options.scriptOf(cmd), text);
    } else if (!w.class.ttk and !d.cmd_pending) {
        // A `set` of a classic scale runs -command at idle with the value
        // then, once for the sets before it, as in Tk.
        d.cmd_pending = true;
        var path: std.ArrayList(u8) = .empty;
        try ztcl.value.appendElement(app.it.alloc(), &path, w.path, false);
        const script = try std.fmt.allocPrint(app.it.alloc(), "::ztk::priv::scale invoke {s}", .{path.items});
        _ = app.loop.addIdle(script) catch {};
    }
}

/// Runs the -command of a `set` at idle: `::ztk::priv::scale invoke PATH`.
fn invokePending(w: *Widget) ztcl.Error!void {
    const d = data(w);
    if (!d.cmd_pending) return;
    d.cmd_pending = false;
    const cmd = options.get(w, "-command");
    if (!cmd.set or cmd.text.len == 0) return;
    const app = w.app;
    const text = try format(w, app.it.alloc(), d.value);
    app.callbackWith(options.scriptOf(cmd), text);
}

const move_us: i64 = 160_000;

/// The value that the slider shows now: the value, or a point of its move.
fn shownValue(w: *Widget) f64 {
    const d = data(w);
    if (!d.moving) return d.value;
    const since = w.app.platform.nowUs() - d.anim_start;
    if (since >= move_us) {
        d.moving = false;
        return d.value;
    }
    if (w.app.part_end) return d.value;
    w.app.anim_more = true;
    const p = easing.Timing.ease_out.eval(@as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(move_us)));
    w.app.notePartMove(d.anim_start, .{ .duration_ms = @intCast(@divTrunc(move_us, 1000)), .timing = easing.Timing.ease_out }, p);
    return d.anim_from + (d.value - d.anim_from) * p;
}

/// Writes the value to the -variable. The error of a write trace goes
/// away, as in `wish` for `scale` and for `ttk::scale` (ztk#2501).
fn writeVar(w: *Widget, name: []const u8, value: []const u8) ztcl.Error!void {
    const v = try numberOf(w, try w.app.it.alloc().dupe(u8, value));
    varlink.writeValue(w, name, v) catch |e| if (e != error.TclError) return e;
}

/// The value of a ttk scale as a number, as Tk gives it (ztk#2515). The
/// text of a classic scale has the digits of -resolution and stays text.
fn numberOf(w: *Widget, value: []const u8) ztcl.Error!Value {
    if (!w.class.ttk) return .{ .str = value };
    return try kinds.doubleOf(w.app.it, value) orelse kinds.intOf(value) orelse .{ .str = value };
}

fn linkVariable(w: *Widget, name: []const u8) ztcl.Error!void {
    const d = data(w);
    try varlink.rename(w, &d.var_name, name, trace_command);
    if (!w.alive() or d.var_name.len == 0) return;
    if (varlink.read(w, d.var_name)) |t| {
        if (std.fmt.parseFloat(f64, std.mem.trim(u8, t, " "))) |v| {
            d.value = round(w, v);
            if (w.class.ttk) try options.store(w, options.index(w, "-value"), try options.formatDouble(w.app.it.alloc(), v), .{ .double = v });
            return;
        } else |_| {}
    }
    if (w.class.ttk) return;
    try writeVar(w, d.var_name, try format(w, w.app.it.alloc(), d.value));
}

fn goneResult(w: *Widget) ztcl.Error!void {
    if (w.class.ttk) return w.app.it.fail("{s}", .{""});
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const d = data(w);
    // ttkScale.c, ScalePostConfigure: a trace may destroy the widget (WidgetDestroyed).
    // A ttk configure then fails with an empty result.
    for (changed) |i| {
        if (!w.alive()) return goneResult(w);
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-variable")) {
            try linkVariable(w, w.opts[i].text);
        } else if (std.mem.eql(u8, name, "-state")) {
            w.state.disabled = w.opts[i].value == .word and w.opts[i].value.word == 1;
        } else if (std.mem.eql(u8, name, "-value")) {
            const v = w.opts[i].value;
            d.value = round(w, if (v == .double) v.double else 0);
            d.moving = false;
            if (d.var_name.len > 0) try writeVar(w, d.var_name, w.opts[i].text);
        }
    }
    if (!w.alive()) return goneResult(w);
    if (!w.class.ttk) try roundEnds(w);
    d.value = round(w, d.value);
}

/// Puts -to at a whole count of steps of -resolution from -from, and
/// -tickinterval at a whole count of steps with the sign of the
/// direction, as wish does at each configure. A resolution of 0 keeps
/// the size of both.
fn roundEnds(w: *Widget) !void {
    const res = dbl(w, "-resolution");
    const from = dbl(w, "-from");
    const to = from + if (res > 0) count(dbl(w, "-to") - from, res) else dbl(w, "-to") - from;
    try setDouble(w, "-to", to);
    // The interval takes the sign of the direction from -from to -to.
    const t0 = dbl(w, "-tickinterval");
    const tick = @abs(if (res > 0) steps(t0, res) else t0);
    try setDouble(w, "-tickinterval", if (to < from) -tick else tick);
}

fn setDouble(w: *Widget, comptime name: []const u8, v: f64) !void {
    const slot = @constCast(options.get(w, name));
    // The bits, so that -0.0 replaces 0.0.
    if (slot.value == .double and @as(u64, @bitCast(slot.value.double)) == @as(u64, @bitCast(v))) return;
    const gpa = w.app.gpa;
    const text = if (v == 0 and std.math.signbit(v)) try gpa.dupe(u8, "-0.0") else try options.formatDouble(gpa, v);
    if (slot.set) gpa.free(slot.text);
    slot.* = .{ .set = true, .text = text, .value = .{ .double = v }, .src = slot.src };
}

fn created(w: *Widget) ztcl.Error!void {
    data(w).value = round(w, data(w).value);
}

// ---- Geometry ----

const Geo = struct {
    /// The pixel range of Tk before the clamp: the actual size less the
    /// slider and the insets, below 0 for a widget that was never mapped
    /// (1 by 1, as `winfo width` gives).
    raw: i32 = 0,
    /// The track: the line from the first end to the last end, in widget coordinates.
    x0: i32,
    y0: i32,
    len: i32,
    /// The size of the slider.
    knob: i32,
    /// The classic look of Tk: the length of the slider along the track,
    /// the -width of the trough across it, the -borderwidth, and the
    /// start of the trough across the track. The label, the value, and
    /// the ticks start at `label_at`, `value_at`, and `tick_at` across
    /// the track: their y in a horizontal scale, and their x in a
    /// vertical one (the right edge of the value and of the ticks).
    classic: bool = false,
    slider: i32 = 0,
    across: i32 = 0,
    bd: i32 = 0,
    trough: i32 = 0,
    label_at: i32 = 0,
    value_at: i32 = 0,
    tick_at: i32 = 0,
    /// The far edge of the widget across the track, before the inset.
    end: i32 = 0,
    /// The rectangle of the value text, the label, and the ticks.
    value_h: i32,
    label_h: i32,
    tick_h: i32,
};

fn knobSize(w: *const Widget) i32 {
    return num.pxRound(@as(f64, w.style.font.size) * 1.4);
}

fn lineH(w: *Widget) i32 {
    return paint.lineHeight(w.app, w.style.font);
}

/// A pixel option of the widget, or `def` when no script and no option
/// database set it.
fn setPx(w: *const Widget, name: []const u8, def: i32) i32 {
    const sl = options.maybe(w, name) orelse return def;
    if (!sl.set or sl.value != .pixels) return def;
    return @max(sl.value.pixels, 0);
}

/// The highlight thickness: that of the script, else the default of the
/// widget, which is 2 on Windows and 1 on X11.
fn highlight(w: *const Widget) i32 {
    for (w.class.specs, w.opts) |sp, slot| if (std.mem.eql(u8, sp.name, "-highlightthickness")) {
        if (slot.set and slot.value == .pixels) return @max(slot.value.pixels, 0);
        return @max(options.parsePixels(options.widgetDefault(@constCast(w), sp, w.app.it), 1) orelse 1, 0);
    };
    return 1;
}

/// The space between the parts of a classic scale (SPACING of Tk).
const spacing = 2;

/// The geometry of a scale in the classic look, from the manual page of
/// Tk: the inset is -highlightthickness and -borderwidth, the trough has
/// its own border of -borderwidth, and the center of the slider moves
/// from half a slider inside one end of the trough to half a slider
/// inside the other. A horizontal scale has from the top the label, the
/// value, the trough, and the ticks. A vertical one has from the left
/// the ticks, the value, the trough, and the label.
fn classicGeo(w: *Widget) Geo {
    const hl = highlight(w);
    const bd = setPx(w, "-borderwidth", 1);
    const inset = hl + bd;
    const sl: i32 = @intCast(std.math.clamp(int(w, "-sliderlength"), 0, 1 << 20));
    const width: i32 = @intCast(std.math.clamp(int(w, "-width"), 0, 1 << 20));
    const show = options.get(w, "-showvalue").value;
    const has_value = !(show == .boolean and !show.boolean);
    const has_label = (options.get(w, "-label").text.len > 0 and options.get(w, "-label").set);
    const has_ticks = dbl(w, "-tickinterval") != 0;
    const lh = lineH(w);
    var g: Geo = .{ .x0 = 0, .y0 = 0, .len = 1, .knob = width, .value_h = if (has_value) lh else 0, .label_h = if (has_label) lh else 0, .tick_h = if (has_ticks) lh else 0, .classic = true, .slider = sl, .across = width, .bd = bd };
    if (horizontal(w)) {
        var y = inset;
        g.label_at = y + spacing;
        if (has_label) y += lh + spacing;
        g.value_at = y + spacing;
        if (has_value) y += lh + 2 * spacing;
        g.trough = y;
        y += width + 2 * bd;
        g.tick_at = y + spacing;
        if (has_ticks) y += lh + 2 * spacing;
        g.end = y;
        g.x0 = inset + bd + @divTrunc(sl, 2);
        g.y0 = g.trough + bd + @divTrunc(width, 2);
        g.raw = w.geom.w - sl - 2 * inset - 2 * bd;
        g.len = @max(g.raw, 0);
        return g;
    }
    const vw = valueWidth(w);
    var x = inset;
    g.tick_at = x + spacing + vw;
    if (has_ticks) x = g.tick_at + spacing;
    g.value_at = x + spacing + vw;
    if (has_value) x = g.value_at + spacing;
    g.trough = x;
    x += width + 2 * bd;
    const asc = paint.fontMetrics(w.app, w.style.font).ascent;
    g.label_at = x + @divTrunc(asc, 2);
    if (has_label) x = g.label_at + @divTrunc(asc, 2) + paint.textSize(w.app, options.get(w, "-label").text, w.style.font).w;
    g.end = x;
    g.x0 = g.trough + bd + @divTrunc(width, 2);
    g.y0 = inset + bd + @divTrunc(sl, 2);
    g.raw = w.geom.h - sl - 2 * inset - 2 * bd;
    g.len = @max(g.raw, 0);
    return g;
}

fn geo(w: *Widget) Geo {
    if (w.app.classic_look and !w.class.ttk) return classicGeo(w);
    const ins = paint.insets(&w.style);
    const k = knobSize(w);
    const show = options.get(w, "-showvalue").value;
    const has_value = !(show == .boolean and !show.boolean);
    const has_label = (options.get(w, "-label").text.len > 0 and options.get(w, "-label").set);
    const has_ticks = dbl(w, "-tickinterval") != 0;
    const lh = lineH(w);
    const value_h: i32 = if (has_value) lh else 0;
    const label_h: i32 = if (has_label) lh else 0;
    const tick_h: i32 = if (has_ticks) lh else 0;
    if (horizontal(w)) {
        return .{ .x0 = ins.left + @divTrunc(k, 2), .y0 = ins.top + label_h + value_h + @divTrunc(k, 2), .len = @max(w.geom.w - ins.horizontal() - k, 1), .knob = k, .value_h = value_h, .label_h = label_h, .tick_h = tick_h };
    }
    const vw = valueWidth(w);
    return .{ .x0 = ins.left + (if (has_value) vw + 6 else 0) + @divTrunc(k, 2), .y0 = ins.top + label_h + @divTrunc(k, 2), .len = @max(w.geom.h - ins.vertical() - label_h - k, 1), .knob = k, .value_h = value_h, .label_h = label_h, .tick_h = tick_h };
}

fn valueWidth(w: *Widget) i32 {
    const a = w.app.it.alloc();
    const t1 = format(w, a, dbl(w, "-from")) catch "0";
    const t2 = format(w, a, dbl(w, "-to")) catch "0";
    return @max(paint.textSize(w.app, t1, w.style.font).w, paint.textSize(w.app, t2, w.style.font).w);
}

/// The position of a value along the track, from 0 to `len`.
fn posOf(w: *Widget, g: Geo, v: f64) i32 {
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    if (to == from) return 0;
    const f = std.math.clamp((v - from) / (to - from), 0, 1);
    return @intFromFloat(@floor(f * @as(f64, @floatFromInt(g.len)) + 0.5));
}

/// The position of a value as `coords` of Tk gives it (tkScale.c,
/// TkScaleValueToPixel): the share of the raw range, clamped first at 0
/// and then at the range, so a range below 0 gives the range.
fn tkPos(w: *Widget, g: Geo, v: f64) i32 {
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    var y: i32 = if (to == from) 0 else @intFromFloat(@round((v - from) * @as(f64, @floatFromInt(g.raw)) / (to - from)));
    if (y < 0) y = 0 else if (y > g.raw) y = g.raw;
    return y;
}

/// The value at a point of the widget.
fn valueAt(w: *Widget, g: Geo, x: i32, y: i32) f64 {
    const p: f64 = @floatFromInt(if (horizontal(w)) x - g.x0 else y - g.y0);
    if (g.len <= 0) return dbl(w, "-from");
    const f = std.math.clamp(p / @as(f64, @floatFromInt(g.len)), 0, 1);
    const from = dbl(w, "-from");
    return from + (dbl(w, "-to") - from) * f;
}

fn measure(w: *Widget) geom.Size {
    w.app.ensureStyle(w);
    const g = geo(w);
    const ins = paint.insets(&w.style);
    const length = int(w, "-length");
    if (g.classic) {
        const inset = highlight(w) + g.bd;
        const l: i32 = @intCast(std.math.clamp(length, 0, 1 << 24));
        if (horizontal(w)) return .{ .w = l + 2 * inset, .h = g.end + inset };
        return .{ .w = g.end + inset, .h = l + 2 * inset };
    }
    // The `-length` of a ttk scale is its whole length, as in Tk; the
    // classic scale adds its border to the length of its trough.
    const along: i32 = if (w.class.ttk) 0 else (if (horizontal(w)) ins.horizontal() else ins.vertical());
    if (horizontal(w)) return .{ .w = num.add(@intCast(length), along), .h = num.add(g.knob + g.value_h + g.label_h + g.tick_h, ins.vertical()) };
    const vw = valueWidth(w);
    const label_w: i32 = if (options.get(w, "-label").set) paint.textSize(w.app, options.get(w, "-label").text, w.style.font).w else 0;
    return .{ .w = num.add(@max((if (g.value_h > 0) vw + 6 else 0) + g.knob + (if (g.tick_h > 0) vw + 6 else 0), label_w), ins.horizontal()), .h = num.add(@intCast(length), along + g.label_h) };
}

/// How far the shadow of the slider, such as the halo of a pressed slider,
/// can reach out of the box of the scale: its reach from the slider, for
/// the computed style (from the cache of the part, which `partTarget`
/// refreshes when it is stale) and for both ends of a move. The slider
/// can touch the edge of the box, so the space around it does not count.
fn sliderOverflow(w: *Widget) i32 {
    const d = data(w);
    var n = paint.overflow(&paint.partTarget(w, "slider", &d.slider));
    if (d.slider.valid) n = @max(n, @max(paint.overflow(&d.slider.from), paint.overflow(&d.slider.to)));
    return n;
}

fn paintScale(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const g = geo(w);
    const d = data(w);
    const hz = horizontal(w);
    var trough = paint.partStyle(w, "trough", &d.trough).style;
    var slider = paint.partStyle(w, "slider", &d.slider).style;
    var fill = app.styles.compute(w, "fill", &w.style, app.env);
    var value_st = app.styles.compute(w, "value", &w.style, app.env);
    // The opacity of the widget, as of `Scale:disabled`, fades each part.
    inline for (.{ &trough, &slider, &fill, &value_st }) |p| p.opacity *= st.opacity;
    // The thickness of the trough of a progressbar (ttk/range.zig,
    // `thickness`), so a slider and a progressbar match (Q263).
    const th: i32 = @max(num.pxRound(@as(f64, w.style.font.size) * 0.45), 4);
    const pos = posOf(w, g, shownValue(w));
    if (g.classic) return paintClassic(w, b, g, pos, &trough, &slider, &value_st);
    const at_fill = b.scene.quads.items.len;
    var at_slider = at_fill;
    // The trough spans the full travel of the slider, edge to edge, so
    // it starts at the content edge as a progressbar does (Q263). The
    // center of the slider moves half a slider inside each end, and the
    // fill runs from the start of the trough to that center.
    const half = @divTrunc(g.knob, 2);
    if (hz) {
        try paint.styledBox(b, .{ .x = g.x0 - half, .y = g.y0 - @divTrunc(th, 2), .w = g.len + g.knob, .h = th }, &trough);
        at_slider = b.scene.quads.items.len;
        try paint.styledBox(b, .{ .x = g.x0 - half, .y = g.y0 - @divTrunc(th, 2), .w = pos + half, .h = th }, &fill);
    } else {
        try paint.styledBox(b, .{ .x = g.x0 - @divTrunc(th, 2), .y = g.y0 - half, .w = th, .h = g.len + g.knob }, &trough);
        at_slider = b.scene.quads.items.len;
        try paint.styledBox(b, .{ .x = g.x0 - @divTrunc(th, 2), .y = g.y0 - half, .w = th, .h = pos + half }, &fill);
    }
    // A drag: the render thread stretches the fill and moves the slider with the
    // pointer, so the slider follows it while the UI thread is busy.
    const drag = d.dragging and !d.moving;
    const origin: f32 = @floatFromInt((if (hz) b.off.x + g.x0 else b.off.y + g.y0) + pos + d.drag_off);
    const lo: f32 = @floatFromInt(-pos);
    const hi: f32 = @floatFromInt(g.len - pos);
    if (drag) try app.addDrag(b, at_slider, if (hz) 0 else 1, true, origin, lo, hi);
    const at_knob = b.scene.quads.items.len;
    if (hz) {
        try paint.styledBox(b, .{ .x = g.x0 + pos - @divTrunc(g.knob, 2), .y = g.y0 - @divTrunc(g.knob, 2), .w = g.knob, .h = g.knob }, &slider);
    } else {
        try paint.styledBox(b, .{ .x = g.x0 - @divTrunc(g.knob, 2), .y = g.y0 + pos - @divTrunc(g.knob, 2), .w = g.knob, .h = g.knob }, &slider);
    }
    if (drag) try app.addDrag(b, at_knob, if (hz) 0 else 1, false, origin, lo, hi);
    const a = app.it.alloc();
    const ins = paint.insets(st);
    const lbl = options.get(w, "-label");
    if (lbl.set and lbl.text.len > 0) try paint.label(w, b, .{ .x = ins.left, .y = ins.top, .w = w.geom.w - ins.horizontal(), .h = g.label_h }, lbl.text, st, .w, .left);
    if (g.value_h > 0) {
        const t = try format(w, a, d.value);
        const tw = paint.textSize(app, t, value_st.font).w;
        if (hz) {
            const x = std.math.clamp(g.x0 + pos - @divTrunc(tw, 2), 0, @max(w.geom.w - tw, 0));
            try paint.label(w, b, .{ .x = x, .y = ins.top + g.label_h, .w = tw, .h = g.value_h }, t, &value_st, .center, .center);
        } else {
            try paint.label(w, b, .{ .x = ins.left, .y = g.y0 + pos - @divTrunc(g.value_h, 2), .w = valueWidth(w), .h = g.value_h }, t, &value_st, .e, .right);
        }
    }
    const tick = dbl(w, "-tickinterval");
    if (tick != 0) {
        const from = dbl(w, "-from");
        const to = dbl(w, "-to");
        const step = if ((to - from) * tick < 0) -tick else tick;
        var v = from;
        var n: u32 = 0;
        while (n < 200 and ((step > 0 and v <= to + 1e-9) or (step < 0 and v >= to - 1e-9))) : (n += 1) {
            const t = try format(w, a, v);
            const p = posOf(w, g, v);
            const tw = paint.textSize(app, t, value_st.font).w;
            if (hz) {
                const x = std.math.clamp(g.x0 + p - @divTrunc(tw, 2), 0, @max(w.geom.w - tw, 0));
                try paint.label(w, b, .{ .x = x, .y = g.y0 + @divTrunc(g.knob, 2) + 2, .w = tw, .h = g.tick_h }, t, &value_st, .center, .center);
            } else {
                try paint.label(w, b, .{ .x = g.x0 + @divTrunc(g.knob, 2) + 6, .y = g.y0 + p - @divTrunc(g.tick_h, 2), .w = tw, .h = g.tick_h }, t, &value_st, .w, .left);
            }
            v += step;
        }
    }
}

/// Paints a scale of the classic look at the places of `classicGeo`.
fn paintClassic(w: *Widget, b: *scene.Builder, g: Geo, pos: i32, trough: *const style_mod.Style, slider: *const style_mod.Style, value_st: *const style_mod.Style) anyerror!void {
    const app = w.app;
    const d = data(w);
    const hz = horizontal(w);
    const inset = highlight(w) + g.bd;
    const t2 = g.across + 2 * g.bd;
    if (hz) {
        try paint.styledBox(b, .{ .x = inset, .y = g.trough, .w = w.geom.w - 2 * inset, .h = t2 }, trough);
        try paint.styledBox(b, .{ .x = g.x0 + pos - @divTrunc(g.slider, 2), .y = g.trough + g.bd, .w = g.slider, .h = g.across }, slider);
    } else {
        try paint.styledBox(b, .{ .x = g.trough, .y = inset, .w = t2, .h = w.geom.h - 2 * inset }, trough);
        try paint.styledBox(b, .{ .x = g.trough + g.bd, .y = g.y0 + pos - @divTrunc(g.slider, 2), .w = g.across, .h = g.slider }, slider);
    }
    const a = app.it.alloc();
    const lbl = options.get(w, "-label");
    if (lbl.set and lbl.text.len > 0) {
        const tw = paint.textSize(app, lbl.text, w.style.font).w;
        if (hz) {
            try paint.label(w, b, .{ .x = inset + spacing, .y = g.label_at, .w = tw, .h = g.label_h }, lbl.text, &w.style, .w, .left);
        } else {
            try paint.label(w, b, .{ .x = g.label_at, .y = inset + spacing, .w = tw, .h = g.label_h }, lbl.text, &w.style, .w, .left);
        }
    }
    if (g.value_h > 0) {
        const t = try format(w, a, d.value);
        const tw = paint.textSize(app, t, value_st.font).w;
        if (hz) {
            const x = std.math.clamp(g.x0 + pos - @divTrunc(tw, 2), inset, @max(w.geom.w - inset - tw, inset));
            try paint.label(w, b, .{ .x = x, .y = g.value_at, .w = tw, .h = g.value_h }, t, value_st, .center, .center);
        } else {
            try paint.label(w, b, .{ .x = g.value_at - tw, .y = g.y0 + pos - @divTrunc(g.value_h, 2), .w = tw, .h = g.value_h }, t, value_st, .e, .right);
        }
    }
    const tick = dbl(w, "-tickinterval");
    if (tick == 0) return;
    const from = dbl(w, "-from");
    const to = dbl(w, "-to");
    const step = if ((to - from) * tick < 0) -tick else tick;
    var v = from;
    var n: u32 = 0;
    while (n < 200 and ((step > 0 and v <= to + 1e-9) or (step < 0 and v >= to - 1e-9))) : (n += 1) {
        const t = try format(w, a, v);
        const p = posOf(w, g, v);
        const tw = paint.textSize(app, t, value_st.font).w;
        if (hz) {
            const x = std.math.clamp(g.x0 + p - @divTrunc(tw, 2), inset, @max(w.geom.w - inset - tw, inset));
            try paint.label(w, b, .{ .x = x, .y = g.tick_at, .w = tw, .h = g.tick_h }, t, value_st, .center, .center);
        } else {
            try paint.label(w, b, .{ .x = g.tick_at - tw, .y = g.y0 + p - @divTrunc(g.tick_h, 2), .w = tw, .h = g.tick_h }, t, value_st, .e, .right);
        }
        v += step;
    }
}

// ---- Commands ----

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = data(w);
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len != 2 and argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} get ?x y?\"", .{w.path});
        if (argv.len == 4) {
            const x = try it.int(argv[2]);
            const y = try it.int(argv[3]);
            return try numberOf(w, try format(w, a, round(w, valueAt(w, geo(w), @intCast(std.math.clamp(x, -1 << 24, 1 << 24)), @intCast(std.math.clamp(y, -1 << 24, 1 << 24))))));
        }
        if (w.class.ttk) return try options.valueOf(w, it, options.index(w, "-value"));
        return .{ .str = try format(w, a, d.value) };
    }
    if (std.mem.eql(u8, sub, "set")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set value\"", .{w.path});
        const t = try it.str(argv[2]);
        const v = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        if (w.state.disabled) return Value.empty;
        // ttkScale.c, ScaleSetCommand: ttk always writes the variable, also
        // for an equal value. A trace may destroy the widget (WidgetDestroyed).
        // The call then fails, and the result stays empty.
        if (w.class.ttk and round(w, v) == data(w).value and data(w).var_name.len > 0) {
            const text = try format(w, it.alloc(), data(w).value);
            try writeVar(w, data(w).var_name, text);
        }
        try setValue(w, v, w.class.ttk, false);
        if (w.class.ttk and !w.alive()) return it.fail("{s}", .{""});
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "coords")) {
        if (argv.len != 2 and argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} coords ?value?\"", .{w.path});
        const v = if (argv.len == 3) blk: {
            const t = try it.str(argv[2]);
            break :blk std.fmt.parseFloat(f64, t) catch return it.failCode("TCL VALUE NUMBER", "expected floating-point number but got \"{s}\"", .{t});
        } else d.value;
        const g = geo(w);
        const p = if (g.classic) tkPos(w, g, round(w, v)) else posOf(w, g, round(w, v));
        return .{ .str = if (horizontal(w)) try std.fmt.allocPrint(a, "{d} {d}", .{ g.x0 + p, g.y0 }) else try std.fmt.allocPrint(a, "{d} {d}", .{ g.x0, g.y0 + p }) };
    }
    if (std.mem.eql(u8, sub, "identify")) {
        if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify x y\"", .{w.path});
        const x: i32 = @intCast(std.math.clamp(try it.int(argv[2]), -1 << 24, 1 << 24));
        const y: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24));
        return .{ .str = identify(w, x, y) };
    }
    return null;
}

fn identify(w: *Widget, x: i32, y: i32) []const u8 {
    if (x < 0 or y < 0 or x >= w.geom.w or y >= w.geom.h) return "";
    const g = geo(w);
    const p = posOf(w, g, data(w).value);
    if (g.classic) {
        const inset = highlight(w) + g.bd;
        const a = if (horizontal(w)) x else y;
        const c = if (horizontal(w)) y else x;
        const dim = if (horizontal(w)) w.geom.w else w.geom.h;
        if (c < g.trough or c >= g.trough + 2 * g.bd + g.across or a < inset or a >= dim - inset) return "";
        const first = (if (horizontal(w)) g.x0 else g.y0) + p - @divTrunc(g.slider, 2);
        if (a < first) return "trough1";
        if (a < first + g.slider) return "slider";
        return "trough2";
    }
    const along = if (horizontal(w)) x - g.x0 else y - g.y0;
    const across = if (horizontal(w)) y - g.y0 else x - g.x0;
    if (@abs(across) > @divTrunc(g.knob, 2)) return "";
    if (@abs(along - p) <= @divTrunc(g.knob, 2)) return "slider";
    if (w.class.ttk) return "trough";
    return if (along < p) "trough1" else "trough2";
}

const Action = enum { press, motion, release, jump, set, step, big, home, end, invoke };

/// `::ztk::priv::scale action path ?x y? ?dir?`
fn cmdScale(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::scale action window ?x y?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action", .{});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (!isScale(w)) return Value.empty;
    if (act == .invoke) {
        try invokePending(w);
        return Value.empty;
    }
    if (w.state.disabled) return Value.empty;
    const d = data(w);
    const g = geo(w);
    const res = blk: {
        const r = dbl(w, "-resolution");
        break :blk if (r > 0) r else @abs(dbl(w, "-to") - dbl(w, "-from")) / 100;
    };
    const sign: f64 = if (dbl(w, "-to") >= dbl(w, "-from")) 1 else -1;
    switch (act) {
        .press, .motion, .jump, .set => {
            if (argv.len < 5) return Value.empty;
            const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24));
            const y: i32 = @intCast(std.math.clamp(try it.int(argv[4]), -1 << 24, 1 << 24));
            switch (act) {
                .press => {
                    // A press keeps the focus where it is, as in Tk (ztk#2442).
                    const part = identify(w, x, y);
                    if (part.len > 0 and (app.dispatch.gesture.mode == .direct or app.dispatch.gesture.mode == .hold)) {
                        // A finger: the slider jumps to it and follows it, as on a phone.
                        // A press of the track by a mouse moves one step, as in Tk.
                        d.dragging = true;
                        d.drag_off = 0;
                        w.state.pressed = true;
                        try setValue(w, valueAt(w, g, x, y), true, false);
                    } else if (std.mem.eql(u8, part, "slider")) {
                        d.dragging = true;
                        const p = posOf(w, g, d.value);
                        d.drag_off = (if (horizontal(w)) x - g.x0 else y - g.y0) - p;
                        w.state.pressed = true;
                    } else if (part.len > 0) {
                        const along = if (horizontal(w)) x - g.x0 else y - g.y0;
                        const dir: f64 = if (along < posOf(w, g, d.value)) -1 else 1;
                        try setValue(w, d.value + dir * res * sign, true, true);
                    }
                },
                .motion => if (d.dragging) {
                    const ax = if (horizontal(w)) x - d.drag_off else x;
                    const ay = if (horizontal(w)) y else y - d.drag_off;
                    // A drag follows the pointer in the next frame, with no ease.
                    try setValue(w, valueAt(w, g, ax, ay), true, false);
                },
                .jump => {
                    const part = identify(w, x, y);
                    if (part.len > 0 and !std.mem.eql(u8, part, "slider")) {
                        const along = if (horizontal(w)) x - g.x0 else y - g.y0;
                        try setValue(w, if (along < posOf(w, g, d.value)) dbl(w, "-from") else dbl(w, "-to"), true, true);
                    }
                },
                .set => try setValue(w, valueAt(w, g, x, y), true, true),
                else => unreachable,
            }
        },
        .release => {
            d.dragging = false;
            w.state.pressed = false;
            w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
        },
        .step, .big => {
            if (argv.len < 4) return Value.empty;
            const dir: f64 = if (std.mem.eql(u8, try it.str(argv[3]), "-1")) -1 else 1;
            var inc = res;
            if (act == .big) {
                const bi = dbl(w, "-bigincrement");
                inc = if (bi > 0) bi else @abs(dbl(w, "-to") - dbl(w, "-from")) / 10;
            }
            try setValue(w, d.value + dir * inc * sign, true, true);
        },
        .home => try setValue(w, dbl(w, "-from"), true, true),
        .end => try setValue(w, dbl(w, "-to"), true, true),
        .invoke => {},
    }
    return Value.empty;
}

/// `::ztk::priv::scalevar path`: the variable of a scale changed.
fn cmdScalevar(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return Value.empty;
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    if (!isScale(w)) return Value.empty;
    const d = data(w);
    // An unset of the variable of a classic scale: the scale sets it
    // again to its value, and traces it again, as Tk does. Tcl dropped
    // the trace with the variable.
    if (varlink.isUnset(it, argv)) {
        if (w.class.ttk or d.var_name.len == 0) return Value.empty;
        try writeVar(w, d.var_name, try format(w, it.alloc(), d.value));
        if (w.alive() and d.var_name.len > 0) varlink.revive(w, d.var_name, trace_command);
        return Value.empty;
    }
    const t = varlink.read(w, d.var_name) orelse return Value.empty;
    const v = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch {
        if (w.class.ttk) return Value.empty;
        // The classic scale refuses the text and puts the old value back.
        if (format(w, it.alloc(), d.value)) |old| varlink.write(w, d.var_name, old) catch {} else |_| {}
        return it.fail("{s}", .{if (it.tcl9()) "cannot assign a non-numeric value to a scale variable" else "can't assign non-numeric value to scale variable"});
    };
    if (w.class.ttk) try options.store(w, options.index(w, "-value"), try options.formatDouble(it.alloc(), v), .{ .double = v });
    const r = round(w, v);
    if (r != d.value) {
        d.value = r;
        d.moving = false;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    }
    return Value.empty;
}

/// True for a `scale` and a `ttk::scale`.
fn isScale(w: *const Widget) bool {
    return w.class.paint == paintScale;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("scale", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::scale`.
    try it.register("tk::scale", widget.classCommand(&class));
    try app.classes.put(app.gpa, "scale", &class);
    try it.register("ztk::priv::scale", cmdScale);
    try it.register("ztk::priv::scalevar", cmdScalevar);
    _ = try it.eval(
        \\bind Scale <Button-1> {::ztk::priv::scale press %W %x %y}
        \\bind Scale <B1-Motion> {::ztk::priv::scale motion %W %x %y}
        \\bind Scale <ButtonRelease-1> {::ztk::priv::scale release %W}
        \\bind Scale <Control-Button-1> {::ztk::priv::scale jump %W %x %y}
        \\bind Scale <Button-2> {::ztk::priv::scale set %W %x %y}
        \\bind Scale <<PrevChar>> {::ztk::priv::scale step %W -1}
        \\bind Scale <<PrevLine>> {::ztk::priv::scale step %W -1}
        \\bind Scale <<NextChar>> {::ztk::priv::scale step %W 1}
        \\bind Scale <<NextLine>> {::ztk::priv::scale step %W 1}
        \\bind Scale <<PrevWord>> {::ztk::priv::scale big %W -1}
        \\bind Scale <<PrevPara>> {::ztk::priv::scale big %W -1}
        \\bind Scale <<NextWord>> {::ztk::priv::scale big %W 1}
        \\bind Scale <<NextPara>> {::ztk::priv::scale big %W 1}
        \\bind Scale <<LineStart>> {::ztk::priv::scale home %W}
        \\bind Scale <<LineEnd>> {::ztk::priv::scale end %W}
    );
}
