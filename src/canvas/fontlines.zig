//! The underline and the overstrike of the font of a text item, as in
//! `-font {Helvetica 24 overstrike}`. They have the color of the text, and
//! the places and the thickness of a label (`paint.fontLines`).
//!
//! `textLayout` and `spans.layout` keep the lines of a font in the text
//! cache. `TextCache.ruled` is false when no font has one, and then the
//! painters and the exports do no more work.
//!
//! As in wish, a line goes from the start of the text to its end, with the
//! spaces, and a tab has none: `Segments` gives the parts between the tabs.
//! The bounding box of the item does not grow.
//!
//! On a path (`along.zig`) the line of a piece is one polygon: `bands`
//! goes along the top corners of its units and back along the bottom
//! corners. The boxes of two units have a space between them on the outer
//! side of a curve, and the polygon fills it. The rule is nonzero, because
//! the polygon crosses itself on the inner side. A band ends at a unit
//! that is off the screen, at a tab, where the path has a jump,
//! and at each upright glyph.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const paint = @import("../paint.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const along = @import("along.zig");
const canvas = @import("canvas.zig");
const extent = @import("extent.zig");
const painter = @import("painter.zig");
const xform = @import("xform.zig");
const Widget = @import("../widget.zig").Widget;
const ItemT = canvas.ItemT;
const TextCache = canvas.TextCache;

/// The underline and the overstrike of a font.
pub const Lines = [2]?paint.FontLine;

/// The lines of the font text `font`. An empty text is the default font.
pub fn of(w: *Widget, font: []const u8, m: font_mod.Metrics) Lines {
    return paint.fontLines(m, @import("../fontcmd.zig").linesOf(w.app, if (font.len == 0) "TkDefaultFont" else font));
}

pub fn any(l: Lines) bool {
    return l[0] != null or l[1] != null;
}

/// The parts of a run between its tabs, as its left and right x in the
/// units of the glyphs. `text` is the text of the clusters.
pub const Segments = struct {
    run: *const shape.Run,
    text: []const u8,
    /// Where the run starts.
    left: f32,
    tabs: bool,
    k: usize = 0,

    pub fn init(run: *const shape.Run, text: []const u8, left: f32) Segments {
        return .{ .run = run, .text = text, .left = left, .tabs = std.mem.indexOfScalar(u8, text, '\t') != null };
    }

    fn isTab(s: *const Segments, k: usize) bool {
        const c = s.run.glyphs[k].cluster;
        return s.tabs and c < s.text.len and s.text[c] == '\t';
    }

    pub fn next(s: *Segments) ?[2]f32 {
        const gs = s.run.glyphs;
        while (s.k < gs.len) {
            if (s.isTab(s.k)) {
                s.k += 1;
                continue;
            }
            const x0 = if (s.k == 0) s.left else gs[s.k].x;
            if (s.tabs) {
                while (s.k < gs.len and !s.isTab(s.k)) s.k += 1;
            } else s.k = gs.len;
            const x1 = if (s.k < gs.len) gs[s.k].x else s.run.end_x;
            if (x1 > x0) return .{ x0, x1 };
        }
        return null;
    }
};

/// The run of the piece `k` of a line, with its lines and its color. A
/// text with no spans has one piece.
const Piece = struct {
    lines: Lines,
    color: geom.Color,
    segments: Segments,
    /// How far its base line is up from the one of the line.
    up: f64,
};

fn count(tc: *const TextCache, li: usize) usize {
    return @max(tc.runs[li].parts.len, 1);
}

/// Null for a piece with no line or no color.
fn piece(w: *Widget, item: *const ItemT, col: painter.Colors, tc: *const TextCache, li: usize, k: usize) ?Piece {
    const run = &tc.runs[li];
    if (run.parts.len == 0) return .{
        .lines = tc.font_lines,
        .color = col.fill orelse return null,
        .segments = .init(run, tc.lines[li], 0),
        .up = 0,
    };
    const part = &run.parts[k];
    const look = tc.looks[part.look];
    if (!any(look.font_lines)) return null;
    return .{
        .lines = look.font_lines,
        .color = painter.spanColor(w, item, col, look) orelse return null,
        .segments = .init(&part.run, tc.lines[li][part.start..][0..part.len], part.x),
        .up = part.up,
    };
}

/// Paints the lines of a level line of text. Its glyphs start at the
/// device point `at`, and its base line is `down` canvas units below. The
/// edges are on whole device pixels, as the base line of the glyphs is.
pub fn level(p: *painter.Painter, item: *const ItemT, col: painter.Colors, tc: *const TextCache, li: usize, at: [2]f64, down: f64) !void {
    const s = p.xf.s;
    for (0..count(tc, li)) |k| {
        var pc = piece(p.w, item, col, tc, li, k) orelse continue;
        const base = at[1] + @round((down - pc.up) * s);
        while (pc.segments.next()) |x| for (pc.lines) |l| if (l) |ln| {
            const x0 = @round(at[0] + x[0]);
            const y = base + @round(@as(f64, @floatFromInt(ln.y)) * s);
            const wd = @round(at[0] + x[1]) - x0;
            const ht = @max(1, @round(@as(f64, @floatFromInt(ln.h)) * s));
            if (wd > 0) try p.bar(.{ @floatCast(x0), @floatCast(y), @floatCast(wd), @floatCast(ht) }, pc.color, col.fill_mask);
        };
    }
}

