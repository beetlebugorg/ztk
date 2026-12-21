//! `ttk::toggleswitch` of Tk 9.1, in each release of Tcl: a switch with
//! two states, on and off,
//! on the code of the checkbutton (`widgets/check.zig`), which draws the
//! track, the knob, and the text before the track.
//!
//! The switch state is the `selected` state. `switchstate` and `toggle`
//! set it and write `-onvalue` or `-offvalue` to `-variable`, and run
//! `-command` when the state changed. A write of the variable sets the
//! state with no `-command`, and an unset sets the state `invalid`.
//!
//! The `-style` follows `-size` and the text: `Toggleswitch` and the size
//! for a switch with no text, `ToggleswitchEx` and the size for one with a
//! `-text` or a `-width` other than 0, each after a prefix `name.` that
//! the style had. A `-style` of that form sets `-size`. When the same
//! configure (or the create, with the default `-size 2`) gives both,
//! `-size` wins.
//!
//! The internal value is the place of the knob along its travel, in
//! pixels from the left end. `get`, `set`, and `xcoord` give it as a value
//! of 0 to 20, as Tk does: `get min` is 0 and `get max` is 20.
//! `set` holds the knob there until the switch state changes; the class
//! bindings use it for a drag, and a release sets the state from the side
//! of the middle where the knob is.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const varlink = @import("../varlink.zig");
const check = @import("../widgets/check.zig");
const button = @import("../widgets/button.zig");
const ttk = @import("widgets.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const s = ttk.s;

const size_words = [_][]const u8{ "1", "2", "3" };

const specs = options.withHidden(&([_]Spec{
    s("-command", "command", "Command", .script, ""),
    s("-offvalue", "offValue", "OffValue", .string, "0"),
    s("-onvalue", "onValue", "OnValue", .string, "1"),
    .{ .name = "-size", .db_name = "size", .db_class = "Size", .type = .word, .default = "2", .words = &size_words },
    s("-variable", "variable", "Variable", .variable, ""),
    s("-text", "text", "Text", .string, ""),
    s("-textvariable", "textVariable", "Variable", .variable, ""),
    // The toggleswitch of Tk 9.1 gives the empty index as its default.
    .{ .name = "-underline", .db_name = "underline", .db_class = "Underline", .type = .int, .default = "-1", .default9 = "" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .string, .default = "0", .default9 = "" },
    ttk.takefocus,
} ++ ttk.tail ++ [_]Spec{
    .{ .name = "-anchor", .db_name = "anchor", .db_class = "Anchor", .type = .anchor, .default = "w", .hidden = true },
}), check.check_specs);

const subs = [_][]const u8{ "cget", "configure", "get", "identify", "instate", "set", "state", "switchstate", "toggle", "xcoord" };

const base: widget.Class = blk: {
    var c = check.check_class;
    c.configured = configured;
    c.created = created;
    c.subcommand = subcommand;
    c.option_class = switchClass;
    c.role = "switch";
    break :blk c;
};

pub const class = ttk.ordered9(ttk.derive(base, "ttk::toggleswitch", "Toggleswitch", specs, &subs, ""), &.{ "-command", "-offvalue", "-onvalue", "-size", "-text", "-textvariable", "-underline", "-variable", "-width", "-takefocus", "-cursor", "-style", "-class" });

fn switchClass(w: *const Widget) []const u8 {
    _ = w;
    return "switch";
}

fn optText(w: *const Widget, comptime name: []const u8) []const u8 {
    const o = options.get(w, name);
    if (o.set) return o.text;
    for (w.class.specs) |sp| if (std.mem.eql(u8, sp.name, name)) return sp.default;
    return "";
}

/// The parts of a style of the form `?prefix.?Toggleswitch?Ex?N`.
const Form = struct { prefix: []const u8, size: u8 };

fn parseStyle(st: []const u8) ?Form {
    const dot = std.mem.lastIndexOfScalar(u8, st, '.');
    const prefix = if (dot) |d| st[0 .. d + 1] else "";
    const last = st[prefix.len..];
    const body = if (std.mem.startsWith(u8, last, "ToggleswitchEx")) last["ToggleswitchEx".len..] else if (std.mem.startsWith(u8, last, "Toggleswitch")) last["Toggleswitch".len..] else return null;
    if (body.len != 1 or body[0] < '1' or body[0] > '3') return null;
    return .{ .prefix = prefix, .size = body[0] };
}

fn extended(w: *const Widget) bool {
    const wd = std.fmt.parseInt(i64, std.mem.trim(u8, optText(w, "-width"), " "), 10) catch 0;
    return optText(w, "-text").len > 0 or wd != 0;
}

/// Sets `-style` and `-size` from each other and from the text.
/// `size_wins`: `-size` was given with `-style` (or at the create).
fn restyle(w: *Widget, size_wins: bool) ztcl.Error!void {
    const it = w.app.it;
    const a = it.alloc();
    const st = optText(w, "-style");
    var size: u8 = optText(w, "-size")[0];
    var prefix: []const u8 = "";
    if (st.len > 0) {
        const f = parseStyle(st) orelse return;
        prefix = f.prefix;
        if (!size_wins) size = f.size;
    }
    const want = try std.fmt.allocPrint(a, "{s}Toggleswitch{s}{c}", .{ prefix, if (extended(w)) "Ex" else "", size });
    var pairs: [4]Value = undefined;
    var n: usize = 0;
    if (!std.mem.eql(u8, want, st)) {
        pairs[n] = .{ .str = "-style" };
        pairs[n + 1] = .{ .str = want };
        n += 2;
    }
    if (size != optText(w, "-size")[0]) {
        pairs[n] = .{ .str = "-size" };
        pairs[n + 1] = .{ .str = try std.fmt.allocPrint(a, "{c}", .{size}) };
        n += 2;
    }
    if (n > 0) try options.apply(w, it, pairs[0..n]);
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    try check.check_class.configured.?(w, changed);
    if (!w.alive()) return;
    var size = false;
    var other = false;
    for (changed) |i| {
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-size")) size = true;
        if (std.mem.eql(u8, name, "-style") or std.mem.eql(u8, name, "-text") or std.mem.eql(u8, name, "-width")) other = true;
    }
    // The create sets the style once, after each option.
    if (!check.readyOf(w).*) return;
    if (size or other) try restyle(w, size);
}

fn created(w: *Widget) ztcl.Error!void {
    try check.check_class.created.?(w);
    if (!w.alive()) return;
    // The create gives `-size` its default, which wins over `-style`.
    try restyle(w, true);
    check.readyOf(w).* = true;
}

/// Sets the switch state; runs `-command` when it changed.
fn switchTo(w: *Widget, it: *ztcl.Interp, on: bool) ztcl.Error!Value {
    const was = w.state.selected;
    const name = try it.alloc().dupe(u8, varName(w));
    const val = try it.alloc().dupe(u8, if (on) optText(w, "-onvalue") else optText(w, "-offvalue"));
    check.knobOf(w).* = null;
    if (name.len > 0) {
        try varlink.write(w, name, val);
        if (!w.alive()) return Value.empty;
    }
    if (w.state.selected != on) {
        w.state.selected = on;
        w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
    }
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    if (was == on or optText(w, "-command").len == 0) return Value.empty;
    return try button.invoke(w, it);
}

fn varName(w: *const Widget) []const u8 {
    return check.check_class.traced_var2.?(w);
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "switchstate")) {
        if (argv.len == 2) return .{ .int = @intFromBool(w.state.selected) };
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} switchstate ?boolean?\"", .{w.path});
        const t = try it.str(argv[2]);
        // Tcl_GetBooleanFromObj takes a number too: 0 is false.
        const as_num = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " \t\n")) catch null;
        const on = options.parseBool(t) orelse if (as_num) |n| (n != 0) else return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        if (w.state.disabled) return Value.empty;
        return try switchTo(w, it, on);
    }
    if (std.mem.eql(u8, sub, "toggle")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} toggle\"", .{w.path});
        if (w.state.disabled) return Value.empty;
        return try switchTo(w, it, !w.state.selected);
    }
    const tr = check.switchTravel(w);
    if (std.mem.eql(u8, sub, "identify")) {
        // identify x y (the ttk code checked the words): the knob, the
        // track, the text before it, or the space around them.
        const x = try it.int(argv[2]);
        const y = try it.int(argv[3]);
        if (x < 0 or y < 0 or x >= w.geom.w or y >= w.geom.h) return Value.empty;
        const r = check.switchRect(w);
        if (x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h) {
            const knob = tr.x0 + current(w, tr.travel);
            const half = @as(f64, @floatFromInt(r.h)) / 2;
            const fx: f64 = @floatFromInt(x);
            return .{ .str = if (@abs(fx + 0.5 - knob) <= half) "slider" else "trough" };
        }
        if (x < r.x and optText(w, "-text").len > 0) return .{ .str = "label" };
        return .{ .str = "padding" };
    }
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} get ?min|max|x?\"", .{w.path});
        if (argv.len == 2) return .{ .double = toValue(current(w, tr.travel), tr.travel) };
        const t = try it.str(argv[2]);
        if (std.mem.eql(u8, t, "min")) return .{ .double = 0 };
        if (std.mem.eql(u8, t, "max")) return .{ .double = value_max };
        // Tk reads the x of `get` as an integer.
        const x: f64 = @floatFromInt(it.int(argv[2]) catch {
            var digits = t.len > 0;
            for (t, 0..) |c, i| digits = digits and (std.ascii.isDigit(c) or (i == 0 and c == '-' and t.len > 1));
            if (digits) return it.failWords(&.{ "ARITH", "IOVERFLOW", "integer value too large to represent" }, "integer value too large to represent", .{});
            return it.failCode("TCL VALUE NUMBER", "expected integer but got \"{s}\"", .{t});
        });
        // A switch that was never mapped is 1 pixel wide, as in Tk: the
        // knob travels 1 pixel from 0, and the values keep their range.
        if (w.geom.w <= 1) return .{ .double = std.math.clamp(x, 0, 1) * value_max };
        return .{ .double = toValue(std.math.clamp(x - tr.x0, 0, tr.travel), tr.travel) };
    }
    if (std.mem.eql(u8, sub, "set")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set value\"", .{w.path});
        const v = try it.real(argv[2]);
        check.knobOf(w).* = std.math.clamp(v, 0, value_max) / value_max * tr.travel;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "xcoord")) {
        if (argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} xcoord ?value?\"", .{w.path});
        const v = if (argv.len == 3) std.math.clamp(try it.real(argv[2]), 0, value_max) / value_max * tr.travel else current(w, tr.travel);
        // Never mapped: the share of the travel on 1 pixel, rounded half to even.
        if (w.geom.w <= 1) return .{ .int = if (tr.travel > 0 and v / tr.travel > 0.5) 1 else 0 };
        return .{ .int = @intFromFloat(@round(tr.x0 + v)) };
    }
    return null;
}

