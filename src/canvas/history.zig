//! `CANVAS history` (ztk#1275, ticket F5 of docs/dev/canvas-scene.md):
//! undo and redo of the changes of the drawing.
//!
//! With `history on`, each subcommand that changes items (the plan of
//! `changes.zig`) keeps their states. A state (`Snap`) is what a script
//! reads: the type, the coordinates (the path data for a path), and each
//! option with its value, from `itemconfigure` and then each option of ztk
//! (`-transform`, `-opacity`, and the others that `itemconfigure` does not
//! list). The changes after the last `mark` make the open step. The open
//! step has one record (`Rec`) for each item that a command touched, with
//! the state before the step and the state after it. So its size and the
//! work of its undo depend on the count of these items, and the count of
//! the commands does not matter (ztk#2481).
//!
//! No limit stops the record of a change:
//!
//! - `begin` runs before the command. It charges one compute unit for each
//!   item, takes the states of the items that have no record yet, and makes
//!   the memory of the records. When it fails, nothing changed.
//! - `commit` runs after the command, with no script and no memory of the
//!   interpreter. When the system has no memory for a state, the record
//!   is `stale`, and `mark` reads the state.
//! - A command that failed gets `commit` only for the items that differ
//!   from before (`differs`). With none, the history stays as it was, with
//!   its steps to redo.
//!
//! The place of an item is its group, the sibling just below it, and its
//! layer. A command with `placed` (`raise`, `delete`, `group add`, and
//! others) touches the places of its items. In each list of siblings, the
//! items that no command of the step touched keep their relative order. So
//! the order before the step follows from one sibling for each touched
//! item:
//!
//! - At the first touch, `anchorOf` goes down from the item to the next
//!   sibling that the step did not touch. The touched items that were
//!   between the two at the start of the step are a chain from that
//!   sibling. `History.tail` has the last item of each chain, and that item
//!   was just below (`chain`).
//! - The place after the step is read from the canvas at the mark
//!   (`readPlaces`), and before a script of `quiet`, which it leaves out.
//!
//! An undo and a redo set the states of all items of the step with the
//! commands of the canvas, then put the touched items in place in one pass
//! over the canvas (`arrange.zig`), and then delete the items that the
//! step made, the inner ones first. An item that comes back gets its old
//! id: `create` takes the id of `Data.reuse_id` once. `changes` records
//! all of it, so `<<CanvasChanged>>` shows it.
//!
//! The places leave out the marks of the tools of `ztk::canvas`, which an
//! undo makes again.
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
const arrange = @import("arrange.zig");
const changes = @import("changes.zig");
const create = @import("create.zig");
const editor = @import("editor.zig");
const extent = @import("extent.zig");
const groups = @import("groups.zig");
const items = @import("items.zig");
const layers = @import("layers.zig");
const pathdata = @import("../draw/pathdata.zig");
const search = @import("search.zig");
const ItemT = canvas.ItemT;
const Widget = widget.Widget;
const Value = ztcl.Value;

/// The state of an item, in strings of the memory of the canvas.
pub const Snap = struct {
    type: []const u8,
    /// The coordinates, or the path data of a path.
    coords: []u8,
    /// The options as a list of names and values.
    opts: []u8,
    place: Place = .{},

    fn deinit(s: Snap, gpa: std.mem.Allocator) void {
        gpa.free(s.coords);
        gpa.free(s.opts);
    }
};

/// The place of an item. Only a record with `placed` has one.
pub const Place = struct {
    /// The id of the group of the item, or 0 for none.
    parent: u32 = 0,
    /// The id of the sibling just below the item, or 0 at the bottom.
    prev: u32 = 0,
    /// The id of the item just below in the display order, or 0, for
    /// `history get`.
    below: u32 = 0,
    layer: u8 = 0,
    /// The serial of that layer: a later layer can have its id.
    layer_serial: u32 = 0,

    /// The layer of the place, or null when the canvas no longer has it.
    pub fn layerNow(p: Place, w: *const Widget) ?u8 {
        return if (layers.exists(w, p.layer) and layers.serialOf(w, p.layer) == p.layer_serial) p.layer else null;
    }

    /// The place that `item` has now.
    fn of(w: *const Widget, item: *ItemT) Place {
        const d = canvas.dataOf(w);
        var b = d.order.below(item);
        while (b) |x| : (b = d.order.below(x)) if (!editor.isMark(x)) break;
        var s = groups.prevSibling(d, item);
        while (s) |x| : (s = groups.prevSibling(d, x)) if (!editor.isMark(x)) break;
        return .{
            .parent = groups.parentId(d, item),
            .prev = if (s) |x| x.id else 0,
            .below = if (b) |x| x.id else 0,
            .layer = item.pos.layer,
            .layer_serial = layers.serialOf(w, item.pos.layer),
        };
    }
};

