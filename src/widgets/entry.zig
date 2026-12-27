//! The entry class. It edits one line of left-to-right text. The edit
//! model (`src/text/edit.zig`) holds the text, the caret, and the
//! selection. The class bindings on the tag `Entry` call
//! `::ztk::priv::entry`, so each key goes through the dispatch and the
//! bindings. `-textvariable` links the text to a global variable with a
//! script trace and a flag that stops the loop when the entry writes. The
//! entry keeps a scroll offset `left` so that the caret stays inside the
//! content rectangle. The caret blinks with a native timer of the loop,
//! and only while the entry has the focus.
//! A change of the text goes through `insertChars`, `deleteChars`, or
//! `setValue`, which follow `EntryInsertChars`, `EntryDeleteChars`, and
//! `EntrySetValue` of Tk with the validation of `-validate`. The class
//! bindings keep an undo history of the changes by the user (ztk). The
//! spinbox (`spinbox.zig`) uses this code with the flag `spin`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const clipboard = @import("../clipboard.zig");
const widget = @import("../widget.zig");
const anim = @import("../anim.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const bind = @import("../bind.zig");
const spell_mod = @import("../spell.zig");
const scene = @import("../scene.zig");
const focus = @import("../focus.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const Detail = @import("../a11y.zig").Detail;
const edit_mod = @import("../text/edit.zig");
const loop_mod = @import("../loop.zig");
const scroll = @import("../scroll.zig");
const path = @import("../path.zig");
const style_mod = @import("../style.zig");
const spinbox = @import("spinbox.zig");
const combobox = @import("../ttk/combobox.zig");
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const state_words = [_][]const u8{ "disabled", "normal", "readonly" };
pub const validate_words = [_][]const u8{ "all", "key", "focus", "focusin", "focusout", "none" };
pub const Mode = enum(u8) { all, key, focus, focusin, focusout, none };

/// The options of `wish` 8.6.16 in its order, then the additions of ztk.
pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#ffffff", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1", .from_style = true, .style_prop = .border_width },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .default = "xterm", .allow_empty = true },
    .{ .name = "-disabledbackground", .db_name = "disabledBackground", .db_class = "DisabledBackground", .type = .color, .default = "#d9d9d9", .allow_empty = true },
    .{ .name = "-disabledforeground", .db_name = "disabledForeground", .db_class = "DisabledForeground", .type = .color, .default = "#a3a3a3", .allow_empty = true },
    .{ .name = "-exportselection", .db_name = "exportSelection", .db_class = "ExportSelection", .type = .boolean, .default = "1" },
    .{ .name = "-fg", .type = .synonym, .target = "-foreground" },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .type = .font, .default = "TkTextFont" },
    .{ .name = "-foreground", .db_name = "foreground", .db_class = "Foreground", .type = .color, .default = "#000000", .from_style = true },
    .{ .name = "-highlightbackground", .db_name = "highlightBackground", .db_class = "HighlightBackground", .type = .color, .default = "#d9d9d9" },
    .{ .name = "-highlightcolor", .db_name = "highlightColor", .db_class = "HighlightColor", .type = .color, .default = "#000000" },
    .{ .name = "-highlightthickness", .db_name = "highlightThickness", .db_class = "HighlightThickness", .type = .pixels, .default = "1", .from_style = true, .style_prop = .focus_ring },
    .{ .name = "-insertbackground", .db_name = "insertBackground", .db_class = "Foreground", .type = .color, .default = "#000000" },
    .{ .name = "-insertborderwidth", .db_name = "insertBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-insertofftime", .db_name = "insertOffTime", .db_class = "OffTime", .type = .int, .default = "300" },
    .{ .name = "-insertontime", .db_name = "insertOnTime", .db_class = "OnTime", .type = .int, .default = "600" },
    .{ .name = "-insertwidth", .db_name = "insertWidth", .db_class = "InsertWidth", .type = .pixels, .default = "2" },
    .{ .name = "-invalidcommand", .db_name = "invalidCommand", .db_class = "InvalidCommand", .type = .script, .allow_empty = true },
    .{ .name = "-invcmd", .type = .synonym, .target = "-invalidcommand" },
    .{ .name = "-justify", .db_name = "justify", .db_class = "Justify", .type = .justify, .default = "left" },
    .{ .name = "-locale", .db_name = "locale", .db_class = "Locale", .type = .locale, .default = "C", .tk9 = true },
} ++ addition_specs ++ [_]Spec{
    .{ .name = "-readonlybackground", .db_name = "readonlyBackground", .db_class = "ReadonlyBackground", .type = .color, .default = "#d9d9d9", .allow_empty = true },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "sunken", .from_style = true },
    .{ .name = "-selectbackground", .db_name = "selectBackground", .db_class = "Foreground", .type = .color, .default = "#c3c3c3" },
    .{ .name = "-selectborderwidth", .db_name = "selectBorderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "0" },
    .{ .name = "-selectforeground", .db_name = "selectForeground", .db_class = "Background", .type = .color, .default = "#000000", .allow_empty = true },
    .{ .name = "-show", .db_name = "show", .db_class = "Show", .type = .string, .allow_empty = true },
    .{ .name = "-state", .db_name = "state", .db_class = "State", .type = .state, .default = "normal", .words = &state_words },
    .{ .name = "-takefocus", .db_name = "takeFocus", .db_class = "TakeFocus", .type = .string, .allow_empty = true },
    .{ .name = "-textvariable", .db_name = "textVariable", .db_class = "Variable", .type = .variable, .allow_empty = true },
    .{ .name = "-validate", .db_name = "validate", .db_class = "Validate", .type = .word, .default = "none", .words = &validate_words },
    .{ .name = "-validatecommand", .db_name = "validateCommand", .db_class = "ValidateCommand", .type = .script, .allow_empty = true },
    .{ .name = "-vcmd", .type = .synonym, .target = "-validatecommand" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .int, .default = "20" },
    .{ .name = "-xscrollcommand", .db_name = "xScrollCommand", .db_class = "ScrollCommand", .type = .script, .allow_empty = true },
} ++ spell_specs;

/// The options of ztk after the options of Tk, with the names of Tk 8.7.
pub const addition_specs = [_]Spec{
    .{ .name = "-placeholder", .db_name = "placeHolder", .db_class = "PlaceHolder", .type = .string, .allow_empty = true, .extra = true, .listed9 = true },
    .{ .name = "-placeholderforeground", .db_name = "placeholderForeground", .db_class = "PlaceholderForeground", .type = .color, .default = "#b3b3b3", .extra = true, .listed9 = true },
};

/// The same options in a ttk entry, combobox, and spinbox: `-placeholderforeground`
/// of ttk has no default and takes the empty string, and the style gives the color.
pub const ttk_addition_specs = [_]Spec{
    addition_specs[0],
    .{ .name = "-placeholderforeground", .db_name = "placeholderForeground", .db_class = "PlaceholderForeground", .type = .color, .allow_empty = true, .extra = true, .listed9 = true },
};

/// The spell check of ztk (ztk#1080), for an entry and a ttk::entry: the
/// wavy underline of the misspelled words, from the spell check of the
/// platform. An empty language is the language of the user.
pub const spell_specs = [_]Spec{
    .{ .name = "-spellcheck", .db_name = "spellCheck", .db_class = "SpellCheck", .type = .boolean, .default = "0", .extra = true },
    .{ .name = "-autocorrect", .db_name = "autoCorrect", .db_class = "AutoCorrect", .type = .boolean, .default = "0", .extra = true },
    .{ .name = "-spelllanguage", .db_name = "spellLanguage", .db_class = "SpellLanguage", .type = .string, .allow_empty = true, .extra = true },
};

const subcommand_list = "bbox, cget, configure, delete, get, icursor, index, insert, scan, selection, validate, or xview";

pub const class: widget.Class = .{
    .cursor = buttonCursor,
    .command = "entry",
    .tk_class = "Entry",
    .role = "text field",
    .focusable = true,
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .teardown = teardown,
    .retrace = retrace,
    .trace_command = trace_command,
    .traced_var = tracedVar,
    .measure = measure,
    .paint = paintEntry,
    .subcommand = subcommand,
    .bad_option_list = subcommand_list,
    .access = access,
    .drag_items = @import("../dragimage.zig").entry,
    .pan = pan,
};

/// A view with nothing to scroll: an entry has one line.
var no_view: scroll.View = .{};

/// The hook `pan`: a finger moves a text that is longer than the entry.
fn pan(w: *Widget, _: i32, _: i32) ?scroll.Pan {
    if (!isEntry(w)) return null;
    return .{ .x = &dataOf(w).view, .y = &no_view };
}

/// A snapshot of the text for undo.
const Snap = struct { text: []u8, caret: usize };

/// An element of a spinbox, for `identify`, `invoke`, and `selection element`.
pub const Elem = enum { none, buttondown, buttonup, entry };

pub const Data = struct {
    edit: edit_mod.Edit,
    /// The scroll offset of the text in logical pixels (`xview`).
    view: scroll.View = .{},
    /// The next paint scrolls the view so that the caret shows.
    see: bool = false,
    caret_on: bool = true,
    timer: ?loop_mod.TimerId = null,
    /// The time of the next blink, in microseconds on the clock of the loop.
    due_us: i64 = 0,
    /// The traced variable, or empty.
    var_name: []u8 = &.{},
    /// True while the entry writes the variable.
    writing: bool = false,
    /// The last write of the variable failed, with the message in the
    /// result of the interpreter: `insert` and `delete` give it, as in Tk.
    var_failed: bool = false,
    /// The answer of the last script of a validation in an `insert` or a
    /// `delete` of a ttk entry: the result of the command, as in wish.
    answer: []const u8 = "",
    /// The mode of `-validate`. A validation can set it to `none`.
    mode: Mode = .none,
    /// The flags of the validation in Tk: a validation runs, a value is
    /// set (`EntrySetValue`), and a set stops after its validation.
    validating: bool = false,
    validate_var: bool = false,
    validate_abort: bool = false,
    /// The count of the changes of the text: an edit whose validation
    /// changed the text ends, as in Tk.
    edits: u32 = 0,
    /// `scan mark`: the x of the mark and the view at the mark.
    scan_x: i32 = 0,
    scan_pos: f64 = 0,
    /// The undo and redo stacks (ztk). The last entry of `undo` is a run
    /// of typed text while `typing` is true.
    undo: std.ArrayListUnmanaged(Snap) = .empty,
    redo: std.ArrayListUnmanaged(Snap) = .empty,
    typing: bool = false,
    /// The fade of the placeholder, and the parts of the search style.
    ph: paint.PartAnim = .{},
    /// The misspelled words, with `-spellcheck 1` (`spell.zig`).
    spell: ?*spell_mod.State = null,
    icon: paint.PartAnim = .{},
    clear: paint.PartAnim = .{},
    hover_clear: bool = false,
    /// The spinbox fields.
    spin: bool = false,
    /// A `ttk::combobox`: the entry has a drop-down arrow on the right.
    combo: bool = false,
    arrow: paint.PartAnim = .{},
    /// The index in `-values` of the shown value, of a spinbox or a
    /// combobox. It counts only while that value is the text.
    e_index: usize = 0,
    /// `selection element`: the button that shows as pressed.
    sel_elem: Elem = .none,
    /// The button under the pointer, and the button of a press.
    hover: Elem = .none,
    pressed: Elem = .none,
    /// The pointer left the pressed button during the press.
    outside: bool = false,
    repeated: u32 = 0,
    repeat: ?loop_mod.TimerId = null,
    /// The sum of the parts of a wheel step on a `ttk::spinbox`.
    wheel: f64 = 0,
    up: paint.PartAnim = .{},
    down: paint.PartAnim = .{},
    /// The last valid `-values` text, owned: a bad list puts it back.
    values_ok: []u8 = &.{},
    /// The last valid `-format`.
    format: [24]u8 = undefined,
    format_len: usize = 0,
    /// The last valid `-from` and `-to`.
    from: f64 = 0,
    to: f64 = 0,
    /// True while a spinbox puts the last valid `-from` and `-to` back
    /// after a bad range: the configure hook of that write does no check.
    range_restore: bool = false,
};

const trace_command = "ztk::priv::entry_var";

fn tracedVar(w: *const Widget) []const u8 {
    return dataOf(w).var_name;
}

pub fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

/// The text of an entry for a screen reader. A password field gives a dot
/// for each character.
pub fn access(w: *Widget, a: std.mem.Allocator, d: *Detail) anyerror!void {
    const e = &dataOf(w).edit;
    const show = options.maybe(w, "-show");
    d.password = if (show) |s| s.set and s.text.len > 0 else false;
    d.readonly = w.state.readonly;
    if (options.maybe(w, "-placeholder")) |s| d.placeholder = s.text;
    var text = e.text();
    if (d.password) {
        const dot = "\u{2022}";
        const dots = try a.alloc(u8, e.len() * dot.len);
        for (0..e.len()) |i| @memcpy(dots[i * dot.len ..][0..dot.len], dot);
        text = dots;
    }
    d.text = .{ .text = text, .caret = e.caret, .first = e.sel_first, .last = e.sel_last };
}

/// True for an entry and a spinbox.
pub fn isEntry(w: *const Widget) bool {
    return w.class.deinit == class.deinit;
}

pub fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{ .edit = edit_mod.Edit.init(w.app.gpa) };
    w.data = d;
}

fn traceWords(w: *const Widget, d: *const Data, verb: []const u8) [6]Value {
    const a = w.app.it.alloc();
    const script = widget.traceScript(a, trace_command, w.path);
    return .{ .{ .str = "trace" }, .{ .str = verb }, .{ .str = "variable" }, .{ .str = d.var_name }, .{ .str = "write unset" }, .{ .str = script } };
}

fn freeSnaps(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(Snap)) void {
    for (list.items) |s| gpa.free(s.text);
    list.clearRetainingCapacity();
}

pub fn deinit(w: *Widget) void {
    const gpa = w.app.gpa;
    const d = dataOf(w);
    gpa.free(d.var_name);
    gpa.free(d.values_ok);
    freeSnaps(gpa, &d.undo);
    freeSnaps(gpa, &d.redo);
    d.undo.deinit(gpa);
    d.redo.deinit(gpa);
    d.edit.deinit();
    gpa.destroy(d);
    w.data = null;
}

/// Removes the timers and the trace when the widget is deleted. A new
/// widget with the same path adds a trace with the same text.
pub fn teardown(w: *Widget) void {
    if (drag.widget == w) drag = .{};
    const d = dataOf(w);
    cancelTimer(w, d);
    spell_mod.set(w, &d.spell, false);
    if (d.repeat) |id| _ = w.app.loop.cancel(id);
    d.repeat = null;
    if (d.var_name.len > 0) {
        const words = traceWords(w, d, "remove");
        _ = w.app.callTrace(&words) catch {};
    }
    w.app.gpa.free(d.var_name);
    d.var_name = &.{};
}

/// The slot of an option, or null when the class does not have it.
pub fn slot(w: *const Widget, name: []const u8) ?*const options.Slot {
    for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return &w.opts[i];
    return null;
}

