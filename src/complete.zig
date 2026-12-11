//! The completion provider of the shell of ztk (#783): Tab after the
//! first word of a Tk command. The shell of ztcl calls
//! `::ztk::priv::complete::provide words word` (`Options.provider`) and
//! shows its items before its own candidates. Each item is a list of the
//! text, its kind, and a note.
//!
//! The provider picks the source from the words before the cursor: a
//! path gives the widgets of the tree whose path starts with the word; a
//! class command or `configure` and `cget` of a widget give the options
//! and, after an option, its values; `pack`, `grid`, `place`, and `wm`
//! give their subcommands, options, and values from the "must be" list of
//! the error of a call with a wrong word; `tag` and `mark` of a text give
//! the names. The commands of Tk that it calls get their words as a list,
//! with no script to parse (ztk#2178).
//!
//! The data is live: the option specs of each widget class (the native
//! command `::ztk::priv::complete::options`), the widget tree, the
//! current values of a widget, the names of fonts, images, text tags and
//! marks, and the lists of the error messages of `pack`, `grid`, and
//! `place`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const options = @import("options.zig");
const Value = ztcl.Value;

/// The command that the shell of ztk calls (`Options.provider`).
pub const provider = "::ztk::priv::complete::provide";

/// `::ztk::priv::complete::options CLASS-OR-PATH`: a list with one item
/// for each option of a widget class (a class command such as `button`,
/// or the path of a widget): its name, its type, its default, and the
/// list of its values when the set is fixed. No synonym.
fn cmdOptions(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::complete::options classOrPath");
    const app = App.of(it);
    const name = try it.str(argv[1]);
    const class = if (name.len > 0 and name[0] == '.')
        (if (app.find(name)) |w| w.class else null)
    else
        app.classes.get(name);
    const c = class orelse return it.fail("no widget class \"{s}\"", .{name});
    const a = it.alloc();
    var out: std.ArrayList(Value) = .empty;
    for (c.specs) |*s| {
        if (s.type == .synonym) continue;
        const words = options.valueWords(s);
        const wv = try a.alloc(Value, words.len);
        for (words, wv) |w, *v| v.* = .{ .str = try a.dupe(u8, w) };
        try out.append(a, try ztcl.value.newList(a, &.{
            .{ .str = try a.dupe(u8, s.name) },
            .{ .str = try a.dupe(u8, @tagName(s.type)) },
            .{ .str = try a.dupe(u8, s.default) },
            try ztcl.value.newList(a, wv),
        }));
    }
    return ztcl.value.newList(a, out.items);
}

const Error = ztcl.Error;

/// Runs a command from its words.
fn call(it: *ztcl.Interp, words: []const []const u8) Error!Value {
    const a = it.alloc();
    const vs = try a.alloc(Value, words.len);
    for (words, vs) |w, *v| v.* = .{ .str = w };
    return it.evalWords(vs);
}

/// The words of a command, or null when it fails.
fn callList(it: *ztcl.Interp, words: []const []const u8) Error!?[]const Value {
    const v = call(it, words) catch |e| switch (e) {
        error.TclError => return null,
        else => return e,
    };
    return try it.list(v);
}

/// Adds the item {text kind ?note?}.
fn item(it: *ztcl.Interp, out: *std.ArrayList(Value), text: []const u8, kind: []const u8, note: ?[]const u8) Error!void {
    const a = it.alloc();
    const t: Value = .{ .str = try a.dupe(u8, text) };
    const k: Value = .{ .str = kind };
    const v = if (note) |n| try ztcl.value.newList(a, &.{ t, k, .{ .str = try a.dupe(u8, n) } }) else try ztcl.value.newList(a, &.{ t, k });
    try out.append(a, v);
}

/// True when the glob pattern `word*` matches `s`.
fn starts(it: *ztcl.Interp, s: []const u8, word: []const u8) Error!bool {
    const v = try call(it, &.{ "string", "match", try std.fmt.allocPrint(it.alloc(), "{s}*", .{word}), s });
    return std.mem.eql(u8, try it.str(v), "1");
}

