//! The paint of a text along a path (`along.zig`, ztk#1260): the
//! selection, the glyphs, the underline, and the insert cursor, each in
//! the space of its unit. A span has its own font, color, base line, and
//! underline, and the underline of a span is one shape. The underline and
//! the overstrike of a font are in `fontlines.zig`.
//!
//! The matrix of a unit goes from its own space to the device: the space
//! on the path, then the `-transform` of the item, then the view. With no
//! transform it is a turn, and a glyph is one quad of its image turned in
//! the atlas. The turn goes to one of 1,024 steps, an error of 0.18
//! degrees at most, so equal letters on a curve share an image more
//! often. A stipple, a transform, a font of the system, and a color glyph
//! sample the pixels of the level glyph, as a text with `-angle` does.
//!
//! A unit out of the clip, or with a corner that is not a number of a
//! screen, makes no quad and no glyph image.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const path = @import("../path.zig");
const scene = @import("../scene.zig");
const options = @import("../options.zig");
const atlas_mod = @import("../text/atlas.zig");
const shape = @import("../text/shape.zig");
const xform = @import("xform.zig");
const along = @import("along.zig");
const canvas = @import("canvas.zig");
const painter = @import("painter.zig");
const fontlines = @import("fontlines.zig");
const byteOf = @import("create.zig").byteOf;
const Painter = painter.Painter;
const Turn = painter.Turn;
const ItemT = canvas.ItemT;

/// The steps of the atlas in one step of a glyph on a path.
const coarse = atlas_mod.Atlas.turn_steps / 1024;

/// The largest device coordinate of a corner.
const far = 1e7;

/// The corners of a box of a unit in device pixels, or null when the box
/// misses the clip or has a corner past `far`.
fn onScreen(p: *const Painter, m: xform.Mat, r: [4]f64) ?[4]path.Pt {
    var out: [4]path.Pt = undefined;
    var b: [4]f64 = .{ far, far, -far, -far };
    for (along.corners(m, r), &out) |q, *o| {
        if (!(@abs(q[0]) < far and @abs(q[1]) < far)) return null;
        b = .{ @min(b[0], q[0]), @min(b[1], q[1]), @max(b[2], q[0]), @max(b[3], q[1]) };
        o.* = .{ .x = @floatCast(q[0]), .y = @floatCast(q[1]) };
    }
    const c = p.xf.clip;
    if (b[2] < c[0] or b[3] < c[1] or b[0] > c[0] + c[2] or b[1] > c[1] + c[3]) return null;
    return out;
}

