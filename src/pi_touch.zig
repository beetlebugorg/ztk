//! The touch panel of the Pi image: touches from the reports of the panel.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// One report: its time in microseconds, a finger on the glass, and the
/// place, 0 to 4095 on each axis.
pub const Sample = struct { t: i64, tip: bool, x: f32, y: f32 };

/// The samples from the core that polls the panel to the core of the app.
/// One core puts, the other one takes. When a step of the app takes long
/// and the list gets full, only moves are lost: a change between a finger
/// and none has the last places for itself. The newest sample that has no
/// place waits for one, so the app always gets the end of a touch.
pub const List = struct {
    const for_changes = 32;
    ring: [128]Sample = undefined,
    in: u32 = 0,
    out: u32 = 0,
    // These two belong to the core that puts.
    tip: bool = false,
    waiting: ?Sample = null,

    pub fn put(l: *List, s: Sample) void {
        const used = l.in -% @atomicLoad(u32, &l.out, .acquire);
        const keep: u32 = if (s.tip == l.tip) for_changes else 0;
        if (used + keep >= l.ring.len) {
            l.waiting = s;
            return;
        }
        l.waiting = null;
        l.tip = s.tip;
        l.ring[l.in % l.ring.len] = s;
        @atomicStore(u32, &l.in, l.in +% 1, .release);
    }
    /// Each poll calls it, also one with no new report.
    pub fn again(l: *List) void {
        if (l.waiting) |s| l.put(s);
    }
    pub fn take(l: *List) ?Sample {
        if (l.out == @atomicLoad(u32, &l.in, .acquire)) return null;
        const s = l.ring[l.out % l.ring.len];
        @atomicStore(u32, &l.out, l.out +% 1, .release);
        return s;
    }
};

