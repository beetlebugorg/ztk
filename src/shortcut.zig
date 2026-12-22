//! The `ztk::shortcut` command: one table of the keyboard shortcuts of an
//! app, for its menus, its toolbar, and its bindings (ztk#2344).
//!
//!     ztk::shortcut add undo Primary+Z -command doUndo -label Undo
//!     ztk::shortcut bind .
//!     ztk::shortcut accelerator undo   ;# Ctrl+Z, or ⌘Z on macOS
//!
//! A key is modifiers and one key name, joined with `+`, such as
//! `Shift+Primary+Z`. `Primary` is Command on macOS and iOS and Control
//! elsewhere, so a script names its keys one time for each platform.
//! `parseKey` reads the text into a `Key`, and `resolve` turns it into
//! the modifiers of the platform: Control, Alt (Option on macOS), Shift,
//! and Command. A key with `Command` is a key of macOS only, and other
//! platforms skip it. Two actions with the same resolved key are an
//! error.
//!
//! `bind WINDOW` puts a binding of each resolved key on the tag of the
//! window, so a toplevel covers its children. The binding calls
//! `::ztk::priv::shortcut`, which runs the command of the action unless
//! the focus is in a text input and the key is one that the input uses:
//! a key with no Control, Alt, or Command (except F1 to F35), and the
//! editing keys Primary+A, C, V, X, Y, and Z. A letter has two
//! sequences: the key as it is, and the other case with Lock, which is
//! the key symbol that Tk gives with Caps Lock on. The table keeps the
//! windows, so a later `add` binds there too, and `remove` deletes the
//! bindings that still have the script of the table.
//!
//! `accelerator` gives the text of the menu: "Ctrl+Shift+Z" on Windows
//! and Linux, with the modifiers in the order Ctrl, Alt, Shift, and the
//! symbols of macOS, "⇧⌘Z", in its order ⌃⌥⇧⌘.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const keysym = @import("base/keysym.zig");
const bind = @import("bind.zig");
const Value = ztcl.Value;

/// The modifiers of a key as the script writes them.
pub const Mods = packed struct(u8) {
    primary: bool = false,
    control: bool = false,
    alt: bool = false,
    shift: bool = false,
    command: bool = false,
    _pad: u3 = 0,
};

/// A key of the table: its modifiers and its key symbol. A letter has
/// its lower case symbol.
pub const Key = struct { mods: Mods, sym: u32 };

/// A key with the modifiers of one platform.
pub const Resolved = struct {
    control: bool = false,
    alt: bool = false,
    shift: bool = false,
    command: bool = false,
    sym: u32,

    fn eql(a: Resolved, b: Resolved) bool {
        return a.control == b.control and a.alt == b.alt and a.shift == b.shift and a.command == b.command and a.sym == b.sym;
    }
};

pub const Action = struct {
    name: []u8,
    /// The keys as the script wrote them, as a Tcl list.
    text: []u8,
    keys: []Key,
    command: ?[]u8,
    /// A command that is a command value of ztcl (ztcl#2395), held: its
    /// text alone does not name the command (ztk#2247).
    held: ?Value = null,
    label: ?[]u8,

    fn free(a: *Action, gpa: std.mem.Allocator) void {
        gpa.free(a.name);
        gpa.free(a.text);
        gpa.free(a.keys);
        if (a.command) |c| gpa.free(c);
        if (a.label) |l| gpa.free(l);
    }
};

pub const State = struct {
    list: std.ArrayListUnmanaged(Action) = .empty,
    /// The windows of `bind`.
    windows: std.ArrayListUnmanaged([]u8) = .empty,

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        for (s.list.items) |*a| a.free(gpa);
        s.list.deinit(gpa);
        for (s.windows.items) |w| gpa.free(w);
        s.windows.deinit(gpa);
    }

    fn find(s: *State, name: []const u8) ?usize {
        for (s.list.items, 0..) |a, i| if (std.mem.eql(u8, a.name, name)) return i;
        return null;
    }
};

