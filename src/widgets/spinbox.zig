//! The spinbox class: an entry with two buttons that step the value
//! through a range (`-from`, `-to`, `-increment`) or a list (`-values`).
//! The text, the editing, the validation, and the class bindings are
//! those of the entry (`entry.zig`), with the flag `spin` in the data of
//! the entry. This file has the options, the buttons, `invoke`, and the
//! repeat of a held button. As in Tk, a press on a button invokes it
//! when the button is released, or after `-repeatdelay` and then each
//! `-repeatinterval` while it is held.
//!
//! `ttk::spinbox` (in `ttk/range.zig`) uses this code with the flag `ttk`
//! of its class. A change of `-values`, `-from`, or `-to` keeps its text,
//! `set` needs a value, and `<<Increment>>` and `<<Decrement>>` step it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const path = @import("../path.zig");
const style_mod = @import("../style.zig");
const entry = @import("entry.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;
const Elem = entry.Elem;

const state_words = [_][]const u8{ "disabled", "normal", "readonly" };

/// The options of `wish` 8.6.16 in its order, then the additions of ztk.
pub const specs = [_]Spec{
    .{ .name = "-activebackground", .db_name = "activeBackground", .db_class = "Background", .type = .color, .default = "#ececec" },
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#ffffff", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1", .from_style = true, .style_prop = .border_width },
    .{ .name = "-buttonbackground", .db_name = "buttonBackground", .db_class = "Background", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-buttoncursor", .db_name = "buttonCursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-buttondownrelief", .db_name = "buttonDownRelief", .db_class = "Relief", .type = .relief, .default = "raised" },
    .{ .name = "-buttonuprelief", .db_name = "buttonUpRelief", .db_class = "Relief", .type = .relief, .default = "raised" },
    .{ .name = "-command", .db_name = "command", .db_class = "Command", .type = .script, .allow_empty = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .default = "xterm", .allow_empty = true },
    .{ .name = "-disabledbackground", .db_name = "disabledBackground", .db_class = "DisabledBackground", .type = .color, .default = "#d9d9d9", .allow_empty = true },
    .{ .name = "-disabledforeground", .db_name = "disabledForeground", .db_class = "DisabledForeground", .type = .color, .default = "#a3a3a3", .allow_empty = true },
    .{ .name = "-exportselection", .db_name = "exportSelection", .db_class = "ExportSelection", .type = .boolean, .default = "1" },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkTextFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-format", .db_name = "format", .db_class = "Format", .type = .string, .allow_empty = true },
    .{ .name = "-from", .db_name = "from", .db_class = "From", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "1" },
    .{ .name = "-increment", .db_name = "increment", .db_class = "Increment", .type = .double, .default = "1", .default9 = "1.0" },
    .{ .name = "-insertbackground", .db_name = "insertBackground", .db_class = "Foreground", .type = .color, .default = "#000000" },
    .{ .name = "-insertborderwidth", .db_name = "insertBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-insertofftime", .db_name = "insertOffTime", .db_class = "OffTime", .type = .int, .default = "300" },
    .{ .name = "-insertontime", .db_name = "insertOnTime", .db_class = "OnTime", .type = .int, .default = "600" },
    .{ .name = "-insertwidth", .db_name = "insertWidth", .db_class = "InsertWidth", .type = .pixels, .default = "2" },
    .{ .name = "-invalidcommand", .db_name = "invalidCommand", .db_class = "InvalidCommand", .type = .script, .allow_empty = true },
    .{ .name = "-invcmd", .type = .synonym, .target = "-invalidcommand" },
    .{ .name = "-justify", .db_name = "justify", .db_class = "Justify", .type = .justify, .default = "left" },
    .{ .name = "-locale", .db_name = "locale", .db_class = "Locale", .type = .locale, .default = "C", .tk9 = true },
} ++ entry.addition_specs ++ [_]Spec{
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "sunken", .from_style = true },
    .{ .name = "-readonlybackground", .db_name = "readonlyBackground", .db_class = "ReadonlyBackground", .type = .color, .default = "#d9d9d9", .allow_empty = true },
    .{ .name = "-repeatdelay", .db_name = "repeatDelay", .db_class = "RepeatDelay", .type = .int, .default = "400" },
    .{ .name = "-repeatinterval", .db_name = "repeatInterval", .db_class = "RepeatInterval", .type = .int, .default = "100" },
    .{ .name = "-selectbackground", .db_name = "selectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3" },
    .{ .name = "-selectborderwidth", .db_name = "selectBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-selectforeground", .db_name = "selectForeground", .db_class = "Background", .type = .color, .default = "#000000", .allow_empty = true },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .state, .default = "normal", .words = &state_words },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-textvariable", .db_name = "textVariable", .db_class = "Variable", .type = .variable, .allow_empty = true },
    .{ .name = "-to", .db_name = "to", .db_class = "To", .type = .double, .default = "0", .default9 = "0.0" },
    .{ .name = "-validate", .db_name = "validate", .db_class = "Validate", .type = .word, .default = "none", .words = &entry.validate_words },
    .{ .name = "-validatecommand", .db_name = "validateCommand", .db_class = "ValidateCommand", .type = .script, .allow_empty = true },
    .{ .name = "-values", .db_name = "values", .db_class = "Values", .type = .string, .allow_empty = true },
    .{ .name = "-vcmd", .type = .synonym, .target = "-validatecommand" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .int, .default = "20" },
    .{ .name = "-wrap", .db_name = "wrap", .db_class = "Wrap", .type = .boolean, .default = "0" },
    .{ .name = "-xscrollcommand", .db_name = "xScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
};

pub const class: widget.Class = .{
    .command = "spinbox",
    .tk_class = "Spinbox",
    .role = "spin button",
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = entry.deinit,
    .configured = configured,
    .teardown = entry.teardown,
    .retrace = entry.retrace,
    .trace_command = "ztk::priv::entry_var",
    .traced_var = tracedVar,
    .measure = entry.measure,
    .paint = entry.class.paint,
    .pan = entry.class.pan,
    .cursor = entry.buttonCursor,
    .access = access,
    .subcommand = subcommand,
    .bad_option_list = "bbox, cget, configure, delete, get, icursor, identify, index, insert, invoke, scan, selection, set, validate, or xview",
    .drag_items = @import("../dragimage.zig").entry,
};

/// The text as an entry has it, and the number with the range of
/// `-from` and `-to`. A spinbox with `-values` has no range.
fn access(w: *Widget, a: std.mem.Allocator, d: *@import("../a11y.zig").Detail) anyerror!void {
    try entry.access(w, a, d);
    if (options.get(w, "-values").text.len > 0) return;
    const from = std.fmt.parseFloat(f64, options.get(w, "-from").text) catch 0;
    const to = std.fmt.parseFloat(f64, options.get(w, "-to").text) catch 0;
    if (from < to) {
        d.min = from;
        d.max = to;
    }
    d.now = std.fmt.parseFloat(f64, std.mem.trim(u8, entry.dataOf(w).edit.text(), " ")) catch null;
}

fn tracedVar(w: *const Widget) []const u8 {
    return entry.dataOf(w).var_name;
}

fn init(w: *Widget) anyerror!void {
    try entry.init(w);
    entry.dataOf(w).spin = true;
}

fn dbl(w: *const Widget, comptime name: []const u8) f64 {
    const v = options.get(w, name).value;
    return if (v == .double) v.double else 0;
}

fn values(w: *Widget) ztcl.Error![]const Value {
    const s = options.get(w, "-values");
    if (s.text.len == 0) return &.{};
    return w.app.it.list(.{ .str = s.text });
}

/// True for a format of `%<width>.<precision>` and one of `f`, `e`, `E`, `g`, or `G`, as Tk checks it.
fn validFormat(f: []const u8) bool {
    if (f.len < 2 or f[0] != '%' or f.len > 24) return false;
    var i: usize = 1;
    // The flags of `format` go before the width (spinbox-20.8 to 20.10).
    while (i < f.len and std.mem.indexOfScalar(u8, "-+ 0#", f[i]) != null) i += 1;
    while (i < f.len and std.ascii.isDigit(f[i])) i += 1;
    if (i < f.len and f[i] == '.') {
        i += 1;
        while (i < f.len and std.ascii.isDigit(f[i])) i += 1;
    }
    return i + 1 == f.len and std.mem.indexOfScalar(u8, "feEgG", f[i]) != null;
}

/// The format of a value with no `-format`: `ComputeFormat` of Tk, from
/// the largest end of the range and the increment.
fn autoFormat(w: *const Widget, buf: []u8) []const u8 {
    var max_v = @max(@abs(dbl(w, "-from")), @abs(dbl(w, "-to")));
    if (max_v == 0) max_v = 1;
    const most: i32 = @intFromFloat(@floor(std.math.log10(max_v)));
    const incr = @abs(dbl(w, "-increment"));
    const least: i32 = if (incr > 1e-300) @intFromFloat(@floor(std.math.log10(incr))) else 0;
    const digits = @max(most - least + 1, 1);
    var e_digits = digits + 4;
    if (digits > 1) e_digits += 1;
    const after = @max(digits - most - 1, 0);
    var f_digits = if (most >= 0) most + after else after;
    if (after > 0) f_digits += 1;
    if (most < 0) f_digits += 1;
    if (f_digits <= e_digits) return std.fmt.bufPrint(buf, "%.{d}f", .{after}) catch "%f";
    return std.fmt.bufPrint(buf, "%.{d}e", .{digits - 1}) catch "%e";
}

/// The text of a value, with `format` of the interpreter.
fn formatValue(w: *Widget, v: f64) ztcl.Error![]const u8 {
    const it = w.app.it;
    var buf: [32]u8 = undefined;
    const user = options.get(w, "-format").text;
    const f = if (user.len > 0) user else autoFormat(w, &buf);
    const r = try it.callWords(&.{ .{ .str = "format" }, .{ .str = try it.alloc().dupe(u8, f) }, .{ .double = v } });
    return it.alloc().dupe(u8, try it.str(r));
}

/// The number at the start of a text, as `sscanf("%lf")`, or null.
fn scanDouble(text: []const u8) ?f64 {
    const s = std.mem.trimStart(u8, text, " \t\n\r");
    var n = s.len;
    while (n > 0) : (n -= 1) {
        if (std.fmt.parseFloat(f64, s[0..n])) |v| {
            if (!std.math.isNan(v)) return v;
        } else |_| {}
    }
    return null;
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    const it = w.app.it;
    const d = entry.dataOf(w);
    var range = false;
    var vals = false;
    var reformat = false;
    // A bad list fails before the entry side effects, and the old list
    // returns: SpinboxConfigure of tk/generic/ttk/ttkEntry.c checks
    // `-values` before EntryConfigure, and restores the saved options.
    for (changed) |i| {
        if (!std.mem.eql(u8, w.class.specs[i].name, "-values")) continue;
        vals = true;
        if (values(w)) |_| {
            const gpa = w.app.gpa;
            const keep = try gpa.dupe(u8, w.opts[i].text);
            gpa.free(d.values_ok);
            d.values_ok = keep;
        } else |e| {
            const old = try it.alloc().dupe(u8, d.values_ok);
            try options.setOne(w, it, i, old, widget.Dirty.none);
            return e;
        }
    }
    try entry.configured(w, changed);
    if (w.life == .dead) return;
    for (changed) |i| {
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-from") or std.mem.eql(u8, name, "-to")) range = true;
        if (std.mem.eql(u8, name, "-format")) {
            const f = w.opts[i].text;
            // ttk::spinbox stores a bad format with no error, and
            // formats with the default.
            if (f.len > 0 and !validFormat(f) and w.class.ttk) continue;
            if (f.len > 0 and !validFormat(f)) {
                const bad = try it.alloc().dupe(u8, f);
                const old = try it.alloc().dupe(u8, d.format[0..d.format_len]);
                try options.setOne(w, it, i, old, widget.Dirty.none);
                return it.failCode("TK SPINBOX FORMAT_SANITY", "bad spinbox format specifier \"{s}\"", .{bad});
            }
            // A valid format is at most 24 bytes.
            @memcpy(d.format[0..f.len], f);
            d.format_len = f.len;
            reformat = true;
        }
    }
    const old_from = d.from;
    const old_to = d.to;
    var from = dbl(w, "-from");
    var to = dbl(w, "-to");
    if (w.class.ttk) {
        d.from = from;
        d.to = to;
        return;
    }
    // A write of this hook that puts an old value back: no check. With
    // only one of the two options back, the range can still be bad, and
    // the check then called this hook with no end.
    if (d.range_restore) return;
    // Tk 9 swaps a -from above -to (ConfigureEntry of generic/tkEntry.c
    // at core-9-1-0).
    if (range and from > to and it.tcl9()) {
        std.mem.swap(f64, &from, &to);
        const a = it.alloc();
        d.range_restore = true;
        defer d.range_restore = false;
        for ([_][]const u8{ "-from", "-to" }, [_]f64{ from, to }) |name, v| {
            for (w.class.specs, 0..) |sp, i| if (std.mem.eql(u8, sp.name, name)) {
                try options.setOne(w, it, i, try options.formatDouble(a, v), widget.Dirty.none);
            };
        }
    }
    if (range and from > to) {
        const a = it.alloc();
        d.range_restore = true;
        defer d.range_restore = false;
        for ([_][]const u8{ "-from", "-to" }, [_]f64{ old_from, old_to }) |name, v| {
            for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) {
                try options.setOne(w, it, i, try options.formatDouble(a, v), widget.Dirty.none);
            };
        }
        return it.failCode("TK SPINBOX RANGE_SANITY", "-to value must be greater than -from value", .{});
    }
    d.from = from;
    d.to = to;
    const list = try values(w);
    if (vals and list.len > 0) {
        d.e_index = 0;
        entry.valueChanged(w, try it.str(list[0]));
    } else if (list.len == 0 and from != to and (from != old_from or to != old_to)) {
        // A text that is not a number becomes `-from`. A number goes into the range.
        var v = scanDouble(d.edit.text()) orelse from;
        v = std.math.clamp(v, from, to);
        entry.valueChanged(w, try formatValue(w, v));
    } else if (list.len == 0 and reformat and from != to) {
        // A new `-format` shows a number of the range in it, as in Tk.
        if (scanDouble(d.edit.text())) |v| entry.valueChanged(w, try formatValue(w, std.math.clamp(v, from, to)));
    }
}

