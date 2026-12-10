//! From the raw fingers of a touch panel to the `touch` events of the
//! core. Each finger gives `began`, `moved`, and `ended` (or `cancelled`)
//! with its slot as the id, as the backends of Wayland, Android, and iOS
//! do, and `gesture.zig` makes the pointer of the first finger, a tap, and
//! the pan of a view from them. The panel gives 0..1 values, and the
//! rotation maps them to logical pixels. With a debounce time, the end of
//! a finger waits, and the same finger in that time continues its touch.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("../base/geom.zig");
const event = @import("../base/event.zig");
const plat = @import("platform.zig");
const Event = event.Event;
const Window = plat.Window;

pub const Rotation = enum(u16) { r0 = 0, r90 = 90, r180 = 180, r270 = 270 };

/// One record of a finger of a panel: `slot` is the finger (0 for a panel
/// with one touch), and `x` and `y` are 0..1 of the panel. `single` is
/// set for a panel with no slots, which gets `single_debounce_ms`.
pub const Raw = struct { slot: u8 = 0, kind: enum { down, move, up, cancel }, x: f32, y: f32, time_ms: u64, single: bool = false };

/// The debounce of a panel with one touch and no slots, when the options
/// give none. Such a panel is most often resistive, and a resistive panel
/// loses the contact during a slow drag: the AR1100 of an HDMI panel gave
/// 40 ms of contact and 79 to 130 ms of none, again and again, where a
/// real lift was 195 ms or more (#1337). A multitouch panel is capacitive,
/// and its default is 0, so a tap ends at once.
pub const single_debounce_ms: u32 = 150;

/// The fingers that a panel tracks at once. A slot past the last is dropped.
pub const max_fingers = 10;

pub const TouchOptions = struct {
    rotation: Rotation = .r0,
    /// A finger must be off the panel this long before the touch ends.
    /// Null: `single_debounce_ms` for a panel with no slots, else 0.
    debounce_ms: ?u32 = null,
    tap_slop: f32 = 12,
};

const Finger = struct {
    down: bool = false,
    /// Set when `up` waits for the debounce time.
    /// The time is on a 64-bit clock, so it does not wrap.
    pending_up_ms: ?u64 = null,
    /// The time of the lift that `pending_up_ms` waits on: the end keeps it,
    /// so the speed of a flick comes from the moves before the real lift.
    up_ms: u64 = 0,
    last: [2]f32 = .{ 0, 0 },
};