pub const ParseError = error{ BadModifier, BadKey };

/// The key of a text such as "Shift+Primary+Z". `bad` gets the part
/// that does not parse.
pub fn parseKey(text: []const u8, bad: *[]const u8) ParseError!Key {
    var mods: Mods = .{};
    var rest = text;
    while (std.mem.indexOfScalar(u8, rest, '+')) |plus| {
        // A last part of "+" is the plus key, and a "+" at the end of a
        // modifier names no key.
        if (plus == 0 and rest.len == 1) break;
        if (plus + 1 == rest.len) {
            bad.* = "";
            return error.BadKey;
        }
        const m = rest[0..plus];
        if (eq(m, "Primary")) {
            mods.primary = true;
        } else if (eq(m, "Control") or eq(m, "Ctrl")) {
            mods.control = true;
        } else if (eq(m, "Alt") or eq(m, "Option")) {
            mods.alt = true;
        } else if (eq(m, "Shift")) {
            mods.shift = true;
        } else if (eq(m, "Command") or eq(m, "Cmd")) {
            mods.command = true;
        } else {
            bad.* = m;
            return error.BadModifier;
        }
        rest = rest[plus + 1 ..];
    }
    bad.* = rest;
    if (rest.len == 0) return error.BadKey;
    var sym: u32 = undefined;
    if (rest.len == 1 and rest[0] > 0x20 and rest[0] < 0x7f) {
        sym = rest[0];
    } else {
        sym = keysym.fromName(rest) orelse return error.BadKey;
        if (sym == 0x20) sym = ' ';
    }
    if (sym >= 'A' and sym <= 'Z') sym += 'a' - 'A';
    return .{ .mods = mods, .sym = sym };
}

/// The key with the modifiers of the platform, or null for a key of
/// macOS on another platform.
pub fn resolve(k: Key, mac: bool) ?Resolved {
    if (k.mods.command and !mac) return null;
    return .{
        .control = k.mods.control or (k.mods.primary and !mac),
        .alt = k.mods.alt,
        .shift = k.mods.shift,
        .command = k.mods.command or (k.mods.primary and mac),
        .sym = k.sym,
    };
}

/// True on macOS and iOS. The look of the backend comes first: AppKit
/// gives macos, and `ztk --headless --look NAME` gives NAME, so a headless
/// app with the look of Linux has the keys of Linux on a Mac too. With no
/// look: iOS, or `tk windowingsystem` aqua (the default of a build
/// for macOS).
pub fn isMac(app: *App) bool {
    if (app.host_mac) return true;
    if (app.platform.nativeLook()) |look| return eq(look, "macos") or eq(look, "ios");
    if (builtin.os.tag == .ios) return true;
    return eq(@import("wm.zig").windowingOf(app), "aqua");
}

fn isLetter(sym: u32) bool {
    return sym >= 'a' and sym <= 'z';
}

/// Writes the name of the key symbol for a bind sequence.
fn writeSym(w: *std.Io.Writer, sym: u32) !void {
    const name = keysym.toName(sym) orelse return error.WriteFailed;
    // A digit alone is a button: `<Control-1>`. `Key-` makes it a key.
    if (name.len == 1 and name[0] >= '0' and name[0] <= '9') try w.writeAll("Key-");
    try w.writeAll(name);
}

/// Writes the bind sequences of a key, each with a space before it but
/// the first: one sequence, or two for a letter.
pub fn writeSequences(w: *std.Io.Writer, r: Resolved, mac: bool) !void {
    const letter = isLetter(r.sym);
    const n: usize = if (letter) 2 else 1;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (i > 0) try w.writeByte(' ');
        try w.writeByte('<');
        if (r.control) try w.writeAll("Control-");
        if (r.shift) try w.writeAll("Shift-");
        if (i == 1) try w.writeAll("Lock-");
        if (r.alt) try w.writeAll(if (mac) "Option-" else "Alt-");
        if (r.command) try w.writeAll("Command-");
        var sym = r.sym;
        // The case that Tk gives: upper with Shift or with Lock, lower
        // with both.
        if (letter and (r.shift != (i == 1))) sym -= 'a' - 'A';
        if (!r.control and !r.shift and !r.alt and !r.command and i == 0 and letter) try w.writeAll("Key-");
        try writeSym(w, sym);
        try w.writeByte('>');
    }
}