fn specIndex(w: *const Widget, name: []const u8) ?usize {
    for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return i;
    return null;
}

/// The color of an option that the script set, or null.
fn setColor(w: *const Widget, name: []const u8) ?geom.Color {
    const s = slot(w, name) orelse return null;
    return if (s.set and s.value == .color) s.value.color else null;
}

/// The placeholder on a -background of the script keeps 4.5 to 1, as the
/// text does (ztk#1315).
pub fn placeholderColor(w: *const Widget, c: geom.Color) geom.Color {
    if (setColor(w, "-background") == null or w.style.background.a != 255) return c;
    return @import("../style.zig").readableOn(w.style.background, c, 160, 4.5);
}

/// The pointer over a button of the field (the arrows of a spinbox, the
/// arrow of a combobox, the clear button): the `-buttoncursor` of a
/// spinbox when it is set, and else the hand, so that the button reads as
/// a target to click or tap. Over the text, the `-cursor` option.
pub fn buttonCursor(w: *const Widget) ?@import("../platform/platform.zig").Cursor {
    const d = dataOf(@constCast(w));
    if (d.hover == .none and !d.hover_clear) return null;
    if (options.maybe(w, "-buttoncursor")) |bc| if (bc.text.len > 0) if (@import("../platform/platform.zig").Cursor.fromTk(bc.text)) |c| return c;
    return .pointer;
}

pub fn isNormal(w: *const Widget) bool {
    // A `ttk::entry` reads its state flags, which `state` changes too.
    if (w.class.ttk) return !w.state.disabled and !w.state.readonly;
    const st = options.get(w, "-state").value;
    return st == .word and st.word == 1;
}

fn isReadonly(w: *const Widget) bool {
    if (w.class.ttk) return w.state.readonly and !w.state.disabled;
    const st = options.get(w, "-state").value;
    return st == .word and st.word == 2;
}

pub fn hasClass(w: *const Widget, name: []const u8) bool {
    return w.hasClass(name);
}

// ---- The variable ----

pub fn writeVar(w: *Widget) void {
    const d = dataOf(w);
    if (d.var_name.len == 0) return;
    const it = w.app.it;
    // A write trace can delete the widget and free the name and the text.
    const name = it.alloc().dupe(u8, d.var_name) catch return;
    const value = it.alloc().dupe(u8, d.edit.text()) catch return;
    d.writing = true;
    var failed = false;
    it.setVar(name, .{ .str = value }) catch {
        failed = true;
        // The message names the variable as the script gave it, as in Tk.
        if (w.life != .dead) nameAsGiven(w, name);
    };
    if (w.life == .dead) return;
    d.writing = false;
    d.var_failed = failed;
    if (failed) return;
    // A write trace can change the value: the entry shows the value that
    // the variable has after it, as in Tk.
    if (w.life == .dead) return;
    const now = (it.getVarOpt(name) catch null) orelse return;
    if (w.life == .dead) return;
    showValue(w, now);
}

/// Puts the text of -textvariable in place of the global name `name`
/// in the message of the result.
fn nameAsGiven(w: *Widget, name: []const u8) void {
    const it = w.app.it;
    const given = options.get(w, "-textvariable").text;
    if (std.mem.eql(u8, given, name)) return;
    const a = it.alloc();
    const msg = it.str(it.result) catch return;
    const quoted = std.fmt.allocPrint(a, "\"{s}\"", .{name}) catch return;
    const at = std.mem.indexOf(u8, msg, quoted) orelse return;
    it.result = .{ .str = std.fmt.allocPrint(a, "{s}\"{s}\"{s}", .{ msg[0..at], given, msg[at + quoted.len ..] }) catch return };
}

fn readVar(w: *Widget) void {
    const d = dataOf(w);
    const it = w.app.it;
    // A read trace can delete the widget and free the name.
    const name = it.alloc().dupe(u8, d.var_name) catch return;
    const v = (it.getVarOpt(name) catch null) orelse return;
    if (w.life == .dead) return;
    showValue(w, v);
}

/// Shows the value of the variable that the widget read.
fn showValue(w: *Widget, v: Value) void {
    const d = dataOf(w);
    const s = w.app.it.str(v) catch return;
    if (std.mem.eql(u8, s, d.edit.text())) {
        // In a ttk entry a write of the same text also ends an edit that
        // validates. A classic entry goes on with the edit, as in Tk.
        if (w.class.ttk) d.edits +%= 1;
        return;
    }
    forgetHistory(w);
    setValue(w, s);
}

pub fn cmdVar(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return Value.empty;
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    if (!isEntry(w)) return Value.empty;
    const d = dataOf(w);
    if (d.writing) return Value.empty;
    // An unset of the variable, as `wish` 8.6.16 runs show: a `ttk`
    // entry shows an empty text, and a classic entry sets the variable
    // again to its text. Tcl drops the trace with the variable, so the
    // entry adds it again (it fails when the namespace is gone).
    if (argv.len >= 5 and std.mem.eql(u8, try it.str(argv[4]), "unset")) {
        if (w.class.ttk) {
            forgetHistory(w);
            setValue(w, "");
        } else writeVar(w);
        if (w.life == .dead or d.var_name.len == 0) return Value.empty;
        const add = traceWords(w, d, "add");
        _ = app.callTrace(&add) catch {};
        return Value.empty;
    }
    readVar(w);
    return Value.empty;
}

/// Adds the trace again after a compact of the interpreter.
pub fn retrace(w: *Widget) void {
    const d = dataOf(w);
    if (d.var_name.len == 0) return;
    const rm = traceWords(w, d, "remove");
    _ = w.app.callTrace(&rm) catch {};
    const add = traceWords(w, d, "add");
    _ = w.app.callTrace(&add) catch {};
}

pub fn configured(w: *Widget, changed_list: []const usize) ztcl.Error!void {
    const app = w.app;
    const d = dataOf(w);
    // A classic entry reads its variable again at each configure, as in
    // Tk: a write that the entry ignored, such as one from its
    // -validatecommand, shows then.
    var linked = false;
    defer if (!linked and !w.class.ttk and d.var_name.len > 0 and w.life != .dead) readVar(w);
    for (changed_list) |i| {
        // A variable trace of an earlier option can delete the widget.
        if (w.life == .dead) return;
        const name = w.class.specs[i].name;
        if (std.mem.eql(u8, name, "-xscrollcommand")) rescroll(d);
        if (std.mem.eql(u8, name, "-state")) {
            if (w.class.ttk) {
                w.state.disabled = std.mem.eql(u8, w.opts[i].text, "disabled");
                w.state.readonly = std.mem.eql(u8, w.opts[i].text, "readonly");
            } else {
                w.state.disabled = w.opts[i].value == .word and w.opts[i].value.word == 0;
                w.state.readonly = isReadonly(w);
            }
            focus.refresh(w);
            if (!isNormal(w)) cancelTimer(w, d);
        } else if (std.mem.eql(u8, name, "-validate")) {
            d.mode = if (w.opts[i].value == .word) @fromBackingInt(@intCast(w.opts[i].value.word)) else .none;
        } else if (std.mem.eql(u8, name, "-placeholder")) {
            syncPlaceholder(w);
        } else if (std.mem.eql(u8, name, "-exportselection")) {
            // An entry that gets -exportselection 1 with a selection owns PRIMARY.
            exportSel(w);
        } else if (std.mem.eql(u8, name, "-spellcheck") or std.mem.eql(u8, name, "-spelllanguage")) {
            syncSpell(w);
        } else if (std.mem.eql(u8, name, "-textvariable")) {
            linked = true;
            // Tk reads the variable in the global namespace, whatever the caller is.
            const new_name: []u8 = if (w.opts[i].text.len > 0) try widget.globalVar(app.gpa, w.opts[i].text) else &.{};
            defer if (new_name.len > 0) app.gpa.free(new_name);
            if (std.mem.eql(u8, new_name, d.var_name)) continue;
            // Tk cannot trace a variable of a namespace that does not exist.
            if (new_name.len > 0 and !app.it.parentNsExists(new_name[0 .. std.mem.indexOfScalar(u8, new_name, '(') orelse new_name.len]))
                return app.it.fail("can't trace \"{s}\": parent namespace doesn't exist", .{w.opts[i].text});
            if (d.var_name.len > 0) {
                const words = traceWords(w, d, "remove");
                _ = app.callTrace(&words) catch {};
            }
            app.gpa.free(d.var_name);
            d.var_name = &.{};
            if (new_name.len > 0) {
                d.var_name = try app.gpa.dupe(u8, new_name);
                // Each step below can run a trace that deletes the widget.
                // A read trace that fails counts as a missing variable, as in
                // Tk: the app can link a variable before it defines its trace.
                // One read, so a read trace runs once, as in wish.
                const value = app.it.getVarOpt(new_name) catch null;
                if (w.life == .dead) return;
                // A `ttk` entry does not create a missing variable, as in `wish`.
                if (value) |v| showValue(w, v) else if (!w.class.ttk) writeVar(w);
                if (w.life == .dead) return;
                const words = traceWords(w, d, "add");
                _ = try app.callTrace(&words);
            }
        }
    }
}

// ---- Size, areas, and paint ----

const icon_gap: i32 = 4;

/// The rectangles of an entry: the text, the search mark and the clear
/// button of the `search` style, and the buttons of a spinbox.
pub const Areas = struct {
    content: geom.Rect,
    icon: ?geom.Rect = null,
    clear: ?geom.Rect = null,
    up: ?geom.Rect = null,
    down: ?geom.Rect = null,
    arrow: ?geom.Rect = null,
};

fn ceilPx(v: f32) i32 {
    return @intFromFloat(@ceil(@max(v, 0)));
}

/// The box of the field in the widget: the whole widget, or for a
/// combobox the widget less the margin of its style, which keeps room for
/// the focus ring (ztk#1091).
pub fn frameRect(w: *Widget) geom.Rect {
    const all: geom.Rect = .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h };
    if (!dataOf(w).combo) return all;
    const m = @import("../ttk/widgets.zig").marginOf(w);
    return .{ .x = m.left, .y = m.top, .w = @max(all.w - m.horizontal(), 0), .h = @max(all.h - m.vertical(), 0) };
}

pub fn areas(w: *Widget, st: *const style_mod.Style) Areas {
    const f = frameRect(w);
    const r = f.inset(paint.insets(st));
    var out: Areas = .{ .content = r };
    if (dataOf(w).spin) {
        const bw = spinbox.buttonWidth(w, st);
        const top = ceilPx(st.border_width[0]);
        const right = ceilPx(st.border_width[1]);
        const h = @max(w.geom.h - top - ceilPx(st.border_width[2]), 0);
        const x = w.geom.w - right - bw;
        const half = @divTrunc(h, 2);
        out.up = .{ .x = x, .y = top, .w = bw, .h = half };
        out.down = .{ .x = x, .y = top + half, .w = bw, .h = h - half };
        out.content.w = @max(@min(out.content.w, x - out.content.x), 0);
    }
    if (dataOf(w).combo) {
        const bw = spinbox.buttonWidth(w, st);
        const top = f.y + ceilPx(st.border_width[0]);
        const x = f.x + f.w - ceilPx(st.border_width[1]) - bw;
        out.arrow = .{ .x = x, .y = top, .w = bw, .h = @max(f.y + f.h - top - ceilPx(st.border_width[2]), 0) };
        out.content.w = @max(@min(out.content.w, x - out.content.x), 0);
    }
    if (hasClass(w, "search")) {
        const side = paint.lineHeight(w.app, st.font);
        const y = out.content.y + @divTrunc(out.content.h - side, 2);
        out.icon = .{ .x = out.content.x, .y = y, .w = side, .h = side };
        out.content.x += side + icon_gap;
        out.content.w = @max(out.content.w - 2 * (side + icon_gap), 0);
        out.clear = .{ .x = out.content.x + out.content.w + icon_gap, .y = y, .w = side, .h = side };
    }
    return out;
}

pub fn measure(w: *Widget) geom.Size {
    const app = w.app;
    app.ensureStyle(w);
    const st = &w.style;
    const wd = options.get(w, "-width").value;
    var chars: i32 = 20;
    if (wd == .int and wd.int > 0) chars = @intCast(@min(wd.int, 10000));
    // A -width of 0 or less fits the text that the entry shows, as in Tk.
    const fit = wd == .int and wd.int <= 0;
    const text_w: i32 = if (fit) blk: {
        const t = shownText(w, app.it.alloc()) catch break :blk 0;
        break :blk paint.textSize(app, t, st.font).w;
    } else num.px(@as(i64, chars) * paint.zeroWidth(app, st.font));
    const ins = paint.insets(st);
    var extra: i32 = 0;
    if (dataOf(w).spin or dataOf(w).combo) extra += spinbox.buttonWidth(w, st);
    // The margin of a combobox is inside its window.
    var m: geom.Insets = .{};
    if (dataOf(w).combo) m = @import("../ttk/widgets.zig").marginOf(w);
    if (hasClass(w, "search")) extra += 2 * (paint.lineHeight(app, st.font) + icon_gap);
    return .{
        .w = num.add(@max(num.add(num.add(text_w, ins.horizontal()), extra), st.min_width), m.horizontal()),
        .h = num.add(@max(num.add(paint.lineHeight(app, st.font), ins.vertical()), st.min_height), m.vertical()),
    };
}

/// The text that the entry draws: the real text, or the show character repeated.
fn shownText(w: *const Widget, a: std.mem.Allocator) ![]const u8 {
    const d = dataOf(w);
    const show = slot(w, "-show") orelse return d.edit.text();
    if (!show.set or show.text.len == 0) return d.edit.text();
    const n = std.unicode.utf8ByteSequenceLength(show.text[0]) catch 1;
    const ch = show.text[0..@min(n, show.text.len)];
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < d.edit.len()) : (i += 1) try out.appendSlice(a, ch);
    return out.toOwnedSlice(a);
}

fn scaleOne(w: *Widget) ?*font_mod.Font {
    return w.app.fonts.get(w.style.font, 1) catch null;
}

/// The byte offset in the shown text of a character index.
fn shownByte(w: *const Widget, shown: []const u8, index: usize) usize {
    const d = dataOf(w);
    if (shown.ptr == d.edit.text().ptr and shown.len == d.edit.text().len) return d.edit.byteOf(index);
    const show = slot(w, "-show").?;
    const n = std.unicode.utf8ByteSequenceLength(show.text[0]) catch 1;
    return @min(index * @min(n, show.text.len), shown.len);
}

/// As in Tk, the scroll command runs after each change of the text and
/// of the command itself, also when the fractions stay the same.
fn rescroll(d: *Data) void {
    d.view.reported = .{ -1, -1 };
}

pub fn changed(w: *Widget) void {
    // An entry of a -width of 0 or less fits its text: a new text is a
    // new size.
    const wd = options.get(w, "-width").value;
    const fit = wd == .int and wd.int <= 0;
    w.invalidate(.{ .style = false, .measure = fit, .layout = false, .paint = true });
}