/// The arrow of the pointer. A `ttk::spinbox` sends `<<Increment>>` or
/// `<<Decrement>>`, whose class binding steps the value, as in Tk, so a
/// script can bind to them or stop the step with `break`.
fn click(w: *Widget, elem: Elem) ztcl.Error!void {
    if (!w.class.ttk) return invoke(w, elem);
    if (w.state.disabled) return;
    const it = w.app.it;
    _ = try it.callWords(&.{ .{ .str = "event" }, .{ .str = "generate" }, .{ .str = try it.alloc().dupe(u8, w.path) }, .{ .str = if (elem == .buttonup) "<<Increment>>" else "<<Decrement>>" } });
}

/// `invoke`: steps the value up or down and runs `-command` with `%d` up or down.
pub fn invoke(w: *Widget, elem: Elem) ztcl.Error!void {
    if (elem != .buttonup and elem != .buttondown) return;
    if (w.state.disabled) return;
    const d = entry.dataOf(w);
    const it = w.app.it;
    const up = elem == .buttonup;
    const wrap = options.get(w, "-wrap").value == .boolean and options.get(w, "-wrap").value.boolean;
    const list = try values(w);
    if (list.len > 0) {
        const n = list.len;
        // The index in use stays when its text is the shown text: a list with
        // a repeated text then steps through each copy. A ttk::spinbox with a
        // text that the list lacks follows `ttk::spinbox::Spin` and `Adjust`
        // of library/ttk/spinbox.tcl: up gives the first item, down the last.
        // The classic spinbox keeps its index and steps it, as SpinboxInvoke
        // of tk/generic/tkEntry.c does.
        const text = d.edit.text();
        var found = d.e_index < n and std.mem.eql(u8, try it.str(list[d.e_index]), text);
        if (!found) for (list, 0..) |v, k| if (std.mem.eql(u8, try it.str(v), text)) {
            d.e_index = k;
            found = true;
            break;
        };
        var i: usize = undefined;
        if (!found and w.class.ttk) {
            i = if (up or !wrap) 0 else n - 1;
        } else if (up) {
            i = if (d.e_index + 1 >= n) (if (wrap) 0 else n - 1) else d.e_index + 1;
        } else {
            i = if (d.e_index == 0) (if (wrap) n - 1 else 0) else @min(d.e_index - 1, n - 1);
        }
        d.e_index = i;
        entry.valueChanged(w, try it.str(list[i]));
    } else if (d.from != d.to or w.class.ttk) {
        // A ttk::spinbox with no range steps to its one value, 0 with no
        // `-from`, as in Tk.
        const incr = dbl(w, "-increment");
        var v: f64 = d.from;
        if (scanDouble(d.edit.text())) |x| {
            v = if (up) x + incr else x - incr;
            if (up) {
                if (v > d.to) v = if (wrap) d.from else d.to else if (v < d.from) v = d.from;
            } else {
                if (v < d.from) v = if (wrap) d.to else d.from else if (v > d.to) v = d.to;
            }
        }
        d.var_failed = false;
        entry.valueChanged(w, try formatValue(w, v));
        // An error of a trace of `-textvariable` is the error of the
        // command, as in Tk (spinbox-24.1).
        if (w.life != .dead and d.var_failed and !w.class.ttk) return error.TclError;
    }
    if (w.life == .dead) return;
    const cmd = options.get(w, "-command");
    if (cmd.text.len > 0 and (w.class.ttk or cmd.held != null)) {
        // A ttk::spinbox has no `%` fields.
        const script = if (w.class.ttk) options.scriptOf(cmd) else try entry.scriptOf(w, it.alloc(), cmd, if (up) "up" else "down", "", 0, .button);
        w.app.callbackWith(script, "");
    } else if (cmd.text.len > 0) {
        const script = try entry.expand(w, it.alloc(), cmd.text, if (up) "up" else "down", "", 0, .button);
        w.app.callback(script);
    }
}

