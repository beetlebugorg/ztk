//! `CANVAS history` (ztk#1275, ticket F5 of docs/dev/canvas-scene.md):
//! undo and redo of the changes of the drawing.
//!
//! With `history on`, each subcommand that changes items (the plan of
//! `changes.zig`) keeps a snapshot of each of its items before the run
//! and after it. A snapshot is the state of the item as a script reads
//! it: the type, the coordinates (the path data for a path), each option
//! with its value from `itemconfigure` and each option of ztk (`-transform`,
//! `-opacity`, and the others that `itemconfigure` does not list), and the id of the item below it
//! (`below`), or no snapshot for no item. The records of the
//! changes after the last `mark` make the open step. A second change of
//! an item in the same step keeps the first "before" and the last
//! "after", so in the usual case a step holds one record for each item.
//!
//! An undo puts each item of the step back to its "before", from the
//! last command to the first, and a redo to its "after", from the first
//! to the last. A state goes back through the commands of the canvas:
//! `delete`, `create`, `coords`, and `itemconfigure`. The place goes back
//! with `groups.move`. Both are records of `changes`, so
//! `<<CanvasChanged>>` shows them. An item that comes back gets its old id: `create` takes
//! the id of `Data.reuse_id` once.
//!
//! A snapshot has the state of an item (its options and coordinates) and
//! its place: the item below it, its group, and its layer. The place is
//! relative to the other items at one moment, so the items of one
//! `raise`, of a deleted group, or of a `group add` depend on each other.
//! Two rules keep each place exact (ztk#2481, ztk#1243):
//!
//! - A command that changes no place writes the new state into the last
//!   record of the item, so a drag makes one record. A command that
//!   changes places (`placed`) uses the last records of its items again
//!   when these items, and no others, changed places since the first
//!   command of the records. Else each of its items gets a new record.
//! - `applyStep` goes through a step command by command (`Rec.first`,
//!   `Rec.last`). For each command it makes the items and sets their
//!   states, then it puts each item into its group and just above the item
//!   below it, after that item, and then it deletes, the inner items
//!   first.
//!
//! A command that fails keeps no record of an item that it did not
//! change (`settle`). An error while the history takes the states after a
//! command, such as the end of the compute limit, does not leave a record
//! with no "after": `settle` then takes them (`finish`, `created`).
//!
//! The place leaves out the marks of the tools of `ztk::canvas`, which an
//! undo makes again. When the item below is gone, an item goes to its layer
//! and else stays where it is. An item also stays when its group has no
//! room for its levels. An item of a deleted layer does not go into a new
//! layer with the same id (`Snap.layer_serial`).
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
const editor = @import("editor.zig");
const groups = @import("groups.zig");
const layers = @import("layers.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

/// The state of an item, in strings of the memory of the canvas.
pub const Snap = struct {
    type: []u8,
    /// The coordinates, or the path data of a path.
    coords: []u8,
    /// The options as a list of names and values.
    opts: []u8,
    /// The id of the item below, or 0 at the bottom. The marks of the
    /// tools (`editor.isMark`) do not count.
    below: u32,
    /// The id of the group of the item, or 0 for none.
    parent: u32 = 0,
    /// The id of the layer of the item.
    layer: u8 = 0,
    /// The serial of that layer: a later layer can have its id.
    layer_serial: u32 = 0,

    /// Takes the place that `item` has now.
    fn setPlace(s: *Snap, w: *const Widget, item: *const canvas.ItemT) void {
        const d = canvas.dataOf(w);
        var x = d.order.below(item);
        while (x) |b| : (x = d.order.below(b)) if (!editor.isMark(b)) break;
        s.below = if (x) |b| b.id else 0;
        s.parent = groups.parentId(d, item);
        s.layer = item.pos.layer;
        s.layer_serial = layers.serialOf(w, item.pos.layer);
    }

    /// The layer of the place, or null when the canvas no longer has it.
    fn layerNow(s: Snap, w: *const Widget) ?u8 {
        return if (layers.exists(w, s.layer) and layers.serialOf(w, s.layer) == s.layer_serial) s.layer else null;
    }

    /// Copies the place of `from`.
    fn takePlace(s: *Snap, from: Snap) void {
        s.below = from.below;
        s.parent = from.parent;
        s.layer = from.layer;
        s.layer_serial = from.layer_serial;
    }

    /// True when `a` and `b` have one state and, with `placed`, one place.
    fn same(a: ?Snap, b: ?Snap, placed: bool) bool {
        const x = a orelse return b == null;
        const y = b orelse return false;
        if (placed and (x.below != y.below or x.parent != y.parent or x.layer != y.layer or x.layer_serial != y.layer_serial)) return false;
        return std.mem.eql(u8, x.type, y.type) and std.mem.eql(u8, x.coords, y.coords) and std.mem.eql(u8, x.opts, y.opts);
    }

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
    /// The commands of the place of `before` and of `after`
    /// (`History.batch`).
    first: u32 = 0,
    last: u32 = 0,
    /// A command of the record changed the place of the item.
    placed: bool = false,

    fn deinit(r: Rec, gpa: std.mem.Allocator) void {
        if (r.before) |s| s.deinit(gpa);
        if (r.after) |s| s.deinit(gpa);
    }
};

const Step = struct {
    label: []u8,
    recs: []Rec,
    id: u64 = 0,

    fn deinit(s: Step, gpa: std.mem.Allocator) void {
        for (s.recs) |r| r.deinit(gpa);
        gpa.free(s.recs);
        gpa.free(s.label);
    }
};

pub const History = struct {
    on: bool = false,
    /// True while the history reads or applies: no record.
    busy: bool = false,
    limit: usize = 0,
    /// Counts the commands that the history records.
    batch: u32 = 0,
    steps: std.ArrayListUnmanaged(Step) = .empty,
    /// The count of the steps that are done; the rest are to redo.
    done: usize = 0,
    open: std.ArrayListUnmanaged(Rec) = .empty,
    /// The position with no step, the id of the open step, and the last id.
    base: u64 = 0,
    open_id: u64 = 0,
    serial: u64 = 0,

    /// The position: see the head of the file.
    pub fn position(h: *const History) u64 {
        if (h.open.items.len > 0) return h.open_id;
        if (h.done > 0) return h.steps.items[h.done - 1].id;
        return h.base;
    }

    /// The index of the last record of the item `id` in the open step.
    fn openRec(h: *const History, id: u32) ?usize {
        var i = h.open.items.len;
        while (i > 0) {
            i -= 1;
            if (h.open.items[i].id == id) return i;
        }
        return null;
    }

    /// True when the items `ids`, and no others, changed places from the
    /// first command of their last records on.
    fn sameItems(h: *const History, a: std.mem.Allocator, ids: []const u32) !bool {
        if (ids.len == 0) return false;
        const first = h.open.items[h.openRec(ids[0]) orelse return false].first;
        var left: std.AutoHashMapUnmanaged(u32, void) = .empty;
        defer left.deinit(a);
        for (ids) |id| try left.put(a, id, {});
        var i = h.open.items.len;
        while (i > 0) {
            i -= 1;
            const r = h.open.items[i];
            if (!r.placed) continue;
            if (left.remove(r.id)) {
                if (r.first != first) return false;
            } else if (r.last >= first) return false;
        }
        return left.count() == 0;
    }

    /// True when a subcommand must keep snapshots now.
    pub fn records(h: *const History) bool {
        return h.on and !h.busy;
    }

    pub fn deinit(h: *History, gpa: std.mem.Allocator) void {
        h.clear(gpa);
        h.steps.deinit(gpa);
        h.open.deinit(gpa);
    }

    fn clear(h: *History, gpa: std.mem.Allocator) void {
        h.base = h.position();
        for (h.steps.items) |s| s.deinit(gpa);
        h.steps.clearRetainingCapacity();
        for (h.open.items) |r| r.deinit(gpa);
        h.open.clearRetainingCapacity();
        h.done = 0;
    }

    fn dropRedo(h: *History, gpa: std.mem.Allocator) void {
        for (h.steps.items[h.done..]) |s| s.deinit(gpa);
        h.steps.shrinkRetainingCapacity(h.done);
    }

    /// Closes the open step with LABEL. An empty open step makes no step.
    fn mark(h: *History, gpa: std.mem.Allocator, label: []const u8) !void {
        if (h.open.items.len == 0) return;
        h.dropRedo(gpa);
        const l = try gpa.dupe(u8, label);
        errdefer gpa.free(l);
        const recs = try h.open.toOwnedSlice(gpa);
        errdefer gpa.free(recs);
        try h.steps.append(gpa, .{ .label = l, .recs = recs, .id = h.open_id });
        h.done = h.steps.items.len;
        if (h.limit > 0) while (h.steps.items.len > h.limit) {
            h.steps.items[0].deinit(gpa);
            _ = h.steps.orderedRemove(0);
            h.done -= 1;
        };
    }
};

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
    defer h.busy = was;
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
    for (@import("items.zig").optsOf(item.type)) |o| if (o.ext) {
        try pairs.append(a, .{ .str = o.name });
        try pairs.append(a, try eval(it, &.{ p, .{ .str = "itemcget" }, idv, .{ .str = o.name } }));
    };
    const opts = try it.str(try ztcl.value.wrapList(a, pairs.items));
    const t = try gpa.dupe(u8, ty);
    errdefer gpa.free(t);
    const c = try gpa.dupe(u8, coords);
    errdefer gpa.free(c);
    var s: Snap = .{ .type = t, .coords = c, .opts = try gpa.dupe(u8, opts), .below = 0 };
    s.setPlace(w, item);
    return s;
}

