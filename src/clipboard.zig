//! The `clipboard` command: `append`, `clear`, and `get`, with the options
//! and the messages of `wish` 8.6.16. The App keeps the data of each type
//! in a `Store`. After each change the text of the type `STRING` goes to
//! the clipboard of the system through the backend, and `clipboard get`
//! reads the text of the system when another program put it there last.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const Widget = @import("widget.zig").Widget;
const App = @import("app.zig").App;
const Value = ztcl.Value;

pub const Store = struct {
    /// One entry for each type, in the order of the first append.
    items: std.ArrayListUnmanaged(Item) = .empty,
    /// True after `clear` or `append`. An append to a clipboard that the
    /// App does not own clears it first, as in Tk.
    owned: bool = false,
    /// False after a window took the selection CLIPBOARD or a script
    /// cleared it: the data stays, but `clipboard get` has none until
    /// the next `append` or `clear`.
    active: bool = true,

    pub const Item = struct { type: []u8, format: []u8, data: std.ArrayListUnmanaged(u8) = .empty };

    pub fn deinit(s: *Store, gpa: std.mem.Allocator) void {
        s.clear(gpa);
        s.items.deinit(gpa);
    }

    pub fn clear(s: *Store, gpa: std.mem.Allocator) void {
        s.drop(gpa);
        s.owned = true;
        s.active = true;
    }

    /// Frees the data of each type.
    fn drop(s: *Store, gpa: std.mem.Allocator) void {
        for (s.items.items) |*i| {
            gpa.free(i.type);
            gpa.free(i.format);
            i.data.deinit(gpa);
        }
        s.items.clearRetainingCapacity();
    }

    /// Another owner took the selection CLIPBOARD, or a script cleared
    /// it. The data stays for the next `append`, as in Tk.
    pub fn lose(s: *Store) void {
        s.active = false;
    }

    pub const Error = error{ OutOfMemory, FormatMismatch };

    /// Appends data of a type. A type keeps the format of its first
    /// append: another format gives error.FormatMismatch.
    pub fn append(s: *Store, gpa: std.mem.Allocator, typ: []const u8, data: []const u8) Error!void {
        return s.appendFormat(gpa, typ, "STRING", data);
    }

    pub fn appendFormat(s: *Store, gpa: std.mem.Allocator, typ: []const u8, format: []const u8, data: []const u8) Error!void {
        if (!s.owned) s.clear(gpa);
        s.active = true;
        for (s.items.items) |*i| if (std.mem.eql(u8, i.type, typ)) {
            if (!std.mem.eql(u8, i.format, format)) return error.FormatMismatch;
            return i.data.appendSlice(gpa, data);
        };
        const t = try gpa.dupe(u8, typ);
        errdefer gpa.free(t);
        const f = try gpa.dupe(u8, format);
        errdefer gpa.free(f);
        var item: Item = .{ .type = t, .format = f };
        try item.data.appendSlice(gpa, data);
        errdefer item.data.deinit(gpa);
        try s.items.append(gpa, item);
    }

    pub fn get(s: *const Store, typ: []const u8) ?[]const u8 {
        if (!s.active) return null;
        for (s.items.items) |i| if (std.mem.eql(u8, i.type, typ)) return i.data.items;
        return null;
    }

    pub fn formatOf(s: *const Store, typ: []const u8) ?[]const u8 {
        for (s.items.items) |i| if (std.mem.eql(u8, i.type, typ)) return i.format;
        return null;
    }
};

/// Gives the text of the type `STRING` to the clipboard of the system, after
/// a change of the store.
pub fn publish(app: *App) void {
    // A sandboxed app has its own clipboard: the text stays in the store.
    if (app.sandboxed) return;
    app.platform.clipboardSet("STRING", app.clipboard.get("STRING") orelse "");
}

/// Puts text on the clipboard, as `clipboard clear` and `clipboard append` do.
pub fn setText(app: *App, text: []const u8) !void {
    app.clipboard.clear(app.gpa);
    try app.clipboard.append(app.gpa, "STRING", text);
    publish(app);
}

