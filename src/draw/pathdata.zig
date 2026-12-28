//! The path data of a path of the drawing API and of a canvas path item (ticket C1 and C5 of
//! docs/dev/canvas-scene.md, ztk#1252): the commands of SVG, made
//! absolute, and the work on them.
//!
//! `parse` reads `M L H V C S Q T A Z` and their relative forms into a
//! list of absolute segments: a move, a line, a cubic, a quadratic, an
//! arc, and a close. H and V become lines, S a cubic, and T a quadratic,
//! with the control point of the reflection. The points of the segments
//! in order are the coordinates of the item (`points`, `setPoints`); an
//! arc keeps its radii, its axis angle, and its flags apart.
//!
//! `flatten` gives each subpath as a list of points: a cubic and a
//! quadratic split into equal steps of their parameter, with the count
//! of steps from the length of the control polygon and the tolerance; an
//! arc goes to its center form (the steps of appendix B.2.4 of SVG 1.1)
//! and then to points. `reverse`, `length`, and `pointAt` work on the
//! flattened points; `reverse` keeps the curves.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const P = [2]f64;

pub const Seg = union(enum) {
    move: P,
    line: P,
    cubic: [3]P,
    quad: [2]P,
    arc: Arc,
    close,

    /// The end point of the segment, or null for a close.
    pub fn end(s: Seg) ?P {
        return switch (s) {
            .move => |p| p,
            .line => |p| p,
            .cubic => |c| c[2],
            .quad => |q| q[1],
            .arc => |a| a.to,
            .close => null,
        };
    }
};

pub const Arc = struct { rx: f64, ry: f64, rot: f64, large: bool, sweep: bool, to: P };

pub const Error = error{ BadPath, OutOfMemory };

/// Reads path data into absolute segments. Data that does not start
/// with a move, or with a bad number, is an error. Empty data gives no
/// segment.
pub fn parse(gpa: std.mem.Allocator, d: []const u8) Error![]Seg {
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    var cmd: u8 = 0;
    var cur: P = .{ 0, 0 };
    var begin: P = cur;
    var ctrl: P = cur;
    var last: u8 = 0;
    var args: [7]f64 = undefined;
    while (true) {
        skip(d, &i);
        if (i >= d.len) break;
        if (std.ascii.isAlphabetic(d[i])) {
            cmd = d[i];
            i += 1;
            if (cmd == 'z' or cmd == 'Z') {
                if (out.items.len == 0) return error.BadPath;
                try out.append(gpa, .close);
                cur = begin;
                last = 'z';
                continue;
            }
        } else if (cmd == 0 or cmd == 'z' or cmd == 'Z') return error.BadPath;
        const lower = std.ascii.toLower(cmd);
        const count: usize = switch (lower) {
            'm', 'l', 't' => 2,
            'h', 'v' => 1,
            'c' => 6,
            's', 'q' => 4,
            'a' => 7,
            else => return error.BadPath,
        };
        if (out.items.len == 0 and lower != 'm') return error.BadPath;
        for (0..count) |k| {
            skip(d, &i);
            if (lower == 'a' and (k == 3 or k == 4)) {
                if (i < d.len and (d[i] == '0' or d[i] == '1')) {
                    args[k] = @floatFromInt(d[i] - '0');
                    i += 1;
                    continue;
                }
                return error.BadPath;
            }
            const n = number(d[i..]) orelse return error.BadPath;
            args[k] = n.v;
            i += n.n;
        }
        const rel = std.ascii.isLower(cmd);
        const o: P = if (rel) cur else .{ 0, 0 };
        switch (lower) {
            'm' => {
                cur = .{ o[0] + args[0], o[1] + args[1] };
                begin = cur;
                try out.append(gpa, .{ .move = cur });
                cmd = if (rel) 'l' else 'L';
            },
            'l' => {
                cur = .{ o[0] + args[0], o[1] + args[1] };
                try out.append(gpa, .{ .line = cur });
            },
            'h' => {
                cur[0] = o[0] + args[0];
                try out.append(gpa, .{ .line = cur });
            },
            'v' => {
                cur[1] = o[1] + args[0];
                try out.append(gpa, .{ .line = cur });
            },
            'c', 's' => {
                const smooth = last == 'c' or last == 's';
                const c1: P = if (lower == 'c') .{ o[0] + args[0], o[1] + args[1] } else if (smooth) .{ 2 * cur[0] - ctrl[0], 2 * cur[1] - ctrl[1] } else cur;
                const k: usize = if (lower == 'c') 2 else 0;
                const c2: P = .{ o[0] + args[k], o[1] + args[k + 1] };
                const to: P = .{ o[0] + args[k + 2], o[1] + args[k + 3] };
                try out.append(gpa, .{ .cubic = .{ c1, c2, to } });
                ctrl = c2;
                cur = to;
            },
            'q', 't' => {
                const smooth = last == 'q' or last == 't';
                const c: P = if (lower == 'q') .{ o[0] + args[0], o[1] + args[1] } else if (smooth) .{ 2 * cur[0] - ctrl[0], 2 * cur[1] - ctrl[1] } else cur;
                const k: usize = if (lower == 'q') 2 else 0;
                const to: P = .{ o[0] + args[k], o[1] + args[k + 1] };
                try out.append(gpa, .{ .quad = .{ c, to } });
                ctrl = c;
                cur = to;
            },
            'a' => {
                const to: P = .{ o[0] + args[5], o[1] + args[6] };
                try out.append(gpa, .{ .arc = .{ .rx = @abs(args[0]), .ry = @abs(args[1]), .rot = args[2], .large = args[3] != 0, .sweep = args[4] != 0, .to = to } });
                cur = to;
            },
            else => unreachable,
        }
        last = lower;
    }
    return out.toOwnedSlice(gpa);
}

