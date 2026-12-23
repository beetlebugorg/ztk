//! Input as actions for `ztk::game`. An action has a name and its
//! sources: keys, and zones of the view for the pointer and the fingers.
//! Each source that holds an action counts as one holder. The first
//! holder gives a press and the last one a release, so a key and a finger
//! on one action give one press. A key that repeats gives no new press.
//!
//! The events come from `bind.deliver` between two steps of the loop and
//! set the pending flags of an action. `latch` runs at the start of each
//! update step: it copies the pending flags into the state that `game
//! pressed`, `held`, and `released` read, and clears them. A press and a
//! release between two steps give a step with `pressed` and `released`
//! and no `held`. The later steps of one frame see no new press. A
//! pointer has one state in a step, so its press and its release between
//! two steps show in two steps: `pressed`, then `released`.
//!
//! A zone is the whole view (`tap`), a named part of it (`left-half`,
//! `right-half`, `left-third`, `middle-third`, `right-third`), a box of
//! logical pixels of the view, or a swipe. A pointer holds each zone under
//! it, and a move updates the zones. A swipe is a move of 24 logical
//! pixels from the start of the press, mostly in its direction. It gives
//! one press and its release in the same step, once in each press.
//!
//! An axis gives a number from -1 to 1: 1 for its positive keys, -1 for
//! its negative keys, and with `-drag x|y` the drag of the first pointer
//! from its start, where 48 logical pixels give 1. Controllers and tilt
//! come in a later stage: `-pad` and `-tilt` are kept with no effect.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const keysym = @import("../base/keysym.zig");

pub const max_actions = 64;
pub const max_keys = 32;
pub const max_pointers = 10;
/// The distance of a swipe, and the drag of a full axis, in logical pixels.
pub const swipe_px = 24;
pub const drag_px = 48;

pub const Dir = enum { up, down, left, right };

pub const Zone = union(enum) {
    /// A part of the view, as fractions of its width and height.
    part: [4]f64,
    /// A box of logical pixels of the view: x0 y0 x1 y1.
    box: [4]f64,
    swipe: Dir,
};

pub const Action = struct {
    name: []u8,
    keys: []u32 = &.{},
    zones: []Zone = &.{},
    /// The option values as the script gave them, for `game action NAME`.
    keys_text: []u8 = &.{},
    touch_text: []u8 = &.{},
    pad_text: []u8 = &.{},
    holders: u32 = 0,
    pending_press: bool = false,
    pending_release: bool = false,
    pressed: bool = false,
    released: bool = false,
    held: bool = false,

    pub fn free(a: *Action, gpa: std.mem.Allocator) void {
        gpa.free(a.name);
        gpa.free(a.keys);
        gpa.free(a.zones);
        gpa.free(a.keys_text);
        gpa.free(a.touch_text);
        gpa.free(a.pad_text);
    }
};

pub const Axis = struct {
    name: []u8,
    neg: []u32 = &.{},
    pos: []u32 = &.{},
    drag: enum { none, x, y } = .none,
    keys_text: []u8 = &.{},
    drag_text: []u8 = &.{},
    pad_text: []u8 = &.{},
    tilt_text: []u8 = &.{},
    value: f64 = 0,

    pub fn free(a: *Axis, gpa: std.mem.Allocator) void {
        gpa.free(a.name);
        gpa.free(a.neg);
        gpa.free(a.pos);
        gpa.free(a.keys_text);
        gpa.free(a.drag_text);
        gpa.free(a.pad_text);
        gpa.free(a.tilt_text);
    }
};

pub const PointerState = enum { pressed, held, released };

pub const Pointer = struct {
    used: bool = false,
    id: u32 = 0,
    x: f64 = 0,
    y: f64 = 0,
    sx: f64 = 0,
    sy: f64 = 0,
    /// The actions whose zones hold this pointer, by index.
    holds: u64 = 0,
    swiped: bool = false,
    down_since_latch: bool = false,
    up: bool = false,
    up_since_latch: bool = false,
    state: PointerState = .pressed,
    /// A pointer that went up shows once as `released`, then goes.
    shown_up: bool = false,
};

