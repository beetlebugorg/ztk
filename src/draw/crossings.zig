//! The crossings and the split of the segments of paths, for the boolean
//! operations of `boolean.zig` (ticket C3 of docs/dev/canvas-scene.md,
//! ztk#1250).
//!
//! `curvesOf` turns path data into curves: lines, quadratics, cubics, and
//! elliptical arcs, each subpath closed. An arc is a center and two half
//! axes u and v, so an affine map of an arc is an arc again.
//!
//! `split` gives sides that meet only at their ends:
//!
//! 1. The points go to a grid of whole numbers. The step is a power of
//!    two, about 2^-28 of the size of the drawing, so each test of the
//!    side of a point is exact in 64 bits.
//! 2. An end of a curve that lies on another curve splits it there. Two
//!    pieces with the same course then use the points of one of them, so
//!    a shared edge is the same list of points in both paths.
//! 3. Each piece becomes chords with a tolerance from the size of
//!    its curve (`chord_tol`). Chords with the same two ends are one side with
//!    a list of uses: the path, the curve, and its range of the parameter.
//! 4. Each side splits at each crossing, rounded to the grid, and at
//!    each vertex closer than one step. A rounded point moves a side, so
//!    the pass runs again for the changed sides until none splits. This
//!    is the iterated form of snap rounding (docs/references/rendering.md).
//!    Rows of the grid limit the pairs of sides to test.
//!
//! The grid decides only which pieces cross. `meet` finds the exact point
//! of two curves with steps of Newton from the parameters of the chords.
//! `Meter` counts the work for the compute limit of the caller.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const pathdata = @import("pathdata.zig");
const Allocator = std.mem.Allocator;
const P = pathdata.P;

/// The most distance from a curve to its chords, as a part of the
/// geometric mean of the size of the curve and the size of the drawing.
/// So a small curve has a small tolerance. It has more than its share,
/// so the chords of two circles that touch from inside do not cross.
const chord_tol = 2e-5;
/// The most distance between two points that count as one, in steps.
const same = 16;

/// The numbers a b c d e f of x' = ax + cy + e, y' = bx + dy + f.
pub const Matrix = [6]f64;

/// A point of the grid.
pub const V = [2]i64;

/// `Range`: the coordinates are too large. `Small`: an operand is lost
/// on the grid of the others. `Unstable`: the sides still
/// split after the last pass. `Limit`: the meter stopped the work.
pub const Error = error{ OutOfMemory, Range, Small, Unstable, Limit };

/// Counts units of work and gives them to `spend` in blocks.
pub const Meter = struct {
    ctx: *anyopaque,
    spend: *const fn (ctx: *anyopaque, units: u64) error{Limit}!void,
    units: u64 = 0,

    pub fn add(m: *Meter, n: u64) error{Limit}!void {
        m.units += n;
        if (m.units >= 4096) try m.flush();
    }

    pub fn flush(m: *Meter) error{Limit}!void {
        const n = m.units;
        m.units = 0;
        if (n > 0) try m.spend(m.ctx, n);
    }

    fn free(_: *anyopaque, _: u64) error{Limit}!void {}

    /// A meter with no limit.
    pub fn unlimited() Meter {
        return .{ .ctx = undefined, .spend = free };
    }
};

fn add(a: P, b: P) P {
    return .{ a[0] + b[0], a[1] + b[1] };
}
fn sub(a: P, b: P) P {
    return .{ a[0] - b[0], a[1] - b[1] };
}
fn mix(a: P, b: P, t: f64) P {
    const s = 1 - t;
    return .{ s * a[0] + t * b[0], s * a[1] + t * b[1] };
}
fn dot(a: P, b: P) f64 {
    return a[0] * b[0] + a[1] * b[1];
}
fn det(a: P, b: P) f64 {
    return a[0] * b[1] - a[1] * b[0];
}
pub fn dist(a: P, b: P) f64 {
    return std.math.hypot(a[0] - b[0], a[1] - b[1]);
}

/// The points c + u cos(w) + v sin(w), with w from `w0` over `dw`.
pub const Ellipse = struct {
    c: P,
    u: P,
    v: P,
    w0: f64,
    dw: f64,
    from: P,
    to: P,
    /// The radii and the angle of the path data, when no matrix changed them.
    given: ?[3]f64,

    fn turn(e: Ellipse, w: f64) P {
        const cs = @cos(w);
        const sn = @sin(w);
        return .{ e.c[0] + e.u[0] * cs + e.v[0] * sn, e.c[1] + e.u[1] * cs + e.v[1] * sn };
    }

    /// The radii and the angle in degrees of the first axis.
    fn axes(e: Ellipse) [3]f64 {
        if (e.given) |g| return g;
        const uu = dot(e.u, e.u);
        const vv = dot(e.v, e.v);
        const uv = dot(e.u, e.v);
        const w = if (@abs(uv) <= 1e-14 * (uu + vv)) 0 else std.math.atan2(2 * uv, uu - vv) / 2;
        const p = sub(e.turn(w), e.c);
        const q = sub(e.turn(w + std.math.pi / 2.0), e.c);
        return .{ std.math.hypot(p[0], p[1]), std.math.hypot(q[0], q[1]), std.math.radiansToDegrees(std.math.atan2(p[1], p[0])) };
    }
};

