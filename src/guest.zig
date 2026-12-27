//! The app of a child interpreter in a frame of its host
//! (`safe::loadTk CHILD -use [winfo id .frame]`). Its `.` has no window of
//! the system: the paint of the host paints it, as a group at the place of
//! the container and inside its clip. The frames, the pointer, the keys,
//! and the cursor of the guest go through the window of the host, so a
//! guest works on a system with one window for each app, such as a phone.
//!
//! The two apps share the page of glyphs and images, as they share one
//! scene. Each has its own number in the keys of the page
//! (`Atlas.owner`), so an app does not get an image of the other one.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const event = @import("base/event.zig");
const geom = @import("base/geom.zig");
const dispatch = @import("dispatch.zig");
const embed = @import("embed.zig");
const platform = @import("platform/platform.zig");
const scene = @import("scene.zig");
const textinput = @import("textinput.zig");
const widget = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget.Widget;

/// The window of the `.` of a guest, and its place in the page of glyphs.
pub const Window = struct {
    win: platform.Window,
    /// The number of the app in the keys of the page.
    owner: u32,
    /// The guest asked for a frame.
    due: bool = false,
    /// The next frame draws a picture of its own, for `ztk::snapshot`.
    picture: bool = false,
};

/// What the host keeps about its guests.
pub const Input = struct {
    /// The guest under the pointer.
    over: ?*App = null,
    /// The guest that has the pointer while a button is down.
    held: ?*App = null,
    fingers: [10]Finger = @splat(.{}),

    const Finger = struct { id: u32 = 0, app: ?*App = null };
};

var owners: std.atomic.Value(u32) = .init(1);

/// The window of a new guest of the app `host` in the container `c`.
pub fn window(app: *App, c: *Widget) Window {
    return .{
        .win = .{
            .size = .{ .w = @max(c.geom.w, 1), .h = @max(c.geom.h, 1) },
            .scale = if (c.app.winOf(c.toplevel())) |w| w.scale else 1,
            .guest = .{ .ctx = app, .host = hostOf, .frame = askFrame },
        },
        .owner = owners.fetchAdd(1, .monotonic),
    };
}

/// The container of a guest, or null when the container is gone.
pub fn containerOf(app: *App) ?*Widget {
    if (app.guest == null) return null;
    const root = app.root orelse return null;
    const c = app.wmOf(root).embed orelse return null;
    return if (c.alive()) c else null;
}

/// The guest in the container `c`.
pub fn in(c: *const Widget) ?*App {
    if (c.app.hub.apps.items.len < 2) return null;
    const top = embed.topIn(c) orelse return null;
    if (top.app.guest == null or top != top.app.root or !top.alive()) return null;
    return top.app;
}

fn hostOf(ctx: *anyopaque) ?platform.Guest.Host {
    const app: *App = @ptrCast(@alignCast(ctx));
    const c = containerOf(app) orelse return null;
    const win = c.app.winOf(c.toplevel()) orelse return null;
    const o = dispatch.rootOrigin(c);
    return .{ .win = win, .at = .{ .x = o.x, .y = o.y - @import("lift.zig").paint(c.app, c.toplevel()) } };
}

fn askFrame(ctx: *anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx));
    app.guest.?.due = true;
    if (containerOf(app)) |c| c.app.requestFrame();
}

/// Runs the frames that the guests in the toplevel `top` asked for: the
/// style, the layout, and the bindings of them. The paint of `top` paints
/// them.
pub fn frames(app: *App, top: *Widget) void {
    const apps = &app.hub.apps;
    if (apps.items.len < 2) return;
    var i: usize = 0;
    while (i < apps.items.len) {
        const a = apps.items[i];
        if (a.guest) |*g| if (g.due) if (containerOf(a)) |c| if (c.toplevel() == top) {
            g.due = false;
            send(app, a, .{ .frame = .{ .window = &g.win, .time_us = app.platform.nowUs() } });
            if (!top.alive()) return;
        };
        // A script of the frame can end an app.
        i = if (std.mem.indexOfScalar(*App, apps.items, a)) |at| at + 1 else i;
    }
}

/// The frame of a guest is laid out: the host paints it. True when the
/// frame ends here.
pub fn laidOut(app: *App, top: *Widget, animating: bool, now: i64) bool {
    const g = &(app.guest orelse return false);
    if (top != app.root) return false;
    if (g.picture) return false;
    if (containerOf(app)) |c| {
        c.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        c.app.requestFrame();
    }
    top.dirty = widget.Dirty.none;
    app.frames += 1;
    app.last_frame_us = app.loop.clock.now(app.loop.clock.ctx);
    if (animating) again(app, now);
    return true;
}

