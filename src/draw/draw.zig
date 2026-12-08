//! The drawing API: paths and their triangles (docs/dev/drawing-api.md).
//!
//! A `Path` is a list of the segments of `pathdata.zig`: moves, lines,
//! quadratic and cubic curves, elliptical arcs, and closes. `fill` and
//! `stroke` turn a path into a `Mesh`: vertices and the indices of their
//! triangles. A fill and a stroke share one vertex form, so one pipeline
//! of a renderer draws both. A vertex of a fill has an offset of 0.
//!
//! The fill:
//!
//! 1. `pathdata.flatten` turns each subpath into points, with the
//!    tolerance in the units of the path.
//! 2. Each ring of 3 or more points gets its depth: the count of the
//!    other rings that hold its first point. Its parent is the smallest
//!    of those rings by area.
//! 3. A ring of even depth is an outer ring. A ring of odd depth is a
//!    hole of its parent. This is the even-odd rule for rings that do
//!    not cross each other.
//! 4. `earcut.zig` makes the triangles of each outer ring with its holes.
//!    Its last stages repair a ring that crosses itself.
//!
//! The stroke flattens each subpath the same way, and `stroke.zig` makes
//! the triangles of each one: a closed subpath gets a join at its seam,
//! and an open one gets a cap at each end.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const pathdata = @import("pathdata.zig");
pub const earcut = @import("earcut.zig");
pub const strokes = @import("stroke.zig");

pub const Vertex = strokes.Vertex;
pub const Stroke = strokes.Options;
pub const Cap = strokes.Cap;
pub const Join = strokes.Join;

/// Vertices and the indices of their triangles, three for each triangle.
pub const Mesh = struct {
    verts: std.ArrayList(Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,

    pub fn deinit(m: *Mesh, gpa: Allocator) void {
        m.verts.deinit(gpa);
        m.indices.deinit(gpa);
    }

    pub fn clear(m: *Mesh) void {
        m.verts.clearRetainingCapacity();
        m.indices.clearRetainingCapacity();
    }

    /// The sum of the areas of the triangles, in pixels when the units of
    /// the anchors are pixels. Overlapping triangles count each time.
    pub fn area(m: *const Mesh) f64 {
        var sum: f64 = 0;
        var i: usize = 0;
        while (i + 2 < m.indices.items.len) : (i += 3) {
            const a = pos(m.verts.items[m.indices.items[i]]);
            const b = pos(m.verts.items[m.indices.items[i + 1]]);
            const c = pos(m.verts.items[m.indices.items[i + 2]]);
            sum += @abs((b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])) / 2;
        }
        return sum;
    }

    fn pos(v: Vertex) [2]f64 {
        return .{ @as(f64, v.x) + v.ox, @as(f64, v.y) + v.oy };
    }
};

pub const Path = struct {
    segs: std.ArrayList(pathdata.Seg) = .empty,

    pub fn deinit(p: *Path, gpa: Allocator) void {
        p.segs.deinit(gpa);
    }

    pub fn moveTo(p: *Path, gpa: Allocator, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .move = .{ x, y } });
    }

    pub fn lineTo(p: *Path, gpa: Allocator, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .line = .{ x, y } });
    }

    pub fn quadTo(p: *Path, gpa: Allocator, cx: f64, cy: f64, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .quad = .{ .{ cx, cy }, .{ x, y } } });
    }

    pub fn cubicTo(p: *Path, gpa: Allocator, c1x: f64, c1y: f64, c2x: f64, c2y: f64, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .cubic = .{ .{ c1x, c1y }, .{ c2x, c2y }, .{ x, y } } });
    }

    /// An elliptical arc to (x, y), as the command A of SVG.
    pub fn arcTo(p: *Path, gpa: Allocator, rx: f64, ry: f64, rot: f64, large: bool, sweep: bool, x: f64, y: f64) !void {
        try p.segs.append(gpa, .{ .arc = .{ .rx = rx, .ry = ry, .rot = rot, .large = large, .sweep = sweep, .to = .{ x, y } } });
    }

    pub fn close(p: *Path, gpa: Allocator) !void {
        try p.segs.append(gpa, .close);
    }

    pub fn rect(p: *Path, gpa: Allocator, x: f64, y: f64, w: f64, h: f64) !void {
        try p.moveTo(gpa, x, y);
        try p.lineTo(gpa, x + w, y);
        try p.lineTo(gpa, x + w, y + h);
        try p.lineTo(gpa, x, y + h);
        try p.close(gpa);
    }

    /// An ellipse with its center at (cx, cy): two arcs.
    pub fn ellipse(p: *Path, gpa: Allocator, cx: f64, cy: f64, rx: f64, ry: f64) !void {
        try p.moveTo(gpa, cx + rx, cy);
        try p.arcTo(gpa, rx, ry, 0, false, true, cx - rx, cy);
        try p.arcTo(gpa, rx, ry, 0, false, true, cx + rx, cy);
        try p.close(gpa);
    }
};

