//! The context menu of text in the macOS look (ztk#1075) and in the
//! Windows look (ztk#1080), on an entry, a spinbox, a combobox, or a
//! text. The bindings that show it are Tcl, so a script can change them
//! (`library/textmenu-mac.tcl`, `library/textmenu-win.tcl`); the commands
//! that they call are here (ztk#2178).
//!
//! macOS: a right click or a Control-click shows a menu of the system
//! with Look Up, Cut, Copy, Paste, and Select All, as a text field of
//! Cocoa does. With no selection, the click first selects the word under
//! the pointer, as Cocoa does, so Look Up and Copy act on it. Look Up
//! shows the popover of the dictionary at the start of the baseline of
//! the word (`ztk::mac::lookup`). A misspelled word at the pointer, with
//! `-spellcheck`, adds the guesses of the checker, Ignore Spelling, and
//! Learn Spelling at the top. Share… gives the selected text to the share
//! sheet of macOS (`ztk::share::sheet`).
//!
//! Windows: the menu of the edit box of Windows, Undo, Cut, Copy, Paste,
//! Delete, and Select All, with their keys. A right click keeps the
//! selection. Shift-F10 and the Menu key show the menu at the insert
//! cursor. A misspelled word at the pointer, or at the insert cursor for
//! a key, adds its suggestions, Add to dictionary, and Ignore at the top.
//!
//! The commands call the commands of the widgets, of `menu`, and of
//! `tk_popup` from their words, with no script to parse, and name the
//! commands of Tk with `::` as the namespace `::ztk::priv` has commands
//! such as `menu` of its own.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const options = @import("../options.zig");
const Value = ztcl.Value;
const Interp = ztcl.Interp;
const Error = ztcl.Error;
const eql = std.mem.eql;

const mac_bindings = @embedFile("../library/textmenu-mac.tcl");
const win_bindings = @embedFile("../library/textmenu-win.tcl");

/// The path of the menu.
const menu_path = ".__ztk_textmenu";

/// Runs a command from its words.
fn call(it: *Interp, words: []const []const u8) Error!Value {
    const vs = try it.alloc().alloc(Value, words.len);
    for (words, vs) |w, *v| v.* = .{ .str = w };
    return it.evalWords(vs);
}

/// The result of a command as a string.
fn str(it: *Interp, words: []const []const u8) Error![]const u8 {
    return it.alloc().dupe(u8, try it.str(try call(it, words)));
}

/// The result of a command as a string, or null when it fails.
fn try_str(it: *Interp, words: []const []const u8) Error!?[]const u8 {
    const v = call(it, words) catch |e| switch (e) {
        error.TclError => return null,
        else => return e,
    };
    return try it.alloc().dupe(u8, try it.str(v));
}

fn truth(s: []const u8) bool {
    return options.parseBool(s) orelse false;
}

fn int(it: *Interp, s: []const u8) Error!i64 {
    return std.fmt.parseInt(i64, std.mem.trim(u8, s, " "), 10) catch options.notInt(it, s);
}

fn fmt(it: *Interp, comptime f: []const u8, args: anytype) Error![]const u8 {
    return std.fmt.allocPrint(it.alloc(), f, args);
}

/// The words of a list.
fn items(it: *Interp, s: []const u8) Error![]const []const u8 {
    const vs = try it.list(.{ .str = s });
    const out = try it.alloc().alloc([]const u8, vs.len);
    for (vs, out) |v, *o| o.* = try it.str(v);
    return out;
}

/// A list of words, as a string.
fn list(it: *Interp, words: []const []const u8) Error![]const u8 {
    const vs = try it.alloc().alloc(Value, words.len);
    for (words, vs) |w, *v| v.* = .{ .str = w };
    return it.str(try ztcl.value.newList(it.alloc(), vs));
}

/// `string trim`.
fn trim(it: *Interp, s: []const u8) Error![]const u8 {
    return str(it, &.{ "string", "trim", s });
}

fn isText(it: *Interp, w: []const u8) Error!bool {
    return eql(u8, try str(it, &.{ "winfo", "class", w }), "Text");
}

/// True for a widget of ttk with an entry: its state gives the edit.
fn isTtkEntry(c: []const u8) bool {
    return eql(u8, c, "TEntry") or eql(u8, c, "TSpinbox") or eql(u8, c, "TCombobox");
}