const Rec = struct {
    id: u32,
    before: ?Snap,
    after: ?Snap = null,
    /// A command of the step touched the place of the item.
    placed: bool = false,
    /// `after` is not the state after the last command: there was no
    /// memory to read it.
    stale: bool = false,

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
    /// True while the history applies a step: no record.
    busy: bool = false,
    limit: usize = 0,
    steps: std.ArrayListUnmanaged(Step) = .empty,
    /// The count of the steps that are done; the rest are to redo.
    done: usize = 0,
    /// The records of the open step, one for each item.
    open: std.ArrayListUnmanaged(Rec) = .empty,
    /// The place in `open` of the record of each item id.
    index: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    /// The last item of each chain of the open step, by the group and the
    /// sibling that the chain starts from (`chainKey`): see the head of
    /// the file.
    tail: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    /// A command touched places after the last `readPlaces`.
    places_stale: bool = false,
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

    /// True when a subcommand must keep states now.
    pub fn records(h: *const History) bool {
        return h.on and !h.busy;
    }

    /// True when a command of the open step touched the place of the item.
    fn isPlaced(h: *const History, id: u32) bool {
        return if (h.index.get(id)) |i| h.open.items[i].placed else false;
    }

    pub fn deinit(h: *History, gpa: std.mem.Allocator) void {
        h.clear(gpa);
        h.steps.deinit(gpa);
        h.open.deinit(gpa);
        h.index.deinit(gpa);
        h.tail.deinit(gpa);
    }

    fn clear(h: *History, gpa: std.mem.Allocator) void {
        h.base = h.position();
        for (h.steps.items) |s| s.deinit(gpa);
        h.steps.clearRetainingCapacity();
        for (h.open.items) |r| r.deinit(gpa);
        h.open.clearRetainingCapacity();
        h.closed(gpa);
        h.done = 0;
    }

    /// Empties the tables of the open step.
    fn closed(h: *History, gpa: std.mem.Allocator) void {
        // The clear of a table costs its capacity, so a large one goes.
        inline for (.{ &h.index, &h.tail }) |m| {
            if (m.capacity() > 1024) m.clearAndFree(gpa) else m.clearRetainingCapacity();
        }
        h.places_stale = false;
    }

    fn dropRedo(h: *History, gpa: std.mem.Allocator) void {
        for (h.steps.items[h.done..]) |s| s.deinit(gpa);
        h.steps.shrinkRetainingCapacity(h.done);
    }

    /// The open step has a change: it gets a new id.
    fn touched(h: *History, w: *Widget) void {
        h.serial += 1;
        h.open_id = h.serial;
        w.app.historyChanged(w);
    }

    /// Makes the memory of `n` more records.
    fn room(h: *History, gpa: std.mem.Allocator, n: usize) error{OutOfMemory}!void {
        try h.open.ensureUnusedCapacity(gpa, n);
        try h.index.ensureUnusedCapacity(gpa, @intCast(n));
        try h.tail.ensureUnusedCapacity(gpa, @intCast(n));
    }

    /// Puts `r` in the open step, in the memory of `room`.
    fn add(h: *History, r: Rec) u32 {
        const i: u32 = @intCast(h.open.items.len);
        h.index.putAssumeCapacity(r.id, i);
        h.open.appendAssumeCapacity(r);
        return i;
    }

    /// The sibling that was just below the item `id` at the start of the
    /// step, for its first touch: `anchor` is the next sibling below it
    /// that the step did not touch, in the group `parent`.
    fn chain(h: *History, parent: u32, anchor: u32, id: u32) u32 {
        // The items that were above `id` join the chain with it.
        const last = if (h.tail.fetchRemove(chainKey(parent, id))) |kv| kv.value else id;
        const got = h.tail.getOrPutAssumeCapacity(chainKey(parent, anchor));
        const prev = if (got.found_existing) got.value_ptr.* else anchor;
        got.value_ptr.* = last;
        return prev;
    }
};

pub fn chainKey(parent: u32, sibling: u32) u64 {
    return @as(u64, parent) << 32 | sibling;
}