/// Turns the spell check on or off from `-spellcheck`. A change of the
/// option or of the language clears the cache.
fn syncSpell(w: *Widget) void {
    const d = dataOf(w);
    const on = if (slot(w, "-spellcheck")) |s| s.value == .boolean and s.value.boolean else false;
    spell_mod.set(w, &d.spell, on);
    if (d.spell) |s| s.clear(w.app.gpa);
    changed(w);
}

/// The wavy underline of each misspelled word of the text, with
/// `-spellcheck 1`. An entry that shows other characters (`-show`), or
/// that is disabled or readonly, has none.
fn paintSpelling(w: *Widget, b: *scene.Builder, st: anytype, shown: []const u8, run: *const shape.Run, x0: i32, base_y: i32, descent: i32) !void {
    const d = dataOf(w);
    const s = d.spell orelse return;
    if (!spell_mod.wanted(w, true)) return;
    if (slot(w, "-show")) |sh| if (sh.text.len > 0) return;
    const lang = if (slot(w, "-spelllanguage")) |l| l.text else "";
    const list = s.ranges(lang, shown) orelse return;
    if (list.len == 0) return;
    const color = w.app.styles.compute(w, "spelling-error", st, w.app.env).color;
    const y = base_y + @max(1, @divTrunc(descent, 3));
    for (list) |r| {
        if (@as(usize, r.start) + r.len > shown.len) continue;
        const a = x0 + run.caretX(shown, r.start);
        const e = x0 + run.caretX(shown, r.start + r.len);
        try spell_mod.underline(b, w.app.gpa, a, e, y, color);
    }
}

/// Sets the state bit of `:placeholder-shown` from the text and `-placeholder`.
fn syncPlaceholder(w: *Widget) void {
    const ph = slot(w, "-placeholder") orelse return;
    const shown = ph.text.len > 0 and dataOf(w).edit.len() == 0;
    if (shown == w.state.placeholder) return;
    w.state.placeholder = shown;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
}

fn withAlpha(c: geom.Color, opacity: f32) geom.Color {
    var out = c;
    out.a = @intFromFloat(@round(@as(f32, @floatFromInt(c.a)) * std.math.clamp(opacity, 0, 1)));
    return out;
}

/// The style of a part, with the hover and pressed bits of that part in
/// place of the bits of the widget.
pub fn partStyleAs(w: *Widget, part: []const u8, slot_anim: *paint.PartAnim, hover: bool, pressed: bool) style_mod.Style {
    const saved = w.state;
    defer w.state = saved;
    w.state.hover = hover;
    w.state.pressed = pressed;
    return paint.partStyle(w, part, slot_anim).style;
}

/// The width of the insert cursor, from `-insertwidth`.
fn insertWidth(w: *const Widget) i32 {
    const v = options.get(w, "-insertwidth").value;
    return if (v == .pixels) v.pixels else 2;
}

/// The x shift of the text for `-justify` in a field wider than the text.
/// A text that does not fit scrolls, so the shift is 0.
fn justifyShift(w: *const Widget, text_w: i32, content_w: i32, insw: i32) i32 {
    if (text_w + insw >= content_w) return 0;
    const j = options.get(w, "-justify").value;
    if (j != .justify) return 0;
    return switch (j.justify) {
        .left => 0,
        .center => @divTrunc(content_w - text_w, 2),
        .right => content_w - text_w - insw,
    };
}

fn paintEntry(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const shown_st = anim.shown(app, w);
    var box_st = shown_st.*;
    if (w.state.disabled) {
        if (setColor(w, "-disabledbackground")) |c| box_st.background = c;
        if (setColor(w, "-disabledforeground")) |c| box_st.color = c;
    } else if (w.state.readonly) {
        if (setColor(w, "-readonlybackground")) |c| box_st.background = c;
    }
    // A -relief of the script draws the bevel of Tk, which needs square
    // corners: the rounded box of the theme has one flat border.
    if (!w.class.ttk) if (slot(w, "-relief")) |rs| if (rs.set) {
        box_st.radius = .{ 0, 0, 0, 0 };
    };
    const st = &box_st;
    try paint.boxIn(w, b, st, try paint.highlightRing(w, b, st, frameRect(w)));
    const d = dataOf(w);
    const a = app.gpa;
    const ar = areas(w, st);
    if (d.spin) try spinbox.paintButtons(w, b, ar);
    if (ar.arrow) |r| try combobox.paintArrow(w, b, r, &d.arrow);
    if (ar.icon != null) try paintSearch(w, b, ar);
    const content = ar.content;
    if (content.w <= 0 or content.h <= 0) return;
    const shown = try shownText(w, a);
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return;
    const win_scale: f32 = b.scale;
    const pfont = try app.fonts.get(st.font, win_scale);
    const m = font_mod.Fonts.metrics(mfont);
    var run1 = try shape.shape(a, mfont, shown);
    defer run1.deinit(a);
    // The view: the text and the caret, in the content rectangle.
    const insw = insertWidth(w);
    const caret_byte = shownByte(w, shown, d.edit.caret);
    const caret_x = run1.caretX(shown, caret_byte);
    d.view.setSize(@floatFromInt(viewTotal(w, &run1, shown, content.w)), @floatFromInt(content.w));
    if (d.see) {
        // Keep the caret inside the content rectangle.
        d.see = false;
        const left: i32 = @intFromFloat(@round(d.view.pos));
        var to = left;
        if (caret_x - to > content.w - insw) to = caret_x - content.w + insw;
        if (caret_x - to < 0) to = caret_x;
        if (to != left) d.view.jump(@floatFromInt(to));
    }
    setUnits(w, &run1, shown, content.w);
    scroll.report(w, &d.view, "-xscrollcommand");
    // The line box is in the middle of the field; the text moves up by
    // `Metrics.lift`, so that its capitals are in the middle. The caret
    // and the selection fill the line box.
    const base_y = content.y + @divTrunc(content.h - m.line_height, 2) + m.ascent;
    const lift = m.lift - paint.centerRest(content.h - m.line_height);
    const x0 = content.x - num.pxRound(d.view.shown(w)) + justifyShift(w, run1.width, content.w, insw);
    // The placeholder fades in while the text is empty, and out when it is not.
    if (slot(w, "-placeholder")) |ph| if (ph.text.len > 0) {
        const ps = paint.partStyle(w, "placeholder", &d.ph);
        if ((d.edit.len() == 0 or ps.t < 1) and ps.style.opacity > 0) {
            // The part has the slant and the weight of its rules, so a
            // hint does not read as typed text (ztk#1965).
            var pdesc = st.font;
            pdesc.italic = ps.style.font.italic;
            pdesc.weight = ps.style.font.weight;
            const hfont = try app.fonts.get(pdesc, win_scale);
            var prun = try shape.shape(a, hfont, ph.text);
            defer prun.deinit(a);
            const color = setColor(w, "-placeholderforeground") orelse placeholderColor(w, ps.style.color);
            b.pushClip(content);
            defer b.popClip();
            // The hint starts after the caret, so the caret of an empty
            // field does not cover its first letter.
            const gap = insw + 1;
            try b.textLifted(app.atlas, &prun, content.x + gap, base_y, lift, withAlpha(color, ps.style.opacity));
        }
    };
    // A text that is too long for a readonly combobox ends with an
    // ellipsis, and the looks of Tk clip it, as Tk does. A view that a key or `xview` moved shows the text as it is.
    var fit_buf: [paint.ellipsis_max]u8 = undefined;
    const fitted = if (d.combo and w.state.readonly and !app.classic_look and run1.width > content.w and x0 == content.x)
        paint.fitLine(app, mfont, shown, content.w, &fit_buf)
    else
        shown;
    const cut = fitted.ptr != shown.ptr;
    if (cut) {
        const short = try shape.shape(a, mfont, fitted);
        run1.deinit(a);
        run1 = short;
    }
    var run = try shape.shape(a, pfont, fitted);
    defer run.deinit(a);
    const first_quad = b.scene.quads.items.len;
    defer scroll.paintDrag(w, b, &d.view, first_quad, 0) catch {};
    b.pushClip(content);
    defer b.popClip();
    const has_sel = d.edit.hasSelection();
    // The text of an input method shows at the caret, underlined: the
    // text after the caret moves right to make room for it.
    const ti = &app.text_input;
    if (ti.preedit_widget == w and ti.preedit.items.len > 0 and w.state.focus) {
        var prun = try shape.shape(a, pfont, ti.preedit.items);
        defer prun.deinit(a);
        var prun1 = try shape.shape(a, mfont, ti.preedit.items);
        defer prun1.deinit(a);
        const pw = prun1.width;
        // A composition past the right edge moves the text left until
        // it and the caret show (ztk#1884); the view of the entry stays.
        const shift = @min(0, content.x + content.w - (x0 + caret_x + pw + insw));
        const x0p = x0 + shift;
        const cx = x0p + caret_x;
        b.pushClip(.{ .x = content.x, .y = content.y, .w = @max(cx - content.x, 0), .h = content.h });
        try b.textLifted(app.atlas, &run, x0p, base_y, lift, st.color);
        b.popClip();
        b.pushClip(.{ .x = cx + pw, .y = content.y, .w = @max(content.x + content.w - cx - pw, 0), .h = content.h });
        try b.textLifted(app.atlas, &run, x0p + pw, base_y, lift, st.color);
        b.popClip();
        try b.textLifted(app.atlas, &prun, cx, base_y, lift, st.color);
        try b.box(.{ .x = cx, .y = base_y + @max(@divTrunc(m.descent, 2), 1), .w = pw, .h = 1 }, .{ .fill = st.color });
        const cc = setColor(w, "-insertbackground") orelse st.caret_color;
        const at = prun1.caretX(ti.preedit.items, @min(ti.preedit_caret, ti.preedit.items.len));
        try b.box(.{ .x = cx + at, .y = base_y - m.ascent, .w = insw, .h = m.line_height }, .{ .fill = cc });
        return;
    }
    if (has_sel) {
        // The boxes of the selection, from left to right: more than one
        // when it crosses a run of the other direction (ztk#2390).
        var spans: [16][2]i32 = undefined;
        var sel = [2]usize{ shownByte(w, shown, d.edit.sel_first), shownByte(w, shown, d.edit.sel_last) };
        // The ellipsis stands for the characters that do not show.
        if (cut) for (&sel) |*at| if (at.* > fitted.len - paint.ellipsis.len) {
            at.* = fitted.len;
        };
        const ns = run1.rangeSpans(fitted, sel[0], sel[1], &spans);
        const ss = app.styles.compute(w, "selection", st, app.env);
        var bg = ss.background;
        var fg = ss.color;
        if (setColor(w, "-selectbackground")) |c| bg = c;
        if (setColor(w, "-selectforeground")) |c| fg = c;
        const line_top = base_y - m.ascent;
        for (spans[0..ns]) |sp| {
            try b.box(.{ .x = x0 + sp[0], .y = line_top, .w = sp[1] - sp[0], .h = m.line_height }, .{ .fill = bg });
        }
        // The glyphs outside the selection, in the gaps between its boxes,
        // then the glyphs inside it.
        var prev = content.x;
        for (0..ns + 1) |k| {
            const end = if (k < ns) x0 + spans[k][0] else content.x + content.w;
            b.pushClip(.{ .x = prev, .y = content.y, .w = @max(end - prev, 0), .h = content.h });
            try b.textLifted(app.atlas, &run, x0, base_y, lift, st.color);
            b.popClip();
            if (k < ns) prev = @max(prev, x0 + spans[k][1]);
        }
        for (spans[0..ns]) |sp| {
            b.pushClip(.{ .x = x0 + sp[0], .y = content.y, .w = sp[1] - sp[0], .h = content.h });
            try b.textLifted(app.atlas, &run, x0, base_y, lift, fg);
            b.popClip();
        }
    } else {
        try b.textLifted(app.atlas, &run, x0, base_y, lift, st.color);
    }
    try paintSpelling(w, b, st, shown, &run1, x0, base_y, m.descent);
    if (w.state.focus and isNormal(w) and d.caret_on) {
        const cc = setColor(w, "-insertbackground") orelse st.caret_color;
        try b.box(.{ .x = x0 + caret_x, .y = base_y - m.ascent, .w = insw, .h = m.line_height }, .{ .fill = cc });
    }
}

/// The search mark (a lens) and the clear button (a cross) of the `search` style.
fn paintSearch(w: *Widget, b: *scene.Builder, ar: Areas) !void {
    const app = w.app;
    const d = dataOf(w);
    var sh: path.Shape = .{};
    defer sh.deinit(app.gpa);
    const ist = paint.partStyle(w, "icon", &d.icon).style;
    const r = ar.icon.?;
    const fx: f32 = @floatFromInt(r.x);
    const fy: f32 = @floatFromInt(r.y);
    const s: f32 = @floatFromInt(r.w);
    const lw = @max(s / 10, 1.25);
    // The ring of the lens as a closed line of short segments, and the handle.
    const cx = fx + s * 0.42;
    const cy = fy + s * 0.42;
    const rad = s * 0.24;
    var pts: [25]path.Pt = undefined;
    for (&pts, 0..) |*p, i| {
        const t = @as(f32, @floatFromInt(i)) / 24 * std.math.tau;
        p.* = .{ .x = cx + rad * @cos(t), .y = cy + rad * @sin(t) };
    }
    try sh.stroke(app.gpa, &pts, lw, true);
    try sh.stroke(app.gpa, &.{ .{ .x = cx + rad * 0.72, .y = cy + rad * 0.72 }, .{ .x = fx + s * 0.8, .y = fy + s * 0.8 } }, lw * 1.2, true);
    try paint.fillShape(b, &sh, ist.color, ist.opacity);
    if (d.edit.len() == 0) return;
    const c = ar.clear.?;
    const cst = partStyleAs(w, "clear", &d.clear, d.hover_clear, false);
    try paint.styledBox(b, c, &cst);
    var x: path.Shape = .{};
    defer x.deinit(app.gpa);
    const qx: f32 = @floatFromInt(c.x);
    const qy: f32 = @floatFromInt(c.y);
    const q: f32 = @floatFromInt(c.w);
    try x.stroke(app.gpa, &.{ .{ .x = qx + q * 0.34, .y = qy + q * 0.34 }, .{ .x = qx + q * 0.66, .y = qy + q * 0.66 } }, lw, true);
    try x.stroke(app.gpa, &.{ .{ .x = qx + q * 0.66, .y = qy + q * 0.34 }, .{ .x = qx + q * 0.34, .y = qy + q * 0.66 } }, lw, true);
    try paint.fillShape(b, &x, cst.color, cst.opacity);
}

// ---- The caret timer ----

fn cancelTimer(w: *Widget, d: *Data) void {
    if (d.timer) |id| _ = w.app.loop.cancel(id);
    d.timer = null;
}

fn timeOption(w: *const Widget, comptime name: []const u8, default: i64) i64 {
    const v = options.get(w, name).value;
    return if (v == .int) v.int else default;
}

fn blink(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const d = dataOf(w);
    d.timer = null;
    if (!w.state.focus or !isNormal(w)) return;
    d.caret_on = !d.caret_on;
    changed(w);
    // The next blink counts from the time that this one was due, so a late call does not drift.
    armTimer(w, d, d.due_us);
}