/// True when an entry, a spinbox, or a combobox takes an edit.
fn entryEditable(it: *Interp, w: []const u8) Error!bool {
    var editable = false;
    if (try try_str(it, &.{ w, "cget", "-state" })) |s| editable = eql(u8, s, "normal");
    if (isTtkEntry(try str(it, &.{ "winfo", "class", w }))) {
        editable = !truth(try str(it, &.{ w, "instate", "disabled" })) and !truth(try str(it, &.{ w, "instate", "readonly" }));
    }
    return editable;
}

/// Destroys the old menu and makes a new one.
fn newMenu(it: *Interp) Error!void {
    _ = try call(it, &.{ "::destroy", menu_path });
    _ = try call(it, &.{ "::menu", menu_path, "-tearoff", "0" });
}

fn state(on: bool) []const u8 {
    return if (on) "normal" else "disabled";
}

/// Adds an entry that generates a virtual event on the widget.
fn addEvent(it: *Interp, label: []const u8, accel: ?[]const u8, on: bool, w: []const u8, ev: []const u8) Error!void {
    const cmd = try list(it, &.{ "event", "generate", w, ev });
    if (accel) |k| {
        _ = try call(it, &.{ menu_path, "add", "command", "-label", label, "-accelerator", k, "-state", state(on), "-command", cmd });
    } else {
        _ = try call(it, &.{ menu_path, "add", "command", "-label", label, "-state", state(on), "-command", cmd });
    }
}

fn separator(it: *Interp) Error!void {
    _ = try call(it, &.{ menu_path, "add", "separator" });
}

/// Shows the menu at X Y of the screen, and gives its path.
fn popup(it: *Interp, x: []const u8, y: []const u8) Error!Value {
    _ = try call(it, &.{ "::tk_popup", menu_path, x, y });
    return .{ .str = menu_path };
}

