//! Widget options: creation options, `configure`, and `cget`.
//! A class has a table of `Spec` values. Each widget has one `Slot` for
//! each spec. `apply` parses all pairs first and writes the slots only
//! when every pair is valid, so a failed `configure` changes nothing.
//! A name matches by exact text, or else by a unique prefix. A synonym
//! resolves to its target. The text of a slot is the text that the
//! script gave, except for a screen distance, which is stored as the
//! rounded count of logical pixels, as `wish` does. A classic widget also
//! keeps a boolean as 0 or 1, and a word, an anchor, a relief, or a
//! justification as the full word, as Tk does; a `ttk` widget keeps the
//! text of the script.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const bind = @import("bind.zig");
const geom = @import("base/geom.zig");
const widget_mod = @import("widget.zig");
const Widget = widget_mod.Widget;
const debug = @import("debug.zig");
const kinds = @import("kinds.zig");

pub const Type = enum {
    string,
    int,
    pixels,
    color,
    boolean,
    anchor,
    relief,
    state,
    justify,
    font,
    variable,
    script,
    synonym,
    /// One word of `words`. A bad value gives "bad <name without the dash> ...".
    word,
    /// A floating-point number.
    double,
    /// The name of an image of `image create`, as the first word of a list.
    image,
    /// A cursor of Tk: a name of the cursor font of X or of Windows as the
    /// first word of a list, or `@` and a file.
    cursor,
    /// A bitmap of Tk: one of the built-in names, or `@` and a file.
    bitmap,
    /// A locale of the option `-locale` of Tk 9.1, kept in its canonical
    /// form: `AB_cd.utf8` is `ab_CD`.
    locale,
};

/// The text ` or ""` of a message of Tk 9 for an option that takes
/// an empty value, or no text. Most options of a ttk class take an empty
/// value in ztk where Tk checks no value: only an option of Tk 9 alone
/// there has the note, such as `-anchor` of `ttk::progressbar`.
fn emptyNote(it: *ztcl.Interp, w: *const Widget, spec: Spec) []const u8 {
    // An option that takes the empty value only in Tk 9 names it there.
    return if (it.tcl9() and ((spec.allow_empty and (!w.class.ttk or spec.tk9)) or spec.allow_empty9)) " or \"\"" else "";
}

