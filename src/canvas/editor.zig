//! `ztk::canvas`: the tools of an editor on a canvas (ztk#1277, ticket F7
//! of docs/dev/canvas-scene.md): a selection, handles that scale it, and
//! a marquee.
//!
//! `select PATH ?options?` turns the tool on. The bind tag
//! `ZtkCanvasSelect` goes after the canvas in its bind tags, so the
//! bindings of a script on the canvas and on its items still run. Its
//! bindings call `ztk::canvas event`, which this file handles:
//!
//! - A press picks the top item at the point (`events.hits`, the hit test
//!   of the bindings). An item that is not in the selection becomes the
//!   selection; with Shift, a press adds or takes away the item. A drag
//!   then moves the selection with `move`.
//! - A press on a handle drags it: `scale` scales the selection about the
//!   opposite handle, on one axis for a handle on an edge.
//! - A press on no item, with the marquee on, draws a dashed rectangle;
//!   at the release the items in it (enclosed or overlapping) become the
//!   selection, or join it with Shift.
//!
//! The selection is the items with the tag of `-tag` (`selected` by
//! default), so `find withtag`, `move`, and the other subcommands work on
//! it. The handles are eight squares and a dashed box around the `bbox`
//! of the selection, with the tag `ztk::handle`, of a size in window
//! pixels at each zoom. The handles, the marquee, and the tag of the
//! selection change the canvas with `Data.quiet` set: the history and
//! `<<CanvasChanged>>` do not see them, as a selection is no change of
//! the drawing. An undo and a redo draw the handles again. A move or a scale is a change of the items as any other; at the
//! release, with the history on, it closes a step ("Move" or "Scale").
//! `-command` runs with the path after each change of the selection.
//! `-snap OPTIONS` snaps a move of the selection with `CANVAS snap`, and
//! `-nosnapkey` names the key that turns the snap off (dragsnap.zig).
//!
//! `rulers` (rulers.zig) and `drag` (dragsnap.zig) are the tools of
//! ticket F8 (ztk#1278).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const events = @import("events.zig");
const view = @import("view.zig");
const dragsnap = @import("dragsnap.zig");
const rulers = @import("rulers.zig");
const Value = ztcl.Value;

pub const Marquee = enum { enclosed, overlapping, none };

pub const Editor = struct {
    tag: []u8,
    handles: bool = true,
    marquee: Marquee = .enclosed,
    command: []u8 = &.{},
    /// `-rotate`: a round handle above the box turns the selection.
    rotate: bool = false,
    /// `-groups`: a glob of the tags of groups. A press or the marquee on
    /// an item with such a tag selects each item with that tag.
    groups: []u8 = &.{},
    drag: enum { none, move, scale, rotate, marquee } = .none,
    /// The turn that the drag of the round handle gave so far, in degrees.
    turned: f64 = 0,
    /// The handle of a scale: 0 to 7 from the top left, clockwise.
    handle: u8 = 0,
    start: [2]f64 = .{ 0, 0 },
    last: [2]f64 = .{ 0, 0 },
    /// The box of the selection at the press.
    box: [4]f64 = .{ 0, 0, 0, 0 },
    /// The scale that the drag of a handle gave so far.
    applied: [2]f64 = .{ 1, 1 },
    add: bool = false,
    changed: bool = false,
    /// The snap of a move (`-snap`, `-nosnapkey`, dragsnap.zig), and the
    /// move it made so far.
    snap: dragsnap.Snap = .{},
    moved: [2]f64 = .{ 0, 0 },

    /// The calls that use the editor now. A script of `-command` can turn
    /// the editor off or destroy the canvas: `off` is then true, and the
    /// memory stays until the last `letGo`.
    uses: u32 = 0,
    off: bool = false,

    /// Keeps the memory of the editor over a script.
    pub fn hold(e: *Editor) void {
        e.uses += 1;
    }

    pub fn letGo(e: *Editor, gpa: std.mem.Allocator) void {
        e.uses -= 1;
        if (e.off and e.uses == 0) e.free(gpa);
    }

    /// Ends the editor. The caller takes it from the canvas.
    pub fn destroy(e: *Editor, gpa: std.mem.Allocator) void {
        e.off = true;
        if (e.uses == 0) e.free(gpa);
    }

    fn free(e: *Editor, gpa: std.mem.Allocator) void {
        gpa.free(e.tag);
        gpa.free(e.command);
        gpa.free(e.groups);
        e.snap.deinit(gpa);
        gpa.destroy(e);
    }
};

