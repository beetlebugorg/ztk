//! The triangles of a stroke: a polyline in, a mesh of vertices and
//! indices out. Each vertex has an anchor on the line and an offset in
//! pixels along the normal of its segment, so a transform of the anchors
//! moves the stroke and keeps its width (the drawing API,
//! docs/dev/drawing-api.md).
//!
//! It comes from layout/line.zig of charttable (MIT, the same author),
//! which ports the joins, the caps, and the dash cuts of lookout-marine
//! (MIT, the same author). docs/references/README.md credits them.
//!
//! - A cap is butt, round, or square. A round or square cap goes past
//!   the end point by half the width.
//! - A join is miter, bevel, or round. A miter longer than the miter
//!   limit times the half width is a bevel. A round join shallower than
//!   the round limit is a miter.
//! - A round join or cap is a fan of triangles. Each chord stays within
//!   a quarter pixel of the arc, and spans 0.4 rad at most, so a cap is
//!   round at any width (ztk#2455).
//! - The dashes are lengths in multiples of the width, from the start of
//!   each line at phase 0. A dash of length 0 draws nothing. Each dash is
//!   a line of its own, with joins and caps.
//! - A segment shorter than 1e-9 of a unit is a repeated point and goes
//!   away.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Cap = enum(u8) { butt, round, square };
pub const Join = enum(u8) { miter, bevel, round };

/// A point of a line, in the units of the anchors.
pub const Point = struct { x: f64, y: f64 };

/// A vertex of the mesh: the anchor (x, y) on the line, in the units of
/// the points, and the offset (ox, oy) from it in pixels.
/// The offset (ox, oy) is across the line, at most the half width from
/// the anchor, except at the tip of a miter. The end offset (ex, ey) is
/// along the line: only the far corners of a square cap have one. A GPU
/// gives each its own blend of the edge (render/meshgpu.zig), so both the
/// sides and the end of a square cap are straight.
pub const Vertex = extern struct { x: f32, y: f32, ox: f32, oy: f32, ex: f32 = 0, ey: f32 = 0 };

pub const Options = struct {
    /// Stroke width in reference px. Baked into the offsets at layout.
    width_px: f32,
    /// The width that the dash lengths count in, when it is not
    /// width_px. 0 means width_px.
    dash_width_px: f32 = 0,
    cap: Cap = .butt,
    join: Join = .miter,
    /// Spec line-miter-limit. Values <= 0 mean every miter draws as bevel.
    miter_limit: f32 = 2.0,
    /// Spec line-round-limit: rounds shallower than this draw as miters.
    round_limit: f32 = 1.05,
    /// Spec line-dasharray, in width multiples. Empty = solid.
    dasharray: []const f32 = &.{},
    /// Treat every part as a closed ring (a line layer over polygon
    /// features): the wrap segment is stroked and the seam gets a join, not
    /// caps. A dashed closed ring is cut as an open line through the wrap
    /// segment — the pattern still starts at the seam, phase 0.
    closed: bool = false,
};

/// Round join/cap segmentation: the largest step of a fan, 0.4 rad (4
/// triangles per right-angle join, 8 per half-circle cap). A wide line
/// uses a smaller step (`roundStep`).
const ROUND_STEP_RAD = 0.4;

/// The farthest that a chord of a round join or cap is from its arc, in
/// pixels.
const ROUND_SAG_PX = 0.25;

/// The most triangles in one fan: a cap of a very wide line stays
/// within its budget.
const ROUND_MAX_STEPS = 256;

/// The step of a fan on a circle of radius `r` pixels: the angle whose
/// chord is `ROUND_SAG_PX` from the arc, r * (1 - cos(step / 2)), and
/// 0.4 rad at most.
fn roundStep(r: f64) f64 {
    if (!(r > ROUND_SAG_PX)) return ROUND_STEP_RAD;
    return @min(ROUND_STEP_RAD, 2.0 * std.math.acos(1.0 - ROUND_SAG_PX / r));
}

/// Above this many dash cycles over one line the pattern is sub-pixel noise
/// and the line draws solid (lookout's MAX_DASHES_PER_SEG guard: the cut
/// loop must not emit millions of invisible quads).
const MAX_DASH_CYCLES = 4096.0;

