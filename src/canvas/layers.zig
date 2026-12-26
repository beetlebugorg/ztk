//! The layers of a canvas (ztk#1245, ticket B5 of docs/dev/canvas-scene.md):
//! `CANVAS layer`.
//!
//! A layer is no item: it has a name, no id, and no tags. Each item keeps
//! the id of its layer (`ItemT.pos.layer`), and the display order (`order.zig`)
//! stays sorted by the rank of the layers, from the bottom: the order of
//! Tk holds inside each layer. So each pass over the order, the paint,
//! `find`, the hit tests, and the export, sees the layers in order with no
//! change.
//!
//! A canvas starts with the layer `default` (id 0) and no `Set`: the first
//! change of a layer makes it. Then:
//!
//! - A new layer becomes the current one, and a new item goes to the top
//!   of the current layer (`placeNew`).
//! - `raise` and `lower` with no reference move an item to the top or the
//!   bottom of its own layer, and with a reference in another layer the
//!   item goes into that layer (`adopt`, then `sortItems`).
//! - A move, a delete with `-into`, or `set` changes the layers of items
//!   or the ranks, and a stable sort by rank (`sortItems`) puts the order
//!   back.
//! - An item of a layer with `-visible 0` is hidden for each command, as
//!   with `-state hidden` (`search.effState`). An item of a layer with
//!   `-locked 1` is not picked and gets no events, as with `-state
//!   disabled`, but it draws as `normal` (`locked`).
//! - An item of a layer with `-space screen` (ztk#1266) has its
//!   coordinates in window pixels: the view does not zoom or scroll it.
//!   It paints over the items of the canvas each frame (`paintScreen` of
//!   canvas.zig), the hit tests try it first at the window point, and the
//!   snap takes no target from it (`onScreen`).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const groups = @import("groups.zig");
const search = @import("search.zig");
const extent = @import("extent.zig");
const options = @import("../options.zig");
const Value = ztcl.Value;
const ItemT = canvas.ItemT;

pub const Layer = struct {
    id: u8,
    name: []u8,
    visible: bool = true,
    locked: bool = false,
    /// `-space screen`: the coordinates of the items are window pixels,
    /// with no zoom and no scroll (ztk#1266).
    screen: bool = false,
};

pub const Set = struct {
    /// The layers from the bottom.
    list: std.ArrayListUnmanaged(Layer) = .empty,
    /// By layer id: the place in `list`, and the flags. A free id has the
    /// rank `none`.
    rank: std.ArrayListUnmanaged(u16) = .empty,
    hidden: std.ArrayListUnmanaged(bool) = .empty,
    lock: std.ArrayListUnmanaged(bool) = .empty,
    screen: std.ArrayListUnmanaged(bool) = .empty,
    /// By layer id: the count of `layer create` before the layer. An id
    /// that a new layer uses again has another serial (`history.zig`).
    serial: std.ArrayListUnmanaged(u32) = .empty,
    made: u32 = 0,
    /// A layer has `-space screen`.
    any_screen: bool = false,
    current: u8 = 0,

    const none = std.math.maxInt(u16);
    /// `ItemT.pos.layer` is one byte.
    pub const max = 256;

    fn find(s: *const Set, name: []const u8) ?usize {
        for (s.list.items, 0..) |l, i| if (std.mem.eql(u8, l.name, name)) return i;
        return null;
    }

    /// The tables by id again after a change of the list.
    fn index(s: *Set) void {
        @memset(s.rank.items, none);
        for (s.list.items, 0..) |l, i| {
            s.rank.items[l.id] = @intCast(i);
            s.hidden.items[l.id] = !l.visible;
            s.lock.items[l.id] = l.locked;
            s.screen.items[l.id] = l.screen;
        }
        s.any_screen = false;
        for (s.list.items) |l| s.any_screen = s.any_screen or l.screen;
    }

    fn newId(s: *Set, gpa: std.mem.Allocator) !u8 {
        for (s.rank.items, s.serial.items, 0..) |r, *n, i| if (r == none) {
            s.made += 1;
            n.* = s.made;
            return @intCast(i);
        };
        if (s.rank.items.len >= max) return error.TooMany;
        const n = s.rank.items.len + 1;
        try s.rank.ensureTotalCapacity(gpa, n);
        try s.hidden.ensureTotalCapacity(gpa, n);
        try s.lock.ensureTotalCapacity(gpa, n);
        try s.screen.ensureTotalCapacity(gpa, n);
        try s.serial.ensureTotalCapacity(gpa, n);
        s.made += 1;
        s.rank.appendAssumeCapacity(none);
        s.hidden.appendAssumeCapacity(false);
        s.lock.appendAssumeCapacity(false);
        s.screen.appendAssumeCapacity(false);
        s.serial.appendAssumeCapacity(s.made);
        return @intCast(s.rank.items.len - 1);
    }

    pub fn deinit(s: *Set, gpa: std.mem.Allocator) void {
        for (s.list.items) |l| gpa.free(l.name);
        s.list.deinit(gpa);
        s.rank.deinit(gpa);
        s.hidden.deinit(gpa);
        s.lock.deinit(gpa);
        s.screen.deinit(gpa);
        s.serial.deinit(gpa);
    }
};

