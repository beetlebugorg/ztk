//! The Tcl commands of a page as calls of JavaScript (ztk#1138), for
//! `app.call` and `app.tcl` of `web/ztk.js`. The page gives one command
//! as items in bytes, and no script text exists: the items become the
//! words of the command, so a word with spaces, braces, `[`, `$`, or a
//! line feed is one argument.
//!
//! An item has a kind and a number, each a u32 in little-endian order.
//! Kind 0 is text, and the number of bytes comes before the bytes. Kind
//! 1 is a JavaScript function, and the number is its id. Kind 2 is a
//! list, and the number of its items comes before the items.
//!
//! A function becomes a command with a new name, `::ztk::js::ID`, and
//! the item is a command value of ztcl with that name. An option or a
//! binding holds a command value and the words after it as values, so a
//! `%` field goes into one word, and no text is parsed again. A call of
//! the command gives its arguments to the page as records (a u32 count of
//! bytes, and the bytes), and the page gives one item back with
//! `setReply`.
//!
//! The owner of a function is the widget that the words before the
//! function name, such as `.b` in `button .b -command`. With no such
//! widget, the owner is the app. A function has one command for all its
//! owners. The delete of the last owner deletes the command, and each
//! delete of the command tells the page to drop the function. A command
//! that fails adds no owner.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;

const Value = ztcl.Value;
const Calls = @This();

/// The functions of the page.
pub const Host = struct {
    /// Calls the function `id` with the records of its arguments. The
    /// page gives the result, or the message of an error, with
    /// `setReply` before the end. Gives 0, or 1 for an error.
    call: *const fn (id: u32, args: []const u8) i32,
    /// The command of the function `id` is deleted.
    drop: *const fn (id: u32) void,
};

/// The deepest list in a list of the page.
const max_depth = 100;

/// The commands that wait for an event or for the answer of a dialog.
const waits = std.StaticStringMap(void).initComptime(.{
    .{"tkwait"},         .{"vwait"},              .{"tk_messageBox"},
    .{"tk_dialog"},      .{"tk_chooseColor"},     .{"tk_getOpenFile"},
    .{"tk_getSaveFile"}, .{"tk_chooseDirectory"},
});

gpa: std.mem.Allocator,
app: *App,
host: Host,
funcs: std.AutoHashMapUnmanaged(u32, Func) = .empty,
/// The ids of the functions of each widget. An id can stay here after a
/// script deleted its command: the page gives an id one time only.
owned: std.AutoHashMapUnmanaged(*Widget, std.AutoHashMapUnmanaged(u32, void)) = .empty,
reply: std.ArrayList(u8) = .empty,

const Func = struct {
    /// The command value, which the interpreter holds.
    value: Value,
    /// The count of the widgets that own the function.
    widgets: u32 = 0,
    /// The app owns the function: a call with no widget got it.
    app: bool = false,
    /// The count of the calls that run now and have the function.
    calls: u32 = 0,
};

/// The registry of the running module, for the hook of `App`.
var current: ?*Calls = null;

pub fn init(c: *Calls, gpa: std.mem.Allocator, app: *App, host: Host) void {
    c.* = .{ .gpa = gpa, .app = app, .host = host };
    current = c;
    app.widget_gone = widgetGone;
}

/// Call it after the end of the App.
pub fn deinit(c: *Calls) void {
    var lists = c.owned.valueIterator();
    while (lists.next()) |l| l.deinit(c.gpa);
    c.funcs.deinit(c.gpa);
    c.owned.deinit(c.gpa);
    c.reply.deinit(c.gpa);
    current = null;
}

/// Keeps the item that a function of the page gives. Returns false when
/// the memory ends.
pub fn setReply(c: *Calls, item: []const u8) bool {
    c.reply.clearRetainingCapacity();
    c.reply.appendSlice(c.gpa, item) catch return false;
    return true;
}

/// True when the function `id` has a command.
pub fn has(c: *const Calls, id: u32) bool {
    return c.funcs.contains(id);
}

/// True when the command of `items` can wait, so the page runs it in a
/// call that can suspend.
pub fn canWait(items: []const u8) bool {
    var r: Reader = .{ .bytes = items };
    if ((r.int() catch return false) != 0) return false;
    const name = r.take(r.int() catch return false) catch return false;
    return waits.has(std.mem.trimStart(u8, name, ":"));
}