pub const Spec = struct {
    /// "-background"
    name: []const u8,
    /// "background"
    db_name: []const u8 = "",
    /// "Background"
    db_class: []const u8 = "",
    type: Type,
    /// The text form of the default.
    default: []const u8 = "",
    /// True: when the script did not set the option, its value comes
    /// from the computed style (task 09).
    from_style: bool = false,
    /// The target of a synonym, for example "-background".
    target: []const u8 = "",
    /// The words that `state` accepts, for a `state` option.
    words: []const []const u8 = &.{},
    /// The words of the message of a bad `word` value in Tcl 9 mode,
    /// when Tk 9 lists them in another order. The values stay `words`.
    words9: ?[]const []const u8 = null,
    /// The words of the message at the level 8.6, when they differ.
    words8: ?[]const []const u8 = null,
    /// The name in the message of a bad `word`, when it is not the option name.
    word_name: []const u8 = "",
    /// An empty string is a valid value.
    allow_empty: bool = false,
    /// True: the empty value is allowed in Tcl 9 only.
    allow_empty9: bool = false,
    /// True: only Tk 8.6 takes the empty string; Tk 9 does not.
    empty8: bool = false,
    /// True: only Tk 9 takes the empty string; Tk 8.6 does not.
    empty9: bool = false,
    /// True: a negative screen distance is good in Tcl 9 mode too
    /// (TK_OPTION_NEG_OK of Tk 9.1).
    neg_ok: bool = false,
    /// A `pixels` option keeps the text of the script, as an option of
    /// Tk that has no pixel field does.
    keep_text: bool = false,
    /// The option can be set only when the widget is made.
    create_only: bool = false,
    /// A bad relief gives "bad relief", never "ambiguous relief", as
    /// `Tk_GetRelief` of a widget with a `Tk_ConfigSpec` table (the
    /// canvas) does in Tk 8.6. Tk 9.1 says "ambiguous" there too.
    bad_relief_only: bool = false,
    /// The style property that gives the value when the script did not set the option.
    style_prop: StyleProp = .none,
    /// The default of Tk under the classic look, for both columns of
    /// `configure` and for `cget`, as `3m` for `-padx` of a button.
    classic: ?[]const u8 = null,
    /// The value of `cget` of Tk 8.6 under the classic look, where it
    /// differs from the default column (`-padx` of a menubutton).
    classic_now8: ?[]const u8 = null,
    /// The value of `cget` of Tk 9.1 when the
    /// script did not set the option, where it differs from the default
    /// column: wish 9.1 gives some sizes in points, as `75p` for
    /// `-length` of a scale (100 pixels at 96 dots per inch).
    now9: ?[]const u8 = null,
    /// The default column of `configure`, where it differs from the
    /// default that ztk parses, as `{}` for `-proxyrelief`.
    listed_default: ?[]const u8 = null,
    /// The option is not in `configure` and a script cannot name it. A
    /// `ttk` class has the options of its classic class this way, so the
    /// shared code reads them with their defaults.
    hidden: bool = false,
    /// An option of ztk that Tk lacks, on a classic class. A bare
    /// `configure` lists only the options of Tk, in their order, as the
    /// tests of Tk count them; `configure -all` lists this option too, and
    /// `configure OPTION` and `cget` work for it.
    extra: bool = false,
    /// An extra option that Tk 9 has: the configure list has it in Tcl 9 mode.
    listed9: bool = false,
    /// An option of Tk 9 alone: in Tcl 8.6 mode it is hidden.
    tk9: bool = false,
    /// A screen distance that Tk 8.6 reads as an integer, as the
    /// `TK_OPTION_INT` of `-width` and `-height` of `ttk::notebook`.
    int8: bool = false,
    /// The default of Tk 9, when it differs from `default`.
    default9: ?[]const u8 = null,
    /// A check of a value that is not empty, after the check of `type`.
    /// It fails with the message of wish.
    check: ?*const fn (w: *const Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void = null,
};

/// The specs of a `ttk` class: the options of its manual page in their
/// order, then each option of the classic class that is not in the list,
/// hidden.
pub fn withHidden(comptime visible: []const Spec, comptime base: []const Spec) []const Spec {
    comptime {
        @setEvalBranchQuota(100000);
        var out: []const Spec = visible;
        for (base) |b| {
            var have = false;
            for (visible) |v| {
                if (std.mem.eql(u8, v.name, b.name)) have = true;
            }
            if (have) continue;
            var h = b;
            h.hidden = true;
            out = out ++ [_]Spec{h};
        }
        const final = out[0..out.len].*;
        return &final;
    }
}

/// `padx` and `pady` are the padding of the computed style, and
/// `focus_ring` is the width of its outline with the focus (ztk#1091).
pub const StyleProp = enum { none, background, border_width, padx, pady, focus_ring };

pub const Anchor = enum { n, ne, e, se, s, sw, w, nw, center };
pub const Relief = enum { flat, groove, raised, ridge, solid, sunken };
pub const Justify = enum { left, center, right };

pub const Parsed = union(enum) {
    none,
    text: []const u8,
    int: i64,
    pixels: i32,
    color: geom.Color,
    boolean: bool,
    anchor: Anchor,
    relief: Relief,
    word: u8,
    justify: Justify,
    double: f64,
};

pub const Slot = struct {
    /// The script set it.
    set: bool = false,
    /// Owned by the widget allocator. The text that the script gave.
    text: []const u8 = "",
    value: Parsed = .none,
    /// The last call that set the option, while `ztk::debug sources` is on.
    src: ?*debug.Source = null,
    /// The value that the script gave, for an option where Tk keeps the
    /// object: a double, a list, or a command value. The slot
    /// holds it in the interp until the slot changes. Its string form is
    /// `text`.
    held: ?Value = null,
    /// `held` is a command value of ztcl (ztcl#2395), or a list whose
    /// first item is one: its text alone does not name the command
    /// (ztk#2247).
    held_command: bool = false,
};

/// The command value of a script option, or null when the text of the
/// slot names its command.
pub fn commandOf(s: *const Slot) ?Value {
    return if (s.held_command) s.held else null;
}

/// The script of a slot: its command value, else its text.
pub fn scriptOf(s: *const Slot) Value {
    return commandOf(s) orelse .{ .str = s.text };
}

/// Keeps a value of a slot. A number has no memory in the interp, so it
/// needs no hold.
fn holdValue(it: *ztcl.Interp, v: Value) !void {
    if (v != .double and v != .int) try it.hold(v);
}

fn releaseHeld(w: *Widget, s: *const Slot) void {
    const v = s.held orelse return;
    if (v != .double and v != .int) w.app.it.release(v);
}

/// True for an option that Tk reads as a list, so its object is a list,
/// also when the script gave a string.
fn isList(w: *const Widget, it: *const ztcl.Interp, sp: Spec) bool {
    const names: []const []const u8 = if (w.class.ttk)
        (if (std.mem.eql(u8, w.class.tk_class, "Treeview")) &.{ "-padding", "-columns", "-displaycolumns", "-show" } else &.{ "-padding", "-values", "-image" })
    else if (std.mem.eql(u8, w.class.tk_class, "Text"))
        &.{"-tabs"}
    else if (it.tcl9() and std.mem.eql(u8, w.class.tk_class, "Spinbox"))
        &.{"-values"}
    else
        return false;
    return matchExact(sp.name, names) != null;
}

/// The type of the items of a list option that Tk reads as numbers, or
/// null: screen distances, and the numbers of columns.
fn numbersOf(sp: Spec) ?Type {
    if (std.mem.eql(u8, sp.name, "-padding") or std.mem.eql(u8, sp.name, "-tabs")) return .pixels;
    if (std.mem.eql(u8, sp.name, "-displaycolumns")) return .int;
    return null;
}

/// `text` as a list whose items are numbers where they are numbers of
/// type `t`: `10 2c` is the int 10 and the text `2c`, as in Tk. The empty
/// text and a text that is no list stay text, but an empty list of
/// columns is a list in Tk 9.1.
pub fn numberList(it: *ztcl.Interp, t: Type, text: []const u8) ztcl.Error!Value {
    if (text.len == 0) return if (t == .int and it.tcl9()) try ztcl.value.newList(it.alloc(), &.{}) else Value.empty;
    const items = it.list(.{ .str = text }) catch |e| return if (e == error.TclError) .{ .str = text } else e;
    const out = try it.alloc().alloc(Value, items.len);
    for (items, out) |x, *o| {
        const s = try it.str(x);
        o.* = try typed(it, t, s) orelse .{ .str = s };
    }
    return kinds.withText(it, out, text);
}

/// `text` as a list with the string form `text`. The empty text is a
/// list only for `-columns` of Tk 9.1, as in `wish`.
fn listOf(it: *ztcl.Interp, sp: Spec, text: []const u8) ztcl.Error!?Value {
    if (text.len == 0) return if (it.tcl9() and std.mem.eql(u8, sp.name, "-columns")) try ztcl.value.newList(it.alloc(), &.{}) else null;
    return kinds.listOf(it, text);
}

/// True for an option of `keepsValue` that gives an int back for an int.
/// ztcl reads the literal `3` of a script as an int, and so the string "3"
/// of a C caller when each word of its command is a string. So `-text`,
/// `-label`, and the other options of text stay text, because
/// `widget["text"]` of tkinter must give the string of the program. An
/// option for a value gives an int, as in Tk (docs/differences.md).
fn keepsInt(sp: Spec) bool {
    return matchExact(sp.name, &.{ "-height", "-offvalue", "-onvalue", "-tristatevalue", "-value" }) != null;
}

/// True for an option where Tk keeps the object of the script, so `cget`
/// gives back a double or a list. Tk 8.6 keeps only the text of many
/// options. The name of a variable (`-textvariable`) is always text here;
/// Tk keeps the object of some, but a name is seldom a number. The table
/// is the output of `tcl::unsupported::representation` for each option in
/// `wish` 8.6.16 and 9.1.0.
fn keepsValue(w: *const Widget, it: *const ztcl.Interp, sp: Spec) bool {
    if (oldConfig(w) or (sp.type != .string and sp.type != .script)) return false;
    // Tk makes a list from a number too, except from the -values of a ttk
    // widget of Tk 9.1.
    if (isList(w, it, sp)) return it.tcl9() and w.class.ttk and std.mem.eql(u8, sp.name, "-values");
    // These give the text in each release.
    const has = struct {
        fn f(name: []const u8, comptime names: []const []const u8) bool {
            return matchExact(name, names) != null;
        }
    }.f;
    if (has(sp.name, &.{ "-placeholder", "-class", "-labelwidget", "-style" })) return false;
    const class = w.class.tk_class;
    if (!w.class.ttk and std.mem.eql(u8, class, "Message") and has(sp.name, &.{"-text"})) return false;
    if (it.tcl9()) return true;
    if (w.class.ttk) return !has(sp.name, &.{ "-show", "-validatecommand", "-invalidcommand", "-xscrollcommand", "-yscrollcommand" });
    if (optionTable(w)) return true;
    if (std.mem.eql(u8, class, "Menu")) return has(sp.name, &.{ "-postcommand", "-takefocus", "-tearoffcommand", "-title" });
    if (std.mem.eql(u8, class, "Scale")) return has(sp.name, &.{"-takefocus"});
    if (std.mem.eql(u8, class, "Labelframe")) return has(sp.name, &.{"-text"});
    return false;
}

/// The limit of a screen distance in logical pixels.
const max_pixels: f64 = 1 << 24;

/// Checks the `-offset` of a canvas: `x,y`, `#x,y`, or an anchor.
pub fn checkOffset(w: *const Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    const t = std.mem.trim(u8, text, " \t\n");
    if (t.len == 0 or matchExact(t, &.{ "n", "ne", "e", "se", "s", "sw", "w", "nw", "center" }) != null) return;
    const comma = std.mem.indexOfScalar(u8, t, ',') orelse
        return failCode(it, "TK VALUE OFFSET", null, "bad offset \"{s}\": expected \"x,y\", \"#x,y\", n, ne, e, se, s, sw, w, nw, or center", .{text});
    const x = if (t[0] == '#') t[1..comma] else t[0..comma];
    const y = t[comma + 1 ..];
    for ([_][]const u8{ x, y }) |d| {
        if (parsePixels(d, w.app.scaling) == null) return failPixels(it, "TK VALUE FRACTIONAL_PIXELS", d, false);
    }
}

/// Checks a `-labelwidget`: a window that is not the frame and not a
/// toplevel, whose parent is the frame or an ancestor of it.
pub fn checkLabelWidget(w: *const Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    const lw = w.app.find(text) orelse return failCode(it, "TK LOOKUP WINDOW", text, "bad window path name \"{s}\"", .{text});
    const ok = blk: {
        if (lw == w or lw.isToplevel()) break :blk false;
        const p = lw.parent orelse break :blk false;
        var a: ?*const Widget = w;
        while (a) |x| : (a = x.parent) if (x == p) break :blk true;
        break :blk false;
    };
    if (!ok) return failCode(it, "TK GEOMETRY HIERARCHY", null, "can't use {s} as label in this frame", .{text});
}

/// Checks the `-labelwidget` of a `ttk::labelframe` as Ttk_Maintainable
/// of Tk's generic/ttk/ttkManager.c does, with its message.
pub fn checkTtkLabelWidget(w: *const Widget, it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    if (text.len == 0) return;
    const lw = w.app.find(text) orelse return failCode(it, "TK LOOKUP WINDOW", text, "bad window path name \"{s}\"", .{text});
    const ok = blk: {
        if (lw == w or lw.isToplevel()) break :blk false;
        var a: ?*const Widget = w;
        while (a) |x| : (a = x.parent) {
            if (x == lw.parent) break :blk true;
            if (x.isToplevel()) break :blk false;
        }
        break :blk false;
    };
    if (!ok) return failMaintain(it, text, w.path);
}

/// The error of a ttk widget that cannot manage a window, as
/// Ttk_Maintainable gives it: Tk 9 names both windows in quotes.
pub fn failMaintain(it: *ztcl.Interp, child: []const u8, parent: []const u8) ztcl.Error {
    if (it.tcl9()) return failCode(it, "TTK GEOMETRY MAINTAINABLE", null, "cannot add \"{s}\" as content of \"{s}\"", .{ child, parent });
    return failCode(it, "TTK GEOMETRY MAINTAINABLE", null, "can't add {s} as slave of {s}", .{ child, parent });
}

/// A number with an optional unit: c (centimeter), i (inch), m
/// (millimeter), p (point). `scaling` is logical pixels for each point.
/// The result is rounded, and limited to +-2^24.
pub fn parsePixels(text: []const u8, scaling: f64) ?i32 {
    const v = parseFPixels(text, scaling) orelse return null;
    return num.px(@intFromFloat(@round(v)));
}

/// The same distance as `parsePixels`, with its fraction.
pub fn parseFPixels(text: []const u8, scaling: f64) ?f64 {
    if (text.len == 0) return null;
    var digits = text;
    var factor: f64 = 1;
    switch (text[text.len - 1]) {
        'c' => factor = 72.0 / 2.54 * scaling,
        'i' => factor = 72.0 * scaling,
        'm' => factor = 72.0 / 25.4 * scaling,
        'p' => factor = scaling,
        else => {},
    }
    if (factor != 1 or std.mem.indexOfScalar(u8, "cimp", text[text.len - 1]) != null) digits = text[0 .. text.len - 1];
    if (digits.len == 0) return null;
    for (digits) |ch| switch (ch) {
        '0'...'9', '.', '+', '-', 'e', 'E' => {},
        else => return null,
    };
    const v = std.fmt.parseFloat(f64, digits) catch return null;
    if (std.math.isNan(v)) return null;
    return std.math.clamp(v * factor, -max_pixels, max_pixels);
}

fn matchWord(text: []const u8, words: []const []const u8) ?usize {
    if (text.len == 0) return null;
    var found: ?usize = null;
    for (words, 0..) |wd, i| {
        if (std.mem.eql(u8, wd, text)) return i;
        if (std.mem.startsWith(u8, wd, text)) {
            if (found != null) return null;
            found = i;
        }
    }
    return found;
}

/// The index of an anchor word in `anchor_words`. As in Tk, a start of
/// "center" such as "c" is center.
pub fn anchorIndex(text: []const u8) ?usize {
    for (anchor_words, 0..) |w, i| if (std.mem.eql(u8, w, text)) return i;
    if (text.len > 0 and std.mem.startsWith(u8, "center", text)) return 8;
    return null;
}

/// A boolean as Tcl reads it: 0, 1, a word (`boolWord`), or any other
/// number, which is true when it is not zero.
pub fn parseBool(text: []const u8) ?bool {
    if (boolWord(text)) |b| return b;
    if (ztcl.value.parseIntStrict(text)) |n| return n != 0;
    if (ztcl.value.parseDouble(text)) |d| return if (std.math.isNan(d)) null else d != 0;
    // An integer past 64 bits.
    return if (ztcl.value.parseInt(text) != null) true else null;
}

/// The boolean of 0, 1, or a start of true, yes, on, false, no, or off, in
/// any case.
fn boolWord(text: []const u8) ?bool {
    var buf: [8]u8 = undefined;
    if (text.len == 0 or text.len > buf.len) return null;
    const lower = std.ascii.lowerString(&buf, text);
    if (std.mem.eql(u8, lower, "1")) return true;
    if (std.mem.eql(u8, lower, "0")) return false;
    const yes = [_][]const u8{ "true", "yes", "on" };
    const no = [_][]const u8{ "false", "no", "off" };
    for (yes) |s| if (std.mem.startsWith(u8, s, lower)) {
        // "o" is ambiguous with "off".
        if (lower.len == 1 and lower[0] == 'o') return null;
        return true;
    };
    for (no) |s| if (std.mem.startsWith(u8, s, lower)) {
        if (lower.len == 1 and lower[0] == 'o') return null;
        return false;
    };
    return null;
}

fn joinWords(it: *ztcl.Interp, words: []const []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    for (words, 0..) |wd, i| {
        // Two words have no comma: "horizontal or vertical".
        if (i > 0) try out.appendSlice(a, if (words.len == 2) " " else ", ");
        if (i + 1 == words.len and words.len > 1) try out.appendSlice(a, "or ");
        try out.appendSlice(a, wd);
    }
    return out.items;
}

/// The values of an option with a fixed set of them, for the completion
/// of the shell (#783), or none.
pub fn valueWords(s: *const Spec) []const []const u8 {
    return switch (s.type) {
        .relief => &relief_words,
        .anchor => &anchor_words,
        .justify => &justify_words,
        .word, .state => s.words,
        .boolean => &.{ "0", "1" },
        else => &.{},
    };
}

const relief_words = [_][]const u8{ "flat", "groove", "raised", "ridge", "solid", "sunken" };
pub const anchor_words = [_][]const u8{ "n", "ne", "e", "se", "s", "sw", "w", "nw", "center" };
const justify_words = [_][]const u8{ "left", "right", "center" };

/// A double in the form of Tcl: an integral value gets ".0".
pub fn formatDouble(a: std.mem.Allocator, v: f64) ![]const u8 {
    if (v == @trunc(v) and @abs(v) < 1e15) return std.fmt.allocPrint(a, "{d}.0", .{@as(i64, @intFromFloat(v))});
    return std.fmt.allocPrint(a, "{d}", .{v});
}

/// True for a class with the option table of Tk: a screen distance reads
/// back as the script gave it (`6m` stays `6m`), and an option error adds
/// the line `(processing "-x" option)` to `errorInfo`. The scope is Button,
/// Label, Checkbutton, and Radiobutton on purpose: the classes that
/// `button.test` covers. The rules are general in Tk (Tk_SetOptions and
/// Tk_InitOptions, generic/tkConfig.c), so the other classic widgets are a
/// follow-up.
/// True for the canvas and the scrollbar: Tk configures them with the
/// older table of Tk_ConfigureWidget. A bad screen distance has the code
/// TK VALUE FRACTIONAL_PIXELS at the level 8.6, and the widget checks the
/// sign of a distance itself at the level 9.1, with no error code.
fn oldConfig(w: *const Widget) bool {
    if (w.class.ttk) return false;
    return std.mem.eql(u8, w.class.tk_class, "Canvas") or std.mem.eql(u8, w.class.tk_class, "Scrollbar");
}

pub fn optionTable(w: *const Widget) bool {
    if (w.class.ttk) return false;
    for ([_][]const u8{ "Button", "Label", "Checkbutton", "Radiobutton" }) |c| {
        if (std.mem.eql(u8, c, w.class.tk_class)) return true;
    }
    return false;
}

/// The text of an option once the pending pairs are stored: the last
/// pending value, else the stored one.
fn effectiveText(w: *const Widget, pending: []const Pending, name: []const u8) ?[]const u8 {
    var k = pending.len;
    while (k > 0) {
        k -= 1;
        if (std.mem.eql(u8, w.class.specs[pending[k].index].name, name)) return pending[k].text;
    }
    if (maybe(w, name)) |sl| if (sl.set) return sl.text;
    return null;
}

/// Checks the size options of a classic button after its pairs are read,
/// before any is stored. With an image or a bitmap the size is a screen
/// distance, else an integer, and each configure checks it again. Follows
/// ConfigureButton in generic/tkButton.c of Tk 8.6.16 (docs/references/tk.md).
///
/// At the level 9.1, a size below 0 becomes 0, also one that an earlier
/// configure stored.
fn checkButtonSize(w: *Widget, it: *ztcl.Interp, pending: []Pending) ztcl.Error!void {
    var touched = false;
    for (pending) |p| {
        const n = w.class.specs[p.index].name;
        if (std.mem.eql(u8, n, "-width") or std.mem.eql(u8, n, "-height") or std.mem.eql(u8, n, "-image") or std.mem.eql(u8, n, "-bitmap")) touched = true;
    }
    if (!touched) return;
    var pic = false;
    for ([_][]const u8{ "-image", "-bitmap" }) |n| {
        if (effectiveText(w, pending, n)) |t| if (t.len > 0) {
            pic = true;
        };
    }
    for ([_][]const u8{ "-width", "-height" }) |n| {
        const t = effectiveText(w, pending, n) orelse continue;
        const v: ?i64 = if (pic) (if (parsePixels(t, w.app.scaling)) |px| px else null) else std.fmt.parseInt(i64, std.mem.trim(u8, t, " "), 0) catch null;
        if (v) |size| {
            if (size < 0 and it.tcl9()) for (pending) |*p| if (std.mem.eql(u8, w.class.specs[p.index].name, n)) {
                p.text = "0";
                p.parsed = .{ .int = 0 };
            };
            continue;
        }
        const r = if (pic)
            failPixels(it, "TK VALUE PIXELS", t, false)
        else
            notInt(it, t);
        // Tk 9.1 quotes the name (ConfigureButton of tkButton.c and
        // ConfigureMenuButton of tkMenubutton.c).
        if (it.tcl9()) it.startContext("\n    (processing \"{s}\" option)", .{n}) else it.startContext("\n    (processing {s} option)", .{n});
        return r;
    }
}

/// True for a widget that keeps a shortened word in full: `-orient v` reads
/// back as `vertical`. In Tk 8.6 a ttk widget keeps the text of the script,
/// apart from an entry, whose words are numbers in its record.
fn fullWord(w: *const Widget, it: *const ztcl.Interp) bool {
    if (!w.class.ttk or it.tcl9()) return true;
    return matchExact(w.class.tk_class, &.{ "TEntry", "TCombobox", "TSpinbox" }) != null;
}

/// Parses the text of one option. On a bad value it sets the message of
/// `wish` and returns `error.TclError`. A screen distance returns its
/// normalized text in `norm`.
pub fn parseValue(w: *const Widget, it: *ztcl.Interp, spec_in: Spec, text: []const u8, norm: *[]const u8) ztcl.Error!Parsed {
    var spec = spec_in;
    if (spec.empty8 and it.tcl9()) spec.allow_empty = false;
    if (spec.empty9 and it.tcl9()) spec.allow_empty = true;
    norm.* = text;
    if (text.len == 0 and (spec.allow_empty or (spec.allow_empty9 and it.tcl9())) and spec.type != .synonym) return .{ .text = text };
    if (spec.check) |f| try f(w, it, text);
    // An integer of Tk 8.6 that its record keeps as a number, so `+3`
    // reads back as 3.
    const underline8 = !w.class.ttk and spec.type == .int and std.mem.eql(u8, spec.name, "-underline");
    if ((spec.int8 or underline8) and !it.tcl9()) {
        const v = intArg(it, .{ .str = text }) catch |e| return e;
        if (v > std.math.maxInt(i32) or v < std.math.minInt(i32)) return overflow(it);
        norm.* = try std.fmt.allocPrint(it.alloc(), "{d}", .{v});
        return if (underline8) .{ .int = v } else .{ .pixels = @intCast(v) };
    }
    switch (spec.type) {
        .string, .variable, .script => return .{ .text = text },
        .font => {
            try @import("fontcmd.zig").check(w.app, text);
            return .{ .text = text };
        },
        .cursor => {
            try checkCursor(it, text);
            return .{ .text = text };
        },
        .bitmap => {
            if (matchExact(text, &bitmap_names) == null and !std.mem.startsWith(u8, text, "@"))
                return failCode(it, "TK LOOKUP BITMAP", text, "bitmap \"{s}\" not defined", .{text});
            // An `@file` bitmap reads at the configure, as Tk_GetBitmap
            // does: a file that does not read is an error.
            if (text.len > 1 and text[0] == '@' and w.app.file_bitmaps.find(text) == null) {
                const image_mod = @import("image.zig");
                const file = text[1..];
                const bad = struct {
                    fn of(i: *ztcl.Interp, f: []const u8) ztcl.Error {
                        return i.fail("error reading bitmap file \"{s}\"", .{f});
                    }
                }.of;
                const data = image_mod.bitmapText(it, "", file) catch |e| return if (e == error.OutOfMemory) e else bad(it, file);
                const x = image_mod.parseXbm(it.alloc(), data) orelse return bad(it, file);
                try w.app.file_bitmaps.add(w.app.gpa, text, x.w, x.h, x.bits);
            }
            return .{ .text = text };
        },
        .synonym => return .none,
        .locale => {
            var buf: [24]u8 = undefined;
            const canon = @import("locale.zig").normalizeTk(text, &buf) orelse return it.fail("Invalid locale", .{});
            norm.* = try it.alloc().dupe(u8, canon);
            return .{ .text = norm.* };
        },
        .int => {
            // -underline of Tk 9 is an index (TK_OPTION_INDEX of
            // generic/tkConfig.c at core-9-1-0). A ttk widget keeps the
            // text of the script, and the others have the form of `Index9`.
            if (it.tcl9() and std.mem.eql(u8, spec.name, "-underline")) {
                const x = Index9.parse(text) orelse return it.fail("bad index \"{s}\": must be integer?[+-]integer?, end?[+-]integer?, or \"\"", .{text});
                if (!w.class.ttk) norm.* = try x.text(it.alloc());
                return .{ .int = x.fromStart() };
            }
            // The size of a button with a picture is in screen distances.
            // `checkButtonSize` fails a distance with no picture, once all
            // pairs of the call are read.
            if (std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0)) |v| return .{ .int = v } else |_| {}
            if (optionTable(w) and (std.mem.eql(u8, spec.name, "-width") or std.mem.eql(u8, spec.name, "-height"))) {
                if (parsePixels(text, w.app.scaling)) |px| return .{ .int = @intCast(px) };
                // A bad text fails in `checkButtonSize`, with the message of
                // the case: integer, or screen distance.
                return .{ .int = 0 };
            }
            const v = std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0) catch
                return notInt(it, text);
            return .{ .int = v };
        },
        .pixels => {
            const old = oldConfig(w);
            // -width and -height of a ttk widget take no "" in Tk.
            const empty_ok = spec.allow_empty and !(w.class.ttk and (std.mem.eql(u8, spec.name, "-width") or std.mem.eql(u8, spec.name, "-height")));
            const v = parsePixels(text, w.app.scaling) orelse {
                // -elementborderwidth of the scrollbar of 9.1 has no code.
                if (old and it.tcl9() and empty_ok) return it.fail("expected screen distance or \"\" but got \"{s}\"", .{text});
                return failPixels(it, if (old) "TK VALUE FRACTIONAL_PIXELS" else "TK VALUE PIXELS", text, empty_ok);
            };
            // A ttk widget of Tk 9.1 refuses a negative distance too.
            if (it.tcl9() and w.class.ttk and v < 0 and !spec.neg_ok and !std.mem.eql(u8, w.class.tk_class, "TPanedwindow") and
                !std.mem.eql(u8, spec.name, "-rowheight") and !std.mem.eql(u8, spec.name, "-headingheight")) return failPixels(it, "TK VALUE PIXELS", text, empty_ok);
            // Tk 9.1 keeps the text of a screen distance of a classic
            // widget, and a negative distance is an error
            // (TK_OPTION_PIXELS of generic/tkConfig.c at core-9-1-0).
            if (it.tcl9() and !w.class.ttk) {
                if (v < 0 and !spec.neg_ok) {
                    if (!old) return failPixels(it, "TK VALUE PIXELS", text, spec.allow_empty);
                    // The canvas and the scrollbar check the sign
                    // themselves, with no error code. The text of the
                    // scrollbar for -elementborderwidth is as Tk 9.1 has it.
                    if (spec.allow_empty) return it.fail("expected screen distance  or \"\"but got \"{s}\"", .{text});
                    return it.fail("expected screen distance but got \"{s}\"", .{text});
                }
                return .{ .pixels = v };
            }
            // A classic widget has no negative highlight ring, as in Tk.
            if (v < 0 and !w.class.ttk and std.mem.eql(u8, spec.name, "-highlightthickness")) {
                norm.* = "0";
                return .{ .pixels = 0 };
            }
            // The option table of these classes and of each ttk class keeps
            // the text of the script: `403.4` and `10c` stay (ztk#2515).
            if (!spec.keep_text and !optionTable(w) and !w.class.ttk) norm.* = try std.fmt.allocPrint(it.alloc(), "{d}", .{v});
            return .{ .pixels = v };
        },
        .color => {
            if (text.len == 0 and spec.allow_empty) return .{ .text = text };
            if (geom.Color.parseTk(text)) |c| return .{ .color = c };
            return colorError(it, text);
        },
        .boolean => {
            // Tk 9 adds or "" when the option takes an empty value
            // (TK_OPTION_NULL_OK in generic/tkConfig.c at core-9-1-0).
            // The older table of the canvas and the scrollbar gives TCL
            // VALUE BOOLEAN at the level 8.6.
            // That table takes only 0, 1, and the words.
            const old = !it.tcl9() and oldConfig(w);
            const b = (if (old) boolWord(text) else parseBool(text)) orelse return failCode(it, if (old) "TCL VALUE BOOLEAN" else "TCL VALUE NUMBER", null, "expected boolean value{s} but got \"{s}\"", .{ emptyNote(it, w, spec), text });
            // A ttk widget has 0 or 1 for -exportselection and -striped, and
            // the text of the script for the -wrap of a spinbox.
            if (!w.class.ttk or !std.mem.eql(u8, spec.name, "-wrap")) norm.* = if (b) "1" else "0";
            return .{ .boolean = b };
        },
        .anchor => {
            const i = anchorIndex(text) orelse
                return failCode(it, "TCL LOOKUP INDEX anchor", text, "{s} anchor \"{s}\": must be n, ne, e, se, s, sw, w, nw, {s}", .{ badWord(text, &.{ "n", "ne", "e", "se", "s", "sw", "w", "nw", "center" }), text, if (emptyNote(it, w, spec).len > 0) "center, or \"\"" else "or center" });
            if (fullWord(w, it)) norm.* = anchor_words[i];
            return .{ .anchor = @fromBackingInt(@intCast(i)) };
        },
        .relief => {
            const i = matchWord(text, &relief_words) orelse {
                // Tk_GetRelief of the older table of the canvas and the
                // scrollbar, at 8.6.
                if (!it.tcl9() and oldConfig(w)) return it.failCode("TK VALUE RELIEF", "bad relief \"{s}\": must be flat, groove, raised, ridge, solid, or sunken", .{text});
                // Tk 9 names the empty value of an option that takes it.
                return failCode(it, "TCL LOOKUP INDEX relief", text, "{s} relief \"{s}\": must be flat, groove, raised, ridge, solid, {s}sunken{s}", .{ if (spec.bad_relief_only and !it.tcl9()) "bad" else badWord(text, &relief_words), text, if (it.tcl9() and spec.allow_empty) "" else "or ", if (it.tcl9() and spec.allow_empty) ", or \"\"" else "" });
            };
            if (fullWord(w, it)) norm.* = relief_words[i];
            return .{ .relief = @fromBackingInt(@intCast(i)) };
        },
        .justify => {
            const i = matchWord(text, &justify_words) orelse
                return failCode(it, "TCL LOOKUP INDEX justification", text, "{s} justification \"{s}\": must be left, right, {s}", .{ badWord(text, &justify_words), text, if (emptyNote(it, w, spec).len > 0) "center, or \"\"" else "or center" });
            if (fullWord(w, it)) norm.* = justify_words[i];
            return .{ .justify = @fromBackingInt(@intCast(if (i == 1) 2 else if (i == 2) 1 else i)) };
        },
        .word => {
            const i = matchWord(text, spec.words) orelse {
                const what = if (spec.word_name.len > 0) spec.word_name else spec.name[1..];
                // Tk_GetOrient of the older table of the scrollbar.
                if (oldConfig(w) and std.mem.eql(u8, what, "orientation"))
                    return it.failCode("TK VALUE ORIENTATION", "bad orientation \"{s}\": must be vertical or horizontal", .{text});
                const listed = if (it.tcl9()) spec.words9 orelse spec.words else spec.words8 orelse spec.words;
                const words = if (emptyNote(it, w, spec).len > 0) try joinEmpty(it, listed) else try joinWords(it, listed);
                // The bad anchor of the label of a ttk labelframe of 9.1.
                if (it.tcl9() and w.class.ttk and std.mem.eql(u8, what, "labelanchor"))
                    return it.failCode("TTK LABEL ANCHOR", "Bad label anchor specification {s}", .{text});
                // The state of the older table of the canvas.
                if (oldConfig(w) and std.mem.eql(u8, what, "state value"))
                    return it.failCode("TK VALUE STATE", "{s} {s} \"{s}\": must be {s}", .{ badWord(text, listed), what, text, words });
                const code = try std.fmt.allocPrint(it.alloc(), "TCL LOOKUP INDEX {s}", .{what});
                return failCode(it, code, text, "{s} {s} \"{s}\": must be {s}", .{ badWord(text, listed), what, text, words });
            };
            if (fullWord(w, it)) norm.* = spec.words[i];
            return .{ .word = @intCast(i) };
        },
        .double => {
            const v = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " ")) catch
                return failCode(it, "TCL VALUE NUMBER", null, "expected floating-point number but got \"{s}\"", .{text});
            if (std.math.isNan(v) or std.math.isInf(v)) return failCode(it, "TCL VALUE NUMBER", null, "expected floating-point number but got \"{s}\"", .{text});
            // A `ttk` widget keeps the text of a double as the script gave it.
            if (!w.class.ttk) norm.* = try formatDouble(it.alloc(), v);
            return .{ .double = v };
        },
        .image => {
            if (w.class.ttk) _ = try it.list(.{ .str = text });
            const name = imageName(w, text);
            @import("tkicons.zig").ensure(w.app, name);
            if (w.app.images.find(name) == null) return failCode(it, "TK LOOKUP IMAGE", name, "image \"{s}\" {s}", .{ name, notExist(it) });
            return .{ .text = text };
        },
        .state => {
            const i = matchWord(text, spec.words) orelse
                return failCode(it, "TCL LOOKUP INDEX state", text, "{s} state \"{s}\": must be {s}", .{ badWord(text, spec.words), text, try joinWords(it, spec.words) });
            if (fullWord(w, it)) norm.* = spec.words[i];
            return .{ .word = @intCast(i) };
        },
    }
}

