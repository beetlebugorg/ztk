//! The groups of a canvas (ztk#1243, ticket B3 of docs/dev/canvas-scene.md):
//! `create group`, `-parent GROUP` of `create`, and `CANVAS group`.
//!
//! A group is an item with an id, tags, and a state, and with no
//! coordinates and no box. `Data.parents` maps the id of each item in a
//! group to the id of that group. The map is empty for a canvas with no
//! item in a group, and each path of the Tk commands then runs as before.
//!
//! The display order (`order.zig`) holds the tree: it is the depth-first
//! order, with a group just before its items. So an item and all that is
//! under it are one run of the order, and all of a run is in one layer.
//! No other data keeps the tree. These facts follow:
//!
//! - The first item after a group is in it, or the group is empty.
//! - `lastOf` finds the end of a run with a binary search over the
//!   order: "is under this group" holds for a run and then never again.
//! - A walk of the tree is a loop over the run, and a walk to the top is
//!   a loop over `Data.parents`. Nothing recurses, so the depth of the
//!   tree does not use the stack.
//!
//! `move` puts one run at a new place, in the same or another parent. A
//! run of at most 256 items moves item by item (`Order.reserve` holds
//! the memory of the one split that this can need), and a longer run
//! moves with a rotation of the whole list. `moveSet` does this for many
//! items in the order that keeps their display order.
//!
//! An item that matches a TAGORID and is under another match moves with
//! that one, and does not move on its own (`tops`). Without this rule,
//! `group add G all` makes the tree flat.
//!
//! The groups have at most `max_levels` levels. So the work of a walk up,
//! and of the moves of groups that hold each other, has a bound for each
//! item. A command spends compute units for the runs that it moves.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const search = @import("search.zig");
const along = @import("along.zig");
const extent = @import("extent.zig");
const layers = @import("layers.zig");
const options = @import("../options.zig");
const items = @import("items.zig");
const Value = ztcl.Value;
const Data = canvas.Data;
const ItemT = canvas.ItemT;

/// The most groups that hold each other.
pub const max_levels = 1_000;

/// The steps of this file, for the tests.
pub var work: u64 = 0;

pub fn count(n: usize) void {
    if (@import("builtin").is_test) work += n;
}

// ---- The tree ----

/// The id of the group of `item`, or 0 for the top.
pub fn parentId(d: *const Data, item: *const ItemT) u32 {
    return d.parents.get(item.id) orelse 0;
}

/// The group of `item`, or null at the top.
pub fn parentOf(d: *const Data, item: *const ItemT) ?*ItemT {
    return d.store.get(d.parents.get(item.id) orelse return null);
}

/// The top group above `item`, or `item` with no group.
pub fn topOf(d: *const Data, item: *ItemT) *ItemT {
    var x = item;
    while (parentOf(d, x)) |p| {
        count(1);
        x = p;
    }
    return x;
}

/// True when `item` is in the group `g`, or in a group that is under it.
pub fn isUnder(d: *const Data, item: *const ItemT, g: *const ItemT) bool {
    var id = item.id;
    while (d.parents.get(id)) |p| {
        count(1);
        if (p == g.id) return true;
        id = p;
    }
    return false;
}

const Under = struct {
    d: *const Data,
    g: *const ItemT,

    fn holds(c: Under, item: *const ItemT) bool {
        return item == c.g or isUnder(c.d, item, c.g);
    }
};

/// True when `item` is a group with an item in it.
pub fn holdsAny(d: *const Data, item: *const ItemT) bool {
    if (item.type != .group or d.parents.count() == 0) return false;
    const next = d.order.above(item) orelse return false;
    return parentId(d, next) == item.id;
}

/// The last item of the run of `item`: `item` itself when it holds none.
pub fn lastOf(d: *const Data, item: *ItemT) *ItemT {
    if (!holdsAny(d, item)) return item;
    return d.order.lastWhere(item, Under{ .d = d, .g = item }, Under.holds);
}