pub fn text(p: *Painter, it: *ItemT, col: painter.Colors) !void {
    const w = p.w;
    const app = w.app;
    const s = p.xf.s;
    const attr = &it.style.attr;
    // Each span can have a color of its own.
    if (col.fill == null and attr.spans.len == 0) return;
    if (attr.transform) |t| if (xform.invert(t) == null) return;
    const wk0 = (try along.Walk.init(w, it, @floatCast(s))) orelse return;
    var dev: xform.Mat = .{ s, 0, 0, s, p.xf.ox * s, p.xf.oy * s };
    if (attr.transform) |t| dev = xform.mul(dev, t);
    const d = canvas.dataOf(w);

    if (d.sel_item == it and d.sel_last >= d.sel_first) {
        const a0 = byteOf(attr.text, @intCast(@max(d.sel_first, 0)));
        const a1 = byteOf(attr.text, @intCast(@max(d.sel_last + 1, 0)));
        // The boxes of the units overlap on the inner side of a curve.
        var sh: path.Shape = .{ .rule = .nonzero };
        defer sh.deinit(p.gpa);
        var wk = wk0;
        while (wk.next()) |u| {
            const at = wk.tc.starts[u.line] + u.cluster;
            if (at < a0 or at >= a1) continue;
            if (onScreen(p, xform.mul(dev, u.m), u.box(&wk))) |c| try sh.contour(p.gpa, &c);
        }
        if (sh.ends.items.len > 0) {
            const sb = options.get(w, "-selectbackground");
            const bg = if (sb.set and sb.value == .color) sb.value.color else app.styles.compute(w, "selection", &w.style, app.env).background;
            try p.fillShape(&sh, bg, null);
        }
    }

    const mask = if (col.fill_mask) |m| p.deviceMask(m) else null;
    const rigid = mask == null and attr.transform == null;
    var wk = wk0;
    // The byte of `-underline`, and the unit that has it.
    const ub: ?usize = if (attr.underline >= 0) byteOf(attr.text, @intCast(attr.underline)) else null;
    var under: ?along.Unit = null;
    // The underline of the piece `ruled`.
    var rule: path.Shape = .{ .rule = .nonzero };
    defer rule.deinit(p.gpa);
    var ruled: ?*const shape.Run.Part = null;
    const thick = @max(1, 1 / s);
    while (wk.next()) |u| {
        if (ub) |b| if (b < attr.text.len) {
            const start = wk.tc.starts[u.line];
            const in_line = b >= start + u.cluster and b < start + wk.tc.lines[u.line].len;
            if (in_line and (under == null or under.?.line != u.line or u.cluster > under.?.cluster)) under = u;
        };
        if (ruled) |q| if (u.part != q) {
            try flush(p, it, col, wk0.tc, q, &rule);
            ruled = null;
        };
        const color = ink(p, it, col, wk.tc, u.part) orelse continue;
        const m = xform.mul(dev, u.m);
        if (u.part) |q| if (wk.tc.looks[q.look].underline) {
            const y = u.base() + 1;
            if (onScreen(p, m, .{ -u.half, y, u.half, y + thick })) |c| {
                try rule.contour(p.gpa, &c);
                ruled = q;
            }
        };
        // A glyph can reach out of its advance and its line.
        const r = u.box(&wk);
        const more = wk.tc.height(u.line);
        if (onScreen(p, m, .{ r[0] - more, r[1] - more, r[2] + more, r[3] + more }) == null) continue;
        const run = &wk.tc.runs[u.line];
        for (run.glyphs[u.first..u.end]) |g| try glyph(p, u.font(&wk), g, m, g.x / s - u.mid, u.pen + g.y / s, rigid, color, mask);
    }

    if (ruled) |q| try flush(p, it, col, wk0.tc, q, &rule);
    if (wk0.tc.ruled) try fontlines.bands(p.gpa, wk0, Bands{ .p = p, .it = it, .col = col, .tc = wk0.tc, .dev = dev });

    if (under) |u| if (ink(p, it, col, wk0.tc, u.part)) |color| {
        // One line of the canvas, and of the device at a small zoom.
        const y = u.base() + 1;
        const half = @max(u.half, 0.5);
        if (onScreen(p, xform.mul(dev, u.m), .{ -half, y, half, y + thick })) |c| try box(p, &c, color, col.fill_mask);
    };
    if (d.focus_item == it and w.state.focus) {
        if (wk0.caret(byteOf(attr.text, it.ex().insert))) |k| {
            const half = @as(f64, @floatFromInt(@max(canvas.optInt(w, "-insertwidth"), 1))) / 2;
            const ib = options.get(w, "-insertbackground");
            const icol = if (ib.set and ib.value == .color) ib.value.color else p.fg;
            if (onScreen(p, xform.mul(dev, k.m), .{ k.x - half, k.top, k.x + half, k.end })) |c| try box(p, &c, icol, null);
        }
    }
}

