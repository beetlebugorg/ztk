//! `CANVAS history` (ztk#1275, ticket F5 of docs/dev/canvas-scene.md):
//! undo and redo of the changes of the drawing.
//!
//! With `history on`, each subcommand that changes items (the plan of
//! `changes.zig`) keeps a snapshot of each of its items before the run
//! and after it. A snapshot is the state of the item as a script reads
//! it: the type, the coordinates (the path data for a path), each option
//! with its value from `itemconfigure` and each option of ztk (`-transform`,
//! `-opacity`, and the others that `itemconfigure` does not list), its
//! layer, and the id of the item below it, or no snapshot for no item.
//! The records of the changes after the last `mark` make the open step. A
//! second change of an item in the same step keeps the first "before" and
//! the last "after", so a step holds one record for each item.
//!
//! The places of the items (ztk#2535). Two items of a step can be
//! neighbors, and a later command of the step can move a neighbor, so the
//! item below at the time of the snapshot is not enough. The first command
//! of a step that moves or deletes an item, or changes a layer, keeps the
//! order of all ids. The mark then gives each record the item below it
//! in that order and in the order of now, and drops the list. Only the
//! items of a step move in it: the others keep their order inside each
//! layer. So `place` takes the items of the step out of the order, sorts
//! the rest by the layers, and puts each item back above its item below.
//!
//! With an item in a group (`groups.zig`), the order holds a tree, and
//! the item below can be deep in another group. So a record also has the
//! group of its item and the sibling below it, and `tree` puts each item
//! of the step above that sibling. The others keep their order in their
//! group. The groups that a step deletes give up their items first, as a
//! delete takes all that is under a group. So `place` runs before the
//! commands and after them. A canvas with no group pays one test.
//!
//! A command that changes the layers keeps the table of the layers of
//! before and after it in the step (`layers.Table`). The current layer is
//! no change of the drawing: `layer current` makes no step.
//!
//! An undo puts back the table, each item of the step to its "before",
//! from the last record to the first, and then the places. A redo does
//! the same with "after", from the first to the last. A state goes back
//! through the commands of the canvas, as a script would do it: `delete`,
//! `create`, `coords`, and `itemconfigure`. So the bindings see the same
//! changes, and `<<CanvasChanged>>` also sees the places. An item that
//! comes back gets its old id: `create` takes the id of `Data.reuse_id`
//! once.
//!
//! A trace on the canvas can run a script while the history reads a
//! snapshot or applies a step. A `clear` or an `off` of that script waits
//! for the end of the work, and `mark`, `undo`, and `redo` do nothing.
//!
//! A limit of the interpreter can stop the read of a state after a
//! command. The item can then have changed, and it is not gone, so its
//! record stays `stale`, and `mark` reads the state.
//!
//! In an undo, `create` also takes a path with no point, and `create` and
//! `coords` a line with one point. The canvas refuses these two shapes of
//! a script, but `rchars` and `dchars` can leave them.
//!
//! The record pauses while the history reads a snapshot or applies a
//! step. A new change after an undo drops the steps to redo. With
//! `-limit N`, the oldest step goes when a mark makes N + 1 steps.
//! Off by default: a subcommand then pays one test of a flag.
//!
//! The position of the history names the state of the drawing: the id of
//! the open step while it has changes, else the id of the last done step,
//! else `base`. Each change gives the open step a new id, which its mark
//! keeps. A document compares the position with the one of its last
//! save (document.zig, ztk#2346): an undo back to the save gives the same
//! position. A clear keeps the position as `base`. Each change of the
//! position tells the App (`historyChanged`).
//!
//! `quiet SCRIPT` runs a script with `Data.quiet` set, as the tools of
//! `ztk::canvas` draw their handles: the changes of the marks of an
//! editor (a preview, the guides) are no step and no `<<CanvasChanged>>`.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const canvas = @import("canvas.zig");
const changes = @import("changes.zig");
const create = @import("create.zig");
const groups = @import("groups.zig");
const items = @import("items.zig");
const layers = @import("layers.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

const Unset = std.bit_set.ArrayBitSet(usize, max_opts);
/// More than the options of each item type.
const max_opts = 128;

comptime {
    for (std.enums.values(items.Type)) |t| if (items.optsOf(t).len > max_opts) @compileError("an item type has more options than Unset");
}

/// The state of an item, in strings of the memory of the canvas.
pub const Snap = struct {
    type: []u8,
    /// The coordinates, or the path data of a path.
    coords: []u8,
    /// The options as a list of names and values.
    opts: []u8,
    /// The id of the item below, or 0 at the bottom.
    below: u32,
    /// The id of the group, and of the item just below in the same group,
    /// or 0 for none.
    group: u32 = 0,
    prev: u32 = 0,
    /// The id of the layer.
    layer: u8,
    /// Bit i is 1 when the option i of the type has no text: it has the
    /// default, and a color follows the theme.
    unset: Unset,

    fn deinit(s: Snap, gpa: std.mem.Allocator) void {
        gpa.free(s.type);
        gpa.free(s.coords);
        gpa.free(s.opts);
    }
};

const Rec = struct {
    id: u32,
    before: ?Snap,
    after: ?Snap,
    /// `after` is not the state after the last command: nobody has read
    /// it, or the read failed.
    stale: bool = false,

    fn deinit(r: Rec, gpa: std.mem.Allocator) void {
        if (r.before) |s| s.deinit(gpa);
        if (r.after) |s| s.deinit(gpa);
    }
};

const Step = struct {
    label: []u8,
    recs: []Rec,
    /// The layers before and after, for a step that can change them.
    tabs: ?[2]layers.Table = null,
    /// The step moves or deletes items.
    order: bool = false,
    id: u64 = 0,

    fn deinit(s: Step, gpa: std.mem.Allocator) void {
        if (s.tabs) |t| for (t) |x| x.deinit(gpa);
        for (s.recs) |r| r.deinit(gpa);
        gpa.free(s.recs);
        gpa.free(s.label);
    }
};

pub const History = struct {
    on: bool = false,
    /// True while the history reads or applies: no record.
    busy: bool = false,
    /// A script asked for `clear` while `busy` was true.
    clear_later: bool = false,
    limit: usize = 0,
    steps: std.ArrayListUnmanaged(Step) = .empty,
    /// The count of the steps that are done; the rest are to redo.
    done: usize = 0,
    open: std.ArrayListUnmanaged(Rec) = .empty,
    /// The place of each id in `open`.
    open_at: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    /// The ids from the bottom to the top at the first command of the open
    /// step that changes the order.
    open_order: ?[]u32 = null,
    /// The layers at that time, and true when a command changed them.
    open_tab: ?layers.Table = null,
    tab_changed: bool = false,
    /// The position with no step, the id of the open step, and the last id.
    base: u64 = 0,
    open_id: u64 = 0,
    serial: u64 = 0,

    /// The position: see the head of the file.
    pub fn position(h: *const History) u64 {
        if (h.isOpen()) return h.open_id;
        if (h.done > 0) return h.steps.items[h.done - 1].id;
        return h.base;
    }

    /// True when the open step has a change.
    fn isOpen(h: *const History) bool {
        return h.open.items.len > 0 or h.tab_changed;
    }

    /// Drops the order and the layers of the open step.
    fn dropOrder(h: *History, gpa: std.mem.Allocator) void {
        if (h.open_order) |o| gpa.free(o);
        h.open_order = null;
        if (h.open_tab) |t| t.deinit(gpa);
        h.open_tab = null;
        h.tab_changed = false;
    }

    /// True when a subcommand must keep snapshots now.
    pub fn records(h: *const History) bool {
        return h.on and !h.busy;
    }

    pub fn deinit(h: *History, gpa: std.mem.Allocator) void {
        h.clear(gpa);
        h.steps.deinit(gpa);
        h.open.deinit(gpa);
        h.open_at.deinit(gpa);
    }

    /// Ends a part of the work that `busy` marks. `was` is the value of
    /// `busy` before it.
    fn endWork(h: *History, w: *Widget, was: bool) void {
        h.busy = was;
        if (was or !h.clear_later) return;
        h.clear_later = false;
        h.clear(w.app.gpa);
        if (w.alive()) w.app.historyChanged(w);
    }

    fn clear(h: *History, gpa: std.mem.Allocator) void {
        h.base = h.position();
        for (h.steps.items) |s| s.deinit(gpa);
        h.steps.clearRetainingCapacity();
        for (h.open.items) |r| r.deinit(gpa);
        h.open.clearRetainingCapacity();
        h.open_at.clearRetainingCapacity();
        h.dropOrder(gpa);
        h.done = 0;
    }

    /// Adds a record to the open step.
    fn add(h: *History, gpa: std.mem.Allocator, r: Rec) !void {
        try h.open.ensureUnusedCapacity(gpa, 1);
        try h.open_at.put(gpa, r.id, @intCast(h.open.items.len));
        h.open.appendAssumeCapacity(r);
    }

    fn dropRedo(h: *History, gpa: std.mem.Allocator) void {
        for (h.steps.items[h.done..]) |s| s.deinit(gpa);
        h.steps.shrinkRetainingCapacity(h.done);
    }

    /// Reads the states that no command could read, and drops the records
    /// of the items that did not change. A trace can run a script here, so
    /// each turn finds its record again.
    fn refresh(h: *History, w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
        const gpa = w.app.gpa;
        var in_order: ?bool = null;
        var i = h.open.items.len;
        while (i > 0) {
            i -= 1;
            if (i >= h.open.items.len or !h.open.items[i].stale) continue;
            const id = h.open.items[i].id;
            const s = try snap(w, it, id);
            const k = if (w.alive()) h.open_at.get(id) else null;
            const at = k orelse {
                if (s) |x| x.deinit(gpa);
                if (!w.alive()) return;
                continue;
            };
            const r = &h.open.items[at];
            if (r.after) |old| old.deinit(gpa);
            r.after = s;
            r.stale = false;
            // In a new order, an item can move and keep the item below it.
            if (!same(r.before, s)) continue;
            if (in_order == null) in_order = h.inOrder(w);
            if (in_order.?) h.drop(gpa, at);
        }
    }

    /// True when the items have the order of the start of the open step.
    fn inOrder(h: *const History, w: *Widget) bool {
        const o = h.open_order orelse return true;
        const d = canvas.dataOf(w);
        if (o.len != d.order.count) return false;
        var it = d.order.iterator();
        for (o) |id| if (it.next().?.id != id) return false;
        return true;
    }

    /// Takes the record at the place I out of the open step.
    fn drop(h: *History, gpa: std.mem.Allocator, i: usize) void {
        const r = h.open.orderedRemove(i);
        r.deinit(gpa);
        _ = h.open_at.remove(r.id);
        for (h.open.items[i..], i..) |x, k| h.open_at.getPtr(x.id).?.* = @intCast(k);
    }

    /// Closes the open step with LABEL. An empty open step makes no step.
    fn mark(h: *History, w: *Widget, it: *ztcl.Interp, label: []const u8) !void {
        const gpa = w.app.gpa;
        try h.refresh(w, it);
        if (!h.isOpen()) return h.dropOrder(gpa);
        h.dropRedo(gpa);
        const l = try gpa.dupe(u8, label);
        errdefer gpa.free(l);
        const now: ?layers.Table = if (h.open_tab != null) try layers.Table.of(w) else null;
        errdefer if (now) |t| t.deinit(gpa);
        try h.steps.ensureUnusedCapacity(gpa, 1);
        // The last part that can fail and that only writes into the records.
        if (h.open_order) |o| try siblings(w, o, h.open.items, &h.open_at);
        const recs = try h.open.toOwnedSlice(gpa);
        const moved = h.open_order != null;
        if (h.open_order) |o| {
            // The items below in the old order, with no item that the step
            // made, and in the order of now.
            var under: u32 = 0;
            for (o) |id| {
                if (h.open_at.get(id)) |i| {
                    if (recs[i].before) |*s| s.below = under else continue;
                }
                under = id;
            }
            under = 0;
            var up = canvas.dataOf(w).order.iterator();
            while (up.next()) |x| {
                if (h.open_at.get(x.id)) |i| if (recs[i].after) |*s| {
                    s.below = under;
                };
                under = x.id;
            }
        }
        h.steps.appendAssumeCapacity(.{ .label = l, .recs = recs, .id = h.open_id, .order = moved, .tabs = if (now) |t| .{ h.open_tab.?, t } else null });
        if (now != null) h.open_tab = null;
        h.open_at.clearRetainingCapacity();
        h.dropOrder(gpa);
        h.done = h.steps.items.len;
        if (h.limit > 0) while (h.steps.items.len > h.limit) {
            h.steps.items[0].deinit(gpa);
            _ = h.steps.orderedRemove(0);
            h.done -= 1;
        };
    }
};

/// Gives each record the sibling below its item in the old order O and in
/// the order of now. An item with no record has the group of now at both
/// times.
fn siblings(w: *Widget, o: []const u32, recs: []Rec, at: *const std.AutoHashMapUnmanaged(u32, u32)) !void {
    const d = canvas.dataOf(w);
    if (!treed(d, recs)) return;
    const gpa = w.app.gpa;
    // The last item of each group on the way up.
    var last: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer last.deinit(gpa);
    for (o) |id| {
        const r: ?*Rec = if (at.get(id)) |i| &recs[i] else null;
        const g = if (r) |x| (x.before orelse continue).group else d.parents.get(id) orelse 0;
        const got = try last.getOrPutValue(gpa, g, 0);
        if (r) |x| x.before.?.prev = got.value_ptr.*;
        got.value_ptr.* = id;
    }
    last.clearRetainingCapacity();
    var it = d.order.iterator();
    while (it.next()) |x| {
        const got = try last.getOrPutValue(gpa, groups.parentId(d, x), 0);
        if (at.get(x.id)) |i| if (recs[i].after) |*s| {
            s.prev = got.value_ptr.*;
        };
        got.value_ptr.* = x.id;
    }
}

/// True when the canvas or a record has an item in a group.
fn treed(d: *const canvas.Data, recs: []const Rec) bool {
    if (d.parents.count() > 0) return true;
    for (recs) |r| {
        if (r.before) |s| if (s.group != 0) return true;
        if (r.after) |s| if (s.group != 0) return true;
    }
    return false;
}

fn eval(it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
    return it.evalWords(words);
}

/// The snapshot of the item ID, or null when it has none.
pub fn snap(w: *Widget, it: *ztcl.Interp, id: u32) ztcl.Error!?Snap {
    const d = canvas.dataOf(w);
    const item = d.store.get(id) orelse return null;
    if (item.deleted) return null;
    const h = &d.history;
    const was = h.busy;
    h.busy = true;
    defer h.endWork(w, was);
    const gpa = w.app.gpa;
    const a = it.alloc();
    const p: Value = .{ .str = w.path };
    const idv: Value = .{ .int = id };
    const ty = try it.str(try eval(it, &.{ p, .{ .str = "type" }, idv }));
    const is_path = std.mem.eql(u8, ty, "path");
    const coords = if (is_path)
        try it.str(try eval(it, &.{ p, .{ .str = "itemcget" }, idv, .{ .str = "-d" } }))
    else
        try it.str(try eval(it, &.{ p, .{ .str = "coords" }, idv }));
    const cfg = try it.list(try eval(it, &.{ p, .{ .str = "itemconfigure" }, idv }));
    var pairs: std.ArrayListUnmanaged(Value) = .empty;
    for (cfg) |o| {
        const f = try it.list(o);
        // An alias has two words; a full option has five.
        if (f.len != 5) continue;
        try pairs.append(a, f[0]);
        try pairs.append(a, f[4]);
    }
    // The options of ztk, such as -transform and -opacity, are not in the
    // list of `itemconfigure` with no option.
    for (items.optsOf(item.type)) |o| if (o.ext) {
        try pairs.append(a, .{ .str = o.name });
        try pairs.append(a, try eval(it, &.{ p, .{ .str = "itemcget" }, idv, .{ .str = o.name } }));
    };
    const opts = try it.str(try ztcl.value.wrapList(a, pairs.items));
    // A trace on the canvas can delete the item in the commands above.
    const now = d.store.get(id) orelse return null;
    if (now.deleted) return null;
    const below: u32 = if (d.order.below(now)) |b| b.id else 0;
    const layer = now.pos.layer;
    const group = groups.parentId(d, now);
    const prev: u32 = if (d.parents.count() == 0) below else if (groups.prevSibling(d, now)) |b| b.id else 0;
    var unset: Unset = .empty;
    for (now.style.vals, 0..) |v, i| if (v == null) unset.set(i);
    const t = try gpa.dupe(u8, ty);
    errdefer gpa.free(t);
    const c = try gpa.dupe(u8, coords);
    errdefer gpa.free(c);
    return .{ .type = t, .coords = c, .opts = try gpa.dupe(u8, opts), .below = below, .group = group, .prev = prev, .layer = layer, .unset = unset };
}

/// Keeps the order and the layers for the first command of the open step
/// that changes one of them. `tabs` is true for a command of the layers.
pub fn beforeOrder(w: *Widget, tabs: bool) ztcl.Error!void {
    const gpa = w.app.gpa;
    const d = canvas.dataOf(w);
    const h = &d.history;
    if (h.open_tab == null and (tabs or d.layers != null)) h.open_tab = try layers.Table.of(w);
    if (h.open_order != null) return;
    const ids = try gpa.alloc(u32, d.order.count);
    var it = d.order.iterator();
    var k: usize = 0;
    while (it.next()) |x| : (k += 1) ids[k] = x.id;
    h.open_order = ids[0..k];
}

/// Looks for a change of the layers after a command, also one that failed.
pub fn afterLayers(w: *Widget) void {
    const h = &canvas.dataOf(w).history;
    const old = h.open_tab orelse return;
    if (!h.on or h.busy or old.same(w)) return;
    h.dropRedo(w.app.gpa);
    h.tab_changed = true;
    h.serial += 1;
    h.open_id = h.serial;
    w.app.historyChanged(w);
}

/// Puts the item ID in the open step with its state before a change:
/// the first change of the item in the step keeps it.
pub fn before(w: *Widget, it: *ztcl.Interp, id: u32) ztcl.Error!void {
    const h = &canvas.dataOf(w).history;
    if (h.open_at.get(id)) |i| {
        h.open.items[i].stale = true;
        return;
    }
    const s = try snap(w, it, id);
    errdefer if (s) |x| x.deinit(w.app.gpa);
    if (!h.on) {
        // A script in the snapshot turned the history off.
        if (s) |x| x.deinit(w.app.gpa);
        return;
    }
    try h.add(w.app.gpa, .{ .id = id, .before = s, .after = null, .stale = true });
}

/// Keeps the state of the item ID after a change. A change after an
/// undo drops the steps to redo. `new` is true for a create.
pub fn after(w: *Widget, it: *ztcl.Interp, id: u32, new: bool) ztcl.Error!void {
    const gpa = w.app.gpa;
    const h = &canvas.dataOf(w).history;
    // The snapshot first: a script in it can clear the history.
    const s = snap(w, it, id) catch |e| {
        if (w.alive()) try unread(w, id, new);
        return e;
    };
    errdefer if (s) |x| x.deinit(gpa);
    h.dropRedo(gpa);
    const i = h.open_at.get(id) orelse blk: {
        if (!new or !h.on) {
            if (s) |x| x.deinit(gpa);
            return;
        }
        // A create: no item before.
        try h.add(gpa, .{ .id = id, .before = null, .after = null });
        break :blk h.open.items.len - 1;
    };
    const r = &h.open.items[i];
    if (r.after) |old| old.deinit(gpa);
    r.after = s;
    r.stale = false;
    h.serial += 1;
    h.open_id = h.serial;
    w.app.historyChanged(w);
}

/// Notes a change of the item ID whose state no command could read.
fn unread(w: *Widget, id: u32, new: bool) !void {
    const h = &canvas.dataOf(w).history;
    if (!h.on) return;
    const gpa = w.app.gpa;
    if (h.open_at.get(id)) |i| {
        h.open.items[i].stale = true;
    } else if (new) {
        try h.add(gpa, .{ .id = id, .before = null, .after = null, .stale = true });
    } else return;
    h.dropRedo(gpa);
    h.serial += 1;
    h.open_id = h.serial;
    w.app.historyChanged(w);
}

/// Ends the records of the items `ids` after a subcommand that failed:
/// each item that it changed gets its new state, and a record that
/// `before` made for an item with no change goes away. The error of the
/// subcommand stays the error of the interpreter.
pub fn failed(w: *Widget, it: *ztcl.Interp, ids: []const u32) void {
    if (!w.alive()) return;
    const gpa = w.app.gpa;
    const h = &canvas.dataOf(w).history;
    const result = it.result;
    const err = it.err;
    it.err = .{};
    defer {
        it.result = result;
        it.err = err;
    }
    for (ids) |id| {
        const s = snap(w, it, id) catch {
            if (!w.alive()) return;
            unread(w, id, false) catch {};
            continue;
        };
        defer if (s) |x| x.deinit(gpa);
        const i = h.open_at.get(id) orelse continue;
        const r = &h.open.items[i];
        // A record of an earlier subcommand has its state after it. A
        // record with none is new, or is of a deleted item, which no
        // subcommand finds.
        if (!same(if (r.after) |x| x else r.before, s)) {
            after(w, it, id, false) catch {};
        } else if (r.after == null and (s != null or r.before == null)) {
            h.drop(gpa, i);
        } else r.stale = false;
    }
}

fn same(x: ?Snap, y: ?Snap) bool {
    const a = x orelse return y == null;
    const b = y orelse return false;
    const eql = std.mem.eql;
    return a.below == b.below and a.group == b.group and a.unset.eql(b.unset) and a.layer == b.layer and eql(u8, a.type, b.type) and eql(u8, a.coords, b.coords) and eql(u8, a.opts, b.opts);
}

/// The position of the history of the canvas `w`.
pub fn position(w: *Widget) u64 {
    return canvas.dataOf(w).history.position();
}

/// Puts the item ID in the state S, or deletes it for no state.
fn apply(w: *Widget, it: *ztcl.Interp, id: u32, s: ?Snap) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const p: Value = .{ .str = w.path };
    const idv: Value = .{ .int = id };
    const here = if (d.store.get(id)) |item| !item.deleted else false;
    const st = s orelse {
        if (here) _ = try eval(it, &.{ p, .{ .str = "delete" }, idv });
        return;
    };
    const opts = try it.list(.{ .str = st.opts });
    // The selection of the editor is no part of the drawing: an item
    // keeps its place in it.
    // A trace on the canvas can end the editor, so the tag is a copy.
    const sel_tag: ?[]const u8 = if (d.editor) |e| try it.alloc().dupe(u8, e.tag) else null;
    const was_sel = if (sel_tag) |t| here and d.store.get(id).?.hasTag(t) else false;
    defer if (sel_tag) |t| keepSelection(w, it, id, t, was_sel);
    if (!here) {
        var words: std.ArrayListUnmanaged(Value) = .empty;
        const a = it.alloc();
        try words.appendSlice(a, &.{ p, .{ .str = "create" }, .{ .str = st.type } });
        if (std.mem.eql(u8, st.type, "path")) {
            try words.append(a, .{ .str = st.coords });
        } else for (try it.list(.{ .str = st.coords })) |c| try words.append(a, c);
        try words.appendSlice(a, opts);
        d.reuse_id = id;
        defer d.reuse_id = null;
        _ = try eval(it, words.items);
    } else {
        if (!std.mem.eql(u8, st.type, "path")) {
            _ = try eval(it, &.{ p, .{ .str = "coords" }, idv, .{ .str = st.coords } });
        }
        var words: std.ArrayListUnmanaged(Value) = .empty;
        const a = it.alloc();
        try words.appendSlice(a, &.{ p, .{ .str = "itemconfigure" }, idv });
        try words.appendSlice(a, opts);
        _ = try eval(it, words.items);
    }
    // The texts of the defaults that the commands above set.
    const item = d.store.get(id) orelse return;
    if (item.deleted or !std.mem.eql(u8, @tagName(item.type), st.type)) return;
    var any = false;
    for (item.style.vals, 0..) |v, i| any = any or (v != null and st.unset.isSet(i));
    if (!any) return;
    for (try create.ownVals(w, item), 0..) |*v, i| if (st.unset.isSet(i)) {
        if (v.*) |x| w.app.gpa.free(x);
        v.* = null;
    };
    create.reparse(w, item);
}

