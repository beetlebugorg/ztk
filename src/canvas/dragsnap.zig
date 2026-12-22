//! The drag with snap of `ztk::canvas` (ztk#1278, ticket F8 of
//! docs/dev/canvas-scene.md): `drag PATH TAGORID` and the `-snap` of
//! `select`.
//!
//! A drag keeps the box of the moving items at the press. At each motion
//! the move of the pointer moves that box, and `CANVAS snap -box` with the
//! options of `-snap` (such as `-smart {edge center gap}`) gives the move
//! that snaps it, with the moving items left out of the targets. The items
//! move by the snapped move less the move they already made, so a snap
//! never adds up. While the key of `-nosnapkey` is down, the drag does not
//! snap.
//!
//! The guides of the snap draw in the layer `ztk::feedback`, a locked
//! layer with `-space screen`: each line of `guides` goes from canvas
//! units to window pixels, so it keeps its width at each zoom and no
//! pick, snap, or history sees it. The lines go away at the release.
//!
//! `drag PATH TAGORID` binds a press, a motion, and a release on the items
//! of TAGORID with `+`, so the bindings of a script stay. A press on such
//! an item drags it, or the selection of `select` when the item is in it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const builtin = @import("builtin");
const ztcl = @import("ztcl");
const Widget = @import("../widget.zig").Widget;
const canvas = @import("canvas.zig");
const view = @import("view.zig");
const ed = @import("editor.zig");
const Value = ztcl.Value;

const s = ed.s;
const num = ed.num;
const run = ed.run;
const quiet = ed.quiet;

pub const guide_tag = "ztk::guide";
pub const feedback_layer = "ztk::feedback";
const moving_tag = "ztk::dragging";

/// The snap of a drag: the options of `CANVAS snap`, and the mask of the
/// key in `%s` that turns the snap off.
pub const Snap = struct {
    opts: []u8 = &.{},
    key_mask: i64 = 0,

    pub fn deinit(c: *Snap, gpa: std.mem.Allocator) void {
        gpa.free(c.opts);
    }
};

/// The bits of `%s` of Tk: Shift 1, Control 4, Mod1 8, Mod2 16. Alt is
/// Mod1, but Option on macOS, which Tk gives as Mod2.
pub fn keyMask(name: []const u8) ?i64 {
    const eql = std.mem.eql;
    if (eql(u8, name, "none")) return 0;
    if (eql(u8, name, "Shift")) return 1;
    if (eql(u8, name, "Control")) return 4;
    if (eql(u8, name, "Command")) return 8;
    if (eql(u8, name, "Option")) return 16;
    if (eql(u8, name, "Alt")) return if (builtin.os.tag == .macos) 16 else 8;
    return null;
}

pub const key_names = "Alt, Command, Control, Option, Shift, or none";

/// Sets `c` from the values of `-snap` and `-nosnapkey`.
pub fn setOpts(it: *ztcl.Interp, gpa: std.mem.Allocator, c: *Snap, opts: ?Value, key: ?Value) ztcl.Error!void {
    if (key) |k| {
        const t = try it.str(k);
        c.key_mask = keyMask(t) orelse return it.fail("bad key \"{s}\": must be " ++ key_names, .{t});
    }
    if (opts) |o| {
        // A list of options of `CANVAS snap`: the command checks them at
        // the first drag; here only the list.
        _ = try it.list(o);
        const own = try gpa.dupe(u8, try it.str(o));
        gpa.free(c.opts);
        c.opts = own;
    }
}

/// The layer of the guides: made at the first need, locked, in window
/// pixels, at the top. The current layer stays.
fn feedbackLayer(w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
    const names = try it.list(try run(it, &.{ s(w.path), s("layer"), s("names") }));
    for (names) |n| if (std.mem.eql(u8, try it.str(n), feedback_layer)) return;
    const cur = try run(it, &.{ s(w.path), s("layer"), s("current") });
    _ = try run(it, &.{ s(w.path), s("layer"), s("create"), s(feedback_layer), s("-space"), s("screen"), s("-locked"), s("1") });
    _ = try run(it, &.{ s(w.path), s("layer"), s("current"), cur });
}

/// Takes the guides away.
pub fn clearGuides(w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
    _ = try quiet(w, it, &.{ s(w.path), s("delete"), s(guide_tag) });
}

fn drawGuides(w: *Widget, it: *ztcl.Interp, guides: Value) ztcl.Error!void {
    const lines = try it.list(guides);
    if (lines.len == 0) return;
    try feedbackLayer(w, it);
    for (lines) |l| {
        const c = try it.list(l);
        if (c.len != 4) continue;
        const p0 = view.toWindow(w, try it.real(c[0]), try it.real(c[1]));
        const p1 = view.toWindow(w, try it.real(c[2]), try it.real(c[3]));
        _ = try quiet(w, it, &.{ s(w.path), s("create"), s("line"), try num(it, p0[0]), try num(it, p0[1]), try num(it, p1[0]), try num(it, p1[1]), s("-fill"), s("#ff2d87"), s("-tags"), s(guide_tag) });
    }
    _ = try quiet(w, it, &.{ s(w.path), s("layer"), s("set"), s(guide_tag), s(feedback_layer) });
}