const handle_tag = "ztk::handle";
const marquee_tag = "ztk::marquee";

/// True for an item that a tool of `ztk::canvas` draws, such as a handle:
/// the tool makes it again, so it is no part of the drawing.
pub fn isMark(item: *const canvas.ItemT) bool {
    for (item.tagNames()) |t| {
        for ([_][]const u8{ handle_tag, marquee_tag, dragsnap.guide_tag, rulers.ruler_tag }) |m| if (std.mem.eql(u8, t, m)) return true;
    }
    return false;
}

const handle_px = 7.0;
/// The stem of the round handle of a turn, in window pixels.
const stem_px = 20.0;
/// The step of a turn with Shift, in degrees.
const turn_step = 15.0;

pub fn run(it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
    return it.evalWords(words);
}

pub fn s(x: []const u8) Value {
    return .{ .str = x };
}

pub fn num(it: *ztcl.Interp, x: f64) ztcl.Error!Value {
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d}", .{x}) };
}

/// Runs a change of the editor's own items: no history, no record.
pub fn quiet(w: *Widget, it: *ztcl.Interp, words: []const Value) ztcl.Error!Value {
    const d = canvas.dataOf(w);
    const was = d.quiet;
    d.quiet = true;
    defer d.quiet = was;
    return run(it, words);
}

/// The box of the selection, or null with no selected item.
fn selBox(w: *Widget, it: *ztcl.Interp, e: *const Editor) ztcl.Error!?[4]f64 {
    const b = try it.list(try run(it, &.{ s(w.path), s("bbox"), try own(it, e) }));
    if (b.len != 4) return null;
    var out: [4]f64 = undefined;
    for (b, &out) |v, *o| o.* = try it.real(v);
    return out;
}

fn handlePoint(b: [4]f64, k: u8) [2]f64 {
    const mx = (b[0] + b[2]) / 2;
    const my = (b[1] + b[3]) / 2;
    return switch (k) {
        0 => .{ b[0], b[1] },
        1 => .{ mx, b[1] },
        2 => .{ b[2], b[1] },
        3 => .{ b[2], my },
        4 => .{ b[2], b[3] },
        5 => .{ mx, b[3] },
        6 => .{ b[0], b[3] },
        else => .{ b[0], my },
    };
}