/// The child of `parent` (null: the top) that is `item` or holds it, or
/// null when `item` is not under `parent`.
pub fn childHolding(d: *const Data, parent: ?*const ItemT, item: *ItemT) ?*ItemT {
    var x = item;
    while (true) {
        count(1);
        const p = parentOf(d, x);
        if (p == parent) return x;
        x = p orelse return null;
    }
}

/// The sibling just below `item`, or null for the first one.
pub fn prevSibling(d: *const Data, item: *ItemT) ?*ItemT {
    const p = parentOf(d, item);
    const b = d.order.below(item) orelse return null;
    if (b == p) return null;
    return childHolding(d, p, b);
}

/// `item` and each item under it, in display order.
pub fn run(d: *const Data, a: std.mem.Allocator, item: *ItemT) ![]*ItemT {
    const last = lastOf(d, item);
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    errdefer out.deinit(a);
    var it = d.order.iteratorFrom(item);
    while (it.next()) |x| {
        count(1);
        try out.append(a, x);
        if (x == last) break;
    }
    return out.toOwnedSlice(a);
}

/// `list` (in display order) with the items under each of its groups,
/// each item once, in display order.
pub fn expand(d: *const Data, a: std.mem.Allocator, list: []*ItemT) ![]*ItemT {
    if (d.parents.count() == 0) return list;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    var end: ?u64 = null;
    for (list) |x| {
        if (end) |e| if (d.order.key(x) <= e) continue;
        if (x.type == .group) {
            try out.appendSlice(a, try run(d, a, x));
        } else try out.append(a, x);
        end = d.order.key(out.items[out.items.len - 1]);
    }
    return out.items;
}

/// The items of `list` (in display order) that are under no other item
/// of it.
pub fn tops(d: *const Data, a: std.mem.Allocator, list: []*ItemT) ![]*ItemT {
    if (d.parents.count() == 0) return list;
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    var end: ?u64 = null;
    for (list) |x| {
        if (end) |e| if (d.order.key(x) <= e) continue;
        try out.append(a, x);
        end = d.order.key(lastOf(d, x));
    }
    return out.items;
}

/// `list` with no group.
pub fn leaves(a: std.mem.Allocator, list: []*ItemT) ![]*ItemT {
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (list) |x| if (x.type != .group) try out.append(a, x);
    return out.items;
}

/// The children of `g` in display order.
pub fn children(d: *const Data, a: std.mem.Allocator, g: *ItemT) ![]*ItemT {
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    const last = lastOf(d, g);
    var it = d.order.iteratorFrom(g);
    while (it.next()) |x| {
        count(1);
        if (parentId(d, x) == g.id) try out.append(a, x);
        if (x == last) break;
    }
    return out.items;
}

/// The union of the boxes of the items under `g` that are not hidden, or
/// null for none.
pub fn box(w: *Widget, g: *ItemT) ?items.Box {
    const d = canvas.dataOf(w);
    const last = lastOf(d, g);
    var out: ?items.Box = null;
    var it = d.order.iteratorFrom(g);
    while (it.next()) |x| {
        if (x.type != .group and search.effState(w, x) != .hidden) {
            if (extent.itemBox(w, x)) |b| out = if (out) |o| .{ @min(o[0], b[0]), @min(o[1], b[1]), @max(o[2], b[2]), @max(o[3], b[3]) } else b;
        }
        if (x == last) break;
    }
    return out;
}

/// Fails when `item`, or a new group for null, has too many levels of
/// groups to go into the group `parent`.
pub fn checkLevels(d: *const Data, it: *ztcl.Interp, item: ?*ItemT, parent: *ItemT) ztcl.Error!void {
    if (!try fitsLevels(d, it.alloc(), item, parent)) return it.fail("too many levels of groups: a canvas has at most {d}", .{max_levels});
}