fn eval(it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
    return it.evalWords(words);
}

/// The state of `item`, with no script and no memory of the interpreter.
/// `scratch` loses what it had.
fn read(w: *Widget, it: *ztcl.Interp, item: *ItemT, scratch: *std.heap.ArenaAllocator) error{OutOfMemory}!Snap {
    const gpa = w.app.gpa;
    _ = scratch.reset(.retain_capacity);
    const a = scratch.allocator();
    const tcl9 = it.tcl9();
    const coords: []const u8 = if (item.type == .path)
        pathdata.format(a, item.pathSegs(gpa)) catch return error.OutOfMemory
    else blk: {
        var out: std.ArrayList(u8) = .empty;
        for (item.coords(), 0..) |c, k| {
            if (k > 0) try out.append(a, ' ');
            try out.appendSlice(a, try options.formatDouble(a, c));
        }
        break :blk out.items;
    };
    var words: std.ArrayListUnmanaged([]const u8) = .empty;
    const opts = items.optsOf(item.type);
    for (opts, 0..) |o, i| if (items.listed(o, item.style.vals[i] != null)) {
        try words.appendSlice(a, &.{ o.name, try optText(a, tcl9, item, i, coords) });
        // The entry of the -height of an arc of Tk 9.1 (itemconfigure).
        if (tcl9 and item.type == .arc and o.field == .fill) try words.appendSlice(a, &.{ "-height", "0.0" });
    };
    // The options of ztk are not in the list of `itemconfigure` with no
    // option.
    for (opts, 0..) |o, i| if (o.ext) try words.appendSlice(a, &.{ o.name, try optText(a, tcl9, item, i, coords) });
    const c = try gpa.dupe(u8, coords);
    errdefer gpa.free(c);
    return .{ .type = items.type_names[@backingInt(item.type)], .coords = c, .opts = try gpa.dupe(u8, try listOf(a, words.items)) };
}

/// The text of the option `i` of `item`, as `itemcget` gives it. `path` is
/// the path data of a path.
fn optText(a: std.mem.Allocator, tcl9: bool, item: *const ItemT, i: usize, path: []const u8) error{OutOfMemory}![]const u8 {
    const o = items.optsOf(item.type)[i];
    if (o.field == .tags) return listOf(a, item.tagNames());
    if (o.field == .d) return path;
    if (item.style.vals[i]) |v| return v;
    if (o.field == .start or o.field == .extent) {
        if (try items.canonical(a, o.field, &item.style.attr)) |t| return t;
    }
    return items.defaultOf(item.type, o, tcl9);
}

fn listOf(a: std.mem.Allocator, words: []const []const u8) error{OutOfMemory}![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (words, 0..) |t, k| {
        if (k > 0) try out.append(a, ' ');
        try ztcl.value.appendElement(a, &out, t, k == 0);
    }
    return out.items;
}

/// A hash of the state of `item`: the texts of its options, its tags, and
/// its coordinates.
fn sumOf(item: *ItemT) u64 {
    var h = std.hash.Wyhash.init(0);
    const style = if (item.style.interned) item.style.hash else item.style.contentHash();
    h.update(std.mem.asBytes(&style));
    h.update(std.mem.sliceAsBytes(item.coords()));
    for (item.tagNames()) |t| {
        h.update(std.mem.asBytes(&t.len));
        h.update(t);
    }
    if (item.type == .path) for (item.ex().segs) |seg| {
        h.update(&.{@backingInt(std.meta.activeTag(seg))});
        if (seg == .arc) {
            const nums = [_]f64{ seg.arc.rx, seg.arc.ry, seg.arc.rot };
            h.update(std.mem.asBytes(&nums));
            h.update(&.{ @intFromBool(seg.arc.large), @intFromBool(seg.arc.sweep) });
        }
    };
    return h.final();
}

/// An item before a command.
pub const Before = struct {
    id: u32,
    sum: u64,
    place: Place = .{},
    /// The state for a new record.
    snap: ?Snap = null,
    /// `anchorOf` the item, for the first touch of its place.
    anchor: u32 = 0,
    /// The command changed the item.
    changed: bool = true,
};

