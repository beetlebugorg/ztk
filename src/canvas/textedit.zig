//! The edit of text items and of coordinates (`canvas.zig`): the indices
//! of Tk (a number, `end`, `insert`, `sel.first`, `sel.last`, and `@x,y`),
//! `insert`, `dchars`, `icursor`, `index`, `focus`, and `select`. An index of
//! a text counts characters; an index of a line, a polygon, or a path
//! counts coordinates. `pathedit.zig` changes the segments of a path. `@x,y` takes the character nearest to the point.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const items = @import("items.zig");
const pathdata = @import("../draw/pathdata.zig");
const pathedit = @import("pathedit.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const ItemT = @import("canvas.zig").ItemT;
const TextCache = @import("canvas.zig").TextCache;
const byteOf = @import("create.zig").byteOf;
const changed = @import("canvas.zig").changed;
const charLen = @import("create.zig").charLen;
const dataOf = @import("canvas.zig").dataOf;
const setCoords = @import("create.zig").setCoords;
const itemBox = @import("extent.zig").itemBox;
const matching = @import("search.zig").matching;
const readCoords = @import("create.zig").readCoords;
const options = @import("../options.zig");
const reparse = @import("create.zig").reparse;
const ownVals = @import("create.zig").ownVals;
const textFrame = @import("extent.zig").textFrame;
const textLayout = @import("extent.zig").textLayout;
const touch = @import("extent.zig").touch;

// ---- Text editing ----

pub fn editable(item: *const ItemT) bool {
    return item.type == .text or item.type == .line or item.type == .polygon or item.type == .path;
}

/// A character index of a text item, or a coordinate index of a line, a
/// polygon, or a path.
pub fn textIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!usize {
    if (item.type != .text) return coordIndex(w, it, item, v);
    const d = dataOf(w);
    const t = try it.str(v);
    const n = charLen(item.style.attr.text);
    // Tk 9.1 reads an index of Tcl first: end-1, 2+3, and "" (before the
    // first character) work (GetTextIndex of tkCanvText.c).
    if (it.tcl9()) if (options.index9(t, @intCast(n))) |i| return @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
    if (std.mem.eql(u8, t, "end")) return n;
    if (std.mem.eql(u8, t, "insert")) return item.ex().insert;
    if (std.mem.eql(u8, t, "sel.first") or std.mem.eql(u8, t, "sel.last")) {
        if (d.sel_item != item) return it.fail("selection isn't in item", .{});
        return @intCast(@max(if (t[4] == 'f') d.sel_first else d.sel_last, 0));
    }
    if (t.len > 1 and t[0] == '@') {
        var parts = std.mem.splitScalar(u8, t[1..], ',');
        const xs = parts.next() orelse "";
        const ys = parts.next() orelse return failIndex(it, item, t);
        const x = items.parseDist(xs, w.app.scaling) orelse return failIndex(it, item, t);
        const y = items.parseDist(ys, w.app.scaling) orelse return failIndex(it, item, t);
        return charAt(w, item, x, y);
    }
    const i = std.fmt.parseInt(i64, t, 10) catch return failIndex(it, item, t);
    return @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
}

pub fn coordIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!usize {
    _ = w;
    const t = try it.str(v);
    const n = item.coords().len;
    if (std.mem.eql(u8, t, "end")) return n;
    if (t.len > 1 and t[0] == '@') return nearestPoint(item, t) orelse failIndex(it, item, t);
    const i = std.fmt.parseInt(i64, t, 10) catch return failIndex(it, item, t);
    const c: usize = @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
    return c & ~@as(usize, 1);
}

/// The index `@x,y` of a line or a polygon: the even index of the point
/// nearest to x,y, the earlier point on a tie, as runs of wish 8.6 give
/// it. x and y are numbers of Tcl with no unit of screen distance.
fn nearestPoint(item: *const ItemT, t: []const u8) ?usize {
    var parts = std.mem.splitScalar(u8, t[1..], ',');
    const x = plainNumber(parts.next() orelse return null) orelse return null;
    const y = plainNumber(parts.next() orelse return null) orelse return null;
    if (parts.next() != null) return null;
    const c = item.coords();
    var found: ?struct { index: usize, d2: f64 } = null;
    var k: usize = 0;
    while (k + 1 < c.len) : (k += 2) {
        const d2 = (c[k] - x) * (c[k] - x) + (c[k + 1] - y) * (c[k + 1] - y);
        if (found == null or d2 < found.?.d2) found = .{ .index = k, .d2 = d2 };
    }
    return if (found) |f| f.index else 0;
}

/// A real number, or an integer in a form of Tcl such as `0x10`.
fn plainNumber(text: []const u8) ?f64 {
    const s = std.mem.trim(u8, text, " \t");
    if (s.len == 0) return null;
    if (std.fmt.parseFloat(f64, s)) |v| return v else |_| {}
    const n = std.fmt.parseInt(i64, s, 0) catch return null;
    return @floatFromInt(n);
}

/// The character of a text item nearest to a canvas point.
fn charAt(w: *Widget, item: *ItemT, x_in: f64, y_in: f64) usize {
    const q = textFrame(w, item, x_in, y_in);
    const x = q[0];
    const y = q[1];
    const tc = textLayout(w, item, 1) catch return 0;
    _ = itemBox(w, item);
    const e = item.ex().extent;
    if (tc.lines.len == 0) return 0;
    // A point below the last line is past the last character.
    if (y >= e[1] + @as(f64, @floatFromInt(tc.line_h)) * @as(f64, @floatFromInt(tc.lines.len))) return charLen(item.style.attr.text);
    const li: usize = @intFromFloat(std.math.clamp(@floor((y - e[1]) / @as(f64, @floatFromInt(@max(tc.line_h, 1)))), 0, @as(f64, @floatFromInt(tc.lines.len - 1))));
    const lx = x - e[0] - lineShift(item, tc, li);
    // The character under the point (shape.Run.charUnder), with the
    // order of the glyphs of a line from right to left.
    const px: i32 = @intFromFloat(std.math.clamp(lx, -1e6, 1e6));
    const at = tc.runs[li].charUnder(tc.lines[li], px);
    return charLen(item.style.attr.text[0 .. tc.starts[li] + at]);
}

pub fn lineShift(item: *const ItemT, tc: *const TextCache, li: usize) f64 {
    const lw = @as(f64, @floatFromInt(tc.runs[li].width)) / tc.scale;
    return switch (item.style.attr.justify) {
        .left => 0,
        .center => (tc.width - lw) / 2,
        .right => tc.width - lw,
    };
}

fn setText(w: *Widget, item: *ItemT, text: []const u8) !void {
    const gpa = w.app.gpa;
    const i = item.optIndex(.text).?;
    const copy = try gpa.dupe(u8, text);
    const vals = ownVals(w, item) catch |e| {
        gpa.free(copy);
        return e;
    };
    if (vals[i]) |old| gpa.free(old);
    vals[i] = copy;
    reparse(w, item);
    touch(w, item);
}

/// Gives a path its new segments, which it owns.
fn setSegs(w: *Widget, item: *ItemT, segs: []pathdata.Seg) ztcl.Error!void {
    pathedit.replace(w, item, segs) catch {
        w.app.gpa.free(segs);
        return error.OutOfMemory;
    };
    touch(w, item);
}

pub fn insertInto(w: *Widget, it: *ztcl.Interp, item: *ItemT, at: Value, sv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon) {
        const i = try coordIndex(w, it, item, at);
        var cs: std.ArrayListUnmanaged(f64) = .empty;
        try readCoords(w, it, &.{sv}, &cs);
        if (cs.items.len % 2 == 1) return it.fail("odd number of coordinates specified", .{});
        const old = item.coords();
        const new = try it.alloc().alloc(f64, old.len + cs.items.len);
        @memcpy(new[0..i], old[0..i]);
        @memcpy(new[i..][0..cs.items.len], cs.items);
        @memcpy(new[i + cs.items.len ..], old[i..]);
        try setCoords(w, item, new);
        touch(w, item);
        return;
    }
    if (item.type == .path) {
        const i = try coordIndex(w, it, item, at);
        var cs: std.ArrayListUnmanaged(f64) = .empty;
        try readCoords(w, it, &.{sv}, &cs);
        if (cs.items.len % 2 == 1) return it.fail("odd number of coordinates specified", .{});
        const pts = try it.alloc().alloc(pathdata.P, cs.items.len / 2);
        for (pts, 0..) |*p, k| p.* = .{ cs.items[2 * k], cs.items[2 * k + 1] };
        return setSegs(w, item, pathedit.inserted(w.app.gpa, item.pathSegs(w.app.gpa), i / 2, pts) catch return error.OutOfMemory);
    }
    if (item.type != .text) return;
    const s = try it.str(sv);
    const i = try textIndex(w, it, item, at);
    const old = item.style.attr.text;
    const b = byteOf(old, i);
    const text = try std.mem.concat(it.alloc(), u8, &.{ old[0..b], s, old[b..] });
    const n = charLen(s);
    if (item.ex().insert >= i) item.exm().insert += n;
    // The selection and the anchor move with the text after the insert
    // (TextInsert of generic/tkCanvText.c).
    const ii: isize = @intCast(i);
    const ni: isize = @intCast(n);
    if (d.sel_item == item) {
        if (d.sel_first >= ii) d.sel_first += ni;
        if (d.sel_last >= ii) d.sel_last += ni;
    }
    if (d.anchor_item == item and d.sel_anchor >= ii) d.sel_anchor += ni;
    try setText(w, item, text);
}

