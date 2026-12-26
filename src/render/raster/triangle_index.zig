//! Bound consecutive runs of triangles once for a large mesh. A tile
//! can skip whole runs, while the survivors still reach the coverage
//! sum in the original order. No per-tile allocation or sorting.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const max_groups = 256;
const min_triangles = 8;
const Box = @Vector(4, f32);

pub const Groups = struct {
    boxes: [max_groups]Box,
    stride: usize,

    /// Each group starts on a triangle and stores min x, min y, -max x,
    /// -max y. An invalid vertex or a non-finite sum uses the ordinary scan.
    pub fn build(self: *Groups, idx: []const u32, points: []const [6]f32) ?*const Groups {
        const triangles = idx.len / 3;
        if (triangles < min_triangles * 4) return null;
        self.stride = 3 * @max(min_triangles, (triangles + max_groups - 1) / max_groups);
        var begin: usize = 0;
        var group: usize = 0;
        while (begin < triangles * 3) : (begin += self.stride) {
            var box: Box = @splat(std.math.inf(f32));
            const end = @min(begin + self.stride, triangles * 3);
            for (idx[begin..end]) |id| {
                if (id >= points.len) return null;
                const p = position(points[id]);
                if (!std.math.isFinite(p[0]) or !std.math.isFinite(p[1])) return null;
                box = @min(box, Box{ p[0], p[1], -p[0], -p[1] });
            }
            self.boxes[group] = box;
            group += 1;
        }
        return self;
    }
};

pub inline fn position(p: [6]f32) [2]f32 {
    return .{ p[0] + p[2] + p[4], p[1] + p[3] + p[5] };
}

pub const Runs = struct {
    groups: ?*const Groups,
    rest: []const u32,
    query: Box,
    group: usize = 0,

    pub fn init(groups: ?*const Groups, idx: []const u32, x0: f32, y0: f32, x1: f32, y1: f32) Runs {
        return .{ .groups = groups, .rest = idx[0 .. idx.len - idx.len % 3], .query = .{ x1, y1, -x0, -y0 } };
    }
    pub fn next(r: *Runs) ?[]const u32 {
        if (r.rest.len == 0) return null;
        const g = r.groups orelse {
            const slice = r.rest;
            r.rest = &.{};
            return slice;
        };
        while (r.rest.len > 0) {
            const n = @min(g.stride, r.rest.len);
            const slice = r.rest[0..n];
            r.rest = r.rest[n..];
            const box = g.boxes[r.group];
            r.group += 1;
            if (@reduce(.And, box < r.query)) return slice;
        }
        return null;
    }
};

test "group boundaries preserve index order and ignore incomplete triangles" {
    var groups: Groups = undefined;
    const points = [_][6]f32{ .{ 0, 0, 0, 0, 0, 0 }, .{ 0, 0, 100, 70, 2, 3 } };
    var idx: [100]u32 = undefined;
    @memset(&idx, 0);
    @memset(idx[24..48], 1);
    @memset(idx[96..], 1);
    const g = groups.build(&idx, &points);
    try std.testing.expect(g != null);
    var runs = Runs.init(g, &idx, 101, 72, 103, 74);
    try std.testing.expect(runs.next().?.ptr == idx[24..].ptr);
    try std.testing.expectEqual(@as(usize, 3), runs.next().?.len);
    try std.testing.expect(runs.next() == null);
    const invalid = [_][6]f32{ points[0], .{ std.math.inf(f32), 0, 0, 0, 0, 0 } };
    try std.testing.expect(groups.build(&idx, &invalid) == null);
    idx[98] = 2;
    try std.testing.expect(groups.build(&idx, &points) == null);
}
