//! A drag out of an X11 window (ztk#62): the state of a source of XDND
//! version 5, with no connection. `x11.zig` has the grab, the search for
//! the window under the pointer, and the data. It calls one function for
//! each event and sends the messages of `take`:
//!
//!   motion    A new target gets `XdndEnter`, and the old one
//!             `XdndLeave`. Each point goes in an `XdndPosition`, one at a
//!             time: the next one waits for the `XdndStatus`, with only
//!             the last point.
//!   status    The answer of the target, and the action that it accepts.
//!   release   `XdndDrop` to a target that accepts, else `XdndLeave`. A
//!             release waits for the status of the last point.
//!   finished  The end of the drop, with the action that the target did.
//!   gone      The target is destroyed: no message, and after the
//!             release the end of the drag.
//!   cancel    `XdndLeave`, and no action. The caller also calls it when
//!             the target does not answer.
//!
//! The source is the XDND specification (docs/references/x11.md).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const xdnd = @import("xdnd.zig");
const DragAction = @import("../platform.zig").DragAction;

/// A window that takes drags. The messages name `win` and go to `dest`:
/// the window itself, or its `XdndProxy`.
pub const Target = struct { win: u32, dest: u32, version: u8 };

/// An event for SendEvent to the window `dest`.
pub const Message = struct { dest: u32, event: [32]u8 };

pub const Source = struct {
    atoms: xdnd.Atoms,
    /// The window that owns `XdndSelection`.
    window: u32,
    /// The types of the data, 0 for none.
    types: [3]u32,
    target: ?Target = null,
    phase: enum { drag, released, dropped, done } = .drag,
    /// A position has no status yet, and a newer point waits for it.
    waiting: bool = false,
    pending: bool = false,
    /// The last status: accepted, and the action.
    accepted: bool = false,
    action: u32 = 0,
    x: i16 = 0,
    y: i16 = 0,
    /// The action that the source asks for.
    wanted: u32 = 0,
    time: u32 = 0,
    result: DragAction = .none,
    out: [8]Message = undefined,
    n: usize = 0,

    /// The messages since the last call. The slice lives until the next event.
    pub fn take(s: *Source) []const Message {
        defer s.n = 0;
        return s.out[0..s.n];
    }

    fn put(s: *Source, event: [32]u8) void {
        s.out[s.n] = .{ .dest = s.target.?.dest, .event = event };
        s.n += 1;
    }

    /// The pointer at a point of the root window, over `target`. `move`
    /// asks for a move, else for a copy.
    pub fn motion(s: *Source, target: ?Target, x: i16, y: i16, time: u32, move: bool) void {
        if (s.phase != .drag) return;
        s.x = x;
        s.y = y;
        s.time = time;
        s.wanted = if (move) s.atoms.action_move else s.atoms.action_copy;
        const same = if (s.target) |o| (if (target) |t| t.win == o.win else false) else target == null;
        if (!same) {
            if (s.target) |o| s.put(xdnd.leaveMessage(s.atoms, s.window, o.win));
            s.target = target;
            s.waiting = false;
            s.pending = false;
            s.accepted = false;
            if (target) |t| s.put(xdnd.enterMessage(s.atoms, s.window, t.win, t.version, s.types));
        }
        s.position();
    }

    fn position(s: *Source) void {
        const t = s.target orelse return;
        s.pending = s.waiting;
        if (s.waiting) return;
        s.waiting = true;
        s.put(xdnd.positionMessage(s.atoms, s.window, t.win, s.x, s.y, s.time, s.wanted));
    }

    pub fn status(s: *Source, e: *const [32]u8) void {
        const t = s.target orelse return;
        if (xdnd.word(e, 0) != t.win or s.phase == .dropped or s.phase == .done) return;
        s.waiting = false;
        s.accepted = xdnd.word(e, 1) & 1 != 0;
        s.action = xdnd.word(e, 4);
        if (s.pending) return s.position();
        if (s.phase == .released) s.end();
    }

    pub fn release(s: *Source, time: u32) void {
        if (s.phase != .drag) return;
        s.time = time;
        s.phase = .released;
        if (!s.waiting) s.end();
    }

    /// The drop, or the end with no drop.
    fn end(s: *Source) void {
        const t = s.target orelse {
            s.phase = .done;
            return;
        };
        if (!s.accepted) return s.cancel();
        s.phase = .dropped;
        s.put(xdnd.dropMessage(s.atoms, s.window, t.win, s.time));
    }

    pub fn finished(s: *Source, e: *const [32]u8) void {
        const t = s.target orelse return;
        if (s.phase != .dropped or xdnd.word(e, 0) != t.win) return;
        s.phase = .done;
        // The result came with version 5. Before it, the last status counts.
        if (t.version >= 5) {
            if (xdnd.word(e, 1) & 1 == 0) return;
            if (xdnd.word(e, 2) != 0) s.action = xdnd.word(e, 2);
        }
        // A script deletes its data after a move, so a target cannot claim
        // a move that the drag did not offer: that is a copy.
        const moved = s.action == s.atoms.action_move;
        if (moved and s.wanted != s.atoms.action_move) s.action = s.atoms.action_copy;
        // Another action, such as XdndActionPrivate, is no copy and no move.
        s.result = if (s.action == s.atoms.action_move) .move else if (s.action == s.atoms.action_copy) .copy else .none;
    }

    /// The window `win` is gone: a target of it answers no more. After
    /// the release, the drag ends with no action.
    pub fn gone(s: *Source, win: u32) void {
        const t = s.target orelse return;
        if (t.win != win and t.dest != win) return;
        s.target = null;
        s.waiting = false;
        s.pending = false;
        s.accepted = false;
        if (s.phase != .drag) s.phase = .done;
    }

    /// Ends the drag with no action.
    pub fn cancel(s: *Source) void {
        if (s.target) |t| if (s.phase == .drag or s.phase == .released) s.put(xdnd.leaveMessage(s.atoms, s.window, t.win));
        s.phase = .done;
    }
};

