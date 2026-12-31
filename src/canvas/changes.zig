//! `CANVAS changes` and `<<CanvasChanged>>` (ztk#1276, ticket F6 of
//! docs/dev/canvas-scene.md). With `changes on`, each subcommand that
//! changes items records `{ID KIND}` for each item it matched, and the
//! canvas sends `<<CanvasChanged>>` once when the event loop is idle
//! after one or more changes. `changes get` gives the list and empties
//! it. Off by default: a subcommand then pays one test of a flag.
//!
//! The kinds: `create`, `delete`, `coords` (the points or the transform:
//! coords, move, moveto, scale, rotate, transform, path reverse, and the
//! text subcommands on an item with no text), `config` (itemconfigure
//! with a value, addtag, dtag, and the text subcommands on a text item),
//! `order` (raise, lower), and `layer` (`layer set`, and `layer delete`
//! with `-into`), and `group` (the group of the item, or its place in it:
//! `group add`, `remove`, and `ungroup`, and a raise, a lower, or a `layer
//! set` that takes the item to another group). A delete of a group records
//! each item under it. `move` and `moveto` of a text along a path give
//! `config`, as only `-alongoffset` changes; `coords` when the text has
//! no base line and its point moves; and no record when the text moves
//! with its base line and keeps both. A change of a paint
//! (`CANVAS paint configure`) names no item.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const groups = @import("groups.zig");
const history = @import("history.zig");
const along = @import("along.zig");
const layers = @import("layers.zig");
const ItemT = canvas.ItemT;
const search = @import("search.zig");

pub const Kind = enum(u8) {
    create,
    delete,
    coords,
    config,
    order,
    layer,
    group,
};

const Entry = struct { id: u32, kind: Kind };

pub const Changes = struct {
    on: bool = false,
    /// An event waits for the idle call.
    pending: bool = false,
    list: std.ArrayListUnmanaged(Entry) = .empty,
    /// The entries of `list`, as id << 8 | kind, so each pair is there once.
    seen: std.AutoHashMapUnmanaged(u64, void) = .empty,

    pub fn deinit(c: *Changes, gpa: std.mem.Allocator) void {
        c.list.deinit(gpa);
        c.seen.deinit(gpa);
    }

    fn clear(c: *Changes) void {
        c.list.clearRetainingCapacity();
        c.seen.clearRetainingCapacity();
    }
};

/// Records a change of the item ID, and asks for the event.
pub fn record(w: *Widget, id: u32, kind: Kind) void {
    const c = &canvas.dataOf(w).changes;
    if (!c.on) return;
    const gpa = w.app.gpa;
    const key = @as(u64, id) << 8 | @backingInt(kind);
    const got = c.seen.getOrPut(gpa, key) catch return;
    if (got.found_existing) return;
    c.list.append(gpa, .{ .id = id, .kind = kind }) catch {
        _ = c.seen.remove(key);
        return;
    };
    if (c.pending) return;
    c.pending = true;
    _ = w.app.loop.addNativeIdle(fire, w) catch {
        c.pending = false;
    };
}

fn fire(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    if (!w.alive() or w.data == null) return;
    canvas.dataOf(w).changes.pending = false;
    w.app.virtualEvent(w, "CanvasChanged");
}

/// The word `on` or `off` of a boolean word of Tcl, such as 1 or false,
/// so the native API can set the state with a boolean. Another word stays.
fn onOff(op: []const u8) []const u8 {
    const yes = [_][]const u8{ "1", "true", "yes" };
    const no = [_][]const u8{ "0", "false", "no" };
    for (yes) |y| if (std.ascii.eqlIgnoreCase(op, y)) return "on";
    for (no) |n| if (std.ascii.eqlIgnoreCase(op, n)) return "off";
    return op;
}

/// `CANVAS changes on|off|get`, and with no argument 1 or 0 for on or off.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const c = &canvas.dataOf(w).changes;
    if (args.len == 0) return .{ .int = @intFromBool(c.on) };
    if (args.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} changes ?on|off|get?\"", .{w.path});
    const op = onOff(try it.str(args[0]));
    if (std.mem.eql(u8, op, "on")) {
        c.on = true;
        return Value.empty;
    }
    if (std.mem.eql(u8, op, "off")) {
        c.on = false;
        c.clear();
        return Value.empty;
    }
    if (std.mem.eql(u8, op, "get")) {
        const a = it.alloc();
        const vals = try a.alloc(Value, c.list.items.len);
        for (c.list.items, vals) |e, *v| {
            v.* = try ztcl.value.newList(a, &.{ .{ .int = e.id }, .{ .str = @tagName(e.kind) } });
        }
        c.clear();
        return try ztcl.value.wrapList(a, vals);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", op, "bad option \"{s}\": must be get, off, or on", .{op});
}

