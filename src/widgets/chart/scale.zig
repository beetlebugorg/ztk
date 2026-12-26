//! The scales of the chart widget (ztk#2377): the nice ticks of a value
//! axis, the short form of a number (1.2K), and the step of the labels of
//! a time axis for its width.
//!
//! Nice ticks: the range over the count of ticks gives a raw step, and
//! the step is the first of 1, 2, and 5 times a power of ten that is at
//! least the raw step. The axis goes from the multiple of the step at or
//! below the least value to the one at or above the largest. A range of
//! one value grows to one step around it, and a range that starts above
//! zero and is near zero starts at zero, so a bar starts at its base.
//!
//! Time steps: the list of steps from a minute to a year, and the first
//! step whose count of labels in the range fits in the width at the
//! width of one label.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Ticks = struct {
    lo: f64,
    hi: f64,
    step: f64,

    /// The count of ticks from lo to hi.
    pub fn count(k: Ticks) usize {
        return @intFromFloat(@round((k.hi - k.lo) / k.step) + 1);
    }

    /// The value of tick `i`.
    pub fn at(k: Ticks, i: usize) f64 {
        return k.lo + @as(f64, @floatFromInt(i)) * k.step;
    }
};

/// The first of 1, 2, and 5 times a power of ten at or above `raw`.
pub fn niceStep(raw: f64) f64 {
    if (!(raw > 0) or !std.math.isFinite(raw)) return 1;
    const p = std.math.pow(f64, 10, @floor(std.math.log10(raw)));
    const f = raw / p;
    const m: f64 = if (f <= 1) 1 else if (f <= 2) 2 else if (f <= 5) 5 else 10;
    return m * p;
}

/// The largest value that an axis shows, so the length of an axis is
/// always a finite number.
pub const most = 1e300;

/// An axis: its two ends, with `lo` below `hi`, and its ticks.
pub const Axis = struct { lo: f64, hi: f64, ticks: Ticks };

/// The axis of values from `lo_in` to `hi_in`. `ymin` and `ymax` set an
/// end. Ends in the wrong order change places, and an end that all values
/// are past gives an axis of some length on its own side.
pub fn axis(lo_in: f64, hi_in: f64, ymin: ?f64, ymax: ?f64, want: usize) Axis {
    var lo = std.math.clamp(ymin orelse lo_in, -most, most);
    var hi = std.math.clamp(ymax orelse hi_in, -most, most);
    if (lo > hi) {
        if (ymin != null and ymax != null) {
            std.mem.swap(f64, &lo, &hi);
        } else if (ymin != null) {
            hi = lo + @max(@abs(lo) / 2, 1);
        } else lo = hi - @max(@abs(hi) / 2, 1);
    }
    const k = ticks(lo, hi, want);
    if (ymin == null or lo == hi) lo = k.lo;
    if (ymax == null or lo >= hi) hi = k.hi;
    return .{ .lo = lo, .hi = hi, .ticks = k };
}

/// The ticks of an axis with the values from `min` to `max`, with about
/// `want` intervals (at least 1).
pub fn ticks(min_in: f64, max_in: f64, want: usize) Ticks {
    var min = min_in;
    var max = max_in;
    if (!std.math.isFinite(min) or !std.math.isFinite(max) or min > max) {
        min = 0;
        max = 1;
    }
    // A range above zero that reaches down near zero starts at zero.
    if (min > 0 and min < max / 2) min = 0;
    if (max < 0 and max > min / 2) max = 0;
    // Values that a number can not tell apart well are one value.
    const size = @max(@abs(min), @abs(max));
    if (max - min <= size * 1e-12 or size < 1e-290) {
        if (size < 1e-290) {
            min = 0;
            max = 1;
        } else {
            const d = @abs(min) / 2;
            min -= d;
            max += d;
        }
    }
    const n: f64 = @floatFromInt(@max(want, 1));
    const step = niceStep((max - min) / n);
    return .{ .lo = @floor(min / step) * step, .hi = @ceil(max / step) * step, .step = step };
}

