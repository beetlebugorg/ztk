//! Shapes that the quad form has no kind for: polygons, strokes, and
//! ellipses. A shape is a list of closed contours in device pixels. The
//! rasterizer has 4 sample lines in each row of pixels. On each line the
//! crossings of the edges give the spans inside the shape by the nonzero
//! winding rule. Each pixel has 4 sample points on each line, so the
//! coverage of a pixel is from 0 to 16. Each run of pixels with the same coverage in a row is one
//! box quad with the color at that alpha, so the scene keeps one quad
//! form and the CPU and GPU renderers need no new kind. Section D4 of the
//! plan has the reason. A stroke is the union of one quad for each
//! segment and a disc at each joint.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const scene = @import("scene.zig");
const draw = @import("draw/draw.zig");
const pathdata = @import("draw/pathdata.zig");

pub const Pt = struct { x: f32, y: f32 };

/// How a fill counts the contours of a shape. `union` turns each contour
/// the same way, so the shape is the union of its contours: a stroke
/// made of many pieces. `nonzero` and `evenodd` are the rules of SVG: a
/// point is inside when the winding number of the contours as given is
/// not 0, or is odd (ztk#1252).
pub const Rule = enum { @"union", nonzero, evenodd };

/// A shape: the points of its contours, and the end index of each contour.
pub const Shape = struct {
    pts: std.ArrayListUnmanaged(Pt) = .empty,
    ends: std.ArrayListUnmanaged(u32) = .empty,
    rule: Rule = .@"union",
    /// Keeps only the part of the shape in another shape, or out of it: an
    /// inside or an outside stroke of the canvas (ztk#1256).
    within: ?Within = null,

    pub const Within = struct { shape: *const Shape, outside: bool };

    pub fn deinit(s: *Shape, gpa: std.mem.Allocator) void {
        s.pts.deinit(gpa);
        s.ends.deinit(gpa);
    }

    pub fn contour(s: *Shape, gpa: std.mem.Allocator, pts: []const Pt) !void {
        if (pts.len < 3) return;
        try s.pts.appendSlice(gpa, pts);
        try s.ends.append(gpa, @intCast(s.pts.items.len));
    }

    /// An ellipse as a polygon with enough points for its size.
    pub fn ellipse(s: *Shape, gpa: std.mem.Allocator, cx: f32, cy: f32, rx: f32, ry: f32) !void {
        const r = @max(@abs(rx), @abs(ry));
        const n: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(r * 1.5))) + 8, 12, 720);
        for (0..n) |i| {
            const a = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)) * std.math.tau;
            try s.pts.append(gpa, .{ .x = cx + rx * @cos(a), .y = cy + ry * @sin(a) });
        }
        try s.ends.append(gpa, @intCast(s.pts.items.len));
    }

    /// A band of a circle with the center (cx, cy): the ring between the
    /// radii `r` and `r - wd`, from the angle `start` over `sweep`, in
    /// radians clockwise from 12 o'clock on a screen with y down. A sweep
    /// of a full turn gives the whole ring: one contour with a seam of no
    /// area. It needs no widget, so the status strip of TclOS draws its
    /// ring with it too (#2447).
    pub fn arc(s: *Shape, gpa: std.mem.Allocator, cx: f32, cy: f32, r: f32, wd: f32, start: f32, sweep: f32) !void {
        const sw = std.math.clamp(sweep, -std.math.tau, std.math.tau);
        if (r <= 0 or wd <= 0 or sw == 0) return;
        const ri = @max(r - wd, 0);
        const n: usize = std.math.clamp(@as(usize, @intFromFloat(@ceil(r * 1.5 * @abs(sw) / std.math.tau))) + 4, 4, 720);
        for (0..n + 1) |i| {
            const a = start + sw * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            try s.pts.append(gpa, .{ .x = cx + r * @sin(a), .y = cy - r * @cos(a) });
        }
        var i: usize = n + 1;
        while (i > 0) {
            i -= 1;
            const a = start + sw * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            try s.pts.append(gpa, .{ .x = cx + ri * @sin(a), .y = cy - ri * @cos(a) });
        }
        try s.ends.append(gpa, @intCast(s.pts.items.len));
    }

    /// A line of width `wd` through the points, with round joints and ends when `round` is set.
    pub fn stroke(s: *Shape, gpa: std.mem.Allocator, pts: []const Pt, wd: f32, round: bool) !void {
        const h = wd / 2;
        for (pts[0..pts.len -| 1], 1..) |p, i| {
            const q = pts[i];
            const dx = q.x - p.x;
            const dy = q.y - p.y;
            const len = @sqrt(dx * dx + dy * dy);
            if (len == 0) continue;
            const nx = -dy / len * h;
            const ny = dx / len * h;
            try s.contour(gpa, &.{ .{ .x = p.x + nx, .y = p.y + ny }, .{ .x = q.x + nx, .y = q.y + ny }, .{ .x = q.x - nx, .y = q.y - ny }, .{ .x = p.x - nx, .y = p.y - ny } });
        }
        if (round) for (pts) |p| try s.ellipse(gpa, p.x, p.y, h, h);
    }
};