/// The widgets whose path starts with the word, in the order of a walk
/// by levels from `.`.
fn paths(it: *ztcl.Interp, out: *std.ArrayList(Value), word: []const u8) Error!void {
    const a = it.alloc();
    var todo: std.ArrayList([]const u8) = .empty;
    try todo.append(a, ".");
    var i: usize = 0;
    while (i < todo.items.len) : (i += 1) {
        const w = todo.items[i];
        if (try starts(it, w, word)) {
            const class = try it.str(try call(it, &.{ "winfo", "class", w }));
            try item(it, out, w, "widget", class);
        }
        const kids = (try callList(it, &.{ "winfo", "children", w })) orelse continue;
        for (kids) |k| try todo.append(a, try a.dupe(u8, try it.str(k)));
    }
}

/// The option specs of a class command or a widget: {name type default
/// words} each, or null for no class.
fn specs(it: *ztcl.Interp, src: []const u8) Error!?[]const Value {
    return callList(it, &.{ "::ztk::priv::complete::options", src });
}

/// The options of a class or a widget that start with the word. A widget
/// gives its current values.
fn opts(it: *ztcl.Interp, out: *std.ArrayList(Value), src: []const u8, word: []const u8) Error!void {
    const a = it.alloc();
    for ((try specs(it, src)) orelse return) |o| {
        const f = try it.list(o);
        const name = try it.str(f[0]);
        if (!try starts(it, name, word)) continue;
        var note: []const u8 = undefined;
        const cur = if (src[0] == '.') call(it, &.{ src, "cget", name }) catch |e| switch (e) {
            error.TclError => null,
            else => return e,
        } else null;
        if (cur) |v| {
            note = try std.fmt.allocPrint(a, "= {s}", .{try it.str(v)});
        } else {
            const def = try it.str(f[2]);
            note = try std.fmt.allocPrint(a, "{s}, default {s}", .{ try it.str(f[1]), if (def.len == 0) "{}" else def });
        }
        try item(it, out, name, "option", note);
    }
}

/// The values of the option `opt` that start with the word.
fn values(it: *ztcl.Interp, out: *std.ArrayList(Value), src: []const u8, opt: []const u8, word: []const u8) Error!void {
    const a = it.alloc();
    var vals: std.ArrayList(Value) = .empty;
    for ((try specs(it, src)) orelse return) |o| {
        const f = try it.list(o);
        if (!std.mem.eql(u8, try it.str(f[0]), opt)) continue;
        const ty = try it.str(f[1]);
        vals.clearRetainingCapacity();
        if (std.mem.eql(u8, ty, "font")) {
            try vals.appendSlice(a, try it.list(try call(it, &.{ "font", "names" })));
            try vals.appendSlice(a, try it.list(try call(it, &.{ "lsort", "-unique", try it.str(try call(it, &.{ "font", "families" })) })));
        } else if (std.mem.eql(u8, ty, "image")) {
            try vals.appendSlice(a, try it.list(try call(it, &.{ "image", "names" })));
        } else {
            try vals.appendSlice(a, try it.list(f[3]));
        }
    }
    for (vals.items) |v| {
        const s = try it.str(v);
        if (try starts(it, s, word)) try item(it, out, s, "value", null);
    }
}

/// The list of the "must be" message of a command that fails, as items.
fn mustBe(it: *ztcl.Interp, out: *std.ArrayList(Value), words: []const []const u8, word: []const u8, kind: []const u8) Error!void {
    const a = it.alloc();
    const vs = try a.alloc(Value, words.len);
    for (words, vs) |w, *v| v.* = .{ .str = w };
    const script = try it.str(try ztcl.value.newList(a, vs));
    _ = call(it, &.{ "uplevel", "#0", script }) catch |e| switch (e) {
        error.TclError => {
            const m = try it.str(it.result);
            const at = std.mem.indexOf(u8, m, "must be ") orelse return;
            const l = m[at + "must be ".len ..];
            // A sentence, such as "a string containing n, e, s, and/or w",
            // is no list.
            if (std.mem.startsWith(u8, l, "a ") or std.mem.startsWith(u8, l, "an ")) return;
            const flat = try it.str(try call(it, &.{ "string", "map", "{, or } { } {, } { } { or } { }", l }));
            for (try it.list(try call(it, &.{ "split", flat }))) |v| {
                const s = try it.str(v);
                if (s.len > 0 and try starts(it, s, word)) try item(it, out, s, kind, null);
            }
            return;
        },
        else => return e,
    };
}

