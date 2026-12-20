//! The hub of the Tk apps of a process (docs/dev/tk-child-interp.md).
//! Each `App` has the state of one app; the backend and the event loop
//! are one per process, so the apps share them through the hub. The first
//! app makes the hub and owns it. The hub sends each event of the backend
//! to the app that owns its window, and a wait of any app serves the
//! timers and the events of all of them, as Tcl has one event loop for a
//! thread. With one app, each step is the step of that app alone.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const event = @import("base/event.zig");
const platform_mod = @import("platform/platform.zig");
const App = @import("app.zig").App;
const Atlas = @import("text/atlas.zig").Atlas;
const Window = platform_mod.Window;

pub const Hub = struct {
    gpa: std.mem.Allocator,
    /// The apps, the owner first.
    apps: std.ArrayListUnmanaged(*App) = .empty,
    /// The count of the moves in the stacking order of the toplevels of
    /// all the apps, which share one screen: a window of a child app
    /// (`load {} Tk child`) can cover a window of its parent.
    stack_count: i64 = 0,
    /// A child app came or went: the main loop runs a collection at its
    /// next safe point, so the garbage of `load` and of the deleted
    /// interpreter goes back to the heap (ztk#2449).
    collect_due: bool = false,
    /// The glyph atlas of all the apps. A page of the atlas is 1 MB, so a
    /// child app with a page of its own cost 1 MB more (ztk#2449). Each
    /// surface takes the patches since its own last take
    /// (`Atlas.takePatchesFor`), so the apps can share it.
    atlas: Atlas,

    pub fn create(gpa: std.mem.Allocator) !*Hub {
        const h = try gpa.create(Hub);
        h.* = .{ .gpa = gpa, .atlas = Atlas.init(gpa) };
        return h;
    }

    pub fn destroy(h: *Hub) void {
        h.apps.deinit(h.gpa);
        h.atlas.deinit();
        h.gpa.destroy(h);
    }

    pub fn add(h: *Hub, app: *App) !void {
        try h.apps.append(h.gpa, app);
    }

    pub fn remove(h: *Hub, app: *App) void {
        for (h.apps.items, 0..) |a, i| if (a == app) {
            _ = h.apps.orderedRemove(i);
            return;
        };
    }

    /// The app with the window `win`, or null.
    pub fn appOfWindow(h: *Hub, win: *const Window) ?*App {
        for (h.apps.items) |a| if (a.topOfWindow(win) != null) return a;
        return null;
    }

    /// Moves each event of `from.events` with a window of another app to
    /// the queue of that app. An event with no window stays.
    pub fn route(h: *Hub, from: *App) void {
        if (h.apps.items.len < 2) return;
        var keep = from.event_head;
        var i = from.event_head;
        while (i < from.events.items.len) : (i += 1) {
            const ev = from.events.items[i];
            if (ev.window()) |win| if (from.topOfWindow(win) == null) if (h.appOfWindow(win)) |to| {
                to.events.append(to.gpa, ev) catch {};
                continue;
            };
            from.events.items[keep] = ev;
            keep += 1;
        }
        from.events.shrinkRetainingCapacity(keep);
    }

    /// The earliest timeout of the timers of all the apps, in µs.
    pub fn nextTimeoutUs(h: *Hub, first: ?i64) ?i64 {
        var t = first;
        for (h.apps.items[1..]) |a| if (a.loop.nextTimeoutUs()) |x| {
            t = if (t) |y| @min(x, y) else x;
        };
        return t;
    }

    // The callbacks of the backend go to the app of the window.

    fn appFor(ctx: *anyopaque, w: *const Window) *App {
        const h: *Hub = @ptrCast(@alignCast(ctx));
        return h.appOfWindow(w) orelse h.apps.items[0];
    }

    pub fn liveResize(ctx: *anyopaque, w: *Window, size: geom.Size) void {
        App.liveResize(@ptrCast(appFor(ctx, w)), w, size);
    }

    pub fn liveTick(ctx: *anyopaque, w: *Window) void {
        App.liveTick(@ptrCast(appFor(ctx, w)), w);
    }

    pub fn accessTree(ctx: *anyopaque, w: *Window, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(platform_mod.AccessNode)) void {
        App.accessTree(@ptrCast(appFor(ctx, w)), w, gpa, out);
    }

    pub fn accessAct(ctx: *anyopaque, w: *Window, id: u64) bool {
        return App.accessAct(@ptrCast(appFor(ctx, w)), w, id);
    }

    pub fn accessValue(ctx: *anyopaque, w: *Window, id: u64, gpa: std.mem.Allocator) ?platform_mod.AccessValue {
        return App.accessValue(@ptrCast(appFor(ctx, w)), w, id, gpa);
    }

    pub fn accessSetValue(ctx: *anyopaque, w: *Window, id: u64, text: []const u8) bool {
        return App.accessSetValue(@ptrCast(appFor(ctx, w)), w, id, text);
    }
};