/// The names of the elements in the order of the error: Tk 9.1 sorts
/// them.
fn elemList(it: *ztcl.Interp) []const u8 {
    return if (it.tcl9()) "buttondown, buttonup, or none" else "none, buttondown, or buttonup";
}

/// An element name or a unique prefix of one, as Tcl_GetIndexFromObj
/// reads it: the empty word is a prefix of each name.
fn parseElem(it: *ztcl.Interp, text: []const u8, comptime what: []const u8) ztcl.Error!Elem {
    const names = [_]Elem{ .none, .buttondown, .buttonup };
    var found: ?Elem = null;
    var many = false;
    for (names) |e| {
        const n = @tagName(e);
        if (std.mem.eql(u8, n, text)) return e;
        if (std.mem.startsWith(u8, n, text)) {
            if (found != null) many = true;
            found = e;
        }
    }
    if (found != null and !many) return found.?;
    const code = comptime "TCL LOOKUP INDEX " ++ (if (std.mem.indexOfScalar(u8, what, ' ') != null) "{" ++ what ++ "}" else what);
    const kind = if (many) "ambiguous" else "bad";
    return options.failCode(it, code, text, "{s} " ++ what ++ " \"{s}\": must be {s}", .{ kind, text, elemList(it) });
}

pub fn selectionElement(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = entry.dataOf(w);
    if (argv.len == 3) return .{ .str = @tagName(d.sel_elem) };
    if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} selection element ?elemName?\"", .{w.path});
    d.sel_elem = try parseElem(it, try it.str(argv[3]), "selection element");
    entry.changed(w);
    return Value.empty;
}