/// True when `item`, or a new group for null, can go into the group
/// `parent` within `max_levels`.
fn fitsLevels(d: *const Data, a: std.mem.Allocator, item: ?*ItemT, parent: *ItemT) !bool {
    if (item) |x| if (x.type != .group) return true;
    // Each group of a chain but the first has a parent, and the move gives
    // a parent to one item at most.
    if (d.parents.count() + 2 <= max_levels) return true;
    var n: usize = 1;
    var up: *ItemT = parent;
    while (parentOf(d, up)) |p| {
        n += 1;
        up = p;
    }
    n += if (item) |x| try levelsOf(d, a, x) else 1;
    count(n);
    return n <= max_levels;
}

/// The most groups that hold each other in the run of the group `g`.
fn levelsOf(d: *const Data, a: std.mem.Allocator, g: *ItemT) !usize {
    // The groups above the item of the loop, from `g` on.
    var above: std.ArrayListUnmanaged(u32) = .empty;
    defer above.deinit(a);
    var most: usize = 0;
    const last = lastOf(d, g);
    var it = d.order.iteratorFrom(g);
    while (it.next()) |x| {
        count(1);
        while (above.items.len > 0 and above.items[above.items.len - 1] != parentId(d, x)) _ = above.pop();
        if (x.type == .group) {
            try above.append(a, x.id);
            most = @max(most, above.items.len);
        }
        if (x == last) break;
    }
    return most;
}

// ---- A move in the tree ----

/// A place among the children of a parent, or among the items at the top
/// of a layer. The item of `above` and `below` is one of those children.
pub const Place = union(enum) { top, bottom, above: *ItemT, below: *ItemT };

pub const Dest = struct {
    /// The group, or null for the top.
    parent: ?*ItemT = null,
    place: Place = .top,
    /// The layer of an item at the top; null for the layer of the item
    /// of `place`, or else of the item that moves.
    layer: ?u8 = null,
};

/// The longest run that moves item by item: its inserts split at most
/// one chunk of the order, and `Order.reserve` holds that memory.
const short_run = @import("order.zig").chunk_size / 2;

/// Puts `item` and all that is under it at `dest`. The caller checks that
/// the parent of `dest` is not in that run. On an error, no item moved.
pub fn move(w: *Widget, item: *ItemT, dest: Dest) !void {
    const d = canvas.dataOf(w);
    const gpa = w.app.gpa;
    const layer: u8 = if (dest.parent) |p| p.pos.layer else dest.layer orelse switch (dest.place) {
        .above, .below => |r| r.pos.layer,
        else => item.pos.layer,
    };
    // The item that the run goes just above, or null for the bottom.
    const after: ?*ItemT = switch (dest.place) {
        .above => |r| lastOf(d, r),
        .below => |r| d.order.below(r),
        .top => if (dest.parent) |p| lastOf(d, p) else layers.topUpTo(w, layer),
        .bottom => dest.parent orelse layers.underOf(w, layer),
    };
    try d.parents.ensureUnusedCapacity(gpa, 1);
    // A place in the run itself, or just below it, changes no order.
    const stays = after == d.order.below(item) or if (after) |x| blk: {
        const k = d.order.key(x);
        break :blk k >= d.order.key(item) and k <= d.order.key(lastOf(d, item));
    } else false;
    const list: []*ItemT = if (stays and item.pos.layer == layer) &.{} else try run(d, gpa, item);
    defer gpa.free(list);
    if (!stays) {
        if (list.len <= short_run) {
            try d.order.reserve(gpa);
            for (list) |x| d.order.remove(gpa, x);
            // The memory of a split is there from `reserve`.
            (if (after) |x| d.order.insertNext(gpa, x, item, true) else d.order.prepend(gpa, item)) catch unreachable;
            for (list[1..], list[0 .. list.len - 1]) |x, prev| d.order.insertNext(gpa, prev, x, true) catch unreachable;
        } else {
            count(d.order.count);
            const all = try d.order.toSlice(gpa);
            defer gpa.free(all);
            const from = std.mem.indexOfScalar(*ItemT, all, item).?;
            const to = if (after) |x| std.mem.indexOfScalar(*ItemT, all, x).? + 1 else 0;
            if (to < from) {
                std.mem.rotate(*ItemT, all[to .. from + list.len], from - to);
            } else std.mem.rotate(*ItemT, all[from..to], list.len);
            d.order.rebuild(gpa, all);
        }
    }
    if (dest.parent) |p| {
        d.parents.putAssumeCapacity(item.id, p.id);
    } else _ = d.parents.remove(item.id);
    if (item.pos.layer != layer) for (list) |x| {
        x.pos.layer = layer;
        extent.markStale(w, x);
    };
    if (d.along.any()) for (list) |x| along.placed(w, x);
}