fn armTimer(w: *Widget, d: *Data, from_us: ?i64) void {
    cancelTimer(w, d);
    // `teardown` removed the timer of a deleted widget. No new timer starts.
    if (!w.alive() or !w.state.focus or !isNormal(w)) return;
    const off = timeOption(w, "-insertofftime", 300);
    if (off <= 0) return;
    const interval = (if (d.caret_on) timeOption(w, "-insertontime", 600) else off) *| 1000;
    const clock = w.app.loop.clock;
    const now = clock.now(clock.ctx);
    d.due_us = (from_us orelse now) +| interval;
    d.timer = w.app.loop.addNativeWeak(@max(d.due_us -| now, 0), blink, w) catch null;
}

/// Moves the view to the start of the text, wherever the caret is.
pub fn showStart(w: *Widget) void {
    const d = dataOf(w);
    d.see = false;
    d.view.jump(0);
    changed(w);
}

/// Shows the caret and starts the on time again.
pub fn restartCaret(w: *Widget) void {
    const d = dataOf(w);
    d.see = true;
    d.caret_on = true;
    armTimer(w, d, null);
    changed(w);
}

// ---- Indexes ----

fn indexAtX(w: *Widget, x: i32) usize {
    const d = dataOf(w);
    const a = w.app.gpa;
    w.app.ensureStyle(w);
    const shown = shownText(w, a) catch return d.edit.caret;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return d.edit.caret;
    var run = shape.shape(a, mfont, shown) catch return d.edit.caret;
    defer run.deinit(a);
    const content = areas(w, &w.style).content;
    const shift = justifyShift(w, run.width, content.w, insertWidth(w));
    // A point outside the text area counts as its nearest edge, as in
    // the entry of Tk. The ttk entry uses the point as it is.
    const cx = if (w.class.ttk) x else std.math.clamp(x, content.x, content.x + @max(content.w - 1, 0));
    const byte = run.indexAt(shown, cx - content.x + num.pxRound(d.view.pos) - shift);
    // Convert the byte offset in the shown text to a character index.
    var chars: usize = 0;
    for (shown[0..@min(byte, shown.len)]) |c| {
        if (c & 0xC0 != 0x80) chars += 1;
    }
    return chars;
}

/// The character that covers the point x, where `indexAtX` gives the
/// nearest gap: a double click selects the word of that character, as
/// the `@x` of Tk_ExposeIndex and EntryMouseSelect in Tk.
fn charAtX(w: *Widget, x: i32) usize {
    const idx = indexAtX(w, x);
    if (idx == 0) return 0;
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return idx;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return idx;
    var run = shape.shape(a, mfont, shown) catch return idx;
    defer run.deinit(a);
    const content = areas(w, &w.style).content;
    const shift = justifyShift(w, run.width, content.w, insertWidth(w));
    const gx = content.x + run.caretX(shown, shownByte(w, shown, idx)) - num.pxRound(d.view.pos) + shift;
    return if (x < gx) idx - 1 else idx;
}

/// The mode of a drag after a press: a double click selects by words
/// from the first word, as EntryMouseSelect of Tk.
var drag: struct { widget: ?*Widget = null, word: bool = false, first: usize = 0, last: usize = 0 } = .{};

/// Fails with the code `TK ENTRY WHAT` or `TK SPINBOX WHAT` of wish. A
/// ttk widget gives `TTK ENTRY INDEX` for a bad index, and `NONE` for
/// the other errors.
fn failKind(it: *ztcl.Interp, w: *const Widget, comptime what: []const u8, word: ?[]const u8, comptime fmt: []const u8, args: anytype) ztcl.Error {
    if (w.class.ttk) {
        if (comptime std.mem.eql(u8, what, "BAD_INDEX")) return options.failCode(it, "TTK ENTRY INDEX", word, fmt, args);
        return it.fail(fmt, args);
    }
    const code = if (dataOf(w).spin) "TK SPINBOX " ++ what else "TK ENTRY " ++ what;
    return options.failCode(it, code, word, fmt, args);
}

fn kind(w: *const Widget) []const u8 {
    // A ttk::spinbox names an entry index, as in wish.
    return if (dataOf(w).spin and !w.class.ttk) "spinbox" else "entry";
}

/// True when `text` is a name or the start of it.
fn startOf(text: []const u8, name: []const u8) bool {
    return text.len > 0 and std.mem.startsWith(u8, name, text);
}

pub fn parseIndex(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const d = dataOf(w);
    const text = try it.str(v);
    // Tk 9 reads the empty index as before the start, the first character
    // (TkGetIntForIndex of generic/tkObj.c at core-9-1-0). At Tcl 8.6 a
    // ttk entry reads it as the end, and a classic entry gives an error.
    if (text.len == 0 and it.tcl9()) return 0;
    if (text.len == 0 and w.class.ttk) return d.edit.len();
    // As in wish, a name can be short: `ins`, and `e` at 8.6. A ttk entry
    // has no index `anchor`.
    if (std.mem.eql(u8, text, "end") or (!it.tcl9() and startOf(text, "end"))) return d.edit.len();
    if (startOf(text, "insert")) return d.edit.caret;
    if (!w.class.ttk and startOf(text, "anchor")) return @min(d.edit.anchor, d.edit.len());
    // As in Tk, an index that starts with s needs a selection, and then
    // is sel.first or sel.last, or a start of 5 characters or more of one.
    if (!w.class.ttk and text.len > 0 and text[0] == 's') {
        if (!d.edit.hasSelection()) return failKind(it, w, "NO_SELECTION", null, "selection isn't in widget {s}", .{w.path});
        if (text.len >= 5 and std.mem.startsWith(u8, "sel.first", text)) return d.edit.sel_first;
        if (text.len >= 5 and std.mem.startsWith(u8, "sel.last", text)) return d.edit.sel_last;
        return failKind(it, w, "BAD_INDEX", null, "bad {s} index \"{s}\"", .{ kind(w), text });
    }
    // A ttk entry takes a start of 4 characters: `sel.` is sel.first.
    if (text.len >= 4 and (startOf(text, "sel.first") or startOf(text, "sel.last"))) {
        if (!d.edit.hasSelection()) return failKind(it, w, "NO_SELECTION", null, "selection isn't in widget {s}", .{w.path});
        return if (startOf(text, "sel.first")) d.edit.sel_first else d.edit.sel_last;
    }
    if (text.len > 1 and text[0] == '@') {
        const x = std.fmt.parseInt(i64, text[1..], 10) catch return failKind(it, w, "BAD_INDEX", null, "bad {s} index \"{s}\"", .{ kind(w), text });
        // A ttk entry gives the character under the point, and the first
        // character in view for a point left of the text area, as in
        // `wish`; its bindings find the nearest gap themselves.
        if (w.class.ttk) {
            w.app.ensureStyle(w);
            return charAtX(w, @max(num.px(x), areas(w, &w.style).content.x));
        }
        return indexAtX(w, num.px(x));
    }
    const n = std.fmt.parseInt(i64, text, 0) catch {
        // Tk 9.1 reads the index with TkGetIntForIndex, end being the
        // place after the last character: end-1 and an integer past 64
        // bits are indexes too.
        if (it.tcl9()) if (options.managedIndex9(text, @intCast(d.edit.len()))) |i| {
            if (i < 0) return 0;
            return @min(@as(usize, @intCast(i)), d.edit.len());
        };
        return failKind(it, w, "BAD_INDEX", null, "bad {s} index \"{s}\"", .{ kind(w), text });
    };
    if (n < 0) return 0;
    return @min(@as(usize, @intCast(n)), d.edit.len());
}

// ---- Validation ----

pub const Reason = enum { insert, delete, forced, focusin, focusout, button };
pub const Code = enum { ok, brk, err };

/// Sets `-validate` to `none`, as Tk does after an error or a loop.
fn validateOff(w: *Widget) void {
    const d = dataOf(w);
    d.mode = .none;
    const i = specIndex(w, "-validate") orelse return;
    if (w.opts[i].value == .word and w.opts[i].value.word == @backingInt(Mode.none)) return;
    options.setOne(w, w.app.it, i, "none", widget.Dirty.none) catch {};
}

/// Appends a value of a `%` field with backslashes where Tcl needs them
/// (Tk quotes the fields with `TCL_DONT_USE_BRACES`).
fn appendQuoted(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    if (s.len == 0) return out.appendSlice(a, "{}");
    for (s, 0..) |c, i| {
        switch (c) {
            '\n' => try out.appendSlice(a, "\\n"),
            '\t' => try out.appendSlice(a, "\\t"),
            '\r' => try out.appendSlice(a, "\\r"),
            0x0b => try out.appendSlice(a, "\\v"),
            0x0c => try out.appendSlice(a, "\\f"),
            ' ', '{', '}', '[', ']', '$', '"', '\\', ';' => {
                try out.append(a, '\\');
                try out.append(a, c);
            },
            '#' => {
                if (i == 0) try out.append(a, '\\');
                try out.append(a, c);
            },
            else => try out.append(a, c),
        }
    }
}

/// The `%` fields of `-validatecommand`, `-invalidcommand`, and the
/// `-command` of a spinbox, as `ExpandPercents` of Tk.
pub fn expand(w: *Widget, a: std.mem.Allocator, script: []const u8, change: []const u8, new: []const u8, index: i64, r: Reason) std.mem.Allocator.Error![]u8 {
    return expandAs(w, a, script, change, new, index, r, false);
}

/// `expand`; with `raw`, a field is its value with no quotes, for a word
/// of a list.
fn expandAs(w: *Widget, a: std.mem.Allocator, script: []const u8, change: []const u8, new: []const u8, index: i64, r: Reason, raw: bool) std.mem.Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var nb: [24]u8 = undefined;
    while (i < script.len) {
        const c = script[i];
        if (c != '%') {
            try out.append(a, c);
            i += 1;
            continue;
        }
        i += 1;
        var ch: []const u8 = "%";
        if (i < script.len) {
            const n = std.unicode.utf8ByteSequenceLength(script[i]) catch 1;
            ch = script[i..@min(i + n, script.len)];
            i += ch.len;
        }
        const s = field(w, ch, change, new, index, r, &nb);
        if (raw) try out.appendSlice(a, s) else try appendQuoted(a, &out, s);
    }
    return out.items;
}

/// The value of the field `%ch` of a validation (or of the `-command`
/// of a classic spinbox, `r` .button).
fn field(w: *Widget, ch: []const u8, change: []const u8, new: []const u8, index: i64, r: Reason, nb: *[24]u8) []const u8 {
    const d = dataOf(w);
    return if (r == .button) switch (ch[0]) {
        's' => d.edit.text(),
        'd' => change,
        'W' => w.path,
        else => ch,
    } else switch (ch[0]) {
        'd' => if (r == .insert) "1" else if (r == .delete) "0" else "-1",
        'i' => if (r == .insert or r == .delete) std.fmt.bufPrint(nb, "{d}", .{index}) catch "-1" else "-1",
        'P' => new,
        's' => d.edit.text(),
        'S' => change,
        'v' => validate_words[@backingInt(d.mode)],
        'V' => switch (r) {
            .insert, .delete => "key",
            .focusin => "focusin",
            .focusout => "focusout",
            .forced => "forced",
            .button => "all",
        },
        'W' => w.path,
        else => ch,
    };
}

/// Runs a script of `scriptOf`: a text, or a list that holds a command
/// value. An error is finished: its trace is in `last_info`.
fn evalValue(it: *ztcl.Interp, script: Value) ztcl.Error!Value {
    if (it.holdsCommandValue(script)) return it.evalScript(try it.heldScript(script)) catch |e| {
        if (e == error.TclError) try it.finishError();
        return e;
    };
    return it.eval(try it.str(script));
}

/// The script of a validation option: its text after `expand`, or, for a
/// command value of ztcl (ztk#2247), the list of the value with the fields
/// of each word replaced by their values, so the command gets its fields
/// in words, and no script text is parsed.
pub fn scriptOf(w: *Widget, a: std.mem.Allocator, sl: *const options.Slot, change: []const u8, new: []const u8, index: i64, r: Reason) std.mem.Allocator.Error!Value {
    const held = options.commandOf(sl) orelse return .{ .str = try expand(w, a, sl.text, change, new, index, r) };
    if (held != .list) return held;
    const items = held.list.items();
    const out = try a.alloc(Value, items.len);
    for (items, out, 0..) |x, *o, k| {
        o.* = x;
        if (k == 0 or x != .str or std.mem.indexOfScalar(u8, x.str, '%') == null) continue;
        o.* = .{ .str = try expandAs(w, a, x.str, change, new, index, r, true) };
    }
    return ztcl.value.newList(a, out);
}

/// Runs a script at the global level and gives its result. An error goes
/// to the background error handler from the event loop, after the command
/// of the script that edits, as in wish, and gives null.
fn evalGlobal(app: *App, script: Value) ?[]const u8 {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    const saved_result = it.result;
    it.frame = &it.global;
    it.ns = "";
    app.enter();
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
        it.result = saved_result;
        app.leave();
    }
    const v = evalValue(it, script) catch |e| {
        if (e == error.TclError) app.finishedError();
        return null;
    };
    const s = it.str(v) catch return null;
    return it.alloc().dupe(u8, s) catch null;
}

/// Sets or clears the state invalid of a ttk entry.
fn setInvalid(w: *Widget, on: bool) void {
    if (w.state.invalid == on) return;
    w.state.invalid = on;
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
}

/// `validate` of a ttk entry, as in wish: runs `-validatecommand` in each
/// mode, also `none`, and sets the state invalid when it gives false and
/// clears it when it gives true. An error of the script, or a result that
/// is not a boolean, is the error of `validate`: the state stays, and
/// `-validate` becomes `none`. `-invalidcommand` runs after false, before
/// the state changes, and its error has the same effect.
fn ttkRevalidate(w: *Widget, it: *ztcl.Interp) ztcl.Error!bool {
    const d = dataOf(w);
    const app = w.app;
    const a = it.alloc();
    const vcmd = slot(w, "-validatecommand").?;
    if (vcmd.text.len == 0) return true;
    const text = try a.dupe(u8, d.edit.text());
    const script = scriptOf(w, a, vcmd, "", text, -1, .forced) catch return error.TclError;
    d.validating = true;
    const res = evalGlobalErr(app, script) catch |e| {
        if (w.life != .dead) {
            d.validating = false;
            validateOff(w);
        }
        return e;
    };
    if (w.life == .dead) return false;
    d.validating = false;
    const ok = options.parseBool(res) orelse {
        validateOff(w);
        return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{res});
    };
    if (!ok) if (slot(w, "-invalidcommand")) |inv| if (inv.text.len > 0) {
        const s2 = scriptOf(w, a, inv, "", text, -1, .forced) catch return error.TclError;
        _ = evalGlobalErr(app, s2) catch |e| {
            if (w.life != .dead) validateOff(w);
            return e;
        };
        if (w.life == .dead) return false;
    };
    setInvalid(w, !ok);
    return ok;
}