/// Asks for the next frame of an animation.
fn again(app: *App, now: i64) void {
    if (!app.platform.clockRuns() and now == app.anim_requested_us) return;
    app.anim_requested_us = now;
    app.requestFrame();
}

/// Paints the guest `app` in its container `c`. An error in the paint of a
/// guest is an error of the guest: the host goes on.
pub fn paint(app: *App, c: *Widget, b: *scene.Builder) !void {
    const top = app.root orelse return;
    const host = c.app;
    app.enter();
    app.it.active += 1;
    const charge = @import("childapp.zig").chargeTo(app.it);
    const owner = host.atlas.owner;
    host.atlas.owner = app.guest.?.owner;
    const records = b.record_gpa;
    b.record_gpa = app.gpa;
    const outer = app.anim_frame;
    app.anim_frame = host.anim_frame;
    defer {
        app.anim_frame = outer;
        b.record_gpa = records;
        host.atlas.owner = owner;
        @import("childapp.zig").restore(app.it, charge);
        app.it.active -= 1;
        app.leave();
    }
    const box: geom.Rect = .{ .x = 0, .y = 0, .w = c.geom.w, .h = c.geom.h };
    // Both clips: a shadow or an outline of the guest ends at its container.
    b.pushClip(box);
    defer b.popClip();
    top.frames +%= 1;
    app.paint_frame = top.frames;
    app.slides_painted = false;
    app.anim_more = false;
    const before = b.*;
    const quads = b.scene.quads.items.len;
    paintAll(app, top, b, box) catch |e| {
        b.* = before;
        b.scene.quads.shrinkRetainingCapacity(quads);
        app.frameError(e);
    };
    // Widgets of a guest that are nested too deep.
    b.failed = before.failed;
    const now = app.platform.nowUs();
    app.anim_more_us = now;
    if (app.anim_more or app.slides_painted) again(app, now);
}

fn paintAll(app: *App, top: *Widget, b: *scene.Builder, box: geom.Rect) !void {
    try b.box(box, .{ .fill = top.style.background });
    try app.paintNode(top, b);
    try @import("lens.zig").paintLayer(app, top, b);
    try @import("widgets/menudraw.zig").paintBar(app, top, b);
    try @import("ttk/combobox.zig").paintPopdown(app, top, b);
    try @import("widgets/menudraw.zig").paintPosted(app, top, b);
    try @import("grab.zig").paintTip(app, top, b);
    try @import("dnd.zig").paintDrag(app, top, b);
}

/// Draws a frame of a guest alone, for its `ztk::snapshot`: a guest gets no
/// pixel of its host.
pub fn ownPicture(app: *App) void {
    const g = &(app.guest orelse return);
    const top = app.root orelse return;
    g.picture = true;
    defer g.picture = false;
    const owner = app.atlas.owner;
    app.atlas.owner = g.owner;
    defer app.atlas.owner = owner;
    top.dirty.paint = true;
    _ = app.frame(top) catch |e| app.frameError(e);
    app.flushRender();
}

/// Gives an event to the app of a guest. A script of it can delete its
/// interpreter, which then stays until the event is over.
fn send(host: *App, app: *App, ev: event.Event) void {
    @import("childapp.zig").deliver(host, app, ev);
}

/// True while a widget, a menu, or a drag of the host has the pointer.
fn busy(app: *App) bool {
    const d = &app.dispatch;
    if (d.grab) |g| if (g.alive()) return true;
    return d.thumb != null or app.menu_root != null or app.popdown.widget != null or app.dnd.session != null;
}

/// The guest at a point of the toplevel `top`.
fn under(app: *App, top: *Widget, x: f32, y: f32) ?*App {
    if (busy(app)) return null;
    const num = @import("base/num.zig");
    return in(@import("grab.zig").redirect(app, dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y))));
}

fn live(app: *App, guest: ?*App) ?*App {
    const g = guest orelse return null;
    return if (containerOf(g)) |c| (if (c.app == app) g else null) else null;
}

