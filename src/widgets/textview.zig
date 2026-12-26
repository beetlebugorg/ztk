//! The view of a `text` widget: the heights of the lines, the scroll
//! offsets, the paint, and the subcommands that need the layout
//! (`bbox`, `dlineinfo`, `see`, `xview`, `yview`, and `@x,y`).
//!
//! The view keeps the height of each line of the text in pixels, and
//! the sums of the heights before each line. A line that the paint or a
//! subcommand did not lay out has an estimate: the line height of the
//! font times the count of display lines that its characters fill at
//! the width of the "0" character. A layout replaces the estimate with
//! the height, and the sums are made again before the next use. An edit
//! sets the lines that it changed back to estimates, so a key in a
//! buffer of 10,000 lines lays out only the lines in the window. An insert
//! or a delete of text at a line of more than one display line gives each
//! line of the edit the old height of that line, as the B-tree of Tk gives
//! a new line the pixel height of the line that it splits
//! (TkBTreeInsertChars in tkTextBTree.c). These heights stay until a
//! layout or the idle calls of `textsync.zig` replace them, as
//! TkTextUpdateLineMetrics does in Tk. So `yview` before `sync` gives the
//! fractions of the old heights, as in Tk. The boxes and `yview index`
//! lay out the lines in the window and above the index first, as Tk finds
//! them from its display lines.
//!
//! `yview` gives the fractions of the sum of the heights, so the view
//! scrolls by pixels, and the offsets ease as the views of `scroll.zig`
//! do. The paint finds the first line in the window with a binary search
//! of the sums, and lays out and draws only the lines in the window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const scroll = @import("../scroll.zig");
const textsync = @import("textsync.zig");
const textdebug = @import("textdebug.zig");
const buffer = @import("../text_widget/buffer.zig");
const tags_mod = @import("../text_widget/tags.zig");
const text = @import("text.zig");
const tl = @import("textlayout.zig");
const textembed = @import("textembed.zig");
const label = @import("label.zig");
const spell = @import("../spell.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

/// The heights of the lines and their sums.
pub const Heights = struct {
    /// The height of each line. Below 0 is an estimate: -1 for the
    /// estimate of `estimate`, and -2 - h for the height h that an edit
    /// gave the line (`noteEdit`).
    h: std.ArrayListUnmanaged(i32) = .empty,
    /// The sum of the heights before each line, and the total at the end.
    ys: std.ArrayListUnmanaged(i64) = .empty,
    dirty: bool = true,
    /// A line can have the height of an edit (-2 - h), which the boxes
    /// and `yview index` lay out first (`settle`, `layoutWindowTo`).
    stale: bool = false,
    /// The content width of the heights. A new width clears them.
    width: i32 = -1,
    /// The generation of the images at the last layout of the lines with
    /// an embedded image.
    images: u32 = 0,
    /// The count of the lines that `shownWidth` laid out, for the tests.
    width_layouts: u32 = 0,
    /// The count of the reads of the style of the selection by the
    /// layout, for the tests.
    sel_styles: u32 = 0,

    pub fn deinit(hs: *Heights, gpa: std.mem.Allocator) void {
        hs.h.deinit(gpa);
        hs.ys.deinit(gpa);
    }
};

/// The measures for the estimates: the line height and the count of
/// characters of the width of "0" in a display line, or 0 with no wrap.
const Est = struct { lh: i32, per: i32 };

fn estMeasures(w: *Widget, avail: i32) Est {
    const lh = text.lineH(w);
    const wv = options.get(w, "-wrap").value;
    if (wv == .word and wv.word == 1) return .{ .lh = lh, .per = 0 };
    const zero = @max(paint.zeroWidth(w.app, w.style.font), 1);
    return .{ .lh = lh, .per = @max(@divTrunc(avail, zero), 1) };
}

fn estimate(w: *Widget, line: u32, m: Est) i32 {
    const h = text.data(w).view.h.items[line];
    if (h <= -2) return -2 - h;
    if (m.per == 0) return m.lh;
    const n: i32 = @intCast(@min(text.data(w).buf.lineChars(line), 1 << 24));
    return m.lh * @max(@divTrunc(n + m.per - 1, m.per), 1);
}

/// Replaces `old` lines from `first` with `new` lines of estimates.
pub fn noteEdit(w: *Widget, first: u32, old: u32, new: u32) void {
    // The peers show the same lines, so each one has the edit.
    for (text.peers(w)) |p| noteEditOne(p, first, old, new, false);
}

/// `noteEdit` for an insert or a delete of text. As the B-tree of Tk
/// gives a new line the pixel height of the line that it splits, and a
/// delete keeps the height of the first line, each line gets the old
/// height of the line `first` when that line had more than one display
/// line. A line of one display line gives the estimates of `estimate`,
/// which are one display line for a short line too.
pub fn noteTextEdit(w: *Widget, first: u32, old: u32, new: u32) void {
    for (text.peers(w)) |p| noteEditOne(p, first, old, new, true);
}

fn noteEditOne(w: *Widget, first: u32, old: u32, new: u32, keep_old: bool) void {
    const d = text.viewData(w);
    if (d.spell) |s| s.edited();
    textdebug.edited(w, first, old, new);
    const gpa = w.app.gpa;
    var hs = &d.view;
    if (hs.h.items.len < first + old) {
        hs.h.clearRetainingCapacity();
        hs.dirty = true;
        return;
    }
    const fill = gpa.alloc(i32, new) catch {
        hs.h.clearRetainingCapacity();
        hs.dirty = true;
        return;
    };
    defer gpa.free(fill);
    var keep: i32 = -1;
    if (keep_old and first < hs.h.items.len) {
        // The height of the line before the edit, real or estimated. The
        // sums are out of date only after an edit, so they give the
        // height of an estimate too.
        const h = hs.h.items[first];
        const old_h: i32 = if (h >= 0) h else if (h <= -2) -2 - h else if (!hs.dirty and first + 1 < hs.ys.items.len) @intCast(@min(hs.ys.items[first + 1] - hs.ys.items[first], 1 << 30)) else -1;
        if (old_h >= 2 * text.lineH(w)) keep = -2 - old_h;
    }
    if (keep != -1) hs.stale = true;
    @memset(fill, keep);
    hs.h.replaceRange(gpa, first, old, fill) catch hs.h.clearRetainingCapacity();
    hs.dirty = true;
}

/// Makes the heights match the lines and the width.
fn ensureSize(w: *Widget) void {
    const d = text.data(w);
    const hs = &d.view;
    const gpa = w.app.gpa;
    const n = d.buf.lineCount();
    const avail = text.content(w).w;
    if (hs.width != avail or hs.h.items.len != n) {
        const old_width = hs.width;
        hs.h.resize(gpa, n) catch return;
        @memset(hs.h.items, -1);
        hs.stale = false;
        hs.width = avail;
        hs.dirty = true;
        textsync.measureLater(w);
        // A width of -1 asks for new heights after a change of the tags.
        if (old_width >= 0 and old_width != avail) textdebug.relayoutAll(w);
    }
}

/// `count -update`: lays out the lines from `first` to `last` that have
/// an estimate, and each line of the range with an embedded window or
/// image, whose size can change with no edit of the text.
pub fn measureRange(w: *Widget, first: u32, last: u32) void {
    if (!w.alive()) return;
    w.app.ensureStyle(w);
    ensure(w);
    const d = text.data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const end = @min(last + 1, @as(u32, @intCast(d.view.h.items.len)));
    var line = @max(first, d.buf.first);
    while (line < end) : (line += 1) {
        if (d.view.h.items[line] >= 0) continue;
        _ = layoutLine(w, line, arena.allocator()) catch break;
        if (line % 256 == 0) _ = arena.reset(.retain_capacity);
    }
    for (d.embeds.items) |e| {
        if (e.pos.line < first or e.pos.line > last) continue;
        _ = layoutLine(w, e.pos.line, arena.allocator()) catch break;
    }
    sync(w);
}

/// Lays out up to `budget` lines that have an estimate, from the first
/// line, as the idle calls of Tk bring the line metrics up to date. True
/// when no estimate is left.
pub fn measureSome(w: *Widget, budget: usize) bool {
    if (!w.alive() or w.geom.w <= 0) return true;
    ensure(w);
    const d = text.data(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    var left = budget;
    var line: u32 = d.buf.first;
    var done = true;
    while (line < d.view.h.items.len) : (line += 1) {
        if (d.view.h.items[line] >= 0) continue;
        if (left == 0) {
            done = false;
            break;
        }
        left -= 1;
        _ = layoutLine(w, line, arena.allocator()) catch break;
        if (left % 256 == 0) _ = arena.reset(.retain_capacity);
    }
    if (done) d.view.stale = false;
    // The scroll commands get the new fractions.
    if (left != budget) {
        sync(w);
        report(w);
    }
    return done;
}

/// Makes the heights match the lines and the width, and the sums.
fn ensure(w: *Widget) void {
    ensureSize(w);
    const d = text.data(w);
    const hs = &d.view;
    if (!hs.dirty) return;
    const n = d.buf.lineCount();
    hs.ys.resize(w.app.gpa, n + 1) catch return;
    const m = estMeasures(w, hs.width);
    var y: i64 = 0;
    // A line before the view of the peer (`-startline`) has no height.
    for (hs.h.items, 0..) |h, i| {
        hs.ys.items[i] = y;
        if (i < d.buf.first) continue;
        y += if (h >= 0) h else estimate(w, @intCast(i), m);
    }
    hs.ys.items[n] = y;
    hs.dirty = false;
}

/// The y of the top of a line from the top of the text.
pub fn lineY(w: *Widget, line: u32) i64 {
    ensure(w);
    const ys = text.data(w).view.ys.items;
    if (ys.len == 0) return 0;
    return ys[@min(line, ys.len - 1)];
}

fn total(w: *Widget) i64 {
    ensure(w);
    const ys = text.data(w).view.ys.items;
    return if (ys.len == 0) 0 else ys[ys.len - 1];
}

/// The line that covers the y offset `y` from the top of the text.
fn lineAt(w: *Widget, y: i64) u32 {
    ensure(w);
    const d = text.data(w);
    const ys = d.view.ys.items;
    const n = d.buf.lineCount();
    if (ys.len == 0 or n <= d.buf.first) return d.buf.first;
    var lo: usize = d.buf.first;
    var hi: usize = n;
    while (hi - lo > 1) {
        const mid = (lo + hi) / 2;
        if (ys[mid] <= y) lo = mid else hi = mid;
    }
    return @intCast(lo);
}

/// The layout of a line. It records the height of the line.
pub fn layoutLine(w: *Widget, line: u32, a: std.mem.Allocator) !tl.Para {
    const d = text.data(w);
    ensureSize(w);
    const hs = &d.view;
    const p = try tl.layout(w, line, hs.width, a);
    setHeight(w, line, p.h);
    // The other lines of a paragraph have no display line of their own.
    if (p.head == line) for (1..p.starts.len) |i| setHeight(w, line + @as(u32, @intCast(i)), 0);
    return p;
}

/// Records the height of a line from its layout.
fn setHeight(w: *Widget, line: u32, h: i32) void {
    const d = text.data(w);
    const hs = &d.view;
    if (line < hs.h.items.len and hs.h.items[line] != h) {
        const old = if (hs.h.items[line] >= 0) hs.h.items[line] else estimate(w, line, estMeasures(w, hs.width));
        hs.h.items[line] = h;
        // The sums after the line move by the change of its height.
        if (!hs.dirty and old != h and hs.ys.items.len == hs.h.items.len + 1) {
            // A line above the window keeps the first line of the window
            // at the top, as the view of Tk starts at an index.
            const v = &d.vy;
            if (@as(f64, @floatFromInt(hs.ys.items[line + 1])) <= v.pos) {
                const dy: f64 = @floatFromInt(h - old);
                v.pos += dy;
                if (v.moving) v.from += dy;
            }
            for (hs.ys.items[line + 1 ..]) |*y| y.* += h - old;
        }
    }
}

/// Sets the sizes of the views from the heights and the window.
pub fn sync(w: *Widget) void {
    const d = text.data(w);
    const c = text.content(w);
    // A wrapped line is wider than the window only for an embedded
    // window or image wider than it: the view scrolls to it, as in Tk.
    const xw = @max(shownWidth(w), c.w);
    d.vy.setSize(@floatFromInt(total(w)), @floatFromInt(c.h));
    d.vx.setSize(@floatFromInt(xw), @floatFromInt(c.w));
}

/// The width of the widest line in the window: the horizontal view of Tk
/// counts the lines that show, so a long line out of the window does not
/// count.
fn shownWidth(w: *Widget) i32 {
    const d = text.data(w);
    const c = text.content(w);
    if (wrapsInside(w)) return 0;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const yoff: i64 = @intFromFloat(@round(d.vy.pos));
    const n = d.buf.lineCount();
    var l = lineAt(w, @max(yoff, 0));
    var widest: i32 = 0;
    const wv = options.get(w, "-wrap").value;
    const none = wv == .word and wv.word == 1;
    while (l < n and lineY(w, l) < yoff + c.h) : (l += 1) {
        // The layout alone: the heights keep their values until a paint
        // or `count -update`.
        const p = tl.layout(w, l, d.view.width, arena.allocator()) catch break;
        d.view.width_layouts +%= 1;
        if (none) {
            widest = @max(widest, p.w);
            continue;
        }
        // A wrapped line can end in spaces past the edge: they do not
        // count, as in Tk.
        for (p.lines) |dl| widest = @max(widest, shownEnd(w, dl, arena.allocator()));
    }
    return widest;
}

/// True when no line can be wider than the window: the text wraps, it has
/// no embedded window or image, no tag sets a margin, a wrap, or tab
/// stops, and the window is wider than any one character. `shownWidth` then needs no layout of the lines in the window,
/// which shaped each of them again at each paint (ztk#2321).
fn wrapsInside(w: *Widget) bool {
    const d = text.data(w);
    const wv = options.get(w, "-wrap").value;
    if (wv == .word and wv.word == 1) return false;
    if (d.embeds.items.len > 0) return false;
    // In a window narrower than a few characters, as a text before its
    // map (1 pixel), one character can be wider than the window.
    if (text.content(w).w < 4 * @as(i32, @intFromFloat(@ceil(w.style.font.size)))) return false;
    for (d.buf.tags.order.items) |t| {
        for ([_]tags_mod.Opt{ .lmargin1, .lmargin2, .wrap, .tabs, .tabstyle }) |o| if (t.isSet(o)) return false;
    }
    return true;
}

/// The right end of a display line without its spaces at the end.
fn shownEnd(w: *Widget, dl: tl.DLine, a: std.mem.Allocator) i32 {
    var k = dl.pieces.len;
    while (k > 0) {
        k -= 1;
        const pc = dl.pieces[k];
        if (pc.attrs.elide) continue;
        if (pc.tab or pc.emb != null) return pc.x + pc.w;
        const t = dl.s[pc.b0..pc.b1];
        const kept = std.mem.trimEnd(u8, t, " ");
        if (kept.len == 0) continue;
        return tl.xOf(w, dl, pc.c1 - @as(u32, @intCast(t.len - kept.len)), a);
    }
    return dl.x;
}

fn report(w: *Widget) void {
    const d = text.data(w);
    scroll.report(w, &d.vx, "-xscrollcommand");
    scroll.report(w, &d.vy, "-yscrollcommand");
}

/// A point of a position in the window: the display line, the x, and the
/// character of the position in its paragraph.
const Place = struct { line_y: i64, dl: tl.DLine, x: i32, ch: u32 };

/// The paragraph of a position (textlayout.zig): the layout of its first
/// line and the character of the position in it.
const At = struct { para: tl.Para, ch: u32 };

fn paraAt(w: *Widget, p: Pos, a: std.mem.Allocator) !At {
    const para = try layoutLine(w, tl.headOf(w, p.line), a);
    return .{ .para = para, .ch = tl.charOf(para.head, para.starts, p) };
}

fn place(w: *Widget, p: Pos, a: std.mem.Allocator) ?Place {
    const d = text.data(w);
    if (p.line >= d.buf.lineCount()) return null;
    layoutWindowTo(w, p.line, a);
    const at = paraAt(w, p, a) catch return null;
    const dl = at.para.lines[tl.lineOf(at.para, at.ch)];
    return .{ .line_y = lineY(w, at.para.head), .dl = dl, .x = tl.xOf(w, dl, at.ch, a), .ch = at.ch };
}

/// Lays out the lines from the top of the window to `line`, as far as
/// the bottom of the window: Tk finds the boxes of the window from its
/// display lines, so an estimate above a line in the window must not
/// move its box. A line with a height of a layout keeps it.
fn layoutWindowTo(w: *Widget, line: u32, a: std.mem.Allocator) void {
    const d = text.data(w);
    const yoff: i64 = @intFromFloat(@round(d.vy.pos));
    const bottom = yoff + text.content(w).h;
    var l = lineAt(w, @max(yoff, 0));
    while (l < line and l < d.view.h.items.len and lineY(w, l) < bottom) : (l += 1) {
        if (d.view.h.items[l] < 0) _ = layoutLine(w, l, a) catch return;
    }
}

/// The position that covers a point of the widget.
pub fn nearest(w: *Widget, x: i64, y: i64) Pos {
    w.app.ensureStyle(w);
    const d = text.data(w);
    const c = text.content(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const yoff: i64 = @intFromFloat(@round(d.vy.pos));
    const xoff: i64 = @intFromFloat(@round(d.vx.pos));
    // A point outside the content counts as the nearest point of the content.
    const cy = std.math.clamp(y, c.y, c.y + @max(c.h, 1) - 1);
    // The lines from the top of the window to the point get their real
    // heights first: a change of the tags since the last paint leaves
    // estimates, and an estimate can give the wrong line.
    {
        const n = d.buf.lineCount();
        var l = lineAt(w, @max(yoff, 0));
        const want = cy - c.y + yoff;
        while (l < n and lineY(w, l) <= want) : (l += 1) {
            _ = layoutLine(w, l, a) catch break;
        }
    }
    const ty = std.math.clamp(cy - c.y + yoff, 0, @max(total(w) - 1, 0));
    const line = tl.headOf(w, lineAt(w, ty));
    const para = layoutLine(w, line, a) catch return .{ .line = line };
    const top = lineY(w, line);
    var k: usize = 0;
    while (k + 1 < para.lines.len and ty >= top + para.lines[k].y + para.lines[k].h) k += 1;
    // A point above the content gives the left edge of the top display line,
    // as in Tk: a drag above the window selects to the start (text.test
    // 38.1).
    // A point left of the content counts as the left edge of the content.
    const px = if (y < c.y) xoff else @max(x, c.x) - c.x + xoff;
    return tl.posAt(line, para.starts, tl.charAtX(w, para.lines[k], px, a));
}

/// A place between two characters, and the side on which the pointer is.
pub const Gap = struct { pos: Pos, after: bool };

/// The place between two characters that is nearest to a point, as
/// TextClosestGap of text.tcl: a point on the far half of a character gives
/// the place after it, with `after`. A point right of the text of a
/// display line gives the end of that line, where Tk gives the start of the
/// next line (docs/differences.md). A `drag` takes the last letter of a line
/// that wraps inside a word: the place after it is the start of the next line.
pub fn closestGap(w: *Widget, x: i64, y: i64, drag: bool) Gap {
    const p = nearest(w, x, y);
    const at: Gap = .{ .pos = p, .after = false };
    const d = text.data(w);
    const c = text.content(w);
    if (y < c.y or p.line >= d.buf.lineCount() or p.ch >= d.buf.lineChars(p.line)) return at;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const pl = place(w, p, a) orelse return at;
    const next = d.buf.nextCluster(p);
    const end = pl.ch + (next.ch -| p.ch);
    if (next.line != p.line) return at;
    if (end >= pl.dl.c1 and pl.dl.c1 < pl.dl.n and (!drag or ztcl.ucd.isSpace(d.buf.charAt(p)))) return at;
    const xoff: i64 = @intFromFloat(@round(d.vx.pos));
    const px = x - c.x + xoff;
    // The cursor places before and after the character. The one after it is
    // at its left in a run from right to left.
    const x0 = pl.x;
    const rtl = tl.rtlAt(pl.dl, pl.ch);
    var x1 = tl.xOf(w, pl.dl, end, a);
    if (tl.boxOf(w, pl.dl, pl.ch, a)) |bx| if (rtl) {
        x1 = bx.x;
    } else if (end == pl.ch + 1) {
        x1 = bx.x + bx.w;
    };
    const far = if (rtl) px < x1 + @divTrunc(x0 - x1, 2) else px - x0 >= @divTrunc(x1 - x0, 2);
    return if (far) .{ .pos = next, .after = true } else at;
}

/// True when the character at `p` is in a run from right to left, so
/// the arrow keys move against the order of the text (ztk#1036).
pub fn rtlAt(w: *Widget, p: Pos) bool {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const pl = place(w, p, arena.allocator()) orelse return false;
    return tl.rtlAt(pl.dl, pl.ch);
}

/// The x offset of a position in its display line.
pub fn xOf(w: *Widget, p: Pos) i32 {
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const pl = place(w, p, arena.allocator()) orelse return 0;
    return pl.x;
}

/// The count of display lines from `p` to `z`.
pub fn displayLines(w: *Widget, p: Pos, z: Pos) i64 {
    if (z.lt(p)) return -displayLines(w, z, p);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const d = text.data(w);
    var n: i64 = 0;
    // The lines of a paragraph count as its first line.
    const n_lines = d.buf.lineCount();
    const p_head = if (p.line < n_lines) tl.headOf(w, p.line) else p.line;
    const z_head = if (z.line < n_lines) tl.headOf(w, z.line) else z.line;
    var line = p_head;
    while (line <= z_head and line < n_lines) {
        const para = layoutLine(w, line, a) catch return n;
        const from = if (line == p_head) tl.lineOf(para, tl.charOf(line, para.starts, p)) else 0;
        const to = if (line == z_head) tl.lineOf(para, tl.charOf(line, para.starts, z)) else para.lines.len;
        n += @as(i64, @intCast(to)) - @as(i64, @intCast(from));
        line += @intCast(para.starts.len);
        _ = arena.reset(.retain_capacity);
    }
    return n;
}

// ---- Subcommands ----

fn steps(w: *Widget, axis: u1) scroll.Steps {
    const c = text.content(w);
    if (axis == 0) {
        const zero: f64 = @floatFromInt(@max(paint.zeroWidth(w.app, w.style.font), 1));
        return .{ .unit = zero, .page = @floatFromInt(@max(c.w - 2 * @as(i32, @intFromFloat(zero)), 1)) };
    }
    const lh: f64 = @floatFromInt(text.lineH(w));
    return .{ .unit = lh, .page = @max(@as(f64, @floatFromInt(c.h)) - 2 * lh, lh) };
}

pub fn cmdView(w: *Widget, it: *ztcl.Interp, argv: []const Value, axis: u1) ztcl.Error!Value {
    w.app.ensureStyle(w);
    sync(w);
    const d = text.data(w);
    const v = if (axis == 0) &d.vx else &d.vy;
    const word = if (axis == 0) "xview" else "yview";
    if (argv.len == 2) return try scroll.fractionsValue(it.alloc(), v.fractions());
    // One word after `yview` is an index or a line number, as in Tk, and
    // so are two words that start with `-pickplace`.
    const raw = try it.str(argv[2]);
    const pick = axis == 1 and raw.len >= 2 and text.prefix(raw, "-pickplace");
    if (pick and argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} yview -pickplace lineNum|index\"", .{w.path});
    if (axis == 1 and (argv.len == 3 or pick)) return try yviewIndex(w, it, argv, pick);
    const op = scroll.viewOp(raw);
    const eq = std.mem.eql;
    if (eq(u8, op, "moveto")) {
        _ = try scroll.command(w, it, argv, v, steps(w, axis), false);
        // The view starts at a whole pixel, as in Tk.
        v.pos = v.clampPos(@round(v.pos));
        if (!v.moving) v.jump(v.pos);
        if (axis == 0) textdebug.xscrolled(w) else textdebug.scrolled(w);
        text.repaintView(w);
        report(w);
        return Value.empty;
    }
    if (eq(u8, op, "scroll")) {
        // Tk 9.1 orders the units by name, and reads a count of pages or
        // units as a double (TextGetScrollInfoObj of tkTextDisp.c).
        const t9 = it.tcl9();
        const units_text = if (t9) "pages|pixels|units" else "units|pages|pixels";
        const units_list = if (t9) "pages, pixels, or units" else "units, pages, or pixels";
        if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} {s} scroll number {s}\"", .{ w.path, word, units_text });
        const t = try it.str(argv[3]);
        // The unit comes first, as in Tk; "p" is pages or pixels.
        const what = try it.str(argv[4]);
        const Unit = enum { units, pages, pixels };
        const unit: Unit = if (text.prefix(what, "units")) .units else if (what.len >= 2 and text.prefix(what, "pages")) .pages else if (what.len >= 2 and text.prefix(what, "pixels")) .pixels else if (eq(u8, what, "p")) return it.fail("ambiguous argument \"{s}\": must be {s}", .{ what, units_list }) else return it.fail("bad argument \"{s}\": must be {s}", .{ what, units_list });
        const number_kind = if (t9) "floating-point number" else "integer";
        // A count of pixels is a screen distance, such as 1.3i. ztk
        // accepts a fraction of a unit or a page, for a touchpad.
        const n: f64 = if (unit == .pixels)
            @floatFromInt(options.parsePixels(std.mem.trim(u8, t, " "), w.app.scaling) orelse return options.failPixels(it, null, t, false))
        else
            std.fmt.parseFloat(f64, std.mem.trim(u8, t, " ")) catch return it.fail("expected {s} but got \"{s}\"", .{ number_kind, t });
        if (!std.math.isFinite(n)) return it.fail("expected {s} but got \"{s}\"", .{ number_kind, t });
        const st = steps(w, axis);
        const delta = switch (unit) {
            .units => n * st.unit,
            .pages => n * st.page,
            .pixels => n,
        };
        // The lines on the way get their real heights first, as the view
        // of Tk counts display lines: an estimate is wrong for a line that
        // an elided newline joins to the line above it. A layout of a line
        // above the window moves the view with it, so the top stays.
        if (axis == 1 and delta != 0) {
            const c = text.content(w);
            const anchor = nearest(w, c.x, c.y);
            const off = v.pos - @as(f64, @floatFromInt(yOf(w, anchor)));
            var arena = std.heap.ArenaAllocator.init(w.app.gpa);
            defer arena.deinit();
            const want: i64 = @intFromFloat(@abs(delta) + @as(f64, @floatFromInt(c.h)));
            var got: i64 = 0;
            var l = anchor.line;
            const n_lines = d.buf.lineCount();
            while (got < want and l < n_lines) {
                const para = layoutLine(w, l, arena.allocator()) catch break;
                got += para.h;
                if (delta < 0) {
                    if (l <= d.buf.first) break;
                    l -= 1;
                } else l += 1;
                _ = arena.reset(.retain_capacity);
            }
            v.jump(@as(f64, @floatFromInt(yOf(w, anchor))) + off);
        }
        v.scrollBy(w, delta, n != @trunc(n));
        if (axis == 0) textdebug.xscrolled(w) else textdebug.scrolled(w);
        text.repaintView(w);
        report(w);
        return Value.empty;
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", raw, "{s} option \"{s}\": must be moveto or scroll", .{ if (raw.len == 0) "ambiguous" else "bad", raw });
}