/// The targets that the clipboard of Tk gives for each type: the list of
/// types, the name of the app, the window of the clipboard, and the time.
const fixed_targets = [_][]const u8{ "MULTIPLE", "TARGETS", "TIMESTAMP", "TK_APPLICATION", "TK_WINDOW" };

/// The data of a target of the clipboard that Tk gives for each type, or
/// null for another target. Only a clipboard that the app owns has them.
fn special(app: *App, a: std.mem.Allocator, typ: []const u8) !?[]const u8 {
    if (!app.clipboard.owned) return null;
    if (eq(typ, "TARGETS")) {
        var out: std.ArrayListUnmanaged(u8) = .empty;
        for (fixed_targets, 0..) |t, k| {
            if (k > 0) try out.append(a, ' ');
            try out.appendSlice(a, t);
        }
        if (app.clipboard.active) for (app.clipboard.items.items) |i| {
            const fixed = for (fixed_targets) |f| {
                if (eq(f, i.type)) break true;
            } else false;
            if (!fixed) {
                try out.append(a, ' ');
                try out.appendSlice(a, i.type);
            }
        };
        return out.items;
    }
    if (eq(typ, "TK_APPLICATION")) {
        const v = app.it.eval("set ::ztk::priv::tkstate(appname)") catch return try a.dupe(u8, app.app_name);
        return try a.dupe(u8, app.it.str(v) catch app.app_name);
    }
    if (eq(typ, "TK_WINDOW")) return try a.dupe(u8, ".");
    return null;
}

/// The data of a type, in memory of `a`: the text of the clipboard of the
/// system when another program put it there last, and else the store.
pub fn read(app: *App, a: std.mem.Allocator, typ: []const u8) !?[]const u8 {
    if (app.clipboard.get(typ) == null) if (try special(app, a, typ)) |d| return d;
    if (!app.sandboxed and (eq(typ, "STRING") or eq(typ, "UTF8_STRING"))) {
        if (app.platform.clipboardGet(app.gpa, "STRING")) |sys| {
            defer app.gpa.free(sys);
            return try a.dupe(u8, sys);
        }
    }
    const data = app.clipboard.get(typ) orelse return null;
    return try a.dupe(u8, data);
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The index of an option name or its unique prefix in `names`, or the message of `wish`.
fn option(it: *ztcl.Interp, text: []const u8, names: []const []const u8, list: []const u8) ztcl.Error!usize {
    var found: ?usize = null;
    for (names, 0..) |n, i| {
        if (eq(n, text)) return i;
        if (text.len > 0 and std.mem.startsWith(u8, n, text)) {
            if (found != null) return it.fail("ambiguous option \"{s}\": must be {s}", .{ text, list });
            found = i;
        }
    }
    return found orelse options.failCode(it, "TCL LOOKUP INDEX option", text, "bad option \"{s}\": must be {s}", .{ text, list });
}

fn checkWindow(app: *App, it: *ztcl.Interp, path: []const u8) ztcl.Error!void {
    if (app.lookup(path) == null) return @import("options.zig").badWindow(it, path);
}

/// `::ztk::priv::sel::serial window`: the serial of the widget, which
/// differs for each widget that a script makes, or -1 when the window
/// does not exist. The `selection` command of src/library/tk.tcl keeps
/// it with an owner and a handler: a widget of the same path made after
/// the destroy of the first gets neither, as in Tk.
/// `::ztk::priv::sel::clipboardLost`: a window took the selection
/// CLIPBOARD, or a script cleared it, so the clipboard loses its data
/// (src/library/tk.tcl).
pub fn cmdLost(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 1) return it.wrongArgs("::ztk::priv::sel::clipboardLost");
    const app = App.of(it);
    app.clipboard.lose();
    publish(app);
    return Value.empty;
}