/// Puts the items `ids` in the open step with their states before a
/// command. `placed`: the command changes the places of the items, or
/// deletes them.
pub fn begin(w: *Widget, it: *ztcl.Interp, ids: []const u32, placed: bool) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const h = &d.history;
    const from = h.open.items.len;
    errdefer forget(w, from);
    const again = placed and try h.sameItems(it.alloc(), ids);
    // The records whose place changes for the first time. They change
    // after the last snapshot, which can fail.
    var first: std.ArrayListUnmanaged(usize) = .empty;
    for (ids) |id| {
        if (h.openRec(id)) |i| {
            const r = &h.open.items[i];
            if (again or !placed or r.first == h.batch) continue;
            if (!r.placed) {
                try first.append(it.alloc(), i);
                continue;
            }
        }
        const s = try snap(w, it, id);
        errdefer if (s) |x| x.deinit(w.app.gpa);
        try h.open.append(w.app.gpa, .{ .id = id, .before = s, .after = null, .first = h.batch, .last = h.batch, .placed = placed });
    }
    for (first.items) |i| {
        // The record keeps the old state, and has the place of now.
        const r = &h.open.items[i];
        if (r.before) |*b| if (d.store.get(r.id)) |item| b.setPlace(w, item);
        r.placed = true;
        r.first = h.batch;
        r.last = h.batch;
    }
}