fn identifyAt(w: *Widget, x: i32, y: i32) Elem {
    if (x < 0 or y < 0 or x >= w.geom.w or y >= w.geom.h) return .none;
    w.app.ensureStyle(w);
    const ar = entry.areas(w, &w.style);
    for ([_]?geom.Rect{ ar.up, ar.down }, [_]Elem{ .buttonup, .buttondown }) |r, e| {
        const q = r orelse continue;
        if (x >= q.x and x < q.x + q.w and y >= q.y and y < q.y + q.h) return e;
    }
    return .entry;
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = entry.dataOf(w);
    if (std.mem.eql(u8, sub, "invoke")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} invoke elemName\"", .{w.path});
        try invoke(w, try parseElem(it, try it.str(argv[2]), "element"));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "set") and w.class.ttk) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set value\"", .{w.path});
        entry.valueChanged(w, try it.alloc().dupe(u8, try it.str(argv[2])));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "set")) {
        if (argv.len != 2 and argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set ?string?\"", .{w.path});
        if (argv.len == 3) {
            d.var_failed = false;
            entry.valueChanged(w, try it.alloc().dupe(u8, try it.str(argv[2])));
            // An error of a trace of `-textvariable` is the error of
            // `set`, as in Tk (spinbox-24.1).
            if (w.life != .dead and d.var_failed) return error.TclError;
        }
        if (w.life == .dead) return Value.empty;
        return .{ .str = try it.alloc().dupe(u8, d.edit.text()) };
    }
    if (std.mem.eql(u8, sub, "identify")) {
        if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify x y\"", .{w.path});
        const x: i32 = @intCast(std.math.clamp(try it.int(argv[2]), -1000000, 1000000));
        const y: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1000000, 1000000));
        const e = identifyAt(w, x, y);
        if (w.class.ttk) return .{ .str = switch (e) {
            .none => "",
            .buttonup => "uparrow",
            .buttondown => "downarrow",
            else => "textarea",
        } };
        return .{ .str = if (e == .none) "" else @tagName(e) };
    }
    return entry.subcommand(w, it, argv);
}

