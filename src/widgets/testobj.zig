//! `testobjconfig`, the test command of the option tables of the Tk test
//! suite (config.test of Tk 8.6.16, ztk#1851), as
//! `::ztk::priv::testobjconfig`. tools/tktest.tcl gives it the name of Tk.
//!
//! `testobjconfig TABLE PATH ?-option value ...?` makes a window of the
//! class `Test` whose options are the options of TABLE, and of the tables
//! that TABLE chains to. The tables are the ones that the tests name, with
//! the names, the database names, the defaults, and the order that the
//! results of the tests give. Each value goes through the parser of ztk
//! for its type (`options.parseValue`), so the tests check the parsers of
//! ztk against the messages and the forms of Tk. A value is kept as text
//! in the allocator of the app.
//!
//! The window command has `configure` and `cget`, as a widget does, and
//! `csave`, which sets its pairs and puts each value back when one fails,
//! as Tk_SetOptions with Tk_RestoreSavedOptions does. `configure` with
//! pairs gives the sum of the bits of the types of the options that it
//! set. `testobjconfig info TABLE` gives the count of the creations of
//! TABLE, its count of options, and its first option, then the same of
//! the table that it chains to; `testobjconfig delete TABLE` takes one
//! from the count.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const optiondb = @import("../optiondb.zig");
const App = @import("../app.zig").App;

const Widget = widget.Widget;
const Value = ztcl.Value;
const Error = ztcl.Error;

const Kind = enum { boolean, int, double, string, stringtable, color, font, bitmap, border, relief, cursor, justify, anchor, pixel, window, custom, synonym };

const Opt = struct {
    name: []const u8,
    db_name: []const u8 = "",
    db_class: []const u8 = "",
    /// Null: no default (an empty value).
    default: ?[]const u8 = null,
    kind: Kind,
    /// The bit of the type, in the result of `configure`.
    mask: u32 = 0,
    target: []const u8 = "",
    words: []const []const u8 = &.{},
    /// Tk 9.1 takes an empty value (TK_OPTION_NULL_OK).
    null9: bool = false,
    /// Tk 9.1 gives no default (the -boolean of "alltypes").
    no_default9: bool = false,
};

const Table = struct {
    name: []const u8,
    opts: []const Opt,
    chain: ?*const Table = null,
};

const all_opts = [_]Opt{
    .{ .name = "-boolean", .db_name = "boolean", .db_class = "Boolean", .default = "1", .kind = .boolean, .mask = 0x1, .null9 = true, .no_default9 = true },
    .{ .name = "-integer", .db_name = "integer", .db_class = "Integer", .default = "7", .kind = .int, .mask = 0x2 },
    .{ .name = "-double", .db_name = "double", .db_class = "Double", .default = "3.14159", .kind = .double, .mask = 0x4 },
    .{ .name = "-string", .db_name = "string", .db_class = "String", .default = "foo", .kind = .string, .mask = 0x8 },
    .{ .name = "-stringtable", .db_name = "StringTable", .db_class = "stringTable", .default = "one", .kind = .stringtable, .mask = 0x10, .words = &.{ "one", "two", "three", "four" }, .null9 = true },
    .{ .name = "-stringtable2", .db_name = "StringTable2", .db_class = "stringTable2", .default = "two", .kind = .stringtable, .mask = 0x10, .words = &.{ "one", "two" }, .null9 = true },
    .{ .name = "-color", .db_name = "color", .db_class = "Color", .default = "red", .kind = .color, .mask = 0x20 },
    .{ .name = "-font", .db_name = "font", .db_class = "Font", .default = "Helvetica 12", .kind = .font, .mask = 0x40 },
    .{ .name = "-bitmap", .db_name = "bitmap", .db_class = "Bitmap", .default = "gray50", .kind = .bitmap, .mask = 0x80 },
    .{ .name = "-border", .db_name = "border", .db_class = "Border", .default = "blue", .kind = .border, .mask = 0x100 },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .kind = .relief, .mask = 0x200, .null9 = true },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .default = "xterm", .kind = .cursor, .mask = 0x400 },
    .{ .name = "-justify", .default = "left", .kind = .justify, .mask = 0x800, .null9 = true },
    .{ .name = "-anchor", .db_name = "anchor", .db_class = "Anchor", .default = "center", .kind = .anchor, .mask = 0x1000, .null9 = true },
    .{ .name = "-pixel", .db_name = "pixel", .db_class = "Pixel", .default = "1", .kind = .pixel, .mask = 0x2000, .null9 = true },
    .{ .name = "-custom", .kind = .custom, .mask = 0x4000 },
    .{ .name = "-synonym", .kind = .synonym, .target = "-color" },
};