/// |cross| below this between unit directions is "straight through".
const STRAIGHT_EPS = 1e-12;

const Pt = struct { x: f64, y: f64 };

/// Strokes the parts of one line into `verts` + `indices`.
///
/// `px_per_unit` is the pixels of one unit of the points. Only the
/// dashes read it. The indices count from the start of `verts`, so many
/// lines can go into one mesh.
pub fn stroke(
    gpa: Allocator,
    parts: []const []const Point,
    px_per_unit: f64,
    opts: Options,
    verts: *std.ArrayList(Vertex),
    indices: *std.ArrayList(u32),
) Allocator.Error!void {
    const hw = @as(f64, opts.width_px) * 0.5;
    if (!(hw > 0)) return;

    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const a = arena_state.allocator();

    var e = Emitter{ .gpa = gpa, .verts = verts, .indices = indices, .hw = hw, .opts = &opts };
    // The shortest segment with a direction: a shorter one is a repeated
    // point, and its normal is noise.
    const eps = 1e-9;

    const dash_width = if (opts.dash_width_px > 0) opts.dash_width_px else opts.width_px;
    const pattern = try compilePattern(a, opts.dasharray, dash_width);
    if (pattern) |pat| {
        if (pat.runs.len == 0) return; // all-gap pattern: nothing to draw
        std.debug.assert(px_per_unit > 0);
    }

    var wpts = std.ArrayList(Pt).empty;
    var cum = std.ArrayList(f64).empty;
    var run = std.ArrayList(Pt).empty;

    for (parts) |part| {
        if (part.len < 2) continue;
        wpts.clearRetainingCapacity();
        try wpts.ensureTotalCapacity(a, part.len);
        for (part) |ip| {
            const w = Pt{
                .x = ip.x,
                .y = ip.y,
            };
            if (wpts.items.len > 0 and nearPt(wpts.items[wpts.items.len - 1], w, eps)) continue;
            wpts.appendAssumeCapacity(w);
        }
        if (wpts.items.len < 2) continue;

        if (pattern == null) {
            try strokeRun(&e, wpts.items, opts.closed, eps);
            continue;
        }
        const pat = pattern.?;

        // Dashed: measure the part in px and cut. A closed ring's wrap
        // segment becomes explicit so the walk covers it.
        if (opts.closed and !nearPt(wpts.items[0], wpts.items[wpts.items.len - 1], eps)) {
            try wpts.append(a, wpts.items[0]);
        }
        cum.clearRetainingCapacity();
        try cum.ensureUnusedCapacity(a, wpts.items.len);
        var total: f64 = 0;
        cum.appendAssumeCapacity(0);
        for (wpts.items[1..], 0..) |q, k| {
            const p = wpts.items[k];
            total += @sqrt((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)) * px_per_unit;
            cum.appendAssumeCapacity(total);
        }
        if (!(total > 0)) continue;
        if (total / pat.period > MAX_DASH_CYCLES) {
            // Sub-pixel dashes cannot show: draw solid instead.
            try strokeRun(&e, wpts.items, opts.closed, eps);
            continue;
        }
        try dashRuns(&e, a, wpts.items, cum.items, total, pat, &run, eps);
    }
}

// ---- the emitter -------------------------------------------------------------