/// The values of `get`, `set`, and `xcoord` run from 0 to 20, as in Tk,
/// whatever the travel of the knob in pixels.
const value_max: f64 = 20;

/// A place of the knob in pixels as a value of 0 to 20.
fn toValue(px: f64, travel: f64) f64 {
    return if (travel > 0) px / travel * value_max else 0;
}

/// The internal value: the held knob, or the end of the switch state.
fn current(w: *Widget, travel: f64) f64 {
    if (check.knobOf(w).*) |k| return k;
    return if (w.state.selected) travel else 0;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register(class.command, widget.classCommand(&class));
    try app.classes.put(app.gpa, class.command, &class);
    // A press and a release with no drag toggles; a drag moves the knob,
    // and the release sets the state from the side of the middle.
    _ = try it.eval(
        \\bind Toggleswitch <Enter> {%W instate !disabled {%W state active}}
        \\bind Toggleswitch <Leave> {%W state !active}
        \\bind Toggleswitch <Button-1> {::ztk::priv::toggleswitch press %W %x}
        \\bind Toggleswitch <B1-Motion> {::ztk::priv::toggleswitch drag %W %x}
        \\bind Toggleswitch <ButtonRelease-1> {::ztk::priv::toggleswitch release %W %x}
        \\bind Toggleswitch <Key-space> {%W instate !disabled {%W toggle}}
        \\proc ::ztk::priv::toggleswitch {what w x} {
        \\    variable toggleswitch
        \\    if {[$w instate disabled]} return
        \\    switch -- $what {
        \\        press {
        \\            $w state pressed
        \\            set toggleswitch [list $w $x [$w get] 0]
        \\        }
        \\        drag {
        \\            if {![info exists toggleswitch]} return
        \\            lassign $toggleswitch p x0 v0 moved
        \\            if {$p ne $w} return
        \\            if {!$moved && abs($x - $x0) < 3} return
        \\            set toggleswitch [list $w $x0 $v0 1]
        \\            $w set [expr {$v0 + $x - $x0}]
        \\        }
        \\        release {
        \\            if {![info exists toggleswitch]} return
        \\            lassign $toggleswitch p x0 v0 moved
        \\            unset toggleswitch
        \\            $w state !pressed
        \\            if {$moved} {
        \\                $w switchstate [expr {[$w get] >= ([$w get min] + [$w get max]) / 2.0}]
        \\            } elseif {[$w instate active]} {
        \\                $w toggle
        \\            }
        \\        }
        \\    }
        \\}
    );
}
