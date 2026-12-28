//! A small reader of SVG for the photo images of Tk (`image create photo
//! -format svg`), with no dependency: the subset that icons use, such as
//! the images of Tablelist.
//!
//! The parser reads the elements `svg`, `g`, `rect` (with `rx`, `ry`),
//! `circle`, `ellipse`, `line`, `polyline`, `polygon`, and `path` (each
//! command, with the curves and the arcs), and the attributes `fill`,
//! `stroke`, `stroke-width`, `stroke-linecap`, `stroke-linejoin`,
//! `stroke-dasharray`, `stroke-dashoffset`,
//! `opacity`, `fill-opacity`, `stroke-opacity`, `fill-rule`, `transform`,
//! and `style` with the same properties. A `g` gives its properties to
//! its children. Gradients, text, masks, and filters are no part of it:
//! an element of another name is skipped with its children.
//!
//! The size is `width` and `height` of the root, else its `viewBox`, else
//! 100 by 100, in px at 96 dpi (pt, mm, cm, and in follow `dpi`), times
//! `scale`. `scale_to_width` or `scale_to_height` sets that side and
//! keeps the shape. The `viewBox` maps to the size with the same scale on
//! both axes, centered, as `preserveAspectRatio` gives by default.
//!
//! The rasterizer works in device pixels. Each curve and arc becomes a
//! line of points first. A fill uses the winding of all the contours of
//! the path, with 16 sample lines in each row and the exact cover of each
//! span on a line. The edges are in the order of their tops, and a line
//! reads only the edges that cross it. A stroke is the union of a quad for each segment, a
//! join at each vertex (round, miter up to a ratio of 4, or bevel), and a
//! cap at each open end (butt, round, or square). All the pieces turn the
//! same way, so one nonzero fill of them gives the union, with no seam
//! between two pieces. A dash pattern first cuts each contour into open
//! contours along its whole length. Each row of the cover
//! has the columns that the shape touched, so the time of a shape follows
//! its own pixels, and not the size of the image. The colors mix with
//! premultiplied alpha, and the result is straight RGBA.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("sort.zig");
const Image = @import("../render/renderer.zig").Image;
const Budget = @import("budget.zig").Budget;

pub const Options = struct {
    /// The factor of the size, as `-scale` of Tk.
    scale: f32 = 1,
    /// The dots of an inch, for the units pt, mm, cm, and in.
    dpi: f32 = 96,
    /// The width or the height of the image, as `-scaletowidth` and
    /// `-scaletoheight`: the other side keeps the shape.
    scale_to_width: ?u32 = null,
    scale_to_height: ?u32 = null,
    /// The steps of the raster (`budget.zig`): a column of a sample line
    /// is one, and an edge that a sample line crosses is `edge_steps`.
    work: u64 = max_work,
};

/// Four shapes over the whole of the largest image: 2 to 5 seconds.
pub const max_work: u64 = 4 << 30;
const edge_steps = 8;

/// The most pixels on each side of an image.
pub const max_side = 8192;

pub const Error = error{ BadImage, OutOfMemory };

/// True for the bytes of an SVG file: `<svg` in the first kilobyte, after
/// the declaration and comments that may come first.
pub fn isSvg(bytes: []const u8) bool {
    const head = bytes[0..@min(bytes.len, 1024)];
    var i: usize = 0;
    if (std.mem.startsWith(u8, head, "\xef\xbb\xbf")) i = 3;
    while (i < head.len and std.ascii.isWhitespace(head[i])) i += 1;
    if (i >= head.len or head[i] != '<') return false;
    return std.mem.indexOf(u8, head, "<svg") != null;
}

// ---- Geometry ----

pub const Pt = struct { x: f32, y: f32 };

/// An affine transform: x' = a x + c y + e, y' = b x + d y + f.
pub const Mat = struct {
    a: f32 = 1,
    b: f32 = 0,
    c: f32 = 0,
    d: f32 = 1,
    e: f32 = 0,
    f: f32 = 0,

    pub fn apply(m: Mat, p: Pt) Pt {
        return .{ .x = m.a * p.x + m.c * p.y + m.e, .y = m.b * p.x + m.d * p.y + m.f };
    }

    /// m then n: the transform of n applied after m.
    pub fn then(m: Mat, n: Mat) Mat {
        return .{
            .a = n.a * m.a + n.c * m.b,
            .b = n.b * m.a + n.d * m.b,
            .c = n.a * m.c + n.c * m.d,
            .d = n.b * m.c + n.d * m.d,
            .e = n.a * m.e + n.c * m.f + n.e,
            .f = n.b * m.e + n.d * m.f + n.f,
        };
    }

    /// The scale of a length: the square root of the area factor.
    pub fn scale(m: Mat) f32 {
        return @sqrt(@abs(m.a * m.d - m.b * m.c));
    }
};

pub const Paint = union(enum) { none, color: [4]f32 };
pub const Cap = enum { butt, round, square };
pub const Join = enum { miter, round, bevel };
pub const Rule = enum { nonzero, evenodd };

/// The properties that a child takes from its parent.
pub const Style = struct {
    fill: Paint = .{ .color = .{ 0, 0, 0, 1 } },
    stroke: Paint = .none,
    stroke_width: f32 = 1,
    cap: Cap = .butt,
    join: Join = .miter,
    /// `stroke-miterlimit`, for the reader of the shapes (`svgread.zig`).
    /// The raster of this file always uses 4.
    miter: f32 = 4,
    /// The text of `stroke-dasharray` in the document, and the offset.
    dash: []const u8 = "",
    dash_offset: f32 = 0,
    fill_opacity: f32 = 1,
    stroke_opacity: f32 = 1,
    opacity: f32 = 1,
    rule: Rule = .nonzero,
    m: Mat = .{},
    /// The font of text, in pixels at 96 dpi. The family points into
    /// the document.
    font_size: f32 = 16,
    font_family: []const u8 = "",
    bold: bool = false,
    italic: bool = false,
    text_anchor: TextAnchor = .start,
    /// The id of `url(#id)` of the fill and of the stroke, or empty. The
    /// paint stays the one of the parent, as the photo reader draws it.
    fill_url: []const u8 = "",
    stroke_url: []const u8 = "",
    /// The name of the nearest group of Inkscape that is a layer
    /// (`inkscape:groupmode="layer"`): its `inkscape:label`, else its id.
    layer: []const u8 = "",
};

/// The id of a paint `url(#id)`, or null.
fn urlOf(v: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, v, "url(")) return null;
    const end = std.mem.indexOfScalar(u8, v, ')') orelse return null;
    const id = std.mem.trim(u8, v[4..end], " \t'\"");
    return if (id.len > 1 and id[0] == '#') id[1..] else null;
}

pub const TextAnchor = enum { start, middle, end };

/// A path in device pixels: its contours and whether each one is closed.
const Path = struct {
    pts: std.ArrayListUnmanaged(Pt) = .empty,
    ends: std.ArrayListUnmanaged(u32) = .empty,
    closed: std.ArrayListUnmanaged(bool) = .empty,

    fn deinit(p: *Path, gpa: std.mem.Allocator) void {
        p.pts.deinit(gpa);
        p.ends.deinit(gpa);
        p.closed.deinit(gpa);
    }

    fn start(p: *Path) usize {
        return if (p.ends.items.len == 0) 0 else p.ends.items[p.ends.items.len - 1];
    }

    /// Ends the contour that has points, open or closed.
    fn finish(p: *Path, gpa: std.mem.Allocator, closed: bool) !void {
        if (p.pts.items.len > p.start()) {
            try p.ends.append(gpa, @intCast(p.pts.items.len));
            try p.closed.append(gpa, closed);
        }
    }
};

// ---- The raster ----

