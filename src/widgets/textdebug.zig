//! The trace of `text debug on`: the global variables `tk_textRelayout`
//! and `tk_textRedraw`, which Tk sets at each redisplay of a text to the
//! display lines that it laid out and the display lines that it drew.
//! The tests of Tk read them to check how much a change redisplays.
//!
//! ztk lays out and paints in its own way, so the trace follows the
//! rules of the redisplay of Tk from the display lines in the window
//! before and after a change:
//!
//! - The trace keeps the display lines of the last paint: the position
//!   of the first character, the y, and the height. An edit moves them
//!   with the text, as marks, and a display line of a changed line is
//!   gone.
//! - A display line is laid out again when it is new in the window,
//!   when its line changed (an edit or a tag with an option of the
//!   layout makes the whole line dirty), or when the configuration or the
//!   size of the widget changed (all of them). Each one is also drawn.
//! - A display line that stays is copied to its new place, so it is not
//!   drawn again, unless a tag of colors or the insert cursor changed its
//!   characters.
//! - When the end of the text leaves room at the bottom of the window,
//!   Tk fills the window with the display lines before the top, from the
//!   bottom up. The trace lists the display lines before the top that the
//!   view had (the old top, moved with the text, or the line of
//!   `yview index`) in that order, and always as laid out again.
//! - The space below the last display line is drawn ("eof") when it grows
//!   or after a change of all of them, and the borders ("borders") after
//!   a change of the configuration or the size.
//!
//! - A display line is named by its first character that is not elided.
//!   A display line of lines that elided newlines join is laid out again
//!   when one of its lines changed.
//! - A display line that shows more of itself after a scroll is drawn:
//!   the scroll copies only the part that showed.
//! - The display lines that moved are copied from the top down, a run of
//!   them with the same offset in one copy. A display line that moved is
//!   drawn when its old band meets an area that is not good to copy, and
//!   that part, at its new place, is not under a window: an area that a
//!   window over the text hides, an area that a gone window exposed, or
//!   the new place of an earlier copy with another offset.
//! - A view that moved left or right draws each display line; `xview` to
//!   the same place draws none.
//! - A window that leaves the screen over a text (a destroy or an unmap)
//!   exposes its area: the display lines in the area are drawn again, the
//!   space below the last one ("eof") if the area reaches it, and the
//!   borders if the area reaches past the content, with no new layout.
//!
//! - Each display line of a line that got a new layout by an edit is
//!   added to the list `tk_textHeightCalc`, as Tk adds the display lines
//!   whose heights it computes again.
//!
//! As the redisplay of Tk, an idle call after a change of the text, the
//! tags, the insert mark, the view, or the widget sets the variables, so
//! they do not wait for a paint.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const buffer = @import("../text_widget/buffer.zig");
const widget = @import("../widget.zig");
const text = @import("text.zig");
const index = @import("../text_widget/index.zig");
const textview = @import("textview.zig");
const geom = @import("../base/geom.zig");
const Widget = widget.Widget;
const Pos = buffer.Pos;

/// A display line in the window: its first character, y, and height.
/// `from` is the end of the display line before it: the elided text
/// between them belongs to this display line, as in Tk.
pub const Rec = struct { pos: Pos, from: Pos, y: i32, h: i32, gone: bool = false };