fn skip(d: []const u8, i: *usize) void {
    while (i.* < d.len and (std.ascii.isWhitespace(d[i.*]) or d[i.*] == ',')) i.* += 1;
}

/// A number of the path data at the start of `s`: a sign, digits, a
/// point, and an exponent. "1.5.5" is two numbers, as in SVG.
fn number(s: []const u8) ?struct { v: f64, n: usize } {
    var j: usize = 0;
    if (j < s.len and (s[j] == '+' or s[j] == '-')) j += 1;
    var digits: usize = 0;
    while (j < s.len and std.ascii.isDigit(s[j])) : (j += 1) digits += 1;
    if (j < s.len and s[j] == '.') {
        j += 1;
        while (j < s.len and std.ascii.isDigit(s[j])) : (j += 1) digits += 1;
    }
    if (digits == 0) return null;
    if (j < s.len and (s[j] == 'e' or s[j] == 'E')) {
        var k = j + 1;
        if (k < s.len and (s[k] == '+' or s[k] == '-')) k += 1;
        if (k < s.len and std.ascii.isDigit(s[k])) {
            while (k < s.len and std.ascii.isDigit(s[k])) k += 1;
            j = k;
        }
    }
    const v = std.fmt.parseFloat(f64, s[0..j]) catch return null;
    if (!std.math.isFinite(v)) return null;
    return .{ .v = v, .n = j };
}

/// The count of points that `points` gives for the segments.
pub fn pointCount(segs: []const Seg) usize {
    var n: usize = 0;
    for (segs) |s| n += switch (s) {
        .move, .line, .arc => 1,
        .cubic => 3,
        .quad => 2,
        .close => 0,
    };
    return n;
}

/// Writes the points of the segments, x then y, into `out`, which has
/// room for `2 * pointCount`.
pub fn points(segs: []const Seg, out: []f64) void {
    var k: usize = 0;
    for (segs) |s| {
        const ps: []const P = switch (s) {
            .move => |*p| @as(*const [1]P, p),
            .line => |*p| @as(*const [1]P, p),
            .cubic => |*c| c[0..],
            .quad => |*q| q[0..],
            .arc => |*a| @as(*const [1]P, &a.to),
            .close => &.{},
        };
        for (ps) |p| {
            out[k] = p[0];
            out[k + 1] = p[1];
            k += 2;
        }
    }
}

