//! The export of a text along a path (`along.zig`, ztk#1260) for the
//! writers of `export.zig`, `postscript.zig`, and `tkps.zig`.
//!
//! PDF and PostScript have no text on a path. `Units` gives each cluster
//! of glyphs with its text and its matrix, and the writer shows it there.
//!
//! SVG has `textPath`. A viewer of SVG has its own font, so the text
//! path keeps the space between the letters right where a place for each
//! letter does not. Each line is one text path with its own offset. Most
//! viewers end a text at the end of a closed path, so the path is there
//! two times, and the offset is where the text has room on both sides.
//! The direction of a line is that of its first strong letter, as in the
//! layout. SVG has left to right as its default, so a line from right to
//! left names its `direction`, which also keeps its runs in their order.
//! Upright glyphs, and a line longer than a closed path, are a text for
//! each cluster.
//!
//! A text with spans (`spans.zig`) has the font and the color of its span
//! in each cluster, and a text path for each piece of a line in SVG, as a
//! level text has a text for each piece. The underline of a span is a box
//! for each cluster. The underline and the overstrike of a font are one
//! polygon for each piece (`fontlines.zig`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const widget = @import("../widget.zig");
const geom = @import("../base/geom.zig");
const draw = @import("../draw/draw.zig");
const pathdata = @import("../draw/pathdata.zig");
const shape = @import("../text/shape.zig");
const xform = @import("xform.zig");
const along = @import("along.zig");
const canvas = @import("canvas.zig");
const exports = @import("export.zig");
const painter = @import("painter.zig");
const spans = @import("spans.zig");
const fontlines = @import("fontlines.zig");
const Widget = widget.Widget;
const ItemT = canvas.ItemT;

/// A shown cluster of a text.
const Shown = struct {
    /// The space of the cluster to the canvas, and to the item. The middle
    /// of the cluster is x = 0, and its base line is `y`.
    m: xform.Mat,
    own: xform.Mat,
    half: f64,
    y: f64,
    /// Empty for white space with an underline.
    str: []const u8,
    color: geom.Color,
    underline: bool,
    /// The piece of a text with spans. Each cluster of it has the same
    /// pointer.
    piece: ?*const spans.Piece,
};

/// The shown clusters of a text, each with its text.
pub const Units = struct {
    w: *Widget,
    item: *ItemT,
    col: painter.Colors,
    wk: along.Walk,
    base: xform.Mat,
    bytes: along.Bytes = .{},
    /// The pieces of all lines, and the first one of the line `line`.
    pieces: []const spans.Piece = &.{},
    first: usize = 0,
    line: usize = 0,

    /// Null for a text with no base line.
    pub fn init(w: *Widget, item: *ItemT, col: painter.Colors) !?Units {
        const list: []const spans.Piece = if (item.style.attr.spans.len > 0) try spans.pieces(w, item) else &.{};
        const wk = (try along.Walk.init(w, item, 1)) orelse return null;
        return .{ .w = w, .item = item, .col = col, .wk = wk, .base = item.style.attr.transform orelse xform.identity, .pieces = list };
    }

    pub fn deinit(us: *Units, gpa: std.mem.Allocator) void {
        us.bytes.deinit(gpa);
    }

    /// The next cluster that shows a glyph or an underline.
    pub fn next(us: *Units, gpa: std.mem.Allocator) !?Shown {
        while (us.wk.next()) |u| {
            while (us.line < u.line) : (us.line += 1) us.first += us.wk.tc.runs[us.line].parts.len;
            const piece: ?*const spans.Piece = if (u.part != null) &us.pieces[us.first + u.piece] else null;
            const color = (if (piece) |s| painter.spanColor(us.w, us.item, us.col, s.look) else us.col.fill) orelse continue;
            const underline = if (piece) |s| s.look.underline else false;
            const str = (try us.bytes.of(gpa, &us.wk, u)) orelse if (underline) "" else continue;
            return .{
                .m = xform.mul(us.base, u.m),
                .own = u.m,
                .half = u.half,
                .y = u.base(),
                .str = str,
                .color = color,
                .underline = underline,
                .piece = piece,
            };
        }
        return null;
    }
};

/// A line of a font under or through a piece: a polygon with the nonzero
/// rule in the space of the item.
pub const Band = struct {
    pts: []const [2]f64,
    color: geom.Color,
    /// The index of its piece in the list of `spans.pieces`.
    piece: usize,
};

const Bands = struct {
    w: *Widget,
    item: *const ItemT,
    col: painter.Colors,
    tc: *const canvas.TextCache,
    out: *std.ArrayList(Band),

    pub fn shows(_: Bands, _: along.Unit, _: [4]f64) bool {
        return true;
    }

    pub fn band(b: Bands, u: along.Unit, pts: []const [2]f64) !void {
        const color = (if (u.part) |q| painter.spanColor(b.w, b.item, b.col, b.tc.looks[q.look]) else b.col.fill) orelse return;
        var n = u.piece;
        for (b.tc.runs[0..u.line]) |r| n += r.parts.len;
        const a = b.w.app.it.alloc();
        try b.out.append(a, .{ .pts = try a.dupe([2]f64, pts), .color = color, .piece = n });
    }
};