/// The short form of `v`: 1.2K, 3.4M, 5.6G, with one decimal under ten
/// of a unit and none above, and the plain number under a thousand and
/// from 1e15 on.
pub fn short(v: f64, buf: []u8) []const u8 {
    const a = @abs(v);
    // From a thousand T on, the exponent of `plain` is shorter.
    if (a >= 1e15) return plain(v, buf);
    const units = [_]struct { f64, u8 }{ .{ 1e12, 'T' }, .{ 1e9, 'G' }, .{ 1e6, 'M' }, .{ 1e3, 'K' } };
    for (units) |u| {
        if (a >= u[0]) {
            const x = v / u[0];
            if (@abs(x) < 10 and @round(x) != @round(x * 10) / 10) {
                return std.fmt.bufPrint(buf, "{d:.1}{c}", .{ x, u[1] }) catch buf[0..0];
            }
            return std.fmt.bufPrint(buf, "{d:.0}{c}", .{ x, u[1] }) catch buf[0..0];
        }
    }
    return plain(v, buf);
}

/// `v` with no trailing zeros of its decimals, at most 6 of them.
pub fn plain(v: f64, buf: []u8) []const u8 {
    // A very large or very small number has an exponent, as in Tcl.
    const m = @abs(v);
    if (m >= 1e15 or (m > 0 and m < 1e-6)) return std.fmt.bufPrint(buf, "{e}", .{v}) catch buf[0..0];
    if (v == @round(v)) return std.fmt.bufPrint(buf, "{d:.0}", .{v}) catch buf[0..0];
    const s = std.fmt.bufPrint(buf, "{d:.6}", .{v}) catch return buf[0..0];
    var end = s.len;
    while (end > 0 and s[end - 1] == '0') end -= 1;
    if (end > 0 and s[end - 1] == '.') end -= 1;
    return s[0..end];
}

/// A step of the labels of a time axis.
pub const TimeStep = enum {
    minute,
    hour,
    six_hours,
    day,
    week,
    month,
    quarter,
    year,

    /// The length of the step in seconds (a month and a year by their
    /// mean length, for the count of labels).
    pub fn seconds(s: TimeStep) f64 {
        return switch (s) {
            .minute => 60,
            .hour => 3600,
            .six_hours => 6 * 3600,
            .day => 86400,
            .week => 7 * 86400,
            .month => 30.44 * 86400,
            .quarter => 91.31 * 86400,
            .year => 365.25 * 86400,
        };
    }
};

/// The first step whose labels over `span` seconds fit in `width`
/// pixels, with `label_w` pixels for each label and its gap.
pub fn timeStep(span: f64, width: f64, label_w: f64) TimeStep {
    const fit = @max(@floor(width / @max(label_w, 1)), 1);
    for (std.enums.values(TimeStep)) |s| {
        if (span / s.seconds() <= fit) return s;
    }
    return .year;
}

const t = std.testing;

test "chart scale: nice steps" {
    try t.expectEqual(@as(f64, 1), niceStep(0.8));
    try t.expectEqual(@as(f64, 2), niceStep(1.3));
    try t.expectEqual(@as(f64, 5), niceStep(4.1));
    try t.expectEqual(@as(f64, 10), niceStep(7));
    try t.expectEqual(@as(f64, 0.2), niceStep(0.17));
    try t.expectEqual(@as(f64, 2000), niceStep(1234));
}

