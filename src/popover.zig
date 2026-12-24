//! The popovers in popup windows, for a backend with `Platform.popovers`
//! (the web build). The list of a `ttk::combobox` and a tooltip then go
//! in a popup surface each, so they can extend past the window, as a
//! posted menu does (`widgets/menupop.zig`). On the other backends the
//! toplevel paints them over its widgets.
//!
//! The owner of a popover gives a `Spec` at each paint of its toplevel
//! (`want`): the anchor in the toplevel, the side, the offset, the margin
//! for the shadow and the slide, the size of the box, and a paint
//! function. A spec with another anchor makes a new popup. A spec with
//! another size resizes the popup. No spec destroys it. The backend
//! places the popup and gives the place in `Window.pos`, so the box in
//! the coordinates of the toplevel is that place plus the margin
//! (`boxOf`). The owner reads the box for its hit test.
//!
//! The popover keeps the coordinates of the toplevel: an event of the
//! popup gets the place of the popup added to its position and goes to
//! the toplevel, as in `menupop.zig`. After each frame of the toplevel,
//! each popup paints with the offset of its place (`paintAll`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const geom = @import("base/geom.zig");
const event = @import("base/event.zig");
const widget = @import("widget.zig");
const scene_mod = @import("scene.zig");
const plat = @import("platform/platform.zig");
const render_thread = @import("render/thread.zig");
const Atlas = @import("text/atlas.zig").Atlas;
const App = @import("app.zig").App;
const Widget = widget.Widget;
const Window = plat.Window;

/// The largest side of a popup surface in device pixels.
const max_side: u32 = 16384;

pub const Kind = enum { list, tip };

pub const Spec = struct {
    top: *Widget,
    /// The rectangle in the toplevel that the box goes next to.
    anchor: geom.Rect,
    side: plat.Popup.Side = .below,
    offset: geom.Point = .{},
    /// The room around the box for its shadow and its slide.
    margin: geom.Insets = .{},
    /// The size of the box, without the margin.
    size: geom.Size,
    /// True: the popup takes the pointer and closes at a press outside it.
    grab: bool = true,
    /// Paints the popover in the coordinates of the toplevel.
    paint: *const fn (app: *App, b: *scene_mod.Builder) anyerror!void,
    /// The system dismissed the popup (a press outside it). Null: nothing.
    close: ?*const fn (app: *App) void = null,

    fn sameAnchor(a: *const Spec, b: *const Spec) bool {
        return a.top == b.top and a.side == b.side and a.grab == b.grab and
            std.meta.eql(a.anchor, b.anchor) and std.meta.eql(a.offset, b.offset) and std.meta.eql(a.margin, b.margin);
    }

    fn surface(s: *const Spec) geom.Size {
        return .{ .w = s.size.w + s.margin.horizontal(), .h = s.size.h + s.margin.vertical() };
    }
};

pub const Pop = struct {
    spec: Spec,
    win: *Window,
    render: *render_thread.RenderThread,
    atlas_seen: u32 = Atlas.seen_none,
    painted: bool = false,
    advanced_us: i64 = 0,
};

pub const Pops = struct {
    items: [2]?Pop = .{ null, null },
};

/// True when the popovers go in popup windows.
pub fn active(app: *App) bool {
    return app.platform.popups and app.platform.popovers;
}

fn slot(app: *App, kind: Kind) *?Pop {
    return &app.popovers.items[@backingInt(kind)];
}

fn destroy(app: *App, p: *Pop) void {
    app.giveRender(p.render);
    app.platform.destroyWindow(p.win);
}