/// Gives the segments the points of `c`, in the order of `points`.
pub fn setPoints(segs: []Seg, c: []const f64) void {
    var k: usize = 0;
    for (segs) |*s| {
        const ps: []P = switch (s.*) {
            .move => |*p| @as(*[1]P, p),
            .line => |*p| @as(*[1]P, p),
            .cubic => |*cc| cc[0..],
            .quad => |*q| q[0..],
            .arc => |*a| @as(*[1]P, &a.to),
            .close => &.{},
        };
        for (ps) |*p| {
            if (k + 1 >= c.len) return;
            p.* = .{ c[k], c[k + 1] };
            k += 2;
        }
    }
}

/// The text of the segments: absolute commands, numbers in their
/// shortest form.
pub fn format(gpa: std.mem.Allocator, segs: []const Seg) ![]u8 {
    var w: std.Io.Writer.Allocating = .init(gpa);
    errdefer w.deinit();
    const o = &w.writer;
    for (segs, 0..) |s, i| {
        if (i > 0) try o.writeByte(' ');
        switch (s) {
            .move => |p| try o.print("M {d} {d}", .{ p[0], p[1] }),
            .line => |p| try o.print("L {d} {d}", .{ p[0], p[1] }),
            .cubic => |c| try o.print("C {d} {d} {d} {d} {d} {d}", .{ c[0][0], c[0][1], c[1][0], c[1][1], c[2][0], c[2][1] }),
            .quad => |q| try o.print("Q {d} {d} {d} {d}", .{ q[0][0], q[0][1], q[1][0], q[1][1] }),
            .arc => |a| try o.print("A {d} {d} {d} {d} {d} {d} {d}", .{ a.rx, a.ry, a.rot, @intFromBool(a.large), @intFromBool(a.sweep), a.to[0], a.to[1] }),
            .close => try o.writeByte('Z'),
        }
    }
    return w.toOwnedSlice();
}

/// A subpath as points.
pub const Sub = struct { pts: []P, closed: bool };

pub const Flat = struct {
    subs: []Sub,
    all: []P,

    pub fn deinit(f: *Flat, gpa: std.mem.Allocator) void {
        gpa.free(f.subs);
        gpa.free(f.all);
    }
};

/// The points of each subpath. `tol` is the most distance in item units
/// from a curve to its points (about).
pub fn flatten(gpa: std.mem.Allocator, segs: []const Seg, tol_in: f64) !Flat {
    const tol = @max(tol_in, 1e-3);
    var all: std.ArrayListUnmanaged(P) = .empty;
    errdefer all.deinit(gpa);
    var ends: std.ArrayListUnmanaged(struct { end: usize, closed: bool }) = .empty;
    defer ends.deinit(gpa);
    var start: usize = 0;
    var cur: P = .{ 0, 0 };
    var begin: P = cur;
    // The point that a close adds for a segment after it: a move drops it.
    var after_close = false;
    for (segs) |s| switch (s) {
        .move => |p| {
            if (after_close and all.items.len == start + 1) all.items.len = start;
            after_close = false;
            if (all.items.len > start) try ends.append(gpa, .{ .end = all.items.len, .closed = false });
            start = all.items.len;
            try all.append(gpa, p);
            cur = p;
            begin = p;
        },
        .line => |p| {
            after_close = false;
            try all.append(gpa, p);
            cur = p;
        },
        .cubic => |c| {
            after_close = false;
            const n = steps(&.{ cur, c[0], c[1], c[2] }, tol);
            for (1..n + 1) |i| try all.append(gpa, cubicAt(cur, c[0], c[1], c[2], @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n))));
            cur = c[2];
        },
        .quad => |q| {
            after_close = false;
            const n = steps(&.{ cur, q[0], q[1] }, tol);
            for (1..n + 1) |i| try all.append(gpa, quadAt(cur, q[0], q[1], @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n))));
            cur = q[1];
        },
        .arc => |a| {
            after_close = false;
            try arcPoints(gpa, &all, cur, a, tol);
            cur = a.to;
        },
        .close => {
            if (all.items.len > start) try ends.append(gpa, .{ .end = all.items.len, .closed = true });
            start = all.items.len;
            // A segment after a close starts at the start of the subpath.
            try all.append(gpa, begin);
            cur = begin;
            after_close = true;
        },
    };
    // The last subpath, unless it is the point after a close.
    if (all.items.len > start) {
        const lone = all.items.len == start + 1 and segs.len > 0 and segs[segs.len - 1] == .close;
        if (lone) _ = all.pop() else try ends.append(gpa, .{ .end = all.items.len, .closed = false });
    }
    const owned = try all.toOwnedSlice(gpa);
    errdefer gpa.free(owned);
    const subs = try gpa.alloc(Sub, ends.items.len);
    var s0: usize = 0;
    for (ends.items, subs) |e, *sub| {
        sub.* = .{ .pts = owned[s0..e.end], .closed = e.closed };
        s0 = e.end;
    }
    return .{ .subs = subs, .all = owned };
}