/// `::ztk::priv::textmenu W x y X Y`: the menu of macOS.
fn cmdMac(it: *Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 6) return it.wrongArgs("::ztk::priv::textmenu W x y X Y");
    var a: [5][]const u8 = undefined;
    for (argv[1..], &a) |v, *s| s.* = try it.alloc().dupe(u8, try it.str(v));
    const w = a[0];
    const x = a[1];
    const y = a[2];
    _ = try call(it, &.{ "::focus", w });
    const top = try str(it, &.{ "winfo", "toplevel", w });
    var word: []const u8 = "";
    var editable = false;
    var wx: i64 = 0;
    var wy: i64 = 0;
    if (try isText(it, w)) {
        // With no selection, the word under the pointer.
        if ((try str(it, &.{ w, "tag", "ranges", "sel" })).len == 0) {
            const i = try str(it, &.{ w, "index", try fmt(it, "@{s},{s} wordstart", .{ x, y }) });
            const j = try str(it, &.{ w, "index", try fmt(it, "{s} wordend", .{i}) });
            if ((try trim(it, try str(it, &.{ w, "get", i, j }))).len > 0) {
                _ = try call(it, &.{ w, "tag", "add", "sel", i, j });
                _ = try call(it, &.{ w, "mark", "set", "insert", j });
            }
        }
        const sel = try items(it, try str(it, &.{ w, "tag", "ranges", "sel" }));
        if (sel.len > 0) {
            const words = try it.alloc().alloc([]const u8, sel.len + 2);
            words[0] = w;
            words[1] = "get";
            @memcpy(words[2..], sel);
            word = try str(it, words);
        }
        editable = eql(u8, try str(it, &.{ w, "cget", "-state" }), "normal");
        if (sel.len > 0) {
            // The start of the baseline of the word.
            const dl = try items(it, try str(it, &.{ w, "dlineinfo", sel[0] }));
            const bb = try items(it, try str(it, &.{ w, "bbox", sel[0] }));
            if (dl.len < 5 or bb.len < 1) return it.fail("no box of the selection of {s}", .{w});
            wx = try int(it, bb[0]);
            wy = try int(it, dl[1]) + try int(it, dl[4]);
        }
    } else {
        if (!truth(try str(it, &.{ w, "selection", "present" }))) {
            const s = try str(it, &.{ w, "get" });
            const i = try str(it, &.{ w, "index", try fmt(it, "@{s}", .{x}) });
            const ws = try str(it, &.{ "string", "wordstart", s, i });
            const j = try str(it, &.{ "string", "wordend", s, i });
            const last = try fmt(it, "{d}", .{try int(it, j) - 1});
            if ((try trim(it, try str(it, &.{ "string", "range", s, ws, last }))).len > 0) {
                _ = try call(it, &.{ w, "selection", "range", ws, j });
                _ = try call(it, &.{ w, "icursor", j });
            }
        }
        if (truth(try str(it, &.{ w, "selection", "present" }))) {
            const f = try str(it, &.{ w, "index", "sel.first" });
            const last = try fmt(it, "{d}", .{try int(it, try str(it, &.{ w, "index", "sel.last" })) - 1});
            word = try str(it, &.{ "string", "range", try str(it, &.{ w, "get" }), f, last });
            const bb = try items(it, try str(it, &.{ w, "bbox", f }));
            if (bb.len < 4) return it.fail("no box of the selection of {s}", .{w});
            const font = (try try_str(it, &.{ w, "cget", "-font" })) orelse "TkTextFont";
            const descent = try int(it, try str(it, &.{ "::font", "metrics", font, "-descent" }));
            wx = try int(it, bb[0]);
            wy = try int(it, bb[1]) + try int(it, bb[3]) - descent;
        }
        editable = try entryEditable(it, w);
    }
    try newMenu(it);
    // A misspelled word at the pointer: the guesses of the checker, then
    // Ignore Spelling and Learn Spelling, as the menu of Cocoa has them
    // (ztk#1075).
    if (editable) {
        const sw = try items(it, try str(it, &.{ "::ztk::priv::spellword", w, x, y }));
        if (sw.len >= 3) {
            const sugg = try items(it, try str(it, &.{ "::ztk::priv::spell", "suggest", w, sw[2] }));
            for (sugg) |s| {
                _ = try call(it, &.{ menu_path, "add", "command", "-label", s, "-command", try list(it, &.{ "::ztk::priv::spellreplace", w, sw[0], sw[1], s }) });
            }
            if (sugg.len == 0) _ = try call(it, &.{ menu_path, "add", "command", "-label", "No Guesses Found", "-state", "disabled" });
            try separator(it);
            _ = try call(it, &.{ menu_path, "add", "command", "-label", "Ignore Spelling", "-command", try list(it, &.{ "::ztk::priv::spell", "learn", w, sw[2], "ignore" }) });
            _ = try call(it, &.{ menu_path, "add", "command", "-label", "Learn Spelling", "-command", try list(it, &.{ "::ztk::priv::spell", "learn", w, sw[2], "add" }) });
            try separator(it);
        }
    }
    word = try trim(it, word);
    if (word.len > 0) {
        var label = word;
        if (try int(it, try str(it, &.{ "string", "length", label })) > 30) {
            label = try fmt(it, "{s}…", .{try str(it, &.{ "string", "range", label, "0", "28" })});
        }
        const rx = try int(it, try str(it, &.{ "winfo", "rootx", w })) - try int(it, try str(it, &.{ "winfo", "rootx", top })) + wx;
        const ry = try int(it, try str(it, &.{ "winfo", "rooty", w })) - try int(it, try str(it, &.{ "winfo", "rooty", top })) + wy;
        const cmd = try list(it, &.{ "ztk::mac::lookup", top, word, try fmt(it, "{d}", .{rx}), try fmt(it, "{d}", .{ry}) });
        _ = try call(it, &.{ menu_path, "add", "command", "-label", try fmt(it, "Look Up “{s}”", .{label}), "-command", cmd });
        try separator(it);
    }
    const has = word.len > 0;
    try addEvent(it, "Cut", null, has and editable, w, "<<Cut>>");
    try addEvent(it, "Copy", null, has, w, "<<Copy>>");
    try addEvent(it, "Paste", null, editable, w, "<<Paste>>");
    try separator(it);
    // Share… sends the selected text to the share sheet of macOS, as in
    // a text field of Cocoa (ztk#1075).
    _ = try call(it, &.{ menu_path, "add", "command", "-label", "Share…", "-state", state(has), "-command", try list(it, &.{ "ztk::share::sheet", "show", "-text", word, "-parent", w }) });
    try separator(it);
    _ = try call(it, &.{ menu_path, "add", "command", "-label", "Select All", "-command", try list(it, &.{ "event", "generate", w, "<<SelectAll>>" }) });
    return popup(it, a[3], a[4]);
}

