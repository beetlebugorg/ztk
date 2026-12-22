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
//! the item has that name. A call of the command gives its arguments to
//! the page as records (a u32 count of bytes, and the bytes), and the
//! page gives one item back with `setReply`. The owner of a function is
//! the widget that the words before the function name, such as `.b` in
//! `button .b -command`. The delete of the owner deletes the command,
//! and each delete of the command tells the page to drop the function. A
//! command that fails keeps none of its functions.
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
/// The ids of the functions of each widget.
owned: std.AutoHashMapUnmanaged(*Widget, std.ArrayList(u32)) = .empty,
reply: std.ArrayList(u8) = .empty,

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
    // The command runs after the last function has its command, so a
    // failure before that deletes the commands too.
    errdefer for (ids.items) |id| c.delete(id);
    var words: std.ArrayList(Value) = .empty;
    var r: Reader = .{ .bytes = items };
    // The count of words before the first function.
    var before: usize = 0;
    while (r.at < items.len) {
        try words.append(it.alloc(), try c.value(&r, &ids, 0));
        if (ids.items.len == 0) before = words.items.len;
    }
    if (words.items.len == 0) return it.fail("call: no command name", .{});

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
        const own = try c.gpa.dupe(u8, text);
        errdefer c.gpa.free(own);
        try paths.append(c.gpa, own);
    };
    const result = try it.evalTopWords(words.items);
    for (paths.items) |p| if (c.app.find(p)) |w| {
        const got = try c.owned.getOrPut(c.gpa, w);
        if (!got.found_existing) got.value_ptr.* = .empty;
        try got.value_ptr.appendSlice(c.gpa, ids.items);
        break;
    };
    return result;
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
            const name = try std.fmt.allocPrint(a, "::ztk::js::{d}", .{n});
            try it.register(name, command);
            const cmd = it.findCommand(name).?;
            cmd.ctx = @ptrFromInt(n);
            cmd.on_delete = commandGone;
            list.appendAssumeCapacity(n);
            return .{ .str = name };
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

/// The command of a function: it calls the page.
fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const c = current orelse return it.fail("the page has no functions", .{});
    const self = try it.selfCommand(argv);
    if (self == null or self.?.on_delete != &commandGone) return it.fail("the function of the page is gone", .{});
    const id: u32 = @intCast(@intFromPtr(self.?.ctx));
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
    c.host.drop(@intCast(@intFromPtr(cmd.ctx)));
}

/// Deletes the command of the function `id`, when a script did not
/// delete or rename it.
fn delete(c: *Calls, id: u32) void {
    const it = c.app.it;
    var buf: [32]u8 = undefined;
    const key = std.fmt.bufPrint(&buf, "ztk::js::{d}", .{id}) catch return;
    const cmd = it.commands.get(key) orelse return;
    if (cmd.on_delete != &commandGone or cmd.ctx != @as(?*anyopaque, @ptrFromInt(id))) return;
    _ = it.commands.remove(key);
    it.epoch += 1;
    commandGone(it, cmd);
}

/// The hook of `App` for a widget that is deleted.
fn widgetGone(app: *App, w: *Widget) void {
    const c = current orelse return;
    if (c.app != app) return;
    var kv = c.owned.fetchRemove(w) orelse return;
    for (kv.value.items) |id| c.delete(id);
    kv.value.deinit(c.gpa);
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