fn yviewIndex(w: *Widget, it: *ztcl.Interp, argv: []const Value, pick: bool) ztcl.Error!Value {
    const d = text.data(w);
    const v = &d.vy;
    // `yview lineNum` puts the line with the number (from 0) at the top,
    // `yview index` puts the line of the index at the top, and
    // `-pickplace` scrolls as `see` does.
    const arg = argv[argv.len - 1];
    const s = try it.str(arg);
    var p: Pos = undefined;
    if (std.fmt.parseInt(i64, s, 10)) |n| {
        // The number counts from the first line of the view of the peer.
        p = .{ .line = @intCast(std.math.clamp(@as(i64, d.buf.first) +| n, d.buf.first, @max(d.buf.lineCount(), d.buf.first + 1) - 1)) };
    } else |_| {
        p = try text.getIndex(w, it, arg);
        if (p.line >= d.buf.lineCount()) p = d.buf.last();
    }
    if (pick) {
        see(w, p);
        report(w);
        return Value.empty;
    }
    textdebug.topSet(w, p);
    settle(w, p.line);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const pl = place(w, p, arena.allocator()) orelse return Value.empty;
    // The layouts above can change the end of the text.
    sync(w);
    v.moveTo(w, v.clampPos(@floatFromInt(pl.line_y + pl.dl.y)), scroll.step_us);
    text.repaintView(w);
    report(w);
    return Value.empty;
}