/// Appends the triangles of the shape to `mesh` (the drawing API,
/// docs/dev/drawing-api.md, step 6). A shape of the rule `union` fills
/// each contour by itself: the triangles of two contours can overlap, and
/// the renderers count the coverage of a pixel to 1 at most. The rules
/// `nonzero` and `evenodd` fill the contours together by the even-odd
/// depth of each ring (`draw.fillRings`).
pub fn mesh(gpa: std.mem.Allocator, s: *const Shape, out: *draw.Mesh) !void {
    if (s.within) |wi| return meshWithin(gpa, s, wi, out);
    var pts: std.ArrayListUnmanaged(pathdata.P) = .empty;
    defer pts.deinit(gpa);
    try pts.ensureTotalCapacity(gpa, s.pts.items.len);
    for (s.pts.items) |p| pts.appendAssumeCapacity(.{ p.x, p.y });
    var rings: std.ArrayListUnmanaged([]const pathdata.P) = .empty;
    defer rings.deinit(gpa);
    var start: u32 = 0;
    for (s.ends.items) |end| {
        if (end - start >= 3) try rings.append(gpa, pts.items[start..end]);
        start = end;
    }
    switch (s.rule) {
        .@"union" => for (rings.items) |r| try draw.fillRings(gpa, &.{r}, out),
        // Nonzero: the rings can overlap and wind the same way, so the
        // sweep counts the winding (draw/sweep.zig).
        .nonzero => try @import("draw/sweep.zig").fill(gpa, rings.items, .nonzero, &out.verts, &out.indices),
        .evenodd => try draw.fillRings(gpa, rings.items, out),
    }
}

/// The mesh of a shape with `within`: the sweep of the two shapes.
fn meshWithin(gpa: std.mem.Allocator, s: *const Shape, wi: Shape.Within, out: *draw.Mesh) !void {
    const sweep = @import("draw/sweep.zig");
    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try sweep.fillJoined(gpa, &.{
        try ringSet(a, s),
        .{ .rings = (try ringSet(a, wi.shape)).rings, .rule = if (wi.shape.rule == .nonzero) .nonzero else .evenodd, .outside = wi.outside },
    }, &out.verts, &out.indices);
}

/// The contours of a shape as rings of the sweep. The contours of the
/// rule `union` all turn the same way, so the nonzero rule joins them.
fn ringSet(a: std.mem.Allocator, s: *const Shape) !@import("draw/sweep.zig").Set {
    var rings: std.ArrayListUnmanaged([]const pathdata.P) = .empty;
    var start: u32 = 0;
    for (s.ends.items) |end| {
        const c = s.pts.items[start..end];
        start = end;
        const ring = try a.alloc(pathdata.P, c.len);
        var area: f64 = 0;
        for (c, ring, 0..) |p, *q, i| {
            q.* = .{ p.x, p.y };
            const n = c[(i + 1) % c.len];
            area += @as(f64, p.x) * n.y - @as(f64, n.x) * p.y;
        }
        if (s.rule == .@"union" and area < 0) std.mem.reverse(pathdata.P, ring);
        try rings.append(a, ring);
    }
    return .{ .rings = rings.items, .rule = if (s.rule == .evenodd) .evenodd else .nonzero };
}

/// Appends each triangle of `m`, which is in device pixels, as a contour.
pub fn addTriangles(gpa: std.mem.Allocator, s: *Shape, m: *const draw.Mesh) !void {
    const ix = m.indices.items;
    var i: usize = 0;
    while (i + 2 < ix.len) : (i += 3) {
        var tri: [3]Pt = undefined;
        for (&tri, ix[i..][0..3]) |*p, k| {
            const v = m.verts.items[k];
            p.* = .{ .x = v.x + v.ox + v.ex, .y = v.y + v.oy + v.ey };
        }
        try s.contour(gpa, &tri);
    }
}

