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
//! `order` (raise, lower), and `group` (the group of the item, or its place
//! in it: `group add`, `remove`, and `ungroup`, `layer set`, and a raise or a lower that
//! puts the item into another group). `layer` comes with its subcommand. A
//! delete of a group records each item under it. `move`, `scale`, and
//! `rotate` change no coordinates of a group, so they record none. A change of a paint (`CANVAS paint configure`) names no
//! item.
//!
//! A command that fails after it changed some of its items records these
//! items: `history.differs` finds them.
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
/// change, found before it runs: a delete takes its items away. `gone`
/// is the group that `group ungroup` deletes.
const Plan = struct { items: []*ItemT, kind: Kind, text: bool = false, gone: ?*ItemT = null };

fn plan(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Plan {
    const sub = try it.str(argv[1]);
    const args = argv[2..];
    const eql = std.mem.eql;
    if (eql(u8, sub, "delete")) {
        var all: std.ArrayList(*ItemT) = .empty;
        for (args) |v| for (try search.matching(w, it, v)) |item| if (!item.deleted) try all.append(it.alloc(), item);
        const d = canvas.dataOf(w);
        if (d.parents.count() == 0) return .{ .items = all.items, .kind = .delete };
        // Each item one time, for each TAGORID that has it or a group
        // above it.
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
    if (eql(u8, sub, "move") or eql(u8, sub, "moveto") or eql(u8, sub, "scale") or eql(u8, sub, "rotate")) return try one(w, it, args[0], .coords);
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
    if (eql(u8, sub, "layer")) {
        // An item leaves its group. The history records no layer.
        if (args.len != 3 or !eql(u8, try it.str(args[0]), "set")) return null;
        return .{ .items = try groups.removed(w, it, args[1]), .kind = .group };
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
    if (eql(u8, sub, "path")) {
        if (args.len < 2 or !eql(u8, try it.str(args[0]), "reverse")) return null;
        return try one(w, it, args[1], .coords);
    }
    return null;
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
        if (hist) try history.reserve(w, it, 1);
        const end = d.next_id;
        const r = inner(w, it, argv) catch |e| {
            created(w, it, end, hist);
            return e;
        };
        // An item that comes back with its old id.
        if (r) |v| if (it.int(v)) |id| {
            if (id < end) record(w, @intCast(id), .create);
        } else |_| {};
        created(w, it, end, hist);
        return r;
    }
    if (std.mem.eql(u8, sub, "bulk") and argv.len >= 4) {
        const what = try it.str(argv[2]);
        if (std.mem.eql(u8, what, "create")) {
            // An item has two coordinates or more.
            if (hist and argv.len >= 5) try history.reserve(w, it, if (it.list(argv[4])) |l| l.len / 2 else |_| 0);
            const end = d.next_id;
            defer created(w, it, end, hist);
            return inner(w, it, argv);
        }
        if (!std.mem.eql(u8, what, "configure")) return inner(w, it, argv);
        const vals = try it.list(argv[3]);
        const nums = try it.alloc().alloc(u32, vals.len);
        for (vals, nums) |v, *n| {
            // INNER gives the error of a bad id.
            n.* = if (it.int(v)) |x| std.math.cast(u32, x) orelse 0 else |_| 0;
        }
        const list = try history.begin(w, it, nums, false, hist);
        const r = inner(w, it, argv) catch |e| {
            failed(w, it, list, .config, hist);
            return e;
        };
        for (nums) |n| record(w, n, .config);
        if (hist) history.commit(w, it, list, false);
        return r;
    }
    var p = try plan(w, it, argv);
    if (p) |*pl| if (pl.kind == .coords) {
        var n: usize = 0;
        for (pl.items) |item| if (item.type != .group) {
            n += 1;
        };
        if (n < pl.items.len) {
            const kept = try it.alloc().alloc(*ItemT, n);
            n = 0;
            for (pl.items) |item| if (item.type != .group) {
                kept[n] = item;
                n += 1;
            };
            pl.items = kept;
        }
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
    // The groups before a raise or a lower, which can change them.
    var up: []u32 = &.{};
    if (p) |pl| if (pl.kind == .order and d.parents.count() > 0) {
        up = try it.alloc().alloc(u32, pl.items.len);
        for (pl.items, up) |item, *u| u.* = groups.parentId(d, item);
    };
    const placed = if (p) |pl| pl.kind == .order or pl.kind == .group or pl.kind == .delete else false;
    const list = try history.begin(w, it, ids, placed, hist);
    const r = inner(w, it, argv) catch |e| {
        const any = history.differs(w, list, placed);
        if (any) {
            // The ids of `list` are in the order of `ids`, each one once.
            var n: usize = 0;
            for (ids, kinds, 0..) |id, k, i| {
                if (n == list.len or list[n].id != id) continue;
                if (list[n].changed) recordOne(w, id, k, if (up.len > 0) up[i] else null);
                n += 1;
            }
        }
        if (hist) if (any) history.commit(w, it, list, placed) else history.drop(w, list);
        return e;
    };
    for (ids, kinds, 0..) |id, k, i| recordOne(w, id, k, if (up.len > 0) up[i] else null);
    if (hist) history.commit(w, it, list, placed);
    return r;
}

/// Records a change of ID, and `group` too when `up`, its group before a
/// raise or a lower, is not the one of now.
fn recordOne(w: *Widget, id: u32, kind: Kind, up: ?u32) void {
    record(w, id, kind);
    if (up) |u| if (u != canvas.dataOf(w).parents.get(id) orelse 0) record(w, id, .group);
}

/// Records the items that a failed `bulk configure` changed.
fn failed(w: *Widget, it: *ztcl.Interp, list: []history.Before, kind: Kind, hist: bool) void {
    const any = history.differs(w, list, false);
    if (any) for (list) |b| if (b.changed) record(w, b.id, kind);
    if (hist) if (any) history.commit(w, it, list, false) else history.drop(w, list);
}

/// Records the new items from the id `first` on.
fn created(w: *Widget, it: *ztcl.Interp, first: u32, hist: bool) void {
    const d = canvas.dataOf(w);
    if (d.changes.on) for (first..d.next_id) |id| {
        if (d.store.get(@intCast(id)) != null) record(w, @intCast(id), .create);
    };
    if (hist) history.created(w, it, first, d.next_id);
}