/// The name of the image in `text`, the value of an image option of `w`.
/// A `ttk` widget has a list there: the name, then pairs of a state and a
/// name. The value of a Tk widget is one name, also with a space in it.
pub fn imageName(w: *const Widget, text: []const u8) []const u8 {
    return if (w.class.ttk) firstElement(w.app.it, text) else text;
}

/// The first element of the list `text`, or the empty text for no element
/// and for a bad list.
pub fn firstElement(it: *ztcl.Interp, text: []const u8) []const u8 {
    const e = (ztcl.value.nextElement(text, 0, null) catch return "") orelse return "";
    if (!e.escaped) return text[e.start..e.end];
    const words = it.list(.{ .str = text[0..e.next] }) catch return "";
    return it.str(words[0]) catch "";
}

/// An error with the message and the `-errorcode` of `wish`. The code
/// is the words of `code`, then `word` as one more list element when it
/// is not null, as Tk adds the bad value.
/// The words of a missing name in a message: Tk 8.6 says "doesn't
/// exist", and Tk 9 says "does not exist" (for example
/// Tk_GetImage of generic/tkImage.c at core-9-1-0).
pub fn notExist(it: *const ztcl.Interp) []const u8 {
    return if (it.tcl9()) "does not exist" else "doesn't exist";
}