const Emitter = struct {
    gpa: Allocator,
    verts: *std.ArrayList(Vertex),
    indices: *std.ArrayList(u32),
    /// Half width, reference px.
    hw: f64,
    opts: *const Options,

    /// One vertex: the anchor on the line, and the offset in pixels.
    fn push(e: *Emitter, p: Pt, ox: f64, oy: f64) Allocator.Error!u32 {
        const i: u32 = @intCast(e.verts.items.len);
        try e.verts.append(e.gpa, .{
            .x = @floatCast(p.x),
            .y = @floatCast(p.y),
            .ox = @floatCast(ox),
            .oy = @floatCast(oy),
        });
        return i;
    }

    /// A vertex with an end offset (ex, ey) along the line.
    fn pushEnd(e: *Emitter, p: Pt, ox: f64, oy: f64, ex: f64, ey: f64) Allocator.Error!u32 {
        const i = try e.push(p, ox, oy);
        e.verts.items[i].ex = @floatCast(ex);
        e.verts.items[i].ey = @floatCast(ey);
        return i;
    }

    fn tri(e: *Emitter, ia: u32, ib: u32, ic: u32) Allocator.Error!void {
        try e.indices.appendSlice(e.gpa, &.{ ia, ib, ic });
    }

    /// The segment body: a px-wide quad riding two world anchors.
    fn quad(e: *Emitter, a: Pt, b: Pt, n: Pt) Allocator.Error!void {
        const v: u32 = @intCast(e.verts.items.len);
        const x: f32 = @floatCast(n.x * e.hw);
        const y: f32 = @floatCast(n.y * e.hw);
        const ax: f32 = @floatCast(a.x);
        const ay: f32 = @floatCast(a.y);
        const bx: f32 = @floatCast(b.x);
        const by: f32 = @floatCast(b.y);
        try e.verts.appendSlice(e.gpa, &.{
            .{ .x = ax, .y = ay, .ox = x, .oy = y },
            .{ .x = ax, .y = ay, .ox = -x, .oy = -y },
            .{ .x = bx, .y = by, .ox = x, .oy = y },
            .{ .x = bx, .y = by, .ox = -x, .oy = -y },
        });
        try e.indices.appendSlice(e.gpa, &.{ v, v + 1, v + 2, v + 1, v + 3, v + 2 });
    }

    /// Fill the wedge a turn opens on the outside of the joint at `p`
    /// between unit directions d1 (incoming) and d2 (outgoing).
    fn join(e: *Emitter, p: Pt, d1: Pt, d2: Pt, end: u32, start: u32) Allocator.Error!void {
        const cr = d1.x * d2.y - d1.y * d2.x;
        const dot = d1.x * d2.x + d1.y * d2.y;
        if (@abs(cr) < STRAIGHT_EPS and dot >= 0) return; // straight through
        const s: f64 = if (cr > 0) -1 else 1; // the outer side of the turn
        const o1 = Pt{ .x = -d1.y * s, .y = d1.x * s };
        const o2 = Pt{ .x = -d2.y * s, .y = d2.x * s };
        // A bevel or miter starts and ends at the outer corners already
        // emitted by the two quads. A fan samples angles instead.
        const side: u32 = @intFromBool(cr > 0);
        const a1 = end + side;
        const b1 = start + side;
        // A hairpin has no single outer side and an unbounded miter.
        const reversal = @abs(cr) < STRAIGHT_EPS;
        // cos of the half-angle between the outer normals; the miter length
        // ratio (miter length over width) is its reciprocal.
        const ch = @sqrt(@max(0.0, (1.0 + (o1.x * o2.x + o1.y * o2.y)) * 0.5));
        switch (e.opts.join) {
            .bevel => try e.bevel(p, a1, b1),
            .round => {
                // Spec line-round-limit: a shallow round IS a miter.
                if (!reversal and ch * @as(f64, e.opts.round_limit) >= 1.0)
                    return e.miter(p, o1, o2, ch, a1, b1);
                const a0 = std.math.atan2(o1.y, o1.x);
                if (reversal) {
                    // Bulge through the incoming direction: the half circle
                    // past the hairpin, two exact quarter turns.
                    const half = angDelta(a0, std.math.atan2(d1.y, d1.x));
                    try e.fan(p, a0, half * 2.0);
                } else {
                    try e.fan(p, a0, angDelta(a0, std.math.atan2(o2.y, o2.x)));
                }
            },
            .miter => {
                // ch * limit > 1 <=> ratio 1/ch < limit; ch = 0 (hairpin)
                // and limit <= 0 both fall to bevel without a division.
                if (!(ch * @as(f64, e.opts.miter_limit) > 1.0)) return e.bevel(p, a1, b1);
                try e.miter(p, o1, o2, ch, a1, b1);
            },
        }
    }

    fn bevel(e: *Emitter, p: Pt, a1: u32, b1: u32) Allocator.Error!void {
        const c = try e.push(p, 0, 0);
        try e.tri(c, a1, b1);
    }

    fn miter(e: *Emitter, p: Pt, o1: Pt, o2: Pt, ch: f64, a1: u32, b1: u32) Allocator.Error!void {
        var mx = o1.x + o2.x;
        var my = o1.y + o2.y;
        const ml = @sqrt(mx * mx + my * my);
        if (!(ml > 0)) return e.bevel(p, a1, b1);
        // The miter tip sits along the outer bisector at hw / ch.
        mx = mx / ml * (e.hw / ch);
        my = my / ml * (e.hw / ch);
        const c = try e.push(p, 0, 0);
        const mm = try e.push(p, mx, my);
        try e.tri(c, a1, mm);
        try e.tri(c, mm, b1);
    }

    /// Fan `sweep` radians (signed) from angle `a0` about `p`, offsets on
    /// the hw circle.
    fn fan(e: *Emitter, p: Pt, a0: f64, sweep: f64) Allocator.Error!void {
        if (sweep == 0) return;
        const steps: usize = @intFromFloat(@min(@as(f64, ROUND_MAX_STEPS), @max(1.0, @ceil(@abs(sweep) / roundStep(e.hw)))));
        const c = try e.push(p, 0, 0);
        var prev = try e.push(p, @cos(a0) * e.hw, @sin(a0) * e.hw);
        var i: usize = 1;
        while (i <= steps) : (i += 1) {
            const ang = a0 + sweep * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
            const cur = try e.push(p, @cos(ang) * e.hw, @sin(ang) * e.hw);
            try e.tri(c, prev, cur);
            prev = cur;
        }
    }

    /// A cap at `p` for a segment leaving along unit `d` (pointing OUT of
    /// the line).
    fn capAt(e: *Emitter, p: Pt, d: Pt) Allocator.Error!void {
        const n = Pt{ .x = -d.y, .y = d.x };
        switch (e.opts.cap) {
            .butt => {},
            .square => {
                const v0 = try e.push(p, n.x * e.hw, n.y * e.hw);
                const v1 = try e.pushEnd(p, n.x * e.hw, n.y * e.hw, d.x * e.hw, d.y * e.hw);
                const v2 = try e.pushEnd(p, -n.x * e.hw, -n.y * e.hw, d.x * e.hw, d.y * e.hw);
                const v3 = try e.push(p, -n.x * e.hw, -n.y * e.hw);
                try e.tri(v0, v1, v2);
                try e.tri(v0, v2, v3);
            },
            .round => {
                // The half circle from +normal THROUGH d to -normal: the
                // sweep is twice the exact quarter turn toward d, so the
                // bulge is always the protruding side. (lookout's fanBetween
                // said "either way round draws the same half circle" — it
                // does not: one of them is the side the quad already covers.)
                const a0 = std.math.atan2(n.y, n.x);
                const half = angDelta(a0, std.math.atan2(d.y, d.x));
                try e.fan(p, a0, half * 2.0);
            },
        }
    }
};