fn exists(it: *ztcl.Interp, path: []const u8) Error!bool {
    return std.mem.eql(u8, try it.str(try call(it, &.{ "winfo", "exists", path })), "1");
}

/// `::ztk::priv::complete::provide WORDS WORD`.
fn cmdProvide(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len != 3) return it.wrongArgs("::ztk::priv::complete::provide words word");
    const a = it.alloc();
    const wv = try it.list(argv[1]);
    const words = try a.alloc([]const u8, wv.len);
    for (wv, words) |v, *w| w.* = try it.str(v);
    const word = try it.str(argv[2]);
    var out: std.ArrayList(Value) = .empty;
    try provide(it, &out, words, word);
    return ztcl.value.newList(a, out.items);
}

fn provide(it: *ztcl.Interp, out: *std.ArrayList(Value), words: []const []const u8, word: []const u8) Error!void {
    const eql = std.mem.eql;
    const cmd = if (words.len > 0) words[0] else "";
    const n = words.len;
    const prev = if (n > 0) words[n - 1] else "";
    if (word.len > 0 and word[0] == '.') return paths(it, out, word);
    // A class command after its path, or configure and cget of a widget.
    const sub = if (n >= 2) words[1] else "";
    const is_path = cmd.len > 0 and cmd[0] == '.';
    const src = if (n >= 2 and !is_path and (try specs(it, cmd)) != null)
        cmd
    else if (n >= 2 and try exists(it, cmd) and (eql(u8, sub, "configure") or eql(u8, sub, "cget")))
        cmd
    else
        "";
    if (src.len > 0) {
        if (eql(u8, sub, "cget") or (n - 2) % 2 == 0) return opts(it, out, src, word);
        return values(it, out, src, prev, word);
    }
    const geo = eql(u8, cmd, "pack") or eql(u8, cmd, "grid") or eql(u8, cmd, "place");
    // The subcommands of the geometry managers and of wm: with one word
    // they give their usage line, so they get two here.
    if ((geo or eql(u8, cmd, "wm")) and n == 1) return mustBe(it, out, &.{ cmd, "ztk-no-such", "x" }, word, "subcommand");
    // The options and the values of pack, grid, and place configure.
    if (geo and n >= 3 and eql(u8, sub, "configure")) {
        const w = words[2];
        if (!try exists(it, w)) return;
        if ((n - 3) % 2 == 0) return mustBe(it, out, &.{ cmd, "configure", w, "-ztk-no-such", "1" }, word, "option");
        return mustBe(it, out, &.{ cmd, "configure", w, prev, "ztk-no-such" }, word, "value");
    }
    // The tags and the marks of a text widget.
    if (n >= 2 and (eql(u8, sub, "tag") or eql(u8, sub, "mark")) and try exists(it, cmd) and
        eql(u8, try it.str(try call(it, &.{ "winfo", "class", cmd })), "Text"))
    {
        if (n == 2) return mustBe(it, out, &.{ cmd, sub, "ztk-no-such" }, word, "subcommand");
        if (n == 3 and !eql(u8, words[2], "names")) {
            for (try it.list(try call(it, &.{ cmd, sub, "names" }))) |v| {
                const s = try it.str(v);
                if (try starts(it, s, word)) try item(it, out, s, "value", sub);
            }
        }
    }
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("ztk::priv::complete::options", cmdOptions);
    try it.register("ztk::priv::complete::provide", cmdProvide);
}