/// The error of a bad screen distance. Tk 8.6 says `bad screen distance
/// "TEXT"`, with the error code `code8`, or none when it is null. Tk 9
/// says `expected screen distance but got "TEXT"`, with ` or ""` when an
/// empty value is valid, and the code TK VALUE PIXELS
/// (Tk_GetPixelsFromObj of generic/tkObj.c and DoObjConfig of
/// generic/tkConfig.c at core-9-1-0). Tk 9 cuts the text at 50
/// characters.
pub fn failPixels(it: *ztcl.Interp, code8: ?[]const u8, text: []const u8, empty_ok: bool) ztcl.Error {
    if (!it.tcl9()) {
        const c = code8 orelse return it.fail("bad screen distance \"{s}\"", .{text});
        return it.failCode(c, "bad screen distance \"{s}\"", .{text});
    }
    var end: usize = 0;
    var n: usize = 0;
    while (end < text.len and n < 50) : (n += 1) {
        end += std.unicode.utf8ByteSequenceLength(text[end]) catch 1;
    }
    const or_empty: []const u8 = if (empty_ok) " or \"\"" else "";
    return it.failCode("TK VALUE PIXELS", "expected screen distance{s} but got \"{s}\"", .{ or_empty, text[0..@min(end, text.len)] });
}

/// The error of a window path that names no widget, with the code
/// `TK LOOKUP WINDOW path` of Tk.
pub fn badWindow(it: *ztcl.Interp, path: []const u8) ztcl.Error {
    return it.failWords(&.{ "TK", "LOOKUP", "WINDOW", path }, "bad window path name \"{s}\"", .{path});
}

pub fn failCode(it: *ztcl.Interp, code: []const u8, word: ?[]const u8, comptime fmt: []const u8, args: anytype) ztcl.Error {
    const last = word orelse return it.failCode(code, fmt, args);
    const a = it.alloc();
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, code);
    try out.append(a, ' ');
    try ztcl.value.appendElement(a, &out, last, false);
    return it.failCode(out.items, fmt, args);
}

/// The error of a color that does not parse, as Tk gives it: a name that
/// starts with `#` has bad hex digits (`TK VALUE COLOR`), and another
/// name is not in the table of names (`TK LOOKUP COLOR` and the name).
pub fn colorError(it: *ztcl.Interp, text: []const u8) ztcl.Error {
    if (text.len > 0 and text[0] == '#') return failCode(it, "TK VALUE COLOR", null, "invalid color name \"{s}\"", .{text});
    return failCode(it, "TK LOOKUP COLOR", text, "unknown color name \"{s}\"", .{text});
}

/// The message of `colorError`, for a caller that writes its message
/// into a buffer.
pub fn colorMessage(buf: []u8, text: []const u8) []const u8 {
    const word = if (text.len > 0 and text[0] == '#') "invalid" else "unknown";
    return std.fmt.bufPrint(buf, "{s} color name \"{s}\"", .{ word, text }) catch "bad color";
}

/// The built-in bitmaps of Tk.
/// True when TEXT names a bitmap of Tk: a built-in name or `@FILE`.
pub fn isBitmap(text: []const u8) bool {
    return matchExact(text, &bitmap_names) != null or std.mem.startsWith(u8, text, "@");
}

const bitmap_names = [_][]const u8{ "error", "gray75", "gray50", "gray25", "gray12", "hourglass", "info", "questhead", "question", "warning" };

/// The cursors of Tk: the cursor font of X, then the names of Windows.
const cursor_names = [_][]const u8{
    "X_cursor",           "arrow",               "based_arrow_down", "based_arrow_up", "boat",              "bogosity",
    "bottom_left_corner", "bottom_right_corner", "bottom_side",      "bottom_tee",     "box_spiral",        "center_ptr",
    "circle",             "clock",               "coffee_mug",       "cross",          "cross_reverse",     "crosshair",
    "diamond_cross",      "dot",                 "dotbox",           "double_arrow",   "draft_large",       "draft_small",
    "draped_box",         "exchange",            "fleur",            "gobbler",        "gumby",             "hand1",
    "hand2",              "heart",               "icon",             "iron_cross",     "left_ptr",          "left_side",
    "left_tee",           "leftbutton",          "ll_angle",         "lr_angle",       "man",               "middlebutton",
    "mouse",              "pencil",              "pirate",           "plus",           "question_arrow",    "right_ptr",
    "right_side",         "right_tee",           "rightbutton",      "rtl_logo",       "sailboat",          "sb_down_arrow",
    "sb_h_double_arrow",  "sb_left_arrow",       "sb_right_arrow",   "sb_up_arrow",    "sb_v_double_arrow", "shuttle",
    "sizing",             "spider",              "spraycan",         "star",           "target",            "tcross",
    "top_left_arrow",     "top_left_corner",     "top_right_corner", "top_side",       "top_tee",           "trek",
    "ul_angle",           "umbrella",            "ur_angle",         "watch",          "xterm",             "none",
    "ibeam",              "no",                  "size",             "size_ne_sw",     "size_ns",           "size_nw_se",
    "size_we",            "starting",            "uparrow",          "wait",
};