pub fn cmdSerial(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::sel::serial window");
    const w = App.of(it).find(try it.str(argv[1])) orelse return .{ .int = -1 };
    return .{ .int = @intCast(w.serial) };
}

/// Takes the selection CLIPBOARD from the window that owns it with
/// `selection own` (src/library/tk.tcl), as `clipboard clear` and
/// `clipboard append` of Tk do: the owner loses it, and its command of
/// the loss runs at the global level.
fn takeClipboard(app: *App) void {
    const it = app.it;
    if ((it.getVarOpt("::ztk::priv::sel::owner(CLIPBOARD)") catch null) == null) return;
    const lost = it.getVarOpt("::ztk::priv::sel::lost(CLIPBOARD)") catch null;
    const cmd = if (lost) |v| app.gpa.dupe(u8, it.str(v) catch "") catch return else "";
    defer app.gpa.free(cmd);
    _ = it.unsetVar("::ztk::priv::sel::owner(CLIPBOARD)") catch {};
    _ = it.unsetVar("::ztk::priv::sel::oserial(CLIPBOARD)") catch {};
    _ = it.unsetVar("::ztk::priv::sel::lost(CLIPBOARD)") catch {};
    if (cmd.len > 0) app.callback(cmd);
}

/// True when the widget owns PRIMARY: the owner of the `selection`
/// command of src/library/tk.tcl has its path and its serial.
pub fn ownsPrimary(w: *const @import("widget.zig").Widget) bool {
    const it = w.app.it;
    const v = (it.getVarOpt("::ztk::priv::sel::owner(PRIMARY)") catch null) orelse return false;
    if (!std.mem.eql(u8, it.str(v) catch "", w.path)) return false;
    const sv = (it.getVarOpt("::ztk::priv::sel::oserial(PRIMARY)") catch null) orelse return false;
    const n = it.int(sv) catch return false;
    return n == @as(i64, @intCast(w.serial));
}

pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("clipboard option ?arg ...?");
    const sub = try it.str(argv[1]);
    const subs = [_][]const u8{ "append", "clear", "get" };
    const which = option(it, sub, &subs, "append, clear, or get") catch return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be append, clear, or get", .{sub});
    switch (which) {
        0 => {
            var typ: []const u8 = "STRING";
            var format: []const u8 = "STRING";
            var i: usize = 2;
            while (i + 1 < argv.len) : (i += 1) {
                const s = try it.str(argv[i]);
                if (s.len == 0 or s[0] != '-') break;
                if (eq(s, "--")) {
                    i += 1;
                    break;
                }
                const o = try option(it, s, &.{ "-displayof", "-format", "-type" }, "-displayof, -format, or -type");
                i += 1;
                if (i >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{s});
                const v = try it.str(argv[i]);
                switch (o) {
                    0 => try checkWindow(app, it, v),
                    1 => format = v,
                    else => typ = v,
                }
            }
            if (argv.len - i != 1) return it.wrongArgs("clipboard append ?-option value ...? data");
            try appendTyped(app, typ, format, try it.str(argv[i]));
            return Value.empty;
        },
        1 => {
            if (argv.len != 2 and argv.len != 4) return it.wrongArgs("clipboard clear ?-displayof window?");
            if (argv.len == 4) {
                _ = try option(it, try it.str(argv[2]), &.{"-displayof"}, "-displayof");
                try checkWindow(app, it, try it.str(argv[3]));
            }
            clearAll(app);
            return Value.empty;
        },
        else => {
            var typ: []const u8 = "STRING";
            var i: usize = 2;
            while (i < argv.len) : (i += 1) {
                const s = try it.str(argv[i]);
                // A last word with no dash is the type, as in Tk.
                if (i + 1 == argv.len and (s.len == 0 or s[0] != '-')) {
                    typ = s;
                    break;
                }
                const o = try option(it, s, &.{ "-displayof", "-type" }, "-displayof or -type");
                i += 1;
                if (i >= argv.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{s});
                const v = try it.str(argv[i]);
                if (o == 0) try checkWindow(app, it, v) else typ = v;
            }
            return .{ .str = try getTyped(app, typ) };
        },
    }
}