const testing = std.testing;

const test_atoms: xdnd.Atoms = .{
    .enter = 301,
    .position = 302,
    .status = 303,
    .leave = 304,
    .drop = 305,
    .finished = 306,
    .action_copy = 309,
    .uri_list = 310,
    .action_move = 315,
};

fn testSource() Source {
    return .{ .atoms = test_atoms, .window = 0x500, .types = .{ 310, 0, 0 } };
}

/// Checks the types of the messages since the last event.
fn expectTypes(s: *Source, types: []const u32) !void {
    const got = s.take();
    try testing.expectEqual(types.len, got.len);
    for (types, got) |t, m| try testing.expectEqual(t, std.mem.readInt(u32, m.event[8..12], .little));
}

fn answer(typ: u32, l: [5]u32) [32]u8 {
    return xdnd.clientMessage(0x500, typ, l);
}

test "xdndsrc: a drag over a target, and its drop" {
    var s = testSource();
    s.motion(null, 1, 1, 10, true);
    try expectTypes(&s, &.{});
    const a: Target = .{ .win = 7, .dest = 8, .version = 5 };
    s.motion(a, 2, 3, 11, true);
    const m = s.take();
    try testing.expectEqual(@as(usize, 2), m.len);
    // The proxy gets the message, which names the window.
    try testing.expectEqual(@as(u32, 8), m[0].dest);
    try testing.expectEqual(@as(u32, 7), std.mem.readInt(u32, m[0].event[4..8], .little));
    try testing.expectEqual(@as(u32, 5 << 24), xdnd.word(&m[0].event, 1));
    try testing.expectEqual(@as(u32, 310), xdnd.word(&m[0].event, 2));
    try testing.expectEqual(@as(u32, (2 << 16) | 3), xdnd.word(&m[1].event, 2));
    try testing.expectEqual(@as(u32, 315), xdnd.word(&m[1].event, 4));
    // Two motions before the status give one position, with the last point.
    s.motion(a, 4, 4, 12, true);
    s.motion(a, 5, 5, 13, true);
    try expectTypes(&s, &.{});
    s.release(14);
    try expectTypes(&s, &.{});
    s.status(&answer(303, .{ 7, 1, 0, 0, 309 }));
    try testing.expectEqual(@as(u32, (5 << 16) | 5), xdnd.word(&s.out[0].event, 2));
    try expectTypes(&s, &.{302});
    s.status(&answer(303, .{ 7, 1, 0, 0, 309 }));
    try testing.expectEqual(@as(u32, 14), xdnd.word(&s.out[0].event, 2));
    try expectTypes(&s, &.{305});
    // Another window cannot end the drop.
    s.finished(&answer(306, .{ 9, 1, 309, 0, 0 }));
    try testing.expect(s.phase == .dropped);
    s.finished(&answer(306, .{ 7, 1, 315, 0, 0 }));
    try testing.expect(s.phase == .done);
    try testing.expectEqual(DragAction.move, s.result);
}