/// Runs the command of `items` at the global level.
pub fn run(c: *Calls, items: []const u8) ztcl.Error!Value {
    const it = c.app.it;
    var ids: std.ArrayList(u32) = .empty;
    defer ids.deinit(c.gpa);
    defer for (ids.items) |id| if (c.funcs.getPtr(id)) |f| {
        f.calls -= 1;
        c.dropUnowned(id);
    };
    var words: std.ArrayList(Value) = .empty;
    var r: Reader = .{ .bytes = items };
    // The count of words before the first function.
    var before: usize = 0;
    while (r.at < items.len) {
        try words.append(it.alloc(), try c.value(&r, &ids, 0));
        if (ids.items.len == 0) before = words.items.len;
    }
    if (words.items.len == 0) return it.fail("call: no command name", .{});
    try joinAfter(it, &words);

    const frame = it.frame;
    const ns = it.ns;
    it.frame = &it.global;
    it.setNs("");
    defer {
        it.frame = frame;
        it.setNs(ns);
    }
    if (it.compute_limit > 0) it.limit_failed = false;
    // The command can change its words, so the paths are read first.
    var paths: std.ArrayList([]const u8) = .empty;
    defer {
        for (paths.items) |p| c.gpa.free(p);
        paths.deinit(c.gpa);
    }
    if (ids.items.len > 0) for (words.items[0..before]) |w| {
        const text = try it.str(w);
        if (text.len == 0 or text[0] != '.') continue;
        const path = try c.gpa.dupe(u8, text);
        errdefer c.gpa.free(path);
        try paths.append(c.gpa, path);
    };
    const result = try it.evalTopWords(words.items);
    const owner: ?*Widget = for (paths.items) |p| {
        if (c.app.find(p)) |w| break w;
    } else null;
    for (ids.items) |id| try c.own(id, owner);
    return result;
}

/// `after MS f ARG ...` joins its words to the text of a script, so the
/// words after a function become the words of its list.
fn joinAfter(it: *ztcl.Interp, words: *std.ArrayList(Value)) ztcl.Error!void {
    const w = words.items;
    if (w.len < 4 or !it.holdsCommandValue(w[2])) return;
    if (!std.mem.eql(u8, std.mem.trimStart(u8, try it.str(w[0]), ":"), "after")) return;
    const a = it.alloc();
    var out: std.ArrayList(Value) = .empty;
    if (w[2] == .list) try out.appendSlice(a, w[2].list.items()) else try out.append(a, w[2]);
    try out.appendSlice(a, w[3..]);
    w[2] = try ztcl.value.newList(a, out.items);
    words.items.len = 3;
}

/// Adds the owner `w`, or the app, to the function `id`.
fn own(c: *Calls, id: u32, w: ?*Widget) std.mem.Allocator.Error!void {
    // The command deleted the function.
    const f = c.funcs.getPtr(id) orelse return;
    const owner = w orelse {
        f.app = true;
        return;
    };
    const got = try c.owned.getOrPut(c.gpa, owner);
    if (!got.found_existing) got.value_ptr.* = .empty;
    if (!(try got.value_ptr.getOrPut(c.gpa, id)).found_existing) f.widgets += 1;
}

/// Deletes the function `id` when it has no owner and no call has it.
fn dropUnowned(c: *Calls, id: u32) void {
    const f = c.funcs.get(id) orelse return;
    if (!f.app and f.widgets == 0 and f.calls == 0) c.delete(id);
}

/// Reads one item. A function gets its command, and its id goes to `ids`.
fn value(c: *Calls, r: *Reader, ids: ?*std.ArrayList(u32), depth: u32) ztcl.Error!Value {
    const it = c.app.it;
    const a = it.alloc();
    const bad = "call: a bad item of the page";
    const kind = r.int() catch return it.fail(bad, .{});
    const n = r.int() catch return it.fail(bad, .{});
    switch (kind) {
        0 => return .{ .str = try a.dupe(u8, r.take(n) catch return it.fail(bad, .{})) },
        1 => {
            if (n == 0) return it.fail(bad, .{});
            const list = ids orelse return it.fail(bad, .{});
            try list.ensureUnusedCapacity(c.gpa, 1);
            const f = c.funcs.getPtr(n) orelse try c.add(n);
            f.calls += 1;
            list.appendAssumeCapacity(n);
            return f.value;
        },
        2 => {
            if (depth == max_depth) return it.fail("call: more than {d} arrays in an array", .{@as(u32, max_depth)});
            var out: std.ArrayList(Value) = .empty;
            for (0..n) |_| try out.append(a, try c.value(r, ids, depth + 1));
            return ztcl.value.newList(a, out.items);
        },
        else => return it.fail(bad, .{}),
    }
}