/// Signed shortest angle from a0 to a1, in (-pi, pi].
fn angDelta(a0: f64, a1: f64) f64 {
    var d = a1 - a0;
    while (d > std.math.pi) d -= 2 * std.math.pi;
    while (d <= -std.math.pi) d += 2 * std.math.pi;
    return d;
}

fn nearPt(a: Pt, b: Pt, eps: f64) bool {
    return @abs(a.x - b.x) <= eps and @abs(a.y - b.y) <= eps;
}

/// Stroke one polyline: a quad per segment, a join at every interior vertex
/// (and the seam, when closed), caps at open ends. Port of lookout
/// strokeSub reshaped for the anchor+offset vertex split.
fn strokeRun(e: *Emitter, pts_in: []const Pt, closed: bool, eps: f64) Allocator.Error!void {
    var pts = pts_in;
    // A closed ring whose last point repeats the first within rounding would
    // contribute a noise-direction wrap segment and a wedge pointing
    // anywhere (lookout strokeSub's guard).
    while (closed and pts.len > 1 and nearPt(pts[0], pts[pts.len - 1], eps)) pts = pts[0 .. pts.len - 1];
    const n = pts.len;
    if (n < 2) return;
    const segs = if (closed) n else n - 1;
    // A solid segment usually has a quad and a shallow join. Reserve
    // them together on long lines. A round fan may still add vertices.
    if (segs >= 24) {
        const batch = @min(segs + 4, 65536);
        try e.verts.ensureUnusedCapacity(e.gpa, 7 * batch);
        try e.indices.ensureUnusedCapacity(e.gpa, 12 * batch);
    }
    const first_corner: u32 = @intCast(e.verts.items.len);
    var prev_end: u32 = undefined;
    var prev_dir: ?Pt = null;
    var first_dir: ?Pt = null;
    var first_pt: Pt = undefined;
    var last_pt: Pt = undefined;
    var i: usize = 0;
    while (i < segs) : (i += 1) {
        const a = pts[i];
        const b = pts[(i + 1) % n];
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const len = @sqrt(dx * dx + dy * dy);
        // A shorter segment is a repeated point: its quad is invisible and
        // its direction is noise — neither may reach the join machinery.
        if (!(len > eps)) continue;
        const d = Pt{ .x = dx / len, .y = dy / len };
        const corner: u32 = @intCast(e.verts.items.len);
        try e.quad(a, b, .{ .x = -d.y, .y = d.x });
        if (prev_dir) |pd| try e.join(a, pd, d, prev_end, corner);
        prev_end = corner + 2;
        if (first_dir == null) {
            first_dir = d;
            first_pt = a;
        }
        prev_dir = d;
        last_pt = b;
    }
    if (closed) {
        if (prev_dir != null and first_dir != null)
            try e.join(first_pt, prev_dir.?, first_dir.?, prev_end, first_corner);
        return;
    }
    if (e.opts.cap == .butt) return;
    if (first_dir) |fd| try e.capAt(first_pt, .{ .x = -fd.x, .y = -fd.y });
    if (prev_dir) |ld| try e.capAt(last_pt, ld);
}