const Raster = struct {
    w: usize,
    h: usize,
    /// Premultiplied RGBA.
    px: []f32,
    /// The cover of one shape, clear outside of `spans`. `paint` clears it.
    cov: []f32,
    /// The columns of each row of `cov` that the shape touched.
    spans: []Cols,
    /// The rows of `cov` that the shape touched.
    rows: Cols = .{},
    /// The cover of one row of the polygons of `fill`, clear between rows.
    row: []f32,
    budget: Budget,
    /// The rows that the dashes of the image have used (`max_dash_rows`).
    dash_rows: usize = 0,
    /// The edges of the polygons of `fill`, and those that the sample
    /// line can cross, from left to right.
    edges: std.ArrayListUnmanaged(Edge) = .empty,
    live: std.ArrayListUnmanaged(Edge) = .empty,

    /// An edge from its top `lo` to its bottom `hi`.
    const Edge = struct {
        lo: Pt,
        hi: Pt,
        dir: i8,
        /// Where the sample line crosses it.
        x: f32 = 0,

        fn less(_: void, a: Edge, b: Edge) bool {
            return a.lo.y < b.lo.y;
        }
    };

    fn deinit(r: *Raster, gpa: std.mem.Allocator) void {
        r.edges.deinit(gpa);
        r.live.deinit(gpa);
    }

    /// A range of columns or rows, from lo up to hi, or none.
    const Cols = struct {
        lo: usize = std.math.maxInt(usize),
        hi: usize = 0,

        fn add(c: *Cols, lo: usize, hi: usize) void {
            c.lo = @min(c.lo, lo);
            c.hi = @max(c.hi, hi);
        }
    };
    const lines = 16;

    fn crossLess(_: void, p: Edge, q: Edge) bool {
        return p.x < q.x;
    }

    /// Sorts the edges by their crossing. From one line to the next few
    /// edges change their place, so an insertion sort is linear. It gives
    /// up when many of them moved.
    fn order(edges: []Edge) void {
        var room = 4 * edges.len + 16;
        for (1..@max(edges.len, 1)) |i| {
            const e = edges[i];
            var j = i;
            while (j > 0 and e.x < edges[j - 1].x) : (j -= 1) edges[j] = edges[j - 1];
            edges[j] = e;
            if (i - j > room) return sort.stable(Edge, edges, {}, crossLess);
            room -= i - j;
        }
    }

    /// Adds the cover of the span x0..x1 on one sample line to `row`, and
    /// its columns to `cols`.
    fn span(r: *Raster, cols: *Cols, x0: f32, x1: f32) void {
        const lo = @max(x0, 0);
        const hi = @min(x1, @as(f32, @floatFromInt(r.w)));
        if (hi <= lo) return;
        const row = r.row;
        const w = 1.0 / @as(f32, lines);
        const c0: usize = @intFromFloat(@floor(lo));
        const c1: usize = @intFromFloat(@floor(hi));
        cols.add(c0, @min(c1 + 1, r.w));
        if (c0 == c1) {
            row[c0] += (hi - lo) * w;
            return;
        }
        row[c0] += (@as(f32, @floatFromInt(c0 + 1)) - lo) * w;
        for (row[c0 + 1 .. c1]) |*c| c.* += w;
        if (c1 < r.w) row[c1] += (hi - @as(f32, @floatFromInt(c1))) * w;
    }

    /// Joins the cover of the polygons of `pts` (each contour closed),
    /// from 0 to 1, with the rule, to `cov` by the most.
    fn fill(r: *Raster, gpa: std.mem.Allocator, pts: []const Pt, ends: []const u32, rule: Rule) !void {
        r.edges.clearRetainingCapacity();
        var s: usize = 0;
        for (ends) |e| {
            try r.polygon(gpa, pts[s..e], 1);
            s = e;
        }
        try r.fillEdges(gpa, rule);
    }

    /// Adds the edges of a polygon. With `turn` -1 it turns the other way.
    fn polygon(r: *Raster, gpa: std.mem.Allocator, pts: []const Pt, turn: i8) !void {
        for (pts, 0..) |p, i| {
            const q = pts[if (i + 1 < pts.len) i + 1 else 0];
            if (p.y < q.y) try r.edges.append(gpa, .{ .lo = p, .hi = q, .dir = turn });
            if (p.y > q.y) try r.edges.append(gpa, .{ .lo = q, .hi = p, .dir = -turn });
        }
    }

    /// Fills the polygons of `edges`, and clears the edges.
    fn fillEdges(r: *Raster, gpa: std.mem.Allocator, rule: Rule) !void {
        defer r.edges.clearRetainingCapacity();
        var y0: f32 = std.math.inf(f32);
        var y1: f32 = -std.math.inf(f32);
        for (r.edges.items) |e| {
            y0 = @min(y0, e.lo.y);
            y1 = @max(y1, e.hi.y);
        }
        if (!(y1 > y0)) return;
        const ya: usize = @intFromFloat(std.math.clamp(@floor(y0), 0, @as(f32, @floatFromInt(r.h))));
        const yb: usize = @intFromFloat(std.math.clamp(@ceil(y1), 0, @as(f32, @floatFromInt(r.h))));
        r.live.clearRetainingCapacity();
        sort.stable(Edge, r.edges.items, {}, Edge.less);
        var next: usize = 0;
        var y = ya;
        while (y < yb) : (y += 1) {
            var cols: Cols = .{};
            var crossed: u64 = 0;
            for (0..lines) |k| {
                const sy = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(k)) + 0.5) / lines;
                while (next < r.edges.items.len and r.edges.items[next].lo.y <= sy) : (next += 1) try r.live.append(gpa, r.edges.items[next]);
                var live: usize = 0;
                for (r.live.items) |e| {
                    if (sy >= e.hi.y) continue;
                    const t = (sy - e.lo.y) / (e.hi.y - e.lo.y);
                    r.live.items[live] = e;
                    r.live.items[live].x = e.lo.x + t * (e.hi.x - e.lo.x);
                    live += 1;
                }
                r.live.items.len = live;
                crossed += live;
                order(r.live.items);
                var wind: i32 = 0;
                for (r.live.items, 0..) |c, n| {
                    wind += c.dir;
                    const in = if (rule == .nonzero) wind != 0 else @mod(wind, 2) != 0;
                    if (in and n + 1 < live) r.span(&cols, c.x, r.live.items[n + 1].x);
                }
            }
            try r.budget.spend(crossed * edge_steps + lines * (cols.hi -| cols.lo));
            if (cols.lo >= cols.hi) continue;
            const part = r.row[cols.lo..cols.hi];
            for (r.cov[y * r.w + cols.lo ..][0..part.len], part) |*c, v| c.* = @max(c.*, @min(v, 1));
            @memset(part, 0);
            r.spans[y].add(cols.lo, cols.hi);
            r.rows.add(y, y + 1);
        }
    }

    /// Mixes the color over the image with the cover of `cov`, and clears
    /// the cover for the next shape.
    fn paint(r: *Raster, color: [4]f32, alpha: f32) void {
        const a = color[3] * alpha;
        const rows = r.rows;
        r.rows = .{};
        if (rows.lo >= rows.hi) return;
        for (r.spans[rows.lo..rows.hi], rows.lo..) |*s, y| {
            if (s.lo >= s.hi) continue;
            const cov = r.cov[y * r.w + s.lo ..][0 .. s.hi - s.lo];
            if (a > 0) for (cov, y * r.w + s.lo..) |c, i| {
                if (c <= 0) continue;
                const k = c * a;
                const p = r.px[i * 4 ..][0..4];
                for (0..3) |j| p[j] = color[j] * k + p[j] * (1 - k);
                p[3] = k + p[3] * (1 - k);
            };
            @memset(cov, 0);
            s.* = .{};
        }
    }
};

// ---- Strokes ----

/// The union of the pieces of the stroke of `path` in `r.cov`.
fn strokeCover(r: *Raster, gpa: std.mem.Allocator, path: *const Path, wd: f32, cap: Cap, join: Join) !void {
    const h = wd / 2;
    if (!(h > 0)) return;
    r.edges.clearRetainingCapacity();
    var s: usize = 0;
    for (path.ends.items, path.closed.items) |e, closed| {
        const pts = path.pts.items[s..e];
        s = e;
        if (pts.len == 0) continue;
        const n = pts.len;
        const segs = if (closed) n else n - 1;
        if (segs == 0 or (n == 1)) {
            // A lone point: a round or square cap shows a dot.
            if (cap == .round) try piece(r, gpa, &disc(pts[0], h));
            if (cap == .square) try piece(r, gpa, &.{ .{ .x = pts[0].x - h, .y = pts[0].y - h }, .{ .x = pts[0].x + h, .y = pts[0].y - h }, .{ .x = pts[0].x + h, .y = pts[0].y + h }, .{ .x = pts[0].x - h, .y = pts[0].y + h } });
            continue;
        }
        for (0..segs) |i| {
            var p = pts[i];
            var q = pts[(i + 1) % n];
            const dx = q.x - p.x;
            const dy = q.y - p.y;
            const len = @sqrt(dx * dx + dy * dy);
            if (len == 0) continue;
            const ux = dx / len;
            const uy = dy / len;
            if (!closed and cap == .square) {
                if (i == 0) p = .{ .x = p.x - ux * h, .y = p.y - uy * h };
                if (i == segs - 1) q = .{ .x = q.x + ux * h, .y = q.y + uy * h };
            }
            const nx = -uy * h;
            const ny = ux * h;
            try piece(r, gpa, &.{ .{ .x = p.x + nx, .y = p.y + ny }, .{ .x = q.x + nx, .y = q.y + ny }, .{ .x = q.x - nx, .y = q.y - ny }, .{ .x = p.x - nx, .y = p.y - ny } });
        }
        // The joins: each vertex between two segments.
        const first: usize = if (closed) 0 else 1;
        const last: usize = if (closed) n else n - 1;
        var v = first;
        while (v < last) : (v += 1) {
            const c = pts[v];
            const a = pts[(v + n - 1) % n];
            const b = pts[(v + 1) % n];
            try joinPiece(r, gpa, a, c, b, h, join);
        }
        if (!closed and cap == .round) {
            try piece(r, gpa, &disc(pts[0], h));
            try piece(r, gpa, &disc(pts[n - 1], h));
        }
    }
    try r.fillEdges(gpa, .nonzero);
}

fn disc(c: Pt, h: f32) [24]Pt {
    var out: [24]Pt = undefined;
    for (&out, 0..) |*p, i| {
        const t = @as(f32, @floatFromInt(i)) / 24 * std.math.tau;
        p.* = .{ .x = c.x + h * @cos(t), .y = c.y + h * @sin(t) };
    }
    return out;
}

/// The join at c of the segments a-c and c-b.
fn joinPiece(r: *Raster, gpa: std.mem.Allocator, a: Pt, c: Pt, b: Pt, h: f32, join: Join) !void {
    if (join == .round) return piece(r, gpa, &disc(c, h));
    const l1 = @sqrt((c.x - a.x) * (c.x - a.x) + (c.y - a.y) * (c.y - a.y));
    const l2 = @sqrt((b.x - c.x) * (b.x - c.x) + (b.y - c.y) * (b.y - c.y));
    if (l1 == 0 or l2 == 0) return;
    const n1: Pt = .{ .x = -(c.y - a.y) / l1 * h, .y = (c.x - a.x) / l1 * h };
    const n2: Pt = .{ .x = -(b.y - c.y) / l2 * h, .y = (b.x - c.x) / l2 * h };
    // The outer side of the turn.
    const turn = (c.x - a.x) * (b.y - c.y) - (c.y - a.y) * (b.x - c.x);
    const sg: f32 = if (turn > 0) -1 else 1;
    const p1: Pt = .{ .x = c.x + n1.x * sg, .y = c.y + n1.y * sg };
    const p2: Pt = .{ .x = c.x + n2.x * sg, .y = c.y + n2.y * sg };
    if (join == .miter) {
        // The point where the two outer edges meet, up to a miter of 4.
        const mx = n1.x + n2.x;
        const my = n1.y + n2.y;
        const ml = @sqrt(mx * mx + my * my);
        if (ml > 0) {
            const cos_half = ml / (2 * h);
            if (cos_half > 0.25) {
                const k = h / cos_half / ml;
                const m: Pt = .{ .x = c.x + mx * k * sg, .y = c.y + my * k * sg };
                return piece(r, gpa, &.{ c, p1, m, p2 });
            }
        }
    }
    try piece(r, gpa, &.{ c, p1, p2 });
}