/// `::ztk::priv::spellword W x y`: the misspelled word at x y, or at the
/// insert cursor when x is empty: {first last word}, or empty.
fn cmdSpellWord(it: *Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 4) return it.wrongArgs("::ztk::priv::spellword W x y");
    const w = try it.alloc().dupe(u8, try it.str(argv[1]));
    const x = try it.alloc().dupe(u8, try it.str(argv[2]));
    const y = try it.alloc().dupe(u8, try it.str(argv[3]));
    if (try isText(it, w)) {
        const i = if (x.len == 0) try str(it, &.{ w, "index", "insert" }) else try str(it, &.{ w, "index", try fmt(it, "@{s},{s}", .{ x, y }) });
        const dot = std.mem.indexOfScalar(u8, i, '.') orelse return it.failCode("TK TEXT BAD_INDEX", "bad text index \"{s}\"", .{i});
        const line = i[0..dot];
        const start = try fmt(it, "{s}.0", .{line});
        const r = try items(it, try str(it, &.{ "::ztk::priv::spell", "word", w, try str(it, &.{ w, "get", start, try fmt(it, "{s} lineend", .{start}) }), i[dot + 1 ..] }));
        if (r.len < 2) return Value.empty;
        const a = try fmt(it, "{s}.{s}", .{ line, r[0] });
        const b = try fmt(it, "{s}.{s}", .{ line, r[1] });
        return .{ .str = try list(it, &.{ a, b, try str(it, &.{ w, "get", a, b }) }) };
    }
    const i = if (x.len == 0) try str(it, &.{ w, "index", "insert" }) else try str(it, &.{ w, "index", try fmt(it, "@{s}", .{x}) });
    const s = try str(it, &.{ w, "get" });
    const r = try items(it, try str(it, &.{ "::ztk::priv::spell", "word", w, s, i }));
    if (r.len < 2) return Value.empty;
    const last = try fmt(it, "{d}", .{try int(it, r[1]) - 1});
    return .{ .str = try list(it, &.{ r[0], r[1], try str(it, &.{ "string", "range", s, r[0], last }) }) };
}

/// `::ztk::priv::spellreplace W first last string`.
fn cmdSpellReplace(it: *Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 5) return it.wrongArgs("::ztk::priv::spellreplace W first last string");
    var a: [4][]const u8 = undefined;
    for (argv[1..], &a) |v, *s| s.* = try it.alloc().dupe(u8, try it.str(v));
    if (try isText(it, a[0])) {
        _ = try call(it, &.{ a[0], "replace", a[1], a[2], a[3] });
        const n = try str(it, &.{ "string", "length", a[3] });
        _ = try call(it, &.{ a[0], "mark", "set", "insert", try fmt(it, "{s} + {s} chars", .{ a[1], n }) });
    } else {
        _ = try call(it, &.{ "::ztk::priv::entry", "replace", a[0], a[1], a[2], a[3] });
    }
    return Value.empty;
}

