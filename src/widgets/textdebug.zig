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
    /// The lines to lay out again, first and last.
    dirty: std.ArrayListUnmanaged([2]u32) = .empty,
    /// The characters to draw again, from the first to before the last.
    redraw: std.ArrayListUnmanaged([2]Pos) = .empty,
    full: bool = false,
    touched: bool = false,
    req_top: ?Pos = null,
    /// The view scrolled by `yview` or `see`, or by `xview`.
    scroll: bool = false,
    xscroll: bool = false,
    idle: ?u64 = null,

    pub fn deinit(t: *Trace, w: *Widget) void {
        const gpa = w.app.gpa;
        if (t.idle) |id| _ = w.app.loop.cancel(id);
        t.idle = null;
        t.prev.deinit(gpa);
        t.dirty.deinit(gpa);
        t.redraw.deinit(gpa);
    }

    fn clear(t: *Trace) void {
        t.dirty.clearRetainingCapacity();
        t.redraw.clearRetainingCapacity();
        t.full = false;
        t.touched = false;
        t.req_top = null;
        t.scroll = false;
        t.xscroll = false;
    }
};

fn on(w: *const Widget) ?*Trace {
    const d = text.viewData(w);
    return if (d.debug) &d.trace else null;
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
    redrawRange(w, old, .{ .line = old.line, .ch = old.ch + 1 });
    redrawRange(w, new, .{ .line = new.line, .ch = new.ch + 1 });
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

/// The view moved left or right: Tk draws each display line again.
pub fn xscrolled(w: *Widget) void {
    const t = on(w) orelse return;
    touch(w, t);
    t.xscroll = true;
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

fn dirtyLine(t: *const Trace, l: u32) bool {
    for (t.dirty.items) |r| if (l >= r[0] and l <= r[1]) return true;
    return false;
}

fn inPrev(t: *const Trace, p: Pos) bool {
    for (t.prev.items) |r| if (!r.gone and r.pos.eql(p)) return true;
    return false;
}

fn redrawn(t: *const Trace, a: Pos, z: Pos) bool {
    for (t.redraw.items) |r| if (r[0].lt(z) and a.lt(r[1])) return true;
    return false;
}

/// At the redisplay: the display lines `recs` in the window, from the top,
/// and the height of the content. Sets the variables of the trace.
pub fn painted(w: *Widget, recs: []const Rec, content_h: i32) void {
    const t = on(w) orelse return;
    const gpa = w.app.gpa;
    defer {
        t.prev.clearRetainingCapacity();
        t.prev.appendSlice(gpa, recs) catch {};
        t.have_prev = true;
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
    if (t.full) draw.append(a, "borders") catch return;
    for (recs, 0..) |r, k| {
        var b: [32]u8 = undefined;
        const name = a.dupe(u8, index.format(&b, d.buf, r.pos)) catch return;
        const before = if (top) |tp| r.pos.lt(tp) else false;
        const relay = !t.have_prev or t.full or before or dirtyLine(t, r.pos.line) or !inPrev(t, r.pos);
        if (relay) (if (before) &back else &fwd).append(a, name) catch return;
        const end: Pos = if (k + 1 < recs.len) recs[k + 1].from else .{ .line = r.pos.line + 1, .ch = 0 };
        // After a scroll, a display line that becomes or stops being the
        // top or the bottom one draws the border of a tag again.
        const last = k + 1 == recs.len;
        const edge = t.scroll and prev.len > 0 and
            ((r.pos.eql(prev[0].pos) and k != 0) or (r.pos.eql(prev[prev.len - 1].pos) and !last) or
                ((k == 0 or last) and !r.pos.eql(prev[if (k == 0) 0 else prev.len - 1].pos))) and bordered(w, r.from, end);
        if (relay or t.xscroll or edge or redrawn(t, r.from, end)) draw.append(a, name) catch return;
    }
    std.mem.reverse([]const u8, back.items);
    fwd.appendSlice(a, back.items) catch return;
    const eof = if (recs.len > 0) recs[recs.len - 1].y + recs[recs.len - 1].h else 0;
    if (eof < content_h and (t.full or !t.have_prev or eof < t.prev_eof)) draw.append(a, "eof") catch return;
    setList(w, "::tk_textRelayout", fwd.items);
    setList(w, "::tk_textRedraw", draw.items);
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