// ---- The buttons ----

/// The width of the column of the buttons.
/// The width of the buttons of a spinbox. With the classic look, a
/// classic spinbox has the width of Tk: the width of "0" in its font and
/// 4 pixels, and at least 11 (spinbox-8.18).
pub fn buttonWidth(w: *const Widget, st: *const style_mod.Style) i32 {
    const app = w.app;
    if (app.classic_look and !w.class.ttk) return @max(paint.zeroWidth(app, st.font) + 4, 11);
    return @max(@divTrunc(paint.lineHeight(app, st.font) * 5, 4), 14);
}

/// The options of the buttons of the classic spinbox that the script set:
/// -buttonbackground fills the button, and -buttonuprelief and
/// -buttondownrelief draw the bevel of Tk with square corners. The
/// defaults keep the look of the theme.
fn classicButton(w: *Widget, st: *style_mod.Style, up: bool) void {
    if (w.class.ttk) return;
    if (entry.slot(w, "-buttonbackground")) |c| if (c.set and c.value == .color) {
        st.background = c.value.color;
    };
    if (entry.slot(w, if (up) "-buttonuprelief" else "-buttondownrelief")) |r| if (r.set and r.value == .relief) {
        // A flat button has no border.
        const bw: f32 = if (r.value.relief == .flat) 0 else 2;
        st.relief = style_mod.reliefOf(@tagName(r.value.relief)) orelse .solid;
        st.radius = .{ 0, 0, 0, 0 };
        st.border_width = .{ bw, bw, bw, bw };
        if (st.background.a != 255) st.background = .{ .r = 0xd9, .g = 0xd9, .b = 0xd9, .a = 255 };
    };
}