pub const Curve = union(enum) {
    line: [2]P,
    quad: [3]P,
    cubic: [4]P,
    arc: Ellipse,

    /// The point at `t`. At 0 and 1 it is the end point exactly.
    pub fn at(c: Curve, t: f64) P {
        return switch (c) {
            .line => |l| mix(l[0], l[1], t),
            .quad => |q| pathdata.quadAt(q[0], q[1], q[2], t),
            .cubic => |q| pathdata.cubicAt(q[0], q[1], q[2], q[3], t),
            .arc => |e| if (t == 0) e.from else if (t == 1) e.to else e.turn(e.w0 + e.dw * t),
        };
    }

    fn slope(c: Curve, t: f64) P {
        switch (c) {
            .line => |l| return sub(l[1], l[0]),
            .quad => |q| {
                const d = mix(sub(q[1], q[0]), sub(q[2], q[1]), t);
                return .{ 2 * d[0], 2 * d[1] };
            },
            .cubic => |q| {
                const a = mix(sub(q[1], q[0]), sub(q[2], q[1]), t);
                const b = mix(sub(q[2], q[1]), sub(q[3], q[2]), t);
                const d = mix(a, b, t);
                return .{ 3 * d[0], 3 * d[1] };
            },
            .arc => |e| {
                const w = e.w0 + e.dw * t;
                const cs = @cos(w) * e.dw;
                const sn = @sin(w) * e.dw;
                return .{ e.v[0] * cs - e.u[0] * sn, e.v[1] * cs - e.u[1] * sn };
            },
        }
    }

    pub fn box(c: Curve) [4]f64 {
        var b: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
        switch (c) {
            inline .line, .quad, .cubic => |q| for (q) |p| grow(&b, p),
            .arc => |e| {
                grow(&b, e.from);
                grow(&b, e.to);
                for (0..2) |k| for (0..2) |half| {
                    const w = std.math.atan2(e.v[k], e.u[k]) + std.math.pi * @as(f64, @floatFromInt(half));
                    // The turn from the start to the extreme point.
                    const d = if (e.dw > 0) @mod(w - e.w0, std.math.tau) else @mod(e.w0 - w, std.math.tau);
                    if (d < @abs(e.dw)) grow(&b, e.turn(w));
                };
            },
        }
        return b;
    }

    /// The count of chords from `t0` to `t1` for the tolerance `tol`,
    /// from the bound of the second derivative.
    fn chords(c: Curve, t0: f64, t1: f64, tol: f64) usize {
        const full: f64 = switch (c) {
            .line => return 1,
            .quad => |q| @sqrt(bend(q[0], q[1], q[2]) / (4 * tol)),
            .cubic => |q| @sqrt(6 * @max(bend(q[0], q[1], q[2]), bend(q[1], q[2], q[3])) / (8 * tol)),
            .arc => |e| @abs(e.dw) * @sqrt(@max(dist(e.u, .{ 0, 0 }), dist(e.v, .{ 0, 0 })) / (8 * tol)),
        };
        return @intFromFloat(std.math.clamp(@ceil(full * @abs(t1 - t0)), 2, 2000));
    }

    fn bend(a: P, b: P, c: P) f64 {
        return std.math.hypot(a[0] - 2 * b[0] + c[0], a[1] - 2 * b[1] + c[1]);
    }

    /// Adds the segments of the part from `t0` to `t1`, with the ends
    /// `from` and `to`. `t1` can be below `t0`.
    pub fn part(c: Curve, gpa: Allocator, out: *std.ArrayList(pathdata.Seg), t0: f64, t1: f64, from: P, to: P) !void {
        switch (c) {
            .line => try out.append(gpa, .{ .line = to }),
            .quad => |q| try out.append(gpa, .{ .quad = .{ mix(mix(q[0], q[1], t0), mix(q[1], q[2], t0), t1), to } }),
            .cubic => |q| {
                const c1 = blossom(q, t0, t0, t1);
                const c2 = blossom(q, t0, t1, t1);
                const d0 = sub(from, c.at(t0));
                const d1 = sub(to, c.at(t1));
                try out.append(gpa, .{ .cubic = .{ add(c1, d0), add(c2, d1), to } });
            },
            .arc => |e| {
                const r = e.axes();
                const dw = e.dw * (t1 - t0);
                const sweep = (det(e.u, e.v) > 0) == (dw > 0);
                const whole = @abs(t1 - t0) == 1;
                // The center of an arc near a half turn moves much with
                // its ends, so such a part goes out in two halves.
                const halves = !whole and @abs(dw) > 0.75 * std.math.pi or @abs(dw) > 1.5 * std.math.pi;
                if (halves) try out.append(gpa, .{ .arc = .{ .rx = r[0], .ry = r[1], .rot = r[2], .large = false, .sweep = sweep, .to = c.at((t0 + t1) / 2) } });
                try out.append(gpa, .{ .arc = .{ .rx = r[0], .ry = r[1], .rot = r[2], .large = !halves and @abs(dw) > std.math.pi, .sweep = sweep, .to = to } });
            },
        }
    }

    fn blossom(q: [4]P, a: f64, b: f64, c: f64) P {
        const x = mix(q[0], q[1], a);
        const y = mix(q[1], q[2], a);
        const z = mix(q[2], q[3], a);
        return mix(mix(x, y, b), mix(y, z, b), c);
    }

    /// The parameter of the point of the curve next to `p`, from `t`.
    pub fn nearest(c: Curve, t_in: f64, p: P) f64 {
        var t = t_in;
        for (0..30) |_| {
            const d = c.slope(t);
            const dd = dot(d, d);
            if (!(dd > 0)) break;
            const n = std.math.clamp(t - dot(sub(c.at(t), p), d) / dd, 0, 1);
            if (@abs(n - t) < 1e-16) break;
            t = n;
        }
        return if (dist(c.at(t), p) <= dist(c.at(t_in), p)) t else t_in;
    }

    /// `nearest` over the whole curve, from the best of 17 points.
    fn nearestOf(c: Curve, p: P) f64 {
        var best: f64 = 0;
        var d = dist(c.at(0), p);
        for (1..17) |i| {
            const t = @as(f64, @floatFromInt(i)) / 16;
            const e = dist(c.at(t), p);
            if (e < d) {
                d = e;
                best = t;
            }
        }
        return c.nearest(best, p);
    }
};