/// The position at the top left of the view, or null when the view shows
/// the start of the text, or when its top line is before `line`: an edit
/// from `line` on leaves the top.
pub fn topIndex(w: *Widget, line: u32) ?Pos {
    const d = text.data(w);
    if (d.vy.pos <= 0) return null;
    if (lineAt(w, @intFromFloat(@round(d.vy.pos))) < line) return null;
    const c = text.content(w);
    return nearest(w, c.x, c.y);
}

/// `scan mark`: keeps the display line at the top of the view and the y
/// of the view from its top.
pub fn scanMark(w: *Widget) void {
    const d = text.data(w);
    sync(w);
    const c = text.content(w);
    d.scan_top = displayEdge(w, nearest(w, c.x, c.y), false);
    d.scan_off = d.vy.pos - @as(f64, @floatFromInt(yOf(w, d.scan_top)));
}

/// `scan dragto`: the y of the view `delta` pixels above the view at the
/// mark. The lines from the goal to the line of the mark get a layout,
/// and the goal is found again in the heights of the layout, until it is
/// in a line with a layout.
pub fn scanY(w: *Widget, delta: f64) f64 {
    const d = text.data(w);
    const c = text.content(w);
    var want: f64 = 0;
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        want = @as(f64, @floatFromInt(yOf(w, d.scan_top))) + d.scan_off - delta;
        const y: i64 = @intFromFloat(@max(want, 0));
        const a = lineAt(w, y);
        const z = lineAt(w, y + c.h);
        const first = @min(a, d.scan_top.line);
        const last = @max(z, d.scan_top.line);
        var stale = false;
        var l = first;
        while (l <= last and l < d.view.h.items.len) : (l += 1) {
            if (d.view.h.items[l] < 0) stale = true;
        }
        if (!stale) break;
        measureRange(w, first, last);
    }
    return want;
}

