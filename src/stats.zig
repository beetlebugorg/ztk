//! Frame statistics. Each stage keeps its last 4 096 samples in a ring.
//! `report` prints the counts and the 50th and 99th percentile of each
//! stage in microseconds. A frame whose stages need more than 100 ms
//! gives one line at once, and at most one line in each second. The
//! caller gives the time, so a test with a manual clock gets exact
//! results.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Stage = enum { events, style, layout, paint, render };
const stage_count = @typeInfo(Stage).@"enum".field_names.len;
const ring_size = 4096;

pub const slow_us: i64 = 100_000;
pub const late_us: i64 = 16_666;

pub const Stats = struct {
    samples: [stage_count][ring_size]i64 = @splat(@splat(0)),
    counts: [stage_count]u64 = @splat(0),
    /// The sum of the time of each stage since the start, in us.
    stage_total: [stage_count]i64 = @splat(0),
    started: [stage_count]i64 = @splat(0),
    /// The sum of the stage times of each frame, in a ring.
    totals: [ring_size]i64 = @splat(0),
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
        s.samples[i][@intCast(s.counts[i] % ring_size)] = d;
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
        s.totals[@intCast(s.frames % ring_size)] = s.frame_total;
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
        return lastOf(&s.samples[stage], s.counts[stage], out);
    }

    /// The last `out.len` or fewer frame times, oldest first.
    pub fn recentTotals(s: *const Stats, out: []i64) []i64 {
        return lastOf(&s.totals, s.frames, out);
    }

    fn percentile(s: *const Stats, stage: usize, p: u32) i64 {
        return percentileOf(s.samples[stage][0..@intCast(@min(s.counts[stage], ring_size))], p);
    }

    /// Prints the counts and the 50th and 99th percentile of each stage.
    pub fn report(s: *const Stats, w: *std.Io.Writer) !void {
        try w.print("frames: {d}\nlate: {d}\nfirst frame: {d} us\n", .{ s.frames, s.late, s.first_frame_us });
        inline for (@typeInfo(Stage).@"enum".field_names, 0..) |f_name, i| {
            try w.print("{s}: count {d}, p50 {d} us, p99 {d} us, max {d} us\n", .{ f_name, s.counts[i], s.percentile(i, 50), s.percentile(i, 99), s.percentile(i, 100) });
        }
        const t = s.totals[0..@intCast(@min(s.frames, ring_size))];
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
    std.mem.sort(i64, buf[0..n], {}, std.sort.asc(i64));
    return buf[@min((n * p) / 100, n - 1)];
}

const testing = std.testing;

test "stats: report of three frames" {
    var s: Stats = .{};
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
    var s: Stats = .{};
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
    var s: Stats = .{};
    s.begin(.events, 0);
    // A frame event: its handler draws a frame of 500 ms.
    s.begin(.render, 1_000);
    s.end(.render, 501_000);
    s.frameDone(501_000);
    s.end(.events, 502_000);
    s.frameDone(502_000);
    try testing.expectEqual(@as(i64, 2_000), s.samples[@backingInt(Stage.events)][0]);
    try testing.expectEqual(@as(i64, 2_000), s.totals[1]);
}
