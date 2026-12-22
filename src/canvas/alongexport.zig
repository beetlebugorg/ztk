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
const Widget = widget.Widget;
const ItemT = canvas.ItemT;

/// The shown clusters of a text, each with its text.
pub const Units = struct {
    wk: along.Walk,
    base: xform.Mat,
    bytes: along.Bytes = .{},

    /// Null for a text with no base line.
    pub fn init(w: *Widget, item: *ItemT) !?Units {
        const wk = (try along.Walk.init(w, item, 1)) orelse return null;
        return .{ .wk = wk, .base = item.style.attr.transform orelse xform.identity };
    }

    pub fn deinit(us: *Units, gpa: std.mem.Allocator) void {
        us.bytes.deinit(gpa);
    }

    /// The next cluster: the matrix of its space to the canvas, where the
    /// middle of the cluster is x = 0 and its base line is `y`.
    pub fn next(us: *Units, gpa: std.mem.Allocator) !?struct { m: xform.Mat, own: xform.Mat, half: f64, y: f64, str: []const u8 } {
        while (us.wk.next()) |u| {
            const str = (try us.bytes.of(gpa, &us.wk, u)) orelse continue;
            return .{ .m = xform.mul(us.base, u.m), .own = u.m, .half = u.half, .y = u.y, .str = str };
        }
        return null;
    }
};

/// Puts the text into `pic`, inside the push of its `-transform`.
pub fn text(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, color: geom.Color, form: exports.Form) !void {
    const a = &item.style.attr;
    const style: draw.TextStyle = .{ .font = a.font, .color = exports.rgba(color) };
    if (form == .svg and a.along_align == .tangent and try textPaths(w, gpa, pic, item, style)) return;
    var us = (try Units.init(w, item)) orelse return;
    defer us.deinit(gpa);
    while (try us.next(gpa)) |u| {
        const m = u.own;
        try pic.push(gpa, .{ .transform = .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] } });
        try pic.text(gpa, -u.half, u.y, u.str, style);
        try pic.pop(gpa);
    }
}

/// One text path for each line. False, with no change of the picture, for a
/// line longer than a closed path.
fn textPaths(w: *Widget, gpa: std.mem.Allocator, pic: *draw.Picture, item: *ItemT, style: draw.TextStyle) !bool {
    const a = &item.style.attr;
    const wk = (try along.Walk.init(w, item, 1)) orelse return true;
    const total = wk.track.total;
    if (wk.track.closed and wk.width > total) return false;
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const al = arena.allocator();
    const one = (try along.mapped(gpa, al, item.ex().along.?.group.base orelse return true)) orelse return true;
    const segs = if (wk.track.closed) try std.mem.concat(al, pathdata.Seg, &.{ one, try again(al, one) }) else one;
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
            .dy = wk.line_h * @as(f64, @floatFromInt(li)) - a.along_normal,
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
