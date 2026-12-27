//! The edit of text items and of coordinates (`canvas.zig`): the indices
//! of Tk (a number, `end`, `insert`, `sel.first`, `sel.last`, and `@x,y`),
//! `insert`, `dchars`, `icursor`, `index`, `focus`, and `select`. An index of
//! a text counts characters; an index of a line, a polygon, or a path
//! counts coordinates. `pathedit.zig` changes the segments of a path.
//! `@x,y` takes the character nearest to the point. An edit of a text with
//! spans moves the spans with it (`spans.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const xform = @import("xform.zig");
const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const items = @import("items.zig");
const along = @import("along.zig");
const spans = @import("spans.zig");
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
pub fn itemIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!isize {
    if (item.type != .text) return coordIndex(it, item, v);
    return @intCast(try textIndex(w, it, item, v));
}

/// A character index of a text item.
pub fn textIndex(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value) ztcl.Error!usize {
    const d = dataOf(w);
    const t = try it.str(v);
    const n = charLen(item.style.attr.text);
    // Tk 9.1 reads an index of Tcl first: end-1, 2+3, and "" (before the
    // first character) work (GetTextIndex of tkCanvText.c).
    if (it.tcl9()) if (options.index9(t, @intCast(n))) |i| return @intCast(std.math.clamp(i, 0, @as(i64, @intCast(n))));
    if (std.mem.eql(u8, t, "end")) return n;
    if (std.mem.eql(u8, t, "insert")) return item.ex().insert;
    if (std.mem.eql(u8, t, "sel.first") or std.mem.eql(u8, t, "sel.last")) {
        if (d.sel_item != item) return it.failCode("TK CANVAS UNSELECTED", "selection isn't in item", .{});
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

/// The index of a coordinate of a line or a polygon: an even number. An
/// index of a line stays in its coordinates. The indices of a polygon
/// wrap: Tk 9.1 gives 0 up to the count, where only `end` is the count,
/// and Tk 8.6 gives 1 to the count for a positive index and keeps the
/// sign of a negative one.
pub fn coordIndex(it: *ztcl.Interp, item: *const ItemT, v: Value) ztcl.Error!isize {
    const t = try it.str(v);
    const n: i64 = @intCast(item.coords().len);
    if (std.mem.eql(u8, t, "end")) return @intCast(n);
    if (t.len > 1 and t[0] == '@') return @intCast(nearestPoint(item, t) orelse return failIndex(it, item, t));
    const nine = it.tcl9();
    const i = (if (nine) options.index9(t, n) else null) orelse
        std.fmt.parseInt(i64, t, 10) catch return failIndex(it, item, t);
    const even = i & ~@as(i64, 1);
    if (item.type != .polygon) return @intCast(std.math.clamp(even, 0, n));
    if (n == 0) return 0;
    if (nine) return @intCast(@mod(@max(even, 0), n));
    return @intCast(if (even <= 0) @rem(even, n) else @rem(even - 2, n) + 2);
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
    if (along.on(item)) return charLen(item.style.attr.text[0..along.byteAt(w, item, x_in, y_in)]);
    // The point in the frame of the item before its -transform, as the
    // hit test has it (`search.itemDist`), and then before its -angle.
    const p0: [2]f64 = if (item.style.attr.transform) |m| xform.apply(xform.invert(m) orelse return 0, x_in, y_in) else .{ x_in, y_in };
    const q = textFrame(item, p0[0], p0[1]);
    const x = q[0];
    const y = q[1];
    const tc = textLayout(w, item, 1) catch return 0;
    _ = itemBox(w, item);
    const e = item.ex().extent;
    if (tc.lines.len == 0) return 0;
    // A point below the last line is past the last character.
    if (y >= e[1] + tc.total()) return charLen(item.style.attr.text);
    var li: usize = 0;
    while (li + 1 < tc.lines.len and y >= e[1] + tc.top(li + 1)) li += 1;
    const lx = x - e[0] - lineShift(item, tc, li);
    // The character under the point (shape.Run.charUnder), with the
    // order of the glyphs of a line from right to left.
    const px: i32 = @intFromFloat(std.math.clamp(lx, -1e6, 1e6));
    const at = tc.runs[li].charUnder(tc.lines[li], px);
    // Past the end of the last line is the end of the text, also after a
    // carriage return there.
    if (li + 1 == tc.lines.len and at == tc.lines[li].len) return charLen(item.style.attr.text);
    return charLen(item.style.attr.text[0 .. tc.starts[li] + at]);
}

pub fn lineShift(item: *const ItemT, tc: *const TextCache, li: usize) f64 {
    const lw = @as(f64, @floatFromInt(tc.runs[li].width));
    return switch (item.style.attr.justify) {
        .left => 0,
        .center => (tc.width - lw) / 2,
        .right => tc.width - lw,
    };
}

/// Sets the text of an item after an edit, and its spans when it has them.
fn setText(w: *Widget, item: *ItemT, text: []const u8, list: ?[]spans.Span) !void {
    const gpa = w.app.gpa;
    const i = item.optIndex(.text).?;
    const a = w.app.it.alloc();
    const form: ?[]u8 = if (list) |l| try gpa.dupe(u8, try spans.format(a, spans.compact(l))) else null;
    errdefer if (form) |f| gpa.free(f);
    const copy = try gpa.dupe(u8, text);
    errdefer gpa.free(copy);
    const vals = try ownVals(w, item);
    if (vals[i]) |old| gpa.free(old);
    vals[i] = copy;
    if (form) |f| {
        const k = item.optIndex(.spans).?;
        if (vals[k]) |old| gpa.free(old);
        vals[k] = f;
    }
    reparse(w, item);
    touch(w, item);
}

/// Inserts the coordinates of the list `sv` before the index `i` of
/// `coordIndex` in a line, a polygon, or a path.
pub fn insertPoints(w: *Widget, it: *ztcl.Interp, item: *ItemT, i: isize, sv: Value) ztcl.Error!void {
    // Tk ignores a list with a word that is no number (a unit such as
    // `1c` too), or with an odd count, and gives no error.
    const words = it.list(sv) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return,
    };
    if (words.len % 2 == 1) return;
    const cs = try it.alloc().alloc(f64, words.len);
    for (words, cs) |v, *c| {
        c.* = plainNumber(try it.str(v)) orelse return;
        if (!std.math.isFinite(c.*)) return;
    }
    try spliceIn(w, it, item, i, cs);
}

/// Inserts `new` before the index `i` of `coordIndex`. An index past the
/// end of a polygon wraps: a delete before the insert can leave it there.
fn spliceIn(w: *Widget, it: *ztcl.Interp, item: *ItemT, i: isize, new: []const f64) ztcl.Error!void {
    const old = item.coords();
    const n: isize = @intCast(old.len);
    const at: usize = if (n == 0)
        0
    else if (item.type != .polygon)
        @intCast(std.math.clamp(i, 0, n))
    else
        @intCast(if (i > 0) @mod(i - 1, n) + 1 else @mod(i, n));
    if (item.type == .path) {
        const pts = try it.alloc().alloc(pathdata.P, new.len / 2);
        for (pts, 0..) |*p, k| p.* = .{ new[2 * k], new[2 * k + 1] };
        const segs = pathedit.inserted(item.ex().gpa, item.pathSegs(), at / 2, pts) catch return error.OutOfMemory;
        return setSegs(w, item, segs);
    }
    try setCoords(w, item, try std.mem.concat(it.alloc(), f64, &.{ old[0..at], new, old[at..] }));
    touch(w, item);
}

/// Deletes the points from the index `f` to the index `l`, both in it.
/// In a polygon the range can pass the end and go on at the start.
fn deletePoints(w: *Widget, it: *ztcl.Interp, item: *ItemT, f: isize, l: isize) ztcl.Error!void {
    const old = item.coords();
    if (old.len == 0) return;
    const n: isize = @intCast(old.len);
    const a = it.alloc();
    var new: []const f64 = &.{};
    if (item.type != .polygon) {
        const from: usize = @intCast(f);
        const to: usize = @min(@as(usize, @intCast(l)) + 2, old.len);
        if (to <= from) return;
        if (item.type == .path) {
            const segs = pathedit.deleted(item.ex().gpa, item.pathSegs(), from / 2, to / 2) catch return error.OutOfMemory;
            return setSegs(w, item, segs);
        }
        new = try std.mem.concat(a, f64, &.{ old[0..from], old[to..] });
    } else {
        const from: usize = @intCast(@mod(f, n));
        const to: usize = @intCast(@mod(l, n));
        if (to >= from) {
            new = try std.mem.concat(a, f64, &.{ old[0..from], old[to + 2 ..] });
        } else if (from > to + 2) {
            // The count of a range over the end is right, but Tk 8.6.16
            // and 9.1.0 keep the points from `to`, not after it.
            new = try a.dupe(f64, old[to..][0 .. from - to - 2]);
        }
    }
    try setCoords(w, item, new);
    touch(w, item);
}

/// `CANVAS imove`: a delete of the point at the index and an insert there,
/// as in Tk. So the `end` of a line, past its last point, appends.
pub fn movePoint(w: *Widget, it: *ztcl.Interp, item: *ItemT, v: Value, x: f64, y: f64) ztcl.Error!void {
    const i = try coordIndex(it, item, v);
    if (item.type == .path) {
        // The point keeps its place in the segment.
        const at: usize = @intCast(i);
        if (at + 1 >= item.coords().len) return;
        item.coords()[at] = x;
        item.coords()[at + 1] = y;
        return touch(w, item);
    }
    try deletePoints(w, it, item, i, i);
    try spliceIn(w, it, item, i, &.{ x, y });
}

/// The spans of a text item for an edit, or null for an item with none.
fn spansOf(w: *Widget, it: *ztcl.Interp, item: *const ItemT) ztcl.Error!?[]spans.Span {
    const text = item.style.attr.spans;
    if (text.len == 0) return null;
    var msg: []const u8 = "bad spans";
    var buf: [256]u8 = undefined;
    // The words can be slices of the text, which the edit frees.
    return spans.parse(it.alloc(), try it.alloc().dupe(u8, text), w.app.scaling, &msg, &buf) catch return it.fail("{s}", .{msg});
}

/// `rchars` of a path: the points of the list `sv` in the place of the
/// points from the index `f` to the index `l`, both in it. A list that Tk
/// ignores (see `insertPoints`) only deletes.
pub fn replacePoints(w: *Widget, it: *ztcl.Interp, item: *ItemT, f: isize, l: isize, sv: Value) ztcl.Error!void {
    const count = item.coords().len;
    var pts: []pathdata.P = &.{};
    words: {
        const words = it.list(sv) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => break :words,
        };
        if (words.len % 2 == 1) break :words;
        const got = try it.alloc().alloc(pathdata.P, words.len / 2);
        for (got, 0..) |*p, k| {
            const x = plainNumber(try it.str(words[2 * k])) orelse break :words;
            const y = plainNumber(try it.str(words[2 * k + 1])) orelse break :words;
            if (!std.math.isFinite(x) or !std.math.isFinite(y)) break :words;
            p.* = .{ x, y };
        }
        pts = got;
    }
    const from: usize = @intCast(std.math.clamp(f, 0, @as(isize, @intCast(count))));
    const to: usize = @max(from, @min(@as(usize, @intCast(@max(l, -2) + 2)), count));
    const segs = pathedit.replaced(item.ex().gpa, item.pathSegs(), from / 2, to / 2, pts) catch return error.OutOfMemory;
    return setSegs(w, item, segs);
}