/// Reads the items `ids` before a command, each one once. `placed`: the
/// command touches the places of the items, or deletes them. `hist`: the
/// history records the command. Then `commit` or `drop` must follow.
pub fn begin(w: *Widget, it: *ztcl.Interp, ids: []const u32, placed: bool, hist: bool) ztcl.Error![]Before {
    const d = canvas.dataOf(w);
    const h = &d.history;
    const a = it.alloc();
    const gpa = w.app.gpa;
    if (hist) try it.spendUnits(ids.len);
    const out = try a.alloc(Before, ids.len);
    var n: usize = 0;
    errdefer drop(w, out[0..n]);
    var seen: std.AutoHashMapUnmanaged(u32, void) = .empty;
    var anchors: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    if (hist) try seen.ensureTotalCapacity(a, @intCast(ids.len));
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    for (ids) |id| {
        const item = d.store.get(id) orelse continue;
        if (hist and seen.getOrPutAssumeCapacity(id).found_existing) continue;
        var b: Before = .{ .id = id, .sum = sumOf(item) };
        if (placed) b.place = .of(w, item);
        if (hist) {
            if (placed and !h.isPlaced(id)) {
                b.anchor = anchorOf(d, item, &anchors);
                try anchors.put(a, id, b.anchor);
            }
            if (!h.index.contains(id)) b.snap = try read(w, it, item, &scratch);
        }
        out[n] = b;
        n += 1;
    }
    if (hist) try h.room(gpa, n);
    return out[0..n];
}

/// The next sibling below `item` that no command of the step touched, or
/// 0. `anchors` has the anchors of the items of this command.
fn anchorOf(d: *const canvas.Data, item: *ItemT, anchors: *const std.AutoHashMapUnmanaged(u32, u32)) u32 {
    var s = groups.prevSibling(d, item);
    while (s) |x| : (s = groups.prevSibling(d, x)) {
        if (anchors.get(x.id)) |first| {
            // The items of a delete can come in any order, so an anchor can
            // itself be an item of this command that came after.
            var y = first;
            while (anchors.get(y)) |z| y = z;
            return y;
        }
        if (!d.history.isPlaced(x.id) and !editor.isMark(x)) return x.id;
    }
    return 0;
}

/// Frees the states that no record took.
pub fn drop(w: *Widget, list: []Before) void {
    for (list) |*b| if (b.snap) |s| {
        s.deinit(w.app.gpa);
        b.snap = null;
    };
}

/// Finds the items of `list` that a failed command changed (`changed`).
/// False when there is none. When a place changed, all items count: an item
/// that moved with the item below it has the same place to look at.
pub fn differs(w: *Widget, list: []Before, placed: bool) bool {
    const d = canvas.dataOf(w);
    var any = false;
    var all = false;
    for (list) |*b| {
        const moved = if (d.store.get(b.id)) |item| blk: {
            b.changed = sumOf(item) != b.sum;
            break :blk placed and !std.meta.eql(b.place, Place.of(w, item));
        } else true;
        if (moved) {
            b.changed = true;
            all = true;
        }
        any = any or b.changed;
    }
    if (all) for (list) |*b| {
        b.changed = true;
    };
    return any;
}

/// Records the items of `list` with `changed`, after the command. It
/// cannot fail.
pub fn commit(w: *Widget, it: *ztcl.Interp, list: []Before, placed: bool) void {
    const h = &canvas.dataOf(w).history;
    const gpa = w.app.gpa;
    defer drop(w, list);
    if (list.len == 0) return;
    // `begin` made this memory. A script of the command, such as the one
    // of a trace, can have used it.
    h.room(gpa, list.len) catch return;
    h.dropRedo(gpa);
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    for (list) |*b| {
        if (!b.changed) continue;
        const i = h.index.get(b.id) orelse blk: {
            // With no state, a script of the command closed the step.
            const s = b.snap orelse continue;
            b.snap = null;
            break :blk h.add(.{ .id = b.id, .before = s });
        };
        const r = &h.open.items[i];
        if (placed and !r.placed) {
            r.placed = true;
            if (r.before) |*s| {
                s.place = b.place;
                s.place.prev = h.chain(b.place.parent, b.anchor, b.id);
            }
        }
        readAfter(w, it, r, &scratch);
    }
    if (placed) h.places_stale = true;
    h.touched(w);
}

/// Makes the memory for the records of at most `n` new items, before the
/// command, and charges their compute units.
pub fn reserve(w: *Widget, it: *ztcl.Interp, n: usize) ztcl.Error!void {
    try it.spendUnits(n);
    try canvas.dataOf(w).history.room(w.app.gpa, n);
}