/// Keeps the states of the items `ids` after a command, after `begin` with
/// the same `ids` and `placed`.
pub fn finish(w: *Widget, it: *ztcl.Interp, from: usize, ids: []const u32, placed: bool) ztcl.Error!void {
    for (ids) |id| after(w, it, id, placed) catch |e| {
        settle(w, it, from, ids, placed);
        return e;
    };
}

/// Records the new items `ids`.
pub fn created(w: *Widget, it: *ztcl.Interp, ids: []const u32) ztcl.Error!void {
    const h = &canvas.dataOf(w).history;
    const from = h.open.items.len;
    for (ids, 0..) |id, i| after(w, it, id, true) catch |e| {
        // `settle` needs a record of each item. The item of the error has
        // one already, except when there was no memory for it.
        for (ids[i..], 0..) |x, k| {
            if (k == 0 and h.openRec(x) != null) continue;
            h.open.append(w.app.gpa, .{ .id = x, .before = null, .after = null, .first = h.batch, .last = h.batch, .placed = true }) catch break;
        }
        settle(w, it, from, ids, true);
        return e;
    };
}

/// Ends the records of a command that failed, or whose states after it
/// failed, after `begin` with the same
/// `ids` and `placed`. `from` is the count of the records before `begin`.
/// A new record of an item that did not change goes away, and an item that
/// changed before the error gets its state of now. When a command with
/// `placed` changed one item, each item keeps its record: an item that
/// moved with the item below it has the same `below`. The error of the
/// command stays the error of the interpreter.
pub fn settle(w: *Widget, it: *ztcl.Interp, from: usize, ids: []const u32, placed: bool) void {
    const h = &canvas.dataOf(w).history;
    const gpa = w.app.gpa;
    const saved = ztcl.probe.Saved.take(it);
    defer {
        saved.back(it);
        it.compute_limit -|= ids.len;
    }
    // The command can have failed at the compute limit.
    it.compute_limit = std.math.maxInt(u64);
    const all = placed and for (ids) |id| {
        if (differs(w, it, from, id, placed)) break true;
    } else false;
    var i = ids.len;
    while (i > 0) {
        i -= 1;
        const k = h.openRec(ids[i]) orelse continue;
        if (all or differs(w, it, from, ids[i], placed)) {
            if (after(w, it, ids[i], placed)) |_| continue else |_| {}
        }
        if (k >= from) h.open.orderedRemove(k).deinit(gpa);
    }
}