fn grow(b: *[4]f64, p: P) void {
    b.* = .{ @min(b[0], p[0]), @min(b[1], p[1]), @max(b[2], p[0]), @max(b[3], p[1]) };
}

/// The parameters where `a` and `b` meet, with steps of Newton from `s`
/// and `t`. Null when the steps go nowhere, as for two tangent curves.
pub fn meet(a: Curve, b: Curve, s_in: f64, t_in: f64) ?[2]f64 {
    var s = s_in;
    var t = t_in;
    for (0..30) |_| {
        const f = sub(b.at(t), a.at(s));
        const da = a.slope(s);
        const db = b.slope(t);
        const j = det(da, db);
        if (!(@abs(j) > 1e-9 * dist(da, .{ 0, 0 }) * dist(db, .{ 0, 0 }))) return null;
        const ns = std.math.clamp(s + det(f, db) / j, 0, 1);
        const nt = std.math.clamp(t + det(f, da) / j, 0, 1);
        const step = @abs(ns - s) + @abs(nt - t);
        s = ns;
        t = nt;
        if (step < 1e-15) break;
    }
    return .{ s, t };
}

fn mapped(m: ?Matrix, p: P) P {
    const k = m orelse return p;
    return .{ k[0] * p[0] + k[2] * p[1] + k[4], k[1] * p[0] + k[3] * p[1] + k[5] };
}

/// Adds the curves of path data under the matrix `m`. A line closes each
/// open subpath, as the fill of a path does.
pub fn curvesOf(gpa: Allocator, out: *std.ArrayList(Curve), segs: []const pathdata.Seg, m: ?Matrix) !void {
    var cur: P = .{ 0, 0 };
    var begin: P = cur;
    for (segs) |s| {
        const a = mapped(m, cur);
        switch (s) {
            .move, .close => try line(gpa, out, a, mapped(m, begin)),
            .line => |p| try line(gpa, out, a, mapped(m, p)),
            // A curve with each point in one place draws nothing.
            .quad => |q| if (!std.meta.eql(cur, q[0]) or !std.meta.eql(cur, q[1])) {
                try out.append(gpa, .{ .quad = .{ a, mapped(m, q[0]), mapped(m, q[1]) } });
            },
            .cubic => |q| if (!std.meta.eql(cur, q[0]) or !std.meta.eql(cur, q[1]) or !std.meta.eql(cur, q[2])) {
                try out.append(gpa, .{ .cubic = .{ a, mapped(m, q[0]), mapped(m, q[1]), mapped(m, q[2]) } });
            },
            .arc => |arc| if (pathdata.center(cur, arc)) |ce| {
                const cs = @cos(ce.phi);
                const sn = @sin(ce.phi);
                const o = mapped(m, .{ 0, 0 });
                try out.append(gpa, .{ .arc = .{
                    .c = mapped(m, ce.c),
                    .u = sub(mapped(m, .{ ce.rx * cs, ce.rx * sn }), o),
                    .v = sub(mapped(m, .{ -ce.ry * sn, ce.ry * cs }), o),
                    .w0 = ce.t1,
                    .dw = ce.dt,
                    .from = a,
                    .to = mapped(m, arc.to),
                    .given = if (m == null) .{ ce.rx, ce.ry, arc.rot } else null,
                } });
            } else try line(gpa, out, a, mapped(m, arc.to)),
        }
        switch (s) {
            .move => |p| {
                begin = p;
                cur = p;
            },
            .close => cur = begin,
            else => cur = s.end().?,
        }
    }
    try line(gpa, out, mapped(m, cur), mapped(m, begin));
}

fn line(gpa: Allocator, out: *std.ArrayList(Curve), a: P, b: P) !void {
    if (a[0] == b[0] and a[1] == b[1]) return;
    try out.append(gpa, .{ .line = .{ a, b } });
}