test "xdndsrc: a change of the target and a cancel send a leave, and a late status does not count" {
    const a: Target = .{ .win = 7, .dest = 7, .version = 5 };
    const b: Target = .{ .win = 9, .dest = 9, .version = 4 };
    var s = testSource();
    s.motion(a, 1, 1, 1, false);
    try expectTypes(&s, &.{ 301, 302 });
    s.motion(b, 2, 2, 2, false);
    try expectTypes(&s, &.{ 304, 301, 302 });
    // A late status of the old target does not count.
    s.status(&answer(303, .{ 7, 1, 0, 0, 309 }));
    try testing.expect(s.waiting and !s.accepted);
    s.motion(null, 3, 3, 3, false);
    try expectTypes(&s, &.{304});
    s.motion(b, 4, 4, 4, false);
    try expectTypes(&s, &.{ 301, 302 });
    s.cancel();
    try expectTypes(&s, &.{304});
    try testing.expect(s.phase == .done and s.result == .none);
}

test "xdndsrc: a target that goes away" {
    const a: Target = .{ .win = 7, .dest = 7, .version = 5 };
    var s = testSource();
    s.motion(a, 1, 1, 1, false);
    s.status(&answer(303, .{ 7, 1, 0, 0, 309 }));
    s.n = 0;
    s.gone(8);
    try testing.expect(s.target != null);
    s.gone(7);
    try testing.expect(s.phase == .drag and s.target == null and !s.accepted);
    s.motion(a, 2, 2, 2, false);
    s.status(&answer(303, .{ 7, 1, 0, 0, 309 }));
    s.release(3);
    try expectTypes(&s, &.{ 301, 302, 305 });
    s.gone(7);
    try testing.expect(s.phase == .done and s.result == .none);
}

test "xdndsrc: a drop that fails, and the result of an old version" {
    const a: Target = .{ .win = 7, .dest = 7, .version = 5 };
    const ok = answer(303, .{ 7, 1, 0, 0, 309 });
    var s = testSource();
    s.motion(a, 1, 1, 1, false);
    s.status(&answer(303, .{ 7, 2, 0, 0, 0 }));
    s.n = 0;
    s.release(2);
    try expectTypes(&s, &.{304});
    try testing.expect(s.phase == .done and s.result == .none);
    s = testSource();
    s.motion(a, 1, 1, 1, false);
    s.status(&ok);
    s.release(2);
    s.finished(&answer(306, .{ 7, 0, 0, 0, 0 }));
    try testing.expectEqual(DragAction.none, s.result);
    s = testSource();
    s.motion(.{ .win = 7, .dest = 7, .version = 4 }, 1, 1, 1, false);
    s.status(&ok);
    s.release(2);
    s.finished(&answer(306, .{ 7, 0, 0, 0, 0 }));
    try testing.expectEqual(DragAction.copy, s.result);
    // A move that the drag did not offer is a copy, in both versions.
    for ([_]u8{ 4, 5 }) |version| {
        s = testSource();
        s.wanted = s.atoms.action_copy;
        s.motion(.{ .win = 7, .dest = 7, .version = version }, 1, 1, 1, false);
        s.status(&answer(303, .{ 7, 1, 0, 0, 315 }));
        s.release(2);
        s.finished(&answer(306, .{ 7, 1, 315, 0, 0 }));
        try testing.expectEqual(DragAction.copy, s.result);
    }
    // An action that is no copy and no move.
    s = testSource();
    s.motion(a, 1, 1, 1, false);
    s.status(&ok);
    s.release(2);
    s.finished(&answer(306, .{ 7, 1, 999, 0, 0 }));
    try testing.expectEqual(DragAction.none, s.result);
}