/// Records the new items with the ids from `first` up to `end`, after
/// `reserve`.
pub fn created(w: *Widget, it: *ztcl.Interp, first: u32, end: u32) void {
    const d = canvas.dataOf(w);
    const h = &d.history;
    const gpa = w.app.gpa;
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var any = false;
    for (first..end) |k| {
        const id: u32 = @intCast(k);
        // A script of the command can have recorded an item of its own.
        if (d.store.get(id) == null or h.index.contains(id)) continue;
        h.room(gpa, 1) catch break;
        if (!any) h.dropRedo(gpa);
        any = true;
        const i = h.add(.{ .id = id, .before = null, .placed = true });
        readAfter(w, it, &h.open.items[i], &scratch);
    }
    if (!any) return;
    h.places_stale = true;
    h.touched(w);
}

/// Gives `r` the state that its item has now.
fn readAfter(w: *Widget, it: *ztcl.Interp, r: *Rec, scratch: *std.heap.ArenaAllocator) void {
    var now: ?Snap = null;
    if (canvas.dataOf(w).store.get(r.id)) |item| {
        now = read(w, it, item, scratch) catch {
            r.stale = true;
            return;
        };
    }
    if (r.after) |old| {
        if (now) |*n| n.place = old.place;
        old.deinit(w.app.gpa);
    }
    r.after = now;
    r.stale = false;
}

/// Gives the records with `placed` the places that their items have now.
fn readPlaces(w: *Widget) void {
    const d = canvas.dataOf(w);
    const h = &d.history;
    if (!h.places_stale) return;
    h.places_stale = false;
    for (h.open.items) |*r| {
        if (!r.placed) continue;
        if (d.store.get(r.id)) |item| {
            if (r.after) |*s| s.place = .of(w, item);
        } else if (r.after) |s| {
            // A command with no record deleted it, such as `layer delete`.
            s.deinit(w.app.gpa);
            r.after = null;
        }
    }
}

/// The item just below in the display order at the start of the step, for
/// the place `p` of that time. `last` keeps the last child of each group.
fn startBelow(d: *const canvas.Data, p: Place, gpa: std.mem.Allocator, last: *std.AutoHashMapUnmanaged(u32, u32)) error{OutOfMemory}!u32 {
    if (p.prev == 0) return p.parent;
    // The last item in the run of the sibling below.
    var x = p.prev;
    for (0..groups.max_levels + 1) |_| {
        groups.count(1);
        const got = try last.getOrPut(gpa, x);
        if (!got.found_existing) {
            // The last child that the step did not touch, then its chain.
            var u: u32 = 0;
            if (d.store.get(x)) |g| if (groups.holdsAny(d, g)) {
                var c = groups.childHolding(d, g, groups.lastOf(d, g));
                while (c) |y| : (c = groups.prevSibling(d, y)) {
                    if (d.history.isPlaced(y.id) or editor.isMark(y)) continue;
                    u = y.id;
                    break;
                }
            };
            got.value_ptr.* = d.history.tail.get(chainKey(x, u)) orelse u;
        }
        if (got.value_ptr.* == 0) return x;
        x = got.value_ptr.*;
    }
    return x;
}

/// Closes the open step with LABEL. An empty open step makes no step. On
/// an error the step stays open.
fn mark(w: *Widget, it: *ztcl.Interp, label: []const u8) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const h = &d.history;
    const gpa = w.app.gpa;
    if (h.open.items.len == 0) return;
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    for (h.open.items) |*r| if (r.stale) {
        readAfter(w, it, r, &scratch);
        if (r.stale) return error.OutOfMemory;
    };
    readPlaces(w);
    var last: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer last.deinit(gpa);
    for (h.open.items) |*r| if (r.placed) if (r.before) |*s| {
        s.place.below = try startBelow(d, s.place, gpa, &last);
    };
    const l = try gpa.dupe(u8, label);
    errdefer gpa.free(l);
    try h.steps.ensureUnusedCapacity(gpa, 1);
    const recs = try h.open.toOwnedSlice(gpa);
    h.dropRedo(gpa);
    h.steps.appendAssumeCapacity(.{ .label = l, .recs = recs, .id = h.open_id });
    h.closed(gpa);
    h.done = h.steps.items.len;
    if (h.limit > 0) while (h.steps.items.len > h.limit) {
        h.steps.items[0].deinit(gpa);
        _ = h.steps.orderedRemove(0);
        h.done -= 1;
    };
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
        const cs = try it.list(.{ .str = st.coords });
        // `dchars` can leave a line with fewer points than `create` takes.
        const short = std.mem.eql(u8, st.type, "line") and cs.len < 4;
        if (std.mem.eql(u8, st.type, "path")) {
            try words.append(a, .{ .str = st.coords });
        } else if (short) {
            try words.appendNTimes(a, .{ .str = "0" }, 4);
        } else try words.appendSlice(a, cs);
        try words.appendSlice(a, opts);
        d.reuse_id = id;
        defer d.reuse_id = null;
        _ = try eval(it, words.items);
        if (short) try applyCoords(w, it, id, st.coords);
    } else {
        // The option -d of a path has its points, and a group has none.
        if (!std.mem.eql(u8, st.type, "path") and !std.mem.eql(u8, st.type, "group")) try applyCoords(w, it, id, st.coords);
        var words: std.ArrayListUnmanaged(Value) = .empty;
        const a = it.alloc();
        try words.appendSlice(a, &.{ p, .{ .str = "itemconfigure" }, idv });
        try words.appendSlice(a, opts);
        _ = try eval(it, words.items);
    }
}