pub const Input = struct {
    actions: std.ArrayListUnmanaged(Action) = .empty,
    axes: std.ArrayListUnmanaged(Axis) = .empty,
    keys_down: [max_keys]u32 = @splat(0),
    n_down: usize = 0,
    pointers: [max_pointers]Pointer = @splat(.{}),

    pub fn deinit(in: *Input, gpa: std.mem.Allocator) void {
        for (in.actions.items) |*a| a.free(gpa);
        in.actions.deinit(gpa);
        for (in.axes.items) |*a| a.free(gpa);
        in.axes.deinit(gpa);
    }

    pub fn findAction(in: *Input, name: []const u8) ?*Action {
        for (in.actions.items) |*a| if (std.mem.eql(u8, a.name, name)) return a;
        return null;
    }

    pub fn findAxis(in: *Input, name: []const u8) ?*Axis {
        for (in.axes.items) |*a| if (std.mem.eql(u8, a.name, name)) return a;
        return null;
    }

    /// Puts a new action in place of the old one of the same name. The
    /// new action starts with no holder.
    pub fn setAction(in: *Input, gpa: std.mem.Allocator, a: Action) !void {
        if (in.findAction(a.name)) |old| {
            const idx = (@intFromPtr(old) - @intFromPtr(in.actions.items.ptr)) / @sizeOf(Action);
            old.free(gpa);
            old.* = a;
            const bit = @as(u64, 1) << @intCast(idx);
            for (&in.pointers) |*p| p.holds &= ~bit;
            return;
        }
        if (in.actions.items.len >= max_actions) return error.TooMany;
        try in.actions.append(gpa, a);
    }

    pub fn setAxis(in: *Input, gpa: std.mem.Allocator, a: Axis) !void {
        if (in.findAxis(a.name)) |old| {
            old.free(gpa);
            old.* = a;
            return;
        }
        if (in.axes.items.len >= max_actions) return error.TooMany;
        try in.axes.append(gpa, a);
    }

    fn hold(a: *Action) void {
        a.holders += 1;
        if (a.holders == 1) a.pending_press = true;
    }

    fn unhold(a: *Action) void {
        if (a.holders == 0) return;
        a.holders -= 1;
        if (a.holders == 0) a.pending_release = true;
    }

    fn isDown(in: *const Input, sym: u32) ?usize {
        for (in.keys_down[0..in.n_down], 0..) |k, i| if (k == sym) return i;
        return null;
    }

    /// A key press or release of the view.
    pub fn key(in: *Input, raw: u32, pressed: bool) void {
        const sym = normalize(raw);
        if (pressed) {
            if (in.isDown(sym) != null or in.n_down == max_keys) return;
            in.keys_down[in.n_down] = sym;
            in.n_down += 1;
            for (in.actions.items) |*a| if (std.mem.indexOfScalar(u32, a.keys, sym) != null) hold(a);
        } else {
            const i = in.isDown(sym) orelse return;
            in.keys_down[i] = in.keys_down[in.n_down - 1];
            in.n_down -= 1;
            for (in.actions.items) |*a| if (std.mem.indexOfScalar(u32, a.keys, sym) != null) unhold(a);
        }
    }

    /// Lets go of each key, as when the view loses the focus.
    pub fn releaseKeys(in: *Input) void {
        while (in.n_down > 0) in.key(in.keys_down[in.n_down - 1], false);
    }

    /// The actions whose zones contain a point of a view of size w by h.
    fn zonesAt(in: *const Input, x: f64, y: f64, w: f64, h: f64) u64 {
        var mask: u64 = 0;
        for (in.actions.items, 0..) |a, i| {
            for (a.zones) |z| {
                const inside = switch (z) {
                    .part => |p| x >= p[0] * w and x < p[2] * w and y >= p[1] * h and y < p[3] * h,
                    .box => |b| x >= b[0] and x < b[2] and y >= b[1] and y < b[3],
                    .swipe => false,
                };
                if (inside) mask |= @as(u64, 1) << @intCast(i);
            }
        }
        return mask;
    }

    fn setHolds(in: *Input, p: *Pointer, mask: u64) void {
        const gone = p.holds & ~mask;
        const new = mask & ~p.holds;
        for (in.actions.items, 0..) |*a, i| {
            const bit = @as(u64, 1) << @intCast(i);
            if (gone & bit != 0) unhold(a);
            if (new & bit != 0) hold(a);
        }
        p.holds = mask;
    }

    fn findPointer(in: *Input, id: u32) ?*Pointer {
        for (&in.pointers) |*p| if (p.used and !p.up and p.id == id) return p;
        return null;
    }

    /// A pointer or a finger went down at a point of the view.
    pub fn down(in: *Input, id: u32, x: f64, y: f64, w: f64, h: f64) void {
        if (in.findPointer(id) != null) return;
        const p = in.freePointer() orelse return;
        p.* = .{ .used = true, .id = id, .x = x, .y = y, .sx = x, .sy = y, .down_since_latch = true };
        in.setHolds(p, in.zonesAt(x, y, w, h));
    }

    /// A free place, else that of a pointer that is up and waits for a
    /// step to show it: with no loop no step comes, and the taps of that
    /// time must not keep a finger out (ztk#2539). Null when
    /// `max_pointers` are down.
    fn freePointer(in: *Input) ?*Pointer {
        for (&in.pointers) |*p| if (!p.used) return p;
        for (&in.pointers) |*p| if (p.up) return p;
        return null;
    }

    pub fn move(in: *Input, id: u32, x: f64, y: f64, w: f64, h: f64) void {
        const p = in.findPointer(id) orelse return;
        p.x = x;
        p.y = y;
        in.setHolds(p, in.zonesAt(x, y, w, h));
        if (p.swiped) return;
        const dx = x - p.sx;
        const dy = y - p.sy;
        if (dx * dx + dy * dy < swipe_px * swipe_px) return;
        p.swiped = true;
        const dir: Dir = if (@abs(dx) > @abs(dy)) (if (dx > 0) .right else .left) else (if (dy > 0) .down else .up);
        for (in.actions.items) |*a| for (a.zones) |z| if (z == .swipe and z.swipe == dir) {
            a.pending_press = true;
            a.pending_release = true;
            break;
        };
    }

    pub fn up(in: *Input, id: u32, x: f64, y: f64, w: f64, h: f64) void {
        const p = in.findPointer(id) orelse return;
        in.move(id, x, y, w, h);
        in.setHolds(p, 0);
        p.up = true;
        p.up_since_latch = true;
    }

    /// Lets go of each pointer.
    pub fn releasePointers(in: *Input) void {
        for (&in.pointers) |*p| if (p.used and !p.up) {
            in.setHolds(p, 0);
            p.up = true;
            p.up_since_latch = true;
        };
    }

    /// The start of an update step: the pending changes become the state
    /// of this step.
    pub fn latch(in: *Input) void {
        for (in.actions.items) |*a| {
            a.pressed = a.pending_press;
            a.released = a.pending_release;
            a.held = a.holders > 0;
            a.pending_press = false;
            a.pending_release = false;
        }
        for (&in.pointers) |*p| {
            if (!p.used) continue;
            if (p.shown_up) {
                p.* = .{};
                continue;
            }
            if (p.down_since_latch) {
                // A press and its release between two steps: this step
                // shows the press, and the next one the release.
                p.state = .pressed;
            } else if (p.up_since_latch) {
                p.state = .released;
                p.shown_up = true;
                p.up_since_latch = false;
            } else p.state = .held;
            p.down_since_latch = false;
        }
        // The first pointer that is down, for the drag of an axis.
        var first: ?*const Pointer = null;
        for (&in.pointers) |*p| if (p.used and !p.up) {
            first = p;
            break;
        };
        for (in.axes.items) |*ax| {
            var v: f64 = 0;
            for (in.keys_down[0..in.n_down]) |k| {
                if (std.mem.indexOfScalar(u32, ax.pos, k) != null) v += 1;
                if (std.mem.indexOfScalar(u32, ax.neg, k) != null) v -= 1;
            }
            if (first) |p| switch (ax.drag) {
                .x => v += (p.x - p.sx) / drag_px,
                .y => v += (p.y - p.sy) / drag_px,
                .none => {},
            };
            ax.value = std.math.clamp(v, -1, 1);
        }
    }
};