/// The name of a key on a menu of Windows and Linux.
fn pcName(sym: u32, buf: *[16]u8) []const u8 {
    const names = [_]struct { u32, []const u8 }{
        .{ 0xffff, "Del" },   .{ 0xff08, "Backspace" }, .{ 0xff0d, "Enter" }, .{ 0xff8d, "Enter" },
        .{ 0xff1b, "Esc" },   .{ ' ', "Space" },        .{ 0xff09, "Tab" },   .{ 0xff51, "Left" },
        .{ 0xff53, "Right" }, .{ 0xff52, "Up" },        .{ 0xff54, "Down" },  .{ 0xff55, "PgUp" },
        .{ 0xff56, "PgDn" },  .{ 0xff50, "Home" },      .{ 0xff57, "End" },   .{ 0xff63, "Ins" },
    };
    for (names) |n| if (n[0] == sym) return n[1];
    if (sym > 0x20 and sym < 0x7f) {
        buf[0] = std.ascii.toUpper(@intCast(sym));
        return buf[0..1];
    }
    return keysym.toName(sym) orelse "";
}

/// The symbol of a key on a menu of macOS.
fn macName(sym: u32, buf: *[16]u8) []const u8 {
    const names = [_]struct { u32, []const u8 }{
        .{ 0xffff, "⌦" },
        .{ 0xff08, "⌫" },
        .{ 0xff0d, "↩" },
        .{ 0xff8d, "⌤" },
        .{ 0xff1b, "⎋" },
        .{ ' ', "Space" },
        .{ 0xff09, "⇥" },
        .{ 0xff51, "←" },
        .{ 0xff53, "→" },
        .{ 0xff52, "↑" },
        .{ 0xff54, "↓" },
        .{ 0xff55, "⇞" },
        .{ 0xff56, "⇟" },
        .{ 0xff50, "↖" },
        .{ 0xff57, "↘" },
    };
    for (names) |n| if (n[0] == sym) return n[1];
    return pcName(sym, buf);
}

/// Writes the text of a menu accelerator of a key.
pub fn writeAccelerator(w: *std.Io.Writer, r: Resolved, mac: bool) !void {
    var buf: [16]u8 = undefined;
    if (mac) {
        if (r.control) try w.writeAll("⌃");
        if (r.alt) try w.writeAll("⌥");
        if (r.shift) try w.writeAll("⇧");
        if (r.command) try w.writeAll("⌘");
        try w.writeAll(macName(r.sym, &buf));
        return;
    }
    if (r.control) try w.writeAll("Ctrl+");
    if (r.alt) try w.writeAll("Alt+");
    if (r.shift) try w.writeAll("Shift+");
    try w.writeAll(pcName(r.sym, &buf));
}

/// True when a text input keeps the key: a key with no Control, Alt, or
/// Command that is not a function key, and the editing keys of Primary.
pub fn inputKeeps(r: Resolved, mac: bool) bool {
    if (!r.control and !r.alt and !r.command) return !(r.sym >= 0xffbe and r.sym <= 0xffe0);
    const primary = if (mac) r.command and !r.control else r.control and !r.command;
    if (!primary or r.alt) return false;
    return switch (r.sym) {
        'a', 'c', 'v', 'x', 'y' => !r.shift,
        'z' => true,
        else => false,
    };
}

