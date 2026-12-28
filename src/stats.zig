//! Frame statistics. Each stage keeps its last 4 096 samples in a ring.
//! The rings (197 KB) are a block of their own that only the app of the
//! main interpreter has: a child app counts and sums its stages, but
//! keeps no samples (ztk#2449).
//! `report` prints the counts and the 50th and 99th percentile of each
//! stage in microseconds. A frame whose stages need more than 100 ms
//! gives one line at once, and at most one line in each second. The
//! caller gives the time, so a test with a manual clock gets exact
//! results.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");

pub const Stage = enum { events, style, layout, paint, render };
const stage_count = @typeInfo(Stage).@"enum".field_names.len;
const ring_size = 4096;

pub const slow_us: i64 = 100_000;
pub const late_us: i64 = 16_666;

/// The samples of each stage and the frame times.
pub const Rings = struct {
    samples: [stage_count][ring_size]i64 = @splat(@splat(0)),
    /// The sum of the stage times of each frame.
    totals: [ring_size]i64 = @splat(0),
};

pub const Stats = struct {
    /// Null: no samples, so no percentiles.
    rings: ?*Rings = null,
    counts: [stage_count]u64 = @splat(0),
    /// The sum of the time of each stage since the start, in us.
    stage_total: [stage_count]i64 = @splat(0),
    started: [stage_count]i64 = @splat(0),
    /// The sum of the stage times of the frame in progress.
    frame_total: i64 = 0,
    frame_stage: [stage_count]i64 = @splat(0),
    frames: u64 = 0,
    /// Frames whose stages needed more than 16 666 us.
    late: u64 = 0,
    /// Frames whose stages needed more than 100 ms.
    slow: u64 = 0,
    /// From the process start to the end of the first draw.
    first_frame_us: i64 = 0,
    /// The time of the last line about a slow frame, or null before the
    /// first. A default of all zeros keeps the default Stats out of the
    /// data of the program: one nonzero field put its 196,800 bytes there
    /// (ztk#845).
    last_slow_us: ?i64 = null,
    /// The sum and the count of the rows that a backend wrote.
    rows_sum: u64 = 0,
    rows_frames: u64 = 0,
    /// The stage times of the frames that ended inside the open `events`
    /// stage. A handler of a frame event draws a whole frame, and that
    /// time is not the time of the handlers.
    nested_us: i64 = 0,
    /// Set by the owner when it wants the slow line. Null: no line.
    slow_out: ?*std.Io.Writer = null,

    pub fn begin(s: *Stats, stage: Stage, now_us: i64) void {
        s.started[@backingInt(stage)] = now_us;
        if (stage == .events) s.nested_us = 0;
    }

    pub fn end(s: *Stats, stage: Stage, now_us: i64) void {
        const i = @backingInt(stage);
        var d = @max(now_us - s.started[i], 0);
        if (stage == .events) {
            d = @max(d - s.nested_us, 0);
            s.nested_us = 0;
        }
        if (s.rings) |g| g.samples[i][@intCast(s.counts[i] % ring_size)] = d;
        s.counts[i] += 1;
        s.frame_stage[i] += d;
        s.stage_total[i] += d;
        s.frame_total += d;
    }

    pub fn rows(s: *Stats, n: u64) void {
        s.rows_sum += n;
        s.rows_frames += 1;
    }

    pub fn frameDone(s: *Stats, now_us: i64) void {
        s.nested_us += s.frame_total;
        if (s.rings) |g| g.totals[@intCast(s.frames % ring_size)] = s.frame_total;
        s.frames += 1;
        if (s.frame_total > late_us) s.late += 1;
        if (s.frame_total > slow_us) s.slow += 1;
        if (s.frame_total > slow_us and (s.last_slow_us == null or now_us - s.last_slow_us.? >= 1_000_000)) {
            s.last_slow_us = now_us;
            if (s.slow_out) |w| {
                w.print("ztk: slow frame {d} us: events {d}, style {d}, layout {d}, paint {d}, render {d}\n", .{
                    s.frame_total, s.frame_stage[0], s.frame_stage[1], s.frame_stage[2], s.frame_stage[3], s.frame_stage[4],
                }) catch {};
            }
        }
        s.frame_total = 0;
        s.frame_stage = @splat(0);
    }

    /// The last `out.len` or fewer samples of `stage`, oldest first.
    pub fn recent(s: *const Stats, stage: usize, out: []i64) []i64 {
        const g = s.rings orelse return out[0..0];
        return lastOf(&g.samples[stage], s.counts[stage], out);
    }

    /// The last `out.len` or fewer frame times, oldest first.
    pub fn recentTotals(s: *const Stats, out: []i64) []i64 {
        const g = s.rings orelse return out[0..0];
        return lastOf(&g.totals, s.frames, out);
    }

    fn percentile(s: *const Stats, stage: usize, p: u32) i64 {
        const g = s.rings orelse return 0;
        return percentileOf(g.samples[stage][0..@intCast(@min(s.counts[stage], ring_size))], p);
    }

    /// Prints the counts and the 50th and 99th percentile of each stage.
    pub fn report(s: *const Stats, w: *std.Io.Writer) !void {
        try w.print("frames: {d}\nlate: {d}\nfirst frame: {d} us\n", .{ s.frames, s.late, s.first_frame_us });
        inline for (@typeInfo(Stage).@"enum".field_names, 0..) |f_name, i| {
            try w.print("{s}: count {d}, p50 {d} us, p99 {d} us, max {d} us\n", .{ f_name, s.counts[i], s.percentile(i, 50), s.percentile(i, 99), s.percentile(i, 100) });
        }
        const t: []const i64 = if (s.rings) |g| g.totals[0..@intCast(@min(s.frames, ring_size))] else &.{};
        try w.print("frame: p50 {d} us, p99 {d} us, max {d} us\n", .{ percentileOf(t, 50), percentileOf(t, 99), percentileOf(t, 100) });
        if (s.rows_frames > 0) try w.print("rows written: mean {d}\n", .{s.rows_sum / s.rows_frames});
    }
};