/// Appends the triangles of the inside of `path` to `mesh`. `tol` is the
/// most distance from a curve to its points, in the units of the path.
pub fn fill(gpa: Allocator, path: *const Path, tol: f64, mesh: *Mesh) !void {
    var flat = try pathdata.flatten(gpa, path.segs.items, tol);
    defer flat.deinit(gpa);

    var rings: std.ArrayList([]const pathdata.P) = .empty;
    defer rings.deinit(gpa);
    for (flat.subs) |s| {
        var pts: []const pathdata.P = s.pts;
        // A last point on the first point is the same point.
        if (pts.len > 1 and pts[0][0] == pts[pts.len - 1][0] and pts[0][1] == pts[pts.len - 1][1]) pts = pts[0 .. pts.len - 1];
        if (pts.len >= 3) try rings.append(gpa, pts);
    }
    const n = rings.items.len;
    if (n == 0) return;

    const depth = try gpa.alloc(u32, n);
    defer gpa.free(depth);
    const parent = try gpa.alloc(?usize, n);
    defer gpa.free(parent);
    for (rings.items, 0..) |r, i| {
        depth[i] = 0;
        parent[i] = null;
        var best: f64 = std.math.inf(f64);
        for (rings.items, 0..) |o, j| {
            if (i == j or !inside(o, r[0])) continue;
            depth[i] += 1;
            const a = @abs(ringArea(o));
            if (a < best) {
                best = a;
                parent[i] = j;
            }
        }
    }

    var tess = earcut.Tess.init(gpa);
    defer tess.deinit();
    var coords: std.ArrayList(f64) = .empty;
    defer coords.deinit(gpa);
    var holes: std.ArrayList(u32) = .empty;
    defer holes.deinit(gpa);
    var tris: std.ArrayList(u32) = .empty;
    defer tris.deinit(gpa);

    for (rings.items, 0..) |outer, i| {
        if (depth[i] % 2 != 0) continue;
        coords.clearRetainingCapacity();
        holes.clearRetainingCapacity();
        tris.clearRetainingCapacity();
        for (outer) |q| try coords.appendSlice(gpa, &q);
        for (rings.items, 0..) |h, j| {
            if (depth[j] % 2 == 0 or parent[j] != i) continue;
            try holes.append(gpa, @intCast(coords.items.len / 2));
            for (h) |q| try coords.appendSlice(gpa, &q);
        }
        try tess.run(coords.items, holes.items, &tris);
        const base: u32 = @intCast(mesh.verts.items.len);
        var k: usize = 0;
        while (k + 1 < coords.items.len) : (k += 2) {
            try mesh.verts.append(gpa, .{ .x = @floatCast(coords.items[k]), .y = @floatCast(coords.items[k + 1]), .ox = 0, .oy = 0 });
        }
        for (tris.items) |t| try mesh.indices.append(gpa, base + t);
    }
}

/// Appends the triangles of the stroke of `path` to `mesh`. `tol` is as
/// for `fill`. `px_per_unit` is the pixels of one unit of the path; only
/// the dashes read it.
pub fn stroke(gpa: Allocator, path: *const Path, tol: f64, px_per_unit: f64, opts: Stroke, mesh: *Mesh) !void {
    var flat = try pathdata.flatten(gpa, path.segs.items, tol);
    defer flat.deinit(gpa);
    var pts: std.ArrayList(strokes.Point) = .empty;
    defer pts.deinit(gpa);
    for (flat.subs) |s| {
        pts.clearRetainingCapacity();
        for (s.pts) |q| try pts.append(gpa, .{ .x = q[0], .y = q[1] });
        var o = opts;
        o.closed = s.closed;
        const parts = [_][]const strokes.Point{pts.items};
        try strokes.stroke(gpa, &parts, px_per_unit, o, &mesh.verts, &mesh.indices);
    }
}