/// The most edges of a stroke in one fill, so that a long path needs
/// little memory.
const max_edges = 1 << 18;

/// Adds one convex piece of a stroke to the edges of the raster. Each
/// piece turns the same way, so the nonzero rule gives the union.
fn piece(r: *Raster, gpa: std.mem.Allocator, pts: []const Pt) !void {
    if (r.edges.items.len >= max_edges) try r.fillEdges(gpa, .nonzero);
    var area: f32 = 0;
    for (1..pts.len - 1) |i| area += (pts[i].x - pts[0].x) * (pts[i + 1].y - pts[0].y) - (pts[i].y - pts[0].y) * (pts[i + 1].x - pts[0].x);
    try r.polygon(gpa, pts, if (area < 0) -1 else 1);
}

/// The most rows of pixels that the dashes of one image cover, so that a
/// small document cannot ask for minutes of work. After that, a line draws
/// with no dashes.
const max_dash_rows = 4_000_000;
/// The most lengths of a pattern.
const max_pattern = 64;
/// A pattern with a shorter period, in pixels, draws as a full line.
const min_period = 0.5;
/// The length of a dash of 0 with a cap, in pixels: enough for the
/// direction of the cap, and too short to see.
const dot_len = 0.02;

/// The lengths of a `stroke-dasharray` in user units, in `out`. Gives none
/// for `none`, and null for a bad value.
fn dashList(text: []const u8, out: *[max_pattern]f32) ?[]f32 {
    if (std.mem.eql(u8, text, "none")) return out[0..0];
    var n: usize = 0;
    var it = std.mem.tokenizeAny(u8, text, ", \t\r\n");
    while (it.next()) |word| : (n += 1) {
        if (n == out.len) return null;
        out[n] = length(word, 96) orelse return null;
        if (!(out[n] >= 0 and out[n] <= 1e9)) return null;
    }
    return out[0..n];
}

/// A place in a dash pattern: dash, gap, dash, gap.
const Pattern = struct {
    len: [2 * max_pattern]f64 = undefined,
    n: usize = 0,
    sum: f64 = 0,
    k: usize = 0,
    /// What is left of the length `k`.
    left: f64 = 0,

    /// The pattern in pixels. The lengths count along the line after its
    /// transform, with one scale for both axes, as the width does.
    fn init(text: []const u8, scale: f32, cap: Cap) ?Pattern {
        var buf: [max_pattern]f32 = undefined;
        const list = dashList(text, &buf) orelse return null;
        var p: Pattern = .{ .n = if (list.len % 2 == 1) 2 * list.len else list.len };
        for (0..p.n) |i| {
            p.len[i] = @as(f64, list[i % list.len]) * scale;
            p.sum += p.len[i];
        }
        if (!(p.sum >= min_period) or !std.math.isFinite(p.sum)) return null;
        var i: usize = 0;
        if (cap != .butt) while (i < p.n) : (i += 2) {
            const more = @min(@max(dot_len - p.len[i], 0), p.len[i + 1]);
            p.len[i] += more;
            p.len[i + 1] -= more;
        };
        return p;
    }

    fn on(p: *const Pattern) bool {
        return p.k % 2 == 0;
    }

    /// Moves to the distance `at` from the start of the pattern.
    fn seek(p: *Pattern, dist_in: f64) void {
        var rest = @mod(dist_in, p.sum);
        if (!std.math.isFinite(rest)) rest = 0;
        p.k = 0;
        while (rest >= p.len[p.k] and p.k + 1 < p.n) : (p.k += 1) rest -= p.len[p.k];
        p.left = @max(p.len[p.k] - rest, 0);
    }

    fn skip(p: *Pattern, d: f64) void {
        var sum = p.len[p.k] - p.left + d;
        for (p.len[0..p.k]) |v| sum += v;
        p.seek(sum);
    }

    fn next(p: *Pattern) void {
        p.k = (p.k + 1) % p.n;
        p.left = p.len[p.k];
    }
};

/// The dashes of a path, each one an open contour of `out`.
const Dasher = struct {
    gpa: std.mem.Allocator,
    out: *Path,

    /// Adds a point to the dash. A point at the place of the last one has
    /// no direction for a cap, so it does not count.
    fn add(d: *Dasher, p: Pt) !void {
        const pts = d.out.pts.items;
        if (pts.len > d.out.start() and dist(pts[pts.len - 1], p) < 1e-3) return;
        try d.out.pts.append(d.gpa, p);
    }

    fn end(d: *Dasher) !void {
        try d.out.finish(d.gpa, false);
    }
};

/// The part of the segment p-q in a box around the image, `reach` larger
/// on each side, from 0 to 1, or null.
fn shown(r: *const Raster, p: Pt, q: Pt, reach: f64) ?[2]f64 {
    var t0: f64 = 0;
    var t1: f64 = 1;
    for ([_][3]f64{ .{ p.x, q.x, @floatFromInt(r.w) }, .{ p.y, q.y, @floatFromInt(r.h) } }) |c| {
        const lo = -reach;
        const hi = c[2] + reach;
        const d = c[1] - c[0];
        if (d == 0) {
            if (!(c[0] >= lo and c[0] <= hi)) return null;
            continue;
        }
        const a = (lo - c[0]) / d;
        const b = (hi - c[0]) / d;
        t0 = @max(t0, @min(a, b));
        t1 = @min(t1, @max(a, b));
    }
    return if (t0 < t1) .{ t0, t1 } else null;
}

/// Cuts the contours of `path` into dashes along their whole length. The
/// pattern starts at the start of each contour. A part of the line that
/// does not reach the image gives no dashes. Gives false when the dashes
/// of the image ask for too much work.
fn dashes(r: *Raster, gpa: std.mem.Allocator, path: *const Path, pattern: *Pattern, offset: f64, wd: f32, out: *Path) !bool {
    var d: Dasher = .{ .gpa = gpa, .out = out };
    // A miter reaches at most 4 half widths from its vertex.
    const reach = 2 * @as(f64, wd) + 2;
    var s: usize = 0;
    for (path.ends.items, path.closed.items) |e, closed| {
        const pts = path.pts.items[s..e];
        s = e;
        if (pts.len == 0) continue;
        pattern.seek(offset);
        const first = out.ends.items.len;
        const from = out.pts.items.len;
        const starts_on = pattern.on();
        if (starts_on) try d.add(pts[0]);
        for (0..if (closed) pts.len else pts.len - 1) |i| {
            const p = pts[i];
            const q = pts[(i + 1) % pts.len];
            const len = dist(p, q);
            if (len == 0) continue;
            const part = if (std.math.isFinite(len)) shown(r, p, q, reach) else null;
            const a, const b = part orelse .{ 1, 1 };
            // Out of the image, a dash can end at any place.
            var pos = a * len;
            if (a > 0) {
                try d.end();
                if (std.math.isFinite(len)) pattern.skip(pos);
                if (pattern.on()) try d.add(between(p, q, a));
            }
            const stop = b * len;
            while (stop - pos > pattern.left) {
                pos += pattern.left;
                const cut = between(p, q, pos / len);
                r.dash_rows += 1;
                if (pattern.on()) {
                    try d.add(cut);
                    try d.end();
                    const rows = @min(@as(f64, wd) + pattern.len[pattern.k], @as(f64, @floatFromInt(r.h)));
                    r.dash_rows += @intFromFloat(@max(rows, 0));
                }
                if (r.dash_rows > max_dash_rows) return false;
                pattern.next();
                if (pattern.on()) try d.add(cut);
            }
            pattern.left -= @max(stop - pos, 0);
            if (pattern.on()) try d.add(between(p, q, b));
            if (b < 1) {
                try d.end();
                pattern.skip(len - stop);
                if (pattern.on()) try d.add(q);
            }
        }
        if (!pattern.on()) continue;
        // A dash longer than a closed contour draws all of it.
        if (closed and starts_on and out.ends.items.len == first) {
            if (out.pts.items.len > from + 1) out.pts.items.len -= 1;
            try out.finish(gpa, true);
            continue;
        }
        // A closed contour that starts and ends in a dash has one dash
        // over its start: the first dash goes to the end of the last one.
        if (closed and starts_on and out.pts.items.len > out.start()) {
            const stop_at = out.ends.items[first];
            const head = try gpa.dupe(Pt, out.pts.items[from + 1 .. stop_at]);
            defer gpa.free(head);
            try out.pts.appendSlice(gpa, head);
            std.mem.copyForwards(Pt, out.pts.items[from..], out.pts.items[stop_at..]);
            out.pts.items.len -= stop_at - from;
            _ = out.ends.orderedRemove(first);
            _ = out.closed.orderedRemove(first);
            for (out.ends.items[first..]) |*x| x.* -= @intCast(stop_at - from);
        }
        try d.end();
    }
    return true;
}