/// Moves each item of `list` (in display order) to its place in `dests`,
/// so that the items with one place keep their order. The items that go to
/// `top` or `below` an item move first to last, and the others last to
/// first.
pub fn moveSet(w: *Widget, it: *ztcl.Interp, list: []const *ItemT, dests: []const Dest) ztcl.Error!void {
    const d = canvas.dataOf(w);
    // One unit for 16 items of the runs, before the first move.
    var units: u64 = 0;
    for (list) |x| if (holdsAny(d, x)) {
        units += 1 + (d.order.key(lastOf(d, x)) - d.order.key(x)) / 16;
    };
    try it.spendUnits(units);
    for (list, dests) |x, to| if (to.place == .top or to.place == .below) try move(w, x, to);
    var i = list.len;
    while (i > 0) {
        i -= 1;
        if (dests[i].place == .bottom or dests[i].place == .above) try move(w, list[i], dests[i]);
    }
}

/// The place just above or below `ref`, a child of `parent`, for the
/// items of `movers`. A reference that also moves goes with the others,
/// as in Tk: the place is then above the nearest child below it that
/// stays.
fn placeAt(d: *const Data, parent: ?*ItemT, ref: *ItemT, up: bool, movers: *const Set) Place {
    if (!movers.contains(ref)) return if (up) .{ .above = ref } else .{ .below = ref };
    var x = ref;
    while (d.order.below(x)) |b| {
        if (b == parent) break;
        const c = childHolding(d, parent, b).?;
        // The top of another layer is no neighbor.
        if (c.pos.layer != ref.pos.layer) break;
        if (!movers.contains(c)) return .{ .above = c };
        x = c;
    }
    return .bottom;
}

const Set = std.AutoHashMapUnmanaged(*const ItemT, void);

fn setOf(a: std.mem.Allocator, list: []const *ItemT) !Set {
    var s: Set = .empty;
    try s.ensureTotalCapacity(a, @intCast(list.len));
    for (list) |x| s.putAssumeCapacity(x, {});
    return s;
}

/// The items of `list` that a move to the top (`up`) or the bottom of
/// their groups or layers must move, with one walk of the order. When an
/// item of a group moves, each item of `list` in that group moves too, so
/// they keep their order. A group whose items of `list` are all at the end
/// already moves none.
fn notAtEnd(d: *const Data, a: std.mem.Allocator, list: []*ItemT, up: bool) ![]*ItemT {
    const set = try setOf(a, list);
    // The groups, and the layers for the items at the top of the tree,
    // that have an item outside `list` nearer to the end; true when an
    // item of `list` came after it.
    var seen: std.AutoHashMapUnmanaged(u64, bool) = .empty;
    var back = d.order.reverse();
    var forth = d.order.iterator();
    while (if (up) back.next() else forth.next()) |x| {
        count(1);
        if (!set.contains(x)) {
            _ = try seen.getOrPutValue(a, endKey(d, x), false);
        } else if (seen.getPtr(endKey(d, x))) |moves| moves.* = true;
    }
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (list) |x| if (seen.get(endKey(d, x)) orelse false) try out.append(a, x);
    return out.items;
}

