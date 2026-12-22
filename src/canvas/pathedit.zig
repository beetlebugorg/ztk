//! The changes of the segments of a path item by the commands of Tk
//! (ticket C2 of docs/dev/canvas-scene.md, ztk#1249): `scale`, `insert`,
//! and `dchars`.
//!
//! An index of a path counts the numbers of `coords`, so it names a
//! point: an end point or a control point of a segment.
//!
//! `scaled` maps each point. An arc keeps its form under one factor on
//! both axes: its radii scale, and a mirror turns its sweep and its axis
//! angle around. With two factors it becomes cubic curves first
//! (`pathdata.arcCubics`), as a scaled arc with a turned axis has other
//! radii and another angle.
//!
//! `inserted` puts lines before the segment that has the point. Before
//! the start of a subpath, the first new point is the new start. At the
//! end, the lines go on from the last point, before a last close.
//!
//! `deleted` drops a segment that loses its end point. A cubic that loses
//! one control point becomes a quadratic, and a curve that loses each
//! control point becomes a line. A subpath that loses its start begins at
//! the end of its next segment, and a subpath with no point goes away.
//!
//! `split` gives the closed subpaths and the open ones apart, for a
//! stroke on one side of the outline (ztk#1256).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const pathdata = @import("../draw/pathdata.zig");
const Seg = pathdata.Seg;
const P = pathdata.P;
const Widget = @import("../widget.zig").Widget;
const ItemT = @import("canvas.zig").ItemT;

/// Gives a path item the segments `segs` of the memory of the
/// application. The item owns them after the call; on an error, the
/// caller does.
pub fn replace(w: *Widget, item: *ItemT, segs: []Seg) !void {
    const gpa = w.app.gpa;
    const pts = try gpa.alloc(f64, 2 * pathdata.pointCount(segs));
    defer gpa.free(pts);
    pathdata.points(segs, pts);
    try @import("create.zig").setCoords(w, item, pts);
    const e = item.exm();
    e.gpa.free(e.segs);
    e.segs = segs;
}

/// The segments scaled by sx and sy around the point (ox, oy).
pub fn scaled(gpa: std.mem.Allocator, segs: []const Seg, ox: f64, oy: f64, sx: f64, sy: f64) ![]Seg {
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    const even = @abs(sx) == @abs(sy);
    const map = struct {
        fn f(p: P, o: P, s: P) P {
            return .{ o[0] + (p[0] - o[0]) * s[0], o[1] + (p[1] - o[1]) * s[1] };
        }
    }.f;
    const o: P = .{ ox, oy };
    const s: P = .{ sx, sy };
    var cur: P = .{ 0, 0 };
    var begin: P = cur;
    for (segs) |sg| {
        switch (sg) {
            .move => |p| {
                begin = p;
                try out.append(gpa, .{ .move = map(p, o, s) });
            },
            .line => |p| try out.append(gpa, .{ .line = map(p, o, s) }),
            .cubic => |c| try out.append(gpa, .{ .cubic = .{ map(c[0], o, s), map(c[1], o, s), map(c[2], o, s) } }),
            .quad => |q| try out.append(gpa, .{ .quad = .{ map(q[0], o, s), map(q[1], o, s) } }),
            .arc => |a| if (even) {
                const mirror = sx * sy < 0;
                try out.append(gpa, .{ .arc = .{
                    .rx = a.rx * @abs(sx),
                    .ry = a.ry * @abs(sx),
                    .rot = if (mirror) 0 - a.rot else a.rot,
                    .large = a.large,
                    .sweep = a.sweep != mirror,
                    .to = map(a.to, o, s),
                } });
            } else {
                var cubics: [4][3]P = undefined;
                const n = pathdata.arcCubics(cur, a, &cubics);
                for (cubics[0..n]) |c| try out.append(gpa, .{ .cubic = .{ map(c[0], o, s), map(c[1], o, s), map(c[2], o, s) } });
                if (n == 0) try out.append(gpa, .{ .line = map(a.to, o, s) });
            },
            .close => try out.append(gpa, .close),
        }
        cur = sg.end() orelse begin;
    }
    return out.toOwnedSlice(gpa);
}

/// The subpaths of path data: those that close, and the others.
pub const Split = struct { closed: []Seg, open: []Seg };