/// Draws the handles again around the selection, or takes them away. A
/// trace on the canvas can turn the editor off or give it another tag, so
/// this keeps the editor, and reads its tag again for each command.
pub fn refresh(w: *Widget, it: *ztcl.Interp, e: *Editor) ztcl.Error!void {
    const gpa = w.app.gpa;
    e.hold();
    defer e.letGo(gpa);
    if (e.off) return;
    _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(handle_tag) });
    if (!e.handles) return;
    const b = (try selBox(w, it, e)) orelse return;
    const h = handle_px / view.zoom(w) / 2;
    const a = it.alloc();
    // With more than one item, each item has a thin box of its own, so
    // the user sees which items the box of the selection holds (ztk#2369).
    const items = try it.list(try run(it, &.{ s(w.path), s("find"), s("withtag"), try own(it, e) }));
    if (items.len > 1) for (items) |id| {
        const ib = try it.list(try run(it, &.{ s(w.path), s("bbox"), id }));
        if (ib.len != 4) continue;
        _ = try quiet(w, it, &.{ s(w.path), s("create"), s("rectangle"), ib[0], ib[1], ib[2], ib[3], s("-outline"), s("#2a7fff"), s("-strokescale"), s("0"), s("-tags"), s(handle_tag) });
    };
    _ = try quiet(w, it, &.{ s(w.path), s("create"), s("rectangle"), try num(it, b[0]), try num(it, b[1]), try num(it, b[2]), try num(it, b[3]), s("-outline"), s("#2a7fff"), s("-dash"), s("4 2"), s("-tags"), s(handle_tag) });
    for (0..8) |k| {
        const p = handlePoint(b, @intCast(k));
        const tags = try std.fmt.allocPrint(a, "{s} {s}{d}", .{ handle_tag, handle_tag, k });
        _ = try quiet(w, it, &.{ s(w.path), s("create"), s("rectangle"), try num(it, p[0] - h), try num(it, p[1] - h), try num(it, p[0] + h), try num(it, p[1] + h), s("-fill"), s("white"), s("-outline"), s("#2a7fff"), s("-tags"), s(tags) });
    }
    if (!e.rotate) return;
    // The round handle sits on a stem above the middle of the top edge.
    const k = knob(w, b);
    const tags = try std.fmt.allocPrint(a, "{s} {s}r", .{ handle_tag, handle_tag });
    _ = try quiet(w, it, &.{ s(w.path), s("create"), s("line"), try num(it, k[0]), try num(it, b[1]), try num(it, k[0]), try num(it, k[1] + h), s("-fill"), s("#2a7fff"), s("-strokescale"), s("0"), s("-tags"), s(handle_tag) });
    _ = try quiet(w, it, &.{ s(w.path), s("create"), s("oval"), try num(it, k[0] - h), try num(it, k[1] - h), try num(it, k[0] + h), try num(it, k[1] + h), s("-fill"), s("white"), s("-outline"), s("#2a7fff"), s("-tags"), s(tags) });
}

/// The center of the round handle of a turn.
fn knob(w: *Widget, b: [4]f64) [2]f64 {
    return .{ (b[0] + b[2]) / 2, b[1] - stem_px / view.zoom(w) };
}

/// Adds to the selection each item of the groups of ID (`-groups`), or
/// with `remove`, takes them away.
fn withGroups(w: *Widget, it: *ztcl.Interp, e: *const Editor, id: Value, remove: bool) ztcl.Error!void {
    if (e.groups.len == 0) return;
    for (try it.list(try run(it, &.{ s(w.path), s("gettags"), id }))) |tv| {
        const t = try it.str(tv);
        if (!std.mem.eql(u8, try it.str(try run(it, &.{ s("::string"), s("match"), s(e.groups), s(t) })), "1")) continue;
        if (remove) {
            _ = try quiet(w, it, &.{ s(w.path), s("dtag"), s(t), try own(it, e) });
        } else _ = try quiet(w, it, &.{ s(w.path), s("addtag"), try own(it, e), s("withtag"), s(t) });
    }
}

/// Draws the handles again and runs `-command`. False when the script
/// turned the editor off or destroyed the canvas: the caller then stops.
fn notify(w: *Widget, it: *ztcl.Interp, e: *Editor) ztcl.Error!bool {
    try refresh(w, it, e);
    if (e.command.len == 0) return true;
    // The script can set another `-command`.
    const parts = try it.list(s(try it.alloc().dupe(u8, e.command)));
    const words = try it.alloc().alloc(Value, parts.len + 1);
    @memcpy(words[0..parts.len], parts);
    words[parts.len] = s(w.path);
    _ = try run(it, words);
    return !e.off and w.alive();
}

fn tagsOf(w: *Widget, it: *ztcl.Interp, id: u32) ztcl.Error![]const Value {
    return it.list(try run(it, &.{ s(w.path), s("gettags"), .{ .int = id } }));
}

