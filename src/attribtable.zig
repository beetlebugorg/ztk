//! `tk attribtable NAME` of Tk 9.1: a command NAME that keeps attributes,
//! pairs of a name and a value, for each window. The table is a list of
//! rows, one for each window with attributes, and each row is a list of
//! pairs in the order of their first `set`. The deletion of a window
//! removes its row from each table, and the deletion of the command
//! frees its table. A second `tk attribtable` of the same name replaces
//! the table. The rules and the messages follow AttribtableCmd and
//! AttribTableProc of generic/tkCmds.c (Tk 9.1.0).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const App = @import("app.zig").App;

const Pair = struct { name: []u8, value: []u8 };

const Row = struct {
    path: []u8,
    pairs: std.ArrayListUnmanaged(Pair) = .empty,

    fn find(r: *const Row, name: []const u8) ?usize {
        for (r.pairs.items, 0..) |p, i| if (std.mem.eql(u8, p.name, name)) return i;
        return null;
    }

    fn removeAt(r: *Row, gpa: std.mem.Allocator, i: usize) void {
        const p = r.pairs.orderedRemove(i);
        gpa.free(p.name);
        gpa.free(p.value);
    }

    fn free(r: *Row, gpa: std.mem.Allocator) void {
        for (r.pairs.items) |p| {
            gpa.free(p.name);
            gpa.free(p.value);
        }
        r.pairs.deinit(gpa);
        gpa.free(r.path);
    }
};

const Table = struct {
    app: *App,
    name: []u8,
    rows: std.ArrayListUnmanaged(Row) = .empty,

    fn find(t: *const Table, path: []const u8) ?usize {
        for (t.rows.items, 0..) |r, i| if (std.mem.eql(u8, r.path, path)) return i;
        return null;
    }

    fn removeAt(t: *Table, i: usize) void {
        var r = t.rows.orderedRemove(i);
        r.free(t.app.gpa);
    }

    fn free(t: *Table) void {
        const gpa = t.app.gpa;
        for (t.rows.items) |*r| r.free(gpa);
        t.rows.deinit(gpa);
        gpa.free(t.name);
        gpa.destroy(t);
    }
};

/// The tables of an app.
pub const State = struct {
    list: std.ArrayListUnmanaged(*Table) = .empty,

    pub fn deinit(s: *State, app: *App) void {
        for (s.list.items) |t| {
            if (app.it.findCommand(t.name)) |c| if (c.ctx == @as(?*anyopaque, t)) {
                c.ctx = null;
                c.on_delete = null;
            };
            t.free();
        }
        s.list.deinit(app.gpa);
    }
};

/// The window `path` is deleted: its attributes go from each table.
pub fn forget(app: *App, path: []const u8) void {
    for (app.attribs.list.items) |t| if (t.find(path)) |i| t.removeAt(i);
}

/// `tk attribtable tableName`: makes the command, and gives its full name.
pub fn cmdAttribtable(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"tk attribtable tableName\"", .{});
    const full = try it.qualify(try it.str(argv[1]));
    const gpa = app.gpa;
    const t = try gpa.create(Table);
    t.* = .{ .app = app, .name = gpa.dupe(u8, full) catch |e| {
        gpa.destroy(t);
        return e;
    } };
    errdefer t.free();
    // A table of the same name goes first, with its attributes.
    if (it.commands.fetchRemove(full)) |old| {
        it.epoch += 1;
        if (old.value.on_delete) |f| f(it, old.value);
    }
    try app.attribs.list.append(gpa, t);
    errdefer _ = app.attribs.list.pop();
    try it.register(full, tableCommand);
    const c = it.findCommand(full).?;
    c.ctx = t;
    c.on_delete = commandGone;
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "::{s}", .{full}) };
}

fn commandGone(_: *ztcl.Interp, c: *ztcl.interp.Command) void {
    const t: *Table = @ptrCast(@alignCast(c.ctx orelse return));
    if (c.imported) return;
    c.ctx = null;
    const list = &t.app.attribs.list;
    if (std.mem.indexOfScalar(*Table, list.items, t)) |i| _ = list.orderedRemove(i);
    t.free();
}

/// The table of the command `name`.
fn find(it: *ztcl.Interp, name: []const u8) ?*Table {
    const c = it.findCommand(name) orelse return null;
    if (c.impl != .native or c.impl.native != tableCommand) return null;
    return @ptrCast(@alignCast(c.ctx orelse return null));
}

const subs = [_][]const u8{ "set", "get", "unset", "clear", "exists", "names", "pathnames" };