fn steps(ctrl: []const P, tol: f64) usize {
    var len: f64 = 0;
    for (ctrl[0 .. ctrl.len - 1], ctrl[1..]) |a, b| len += std.math.hypot(b[0] - a[0], b[1] - a[1]);
    const n = @ceil(@sqrt(len / tol));
    if (!(n >= 1)) return 1;
    return @intFromFloat(@min(n, 1000));
}

pub fn cubicAt(p0: P, p1: P, p2: P, p3: P, t: f64) P {
    const u = 1 - t;
    const a = u * u * u;
    const b = 3 * u * u * t;
    const c = 3 * u * t * t;
    const d = t * t * t;
    return .{ a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1] };
}

pub fn quadAt(p0: P, p1: P, p2: P, t: f64) P {
    const u = 1 - t;
    return .{ u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0], u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1] };
}

/// The center form of an arc: the center, the radii after the growth of
/// F.6.6 of SVG, the start angle, and the sweep, in radians.
pub const Center = struct { c: P, rx: f64, ry: f64, phi: f64, t1: f64, dt: f64 };

pub fn center(from: P, a: Arc) ?Center {
    var rx = a.rx;
    var ry = a.ry;
    if (rx == 0 or ry == 0 or (from[0] == a.to[0] and from[1] == a.to[1])) return null;
    const phi = std.math.degreesToRadians(a.rot);
    const cs = @cos(phi);
    const sn = @sin(phi);
    const dx = (from[0] - a.to[0]) / 2;
    const dy = (from[1] - a.to[1]) / 2;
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
    if (a.large == a.sweep) k = -k;
    const cx1 = k * rx * y1 / ry;
    const cy1 = -k * ry * x1 / rx;
    const cx = cs * cx1 - sn * cy1 + (from[0] + a.to[0]) / 2;
    const cy = sn * cx1 + cs * cy1 + (from[1] + a.to[1]) / 2;
    const t1 = std.math.atan2((y1 - cy1) / ry, (x1 - cx1) / rx);
    var dt = std.math.atan2((-y1 - cy1) / ry, (-x1 - cx1) / rx) - t1;
    if (a.sweep and dt < 0) dt += std.math.tau;
    if (!a.sweep and dt > 0) dt -= std.math.tau;
    return .{ .c = .{ cx, cy }, .rx = rx, .ry = ry, .phi = phi, .t1 = t1, .dt = dt };
}