fn hasTag(it: *ztcl.Interp, tags: []const Value, t: []const u8) ztcl.Error!bool {
    for (tags) |v| if (std.mem.eql(u8, try it.str(v), t)) return true;
    return false;
}

fn press(w: *Widget, it: *ztcl.Interp, e: *Editor, p: [2]f64, shift: bool) ztcl.Error!void {
    e.start = p;
    e.last = p;
    e.add = shift;
    e.changed = false;
    e.applied = .{ 1, 1 };
    e.drag = .none;
    var list: std.ArrayListUnmanaged(*canvas.ItemT) = .empty;
    defer list.deinit(w.app.gpa);
    _ = events.hits(w, p[0], p[1], events.closeEnough(w), .{}, w.app.gpa, &list) catch return error.OutOfMemory;
    var hit: ?u32 = null;
    for (list.items) |item| {
        const tags = try tagsOf(w, it, item.id);
        if (try hasTag(it, tags, marquee_tag)) continue;
        if (try hasTag(it, tags, handle_tag)) {
            for (tags) |v| {
                const t = try it.str(v);
                if (t.len == handle_tag.len + 1 and std.mem.startsWith(u8, t, handle_tag)) {
                    e.box = (try selBox(w, it, e)) orelse return;
                    if (t[handle_tag.len] == 'r') {
                        e.drag = .rotate;
                        e.turned = 0;
                        return;
                    }
                    e.drag = .scale;
                    e.handle = t[handle_tag.len] - '0';
                    return;
                }
            }
            continue;
        }
        hit = item.id;
        break;
    }
    if (hit) |id| {
        const selected = try hasTag(it, try tagsOf(w, it, id), e.tag);
        if (shift and selected) {
            // Shift on a selected item takes it away, with no drag.
            _ = try quiet(w, it, &.{ s(w.path), s("dtag"), .{ .int = id }, try own(it, e) });
            try withGroups(w, it, e, .{ .int = id }, true);
            _ = try notify(w, it, e);
            return;
        }
        if (!selected) {
            if (!shift) _ = try quiet(w, it, &.{ s(w.path), s("dtag"), try own(it, e), try own(it, e) });
            _ = try quiet(w, it, &.{ s(w.path), s("addtag"), try own(it, e), s("withtag"), .{ .int = id } });
            try withGroups(w, it, e, .{ .int = id }, false);
            if (!try notify(w, it, e)) return;
        }
        e.drag = .move;
        e.moved = .{ 0, 0 };
        e.box = (try dragsnap.boxOf(w, it, try it.alloc().dupe(u8, e.tag))) orelse e.box;
        return;
    }
    if (!shift) {
        const had = (try it.list(try run(it, &.{ s(w.path), s("find"), s("withtag"), try own(it, e) }))).len > 0;
        _ = try quiet(w, it, &.{ s(w.path), s("dtag"), try own(it, e), try own(it, e) });
        if (had and !try notify(w, it, e)) return;
    }
    if (e.marquee == .none) return;
    e.drag = .marquee;
    const v = try num(it, p[0]);
    const u = try num(it, p[1]);
    _ = try quiet(w, it, &.{ s(w.path), s("create"), s("rectangle"), v, u, v, u, s("-outline"), s("#2a7fff"), s("-dash"), s("2 2"), s("-tags"), s(marquee_tag) });
}

