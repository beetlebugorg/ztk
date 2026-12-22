//! `CANVAS history` (ztk#1275, ticket F5 of docs/dev/canvas-scene.md):
//! undo and redo of the changes of the drawing.
//!
//! With `history on`, each subcommand that changes items (the plan of
//! `changes.zig`) keeps a snapshot of each of its items before the run
//! and after it. A snapshot is the state of the item as a script reads
//! it: the type, the coordinates (the path data for a path), each option
//! with its value from `itemconfigure` and each option of ztk (`-transform`,
//! `-opacity`, and the others that `itemconfigure` does not list), and the id of the item below it
//! (`find below`), or no snapshot for no item. The records of the
//! changes after the last `mark` make the open step. A second change of
//! an item in the same step keeps the first "before" and the last
//! "after", so a step holds one record for each item.
//!
//! An undo puts each item of the step back to its "before", from the
//! last record to the first, and a redo to its "after", from the first
//! to the last. A state goes back through the commands of the canvas, as
//! a script would do it: `delete`, `create`, `coords`, `itemconfigure`,
//! `raise`, and `lower`. So the bindings and `<<CanvasChanged>>` see the
//! same changes. An item that comes back gets its old id: `create` takes
//! the id of `Data.reuse_id` once.
//!
//! A trace on the canvas can run a script while the history reads a
//! snapshot or applies a step. A `clear` or an `off` of that script waits
//! for the end of the work, and `mark`, `undo`, and `redo` do nothing.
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
const Widget = widget.Widget;
const Value = ztcl.Value;

/// The state of an item, in strings of the memory of the canvas.
pub const Snap = struct {
    type: []u8,
    /// The coordinates, or the path data of a path.
    coords: []u8,
    /// The options as a list of names and values.
    opts: []u8,
    /// The id of the item below, or 0 at the bottom.
    below: u32,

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
    /// A script asked for `clear` while `busy` was true.
    clear_later: bool = false,
    limit: usize = 0,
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

    /// True when a subcommand must keep snapshots now.
    pub fn records(h: *const History) bool {
        return h.on and !h.busy;
    }

    pub fn deinit(h: *History, gpa: std.mem.Allocator) void {
        h.clear(gpa);
        h.steps.deinit(gpa);
        h.open.deinit(gpa);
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
    for (@import("items.zig").optsOf(item.type)) |o| if (o.ext) {
        try pairs.append(a, .{ .str = o.name });
        try pairs.append(a, try eval(it, &.{ p, .{ .str = "itemcget" }, idv, .{ .str = o.name } }));
    };
    const opts = try it.str(try ztcl.value.wrapList(a, pairs.items));
    const below_v = try it.str(try eval(it, &.{ p, .{ .str = "find" }, .{ .str = "below" }, idv }));
    const below: u32 = std.fmt.parseInt(u32, below_v, 10) catch 0;
    const t = try gpa.dupe(u8, ty);
    errdefer gpa.free(t);
    const c = try gpa.dupe(u8, coords);
    errdefer gpa.free(c);
    return .{ .type = t, .coords = c, .opts = try gpa.dupe(u8, opts), .below = below };
}

/// Puts the item ID in the open step with its state before a change:
/// the first change of the item in the step keeps it.
pub fn before(w: *Widget, it: *ztcl.Interp, id: u32) ztcl.Error!void {
    const h = &canvas.dataOf(w).history;
    for (h.open.items) |r| if (r.id == id) return;
    const s = try snap(w, it, id);
    errdefer if (s) |x| x.deinit(w.app.gpa);
    if (!h.on) {
        // A script in the snapshot turned the history off.
        if (s) |x| x.deinit(w.app.gpa);
        return;
    }
    try h.open.append(w.app.gpa, .{ .id = id, .before = s, .after = null });
}

/// Keeps the state of the item ID after a change. A change after an
/// undo drops the steps to redo. `new` is true for a create.
pub fn after(w: *Widget, it: *ztcl.Interp, id: u32, new: bool) ztcl.Error!void {
    const gpa = w.app.gpa;
    const h = &canvas.dataOf(w).history;
    // The snapshot first: a script in it can clear the history.
    const s = try snap(w, it, id);
    errdefer if (s) |x| x.deinit(gpa);
    h.dropRedo(gpa);
    const i = for (h.open.items, 0..) |r, i| {
        if (r.id == id) break i;
    } else blk: {
        if (!new or !h.on) {
            if (s) |x| x.deinit(gpa);
            return;
        }
        // A create: no item before.
        try h.open.append(gpa, .{ .id = id, .before = null, .after = null });
        break :blk h.open.items.len - 1;
    };
    const r = &h.open.items[i];
    if (r.after) |old| old.deinit(gpa);
    r.after = s;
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
        const s = snap(w, it, id) catch null;
        defer if (s) |x| x.deinit(gpa);
        const i = for (h.open.items, 0..) |r, i| {
            if (r.id == id) break i;
        } else continue;
        const r = h.open.items[i];
        // A record of an earlier subcommand has its state after it. A
        // record with none is new, or is of a deleted item, which no
        // subcommand finds.
        if (!same(if (r.after) |x| x else r.before, s)) {
            after(w, it, id, false) catch {};
        } else if (r.after == null and (s != null or r.before == null)) {
            r.deinit(gpa);
            _ = h.open.orderedRemove(i);
        }
    }
}

fn same(x: ?Snap, y: ?Snap) bool {
    const a = x orelse return y == null;
    const b = y orelse return false;
    const eql = std.mem.eql;
    return a.below == b.below and eql(u8, a.type, b.type) and eql(u8, a.coords, b.coords) and eql(u8, a.opts, b.opts);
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
    if (st.below == 0) {
        _ = try eval(it, &.{ p, .{ .str = "lower" }, idv });
    } else if (d.store.get(st.below)) |b| if (!b.deleted) {
        _ = try eval(it, &.{ p, .{ .str = "raise" }, idv, .{ .int = st.below } });
    };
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
        try h.mark(gpa, if (args.len == 2) try it.str(args[1]) else "");
        return Value.empty;
    }
    if (eql(u8, op, "undo") or eql(u8, op, "redo")) {
        if (args.len != 1) return it.fail(usage, .{w.path});
        if (h.busy) return .{ .int = 0 };
        // Changes after the last mark are a step of their own.
        try h.mark(gpa, "");
        const undo = eql(u8, op, "undo");
        if (undo and h.done == 0) return .{ .int = 0 };
        if (!undo and h.done == h.steps.items.len) return .{ .int = 0 };
        const step = h.steps.items[if (undo) h.done - 1 else h.done];
        h.busy = true;
        defer h.endWork(w, false);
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
        return recsValue(it, h.steps.items[@intCast(k)].recs);
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", op, "bad option \"{s}\": must be clear, get, mark, off, on, quiet, redo, steps, or undo", .{op});
}