/// True when a point is inside the shape: inside one of its contours
/// with the nonzero rule. The shape is the union of its contours, so the
/// pieces of a stroke do not cancel where they overlap.
pub fn inside(s: *const Shape, x: f32, y: f32) bool {
    var start: u32 = 0;
    for (s.ends.items) |end| {
        const c = s.pts.items[start..end];
        start = end;
        var wn: i32 = 0;
        for (c, 0..) |a, i| {
            const b = c[(i + 1) % c.len];
            if (a.y <= y) {
                if (b.y > y and (b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y) > 0) wn += 1;
            } else if (b.y <= y and (b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y) < 0) wn -= 1;
        }
        if (wn != 0) return true;
    }
    return false;
}

/// A crossing of a sample line. `idx` is the place of its edge in the
/// shape: two crossings at the same x keep the order of their edges.
const Cross = struct { x: f32, dir: i8, idx: u32 };

fn crossLess(_: void, a: Cross, b: Cross) bool {
    return a.x < b.x or (a.x == b.x and a.idx < b.idx);
}

/// An edge of a contour that a sample line can cross, with the sign of
/// its contour and its place in the shape.
const Edge = struct {
    a: Pt,
    b: Pt,
    y_min: f32,
    y_max: f32,
    sign: i8,
    idx: u32,

    fn first(_: void, x: Edge, y: Edge) bool {
        return x.y_min < y.y_min;
    }
};

/// Counts the sample points of each pixel in the span from `x0` to `x1`.
/// A row of pixels has 4 sample points in each pixel, at the quarters.
fn addSpan(cov: []u8, base: f32, x0: f32, x1: f32) void {
    const n: f32 = @floatFromInt(cov.len * 4);
    const j0: f32 = std.math.clamp(@ceil((x0 - base) * 4 - 0.5), 0, n);
    const j1: f32 = std.math.clamp(@ceil((x1 - base) * 4 - 0.5), 0, n);
    var j: usize = @intFromFloat(j0);
    const end: usize = @intFromFloat(j1);
    while (j < end) : (j += 1) cov[j / 4] += 1;
}

/// The coverage rows of a shape inside a clip, as box quads. The points
/// are device pixels. `color` is the color at full coverage. Each row has
/// 4 sample lines. On each line the crossings of the edges, with the
/// direction of each contour made the same, give the spans by the nonzero
/// rule, so the result is the union of the contours. A pixel has 4 by 4
/// sample points.
pub fn fill(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(scene.Quad), s: *const Shape, clip: [4]f32, color: [4]f32, opacity: f32) !void {
    return fillMasked(gpa, out, s, clip, color, opacity, null);
}

/// A pattern of one bit for each cell that a fill keeps, as a stipple of
/// Tk: rows of (w + 7) / 8 bytes, the lowest bit first. The pattern
/// repeats from the device point (ox, oy), and a cell is `cell` device
/// pixels on each side.
pub const Mask = struct {
    bits: []const u8,
    w: u32,
    h: u32,
    ox: f32 = 0,
    oy: f32 = 0,
    cell: f32 = 1,
    /// True when (ox, oy) is a point of the window, in logical pixels, and
    /// not of the space of the caller (`-offset #x,y` of a canvas item).
    window: bool = false,

    /// True for a device pixel that the pattern keeps.
    pub fn on(m: Mask, x: i32, y: i32) bool {
        if (m.w == 0 or m.h == 0) return true;
        const cx: i64 = @intFromFloat(@floor((@as(f32, @floatFromInt(x)) - m.ox) / m.cell));
        const cy: i64 = @intFromFloat(@floor((@as(f32, @floatFromInt(y)) - m.oy) / m.cell));
        const bx: usize = @intCast(@mod(cx, @as(i64, m.w)));
        const by: usize = @intCast(@mod(cy, @as(i64, m.h)));
        const stride = (m.w + 7) / 8;
        return (m.bits[by * stride + bx / 8] >> @intCast(bx % 8)) & 1 == 1;
    }
};