/// The signed area of a ring (shoelace).
fn ringArea(r: []const pathdata.P) f64 {
    var sum: f64 = 0;
    for (r, 0..) |a, i| {
        const b = r[(i + 1) % r.len];
        sum += a[0] * b[1] - b[0] * a[1];
    }
    return sum / 2;
}

/// Whether `p` is inside the ring, by the even-odd count of crossings.
fn inside(r: []const pathdata.P, p: pathdata.P) bool {
    var in = false;
    var j = r.len - 1;
    for (r, 0..) |a, i| {
        const b = r[j];
        if ((a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]) in = !in;
        j = i;
    }
    return in;
}

// ---- tests ----

const testing = std.testing;

test "a square fills with two triangles" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 10, 10);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectEqual(@as(usize, 6), m.indices.items.len);
    try testing.expectApproxEqAbs(@as(f64, 100), m.area(), 1e-9);
}

test "a ring inside a ring is a hole, and a ring inside the hole is an island" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 30, 30);
    try p.rect(gpa, 5, 5, 20, 20);
    try p.rect(gpa, 10, 10, 10, 10);
    try p.rect(gpa, 40, 0, 10, 10);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectApproxEqAbs(@as(f64, 900 - 400 + 100 + 100), m.area(), 1e-6);
}

test "an ellipse fills to its area within the tolerance" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.ellipse(gpa, 50, 50, 40, 20);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.1, &m);
    const want = std.math.pi * 40 * 20;
    try testing.expect(@abs(m.area() - want) / want < 0.01);
}

test "a curve fills between its chord and the curve" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    // A quadratic with its control point at the apex of the triangle:
    // the area under it is 2/3 of the triangle.
    try p.moveTo(gpa, 0, 0);
    try p.quadTo(gpa, 50, 100, 100, 0);
    try p.close(gpa);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.05, &m);
    try testing.expect(@abs(m.area() - 2.0 / 3.0 * 5000) < 20);
}

test "a path with fewer than 3 points fills nothing" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 10, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try fill(gpa, &p, 0.25, &m);
    try testing.expectEqual(@as(usize, 0), m.indices.items.len);
}

test "a stroke covers its width along its length, and a square cap adds half the width at each end" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10 }, &m);
    try testing.expectApproxEqAbs(@as(f64, 1000), m.area(), 1e-3);
    m.clear();
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10, .cap = .square }, &m);
    try testing.expectApproxEqAbs(@as(f64, 1100), m.area(), 1e-3);
}

test "the dashes of a stroke are in multiples of its width" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    // Dashes of 10 px and gaps of 10 px on 100 px: 5 dashes.
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 10, .dasharray = &.{ 1, 1 } }, &m);
    try testing.expectApproxEqAbs(@as(f64, 500), m.area(), 1e-3);
}

test "the anchors of a stroke are on the line, and the offsets carry the width" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.moveTo(gpa, 0, 0);
    try p.lineTo(gpa, 100, 0);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 8 }, &m);
    for (m.verts.items) |v| {
        try testing.expectEqual(@as(f32, 0), v.y);
        try testing.expectApproxEqAbs(@as(f32, 4), @abs(v.oy), 1e-5);
    }
}

test "a closed subpath strokes with a join at its seam and no caps" {
    const gpa = testing.allocator;
    var p: Path = .{};
    defer p.deinit(gpa);
    try p.rect(gpa, 0, 0, 100, 100);
    var m: Mesh = .{};
    defer m.deinit(gpa);
    try stroke(gpa, &p, 0.25, 1, .{ .width_px = 2, .join = .miter, .cap = .square }, &m);
    // The ring of a square of 102 outside and 98 inside: 102^2 - 98^2,
    // with the joins as extra triangles over the corners.
    try testing.expect(m.area() >= 102 * 102 - 98 * 98 - 1e-3);
    try testing.expect(m.area() < 102 * 102 - 98 * 98 + 4 * 4);
}