/// Puts the display line of `p` at the top of the view, or as near as the
/// end of the text lets it, with no glide.
pub fn setTop(w: *Widget, p: Pos) void {
    const d = text.data(w);
    w.app.ensureStyle(w);
    // The start of the text is at 0 with no layout, so the first line
    // keeps the height of an edit, as the B-tree of Tk does.
    if (p.line <= d.buf.first and p.ch == 0) {
        sync(w);
        d.vy.jump(0);
        return;
    }
    settle(w, p.line);
    sync(w);
    d.vy.jump(d.vy.clampPos(@floatFromInt(yOf(w, p))));
}

/// Lays out each line above `line` that has the height of an edit, and
/// the lines from `line` down that fill the window. The view of Tk puts
/// an index at the top; here the y of the line and the end of the text
/// must not come from those heights.
fn settle(w: *Widget, line: u32) void {
    ensure(w);
    const d = text.data(w);
    if (!d.view.stale) return;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const n: u32 = @intCast(d.view.h.items.len);
    var l: u32 = d.buf.first;
    while (l < @min(line, n)) : (l += 1) {
        if (d.view.h.items[l] <= -2) _ = layoutLine(w, l, a) catch return;
    }
    const want: i64 = text.content(w).h;
    var got: i64 = 0;
    l = @min(line, n);
    while (l < n and got < want) : (l += 1) {
        got += (layoutLine(w, l, a) catch return).h;
    }
}