/// The menu of Windows at X Y; `key` for Shift-F10 and the Menu key.
fn winMenu(it: *Interp, w: []const u8, X: []const u8, Y: []const u8, key: bool) Error!Value {
    _ = try call(it, &.{ "::focus", w });
    var has: bool = undefined;
    var editable: bool = undefined;
    var undo: bool = undefined;
    if (try isText(it, w)) {
        has = (try str(it, &.{ w, "tag", "ranges", "sel" })).len > 0;
        editable = eql(u8, try str(it, &.{ w, "cget", "-state" }), "normal");
        undo = editable and truth(try str(it, &.{ w, "edit", "canundo" }));
    } else {
        has = truth(try str(it, &.{ w, "selection", "present" }));
        editable = try entryEditable(it, w);
        undo = editable;
    }
    const paste = editable and if (try try_str(it, &.{ "::clipboard", "get" })) |c| c.len > 0 else false;
    try newMenu(it);
    // A misspelled word at the pointer, or at the insert cursor for a
    // key: its suggestions, then Add to dictionary and Ignore.
    if (editable) {
        const x = if (key) "" else try fmt(it, "{d}", .{try int(it, X) - try int(it, try str(it, &.{ "winfo", "rootx", w }))});
        const y = try fmt(it, "{d}", .{try int(it, Y) - try int(it, try str(it, &.{ "winfo", "rooty", w }))});
        const sw = try items(it, try str(it, &.{ "::ztk::priv::spellword", w, x, y }));
        if (sw.len >= 3) {
            const sugg = try items(it, try str(it, &.{ "::ztk::priv::spell", "suggest", w, sw[2] }));
            for (sugg) |s| {
                _ = try call(it, &.{ menu_path, "add", "command", "-label", s, "-command", try list(it, &.{ "::ztk::priv::spellreplace", w, sw[0], sw[1], s }) });
            }
            if (sugg.len == 0) _ = try call(it, &.{ menu_path, "add", "command", "-label", "No suggestions", "-state", "disabled" });
            _ = try call(it, &.{ menu_path, "add", "command", "-label", "Add to dictionary", "-command", try list(it, &.{ "::ztk::priv::spell", "learn", w, sw[2], "add" }) });
            _ = try call(it, &.{ menu_path, "add", "command", "-label", "Ignore", "-command", try list(it, &.{ "::ztk::priv::spell", "learn", w, sw[2], "ignore" }) });
            try separator(it);
        }
    }
    try addEvent(it, "Undo", "Ctrl+Z", undo, w, "<<Undo>>");
    try separator(it);
    try addEvent(it, "Cut", "Ctrl+X", has and editable, w, "<<Cut>>");
    try addEvent(it, "Copy", "Ctrl+C", has, w, "<<Copy>>");
    try addEvent(it, "Paste", "Ctrl+V", paste, w, "<<Paste>>");
    try addEvent(it, "Delete", "Del", has and editable, w, "<<Clear>>");
    try separator(it);
    try addEvent(it, "Select All", "Ctrl+A", true, w, "<<SelectAll>>");
    return popup(it, X, Y);
}

/// `::ztk::priv::wintextmenu W X Y ?key?`.
fn cmdWin(it: *Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 4 and argv.len != 5) return it.wrongArgs("::ztk::priv::wintextmenu W X Y ?key?");
    var a: [3][]const u8 = undefined;
    for (argv[1..4], &a) |v, *s| s.* = try it.alloc().dupe(u8, try it.str(v));
    const key = argv.len == 5 and truth(try it.str(argv[4]));
    return winMenu(it, a[0], a[1], a[2], key);
}

/// `::ztk::priv::wintextmenukey W`: the menu below the insert cursor.
fn cmdWinKey(it: *Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::wintextmenukey W");
    const w = try it.alloc().dupe(u8, try it.str(argv[1]));
    const b = try items(it, try str(it, &.{ w, "bbox", "insert" }));
    var x = try int(it, try str(it, &.{ "winfo", "rootx", w }));
    var y = try int(it, try str(it, &.{ "winfo", "rooty", w }));
    if (b.len >= 4) {
        x += try int(it, b[0]);
        y += try int(it, b[1]) + try int(it, b[3]);
    }
    return winMenu(it, w, try fmt(it, "{d}", .{x}), try fmt(it, "{d}", .{y}), true);
}

/// Adds the menu with the macOS or the Windows look. Run it after the
/// classes registered their bindings.
pub fn register(app: *App) !void {
    const look = app.platform.nativeLook() orelse "";
    const it = app.it;
    if (eql(u8, look, "macos")) {
        try it.register("::ztk::priv::textmenu", cmdMac);
        try it.register("::ztk::priv::spellword", cmdSpellWord);
        try it.register("::ztk::priv::spellreplace", cmdSpellReplace);
        _ = try it.eval(mac_bindings);
    }
    if (eql(u8, look, "windows")) {
        try it.register("::ztk::priv::spellword", cmdSpellWord);
        try it.register("::ztk::priv::spellreplace", cmdSpellReplace);
        try it.register("::ztk::priv::wintextmenu", cmdWin);
        try it.register("::ztk::priv::wintextmenukey", cmdWinKey);
        _ = try it.eval(win_bindings);
    }
}