/// Makes the popup of `kind` follow `spec`. Null destroys it.
pub fn want(app: *App, kind: Kind, spec: ?Spec) void {
    const s = slot(app, kind);
    var ns = spec orelse {
        if (s.*) |*p| destroy(app, p);
        s.* = null;
        return;
    };
    if (!app.platform.popover_margin) ns.margin = .{};
    if (s.*) |*p| {
        if (p.spec.sameAnchor(&ns)) {
            if (!std.meta.eql(p.spec.size, ns.size)) app.platform.vtable.requestSize(app.platform.ptr, p.win, ns.surface());
            p.spec = ns;
            return;
        }
        destroy(app, p);
        s.* = null;
    }
    const parent = app.winOf(ns.top) orelse return;
    const win = app.platform.createWindow(.{ .size = ns.surface(), .popup = .{
        .parent = parent,
        .anchor = ns.anchor,
        .side = ns.side,
        .offset = ns.offset,
        .margin = ns.margin,
        .grab = ns.grab,
    } }) catch |e| return app.frameError(e);
    const mode: render_thread.Mode = if (app.render_ready) app.render.mode else .inline_draw;
    const r = app.takeRender(mode, app.platform.target(win)) catch |e| {
        app.platform.destroyWindow(win);
        return app.frameError(e);
    };
    s.* = .{ .spec = ns, .win = win, .render = r };
}

/// The box of the popover of `kind` in the coordinates of its toplevel, or null.
pub fn boxOf(app: *App, kind: Kind) ?geom.Rect {
    const p = slot(app, kind).* orelse return null;
    return .{ .x = p.win.pos.x + p.spec.margin.left, .y = p.win.pos.y + p.spec.margin.top, .w = p.spec.size.w, .h = p.spec.size.h };
}

/// `boxOf`, or null when the popover is still the one of another anchor.
pub fn boxAt(app: *App, kind: Kind, top: *const Widget, anchor: geom.Rect) ?geom.Rect {
    const p = slot(app, kind).* orelse return null;
    if (p.spec.top != top or !std.meta.eql(p.spec.anchor, anchor)) return null;
    return boxOf(app, kind);
}

/// Destroys the popovers of the toplevel `top`, before its window goes away.
pub fn dropFor(app: *App, top: *const Widget) void {
    for (&app.popovers.items) |*s| if (s.*) |*p| if (p.spec.top == top) {
        destroy(app, p);
        s.* = null;
    };
}

/// Destroys each popover, at the end of the program.
pub fn dropAll(app: *App) void {
    for (&app.popovers.items) |*s| if (s.*) |*p| {
        destroy(app, p);
        s.* = null;
    };
}

/// Paints the popovers of the toplevel `top`, after its frame.
pub fn paintAll(app: *App, top: *Widget) void {
    for (&app.popovers.items) |*s| if (s.*) |*p| if (p.spec.top == top) {
        paintPop(app, p) catch |e| app.frameError(e);
    };
}

fn paintPop(app: *App, p: *Pop) !void {
    const win = p.win;
    const scale = win.scale;
    const dw: u32 = @intCast(std.math.clamp(num.pxRound(@as(f64, @floatFromInt(win.size.w)) * scale), 1, max_side));
    const dh: u32 = @intCast(std.math.clamp(num.pxRound(@as(f64, @floatFromInt(win.size.h)) * scale), 1, max_side));
    const fr = p.render.back();
    fr.time_us = app.platform.nowUs();
    const saved_frame = app.anim_frame;
    const saved_more = app.anim_more;
    app.anim_frame = fr;
    app.anim_more = false;
    // A part that moves on the UI thread makes the toplevel paint again.
    defer {
        app.anim_frame = saved_frame;
        app.anim_more = saved_more or app.anim_more;
    }
    app.atlas.beginPaint();
    while (true) {
        fr.reset(app.gpa);
        fr.scene.reset(dw, dh);
        fr.scene.clear = .{ 0, 0, 0, 0 };
        var b = scene_mod.Builder.init(app.gpa, &fr.scene, scale);
        // A material of the popover, such as the Acrylic of a list on
        // Windows (#2414), as in the frame of a toplevel.
        b.materials = app.platform.vtable.setMaterials != null and
            if (app.platform.vtable.hasMaterials) |f| f(app.platform.ptr, win) else true;
        b.pushOffset(-win.pos.x, -win.pos.y);
        try p.spec.paint(app, &b);
        b.popOffset();
        if (!app.atlas.paintAgain()) break;
    }
    try app.atlas.takePatchesFor(app.gpa, &fr.patches, &p.atlas_seen);
    try app.atlas.ext.keepShown(app.gpa, &fr.patches, fr.scene.quads.items);
    if (app.platform.vtable.setMaterials) |f| f(app.platform.ptr, win, fr.scene.backdrops.items);
    p.render.submit();
    p.painted = true;
    p.advanced_us = app.platform.nowUs();
    if (p.render.mode == .inline_draw and p.render.held_running) app.platform.requestFrame(p.win);
}