fn motion(w: *Widget, it: *ztcl.Interp, e: *Editor, p: [2]f64, state: i64) ztcl.Error!void {
    switch (e.drag) {
        .none => {},
        .move => {
            // The move of the pointer since the press, snapped with the
            // box of the selection at the press (dragsnap.zig).
            const want = try dragsnap.snapMove(w, it, &e.snap, try it.alloc().dupe(u8, e.tag), e.box, .{ p[0] - e.start[0], p[1] - e.start[1] }, state);
            const dx = want[0] - e.moved[0];
            const dy = want[1] - e.moved[1];
            if (dx == 0 and dy == 0) return;
            _ = try run(it, &.{ s(w.path), s("move"), try own(it, e), try num(it, dx), try num(it, dy) });
            e.moved = want;
            e.changed = true;
            e.last = p;
            try refresh(w, it, e);
        },
        .scale => {
            const b = e.box;
            const h = handlePoint(b, e.handle);
            const o = handlePoint(b, (e.handle + 4) % 8);
            var want: [2]f64 = .{ 1, 1 };
            for (0..2) |k| {
                const span = h[k] - o[k];
                if (span == 0) continue;
                const f = (h[k] + p[k] - e.start[k] - o[k]) / span;
                want[k] = if (@abs(f) < 0.01) std.math.copysign(@as(f64, 0.01), f) else f;
            }
            const fx = want[0] / e.applied[0];
            const fy = want[1] / e.applied[1];
            if (fx == 1 and fy == 1) return;
            _ = try run(it, &.{ s(w.path), s("scale"), try own(it, e), try num(it, o[0]), try num(it, o[1]), try num(it, fx), try num(it, fy) });
            e.applied = want;
            e.changed = true;
            try refresh(w, it, e);
        },
        .rotate => {
            // The angle of the pointer around the center of the box, from
            // the press; with Shift, in steps of 15 degrees.
            const c: [2]f64 = .{ (e.box[0] + e.box[2]) / 2, (e.box[1] + e.box[3]) / 2 };
            const a0 = std.math.atan2(e.start[1] - c[1], e.start[0] - c[0]);
            const a1 = std.math.atan2(p[1] - c[1], p[0] - c[0]);
            var deg = std.math.radiansToDegrees(a1 - a0);
            if (deg > 180) deg -= 360;
            if (deg < -180) deg += 360;
            if (state & 1 != 0) deg = @round(deg / turn_step) * turn_step;
            const step = deg - e.turned;
            if (step == 0) return;
            _ = try run(it, &.{ s(w.path), s("transform"), try own(it, e), s("rotate"), try num(it, step), try num(it, c[0]), try num(it, c[1]) });
            e.turned = deg;
            e.changed = true;
            try refresh(w, it, e);
        },
        .marquee => {
            _ = try quiet(w, it, &.{ s(w.path), s("coords"), s(marquee_tag), try num(it, e.start[0]), try num(it, e.start[1]), try num(it, p[0]), try num(it, p[1]) });
        },
    }
}

fn release(w: *Widget, it: *ztcl.Interp, e: *Editor, p: [2]f64) ztcl.Error!void {
    const drag = e.drag;
    e.drag = .none;
    // The guides of a snap go away at each release: a drag that ends at
    // its start drew them too (ztk#2369).
    if (drag != .none) try dragsnap.clearGuides(w, it);
    switch (drag) {
        .none => {},
        .move, .scale, .rotate => if (e.changed) {
            const on = try it.int(try run(it, &.{ s(w.path), s("history") }));
            const label = switch (drag) {
                .move => "Move",
                .scale => "Scale",
                else => "Rotate",
            };
            if (on == 1) _ = try run(it, &.{ s(w.path), s("history"), s("mark"), s(label) });
            _ = try notify(w, it, e);
        },
        .marquee => {
            _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(marquee_tag) });
            const x0 = @min(e.start[0], p[0]);
            const y0 = @min(e.start[1], p[1]);
            const x1 = @max(e.start[0], p[0]);
            const y1 = @max(e.start[1], p[1]);
            if (x1 - x0 < 1 and y1 - y0 < 1) return;
            const found = try it.list(try run(it, &.{ s(w.path), s("find"), s(@tagName(e.marquee)), try num(it, x0), try num(it, y0), try num(it, x1), try num(it, y1) }));
            for (found) |id| {
                const tags = try tagsOf(w, it, @intCast(try it.int(id)));
                if (try hasTag(it, tags, handle_tag) or try hasTag(it, tags, marquee_tag) or
                    try hasTag(it, tags, rulers.ruler_tag) or try hasTag(it, tags, dragsnap.guide_tag)) continue;
                const st = try it.str(try run(it, &.{ s(w.path), s("itemcget"), id, s("-state") }));
                if (std.mem.eql(u8, st, "disabled") or std.mem.eql(u8, st, "hidden")) continue;
                _ = try quiet(w, it, &.{ s(w.path), s("addtag"), try own(it, e), s("withtag"), id });
                try withGroups(w, it, e, id, false);
            }
            _ = try notify(w, it, e);
        },
    }
}