/// The move of a drag: `raw` moves `box`, the box of the items of `tag`
/// at the press, and the snap of `c` corrects it unless the key of `c` is
/// in `state`. Draws the guides of the snap.
pub fn snapMove(w: *Widget, it: *ztcl.Interp, c: *const Snap, tag: []const u8, box: [4]f64, raw: [2]f64, state: i64) ztcl.Error![2]f64 {
    try clearGuides(w, it);
    if (c.opts.len == 0 or (c.key_mask != 0 and state & c.key_mask != 0)) return raw;
    const a = it.alloc();
    // A trace of the commands below can set other options.
    const opts = try a.dupe(u8, c.opts);
    var b: [4]Value = undefined;
    for (0..4) |k| b[k] = try num(it, box[k] + raw[k % 2]);
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ s(w.path), s("snap"), try num(it, box[0] + raw[0]), try num(it, box[1] + raw[1]), s("-box"), try ztcl.value.wrapList(a, try a.dupe(Value, &b)), s("-exclude"), s(tag) });
    try words.appendSlice(a, try it.list(s(opts)));
    const res = try run(it, words.items);
    const d = try it.list(res);
    if (d.len == 0) return raw;
    var dx: f64 = 0;
    var dy: f64 = 0;
    var guides: Value = Value.empty;
    var k: usize = 0;
    while (k + 1 < d.len) : (k += 2) {
        const key = try it.str(d[k]);
        if (std.mem.eql(u8, key, "dx")) dx = try it.real(d[k + 1]);
        if (std.mem.eql(u8, key, "dy")) dy = try it.real(d[k + 1]);
        if (std.mem.eql(u8, key, "guides")) guides = d[k + 1];
    }
    try drawGuides(w, it, guides);
    return .{ raw[0] + dx, raw[1] + dy };
}

/// The state of `drag PATH TAGORID`.
pub const Dragger = struct {
    tag: []u8,
    snap: Snap = .{},
    active: bool = false,
    start: [2]f64 = .{ 0, 0 },
    box: [4]f64 = .{ 0, 0, 0, 0 },
    applied: [2]f64 = .{ 0, 0 },
    /// The tag of the items that move: null for `ztk::dragging`, or a copy
    /// of the tag of the selection of `select`, which can change or go
    /// away during the drag.
    selection: ?[]u8 = null,
    /// The events that use the drag now, and true after its end. A script
    /// that such an event runs can end the drag: the memory stays until
    /// the last `letGo`.
    uses: u32 = 0,
    off: bool = false,

    fn letGo(g: *Dragger, gpa: std.mem.Allocator) void {
        g.uses -= 1;
        if (g.off and g.uses == 0) g.free(gpa);
    }

    fn moving(g: *const Dragger) []const u8 {
        return g.selection orelse moving_tag;
    }

    /// Ends the drag. The caller takes it from the canvas.
    pub fn destroy(g: *Dragger, gpa: std.mem.Allocator) void {
        g.off = true;
        if (g.uses == 0) g.free(gpa);
    }

    fn free(g: *Dragger, gpa: std.mem.Allocator) void {
        gpa.free(g.tag);
        if (g.selection) |t| gpa.free(t);
        g.snap.deinit(gpa);
        gpa.destroy(g);
    }
};

const events = [_][2][]const u8{
    .{ "<ButtonPress-1>", "dragpress" },
    .{ "<B1-Motion>", "dragmotion" },
    .{ "<ButtonRelease-1>", "dragrelease" },
};

fn bindScript(a: std.mem.Allocator, what: []const u8) ![]u8 {
    return std.fmt.allocPrint(a, "ztk::canvas event %W {s} %x %y %s", .{what});
}

/// Adds or takes away the bindings of the drag on the items of `tag`.
fn bindDrag(w: *Widget, it: *ztcl.Interp, tag: []const u8, on: bool) ztcl.Error!void {
    const a = it.alloc();
    for (events) |ev| {
        const line = try bindScript(a, ev[1]);
        const old = try it.str(try run(it, &.{ s(w.path), s("bind"), s(tag), s(ev[0]) }));
        // The script of the drag, on a line of its own.
        var kept: std.ArrayListUnmanaged(u8) = .empty;
        var lines = std.mem.splitScalar(u8, old, '\n');
        while (lines.next()) |l| {
            if (std.mem.eql(u8, l, line) or l.len == 0) continue;
            if (kept.items.len > 0) try kept.append(a, '\n');
            try kept.appendSlice(a, l);
        }
        if (on) {
            if (kept.items.len > 0) try kept.append(a, '\n');
            try kept.appendSlice(a, line);
        }
        _ = try run(it, &.{ s(w.path), s("bind"), s(tag), s(ev[0]), s(kept.items) });
    }
}