/// The color of each pixel of a fill: a gradient or a pattern
/// (ztk#1255). `at` gives the color at a device point. A run of pixels
/// with the same coverage splits into pieces of at most `step` pixels,
/// and each piece is one box quad with the color of its left edge and
/// the color of its right edge (`fill` and `fill2`, a level gradient),
/// so each renderer draws it with no new quad kind.
pub const Shader = struct {
    ctx: *const anyopaque,
    at: *const fn (ctx: *const anyopaque, x: f32, y: f32) [4]f32,
    step: u32 = 8,
};

/// `fill` with the colors of a shader.
pub fn fillShaded(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(scene.Quad), s: *const Shape, clip: [4]f32, shader: Shader, opacity: f32) !void {
    return fillCore(gpa, out, s, clip, .{ 1, 1, 1, 1 }, opacity, null, shader);
}

/// `fill` with a stipple: a pixel off in `mask` gets no quad.
pub fn fillMasked(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(scene.Quad), s: *const Shape, clip: [4]f32, color: [4]f32, opacity: f32, mask: ?Mask) !void {
    return fillCore(gpa, out, s, clip, color, opacity, mask, null);
}

fn fillCore(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(scene.Quad), s: *const Shape, clip: [4]f32, color: [4]f32, opacity: f32, mask: ?Mask, shader: ?Shader) !void {
    if (s.pts.items.len < 3 or color[3] == 0) return;
    if (s.within != null) {
        // The triangles of the kept part are a shape of the rule `union`.
        var m: draw.Mesh = .{};
        defer m.deinit(gpa);
        try mesh(gpa, s, &m);
        var kept: Shape = .{};
        defer kept.deinit(gpa);
        try addTriangles(gpa, &kept, &m);
        return fillCore(gpa, out, &kept, clip, color, opacity, mask, shader);
    }
    var x0: f32 = std.math.inf(f32);
    var y0: f32 = std.math.inf(f32);
    var x1: f32 = -std.math.inf(f32);
    var y1: f32 = -std.math.inf(f32);
    for (s.pts.items) |p| {
        x0 = @min(x0, p.x);
        y0 = @min(y0, p.y);
        x1 = @max(x1, p.x);
        y1 = @max(y1, p.y);
    }
    const cx0 = @max(@floor(x0), clip[0]);
    const cy0 = @max(@floor(y0), clip[1]);
    const cx1 = @min(@ceil(x1), clip[0] + clip[2]);
    const cy1 = @min(@ceil(y1), clip[1] + clip[3]);
    if (!(cx1 > cx0 and cy1 > cy0)) return;
    // A limit for a very large shape: 4096 by 4096 device pixels.
    const ix0: i32 = @intFromFloat(cx0);
    const iy0: i32 = @intFromFloat(cy0);
    const ix1: i32 = @min(@as(i32, @intFromFloat(cx1)), ix0 + 4096);
    const iy1: i32 = @min(@as(i32, @intFromFloat(cy1)), iy0 + 4096);
    const width: usize = @intCast(ix1 - ix0);
    const cov = try gpa.alloc(u8, width);
    defer gpa.free(cov);
    // The sign of each contour, so that each one turns the same way.
    const signs = try gpa.alloc(i8, s.ends.items.len);
    defer gpa.free(signs);
    var start: u32 = 0;
    for (s.ends.items, signs) |end, *sg| {
        const c = s.pts.items[start..end];
        start = end;
        var area: f32 = 0;
        for (c, 0..) |a, i| {
            const b = c[(i + 1) % c.len];
            area += a.x * b.y - b.x * a.y;
        }
        sg.* = if (s.rule != .@"union") 1 else if (area < 0) -1 else 1;
    }
    // The edges in the order of their first row. A sample line reads
    // only the edges that it can cross (the active ones): each edge
    // comes in at its first line and goes out after its last. With a
    // test of each edge for each line, a line of 20,000 points paid
    // 1,600 lines times 40,000 edges for each frame.
    const edges = try gpa.alloc(Edge, s.pts.items.len);
    defer gpa.free(edges);
    var edge_count: usize = 0;
    start = 0;
    for (s.ends.items, signs) |end, sg| {
        const c = s.pts.items[start..end];
        for (c, 0..) |a, i| {
            const b = c[(i + 1) % c.len];
            // A level edge, and an edge with a coordinate that is no
            // number, cross no line.
            if (!(a.y < b.y or b.y < a.y)) continue;
            edges[edge_count] = .{ .a = a, .b = b, .y_min = @min(a.y, b.y), .y_max = @max(a.y, b.y), .sign = sg, .idx = @intCast(start + i) };
            edge_count += 1;
        }
        start = end;
    }
    std.mem.sort(Edge, edges[0..edge_count], {}, Edge.first);
    var next_edge: usize = 0;
    var active: std.ArrayListUnmanaged(Edge) = .empty;
    defer active.deinit(gpa);
    var crosses: std.ArrayListUnmanaged(Cross) = .empty;
    defer crosses.deinit(gpa);
    const base: f32 = @floatFromInt(ix0);
    var y = iy0;
    while (y < iy1) : (y += 1) {
        @memset(cov, 0);
        var sub: u8 = 0;
        while (sub < 4) : (sub += 1) {
            const sy = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sub)) + 0.5) / 4;
            crosses.clearRetainingCapacity();
            while (next_edge < edge_count and edges[next_edge].y_min <= sy) : (next_edge += 1) {
                try active.append(gpa, edges[next_edge]);
            }
            var k: usize = 0;
            while (k < active.items.len) {
                const e = active.items[k];
                // The line is at or past the end of the edge: no later
                // line crosses it.
                if (!(e.y_max > sy)) {
                    _ = active.swapRemove(k);
                    continue;
                }
                k += 1;
                const a = e.a;
                const b = e.b;
                const up = a.y <= sy and b.y > sy;
                const x = a.x + (sy - a.y) * (b.x - a.x) / (b.y - a.y);
                try crosses.append(gpa, .{ .x = x, .dir = if (up) e.sign else -e.sign, .idx = e.idx });
            }
            std.mem.sort(Cross, crosses.items, {}, crossLess);
            var wn: i32 = 0;
            var span_x: f32 = 0;
            const odd = s.rule == .evenodd;
            for (crosses.items) |c| {
                const prev = wn;
                wn += c.dir;
                const was_in = if (odd) @mod(prev, 2) != 0 else prev != 0;
                const is_in = if (odd) @mod(wn, 2) != 0 else wn != 0;
                if (!was_in and is_in) span_x = c.x;
                if (was_in and !is_in) addSpan(cov, base, span_x, c.x);
            }
        }
        if (mask) |m| for (cov, 0..) |*v, i| {
            if (!m.on(ix0 + @as(i32, @intCast(i)), y)) v.* = 0;
        };
        // Each run of pixels with the same coverage in 16 levels is one quad.
        var run_start: usize = 0;
        var run_cov: u8 = 255;
        var x: usize = 0;
        while (x <= width) : (x += 1) {
            const level: u8 = if (x < width) cov[x] else 255;
            if (x == width or level != run_cov) {
                if (run_cov != 255 and run_cov > 0 and x > run_start) {
                    if (shader) |sh| {
                        const cv = @as(f32, @floatFromInt(run_cov)) / 16;
                        const fy = @as(f32, @floatFromInt(y)) + 0.5;
                        var xa = run_start;
                        while (xa < x) {
                            const xb = @min(x, xa + @max(sh.step, 1));
                            const l = base + @as(f32, @floatFromInt(xa));
                            const r = base + @as(f32, @floatFromInt(xb));
                            var c0 = sh.at(sh.ctx, l, fy);
                            var c1 = sh.at(sh.ctx, r, fy);
                            c0[3] *= cv;
                            c1[3] *= cv;
                            try out.append(gpa, .{
                                .rect = .{ l, @floatFromInt(y), r - l, 1 },
                                .clip = clip,
                                .radii = .{ 0, 0, 0, 0 },
                                .border = .{ 0, 0, 0, 0 },
                                .fill = c0,
                                .fill2 = c1,
                                .border_color = .{ 0, 0, 0, 0 },
                                .uv = .{ 0, 0, 0, 0 },
                                // A level gradient: from the left edge to the right edge.
                                .params = .{ 1, 0, 0, opacity },
                                .kind = @backingInt(scene.Kind.box),
                            });
                            xa = xb;
                        }
                    } else {
                        var c = color;
                        c[3] *= @as(f32, @floatFromInt(run_cov)) / 16;
                        try out.append(gpa, .{
                            .rect = .{ base + @as(f32, @floatFromInt(run_start)), @floatFromInt(y), @floatFromInt(x - run_start), 1 },
                            .clip = clip,
                            .radii = .{ 0, 0, 0, 0 },
                            .border = .{ 0, 0, 0, 0 },
                            .fill = c,
                            .fill2 = c,
                            .border_color = .{ 0, 0, 0, 0 },
                            .uv = .{ 0, 0, 0, 0 },
                            .params = .{ 0, 0, 0, opacity },
                            .kind = @backingInt(scene.Kind.box),
                        });
                    }
                }
                run_start = x;
                run_cov = level;
            }
        }
    }
}