/// Puts the items of STEP in their layers and places. `undo` selects the
/// states of before the step.
fn place(w: *Widget, step: Step, undo: bool) !void {
    const d = canvas.dataOf(w);
    const gpa = w.app.gpa;
    var any = step.order or step.tabs != null;
    for (step.recs) |r| any = any or (if (undo) r.after else r.before) == null;
    if (!any) return;
    if (treed(d, step.recs)) return tree(w, step.recs, undo);
    // Each item of the step by the id of the item below it.
    var above: std.AutoHashMapUnmanaged(u32, *canvas.ItemT) = .empty;
    defer above.deinit(gpa);
    var moved: std.AutoHashMapUnmanaged(u32, void) = .empty;
    defer moved.deinit(gpa);
    for (step.recs) |r| {
        const s = (if (undo) r.before else r.after) orelse continue;
        const item = d.store.get(r.id) orelse continue;
        if (item.deleted) continue;
        try moved.put(gpa, r.id, {});
        // An item with the place of another one, after a change that no
        // step has, goes to the top of its layer.
        const got = try above.getOrPut(gpa, s.below);
        if (!got.found_existing) got.value_ptr.* = item;
        layers.put(w, item, s.layer);
    }
    if (moved.count() == 0 and step.tabs == null) return;
    const all = try d.order.toSlice(gpa);
    defer gpa.free(all);
    var rest: std.ArrayListUnmanaged(*canvas.ItemT) = .empty;
    defer rest.deinit(gpa);
    try rest.ensureTotalCapacity(gpa, all.len);
    for (all) |x| if (!moved.contains(x.id)) rest.appendAssumeCapacity(x);
    _ = layers.sortSlice(w, rest.items);
    var out: std.ArrayListUnmanaged(*canvas.ItemT) = .empty;
    defer out.deinit(gpa);
    try out.ensureTotalCapacity(gpa, all.len);
    var i: usize = 0;
    var under: u32 = 0;
    while (true) {
        while (above.fetchRemove(under)) |e| {
            out.appendAssumeCapacity(e.value);
            _ = moved.remove(e.value.id);
            under = e.value.id;
        }
        if (i == rest.items.len) break;
        out.appendAssumeCapacity(rest.items[i]);
        under = rest.items[i].id;
        i += 1;
    }
    if (moved.count() > 0) for (all) |x| if (moved.contains(x.id)) out.appendAssumeCapacity(x);
    _ = layers.sortSlice(w, out.items);
    d.order.rebuild(gpa, out.items);
    @import("along.zig").sorted(w);
    canvas.changed(w);
    moves(w, step.recs);
}