/// The group of `x`, or its layer for an item at the top of the tree.
fn endKey(d: *const Data, x: *const ItemT) u64 {
    const p = parentId(d, x);
    return if (p != 0) p else (@as(u64, 1) << 32) + x.pos.layer;
}

/// `raise` and `lower` for a canvas with an item in a group. With no
/// reference, each item of `list` goes to the top or the bottom of its
/// own group or layer. With one, an item goes next to the child of its
/// own group that is `ref` or holds it. When its group does not hold
/// `ref`, the item goes into the group of `ref`.
pub fn restack(w: *Widget, it: *ztcl.Interp, list: []*ItemT, ref: ?*ItemT, up: bool) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const a = it.alloc();
    const r = ref orelse {
        // Each item in its own group: the order stays as it is.
        if (list.len == d.order.count) return;
        // The items of `list` stay in a group where they are at the end
        // already. For a few items `move` finds it.
        const movers = if (list.len * 8 > d.order.count) try notAtEnd(d, a, list, up) else list;
        const dests = try a.alloc(Dest, movers.len);
        for (movers, dests) |x, *to| to.* = .{ .parent = parentOf(d, x), .place = if (up) .top else .bottom };
        return moveSet(w, it, movers, dests);
    };
    const movers = try tops(d, a, list);
    const set = try setOf(a, movers);
    // The child that is `ref` or holds it, for each group above `ref`.
    var chain: std.AutoHashMapUnmanaged(?*const ItemT, *ItemT) = .empty;
    var x: *ItemT = r;
    while (true) {
        const p = parentOf(d, x);
        try chain.put(a, p, x);
        x = p orelse break;
    }
    // The items of one group share one place.
    var places: std.AutoHashMapUnmanaged(?*const ItemT, Place) = .empty;
    const dests = try a.alloc(Dest, movers.len);
    for (movers, dests) |m, *to| {
        const own = parentOf(d, m);
        const parent = if (chain.contains(own)) own else parentOf(d, r);
        if (parent) |p| if (p != own) try checkLevels(d, it, m, p);
        const got = try places.getOrPut(a, parent);
        if (!got.found_existing) got.value_ptr.* = placeAt(d, parent, chain.get(parent).?, up, &set);
        to.* = .{ .parent = parent, .place = got.value_ptr.*, .layer = r.pos.layer };
    }
    try moveSet(w, it, movers, dests);
}

/// Puts a new item, just appended to the order, at the top of the group
/// with the id `gid`.
pub fn placeNew(w: *Widget, item: *ItemT, gid: u32) !void {
    const d = canvas.dataOf(w);
    try move(w, item, .{ .parent = d.store.get(gid).? });
}

/// Moves each item to the top of the layer `id`, out of its group.
pub fn toLayer(w: *Widget, it: *ztcl.Interp, list: []*ItemT, id: u8) ztcl.Error!void {
    const a = it.alloc();
    const movers = try tops(canvas.dataOf(w), a, list);
    const dests = try a.alloc(Dest, movers.len);
    @memset(dests, .{ .layer = id });
    try moveSet(w, it, movers, dests);
}

/// Puts the children of `g` in the parent of `g`. They stay where they
/// are in the display order, just above `g`. `g` is then empty.
pub fn dissolve(d: *Data, a: std.mem.Allocator, g: *ItemT) !void {
    if (!holdsAny(d, g)) return;
    const up = d.parents.get(g.id);
    for (try children(d, a, g)) |x| {
        if (up) |p| {
            d.parents.getPtr(x.id).?.* = p;
        } else _ = d.parents.remove(x.id);
    }
}

// ---- The command ----

const subs = "add, children, descendants, parent, remove, or ungroup";