/// Gives an input of the toplevel `top` of the host to the guest that it is
/// for. True when a guest took it.
pub fn input(app: *App, top: *Widget, ev: event.Event) bool {
    if (app.hub.apps.items.len < 2) return false;
    const s = &app.guests;
    switch (ev) {
        .motion => |m| {
            const to = live(app, s.held) orelse under(app, top, m.x, m.y);
            enterGuest(app, top, to);
            forward(app, to orelse return false, ev);
        },
        .button => |b| {
            const to = live(app, s.held) orelse under(app, top, b.x, b.y);
            if (b.pressed) closeOthers(app, to);
            enterGuest(app, top, to);
            const g = to orelse return false;
            if (b.pressed) {
                s.held = g;
            } else if (!dispatch.buttonsLeft(b.mods, b.button)) s.held = null;
            forward(app, g, ev);
        },
        .scroll => |sc| forward(app, live(app, s.held) orelse under(app, top, sc.x, sc.y) orelse return false, ev),
        .pinch => |p| forward(app, under(app, top, p.x, p.y) orelse return false, ev),
        .leave => {
            if (live(app, s.held) != null) return true;
            enterGuest(app, top, null);
            return false;
        },
        .touch => |t| {
            var slot: ?*Input.Finger = null;
            for (&s.fingers) |*f| if (f.app != null and f.id == t.id) {
                slot = f;
            };
            if (t.phase == .began) {
                const g = under(app, top, t.x, t.y);
                if (slot == null and g != null) slot = for (&s.fingers) |*f| {
                    if (f.app == null) break f;
                } else null;
                if (slot) |f| f.* = .{ .id = t.id, .app = g };
            }
            const f = slot orelse return false;
            const g = f.app;
            if (t.phase == .ended or t.phase == .cancelled) f.app = null;
            forward(app, live(app, g) orelse return g != null, ev);
        },
        .key, .preedit, .commit, .delete_surrounding, .cursor_move => {
            if (busy(app) or !app.focus.window_focused) return false;
            const c = app.focus.current orelse return false;
            if (!c.alive() or c.toplevel() != top) return false;
            forward(app, in(c) orelse return false, ev);
        },
        else => return false,
    }
    return true;
}

/// A press outside of a guest closes its open list and its posted menus.
fn closeOthers(app: *App, to: ?*App) void {
    for (app.hub.apps.items) |g| {
        if (g == to or live(app, g) == null) continue;
        if (g.popdown.widget != null) @import("ttk/combobox.zig").unpost(g);
        if (g.menu_root != null) @import("widgets/menudraw.zig").unpostAll(g);
    }
}

/// The pointer goes into the guest `to`, or out of the last one. The app
/// that it leaves gets a leave event.
fn enterGuest(app: *App, top: *Widget, to: ?*App) void {
    const s = &app.guests;
    const from = live(app, s.over);
    s.over = to;
    if (from == to) return;
    if (from) |f| send(app, f, .{ .leave = .{ .window = &f.guest.?.win } });
    if (from == null and top.alive()) if (app.winOf(top)) |win| dispatch.handleIn(app, .{ .leave = .{ .window = win } }, top);
    // The next app sets its own cursor.
    app.dispatch.cursor = null;
    if (live(app, to)) |g| g.dispatch.cursor = null;
}

/// Gives an event of the host to the guest `g`, in the coordinates of the
/// guest.
fn forward(app: *App, g: *App, ev: event.Event) void {
    const c = containerOf(g) orelse return;
    const o = dispatch.rootOrigin(c);
    const dx: f32 = @floatFromInt(o.x);
    const dy: f32 = @floatFromInt(o.y);
    var e = ev;
    switch (e) {
        inline .motion, .button, .scroll, .touch, .pinch => |*p| {
            p.x -= dx;
            p.y -= dy;
            p.window = &g.guest.?.win;
        },
        inline .key, .preedit, .commit, .delete_surrounding, .cursor_move => |*p| p.window = &g.guest.?.win,
        else => return,
    }
    send(app, g, e);
}

/// The box in its window of the text widget `f` with the focus, or of the
/// one in the guest that `f` holds. Null for a widget with no text.
pub fn textBox(f: *Widget) ?geom.Rect {
    const g = in(f) orelse return if (textinput.isTextWidget(f)) textinput.boxInWindow(f) else null;
    const inner = g.focus.current orelse return null;
    if (!inner.alive() or inner.toplevel() != g.root) return null;
    const box = textBox(inner) orelse return null;
    const o = dispatch.rootOrigin(f);
    return box.translate(o.x, o.y);
}

/// The app `app` ends: no host gives it an input, and its guests, whose
/// container ends with it, use a page of their own.
pub fn gone(app: *App) void {
    for (app.hub.apps.items) |h| {
        if (h != app and h.atlas == &app.own_atlas) h.atlas = &h.own_atlas;
        const s = &h.guests;
        if (s.over == app) s.over = null;
        if (s.held == app) s.held = null;
        for (&s.fingers) |*f| if (f.app == app) {
            f.app = null;
        };
    }
}