// ---- dashes -------------------------------------------------------------------

/// One "on" run within a dash period, px.
const Run = struct { start: f64, len: f64 };

const Pattern = struct { runs: []const Run, period: f64 };

/// Compile line-dasharray (width multiples) into px on-runs within one
/// period. null = solid (empty array, zero period, or no gaps). A pattern
/// with runs.len == 0 is all gap: the line draws NOTHING, which is not
/// solid. Negative entries clamp to 0; an odd count alternates dash/gap
/// roles per period (the array doubled, the SVG rule); adjacent runs merge
/// across zero gaps, including the period seam.
fn compilePattern(a: Allocator, dasharray: []const f32, width_px: f32) Allocator.Error!?Pattern {
    if (dasharray.len == 0) return null;
    const n = if (dasharray.len % 2 == 1) dasharray.len * 2 else dasharray.len;
    var runs = std.ArrayList(Run).empty;
    var off_total: f64 = 0;
    var pos: f64 = 0;
    var i: usize = 0;
    while (i < n) : (i += 2) {
        const on = @max(@as(f64, dasharray[i % dasharray.len]), 0) * @as(f64, width_px);
        const off = @max(@as(f64, dasharray[(i + 1) % dasharray.len]), 0) * @as(f64, width_px);
        if (on > 0) {
            const m = runs.items.len;
            if (m > 0 and runs.items[m - 1].start + runs.items[m - 1].len == pos) {
                runs.items[m - 1].len += on; // zero gap: one continuous dash
            } else {
                try runs.append(a, .{ .start = pos, .len = on });
            }
        }
        off_total += off;
        pos += on + off;
    }
    const period = pos;
    if (!(period > 0) or !(off_total > 0)) return null; // no pattern to show
    var items = runs.items;
    // A dash spanning the period seam (trailing gap 0, leading dash) is one
    // dash: fold the first run into the last, which then runs past `period`
    // into the next cycle it owns.
    if (items.len >= 2 and items[0].start == 0 and
        items[items.len - 1].start + items[items.len - 1].len == period)
    {
        items[items.len - 1].len += items[0].len;
        items = items[1..];
    }
    return .{ .runs = items, .period = period };
}