/// A copy of the layers for the history of the canvas (`history.zig`).
pub const Table = struct {
    list: []Layer,
    current: u8,

    /// The layers of now. A canvas with no `Set` has the layer `default`.
    pub fn of(w: *const Widget) !Table {
        const gpa = w.app.gpa;
        const one = [_]Layer{.{ .id = 0, .name = @constCast("default") }};
        const s = canvas.dataOf(w).layers;
        const from: []const Layer = if (s) |x| x.list.items else &one;
        return .{ .list = try copy(gpa, from), .current = if (s) |x| x.current else 0 };
    }

    fn copy(gpa: std.mem.Allocator, from: []const Layer) ![]Layer {
        const out = try gpa.alloc(Layer, from.len);
        errdefer gpa.free(out);
        var n: usize = 0;
        errdefer for (out[0..n]) |l| gpa.free(l.name);
        for (from, out) |l, *o| {
            o.* = l;
            o.name = try gpa.dupe(u8, l.name);
            n += 1;
        }
        return out;
    }

    pub fn deinit(t: Table, gpa: std.mem.Allocator) void {
        for (t.list) |l| gpa.free(l.name);
        gpa.free(t.list);
    }

    /// The same layers in the same order. The current layer does not count.
    pub fn eql(a: Table, b: Table) bool {
        return sameList(a.list, b.list);
    }

    /// True when the canvas has these layers now.
    pub fn same(t: Table, w: *const Widget) bool {
        if (canvas.dataOf(w).layers) |s| return sameList(t.list, s.list.items);
        return t.list.len == 1 and t.list[0].id == 0 and std.mem.eql(u8, t.list[0].name, "default");
    }

    fn sameList(a: []const Layer, b: []const Layer) bool {
        if (a.len != b.len) return false;
        for (a, b) |x, y| {
            if (x.id != y.id or x.visible != y.visible or x.locked != y.locked or x.screen != y.screen) return false;
            if (!std.mem.eql(u8, x.name, y.name)) return false;
        }
        return true;
    }

    /// The name of the layer `id`, or an empty text.
    pub fn nameOf(t: Table, id: u8) []const u8 {
        for (t.list) |l| if (l.id == id) return l.name;
        return "";
    }

    /// The list `NAME OPTIONS NAME OPTIONS ...` for `history get`.
    pub fn value(t: Table, it: *ztcl.Interp) ztcl.Error!Value {
        const a = it.alloc();
        const out = try a.alloc(Value, 2 * t.list.len);
        for (t.list, 0..) |l, i| {
            out[2 * i] = .{ .str = try a.dupe(u8, l.name) };
            out[2 * i + 1] = try optsValue(it, l);
        }
        return ztcl.value.wrapList(a, out);
    }
};