/// Gives a path its new segments, which it owns. They are of the
/// allocator of the item (`Extra.gpa`).
fn setSegs(w: *Widget, item: *ItemT, segs: []pathdata.Seg) ztcl.Error!void {
    pathedit.replace(w, item, segs) catch {
        item.ex().gpa.free(segs);
        return error.OutOfMemory;
    };
    touch(w, item);
}

pub fn insertInto(w: *Widget, it: *ztcl.Interp, item: *ItemT, at: Value, sv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon or item.type == .path) {
        return insertPoints(w, it, item, try coordIndex(it, item, at), sv);
    }
    if (item.type != .text) return;
    const s = try it.str(sv);
    const i = try textIndex(w, it, item, at);
    const old = item.style.attr.text;
    const b = byteOf(old, i);
    const text = try std.mem.concat(it.alloc(), u8, &.{ old[0..b], s, old[b..] });
    const list = try spansOf(w, it, item);
    if (list) |l| try spans.insert(it.alloc(), l, b, s);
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
    try setText(w, item, text, list);
}

pub fn deleteChars(w: *Widget, it: *ztcl.Interp, item: *ItemT, fv: Value, lv: Value) ztcl.Error!void {
    const d = dataOf(w);
    if (item.type == .line or item.type == .polygon or item.type == .path) {
        return deletePoints(w, it, item, try coordIndex(it, item, fv), try coordIndex(it, item, lv));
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
    const list = try spansOf(w, it, item);
    if (list) |x| try spans.remove(it.alloc(), x, bf, bl);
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
    try setText(w, item, text, list);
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
    // The search of the item comes before the check of the option, as in Tk.
    const target: ?*ItemT = if (args.len < 2) null else for (try matching(w, it, args[1])) |item| {
        if (item.type == .text) break item;
    } else return it.failCode("TK CANVAS SELECTABLE_ITEM", "can't find an indexable and selectable item \"{s}\"", .{try it.str(args[1])});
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
            const item = target.?;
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
/// TK CANVAS ITEM_INDEX and the item type in capitals (POLY for a polygon).
fn failIndex(it: *ztcl.Interp, item: *const ItemT, t: []const u8) ztcl.Error {
    var buf: [32]u8 = undefined;
    const name = if (item.type == .polygon) "poly" else @tagName(item.type);
    const up = std.ascii.upperString(&buf, name[0..@min(name.len, buf.len)]);
    return it.failWords(&.{ "TK", "CANVAS", "ITEM_INDEX", up }, "bad index \"{s}\"", .{t});
}