/// The y of the top of the display line of a position, from the top of
/// the text.
pub fn yOf(w: *Widget, p: Pos) i64 {
    const d = text.data(w);
    if (p.line >= d.buf.lineCount()) return total(w);
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const pl = place(w, p, arena.allocator()) orelse return 0;
    return pl.line_y + pl.dl.y;
}

/// Scrolls so that a position shows: by the least move when it is near
/// the window, and to the middle of the window when it is far.
/// Gives the trace of `text debug` the display lines in the window.
pub fn traceLines(w: *Widget) void {
    const d = text.data(w);
    if (!textdebug.enabled) return;
    w.app.ensureStyle(w);
    sync(w);
    const content_h = text.content(w).h;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var recs: std.ArrayList(textdebug.Rec) = .empty;
    const yoff: i64 = @intFromFloat(@round(d.vy.pos));
    var line = lineAt(w, @max(yoff, 0));
    const n = d.buf.lineCount();
    // The display lines of the lines that an edit changed.
    for (textdebug.dirtyRanges(w)) |r| {
        var l = r[0];
        while (l <= r[1] and l < n) : (l += 1) {
            if (tl.headOf(w, l) != l) continue;
            const para = layoutLine(w, l, a) catch break;
            for (para.lines) |dl| if (dl.h > 0) textdebug.heightCalc(w, tl.posAt(l, para.starts, dl.c0));
        }
    }
    var from: ?Pos = null;
    const any_elide = d.buf.tags.anyElide();
    while (line < n) : (line += 1) {
        const ly = lineY(w, line) - yoff;
        if (ly >= content_h) break;
        const para = layoutLine(w, line, a) catch break;
        for (para.lines) |dl| {
            const y = ly + dl.y;
            var at = tl.posAt(line, para.starts, dl.c0);
            // An elided display line joins the next display line.
            if (dl.h <= 0) {
                if (from == null) from = at;
                continue;
            }
            if (y + dl.h <= 0) continue;
            if (y >= content_h) break;
            // Tk names a display line by its first character that shows.
            const start = at;
            var c = dl.c0;
            while (c < dl.c1 and any_elide and d.buf.tags.elided(at)) : (c += 1) at = tl.posAt(line, para.starts, c + 1);
            recs.append(a, .{ .pos = at, .from = from orelse start, .y = @intCast(y), .h = dl.h }) catch break;
            from = null;
        }
    }
    textdebug.painted(w, recs.items, content_h, @intFromFloat(@round(d.vx.pos)));
    // The layout above can change the sizes of the views.
    sync(w);
    report(w);
}

