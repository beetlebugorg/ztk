//! The subcommands `sync` and `pendingsync` of the `text` widget, and the
//! virtual event `<<WidgetViewSync>>`.
//!
//! As in Tk, the line metrics of a view are out of date after an edit
//! until an idle call brings them up to date. An edit of a view that is in
//! sync makes it pending, sends `<<WidgetViewSync>>` with `%d` 0 from a
//! timer, and schedules the idle call. The idle call, or `sync` with no
//! `-command`, makes the view in sync again and sends the event with `%d`
//! 1. The timer sends the events of `sync` too, so a script that waits
//! for the event after `sync` gets it. The layout of ztk needs no line
//! metrics, so the idle call only changes the state.
//!
//! `sync -command` keeps the script and runs it at the global level when
//! the view is in sync: at the idle call when the view is pending, or at
//! the next idle call when it is in sync.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const text = @import("text.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;

pub const State = struct {
    pending: bool = false,
    idle: ?u64 = null,
    timer: ?u64 = null,
    /// The values of `%d` that the timer sends, in order.
    events: [2]u8 = undefined,
    n_events: u8 = 0,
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
    if (s.idle == null) s.idle = w.app.loop.addNativeIdle(runIdle, w) catch null;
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
        w.app.virtualEventData(w, "WidgetViewSync", if (v == 1) "1" else "0");
    }
}

/// Makes the view in sync: an event when it was pending.
fn finish(w: *Widget, now: bool) void {
    const s = state(w);
    if (!s.pending) return;
    s.pending = false;
    if (now) queueEvent(w, 1) else w.app.virtualEventData(w, "WidgetViewSync", "1");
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

fn runIdle(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    state(w).idle = null;
    finish(w, false);
    if (w.alive()) runCmds(w);
}

pub fn cmdSync(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len == 2) {
        const s = state(w);
        if (s.idle) |id| _ = w.app.loop.cancel(id);
        s.idle = null;
        finish(w, true);
        runCmds(w);
        return Value.empty;
    }
    if (argv.len != 4) return it.fail("wrong # args: should be \"{s} sync ?-command command?\"", .{w.path});
    const opt = try it.str(argv[2]);
    if (!std.mem.eql(u8, opt, "-command")) return it.fail("wrong option \"{s}\": should be \"-command\"", .{opt});
    const s = state(w);
    try s.cmds.append(w.app.gpa, try w.app.gpa.dupe(u8, try it.str(argv[3])));
    scheduleIdle(w);
    return Value.empty;
}

pub fn cmdPending(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len != 2) return it.fail("wrong # args: should be \"{s} pendingsync\"", .{w.path});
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