/// `evalGlobal` that gives the error of the script to the caller.
fn evalGlobalErr(app: *App, script: Value) ztcl.Error![]const u8 {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    app.enter();
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
        app.leave();
    }
    const v = try evalValue(it, script);
    return try it.alloc().dupe(u8, try it.str(v));
}

/// Runs a script of a validation and gives its result, or null after an
/// error. The error of an edit of a ttk entry is the error of the command
/// that edits, as in wish: it stays in the result, and `var_failed` is
/// set. Each other error goes to the background error handler.
fn runValidation(w: *Widget, script: Value, r: Reason) ?[]const u8 {
    if (!(w.class.ttk and (r == .insert or r == .delete))) return evalGlobal(w.app, script);
    const res = evalGlobalErr(w.app, script) catch |e| {
        if (w.life != .dead and e == error.TclError) dataOf(w).var_failed = true;
        return null;
    };
    // An edit in the script can have failed with the error caught.
    if (w.life != .dead) {
        dataOf(w).var_failed = false;
        dataOf(w).answer = res;
    }
    return res;
}

/// The error of a `-validatecommand` whose result is not a boolean.
fn notBoolean(w: *Widget, res: []const u8, r: Reason) void {
    const e = w.app.it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{res});
    if (w.class.ttk and (r == .insert or r == .delete)) {
        if (e == error.TclError) dataOf(w).var_failed = true;
        return;
    }
    w.app.backgroundError(e);
}

/// Gives the error of the last edit: a trace of `-textvariable`, or the
/// validation of a ttk entry. The message is in the result already.
pub fn checkEdit(w: *Widget) ztcl.Error!void {
    if (w.life != .dead and dataOf(w).var_failed) return error.TclError;
}

/// `checkEdit` after the delete of a selection that new text replaces. A
/// classic entry inserts the text also after an error of the delete, and
/// only an error of the insert counts, as in wish.
fn checkReplace(w: *Widget) ztcl.Error!void {
    if (w.class.ttk) return checkEdit(w);
    try dropError(w);
}

/// Ends the error of the last edit with no report, as `catch` does. In
/// wish the bindings of a paste, of `<<Clear>>`, and of a cut of a ttk
/// entry catch the error of their edit.
fn dropError(w: *Widget) ztcl.Error!void {
    if (w.life == .dead or !dataOf(w).var_failed) return;
    dataOf(w).var_failed = false;
    try w.app.it.finishError();
}

/// The result of `set` of a ttk combobox or spinbox: empty, or the error
/// text of a trace of `-textvariable` that failed, which is no error of the
/// command, as in wish.
pub fn setCommand(w: *Widget, value: []const u8) ztcl.Error!Value {
    const it = w.app.it;
    dataOf(w).var_failed = false;
    valueChanged(w, value);
    if (w.life == .dead or !dataOf(w).var_failed) return Value.empty;
    const text = try it.alloc().dupe(u8, try it.str(it.result));
    try dropError(w);
    return .{ .str = text };
}

/// `EntryValidateChange` of Tk: runs `-validatecommand` for a change and
/// `-invalidcommand` when the change is not valid.
pub fn validateChange(w: *Widget, change: []const u8, new: []const u8, index: i64, r: Reason) Code {
    const d = dataOf(w);
    const app = w.app;
    const var_validate = d.validate_var;
    const vcmd = slot(w, "-validatecommand").?;
    if (vcmd.text.len == 0 or d.mode == .none) {
        if (d.validating) d.validate_abort = true;
        return if (var_validate) .err else .ok;
    }
    if (d.validating) {
        // An edit of a ttk entry in its own validation script is made
        // with no validation, and validation stays on, as in wish.
        if (w.class.ttk) return .ok;
        validateOff(w);
        // A classic entry keeps its text when the variable changes in a
        // validation, as in wish.
        if (var_validate) d.validate_abort = true;
        return if (var_validate) .err else .ok;
    }
    d.validating = true;
    const a = app.it.alloc();
    var code: Code = .err;
    if (scriptOf(w, a, vcmd, change, new, index, r)) |script| {
        if (runValidation(w, script, r)) |res| {
            if (w.life == .dead) return .err;
            if (options.parseBool(res)) |ok| {
                code = if (ok) .ok else .brk;
            } else notBoolean(w, res, r);
        }
    } else |_| {}
    if (w.life == .dead) return .err;
    if (d.mode == .none or (!var_validate and d.validate_var)) code = .err;
    if (code == .err) {
        validateOff(w);
    } else if (code == .brk) {
        if (var_validate) {
            validateOff(w);
        } else if (slot(w, "-invalidcommand")) |inv| if (inv.text.len > 0) {
            if (scriptOf(w, a, inv, change, new, index, r)) |script| {
                if (runValidation(w, script, r) == null) {
                    code = .err;
                    if (w.life != .dead) validateOff(w);
                }
            } else |_| {}
        };
    }
    if (w.life == .dead) return .err;
    d.validating = false;
    return code;
}

/// `EntrySetValue` of Tk: a forced validation, then the new text. The
/// text is set also when the validation fails, except in a validation
/// that runs.
pub fn setValue(w: *Widget, value: []const u8) void {
    const d = dataOf(w);
    // A ttk entry does not validate a change of its variable, as in
    // wish: an app can write the variable in its -validatecommand.
    if (w.class.ttk) return setText(w, value);
    if (d.validate_var) {
        d.validate_abort = true;
    } else {
        const copy = w.app.it.alloc().dupe(u8, value) catch return;
        d.validate_var = true;
        _ = validateChange(w, "", copy, -1, .forced);
        if (w.life == .dead) return;
        d.validate_var = false;
        return setText(w, copy);
    }
    setText(w, value);
}

fn setText(w: *Widget, value: []const u8) void {
    const d = dataOf(w);
    if (d.validate_abort) {
        d.validate_abort = false;
        return;
    }
    const e = &d.edit;
    const f = e.sel_first;
    const l = e.sel_last;
    const had = e.hasSelection();
    e.setText(value) catch return;
    d.edits +%= 1;
    // Tk keeps the part of the selection inside the new text.
    if (had and f < e.len()) e.select(f, @min(l, e.len()));
    syncPlaceholder(w);
    // A new value keeps the view, as in Tk, which only keeps the view
    // inside the text.
    rescroll(d);
    changed(w);
}

/// `EntryValueChanged` of Tk: sets the text and writes the variable.
pub fn valueChanged(w: *Widget, value: []const u8) void {
    setValue(w, value);
    if (w.life == .dead) return;
    writeVar(w);
}

fn mayValidate(d: *const Data, keys: bool) bool {
    return switch (d.mode) {
        .all => true,
        .key => keys,
        else => false,
    };
}

/// `EntryInsertChars` of Tk, with the validation of a key.
/// `-autocorrect 1`: replaces the word before the caret with the
/// correction of the platform, as the part of the edit of a typed
/// separator (ztk#1075).
fn autocorrect(w: *Widget) void {
    const e = &dataOf(w).edit;
    const gpa = w.app.gpa;
    const word = spell_mod.wordBefore(e.text()[0..e.byteOf(e.caret)]);
    const fixed = spell_mod.correction(w, word, gpa) orelse return;
    defer gpa.free(fixed);
    const n = std.unicode.utf8CountCodepoints(word) catch return;
    const first = e.caret - n;
    deleteChars(w, first, e.caret);
    if (w.life == .dead) return;
    insertChars(w, first, fixed);
}

pub fn insertChars(w: *Widget, index: usize, text: []const u8) void {
    const d = dataOf(w);
    if (text.len == 0) return;
    const e = &d.edit;
    const at = @min(index, e.len());
    if (mayValidate(d, true)) {
        const a = w.app.it.alloc();
        const b = e.byteOf(at);
        const new = std.mem.concat(a, u8, &.{ e.text()[0..b], text, e.text()[b..] }) catch return;
        const edits = d.edits;
        if (validateChange(w, text, new, @intCast(at), .insert) != .ok) return;
        if (w.life == .dead or d.edits != edits) return;
    }
    e.insert(at, text) catch return;
    d.edits +%= 1;
    rescroll(d);
    syncPlaceholder(w);
    writeVar(w);
    if (w.life == .dead) return;
    restartCaret(w);
}

/// `EntryDeleteChars` of Tk: deletes [first, last), with the validation of a key.
pub fn deleteChars(w: *Widget, first: usize, last: usize) void {
    const d = dataOf(w);
    const e = &d.edit;
    const a0 = @min(first, e.len());
    const b0 = @min(@max(last, a0), e.len());
    if (a0 == b0) return;
    if (mayValidate(d, true)) {
        const a = w.app.it.alloc();
        const ba = e.byteOf(a0);
        const bb = e.byteOf(b0);
        const gone = a.dupe(u8, e.text()[ba..bb]) catch return;
        const new = std.mem.concat(a, u8, &.{ e.text()[0..ba], e.text()[bb..] }) catch return;
        const edits = d.edits;
        if (validateChange(w, gone, new, @intCast(a0), .delete) != .ok) return;
        if (w.life == .dead or d.edits != edits) return;
    }
    e.delete(a0, b0);
    d.edits +%= 1;
    rescroll(d);
    syncPlaceholder(w);
    writeVar(w);
    if (w.life == .dead) return;
    restartCaret(w);
}

/// Replaces [first, last) by `text` as one change of the user: one
/// validation with the full new value, and one step of undo. False when
/// the validation refuses it.
pub fn replaceChars(w: *Widget, first: usize, last: usize, text: []const u8) bool {
    const d = dataOf(w);
    const e = &d.edit;
    const a0 = @min(first, e.len());
    const b0 = @min(@max(last, a0), e.len());
    if (a0 == b0 and text.len == 0) return true;
    const a = w.app.it.alloc();
    const new_text = a.dupe(u8, text) catch return false;
    if (mayValidate(d, true)) {
        const old = e.text();
        const ba = e.byteOf(a0);
        const bb = e.byteOf(b0);
        const gone = a.dupe(u8, old[ba..bb]) catch return false;
        const new = std.mem.concat(a, u8, &.{ old[0..ba], new_text, old[bb..] }) catch return false;
        const r: Reason = if (new_text.len > 0) .insert else .delete;
        d.var_failed = false;
        const code = validateChange(w, if (r == .insert) new_text else gone, new, @intCast(a0), r);
        if (w.life == .dead or code != .ok) return false;
        // The script of the validation changed the text.
        if (!std.mem.eql(u8, e.text(), std.mem.concat(a, u8, &.{ new[0..ba], gone, new[ba + new_text.len ..] }) catch return false)) return false;
    }
    record(w, false);
    e.delete(a0, b0);
    e.insert(a0, new_text) catch {};
    e.moveTo(a0 + (std.unicode.utf8CountCodepoints(new_text) catch 0), false);
    rescroll(d);
    syncPlaceholder(w);
    writeVar(w);
    if (w.life == .dead) return true;
    d.see = true;
    restartCaret(w);
    return true;
}

// ---- Undo (ztk) ----

const undo_limit = 100;

fn snap(w: *Widget) ?Snap {
    const d = dataOf(w);
    const t = w.app.gpa.dupe(u8, d.edit.text()) catch return null;
    return .{ .text = t, .caret = d.edit.caret };
}

/// Keeps the text before a change by the user. A run of typed text is one step.
fn record(w: *Widget, typing: bool) void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    if (d.spell) |s| s.edited();
    if (typing and d.typing) return;
    d.typing = typing;
    const s = snap(w) orelse return;
    if (d.undo.items.len >= undo_limit) {
        gpa.free(d.undo.items[0].text);
        _ = d.undo.orderedRemove(0);
    }
    d.undo.append(gpa, s) catch gpa.free(s.text);
    freeSnaps(gpa, &d.redo);
}

/// A change by a script ends the history of the user.
pub fn forgetHistory(w: *Widget) void {
    const d = dataOf(w);
    freeSnaps(w.app.gpa, &d.undo);
    freeSnaps(w.app.gpa, &d.redo);
    d.typing = false;
}

fn undoStep(w: *Widget, redo: bool) void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const from = if (redo) &d.redo else &d.undo;
    const to = if (redo) &d.undo else &d.redo;
    const s = from.pop() orelse return;
    defer gpa.free(s.text);
    if (snap(w)) |cur| to.append(gpa, cur) catch gpa.free(cur.text);
    d.typing = false;
    valueChanged(w, s.text);
    if (w.life == .dead) return;
    d.edit.moveTo(s.caret, false);
    restartCaret(w);
}

// ---- Widget subcommands ----

/// The result of `insert` and `delete`: the error of the edit, or the answer
/// of the validation of a ttk entry. `before` is the answer of the command
/// around this one, when a script of that command runs this one.
fn editResult(w: *Widget, before: []const u8) ztcl.Error!Value {
    if (w.life == .dead) return Value.empty;
    const d = dataOf(w);
    const mine = d.answer;
    d.answer = before;
    try checkEdit(w);
    return .{ .str = mine };
}