test "chart scale: the ticks of a range" {
    const a = ticks(3, 97, 5);
    try t.expectEqual(@as(f64, 0), a.lo);
    try t.expectEqual(@as(f64, 100), a.hi);
    try t.expectEqual(@as(f64, 20), a.step);
    try t.expectEqual(@as(usize, 6), a.count());
    // A range far from zero keeps its place.
    const b = ticks(1012, 1088, 4);
    try t.expectEqual(@as(f64, 1000), b.lo);
    try t.expectEqual(@as(f64, 1100), b.hi);
    // Negative values.
    const c = ticks(-7, 12, 4);
    try t.expectEqual(@as(f64, -10), c.lo);
    try t.expectEqual(@as(f64, 15), c.hi);
    try t.expectEqual(@as(f64, 5), c.step);
    // One value, and no value.
    const d = ticks(4, 4, 4);
    try t.expect(d.lo <= 4 and d.hi >= 4 and d.hi > d.lo);
    const e = ticks(0, 0, 4);
    try t.expectEqual(@as(f64, 0), e.lo);
    try t.expectEqual(@as(f64, 1), e.hi);
}

test "chart scale: an axis has a length for each input" {
    const v = [_]f64{ 0, 1, -1, 3, 10, 1e-9, 5e-324, -5e-324, 1e-300, 1e15, 1e15 + 1, 1e17, 1e300, -1e300, 1.7e308, -1.7e308 };
    const ends = [_]?f64{ null, 0, 10, -10, 1e-320, 1e308, -1e308 };
    for (v) |a| for (v) |z| for (ends) |lo| for (ends) |hi| {
        if (a > z) continue;
        const x = axis(a, z, lo, hi, 5);
        try t.expect(x.lo < x.hi);
        try t.expect(std.math.isFinite(x.hi - x.lo));
        try t.expect(x.ticks.step > 0);
        try t.expect(x.ticks.count() >= 2 and x.ticks.count() <= 12);
    };
    const low = axis(1, 3, 10, null, 5);
    try t.expect(low.lo == 10 and low.hi > 10);
    const swapped = axis(1, 3, 5, 1, 4);
    try t.expect(swapped.lo == 1 and swapped.hi == 5);
}

test "chart scale: the short form of a number" {
    var buf: [32]u8 = undefined;
    try t.expectEqualStrings("950", short(950, &buf));
    try t.expectEqualStrings("1.2K", short(1234, &buf));
    try t.expectEqualStrings("12K", short(12345, &buf));
    try t.expectEqualStrings("2K", short(2000, &buf));
    try t.expectEqualStrings("3.4M", short(3_400_000, &buf));
    try t.expectEqualStrings("-1.5K", short(-1500, &buf));
    try t.expectEqualStrings("2.5", plain(2.5, &buf));
    try t.expectEqualStrings("0.25", short(0.25, &buf));
    try t.expectEqualStrings("0", plain(0, &buf));
    try t.expectEqualStrings("999T", short(999e12, &buf));
    try t.expectEqualStrings("1e15", short(1e15, &buf));
    try t.expectEqualStrings("-2e100", short(-2e100, &buf));
    // Each label of a very long axis fits the buffer of the chart.
    const far = axis(0, 1e100, null, null, 6);
    var v = far.lo;
    while (v <= far.hi) : (v += far.ticks.step) {
        var small: [64]u8 = undefined;
        try t.expect(short(v, &small).len > 0 and short(v, &small).len < 24);
    }
    try t.expectEqualStrings("1e100", plain(1e100, &buf));
    try t.expectEqualStrings("-2.5e-9", plain(-2.5e-9, &buf));
}

test "chart scale: the step of a time axis" {
    // A week of data in 700 px with labels of 70 px: a label each day.
    try t.expectEqual(TimeStep.day, timeStep(7 * 86400, 700, 70));
    // The same week in 200 px: two labels at most, a week each.
    try t.expectEqual(TimeStep.week, timeStep(7 * 86400, 200, 70));
    // A year in 600 px: a label each month.
    try t.expectEqual(TimeStep.month, timeStep(365 * 86400, 900, 70));
    try t.expectEqual(TimeStep.hour, timeStep(6 * 3600, 600, 70));
}