fn appendTyped(app: *App, typ: []const u8, format: []const u8, data: []const u8) ztcl.Error!void {
    const it = app.it;
    takeClipboard(app);
    if (app.clipboard.owned) if (app.clipboard.formatOf(typ)) |f| if (!eq(f, format))
        return it.fail("format \"{s}\" does not match current format \"{s}\" for {s}", .{ format, f, typ });
    app.clipboard.appendFormat(app.gpa, typ, format, data) catch return error.OutOfMemory;
    claimShared(app);
    publish(app);
}

fn clearAll(app: *App) void {
    takeClipboard(app);
    app.clipboard.clear(app.gpa);
    claimShared(app);
    publish(app);
}

fn getTyped(app: *App, typ: []const u8) ztcl.Error![]const u8 {
    const it = app.it;
    return (read(app, it.alloc(), typ) catch return error.OutOfMemory) orelse
        (try readShared(app, it, typ)) orelse
        it.fail("CLIPBOARD selection doesn't exist or form \"{s}\" not defined", .{typ});
}

/// `clipboard clear -displayof W`: the core of the native API.
pub fn clear(w: *Widget) ztcl.Error!void {
    clearAll(w.app);
}

/// `clipboard append -displayof W -- TEXT`.
pub fn append(w: *Widget, text: []const u8) ztcl.Error!void {
    return appendTyped(w.app, "STRING", "STRING", text);
}

/// `clipboard get -displayof W`: the text, in the arena of the interp.
pub fn get(w: *Widget) ztcl.Error![]const u8 {
    return getTyped(w.app, "STRING");
}

// ---- A shared display (platform.Shared) ----

const platform = @import("platform/platform.zig");

/// `ztk::priv::display SUB ...`: the parts of `selection`, `send`, `tk
/// appname`, and `winfo interps` that ask the other apps of a shared
/// display (src/library/tk.tcl). `on` gives 0 with no shared display.
pub fn cmdDisplay(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 2) return it.wrongArgs("ztk::priv::display sub ?arg ...?");
    const app = App.of(it);
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "on")) return .{ .int = @intFromBool(app.shared_display != null) };
    // `tk inactive`: the milliseconds since the last input event of the
    // user, and `reset` starts them again, as wish does on a display with
    // the screen saver extension.
    if (std.mem.eql(u8, sub, "inactive")) {
        // A safe interpreter does not see the input of the user: -1, as
        // wish gives (tk.test tk-7.1).
        if (it.is_safe and argv.len == 2) return .{ .int = -1 };
        const now = app.platform.nowUs();
        // With no input yet, the time counts from the first ask.
        if (app.input_at_us == 0) app.input_at_us = now;
        if (argv.len == 3) {
            app.input_at_us = now;
            return Value.empty;
        }
        return .{ .int = @divTrunc(@max(now - app.input_at_us, 0), 1000) };
    }
    const sh = app.shared_display orelse return it.fail("no shared display", .{});
    const a = it.alloc();
    var args: [3][]const u8 = undefined;
    for (argv[2..@min(argv.len, 5)], 0..) |v, i| args[i] = try it.str(v);
    const n = argv.len - 2;
    if (std.mem.eql(u8, sub, "register") and n == 1) {
        const name = sh.vt.register(sh.ctx, args[0]) catch |e| return it.fail("{s}", .{@errorName(e)});
        return .{ .str = try a.dupe(u8, name) };
    } else if (std.mem.eql(u8, sub, "unregister") and n == 0) {
        sh.vt.unregister(sh.ctx) catch |e| return it.fail("{s}", .{@errorName(e)});
        return Value.empty;
    } else if (std.mem.eql(u8, sub, "names") and n == 0) {
        const names = sh.vt.names(sh.ctx, a) catch |e| return it.fail("{s}", .{@errorName(e)});
        const vs = try a.alloc(Value, names.len);
        for (names, vs) |s, *v| v.* = .{ .str = s };
        return ztcl.value.newList(a, vs);
    } else if ((std.mem.eql(u8, sub, "own") or std.mem.eql(u8, sub, "clear")) and n == 1) {
        const f = if (sub[0] == 'o') sh.vt.own else sh.vt.clear;
        f(sh.ctx, args[0]) catch |e| return it.fail("{s}", .{@errorName(e)});
        return Value.empty;
    } else if (std.mem.eql(u8, sub, "get") and n == 2) {
        // An owner that does not answer in time gives the message of Tk.
        const r = (sh.vt.get(sh.ctx, a, args[0], args[1]) catch |e| {
            if (e != error.NoAnswer) return Value.empty;
            return resultList(a, .{ .ok = false, .data = "selection owner didn't respond", .info = "", .code = "TK SELECTION TIMEOUT" });
        }) orelse return Value.empty;
        return resultList(a, r);
    } else if (std.mem.eql(u8, sub, "send") and n == 3) {
        const wait = !std.mem.eql(u8, args[2], "0");
        const r = (sh.vt.send(sh.ctx, a, args[0], args[1], wait) catch |e| {
            if (e == error.Died) return it.fail("target application died", .{});
            return it.fail("{s}", .{@errorName(e)});
        }) orelse return Value.empty;
        return resultList(a, r);
    }
    return it.fail("bad call of ztk::priv::display {s}", .{sub});
}