/// Checks a `-cursor` value as Tk on Windows does: the first word of the
/// list is a cursor name in any case, or `@` and a file. Tk on Windows
/// checks no color after the name.
fn checkCursor(it: *ztcl.Interp, text: []const u8) ztcl.Error!void {
    const words = it.list(.{ .str = text }) catch |e| {
        if (e != error.TclError) return e;
        return failCode(it, "TK VALUE CURSOR", null, "bad cursor spec \"{s}\"", .{text});
    };
    if (words.len > 0) {
        const name = try it.str(words[0]);
        if (std.mem.startsWith(u8, name, "@")) {
            // The file must be there, as Tk reads it (cursor-2.2).
            const words2 = [_]ztcl.Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = name[1..] } };
            const script = try it.str(try ztcl.value.newList(it.alloc(), &words2));
            if (it.eval(script)) |_| return else |e| if (e != error.TclError) return e;
            return failCode(it, "TK VALUE CURSOR", null, "bad cursor spec \"{s}\"", .{text});
        }
        for (cursor_names) |n| if (std.ascii.eqlIgnoreCase(n, name)) return;
    }
    return failCode(it, "TK VALUE CURSOR", null, "bad cursor spec \"{s}\"", .{text});
}

fn matchExact(text: []const u8, words: []const []const u8) ?usize {
    for (words, 0..) |wd, i| if (std.mem.eql(u8, wd, text)) return i;
    return null;
}

/// An index of Tk 9 (TkGetIntForIndex of generic/tkObj.c at core-9-1-0,
/// with Tcl_GetIntForIndex): the empty string is -1, and `end-N`,
/// `end+N`, `A+B`, and `A-B` are sums. `end` is `last`. A result below 0
/// is -1. Null for another word.
pub fn index9(t: []const u8, last: i64) ?i64 {
    const s = std.mem.trim(u8, t, " \t\n");
    if (s.len == 0) return -1;
    var base: i64 = undefined;
    var rest: []const u8 = undefined;
    if (std.mem.startsWith(u8, s, "end")) {
        base = last;
        rest = s[3..];
    } else {
        var i: usize = 1;
        while (i < s.len and s[i] != '+' and s[i] != '-') i += 1;
        base = std.fmt.parseInt(i64, s[0..i], 0) catch return null;
        rest = s[i..];
    }
    var v = base;
    if (rest.len > 0) {
        if (rest.len < 2 or (rest[0] != '+' and rest[0] != '-') or rest[1] == '+' or rest[1] == '-') return null;
        const off = std.fmt.parseInt(i64, rest[1..], 0) catch return null;
        v = if (rest[0] == '+') base +| off else base -| off;
    }
    return if (v < 0) -1 else v;
}

/// The value of an index option of Tk 9, such as `-underline`, in the form
/// that `cget` gives: the integer of a sum, `end-N`, `end+1` for each index
/// past the end or of 2147483647 and more, and the empty text for an index
/// before the start. `5+2` is 7. A number past 64 bits counts as the
/// largest one.
pub const Index9 = struct {
    base: enum { none, start, end },
    n: i64 = 0,

    const most = std.math.maxInt(i32);

    /// Null for a text that is no index.
    pub fn parse(t: []const u8) ?Index9 {
        const s = std.mem.trim(u8, t, " \t\n\r\x0b\x0c");
        if (s.len == 0) return if (t.len == 0) .{ .base = .none } else null;
        if (std.mem.startsWith(u8, t, "end")) {
            const v = if (t.len == 3) 0 else offset(t[3..]) orelse return null;
            if (v <= -most) return .{ .base = .none };
            return .{ .base = .end, .n = @min(v, 1) };
        }
        var i: usize = 1;
        while (i < s.len and s[i] != '+' and s[i] != '-') i += 1;
        var v = number(s[0..i]) orelse return null;
        if (i < s.len) v +|= offset(s[i..]) orelse return null;
        if (v < 0) return .{ .base = .none };
        return if (v >= most) .{ .base = .end, .n = 1 } else .{ .base = .start, .n = v };
    }

    /// `+N` or `-N`, where N can have a sign of its own.
    fn offset(s: []const u8) ?i64 {
        const v = number(s[1..]) orelse return null;
        return switch (s[0]) {
            '+' => v,
            '-' => 0 -| v,
            else => null,
        };
    }

    fn number(s: []const u8) ?i64 {
        return std.fmt.parseInt(i64, s, 0) catch |e| switch (e) {
            error.Overflow => if (s[0] == '-') -std.math.maxInt(i64) else std.math.maxInt(i64),
            error.InvalidCharacter => null,
        };
    }

    pub fn text(x: Index9, gpa: std.mem.Allocator) error{OutOfMemory}![]u8 {
        return switch (x.base) {
            .none => gpa.dupe(u8, ""),
            .start => std.fmt.allocPrint(gpa, "{d}", .{x.n}),
            .end => if (x.n == 0) gpa.dupe(u8, "end") else std.fmt.allocPrint(gpa, "end{c}{d}", .{ @as(u8, if (x.n > 0) '+' else '-'), @abs(x.n) }),
        };
    }

    /// The index from the start, or -1 for none and for one from the end,
    /// whose place depends on the text of the widget.
    pub fn fromStart(x: Index9) i64 {
        return if (x.base == .start) x.n else -1;
    }
};

/// An index of a managed window at the level 9.1, as TkGetIntForIndex
/// reads it for Ttk_GetContentIndexFromObj: the forms of `index9`, and an
/// integer too large for 64 bits is past the end. Null for another word.
pub fn managedIndex9(t: []const u8, last: i64) ?i64 {
    if (index9(t, last)) |v| return v;
    const s = std.mem.trim(u8, t, " \t\n");
    const digits = if (s.len > 0 and (s[0] == '+' or s[0] == '-')) s[1..] else s;
    if (digits.len == 0) return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    return if (s[0] == '-') -1 else std.math.maxInt(i64);
}

/// The index of an option of a class, with the abbreviation rule of Tk.
/// An unknown name and an ambiguous prefix give the same message.
pub fn find(it: *ztcl.Interp, specs: []const Spec, name: []const u8) ztcl.Error!usize {
    var found: ?usize = null;
    var ambiguous = false;
    if (name.len > 0 and name[0] == '-') {
        // The full name first: the bindings and most scripts give it, and
        // a check of the length skips most specs with no compare of bytes.
        for (specs, 0..) |s, i| {
            if (s.name.len == name.len and !hiddenIn(s, it) and std.mem.eql(u8, s.name, name)) return i;
        }
        for (specs, 0..) |s, i| {
            if (hiddenIn(s, it)) continue;
            if (std.mem.startsWith(u8, s.name, name)) {
                if (found != null) ambiguous = true else found = i;
            }
        }
    }
    if (found) |f| if (!ambiguous) return f;
    return failCode(it, "TK LOOKUP OPTION", name, "unknown option \"{s}\"", .{name});
}

/// True when a script cannot name the option in the Tcl release of `it`.
pub fn hiddenIn(s: Spec, it: *const ztcl.Interp) bool {
    return s.hidden or (s.tk9 and !it.tcl9());
}

/// One slot of the cache of option lookups of an App (`App.opt_cache`).
pub const OptSlot = struct {
    specs: usize = 0,
    name: usize = 0,
    /// The spec with the name, and the real spec of a synonym.
    found: u32 = 0,
    real: u32 = 0,
};

pub const opt_cache_len = 256;

/// `resolve(find(...))` for an option of `w`, through a direct-mapped
/// cache of the App, as objc_msgSend finds a method by the address of its
/// selector. The slot comes from the addresses of the spec table and of
/// the name: the generated C ABI and a compiled script pass the same name
/// each time. A hit needs the same addresses and the same text of the
/// name in the spec, so an address that now holds other text only misses.
/// Only a full name goes in the cache; a prefix takes the full lookup.
pub fn findFor(w: *Widget, it: *ztcl.Interp, name: []const u8) ztcl.Error!usize {
    const specs = w.class.specs;
    const sp = @intFromPtr(specs.ptr);
    const np = @intFromPtr(name.ptr);
    const slot = &w.app.opt_cache[((sp ^ (np *% @as(usize, @truncate(@as(u64, 0x9E3779B97F4A7C15))))) >> 7) % opt_cache_len];
    if (slot.specs == sp and slot.name == np) {
        const s = specs[slot.found].name;
        if (s.len == name.len and std.mem.eql(u8, s, name)) return slot.real;
    }
    const found = try find(it, specs, name);
    const real = try resolve(it, specs, found);
    if (specs[found].name.len == name.len) slot.* = .{ .specs = sp, .name = np, .found = @intCast(found), .real = @intCast(real) };
    return real;
}

/// The index that a synonym points to. A real option returns itself.
fn resolve(it: *ztcl.Interp, specs: []const Spec, i: usize) ztcl.Error!usize {
    if (specs[i].type != .synonym) return i;
    return find(it, specs, specs[i].target);
}

/// The text that `cget` gives for option `i` (not a synonym). An option
/// that the script did not set and that has a style property gives the
/// computed style, as `#rrggbb` for a color and as an integer for a width.
pub fn textOf(w: *Widget, it: *ztcl.Interp, i: usize) ztcl.Error![]const u8 {
    // As in `wish`, `-text` reads the value of a `-textvariable`.
    if (w.class.variable_text) |f| if (std.mem.eql(u8, w.class.specs[i].name, "-text")) {
        if (f(w)) |shown| return shown;
    };
    const s = w.opts[i];
    if (s.set) return s.text;
    const sp = w.class.specs[i];
    if (sp.now9) |n| if (it.tcl9()) return n;
    // With win32 the default of Tk on Windows comes before the one of
    // the classic widgets of X11.
    if (winDefault(w, sp)) |d| {
        // The name of a color of the system of Windows counts only while
        // the style paints that color; else the painted color.
        // A scrollbar paints -background on its thumb and its arrows, and
        // the trough on the widget, so its own background is no check.
        if (sp.from_style and sp.style_prop == .background and !std.mem.eql(u8, w.class.command, "scrollbar")) if (geom.Color.parseTk(d)) |c| {
            w.app.ensureStyle(w);
            const b = w.style.background;
            if (b.r != c.r or b.g != c.g or b.b != c.b) {
                var buf: [7]u8 = undefined;
                return try it.alloc().dupe(u8, b.formatTk(&buf));
            }
        };
        return d;
    }
    if (classicOf(w, sp)) |d| {
        if (!it.tcl9()) if (sp.classic_now8) |n| return n;
        return d;
    }
    if (sp.type == .double and s.value == .double and !w.class.ttk) return formatDouble(it.alloc(), s.value.double);
    if (sp.from_style and sp.style_prop != .none) {
        w.app.ensureStyle(w);
        switch (sp.style_prop) {
            .background => {
                var buf: [7]u8 = undefined;
                return try it.alloc().dupe(u8, shownBackground(w).formatTk(&buf));
            },
            .border_width => return try std.fmt.allocPrint(it.alloc(), "{d}", .{@as(i32, @intFromFloat(@round(w.style.border_width[0])))}),
            .padx => return try std.fmt.allocPrint(it.alloc(), "{d}", .{w.style.padding.left}),
            .pady => return try std.fmt.allocPrint(it.alloc(), "{d}", .{w.style.padding.top}),
            .focus_ring => {
                // The style of the widget with the focus, as a probe.
                var probe = w.*;
                probe.state.focus = true;
                probe.state.focus_visible = true;
                const st = w.app.styles.compute(&probe, null, null, w.app.env);
                return try std.fmt.allocPrint(it.alloc(), "{d}", .{@as(i32, @intFromFloat(@ceil(st.outline_width)))});
            },
            .none => {},
        }
    }
    return widgetDefault(w, sp, it);
}