pub fn deleteChars(w: *Widget, it: *ztcl.Interp, item: *ItemT, fv: Value, lv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon) {
        const f = try coordIndex(w, it, item, fv);
        const l = @min(try coordIndex(w, it, item, lv) + 2, item.coords().len);
        if (l <= f) return;
        const old = item.coords();
        var new = try it.alloc().alloc(f64, old.len - (l - f));
        @memcpy(new[0..f], old[0..f]);
        @memcpy(new[f..], old[l..]);
        // One point is no polygon: it keeps no coordinates.
        if (item.type == .polygon and new.len < 4) new = new[0..0];
        try setCoords(w, item, new);
        touch(w, item);
        return;
    }
    if (item.type == .path) {
        const f = try coordIndex(w, it, item, fv);
        const l = @min(try coordIndex(w, it, item, lv) + 2, item.coords().len);
        if (l <= f) return;
        return setSegs(w, item, pathedit.deleted(w.app.gpa, item.pathSegs(w.app.gpa), f / 2, l / 2) catch return error.OutOfMemory);
    }
    if (item.type != .text) return;
    const old = item.style.attr.text;
    const n = charLen(old);
    const f = try textIndex(w, it, item, fv);
    const l = @min(try textIndex(w, it, item, lv) + 1, n);
    if (l <= f) return;
    const bf = byteOf(old, f);
    const bl = byteOf(old, l);
    const text = try std.mem.concat(it.alloc(), u8, &.{ old[0..bf], old[bl..] });
    const cnt = l - f;
    const fix = struct {
        fn f2(x: usize, a: usize, b: usize, k: usize) usize {
            if (x >= b) return x - k;
            if (x > a) return a;
            return x;
        }
    }.f2;
    item.exm().insert = fix(item.ex().insert, f, l, cnt);
    // The selection and the anchor, as TextDeleteChars of
    // generic/tkCanvText.c: an end in the deleted text goes to its edge,
    // and an empty selection goes away.
    const fi: isize = @intCast(f);
    const ci: isize = @intCast(cnt);
    if (d.sel_item == item) {
        if (d.sel_first > fi) d.sel_first = @max(d.sel_first - ci, fi);
        if (d.sel_last >= fi) d.sel_last = @max(d.sel_last - ci, fi - 1);
        if (d.sel_first > d.sel_last) d.sel_item = null;
    }
    if (d.anchor_item == item and d.sel_anchor > fi) d.sel_anchor = @max(d.sel_anchor - ci, fi);
    try setText(w, item, text);
}