const text_inputs = [_][]const u8{ "Entry", "TEntry", "Text", "Spinbox", "TSpinbox", "TCombobox" };

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The script of the bindings of a key of an action.
fn bindScript(a: std.mem.Allocator, action: []const u8, index: usize) ![]const u8 {
    var quoted: std.ArrayList(u8) = .empty;
    try ztcl.value.appendElement(a, &quoted, action, false);
    // `bind` substitutes `%`.
    const escaped = try std.mem.replaceOwned(u8, a, quoted.items, "%", "%%");
    return std.fmt.allocPrint(a, "if {{[::ztk::priv::shortcut {s} {d} %W]}} break", .{ escaped, index });
}

/// The sequences of each key of an action, with the index of each key.
fn forSequences(it: *ztcl.Interp, act: *const Action, mac: bool, ctx: anytype, comptime f: fn (@TypeOf(ctx), []const u8, usize) ztcl.Error!void) ztcl.Error!void {
    for (act.keys, 0..) |k, i| {
        const r = resolve(k, mac) orelse continue;
        var buf: [256]u8 = undefined;
        var w = std.Io.Writer.fixed(&buf);
        writeSequences(&w, r, mac) catch continue;
        var parts = std.mem.splitScalar(u8, w.buffered(), ' ');
        while (parts.next()) |seq| try f(ctx, try it.alloc().dupe(u8, seq), i);
    }
}

const BindCtx = struct { it: *ztcl.Interp, window: []const u8, action: []const u8, on: bool };

fn bindOne(c: BindCtx, seq: []const u8, index: usize) ztcl.Error!void {
    const it = c.it;
    const app = App.of(it);
    const script = try bindScript(it.alloc(), c.action, index);
    const p = bind.parsePattern(it, seq) catch return;
    if (!c.on) {
        // Only a binding that still has the script of the table.
        const now = app.bindings.get(c.window, p) orelse return;
        if (!eq(now, script)) return;
    }
    app.bindings.set(c.window, p, if (c.on) script else "") catch return error.OutOfMemory;
}

/// Binds (`on`) or unbinds the keys of an action on each window of `bind`.
fn bindAction(it: *ztcl.Interp, act: *const Action, on: bool) ztcl.Error!void {
    const app = App.of(it);
    const s = &app.shortcuts;
    const mac = isMac(app);
    var i: usize = 0;
    while (i < s.windows.items.len) {
        const win = s.windows.items[i];
        if (app.lookup(win) == null) {
            app.gpa.free(win);
            _ = s.windows.orderedRemove(i);
            continue;
        }
        try forSequences(it, act, mac, BindCtx{ .it = it, .window = win, .action = act.name, .on = on }, bindOne);
        i += 1;
    }
}

/// Runs a held command value at the global level and gives its result.
fn runHeld(it: *ztcl.Interp, v: Value) ztcl.Error!Value {
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.evalScript(try it.heldScript(v));
}

/// Runs a script at the global level and gives its result.
fn runGlobal(it: *ztcl.Interp, script: []const u8) ztcl.Error!Value {
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
    }
    return it.eval(script);
}

fn noAction(it: *ztcl.Interp, name: []const u8) ztcl.Error {
    return it.fail("action \"{s}\" doesn't exist", .{name});
}

fn row(it: *ztcl.Interp, act: *const Action) ztcl.Error!Value {
    const a = it.alloc();
    const items = try a.alloc(Value, 3);
    items[0] = .{ .str = try a.dupe(u8, act.name) };
    items[1] = .{ .str = try a.dupe(u8, act.text) };
    items[2] = .{ .str = try a.dupe(u8, act.label orelse act.name) };
    return ztcl.value.newList(a, items);
}

/// The accelerator of the first key of the action on this platform.
fn accelerator(it: *ztcl.Interp, act: *const Action, mac: bool) ztcl.Error![]const u8 {
    for (act.keys) |k| {
        const r = resolve(k, mac) orelse continue;
        var w: std.Io.Writer.Allocating = .init(it.alloc());
        writeAccelerator(&w.writer, r, mac) catch return error.OutOfMemory;
        return w.written();
    }
    return "";
}

const usage = "ztk::shortcut accelerator|add|bind|command|invoke|list|remove|sequence|tip ?arg ...?";