/// Puts back the layers of TO, after a step that went from TO to FROM.
/// The current layer changes only when the step changed it, or when it is
/// gone: a user who picked another layer keeps it. An item of a layer that
/// is gone goes to the current layer until the history gives it its own.
pub fn restore(w: *Widget, from: Table, to: Table) !void {
    if (from.eql(to)) return;
    const s = try setOf(w);
    const gpa = w.app.gpa;
    var top: usize = 0;
    for (to.list) |l| top = @max(top, l.id);
    while (s.rank.items.len <= top) _ = s.newId(gpa) catch |e| switch (e) {
        error.TooMany => unreachable,
        error.OutOfMemory => return error.OutOfMemory,
    };
    const list = try Table.copy(gpa, to.list);
    for (s.list.items) |l| gpa.free(l.name);
    s.list.deinit(gpa);
    s.list = .fromOwnedSlice(list);
    s.index();
    if (from.current != to.current or s.rank.items[s.current] == Set.none) s.current = to.current;
    if (s.rank.items[s.current] == Set.none) s.current = list[list.len - 1].id;
    var it = canvas.dataOf(w).order.iterator();
    while (it.next()) |x| if (s.rank.items[x.pos.layer] == Set.none) {
        x.pos.layer = s.current;
    };
    touchAll(w);
    canvas.changed(w);
}

/// Puts `item` in the layer `id` and leaves its place in the order.
pub fn put(w: *Widget, item: *ItemT, id: u8) void {
    const s = canvas.dataOf(w).layers orelse return;
    if (item.pos.layer == id or id >= s.rank.items.len or s.rank.items[id] == Set.none) return;
    item.pos.layer = id;
    extent.markStale(w, item);
}

/// True when the layer of `item` is hidden.
pub fn hidden(w: *const Widget, item: *const ItemT) bool {
    const s = canvas.dataOf(w).layers orelse return false;
    return s.hidden.items[item.pos.layer];
}

/// True when the layer of `item` is locked: no pick and no events.
pub fn locked(w: *const Widget, item: *const ItemT) bool {
    const s = canvas.dataOf(w).layers orelse return false;
    return s.lock.items[item.pos.layer];
}

/// True when `item` is in a layer with `-space screen`.
pub fn onScreen(w: *const Widget, item: *const ItemT) bool {
    const s = canvas.dataOf(w).layers orelse return false;
    return s.any_screen and s.screen.items[item.pos.layer];
}

/// True when a layer has `-space screen`.
pub fn anyScreen(w: *const Widget) bool {
    const s = canvas.dataOf(w).layers orelse return false;
    return s.any_screen;
}

/// The set of the canvas, made with the layer `default` at the first need.
fn setOf(w: *Widget) !*Set {
    const d = canvas.dataOf(w);
    if (d.layers) |s| return s;
    const gpa = w.app.gpa;
    const s = try gpa.create(Set);
    errdefer gpa.destroy(s);
    s.* = .{};
    errdefer s.deinit(gpa);
    const name = try gpa.dupe(u8, "default");
    errdefer gpa.free(name);
    try s.list.append(gpa, .{ .id = 0, .name = name });
    try s.rank.append(gpa, 0);
    try s.hidden.append(gpa, false);
    try s.lock.append(gpa, false);
    try s.screen.append(gpa, false);
    try s.serial.append(gpa, 0);
    d.layers = s;
    return s;
}

pub fn deinit(w: *Widget) void {
    const d = canvas.dataOf(w);
    const s = d.layers orelse return;
    s.deinit(w.app.gpa);
    w.app.gpa.destroy(s);
    d.layers = null;
}

/// A new item, just appended to the order: it takes the current layer
/// and goes to the top of it.
pub fn placeNew(w: *Widget, item: *ItemT) !void {
    const s = canvas.dataOf(w).layers orelse return;
    item.pos.layer = s.current;
    const r = s.rank.items[s.current];
    if (r == s.list.items.len - 1) return;
    // The top item of the layers up to the current one.
    const d = canvas.dataOf(w);
    var it = d.order.reverse();
    var under: ?*ItemT = null;
    while (it.next()) |x| {
        if (x == item) continue;
        if (s.rank.items[x.pos.layer] <= r) {
            under = x;
            break;
        }
    }
    const gpa = w.app.gpa;
    try d.order.reserve(gpa);
    d.order.remove(gpa, item);
    const res = if (under) |u| d.order.insertNext(gpa, u, item, true) else d.order.prepend(gpa, item);
    res catch unreachable;
}