/// The cubic curves of an arc from `from`: one for each quarter turn or
/// less, with the control points at 4/3 tan(t/4) of the radius along the
/// tangents. Gives the count in `out`; 0 with a line to `a.to` when the
/// arc has no radius.
pub fn arcCubics(from: P, a: Arc, out: *[4][3]P) usize {
    const ce = center(from, a) orelse return 0;
    const n: usize = @intFromFloat(std.math.clamp(@ceil(@abs(ce.dt) / (std.math.pi / 2.0) - 1e-9), 1, 4));
    const step = ce.dt / @as(f64, @floatFromInt(n));
    const k = 4.0 / 3.0 * @tan(step / 4);
    const cs = @cos(ce.phi);
    const sn = @sin(ce.phi);
    const at = struct {
        fn f(c: Center, cs_: f64, sn_: f64, x: f64, y: f64) P {
            return .{ cs_ * x - sn_ * y + c.c[0], sn_ * x + cs_ * y + c.c[1] };
        }
    }.f;
    var t = ce.t1;
    for (0..n) |i| {
        const t2 = t + step;
        const c1 = at(ce, cs, sn, ce.rx * (@cos(t) - k * @sin(t)), ce.ry * (@sin(t) + k * @cos(t)));
        const c2 = at(ce, cs, sn, ce.rx * (@cos(t2) + k * @sin(t2)), ce.ry * (@sin(t2) - k * @cos(t2)));
        const end = if (i + 1 == n) a.to else at(ce, cs, sn, ce.rx * @cos(t2), ce.ry * @sin(t2));
        out[i] = .{ c1, c2, end };
        t = t2;
    }
    return n;
}

test "pathdata: a half circle is two cubics that end on the arc" {
    var out: [4][3]P = undefined;
    const n = arcCubics(.{ 10, 0 }, .{ .rx = 10, .ry = 10, .rot = 0, .large = false, .sweep = true, .to = .{ -10, 0 } }, &out);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectApproxEqAbs(@as(f64, 0), out[0][2][0], 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 10), out[0][2][1], 1e-9);
    try std.testing.expectEqual(@as(f64, -10), out[1][2][0]);
}

fn arcPoints(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(P), from: P, a: Arc, tol: f64) !void {
    const ce = center(from, a) orelse {
        try out.append(gpa, a.to);
        return;
    };
    const r = @max(ce.rx, ce.ry);
    // The step angle that keeps the chord within `tol` of the arc.
    const step = 2 * std.math.acos(std.math.clamp(1 - tol / r, -1, 1));
    const want = @ceil(@abs(ce.dt) / @max(step, 1e-3));
    const n: usize = @intFromFloat(std.math.clamp(want, 2, 1000));
    const cs = @cos(ce.phi);
    const sn = @sin(ce.phi);
    for (1..n) |i| {
        const t = ce.t1 + ce.dt * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n));
        const ex = ce.rx * @cos(t);
        const ey = ce.ry * @sin(t);
        try out.append(gpa, .{ cs * ex - sn * ey + ce.c[0], sn * ex + cs * ey + ce.c[1] });
    }
    // The end point exactly.
    try out.append(gpa, a.to);
}

/// The segments of each subpath in the other direction. The curves stay
/// curves: a cubic swaps its control points, and an arc flips its sweep.
/// A close can stand anywhere. What follows it with no move begins at the
/// start of the closed subpath, and gets a move of its own here.
pub fn reverse(gpa: std.mem.Allocator, segs: []const Seg) ![]Seg {
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    var start: P = .{ 0, 0 };
    var i: usize = 0;
    while (i < segs.len) {
        const moved = segs[i] == .move;
        if (moved) {
            start = segs[i].move;
            i += 1;
        }
        // The body: the segments up to the next move or close.
        var j = i;
        while (j < segs.len and segs[j] != .move and segs[j] != .close) j += 1;
        const body = segs[i..j];
        const closed = j < segs.len and segs[j] == .close;
        i = if (closed) j + 1 else j;
        // A close after a close draws nothing.
        if (body.len == 0 and !moved) continue;
        try out.append(gpa, .{ .move = if (body.len > 0) body[body.len - 1].end() orelse start else start });
        var k = body.len;
        while (k > 0) {
            k -= 1;
            // The start point of the segment.
            const prev = if (k > 0) body[k - 1].end() orelse start else start;
            try out.append(gpa, switch (body[k]) {
                .line => .{ .line = prev },
                .cubic => |c| .{ .cubic = .{ c[1], c[0], prev } },
                .quad => |q| .{ .quad = .{ q[0], prev } },
                .arc => |a| .{ .arc = .{ .rx = a.rx, .ry = a.ry, .rot = a.rot, .large = a.large, .sweep = !a.sweep, .to = prev } },
                .move, .close => unreachable,
            });
        }
        if (closed) try out.append(gpa, .close);
    }
    return out.toOwnedSlice(gpa);
}