pub fn cmdShortcut(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs(usage);
    const sub = try it.str(argv[1]);
    const s = &app.shortcuts;
    const mac = isMac(app);
    const a = it.alloc();
    if (eq(sub, "add")) return add(it, argv);
    if (eq(sub, "command")) {
        if (argv.len < 3 or argv.len > 4) return it.wrongArgs("ztk::shortcut command action ?script?");
        const name = try it.str(argv[2]);
        const i = s.find(name) orelse return noAction(it, name);
        const act = &s.list.items[i];
        if (argv.len == 3) return act.held orelse .{ .str = try a.dupe(u8, act.command orelse "") };
        const script = try it.str(argv[3]);
        const copy: ?[]u8 = if (script.len == 0) null else try app.gpa.dupe(u8, script);
        const held: ?Value = if (it.holdsCommandValue(argv[3])) argv[3] else null;
        if (held) |v| try it.hold(v);
        if (act.held) |v| it.release(v);
        if (act.command) |c| app.gpa.free(c);
        act.command = copy;
        act.held = held;
        return Value.empty;
    }
    if (eq(sub, "remove")) {
        if (argv.len != 3) return it.wrongArgs("ztk::shortcut remove action");
        const name = try it.str(argv[2]);
        const i = s.find(name) orelse return noAction(it, name);
        try bindAction(it, &s.list.items[i], false);
        var act = s.list.orderedRemove(i);
        if (act.held) |v| it.release(v);
        act.free(app.gpa);
        return Value.empty;
    }
    if (eq(sub, "bind")) {
        if (argv.len != 3) return it.wrongArgs("ztk::shortcut bind window");
        const win = try it.str(argv[2]);
        if (app.lookup(win) == null) return @import("options.zig").badWindow(it, win);
        for (s.windows.items) |w| if (eq(w, win)) return Value.empty;
        const copy = try app.gpa.dupe(u8, win);
        s.windows.append(app.gpa, copy) catch {
            app.gpa.free(copy);
            return error.OutOfMemory;
        };
        for (s.list.items) |*act| try forSequences(it, act, mac, BindCtx{ .it = it, .window = copy, .action = act.name, .on = true }, bindOne);
        return Value.empty;
    }
    if (eq(sub, "list")) {
        if (argv.len > 3) return it.wrongArgs("ztk::shortcut list ?action?");
        if (argv.len == 3) {
            const name = try it.str(argv[2]);
            const i = s.find(name) orelse return noAction(it, name);
            return row(it, &s.list.items[i]);
        }
        const items = try a.alloc(Value, s.list.items.len);
        for (s.list.items, items) |*act, *slot| slot.* = try row(it, act);
        return ztcl.value.newList(a, items);
    }
    if (eq(sub, "accelerator") or eq(sub, "tip") or eq(sub, "sequence") or eq(sub, "invoke")) {
        if (argv.len != 3) {
            if (eq(sub, "accelerator")) return it.wrongArgs("ztk::shortcut accelerator action");
            if (eq(sub, "tip")) return it.wrongArgs("ztk::shortcut tip action");
            if (eq(sub, "sequence")) return it.wrongArgs("ztk::shortcut sequence action");
            return it.wrongArgs("ztk::shortcut invoke action");
        }
        const name = try it.str(argv[2]);
        const i = s.find(name) orelse return noAction(it, name);
        const act = &s.list.items[i];
        if (eq(sub, "accelerator")) return .{ .str = try accelerator(it, act, mac) };
        if (eq(sub, "tip")) {
            const label = act.label orelse act.name;
            const acc = try accelerator(it, act, mac);
            if (acc.len == 0) return .{ .str = try a.dupe(u8, label) };
            return .{ .str = try std.fmt.allocPrint(a, "{s} ({s})", .{ label, acc }) };
        }
        if (eq(sub, "sequence")) {
            var out: std.ArrayList(Value) = .empty;
            const Ctx = struct {
                it: *ztcl.Interp,
                out: *std.ArrayList(Value),
                fn add(c: @This(), seq: []const u8, _: usize) ztcl.Error!void {
                    try c.out.append(c.it.alloc(), .{ .str = seq });
                }
            };
            try forSequences(it, act, mac, Ctx{ .it = it, .out = &out }, Ctx.add);
            return ztcl.value.newList(a, out.items);
        }
        const cmd = act.command orelse return Value.empty;
        if (act.held) |v| return runHeld(it, v);
        return runGlobal(it, try a.dupe(u8, cmd));
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be accelerator, add, bind, command, invoke, list, remove, sequence, or tip", .{sub});
}

fn add(it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const app = App.of(it);
    const gpa = app.gpa;
    const s = &app.shortcuts;
    const mac = isMac(app);
    if (argv.len < 4 or argv.len % 2 != 0) return it.wrongArgs("ztk::shortcut add action keys ?-command script? ?-label text?");
    const name = try it.str(argv[2]);
    var command: ?[]const u8 = null;
    var held: ?Value = null;
    var label: ?[]const u8 = null;
    var o: usize = 4;
    while (o < argv.len) : (o += 2) {
        const opt = try it.str(argv[o]);
        if (eq(opt, "-command")) {
            command = try it.str(argv[o + 1]);
            held = if (it.holdsCommandValue(argv[o + 1])) argv[o + 1] else null;
        } else if (eq(opt, "-label")) {
            label = try it.str(argv[o + 1]);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -command or -label", .{opt});
    }
    const words = try it.list(argv[3]);
    var keys: std.ArrayList(Key) = .empty;
    for (words) |wv| {
        const text = try it.str(wv);
        var bad: []const u8 = "";
        const k = parseKey(text, &bad) catch |e| switch (e) {
            error.BadModifier => return it.fail("bad modifier \"{s}\" in \"{s}\": must be Primary, Control, Alt, Shift, or Command", .{ bad, text }),
            error.BadKey => return it.fail("bad key \"{s}\" in \"{s}\"", .{ bad, text }),
        };
        const r = resolve(k, mac);
        // The same key of another action.
        if (r) |rk| for (s.list.items) |*other| {
            if (eq(other.name, name)) continue;
            for (other.keys) |ok| {
                const ro = resolve(ok, mac) orelse continue;
                if (ro.eql(rk)) return it.fail("key \"{s}\" is already the shortcut of \"{s}\"", .{ text, other.name });
            }
        };
        try keys.append(it.alloc(), k);
    }
    var act: Action = .{ .name = try gpa.dupe(u8, name), .text = &.{}, .keys = &.{}, .command = null, .label = null };
    // The list has the action after its registration, also when a later
    // step fails.
    var listed = false;
    errdefer if (!listed) {
        if (act.held) |v| it.release(v);
        act.free(gpa);
    };
    if (held) |v| {
        try it.hold(v);
        act.held = v;
    }
    act.text = try gpa.dupe(u8, try it.str(argv[3]));
    act.keys = try gpa.dupe(Key, keys.items);
    if (command) |c| act.command = try gpa.dupe(u8, c);
    if (label) |l| act.label = try gpa.dupe(u8, l);
    if (s.find(name)) |i| {
        try bindAction(it, &s.list.items[i], false);
        if (s.list.items[i].held) |v| it.release(v);
        s.list.items[i].free(gpa);
        s.list.items[i] = act;
    } else {
        try s.list.append(gpa, act);
    }
    listed = true;
    try bindAction(it, &s.list.items[s.find(name).?], true);
    return Value.empty;
}

/// `::ztk::priv::shortcut ACTION INDEX WINDOW`: the script of a binding.
/// Runs the command of the action and gives 1, or gives 0 when the key
/// stays with the text input that has the focus.
pub fn cmdFire(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 4) return it.wrongArgs("::ztk::priv::shortcut action index window");
    const s = &app.shortcuts;
    const i = s.find(try it.str(argv[1])) orelse return .{ .int = 0 };
    const act = &s.list.items[i];
    const index = try it.int(argv[2]);
    if (index < 0 or index >= act.keys.len) return .{ .int = 0 };
    const mac = isMac(app);
    const r = resolve(act.keys[@intCast(index)], mac) orelse return .{ .int = 0 };
    if (app.lookup(try it.str(argv[3]))) |w| {
        for (text_inputs) |c| if (eq(w.tk_class, c) and inputKeeps(r, mac)) return .{ .int = 0 };
    }
    const cmd = act.command orelse return .{ .int = 1 };
    if (act.held) |v| {
        _ = try runHeld(it, v);
        return .{ .int = 1 };
    }
    _ = try runGlobal(it, try it.alloc().dupe(u8, cmd));
    return .{ .int = 1 };
}

const t = std.testing;

fn seqs(text: []const u8, mac: bool) ![]const u8 {
    const S = struct {
        var buf: [256]u8 = undefined;
    };
    var bad: []const u8 = "";
    const r = resolve(try parseKey(text, &bad), mac).?;
    var w = std.Io.Writer.fixed(&S.buf);
    try writeSequences(&w, r, mac);
    return w.buffered();
}

fn accel(text: []const u8, mac: bool) ![]const u8 {
    const S = struct {
        var buf: [64]u8 = undefined;
    };
    var bad: []const u8 = "";
    const r = resolve(try parseKey(text, &bad), mac).?;
    var w = std.Io.Writer.fixed(&S.buf);
    try writeAccelerator(&w, r, mac);
    return w.buffered();
}

test "shortcut: keys, sequences, and accelerators" {
    try t.expectEqualStrings("<Control-z> <Control-Lock-Z>", try seqs("Primary+Z", false));
    try t.expectEqualStrings("<Command-z> <Lock-Command-Z>", try seqs("Primary+Z", true));
    try t.expectEqualStrings("<Control-Shift-Z> <Control-Shift-Lock-z>", try seqs("Shift+Primary+Z", false));
    try t.expectEqualStrings("<Alt-F4>", try seqs("Alt+F4", false));
    try t.expectEqualStrings("<Delete>", try seqs("Delete", false));
    try t.expectEqualStrings("<Key-v> <Lock-V>", try seqs("V", false));
    try t.expectEqualStrings("<Control-Key-1>", try seqs("Primary+1", false));
    try t.expectEqualStrings("<Control-plus>", try seqs("Primary++", false));
    try t.expectEqualStrings("Ctrl+Shift+Z", try accel("Shift+Primary+Z", false));
    try t.expectEqualStrings("⇧⌘Z", try accel("Shift+Primary+Z", true));
    try t.expectEqualStrings("⌃⌥⌫", try accel("Control+Alt+BackSpace", true));
    try t.expectEqualStrings("Alt+F4", try accel("Alt+F4", false));
    try t.expectEqualStrings("Del", try accel("Delete", false));
    try t.expectEqualStrings("Ctrl+=", try accel("Primary+equal", false));
    var bad: []const u8 = "";
    try t.expectError(error.BadModifier, parseKey("Hyper+Z", &bad));
    try t.expectEqualStrings("Hyper", bad);
    try t.expectError(error.BadKey, parseKey("Primary+nokey", &bad));
    try t.expectError(error.BadKey, parseKey("Primary+", &bad));
    try t.expect(resolve(try parseKey("Command+Q", &bad), false) == null);
}

test "shortcut: the keys that a text input keeps" {
    var bad: []const u8 = "";
    const cases = [_]struct { []const u8, bool }{
        .{ "Primary+Z", true },  .{ "Shift+Primary+Z", true },  .{ "Primary+C", true },
        .{ "Primary+S", false }, .{ "Shift+Primary+C", false }, .{ "Delete", true },
        .{ "V", true },          .{ "F1", false },              .{ "Alt+F4", false },
    };
    for (cases) |c| try t.expectEqual(c[1], inputKeeps(resolve(try parseKey(c[0], &bad), false).?, false));
}