pub const Trace = struct {
    prev: std.ArrayListUnmanaged(Rec) = .empty,
    have_prev: bool = false,
    /// The top of the empty space below the last display line, from the
    /// top of the content, at the last paint.
    prev_eof: i32 = 0,
    /// The height of the content at the last paint.
    prev_content_h: i32 = 0,
    /// The horizontal offset of the view at the last paint.
    prev_x: i64 = 0,
    /// The lines to lay out again, first and last.
    dirty: std.ArrayListUnmanaged([2]u32) = .empty,
    /// The characters to draw again, from the first to before the last.
    redraw: std.ArrayListUnmanaged([2]Pos) = .empty,
    /// The changes of the insert mark, in order: from a character to
    /// before the next one.
    changes: std.ArrayListUnmanaged([2]Pos) = .empty,
    full: bool = false,
    touched: bool = false,
    req_top: ?Pos = null,
    /// The view scrolled by `yview` or `see`.
    scroll: bool = false,
    /// The areas that a window exposed, in the coordinates of the text.
    exposed: std.ArrayListUnmanaged(geom.Rect) = .empty,
    idle: ?u64 = null,

    pub fn deinit(t: *Trace, w: *Widget) void {
        const gpa = w.app.gpa;
        if (t.idle) |id| _ = w.app.loop.cancel(id);
        t.idle = null;
        t.prev.deinit(gpa);
        t.dirty.deinit(gpa);
        t.redraw.deinit(gpa);
        t.changes.deinit(gpa);
        t.exposed.deinit(gpa);
    }

    fn clear(t: *Trace) void {
        t.dirty.clearRetainingCapacity();
        t.redraw.clearRetainingCapacity();
        t.changes.clearRetainingCapacity();
        t.full = false;
        t.touched = false;
        t.req_top = null;
        t.scroll = false;
        t.exposed.clearRetainingCapacity();
    }
};

/// The flag of `debug`. It is global, as in Tk: `debug` of any text sets
/// it for each text.
pub var enabled: bool = false;

/// The place of `w` in its toplevel.
fn inTop(w: *const Widget) geom.Point {
    var o: geom.Point = .{ .x = 0, .y = 0 };
    var x: ?*const Widget = w;
    while (x) |p| : (x = p.parent) {
        if (p.isToplevel()) break;
        o.x +|= p.cfg_geom.x;
        o.y +|= p.cfg_geom.y;
    }
    return o;
}

/// The window `gone` leaves the screen: the area that it had on the
/// screen, at its last Configure, is exposed in each text under it.
pub fn windowGone(gone: *Widget) void {
    if (!enabled or !gone.cfg_mapped or gone.isToplevel()) return;
    const o = inTop(gone);
    const area: geom.Rect = .{ .x = o.x, .y = o.y, .w = gone.cfg_geom.w, .h = gone.cfg_geom.h };
    exposeIn(gone.toplevel(), gone, area);
}

fn exposeIn(x: *Widget, gone: *Widget, area: geom.Rect) void {
    if (x == gone or !x.alive()) return;
    if (x.class == &text.class and x.cfg_mapped) {
        const o = inTop(x);
        const r: geom.Rect = .{ .x = area.x - o.x, .y = area.y - o.y, .w = area.w, .h = area.h };
        const x0 = @max(r.x, 0);
        const y0 = @max(r.y, 0);
        const x1 = @min(r.x + r.w, x.cfg_geom.w);
        const y1 = @min(r.y + r.h, x.cfg_geom.h);
        if (x1 > x0 and y1 > y0) {
            const t = &text.viewData(x).trace;
            touch(x, t);
            t.exposed.append(x.app.gpa, .{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 }) catch {};
        }
    }
    for (x.children.items) |c| exposeIn(c, gone, area);
}

/// True when the band of y from `y0` to before `y1`, in the coordinates
/// of the text, meets an exposed area that meets the content.
fn exposedBand(t: *const Trace, c: geom.Rect, y0: i32, y1: i32) bool {
    for (t.exposed.items) |r| {
        if (r.x >= c.x + c.w or r.x + r.w <= c.x) continue;
        if (r.y < y1 and y0 < r.y + r.h) return true;
    }
    return false;
}

fn on(w: *const Widget) ?*Trace {
    const d = text.viewData(w);
    return if (enabled) &d.trace else null;
}

/// A change to show: the idle call of the redisplay.
fn touch(w: *Widget, t: *Trace) void {
    t.touched = true;
    if (t.idle == null) t.idle = w.app.loop.addNativeIdle(runIdle, w) catch null;
}

fn runIdle(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    text.viewData(w).trace.idle = null;
    if (w.alive()) textview.traceLines(w);
}

/// The line `l` after `old` lines from `first` became `new` lines; null
/// for a line that the change replaced.
fn moveLine(l: u32, first: u32, old: u32, new: u32) ?u32 {
    if (l < first) return l;
    if (l >= first + old) return @intCast(@as(i64, l) + @as(i64, new) - @as(i64, old));
    return null;
}