/// The first group that `v` matches.
pub fn groupArg(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!*ItemT {
    for (try search.matching(w, it, v)) |x| if (x.type == .group) return x;
    return it.fail("\"{s}\" is not a group", .{try it.str(v)});
}

/// The items that `group remove TAGORID` moves.
pub fn removed(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error![]*ItemT {
    const d = canvas.dataOf(w);
    var out: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (try tops(d, it.alloc(), try search.matching(w, it, v))) |x| if (d.parents.contains(x.id)) try out.append(it.alloc(), x);
    return out.items;
}

fn add(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = canvas.dataOf(w);
    const a = it.alloc();
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group add group tagOrId ?-above tagOrId? ?-below tagOrId?\"", .{w.path});
    const g = try groupArg(w, it, args[0]);
    const movers = try tops(d, a, try search.matching(w, it, args[1]));
    const set = try setOf(a, movers);
    var up_from: ?*ItemT = g;
    while (up_from) |x| : (up_from = parentOf(d, x)) if (set.contains(x)) return it.fail("can't put item {d} into group {d}: it is the group or holds it", .{ x.id, g.id });
    for (movers) |x| if (parentOf(d, x) != g) try checkLevels(d, it, x, g);
    var place: Place = .top;
    var k: usize = 2;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        const up = std.mem.eql(u8, opt, "-above");
        if (!up and !std.mem.eql(u8, opt, "-below")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -above or -below", .{opt});
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{opt});
        // As for `raise` and `lower`: the top match, or the bottom one.
        var ref: ?*ItemT = null;
        for (try search.matching(w, it, args[k + 1])) |x| if (isUnder(d, x, g)) {
            ref = x;
            if (!up) break;
        };
        const r = ref orelse return it.fail("\"{s}\" doesn't match an item of group {d}", .{ try it.str(args[k + 1]), g.id });
        place = placeAt(d, g, childHolding(d, g, r).?, up, &set);
    }
    const dests = try a.alloc(Dest, movers.len);
    @memset(dests, .{ .parent = g, .place = place });
    try moveSet(w, it, movers, dests);
    canvas.changed(w);
    return Value.empty;
}

/// `CANVAS group SUBCOMMAND ?arg ...?`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group subcommand ?arg ...?\"", .{w.path});
    const d = canvas.dataOf(w);
    const a = it.alloc();
    const sub = try it.str(args[0]);
    const rest = args[1..];
    const eql = std.mem.eql;
    if (eql(u8, sub, "add")) return add(w, it, rest);
    if (eql(u8, sub, "children") or eql(u8, sub, "descendants")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group {s} group\"", .{ w.path, sub });
        const g = try groupArg(w, it, rest[0]);
        return search.idsValue(it, if (sub[0] == 'c') try children(d, a, g) else (try run(d, a, g))[1..]);
    }
    if (eql(u8, sub, "parent")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group parent tagOrId\"", .{w.path});
        const x = (try search.first(w, it, rest[0])) orelse return Value.empty;
        const p = parentId(d, x);
        return if (p == 0) Value.empty else .{ .int = p };
    }
    if (eql(u8, sub, "remove")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group remove tagOrId\"", .{w.path});
        const movers = try removed(w, it, rest[0]);
        const dests = try a.alloc(Dest, movers.len);
        for (movers, dests) |x, *to| {
            const g = parentOf(d, x).?;
            to.* = .{ .parent = parentOf(d, g), .place = .{ .above = g } };
        }
        try moveSet(w, it, movers, dests);
        canvas.changed(w);
        return Value.empty;
    }
    if (eql(u8, sub, "ungroup")) {
        if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} group ungroup group\"", .{w.path});
        const g = try groupArg(w, it, rest[0]);
        try dissolve(d, a, g);
        g.deleted = true;
        @import("create.zig").deleteItem(w, g);
        canvas.changed(w);
        return Value.empty;
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad group subcommand \"{s}\": must be " ++ subs, .{sub});
}