/// Whether the script set option `name` to a value other than the one
/// that `cget` gives with no value of the script: the default of the
/// class, or the computed style. A widget draws a look of Tk, such as the
/// ring of -highlightthickness, only for such a value, so that setting
/// the default again changes no pixel (#744). Compares by value, with no
/// allocation, so the paint can call it.
pub fn differsFromDefault(w: *const Widget, name: []const u8) bool {
    const i = for (w.class.specs, 0..) |sp, k| {
        if (std.mem.eql(u8, sp.name, name)) break k;
    } else return false;
    const s = &w.opts[i];
    if (!s.set) return false;
    const sp = w.class.specs[i];
    const it = w.app.it;
    var text: ?[]const u8 = null;
    if (sp.now9) |n| if (it.tcl9()) {
        text = n;
    };
    if (text == null) if (classicOf(w, sp)) |d| {
        text = if (!it.tcl9()) sp.classic_now8 orelse d else d;
    };
    switch (s.value) {
        .pixels => |px| {
            const d: i32 = if (text) |t| parsePixels(t, w.app.scaling) orelse return true else if (sp.from_style and sp.style_prop == .focus_ring) blk: {
                // As `textOf`: the style of the widget with the focus.
                var probe = w.*;
                probe.state.focus = true;
                probe.state.focus_visible = true;
                const st = w.app.styles.compute(&probe, null, null, w.app.env);
                break :blk @intFromFloat(@ceil(st.outline_width));
            } else parsePixels(defaultOf(sp, it), w.app.scaling) orelse return true;
            return px != d;
        },
        .color => |c| {
            const d = geom.Color.parseTk(text orelse defaultOf(sp, it)) orelse return true;
            return !std.meta.eql(c, d);
        },
        else => return !std.mem.eql(u8, s.text, text orelse defaultOf(sp, it)),
    }
}

/// The background of a widget as a color of Tk, which has no alpha. The
/// theme gives a label a clear background, so the answer is the color of
/// the windows behind it, and a program can put it back.
fn shownBackground(w: *Widget) geom.Color {
    w.app.ensureStyle(w);
    const own = w.style.background;
    if (own.a == 255) return own;
    const behind: geom.Color = if (w.parent) |p| shownBackground(p) else .{ .r = 255, .g = 255, .b = 255 };
    return @import("style.zig").over(own, behind);
}

/// The default of Tk for a classic widget under the classic look.
fn classicOf(w: *const Widget, sp: Spec) ?[]const u8 {
    if (w.class.ttk or !w.app.classic_look) return null;
    return sp.classic;
}

/// The default of an option in the Tcl release of `it`.
pub fn defaultOf(sp: Spec, it: *const ztcl.Interp) []const u8 {
    if (sp.default9) |d| if (it.tcl9()) return d;
    return sp.default;
}

/// The default of Tk on Windows of an option of a classic widget, with the
/// classic theme and the windowing system win32, or null.
fn winDefault(w: *Widget, sp: Spec) ?[]const u8 {
    if (w.class.ttk or !w.app.classic_look) return null;
    if (!std.mem.eql(u8, @import("wm.zig").windowingOf(w.app), "win32")) return null;
    return @import("widgets/windefaults.zig").find(w.class.command, sp.name);
}

/// The default of an option of widget `w`: that of Windows, else
/// `defaultOf`.
pub fn widgetDefault(w: *Widget, sp: Spec, it: *const ztcl.Interp) []const u8 {
    return winDefault(w, sp) orelse defaultOf(sp, it);
}

fn item(it: *ztcl.Interp, w: *Widget, i: usize) ztcl.Error!ztcl.Value {
    const a = it.alloc();
    const sp = w.class.specs[i];
    if (sp.type == .synonym) {
        const to = if (w.class.synonym_db_name) w.class.specs[try resolve(it, w.class.specs, i)].db_name else sp.target;
        return ztcl.value.newList(a, &.{ .{ .str = sp.name }, .{ .str = to } });
    }
    const default = sp.listed_default orelse winDefault(w, sp) orelse classicOf(w, sp) orelse defaultOf(sp, it);
    return ztcl.value.newList(a, &.{
        .{ .str = sp.name },
        .{ .str = sp.db_name },
        .{ .str = sp.db_class },
        if (isTextDefault(w, it, sp)) .{ .str = default } else try ofText(w, it, sp, default),
        try valueOf(w, it, i),
    });
}

/// The value of option `i` (not a synonym), as `cget` and `configure`
/// give it. Its string form is `textOf`, and its type is the type of the
/// object of Tk, so that an embedder that reads the type (`_tkinter` of
/// Python) gets a number for a number (ztk#885).
pub fn valueOf(w: *Widget, it: *ztcl.Interp, i: usize) ztcl.Error!Value {
    const sp = w.class.specs[i];
    if (w.class.cget_value) |f| if (f(w, sp.name)) |v| return v;
    const text = try textOf(w, it, i);
    // A command value keeps its command in the value of `cget`, so that
    // `{*}[$w cget -command] moveto 0.5` runs it (ztk#2247). The text of a
    // -textvariable comes before the value of -text.
    const slot = &w.opts[i];
    if (slot.held) |v| if (text.ptr == slot.text.ptr) return v;
    return ofText(w, it, sp, try it.alloc().dupe(u8, text));
}

/// `text` as the number or the list that Tk gives for the option, else as text.
/// `text` lives as long as the result.
fn ofText(w: *const Widget, it: *ztcl.Interp, sp: Spec, text: []const u8) ztcl.Error!Value {
    if (isText(w, it, sp)) return .{ .str = text };
    if (numbersOf(sp)) |t| if (isList(w, it, sp)) return numberList(it, t, text);
    if (isList(w, it, sp)) return try listOf(it, sp, text) orelse .{ .str = text };
    // The -width of a ttk button or label is an object that Tk reads as an
    // integer, so a string of the script becomes a number (ztk#2515).
    if (w.class.ttk and sp.type == .string and std.mem.eql(u8, sp.name, "-width"))
        return try typed(it, if (it.tcl9()) .int else .pixels, text) orelse .{ .str = text };
    return try typed(it, sp.type, text) orelse .{ .str = text };
}

/// True for the word `-all` of `configure -all`, in a class with no
/// option whose name starts with it.
fn isAll(it: *ztcl.Interp, specs: []const Spec, arg: ztcl.Value) ztcl.Error!bool {
    if (!std.mem.eql(u8, try it.str(arg), "-all")) return false;
    for (specs) |sp| if (std.mem.startsWith(u8, sp.name, "-all")) return false;
    return true;
}

/// The values of the options that move the content of `w` in its window: the
/// border, the highlight ring, and the padding. Null when `args` names none
/// of them. A change of one gives a mapped widget a `<Configure>` at once
/// with its size of now, as Tk tells the managers of the content (ztk#2518).
/// Measured in wish 8.6.14 and 9.1.0 on each class: a canvas, a menu, and
/// most ttk widgets send none.
fn insetOf(w: *Widget, it: *ztcl.Interp, args: []const ztcl.Value) ztcl.Error!?[]const u8 {
    const eq = std.mem.eql;
    const cmd = w.class.command;
    const holder = eq(u8, cmd, "frame") or eq(u8, cmd, "labelframe") or eq(u8, cmd, "toplevel");
    const ttk_holder = eq(u8, cmd, "ttk::frame") or eq(u8, cmd, "ttk::labelframe");
    if (eq(u8, cmd, "canvas") or eq(u8, cmd, "menu") or (w.class.ttk and !ttk_holder)) return null;
    const names: []const []const u8 = if (ttk_holder) &.{ "-borderwidth", "-padding" } else if (holder or eq(u8, cmd, "text")) &.{ "-borderwidth", "-highlightthickness", "-padx", "-pady" } else &.{ "-borderwidth", "-highlightthickness" };
    var out: ?[]const u8 = null;
    var k: usize = 0;
    while (k + 1 < args.len) : (k += 2) {
        const i = try resolve(it, w.class.specs, find(it, w.class.specs, try it.str(args[k])) catch return null);
        for (names) |n| if (eq(u8, n, w.class.specs[i].name)) {
            out = try std.mem.concat(it.alloc(), u8, &.{ out orelse "", try textOf(w, it, i), " " });
        };
    }
    return out;
}

/// `path configure ?option? ?value option value ...?`
pub fn configure(w: *Widget, it: *ztcl.Interp, args: []const ztcl.Value) ztcl.Error!ztcl.Value {
    const specs = w.class.specs;
    if (args.len == 0 or (args.len == 1 and try isAll(it, specs, args[0]))) {
        const all = args.len == 1;
        const a = it.alloc();
        var items: std.ArrayListUnmanaged(ztcl.Value) = .empty;
        // An addition of ztk (`extra`) is not in the list, as wish lacks it,
        // unless Tk 9.1 has it (`listed9`).
        const listed = struct {
            fn f(sp: Spec, ip: *ztcl.Interp, every: bool) bool {
                return !hiddenIn(sp, ip) and (every or !sp.extra or (sp.listed9 and ip.tcl9()));
            }
        }.f;
        var done: [256]bool = @splat(false);
        if (it.tcl9()) for (w.class.order9) |name| for (specs, 0..) |sp, i| {
            if (i < done.len and !done[i] and std.mem.eql(u8, sp.name, name) and listed(sp, it, all)) {
                done[i] = true;
                try items.append(a, try item(it, w, i));
            }
        };
        for (specs, 0..) |sp, i| if ((i >= done.len or !done[i]) and listed(sp, it, all)) try items.append(a, try item(it, w, i));
        return ztcl.value.wrapList(a, items.items);
    }
    if (args.len == 1) {
        const i = try find(it, specs, try it.str(args[0]));
        return item(it, w, try resolve(it, specs, i));
    }
    const inset = if (w.cfg_mapped) try insetOf(w, it, args) else null;
    try apply(w, it, args);
    if (inset) |old| if (w.alive()) {
        const now = try insetOf(w, it, args) orelse old;
        if (!std.mem.eql(u8, old, now)) {
            const g = w.cfg_geom;
            var ev: bind.WidgetEvent = .{ .type = .configure, .widget = w, .x = g.x, .y = g.y, .width = g.w, .height = g.h };
            bind.deliver(w.app, &ev);
        }
    };
    return ztcl.Value.empty;
}