/// Splits the subpaths into those that close and the others. A subpath
/// that goes on after a close gets its own move.
pub fn split(gpa: std.mem.Allocator, segs: []const Seg) !Split {
    var out: [2]std.ArrayListUnmanaged(Seg) = .{ .empty, .empty };
    errdefer for (&out) |*o| o.deinit(gpa);
    var begin: P = .{ 0, 0 };
    var i: usize = 0;
    while (i < segs.len) {
        var end = i + 1;
        while (end < segs.len and segs[end - 1] != .close and segs[end] != .move) end += 1;
        const o = &out[if (segs[end - 1] == .close) 0 else 1];
        if (segs[i] == .move) begin = segs[i].move else try o.append(gpa, .{ .move = begin });
        try o.appendSlice(gpa, segs[i..end]);
        i = end;
    }
    const closed = try out[0].toOwnedSlice(gpa);
    errdefer gpa.free(closed);
    return .{ .closed = closed, .open = try out[1].toOwnedSlice(gpa) };
}

fn segPoints(s: Seg) usize {
    return pathdata.pointCount(&.{s});
}

/// The segments with the points of `new` before the point `at`, or at the
/// end for the count of the points.
pub fn inserted(gpa: std.mem.Allocator, segs: []const Seg, at: usize, new: []const P) ![]Seg {
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    // The place of the segment that has the point.
    var k: usize = 0;
    var left = at;
    while (k < segs.len) : (k += 1) {
        const n = segPoints(segs[k]);
        if (left < n) break;
        left -= n;
    }
    // At the end: before the closes that end the data.
    const at_end = k == segs.len;
    if (at_end) while (k > 0 and segs[k - 1] == .close) : (k -= 1) {};
    try out.appendSlice(gpa, segs[0..k]);
    if (new.len > 0) {
        const start = k == 0 or (!at_end and segs[k] == .move);
        for (new, 0..) |p, i| try out.append(gpa, if (start and i == 0) .{ .move = p } else .{ .line = p });
        if (start and k < segs.len and segs[k] == .move) {
            try out.append(gpa, .{ .line = segs[k].move });
            k += 1;
        }
    }
    try out.appendSlice(gpa, segs[k..]);
    return out.toOwnedSlice(gpa);
}

/// The segments with no point from `from` up to `to`.
pub fn deleted(gpa: std.mem.Allocator, segs: []const Seg, from: usize, to: usize) ![]Seg {
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    errdefer out.deinit(gpa);
    var at: usize = 0;
    // The start of the subpath went away, and no later point is the start yet.
    var headless = false;
    for (segs) |s| {
        const n = segPoints(s);
        const first = at;
        at += n;
        if (s == .close) {
            if (!headless) try out.append(gpa, s);
            continue;
        }
        const gone = struct {
            fn f(i: usize, a: usize, b: usize) bool {
                return i >= a and i < b;
            }
        }.f;
        if (gone(at - 1, from, to)) {
            if (s == .move) headless = true;
            continue;
        }
        if (s == .move) headless = false;
        if (headless) {
            headless = false;
            try out.append(gpa, .{ .move = s.end().? });
            continue;
        }
        try out.append(gpa, switch (s) {
            .cubic => |c| blk: {
                const a = gone(first, from, to);
                const b = gone(first + 1, from, to);
                if (a and b) break :blk .{ .line = c[2] };
                if (a or b) break :blk .{ .quad = .{ if (a) c[1] else c[0], c[2] } };
                break :blk s;
            },
            .quad => |q| if (gone(first, from, to)) .{ .line = q[1] } else s,
            else => s,
        });
    }
    return out.toOwnedSlice(gpa);
}

const testing = std.testing;

fn expectText(want: []const u8, segs: []Seg) !void {
    defer testing.allocator.free(segs);
    const t = try pathdata.format(testing.allocator, segs);
    defer testing.allocator.free(t);
    try testing.expectEqualStrings(want, t);
}

test "pathedit: split the closed subpaths from the open ones" {
    const gpa = testing.allocator;
    const s = try pathdata.parse(gpa, "M 0 0 L 9 0 L 9 9 Z L 5 5 M 1 1 L 2 2 M 3 3 L 4 4 L 4 3 Z");
    defer gpa.free(s);
    const r = try split(gpa, s);
    try expectText("M 0 0 L 9 0 L 9 9 Z M 3 3 L 4 4 L 4 3 Z", r.closed);
    try expectText("M 0 0 L 5 5 M 1 1 L 2 2", r.open);
}