pub const Grid = struct {
    origin: P,
    step: f64,

    /// A grid with `bits` bits over the boxes of the curves, or null for
    /// curves in one point.
    fn init(curves: []const Curve, bits: i32) Error!?Grid {
        var b: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
        for (curves) |c| {
            const k = c.box();
            for (k) |x| if (!std.math.isFinite(x)) return error.Range;
            grow(&b, .{ k[0], k[1] });
            grow(&b, .{ k[2], k[3] });
        }
        const size = @max(b[2] - b[0], b[3] - b[1]);
        if (!(size > 0)) return null;
        if (!(size > 1e-100 and size < 1e100)) return error.Range;
        const step = std.math.ldexp(@as(f64, 1), @as(i32, @intFromFloat(@ceil(@log2(size)))) - bits);
        return .{ .origin = .{ @floor(b[0] / step) * step, @floor(b[1] / step) * step }, .step = step };
    }

    fn snap(g: Grid, p: P) V {
        var v: V = undefined;
        for (0..2) |k| v[k] = @intFromFloat(std.math.clamp(@round((p[k] - g.origin[k]) / g.step), -4, 1 << 29));
        return v;
    }

    pub fn point(g: Grid, v: V) P {
        return .{ g.origin[0] + @as(f64, @floatFromInt(v[0])) * g.step, g.origin[1] + @as(f64, @floatFromInt(v[1])) * g.step };
    }
};

/// One path along a side: the curve and its parameters at the two ends.
pub const Use = struct {
    path: u32,
    src: u32,
    ta: f64,
    tb: f64,
    /// True when the path goes from `a` to `b`.
    along: bool,
    next: u32 = none,

    /// The parameter at the part `f` of the side.
    fn at(u: Use, f: f64) f64 {
        return if (f == 0) u.ta else if (f == 1) u.tb else u.ta + (u.tb - u.ta) * f;
    }
};

/// A line of the grid with each path that goes along it, as a list in
/// `Split.uses`.
pub const Side = struct { a: V, b: V, head: u32, tail: u32 };

pub const none = std.math.maxInt(u32);

pub const Split = struct {
    grid: Grid,
    /// The tolerance of the chords of each curve, in the units of the path.
    tols: []const f64,
    sides: []Side,
    uses: []Use,
};

/// The sides by their two ends. A side with the ends of another one
/// gives it its uses.
const Sides = struct {
    list: std.ArrayList(Side) = .empty,
    /// True for a side that no pass tested.
    fresh: std.ArrayList(bool) = .empty,
    index: std.AutoHashMapUnmanaged([2]V, u32) = .empty,

    fn put(l: *Sides, a: Allocator, uses: []Use, side: Side, fresh: bool) !void {
        const slot = try l.index.getOrPut(a, if (before(side.a, side.b)) .{ side.a, side.b } else .{ side.b, side.a });
        if (!slot.found_existing) {
            slot.value_ptr.* = @intCast(l.list.items.len);
            try l.list.append(a, side);
            try l.fresh.append(a, fresh);
            return;
        }
        const old = &l.list.items[slot.value_ptr.*];
        if (!std.meta.eql(old.a, side.a)) {
            var i = side.head;
            while (i != none) : (i = uses[i].next) {
                const u = &uses[i];
                std.mem.swap(f64, &u.ta, &u.tb);
                u.along = !u.along;
            }
        }
        uses[old.tail].next = side.head;
        old.tail = side.tail;
        if (fresh) l.fresh.items[slot.value_ptr.*] = true;
    }
};

/// The order of the points by rows.
pub fn before(a: V, b: V) bool {
    return a[1] < b[1] or a[1] == b[1] and a[0] < b[0];
}

/// A part of a curve before the chords.
const Piece = struct { src: u32, path: u32, t0: f64, t1: f64, a: V, b: V };

/// Splits the curves at their crossings. `paths` has the number of the
/// path of each curve. The memory of `a`, an arena, holds the result.
/// Null when the curves have no size.
pub fn split(a: Allocator, meter: *Meter, curves: []const Curve, paths: []const u32) Error!?Split {
    // A coarser grid when a grid does not settle.
    for ([_]i32{ 28, 25, 22 }) |bits| {
        const g = try Grid.init(curves, bits) orelse return null;
        const all = std.math.ldexp(g.step, bits);
        const tols = try a.alloc(f64, curves.len);
        for (curves, tols) |c, *t| {
            const b = c.box();
            const size = @max(b[2] - b[0], b[3] - b[1]);
            t.* = @max(chord_tol * @sqrt(size * all), g.step);
        }
        const ps = try pieces(a, meter, g, curves, paths);
        var uses: std.ArrayList(Use) = .empty;
        var sides: Sides = .{};
        for (ps) |p| try chordsOf(a, meter, &sides, &uses, g, curves[p.src], p, tols[p.src]);
        if (try settle(a, meter, &sides, &uses)) return .{ .grid = g, .tols = tols, .sides = sides.list.items, .uses = uses.items };
    }
    return error.Unstable;
}

/// One vertex for the ends that are close to each other.
const Ends = struct {
    /// The vertex of each cell of `same` / 2 steps that has one.
    cells: std.AutoHashMapUnmanaged(V, V) = .empty,
    /// The vertex of each point that came before.
    known: std.AutoHashMapUnmanaged(V, V) = .empty,

    fn of(e: *Ends, a: Allocator, v: V) !V {
        if (e.known.get(v)) |r| return r;
        const cell: V = .{ @divFloor(v[0], same / 2), @divFloor(v[1], same / 2) };
        var best = v;
        var d: i64 = same * same + 1;
        var x: i64 = -2;
        while (x <= 2) : (x += 1) {
            var y: i64 = -2;
            while (y <= 2) : (y += 1) if (e.cells.get(.{ cell[0] + x, cell[1] + y })) |r| {
                const k = len2(minus(r, v));
                if (k < d) {
                    d = k;
                    best = r;
                }
            };
        }
        if (d > same * same) try e.cells.put(a, cell, v);
        try e.known.put(a, v, best);
        return best;
    }
};