/// The items that the subcommand of ARGV changes and the kind of the
/// change, found before it runs: a delete takes its items away.
/// `gone` is the group that `group ungroup` deletes.
const Plan = struct { items: []*ItemT, kind: Kind, text: bool = false, move: bool = false, gone: ?*ItemT = null };

fn plan(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Plan {
    const sub = try it.str(argv[1]);
    const args = argv[2..];
    const eql = std.mem.eql;
    if (eql(u8, sub, "delete")) {
        var all: std.ArrayList(*ItemT) = .empty;
        for (args) |v| for (try search.matching(w, it, v)) |item| if (!item.deleted) try all.append(it.alloc(), item);
        const d = canvas.dataOf(w);
        if (d.parents.count() == 0) return .{ .items = all.items, .kind = .delete };
        // Each item one time, with all that is under a group.
        try search.sortByOrder(d, it.alloc(), all.items);
        return .{ .items = try groups.expand(d, it.alloc(), all.items), .kind = .delete };
    }
    if (args.len == 0) return null;
    const one = struct {
        fn f(ww: *Widget, ii: *ztcl.Interp, v: Value, k: Kind) ztcl.Error!Plan {
            return .{ .items = try search.matching(ww, ii, v), .kind = k };
        }
    }.f;
    if (eql(u8, sub, "coords")) return if (args.len >= 2) try one(w, it, args[0], .coords) else null;
    if (eql(u8, sub, "move") or eql(u8, sub, "moveto")) {
        var p = try one(w, it, args[0], .coords);
        p.move = true;
        return p;
    }
    if (eql(u8, sub, "scale") or eql(u8, sub, "rotate")) return try one(w, it, args[0], .coords);
    if (eql(u8, sub, "itemconfigure")) return if (args.len >= 3) try one(w, it, args[0], .config) else null;
    if (eql(u8, sub, "dtag")) return try one(w, it, args[0], .config);
    if (eql(u8, sub, "addtag")) return if (args.len >= 2) .{ .items = try search.findItems(w, it, args[1..], "addtag"), .kind = .config } else null;
    if (eql(u8, sub, "group")) {
        // A command that fails for its words has no plan: INNER gives the
        // error.
        if (args.len < 2) return null;
        const d = canvas.dataOf(w);
        const op = try it.str(args[0]);
        if (eql(u8, op, "add") and args.len >= 3) return .{ .items = try groups.tops(d, it.alloc(), try search.matching(w, it, args[2])), .kind = .group };
        if (eql(u8, op, "remove")) return .{ .items = try groups.removed(w, it, args[1]), .kind = .group };
        if (eql(u8, op, "ungroup")) {
            const g = for (try search.matching(w, it, args[1])) |x| {
                if (x.type == .group) break x;
            } else return null;
            return .{ .items = try std.mem.concat(it.alloc(), *ItemT, &.{ try groups.children(d, it.alloc(), g), &.{g} }), .kind = .group, .gone = g };
        }
        return null;
    }
    if (eql(u8, sub, "raise") or eql(u8, sub, "lower")) return try one(w, it, args[0], .order);
    if (eql(u8, sub, "insert") or eql(u8, sub, "dchars") or eql(u8, sub, "rchars") or eql(u8, sub, "imove")) {
        var p = try one(w, it, args[0], .coords);
        p.text = true;
        return p;
    }
    if (eql(u8, sub, "transform")) {
        if (args.len < 2) return null;
        const op = try it.str(args[1]);
        const sets = args.len == 2 and !eql(u8, op, "canvas") or eql(u8, op, "translate") or eql(u8, op, "rotate") or eql(u8, op, "scale") or eql(u8, op, "skew");
        return if (sets) try one(w, it, args[0], .coords) else null;
    }
    if (eql(u8, sub, "layer")) {
        const gone = args.len == 2 and eql(u8, try it.str(args[0]), "delete");
        return .{ .items = try layers.itemsOf(w, it, args), .kind = if (gone) .delete else .layer };
    }
    if (eql(u8, sub, "path")) {
        if (args.len < 2) return null;
        const op = try it.str(args[0]);
        if (eql(u8, op, "reverse")) return try one(w, it, args[1], .coords);
        // A boolean deletes the items that have a path. `around` records
        // the new item. The top item is first, so an undo, which goes
        // from the last record to the first, puts the bottom item back
        // before the item above it.
        if (!isBoolean(op) or args.len > 2 and eql(u8, try it.str(args[2]), "-keep")) return null;
        const all = try @import("pathcmd.zig").operandsOf(w, it, args[1]);
        std.mem.reverse(*ItemT, all);
        return .{ .items = all, .kind = .delete };
    }
    return null;
}

/// The point and the `-alongoffset` of a text.
fn pointOf(item: *const ItemT) [3]f64 {
    const c = item.coords();
    return .{ if (c.len > 0) c[0] else 0, if (c.len > 1) c[1] else 0, item.style.attr.along_offset };
}

/// True for a subcommand of `path` that makes one item of others.
fn isBoolean(op: []const u8) bool {
    return std.meta.stringToEnum(@import("../draw/boolean.zig").Op, op) != null;
}

/// True for a subcommand other than `create` and `bulk` that makes items.
fn makes(it: *ztcl.Interp, sub: []const u8, arg: Value) ztcl.Error!bool {
    const eql = std.mem.eql;
    if (eql(u8, sub, "svg")) return eql(u8, try it.str(arg), "import");
    if (!eql(u8, sub, "path")) return false;
    const op = try it.str(arg);
    return eql(u8, op, "fromtext") or eql(u8, op, "outline");
}

/// Runs INNER, the subcommands of a canvas, and records what it changed.
pub fn around(
    w: *Widget,
    it: *ztcl.Interp,
    argv: []const Value,
    comptime inner: fn (*Widget, *ztcl.Interp, []const Value) ztcl.Error!?Value,
) ztcl.Error!?Value {
    const d = canvas.dataOf(w);
    const hist = d.history.records();
    if (d.quiet or !(d.changes.on or hist) or argv.len < 2) return inner(w, it, argv);
    const sub = try it.str(argv[1]);
    if (std.mem.eql(u8, sub, "create")) {
        const r = try inner(w, it, argv);
        if (!w.alive()) return r;
        if (r) |v| if (it.int(v)) |id| {
            record(w, @intCast(id), .create);
            if (hist) try history.after(w, it, @intCast(id), true);
        } else |_| {};
        return r;
    }
    if (std.mem.eql(u8, sub, "bulk") and argv.len >= 4) {
        const what = try it.str(argv[2]);
        const conf = std.mem.eql(u8, what, "configure");
        const conf_ids: []const Value = if (conf) try it.list(argv[3]) else &.{};
        // An id that no item can have is an error of the subcommand.
        var hist_ids: std.ArrayListUnmanaged(u32) = .empty;
        if (hist) for (conf_ids) |v| {
            const id = it.int(v) catch break;
            if (id > 0 and id <= std.math.maxInt(u32)) try hist_ids.append(it.alloc(), @intCast(id));
        };
        const r = try recorded(w, it, argv, hist_ids.items, inner);
        if (!w.alive()) return r;
        if (std.mem.eql(u8, what, "create")) {
            if (r) |v| {
                const ends = try it.list(v);
                if (ends.len != 2) return r;
                var id = try it.int(ends[0]);
                const last = try it.int(ends[1]);
                var err: ?ztcl.Error = null;
                while (id <= last) : (id += 1) {
                    record(w, @intCast(id), .create);
                    if (hist) history.after(w, it, @intCast(id), true) catch |e| {
                        if (!w.alive()) return e;
                        err = err orelse e;
                    };
                }
                if (err) |e| return e;
            }
        } else if (conf) {
            for (conf_ids) |v| {
                record(w, @intCast(try it.int(v)), .config);
                if (hist) try history.after(w, it, @intCast(try it.int(v)), false);
            }
        }
        return r;
    }
    if (argv.len > 2 and try makes(it, sub, argv[2])) {
        // The command makes its items, and an import their layers, with
        // commands of its own: only their result is a change.
        const from = d.next_id;
        if (hist) try history.beforeOrder(w, true);
        d.quiet = true;
        const r = inner(w, it, argv);
        if (!w.alive()) return r;
        d.quiet = false;
        // An import that fails keeps the items before the error.
        if (hist) history.afterLayers(w);
        var err: ?ztcl.Error = null;
        for (from..d.next_id) |id| {
            const item = d.store.get(@intCast(id)) orelse continue;
            if (item.deleted) continue;
            record(w, @intCast(id), .create);
            // Each new item gets a record, also after a limit.
            if (hist) history.after(w, it, @intCast(id), true) catch |e| {
                if (!w.alive()) return e;
                err = err orelse e;
            };
        }
        if (err) |e| return e;
        return r;
    }
    var p = try plan(w, it, argv);
    // A group has no coordinates, so a move changes nothing of it.
    if (p) |*pl| if (pl.kind == .coords and d.parents.count() > 0) {
        pl.items = try groups.leaves(it.alloc(), pl.items);
    };
    // The ids before the run: a deleted item can go back to a free list.
    const ids: []u32 = if (p) |pl| try it.alloc().alloc(u32, pl.items.len) else &.{};
    var kinds: []Kind = &.{};
    if (p) |pl| {
        kinds = try it.alloc().alloc(Kind, pl.items.len);
        for (pl.items, ids, kinds) |item, *id, *k| {
            id.* = item.id;
            k.* = if (pl.text and item.type == .text) .config else if (pl.gone == item) .delete else pl.kind;
        }
    }
    // The groups before a command that can change them with the order.
    var up: []u32 = &.{};
    if (p) |pl| if ((pl.kind == .order or pl.kind == .layer) and d.parents.count() > 0) {
        up = try it.alloc().alloc(u32, pl.items.len);
        for (pl.items, up) |item, *u| u.* = groups.parentId(d, item);
    };
    // The points of the texts along a path before a move.
    var points: std.AutoHashMapUnmanaged(u32, [3]f64) = .empty;
    if (p) |pl| if (pl.move and d.changes.on) for (pl.items) |item| {
        if (along.on(item)) try points.put(it.alloc(), item.id, pointOf(item));
    };
    const boolean = std.mem.eql(u8, sub, "path") and argv.len >= 4 and isBoolean(try it.str(argv[2]));
    const tabs = hist and std.mem.eql(u8, sub, "layer") and try layers.changes(it, argv[2..]);
    if (tabs) {
        try history.beforeOrder(w, true);
    } else if (hist and ids.len > 0) switch (kinds[0]) {
        .delete, .order, .group => try history.beforeOrder(w, false),
        else => {},
    };
    errdefer if (tabs and w.alive()) history.afterLayers(w);
    const r = try recorded(w, it, argv, if (hist) ids else &.{}, inner);
    if (!w.alive()) return r;
    if (tabs) history.afterLayers(w);
    if (boolean) if (r) |v| if ((try it.str(v)).len > 0) {
        const id: u32 = @intCast(try it.int(v));
        record(w, id, .create);
        if (hist) try history.after(w, it, id, true);
    };
    for (ids, kinds) |id, k| {
        if (points.get(id)) |old| {
            const new = pointOf(d.store.get(id) orelse continue);
            if (new[2] != old[2]) record(w, id, .config);
            if (new[0] != old[0] or new[1] != old[1]) record(w, id, .coords);
        } else record(w, id, k);
    }
    if (up.len > 0) for (ids, up) |id, u| if (u != d.parents.get(id) orelse 0) record(w, id, .group);
    if (hist) for (ids) |id| try history.after(w, it, id, false);
    return r;
}

/// Runs INNER with the states of the items `ids` in the history before
/// it. When it fails, the history keeps only what it changed.
fn recorded(
    w: *Widget,
    it: *ztcl.Interp,
    argv: []const Value,
    ids: []const u32,
    comptime inner: fn (*Widget, *ztcl.Interp, []const Value) ztcl.Error!?Value,
) ztcl.Error!?Value {
    errdefer history.failed(w, it, ids);
    for (ids) |id| try history.before(w, it, id);
    return inner(w, it, argv);
}