/// `select to`, as CanvasSelectTo of generic/tkCanvas.c: the canvas takes
/// PRIMARY when it has no selection, and the selection goes from the
/// anchor to the index, both in it, or from the index to the character
/// before the anchor.
fn selectTo(w: *Widget, item: *ItemT, i: isize) void {
    const d = dataOf(w);
    if (d.sel_item == null) ownPrimary(w);
    d.sel_item = item;
    if (d.anchor_item != item) {
        d.anchor_item = item;
        d.sel_anchor = i;
    }
    if (d.sel_anchor <= i) {
        d.sel_first = d.sel_anchor;
        d.sel_last = i;
    } else {
        d.sel_first = i;
        d.sel_last = d.sel_anchor - 1;
    }
}

/// Makes the canvas the owner of PRIMARY (`selection own` of
/// src/library/tk.tcl), with `::ztk::priv::sel::canvasFetch` as its
/// handler and `canvasLost` (it clears the selection) as the command of
/// the loss, as the entry does.
fn ownPrimary(w: *Widget) void {
    const it = w.app.it;
    const a = w.app.gpa;
    const script = std.fmt.allocPrint(a, "selection own -command {{::ztk::priv::sel::canvasLost {{{s}}}}} {{{s}}}; selection handle {{{s}}} {{::ztk::priv::sel::canvasFetch {{{s}}}}}", .{ w.path, w.path, w.path, w.path }) catch return;
    defer a.free(script);
    _ = it.eval(script) catch {};
}