const alltypes: Table = .{ .name = "alltypes", .opts = &all_opts };
/// The options of the table "internal": those of "alltypes" with the
/// default 148962237 of -integer, as tkTest.c of Tk 8.6.16 has it.
const internal_opts = blk: {
    var o = all_opts;
    o[1].default = "148962237";
    o[0].no_default9 = false;
    break :blk o;
};
const internal: Table = .{ .name = "internal", .opts = &(internal_opts[0 .. internal_opts.len - 1].* ++ [_]Opt{
    .{ .name = "-window", .db_name = "window", .db_class = "Window", .kind = .window },
    internal_opts[internal_opts.len - 1],
}) };
const chain1: Table = .{ .name = "chain1", .opts = &.{
    .{ .name = "-one", .db_name = "one", .db_class = "One", .default = "one", .kind = .string },
    .{ .name = "-two", .db_name = "two", .db_class = "Two", .default = "two", .kind = .string },
} };
const chain2: Table = .{ .name = "chain2", .chain = &chain1, .opts = &.{
    .{ .name = "-three", .db_name = "three", .db_class = "Three", .default = "three", .kind = .string },
    .{ .name = "-four", .db_name = "four", .db_class = "Four", .default = "four", .kind = .string },
    .{ .name = "-two", .db_name = "two", .db_class = "Two", .default = "two and a half", .kind = .string },
    .{ .name = "-oneAgain", .db_name = "oneAgain", .db_class = "OneAgain", .default = "one again", .kind = .string },
} };
const chain3: Table = .{ .name = "chain3", .chain = &chain2, .opts = &.{
    .{ .name = "-five", .db_name = "five", .db_class = "Five", .default = "five", .kind = .string },
    .{ .name = "-six", .db_name = "six", .db_class = "Six", .default = "six", .kind = .string },
} };
const twowindows: Table = .{ .name = "twowindows", .opts = &.{
    .{ .name = "-window", .db_name = "window", .db_class = "Window", .kind = .window },
} };
const configerror: Table = .{ .name = "configerror", .opts = &.{
    .{ .name = "-int", .db_name = "int", .db_class = "Int", .default = "bogus", .kind = .int, .null9 = true },
} };

/// Two tables that config.test only deletes (`killTables`).
const new: Table = .{ .name = "new", .opts = &.{
    .{ .name = "-boolean", .db_name = "boolean", .db_class = "Boolean", .default = "1", .kind = .boolean, .mask = 0x1 },
} };
const notenoughparams: Table = .{ .name = "notenoughparams", .opts = &.{
    .{ .name = "-boolean", .db_name = "boolean", .db_class = "Boolean", .default = "1", .kind = .boolean, .mask = 0x1 },
} };

const tables = [_]*const Table{ &alltypes, &chain1, &chain2, &chain3, &configerror, &internal, &new, &notenoughparams, &twowindows };

/// The count of the creations of each table of `tables`, of each thread.
threadlocal var refs: [tables.len]u32 = @splat(0);

fn tableIndex(t: *const Table) usize {
    for (tables, 0..) |x, i| if (x == t) return i;
    unreachable;
}

/// Makes the table `t` once more. A new table makes the table of its
/// chain first.
fn create(t: *const Table) void {
    const r = &refs[tableIndex(t)];
    if (r.* == 0) if (t.chain) |c| create(c);
    r.* += 1;
}

/// The options of `t` and of the tables that it chains to, in order.
fn eachOpt(t: *const Table, buf: []*const Opt) []*const Opt {
    var n: usize = 0;
    var x: ?*const Table = t;
    while (x) |tb| : (x = tb.chain) for (tb.opts) |*o| {
        buf[n] = o;
        n += 1;
    };
    return buf[0..n];
}

const Data = struct {
    table: *const Table,
    /// The value of each option of `eachOpt`, owned by the allocator of
    /// the app. Null: an empty value of an option with no default.
    values: [32]?[]u8 = @splat(null),
};