/// A letter key matches with and without Shift.
pub fn normalize(sym: u32) u32 {
    if (sym >= 'A' and sym <= 'Z') return sym + 32;
    return sym;
}

/// The keysym of a key name, as `bind` names keys, or null.
pub fn keyOf(name: []const u8) ?u32 {
    if (name.len == 1 and name[0] > 0x20 and name[0] < 0x7f) return normalize(name[0]);
    return if (keysym.fromName(name)) |s| normalize(s) else null;
}

/// A zone of `-touch`, or null for an unknown name.
pub fn zoneOf(name: []const u8) ?Zone {
    const parts = [_]struct { []const u8, [4]f64 }{
        .{ "tap", .{ 0, 0, 1, 1 } },
        .{ "left-half", .{ 0, 0, 0.5, 1 } },
        .{ "right-half", .{ 0.5, 0, 1, 1 } },
        .{ "left-third", .{ 0, 0, 1.0 / 3.0, 1 } },
        .{ "middle-third", .{ 1.0 / 3.0, 0, 2.0 / 3.0, 1 } },
        .{ "right-third", .{ 2.0 / 3.0, 0, 1, 1 } },
    };
    for (parts) |p| if (std.mem.eql(u8, p[0], name)) return .{ .part = p[1] };
    const swipes = [_]struct { []const u8, Dir }{
        .{ "swipe-up", .up }, .{ "swipe-down", .down }, .{ "swipe-left", .left }, .{ "swipe-right", .right },
    };
    for (swipes) |s| if (std.mem.eql(u8, s[0], name)) return .{ .swipe = s[1] };
    return null;
}