/// Records the new places of the items of a step for `changes`.
fn moves(w: *Widget, recs: []const Rec) void {
    for (recs) |r| {
        const b = r.before orelse continue;
        const f = r.after orelse continue;
        if (b.group != f.group) changes.record(w, r.id, .group);
        if (b.layer != f.layer) changes.record(w, r.id, .layer) else if (b.below != f.below) changes.record(w, r.id, .order);
    }
}

/// One item of `tree`: its last and first child, and the sibling above it,
/// as places in the list of all items. The place 0 is the canvas itself.
const Node = struct {
    item: ?*canvas.ItemT = null,
    first: u32 = 0,
    last: u32 = 0,
    next: u32 = 0,
    up: u32 = 0,
};

/// Takes the node I out of the children of its group.
fn detach(nodes: []Node, i: u32) void {
    const g = &nodes[nodes[i].up];
    var below: u32 = 0;
    var k = g.first;
    while (k != i) : (k = nodes[k].next) below = k;
    if (below == 0) g.first = nodes[i].next else nodes[below].next = nodes[i].next;
    if (g.last == i) g.last = below;
    nodes[i].next = 0;
}

/// `place` for a canvas with groups. Each item goes under its group, the
/// items of the step above their sibling, and the order is then the tree
/// from its root. Each item has the layer of the group at the top above
/// it, so the sort by the layers keeps each group in one piece.
///
/// Changes that no step has (`quiet`) can have deleted a group or a
/// sibling, or put a group into its own item. An item then goes to the
/// top of its group, or of the canvas.
fn tree(w: *Widget, recs: []const Rec, undo: bool) !void {
    const d = canvas.dataOf(w);
    const gpa = w.app.gpa;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const all = try d.order.toSlice(a);
    const nodes = try a.alloc(Node, all.len + 1);
    nodes[0] = .{};
    var at: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    try at.ensureTotalCapacity(a, @intCast(all.len + 1));
    at.putAssumeCapacity(0, 0);
    for (all, nodes[1..], 1..) |x, *n, i| {
        n.* = .{ .item = x };
        at.putAssumeCapacity(x.id, @intCast(i));
    }
    // The items of the step by their sibling below, or by their group for
    // the first one in it.
    const Key = struct { group: u32, prev: u32 };
    var above: std.AutoHashMapUnmanaged(Key, u32) = .empty;
    var moved = try std.DynamicBitSetUnmanaged.initEmpty(a, nodes.len);
    const snaps = try a.alloc(?*const Snap, nodes.len);
    @memset(snaps, null);
    for (recs) |*r| {
        const s = if (if (undo) r.before else r.after) |*x| x else continue;
        const i = at.get(r.id) orelse continue;
        const g = at.get(s.group) orelse 0;
        const got = try above.getOrPut(a, .{ .group = g, .prev = at.get(s.prev) orelse 0 });
        // Of two items with one place, the second goes to the top.
        if (!got.found_existing) got.value_ptr.* = i;
        nodes[i].up = g;
        moved.set(i);
        snaps[i] = s;
        layers.put(w, nodes[i].item.?, s.layer);
    }
    const Put = struct {
        nodes: []Node,
        above: *std.AutoHashMapUnmanaged(Key, u32),
        moved: *std.DynamicBitSetUnmanaged,

        /// The items of the step that follow the item `prev` of the group G.
        fn follow(p: @This(), g: u32, prev: u32) void {
            var k = prev;
            while (p.above.fetchRemove(.{ .group = g, .prev = k })) |e| {
                p.add(g, e.value);
                p.moved.unset(e.value);
                k = e.value;
            }
        }

        fn add(p: @This(), g: u32, i: u32) void {
            const n = &p.nodes[g];
            if (n.last == 0) n.first = i else p.nodes[n.last].next = i;
            n.last = i;
            p.nodes[i].up = g;
        }
    };
    const put: Put = .{ .nodes = nodes, .above = &above, .moved = &moved };
    for (0..nodes.len) |g| put.follow(@intCast(g), 0);
    for (all, 1..) |x, i| {
        if (snaps[i] != null) continue;
        const g = at.get(groups.parentId(d, x)) orelse 0;
        put.add(g, @intCast(i));
        put.follow(g, @intCast(i));
    }
    // The ones whose sibling is not there.
    for (1..nodes.len) |i| if (moved.isSet(i)) {
        moved.unset(i);
        put.add(nodes[i].up, @intCast(i));
    };

    // The walk of the tree, with no recursion. When a group is too deep,
    // the item of the step that brought it there goes to the top of the
    // canvas, and the walk starts again. A group that holds itself is not
    // on the way of the walk: it goes to the top after it.
    try d.parents.ensureTotalCapacity(gpa, @intCast(all.len));
    const out = try a.alloc(*canvas.ItemT, all.len);
    var n: usize = 0;
    var seen = try std.DynamicBitSetUnmanaged.initEmpty(a, nodes.len);
    var late: u32 = 0;
    var root: u32 = nodes[0].first;
    walk: while (true) {
        while (root != 0) : (root = nodes[root].next) {
            var i = root;
            nodes[i].up = 0;
            const layer = nodes[i].item.?.pos.layer;
            var levels: usize = 1;
            while (true) {
                const x = nodes[i].item.?;
                seen.set(i);
                out[n] = x;
                n += 1;
                layers.put(w, x, layer);
                if (nodes[i].up == 0) {
                    _ = d.parents.remove(x.id);
                } else d.parents.putAssumeCapacity(x.id, nodes[nodes[i].up].item.?.id);
                if (nodes[i].first != 0 and levels < groups.max_levels + 1) {
                    levels += 1;
                    i = nodes[i].first;
                    continue;
                }
                if (nodes[i].first != 0) {
                    var v = i;
                    while (v != root and snaps[v] == null) v = nodes[v].up;
                    if (v != root) {
                        detach(nodes, v);
                        put.add(0, v);
                        layers.put(w, nodes[v].item.?, snaps[v].?.layer);
                        seen.unsetAll();
                        n = 0;
                        late = 0;
                        root = nodes[0].first;
                        continue :walk;
                    }
                }
                while (i != root and nodes[i].next == 0) {
                    levels -= 1;
                    i = nodes[i].up;
                }
                if (i == root) break;
                i = nodes[i].next;
            }
        }
        while (late < all.len and seen.isSet(late + 1)) late += 1;
        if (late == all.len) break;
        // The rest of a tree that has no way from the top.
        root = late + 1;
        // A walk that started again finds it with no group above it.
        if (nodes[root].up != 0) detach(nodes, root);
    }
    _ = layers.sortSlice(w, out);
    d.order.rebuild(gpa, out);
    @import("along.zig").sorted(w);
    canvas.changed(w);
}

