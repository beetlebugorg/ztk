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
    /// Counts the callbacks and the bindings that ran, and the passes that
    /// did work, so a step of the loop knows of a script that ran in a
    /// frame (`App.doOneEvent`).
    scripts: u64 = 0,
    /// A child app went: after the collection, the free memory of malloc
    /// goes back to the system (`giveBack`).
    trim_due: bool = false,
    /// The last input came from the keyboard, or no input came yet: a
    /// widget that gets the focus shows it (`focus.zig`). The apps share
    /// one keyboard and one pointer, so they share this.
    focus_shown: bool = true,
    /// The id of the next native menu. The backend has one table of menus
    /// for all the apps, so no two apps can have the same id.
    menu_next: platform_mod.MenuId = 1,
    /// The class bindings that the apps share, from the first app, read
    /// only (`bind.Table.share`). Null until the first app has its
    /// commands.
    binds: ?*@import("bind.zig").Table = null,

    pub fn create(gpa: std.mem.Allocator) !*Hub {
        const h = try gpa.create(Hub);
        h.* = .{ .gpa = gpa };
        return h;
    }

    pub fn destroy(h: *Hub) void {
        if (h.binds) |b| {
            b.deinit();
            h.gpa.destroy(b);
        }
        h.apps.deinit(h.gpa);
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

    /// A new id for a native menu. It is never 0, which means no menu.
    pub fn nextMenuId(h: *Hub) platform_mod.MenuId {
        if (h.menu_next == 0) h.menu_next = 1;
        defer h.menu_next +%= 1;
        return h.menu_next;
    }

    /// The app with the native menu `id`, or null.
    fn appOfMenu(h: *Hub, id: platform_mod.MenuId) ?*App {
        for (h.apps.items) |a| if (a.menu_ids.contains(id)) return a;
        return null;
    }

    /// The app that an event is for, or null when no other app than the
    /// one that polled it has a claim. The window of a `menu` event can be
    /// the key window, of another app, so there the menu decides.
    fn appOfEvent(h: *Hub, from: *App, ev: event.Event) ?*App {
        if (ev == .menu) if (h.appOfMenu(ev.menu.menu)) |a| return a;
        const win = ev.window() orelse return null;
        if (from.topOfWindow(win) != null) return null;
        return h.appOfWindow(win);
    }

    /// Moves each event of `from.events` for another app to the queue of
    /// that app. An event with no window stays.
    pub fn route(h: *Hub, from: *App) void {
        if (h.apps.items.len < 2) return;
        var keep = from.event_head;
        var i = from.event_head;
        while (i < from.events.items.len) : (i += 1) {
            const ev = from.events.items[i];
            if (h.appOfEvent(from, ev)) |to| if (to != from) {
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

    /// `opening` and `select` of a native menu go to the app of the menu. A
    /// menu of an app that ended gets nothing.
    pub fn menuCall(ctx: ?*anyopaque, id: platform_mod.MenuId, entry: i32, action: event.MenuAction) void {
        const h: *Hub = @ptrCast(@alignCast(ctx.?));
        const to = h.appOfMenu(id) orelse return;
        @import("childapp.zig").call(h.apps.items[0], to, {}, @import("widgets/menu.zig").handlerCall, .{ to, id, entry, action });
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

    pub fn accessRoot(ctx: *anyopaque, w: *Window) ?platform_mod.AccessNode {
        return App.accessRoot(@ptrCast(appFor(ctx, w)), w);
    }

    pub fn dropTest(ctx: *anyopaque, w: *Window, x: f32, y: f32, offer: platform_mod.DropTypes) platform_mod.DropTypes {
        return App.dropTest(@ptrCast(appFor(ctx, w)), w, x, y, offer);
    }

    pub fn accessAct(ctx: *anyopaque, w: *Window, id: u64) bool {
        return App.accessAct(@ptrCast(appFor(ctx, w)), w, id);
    }

    pub fn accessValue(ctx: *anyopaque, w: *Window, id: u64, gpa: std.mem.Allocator) ?platform_mod.AccessValue {
        return App.accessValue(@ptrCast(appFor(ctx, w)), w, id, gpa);
    }

    pub fn accessEdit(ctx: *anyopaque, w: *Window, id: u64) ?platform_mod.AccessEdit {
        return App.accessEdit(@ptrCast(appFor(ctx, w)), w, id);
    }

    pub fn accessSpan(ctx: *anyopaque, w: *Window, id: u64, unit: platform_mod.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?platform_mod.AccessSpan {
        return App.accessSpan(@ptrCast(appFor(ctx, w)), w, id, unit, at, end, gpa);
    }

    pub fn accessSetValue(ctx: *anyopaque, w: *Window, id: u64, text: []const u8) bool {
        return App.accessSetValue(@ptrCast(appFor(ctx, w)), w, id, text);
    }
};

extern "c" fn malloc_trim(pad: usize) c_int;

/// Gives the free memory of glibc malloc back to the system, after the
/// end of a child app: glibc keeps the freed blocks of the child in its
/// arenas, and only `malloc_trim` returns pages from the middle of an
/// arena. On musl, mallocng gives an empty group back by itself, so the
/// call is only for glibc (ztk#2449).
pub fn giveBack() void {
    const builtin = @import("builtin");
    if (comptime builtin.link_libc and builtin.os.tag == .linux and builtin.abi.isGnu()) _ = malloc_trim(0);
}