fn dataOf(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn deinit(w: *Widget) void {
    const d = dataOf(w);
    for (d.values) |v| if (v) |s| w.app.gpa.free(s);
    w.app.gpa.destroy(d);
}

pub const class: widget.Class = .{
    .command = "testobjconfig",
    .tk_class = "Test",
    .deinit = deinit,
    .own_options = true,
    .subcommand = subcommand,
    .extra_subcommands = &.{"csave"},
};

/// The spec of the parser of ztk for an option of a test table.
/// The default of `o` in the Tcl release of `it`.
fn defaultOf(it: *ztcl.Interp, o: *const Opt) ?[]const u8 {
    return if (o.no_default9 and it.tcl9()) null else o.default;
}

fn specOf(o: *const Opt) options.Spec {
    return specFor(o, false);
}

/// The spec of `o`. In Tk 9.1 the table "alltypes" takes an empty value
/// of each option that has a value of its own type (TK_OPTION_NULL_OK).
fn specFor(o: *const Opt, tcl9: bool) options.Spec {
    if (tcl9) switch (o.kind) {
        .boolean, .int, .stringtable, .justify, .anchor => if (o.null9) {
            var sp = specFor(o, false);
            sp.allow_empty = true;
            return sp;
        },
        else => {},
    };
    return switch (o.kind) {
        .boolean => .{ .name = o.name, .type = .boolean },
        .int => .{ .name = o.name, .type = .int },
        .double => .{ .name = o.name, .type = .double },
        .string, .custom, .window, .synonym => .{ .name = o.name, .type = .string, .allow_empty = true },
        .stringtable => .{ .name = o.name, .type = .word, .words = o.words },
        .color, .border => .{ .name = o.name, .type = .color, .allow_empty = true },
        .font => .{ .name = o.name, .type = .font, .allow_empty = true },
        .bitmap => .{ .name = o.name, .type = .bitmap, .allow_empty = true },
        .relief => .{ .name = o.name, .type = .relief, .allow_empty = true },
        .cursor => .{ .name = o.name, .type = .cursor, .allow_empty = true },
        .justify => .{ .name = o.name, .type = .justify },
        .anchor => .{ .name = o.name, .type = .anchor },
        .pixel => .{ .name = o.name, .type = .pixels, .keep_text = true },
    };
}

/// The text that `cget` gives for `text`, a good value of `o`, in the
/// arena of the interpreter.
fn checked(w: *Widget, it: *ztcl.Interp, o: *const Opt, text: []const u8) Error![]const u8 {
    switch (o.kind) {
        .window => {
            if (text.len != 0 and w.app.find(text) == null) return options.badWindow(it, text);
            return text;
        },
        .custom => {
            const up = try std.ascii.allocUpperString(it.alloc(), text);
            if (std.mem.eql(u8, up, "BAD")) return it.fail("expected good value, got \"{s}\"", .{up});
            return up;
        },
        // An option of the table "internal" keeps the pixels, and the
        // other tables keep the text of a distance with a unit.
        .pixel => {
            if (text.len == 0) return text;
            const v = options.parsePixels(text, w.app.scaling) orelse return if (it.tcl9())
                it.fail("expected screen distance or \"\" but got \"{s}\"", .{text})
            else
                it.fail("bad screen distance \"{s}\"", .{text});
            const plain = if (std.fmt.parseFloat(f64, text)) |_| true else |_| false;
            if (dataOf(w).table != &internal and !plain) return text;
            return std.fmt.allocPrint(it.alloc(), "{d}", .{v});
        },
        .relief => {
            var norm: []const u8 = text;
            _ = options.parseValue(w, it, specOf(o), text, &norm) catch |e| {
                if (e != error.TclError) return e;
                if (it.tcl9()) return it.fail("bad relief \"{s}\": must be flat, groove, raised, ridge, solid, sunken, or \"\"", .{text});
                return it.fail("bad relief \"{s}\": must be flat, groove, raised, ridge, solid, or sunken", .{text});
            };
            return norm;
        },
        .int => if (it.tcl9() and o.null9) {
            if (text.len == 0) return text;
            const v = std.fmt.parseInt(i64, std.mem.trim(u8, text, " \t"), 0) catch return it.failCode("TCL VALUE NUMBER", "expected integer or \"\" but got \"{s}\"", .{text});
            return std.fmt.allocPrint(it.alloc(), "{d}", .{v});
        },
        .stringtable => if (it.tcl9()) {
            if (text.len == 0) return text;
            for (o.words) |wd| if (std.mem.eql(u8, wd, text)) return text;
            var list: std.ArrayList(u8) = .empty;
            for (o.words) |wd| try list.print(it.alloc(), "{s}, ", .{wd});
            return it.fail("bad {s} \"{s}\": must be {s}or \"\"", .{ o.name[1..], text, list.items });
        },
        else => {},
    }
    var norm: []const u8 = text;
    const p = try options.parseValue(w, it, specFor(o, it.tcl9()), text, &norm);
    return switch (p) {
        .boolean => |b| if (b) "1" else "0",
        .int => |v| try std.fmt.allocPrint(it.alloc(), "{d}", .{v}),
        .double => |v| try options.formatDouble(it.alloc(), v),
        else => norm,
    };
}

/// Sets the value of the option `i` of `w`.
fn put(w: *Widget, i: usize, text: ?[]const u8) Error!void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const copy: ?[]u8 = if (text) |t| try gpa.dupe(u8, t) else null;
    if (d.values[i]) |old| gpa.free(old);
    d.values[i] = copy;
}