/// True when the canvas has a layer with this id.
pub fn exists(w: *const Widget, id: u8) bool {
    const s = canvas.dataOf(w).layers orelse return id == 0;
    return id < s.rank.items.len and s.rank.items[id] != Set.none;
}

/// The serial of the layer `id`, or 0 for the first layer.
pub fn serialOf(w: *const Widget, id: u8) u32 {
    const s = canvas.dataOf(w).layers orelse return 0;
    return s.serial.items[id];
}

const UpTo = struct {
    rank: []const u16,
    /// One more than the rank of the top layer.
    end: u16,

    fn holds(c: UpTo, x: *const ItemT) bool {
        groups.count(1);
        return c.rank[x.pos.layer] < c.end;
    }
};

/// The top item of the layer `id` and of the layers below it, or null.
/// The order is sorted by layer, so this is a binary search.
pub fn topUpTo(w: *Widget, id: u8) ?*ItemT {
    const d = canvas.dataOf(w);
    const s = d.layers orelse {
        var it = d.order.reverse();
        return it.next();
    };
    return d.order.lastOfPrefix(UpTo{ .rank = s.rank.items, .end = s.rank.items[id] + 1 }, UpTo.holds);
}

/// The top item of the layers below the layer `id`, or null.
pub fn underOf(w: *Widget, id: u8) ?*ItemT {
    const d = canvas.dataOf(w);
    const s = d.layers orelse return null;
    return d.order.lastOfPrefix(UpTo{ .rank = s.rank.items, .end = s.rank.items[id] }, UpTo.holds);
}

/// The top item (`up`) or the bottom item of the layer `id`, or null.
pub fn edgeOf(w: *Widget, id: u8, up: bool) ?*ItemT {
    const d = canvas.dataOf(w);
    if (up) {
        var it = d.order.reverse();
        while (it.next()) |x| if (x.pos.layer == id) return x;
    } else {
        var it = d.order.iterator();
        while (it.next()) |x| if (x.pos.layer == id) return x;
    }
    return null;
}

/// The items with the `moving` flag go into the layer of `ref`.
pub fn adopt(w: *Widget, ref: *const ItemT) void {
    var it = canvas.dataOf(w).order.iterator();
    while (it.next()) |x| if (x.moving) {
        x.pos.layer = ref.pos.layer;
    };
}

/// Sorts the order by the rank of the layers, keeping the order inside
/// each layer.
pub fn sortItems(w: *Widget) !void {
    const d = canvas.dataOf(w);
    if (d.layers == null) return;
    const gpa = w.app.gpa;
    const all = try d.order.toSlice(gpa);
    defer gpa.free(all);
    const moved = sortSlice(w, all);
    d.order.rebuild(gpa, all);
    if (moved) @import("along.zig").sorted(w);
}

/// Sorts `all` by the rank of the layers, as `sortItems` does.
/// Gives true when an item moved.
pub fn sortSlice(w: *Widget, all: []*ItemT) bool {
    const s = canvas.dataOf(w).layers orelse return false;
    const C = struct {
        rank: []const u16,
        fn less(c: @This(), a: *ItemT, b: *ItemT) bool {
            return c.rank[a.pos.layer] < c.rank[b.pos.layer];
        }
    };
    if (std.sort.isSorted(*ItemT, all, C{ .rank = s.rank.items }, C.less)) return false;
    // std.mem.sort is stable.
    std.mem.sort(*ItemT, all, C{ .rank = s.rank.items }, C.less);
    return true;
}

/// Marks each item of the layer `id` for a new paint and a new box.
fn touchLayer(w: *Widget, id: u8) void {
    var it = canvas.dataOf(w).order.iterator();
    while (it.next()) |x| if (x.pos.layer == id) extent.markStale(w, x);
    canvas.changed(w);
}

const subs = "create, configure, cget, current, delete, items, move, names, of, rename, or set";
const opt_names = "-locked, -space, or -visible";

fn layerArg(s: *Set, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const name = try it.str(v);
    return s.find(name) orelse it.fail("layer \"{s}\" doesn't exist", .{name});
}