test "pathdata: a reverse of a path with a close at any place" {
    const gpa = std.testing.allocator;
    const cases = [_][2][]const u8{
        .{ "M 1 2 L 3 4 L 5 6 Z", "M 5 6 L 3 4 L 1 2 Z" },
        .{ "M 1 2 Z", "M 1 2 Z" },
        .{ "M 1 2 Z Z", "M 1 2 Z" },
        .{ "M 1 2 Z L 3 4", "M 1 2 Z M 3 4 L 1 2" },
        .{ "M 1 2 L 3 4 Z Z Z L 5 6 L 7 8 Z M 9 9", "M 3 4 L 1 2 Z M 7 8 L 5 6 L 1 2 Z M 9 9" },
        .{ "M 1 2 M 3 4 L 5 6", "M 1 2 M 5 6 L 3 4" },
    };
    for (cases) |c| {
        const segs = try parse(gpa, c[0]);
        defer gpa.free(segs);
        const want = try parse(gpa, c[1]);
        defer gpa.free(want);
        const got = try reverse(gpa, segs);
        defer gpa.free(got);
        try std.testing.expectEqualDeep(want, got);
    }
}

test "pathdata: random paths keep each segment in a reverse, and a third one is as the first" {
    const gpa = std.testing.allocator;
    var prng = std.Random.DefaultPrng.init(2901);
    const r = prng.random();
    for (0..3000) |_| {
        var segs: [12]Seg = undefined;
        const n = 1 + r.uintLessThan(usize, segs.len);
        for (segs[0..n], 0..) |*s, i| {
            const p: P = .{ @floatFromInt(i), @floatFromInt(r.uintLessThan(u8, 9)) };
            s.* = switch (if (i == 0) 0 else r.uintLessThan(u8, 8)) {
                0 => .{ .move = p },
                1, 2, 3 => .close,
                4 => .{ .cubic = .{ .{ 1, p[1] }, .{ p[0], 2 }, p } },
                5 => .{ .quad = .{ .{ 1, p[1] }, p } },
                6 => .{ .arc = .{ .rx = 3, .ry = 2, .rot = 10, .large = false, .sweep = r.boolean(), .to = p } },
                else => .{ .line = p },
            };
        }
        const one = try reverse(gpa, segs[0..n]);
        defer gpa.free(one);
        const two = try reverse(gpa, one);
        defer gpa.free(two);
        const three = try reverse(gpa, two);
        defer gpa.free(three);
        try std.testing.expectEqualDeep(one, three);
        var a: usize = 0;
        var b: usize = 0;
        for (segs[0..n]) |s| a += @intFromBool(s != .move and s != .close);
        for (one) |s| b += @intFromBool(s != .move and s != .close);
        try std.testing.expectEqual(a, b);
    }
}

/// The length of a list of points, with the closing side when `closed`.
pub fn polyLength(pts: []const P, closed: bool) f64 {
    var len: f64 = 0;
    if (pts.len < 2) return 0;
    for (pts[0 .. pts.len - 1], pts[1..]) |a, b| len += std.math.hypot(b[0] - a[0], b[1] - a[1]);
    if (closed) len += std.math.hypot(pts[0][0] - pts[pts.len - 1][0], pts[0][1] - pts[pts.len - 1][1]);
    return len;
}

/// The point and the direction in degrees (0 along +x, 90 along +y) at
/// the fraction `t` of the length of all the subpaths, in order.
pub const At = struct { p: P, angle: f64 };