const testing = std.testing;

test "path: a stroke within a shape and out of it" {
    const gpa = testing.allocator;
    const sq = [_]Pt{ .{ .x = 10, .y = 10 }, .{ .x = 30, .y = 10 }, .{ .x = 30, .y = 30 }, .{ .x = 10, .y = 30 } };
    var region: Shape = .{};
    defer region.deinit(gpa);
    try region.contour(gpa, &sq);
    // Bands of 6 pixels on the four sides, with their corners.
    var s: Shape = .{};
    defer s.deinit(gpa);
    for ([_][4]f32{ .{ 7, 7, 33, 13 }, .{ 7, 27, 33, 33 }, .{ 7, 7, 13, 33 }, .{ 27, 7, 33, 33 } }) |r| {
        try s.contour(gpa, &.{ .{ .x = r[0], .y = r[1] }, .{ .x = r[2], .y = r[1] }, .{ .x = r[2], .y = r[3] }, .{ .x = r[0], .y = r[3] } });
    }
    for ([_]bool{ false, true }) |outside| {
        s.within = .{ .shape = &region, .outside = outside };
        var out: std.ArrayListUnmanaged(scene.Quad) = .empty;
        defer out.deinit(gpa);
        try fill(gpa, &out, &s, .{ 0, 0, 40, 40 }, .{ 1, 0, 0, 1 }, 1);
        var area: f32 = 0;
        for (out.items) |q| {
            area += q.rect[2] * q.fill[3];
            const in = q.rect[0] >= 10 and q.rect[0] + q.rect[2] <= 30 and q.rect[1] >= 10 and q.rect[1] < 30;
            try testing.expectEqual(!outside, in);
        }
        // 20 by 20 less 14 by 14, and 26 by 26 less 20 by 20.
        try testing.expectEqual(@as(f32, if (outside) 276 else 204), area);
    }
}