/// The tag of the selection for a command. It is a copy: a trace of the
/// command can set `-tag`, which frees the text of the editor.
fn own(it: *ztcl.Interp, e: *const Editor) ztcl.Error!Value {
    return s(try it.alloc().dupe(u8, e.tag));
}

fn canvasArg(it: *ztcl.Interp, app: *App, v: Value) ztcl.Error!*Widget {
    const path = try it.str(v);
    const w = app.find(path) orelse return @import("../options.zig").badWindow(it, path);
    if (!canvas.isCanvas(w)) return it.fail("\"{s}\" is not a canvas", .{path});
    return w;
}

const bind_script =
    \\if {"ZtkCanvasSelect" ni [::bindtags %W]} {::bindtags %W [::linsert [::bindtags %W] 1 ZtkCanvasSelect]}
    \\::bind ZtkCanvasSelect <ButtonPress-1> {ztk::canvas event %%W press %%x %%y 0}
    \\::bind ZtkCanvasSelect <Shift-ButtonPress-1> {ztk::canvas event %%W press %%x %%y 1}
    \\::bind ZtkCanvasSelect <B1-Motion> {ztk::canvas event %%W motion %%x %%y %%s}
    \\::bind ZtkCanvasSelect <ButtonRelease-1> {ztk::canvas event %%W release %%x %%y 0}
;

const usage = "wrong # args: should be \"ztk::canvas select|selection|rulers|drag pathName ?arg ...?\"";