fn movePos(p: Pos, first: u32, old: u32, new: u32) Pos {
    return if (moveLine(p.line, first, old, new)) |l| .{ .line = l, .ch = p.ch } else .{ .line = first, .ch = 0 };
}

/// `old` lines from `first` became `new` lines of the view `w`, by an
/// edit or a tag with an option of the layout: the lines get a new
/// layout.
pub fn edited(w: *Widget, first: u32, old: u32, new: u32) void {
    const t = on(w) orelse return;
    const gpa = w.app.gpa;
    touch(w, t);
    for (t.prev.items) |*r| {
        if (moveLine(r.pos.line, first, old, new)) |l| {
            r.pos.line = l;
        } else {
            r.pos = .{ .line = first, .ch = 0 };
            r.gone = true;
        }
    }
    for (t.dirty.items) |*r| {
        r[0] = moveLine(r[0], first, old, new) orelse first;
        r[1] = moveLine(r[1], first, old, new) orelse first;
    }
    for (t.redraw.items) |*r| {
        r[0] = movePos(r[0], first, old, new);
        r[1] = movePos(r[1], first, old, new);
    }
    for (t.changes.items) |*r| {
        r[0] = movePos(r[0], first, old, new);
        r[1] = movePos(r[1], first, old, new);
    }
    if (t.req_top) |*p| p.* = movePos(p.*, first, old, new);
    if (new > 0) t.dirty.append(gpa, .{ first, first + new - 1 }) catch {};
}

/// The characters from `a` to before `z` look different: their display
/// lines get drawn again.
pub fn redrawRange(w: *Widget, a: Pos, z: Pos) void {
    for (text.peers(w)) |p| {
        const t = on(p) orelse continue;
        touch(p, t);
        t.redraw.append(w.app.gpa, .{ a, z }) catch {};
    }
}

/// The insert mark moved from `old` to `new`: Tk draws the display line
/// of each again for the cursor.
pub fn insertMoved(w: *Widget, old: Pos, new: Pos) void {
    for (text.peers(w)) |p| {
        const t = on(p) orelse continue;
        touch(p, t);
        t.changes.append(w.app.gpa, .{ old, .{ .line = old.line, .ch = old.ch + 1 } }) catch {};
        t.changes.append(w.app.gpa, .{ new, .{ .line = new.line, .ch = new.ch + 1 } }) catch {};
    }
}

// The display lines that the changes of the insert mark free, as
// TextChanged and FindDLine of generic/tkTextDisp.c of Tk 8.6.16 do
// (docs/references/tk.md). Each change frees the display lines from the
// one at the start of its line to the one at the start of the next line
// that elided text does not join to it. A display line that an earlier
// change freed is out of the list: a later change in it finds the next
// display line, and frees that one.
fn endOf(prev: []const Rec, k: usize) Pos {
    return if (k + 1 < prev.len) prev[k + 1].from else .{ .line = prev[k].pos.line + 1, .ch = 0 };
}

fn nextLeft(freed: []const bool, k: usize) ?usize {
    var i = k + 1;
    while (i < freed.len) : (i += 1) if (!freed[i]) return i;
    return null;
}

/// The display line of `p` among those left, or the first one after it.
fn findDLine(prev: []const Rec, freed: []const bool, p: Pos) ?usize {
    var i: usize = (if (freed.len > 0 and !freed[0]) 0 else nextLeft(freed, 0)) orelse return null;
    if (p.line < prev[i].from.line) return i;
    while (prev[i].from.lt(p)) {
        const before = i;
        i = nextLeft(freed, i) orelse return if (p.lt(endOf(prev, before))) before else null;
        if (p.lt(prev[i].from)) return if (p.lt(endOf(prev, before))) before else i;
    }
    return i;
}

fn freeChanged(w: *Widget, t: *const Trace, freed: []bool) void {
    const prev = t.prev.items;
    const buf = text.data(w).buf;
    for (prev, freed) |r, *f| f.* = r.gone;
    for (t.changes.items) |ch| {
        const first = findDLine(prev, freed, .{ .line = ch[0].line, .ch = 0 }) orelse continue;
        var l = ch[1].line + 1;
        while (l < buf.lineCount() and buf.tags.elided(.{ .line = l - 1, .ch = buf.lineChars(l - 1) })) l += 1;
        var last: ?usize = null;
        if (l < buf.lineCount()) {
            last = findDLine(prev, freed, .{ .line = l, .ch = 0 });
            if (last == first) last = nextLeft(freed, first);
        }
        var k = first;
        while (k < prev.len and (last == null or k < last.?)) : (k += 1) freed[k] = true;
    }
}