pub fn pointAt(f: Flat, t_in: f64) ?At {
    var total: f64 = 0;
    for (f.subs) |s| total += polyLength(s.pts, s.closed);
    const t = std.math.clamp(t_in, 0, 1);
    var want = t * total;
    var last: ?At = null;
    for (f.subs) |s| {
        const n = s.pts.len;
        if (n == 0) continue;
        const sides = if (s.closed) n else n - 1;
        for (0..sides) |i| {
            const a = s.pts[i];
            const b = s.pts[(i + 1) % n];
            const l = std.math.hypot(b[0] - a[0], b[1] - a[1]);
            if (l == 0) continue;
            const ang = std.math.radiansToDegrees(std.math.atan2(b[1] - a[1], b[0] - a[0]));
            if (want <= l) {
                const u = want / l;
                return .{ .p = .{ a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u }, .angle = ang };
            }
            want -= l;
            last = .{ .p = b, .angle = ang };
        }
        if (last == null) last = .{ .p = s.pts[0], .angle = 0 };
    }
    return last;
}

const testing = std.testing;

test "pathdata: parse makes each command absolute" {
    const gpa = testing.allocator;
    const segs = try parse(gpa, "m10 10 h 20 v20 l-5-5 c 0 10 10 10 10 0 s 10 -10 10 0 q 5 5 10 0 t 10 0 a 5 5 0 0 1 10 0 z");
    defer gpa.free(segs);
    const text = try format(gpa, segs);
    defer gpa.free(text);
    // S and T are written as C and Q with the reflected control points.
    try testing.expectEqualStrings("M 10 10 L 30 10 L 30 30 L 25 25 C 25 35 35 35 35 25 C 35 15 45 15 45 25 Q 50 30 55 25 Q 60 20 65 25 A 5 5 0 0 1 75 25 Z", text);
    try testing.expectEqual(@as(usize, 1 + 1 + 1 + 1 + 3 + 3 + 2 + 2 + 1), pointCount(segs));
}

test "pathdata: errors" {
    const gpa = testing.allocator;
    try testing.expectError(error.BadPath, parse(gpa, "L 1 1"));
    try testing.expectError(error.BadPath, parse(gpa, "M 1"));
    try testing.expectError(error.BadPath, parse(gpa, "M 1 1 X 2 2"));
    try testing.expectError(error.BadPath, parse(gpa, "M 0 0 A 5 5 0 2 1 3 3"));
    const e = try parse(gpa, "  ");
    try testing.expectEqual(@as(usize, 0), e.len);
}

test "pathdata: flatten, reverse, and the point at a fraction" {
    const gpa = testing.allocator;
    const segs = try parse(gpa, "M 0 0 L 10 0 L 10 10 Z M 20 0 L 30 0");
    defer gpa.free(segs);
    var f = try flatten(gpa, segs, 0.25);
    defer f.deinit(gpa);
    try testing.expectEqual(@as(usize, 2), f.subs.len);
    try testing.expect(f.subs[0].closed);
    try testing.expect(!f.subs[1].closed);
    try testing.expectEqual(@as(usize, 3), f.subs[0].pts.len);
    // Lengths: 10 + 10 + 14.14 and 10.
    const mid = pointAt(f, 0).?;
    try testing.expectEqual(P{ 0, 0 }, mid.p);
    const end = pointAt(f, 1).?;
    try testing.expectEqual(P{ 30, 0 }, end.p);
    const q = pointAt(f, 5.0 / 44.142135623730950).?;
    try testing.expectApproxEqAbs(@as(f64, 5), q.p[0], 1e-9);
    const r = try reverse(gpa, segs);
    defer gpa.free(r);
    const text = try format(gpa, r);
    defer gpa.free(text);
    try testing.expectEqualStrings("M 10 10 L 10 0 L 0 0 Z M 30 0 L 20 0", text);
}

test "pathdata: a half circle arc flattens on its circle" {
    const gpa = testing.allocator;
    const segs = try parse(gpa, "M 0 0 A 10 10 0 0 1 20 0");
    defer gpa.free(segs);
    var f = try flatten(gpa, segs, 0.1);
    defer f.deinit(gpa);
    for (f.all) |p| try testing.expectApproxEqAbs(@as(f64, 10), std.math.hypot(p[0] - 10, p[1]), 1e-9);
    // The sweep flag 1 goes through y < 0 (clockwise on the screen).
    try testing.expect(f.all[f.all.len / 2][1] < 0);
}