/// `path cget option`
pub fn cget(w: *Widget, it: *ztcl.Interp, name: ztcl.Value) ztcl.Error!ztcl.Value {
    return valueOf(w, it, try findFor(w, it, try it.str(name)));
}

/// True for an option that Tk gives as text and not as a number: each
/// option of the canvas and of the scrollbar, whose older option table
/// (Tk_ConfigureWidget) makes a new string, and `-width` and `-height` of
/// the menubutton of Tk 8.6, which are strings there. `wish` 8.6.16 and
/// 9.1.0 show this with `tcl::unsupported::representation`.
fn isText(w: *const Widget, it: *const ztcl.Interp, sp: Spec) bool {
    if (oldConfig(w)) return true;
    if (it.tcl9() or w.class.ttk or !std.mem.eql(u8, w.class.tk_class, "Menubutton")) return false;
    return std.mem.eql(u8, sp.name, "-width") or std.mem.eql(u8, sp.name, "-height");
}

/// True for an option whose default is text in the list of `configure`,
/// though its value is a number. `wish` 8.6.16 and 9.1.0 show this with
/// `tcl::unsupported::representation`.
fn isTextDefault(w: *const Widget, it: *const ztcl.Interp, sp: Spec) bool {
    const class = w.class.tk_class;
    const names: []const []const u8 = if (w.class.ttk)
        (if (it.tcl9() and std.mem.eql(u8, class, "TScale")) &.{"-length"} else return false)
    else if (std.mem.eql(u8, class, "Text"))
        &.{ "-autoseparators", "-maxundo", "-undo" }
    else if (!it.tcl9())
        return false
    else if (std.mem.eql(u8, class, "Scale"))
        &.{ "-length", "-sliderlength", "-width" }
    else if (std.mem.eql(u8, class, "Panedwindow"))
        &.{ "-handlepad", "-handlesize", "-sashwidth" }
    else
        return false;
    return matchExact(sp.name, names) != null;
}

/// "ambiguous" when `text` is the start of two or more of `words`, as
/// the empty text is, else "bad": the first word of the error of a value
/// that is not one of `words`, as in wish.
/// The words, then `or ""`: the list of an option that takes "".
fn joinEmpty(it: *ztcl.Interp, words: []const []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (words) |wd| {
        if (wd.len == 0) continue;
        try out.appendSlice(it.alloc(), wd);
        try out.appendSlice(it.alloc(), ", ");
    }
    try out.appendSlice(it.alloc(), "or \"\"");
    return out.items;
}

/// The error of a word that is no word of a list, as Tcl_GetIndexFromObj
/// gives it: `bad KIND "TEXT": must be MUST`, or `ambiguous` when the text
/// starts two or more words, as an empty text does. Use it for the values
/// that no option table reads, such as the ones of `grid` and `place`.
pub fn failWord(it: *ztcl.Interp, comptime kind: []const u8, text: []const u8, words: []const []const u8, must: []const u8) ztcl.Error {
    return failCode(it, "TCL LOOKUP INDEX " ++ kind, text, "{s} " ++ kind ++ " \"{s}\": must be {s}", .{ badWord(text, words), text, must });
}

/// The error of a text that is no anchor.
pub fn failAnchor(it: *ztcl.Interp, text: []const u8) ztcl.Error {
    return failWord(it, "anchor", text, std.meta.fieldNames(Anchor), "n, ne, e, se, s, sw, w, nw, or center");
}

pub fn badWord(text: []const u8, words: []const []const u8) []const u8 {
    var n: usize = 0;
    for (words) |wd| {
        if (std.mem.startsWith(u8, wd, text)) n += 1;
    }
    return if (n >= 2) "ambiguous" else "bad";
}

/// The value of an option of type int, pixels, boolean, or double as a number,
/// as Tk gives the object of the option, so an embedder that reads the
/// type of the result (Python's `_tkinter`) gets a number. Only a text
/// that the number gives back with no change is a number, so the string
/// form stays the same: `5` is an int, `1c` and `1.50` stay text. A
/// boolean is the int 0 or 1, as Tk keeps it.
pub fn typed(it: *ztcl.Interp, t: Type, text: []const u8) ztcl.Error!?Value {
    switch (t) {
        .boolean => return if (text.len == 1 and (text[0] == '0' or text[0] == '1')) .{ .int = text[0] - '0' } else null,
        .int => return kinds.intOf(text),
        // A fractional distance is a double, as `-padx 2.5` in Tk.
        .pixels => return kinds.intOf(text) orelse try kinds.doubleOf(it, text),
        // A `ttk` widget keeps the text of the script, which can be an
        // integer, and so do the defaults of Tk 8.6.
        .double => return try kinds.doubleOf(it, text) orelse kinds.intOf(text),
        else => return null,
    }
}

pub fn apply(w: *Widget, it: *ztcl.Interp, pairs: []const ztcl.Value) ztcl.Error!void {
    return applyEx(w, it, pairs, false);
}

const Pending = struct { index: usize, text: []const u8, parsed: Parsed, held: ?Value = null, command: bool = false };

/// Gives the first `n` slots back, last first, and frees the new texts.
/// The record of the source stays, because it frees the old record.
fn rollback(w: *Widget, pend: []const Pending, olds: []const Slot, n: usize) void {
    var j = n;
    while (j > 0) {
        j -= 1;
        const slot = &w.opts[pend[j].index];
        w.app.gpa.free(slot.text);
        releaseHeld(w, slot);
        const src = slot.src;
        slot.* = olds[j];
        slot.src = src;
    }
}

/// Like `apply`. With `creating` set, a create-only option is allowed.
pub fn applyEx(w: *Widget, it: *ztcl.Interp, pairs: []const ztcl.Value, creating: bool) ztcl.Error!void {
    const specs = w.class.specs;
    const a = it.alloc();
    // A configure of a few options, the common case, needs no allocation.
    var pend_buf: [16]Pending = undefined;
    var pending: std.ArrayList(Pending) = .initBuffer(&pend_buf);
    // The text of an integer value of the first pairs, such as a width
    // from the C ABI: printed here, with no allocation in the interp.
    var int_text: [16][24]u8 = undefined;
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const name = try it.str(pairs[k]);
        const i = try findFor(w, it, name);
        if (k + 1 >= pairs.len) return failCode(it, "TK VALUE_MISSING", null, "value for \"{s}\" missing", .{name});
        if (specs[i].create_only and !creating) {
            if (w.class.ttk) {
                // Tk reads the value first, so a bad one has its own error.
                var given: []const u8 = undefined;
                _ = try parseValue(w, it, specs[i], try it.str(pairs[k + 1]), &given);
                return it.fail("attempt to change read-only option", .{});
            }
            // frame, labelframe, and toplevel give the code of wish.
            const c = w.class.command;
            // Tk on Windows looks for the window of -use of a toplevel
            // first (frame-2.8): 8.6 says "doesn't exist", 9.1 "does not
            // exist".
            if (std.mem.eql(u8, c, "toplevel") and std.mem.eql(u8, specs[i].name, "-use") and
                std.mem.eql(u8, @import("wm.zig").windowingOf(w.app), "win32"))
            {
                const v = try it.str(pairs[k + 1]);
                // wish 9.1 on Windows takes an empty value with no error
                // and no change.
                if (std.mem.trim(u8, v, " \t\n").len == 0) continue;
                const frame = @import("widgets/frame.zig");
                const id = frame.parseTclInt(std.mem.trim(u8, v, " \t\n")) orelse return it.failCode("TCL VALUE NUMBER", "expected integer but got \"{s}\"", .{v});
                const target = frame.windowOfId(w, id) orelse return if (it.tcl9())
                    it.failCode("TK EMBED EXIST", "window \"{s}\" does not exist", .{v})
                else
                    it.failCode("TK EMBED EXIST", "window \"{s}\" doesn't exist", .{v});
                if (!frame.isContainer(target)) return it.failCode("TK EMBED CONTAINER", "the window to use is not a Tk container", .{});
            }
            if (std.mem.eql(u8, c, "frame") or std.mem.eql(u8, c, "labelframe") or std.mem.eql(u8, c, "toplevel"))
                return it.failCode("TK FRAME CREATE_ONLY", "can't modify {s} option after widget is created", .{specs[i].name});
            return it.fail("can't modify {s} option after widget is created", .{specs[i].name});
        }
        const text = switch (pairs[k + 1]) {
            .int => |v| if (k / 2 < int_text.len)
                std.fmt.bufPrint(&int_text[k / 2], "{d}", .{v}) catch unreachable
            else
                try it.str(pairs[k + 1]),
            else => try it.str(pairs[k + 1]),
        };
        var norm: []const u8 = text;
        const parsed = parseValue(w, it, specs[i], text, &norm) catch |e| {
            // Tk_SetOptions in generic/tkConfig.c adds the word as typed.
            if (e == error.TclError and optionTable(w) and !w.app.dbg.from_db) it.startContext("\n    (processing \"{s}\" option)", .{name[0..@min(name.len, 40)]});
            return e;
        };
        if (w.class.ttk) try checkTtk(w, it, specs[i].name, norm);
        if (pending.items.len == pending.capacity) {
            // Past the buffer, the list moves to the allocator of the call.
            var more: std.ArrayList(Pending) = try .initCapacity(a, pending.capacity * 2);
            more.appendSliceAssumeCapacity(pending.items);
            pending = more;
        }
        const given = pairs[k + 1];
        const command = specs[i].type == .script and it.holdsCommandValue(given);
        const keep = command or switch (given) {
            .int => keepsInt(specs[i]) and keepsValue(w, it, specs[i]),
            .double, .bytes => keepsValue(w, it, specs[i]),
            .list => keepsValue(w, it, specs[i]) or (numbersOf(specs[i]) == null and isList(w, it, specs[i])),
            else => false,
        };
        pending.appendAssumeCapacity(.{ .index = i, .text = norm, .parsed = parsed, .held = if (keep) given else null, .command = command });
    }
    if (pending.items.len == 0) return;
    if (optionTable(w)) try checkButtonSize(w, it, pending.items);
    var changed_buf: [16]usize = undefined;
    const changed = if (pending.items.len <= changed_buf.len) changed_buf[0..pending.items.len] else try a.alloc(usize, pending.items.len);
    const rec = w.app.dbg.sources;
    // The old slots stay until `configured` succeeds. An error gives them back.
    var old_buf: [16]Slot = undefined;
    const olds = if (pending.items.len <= old_buf.len) old_buf[0..pending.items.len] else try a.alloc(Slot, pending.items.len);
    var done: usize = 0;
    // An error of memory gives back the slots that this loop changed.
    errdefer rollback(w, pending.items, olds, done);
    for (pending.items, changed, olds) |p, *c, *old| {
        const gpa = w.app.gpa;
        const slot = &w.opts[p.index];
        // The slot always gets its own copy, also of the same text: a trace
        // can configure the widget again and free the text of the slot,
        // while `olds` still has the old one for the rollback (ztk#2501).
        const same = slot.set and std.mem.eql(u8, slot.text, p.text);
        const prev = if (rec) try a.dupe(u8, try textOf(w, it, p.index)) else "";
        const owned = try gpa.dupe(u8, p.text);
        old.* = slot.*;
        // A text that changes once the widget shows gets tabular digits
        // (`style.autoNumeric`).
        if (!same and w.mapped and std.mem.eql(u8, w.class.specs[p.index].name, "-text")) w.text_changed = true;
        if (p.held) |v| holdValue(it, v) catch |e| {
            gpa.free(owned);
            return e;
        };
        slot.* = .{ .set = true, .text = owned, .value = p.parsed, .src = slot.src, .held = p.held, .held_command = p.command };
        // A parsed text value points at the owned copy.
        if (p.parsed == .text) slot.value = .{ .text = owned };
        c.* = p.index;
        done += 1;
        if (rec) debug.note(w, it, p.index, if (w.app.dbg.from_db) .optiondb else if (creating) .create else .configure, pairs, prev);
    }
    // The loop is done: the error path below does its own rollback.
    done = 0;
    defer w.app.dbg.trace.reason = 0;
    w.afterConfigure(changed) catch |e| {
        if (w.life == .alive) {
            rollback(w, pending.items, olds, pending.items.len);
            // Tk_RestoreSavedOptions, then ConfigureListbox (listbox.c) runs
            // again with the old values, so that the state matches the options.
            w.afterConfigure(changed) catch {};
        } else for (olds) |old| {
            if (old.set) w.app.gpa.free(old.text);
            releaseHeld(w, &old);
        }
        return e;
    };
    for (olds) |old| {
        if (old.set) w.app.gpa.free(old.text);
        releaseHeld(w, &old);
    }
    // A trace of a variable can delete a `ttk` widget in its own configure.
    // TtkWidgetConfigureCommand (ttkWidget.c) gives "widget has been destroyed" then.
    if (w.class.ttk and w.life == .dead) return it.fail("widget has been destroyed", .{});
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