/// The last `out.len` or fewer of the `count` samples written into `ring`.
fn lastOf(ring: []const i64, count: u64, out: []i64) []i64 {
    const n: usize = @intCast(@min(count, out.len, ring.len));
    for (out[0..n], 0..) |*o, k| o.* = ring[@intCast((count - n + k) % ring.len)];
    return out[0..n];
}

/// The `p` percentile of the samples; 100 is the largest.
pub fn percentileOf(samples: []const i64, p: u32) i64 {
    const n = samples.len;
    if (n == 0) return 0;
    var buf: [ring_size]i64 = undefined;
    @memcpy(buf[0..n], samples);
    sort.stable(i64, buf[0..n], {}, std.sort.asc(i64));
    return buf[@min((n * p) / 100, n - 1)];
}

const testing = std.testing;

test "stats: report of three frames" {
    var g: Rings = .{};
    var s: Stats = .{ .rings = &g };
    var now: i64 = 0;
    for (0..3) |_| {
        inline for (@typeInfo(Stage).@"enum".field_values) |f_value| {
            const st: Stage = @fromBackingInt(@intCast(f_value));
            s.begin(st, now);
            now += 100;
            s.end(st, now);
        }
        s.frameDone(now);
    }
    var buf: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try s.report(&w);
    const text = w.buffered();
    try testing.expect(std.mem.indexOf(u8, text, "frames: 3") != null);
    try testing.expect(std.mem.indexOf(u8, text, "paint: count 3, p50 100 us, p99 100 us") != null);
    try testing.expect(std.mem.indexOf(u8, text, "render: count 3") != null);
}

test "stats: a slow frame prints one line in a second" {
    var g: Rings = .{};
    var s: Stats = .{ .rings = &g };
    var out_buf: [512]u8 = undefined;
    var out: std.Io.Writer = .fixed(&out_buf);
    s.slow_out = &out;
    s.begin(.paint, 0);
    s.end(.paint, 150_000);
    s.frameDone(150_000);
    s.begin(.paint, 200_000);
    s.end(.paint, 350_000);
    s.frameDone(350_000);
    const text = out.buffered();
    try testing.expect(std.mem.startsWith(u8, text, "ztk: slow frame 150000 us"));
    try testing.expect(std.mem.count(u8, text, "slow frame") == 1);
    try testing.expectEqual(@as(u64, 2), s.late);
}

test "stats: a frame drawn inside the events stage does not count twice" {
    var g: Rings = .{};
    var s: Stats = .{ .rings = &g };
    s.begin(.events, 0);
    // A frame event: its handler draws a frame of 500 ms.
    s.begin(.render, 1_000);
    s.end(.render, 501_000);
    s.frameDone(501_000);
    s.end(.events, 502_000);
    s.frameDone(502_000);
    try testing.expectEqual(@as(i64, 2_000), g.samples[@backingInt(Stage.events)][0]);
    try testing.expectEqual(@as(i64, 2_000), g.totals[1]);
}

test "stats: with no rings the counts still add up" {
    var s: Stats = .{};
    s.begin(.paint, 0);
    s.end(.paint, 300);
    s.frameDone(300);
    var out: [4]i64 = undefined;
    try testing.expectEqual(@as(usize, 0), s.recent(@backingInt(Stage.paint), &out).len);
    try testing.expectEqual(@as(u64, 1), s.frames);
    try testing.expectEqual(@as(i64, 300), s.stage_total[@backingInt(Stage.paint)]);
    var buf: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try s.report(&w);
    try testing.expect(std.mem.indexOf(u8, w.buffered(), "paint: count 1, p50 0 us") != null);
}