/// Step 2 of `split`.
fn pieces(a: Allocator, meter: *Meter, g: Grid, curves: []const Curve, paths: []const u32) ![]Piece {
    const eps = same * g.step;
    var ends: Ends = .{};
    // The different ends, in the order of x.
    var list: std.ArrayList(P) = .empty;
    var curved = false;
    for (curves) |c| {
        if (c != .line) curved = true;
        for ([_]f64{ 0, 1 }) |t| {
            const v = g.snap(c.at(t));
            if (!ends.known.contains(v)) try list.append(a, c.at(t));
            _ = try ends.of(a, v);
        }
    }
    if (curved) sort.stable(P, list.items, {}, struct {
        fn less(_: void, x: P, y: P) bool {
            return x[0] < y[0];
        }
    }.less);
    var out: std.ArrayList(Piece) = .empty;
    const Stop = struct { t: f64, v: V };
    var cuts: std.ArrayList(Stop) = .empty;
    // The pieces by their two ends, to find those with one course.
    var twins: std.AutoHashMapUnmanaged([2]V, std.ArrayList(u32)) = .empty;
    for (curves, 0..) |c, i| {
        const v0 = try ends.of(a, g.snap(c.at(0)));
        const v1 = try ends.of(a, g.snap(c.at(1)));
        const src: u32 = @intCast(i);
        try meter.add(1);
        cuts.clearRetainingCapacity();
        const b = c.box();
        // A pass of `settle` splits a line at an end on it.
        var k = if (c == .line) list.items.len else std.sort.lowerBound(P, list.items, b[0] - eps, struct {
            fn cmp(x: f64, e: P) std.math.Order {
                return std.math.order(x, e[0]);
            }
        }.cmp);
        while (k < list.items.len and list.items[k][0] <= b[2] + eps) : (k += 1) {
            const e = list.items[k];
            try meter.add(1);
            if (e[1] < b[1] - eps or e[1] > b[3] + eps) continue;
            if (dist(e, c.at(0)) <= 2 * eps or dist(e, c.at(1)) <= 2 * eps) continue;
            const t = c.nearestOf(e);
            if (t <= 0 or t >= 1 or dist(c.at(t), e) > eps) continue;
            try cuts.append(a, .{ .t = t, .v = try ends.of(a, g.snap(e)) });
        }
        sort.stable(Stop, cuts.items, {}, struct {
            fn less(_: void, x: Stop, y: Stop) bool {
                return x.t < y.t;
            }
        }.less);
        var last: Stop = .{ .t = 0, .v = v0 };
        try cuts.append(a, .{ .t = 1, .v = v1 });
        for (cuts.items) |cut| {
            // Two paths with an end at the same point give one cut.
            if (cut.t != 1 and std.meta.eql(cut.v, last.v)) continue;
            var p: Piece = .{ .src = src, .path = paths[i], .t0 = last.t, .t1 = cut.t, .a = last.v, .b = cut.v };
            last = cut;
            const less = p.a[0] < p.b[0] or p.a[0] == p.b[0] and p.a[1] < p.b[1];
            const slot = try twins.getOrPut(a, if (less) .{ p.a, p.b } else .{ p.b, p.a });
            if (!slot.found_existing) slot.value_ptr.* = .empty;
            for (slot.value_ptr.items) |o| {
                const q = out.items[o];
                try meter.add(8);
                const r = sameCourse(curves, p, q, eps) orelse continue;
                p.src = q.src;
                p.t0 = r[0];
                p.t1 = r[1];
                break;
            } else try slot.value_ptr.append(a, @intCast(out.items.len));
            try out.append(a, p);
        }
    }
    return out.items;
}

/// The range of the curve of `q` in the direction of `p`, when three
/// inner points of `p` lie on `q` in order.
fn sameCourse(curves: []const Curve, p: Piece, q: Piece, eps: f64) ?[2]f64 {
    const c = curves[p.src];
    const d = curves[q.src];
    if (c == .line or d == .line) {
        // Only the same line, as an end near an end moves a line.
        if (c != .line or d != .line) return null;
        if (std.meta.eql(c.line, d.line)) return .{ q.t0, q.t1 };
        if (std.meta.eql(c.line, .{ d.line[1], d.line[0] })) return .{ q.t1, q.t0 };
        return null;
    }
    var last: f64 = undefined;
    var up: bool = undefined;
    for ([_]f64{ 0.25, 0.5, 0.75 }, 0..) |f, i| {
        const pt = c.at(p.t0 + f * (p.t1 - p.t0));
        const t = d.nearestOf(pt);
        if (t < @min(q.t0, q.t1) or t > @max(q.t0, q.t1) or dist(d.at(t), pt) > eps) return null;
        if (i == 1) up = t > last;
        if (i == 2 and up != (t > last)) return null;
        // Three points in one place give no direction.
        if (i > 0 and @abs(t - last) < 1e-6) return null;
        last = t;
    }
    const same_way = up == (q.t1 > q.t0);
    if (!std.meta.eql(p.a, if (same_way) q.a else q.b)) return null;
    return if (same_way) .{ q.t0, q.t1 } else .{ q.t1, q.t0 };
}