test "path: a stipple keeps the pixels of its set bits" {
    var s: Shape = .{};
    defer s.deinit(testing.allocator);
    try s.contour(testing.allocator, &.{ .{ .x = 0, .y = 0 }, .{ .x = 4, .y = 0 }, .{ .x = 4, .y = 2 }, .{ .x = 0, .y = 2 } });
    var out: std.ArrayListUnmanaged(scene.Quad) = .empty;
    defer out.deinit(testing.allocator);
    // A checker of 2 by 2 bits: 1 and 0, then 0 and 1.
    const m: Mask = .{ .bits = &.{ 0b01, 0b10 }, .w = 2, .h = 2 };
    try fillMasked(testing.allocator, &out, &s, .{ 0, 0, 100, 100 }, .{ 1, 0, 0, 1 }, 1, m);
    // Row 0 keeps x 0 and 2, row 1 keeps x 1 and 3: 4 quads of 1 pixel.
    try testing.expectEqual(@as(usize, 4), out.items.len);
    for (out.items) |q| try testing.expectEqual(@as(f32, 1), q.rect[2]);
    try testing.expectEqual(@as(f32, 1), out.items[2].rect[0]);
    // The origin moves the pattern by one cell.
    out.clearRetainingCapacity();
    try fillMasked(testing.allocator, &out, &s, .{ 0, 0, 100, 100 }, .{ 1, 0, 0, 1 }, 1, .{ .bits = m.bits, .w = 2, .h = 2, .ox = 1 });
    try testing.expectEqual(@as(f32, 1), out.items[0].rect[0]);
}

test "path: a square covers its pixels in full and its edge in part" {
    var s: Shape = .{};
    defer s.deinit(testing.allocator);
    try s.contour(testing.allocator, &.{ .{ .x = 1, .y = 1 }, .{ .x = 5, .y = 1 }, .{ .x = 5, .y = 4.5 }, .{ .x = 1, .y = 4.5 } });
    var q: std.ArrayListUnmanaged(scene.Quad) = .empty;
    defer q.deinit(testing.allocator);
    try fill(testing.allocator, &q, &s, .{ 0, 0, 10, 10 }, .{ 1, 0, 0, 1 }, 1);
    // Rows 1, 2, 3 are full; row 4 is half.
    try testing.expectEqual(@as(usize, 4), q.items.len);
    try testing.expectEqual(@as(f32, 4), q.items[0].rect[2]);
    try testing.expectEqual(@as(f32, 1), q.items[0].fill[3]);
    try testing.expectEqual(@as(f32, 0.5), q.items[3].fill[3]);
}