pub fn see(w: *Widget, p0: Pos) void {
    textdebug.scrolled(w);
    w.app.ensureStyle(w);
    const d = text.data(w);
    var p = p0;
    if (p.line >= d.buf.lineCount()) p = d.buf.last();
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const pl = place(w, p, arena.allocator()) orelse return;
    sync(w);
    const c = text.content(w);
    const top = pl.line_y + pl.dl.y;
    const bot = top + pl.dl.h;
    const pos: i64 = @intFromFloat(@round(d.vy.pos));
    const ch: i64 = c.h;
    // A line near the window gets the least scroll, and a far line goes
    // to the middle of the window with its padding, as the tests of Tk
    // show. Near is a third of the window, or three lines in a short
    // window.
    const near = @max(@divTrunc(ch, 3), 3 * @as(i64, pl.dl.h));
    const pad: i64 = text.int(w, "-pady");
    const middle = top - @divTrunc(ch + 2 * pad - pl.dl.h, 2);
    var to: ?i64 = null;
    if (top < pos) {
        to = if (pos - top > near) middle else top;
    } else if (bot > pos + ch) {
        to = if (bot - (pos + ch) > near) middle else bot - ch;
    }
    // A move of more than one view jumps, as in Tk: a glide over far
    // lines lays out each line on the way, and the text showed a wrong
    // place for about 1 s before the target (#1492). A near move glides.
    if (to) |t| {
        const at = d.vy.clampPos(@floatFromInt(t));
        if (@abs(at - d.vy.pos) > @as(f64, @floatFromInt(ch))) d.vy.jump(at) else d.vy.moveTo(w, at, scroll.step_us);
        // The width of the view counts the lines that now show.
        sync(w);
    }
    // Across, a character more than half the window away goes to the
    // middle, and a nearer one gets the least scroll, as the tests of Tk
    // show (textDisp-13.7).
    const xpos: i64 = @intFromFloat(@round(d.vx.pos));
    const cw: i64 = @max(tl.xOf(w, pl.dl, pl.ch + 1, arena.allocator()) - pl.x, 2);
    const half = @divTrunc(@as(i64, c.w), 2);
    var xto: ?i64 = null;
    if (pl.x < xpos) {
        xto = if (xpos - pl.x > half) pl.x - half else pl.x;
    } else if (pl.x + cw > xpos + c.w) {
        xto = if (pl.x + cw - (xpos + c.w) > half) pl.x - half else pl.x + cw - c.w;
    }
    if (xto) |t| {
        const at = d.vx.clampPos(@floatFromInt(t));
        if (@abs(at - d.vx.pos) > @as(f64, @floatFromInt(c.w))) d.vx.jump(at) else d.vx.moveTo(w, at, scroll.step_us);
    }
    text.repaintView(w);
}

fn intsValue(a: std.mem.Allocator, xs: []const i64) !Value {
    const vals = try a.alloc(Value, xs.len);
    for (xs, vals) |x, *v| v.* = .{ .int = x };
    return try ztcl.value.wrapList(a, vals);
}

/// `bbox index` (`line` false) and `dlineinfo index` (`line` true).
pub fn cmdBox(w: *Widget, it: *ztcl.Interp, p: Pos, line: bool) ztcl.Error!Value {
    w.app.ensureStyle(w);
    const d = text.data(w);
    if (p.line >= d.buf.lineCount()) return Value.empty;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const pl = place(w, p, a) orelse return Value.empty;
    sync(w);
    const c = text.content(w);
    const yoff: i64 = @intFromFloat(@round(d.vy.pos));
    const xoff: i64 = @intFromFloat(@round(d.vx.pos));
    const top = c.y + pl.line_y + pl.dl.y - yoff;
    if (top + pl.dl.h <= c.y or top >= c.y + c.h) return Value.empty;
    // A line that the bottom of the window cuts off gives the part that
    // shows, as in Tk.
    const bottom: i64 = c.y + c.h;
    if (line) {
        // A wrapped display line ends at the right edge: the space at its
        // wrap that goes past the edge does not count, as in Tk.
        const wv = options.get(w, "-wrap").value;
        const wraps = !(wv == .word and wv.word == 1);
        // The edge cuts only the spaces: a character wider than the window
        // keeps its width (a text before its map is 1 pixel wide).
        const lw: i64 = if (wraps) @max(@min(pl.dl.w, c.x + c.w - (c.x + pl.dl.x - xoff)), shownEnd(w, pl.dl, a) - pl.dl.x) else pl.dl.w;
        return try intsValue(it.alloc(), &.{ c.x + pl.dl.x - xoff, top, @max(lw, 0), @min(pl.dl.h, bottom - top), pl.dl.ascent });
    }
    // An elided character before the first character that shows on its
    // display line has no indent and no width, as in Tk (textDisp-32.2).
    if (d.buf.tags.elided(p) and tl.xOf(w, pl.dl, pl.ch, a) == tl.xOf(w, pl.dl, pl.dl.c0, a)) {
        return try intsValue(it.alloc(), &.{ c.x - xoff, top, 0, @min(pl.dl.h, bottom - top) });
    }
    // An embed gives the box of its window or image.
    // As a character, an embed at the end of a wrapped display line
    // reaches the right edge, and the edges of the window cut it off.
    if (textembed.at(w, p)) |e| for (pl.dl.pieces) |pc| if (pc.emb == e) {
        const r = textembed.box(w, e, pl.dl, pc);
        const ex = c.x + r.x - xoff;
        const ey = top + r.y;
        const right: i64 = c.x + c.w;
        const ends = pc.c1 >= pl.dl.c1 and pl.dl.c1 < pl.dl.n;
        var ew: i64 = if (ends) @max(right - ex, r.w) else r.w;
        ew = @max(@min(ew, right - ex), 0);
        const eh = @max(@min(@as(i64, r.h), bottom - ey), 0);
        return try intsValue(it.alloc(), &.{ ex, ey, ew, eh });
    };
    // The last character of a display line reaches the right edge of the
    // window, and one past that edge gets the edge and no width, as in Tk.
    const right: i64 = c.x + c.w;
    const n = pl.dl.n;
    const last = pl.ch >= n or (pl.ch + 1 >= pl.dl.c1 and pl.dl.c1 < n);
    var x: i64 = c.x + pl.x - xoff;
    var cw: i64 = if (last) @max(right - x, 0) else @max(tl.xOf(w, pl.dl, pl.ch + 1, a) - pl.x, 0);
    // The box on the screen, which in a right-to-left run is not between
    // the cursor places of the character and the next one (ztk#1036).
    if (!last) if (tl.boxOf(w, pl.dl, pl.ch, a)) |bx| {
        x = c.x + bx.x - xoff;
        cw = @max(bx.w, 0);
    };
    if (x >= right) {
        if (!last) return Value.empty;
        x = right;
        cw = 0;
    }
    if (x + cw <= c.x and !(cw == 0 and x == right)) return Value.empty;
    // The right edge of the window cuts a character off, as in Tk.
    cw = @min(cw, right - x);
    // A character has the height of its font, from the baseline of the
    // display line, as in Tk.
    var y = top;
    var h: i64 = pl.dl.h;
    for (pl.dl.pieces) |pc| if (pc.c0 <= pl.ch and pl.ch < pc.c1 and pc.emb == null) {
        const m = paint.fontMetrics(w.app, pc.attrs.font);
        y = top + pl.dl.ascent - pc.attrs.offset - pc.ascent;
        h = m.line_height;
        break;
    };
    if (y >= bottom) return Value.empty;
    return try intsValue(it.alloc(), &.{ x, y, cw, @min(h, bottom - y) });
}