fn chordsOf(a: Allocator, meter: *Meter, out: *Sides, uses: *std.ArrayList(Use), g: Grid, c: Curve, p: Piece, tol: f64) !void {
    const n = c.chords(p.t0, p.t1, tol);
    try meter.add(n);
    const start = uses.items.len;
    var v = p.a;
    var t = p.t0;
    // The points go from the low to the high parameter, so both
    // directions of one range have the same points.
    const lo = @min(p.t0, p.t1);
    const hi = @max(p.t0, p.t1);
    for (1..n + 1) |i| {
        const k = if (p.t0 < p.t1) i else n - i;
        const nt = if (i == n) p.t1 else lo + (hi - lo) * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(n));
        const nv = if (i == n) p.b else g.snap(c.at(nt));
        if (std.meta.eql(v, nv)) {
            // A chord shorter than a step: the next one starts here.
            if (i == n and uses.items.len > start) {
                const u = &uses.items[uses.items.len - 1];
                if (u.along) u.tb = nt else u.ta = nt;
            }
            continue;
        }
        const u: u32 = @intCast(uses.items.len);
        try uses.append(a, .{ .path = p.path, .src = p.src, .ta = t, .tb = nt, .along = true });
        try out.put(a, uses.items, .{ .a = v, .b = nv, .head = u, .tail = u }, true);
        v = nv;
        t = nt;
    }
}

pub fn cross(a: V, b: V) i64 {
    return a[0] * b[1] - a[1] * b[0];
}
pub fn minus(a: V, b: V) V {
    return .{ a[0] - b[0], a[1] - b[1] };
}
fn len2(a: V) i64 {
    return a[0] * a[0] + a[1] * a[1];
}

/// Buckets of segments by rows of the grid.
pub const Rows = struct {
    y0: i64,
    span: i64,
    count: usize,
    starts: []u32,
    items: []u32,

    /// `ys` has the lowest and the highest y of each segment. `order` is
    /// the order of the segments in each row.
    pub fn init(a: Allocator, ys: []const [2]i64, order: []const u32) !Rows {
        var r: Rows = .{ .y0 = std.math.maxInt(i64), .span = 1, .count = 1, .starts = undefined, .items = undefined };
        var y1: i64 = std.math.minInt(i64);
        var high: i64 = 1;
        for (ys) |y| {
            high += y[1] - y[0];
            r.y0 = @min(r.y0, y[0]);
            y1 = @max(y1, y[1]);
        }
        if (ys.len > 0) r.span = y1 - r.y0 + 1 else r.y0 = 0;
        // So many rows that a segment is in about 3 of them.
        const rows = 2 * @as(f64, @floatFromInt(ys.len)) * @as(f64, @floatFromInt(r.span)) / @as(f64, @floatFromInt(high));
        r.count = @intFromFloat(std.math.clamp(rows, 1, @as(f64, @floatFromInt(std.math.clamp(ys.len / 4, 1, 1 << 17)))));
        r.starts = try a.alloc(u32, r.count + 1);
        @memset(r.starts, 0);
        for (ys) |y| for (r.of(y[0])..r.of(y[1]) + 1) |k| {
            r.starts[k + 1] += 1;
        };
        for (1..r.count + 1) |k| r.starts[k] += r.starts[k - 1];
        r.items = try a.alloc(u32, r.starts[r.count]);
        const next = try a.dupe(u32, r.starts);
        for (order) |i| for (r.of(ys[i][0])..r.of(ys[i][1]) + 1) |k| {
            r.items[next[k]] = i;
            next[k] += 1;
        };
        return r;
    }

    pub fn of(r: Rows, y: i64) usize {
        const k = @divFloor((y - r.y0) * @as(i64, @intCast(r.count)), r.span);
        return @intCast(std.math.clamp(k, 0, @as(i64, @intCast(r.count)) - 1));
    }

    pub fn row(r: Rows, k: usize) []const u32 {
        return r.items[r.starts[k]..r.starts[k + 1]];
    }
};

const Cut = struct {
    side: u32,
    /// The place along the side, from 0 to 1.
    f: f64,
    v: V,

    fn less(_: void, x: Cut, y: Cut) bool {
        return if (x.side != y.side) x.side < y.side else x.f < y.f;
    }
};