pub fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const sub = try it.str(argv[1]);
    const d = dataOf(w);
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "xview")) return try xview(w, it, argv);
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len != 2) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} get\"", .{w.path});
        return .{ .str = try a.dupe(u8, d.edit.text()) };
    }
    if (std.mem.eql(u8, sub, "insert")) {
        if (argv.len != 4) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} insert index text\"", .{w.path});
        const index = try parseIndex(w, it, argv[2]);
        if (!isNormal(w)) return Value.empty;
        forgetHistory(w);
        d.var_failed = false;
        const answer = d.answer;
        d.answer = "";
        // The command keeps the view, as in `wish`: only an edit of the
        // user brings the cursor into view.
        const see = d.see;
        const left = leftIndex(w);
        const text = try a.dupe(u8, try it.str(argv[3]));
        insertChars(w, index, text);
        if (w.life != .dead) {
            d.see = see;
            // The first character in view stays in view: an insert before
            // it moves it right, as in `wish` (entry-7.9 of Tk).
            if (left > index) keepLeft(w, left + (std.unicode.utf8CountCodepoints(text) catch 0));
        }
        return try editResult(w, answer);
    }
    if (std.mem.eql(u8, sub, "delete")) {
        if (argv.len != 3 and argv.len != 4) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} delete firstIndex ?lastIndex?\"", .{w.path});
        const first = try parseIndex(w, it, argv[2]);
        const last = if (argv.len == 4) try parseIndex(w, it, argv[3]) else first + 1;
        if (!isNormal(w)) return Value.empty;
        forgetHistory(w);
        d.var_failed = false;
        const answer = d.answer;
        d.answer = "";
        const see = d.see;
        const left = leftIndex(w);
        deleteChars(w, first, last);
        if (w.life != .dead) {
            d.see = see;
            // A delete before the first character in view moves it left,
            // and a delete that covers it makes the first deleted place
            // the first in view, as in `wish` (entry-8.15 to 8.17 of Tk).
            if (last > first and left > first) keepLeft(w, if (left >= last) left - (last - first) else first);
        }
        return try editResult(w, answer);
    }
    if (std.mem.eql(u8, sub, "icursor")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} icursor pos\"", .{w.path});
        d.edit.caret = try parseIndex(w, it, argv[2]);
        restartCaret(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "index")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} index string\"", .{w.path});
        return .{ .int = @intCast(try parseIndex(w, it, argv[2])) };
    }
    if (std.mem.eql(u8, sub, "selection")) return try selection(w, it, argv);
    if (std.mem.eql(u8, sub, "bbox")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} bbox index\"", .{w.path});
        var index = try parseIndex(w, it, argv[2]);
        if (index == d.edit.len() and index > 0) index -= 1;
        w.app.ensureStyle(w);
        syncView(w);
        const content = areas(w, &w.style).content;
        const left = num.pxRound(d.view.pos);
        var x0 = indexX(w, index);
        var x1 = if (index < d.edit.len()) indexX(w, index + 1) else x0;
        // In text with a run from right to left, the cursor places of a
        // character and the next one can be at two ends of a run: the box
        // comes from the glyph of the character (ztk#1036).
        if (charBox(w, index)) |b| {
            x0 = b[0];
            x1 = b[1];
        }
        const lh = paint.lineHeight(w.app, w.style.font);
        // Before a map the widget is 1 by 1, as in Tk: a classic entry
        // centers the line in that height, so y is below 0, and the text
        // area of a ttk entry falls to the origin.
        const unmapped = w.geom.h <= 1;
        const ox = if (unmapped and w.class.ttk) 0 else content.x;
        const y = if (!unmapped) content.y + @divTrunc(content.h - lh, 2) else if (w.class.ttk) 0 else @divTrunc(w.geom.h - lh, 2);
        const shift = justifyShift(w, indexX(w, d.edit.len()), content.w, insertWidth(w));
        // In a run from right to left the cursor place of the next
        // character is at the left edge of this one.
        return try ztcl.value.newList(a, &.{ .{ .int = ox + @min(x0, x1) - left + shift }, .{ .int = y }, .{ .int = @as(i32, @intCast(@abs(x1 - x0))) }, .{ .int = lh } });
    }
    if (std.mem.eql(u8, sub, "scan")) {
        if (argv.len != 4) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} scan mark|dragto x\"", .{w.path});
        const opt = try it.str(argv[2]);
        const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -1000000, 1000000));
        if (opt.len > 0 and std.mem.startsWith(u8, "mark", opt)) {
            d.scan_x = x;
            d.scan_pos = d.view.pos;
        } else if (opt.len > 0 and std.mem.startsWith(u8, "dragto", opt)) {
            // Tk moves the view 10 times the distance of the pointer.
            w.app.ensureStyle(w);
            syncView(w);
            d.see = false;
            d.view.jump(d.scan_pos - 10 * @as(f64, @floatFromInt(x - d.scan_x)));
            scroll.report(w, &d.view, "-xscrollcommand");
            changed(w);
        } else return options.failCode(it, "TCL LOOKUP INDEX {scan option}", opt, "bad scan option \"{s}\": must be {s}", .{ opt, if (it.tcl9()) "dragto or mark" else "mark or dragto" });
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "validate")) {
        if (argv.len != 2) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} validate\"", .{w.path});
        if (w.class.ttk) return .{ .int = @intFromBool(try ttkRevalidate(w, it)) };
        // Tk validates in the mode `all` and then gives the mode back.
        const saved = d.mode;
        d.mode = .all;
        const code = validateChange(w, "", try a.dupe(u8, d.edit.text()), -1, .forced);
        if (w.life != .dead and d.mode != .none) d.mode = saved;
        return .{ .int = @intFromBool(code == .ok) };
    }
    return null;
}

fn selection(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    if (argv.len < 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} selection option {s}\"", .{ w.path, if (w.class.ttk) "?arg ...?" else "?index?" });
    const opt = try it.str(argv[2]);
    const e = &d.edit;
    const names = if (d.spin) "adjust, clear, element, from, present, range, or to" else "adjust, clear, from, present, range, or to";
    if (std.mem.eql(u8, opt, "present")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} selection present\"", .{w.path});
        return .{ .int = @intFromBool(e.hasSelection()) };
    }
    if (d.spin and !w.class.ttk and std.mem.eql(u8, opt, "element")) return spinbox.selectionElement(w, it, argv);
    // A ttk entry has only clear, present, and range, as in Tk.
    const known: []const []const u8 = if (w.class.ttk) &.{ "clear", "range" } else &.{ "adjust", "clear", "from", "range", "to" };
    var found = false;
    for (known) |k| if (std.mem.eql(u8, opt, k)) {
        found = true;
    };
    if (!found) {
        const prefix = if (opt.len == 0) "ambiguous" else "bad";
        if (w.class.ttk) return options.failCode(it, "TCL LOOKUP INDEX command", opt, "{s} command \"{s}\": must be clear, present, or range", .{ prefix, opt });
        return options.failCode(it, "TCL LOOKUP INDEX {selection option}", opt, "{s} selection option \"{s}\": must be {s}", .{ prefix, opt, names });
    }
    // A disabled classic entry does not read the words after the option,
    // as in wish.
    if (w.state.disabled and !w.class.ttk) return Value.empty;
    if (std.mem.eql(u8, opt, "clear")) {
        if (argv.len != 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} selection clear\"", .{w.path});
        if (w.state.disabled) return Value.empty;
        e.clearSelection();
        changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, opt, "range")) {
        if (argv.len != 5) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} selection range start end\"", .{w.path});
        // wish reads the end first, so a bad end is the error.
        const b1 = try parseIndex(w, it, argv[4]);
        const a1 = try parseIndex(w, it, argv[3]);
        if (w.state.disabled) return Value.empty;
        e.select(a1, b1);
        changed(w);
        exportSel(w);
        return Value.empty;
    }
    if (argv.len != 4) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} selection {s} index\"", .{ w.path, opt });
    const index = try parseIndex(w, it, argv[3]);
    if (std.mem.eql(u8, opt, "from")) {
        e.anchor = index;
        return Value.empty;
    }
    if (std.mem.eql(u8, opt, "adjust") and e.hasSelection()) {
        // The end of the selection nearer to the index moves, and the other end is the anchor.
        const half1 = (e.sel_first + e.sel_last) / 2;
        const half2 = (e.sel_first + e.sel_last + 1) / 2;
        if (index < half1) e.anchor = e.sel_last else if (index > half2) e.anchor = e.sel_first;
    }
    selectTo(w, index);
    return Value.empty;
}

/// `EntrySelectTo` of Tk: the selection from the anchor to the index.
fn selectTo(w: *Widget, index: usize) void {
    const e = &dataOf(w).edit;
    if (e.anchor > e.len()) e.anchor = e.len();
    if (e.anchor <= index) e.select(e.anchor, index) else e.select(index, e.anchor);
    changed(w);
    exportSel(w);
}

/// A selection of an entry with `-exportselection` makes it the owner of
/// PRIMARY (`selection own` of src/library/tk.tcl), with
/// `::ztk::priv::sel::entryFetch` as its handler and `entryLost` (it
/// clears the selection) as the command of the loss. The call returns at
/// once when the entry owns PRIMARY.
fn exportSel(w: *Widget) void {
    if (!dataOf(w).edit.hasSelection()) return;
    const ex = slot(w, "-exportselection") orelse return;
    if (!(ex.value == .boolean and ex.value.boolean)) return;
    const it = w.app.it;
    if (@import("../clipboard.zig").ownsPrimary(w)) return;
    const a = w.app.gpa;
    const script = std.fmt.allocPrint(a, "selection own -command {{::ztk::priv::sel::entryLost {{{s}}}}} {{{s}}}; selection handle {{{s}}} {{::ztk::priv::sel::entryFetch {{{s}}}}}", .{ w.path, w.path, w.path, w.path }) catch return;
    defer a.free(script);
    _ = it.eval(script) catch {};
}

/// `xview ?index?`, `xview moveto f`, and `xview scroll n units|pages`.
/// As in Tk, the view goes by whole characters: a unit is a character,
/// and the fractions count characters. `moveto` rounds to the nearest
/// character. A page of a ttk entry is the characters in view; a page
/// of a classic entry is 2 fewer (entry-3.73 and ttk entry-3.6 of Tk).
/// `scroll N pixels` and a fraction of a unit, of a touchpad, go by
/// pixels.
fn xview(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    w.app.ensureStyle(w);
    syncView(w);
    // A view that a script sets stays until the caret moves again.
    d.see = false;
    if (argv.len >= 4) {
        const op = scroll.viewOp(try it.str(argv[2]));
        // While a thumb drags the view, the render thread moves the text
        // with the pointer, so `moveto` goes by pixels.
        if (std.mem.eql(u8, op, "moveto") and argv.len == 4 and !scroll.dragged(w)) {
            const t = try it.str(argv[3]);
            const f = std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.fail("expected floating-point number but got \"{s}\"", .{t});
            if (!std.math.isFinite(f)) return it.fail("expected floating-point number but got \"{s}\"", .{t});
            var cm = charMap(w) orelse return Value.empty;
            defer cm.deinit(w.app.gpa);
            const n: f64 = @floatFromInt(cm.count());
            setLeft(w, &cm, @intFromFloat(@floor(std.math.clamp(f, 0, 1) * n + 0.5)));
            return Value.empty;
        }
        if (std.mem.eql(u8, op, "scroll") and argv.len == 5) {
            const t = try it.str(argv[3]);
            const what = try it.str(argv[4]);
            const units = what.len > 0 and std.mem.startsWith(u8, "units", what);
            const pages = what.len > 0 and std.mem.startsWith(u8, "pages", what);
            const k = std.fmt.parseInt(i64, std.mem.trim(u8, t, " "), 10) catch null;
            if ((units or pages) and k != null) {
                var cm = charMap(w) orelse return Value.empty;
                defer cm.deinit(w.app.gpa);
                const left = cm.leftOf(d.view.pos);
                const vis: i64 = @intCast(cm.visible(left));
                const page: i64 = if (w.class.ttk) @max(vis, 1) else @max(vis - 2, 1);
                const to = @as(i64, @intCast(left)) +| (k.? *| if (pages) page else 1);
                setLeft(w, &cm, @intCast(@max(to, 0)));
                return Value.empty;
            }
        }
    }
    const content = areas(w, &w.style).content;
    const unit: f64 = @floatFromInt(@max(paint.zeroWidth(w.app, w.style.font), 1));
    const steps: scroll.Steps = .{ .unit = unit, .page = @max(@as(f64, @floatFromInt(content.w)) - unit, unit) };
    if (try scroll.command(w, it, argv, &d.view, steps, true)) |v| {
        if (argv.len > 2) {
            syncView(w);
            scroll.report(w, &d.view, "-xscrollcommand");
        }
        return v;
    }
    if (argv.len != 3) return it.fail("unknown option \"{s}\": must be moveto or scroll", .{try it.str(argv[2])});
    // `xview index`: the character goes to the left edge.
    const index = try parseIndex(w, it, argv[2]);
    var cm = charMap(w) orelse return Value.empty;
    defer cm.deinit(w.app.gpa);
    setLeft(w, &cm, index);
    return Value.empty;
}

/// The caret stops of the shown text in the content area: the x of
/// each character and of the end, from the start of the text, in
/// logical pixels. The view of Tk counts in these characters.
const CharMap = struct {
    xs: []i32,
    /// The width of the content area.
    width: i32,
    /// The room that the end keeps for the caret: a ttk entry scrolls
    /// so that the caret after the last character shows (ttk entry-3.3).
    room: i32,
    /// A classic entry: with no room, the view shows one character.
    one: bool = false,

    fn deinit(m: *CharMap, gpa: std.mem.Allocator) void {
        gpa.free(m.xs);
    }

    fn count(m: *const CharMap) usize {
        return m.xs.len - 1;
    }

    /// The first character at or after the offset `pos` of the view.
    fn leftOf(m: *const CharMap, pos: f64) usize {
        const p: i32 = @intFromFloat(@round(pos));
        var i: usize = 0;
        while (i < m.count() and m.xs[i] < p) i += 1;
        return i;
    }

    /// The characters from `left` that the content area shows whole. A
    /// classic entry with no room shows one, as Tk does.
    fn visible(m: *const CharMap, left: usize) usize {
        if (m.width <= 0) return if (m.one and left < m.count()) 1 else 0;
        var k: usize = 0;
        while (left + k < m.count() and m.xs[left + k + 1] - m.xs[left] <= m.width) k += 1;
        return k;
    }

    /// The largest left character: the end of the text, with its room,
    /// is in view.
    fn maxLeft(m: *const CharMap) usize {
        const n = m.count();
        var l: usize = 0;
        while (l < n and m.xs[n] - m.xs[l] + m.room > m.width) l += 1;
        return l;
    }

    fn fractions(m: *const CharMap, pos: f64) [2]f64 {
        const n = m.count();
        if (n == 0) return .{ 0, 1 };
        if (m.width <= 0 and !m.one) {
            const f = @as(f64, @floatFromInt(m.leftOf(pos))) / @as(f64, @floatFromInt(n));
            return .{ f, f };
        }
        const left = m.leftOf(pos);
        const nf: f64 = @floatFromInt(n);
        return .{ @as(f64, @floatFromInt(left)) / nf, @as(f64, @floatFromInt(@min(left + m.visible(left), n))) / nf };
    }
};

fn charMapOf(w: *Widget, run: *const shape.Run, shown: []const u8, width: i32) ?CharMap {
    const gpa = w.app.gpa;
    var n: usize = 0;
    for (shown) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    const xs = gpa.alloc(i32, n + 1) catch return null;
    var rtl = false;
    for (run.glyphs) |g| rtl = rtl or g.rtl;
    var i: usize = 0;
    var g: usize = 0;
    for (shown, 0..) |c, b| {
        if (c & 0xC0 == 0x80) continue;
        if (rtl) {
            xs[i] = run.caretX(shown, b);
        } else {
            // Left to right, the clusters go up: one walk of the glyphs.
            while (g < run.glyphs.len and run.glyphs[g].cluster < b) g += 1;
            xs[i] = if (g < run.glyphs.len) num.pxRound(run.glyphs[g].x / run.font.scale) else run.caretX(shown, shown.len);
        }
        i += 1;
    }
    xs[n] = run.caretX(shown, shown.len);
    return .{ .xs = xs, .width = @max(width, 0), .room = if (w.class.ttk) insertWidth(w) else 0, .one = !w.class.ttk };
}

/// The map of the entry as it is now, or null when it has no font.
fn charMap(w: *Widget) ?CharMap {
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return null;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return null;
    var run = shape.shape(a, mfont, shown) catch return null;
    defer run.deinit(a);
    return charMapOf(w, &run, shown, viewWidth(w));
}

/// Puts the character `left` at the left edge, within the characters
/// that the view can start at, and reports the view.
fn setLeft(w: *Widget, m: *const CharMap, left: usize) void {
    const d = dataOf(w);
    const l = @min(left, m.maxLeft());
    d.view.jump(@floatFromInt(m.xs[l]));
    d.view.units = m.fractions(d.view.pos);
    scroll.report(w, &d.view, "-xscrollcommand");
    changed(w);
}

