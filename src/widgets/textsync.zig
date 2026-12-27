//! The subcommands `sync` and `pendingsync` of the `text` widget, and the
//! virtual event `<<WidgetViewSync>>`.
//!
//! As in Tk, the line metrics of a view are out of date after an edit
//! until an idle call brings them up to date. An edit of a view that is in
//! sync makes it pending, sends `<<WidgetViewSync>>` with `%d` 0 from a
//! timer, and schedules the idle call. The idle call, or `sync` with no
//! `-command`, makes the view in sync again and sends the event with `%d`
//! 1. The timer sends the events of `sync` too, so a script that waits
//! for the event after `sync` gets it. The idle call, and a change of
//! the width, also lay out the lines that have an estimate of their
//! height (textview.zig), a part of them in each idle call, so the
//! fractions of `yview` become exact.
//!
//! An edit in a `<<WidgetViewSync>>` binding makes the next idle call
//! wait for a later `update` or for a wait of the event loop. So an
//! `update` ends when the binding edits the text each time, and a loop of
//! `update` until `pendingsync` is 0 ends too, as in Tk, where a timer
//! does this work.
//!
//! `sync -command` keeps the script and runs it at the global level when
//! the view is in sync: at the idle call when the view is pending, or at
//! the next idle call when it is in sync.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const text = @import("text.zig");
const textview = @import("textview.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

pub const State = struct {
    pending: bool = false,
    idle: ?u64 = null,
    timer: ?u64 = null,
    /// The values of `%d` that the timer sends, in order.
    events: [2]u8 = undefined,
    n_events: u8 = 0,
    /// A `<<WidgetViewSync>>` binding runs.
    sending: bool = false,
    /// The scripts of `sync -command`, in order.
    cmds: std.ArrayListUnmanaged([]u8) = .empty,
};

fn state(w: *Widget) *State {
    return &text.viewData(w).sync;
}

/// An edit changed the text of the view `w`.
pub fn outOfDate(w: *Widget) void {
    const s = state(w);
    if (s.pending) return;
    s.pending = true;
    queueEvent(w, 0);
    scheduleIdle(w);
}

fn queueEvent(w: *Widget, v: u8) void {
    const s = state(w);
    if (s.n_events < s.events.len) {
        s.events[s.n_events] = v;
        s.n_events += 1;
    } else s.events[s.events.len - 1] = v;
    if (s.timer == null) s.timer = w.app.loop.addNative(0, sendEvents, w) catch null;
}

fn scheduleIdle(w: *Widget) void {
    const s = state(w);
    if (s.idle != null) return;
    const loop = &w.app.loop;
    // The first turn can be an `update` in the binding itself: with a call
    // in it, the binding runs in itself again and again.
    s.idle = (if (s.sending) loop.addNativeLater(1000, 2, runIdle, w) else loop.addNativeIdle(runIdle, w)) catch null;
}

fn sendEvent(w: *Widget, in_sync: bool) void {
    const was = state(w).sending;
    state(w).sending = true;
    w.app.virtualEventData(w, "WidgetViewSync", if (in_sync) "1" else "0");
    if (w.alive()) state(w).sending = was;
}

fn sendEvents(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    const s = state(w);
    s.timer = null;
    const n = s.n_events;
    const evs = s.events;
    s.n_events = 0;
    for (evs[0..n]) |v| {
        if (!w.alive()) return;
        sendEvent(w, v == 1);
    }
}

/// Makes the view in sync: an event when it was pending.
fn finish(w: *Widget, now: bool) void {
    const s = state(w);
    if (!s.pending) return;
    s.pending = false;
    if (now) queueEvent(w, 1) else sendEvent(w, true);
}

fn runCmds(w: *Widget) void {
    const app = w.app;
    while (w.alive()) {
        const s = state(w);
        if (s.cmds.items.len == 0) return;
        const script = s.cmds.orderedRemove(0);
        defer app.gpa.free(script);
        app.callback(script);
    }
}

/// The heights of the lines need a layout: an idle call lays them out.
pub fn measureLater(w: *Widget) void {
    scheduleIdle(w);
}

/// Lines that the idle call lays out before it gives the loop a turn.
const idle_lines = 2000;

fn runIdle(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    state(w).idle = null;
    // The rest of the lines measure from a timer of 1 ms of the event
    // loop, as the AsyncUpdateLineMetrics of Tk does: an `update` after a
    // large insert returns after one round (ztk#2321), and each later
    // `update` does one round.
    if (!textview.measureSome(w, idle_lines)) {
        const s = state(w);
        // The measure can ask for an idle measure again (a new width):
        // the timer takes its place.
        if (s.idle) |id| _ = w.app.loop.cancel(id);
        s.idle = w.app.loop.addNativeLater(1000, 1, runIdle, w) catch null;
        return;
    }
    if (!w.alive()) return;
    finish(w, false);
    if (w.alive()) runCmds(w);
}

pub fn cmdSync(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len == 2) {
        const s = state(w);
        if (s.idle) |id| _ = w.app.loop.cancel(id);
        s.idle = null;
        _ = textview.measureSome(w, std.math.maxInt(usize));
        finish(w, true);
        runCmds(w);
        return Value.empty;
    }
    if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sync ?-command command?\"", .{w.path});
    const opt = try it.str(argv[2]);
    if (!std.mem.eql(u8, opt, "-command")) return it.fail("wrong option \"{s}\": should be \"-command\"", .{opt});
    const s = state(w);
    try s.cmds.append(w.app.gpa, try w.app.gpa.dupe(u8, try it.str(argv[3])));
    scheduleIdle(w);
    return Value.empty;
}

pub fn cmdPending(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} pendingsync\"", .{w.path});
    return .{ .int = @intFromBool(state(w).pending) };
}

pub fn deinit(w: *Widget) void {
    const s = state(w);
    if (s.idle) |id| _ = w.app.loop.cancel(id);
    if (s.timer) |id| _ = w.app.loop.cancel(id);
    for (s.cmds.items) |c| w.app.gpa.free(c);
    s.cmds.deinit(w.app.gpa);
    s.* = .{};
}