/// Step 4 of `split`. False when the sides still split after the last
/// pass.
fn settle(a: Allocator, meter: *Meter, sides: *Sides, uses: *std.ArrayList(Use)) !bool {
    var cuts: std.ArrayList(Cut) = .empty;
    for (0..50) |_| {
        cuts.clearRetainingCapacity();
        const es = sides.list.items;
        const fresh = sides.fresh.items;
        const order = try a.alloc(u32, es.len);
        const ys = try a.alloc([2]i64, es.len);
        for (es, order, ys, 0..) |e, *o, *y, i| {
            o.* = @intCast(i);
            y.* = .{ @min(e.a[1], e.b[1]) - 1, @max(e.a[1], e.b[1]) + 1 };
        }
        sort.stable(u32, order, es, struct {
            fn less(list: []const Side, x: u32, y: u32) bool {
                return @min(list[x].a[0], list[x].b[0]) < @min(list[y].a[0], list[y].b[0]);
            }
        }.less);
        const rows = try Rows.init(a, ys, order);
        for (0..rows.count) |k| {
            const row = rows.row(k);
            try meter.add(row.len);
            for (row) |i| {
                if (fresh[i]) break;
            } else continue;
            for (row, 1..) |i, n| {
                const right = @max(es[i].a[0], es[i].b[0]) + 1;
                for (row[n..]) |j| {
                    try meter.add(1);
                    if (@min(es[j].a[0], es[j].b[0]) > right) break;
                    if (!fresh[i] and !fresh[j]) continue;
                    if (ys[i][1] < ys[j][0] or ys[j][1] < ys[i][0]) continue;
                    // The first row that holds both tests the pair.
                    if (@max(rows.of(ys[i][0]), rows.of(ys[j][0])) != k) continue;
                    try pair(a, &cuts, es, i, j);
                }
            }
        }
        if (cuts.items.len == 0) return true;
        sort.stable(Cut, cuts.items, {}, Cut.less);
        var next: Sides = .{};
        var c: usize = 0;
        for (es, 0..) |e, i| {
            if (c == cuts.items.len or cuts.items[c].side != i) {
                // A side that no other side touched needs no new test.
                try next.put(a, uses.items, e, false);
                continue;
            }
            var start = e.a;
            var f: f64 = 0;
            while (c < cuts.items.len and cuts.items[c].side == i) : (c += 1) {
                const cut = cuts.items[c];
                if (std.meta.eql(cut.v, start)) continue;
                try piece(a, meter, &next, uses, e, start, cut.v, f, cut.f);
                start = cut.v;
                f = cut.f;
            }
            if (!std.meta.eql(start, e.b)) try piece(a, meter, &next, uses, e, start, e.b, f, 1);
        }
        sides.* = next;
    }
    return false;
}

/// Adds the part of the side `e` from `v` to `w`, at `f` and `g` of its
/// length, with a copy of each use.
fn piece(a: Allocator, meter: *Meter, out: *Sides, uses: *std.ArrayList(Use), e: Side, v: V, w: V, f: f64, g: f64) !void {
    const head: u32 = @intCast(uses.items.len);
    var i = e.head;
    while (i != none) : (i = uses.items[i].next) {
        const u = uses.items[i];
        try uses.append(a, .{
            .path = u.path,
            .src = u.src,
            .ta = u.at(f),
            .tb = u.at(g),
            .along = u.along,
            .next = @intCast(uses.items.len + 1),
        });
    }
    const tail: u32 = @intCast(uses.items.len - 1);
    uses.items[tail].next = none;
    try meter.add(tail - head + 1);
    try out.put(a, uses.items, .{ .a = v, .b = w, .head = head, .tail = tail }, true);
}

/// Adds the cuts of two sides: at their crossing, and at an end of one
/// that is closer than one step to the other.
fn pair(a: Allocator, cuts: *std.ArrayList(Cut), es: []const Side, i: u32, j: u32) !void {
    const e = es[i];
    const f = es[j];
    for ([_]V{ f.a, f.b }) |v| if (touches(e, v)) try cutAt(a, cuts, es, i, v);
    for ([_]V{ e.a, e.b }) |v| if (touches(f, v)) try cutAt(a, cuts, es, j, v);
    const de = minus(e.b, e.a);
    const df = minus(f.b, f.a);
    const s0 = cross(de, minus(f.a, e.a));
    const s1 = cross(de, minus(f.b, e.a));
    if (!(s0 < 0 and s1 > 0 or s0 > 0 and s1 < 0)) return;
    const r0 = cross(df, minus(e.a, f.a));
    const r1 = cross(df, minus(e.b, f.a));
    if (!(r0 < 0 and r1 > 0 or r0 > 0 and r1 < 0)) return;
    const k = @as(f64, @floatFromInt(s0)) / (@as(f64, @floatFromInt(s0)) - @as(f64, @floatFromInt(s1)));
    const v: V = .{
        f.a[0] + @as(i64, @intFromFloat(@round(k * @as(f64, @floatFromInt(df[0]))))),
        f.a[1] + @as(i64, @intFromFloat(@round(k * @as(f64, @floatFromInt(df[1]))))),
    };
    try cutAt(a, cuts, es, i, v);
    try cutAt(a, cuts, es, j, v);
}

fn touches(e: Side, v: V) bool {
    const d = minus(e.b, e.a);
    const w = minus(v, e.a);
    const along = d[0] * w[0] + d[1] * w[1];
    const l = len2(d);
    if (along <= 0 or along >= l) return false;
    const c: f64 = @floatFromInt(cross(d, w));
    return c * c < @as(f64, @floatFromInt(l));
}

fn cutAt(a: Allocator, cuts: *std.ArrayList(Cut), es: []const Side, i: u32, v: V) !void {
    const e = es[i];
    if (std.meta.eql(v, e.a) or std.meta.eql(v, e.b)) return;
    const d = minus(e.b, e.a);
    const w = minus(v, e.a);
    const f = @as(f64, @floatFromInt(d[0] * w[0] + d[1] * w[1])) / @as(f64, @floatFromInt(len2(d)));
    try cuts.append(a, .{ .side = i, .f = std.math.clamp(f, 0, 1), .v = v });
}