test "path: the even-odd rule and the nonzero rule make a hole" {
    for ([_]Rule{ .evenodd, .nonzero }) |rule| {
        var s: Shape = .{ .rule = rule };
        defer s.deinit(testing.allocator);
        try s.contour(testing.allocator, &.{ .{ .x = 0, .y = 0 }, .{ .x = 9, .y = 0 }, .{ .x = 9, .y = 9 }, .{ .x = 0, .y = 9 } });
        // The inner square turns the other way for nonzero, the same way for even-odd.
        if (rule == .nonzero)
            try s.contour(testing.allocator, &.{ .{ .x = 3, .y = 3 }, .{ .x = 3, .y = 6 }, .{ .x = 6, .y = 6 }, .{ .x = 6, .y = 3 } })
        else
            try s.contour(testing.allocator, &.{ .{ .x = 3, .y = 3 }, .{ .x = 6, .y = 3 }, .{ .x = 6, .y = 6 }, .{ .x = 3, .y = 6 } });
        var q: std.ArrayListUnmanaged(scene.Quad) = .empty;
        defer q.deinit(testing.allocator);
        try fill(testing.allocator, &q, &s, .{ 0, 0, 10, 10 }, .{ 1, 0, 0, 1 }, 1);
        // Row 4 has the hole from x 3 to 6: two quads.
        var row4: usize = 0;
        for (q.items) |x| if (x.rect[1] == 4) {
            row4 += 1;
        };
        try testing.expectEqual(@as(usize, 2), row4);
    }
}

test "path: two contours that overlap with opposite turns are a union" {
    var s: Shape = .{};
    defer s.deinit(testing.allocator);
    try s.contour(testing.allocator, &.{ .{ .x = 0, .y = 0 }, .{ .x = 9, .y = 0 }, .{ .x = 9, .y = 9 }, .{ .x = 0, .y = 9 } });
    try s.contour(testing.allocator, &.{ .{ .x = 3, .y = 3 }, .{ .x = 3, .y = 6 }, .{ .x = 6, .y = 6 }, .{ .x = 6, .y = 3 } });
    try testing.expect(inside(&s, 4.5, 4.5));
    try testing.expect(inside(&s, 1.5, 4.5));
    try testing.expect(!inside(&s, 9.5, 4.5));
}

/// The fill with a test of each edge for each sample line, as `fill` was
/// before the table of active edges. The tests compare the two.
fn fillAllEdges(gpa: std.mem.Allocator, s: *const Shape, clip: [4]f32, cov_out: *std.ArrayListUnmanaged(u8)) !void {
    var x0: f32 = std.math.inf(f32);
    var y0: f32 = std.math.inf(f32);
    var x1: f32 = -std.math.inf(f32);
    var y1: f32 = -std.math.inf(f32);
    for (s.pts.items) |p| {
        x0 = @min(x0, p.x);
        y0 = @min(y0, p.y);
        x1 = @max(x1, p.x);
        y1 = @max(y1, p.y);
    }
    const ix0: i32 = @intFromFloat(@max(@floor(x0), clip[0]));
    const iy0: i32 = @intFromFloat(@max(@floor(y0), clip[1]));
    const ix1: i32 = @intFromFloat(@min(@ceil(x1), clip[0] + clip[2]));
    const iy1: i32 = @intFromFloat(@min(@ceil(y1), clip[1] + clip[3]));
    const width: usize = @intCast(ix1 - ix0);
    const cov = try gpa.alloc(u8, width);
    defer gpa.free(cov);
    const Old = struct { x: f32, dir: i8 };
    var crosses: std.ArrayListUnmanaged(Old) = .empty;
    defer crosses.deinit(gpa);
    var y = iy0;
    while (y < iy1) : (y += 1) {
        @memset(cov, 0);
        var sub: u8 = 0;
        while (sub < 4) : (sub += 1) {
            const sy = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(sub)) + 0.5) / 4;
            crosses.clearRetainingCapacity();
            var start: u32 = 0;
            for (s.ends.items) |end| {
                const c = s.pts.items[start..end];
                start = end;
                var area: f32 = 0;
                for (c, 0..) |a, i| {
                    const b = c[(i + 1) % c.len];
                    area += a.x * b.y - b.x * a.y;
                }
                const sg: i8 = if (area < 0) -1 else 1;
                for (c, 0..) |a, i| {
                    const b = c[(i + 1) % c.len];
                    const up = a.y <= sy and b.y > sy;
                    const down = b.y <= sy and a.y > sy;
                    if (!up and !down) continue;
                    try crosses.append(gpa, .{ .x = a.x + (sy - a.y) * (b.x - a.x) / (b.y - a.y), .dir = if (up) sg else -sg });
                }
            }
            std.mem.sort(Old, crosses.items, {}, struct {
                fn less(_: void, a: Old, b: Old) bool {
                    return a.x < b.x;
                }
            }.less);
            var wn: i32 = 0;
            var span_x: f32 = 0;
            for (crosses.items) |c| {
                const prev = wn;
                wn += c.dir;
                if (prev == 0 and wn != 0) span_x = c.x;
                if (prev != 0 and wn == 0) addSpan(cov, @floatFromInt(ix0), span_x, c.x);
            }
        }
        try cov_out.appendSlice(gpa, cov);
    }
}