pub fn paintButtons(w: *Widget, b: *scene.Builder, ar: entry.Areas) !void {
    const d = entry.dataOf(w);
    const gpa = w.app.gpa;
    for ([_]?geom.Rect{ ar.up, ar.down }, [_]Elem{ .buttonup, .buttondown }) |r0, e| {
        const r = r0 orelse continue;
        const up = e == .buttonup;
        var st = entry.partStyleAs(w, if (up) "buttonup" else "buttondown", if (up) &d.up else &d.down, d.hover == e, d.sel_elem == e);
        classicButton(w, &st, up);
        const inner: geom.Rect = .{ .x = r.x + 2, .y = r.y + 2, .w = @max(r.w - 4, 0), .h = @max(r.h - 3, 0) };
        try paint.styledBox(b, inner, &st);
        // A chevron that points up or down.
        const cx = @as(f32, @floatFromInt(r.x)) + @as(f32, @floatFromInt(r.w)) / 2;
        const cy = @as(f32, @floatFromInt(r.y)) + @as(f32, @floatFromInt(r.h)) / 2 + (if (up) @as(f32, 0.5) else -0.5);
        const s = std.math.clamp(@as(f32, @floatFromInt(@min(r.w, r.h * 2))) * 0.16, 2.5, 6);
        const dy: f32 = if (up) s / 2 else -s / 2;
        var sh: path.Shape = .{};
        defer sh.deinit(gpa);
        try sh.stroke(gpa, &.{ .{ .x = cx - s, .y = cy + dy }, .{ .x = cx, .y = cy - dy }, .{ .x = cx + s, .y = cy + dy } }, 1.5, true);
        try paint.fillShape(b, &sh, st.color, st.opacity);
    }
}