/// Makes touches from the samples, by the times of the samples only.
/// - The panel says "up" now and then in the middle of a drag: a touch
///   that comes back within `hold` goes on. A drag can lose the finger for
///   longer (measured: 60 to 111 ms), so it waits for `hold_drag`. The lift
///   keeps its own time, for the speed of a throw.
/// - A finger that lands during a move can touch for some ms, lose the glass, and
///   touch again (measured: 6 ms, then 56 ms of nothing). A touch shorter than
///   `brief` waits for `hold_brief`, so that it is one drag and no tap before it.
/// - After a lift the panel can say "down" once more for a moment, near the
///   same place (measured: 15 to 60 ms). A touch that begins there must
///   last `short`, or move, before it counts. No finger taps so quickly.
pub const Filter = struct {
    const hold: i64 = 40_000;
    const hold_drag: i64 = 120_000;
    const brief: i64 = 10_000;
    const hold_brief: i64 = 80_000;
    const drag: f32 = 120;
    const after: i64 = 150_000;
    const short: i64 = 35_000;
    const near: f32 = 400; // of 4096, about 78 by 47 pixels
    const moved: f32 = 80;
    pub const Phase = enum { began, moved, ended };
    pub const Out = struct { phase: Phase, x: f32, y: f32, t: i64 };

    state: enum { up, maybe, down, lifting } = .up,
    x: f32 = 0,
    y: f32 = 0,
    /// The start of a touch that does not count yet, and its place.
    t0: i64 = 0,
    x0: f32 = 0,
    y0: f32 = 0,
    lift: i64 = -1 << 40,
    /// The time of the newest sample, and if this touch went a long way.
    at: i64 = 0,
    long: bool = false,
    drops: u32 = 0,
    ghosts: u32 = 0,
    out: [4]Out = undefined,
    n: usize = 0,

    fn say(f: *Filter, phase: Phase, x: f32, y: f32) void {
        f.out[f.n] = .{ .phase = phase, .x = x, .y = y, .t = if (phase == .ended) f.lift else f.at };
        f.n += 1;
    }
    fn count(f: *Filter) void {
        f.state = .down;
        f.long = false;
        f.say(.began, f.x0, f.y0);
        if (f.x != f.x0 or f.y != f.y0) f.say(.moved, f.x, f.y);
    }
    /// The time goes on to T with no new sample.
    pub fn tick(f: *Filter, t: i64) void {
        f.n = 0;
        f.pass(t);
    }
    fn pass(f: *Filter, t: i64) void {
        if (f.state == .lifting and t - f.lift >= @as(i64, if (f.long) hold_drag else if (f.lift - f.t0 < brief) hold_brief else hold)) {
            f.state = .up;
            f.say(.ended, f.x, f.y);
        } else if (f.state == .maybe and t - f.t0 >= short) f.count();
    }
    pub fn sample(f: *Filter, s: Sample) []const Out {
        f.n = 0;
        defer if (@abs(f.x - f.x0) > drag or @abs(f.y - f.y0) > drag) {
            f.long = true;
        };
        f.at = s.t;
        // A touch in doubt that ends now is no longer one that lasts.
        if (f.state != .maybe or s.tip) f.pass(s.t);
        if (!s.tip) {
            switch (f.state) {
                .down => {
                    f.state = .lifting;
                    f.lift = s.t;
                },
                .maybe => if (s.t - f.t0 >= short) {
                    f.count();
                    f.state = .lifting;
                    f.lift = s.t;
                } else {
                    f.state = .up;
                    f.lift = s.t;
                    f.ghosts +%= 1;
                },
                else => {},
            }
            return f.out[0..f.n];
        }
        const far = @abs(s.x - f.x) > near or @abs(s.y - f.y) > near;
        f.x = s.x;
        f.y = s.y;
        switch (f.state) {
            .up => {
                f.t0 = s.t;
                f.x0 = s.x;
                f.y0 = s.y;
                if (!far and s.t - f.lift < after) f.state = .maybe else f.count();
            },
            .maybe => if (@abs(s.x - f.x0) > moved or @abs(s.y - f.y0) > moved) f.count(),
            .lifting => {
                f.state = .down;
                f.drops +%= 1;
                f.say(.moved, s.x, s.y);
            },
            .down => f.say(.moved, s.x, s.y),
        }
        return f.out[0..f.n];
    }
};
test "a touch is a touch, and the panel makes no tap of its own" {
    const T = struct {
        /// The phases of the samples T TIP X, then of the time that goes on.
        fn run(all: []const [3]i64, want: []const u8) !void {
            var f: Filter = .{};
            var got: [64]u8 = undefined;
            var n: usize = 0;
            for (all) |s| for (f.sample(.{ .t = s[0] * 1000, .tip = s[1] == 1, .x = @floatFromInt(s[2]), .y = 100 })) |o| {
                got[n] = @tagName(o.phase)[0];
                n += 1;
            };
            f.tick(all[all.len - 1][0] * 1000 + 200_000);
            for (f.out[0..f.n]) |o| {
                got[n] = @tagName(o.phase)[0];
                n += 1;
            }
            try std.testing.expectEqualStrings(want, got[0..n]);
        }
    };
    // A tap, and a drag with a short gap in it.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 60, 0, 500 } }, "be");
    try T.run(&.{ .{ 0, 1, 500 }, .{ 20, 1, 700 }, .{ 30, 0, 700 }, .{ 50, 1, 900 }, .{ 70, 0, 900 } }, "bmme");
    // A drag that loses the finger for 110 ms, and a tap that does not wait so.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 20, 1, 700 }, .{ 30, 0, 700 }, .{ 140, 1, 1300 }, .{ 170, 0, 1300 } }, "bmme");
    // A finger that lands during a move, and an own touch 100 ms after a brief one.
    try T.run(&.{ .{ 0, 1, 2540 }, .{ 6, 0, 2540 }, .{ 62, 1, 2190 }, .{ 80, 1, 1900 }, .{ 200, 0, 1900 } }, "bmme");
    try T.run(&.{ .{ 0, 1, 500 }, .{ 6, 0, 500 }, .{ 106, 1, 2000 }, .{ 160, 0, 2000 } }, "bebe");
    // The false tap after a lift, near it: 60 ms later, for 27 ms.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 20, 1, 700 }, .{ 100, 0, 700 }, .{ 230, 1, 800 }, .{ 257, 0, 800 } }, "bme");
    // Two real taps, quick, at one place.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 60, 0, 500 }, .{ 150, 1, 510 }, .{ 200, 0, 510 } }, "bebe");
    // A quick touch at another place is real.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 60, 0, 500 }, .{ 120, 1, 2000 }, .{ 140, 0, 2000 } }, "bebe");
    // A finger that comes back and drags on.
    try T.run(&.{ .{ 0, 1, 500 }, .{ 60, 0, 500 }, .{ 120, 1, 510 }, .{ 130, 1, 700 }, .{ 140, 1, 900 }, .{ 200, 0, 900 } }, "bebmme");
    // The end of a drag has the time of the lift.
    var f: Filter = .{};
    _ = f.sample(.{ .t = 0, .tip = true, .x = 0, .y = 0 });
    _ = f.sample(.{ .t = 20_000, .tip = true, .x = 900, .y = 0 });
    _ = f.sample(.{ .t = 30_000, .tip = false, .x = 900, .y = 0 });
    f.tick(149_000);
    try std.testing.expectEqual(@as(usize, 0), f.n);
    f.tick(151_000);
    try std.testing.expectEqual(@as(i64, 30_000), f.out[0].t);
}
test "a full list loses moves, and never the lift" {
    var l: List = .{};
    const at = struct {
        fn at(t: i64, tip: bool) Sample {
            return .{ .t = t, .tip = tip, .x = @floatFromInt(t), .y = 0 };
        }
    }.at;
    // A drag of 300 reports in one long step, then the lift, and a tap.
    for (0..300) |t| l.put(at(@intCast(t), true));
    l.put(at(300, false));
    l.put(at(310, true));
    l.put(at(360, false));
    var last: Sample = undefined;
    var changes: usize = 0;
    var tip = false;
    var n: usize = 0;
    while (l.take()) |s| : (n += 1) {
        if (s.tip != tip) changes += 1;
        if (n > 0) try std.testing.expect(s.t > last.t);
        tip = s.tip;
        last = s;
    }
    try std.testing.expectEqual(@as(usize, 4), changes);
    try std.testing.expectEqual(@as(i64, 360), last.t);
    // So many taps that no place is left: the end waits, and it comes.
    for (0..401) |t| l.put(at(@intCast(1000 + t), t % 2 == 0));
    l.put(at(2000, false));
    while (l.take()) |s| last = s;
    try std.testing.expect(last.t < 2000);
    l.again();
    try std.testing.expectEqual(at(2000, false), l.take().?);
    l.again();
    try std.testing.expectEqual(null, l.take());
    // The last place of a finger that stays on the glass comes too.
    for (0..300) |t| l.put(at(@intCast(3000 + t), true));
    while (l.take()) |s| last = s;
    l.again();
    try std.testing.expectEqual(@as(i64, 3299), l.take().?.t);
}