/// `ztk::canvas drag PATH TAGORID ?-snap OPTIONS? ?-nosnapkey KEY?` and
/// `ztk::canvas drag PATH off`.
pub fn command(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const gpa = w.app.gpa;
    const d = canvas.dataOf(w);
    if (args.len == 1 and std.mem.eql(u8, try it.str(args[0]), "off")) {
        if (d.dragger) |g| {
            // Taken first: a trace of these commands can run `drag` again.
            d.dragger = null;
            defer g.destroy(gpa);
            try bindDrag(w, it, g.tag, false);
            try clearGuides(w, it);
        }
        return Value.empty;
    }
    if (args.len < 1 or args.len % 2 != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ztk::canvas drag pathName tagOrId ?-snap options? ?-nosnapkey key?\" or \"ztk::canvas drag pathName off\"", .{});
    var opts: ?Value = null;
    var key: ?Value = null;
    var k: usize = 1;
    while (k < args.len) : (k += 2) {
        const opt = try it.str(args[k]);
        if (std.mem.eql(u8, opt, "-snap")) opts = args[k + 1] else if (std.mem.eql(u8, opt, "-nosnapkey")) key = args[k + 1] else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -nosnapkey or -snap", .{opt});
    }
    const tag = try it.str(args[0]);
    const g = make: {
        var snap: Snap = .{ .key_mask = keyMask("Alt").? };
        errdefer snap.deinit(gpa);
        try setOpts(it, gpa, &snap, opts, key);
        const own = try gpa.dupe(u8, tag);
        errdefer gpa.free(own);
        const g = try gpa.create(Dragger);
        g.* = .{ .tag = own, .snap = snap };
        break :make g;
    };
    const old = d.dragger;
    d.dragger = g;
    if (old) |o| {
        defer o.destroy(gpa);
        try bindDrag(w, it, o.tag, false);
        // A trace of the commands ended the new drag too.
        if (d.dragger != g) return Value.empty;
    }
    try bindDrag(w, it, tag, true);
    return Value.empty;
}

/// The box of the items of `tag` as the snap sees its targets.
pub fn boxOf(w: *Widget, it: *ztcl.Interp, tag: []const u8) ztcl.Error!?[4]f64 {
    return @import("snapcmd.zig").shapeBox(w, it, s(tag));
}

/// A press, a motion, or a release of `drag`, at the canvas point `p`.
pub fn event(w: *Widget, it: *ztcl.Interp, what: []const u8, p: [2]f64, state: i64) ztcl.Error!void {
    const d = canvas.dataOf(w);
    const g = d.dragger orelse return;
    g.uses += 1;
    defer g.letGo(w.app.gpa);
    if (std.mem.eql(u8, what, "dragpress")) {
        const cur = try it.list(try run(it, &.{ s(w.path), s("find"), s("withtag"), s("current") }));
        if (cur.len == 0) return;
        // The selection moves when the item is in it.
        if (g.selection) |t| w.app.gpa.free(t);
        g.selection = null;
        if (d.editor) |e| {
            // A trace of `gettags` can end the editor.
            const tag = try it.alloc().dupe(u8, e.tag);
            const tags = try it.list(try run(it, &.{ s(w.path), s("gettags"), cur[0] }));
            for (tags) |t| if (std.mem.eql(u8, try it.str(t), tag)) {
                g.selection = try w.app.gpa.dupe(u8, tag);
                break;
            };
        }
        if (g.selection == null) _ = try quiet(w, it, &.{ s(w.path), s("addtag"), s(moving_tag), s("withtag"), cur[0] });
        g.box = (try boxOf(w, it, try it.alloc().dupe(u8, g.moving()))) orelse return;
        g.start = p;
        g.applied = .{ 0, 0 };
        g.active = true;
        return;
    }
    if (!g.active) return;
    if (std.mem.eql(u8, what, "dragmotion")) {
        const tag = try it.alloc().dupe(u8, g.moving());
        const want = try snapMove(w, it, &g.snap, tag, g.box, .{ p[0] - g.start[0], p[1] - g.start[1] }, state);
        const dx = want[0] - g.applied[0];
        const dy = want[1] - g.applied[1];
        if (dx == 0 and dy == 0) return;
        if (g.off) return;
        _ = try run(it, &.{ s(w.path), s("move"), s(tag), try num(it, dx), try num(it, dy) });
        g.applied = want;
        if (d.editor) |e| try ed.refresh(w, it, e);
        return;
    }
    if (std.mem.eql(u8, what, "dragrelease")) {
        g.active = false;
        try clearGuides(w, it);
        if (g.selection == null) _ = try quiet(w, it, &.{ s(w.path), s("dtag"), s(moving_tag), s(moving_tag) });
        if (g.applied[0] != 0 or g.applied[1] != 0) {
            const on = try it.int(try run(it, &.{ s(w.path), s("history") }));
            if (on == 1) _ = try run(it, &.{ s(w.path), s("history"), s("mark"), s("Move") });
        }
    }
}