/// True when the item ID is not in the state that its record has: the
/// "after" of a record from before the command, else the "before".
fn differs(w: *Widget, it: *ztcl.Interp, from: usize, id: u32, placed: bool) bool {
    const h = &canvas.dataOf(w).history;
    const k = h.openRec(id) orelse return false;
    const now = snap(w, it, id) catch return false;
    defer if (now) |s| s.deinit(w.app.gpa);
    const r = h.open.items[k];
    return !Snap.same(now, if (k < from) r.after else r.before, placed);
}

/// Drops the records of the open step from the index `from` on.
fn forget(w: *Widget, from: usize) void {
    const h = &canvas.dataOf(w).history;
    for (h.open.items[from..]) |r| r.deinit(w.app.gpa);
    h.open.shrinkRetainingCapacity(from);
}

/// Keeps the state of the item ID after a change. A change after an
/// undo drops the steps to redo.
pub fn after(w: *Widget, it: *ztcl.Interp, id: u32, placed: bool) ztcl.Error!void {
    const gpa = w.app.gpa;
    const h = &canvas.dataOf(w).history;
    h.dropRedo(gpa);
    const i = h.openRec(id) orelse blk: {
        // A create: no item before.
        try h.open.append(gpa, .{ .id = id, .before = null, .after = null, .first = h.batch, .last = h.batch, .placed = true });
        break :blk h.open.items.len - 1;
    };
    var s = try snap(w, it, id);
    const r = &h.open.items[i];
    if (r.after) |old| {
        // The place of the last command that changed it.
        if (!placed) if (s) |*x| x.takePlace(old);
        old.deinit(gpa);
    }
    r.after = s;
    if (placed) r.last = h.batch;
    h.serial += 1;
    h.open_id = h.serial;
    w.app.historyChanged(w);
}

/// The position of the history of the canvas `w`.
pub fn position(w: *Widget) u64 {
    return canvas.dataOf(w).history.position();
}

/// Puts the item ID in the state S, or deletes it for no state. A new
/// item is at the top.
fn applyState(w: *Widget, it: *ztcl.Interp, id: u32, s: ?Snap) ztcl.Error!void {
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
    const sel_tag: ?[]const u8 = if (d.editor) |e| e.tag else null;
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
}

/// `move`: the item goes to the place of `s`.
const Target = struct { id: u32, s: ?Snap, batch: u32, move: bool, done: bool = false, waits: bool = false };

/// Undoes or redoes the records of a step. See the head of the file.
fn applyStep(w: *Widget, it: *ztcl.Interp, recs: []const Rec, undo: bool) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const a = it.alloc();
    const all = try a.alloc(Target, recs.len);
    for (recs, all) |r, *x| x.* = .{ .id = r.id, .s = if (undo) r.before else r.after, .batch = if (undo) r.first else r.last, .move = r.placed and (if (undo) r.before else r.after) != null };
    // An undo goes from the last command to the first.
    std.mem.sort(Target, all, undo, struct {
        fn lt(back: bool, x: Target, y: Target) bool {
            return if (back) x.batch > y.batch else x.batch < y.batch;
        }
    }.lt);
    var from: usize = 0;
    while (from < all.len) {
        var to = from + 1;
        while (to < all.len and all[to].batch == all[from].batch) to += 1;
        const part = all[from..to];
        from = to;
        for (part) |x| if (x.s != null) try applyState(w, it, x.id, x.s);
        try placeAll(w, a, part);
        // An item can stay in the layer below its own while an item that
        // had to go was above it. From the last item to the first, each
        // one now has its neighbors.
        var n = part.len;
        while (n > 0) {
            n -= 1;
            if (!part[n].move) continue;
            const s = part[n].s.?;
            const item = d.store.get(part[n].id) orelse continue;
            if (s.parent == 0) if (s.layerNow(w)) |l| if (item.pos.layer != l) try place(w, a, item.id, s);
        }
        // The records of a delete are in display order: from the last to
        // the first, each group is empty when it goes.
        var k = part.len;
        while (k > 0) {
            k -= 1;
            const x = part[k];
            if (x.s != null) continue;
            const item = d.store.get(x.id) orelse continue;
            // An item that is still in a deleted group has a place of its
            // own in another record.
            if (item.type == .group) try groups.dissolve(d, a, item);
            try applyState(w, it, x.id, null);
        }
    }
    canvas.changed(w);
}