/// The index of the option `name` of `w`: the first option with that
/// name, else the only option that starts with it. A start of two
/// options with other names is an unknown option, as in Tk.
fn find(w: *Widget, it: *ztcl.Interp, name: []const u8) Error!usize {
    var buf: [32]*const Opt = undefined;
    const opts = eachOpt(dataOf(w).table, &buf);
    for (opts, 0..) |o, i| if (std.mem.eql(u8, o.name, name)) return i;
    var found: ?usize = null;
    if (name.len > 1) for (opts, 0..) |o, i| {
        if (!std.mem.startsWith(u8, o.name, name)) continue;
        if (found) |f| {
            if (!std.mem.eql(u8, opts[f].name, o.name)) return it.fail("unknown option \"{s}\"", .{name});
        } else found = i;
    };
    return found orelse it.fail("unknown option \"{s}\"", .{name});
}

/// The index of the option of a synonym, else `i`.
fn resolve(w: *Widget, it: *ztcl.Interp, i: usize) Error!usize {
    var buf: [32]*const Opt = undefined;
    const opts = eachOpt(dataOf(w).table, &buf);
    if (opts[i].kind != .synonym) return i;
    return find(w, it, opts[i].target);
}

/// The slot of the value of option `i`: the first option of the chain
/// with its name. Two options of one name in a chain of tables keep one
/// value, as config-10.4 of Tk 8.6.16 shows.
fn slot(opts: []const *const Opt, i: usize) usize {
    for (opts[0..i], 0..) |o, k| if (std.mem.eql(u8, o.name, opts[i].name)) return k;
    return i;
}

fn infoOf(w: *Widget, it: *ztcl.Interp, i: usize) Error!Value {
    var buf: [32]*const Opt = undefined;
    const opts = eachOpt(dataOf(w).table, &buf);
    const o = opts[i];
    const a = it.alloc();
    if (o.kind == .synonym) return ztcl.value.newList(a, &.{ .{ .str = o.name }, .{ .str = o.target } });
    return ztcl.value.newList(a, &.{ .{ .str = o.name }, .{ .str = o.db_name }, .{ .str = o.db_class }, .{ .str = defaultOf(it, o) orelse "" }, .{ .str = dataOf(w).values[slot(opts, i)] orelse "" } });
}

/// Sets the pairs of `args`. With `restore`, a failure puts back each
/// value that the call set. Gives the sum of the bits of the types.
fn setPairs(w: *Widget, it: *ztcl.Interp, args: []const Value, restore: bool) Error!u32 {
    var buf: [32]*const Opt = undefined;
    const opts = eachOpt(dataOf(w).table, &buf);
    const gpa = w.app.gpa;
    var saved: std.ArrayListUnmanaged(struct { i: usize, v: ?[]u8 }) = .empty;
    defer {
        for (saved.items) |s| if (s.v) |v| gpa.free(v);
        saved.deinit(gpa);
    }
    var mask: u32 = 0;
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const word = try it.str(args[k]);
        const i = try resolve(w, it, try find(w, it, word));
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{word});
        const text = checked(w, it, opts[i], try it.str(args[k + 1])) catch |e| {
            if (e == error.TclError) it.startContext("\n    (processing \"{s}\" option)", .{word});
            if (restore) {
                var j = saved.items.len;
                while (j > 0) {
                    j -= 1;
                    const s = saved.items[j];
                    if (dataOf(w).values[s.i]) |old| gpa.free(old);
                    dataOf(w).values[s.i] = s.v;
                    saved.items[j].v = null;
                }
            }
            return e;
        };
        if (restore) {
            const old = dataOf(w).values[i];
            try saved.append(gpa, .{ .i = i, .v = if (old) |o| try gpa.dupe(u8, o) else null });
        }
        try put(w, i, if (text.len == 0 and defaultOf(it, opts[i]) == null) null else text);
        mask |= opts[i].mask;
    }
    return mask;
}

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) Error!?Value {
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.wrongArgs("pathName cget option");
        const i = try resolve(w, it, try find(w, it, try it.str(argv[2])));
        return .{ .str = try it.alloc().dupe(u8, dataOf(w).values[i] orelse "") };
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 2) {
            var buf: [32]*const Opt = undefined;
            const opts = eachOpt(dataOf(w).table, &buf);
            const items = try it.alloc().alloc(Value, opts.len);
            for (items, 0..) |*x, i| x.* = try infoOf(w, it, i);
            return try ztcl.value.newList(it.alloc(), items);
        }
        if (argv.len == 3) return try infoOf(w, it, try resolve(w, it, try find(w, it, try it.str(argv[2]))));
        return .{ .int = try setPairs(w, it, argv[2..], false) };
    }
    if (std.mem.eql(u8, sub, "csave")) return .{ .int = try setPairs(w, it, argv[2..], true) };
    return null;
}