/// A redisplay with nothing new to lay out or to draw.
pub fn redisplay(w: *Widget) void {
    const t = on(w) orelse return;
    touch(w, t);
}

/// The configuration or the size changed: each display line gets a new
/// layout.
pub fn relayoutAll(w: *Widget) void {
    const t = on(w) orelse return;
    touch(w, t);
    t.full = true;
}

/// `yview index` put `p` at the top of the view.
pub fn topSet(w: *Widget, p: Pos) void {
    const t = on(w) orelse return;
    touch(w, t);
    t.req_top = p;
}

/// The view moved up or down: the new top line is laid out forward.
pub fn scrolled(w: *Widget) void {
    const t = on(w) orelse return;
    touch(w, t);
    t.scroll = true;
    t.req_top = null;
}

/// `xview` ran: Tk redisplays, and draws each display line again if
/// the view moved.
pub fn xscrolled(w: *Widget) void {
    const t = on(w) orelse return;
    touch(w, t);
}

/// True when a tag with a relief and a border covers a character from `a`
/// to before `z`: the top and the bottom display lines draw its border.
fn bordered(w: *Widget, a: Pos, z: Pos) bool {
    const d = text.data(w);
    for (d.buf.tags.order.items) |tag| {
        const bw = tag.get(.borderwidth);
        if (!tag.isSet(.relief) or bw != .pixels or bw.pixels <= 0) continue;
        for (tag.ranges.items) |r| if (r.a.lt(z) and a.lt(r.z)) return true;
    }
    return false;
}

/// True when a line from `a` to `z` is dirty.
fn dirtyLines(t: *const Trace, a: u32, z: u32) bool {
    for (t.dirty.items) |r| if (a <= r[1] and r[0] <= z) return true;
    return false;
}

fn inPrev(t: *const Trace, p: Pos) bool {
    for (t.prev.items) |r| if (!r.gone and r.pos.eql(p)) return true;
    return false;
}

/// The height of the part of a display line at `y` of height `h` in the
/// content.
fn visible(y: i32, h: i32, content_h: i32) i32 {
    return @max(@min(y + h, content_h) - @max(y, 0), 0);
}

/// True when the display line `r` was in the window at the last paint
/// and less of it showed: a scroll copies the part that showed, and the
/// rest is drawn.
fn grew(t: *const Trace, r: Rec, content_h: i32) bool {
    for (t.prev.items) |p| if (!p.gone and p.pos.eql(r.pos)) return visible(r.y, r.h, content_h) > visible(p.y, p.h, t.prev_content_h);
    return false;
}

fn prevRec(t: *const Trace, p: Pos) ?Rec {
    for (t.prev.items) |r| if (!r.gone and r.pos.eql(p)) return r;
    return null;
}

/// Adds the areas of the windows in the tree of `x` that are over the
/// text `w`, in the coordinates of `w`. The windows in `w` and the
/// containers of `w` are not over it.
fn windowsOver(x: *Widget, w: *Widget, o: geom.Point, out: *std.ArrayList(geom.Rect), a: std.mem.Allocator) void {
    if (x == w or !x.alive()) return;
    if (!x.isToplevel() and x.cfg_mapped and !isUnder(w, x)) {
        const xo = inTop(x);
        const r: geom.Rect = .{ .x = xo.x - o.x, .y = xo.y - o.y, .w = x.cfg_geom.w, .h = x.cfg_geom.h };
        if (r.x < w.cfg_geom.w and r.y < w.cfg_geom.h and r.x + r.w > 0 and r.y + r.h > 0) out.append(a, r) catch {};
    }
    for (x.children.items) |c| if (!c.isToplevel()) windowsOver(c, w, o, out, a);
}