fn between(p: Pt, q: Pt, t: f64) Pt {
    if (t >= 1) return q;
    return .{ .x = @floatCast(p.x + (@as(f64, q.x) - p.x) * t), .y = @floatCast(p.y + (@as(f64, q.y) - p.y) * t) };
}

fn dist(p: Pt, q: Pt) f64 {
    const dx = @as(f64, q.x) - p.x;
    const dy = @as(f64, q.y) - p.y;
    return @sqrt(dx * dx + dy * dy);
}

// ---- Parsing ----

const Parser = struct {
    gpa: std.mem.Allocator,
    text: []const u8,
    i: usize = 0,
    dpi: f32,
    r: ?*Raster = null,
    stack: std.ArrayListUnmanaged(Style) = .empty,
    /// The depth of a skipped element, or 0.
    skip: usize = 0,

    fn deinit(p: *Parser) void {
        p.stack.deinit(p.gpa);
    }
};

/// The attributes of a tag: pairs of name and value.
pub const Attrs = struct {
    names: [64][]const u8 = undefined,
    values: [64][]const u8 = undefined,
    n: usize = 0,
    /// The bytes inside a `text` element, with its `tspan` tags, for the
    /// callback of `walk`.
    body: []const u8 = "",
    /// In `scan`: the offset of the `<` of the tag and the offset after
    /// its `>`.
    start: usize = 0,
    end: usize = 0,

    pub fn get(a: *const Attrs, name: []const u8) ?[]const u8 {
        for (a.names[0..a.n], a.values[0..a.n]) |k, v| if (std.mem.eql(u8, k, name)) return v;
        return null;
    }
};

/// A number at the start of `s`, with the bytes it took.
fn number(s: []const u8) ?struct { v: f32, n: usize } {
    var i: usize = 0;
    if (i < s.len and (s[i] == '+' or s[i] == '-')) i += 1;
    var digits = false;
    while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) digits = true;
    if (i < s.len and s[i] == '.') {
        i += 1;
        while (i < s.len and std.ascii.isDigit(s[i])) : (i += 1) digits = true;
    }
    if (!digits) return null;
    if (i < s.len and (s[i] == 'e' or s[i] == 'E')) {
        var j = i + 1;
        if (j < s.len and (s[j] == '+' or s[j] == '-')) j += 1;
        if (j < s.len and std.ascii.isDigit(s[j])) {
            while (j < s.len and std.ascii.isDigit(s[j])) j += 1;
            i = j;
        }
    }
    const v = std.fmt.parseFloat(f32, s[0..i]) catch return null;
    // A number too large for f32, such as 1e999, parses as an infinity:
    // it is not a number of an image (F-07 of the review of 2026-12-18).
    if (!std.math.isFinite(v)) return null;
    return .{ .v = v, .n = i };
}

/// The count of the line pieces of a curve: ceil(X) + ADD, held to
/// LO..HI. The clamp runs on the float first, so an infinity, a NaN, or
/// a value past the range of usize gives a bound, not a trap of
/// `@intFromFloat` (F-07 of the review of 2026-12-18).
fn steps(x: f32, add: usize, lo: usize, hi: usize) usize {
    if (!(x > 0)) return lo;
    if (x >= @as(f32, @floatFromInt(hi))) return hi;
    return std.math.clamp(@as(usize, @intFromFloat(@ceil(x))) + add, lo, hi);
}

test "svg: no trap on a huge or bad number" {
    try std.testing.expect(number("1e999") == null);
    try std.testing.expect(number("-1e999") == null);
    try std.testing.expectEqual(@as(usize, 720), steps(std.math.inf(f32), 12, 12, 720));
    try std.testing.expectEqual(@as(usize, 12), steps(std.math.nan(f32), 12, 12, 720));
    try std.testing.expectEqual(@as(usize, 720), steps(3.0e38, 12, 12, 720));
    try std.testing.expectEqual(@as(usize, 14), steps(1.5, 12, 12, 720));
}

/// A length in px, with its unit.
pub fn length(s: []const u8, dpi: f32) ?f32 {
    const t = std.mem.trim(u8, s, " \t\r\n");
    const num = number(t) orelse return null;
    const unit = std.mem.trim(u8, t[num.n..], " ");
    const k: f32 = if (unit.len == 0 or std.mem.eql(u8, unit, "px")) 1 else if (std.mem.eql(u8, unit, "pt")) dpi / 72 else if (std.mem.eql(u8, unit, "pc")) dpi / 6 else if (std.mem.eql(u8, unit, "in")) dpi else if (std.mem.eql(u8, unit, "cm")) dpi / 2.54 else if (std.mem.eql(u8, unit, "mm")) dpi / 25.4 else if (std.mem.eql(u8, unit, "%")) return null else 1;
    return num.v * k;
}

/// The numbers of a list such as a viewBox or the points of a polygon.
pub fn numbers(s: []const u8, out: []f32) usize {
    var i: usize = 0;
    var n: usize = 0;
    while (i < s.len and n < out.len) {
        if (std.ascii.isWhitespace(s[i]) or s[i] == ',') {
            i += 1;
            continue;
        }
        const num = number(s[i..]) orelse break;
        out[n] = num.v;
        n += 1;
        i += num.n;
    }
    return n;
}

/// All the numbers of the list `s`. The caller frees them with `gpa`.
pub fn numberList(gpa: std.mem.Allocator, s: []const u8) ![]f32 {
    // Each number after the first has a separator, a sign, or a point
    // before its digits, so it has at least 2 bytes.
    const v = try gpa.alloc(f32, s.len / 2 + 1);
    errdefer gpa.free(v);
    return gpa.realloc(v, numbers(s, v));
}

const named = [_]struct { []const u8, u32 }{
    .{ "black", 0x000000 },  .{ "white", 0xffffff },  .{ "red", 0xff0000 },    .{ "green", 0x008000 },
    .{ "blue", 0x0000ff },   .{ "yellow", 0xffff00 }, .{ "gray", 0x808080 },   .{ "grey", 0x808080 },
    .{ "silver", 0xc0c0c0 }, .{ "orange", 0xffa500 }, .{ "purple", 0x800080 }, .{ "navy", 0x000080 },
    .{ "teal", 0x008080 },   .{ "lime", 0x00ff00 },   .{ "maroon", 0x800000 }, .{ "olive", 0x808000 },
};

fn hexDigit(c: u8) ?u8 {
    return std.fmt.charToDigit(c, 16) catch null;
}

/// A paint: none, a color of #rgb, #rrggbb, rgb(r, g, b), or a name.
/// The color of a paint, for a stop of a gradient.
pub fn colorOf(s: []const u8) ?[4]f32 {
    return switch (paintOf(s) orelse return null) {
        .color => |c| c,
        .none => null,
    };
}

fn paintOf(s: []const u8) ?Paint {
    const t = std.mem.trim(u8, s, " \t\r\n");
    if (std.mem.eql(u8, t, "none") or std.mem.eql(u8, t, "transparent")) return .none;
    if (std.mem.eql(u8, t, "currentColor")) return .{ .color = .{ 0, 0, 0, 1 } };
    if (t.len > 0 and t[0] == '#') {
        var c: [3]f32 = undefined;
        if (t.len == 4) {
            for (0..3) |i| c[i] = @as(f32, @floatFromInt((hexDigit(t[1 + i]) orelse return null) * 17)) / 255;
            return .{ .color = .{ c[0], c[1], c[2], 1 } };
        }
        if (t.len == 7) {
            for (0..3) |i| c[i] = @as(f32, @floatFromInt(@as(u32, hexDigit(t[1 + 2 * i]) orelse return null) * 16 + (hexDigit(t[2 + 2 * i]) orelse return null))) / 255;
            return .{ .color = .{ c[0], c[1], c[2], 1 } };
        }
        return null;
    }
    if (std.mem.startsWith(u8, t, "rgb(") and t[t.len - 1] == ')') {
        var v: [3]f32 = undefined;
        if (numbers(t[4 .. t.len - 1], &v) != 3) return null;
        const pct = std.mem.indexOfScalar(u8, t, '%') != null;
        for (&v) |*x| x.* = std.math.clamp(if (pct) x.* / 100 else x.* / 255, 0, 1);
        return .{ .color = .{ v[0], v[1], v[2], 1 } };
    }
    for (named) |nc| if (std.ascii.eqlIgnoreCase(t, nc[0])) {
        const x = nc[1];
        return .{ .color = .{ @as(f32, @floatFromInt(x >> 16)) / 255, @as(f32, @floatFromInt((x >> 8) & 0xff)) / 255, @as(f32, @floatFromInt(x & 0xff)) / 255, 1 } };
    };
    return null;
}

/// A transform list: matrix, translate, scale, rotate, skewX, skewY.
fn transformOf(s: []const u8) Mat {
    var m: Mat = .{};
    var i: usize = 0;
    while (i < s.len) {
        while (i < s.len and (std.ascii.isWhitespace(s[i]) or s[i] == ',')) i += 1;
        const name_start = i;
        while (i < s.len and std.ascii.isAlphabetic(s[i])) i += 1;
        const name = s[name_start..i];
        while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
        if (i >= s.len or s[i] != '(') break;
        const close = std.mem.indexOfScalarPos(u8, s, i, ')') orelse break;
        var v: [6]f32 = .{ 0, 0, 0, 0, 0, 0 };
        const n = numbers(s[i + 1 .. close], &v);
        i = close + 1;
        const t: Mat = if (std.mem.eql(u8, name, "matrix") and n == 6)
            .{ .a = v[0], .b = v[1], .c = v[2], .d = v[3], .e = v[4], .f = v[5] }
        else if (std.mem.eql(u8, name, "translate") and n >= 1)
            .{ .e = v[0], .f = if (n >= 2) v[1] else 0 }
        else if (std.mem.eql(u8, name, "scale") and n >= 1)
            .{ .a = v[0], .d = if (n >= 2) v[1] else v[0] }
        else if (std.mem.eql(u8, name, "rotate") and n >= 1) blk: {
            const r = v[0] * std.math.pi / 180;
            const rot: Mat = .{ .a = @cos(r), .b = @sin(r), .c = -@sin(r), .d = @cos(r) };
            if (n >= 3) {
                const to: Mat = .{ .e = v[1], .f = v[2] };
                const back: Mat = .{ .e = -v[1], .f = -v[2] };
                break :blk back.then(rot).then(to);
            }
            break :blk rot;
        } else if (std.mem.eql(u8, name, "skewX") and n >= 1)
            .{ .c = @tan(v[0] * std.math.pi / 180) }
        else if (std.mem.eql(u8, name, "skewY") and n >= 1)
            .{ .b = @tan(v[0] * std.math.pi / 180) }
        else
            .{};
        // The list applies from the right: the last transform first.
        m = t.then(m);
    }
    return m;
}