test "input: a key and a finger on one action give one press" {
    const gpa = std.testing.allocator;
    var in: Input = .{};
    defer in.deinit(gpa);
    const keys = try gpa.dupe(u32, &.{ keyOf("space").?, keyOf("a").? });
    const zones = try gpa.dupe(Zone, &.{zoneOf("left-half").?});
    try in.setAction(gpa, .{ .name = try gpa.dupe(u8, "jump"), .keys = keys, .zones = zones });
    const a = in.findAction("jump").?;
    in.key(keyOf("space").?, true);
    in.key(keyOf("space").?, true); // a repeat
    in.down(1, 10, 10, 100, 100);
    in.latch();
    try std.testing.expect(a.pressed and a.held and !a.released);
    in.key(keyOf("space").?, false);
    in.latch();
    try std.testing.expect(!a.pressed and a.held and !a.released);
    in.up(1, 10, 10, 100, 100);
    in.latch();
    try std.testing.expect(!a.pressed and !a.held and a.released);
    // Shift-A is the key a.
    in.key('A', true);
    in.key('a', false);
    in.latch();
    try std.testing.expect(a.pressed and a.released and !a.held);
}

test "input: a pointer moves out of a zone, and a swipe gives one press" {
    const gpa = std.testing.allocator;
    var in: Input = .{};
    defer in.deinit(gpa);
    try in.setAction(gpa, .{ .name = try gpa.dupe(u8, "left"), .zones = try gpa.dupe(Zone, &.{zoneOf("left-third").?}) });
    try in.setAction(gpa, .{ .name = try gpa.dupe(u8, "up"), .zones = try gpa.dupe(Zone, &.{zoneOf("swipe-up").?}) });
    const l = in.findAction("left").?;
    const u = in.findAction("up").?;
    in.down(0, 10, 50, 90, 90);
    in.latch();
    try std.testing.expect(l.pressed and l.held and !u.pressed);
    try std.testing.expectEqual(PointerState.pressed, in.pointers[0].state);
    in.move(0, 40, 10, 90, 90);
    in.latch();
    try std.testing.expect(l.released and !l.held and u.pressed and u.released);
    try std.testing.expectEqual(PointerState.held, in.pointers[0].state);
    in.move(0, 40, 0, 90, 90);
    in.latch();
    try std.testing.expect(!u.pressed);
    in.up(0, 40, 0, 90, 90);
    in.latch();
    try std.testing.expectEqual(PointerState.released, in.pointers[0].state);
    in.latch();
    try std.testing.expect(!in.pointers[0].used);
}