/// The index of the first character in view; 0 when the view is at
/// the start.
fn leftIndex(w: *Widget) usize {
    if (dataOf(w).view.pos <= 0) return 0;
    return indexAtX(w, areas(w, &w.style).content.x);
}

/// Scrolls the view so that the character `index` is at the left edge.
fn keepLeft(w: *Widget, index: usize) void {
    syncView(w);
    var cm = charMap(w) orelse return;
    defer cm.deinit(w.app.gpa);
    setLeft(w, &cm, index);
}

/// The x of the character `index` in the text, from its start.
/// True when the character at `index` (or the last one, at the end) is
/// in a run from right to left.
fn rtlAt(w: *Widget, index: usize) bool {
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return false;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return false;
    var run = shape.shape(a, mfont, shown) catch return false;
    defer run.deinit(a);
    const b = shownByte(w, shown, index);
    var last: ?shape.Glyph = null;
    for (run.glyphs) |g| {
        if (g.cluster == b) return g.rtl;
        if (last == null or g.cluster > last.?.cluster) last = g;
    }
    return if (b >= shown.len) if (last) |g| g.rtl else false else false;
}

fn indexX(w: *Widget, index: usize) i32 {
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return 0;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return 0;
    var run = shape.shape(a, mfont, shown) catch return 0;
    defer run.deinit(a);
    return run.caretX(shown, shownByte(w, shown, index));
}

/// The left and right x of the glyph of the character `index`, in text
/// with a run from right to left; else null.
fn charBox(w: *Widget, index: usize) ?[2]i32 {
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return null;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    if (!shape.needsBidi(shown)) return null;
    const boxes = paint.charBoxes(w.app, a, shown, w.style.font) catch return null;
    defer a.free(boxes);
    if (index >= boxes.len) return null;
    const b = boxes[index];
    return .{ num.pxRound(b.l), num.pxRound(b.r) };
}

/// Gives the view the size of the text and of the window, as the paint does.
fn syncView(w: *Widget) void {
    const d = dataOf(w);
    const a = w.app.gpa;
    const shown = shownText(w, a) catch return;
    defer if (shown.ptr != d.edit.text().ptr) a.free(shown);
    const mfont = scaleOne(w) orelse return;
    var run = shape.shape(a, mfont, shown) catch return;
    defer run.deinit(a);
    const vis = viewWidth(w);
    d.view.setSize(@floatFromInt(viewTotal(w, &run, shown, vis)), @floatFromInt(@max(vis, 0)));
    setUnits(w, &run, shown, vis);
}

/// The width of the content area. Before its first layout the entry has
/// its requested width.
fn viewWidth(w: *Widget) i32 {
    if (w.mapped) return areas(w, &w.style).content.w;
    // Before its first layout the window of Tk is 1 pixel wide: the
    // view shows no character (`unshown`).
    if (w.geom.w <= 1) return 0;
    return measure(w).w - paint.insets(&w.style).horizontal();
}

/// The length of the view: the text and the caret, or more, so that
/// the view can start at the last left character of Tk (`maxLeft`).
fn viewTotal(w: *Widget, run: *const shape.Run, shown: []const u8, width: i32) i32 {
    const base = run.width + insertWidth(w);
    var cm = charMapOf(w, run, shown, width) orelse return base;
    defer cm.deinit(w.app.gpa);
    if (cm.xs[cm.count()] + cm.room <= cm.width) return base;
    return @max(base, cm.xs[cm.maxLeft()] + cm.width);
}

/// Sets the fractions of the view in characters, as Tk counts them.
fn setUnits(w: *Widget, run: *const shape.Run, shown: []const u8, width: i32) void {
    const d = dataOf(w);
    // A drag of a thumb moves the view by pixels with the pointer, so the
    // fractions stay in pixels until it ends.
    if (scroll.dragged(w)) {
        d.view.units = null;
        return;
    }
    var cm = charMapOf(w, run, shown, width) orelse return;
    defer cm.deinit(w.app.gpa);
    d.view.units = cm.fractions(d.view.pos);
}

// ---- The class bindings ----

const Action = enum { click, drag, release, motion, leave, word, all, extend, move, backspace, delete, insert, focusin, focusout, cut, copy, paste, clear, selectall, selectnone, undo, redo, replace, emacs, nop };

fn printable(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| if (c < 0x20 or c == 0x7f) return false;
    return true;
}

fn inside(r: ?geom.Rect, x: i32, y: i32) bool {
    const q = r orelse return false;
    return x >= q.x and x < q.x + q.w and y >= q.y and y < q.y + q.h;
}

/// The selected text, as `tk::EntryGetSelection`: the show character for each character of a hidden text.
fn selectedText(w: *Widget, a: std.mem.Allocator) ?[]const u8 {
    const e = &dataOf(w).edit;
    if (!e.hasSelection()) return null;
    const txt = e.text()[e.byteOf(e.sel_first)..e.byteOf(e.sel_last)];
    const show = slot(w, "-show") orelse return txt;
    if (!show.set or show.text.len == 0) return txt;
    const n = std.unicode.utf8ByteSequenceLength(show.text[0]) catch 1;
    const ch = show.text[0..@min(n, show.text.len)];
    var out: std.ArrayList(u8) = .empty;
    for (0..e.sel_last - e.sel_first) |_| out.appendSlice(a, ch) catch return null;
    return out.items;
}

/// Deletes the selection of an edit key. In a ttk entry the insert cursor
/// goes to the start of the selection first, wherever it is, and it stays
/// there when the validation keeps the text, as in wish.
fn deleteSel(w: *Widget) void {
    const e = &dataOf(w).edit;
    if (w.class.ttk) e.caret = e.sel_first;
    deleteChars(w, e.sel_first, e.sel_last);
}

/// Deletes the selection, or the characters [first, last) when there is none.
fn deleteSelOr(w: *Widget, first: usize, last: usize) void {
    if (dataOf(w).edit.hasSelection()) deleteSel(w) else deleteChars(w, first, last);
}

/// A delete key in a ttk entry that is not in the normal state keeps the
/// text, but the insert cursor goes to the start of the selection, as in
/// wish.
fn keepSel(w: *Widget) void {
    const e = &dataOf(w).edit;
    if (!w.class.ttk or !e.hasSelection()) return;
    e.caret = e.sel_first;
    restartCaret(w);
}

/// The keys of Emacs in the entries of Tk on X11: Control with a letter,
/// and Meta (the Alt key) with a letter, BackSpace, or Delete.
const Emacs = enum { d, h, k, t, @"M-b", @"M-f", @"M-d", @"M-BackSpace", @"M-Delete" };

/// The tags of the class bindings of `bindClass`.
const class_tags = [_][]const u8{ "Entry", "TEntry", "Spinbox", "TSpinbox", "TCombobox" };

/// True when the app has its own use for a key of Emacs: a binding of the
/// widget, its toplevel, or `all`, which `ztk::shortcut` also makes, or
/// the underlined letter of a menu. The key then does no edit.
fn appHasKey(w: *Widget, key: Emacs) bool {
    const name = @tagName(key);
    const meta = std.mem.startsWith(u8, name, "M-");
    const sym = if (meta) name[2..] else name;
    const ev: bind.WidgetEvent = .{
        .type = .key_press,
        .widget = w,
        .keysym = @import("../base/keysym.zig").fromName(sym) orelse return false,
        .mods = if (meta) .{ .mod1 = true } else .{ .control = true },
    };
    if (bind.appBindsKey(w.app, &ev, &class_tags)) return true;
    return meta and sym.len == 1 and @import("menudraw.zig").hasAltKey(w, sym);
}

/// Runs a key of Emacs with the rules of the bindings of wish. The keys
/// that delete look at the insert cursor, not at the selection, except
/// Control-h, and Control-d in a ttk entry.
fn emacs(w: *Widget, key: Emacs) ztcl.Error!void {
    const d = dataOf(w);
    const e = &d.edit;
    if (appHasKey(w, key)) return;
    switch (key) {
        .@"M-b", .@"M-f" => {
            e.moveTo(switch (key) {
                .@"M-b" => wordTarget(w, .prev_word, false),
                else => wordTarget(w, .next_word, false),
            }, false);
            d.typing = false;
            return restartCaret(w);
        },
        else => {},
    }
    if (!isNormal(w)) return if (key == .h or key == .d) keepSel(w);
    const at = e.caret;
    switch (key) {
        .h => if (at > 0 or e.hasSelection()) {
            record(w, false);
            deleteSelOr(w, e.prevCluster(at), at);
        },
        .d => {
            record(w, false);
            if (w.class.ttk) deleteSelOr(w, at, e.nextCluster(at)) else deleteChars(w, at, e.nextCluster(at));
        },
        .t => {
            // The characters on the two sides of the cursor change places,
            // and at the end of the text the last two do.
            const last = e.nextCluster(at);
            const mid = e.prevCluster(last);
            if (mid == 0) return;
            const first = e.prevCluster(mid);
            const s = e.text();
            const a = w.app.it.alloc();
            const swapped = try std.mem.concat(a, u8, &.{ s[e.byteOf(mid)..e.byteOf(last)], s[e.byteOf(first)..e.byteOf(mid)] });
            const edits = d.edits;
            record(w, false);
            deleteChars(w, first, last);
            if (w.life == .dead) return;
            try checkEdit(w);
            // The validation can keep the text.
            if (d.edits == edits) return;
            insertChars(w, first, swapped);
        },
        .k, .@"M-d" => {
            record(w, false);
            deleteChars(w, at, if (key == .k) e.len() else wordTarget(w, .next_word, false));
        },
        .@"M-BackSpace", .@"M-Delete" => {
            record(w, false);
            deleteChars(w, wordTarget(w, .prev_word, false), at);
        },
        .@"M-b", .@"M-f" => unreachable,
    }
    if (w.life == .dead) return;
    try checkEdit(w);
    e.anchor = e.caret;
}

/// The place that a move by a word goes to. A word of a masked entry is
/// the whole text, as in Tk: a jump by word gives away no length of a word
/// of a password. Tk 9.1 moves to the start of the next word, and a
/// selection ends at the end of the word (tk::EntrySelectNextWord).
fn wordTarget(w: *Widget, step: edit_mod.Edit.Step, extend: bool) usize {
    const e = &dataOf(w).edit;
    const masked = if (slot(w, "-show")) |sh| sh.set and sh.text.len > 0 else false;
    if (masked and step == .prev_word) return 0;
    if (masked and step == .next_word) return e.len();
    if (step == .next_word and !extend and w.app.it.tcl9()) return e.nextWordStart();
    return e.target(step);
}

/// Sets the end of the selection that stays when it goes to `to`, before the
/// insert cursor moves. With no selection that is the insert cursor. Else a
/// classic entry keeps the end that is farther from `to` (`selection adjust`
/// of Tk), and a ttk entry the end of `ttk::entry::ExtendTo`.
fn holdEnd(w: *Widget, to: usize) void {
    const e = &dataOf(w).edit;
    if (!e.hasSelection()) {
        e.anchor = e.caret;
        return;
    }
    const first = e.sel_first;
    const last = e.sel_last;
    if (w.class.ttk) {
        e.anchor = if (to < first or (e.caret == first and to <= last)) last else first;
    } else if (to < (first + last) / 2) {
        e.anchor = last;
    } else if (to > (first + last + 1) / 2) {
        e.anchor = first;
    } else if (e.anchor != first and e.anchor != last) e.anchor = first;
}