/// The checks of a `ttk` option before it is set: the style needs a
/// layout (Ttk_CreateLayout in ttkLayout.c, code `TTK LOOKUP LAYOUT`),
/// and a variable needs a namespace that exists (Ttk_TraceVariable in
/// ttkTrace.c, which fails in Tcl_TraceVar2 with `TCL LOOKUP VARNAME`).
/// "Horizontal" or "Vertical" for a ttk widget with -orient, else null.
/// The panedwindow has one layout for both orientations.
fn orientOf(w: *Widget, it: *ztcl.Interp) ztcl.Error!?[]const u8 {
    if (std.mem.eql(u8, w.class.tk_class, "TPanedwindow")) return null;
    for (w.class.specs, 0..) |sp, i| if (std.mem.eql(u8, sp.name, "-orient")) {
        const t = try textOf(w, it, i);
        return if (t.len > 0 and t[0] == 'v') "Vertical" else "Horizontal";
    };
    return null;
}

fn checkTtk(w: *Widget, it: *ztcl.Interp, name: []const u8, text: []const u8) ztcl.Error!void {
    if (text.len == 0) return;
    if (std.mem.eql(u8, name, "-style")) {
        if (!@import("ttk/style.zig").styleKnown(w.app, text, w.tk_class)) {
            // A widget with -orient looks for the layout of its
            // orientation, as TtkGetOrientedLayout of ttkWidget.c does.
            const name_ = if (try orientOf(w, it)) |o| try std.fmt.allocPrint(it.alloc(), "{s}.{s}", .{ o, text }) else text;
            return it.failWords(&.{ "TTK", "LOOKUP", "LAYOUT", name_ }, "Layout {s} not found", .{name_});
        }
    } else if (std.mem.eql(u8, name, "-variable") or std.mem.eql(u8, name, "-textvariable")) {
        const full = try widget_mod.globalVar(it.alloc(), text);
        const base = full[0 .. std.mem.indexOfScalar(u8, full, '(') orelse full.len];
        if (!it.parentNsExists(base)) return it.failWords(&.{ "TCL", "LOOKUP", "VARNAME", text }, "can't trace \"{s}\": parent namespace doesn't exist", .{text});
    }
}

/// Sets one option with the given dirty flags, for an animation step. A
/// color changes no size, so its step runs no measure and no layout.
pub fn setOne(w: *Widget, it: *ztcl.Interp, i: usize, text: []const u8, d: widget_mod.Dirty) ztcl.Error!void {
    var norm: []const u8 = text;
    const parsed = try parseValue(w, it, w.class.specs[i], text, &norm);
    const gpa = w.app.gpa;
    const owned = try gpa.dupe(u8, norm);
    const slot = &w.opts[i];
    const prev = if (w.app.dbg.sources) try it.alloc().dupe(u8, try textOf(w, it, i)) else "";
    if (slot.set) gpa.free(slot.text);
    releaseHeld(w, slot);
    slot.* = .{ .set = true, .text = owned, .value = parsed, .src = slot.src };
    if (parsed == .text) slot.value = .{ .text = owned };
    if (w.app.dbg.sources) debug.note(w, it, i, .animate, &.{}, prev);
    const changed = [_]usize{i};
    try w.afterConfigure(&changed);
    if (w.life == .dead) return;
    w.invalidate(d);
}

/// Sets the text and the value of one option with no `configured` call,
/// for a class that keeps an option equal to its own state (the `-value`
/// of a `ttk` range widget).
pub fn store(w: *Widget, i: usize, text: []const u8, parsed: Parsed) !void {
    const gpa = w.app.gpa;
    const owned = try gpa.dupe(u8, text);
    const slot = &w.opts[i];
    if (slot.set) gpa.free(slot.text);
    releaseHeld(w, slot);
    slot.* = .{ .set = true, .text = owned, .value = if (parsed == .text) .{ .text = owned } else parsed, .src = slot.src };
    if (w.app.dbg.sources) debug.note(w, w.app.it, i, .internal, &.{}, "");
}

/// The index of an option of the class. The name is a real option.
pub fn index(w: *const Widget, comptime name: []const u8) usize {
    for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return i;
    @panic("no option " ++ name);
}

/// A typed reader for the class code. The name is a real option.
pub fn maybe(w: *const Widget, name: []const u8) ?*const Slot {
    for (w.class.specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) return &w.opts[i];
    return null;
}

pub fn get(w: *const Widget, comptime name: []const u8) *const Slot {
    // The place of the option in the last class that asked for it. A class
    // asks for one name many times, such as the canvas for `-state` with
    // each item that it paints. The name decides, so a place of another
    // class or another thread costs only the search.
    const last = struct {
        var at: std.atomic.Value(u32) = .init(0);
    };
    const specs = w.class.specs;
    const at = last.at.load(.monotonic);
    if (at < specs.len and std.mem.eql(u8, specs[at].name, name)) return &w.opts[at];
    for (specs, 0..) |s, i| if (std.mem.eql(u8, s.name, name)) {
        last.at.store(@intCast(i), .monotonic);
        return &w.opts[i];
    };
    @panic("no option " ++ name);
}

/// Makes the slots of a new widget and parses each default.
pub fn initSlots(w: *Widget, it: *ztcl.Interp) !void {
    const specs = w.class.specs;
    const gpa = w.app.gpa;
    w.opts = try gpa.alloc(Slot, specs.len);
    for (w.opts) |*s| s.* = .{};
    for (specs, w.opts) |sp, *s| defaultSlot(w, it, sp, s);
}

fn defaultSlot(w: *Widget, it: *ztcl.Interp, sp: Spec, s: *Slot) void {
    const def = widgetDefault(w, sp, it);
    if (sp.type == .synonym or def.len == 0) return;
    var norm: []const u8 = undefined;
    s.value = parseValue(w, it, sp, def, &norm) catch .none;
    if (s.value == .text) s.value = .{ .text = def };
}

/// Gives each option that no script set the default of the look of now:
/// with win32 the defaults of Windows count only under the classic look,
/// so a widget made before a change of the look takes them at the change,
/// as `cget` does.
pub fn refreshDefaults(w: *Widget, it: *ztcl.Interp) void {
    for (w.class.specs, w.opts) |sp, *s| if (!s.set) defaultSlot(w, it, sp, s);
}

pub fn freeSlots(w: *Widget) void {
    const gpa = w.app.gpa;
    for (w.opts) |s| {
        if (s.set) gpa.free(s.text);
        releaseHeld(w, &s);
        if (s.src) |r| r.free(gpa);
    }
    gpa.free(w.opts);
    w.opts = &.{};
}

/// The error of a word that names no managed window of a ttk notebook or
/// panedwindow: `TTK SLAVE SPEC`, and in Tk 9.1 `TTK MANAGED SPEC` with
/// the words "managed window".
pub fn badManagedSpec(it: *ztcl.Interp, t: []const u8) ztcl.Error {
    if (it.tcl9()) return it.failCode("TTK MANAGED SPEC", "Invalid managed window specification {s}", .{t});
    return it.failCode("TTK SLAVE SPEC", "Invalid slave specification {s}", .{t});
}

/// An integer argument of a widget command, as Tcl_GetIntFromObj reads it:
/// in Tcl 8.6 a bad word gives TCL VALUE INTEGER and a number past 32 bits
/// gives ARITH IOVERFLOW; Tcl 9.1 mode reads it as ztcl does.
pub fn intArg(it: *ztcl.Interp, v: Value) ztcl.Error!i64 {
    if (it.tcl9()) {
        // Tcl 9 gives an overflow for a whole number past 64 bits.
        if (bigInt(try it.str(v))) return overflow(it);
        return it.int(v);
    }
    const t = try it.str(v);
    const n = std.fmt.parseInt(i64, std.mem.trim(u8, t, " \t\n"), 0) catch |e| {
        if (e == error.Overflow) return overflow(it);
        return notInt(it, t);
    };
    if (n > std.math.maxInt(u32) or n < std.math.minInt(i32)) return overflow(it);
    return n;
}

/// True for a whole number, with an optional sign, that 64 bits do not hold.
pub fn bigInt(text: []const u8) bool {
    const t = std.mem.trim(u8, text, " \t\n");
    const d = if (t.len > 0 and (t[0] == '-' or t[0] == '+')) t[1..] else t;
    if (d.len == 0) return false;
    for (d) |c| if (!std.ascii.isDigit(c)) return false;
    _ = std.fmt.parseInt(i64, t, 10) catch |e| return e == error.Overflow;
    return false;
}

/// The error of an integer that has too many digits, as Tcl gives it.
pub fn overflow(it: *ztcl.Interp) ztcl.Error {
    return it.failCode("ARITH IOVERFLOW {integer value too large to represent}", "integer value too large to represent", .{});
}

/// The error of a word that is not an integer: `TCL VALUE INTEGER`, and
/// `TCL VALUE NUMBER` in Tcl 9.1.
pub fn notInt(it: *ztcl.Interp, text: []const u8) ztcl.Error {
    return it.failCode(if (it.tcl9()) "TCL VALUE NUMBER" else "TCL VALUE INTEGER", "expected integer but got \"{s}\"", .{text});
}