/// Puts each item of `part` with `move` into its group, just above
/// the item below it. An item waits for the ones of `part` that hold the
/// item below it, or are it: they come before it in the display order.
fn placeAll(w: *Widget, a: std.mem.Allocator, part: []Target) ztcl.Error!void {
    var at: std.AutoHashMapUnmanaged(u32, usize) = .empty;
    for (part, 0..) |x, i| if (x.move) try at.put(a, x.id, i);
    var stack: std.ArrayListUnmanaged(usize) = .empty;
    for (part, 0..) |x, i| {
        if (!x.move) continue;
        try stack.append(a, i);
        while (stack.items.len > 0) {
            const k = stack.items[stack.items.len - 1];
            const t = &part[k];
            if (!t.done) {
                t.waits = true;
                if (waitsFor(canvas.dataOf(w), part, &at, t.s.?)) |n| {
                    try stack.append(a, n);
                    continue;
                }
                try place(w, a, t.id, t.s.?);
                t.done = true;
            }
            _ = stack.pop();
        }
    }
}

/// The next item of `part` to place before an item with the state `s`.
fn waitsFor(d: *const canvas.Data, part: []const Target, at: *const std.AutoHashMapUnmanaged(u32, usize), s: Snap) ?usize {
    var id = s.below;
    while (id != 0 and id != s.parent) {
        // An item that waits already is above this one in the stack.
        if (at.get(id)) |i| if (!part[i].done and !part[i].waits) return i;
        id = d.parents.get(id) orelse 0;
    }
    return null;
}

/// Puts the item ID into the group and at the place of the state `s`. An
/// item whose neighbor is gone (the history does not record it) stays, or
/// goes to the top of the layer of `s`. An item stays when its group has
/// no room for its levels now.
fn place(w: *Widget, a: std.mem.Allocator, id: u32, s: Snap) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const item = d.store.get(id) orelse return;
    const parent: ?*canvas.ItemT = if (s.parent == 0) null else d.store.get(s.parent) orelse return;
    if (parent) |p| if (p == item or p.type != .group or (groups.holdsAny(d, item) and groups.isUnder(d, p, item))) return;
    const old = groups.parentId(d, item);
    if (parent) |p| if (s.parent != old and !try groups.fitsLevels(d, a, item, p)) return;
    const under = d.order.below(item);
    const layer = s.layerNow(w);
    var to: groups.Dest = .{ .parent = parent, .layer = layer };
    if (s.below == s.parent) {
        to.place = .bottom;
    } else blk: {
        if (d.store.get(s.below)) |b| if (groups.childHolding(d, parent, b)) |c| {
            if (c == item) return;
            to.place = .{ .above = c };
            var next = d.order.above(groups.lastOf(d, c));
            if (next == item) next = d.order.above(groups.lastOf(d, item));
            if (layer) |l| if (!layers.fits(w, c, next, l)) {
                to.layer = null;
            };
            break :blk;
        };
        if (old == s.parent and (parent != null or (layer orelse item.pos.layer) == item.pos.layer)) return;
    }
    try groups.move(w, item, to);
    if (groups.parentId(d, item) != old) changes.record(w, id, .group) else if (d.order.below(item) != under) changes.record(w, id, .order);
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
fn recsValue(it: *ztcl.Interp, recs: []const Rec) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (recs) |r| {
        const idv: Value = .{ .int = r.id };
        if (r.before == null or r.after == null) {
            const s = (r.before orelse r.after) orelse continue;
            const kind = if (r.before == null) "create" else "delete";
            try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = kind }, idv, .{ .str = s.type }, .{ .str = s.coords }, .{ .str = s.opts } }));
            if (s.parent != 0) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = if (r.before == null) 0 else s.parent }, .{ .int = if (r.before == null) s.parent else 0 } }));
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
        if (b.parent != f.parent) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = b.parent }, .{ .int = f.parent } }));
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
        try h.mark(gpa, if (args.len == 2) try it.str(args[1]) else "");
        return Value.empty;
    }
    if (eql(u8, op, "undo") or eql(u8, op, "redo")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        // Changes after the last mark are a step of their own.
        try h.mark(gpa, "");
        const undo = eql(u8, op, "undo");
        if (undo and h.done == 0) return .{ .int = 0 };
        if (!undo and h.done == h.steps.items.len) return .{ .int = 0 };
        const step = h.steps.items[if (undo) h.done - 1 else h.done];
        h.busy = true;
        defer h.busy = false;
        try applyStep(w, it, step.recs, undo);
        if (undo) h.done -= 1 else h.done += 1;
        w.app.historyChanged(w);
        if (canvas.dataOf(w).editor) |e| try editor.refresh(w, it, e);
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
        return recsValue(it, h.steps.items[@intCast(k)].recs);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", op, "bad option \"{s}\": must be clear, get, mark, off, on, quiet, redo, steps, or undo", .{op});
}