/// Puts the item ID back in the selection of the editor, or out of it,
/// as it was before an undo or a redo. The tags of a snapshot hold the
/// selection of its time.
fn keepSelection(w: *Widget, it: *ztcl.Interp, id: u32, tag: []const u8, selected: bool) void {
    const d = canvas.dataOf(w);
    const item = d.store.get(id) orelse return;
    if (item.deleted or item.hasTag(tag) == selected) return;
    const p: Value = .{ .str = w.path };
    const idv: Value = .{ .int = id };
    const t: Value = .{ .str = tag };
    d.quiet = true;
    defer d.quiet = false;
    _ = (if (selected) eval(it, &.{ p, .{ .str = "addtag" }, t, .{ .str = "withtag" }, idv }) else eval(it, &.{ p, .{ .str = "dtag" }, idv, t })) catch {};
}

/// The records of a step as a list for `history get`.
fn recsValue(it: *ztcl.Interp, recs: []const Rec, tabs: ?[2]layers.Table) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    if (tabs) |tb| if (!tb[0].eql(tb[1])) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "layers" }, try tb[0].value(it), try tb[1].value(it) }));
    for (recs) |r| {
        const idv: Value = .{ .int = r.id };
        if (r.before == null or r.after == null) {
            const s = (r.before orelse r.after) orelse continue;
            const kind = if (r.before == null) "create" else "delete";
            try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = kind }, idv, .{ .str = s.type }, .{ .str = s.coords }, .{ .str = s.opts } }));
            if (r.before == null and s.group != 0) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = 0 }, .{ .int = s.group } }));
            continue;
        }
        const b = r.before.?;
        const f = r.after.?;
        if (!std.mem.eql(u8, b.coords, f.coords)) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "coords" }, idv, .{ .str = b.coords }, .{ .str = f.coords } }));
        const bo = try it.list(.{ .str = b.opts });
        const fo = try it.list(.{ .str = f.opts });
        var k: usize = 0;
        while (k + 1 < bo.len and k + 1 < fo.len) : (k += 2) {
            const ov = try it.str(bo[k + 1]);
            const nv = try it.str(fo[k + 1]);
            if (!std.mem.eql(u8, ov, nv)) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "config" }, idv, bo[k], bo[k + 1], fo[k + 1] }));
        }
        if (b.layer != f.layer) if (tabs) |tb| try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "layer" }, idv, .{ .str = tb[0].nameOf(b.layer) }, .{ .str = tb[1].nameOf(f.layer) } }));
        if (b.group != f.group) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = b.group }, .{ .int = f.group } }));
        if (b.below != f.below) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "order" }, idv, .{ .int = b.below }, .{ .int = f.below } }));
    }
    return ztcl.value.wrapList(a, out.items);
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