// ---- Paint ----

fn optColor(w: *const Widget, comptime name: []const u8) ?geom.Color {
    const s = options.get(w, name);
    return if (s.set and s.value == .color) s.value.color else null;
}

/// The pixels of text that the paint adds above and below the view: one
/// window while a scrollbar thumb drags the view up or down, else none.
pub fn overscan(w: *const Widget, h: i32) i32 {
    const l = w.app.scroll_link orelse return 0;
    if (l.target != w or l.axis != 1) return 0;
    return h;
}

/// The pixels past the top (as a number of 0 or less) and past the
/// bottom of the view that the paint covers: the overscan of a thumb
/// drag, and during a smooth scroll on y the lines of its start and its
/// end, the same at each phase of the move.
fn yspan(w: *Widget, h: i32) [2]i32 {
    const over = overscan(w, h);
    const d = text.data(w);
    if (!d.vy.moving) return .{ -over, over };
    const shown = d.vy.shown(w);
    const lo = @min(d.vy.from, d.vy.pos);
    const hi = @max(d.vy.from, d.vy.pos);
    return .{ @min(-over, num.pxRound(@floor(lo) - shown) - 1), @max(over, num.pxRound(@ceil(hi) - shown) + 1) };
}

pub fn paintText(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const d = text.data(w);
    const c = text.content(w);
    // A change of an image gives its lines new heights, also out of the
    // window, as the windows get in the arrange pass.
    if (d.view.images != app.images.generation) {
        d.view.images = app.images.generation;
        var ia = std.heap.ArenaAllocator.init(app.gpa);
        defer ia.deinit();
        for (d.embeds.items) |e| if (e.kind == .image) {
            _ = layoutLine(w, e.pos.line, ia.allocator()) catch break;
        };
    }
    sync(w);
    if (c.w <= 0 or c.h <= 0) {
        report(w);
        return;
    }
    if (d.vx.moving) {
        // The columns in the window differ at the start and at the end of
        // a smooth scroll on x, so the UI thread paints each frame of it.
        if (app.part_move != .blocked) app.part_move = .mixed;
    }

    const first_quad = b.scene.quads.items.len;
    // While a thumb drags the view, the paint adds one window of lines
    // above and below the view, kept outside the clip, so the render
    // thread can move the text that far before the next paint
    // (ztk#2321).
    // A smooth scroll on y paints the lines of the start and of the end
    // of the move, also at each phase, so the paint now and the paint at
    // the end have the same quads and the render thread moves them.
    const ys = yspan(w, c.h);
    const cull = b.cull;
    if (ys[0] < 0 or ys[1] > 0) b.cull = false;
    defer b.cull = cull;
    b.pushClip(c);
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const yoff = d.vy.shown(w);
    const over_top: i32 = num.pxRound(yoff - (@max(yoff + @as(f64, @floatFromInt(ys[0])), 0)));
    const over_bot: i32 = ys[1];
    const xoff: i32 = num.pxRound(d.vx.shown(w));
    const ins = d.buf.getMark("insert").?.pos;
    const show_caret = w.state.focus and !text.disabled(w) and d.caret_on;
    const spell_on = d.spell != null and spell.active(w);
    const spell_color = if (spell_on) app.styles.compute(w, "spelling-error", st, app.env).color else st.color;
    var line = lineAt(w, @intFromFloat(@max(@floor(yoff) - @as(f64, @floatFromInt(over_top)), 0)));
    var y: i32 = c.y + num.pxRound(@as(f64, @floatFromInt(lineY(w, line))) - yoff);
    while (line < d.buf.lineCount() and y < c.y + c.h + over_bot) : (line += 1) {
        const para = try layoutLine(w, line, a);
        // The caret and the text of an input method are in the paragraph
        // of the insert mark.
        const in_para = para.lines.len > 0 and ins.line >= line and ins.line - line < para.starts.len;
        const ins_ch = if (in_para) tl.charOf(line, para.starts, ins) else 0;
        // The text of an input method shows at the caret, and the text
        // after the caret on its line moves right by its width, as in the
        // entry (ztk#1884).
        const ti = &app.text_input;
        const pre = in_para and ti.preedit_widget == w and ti.preedit.items.len > 0;
        const pre_line = if (pre) tl.lineOf(para, ins_ch) else 0;
        const pre_w: i32 = if (pre) paint.textSize(app, ti.preedit.items, w.style.font).w else 0;
        for (para.lines, 0..) |dl, dli| {
            const s = dl.s;
            const top = y + dl.y;
            if (top + dl.h <= c.y - over_top) continue;
            if (top >= c.y + c.h + over_bot) break;
            const base_y = top + dl.ascent;
            const pre_x: i32 = if (pre and dli == pre_line) c.x + tl.xOf(w, dl, ins_ch, a) - xoff else 0;
            for (dl.pieces) |pc| {
                if (pc.attrs.elide or pc.c0 == pc.c1) continue;
                const after = pre and dli == pre_line and pc.c1 > ins_ch;
                const split = after and pc.c0 < ins_ch;
                // A piece across the caret draws twice: its part before
                // the caret in place, and its part after it moved.
                for (0..@as(usize, if (split) 2 else 1)) |pass| {
                    const moved = after and (pass == 1 or !split);
                    const x = c.x + pc.x - xoff + (if (moved) pre_w else 0);
                    if (split) b.pushClip(if (pass == 0)
                        .{ .x = c.x, .y = top, .w = @max(pre_x - c.x, 0), .h = dl.h }
                    else
                        .{ .x = pre_x + pre_w, .y = top, .w = @max(c.x + c.w - pre_x - pre_w, 0), .h = dl.h });
                    defer if (split) b.popClip();
                    if (x > c.x + c.w) break;
                    if (x + pc.w < c.x) continue;
                    if (pc.attrs.bg) |bg| try b.box(.{ .x = x, .y = top, .w = pc.w, .h = dl.h }, .{ .fill = bg });
                    if (pc.tab) continue;
                    if (pc.emb) |e| {
                        if (e.kind == .image) if (app.images.find(e.image)) |ph| {
                            const r = textembed.box(w, e, dl, pc);
                            try label.drawImage(b, w.app.atlas, ph, c.x + r.x - xoff, top + r.y, 1, st.color);
                        };
                        continue;
                    }
                    const fg = pc.attrs.fg orelse st.color;
                    const by = base_y - pc.attrs.offset;
                    try paint.textAtFrac(app, b, x, pc.fx, by, s[pc.b0..pc.b1], pc.attrs.font, fg);
                    if (!pc.attrs.underline and !pc.attrs.overstrike) continue;
                    const m = paint.fontMetrics(app, pc.attrs.font);
                    if (pc.attrs.underline) try b.box(.{ .x = x, .y = by + m.underline.y, .w = pc.w, .h = m.underline.h }, .{ .fill = pc.attrs.underline_fg orelse fg });
                    if (pc.attrs.overstrike) try b.box(.{ .x = x, .y = by + m.strikeout.y, .w = pc.w, .h = m.strikeout.h }, .{ .fill = pc.attrs.overstrike_fg orelse fg });
                }
            }
            if (spell_on) if (d.spell.?.ranges(spell.language(w), s)) |list| {
                try paintSpelling(w, b, list, s, dl, c.x - xoff, base_y, spell_color);
            };
        }
        // An `-insertwidth` of 0 or less draws no caret, as in Tk.
        if (show_caret and in_para and text.int(w, "-insertwidth") > 0) {
            const dl = para.lines[tl.lineOf(para, ins_ch)];
            const cx = c.x + tl.xOf(w, dl, ins_ch, a) - xoff;
            const color = optColor(w, "-insertbackground") orelse st.caret_color;
            try b.box(.{ .x = cx, .y = y + dl.y, .w = text.int(w, "-insertwidth"), .h = dl.h }, .{ .fill = color });
        }
        // The text of an input method shows at the caret, underlined.
        if (pre) {
            const dl = para.lines[pre_line];
            const cx = c.x + tl.xOf(w, dl, ins_ch, a) - xoff;
            const pw = pre_w;
            try b.box(.{ .x = cx, .y = y + dl.y, .w = pw, .h = dl.h }, .{ .fill = st.background });
            try paint.textAt(app, b, cx, y + dl.y + dl.ascent, ti.preedit.items, w.style.font, st.color);
            try b.box(.{ .x = cx, .y = y + dl.y + dl.ascent + 2, .w = pw, .h = 1 }, .{ .fill = st.color });
        }
        y += para.h;
        _ = arena.reset(.retain_capacity);
    }
    b.popClip();
    // The layout of the lines in the window can change their heights.
    sync(w);
    // The embedded windows go to the boxes of this layout and of the
    // shown view: the heights of the lines above them can change in it.
    if (textembed.windowCount(w) > 0) textembed.arrangeAt(w, true);
    report(w);
    try scroll.paintDrag(w, b, &d.vx, first_quad, 0);
    try scroll.paintDrag(w, b, &d.vy, first_quad, 1);
}