/// Sets one property of the style from an attribute or a declaration.
fn setProp(st: *Style, name: []const u8, value: []const u8) void {
    const v = std.mem.trim(u8, value, " \t\r\n");
    const eql = std.mem.eql;
    if (eql(u8, name, "fill")) {
        if (urlOf(v)) |id| st.fill_url = id else if (paintOf(v)) |p| {
            st.fill = p;
            st.fill_url = "";
        }
    } else if (eql(u8, name, "stroke")) {
        if (urlOf(v)) |id| st.stroke_url = id else if (paintOf(v)) |p| {
            st.stroke = p;
            st.stroke_url = "";
        }
    } else if (eql(u8, name, "stroke-width")) {
        if (length(v, 96)) |w| st.stroke_width = w;
    } else if (eql(u8, name, "stroke-linecap")) {
        st.cap = std.meta.stringToEnum(Cap, v) orelse st.cap;
    } else if (eql(u8, name, "stroke-linejoin")) {
        st.join = std.meta.stringToEnum(Join, v) orelse st.join;
    } else if (eql(u8, name, "stroke-miterlimit")) {
        const n = (number(v) orelse return).v;
        if (n >= 1) st.miter = n;
    } else if (eql(u8, name, "stroke-dasharray")) {
        // A bad value keeps the pattern of the parent.
        var buf: [max_pattern]f32 = undefined;
        if (dashList(v, &buf)) |l| st.dash = if (l.len == 0) "" else v;
    } else if (eql(u8, name, "stroke-dashoffset")) {
        if (length(v, 96)) |d| st.dash_offset = d;
    } else if (eql(u8, name, "fill-rule")) {
        st.rule = std.meta.stringToEnum(Rule, v) orelse st.rule;
    } else if (eql(u8, name, "fill-opacity") or eql(u8, name, "stroke-opacity") or eql(u8, name, "opacity")) {
        const n = (number(v) orelse return).v;
        const x = std.math.clamp(n, 0, 1);
        if (name[0] == 'f') st.fill_opacity = x else if (name[0] == 's') st.stroke_opacity = x else st.opacity *= x;
    } else if (eql(u8, name, "font-size")) {
        if (length(v, 96)) |z| if (z > 0) {
            st.font_size = z;
        };
    } else if (eql(u8, name, "font-family")) {
        st.font_family = v;
    } else if (eql(u8, name, "font-weight")) {
        st.bold = eql(u8, v, "bold") or eql(u8, v, "bolder") or (if (number(v)) |n| n.v >= 600 else false);
    } else if (eql(u8, name, "font-style")) {
        st.italic = eql(u8, v, "italic") or eql(u8, v, "oblique");
    } else if (eql(u8, name, "text-anchor")) {
        st.text_anchor = std.meta.stringToEnum(TextAnchor, v) orelse st.text_anchor;
    }
}

/// The style of an element: the parent's, then its attributes, then its
/// `style` declarations, then its transform.
fn styleOf(parent: Style, attrs: *const Attrs) Style {
    var st = parent;
    for (attrs.names[0..attrs.n], attrs.values[0..attrs.n]) |k, v| setProp(&st, k, v);
    if (attrs.get("style")) |css| {
        var it = std.mem.splitScalar(u8, css, ';');
        while (it.next()) |decl| {
            const colon = std.mem.indexOfScalar(u8, decl, ':') orelse continue;
            setProp(&st, std.mem.trim(u8, decl[0..colon], " \t\r\n"), decl[colon + 1 ..]);
        }
    }
    if (attrs.get("transform")) |t| st.m = transformOf(t).then(st.m);
    if (std.mem.eql(u8, attrs.get("inkscape:groupmode") orelse "", "layer")) {
        st.layer = attrs.get("inkscape:label") orelse attrs.get("id") orelse "layer";
    }
    return st;
}

pub fn attrNum(attrs: *const Attrs, name: []const u8) f32 {
    return length(attrs.get(name) orelse return 0, 96) orelse 0;
}

/// The points of a flattened cubic, in device pixels, after `from`.
fn cubic(gpa: std.mem.Allocator, out: *Path, p0: Pt, p1: Pt, p2: Pt, p3: Pt) !void {
    const est = @abs(p1.x - p0.x) + @abs(p1.y - p0.y) + @abs(p2.x - p1.x) + @abs(p2.y - p1.y) + @abs(p3.x - p2.x) + @abs(p3.y - p2.y);
    const n: usize = steps(est / 2, 0, 2, 128);
    for (1..n + 1) |i| {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        const u = 1 - t;
        const a = u * u * u;
        const b = 3 * u * u * t;
        const c = 3 * u * t * t;
        const d = t * t * t;
        try out.pts.append(gpa, .{ .x = a * p0.x + b * p1.x + c * p2.x + d * p3.x, .y = a * p0.y + b * p1.y + c * p2.y + d * p3.y });
    }
}

/// The points of an elliptical arc of the path data, in user space, then
/// in device pixels.
fn arc(gpa: std.mem.Allocator, out: *Path, m: Mat, from: Pt, rx_in: f32, ry_in: f32, angle: f32, large: bool, sweep: bool, to: Pt) !void {
    var rx = @abs(rx_in);
    var ry = @abs(ry_in);
    if (rx == 0 or ry == 0 or (from.x == to.x and from.y == to.y)) {
        try out.pts.append(gpa, m.apply(to));
        return;
    }
    const phi = angle * std.math.pi / 180;
    const cs = @cos(phi);
    const sn = @sin(phi);
    const dx = (from.x - to.x) / 2;
    const dy = (from.y - to.y) / 2;
    const x1 = cs * dx + sn * dy;
    const y1 = -sn * dx + cs * dy;
    const lam = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry);
    if (lam > 1) {
        rx *= @sqrt(lam);
        ry *= @sqrt(lam);
    }
    const num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1;
    const den = rx * rx * y1 * y1 + ry * ry * x1 * x1;
    var k = @sqrt(@max(0, num / den));
    if (large == sweep) k = -k;
    const cx1 = k * rx * y1 / ry;
    const cy1 = -k * ry * x1 / rx;
    const cx = cs * cx1 - sn * cy1 + (from.x + to.x) / 2;
    const cy = sn * cx1 + cs * cy1 + (from.y + to.y) / 2;
    const t1 = std.math.atan2((y1 - cy1) / ry, (x1 - cx1) / rx);
    var dt = std.math.atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx) - t1;
    if (sweep and dt < 0) dt += std.math.tau;
    if (!sweep and dt > 0) dt -= std.math.tau;
    const r = @max(rx, ry) * m.scale();
    const n: usize = steps(@abs(dt) * r / 2, 2, 4, 256);
    for (1..n + 1) |i| {
        const t = t1 + dt * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        const ex = rx * @cos(t);
        const ey = ry * @sin(t);
        try out.pts.append(gpa, m.apply(.{ .x = cs * ex - sn * ey + cx, .y = sn * ex + cs * ey + cy }));
    }
}