/// The fingers of a touch panel. Each finger gives the `touch` events of a
/// phone backend (`began`, `moved`, `ended`, `cancelled`) with its slot as
/// the id, so the core makes the pointer of the first finger, the tap, the
/// pan of a view with its glide, and the events of the fingers
/// (`gesture.zig`). The first finger also moves the pointer of the render
/// thread (`Window.feedPointer`), so a held drag follows it at once.
pub const Touch = struct {
    opts: TouchOptions,
    size: geom.Size,
    fingers: [max_fingers]Finger = @splat(.{}),
    /// The finger that feeds the pointer of the render thread.
    lead: ?u8 = null,

    pub fn init(opts: TouchOptions, size: geom.Size) Touch {
        return .{ .opts = opts, .size = size };
    }

    /// Maps a point of the panel (0..1) to logical pixels of the upright window.
    pub fn map(t: *const Touch, x: f32, y: f32) [2]f32 {
        const w: f32 = @floatFromInt(t.size.w);
        const h: f32 = @floatFromInt(t.size.h);
        return switch (t.opts.rotation) {
            .r0 => .{ x * w, y * h },
            .r180 => .{ (1 - x) * w, (1 - y) * h },
            // The panel is turned 90 degrees clockwise: panel x is the upright y.
            .r90 => .{ y * w, (1 - x) * h },
            .r270 => .{ (1 - y) * w, x * h },
        };
    }

    /// A finger is on the panel, or waits for its debounce time.
    pub fn anyDown(t: *const Touch) bool {
        for (t.fingers) |f| if (f.down) return true;
        return false;
    }

    /// Turns one raw record of a finger into `touch` events.
    pub fn feed(t: *Touch, raw: Raw, out: *std.ArrayListUnmanaged(Event), gpa: std.mem.Allocator, window: *Window) !void {
        if (raw.slot >= max_fingers) return;
        const f = &t.fingers[raw.slot];
        const p = t.map(raw.x, raw.y);
        switch (raw.kind) {
            .down => {
                if (f.pending_up_ms != null) {
                    // The finger came back in the debounce time: the same touch goes on.
                    f.pending_up_ms = null;
                    try t.emit(out, gpa, window, raw.slot, .moved, p, raw.time_ms);
                    return;
                }
                if (f.down) return;
                f.down = true;
                if (t.lead == null) t.lead = raw.slot;
                try t.emit(out, gpa, window, raw.slot, .began, p, raw.time_ms);
            },
            .move => {
                if (!f.down or f.pending_up_ms != null) return;
                // Keep the newest move of a finger: the moves of one read give one
                // event, so a slow frame does not queue each step of the finger.
                if (out.items.len > 0) {
                    const last = out.items[out.items.len - 1];
                    if (last == .touch and last.touch.window == window and last.touch.id == raw.slot and last.touch.phase == .moved) out.items.len -= 1;
                }
                try t.emit(out, gpa, window, raw.slot, .moved, p, raw.time_ms);
            },
            .up => {
                if (!f.down or f.pending_up_ms != null) return;
                f.last = p;
                const wait = t.opts.debounce_ms orelse if (raw.single) single_debounce_ms else 0;
                if (wait > 0) {
                    f.pending_up_ms = raw.time_ms + wait;
                    f.up_ms = raw.time_ms;
                    return;
                }
                try t.end(out, gpa, window, raw.slot, .ended, raw.time_ms);
            },
            .cancel => if (f.down) try t.end(out, gpa, window, raw.slot, .cancelled, raw.time_ms),
        }
    }

    /// Ends each finger with `cancelled`, as at the unplug of the panel.
    pub fn cancelAll(t: *Touch, ms: u64, out: *std.ArrayListUnmanaged(Event), gpa: std.mem.Allocator, window: *Window) !void {
        for (&t.fingers, 0..) |*f, k| if (f.down) try t.end(out, gpa, window, @intCast(k), .cancelled, ms);
    }

    fn emit(t: *Touch, out: *std.ArrayListUnmanaged(Event), gpa: std.mem.Allocator, window: *Window, slot: u8, phase: event.TouchPhase, p: [2]f32, ms: u64) !void {
        t.fingers[slot].last = p;
        try out.append(gpa, .{ .touch = .{ .window = window, .id = slot, .phase = phase, .x = p[0], .y = p[1], .time_ms = @truncate(ms) } });
        if (t.lead == slot) window.feedPointer(p[0], p[1]);
    }

    fn end(t: *Touch, out: *std.ArrayListUnmanaged(Event), gpa: std.mem.Allocator, window: *Window, slot: u8, phase: event.TouchPhase, ms: u64) !void {
        const f = &t.fingers[slot];
        f.down = false;
        f.pending_up_ms = null;
        try out.append(gpa, .{ .touch = .{ .window = window, .id = slot, .phase = phase, .x = f.last[0], .y = f.last[1], .time_ms = @truncate(ms) } });
        if (t.lead == slot) t.lead = null;
    }

    /// Ends each finger whose debounce time passed. Call it with the time.
    pub fn tick(t: *Touch, now_ms: u64, out: *std.ArrayListUnmanaged(Event), gpa: std.mem.Allocator, window: *Window) !void {
        for (&t.fingers, 0..) |*f, k| {
            const due = f.pending_up_ms orelse continue;
            if (now_ms >= due) try t.end(out, gpa, window, @intCast(k), .ended, f.up_ms);
        }
    }

    /// The time of the next debounce, for the wait of the backend.
    pub fn nextDue(t: *const Touch) ?u64 {
        var due: ?u64 = null;
        for (t.fingers) |f| if (f.pending_up_ms) |d| {
            due = if (due) |x| @min(x, d) else d;
        };
        return due;
    }
};

const testing = std.testing;

fn drain(list: *std.ArrayListUnmanaged(Event)) void {
    list.clearRetainingCapacity();
}

fn expectTouch(e: Event, id: u32, phase: event.TouchPhase, x: f32, y: f32) !void {
    try testing.expect(e == .touch);
    try testing.expectEqual(id, e.touch.id);
    try testing.expectEqual(phase, e.touch.phase);
    try testing.expectEqual(x, e.touch.x);
    try testing.expectEqual(y, e.touch.y);
}