fn cmdEntry(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::entry action window ?arg ...?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action \"{s}\"", .{try it.str(argv[1])});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (!isEntry(w)) return Value.empty;
    const d = dataOf(w);
    const normal = isNormal(w);
    const e = &d.edit;
    const a = it.alloc();
    d.var_failed = false;
    switch (act) {
        .focusin, .focusout => {
            // The focus shows the caret and keeps the view, as in `wish`.
            if (act == .focusin) {
                const see = d.see;
                restartCaret(w);
                d.see = see;
            } else {
                cancelTimer(w, d);
                changed(w);
            }
            const want = switch (d.mode) {
                .all, .focus => true,
                .focusin => act == .focusin,
                .focusout => act == .focusout,
                else => false,
            };
            if (want) {
                const code = validateChange(w, "", try a.dupe(u8, e.text()), -1, if (act == .focusin) .focusin else .focusout);
                // A focus validation of a ttk entry sets or clears the
                // state invalid, as in wish; a key validation leaves it.
                if (w.class.ttk and w.life != .dead and code != .err) setInvalid(w, code == .brk);
            }
            return Value.empty;
        },
        .nop => return Value.empty,
        .leave => {
            if (d.hover_clear or d.hover != .none) {
                d.hover_clear = false;
                d.hover = .none;
                changed(w);
            }
            return Value.empty;
        },
        else => {},
    }
    if (act == .click or act == .drag or act == .word or act == .extend or act == .release or act == .motion) {
        if (argv.len < 4) return it.wrongArgs("::ztk::priv::entry action window x ?y?");
        const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -100000, 100000));
        const y: i32 = if (argv.len > 4) @intCast(std.math.clamp(try it.int(argv[4]), -100000, 100000)) else 0;
        app.ensureStyle(w);
        const ar = areas(w, &w.style);
        if (act == .motion) {
            const hc = e.len() > 0 and inside(ar.clear, x, y);
            const he: Elem = if (inside(ar.up, x, y)) .buttonup else if (inside(ar.down, x, y) or inside(ar.arrow, x, y)) .buttondown else .none;
            if (hc != d.hover_clear or he != d.hover) {
                d.hover_clear = hc;
                d.hover = he;
                changed(w);
            }
            return Value.empty;
        }
        if (d.spin and try spinbox.pointer(w, act == .click or act == .word, act == .drag, act == .release, x, y)) return Value.empty;
        if (act == .release) return Value.empty;
        if (act == .click and normal and e.len() > 0 and inside(ar.clear, x, y)) {
            record(w, false);
            deleteChars(w, 0, e.len());
            try checkEdit(w);
            return Value.empty;
        }
        const idx = indexAtX(w, x);
        d.typing = false;
        switch (act) {
            .click => {
                if (w.state.disabled) return Value.empty;
                drag = .{};
                e.moveTo(idx, false);
                if (focus.accepts(w)) focus.set(app, w);
            },
            .drag => if (!w.state.disabled) {
                if (drag.widget == w and drag.word) {
                    // By words from the first word; the insert cursor
                    // follows the pointer.
                    var first = drag.first;
                    var last = drag.last;
                    if (idx < first) first = e.wordAt(idx)[0] else if (idx > last) last = e.wordAt(idx - 1)[1];
                    e.select(first, last);
                    e.caret = idx;
                } else e.moveTo(idx, true);
            },
            .extend => if (!w.state.disabled) {
                holdEnd(w, idx);
                e.moveTo(idx, true);
            },
            .word => {
                const r = e.wordAt(charAtX(w, x));
                e.select(r[0], r[1]);
                // The insert cursor goes to the end of the word, as the
                // <Double-1> of Entry in Tk (sel.last; a text uses sel.first).
                e.caret = r[1];
                e.anchor = r[0];
                drag = .{ .widget = w, .word = true, .first = r[0], .last = r[1] };
            },
            else => unreachable,
        }
        exportSel(w);
        restartCaret(w);
        return Value.empty;
    }
    switch (act) {
        .all, .selectall => {
            // A third fast click on an arrow of a spinbox steps it, as
            // the first and the second click do; else it selects all.
            if (act == .all and d.spin and argv.len > 4) {
                const x: i32 = @intCast(std.math.clamp(try it.int(argv[3]), -100000, 100000));
                const y: i32 = @intCast(std.math.clamp(try it.int(argv[4]), -100000, 100000));
                app.ensureStyle(w);
                if (try spinbox.pointer(w, true, false, false, x, y)) return Value.empty;
            }
            const caret = e.caret;
            e.select(0, e.len());
            // The key keeps the insert cursor, and a third click does not.
            e.caret = if (act == .selectall) caret else e.len();
            d.typing = false;
            exportSel(w);
        },
        .selectnone => e.clearSelection(),
        .move => {
            if (argv.len < 5) return it.wrongArgs("::ztk::priv::entry move window step extend");
            // The arrow keys go in the order of the screen, so in a run
            // from right to left Left goes on in the text and Right goes
            // back (ztk#1036). The other keys of <<PrevChar>> and
            // <<NextChar>> go in the order of the text.
            const how = try it.str(argv[3]);
            const key = if (argv.len > 5) try it.str(argv[5]) else "";
            const arrow: ?bool = if (std.mem.eql(u8, key, "Left")) false else if (std.mem.eql(u8, key, "Right")) true else null;
            const step: edit_mod.Edit.Step = if (arrow) |right|
                (if (right != rtlAt(w, e.caret)) .next_char else .prev_char)
            else
                std.meta.stringToEnum(edit_mod.Edit.Step, how) orelse return Value.empty;
            const extend = std.mem.eql(u8, try it.str(argv[4]), "1");
            const to = wordTarget(w, step, extend);
            if (extend) holdEnd(w, to);
            e.moveTo(to, extend);
            d.typing = false;
        },
        .backspace => if (normal) {
            record(w, false);
            // One grapheme cluster (UAX #29) before the caret.
            if (e.caret > 0 or e.hasSelection()) deleteSelOr(w, e.prevCluster(e.caret), e.caret);
            if (w.life == .dead) return Value.empty;
            try checkEdit(w);
            e.anchor = e.caret;
            return Value.empty;
        } else keepSel(w),
        .delete => if (normal) {
            record(w, false);
            deleteSelOr(w, e.caret, e.nextCluster(e.caret));
            if (w.life == .dead) return Value.empty;
            try checkEdit(w);
            e.anchor = e.caret;
            return Value.empty;
        } else keepSel(w),
        .insert => {
            if (argv.len < 4) return Value.empty;
            const text = try it.str(argv[3]);
            if (normal and printable(text)) {
                record(w, true);
                // `tk::EntryInsert`: typed text replaces a selection that
                // holds the caret. In a ttk entry it replaces each selection.
                if (e.hasSelection() and (w.class.ttk or (e.caret >= e.sel_first and e.caret <= e.sel_last))) {
                    deleteSel(w);
                    if (w.life == .dead) return Value.empty;
                    try checkReplace(w);
                }
                if (!e.hasSelection() and spell_mod.isSeparator(text)) autocorrect(w);
                if (w.life == .dead) return Value.empty;
                try checkEdit(w);
                insertChars(w, e.caret, try a.dupe(u8, text));
                if (w.life == .dead) return Value.empty;
                try checkEdit(w);
                e.anchor = e.caret;
                return Value.empty;
            }
        },
        .copy, .cut => {
            const sel = selectedText(w, a) orelse return Value.empty;
            clipboard.setText(app, sel) catch return error.OutOfMemory;
            if (act == .cut and normal) {
                record(w, false);
                deleteChars(w, e.sel_first, e.sel_last);
                if (w.class.ttk) try dropError(w) else try checkEdit(w);
            }
            return Value.empty;
        },
        .paste => {
            if (!normal) return Value.empty;
            const text = (clipboard.read(app, a, "STRING") catch return error.OutOfMemory) orelse return Value.empty;
            record(w, false);
            // The paste of Tk on a windowing system other than x11 replaces the selection.
            if (e.hasSelection()) deleteSel(w);
            if (w.life == .dead) return Value.empty;
            // An error of the delete ends the paste of a ttk entry.
            const stop = w.class.ttk and d.var_failed;
            try dropError(w);
            if (stop) return Value.empty;
            insertChars(w, e.caret, text);
            try dropError(w);
            return Value.empty;
        },
        .clear => if (normal and e.hasSelection()) {
            record(w, false);
            deleteChars(w, e.sel_first, e.sel_last);
            try dropError(w);
            return Value.empty;
        },
        .emacs => {
            if (argv.len < 4) return it.wrongArgs("::ztk::priv::entry emacs window key");
            try emacs(w, std.meta.stringToEnum(Emacs, try it.str(argv[3])) orelse return Value.empty);
            return Value.empty;
        },
        .undo, .redo => {
            if (normal) undoStep(w, act == .redo);
            return Value.empty;
        },
        .replace => {
            // A suggestion of the spell check: the characters [first, last)
            // become the text, as one step of the undo stack.
            if (argv.len < 6) return it.wrongArgs("::ztk::priv::entry replace window first last text");
            if (!normal) return Value.empty;
            const first: usize = @intCast(std.math.clamp(try it.int(argv[3]), 0, @as(i64, @intCast(e.len()))));
            const last: usize = @intCast(std.math.clamp(try it.int(argv[4]), @as(i64, @intCast(first)), @as(i64, @intCast(e.len()))));
            const text = try a.dupe(u8, try it.str(argv[5]));
            record(w, false);
            deleteChars(w, first, last);
            if (w.life == .dead) return Value.empty;
            try checkEdit(w);
            insertChars(w, first, text);
            if (w.life == .dead) return Value.empty;
            try checkEdit(w);
            e.moveTo(@min(first + (std.unicode.utf8CountCodepoints(text) catch text.len), e.len()), false);
            d.typing = false;
            return Value.empty;
        },
        else => {},
    }
    restartCaret(w);
    return Value.empty;
}

/// The class bindings of `Entry`. A spinbox has the same bindings on its class.
const bindings =
    \\bind TAG <Button-1> {::ztk::priv::entry click %W %x %y}
    \\bind TAG <B1-Motion> {::ztk::priv::entry drag %W %x %y}
    \\bind TAG <ButtonRelease-1> {::ztk::priv::entry release %W %x %y}
    \\bind TAG <Motion> {::ztk::priv::entry motion %W %x %y}
    \\bind TAG <Leave> {::ztk::priv::entry leave %W}
    \\bind TAG <Shift-MouseWheel> {%W xview scroll [expr {-%D / 30.0}] units}
    \\bind TAG <Double-Button-1> {::ztk::priv::entry word %W %x %y}
    \\bind TAG <Triple-Button-1> {::ztk::priv::entry all %W %x %y}
    \\bind TAG <Shift-Button-1> {::ztk::priv::entry extend %W %x %y}
    \\bind TAG <<TraverseIn>> {%W selection range 0 end; %W icursor end}
    \\bind TAG <<PrevChar>> {::ztk::priv::entry move %W prev_char 0 %K}
    \\bind TAG <<NextChar>> {::ztk::priv::entry move %W next_char 0 %K}
    \\bind TAG <<SelectPrevChar>> {::ztk::priv::entry move %W prev_char 1 %K}
    \\bind TAG <<SelectNextChar>> {::ztk::priv::entry move %W next_char 1 %K}
    \\bind TAG <<PrevWord>> {::ztk::priv::entry move %W prev_word 0}
    \\bind TAG <<NextWord>> {::ztk::priv::entry move %W next_word 0}
    \\bind TAG <<SelectPrevWord>> {::ztk::priv::entry move %W prev_word 1}
    \\bind TAG <<SelectNextWord>> {::ztk::priv::entry move %W next_word 1}
    \\bind TAG <<LineStart>> {::ztk::priv::entry move %W line_start 0}
    \\bind TAG <<LineEnd>> {::ztk::priv::entry move %W line_end 0}
    \\bind TAG <<SelectLineStart>> {::ztk::priv::entry move %W line_start 1}
    \\bind TAG <<SelectLineEnd>> {::ztk::priv::entry move %W line_end 1}
    \\bind TAG <Key-BackSpace> {::ztk::priv::entry backspace %W}
    \\bind TAG <Key-Delete> {::ztk::priv::entry delete %W}
    \\bind TAG <<Cut>> {::ztk::priv::entry cut %W}
    \\bind TAG <<Copy>> {::ztk::priv::entry copy %W}
    \\bind TAG <<Paste>> {::ztk::priv::entry paste %W}
    \\bind TAG <<Clear>> {::ztk::priv::entry clear %W}
    \\bind TAG <<SelectAll>> {::ztk::priv::entry selectall %W}
    \\bind TAG <<SelectNone>> {::ztk::priv::entry selectnone %W}
    \\bind TAG <<Undo>> {::ztk::priv::entry undo %W}
    \\bind TAG <<Redo>> {::ztk::priv::entry redo %W}
    \\bind TAG <Key> {::ztk::priv::entry insert %W %A}
    \\bind TAG <Control-Key> {# no edit}
    \\bind TAG <Alt-Key> {# no edit}
    \\bind TAG <Key-Return> {# no edit}
    \\bind TAG <Key-Escape> {# no edit}
    \\bind TAG <Key-Tab> {# no edit}
    \\bind TAG <FocusIn> {::ztk::priv::entry focusin %W}
    \\bind TAG <FocusOut> {::ztk::priv::entry focusout %W}
;

/// The keys of the text system of Cocoa, for the macOS look (ztk#1075):
/// Command is Mod1 and Option is Mod2. Command with an arrow goes to an
/// end of the line, Option with an arrow by a word, and the keys of Emacs
/// that each text field of macOS has. A delete with Option or Command
/// selects from the insert cursor to the word or the line start first,
/// and a selection that is there goes alone.
const mac_bindings =
    \\bind TAG <Command-Key-Up> {::ztk::priv::entry move %W line_start 0}
    \\bind TAG <Command-Key-Down> {::ztk::priv::entry move %W line_end 0}
    \\bind TAG <Command-Shift-Key-Up> {::ztk::priv::entry move %W line_start 1}
    \\bind TAG <Command-Shift-Key-Down> {::ztk::priv::entry move %W line_end 1}
    \\bind TAG <Option-Key-BackSpace> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W prev_word 1}; ::ztk::priv::entry backspace %W}
    \\bind TAG <Command-Key-BackSpace> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W line_start 1}; ::ztk::priv::entry backspace %W}
    \\bind TAG <Option-Key-Delete> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W next_word 1}; ::ztk::priv::entry delete %W}
    \\bind TAG <Control-Key-n> {::ztk::priv::entry move %W line_end 0}
    \\bind TAG <Control-Key-p> {::ztk::priv::entry move %W line_start 0}
    \\bind TAG <Control-Key-d> {::ztk::priv::entry delete %W}
    \\bind TAG <Control-Key-h> {::ztk::priv::entry backspace %W}
    \\bind TAG <Control-Key-k> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W line_end 1}; ::ztk::priv::entry delete %W}
;

/// The keys of a text box of Windows, for the Windows look (ztk#1080):
/// Control-a selects all, Control with Shift and an arrow selects by a
/// word, Control-BackSpace and Control-Delete delete a word, and the keys
/// of the clipboard with Insert and Delete. A delete of a word selects
/// from the insert cursor to the word first, and a selection that is
/// there goes alone.
const win_bindings =
    \\bind TAG <Control-Key-Home> {::ztk::priv::entry move %W line_start 0}
    \\bind TAG <Control-Key-End> {::ztk::priv::entry move %W line_end 0}
    \\bind TAG <Control-Shift-Key-Home> {::ztk::priv::entry move %W line_start 1}
    \\bind TAG <Control-Shift-Key-End> {::ztk::priv::entry move %W line_end 1}
    \\bind TAG <Control-Key-BackSpace> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W prev_word 1}; ::ztk::priv::entry backspace %W}
    \\bind TAG <Control-Key-Delete> {if {![%W selection present]} {%W selection from insert; ::ztk::priv::entry move %W next_word 1}; ::ztk::priv::entry delete %W}
;

/// The keys of Emacs that each entry of Tk has on X11 (ztk#2503), and those
/// of the selection and the clipboard, for Linux. macOS has its own, and on Windows they mean other things.
const linux_bindings =
    \\bind TAG <Control-Key-d> {::ztk::priv::entry emacs %W d}
    \\bind TAG <Control-Key-h> {::ztk::priv::entry emacs %W h}
    \\bind TAG <Control-Key-k> {::ztk::priv::entry emacs %W k}
;

/// The other keys of Emacs, of the classic entry and spinbox only.
const linux_classic_bindings =
    \\bind TAG <Control-Key-space> {%W selection from insert}
    \\bind TAG <Control-Shift-Key-space> {%W selection adjust insert}
    \\bind TAG <Control-Key-t> {::ztk::priv::entry emacs %W t}
    \\bind TAG <Meta-Key-b> {::ztk::priv::entry emacs %W M-b}
    \\bind TAG <Meta-Key-f> {::ztk::priv::entry emacs %W M-f}
    \\bind TAG <Meta-Key-d> {::ztk::priv::entry emacs %W M-d}
    \\bind TAG <Meta-Key-BackSpace> {::ztk::priv::entry emacs %W M-BackSpace}
    \\bind TAG <Meta-Key-Delete> {::ztk::priv::entry emacs %W M-Delete}
;

/// Adds the class bindings of an entry to the tag, and the keys of the
/// platform: of the macOS or the Windows look, or of Linux.
pub fn bindClass(app: *App, tag: []const u8) !void {
    const linux = comptime std.mem.eql(u8, @import("../wm.zig").osName(), "linux");
    const look = app.platform.nativeLook() orelse "";
    const extra: []const u8 = if (std.mem.eql(u8, look, "macos") or app.host_mac) mac_bindings else if (std.mem.eql(u8, look, "windows")) win_bindings else if (linux) linux_bindings else "";
    const classic: []const u8 = if (extra.ptr == linux_bindings.ptr and tag[0] != 'T') linux_classic_bindings else "";
    for ([_][]const u8{ bindings, extra, classic }) |b| {
        if (b.len == 0) continue;
        const script = try std.mem.replaceOwned(u8, app.gpa, b, "TAG", tag);
        defer app.gpa.free(script);
        _ = try app.it.eval(script);
    }
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("entry", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::entry`.
    try it.register("tk::entry", widget.classCommand(&class));
    try app.classes.put(app.gpa, "entry", &class);
    try it.register("ztk::priv::entry", cmdEntry);
    try it.register("ztk::priv::entry_var", cmdVar);
    try bindClass(app, "Entry");
}