/// The clipboard of an app is the selection CLIPBOARD of the shared
/// display, as the clipboard window of Tk owns it: `clipboard append` and
/// `clipboard clear` take it, and another app that takes it clears the
/// data of this one (`::ztk::priv::display::Lost`).
fn claimShared(app: *App) void {
    const sh = app.shared_display orelse return;
    sh.vt.own(sh.ctx, "CLIPBOARD") catch {};
}

/// The data of a type of the clipboard for another app. A format that is
/// no text gives its words as hex numbers, as the selection of Tk gives
/// them (`::ztk::priv::sel::Hex`).
fn clipboardAnswer(app: *App, a: std.mem.Allocator, typ: []const u8) platform.SharedResult {
    const none: platform.SharedResult = .{ .ok = false, .data = std.fmt.allocPrint(a, "CLIPBOARD selection doesn't exist or form \"{s}\" not defined", .{typ}) catch "", .code = "TK SELECTION NONE" };
    if (!app.clipboard.owned or !app.clipboard.active) return none;
    const data = (read(app, a, typ) catch return none) orelse return none;
    const format = app.clipboard.formatOf(typ) orelse return .{ .ok = true, .data = data };
    const texts = [_][]const u8{ "STRING", "UTF8_STRING", "TEXT", "COMPOUND_TEXT", "ATOM" };
    for (texts) |t| if (eq(format, t)) return .{ .ok = true, .data = data };
    var out: std.ArrayListUnmanaged(u8) = .empty;
    var words = std.mem.tokenizeAny(u8, data, " \t\n\r");
    var n: usize = 0;
    while (words.next()) |w| : (n += 1) {
        const x = std.fmt.parseInt(i64, w, 0) catch 0;
        out.print(a, "0x{x} ", .{@as(u32, @truncate(@as(u64, @bitCast(x))))}) catch return none;
    }
    if (n == 0) return .{ .ok = true, .data = " " };
    return .{ .ok = true, .data = out.items };
}

/// The data of a type of the clipboard of another app of the shared
/// display, or null.
fn readShared(app: *App, it: *ztcl.Interp, typ: []const u8) ztcl.Error!?[]const u8 {
    if (app.clipboard.owned and app.clipboard.active) return null;
    // A sandboxed app reads no other app.
    if (app.sandboxed) return null;
    const sh = app.shared_display orelse return null;
    const r = (sh.vt.get(sh.ctx, it.alloc(), "CLIPBOARD", typ) catch return null) orelse return null;
    if (!r.ok) return null;
    return r.data;
}