const usage = "wrong # args: should be \"{s} history on ?-limit n?|off|mark ?label?|undo|redo|steps|get step|clear|quiet script\"";

/// `CANVAS history ...`, and with no argument 1 or 0 for on or off.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const gpa = w.app.gpa;
    const h = &canvas.dataOf(w).history;
    if (args.len == 0) return .{ .int = @intFromBool(h.on) };
    const op = onOff(try it.str(args[0]));
    const eql = std.mem.eql;
    if (eql(u8, op, "on")) {
        var limit: usize = h.limit;
        if (args.len == 3 and eql(u8, try it.str(args[1]), "-limit")) {
            const n = try it.int(args[2]);
            if (n < 0 or n > 1_000_000) return it.fail("bad limit \"{d}\": must be from 0 to 1000000", .{n});
            limit = @intCast(n);
        } else if (args.len != 1) return it.fail(usage, .{w.path});
        h.on = true;
        h.limit = limit;
        return Value.empty;
    }
    if (eql(u8, op, "off") or eql(u8, op, "clear")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        if (eql(u8, op, "off")) h.on = false;
        if (h.busy) {
            h.clear_later = true;
            return Value.empty;
        }
        h.clear(gpa);
        w.app.historyChanged(w);
        return Value.empty;
    }
    if (eql(u8, op, "quiet")) {
        if (args.len != 2) return it.fail(usage, .{w.path});
        const d = canvas.dataOf(w);
        const was = d.quiet;
        d.quiet = true;
        defer d.quiet = was;
        return it.eval(try it.str(args[1]));
    }
    if (eql(u8, op, "mark")) {
        if (args.len > 2) return it.fail(usage, .{w.path});
        if (h.busy) return Value.empty;
        try h.mark(w, it, if (args.len == 2) try it.str(args[1]) else "");
        return Value.empty;
    }
    if (eql(u8, op, "undo") or eql(u8, op, "redo")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        if (h.busy) return .{ .int = 0 };
        // Changes after the last mark are a step of their own.
        try h.mark(w, it, "");
        const undo = eql(u8, op, "undo");
        if (undo and h.done == 0) return .{ .int = 0 };
        if (!undo and h.done == h.steps.items.len) return .{ .int = 0 };
        const step = h.steps.items[if (undo) h.done - 1 else h.done];
        h.busy = true;
        defer h.endWork(w, false);
        if (step.tabs) |t| try layers.restore(w, t[if (undo) 1 else 0], t[if (undo) 0 else 1]);
        // The items leave the groups that go away.
        if (treed(canvas.dataOf(w), step.recs)) try place(w, step, undo);
        if (undo) {
            var i = step.recs.len;
            while (i > 0) {
                i -= 1;
                try apply(w, it, step.recs[i].id, step.recs[i].before);
            }
            h.done -= 1;
        } else {
            for (step.recs) |r| try apply(w, it, r.id, r.after);
            h.done += 1;
        }
        try place(w, step, undo);
        if (treed(canvas.dataOf(w), step.recs)) moves(w, step.recs);
        w.app.historyChanged(w);
        if (canvas.dataOf(w).editor) |e| try @import("editor.zig").refresh(w, it, e);
        return .{ .int = 1 };
    }
    if (eql(u8, op, "steps")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        const a = it.alloc();
        const labels = try a.alloc(Value, h.steps.items.len);
        for (h.steps.items, labels) |s, *v| v.* = .{ .str = s.label };
        return ztcl.value.newList(a, &.{ try ztcl.value.wrapList(a, labels), .{ .int = @intCast(h.done) } });
    }
    if (eql(u8, op, "get")) {
        if (args.len != 2) return it.fail(usage, .{w.path});
        const k = try it.int(args[1]);
        if (k < 0 or k >= h.steps.items.len) return it.fail("bad step \"{d}\": must be from 0 to the count of steps less 1", .{k});
        const step = h.steps.items[@intCast(k)];
        return recsValue(it, step.recs, step.tabs);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", op, "bad option \"{s}\": must be clear, get, mark, off, on, quiet, redo, steps, or undo", .{op});
}