/// True when `x` contains `w`.
fn isUnder(w: *const Widget, x: *const Widget) bool {
    var p: ?*const Widget = w.parent;
    while (p) |q| : (p = q.parent) if (q == x) return true;
    return false;
}

fn meet(r: geom.Rect, q: geom.Rect) ?geom.Rect {
    const x0 = @max(r.x, q.x);
    const y0 = @max(r.y, q.y);
    const x1 = @min(r.x + r.w, q.x + q.w);
    const y1 = @min(r.y + r.h, q.y + q.h);
    return if (x1 > x0 and y1 > y0) .{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 } else null;
}

/// True when a copy of `src` down by `dy` takes a part of a bad area
/// that shows at its new place.
fn badCopy(bad: []const geom.Rect, over: []const geom.Rect, src: geom.Rect, dy: i32) bool {
    for (bad) |b| {
        var m = meet(src, b) orelse continue;
        m.y += dy;
        for (over) |o| {
            if (m.x >= o.x and m.y >= o.y and m.x + m.w <= o.x + o.w and m.y + m.h <= o.y + o.h) break;
        } else return true;
    }
    return false;
}

fn redrawn(t: *const Trace, a: Pos, z: Pos) bool {
    for (t.redraw.items) |r| if (r[0].lt(z) and a.lt(r[1])) return true;
    return false;
}

/// At the redisplay: the display lines `recs` in the window, from the top,
/// and the height of the content. Sets the variables of the trace.
pub fn painted(w: *Widget, recs: []const Rec, content_h: i32, xoff: i64) void {
    const t = on(w) orelse return;
    const gpa = w.app.gpa;
    defer {
        t.prev.clearRetainingCapacity();
        t.prev.appendSlice(gpa, recs) catch {};
        t.have_prev = true;
        t.prev_content_h = content_h;
        t.prev_x = xoff;
        t.prev_eof = if (recs.len > 0) @min(recs[recs.len - 1].y + recs[recs.len - 1].h, content_h) else 0;
        t.clear();
    }
    if (!t.touched and t.have_prev) return;
    const top: ?Pos = t.req_top orelse if (t.prev.items.len > 0 and !t.scroll) t.prev.items[0].pos else null;
    const prev = t.prev.items;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var fwd: std.ArrayList([]const u8) = .empty;
    var back: std.ArrayList([]const u8) = .empty;
    var draw: std.ArrayList([]const u8) = .empty;
    const d = text.data(w);
    const c = text.content(w);
    // Only a view that moved left or right draws each display line: an
    // `xview` at the same place draws none, and an edit that makes the
    // longest line shorter can move the view.
    const xmoved = t.have_prev and xoff != t.prev_x;
    var borders = t.full;
    for (t.exposed.items) |r| {
        if (r.x < c.x or r.y < c.y or r.x + r.w > c.x + c.w or r.y + r.h > c.y + c.h) borders = true;
    }
    if (borders) draw.append(a, "borders") catch return;
    // The areas that are not good to copy from: the windows over the
    // text, the exposed areas, and the new places of the earlier copies.
    var over: std.ArrayList(geom.Rect) = .empty;
    windowsOver(w.toplevel(), w, inTop(w), &over, a);
    var bad: std.ArrayList(geom.Rect) = .empty;
    bad.appendSlice(a, over.items) catch return;
    bad.appendSlice(a, t.exposed.items) catch return;
    // The run of display lines that move by the same offset, in one copy.
    // The display lines that the changes of the insert mark freed.
    const freed = a.alloc(bool, prev.len) catch return;
    freeChanged(w, t, freed);
    var run_dy: ?i32 = null;
    var run: std.ArrayList(geom.Rect) = .empty;
    for (recs, 0..) |r, k| {
        var b: [32]u8 = undefined;
        const name = a.dupe(u8, index.format(&b, d.buf, r.pos)) catch return;
        const end: Pos = if (k + 1 < recs.len) recs[k + 1].from else .{ .line = r.pos.line + 1, .ch = 0 };
        // A display line of lines that elided newlines join is dirty when
        // one of its lines is.
        const last_line = if (end.ch == 0 and end.line > r.from.line) end.line - 1 else end.line;
        // `yview` of a character puts its display line at the top.
        const before = if (top) |tp| r.pos.lt(tp) and !tp.lt(end) else false;
        var was_freed = false;
        for (prev, freed) |q, f| if (f and !q.gone and q.pos.eql(r.pos)) {
            was_freed = true;
        };
        const relay = !t.have_prev or t.full or before or was_freed or dirtyLines(t, r.from.line, last_line) or !inPrev(t, r.pos);
        if (relay) (if (before) &back else &fwd).append(a, name) catch return;
        // After a scroll, a display line that becomes or stops being the
        // top or the bottom one draws the border of a tag again.
        const last = k + 1 == recs.len;
        const edge = t.scroll and prev.len > 0 and
            ((r.pos.eql(prev[0].pos) and k != 0) or (r.pos.eql(prev[prev.len - 1].pos) and !last) or
                ((k == 0 or last) and !r.pos.eql(prev[if (k == 0) 0 else prev.len - 1].pos))) and bordered(w, r.from, end);
        const shown = exposedBand(t, c, c.y + r.y, c.y + r.y + r.h);
        var moved_bad = false;
        const was = if (relay) null else prevRec(t, r.pos);
        if (was != null and was.?.y != r.y) {
            const p = was.?;
            const dy = r.y - p.y;
            if (run_dy == null or run_dy.? != dy) {
                bad.appendSlice(a, run.items) catch return;
                run.clearRetainingCapacity();
                run_dy = dy;
            }
            const y0 = @max(p.y, 0);
            const y1 = @min(p.y + p.h, t.prev_content_h);
            if (y1 > y0) {
                const src: geom.Rect = .{ .x = c.x, .y = c.y + y0, .w = c.w, .h = y1 - y0 };
                if (badCopy(bad.items, over.items, src, dy)) {
                    moved_bad = true;
                } else {
                    run.append(a, .{ .x = c.x, .y = c.y + y0 + dy, .w = c.w, .h = y1 - y0 }) catch return;
                }
            }
        } else if (run_dy != null) {
            bad.appendSlice(a, run.items) catch return;
            run.clearRetainingCapacity();
            run_dy = null;
        }
        if (relay or xmoved or edge or shown or moved_bad or grew(t, r, content_h) or redrawn(t, r.from, end)) draw.append(a, name) catch return;
    }
    std.mem.reverse([]const u8, back.items);
    fwd.appendSlice(a, back.items) catch return;
    const eof = if (recs.len > 0) recs[recs.len - 1].y + recs[recs.len - 1].h else 0;
    if (eof < content_h and (t.full or !t.have_prev or eof < t.prev_eof or exposedBand(t, c, c.y + eof, c.y + content_h))) draw.append(a, "eof") catch return;
    setList(w, "::tk_textRelayout", fwd.items);
    setList(w, "::tk_textRedraw", draw.items);
}