/// Cut the polyline into the pattern's on-runs and stroke each as its own
/// open sub-line. Cycle k's run r covers [k*period + r.start, +r.len) of
/// arc length px FROM THE LINE'S START — an index, not a walked phase, so
/// no ULP drift can stall the pattern (the lookout emitPolyline lesson).
fn dashRuns(
    e: *Emitter,
    a: Allocator,
    pts: []const Pt,
    cum: []const f64,
    total: f64,
    pat: Pattern,
    run: *std.ArrayList(Pt),
    eps: f64,
) Allocator.Error!void {
    var cursor: usize = 0; // segment index; t0 only ever grows
    var k: f64 = 0;
    outer: while (true) : (k += 1) {
        const cycle0 = k * pat.period;
        for (pat.runs) |r| {
            const t0 = cycle0 + r.start;
            // Run starts are increasing across runs AND cycles, so the
            // first start past the end finishes the whole line.
            if (t0 >= total) break :outer;
            const t1 = @min(t0 + r.len, total);
            if (!(t1 > t0)) continue;
            run.clearRetainingCapacity();
            while (cum[cursor + 1] < t0) cursor += 1;
            try run.append(a, pointAt(pts, cum, cursor, t0));
            var s = cursor;
            while (cum[s + 1] < t1) : (s += 1) {
                try run.append(a, pts[s + 1]);
            }
            try run.append(a, pointAt(pts, cum, s, t1));
            try strokeRun(e, run.items, false, eps);
        }
    }
}

/// The point at arc length `t` px on segment `seg` (cum[seg] <= t <= cum[seg+1]).
fn pointAt(pts: []const Pt, cum: []const f64, seg: usize, t: f64) Pt {
    const l0 = cum[seg];
    const l1 = cum[seg + 1];
    const f = if (l1 > l0) (t - l0) / (l1 - l0) else 0;
    return .{
        .x = pts[seg].x + (pts[seg + 1].x - pts[seg].x) * f,
        .y = pts[seg].y + (pts[seg + 1].y - pts[seg].y) * f,
    };
}

test "a round cap of a wide line keeps each chord near its arc (ztk#2455)" {
    const gpa = std.testing.allocator;
    var verts: std.ArrayList(Vertex) = .empty;
    defer verts.deinit(gpa);
    var indices: std.ArrayList(u32) = .empty;
    defer indices.deinit(gpa);
    const line = [_]Point{ .{ .x = 120, .y = 120 }, .{ .x = 280, .y = 120 } };
    const parts = [_][]const Point{&line};
    try stroke(gpa, &parts, 1.0, .{ .width_px = 160, .cap = .round }, &verts, &indices);
    // A half circle of radius 80: about 20 triangles a cap, not 8.
    const steps = @ceil(std.math.pi / roundStep(80));
    try std.testing.expect(steps >= 20);
    try std.testing.expect(indices.items.len / 3 >= 2 * @as(usize, @intFromFloat(steps)));
    // A thin line keeps the old step.
    try std.testing.expectEqual(ROUND_STEP_RAD, roundStep(2));
}

test "stroke: both outside corners of a joint belong to their adjacent quads" {
    const a = std.testing.allocator;
    for ([_]Join{ .miter, .bevel, .round }) |join| {
        for ([_]f64{ -1, 1 }) |turn| {
            const line = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 10, .y = 0 }, .{ .x = 10, .y = 0 }, .{ .x = 20, .y = turn } };
            var verts: std.ArrayList(Vertex) = .empty;
            defer verts.deinit(a);
            var idx: std.ArrayList(u32) = .empty;
            defer idx.deinit(a);
            try stroke(a, &.{&line}, 1, .{ .width_px = 4, .join = join }, &verts, &idx);
            const side: u32 = @intFromBool(turn > 0);
            try std.testing.expectEqual(@as(usize, if (join == .bevel) 9 else 10), verts.items.len);
            try std.testing.expectEqual(2 + side, idx.items[13]);
            try std.testing.expectEqual(4 + side, idx.items[idx.items.len - 1]);
            try std.testing.expectEqual(@as(f32, @floatCast(-2 * turn)), verts.items[2 + side].oy);
        }
    }
}