/// Moves the frame animations of the popovers to the time of the clock,
/// as `menupop.advance` does for the web build.
pub fn advance(app: *App) void {
    for (&app.popovers.items) |*s| if (s.*) |*p| {
        if (!p.painted or p.render.mode != .inline_draw or !p.render.held_running) continue;
        const now = app.platform.nowUs();
        if (now == p.advanced_us) continue;
        p.advanced_us = now;
        if (p.render.advance(now)) app.platform.requestFrame(p.win);
    };
}

/// True while a frame animation of a popover runs.
pub fn running(app: *App) bool {
    for (app.popovers.items) |s| if (s) |p| if (p.render.held_running) return true;
    return false;
}

/// Waits for the submitted frames of the popovers; `stop` also stops the held frames.
pub fn flush(app: *App, stop: bool) void {
    for (&app.popovers.items) |*s| if (s.*) |*p| if (stop) p.render.stopHeld() else p.render.flush();
}

fn retarget(ev: event.Event, win: *Window, o: geom.Point) event.Event {
    var e = ev;
    const ox: f32 = @floatFromInt(o.x);
    const oy: f32 = @floatFromInt(o.y);
    switch (e) {
        .motion => |*m| {
            m.window = win;
            m.x += ox;
            m.y += oy;
        },
        .button => |*m| {
            m.window = win;
            m.x += ox;
            m.y += oy;
        },
        .scroll => |*m| {
            m.window = win;
            m.x += ox;
            m.y += oy;
        },
        .touch => |*m| {
            m.window = win;
            m.x += ox;
            m.y += oy;
        },
        .leave => |*m| m.window = win,
        .key => |*m| m.window = win,
        .preedit => |*m| m.window = win,
        .commit => |*m| m.window = win,
        else => {},
    }
    return e;
}

/// Handles an event of a popover window. Gives false for an event of another window.
pub fn handleEvent(app: *App, ev: event.Event) bool {
    const win = ev.window() orelse return false;
    for (&app.popovers.items) |*s| if (s.*) |*p| if (p.win == win) {
        const top = p.spec.top;
        switch (ev) {
            .frame => if (!p.painted or p.render.mode != .inline_draw) paintPop(app, p) catch |e| app.frameError(e) else {
                const now = app.platform.nowUs();
                if (now != p.advanced_us) {
                    p.advanced_us = now;
                    if (p.render.advance(now)) app.platform.requestFrame(p.win);
                }
            },
            .close => if (p.spec.close) |f| f(app),
            .resize, .scale => if (top.alive()) top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true }),
            .motion, .button, .scroll, .leave, .key, .preedit, .commit => {
                if (!top.alive()) return true;
                const tw = app.winOf(top) orelse return true;
                @import("dispatch.zig").handleIn(app, retarget(ev, tw, p.win.pos), top);
            },
            .touch => {
                if (!top.alive()) return true;
                const tw = app.winOf(top) orelse return true;
                app.finger(retarget(ev, tw, p.win.pos).touch, top);
            },
            else => {},
        }
        return true;
    };
    return false;
}