fn boolArg(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const t = try it.str(v);
    return options.parseBool(t) orelse it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
}

/// The values of the options of a layer. A null keeps the value.
const Opts = struct { visible: ?bool = null, locked: ?bool = null, screen: ?bool = null };

/// Reads the options of a layer from `pairs`. It changes no layer, so an
/// error leaves each one as it is.
fn readOpts(it: *ztcl.Interp, pairs: []const Value) ztcl.Error!Opts {
    if (pairs.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(pairs[pairs.len - 1])});
    var o: Opts = .{};
    var k: usize = 0;
    while (k < pairs.len) : (k += 2) {
        const opt = try it.str(pairs[k]);
        if (std.mem.eql(u8, opt, "-visible")) {
            o.visible = try boolArg(it, pairs[k + 1]);
        } else if (std.mem.eql(u8, opt, "-locked")) {
            o.locked = try boolArg(it, pairs[k + 1]);
        } else if (std.mem.eql(u8, opt, "-space")) {
            const t = try it.str(pairs[k + 1]);
            o.screen = if (std.mem.eql(u8, t, "screen")) true else if (std.mem.eql(u8, t, "canvas")) false else return it.fail("bad space \"{s}\": must be canvas or screen", .{t});
        } else return it.fail("bad option \"{s}\": must be " ++ opt_names, .{opt});
    }
    return o;
}

/// Sets the options of the layer at `i`.
fn setOpts(w: *Widget, s: *Set, i: usize, o: Opts) void {
    const l = &s.list.items[i];
    const id = l.id;
    const paints = (o.visible orelse l.visible) != l.visible or (o.screen orelse l.screen) != l.screen;
    if (o.visible) |v| l.visible = v;
    if (o.locked) |v| l.locked = v;
    if (o.screen) |v| l.screen = v;
    s.index();
    if (paints) touchLayer(w, id);
}

fn optValue(it: *ztcl.Interp, l: Layer, opt: []const u8) ztcl.Error!Value {
    if (std.mem.eql(u8, opt, "-visible")) return .{ .int = @intFromBool(l.visible) };
    if (std.mem.eql(u8, opt, "-locked")) return .{ .int = @intFromBool(l.locked) };
    if (std.mem.eql(u8, opt, "-space")) return .{ .str = if (l.screen) "screen" else "canvas" };
    return it.fail("bad option \"{s}\": must be " ++ opt_names, .{opt});
}

/// Each option of a layer with its value.
fn optsValue(it: *ztcl.Interp, l: Layer) ztcl.Error!Value {
    const a = it.alloc();
    return ztcl.value.wrapList(a, try a.dupe(Value, &.{ .{ .str = "-locked" }, try optValue(it, l, "-locked"), .{ .str = "-space" }, try optValue(it, l, "-space"), .{ .str = "-visible" }, try optValue(it, l, "-visible") }));
}

/// True when `CANVAS layer` with these words can change a layer.
pub fn changes(it: *ztcl.Interp, args: []const Value) ztcl.Error!bool {
    if (args.len < 2) return false;
    const sub = try it.str(args[0]);
    if (std.mem.eql(u8, sub, "configure")) return args.len >= 4;
    for ([_][]const u8{ "create", "delete", "move", "rename", "set" }) |n| if (std.mem.eql(u8, sub, n)) return true;
    return false;
}