/// Paints the lines of the fonts (`fontlines.bands`).
const Bands = struct {
    p: *Painter,
    it: *const ItemT,
    col: painter.Colors,
    tc: *const canvas.TextCache,
    dev: xform.Mat,

    pub fn shows(b: Bands, u: along.Unit, r: [4]f64) bool {
        return onScreen(b.p, xform.mul(b.dev, u.m), r) != null;
    }

    pub fn band(b: Bands, u: along.Unit, pts: []const [2]f64) !void {
        const p = b.p;
        const color = ink(p, b.it, b.col, b.tc, u.part) orelse return;
        const out = try p.gpa.alloc(path.Pt, pts.len);
        defer p.gpa.free(out);
        for (pts, out) |q, *o| {
            const d = xform.apply(b.dev, q[0], q[1]);
            o.* = .{ .x = @floatCast(d[0]), .y = @floatCast(d[1]) };
        }
        var sh: path.Shape = .{ .rule = .nonzero };
        defer sh.deinit(p.gpa);
        try sh.contour(p.gpa, out);
        try p.fillShape(&sh, color, b.col.fill_mask);
    }
};

/// The color of the glyphs of a piece, or of a text with no spans. Null
/// for a span that draws no glyph.
fn ink(p: *Painter, it: *const ItemT, col: painter.Colors, tc: *const canvas.TextCache, part: ?*const shape.Run.Part) ?geom.Color {
    const q = part orelse return col.fill;
    return painter.spanColor(p.w, it, col, tc.looks[q.look]);
}

/// Paints the underline of a piece and empties `rule`.
fn flush(p: *Painter, it: *const ItemT, col: painter.Colors, tc: *const canvas.TextCache, part: *const shape.Run.Part, rule: *path.Shape) !void {
    if (ink(p, it, col, tc, part)) |c| try p.fillShape(rule, c, col.fill_mask);
    rule.deinit(p.gpa);
    rule.* = .{ .rule = .nonzero };
}

fn box(p: *Painter, c: []const path.Pt, color: anytype, mask: ?path.Mask) !void {
    var sh: path.Shape = .{};
    defer sh.deinit(p.gpa);
    try sh.contour(p.gpa, c);
    try p.fillShape(&sh, color, mask);
}

/// One glyph with its pen at (x, y) in the space of the unit of `m`.
fn glyph(p: *Painter, face: @FieldType(shape.Run, "font"), g: shape.Glyph, m: xform.Mat, x: f64, y: f64, rigid: bool, color: anytype, mask: ?path.Mask) !void {
    const app = p.w.app;
    if (rigid) {
        const pen = xform.apply(m, x, y);
        if (!(@abs(pen[0]) < far and @abs(pen[1]) < far)) return;
        // A run of one glyph at its own pen: the error of the step
        // moves the last glyph of a long run off its place.
        var one = [1]shape.Glyph{g};
        one[0].x = 0;
        one[0].y = 0;
        const single: shape.Run = .{ .font = face, .glyphs = &one, .width = 0, .end_x = 0 };
        const fine: u32 = scene.Builder.turnOf(m[0], m[1]);
        const turn: u16 = @intCast((fine + coarse / 2) / coarse * coarse % atlas_mod.Atlas.turn_steps);
        const saved = p.b.clip;
        defer p.b.clip = saved;
        p.b.clip = p.xf.clip;
        if (try p.b.textTurned(&app.atlas, &single, pen[0], pen[1], turn, color)) return;
    }
    var font = face;
    var k = g.face;
    while (k > 0) : (k -= 1) font = font.fallback orelse break;
    // The pixels of the level glyph are device pixels before the turn.
    const s = p.xf.s;
    const level = xform.mul(m, xform.scale(1 / s, 1 / s));
    const t: Turn = .{ .m = level, .inv = xform.invert(level) orelse return, .cs = 1, .sn = 0, .rigid = false };
    const bm = atlas_mod.Atlas.glyphBitmap(p.gpa, font, g.id, 0) catch return;
    defer bm.deinit(p.gpa);
    if (bm.width == 0 or bm.height == 0) return;
    try p.turnedImage(t, bm, x * s + @as(f64, @floatFromInt(bm.left)), y * s + @as(f64, @floatFromInt(bm.top)), color, mask);
}