/// The defaults and the database values of the options of `w`.
fn initValues(w: *Widget, it: *ztcl.Interp) Error!void {
    var buf: [32]*const Opt = undefined;
    const opts = eachOpt(dataOf(w).table, &buf);
    for (opts, 0..) |o, i| {
        if (o.kind == .synonym or slot(opts, i) != i) continue;
        if (o.db_name.len != 0) {
            if (optiondb.lookup(w.app, w, o.db_name, o.db_class, it.alloc())) |v| {
                const text = checked(w, it, o, v) catch |e| {
                    if (e == error.TclError) it.startContext("\n    (database entry for \"{s}\" in widget \"{s}\")", .{ o.name, w.path });
                    return e;
                };
                try put(w, i, text);
                continue;
            }
        }
        const def = defaultOf(it, o) orelse continue;
        const text = checked(w, it, o, def) catch |e| {
            if (e == error.TclError) it.startContext("\n    (default value for \"{s}\")", .{o.name});
            return e;
        };
        try put(w, i, text);
    }
}

fn tableNamed(name: []const u8) ?*const Table {
    for (tables) |t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

fn info(it: *ztcl.Interp, t: *const Table) Error!Value {
    var list: std.ArrayListUnmanaged(Value) = .empty;
    var x: ?*const Table = t;
    while (x) |tb| : (x = tb.chain) {
        const n = refs[tableIndex(tb)];
        if (n == 0) break;
        try list.appendSlice(it.alloc(), &.{ .{ .int = n }, .{ .int = @intCast(tb.opts.len) }, .{ .str = tb.opts[0].name } });
    }
    return ztcl.value.newList(it.alloc(), list.items);
}

/// `::ztk::priv::testobjconfig TABLE ?PATH? ?-option value ...?`,
/// `info TABLE`, and `delete TABLE`.
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) Error!Value {
    if (argv.len < 2) return it.wrongArgs("testobjconfig option ?arg ...?");
    const app = App.of(it);
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "info") or std.mem.eql(u8, sub, "delete")) {
        if (argv.len != 3) return it.wrongArgs("testobjconfig option ?arg ...?");
        const name = try it.str(argv[2]);
        const t = tableNamed(name) orelse return it.fail("unknown table \"{s}\"", .{name});
        if (sub[0] == 'i') return info(it, t);
        // A delete frees the table, and leaves the tables of its chain.
        refs[tableIndex(t)] = 0;
        return Value.empty;
    }
    const t = tableNamed(sub) orelse return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be alltypes, chain1, chain2, chain3, configerror, delete, info, internal, or twowindows", .{sub});
    // The command of "chain3" makes the table of "chain2" first, as the
    // results of config-2.1 give.
    if (t == &chain3) create(&chain2);
    create(t);
    if (t == &configerror) {
        // No window: the defaults alone, as Tk_InitOptions of a record.
        const o = &configerror.opts[0];
        const root = app.root orelse return Value.empty;
        _ = checked(root, it, o, o.default.?) catch |e| {
            if (e == error.TclError) it.startContext("\n    (default value for \"{s}\")", .{o.name});
            return e;
        };
        return Value.empty;
    }
    if (argv.len < 3) return it.wrongArgs("testobjconfig table pathName ?-option value ...?");
    const path = try it.str(argv[2]);
    app.enter();
    defer app.leave();
    const w = try widget.make(app, &class, path, &.{});
    const d = try app.gpa.create(Data);
    d.* = .{ .table = t };
    w.data = d;
    initValues(w, it) catch |e| {
        widget.destroy(w);
        return e;
    };
    _ = setPairs(w, it, argv[3..], false) catch |e| {
        widget.destroy(w);
        return e;
    };
    return .{ .str = try it.alloc().dupe(u8, w.path) };
}