/// Makes the command of the function `id` and its command value.
fn add(c: *Calls, id: u32) ztcl.Error!*Func {
    const it = c.app.it;
    try c.funcs.ensureUnusedCapacity(c.gpa, 1);
    const name = try std.fmt.allocPrint(it.alloc(), "::ztk::js::{d}", .{id});
    const v = try it.commandValue(name, command, @ptrFromInt(id));
    try it.hold(v);
    errdefer it.release(v);
    try it.register(name, command);
    const cmd = it.commands.get(name[2..]).?;
    cmd.ctx = @ptrFromInt(id);
    cmd.on_delete = commandGone;
    c.funcs.putAssumeCapacity(id, .{ .value = v });
    return c.funcs.getPtr(id).?;
}

/// The command of a function: it calls the page.
fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const c = current orelse return it.fail("the page has no functions", .{});
    const self = try it.selfCommand(argv);
    const id: u32 = if (self) |s| (if (s.impl == .native and s.impl.native == &command) @intCast(@intFromPtr(s.ctx)) else 0) else 0;
    // An option can hold the value of a function with a deleted command.
    if (!c.has(id)) return it.fail("the function of the page is gone", .{});
    var args: std.ArrayList(u8) = .empty;
    defer args.deinit(c.gpa);
    for (argv[1..]) |v| try putRecord(c.gpa, &args, try it.str(v));
    c.reply.clearRetainingCapacity();
    const code = c.host.call(id, args.items);
    var r: Reader = .{ .bytes = c.reply.items };
    const v = if (r.bytes.len == 0) Value.empty else try c.value(&r, null, 0);
    return if (code == 0) v else it.fail("{s}", .{try it.str(v)});
}

/// Adds the count of the bytes of `text` and the bytes to `out`.
pub fn putRecord(gpa: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) std.mem.Allocator.Error!void {
    var n: [4]u8 = undefined;
    std.mem.writeInt(u32, &n, @intCast(text.len), .little);
    try out.appendSlice(gpa, &n);
    try out.appendSlice(gpa, text);
}

fn commandGone(_: *ztcl.Interp, cmd: *ztcl.interp.Command) void {
    if (cmd.imported) return;
    const c = current orelse return;
    c.forget(@intCast(@intFromPtr(cmd.ctx)));
}

fn forget(c: *Calls, id: u32) void {
    const kv = c.funcs.fetchRemove(id) orelse return;
    c.app.it.release(kv.value.value);
    c.host.drop(id);
}

/// Deletes the function `id` and its command. A command that a script
/// renamed stays, and a call of it is an error.
fn delete(c: *Calls, id: u32) void {
    defer c.forget(id);
    const it = c.app.it;
    var buf: [32]u8 = undefined;
    const key = std.fmt.bufPrint(&buf, "ztk::js::{d}", .{id}) catch return;
    const cmd = it.commands.get(key) orelse return;
    if (cmd.on_delete != &commandGone or cmd.ctx != @as(?*anyopaque, @ptrFromInt(id))) return;
    _ = it.commands.remove(key);
    it.epoch += 1;
}

/// The hook of `App` for a widget that is deleted.
fn widgetGone(app: *App, w: *Widget) void {
    const c = current orelse return;
    if (c.app != app) return;
    var kv = c.owned.fetchRemove(w) orelse return;
    defer kv.value.deinit(c.gpa);
    var ids = kv.value.keyIterator();
    while (ids.next()) |id| if (c.funcs.getPtr(id.*)) |f| {
        f.widgets -= 1;
        c.dropUnowned(id.*);
    };
}

const Reader = struct {
    bytes: []const u8,
    at: usize = 0,

    fn take(r: *Reader, n: usize) error{Short}![]const u8 {
        if (r.bytes.len - r.at < n) return error.Short;
        defer r.at += n;
        return r.bytes[r.at..][0..n];
    }

    fn int(r: *Reader) error{Short}!u32 {
        return std.mem.readInt(u32, (try r.take(4))[0..4], .little);
    }
};