/// The lines that an edit made dirty, for `tk_textHeightCalc`.
pub fn dirtyRanges(w: *const Widget) []const [2]u32 {
    const t = on(w) orelse return &.{};
    return t.dirty.items;
}

/// Adds the display line at `p` to `tk_textHeightCalc`.
pub fn heightCalc(w: *Widget, p: Pos) void {
    var b: [32]u8 = undefined;
    const it = w.app.it;
    const name = index.format(&b, text.data(w).buf, p);
    const cur = it.getVarQuiet("::tk_textHeightCalc") catch null;
    var out: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    if (cur) |v| {
        const sv = it.str(v) catch return;
        if (sv.len > 0) {
            out.appendSlice(a, sv) catch return;
            out.append(a, ' ') catch return;
        }
    }
    out.appendSlice(a, name) catch return;
    _ = it.setVar("::tk_textHeightCalc", .{ .str = out.items }) catch {};
}

fn setList(w: *Widget, name: []const u8, items: []const []const u8) void {
    const it = w.app.it;
    const a = it.alloc();
    var out: std.ArrayList(u8) = .empty;
    for (items, 0..) |s, k| {
        if (k > 0) out.append(a, ' ') catch return;
        out.appendSlice(a, s) catch return;
    }
    _ = it.setVar(name, .{ .str = out.items }) catch {};
}