test "path: the fill with the table of active edges gives the coverage of the fill with each edge" {
    const gpa = testing.allocator;
    var prng = std.Random.DefaultPrng.init(408);
    const r = prng.random();
    const clip = [4]f32{ 0, 0, 64, 48 };
    var round: usize = 0;
    while (round < 200) : (round += 1) {
        var s: Shape = .{};
        defer s.deinit(gpa);
        // 1 to 4 contours of 3 to 40 points. A part of the points is on
        // a grid of quarters, so some edges are level, some meet a
        // sample line at their end, and some crossings have the same x.
        // A part is outside the clip.
        var contours = 1 + r.uintLessThan(usize, 4);
        while (contours > 0) : (contours -= 1) {
            var pts: [40]Pt = undefined;
            const n = 3 + r.uintLessThan(usize, 38);
            for (pts[0..n]) |*p| {
                if (r.boolean()) {
                    p.* = .{ .x = @as(f32, @floatFromInt(r.intRangeAtMost(i32, -40, 400))) / 4 - 8, .y = @as(f32, @floatFromInt(r.intRangeAtMost(i32, -40, 300))) / 8 - 6 };
                } else {
                    p.* = .{ .x = r.float(f32) * 80 - 8, .y = r.float(f32) * 60 - 6 };
                }
            }
            try s.contour(gpa, pts[0..n]);
        }
        var want: std.ArrayListUnmanaged(u8) = .empty;
        defer want.deinit(gpa);
        try fillAllEdges(gpa, &s, clip, &want);
        // The coverage of `fill`, from its quads.
        var q: std.ArrayListUnmanaged(scene.Quad) = .empty;
        defer q.deinit(gpa);
        try fill(gpa, &q, &s, clip, .{ 1, 1, 1, 1 }, 1);
        var x0: f32 = std.math.inf(f32);
        var y0: f32 = std.math.inf(f32);
        var x1: f32 = -std.math.inf(f32);
        for (s.pts.items) |p| {
            x0 = @min(x0, p.x);
            y0 = @min(y0, p.y);
            x1 = @max(x1, p.x);
        }
        const ix0: usize = @intFromFloat(@max(@floor(x0), clip[0]));
        const iy0: usize = @intFromFloat(@max(@floor(y0), clip[1]));
        const width = @as(usize, @intFromFloat(@min(@ceil(x1), clip[0] + clip[2]))) - ix0;
        const got = try gpa.alloc(u8, want.items.len);
        defer gpa.free(got);
        @memset(got, 0);
        for (q.items) |quad| {
            const qx: usize = @intFromFloat(quad.rect[0]);
            const qy: usize = @intFromFloat(quad.rect[1]);
            const qw: usize = @intFromFloat(quad.rect[2]);
            const level: u8 = @intFromFloat(@round(quad.fill[3] * 16));
            for (0..qw) |i| got[(qy - iy0) * width + (qx - ix0) + i] = level;
        }
        testing.expectEqualSlices(u8, want.items, got) catch |e| {
            std.debug.print("round {d}\n", .{round});
            return e;
        };
    }
}