test "input: a tap between two steps shows its press, then its release" {
    const gpa = std.testing.allocator;
    var in: Input = .{};
    defer in.deinit(gpa);
    try in.setAction(gpa, .{ .name = try gpa.dupe(u8, "hit"), .zones = try gpa.dupe(Zone, &.{zoneOf("tap").?}) });
    const hit = in.findAction("hit").?;
    in.down(0, 30, 40, 90, 90);
    in.up(0, 30, 40, 90, 90);
    in.latch();
    try std.testing.expect(hit.pressed and hit.released and !hit.held);
    try std.testing.expect(in.pointers[0].used);
    try std.testing.expectEqual(PointerState.pressed, in.pointers[0].state);
    try std.testing.expectEqual(@as(f64, 30), in.pointers[0].x);
    in.latch();
    try std.testing.expectEqual(PointerState.released, in.pointers[0].state);
    in.latch();
    try std.testing.expect(!in.pointers[0].used);
    // The next press of the same pointer in the step of the release.
    in.down(0, 1, 1, 90, 90);
    in.up(0, 1, 1, 90, 90);
    in.latch();
    in.down(0, 50, 60, 90, 90);
    in.latch();
    var pressed: usize = 0;
    var released: usize = 0;
    for (in.pointers) |p| if (p.used) switch (p.state) {
        .pressed => pressed += 1,
        .released => released += 1,
        .held => {},
    };
    try std.testing.expectEqual(@as(usize, 1), pressed);
    try std.testing.expectEqual(@as(usize, 1), released);
}

test "input: an axis of keys and a drag" {
    const gpa = std.testing.allocator;
    var in: Input = .{};
    defer in.deinit(gpa);
    try in.setAxis(gpa, .{ .name = try gpa.dupe(u8, "move"), .neg = try gpa.dupe(u32, &.{keyOf("Left").?}), .pos = try gpa.dupe(u32, &.{keyOf("Right").?}), .drag = .x });
    const ax = in.findAxis("move").?;
    in.key(keyOf("Left").?, true);
    in.latch();
    try std.testing.expectEqual(@as(f64, -1), ax.value);
    in.key(keyOf("Left").?, false);
    in.down(3, 100, 0, 200, 200);
    in.move(3, 124, 0, 200, 200);
    in.latch();
    try std.testing.expectEqual(@as(f64, 0.5), ax.value);
}

test "input: taps with no step keep no finger out, and 10 fingers do (ztk#2539)" {
    const gpa = std.testing.allocator;
    var in: Input = .{};
    defer in.deinit(gpa);
    try in.setAction(gpa, .{ .name = try gpa.dupe(u8, "left"), .zones = try gpa.dupe(Zone, &.{zoneOf("left-half").?}) });
    const l = in.findAction("left").?;
    // 25 taps, and one finger that stays: no step comes.
    in.down(99, 5, 5, 90, 90);
    for (0..25) |i| {
        in.down(1, @floatFromInt(i), 5, 90, 90);
        in.up(1, @floatFromInt(i), 5, 90, 90);
    }
    in.down(1, 40, 60, 90, 90);
    in.latch();
    const p = in.findPointer(1).?;
    try std.testing.expectEqual(PointerState.pressed, p.state);
    try std.testing.expectEqual(@as(f64, 40), p.x);
    try std.testing.expect(in.findPointer(99) != null and l.held);
    // Each place that is taken again lets go of its actions.
    in.up(1, 40, 60, 90, 90);
    in.up(99, 5, 5, 90, 90);
    in.latch();
    in.latch();
    try std.testing.expect(!l.held);
    for (in.pointers) |q| try std.testing.expect(!q.used);
    // The eleventh finger that is down has no place.
    for (0..max_pointers + 1) |i| in.down(@intCast(i), 5, 5, 90, 90);
    try std.testing.expect(in.findPointer(max_pointers) == null and in.findPointer(max_pointers - 1) != null);
}