/// The path of the data `d`, in device pixels.
fn pathData(gpa: std.mem.Allocator, out: *Path, d: []const u8, m: Mat) !void {
    var i: usize = 0;
    var cmd: u8 = 0;
    var cur: Pt = .{ .x = 0, .y = 0 };
    var begin: Pt = cur;
    // The last control point, for S and T.
    var ctrl: Pt = cur;
    var last: u8 = 0;
    var args: [7]f32 = undefined;
    while (true) {
        while (i < d.len and (std.ascii.isWhitespace(d[i]) or d[i] == ',')) i += 1;
        if (i >= d.len) break;
        if (std.ascii.isAlphabetic(d[i])) {
            cmd = d[i];
            i += 1;
            if (cmd == 'z' or cmd == 'Z') {
                try out.finish(gpa, true);
                cur = begin;
                last = cmd;
                continue;
            }
        } else if (cmd == 0) return error.BadImage;
        const lower = std.ascii.toLower(cmd);
        const count: usize = switch (lower) {
            'm', 'l', 't' => 2,
            'h', 'v' => 1,
            'c' => 6,
            's', 'q' => 4,
            'a' => 7,
            else => return error.BadImage,
        };
        for (0..count) |k| {
            while (i < d.len and (std.ascii.isWhitespace(d[i]) or d[i] == ',')) i += 1;
            if (lower == 'a' and (k == 3 or k == 4) and i < d.len and (d[i] == '0' or d[i] == '1')) {
                // A flag of an arc is one digit, also with no separator.
                args[k] = @floatFromInt(d[i] - '0');
                i += 1;
                continue;
            }
            const num = number(d[i..]) orelse return error.BadImage;
            args[k] = num.v;
            i += num.n;
        }
        // A subpath with no moveto starts at the start of the closed one.
        if ((last == 'z' or last == 'Z') and lower != 'm') try out.pts.append(gpa, m.apply(begin));
        const rel = std.ascii.isLower(cmd);
        const ox: f32 = if (rel) cur.x else 0;
        const oy: f32 = if (rel) cur.y else 0;
        switch (lower) {
            'm' => {
                try out.finish(gpa, false);
                cur = .{ .x = ox + args[0], .y = oy + args[1] };
                begin = cur;
                try out.pts.append(gpa, m.apply(cur));
                // The next pairs of a moveto are linetos.
                cmd = if (rel) 'l' else 'L';
            },
            'l' => {
                cur = .{ .x = ox + args[0], .y = oy + args[1] };
                try out.pts.append(gpa, m.apply(cur));
            },
            'h' => {
                cur.x = (if (rel) cur.x else 0) + args[0];
                try out.pts.append(gpa, m.apply(cur));
            },
            'v' => {
                cur.y = (if (rel) cur.y else 0) + args[0];
                try out.pts.append(gpa, m.apply(cur));
            },
            'c', 's' => {
                const c1: Pt = if (lower == 'c') .{ .x = ox + args[0], .y = oy + args[1] } else if (last == 'c' or last == 'C' or last == 's' or last == 'S') .{ .x = 2 * cur.x - ctrl.x, .y = 2 * cur.y - ctrl.y } else cur;
                const o: usize = if (lower == 'c') 2 else 0;
                const c2: Pt = .{ .x = ox + args[o], .y = oy + args[o + 1] };
                const to: Pt = .{ .x = ox + args[o + 2], .y = oy + args[o + 3] };
                try cubic(gpa, out, m.apply(cur), m.apply(c1), m.apply(c2), m.apply(to));
                ctrl = c2;
                cur = to;
            },
            'q', 't' => {
                const c: Pt = if (lower == 'q') .{ .x = ox + args[0], .y = oy + args[1] } else if (last == 'q' or last == 'Q' or last == 't' or last == 'T') .{ .x = 2 * cur.x - ctrl.x, .y = 2 * cur.y - ctrl.y } else cur;
                const o: usize = if (lower == 'q') 2 else 0;
                const to: Pt = .{ .x = ox + args[o], .y = oy + args[o + 1] };
                // A quadratic as the cubic of the same curve.
                const c1: Pt = .{ .x = cur.x + 2.0 / 3.0 * (c.x - cur.x), .y = cur.y + 2.0 / 3.0 * (c.y - cur.y) };
                const c2: Pt = .{ .x = to.x + 2.0 / 3.0 * (c.x - to.x), .y = to.y + 2.0 / 3.0 * (c.y - to.y) };
                try cubic(gpa, out, m.apply(cur), m.apply(c1), m.apply(c2), m.apply(to));
                ctrl = c;
                cur = to;
            },
            'a' => {
                const to: Pt = .{ .x = ox + args[5], .y = oy + args[6] };
                try arc(gpa, out, m, cur, args[0], args[1], args[2], args[3] != 0, args[4] != 0, to);
                cur = to;
            },
            else => unreachable,
        }
        last = cmd;
    }
    try out.finish(gpa, false);
}

/// The path of a basic shape, in device pixels, or null for no shape.
fn shape(gpa: std.mem.Allocator, out: *Path, name: []const u8, attrs: *const Attrs, m: Mat) !bool {
    const eql = std.mem.eql;
    if (eql(u8, name, "path")) {
        try pathData(gpa, out, attrs.get("d") orelse return false, m);
        return true;
    }
    if (eql(u8, name, "rect")) {
        const x = attrNum(attrs, "x");
        const y = attrNum(attrs, "y");
        const w = attrNum(attrs, "width");
        const h = attrNum(attrs, "height");
        if (!(w > 0 and h > 0)) return false;
        var rx = attrNum(attrs, "rx");
        var ry = attrNum(attrs, "ry");
        if (attrs.get("rx") == null) rx = ry;
        if (attrs.get("ry") == null) ry = rx;
        rx = @min(rx, w / 2);
        ry = @min(ry, h / 2);
        if (rx <= 0 or ry <= 0) {
            for ([_]Pt{ .{ .x = x, .y = y }, .{ .x = x + w, .y = y }, .{ .x = x + w, .y = y + h }, .{ .x = x, .y = y + h } }) |p| try out.pts.append(gpa, m.apply(p));
        } else {
            // Each corner is a quarter of an ellipse.
            const corners = [_][3]f32{ .{ x + w - rx, y + ry, -0.25 }, .{ x + w - rx, y + h - ry, 0 }, .{ x + rx, y + h - ry, 0.25 }, .{ x + rx, y + ry, 0.5 } };
            const n: usize = steps(@max(rx, ry) * m.scale(), 2, 3, 64);
            for (corners) |c| {
                for (0..n + 1) |i| {
                    const t = (c[2] + 0.25 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n))) * std.math.tau;
                    try out.pts.append(gpa, m.apply(.{ .x = c[0] + rx * @cos(t), .y = c[1] + ry * @sin(t) }));
                }
            }
        }
        try out.finish(gpa, true);
        return true;
    }
    if (eql(u8, name, "circle") or eql(u8, name, "ellipse")) {
        const cx = attrNum(attrs, "cx");
        const cy = attrNum(attrs, "cy");
        const rx = if (name[0] == 'c') attrNum(attrs, "r") else attrNum(attrs, "rx");
        const ry = if (name[0] == 'c') rx else attrNum(attrs, "ry");
        if (!(rx > 0 and ry > 0)) return false;
        const n: usize = steps(@max(rx, ry) * m.scale() * 1.5, 12, 12, 720);
        for (0..n) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)) * std.math.tau;
            try out.pts.append(gpa, m.apply(.{ .x = cx + rx * @cos(t), .y = cy + ry * @sin(t) }));
        }
        try out.finish(gpa, true);
        return true;
    }
    if (eql(u8, name, "line")) {
        try out.pts.append(gpa, m.apply(.{ .x = attrNum(attrs, "x1"), .y = attrNum(attrs, "y1") }));
        try out.pts.append(gpa, m.apply(.{ .x = attrNum(attrs, "x2"), .y = attrNum(attrs, "y2") }));
        try out.finish(gpa, false);
        return true;
    }
    if (eql(u8, name, "polyline") or eql(u8, name, "polygon")) {
        const v = try numberList(gpa, attrs.get("points") orelse return false);
        defer gpa.free(v);
        const n = v.len / 2;
        if (n < 2) return false;
        for (0..n) |k| try out.pts.append(gpa, m.apply(.{ .x = v[2 * k], .y = v[2 * k + 1] }));
        try out.finish(gpa, name[4] == 'g');
        return true;
    }
    return false;
}

/// Draws a shape with its style.
fn draw(r: *Raster, gpa: std.mem.Allocator, path: *const Path, st: Style) !void {
    if (path.pts.items.len == 0) return;
    if (st.fill == .color) {
        try r.fill(gpa, path.pts.items, path.ends.items, st.rule);
        r.paint(st.fill.color, st.fill_opacity * st.opacity);
    }
    if (st.stroke == .color) {
        const scale = st.m.scale();
        var cut: Path = .{};
        defer cut.deinit(gpa);
        const line = blk: {
            if (st.dash.len == 0) break :blk path;
            var pattern = Pattern.init(st.dash, scale, st.cap) orelse break :blk path;
            const offset = @as(f64, st.dash_offset) * scale;
            break :blk if (try dashes(r, gpa, path, &pattern, offset, st.stroke_width * scale, &cut)) &cut else path;
        };
        try strokeCover(r, gpa, line, st.stroke_width * scale, st.cap, st.join);
        r.paint(st.stroke.color, st.stroke_opacity * st.opacity);
    }
}

/// Reads the next tag. Gives null at the end of the text.
fn nextTag(p: *Parser, attrs: *Attrs) Error!?struct { name: []const u8, close: bool, empty: bool } {
    const t = p.text;
    while (true) {
        const lt = std.mem.indexOfScalarPos(u8, t, p.i, '<') orelse return null;
        p.i = lt + 1;
        if (std.mem.startsWith(u8, t[p.i..], "!--")) {
            p.i = (std.mem.indexOfPos(u8, t, p.i, "-->") orelse return error.BadImage) + 3;
            continue;
        }
        if (p.i < t.len and (t[p.i] == '?' or t[p.i] == '!')) {
            p.i = (std.mem.indexOfScalarPos(u8, t, p.i, '>') orelse return error.BadImage) + 1;
            continue;
        }
        const close = p.i < t.len and t[p.i] == '/';
        if (close) p.i += 1;
        const start = p.i;
        while (p.i < t.len and !std.ascii.isWhitespace(t[p.i]) and t[p.i] != '>' and t[p.i] != '/') p.i += 1;
        var name = t[start..p.i];
        if (std.mem.indexOfScalar(u8, name, ':')) |c| name = name[c + 1 ..];
        attrs.n = 0;
        while (true) {
            while (p.i < t.len and std.ascii.isWhitespace(t[p.i])) p.i += 1;
            if (p.i >= t.len) return error.BadImage;
            if (t[p.i] == '>') {
                p.i += 1;
                return .{ .name = name, .close = close, .empty = false };
            }
            if (t[p.i] == '/') {
                p.i = (std.mem.indexOfScalarPos(u8, t, p.i, '>') orelse return error.BadImage) + 1;
                return .{ .name = name, .close = close, .empty = true };
            }
            const ks = p.i;
            while (p.i < t.len and t[p.i] != '=' and !std.ascii.isWhitespace(t[p.i]) and t[p.i] != '>') p.i += 1;
            const key = t[ks..p.i];
            while (p.i < t.len and std.ascii.isWhitespace(t[p.i])) p.i += 1;
            if (p.i >= t.len or t[p.i] != '=') continue;
            p.i += 1;
            while (p.i < t.len and std.ascii.isWhitespace(t[p.i])) p.i += 1;
            if (p.i >= t.len or (t[p.i] != '"' and t[p.i] != '\'')) return error.BadImage;
            const q = t[p.i];
            const vs = p.i + 1;
            const ve = std.mem.indexOfScalarPos(u8, t, vs, q) orelse return error.BadImage;
            p.i = ve + 1;
            if (attrs.n < attrs.names.len) {
                attrs.names[attrs.n] = key;
                attrs.values[attrs.n] = t[vs..ve];
                attrs.n += 1;
            }
        }
    }
}