const testing = std.testing;

/// The sides of path data, one path for each text.
fn splitText(a: Allocator, texts: []const []const u8) !Split {
    var curves: std.ArrayList(Curve) = .empty;
    var paths: std.ArrayList(u32) = .empty;
    for (texts, 0..) |t, i| {
        try curvesOf(a, &curves, try pathdata.parse(a, t), null);
        try paths.appendNTimes(a, @intCast(i), curves.items.len - paths.items.len);
    }
    var meter: Meter = .unlimited();
    return (try split(a, &meter, curves.items, paths.items)).?;
}

/// The count of the pairs of sides that cross or touch inside.
fn conflicts(a: Allocator, es: []const Side) !usize {
    var cuts: std.ArrayList(Cut) = .empty;
    for (0..es.len) |i| for (i + 1..es.len) |j| try pair(a, &cuts, es, @intCast(i), @intCast(j));
    return cuts.items.len;
}

test "crossings: two squares split at their two crossings" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const s = try splitText(a, &.{ "M 0 0 H 10 V 10 H 0 Z", "M 5 5 H 15 V 15 H 5 Z" });
    // Four sides have one crossing each.
    try testing.expectEqual(@as(usize, 12), s.sides.len);
    try testing.expectEqual(@as(usize, 0), try conflicts(a, s.sides));
    var hits: usize = 0;
    for (s.sides) |e| for ([_]V{ e.a, e.b }) |v| {
        const p = s.grid.point(v);
        if (std.meta.eql(p, P{ 10, 5 }) or std.meta.eql(p, P{ 5, 10 })) hits += 1;
    };
    try testing.expectEqual(@as(usize, 8), hits);
}

test "crossings: a shared side, a touching vertex, and a self-crossing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The side x = 10 has three parts, and the middle one is in both paths.
    const side = try splitText(a, &.{ "M 0 0 H 10 V 10 H 0 Z", "M 10 2 H 20 V 8 H 10 Z" });
    try testing.expectEqual(@as(usize, 3 + 3 + 3), side.sides.len);
    var both: usize = 0;
    for (side.sides) |e| if (e.head != e.tail) {
        both += 1;
        try testing.expect(side.uses[e.head].along != side.uses[e.tail].along);
    };
    try testing.expectEqual(@as(usize, 1), both);
    // A corner on a side splits it.
    const corner = try splitText(a, &.{ "M 0 0 H 10 V 10 H 0 Z", "M 10 5 L 20 0 V 10 Z" });
    try testing.expectEqual(@as(usize, 5 + 3), corner.sides.len);
    const eight = try splitText(a, &.{"M 0 0 L 10 10 H 0 L 10 0 Z"});
    try testing.expectEqual(@as(usize, 6), eight.sides.len);
}

test "crossings: the parts of one circle have the same points" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A circle, and a part of it that starts at another angle.
    const s = try splitText(a, &.{
        "M 20 10 A 10 10 0 0 1 0 10 A 10 10 0 0 1 20 10 Z",
        "M 10 10 L 16 18 A 10 10 0 0 1 2 16 Z",
    });
    // Only the two radii are in the second path alone.
    var alone: usize = 0;
    for (s.sides) |e| if (e.head == e.tail and s.uses[e.head].path == 1) {
        alone += 1;
    };
    try testing.expectEqual(@as(usize, 2), alone);
}

test "crossings: the exact point of two curves" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var c: std.ArrayList(Curve) = .empty;
    try curvesOf(a, &c, try pathdata.parse(a, "M 0 0 Q 10 20 20 0"), null);
    try curvesOf(a, &c, try pathdata.parse(a, "M 0 5 H 20"), null);
    const r = meet(c.items[0], c.items[2], 0.1, 0.1).?;
    // y = 40 t (1 - t) is 5 at t = (1 - sqrt(1/2)) / 2.
    try testing.expectApproxEqAbs((1 - @sqrt(0.5)) / 2.0, r[0], 1e-14);
    // Two parallel lines do not meet.
    try testing.expect(meet(.{ .line = .{ .{ 0, 0 }, .{ 1, 0 } } }, .{ .line = .{ .{ 0, 1 }, .{ 1, 1 } } }, 0.5, 0.5) == null);
}

test "crossings: random segments settle with no crossing left" {
    var prng = std.Random.DefaultPrng.init(1250);
    const r = prng.random();
    for (0..60) |round| {
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        const a = arena.allocator();
        var curves: std.ArrayList(Curve) = .empty;
        // Small whole numbers give shared points and overlaps.
        const span: f64 = if (round % 2 == 0) 6 else 1000;
        for (0..24) |_| {
            var p: [2]P = undefined;
            for (&p) |*q| q.* = .{ @floor(r.float(f64) * span), if (round % 3 == 0) r.float(f64) * span else @floor(r.float(f64) * span) };
            try line(a, &curves, p[0], p[1]);
        }
        const paths = try a.alloc(u32, curves.items.len);
        @memset(paths, 0);
        var meter: Meter = .unlimited();
        const s = (try split(a, &meter, curves.items, paths)).?;
        try testing.expectEqual(@as(usize, 0), try conflicts(a, s.sides));
    }
}