/// Paints the lines of a line of text under the turn `t`. The line starts
/// at `x`, and its base line is at `base`, in canvas units.
pub fn turned(p: *painter.Painter, t: painter.Turn, item: *const ItemT, col: painter.Colors, tc: *const TextCache, li: usize, x: f64, base: f64) !void {
    const s = p.xf.s;
    for (0..count(tc, li)) |k| {
        var pc = piece(p.w, item, col, tc, li, k) orelse continue;
        while (pc.segments.next()) |e| for (pc.lines) |l| if (l) |ln| {
            const y = base - pc.up + @as(f64, @floatFromInt(ln.y));
            try p.turnedBox(t, x + e[0] / s, y, (e[1] - e[0]) / s, @max(@as(f64, @floatFromInt(ln.h)), 1 / s), pc.color, col.fill_mask);
        };
    }
}

/// A line of an export, in canvas units.
pub const Box = struct {
    rect: [4]f64,
    color: geom.Color,
    /// The index of its piece in the list of `spans.pieces`.
    piece: usize,
};

/// The lines of a text that is on no path, before its `-angle`, in the
/// arena of the interpreter.
pub fn boxes(w: *Widget, item: *ItemT, col: painter.Colors) ![]const Box {
    const tc = try extent.textLayout(w, item, 1);
    if (!tc.ruled) return &.{};
    _ = extent.itemBox(w, item);
    const e = item.ex().extent;
    const a = w.app.it.alloc();
    var out: std.ArrayList(Box) = .empty;
    var n: usize = 0;
    for (tc.runs, 0..) |run, li| {
        const x = e[0] + @import("textedit.zig").lineShift(item, tc, li);
        const base = e[1] + tc.top(li) + tc.rise(li);
        for (0..count(tc, li)) |k| {
            var pc = piece(w, item, col, tc, li, k) orelse continue;
            while (pc.segments.next()) |s| for (pc.lines) |l| if (l) |ln| try out.append(a, .{
                .rect = .{ x + s[0], base - pc.up + @as(f64, @floatFromInt(ln.y)), s[1] - s[0], @floatFromInt(ln.h) },
                .color = pc.color,
                .piece = n + k,
            });
        }
        n += run.parts.len;
    }
    return out.items;
}

/// Gives the bands of a text on a path to `sink`, in the space of the item.
/// `sink.shows(u, box)` tells if a box of a unit shows, and
/// `sink.band(first, pts)` gets the first unit and the polygon.
pub fn bands(gpa: std.mem.Allocator, wk0: along.Walk, sink: anytype) !void {
    const tc = wk0.tc;
    if (!tc.ruled) return;
    var top: std.ArrayList([2]f64) = .empty;
    defer top.deinit(gpa);
    var low: std.ArrayList([2]f64) = .empty;
    defer low.deinit(gpa);
    // Upright glyphs have a box each, as steps.
    const turns = wk0.item.style.attr.along_align == .tangent;
    for (0..2) |which| {
        var wk = wk0;
        var first: along.Unit = undefined;
        var last: along.Unit = undefined;
        while (true) {
            const next = wk.next();
            const ln: ?paint.FontLine = if (next) |u| blk: {
                const text = tc.lines[u.line];
                if (u.half <= 0 or (u.cluster < text.len and text[u.cluster] == '\t')) break :blk null;
                break :blk (if (u.part) |q| tc.looks[q.look].font_lines else tc.font_lines)[which];
            } else null;
            var box: [4]f64 = undefined;
            var ok = false;
            if (ln) |l| {
                const u = next.?;
                const y = u.base() + @as(f64, @floatFromInt(l.y));
                box = .{ -u.half, y, u.half, y + @as(f64, @floatFromInt(l.h)) };
                ok = sink.shows(u, box);
            }
            if (top.items.len > 0 and !(ok and next.?.line == last.line and next.?.part == last.part and turns and joins(last, next.?))) {
                std.mem.reverse([2]f64, low.items);
                try top.appendSlice(gpa, low.items);
                try sink.band(first, top.items);
                top.clearRetainingCapacity();
                low.clearRetainingCapacity();
            }
            const u = next orelse break;
            if (!ok) continue;
            if (top.items.len == 0) first = u;
            last = u;
            for ([_]f64{ box[0], box[2] }) |x| {
                try top.append(gpa, xform.apply(u.m, x, box[1]));
                try low.append(gpa, xform.apply(u.m, x, box[3]));
            }
        }
    }
}

/// Two turned units on a path with no jump between them: at a corner the edges
/// are at most the two halves apart.
fn joins(a: along.Unit, b: along.Unit) bool {
    const p = xform.apply(a.m, a.half, a.base());
    const q = xform.apply(b.m, -b.half, b.base());
    // A base line far from the path moves the edges more at a corner.
    const off = @abs(a.base());
    return std.math.hypot(p[0] - q[0], p[1] - q[1]) <= a.half + b.half + 2 * off + 1e-6;
}