/// Gives the item ID the coordinates of a state, of any count.
fn applyCoords(w: *Widget, it: *ztcl.Interp, id: u32, text: []const u8) ztcl.Error!void {
    const item = canvas.dataOf(w).store.get(id) orelse return;
    const words = try it.list(.{ .str = text });
    const cs = try it.alloc().alloc(f64, words.len);
    for (words, cs) |v, *c| c.* = std.fmt.parseFloat(f64, try it.str(v)) catch 0;
    try create.setCoords(w, item, cs);
    try create.keepChord(w, it, item);
    extent.touch(w, item);
    changes.record(w, id, .coords);
}

/// Undoes or redoes the records of a step. See the head of the file.
fn applyStep(w: *Widget, it: *ztcl.Interp, recs: []const Rec, undo: bool) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const a = it.alloc();
    for (recs) |r| if (if (undo) r.before else r.after) |s| try applyState(w, it, r.id, s);
    var moves: std.ArrayListUnmanaged(arrange.Move) = .empty;
    var gone: std.ArrayListUnmanaged(*ItemT) = .empty;
    for (recs) |r| {
        const item = d.store.get(r.id) orelse continue;
        if (if (undo) r.before else r.after) |s| {
            if (r.placed) try moves.append(a, .{ .item = item, .place = s.place });
        } else try gone.append(a, item);
    }
    try arrange.apply(w, moves.items);
    // From the last to the first in the display order, so each group is
    // empty when it goes.
    try search.sortByOrder(d, a, gone.items);
    var k = gone.items.len;
    while (k > 0) {
        k -= 1;
        // An item that is still in a deleted group is not in the step.
        if (gone.items[k].type == .group) try groups.dissolve(d, a, gone.items[k]);
        try applyState(w, it, gone.items[k].id, null);
    }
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
fn recsValue(it: *ztcl.Interp, recs: []const Rec) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (recs) |r| {
        const idv: Value = .{ .int = r.id };
        if (r.before == null or r.after == null) {
            const s = (r.before orelse r.after) orelse continue;
            const kind = if (r.before == null) "create" else "delete";
            try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = kind }, idv, .{ .str = s.type }, .{ .str = s.coords }, .{ .str = s.opts } }));
            if (s.place.parent != 0) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = if (r.before == null) 0 else s.place.parent }, .{ .int = if (r.before == null) s.place.parent else 0 } }));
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
        if (b.place.parent != f.place.parent) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "group" }, idv, .{ .int = b.place.parent }, .{ .int = f.place.parent } }));
        if (b.place.below != f.place.below) try out.append(a, try ztcl.value.newList(a, &.{ .{ .str = "order" }, idv, .{ .int = b.place.below }, .{ .int = f.place.below } }));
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
        readPlaces(w);
        const was = d.quiet;
        d.quiet = true;
        defer d.quiet = was;
        return it.eval(try it.str(args[1]));
    }
    if (eql(u8, op, "mark")) {
        if (args.len > 2) return it.fail(usage, .{w.path});
        try mark(w, it, if (args.len == 2) try it.str(args[1]) else "");
        return Value.empty;
    }
    if (eql(u8, op, "undo") or eql(u8, op, "redo")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        // Changes after the last mark are a step of their own.
        try mark(w, it, "");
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