test "touch: down, move, up give the events of a finger" {
    var win: Window = .{ .size = .{ .w = 100, .h = 50 } };
    var t = Touch.init(.{}, win.size);
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(testing.allocator);
    try t.feed(.{ .kind = .down, .x = 0.5, .y = 0.5, .time_ms = 0 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(usize, 1), out.items.len);
    try expectTouch(out.items[0], 0, .began, 50, 25);
    drain(&out);
    try t.feed(.{ .kind = .move, .x = 0.6, .y = 0.5, .time_ms = 5 }, &out, testing.allocator, &win);
    try t.feed(.{ .kind = .move, .x = 0.7, .y = 0.5, .time_ms = 6 }, &out, testing.allocator, &win);
    // Only the newest move of the finger stays.
    try testing.expectEqual(@as(usize, 1), out.items.len);
    try expectTouch(out.items[0], 0, .moved, 70, 25);
    drain(&out);
    try t.feed(.{ .kind = .up, .x = 0.7, .y = 0.5, .time_ms = 10 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(usize, 1), out.items.len);
    try expectTouch(out.items[0], 0, .ended, 70, 25);
    try testing.expect(!t.anyDown());
}

test "touch: two fingers have their own ids, moves, and ends" {
    var win: Window = .{ .size = .{ .w = 100, .h = 100 } };
    var t = Touch.init(.{}, win.size);
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(testing.allocator);
    try t.feed(.{ .slot = 0, .kind = .down, .x = 0.1, .y = 0.1, .time_ms = 0 }, &out, testing.allocator, &win);
    try t.feed(.{ .slot = 1, .kind = .down, .x = 0.9, .y = 0.9, .time_ms = 0 }, &out, testing.allocator, &win);
    try t.feed(.{ .slot = 0, .kind = .move, .x = 0.2, .y = 0.1, .time_ms = 5 }, &out, testing.allocator, &win);
    try t.feed(.{ .slot = 1, .kind = .move, .x = 0.8, .y = 0.9, .time_ms = 5 }, &out, testing.allocator, &win);
    // A move of finger 1 does not take the place of a move of finger 0.
    try testing.expectEqual(@as(usize, 4), out.items.len);
    try expectTouch(out.items[1], 1, .began, 90, 90);
    try expectTouch(out.items[2], 0, .moved, 20, 10);
    try expectTouch(out.items[3], 1, .moved, 80, 90);
    try testing.expectEqual(@as(?u8, 0), t.lead);
    drain(&out);
    try t.feed(.{ .slot = 0, .kind = .up, .x = 0.2, .y = 0.1, .time_ms = 9 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(?u8, null), t.lead);
    try testing.expect(t.anyDown());
    // The unplug of the panel cancels the finger that stays.
    try t.cancelAll(10, &out, testing.allocator, &win);
    try expectTouch(out.items[1], 1, .cancelled, 80, 90);
    try testing.expect(!t.anyDown());
    // A slot past the last finger is dropped.
    drain(&out);
    try t.feed(.{ .slot = max_fingers, .kind = .down, .x = 0.5, .y = 0.5, .time_ms = 11 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(usize, 0), out.items.len);
}

test "touch: the rotation maps the corner" {
    const win_size: geom.Size = .{ .w = 480, .h = 800 };
    const t90 = Touch.init(.{ .rotation = .r90 }, win_size);
    // The panel corner (0, 0) goes to the upright (0, 800) for r90.
    const p = t90.map(0, 0);
    try testing.expectEqual(@as(f32, 0), p[0]);
    try testing.expectEqual(@as(f32, 800), p[1]);
    const t270 = Touch.init(.{ .rotation = .r270 }, win_size);
    const q = t270.map(0, 0);
    try testing.expectEqual(@as(f32, 480), q[0]);
    try testing.expectEqual(@as(f32, 0), q[1]);
}

test "touch: the debounce time keeps the touch" {
    var win: Window = .{ .size = .{ .w = 100, .h = 50 } };
    var t = Touch.init(.{ .debounce_ms = 80 }, win.size);
    var out: std.ArrayListUnmanaged(Event) = .empty;
    defer out.deinit(testing.allocator);
    try t.feed(.{ .kind = .down, .x = 0.5, .y = 0.5, .time_ms = 0 }, &out, testing.allocator, &win);
    drain(&out);
    try t.feed(.{ .kind = .up, .x = 0.5, .y = 0.5, .time_ms = 100 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(?u64, 180), t.nextDue());
    try t.feed(.{ .kind = .down, .x = 0.5, .y = 0.5, .time_ms = 120 }, &out, testing.allocator, &win);
    try t.tick(300, &out, testing.allocator, &win);
    // The finger came back, so the touch goes on: one move, and no end.
    try testing.expectEqual(@as(usize, 1), out.items.len);
    try expectTouch(out.items[0], 0, .moved, 50, 25);
    drain(&out);
    // The end of a touch: up at 400 and a tick at 481 give the end.
    try t.feed(.{ .kind = .up, .x = 0.5, .y = 0.5, .time_ms = 400 }, &out, testing.allocator, &win);
    try testing.expectEqual(@as(usize, 0), out.items.len);
    try t.tick(479, &out, testing.allocator, &win);
    try testing.expectEqual(@as(usize, 0), out.items.len);
    try t.tick(481, &out, testing.allocator, &win);
    try expectTouch(out.items[0], 0, .ended, 50, 25);
    // The end has the time of the lift, so a flick gets the speed of the
    // moves before it, not of the wait.
    try testing.expectEqual(@as(u32, 400), out.items[0].touch.time_ms);
    try testing.expectEqual(@as(?u64, null), t.nextDue());
}