/// The underlines and the overstrikes of the fonts of the text, in the
/// arena of the interpreter.
pub fn fontBands(w: *Widget, item: *ItemT, col: painter.Colors) ![]const Band {
    if (item.style.attr.text.len == 0) return &.{};
    const wk = (try along.Walk.init(w, item, 1)) orelse return &.{};
    var out: std.ArrayList(Band) = .empty;
    try fontlines.bands(w.app.gpa, wk, Bands{ .w = w, .item = item, .col = col, .tc = wk.tc, .out = &out });
    return out.items;
}

/// Puts the text into `pic`, inside the push of its `-transform`.
pub fn text(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, col: painter.Colors, form: exports.Form) !void {
    try glyphs(w, gpa, pic, item, col, form);
    for (try fontBands(w, item, col)) |b| {
        var p: draw.Path = .{};
        defer p.deinit(gpa);
        for (b.pts, 0..) |q, k| if (k == 0) try p.moveTo(gpa, q[0], q[1]) else try p.lineTo(gpa, q[0], q[1]);
        try p.close(gpa);
        try pic.fillRule(gpa, &p, .{ .color = exports.rgba(b.color) }, .nonzero);
    }
}

fn glyphs(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, col: painter.Colors, form: exports.Form) !void {
    const a = &item.style.attr;
    if (a.text.len == 0 or (col.fill == null and a.spans.len == 0)) return;
    const paths = form == .svg and a.along_align == .tangent and try textPaths(w, gpa, pic, item, col);
    // The text paths have the glyphs, and the spans can have underlines.
    if (paths and a.spans.len == 0) return;
    var us = (try Units.init(w, item, col)) orelse return;
    defer us.deinit(gpa);
    while (try us.next(gpa)) |u| {
        if (paths and !u.underline) continue;
        const m = u.own;
        const color = exports.rgba(u.color);
        try pic.push(gpa, .{ .transform = .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] } });
        if (!paths and u.str.len > 0) try pic.text(gpa, -u.half, u.y, u.str, .{ .font = if (u.piece) |s| s.font else a.font, .color = color });
        if (u.underline) try pic.rect(gpa, .{ -u.half, u.y + 1, 2 * u.half, 1 }, .{ .color = color });
        try pic.pop(gpa);
    }
}

/// One text path for each line, or for each piece of a line. False, with no change of the picture, for a
/// line longer than a closed path.
fn textPaths(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, col: painter.Colors) !bool {
    const a = &item.style.attr;
    const list: []const spans.Piece = if (a.spans.len > 0) try spans.pieces(w, item) else &.{};
    const wk = (try along.Walk.init(w, item, 1)) orelse return true;
    const total = wk.track.total;
    if (wk.track.closed and wk.width > total) return false;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const al = arena.allocator();
    const one = (try along.mapped(al, item.ex().along.?.group.base orelse return true)) orelse return true;
    const segs = if (wk.track.closed) try std.mem.concat(al, pathdata.Seg, &.{ one, try again(al, one) }) else one;
    if (list.len > 0) {
        // Each piece starts at its left edge.
        var n: usize = 0;
        for (wk.tc.runs, 0..) |run, li| for (run.parts) |part| {
            const s = &list[n];
            n += 1;
            if (std.mem.trim(u8, s.text, " \t").len == 0) continue;
            const c = painter.spanColor(w, item, col, s.look) orelse continue;
            const at = wk.offset + wk.lineLeft(li) + part.x;
            try pic.textPath(gpa, .{
                .segs = segs,
                .offset = if (wk.track.closed) @mod(at, total) else at,
                .anchor = .start,
                .rtl = shape.rtlParagraph(s.text),
                .dy = wk.lineBase(li) - part.up - a.along_normal,
                .str = s.text,
                .style = .{ .font = s.font, .color = exports.rgba(c) },
            });
        };
        return true;
    }
    const style: draw.TextStyle = .{ .font = a.font, .color = exports.rgba(col.fill orelse return true) };
    // One line has the anchor of the text, and more lines that of -justify.
    const k: f64 = if (wk.tc.lines.len == 1) wk.part else switch (a.justify) {
        .left => 0,
        .center => 0.5,
        .right => 1,
    };
    for (wk.tc.lines, 0..) |line, li| {
        if (std.mem.trim(u8, line, " \t").len == 0) continue;
        var at = wk.offset + wk.lineLeft(li) + wk.lineWidth(li) * k;
        if (wk.track.closed) {
            at = @mod(at, total);
            if (at < k * total) at += total;
        }
        try pic.textPath(gpa, .{
            .segs = segs,
            .offset = at,
            .anchor = if (k == 0) .start else if (k == 1) .end else .middle,
            .rtl = shape.rtlParagraph(line),
            .dy = wk.lineBase(li) - a.along_normal,
            .str = line,
            .style = style,
        });
    }
    return true;
}

/// A closed subpath a second time, from the point of its close.
fn again(a: std.mem.Allocator, segs: []const pathdata.Seg) ![]pathdata.Seg {
    return a.dupe(pathdata.Seg, segs[1..]);
}