// ---- The pointer and the repeat ----

fn cancelRepeat(w: *Widget) void {
    const d = entry.dataOf(w);
    if (d.repeat) |id| _ = w.app.loop.cancel(id);
    d.repeat = null;
}

fn armRepeat(w: *Widget, comptime option: []const u8) void {
    cancelRepeat(w);
    if (!w.alive()) return;
    const v = options.get(w, option).value;
    const ms = if (v == .int) v.int else 0;
    if (ms <= 0) return;
    entry.dataOf(w).repeat = w.app.loop.addNative(ms *| 1000, repeatFire, w) catch null;
}

fn repeatFire(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = entry.dataOf(w);
    d.repeat = null;
    if (d.pressed == .none) return;
    if (!d.outside) {
        click(w, d.pressed) catch |e| w.app.backgroundError(e);
        if (w.life == .dead) return;
        d.repeated += 1;
    }
    armRepeat(w, "-repeatinterval");
}

/// The pointer on a spinbox: a press on a button, a drag in and out of
/// it, and the release. It gives false for a press on the text.
pub fn pointer(w: *Widget, press: bool, drag: bool, release: bool, x: i32, y: i32) ztcl.Error!bool {
    const d = entry.dataOf(w);
    const at = identifyAt(w, x, y);
    if (press) {
        if (at != .buttonup and at != .buttondown) return false;
        if (w.state.disabled) return true;
        d.pressed = at;
        d.sel_elem = at;
        d.repeated = 0;
        d.outside = false;
        armRepeat(w, "-repeatdelay");
        entry.changed(w);
        return true;
    }
    if (d.pressed == .none) return false;
    if (drag) {
        const out = at != d.pressed;
        if (out != d.outside) {
            d.outside = out;
            d.sel_elem = if (out) .none else d.pressed;
            entry.changed(w);
        }
        return true;
    }
    if (!release) return false;
    cancelRepeat(w);
    const elem = d.pressed;
    d.pressed = .none;
    if (d.repeated == 0) try click(w, elem);
    if (w.life == .dead) return true;
    d.sel_elem = .none;
    entry.changed(w);
    return true;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("spinbox", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::spinbox`.
    try it.register("tk::spinbox", widget.classCommand(&class));
    try app.classes.put(app.gpa, "spinbox", &class);
    try entry.bindClass(app, "Spinbox");
    _ = try it.eval(
        \\bind Spinbox <Key-Up> {%W invoke buttonup}
        \\bind Spinbox <Key-Down> {%W invoke buttondown}
        \\bind Spinbox <<PrevLine>> {%W invoke buttonup}
        \\bind Spinbox <<NextLine>> {%W invoke buttondown}
    );
}