test "pathedit: insert before a point, a start, a curve, and at the end" {
    const gpa = testing.allocator;
    const s = try pathdata.parse(gpa, "M 0 0 L 10 0 C 1 1 2 2 3 3 Z M 50 50 L 60 60 Z");
    defer gpa.free(s);
    try expectText("M 9 9 L 0 0 L 10 0 C 1 1 2 2 3 3 Z M 50 50 L 60 60 Z", try inserted(gpa, s, 0, &.{.{ 9, 9 }}));
    try expectText("M 0 0 L 9 9 L 8 8 L 10 0 C 1 1 2 2 3 3 Z M 50 50 L 60 60 Z", try inserted(gpa, s, 1, &.{ .{ 9, 9 }, .{ 8, 8 } }));
    // The middle of a curve: before the curve.
    try expectText("M 0 0 L 10 0 L 9 9 C 1 1 2 2 3 3 Z M 50 50 L 60 60 Z", try inserted(gpa, s, 3, &.{.{ 9, 9 }}));
    try expectText("M 0 0 L 10 0 C 1 1 2 2 3 3 Z M 9 9 L 50 50 L 60 60 Z", try inserted(gpa, s, 5, &.{.{ 9, 9 }}));
    try expectText("M 0 0 L 10 0 C 1 1 2 2 3 3 Z M 50 50 L 60 60 L 9 9 Z", try inserted(gpa, s, 7, &.{.{ 9, 9 }}));
    try expectText("M 9 9 L 8 8", try inserted(gpa, &.{}, 0, &.{ .{ 9, 9 }, .{ 8, 8 } }));
}

test "pathedit: delete points of lines, curves, and starts" {
    const gpa = testing.allocator;
    const s = try pathdata.parse(gpa, "M 0 0 L 10 0 C 1 1 2 2 3 3 Q 4 4 5 5 Z M 50 50 L 60 60 Z");
    defer gpa.free(s);
    try expectText("M 0 0 C 1 1 2 2 3 3 Q 4 4 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 1, 2));
    try expectText("M 0 0 L 10 0 Q 2 2 3 3 Q 4 4 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 2, 3));
    try expectText("M 0 0 L 10 0 L 3 3 Q 4 4 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 2, 4));
    try expectText("M 0 0 L 10 0 Q 4 4 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 4, 5));
    try expectText("M 0 0 L 10 0 C 1 1 2 2 3 3 L 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 5, 6));
    try expectText("M 3 3 Q 4 4 5 5 Z M 50 50 L 60 60 Z", try deleted(gpa, s, 0, 2));
    try expectText("M 50 50 L 60 60 Z", try deleted(gpa, s, 0, 7));
    try expectText("", try deleted(gpa, s, 0, 9));
}

test "pathedit: a scale keeps or splits an arc" {
    const gpa = testing.allocator;
    const s = try pathdata.parse(gpa, "M 0 0 A 20 10 30 0 1 20 10 Z");
    defer gpa.free(s);
    try expectText("M 0 0 A 40 20 30 0 1 40 20 Z", try scaled(gpa, s, 0, 0, 2, 2));
    try expectText("M 0 0 A 40 20 -30 0 0 -40 20 Z", try scaled(gpa, s, 0, 0, -2, 2));
    // Each scale gives the points of the first path, scaled.
    var f = try pathdata.flatten(gpa, s, 0.001);
    defer f.deinit(gpa);
    for ([_]P{ .{ 3, 1 }, .{ -1, 2 }, .{ 1, 1.5 }, .{ -2, 2 }, .{ 2, -2 }, .{ -2, -2 } }) |k| {
        const t = try scaled(gpa, s, 5, 7, k[0], k[1]);
        defer gpa.free(t);
        try testing.expectEqual(@abs(k[0]) == @abs(k[1]), t[1] == .arc);
        var g = try pathdata.flatten(gpa, t, 0.001);
        defer g.deinit(gpa);
        for (f.all) |p| {
            const q: P = .{ 5 + (p[0] - 5) * k[0], 7 + (p[1] - 7) * k[1] };
            var best: f64 = std.math.inf(f64);
            for (g.subs[0].pts, 0..) |a, i| {
                const b = g.subs[0].pts[(i + 1) % g.subs[0].pts.len];
                best = @min(best, @import("items.zig").segDist(q[0], q[1], a[0], a[1], b[0], b[1]));
            }
            try testing.expect(best < 0.02);
        }
    }
}