/// The image of the SVG text `bytes`. The caller frees `pixels` with `gpa`.
/// The size of a document and the transform of its root: the `viewBox`
/// to the size, centered, at the scale 1.
pub const Root = struct { width: f32, height: f32, m: Mat };

/// Walks the elements of a document in order, with the style of each
/// (its own and its parents'), for a reader of the shapes. `take` gets
/// each element that is not `svg` or `g`, and gives true when it used
/// it; an element with children that it did not use is skipped with
/// them, as `decode` skips them.
/// Calls `each` for each tag of the document, open or close, with its
/// name with no prefix and its attributes, and the properties of its
/// `style` attribute as attributes too.
pub fn scan(gpa: std.mem.Allocator, bytes: []const u8, ctx: anytype, comptime each: fn (@TypeOf(ctx), []const u8, bool, bool, *const Attrs) anyerror!void) !void {
    var p: Parser = .{ .gpa = gpa, .text = bytes, .dpi = 96 };
    defer p.deinit();
    var attrs: Attrs = .{};
    while (true) {
        const before = p.i;
        const tag = (try nextTag(&p, &attrs)) orelse break;
        attrs.start = std.mem.lastIndexOfScalar(u8, p.text[before..p.i], '<').? + before;
        attrs.end = p.i;
        if (attrs.get("style")) |css| {
            var it = std.mem.splitScalar(u8, css, ';');
            while (it.next()) |decl| {
                if (attrs.n == attrs.names.len) break;
                const colon = std.mem.indexOfScalar(u8, decl, ':') orelse continue;
                attrs.names[attrs.n] = std.mem.trim(u8, decl[0..colon], " \t\r\n");
                attrs.values[attrs.n] = std.mem.trim(u8, decl[colon + 1 ..], " \t\r\n");
                attrs.n += 1;
            }
        }
        try each(ctx, tag.name, tag.close, tag.empty, &attrs);
    }
}

/// The matrix of a `transform` attribute.
pub fn transformAttr(s: []const u8) Mat {
    return transformOf(s);
}

pub fn walk(gpa: std.mem.Allocator, bytes: []const u8, dpi: f32, ctx: anytype, comptime take: fn (@TypeOf(ctx), []const u8, *const Attrs, Style) anyerror!bool) !Root {
    var p: Parser = .{ .gpa = gpa, .text = bytes, .dpi = dpi };
    defer p.deinit();
    var attrs: Attrs = .{};
    while (true) {
        const tag = (try nextTag(&p, &attrs)) orelse return error.BadImage;
        if (!tag.close and std.mem.eql(u8, tag.name, "svg")) break;
    }
    var vb: [4]f32 = undefined;
    const has_vb = if (attrs.get("viewBox")) |v| numbers(v, &vb) == 4 and vb[2] > 0 and vb[3] > 0 else false;
    var w0 = if (attrs.get("width")) |v| length(v, dpi) else null;
    var h0 = if (attrs.get("height")) |v| length(v, dpi) else null;
    if (w0 == null and h0 == null and has_vb) {
        w0 = vb[2];
        h0 = vb[3];
    } else if (w0 == null and has_vb) {
        w0 = h0.? * vb[2] / vb[3];
    } else if (h0 == null and has_vb) {
        h0 = w0.? * vb[3] / vb[2];
    }
    const bw = w0 orelse 100;
    const bh = h0 orelse 100;
    if (!(bw > 0 and bh > 0)) return error.BadImage;
    var root: Mat = .{};
    if (has_vb) {
        const s = @min(bw / vb[2], bh / vb[3]);
        root = .{ .a = s, .d = s, .e = (bw - vb[2] * s) / 2 - vb[0] * s, .f = (bh - vb[3] * s) / 2 - vb[1] * s };
    }
    var top = styleOf(.{}, &attrs);
    top.m = top.m.then(root);
    try walkBody(&p, top, ctx, take);
    return .{ .width = bw, .height = bh, .m = root };
}

/// The walk of `walk` over a part of a document, such as the element of
/// a `use`, under the style `top`.
pub fn walkFragment(gpa: std.mem.Allocator, bytes: []const u8, top: Style, ctx: anytype, comptime take: fn (@TypeOf(ctx), []const u8, *const Attrs, Style) anyerror!bool) !void {
    var p: Parser = .{ .gpa = gpa, .text = bytes, .dpi = 96 };
    defer p.deinit();
    try walkBody(&p, top, ctx, take);
}

fn walkBody(p: *Parser, top: Style, ctx: anytype, comptime take: fn (@TypeOf(ctx), []const u8, *const Attrs, Style) anyerror!bool) !void {
    const gpa = p.gpa;
    var attrs: Attrs = .{};
    try p.stack.append(gpa, top);
    while (try nextTag(p, &attrs)) |tag| {
        if (tag.close) {
            if (p.skip > 0) {
                p.skip -= 1;
                continue;
            }
            if (p.stack.items.len > 1) _ = p.stack.pop();
            if (std.mem.eql(u8, tag.name, "svg") and p.stack.items.len <= 1) break;
            continue;
        }
        if (p.skip > 0) {
            if (!tag.empty) p.skip += 1;
            continue;
        }
        const parent = p.stack.items[p.stack.items.len - 1];
        if (std.mem.eql(u8, tag.name, "g") or std.mem.eql(u8, tag.name, "svg")) {
            if (!tag.empty) try p.stack.append(gpa, styleOf(parent, &attrs));
            continue;
        }
        attrs.body = "";
        if (!tag.empty and std.mem.eql(u8, tag.name, "text")) {
            if (std.mem.indexOfPos(u8, p.text, p.i, "</text")) |end| attrs.body = p.text[p.i..end];
        }
        const st = styleOf(parent, &attrs);
        const used = try take(ctx, tag.name, &attrs, st);
        // The end tag of a used element takes its style off the stack.
        if (!tag.empty) {
            if (used) try p.stack.append(gpa, st) else p.skip = 1;
        }
    }
}

pub fn decode(gpa: std.mem.Allocator, bytes: []const u8, opts: Options) Error!Image {
    var p: Parser = .{ .gpa = gpa, .text = bytes, .dpi = opts.dpi };
    defer p.deinit();
    var attrs: Attrs = .{};
    // The root.
    while (true) {
        const tag = (try nextTag(&p, &attrs)) orelse return error.BadImage;
        if (!tag.close and std.mem.eql(u8, tag.name, "svg")) break;
    }
    var vb: [4]f32 = undefined;
    const has_vb = if (attrs.get("viewBox")) |v| numbers(v, &vb) == 4 and vb[2] > 0 and vb[3] > 0 else false;
    var w0 = if (attrs.get("width")) |v| length(v, opts.dpi) else null;
    var h0 = if (attrs.get("height")) |v| length(v, opts.dpi) else null;
    if (w0 == null and h0 == null and has_vb) {
        w0 = vb[2];
        h0 = vb[3];
    } else if (w0 == null and has_vb) {
        w0 = h0.? * vb[2] / vb[3];
    } else if (h0 == null and has_vb) {
        h0 = w0.? * vb[3] / vb[2];
    }
    const bw = w0 orelse 100;
    const bh = h0 orelse 100;
    if (!(bw > 0 and bh > 0)) return error.BadImage;
    var k = opts.scale;
    if (opts.scale_to_width) |sw| k = @as(f32, @floatFromInt(sw)) / bw else if (opts.scale_to_height) |sh| k = @as(f32, @floatFromInt(sh)) / bh;
    if (!(k > 0)) return error.BadImage;
    // A part of a pixel takes a whole pixel, as in Tk 9.1 (14 at 0.8 is
    // 12). The tolerance keeps an exact size such as 30 at 0.8 at 24.
    const fw = @max(1, @ceil(bw * k - 1e-3));
    const fh = @max(1, @ceil(bh * k - 1e-3));
    if (!(fw >= 1 and fh >= 1 and fw <= max_side and fh <= max_side)) return error.BadImage;
    const w: usize = @intFromFloat(fw);
    const h: usize = @intFromFloat(fh);
    // The transform of the root: the viewBox to the image, centered.
    var root: Mat = .{ .a = k, .d = k };
    if (has_vb) {
        const s = @min(fw / vb[2], fh / vb[3]);
        root = .{ .a = s, .d = s, .e = (fw - vb[2] * s) / 2 - vb[0] * s, .f = (fh - vb[3] * s) / 2 - vb[1] * s };
    }

    const n = w * h;
    const px = try gpa.alloc(f32, n * 4);
    defer gpa.free(px);
    @memset(px, 0);
    const cov = try gpa.alloc(f32, n);
    defer gpa.free(cov);
    @memset(cov, 0);
    const spans = try gpa.alloc(Raster.Cols, h);
    defer gpa.free(spans);
    @memset(spans, .{});
    const row = try gpa.alloc(f32, w);
    defer gpa.free(row);
    @memset(row, 0);
    var r: Raster = .{ .w = w, .h = h, .px = px, .cov = cov, .spans = spans, .row = row, .budget = .{ .left = opts.work } };
    defer r.deinit(gpa);

    var top = styleOf(.{}, &attrs);
    top.m = top.m.then(root);
    try p.stack.append(gpa, top);
    var path: Path = .{};
    defer path.deinit(gpa);
    while (try nextTag(&p, &attrs)) |tag| {
        if (tag.close) {
            if (p.skip > 0) {
                p.skip -= 1;
                continue;
            }
            if (p.stack.items.len > 1) _ = p.stack.pop();
            if (std.mem.eql(u8, tag.name, "svg") and p.stack.items.len <= 1) break;
            continue;
        }
        if (p.skip > 0) {
            if (!tag.empty) p.skip += 1;
            continue;
        }
        const parent = p.stack.items[p.stack.items.len - 1];
        const container = std.mem.eql(u8, tag.name, "g") or std.mem.eql(u8, tag.name, "svg");
        if (container) {
            if (!tag.empty) try p.stack.append(gpa, styleOf(parent, &attrs));
            continue;
        }
        const st = styleOf(parent, &attrs);
        path.pts.clearRetainingCapacity();
        path.ends.clearRetainingCapacity();
        path.closed.clearRetainingCapacity();
        const drawn = shape(gpa, &path, tag.name, &attrs, st.m) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.BadImage,
        };
        if (drawn) try draw(&r, gpa, &path, st);
        // An element with children that the reader does not draw, such
        // as defs or text, is skipped with them. The end tag of a drawn
        // shape takes its style off the stack.
        if (!tag.empty) {
            if (drawn) try p.stack.append(gpa, st) else p.skip = 1;
        }
    }

    const out = try gpa.alloc(u8, n * 4);
    for (0..n) |i| {
        const q = px[i * 4 ..][0..4];
        const a = q[3];
        for (0..3) |j| {
            const c = if (a > 0) q[j] / a else 0;
            out[i * 4 + j] = @intFromFloat(@round(std.math.clamp(c, 0, 1) * 255));
        }
        out[i * 4 + 3] = @intFromFloat(@round(std.math.clamp(a, 0, 1) * 255));
    }
    return .{ .width = @intCast(w), .height = @intCast(h), .pixels = out };
}