/// {0 VALUE} or {1 MESSAGE INFO CODE}.
fn resultList(a: std.mem.Allocator, r: platform.SharedResult) !Value {
    if (r.ok) return ztcl.value.newList(a, &.{ .{ .int = 0 }, .{ .str = r.data } });
    return ztcl.value.newList(a, &.{ .{ .int = 1 }, .{ .str = r.data }, .{ .str = r.info }, .{ .str = r.code } });
}

/// The callbacks of the app for the requests of the other apps. Each runs
/// a proc of `::ztk::priv::display` that gives {0 VALUE} or {1 MESSAGE
/// INFO CODE}.
pub fn sharedHost(app: *App) platform.SharedHost {
    return .{ .ctx = app, .get = hostGet, .lost = hostLost, .send = hostSend, .unfocus = hostUnfocus, .embed = hostEmbed };
}

fn hostEmbed(ctx: *anyopaque, a: std.mem.Allocator, fields: []const []const u8) []const u8 {
    return @import("xembed.zig").message(@ptrCast(@alignCast(ctx)), a, fields);
}

fn hostCall(app: *App, a: std.mem.Allocator, words: []const Value) platform.SharedResult {
    const it = app.it;
    const fail: platform.SharedResult = .{ .ok = false, .data = "the app gave no answer" };
    const call = ztcl.value.newList(it.alloc(), words) catch return fail;
    const v = it.eval(it.str(call) catch return fail) catch return fail;
    const l = it.list(v) catch return fail;
    if (l.len < 2) return fail;
    const dup = struct {
        fn f(it2: *ztcl.Interp, a2: std.mem.Allocator, x: Value) []const u8 {
            return a2.dupe(u8, it2.str(x) catch "") catch "";
        }
    }.f;
    const ok = std.mem.eql(u8, it.str(l[0]) catch "1", "0");
    if (ok) return .{ .ok = true, .data = dup(it, a, l[1]) };
    return .{
        .ok = false,
        .data = dup(it, a, l[1]),
        .info = if (l.len > 2) dup(it, a, l[2]) else "",
        .code = if (l.len > 3) dup(it, a, l[3]) else "",
    };
}

fn hostGet(ctx: *anyopaque, a: std.mem.Allocator, sel: []const u8, typ: []const u8) platform.SharedResult {
    const app: *App = @ptrCast(@alignCast(ctx));
    if (app.sandboxed) return .{ .ok = false, .data = "the app is sandboxed" };
    if (eq(sel, "CLIPBOARD") and (app.it.getVarOpt("::ztk::priv::sel::owner(CLIPBOARD)") catch null) == null) {
        return clipboardAnswer(app, a, typ);
    }
    return hostCall(app, a, &.{ .{ .str = "::ztk::priv::display::Get" }, .{ .str = sel }, .{ .str = typ } });
}

fn hostLost(ctx: *anyopaque, sel: []const u8) void {
    const app: *App = @ptrCast(@alignCast(ctx));
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    _ = hostCall(app, arena.allocator(), &.{ .{ .str = "::ztk::priv::display::Lost" }, .{ .str = sel } });
}

fn hostUnfocus(ctx: *anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx));
    const focus = @import("focus.zig");
    const top = if (app.focus.current) |c| (if (c.alive()) c.toplevel() else app.root) else app.root;
    if (top) |t| focus.windowFocus(app, t, false);
}

fn hostSend(ctx: *anyopaque, a: std.mem.Allocator, script: []const u8) platform.SharedResult {
    const app: *App = @ptrCast(@alignCast(ctx));
    // `send` from another app runs no script in a sandboxed app.
    if (app.sandboxed) return .{ .ok = false, .data = "the app is sandboxed" };
    return hostCall(app, a, &.{ .{ .str = "::ztk::priv::display::Send" }, .{ .str = script } });
}