/// The items that `CANVAS layer` with these words moves or deletes.
/// Words with an error give no item: the command gives its error.
pub fn itemsOf(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error![]*ItemT {
    if (args.len < 2) return &.{};
    const sub = try it.str(args[0]);
    if (std.mem.eql(u8, sub, "set")) return search.matching(w, it, args[1]);
    const s = canvas.dataOf(w).layers orelse return &.{};
    if (!std.mem.eql(u8, sub, "delete") or s.list.items.len == 1) return &.{};
    const id = s.list.items[s.find(try it.str(args[1])) orelse return &.{}].id;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    var iter = canvas.dataOf(w).order.iterator();
    while (iter.next()) |x| if (x.pos.layer == id) try out.append(it.alloc(), x);
    return out.items;
}

/// `CANVAS layer SUBCOMMAND ?arg ...?`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer subcommand ?arg ...?\"", .{w.path});
    const sub = try it.str(args[0]);
    const rest = args[1..];
    const gpa = w.app.gpa;
    const a = it.alloc();
    const d = canvas.dataOf(w);
    // The commands that only read need no set.
    if (std.mem.eql(u8, sub, "names")) {
        if (rest.len != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer names\"", .{w.path});
        const s = d.layers orelse return .{ .str = "default" };
        const out = try a.alloc(Value, s.list.items.len);
        for (s.list.items, out) |l, *o| o.* = .{ .str = try a.dupe(u8, l.name) };
        return ztcl.value.wrapList(a, out);
    }
    const s = setOf(w) catch return error.OutOfMemory;
    if (std.mem.eql(u8, sub, "create")) {
        if (rest.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer create name ?-above layer? ?-below layer? ?option value ...?\"", .{w.path});
        const name = try it.str(rest[0]);
        if (name.len == 0) return it.fail("a layer needs a name", .{});
        if (s.find(name) != null) return it.fail("layer \"{s}\" already exists", .{name});
        var at: usize = s.list.items.len;
        var pairs: std.ArrayListUnmanaged(Value) = .empty;
        var k: usize = 1;
        while (k < rest.len) : (k += 2) {
            const opt = try it.str(rest[k]);
            if (k + 1 >= rest.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{opt});
            if (std.mem.eql(u8, opt, "-above")) {
                at = try layerArg(s, it, rest[k + 1]) + 1;
            } else if (std.mem.eql(u8, opt, "-below")) {
                at = try layerArg(s, it, rest[k + 1]);
            } else {
                if (!std.mem.eql(u8, opt, "-visible") and !std.mem.eql(u8, opt, "-locked") and !std.mem.eql(u8, opt, "-space")) return it.fail("bad option \"{s}\": must be -above, -below, " ++ opt_names, .{opt});
                try pairs.appendSlice(a, rest[k .. k + 2]);
            }
        }
        const set = try readOpts(it, pairs.items);
        const id = s.newId(gpa) catch |e| return if (e == error.TooMany) it.fail("too many layers: a canvas has at most 256", .{}) else error.OutOfMemory;
        const own = try gpa.dupe(u8, name);
        s.list.insert(gpa, at, .{ .id = id, .name = own }) catch {
            gpa.free(own);
            return error.OutOfMemory;
        };
        s.index();
        // The ranks of the layers above moved; the order stays sorted.
        // The new layer takes the new items.
        s.current = id;
        setOpts(w, s, at, set);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (rest.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer configure name ?option value ...?\"", .{w.path});
        const i = try layerArg(s, it, rest[0]);
        const l = s.list.items[i];
        if (rest.len == 1) return optsValue(it, l);
        if (rest.len == 2) return optValue(it, l, try it.str(rest[1]));
        setOpts(w, s, i, try readOpts(it, rest[1..]));
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "cget")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer cget name option\"", .{w.path});
        return optValue(it, s.list.items[try layerArg(s, it, rest[0])], try it.str(rest[1]));
    }
    if (std.mem.eql(u8, sub, "current")) {
        if (rest.len > 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer current ?name?\"", .{w.path});
        if (rest.len == 1) s.current = s.list.items[try layerArg(s, it, rest[0])].id;
        return .{ .str = try a.dupe(u8, s.list.items[s.rank.items[s.current]].name) };
    }
    if (std.mem.eql(u8, sub, "move")) {
        if (rest.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer move name above|below other\"", .{w.path});
        const i = try layerArg(s, it, rest[0]);
        const where = try it.str(rest[1]);
        const up = std.mem.eql(u8, where, "above");
        if (!up and !std.mem.eql(u8, where, "below")) return it.fail("bad place \"{s}\": must be above or below", .{where});
        const j = try layerArg(s, it, rest[2]);
        if (i == j) return Value.empty;
        const l = s.list.orderedRemove(i);
        const jj = if (j > i) j - 1 else j;
        s.list.insertAssumeCapacity(if (up) jj + 1 else jj, l);
        s.index();
        try sortItems(w);
        canvas.changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "rename")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer rename name newName\"", .{w.path});
        const i = try layerArg(s, it, rest[0]);
        const new = try it.str(rest[1]);
        if (new.len == 0) return it.fail("a layer needs a name", .{});
        if (s.find(new)) |k| {
            if (k == i) return Value.empty;
            return it.fail("layer \"{s}\" already exists", .{new});
        }
        const own = try gpa.dupe(u8, new);
        gpa.free(s.list.items[i].name);
        s.list.items[i].name = own;
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "delete")) {
        if (rest.len != 1 and rest.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer delete name ?-into other?\"", .{w.path});
        const i = try layerArg(s, it, rest[0]);
        var into: ?usize = null;
        if (rest.len == 3) {
            const opt = try it.str(rest[1]);
            if (!std.mem.eql(u8, opt, "-into")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -into", .{opt});
            into = try layerArg(s, it, rest[2]);
            if (into.? == i) return it.fail("a layer can't go into itself", .{});
        }
        if (s.list.items.len == 1) return it.fail("can't delete the only layer", .{});
        const id = s.list.items[i].id;
        if (into) |j| {
            // The items go to the top of the other layer, in their order.
            const to = s.list.items[j].id;
            var iter = d.order.iterator();
            while (iter.next()) |x| if (x.pos.layer == id) {
                x.pos.layer = to;
            };
        } else {
            var doomed: std.ArrayListUnmanaged(*ItemT) = .empty;
            defer doomed.deinit(gpa);
            var iter = d.order.iterator();
            while (iter.next()) |x| if (x.pos.layer == id) try doomed.append(gpa, x);
            for (doomed.items) |x| if (!x.deleted) {
                x.deleted = true;
                @import("create.zig").deleteItem(w, x);
            };
        }
        const l = s.list.orderedRemove(i);
        gpa.free(l.name);
        s.index();
        if (s.current == id) s.current = s.list.items[s.list.items.len - 1].id;
        if (into) |j| {
            _ = j;
            try sortItems(w);
            touchAll(w);
        }
        canvas.changed(w);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "of")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer of tagOrId\"", .{w.path});
        const item = (try search.first(w, it, rest[0])) orelse return Value.empty;
        return .{ .str = try a.dupe(u8, s.list.items[s.rank.items[item.pos.layer]].name) };
    }
    if (std.mem.eql(u8, sub, "items")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer items name\"", .{w.path});
        const id = s.list.items[try layerArg(s, it, rest[0])].id;
        var out: std.ArrayListUnmanaged(*ItemT) = .empty;
        var iter = d.order.iterator();
        while (iter.next()) |x| if (x.pos.layer == id) try out.append(a, x);
        return search.idsValue(it, out.items);
    }
    if (std.mem.eql(u8, sub, "set")) {
        if (rest.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} layer set tagOrId name\"", .{w.path});
        const list = try search.matching(w, it, rest[0]);
        const id = s.list.items[try layerArg(s, it, rest[1])].id;
        if (list.len == 0) return Value.empty;
        if (d.parents.count() > 0) {
            // An item leaves its group, and a group moves with its items.
            try groups.toLayer(w, it, list, id);
            canvas.changed(w);
            return Value.empty;
        }
        // The items leave their places and go to the top of the layer,
        // in their display order.
        try search.sortByOrder(d, a, list);
        const all = try d.order.toSlice(gpa);
        defer gpa.free(all);
        for (list) |x| x.moving = true;
        var out: std.ArrayListUnmanaged(*ItemT) = .empty;
        defer out.deinit(gpa);
        for (all) |x| if (!x.moving) try out.append(gpa, x);
        for (list) |x| {
            x.moving = false;
            x.pos.layer = id;
            try out.append(gpa, x);
            extent.markStale(w, x);
        }
        d.order.rebuild(gpa, out.items);
        try sortItems(w);
        canvas.changed(w);
        return Value.empty;
    }
    return it.fail("bad layer subcommand \"{s}\": must be " ++ subs, .{sub});
}

/// Marks each item for a new paint and a new box.
fn touchAll(w: *Widget) void {
    var it = canvas.dataOf(w).order.iterator();
    while (it.next()) |x| extent.markStale(w, x);
}