// ---- Tests ----

fn at(img: Image, x: usize, y: usize) [4]u8 {
    return img.pixels[(y * img.width + x) * 4 ..][0..4].*;
}

test "svg: a huge radius, a huge path, and a huge transform decode with no trap" {
    const gpa = std.testing.allocator;
    const docs = [_][]const u8{
        \\<svg width="10" height="10"><circle r="1e999" fill="red"/></svg>
        ,
        \\<svg width="10" height="10"><circle r="3e38" fill="red"/></svg>
        ,
        \\<svg width="10" height="10"><ellipse rx="3e38" ry="1" fill="red"/></svg>
        ,
        \\<svg width="10" height="10"><rect width="5" height="5" rx="3e38" fill="red"/></svg>
        ,
        \\<svg width="10" height="10"><path d="M0 0 C 3e38 3e38 -3e38 3e38 1 1 A 3e38 3e38 0 1 1 5 5 Z" fill="red"/></svg>
        ,
        \\<svg width="10" height="10"><g transform="scale(3e38)"><circle r="3e38" fill="red"/></g></svg>
        ,
    };
    for (docs) |d| {
        if (decode(gpa, d, .{})) |img| gpa.free(img.pixels) else |_| {}
    }
}

test "svg: a rect, a circle, and the size" {
    const gpa = std.testing.allocator;
    const img = try decode(gpa,
        \\<?xml version="1.0"?>
        \\<!-- a comment -->
        \\<svg width="16" height="8" xmlns="http://www.w3.org/2000/svg">
        \\  <rect x="0" y="0" width="8" height="8" fill="#ff0000"/>
        \\  <circle cx="12" cy="4" r="3" fill="blue"/>
        \\</svg>
    , .{});
    defer gpa.free(img.pixels);
    try std.testing.expectEqual(@as(u32, 16), img.width);
    try std.testing.expectEqual(@as(u32, 8), img.height);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 3, 3));
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255, 255 }, &at(img, 12, 4));
    try std.testing.expectEqual(@as(u8, 0), at(img, 15, 0)[3]);
    // The edge of the circle is part covered.
    const edge = at(img, 9, 4)[3];
    try std.testing.expect(edge > 0 and edge < 255);
}

test "svg: -scale, -scaletowidth, and the viewBox" {
    const gpa = std.testing.allocator;
    const text = "<svg width='10' height='5' viewBox='0 0 20 10'><rect width='10' height='10' fill='#0f0'/></svg>";
    const a = try decode(gpa, text, .{ .scale = 2 });
    defer gpa.free(a.pixels);
    try std.testing.expectEqual(@as(u32, 20), a.width);
    try std.testing.expectEqual(@as(u32, 10), a.height);
    // The rect fills the left half of the viewBox.
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255 }, &at(a, 4, 5));
    try std.testing.expectEqual(@as(u8, 0), at(a, 15, 5)[3]);
    const b = try decode(gpa, text, .{ .scale_to_width = 40 });
    defer gpa.free(b.pixels);
    try std.testing.expectEqual(@as(u32, 40), b.width);
    try std.testing.expectEqual(@as(u32, 20), b.height);
}

test "svg: a path with a hole, a stroke with round ends, and a group" {
    const gpa = std.testing.allocator;
    // The inner square winds the other way: a hole by the nonzero rule.
    const img = try decode(gpa,
        \\<svg width="16" height="16">
        \\  <g fill="#000" stroke="none">
        \\    <path d="m1 1h14v14h-14z m4 4v6h6v-6z"/>
        \\  </g>
        \\  <path d="M2 14 L14 14" stroke="#fff" stroke-width="2" stroke-linecap="round" fill="none"/>
        \\</svg>
    , .{});
    defer gpa.free(img.pixels);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, &at(img, 2, 3));
    try std.testing.expectEqual(@as(u8, 0), at(img, 7, 7)[3]);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, &at(img, 8, 14));
}

test "svg: a shape with an end tag keeps the style of its group for the next shapes" {
    const gpa = std.testing.allocator;
    const img = try decode(gpa,
        \\<svg width="20" height="20"><g fill="red" transform="translate(5 5)">
        \\  <rect width="5" height="5"><title>a <b>bold</b> name</title></rect>
        \\  <rect x="6" width="5" height="5"></rect>
        \\</g><rect y="15" width="5" height="5"></rect></svg>
    , .{});
    defer gpa.free(img.pixels);
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 7, 7));
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 13, 7));
    try std.testing.expectEqual(@as(u8, 0), at(img, 7, 2)[3]);
    // The shape after the group has the default style.
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, &at(img, 2, 17));
}

test "svg: a polygon of 3,000 points, and a path that goes on after z" {
    const gpa = std.testing.allocator;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    try text.appendSlice(gpa, "<svg width='100' height='100'><polygon fill='red' points='");
    for (0..3000) |k| {
        const a = @as(f32, @floatFromInt(k)) * std.math.tau / 3000;
        try text.print(gpa, "{d:.4},{d:.4} ", .{ 50 + 40 * @cos(a), 50 + 40 * @sin(a) });
    }
    try text.appendSlice(gpa, "'/></svg>");
    const c = try decode(gpa, text.items, .{});
    defer gpa.free(c.pixels);
    // The points past 2048 are on the upper right of the circle.
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(c, 75, 30));
    for ([_][]const u8{ "h-5v-5h5z", "l-5 0 0-5 5 0z", "H5V5H10z", "M10 10h-5v-5h5z" }) |rest| {
        const d = try std.fmt.allocPrint(gpa, "<svg width='20' height='20'><path fill='red' d='M10 10h5v5h-5z{s}'/></svg>", .{rest});
        defer gpa.free(d);
        const img = try decode(gpa, d, .{});
        defer gpa.free(img.pixels);
        try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 9, 8));
        try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 6, 6));
        try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, &at(img, 12, 12));
        try std.testing.expectEqual(@as(u8, 0), at(img, 12, 8)[3]);
    }
}

test "svg: a list of numbers with the shortest numbers fits" {
    const gpa = std.testing.allocator;
    for ([_]struct { []const u8, usize }{ .{ "", 0 }, .{ "1", 1 }, .{ "1 2", 2 }, .{ "1-2-3", 3 }, .{ "1.5.5.5", 3 }, .{ ".1.2", 2 } }) |c| {
        const v = try numberList(gpa, c[0]);
        defer gpa.free(v);
        try std.testing.expectEqual(c[1], v.len);
    }
}

test "svg: transforms, opacity, arcs, and the errors" {
    const gpa = std.testing.allocator;
    const img = try decode(gpa,
        \\<svg width="20" height="20">
        \\  <g transform="translate(10 10) scale(2)">
        \\    <rect x="-2" y="-2" width="4" height="4" fill="red" opacity="0.5"/>
        \\  </g>
        \\  <path d="M0 20 A 5 5 0 0 1 10 20 Z" fill="black"/>
        \\</svg>
    , .{});
    defer gpa.free(img.pixels);
    const c = at(img, 10, 10);
    try std.testing.expectEqual(@as(u8, 255), c[0]);
    try std.testing.expect(c[3] > 120 and c[3] < 135);
    try std.testing.expectEqual(@as(u8, 255), at(img, 5, 17)[3]);
    try std.testing.expectError(error.BadImage, decode(gpa, "<svg width='4' height='4'><path d='Q'/></svg>", .{}));
    try std.testing.expectError(error.BadImage, decode(gpa, "<html></html>", .{}));
    try std.testing.expect(isSvg("<?xml version='1.0'?><svg/>"));
    try std.testing.expect(!isSvg("\x89PNG"));
}