pub fn cmdCanvas(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", usage, .{});
    const app = App.of(it);
    // The script of `-command` can destroy the canvas.
    app.enter();
    defer app.leave();
    const sub = try it.str(argv[1]);
    const w = try canvasArg(it, app, argv[2]);
    const d = canvas.dataOf(w);
    const gpa = app.gpa;
    const held = d.editor;
    if (held) |e| e.hold();
    defer if (held) |e| e.letGo(gpa);
    const args = argv[3..];
    const eql = std.mem.eql;
    if (eql(u8, sub, "select")) {
        if (args.len == 1 and eql(u8, try it.str(args[0]), "off")) {
            if (d.editor) |e| {
                _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(handle_tag), s(marquee_tag) });
                e.destroy(gpa);
                d.editor = null;
            }
            _ = try run(it, &.{ s("::bindtags"), s(w.path), try run(it, &.{ s("::lsearch"), s("-all"), s("-inline"), s("-not"), try run(it, &.{ s("::bindtags"), s(w.path) }), s("ZtkCanvasSelect") }) });
            return Value.empty;
        }
        if (args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::canvas select pathName ?-tag tag? ?-handles boolean? ?-marquee enclosed|overlapping|none? ?-command command? ?-snap options? ?-nosnapkey key? ?-rotate boolean? ?-groups pattern?\"", .{});
        const e = d.editor orelse blk: {
            const n = try gpa.create(Editor);
            n.* = .{ .tag = try gpa.dupe(u8, "selected"), .snap = .{ .key_mask = dragsnap.keyMask("Alt").? } };
            d.editor = n;
            break :blk n;
        };
        var k: usize = 0;
        while (k < args.len) : (k += 2) {
            const opt = try it.str(args[k]);
            const v = args[k + 1];
            if (eql(u8, opt, "-tag")) {
                const t = try it.str(v);
                if (t.len == 0) return it.fail("the tag must not be empty", .{});
                const c = try gpa.dupe(u8, t);
                gpa.free(e.tag);
                e.tag = c;
            } else if (eql(u8, opt, "-handles")) {
                const t = try it.str(v);
                e.handles = @import("../options.zig").parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
            } else if (eql(u8, opt, "-marquee")) {
                const t = try it.str(v);
                e.marquee = std.meta.stringToEnum(Marquee, t) orelse return it.fail("bad marquee \"{s}\": must be enclosed, overlapping, or none", .{t});
            } else if (eql(u8, opt, "-command")) {
                const c = try gpa.dupe(u8, try it.str(v));
                gpa.free(e.command);
                e.command = c;
            } else if (eql(u8, opt, "-rotate")) {
                const t = try it.str(v);
                e.rotate = @import("../options.zig").parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
            } else if (eql(u8, opt, "-groups")) {
                const c = try gpa.dupe(u8, try it.str(v));
                gpa.free(e.groups);
                e.groups = c;
            } else if (eql(u8, opt, "-snap")) {
                try dragsnap.setOpts(it, gpa, &e.snap, v, null);
            } else if (eql(u8, opt, "-nosnapkey")) {
                try dragsnap.setOpts(it, gpa, &e.snap, null, v);
            } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -command, -groups, -handles, -marquee, -nosnapkey, -rotate, -snap, or -tag", .{opt});
        }
        const script = try std.mem.replaceOwned(u8, it.alloc(), bind_script, "%W", w.path);
        const fixed = try std.mem.replaceOwned(u8, it.alloc(), script, "%%", "%");
        _ = try it.eval(fixed);
        try refresh(w, it, e);
        return Value.empty;
    }
    if (eql(u8, sub, "selection")) {
        const tag = if (d.editor) |e| try it.alloc().dupe(u8, e.tag) else "selected";
        if (args.len == 0) return run(it, &.{ s(w.path), s("find"), s("withtag"), s(tag) });
        const op = try it.str(args[0]);
        if (eql(u8, op, "clear") and args.len == 1) {
            _ = try quiet(w, it, &.{ s(w.path), s("dtag"), s(tag), s(tag) });
        } else if ((eql(u8, op, "set") or eql(u8, op, "add") or eql(u8, op, "remove")) and args.len == 2) {
            if (eql(u8, op, "set")) _ = try quiet(w, it, &.{ s(w.path), s("dtag"), s(tag), s(tag) });
            for (try it.list(args[1])) |id| {
                if (eql(u8, op, "remove")) {
                    _ = try quiet(w, it, &.{ s(w.path), s("dtag"), id, s(tag) });
                } else _ = try quiet(w, it, &.{ s(w.path), s("addtag"), s(tag), s("withtag"), id });
            }
        } else return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::canvas selection pathName ?clear|set ids|add ids|remove ids?\"", .{});
        if (d.editor) |e| _ = try notify(w, it, e);
        return Value.empty;
    }
    if (eql(u8, sub, "rulers")) return rulers.command(w, it, args);
    if (eql(u8, sub, "drag")) return dragsnap.command(w, it, args);
    if (eql(u8, sub, "event")) {
        if (args.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::canvas event pathName press|motion|release x y state\"", .{});
        const p = view.toCanvas(w, try it.real(args[1]), try it.real(args[2]));
        const what = try it.str(args[0]);
        if (std.mem.startsWith(u8, what, "drag")) {
            try dragsnap.event(w, it, what, p, try it.int(args[3]));
            return Value.empty;
        }
        const e = d.editor orelse return Value.empty;
        if (eql(u8, what, "press")) try press(w, it, e, p, (try it.int(args[3])) != 0) else if (eql(u8, what, "motion")) try motion(w, it, e, p, try it.int(args[3])) else if (eql(u8, what, "release")) try release(w, it, e, p);
        return Value.empty;
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be drag, rulers, select, or selection", .{sub});
}