/// A subcommand by its name or a unique start, as Tcl_GetIndexFromObj.
fn pick(it: *ztcl.Interp, word: []const u8) ztcl.Error!usize {
    for (subs, 0..) |x, i| if (std.mem.eql(u8, x, word)) return i;
    var found: usize = 0;
    var n: usize = 0;
    for (subs, 0..) |x, i| if (std.mem.startsWith(u8, x, word)) {
        found = i;
        n += 1;
    };
    // An empty word starts each name: it is ambiguous.
    if (n == 1 and word.len > 0) return found;
    return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "subcommand", word }, "{s} subcommand \"{s}\": must be set, get, unset, clear, exists, names, or pathnames", .{ if (n > 1) "ambiguous" else "bad", word });
}

fn tableCommand(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const name = try it.str(argv[0]);
    const t = find(it, name) orelse return it.fail("invalid command name \"{s}\"", .{name});
    const app = t.app;
    const gpa = app.gpa;
    const a = it.alloc();
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set|get|unset|clear|exists|names|pathnames args\"", .{name});
    const sub_text = try it.str(argv[1]);
    const sub = try pick(it, sub_text);
    // Each form with a window checks it, but `exists` gives 0 for a
    // window that does not exist.
    var path: []const u8 = "";
    if (argv.len > 2) {
        path = try it.str(argv[2]);
        if (app.find(path) == null and sub != 4 and sub != 6) {
            return it.failWords(&.{ "TK", "LOOKUP", "WINDOW", path }, "bad window path name \"{s}\"", .{path});
        }
    }
    switch (sub) {
        0 => {
            if (argv.len < 5 or argv.len % 2 == 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} set pathName name value ?name value ...?\"", .{name});
            const ri = t.find(path) orelse blk: {
                try t.rows.append(gpa, .{ .path = try gpa.dupe(u8, path) });
                break :blk t.rows.items.len - 1;
            };
            const row = &t.rows.items[ri];
            var i: usize = 3;
            while (i < argv.len) : (i += 2) {
                const k = try it.str(argv[i]);
                const v = try gpa.dupe(u8, try it.str(argv[i + 1]));
                if (row.find(k)) |j| {
                    gpa.free(row.pairs.items[j].value);
                    row.pairs.items[j].value = v;
                } else {
                    errdefer gpa.free(v);
                    const kd = try gpa.dupe(u8, k);
                    errdefer gpa.free(kd);
                    try row.pairs.append(gpa, .{ .name = kd, .value = v });
                }
            }
            return Value.empty;
        },
        1 => {
            if (argv.len < 3 or argv.len > 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} get pathName ?name ?defaultValue??\"", .{name});
            const row: ?*Row = if (t.find(path)) |i| &t.rows.items[i] else null;
            if (argv.len == 3) {
                const r = row orelse return Value.empty;
                var out: std.ArrayList(Value) = .empty;
                for (r.pairs.items) |p| try out.appendSlice(a, &.{ .{ .str = p.name }, .{ .str = p.value } });
                return try ztcl.value.newList(a, out.items);
            }
            const dflt: Value = if (argv.len == 5) argv[4] else Value.empty;
            const r = row orelse return dflt;
            const j = r.find(try it.str(argv[3])) orelse return dflt;
            return .{ .str = try a.dupe(u8, r.pairs.items[j].value) };
        },
        2 => {
            if (argv.len < 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} unset pathName name ?name ...?\"", .{name});
            const ri = t.find(path) orelse return Value.empty;
            const row = &t.rows.items[ri];
            for (argv[3..]) |k| if (row.find(try it.str(k))) |j| row.removeAt(gpa, j);
            return Value.empty;
        },
        3 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} clear pathName\"", .{name});
            if (t.find(path)) |i| t.removeAt(i);
            return Value.empty;
        },
        4 => {
            if (argv.len != 3 and argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} exists pathName ?name?\"", .{name});
            if (app.find(path) == null) return .{ .int = 0 };
            const ri = t.find(path) orelse return .{ .int = 0 };
            const row = &t.rows.items[ri];
            if (argv.len == 3) return .{ .int = @intFromBool(row.pairs.items.len != 0) };
            return .{ .int = @intFromBool(row.find(try it.str(argv[3])) != null) };
        },
        5 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} names pathName\"", .{name});
            const ri = t.find(path) orelse return Value.empty;
            var out: std.ArrayList(Value) = .empty;
            for (t.rows.items[ri].pairs.items) |p| try out.append(a, .{ .str = p.name });
            return try ztcl.value.newList(a, out.items);
        },
        else => {
            if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} pathnames\"", .{name});
            var out: std.ArrayList(Value) = .empty;
            for (t.rows.items) |r| if (r.pairs.items.len != 0) try out.append(a, .{ .str = r.path });
            return try ztcl.value.newList(a, out.items);
        },
    }
}