/// The wavy underline of each misspelled word in the display line `dl`
/// of the line text `s`: the part of each word in each piece of text.
fn paintSpelling(w: *Widget, b: *scene.Builder, list: []const spell.Range, s: []const u8, dl: tl.DLine, x0: i32, base_y: i32, color: geom.Color) !void {
    const app = w.app;
    for (dl.pieces) |pc| {
        if (pc.attrs.elide or pc.tab or pc.emb != null or pc.c0 == pc.c1) continue;
        const x = x0 + pc.x;
        const by = base_y - pc.attrs.offset;
        for (list) |r| {
            const r0: usize = r.start;
            const r1: usize = r0 + r.len;
            const p0 = @max(r0, pc.b0);
            const p1 = @min(r1, pc.b1);
            if (p0 >= p1 or p1 > s.len) continue;
            const xa = x + paint.textSize(app, s[pc.b0..p0], pc.attrs.font).w;
            const xb = x + paint.textSize(app, s[pc.b0..p1], pc.attrs.font).w;
            try spell.underline(b, app.gpa, xa, xb, by + 2, color);
        }
    }
}

// ---- Moves by display lines ----

/// The start (`end` false) or the end of the display line of a position.
pub fn displayEdge(w: *Widget, p: Pos, end: bool) Pos {
    const d = text.data(w);
    if (p.line >= d.buf.lineCount()) return p;
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const at = paraAt(w, p, arena.allocator()) catch return p;
    const para = at.para;
    const k = tl.lineOf(para, at.ch);
    const dl = para.lines[k];
    if (!end) return tl.posAt(para.head, para.starts, dl.c0);
    // The end of a wrapped display line is before its last character,
    // so the caret stays on that display line.
    const last = k + 1 < para.lines.len;
    return tl.posAt(para.head, para.starts, if (last and dl.c1 > dl.c0) dl.c1 - 1 else dl.c1);
}

/// The position `n` display lines above (n < 0) or below a position, at
/// the x offset `goal`.
pub fn moveLines(w: *Widget, p: Pos, n: i32, goal: i32) Pos {
    const d = text.data(w);
    if (d.buf.lineCount() <= d.buf.first) return d.buf.start();
    var arena = std.heap.ArenaAllocator.init(w.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const p_line = @min(p.line, d.buf.lineCount() - 1);
    var line = tl.headOf(w, p_line);
    var para = layoutLine(w, line, a) catch return p;
    const p_at: Pos = if (p.line >= d.buf.lineCount()) .{ .line = p_line, .ch = d.buf.lineChars(p_line) } else p;
    var k: i64 = @intCast(tl.lineOf(para, tl.charOf(line, para.starts, p_at)));
    var left = n;
    while (left != 0) {
        if (left < 0) {
            if (k > 0) {
                k -= 1;
            } else if (line > d.buf.first) {
                line = tl.headOf(w, line - 1);
                para = layoutLine(w, line, a) catch return p;
                k = @as(i64, @intCast(para.lines.len)) - 1;
            } else break;
            left += 1;
        } else {
            if (k + 1 < para.lines.len) {
                k += 1;
            } else if (line + para.starts.len < d.buf.lineCount()) {
                line += @intCast(para.starts.len);
                para = layoutLine(w, line, a) catch return p;
                k = 0;
            } else {
                // Past the last display line, as in Tk: `end` at the left
                // edge, else the last newline. Each x of an empty display
                // line is at its first character: only x 0 is the edge.
                const dl = para.lines[para.lines.len - 1];
                const edge = if (dl.c1 > dl.c0) tl.charAtX(w, dl, goal, a) == dl.c0 else goal <= 0;
                return if (edge) d.buf.end() else d.buf.last();
            }
            left -= 1;
        }
    }
    const dl = para.lines[@intCast(k)];
    var ch = tl.charAtX(w, dl, goal, a);
    // The end of a wrapped display line is before its last character.
    if (@as(usize, @intCast(k)) + 1 < para.lines.len and ch >= dl.c1 and dl.c1 > dl.c0) ch = dl.c1 - 1;
    return tl.posAt(line, para.starts, ch);
}