pub fn selectCmd(w: *Widget, it: *ztcl.Interp, args: []const Value) ztcl.Error!Value {
    const d = dataOf(w);
    if (args.len < 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} select option ?tagOrId? ?arg?\"", .{w.path});
    const op = try it.str(args[0]);
    const words = [_][]const u8{ "adjust", "clear", "from", "item", "to" };
    var k: ?usize = null;
    for (words, 0..) |x, i| if (op.len > 0 and std.mem.startsWith(u8, x, op)) {
        k = i;
    };
    const which = k orelse return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "select option", op }, "{s} select option \"{s}\": must be adjust, clear, from, item, or to", .{ if (op.len == 0) "ambiguous" else "bad", op });
    switch (which) {
        1 => {
            if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} select clear\"", .{w.path});
            d.sel_item = null;
        },
        3 => {
            if (args.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} select item\"", .{w.path});
            return if (d.sel_item) |s| .{ .int = s.id } else Value.empty;
        },
        else => {
            if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} select {s} tagOrId index\"", .{ w.path, words[which] });
            var target: ?*ItemT = null;
            for (try matching(w, it, args[1])) |item| if (item.type == .text) {
                target = item;
                break;
            };
            const item = target orelse return Value.empty;
            const i: isize = @intCast(try textIndex(w, it, item, args[2]));
            switch (which) {
                2 => {
                    d.anchor_item = item;
                    d.sel_anchor = i;
                },
                0, 4 => {
                    // `adjust`: the anchor goes to the far end from the
                    // index (CanvasWidgetCmd of generic/tkCanvas.c).
                    if (which == 0 and d.sel_item == item) {
                        d.sel_anchor = if (i < @divTrunc(d.sel_first + d.sel_last, 2)) d.sel_last + 1 else d.sel_first;
                    }
                    selectTo(w, item, i);
                },
                else => unreachable,
            }
        },
    }
    changed(w);
    return Value.empty;
}

/// Fails with a bad index of an item, with the code of Tk:
/// TK CANVAS ITEM_INDEX and the item type in capitals.
fn failIndex(it: *ztcl.Interp, item: *const ItemT, t: []const u8) ztcl.Error {
    var buf: [32]u8 = undefined;
    const name = @tagName(item.type);
    const up = std.ascii.upperString(&buf, name[0..@min(name.len, buf.len)]);
    return it.failWords(&.{ "TK", "CANVAS", "ITEM_INDEX", up }, "bad index \"{s}\"", .{t});
}
