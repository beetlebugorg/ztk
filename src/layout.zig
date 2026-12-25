//! The layout pass. A geometry manager has three functions: `measure`
//! sets the requested size of a container from its content, `arrange`
//! sets the geometry of the content, and `forget` ends the management of
//! one widget. `run` measures bottom-up for each widget with the measure
//! flag, then arranges top-down for each widget with the layout flag, and
//! again when an arrange flags a measure (a height for a width). A
//! requested size is at least 1 by 1, as in Tk. `setGeom` is the one
//! place that changes the geometry of a managed widget, so it can flag
//! the widget for its own layout and paint.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const debug = @import("debug.zig");
const ztcl = @import("ztcl");
const num = @import("base/num.zig");
const geom = @import("base/geom.zig");
const widget = @import("widget.zig");
const paint = @import("paint.zig");
const options = @import("options.zig");
const grid = @import("grid.zig");
const pack = @import("pack.zig");
const place = @import("place.zig");
const flex = @import("flex.zig");
const Widget = widget.Widget;

pub const Manager = struct {
    /// The result of `winfo manager`.
    name: []const u8,
    /// Sets the requested size of the container from its content.
    measure: *const fn (container: *Widget) void,
    /// Sets `geom` and `mapped` of each managed widget of the container.
    arrange: *const fn (container: *Widget) void,
    /// The manager stops managing the widget (it is deleted, or another
    /// manager gets it).
    forget: *const fn (w: *Widget) void,
    /// The container is deleted. The manager frees its data and lets go of
    /// the content that still exists.
    release: *const fn (container: *Widget) void,
    /// True when the container has managed content.
    has_content: ?*const fn (container: *const Widget) bool = null,
    /// True when the content sets the requested size of the container.
    propagates: ?*const fn (container: *const Widget) bool = null,
    /// The container of a managed widget. It differs from the parent
    /// after `-in`.
    container_of: ?*const fn (w: *const Widget) ?*Widget = null,
    /// True when the container manages a widget of another parent after
    /// `-in`: such content follows a move of the container.
    has_foreign: ?*const fn (container: *const Widget) bool = null,
    /// True for pack and grid: two such managers can share a container
    /// while one of them does not propagate.
    shares: bool = false,
    /// True for a manager that shares its container with a manager that
    /// `shares`, as a `ttk::notebook` does with pack: its pages do not
    /// count as content for the `claim` of the other one.
    coexists: bool = false,
};

/// True when `c` is `w`, or when `c` is inside `w` through the chain of
/// containers: the container of a window is its manager container
/// (`-in`) or else its parent, up to a toplevel. Tk walks the same chain
/// for pack, grid, and place (tkPlace.c ConfigureContent, tkPack.c
/// PackAfter, tkGrid.c ConfigureContent, and TkGetContainer in tkInt.h).
pub fn wouldLoop(w: *const Widget, c: *Widget) bool {
    var x: *Widget = c;
    while (true) {
        if (x == w) return true;
        if (x.isToplevel()) return false;
        const via: ?*Widget = if (x.manager) |m|
            (if (m == &place.manager) place.containerWidget(x) else if (m.container_of) |f| f(x) else null)
        else
            null;
        x = via orelse (x.parent orelse return false);
    }
}

/// The space that the border and the padding of a container take, in
/// whole logical pixels. The content goes inside it.
pub fn insets(c: *Widget) geom.Insets {
    c.app.ensureStyle(c);
    var i = paint.insets(&c.style);
    if (c.class.extra_insets) |f| {
        const e = f(c);
        i.top += e.top;
        i.right += e.right;
        i.bottom += e.bottom;
        i.left += e.left;
    }
    return i;
}

/// The length of the move of a widget to its new place.
pub const slide_us: i64 = 120_000;

/// A shown widget that a geometry manager moves goes to its new place
/// over `slide_us` with an ease-out curve (ztk#1938): `geom` gets the new
/// place at once, so `winfo` and the hit tests see it, and the paint
/// draws the widget and its subtree at an offset from it that goes to 0
/// (`slideOffset`). A move during a move starts from the shown place. A
/// new widget, a resize of the window by the user, `ZTK_NO_ANIMATION=1`,
/// the setting of the system for less motion, and `layout-animation:
/// none` in the style of the widget move it at once. The size changes at
/// once.
fn startSlide(w: *Widget, r: geom.Rect) void {
    const app = w.app;
    // The place where the last frame of the window painted the widget. A
    // widget that the last frame did not paint appears at once. A widget
    // that a manager hid for a moment in the frame keeps its place.
    const p = w.painted orelse return;
    if (p.frame != w.toplevel().frames) return;
    if (p.x == r.x and p.y == r.y) return;
    if (!app.animations or app.reduce_motion or app.no_slide or w.class.is_toplevel or !w.style.layout_animation) {
        w.slide = null;
        return;
    }
    const now = app.platform.nowUs();
    const cur = slideOffset(w, now);
    w.slide = .{
        .dx = cur[0] + @as(f32, @floatFromInt(p.x - r.x)),
        .dy = cur[1] + @as(f32, @floatFromInt(p.y - r.y)),
        .start_us = now,
    };
    app.slide_until_us = @max(app.slide_until_us, now + slide_us);
    app.requestFrame();
}

/// The offset of the paint of a widget from its place at a time, in
/// logical pixels: the offset at the start of its move times 1 - e(t),
/// with the ease-out e(t) = 1 - (1 - t)^3.
pub fn slideOffset(w: *Widget, now_us: i64) [2]f32 {
    const s = w.slide orelse return .{ 0, 0 };
    const t = @as(f32, @floatFromInt(now_us - s.start_us)) / @as(f32, @floatFromInt(slide_us));
    if (t >= 1 or t < 0) {
        if (t >= 1) w.slide = null;
        return .{ 0, 0 };
    }
    const k = (1 - t) * (1 - t) * (1 - t);
    return .{ s.dx * k, s.dy * k };
}

/// How long a widget keeps its widest width after a change of its width.
pub const hold_us: i64 = 1_000_000;

/// The hold of the width of a shown widget with text that changes
/// (`style.changingText`) and no content (ztk#1938). A
/// width that shrinks within `hold_us` of the last change of the
/// measured width keeps the old width for the geometry managers
/// (`widget.layoutWidth`), and a timer ends the hold `hold_us` after the
/// last change. So a number that goes 9, 10, 9 does not move the widgets
/// next to it back and forth, and the width shrinks once the changes
/// stop. A first change, a growth, and a widget with `width-hold: none`
/// in its style take the new width at once. `winfo reqwidth` gives the
/// measured width, as in Tk.
fn holdWidth(w: *Widget, old_w: i32, old_lw: i32) void {
    if (w.req.w == old_w) return;
    w.app.ensureStyle(w);
    if (!w.mapped or w.class.is_toplevel or !w.style.width_hold or !@import("style.zig").changingText(w)) {
        w.hold.w = 0;
        return;
    }
    const clock = w.app.loop.clock;
    const now = clock.now(clock.ctx);
    const active = if (w.hold.last_us) |t| now - t < hold_us else false;
    w.hold.last_us = now;
    if (w.req.w >= old_lw or !active) {
        w.hold.w = 0;
        return;
    }
    w.hold.w = old_lw;
    if (w.hold.timer) |id| _ = w.app.loop.cancel(id);
    w.hold.timer = w.app.loop.addNativeWeak(hold_us, endHold, w) catch null;
}

fn endHold(ctx: ?*anyopaque) void {
    const w: *Widget = @ptrCast(@alignCast(ctx.?));
    w.hold.timer = null;
    if (!w.alive() or w.hold.w == 0) return;
    w.hold.w = 0;
    // The container lays out its content again with the measured width.
    const c = if (w.manager) |m| (if (m.container_of) |f| f(w) else w.parent) else w.parent;
    if (c) |p| p.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// Stores the requested size. The size is at least 1 by 1. A manager
/// calls it from `measure`. `run` compares the result with the old size.
pub fn setReq(w: *Widget, size: geom.Size) void {
    w.req = .{ .w = std.math.clamp(size.w, 1, num.max_px), .h = std.math.clamp(size.h, 1, num.max_px) };
}

/// Sets the geometry and the mapped flag of a managed widget. A change
/// flags the widget for layout, so its own content follows, and flags the
/// paint of the toplevel.
pub fn setGeom(w: *Widget, r: geom.Rect, mapped: bool) bool {
    w.laid = true;
    const same = w.geom.x == r.x and w.geom.y == r.y and w.geom.w == r.w and w.geom.h == r.h and w.mapped == mapped;
    if (same) return false;
    if (mapped) startSlide(w, r);
    w.geom = r;
    w.mapped = mapped;
    if (mapped) w.has_window = true;
    w.dirty.layout = true;
    w.toplevel().dirty.paint = true;
    return true;
}

/// `setGeom` for a rectangle in the coordinates of `container`. A widget
/// is placed in its parent, so the offsets of the container and of its
/// ancestors below the parent are added, as for `pack -in` a sibling.
pub fn setGeomIn(container: *const Widget, w: *Widget, r: geom.Rect, mapped: bool) bool {
    var x = r.x;
    var y = r.y;
    var p: ?*const Widget = container;
    const parent = w.parent orelse return setGeom(w, r, mapped);
    while (p) |q| : (p = q.parent) {
        if (q == parent) break;
        x +|= q.geom.x;
        y +|= q.geom.y;
    }
    return setGeom(w, .{ .x = x, .y = y, .w = r.w, .h = r.h }, mapped);
}

/// True when the style of `s` has `display: none`: each geometry manager
/// gives it no space and does not map it (docs/styling.md).
pub fn styleHidden(s: *Widget) bool {
    s.app.ensureStyle(s);
    return s.style.flex.none;
}

/// Sets the mapped flag only.
pub fn setMapped(w: *Widget, mapped: bool) void {
    if (w.mapped == mapped) return;
    w.mapped = mapped;
    if (mapped) w.has_window = true;
    w.dirty.layout = true;
    w.toplevel().dirty.paint = true;
}

/// Clears the mapped flag of a widget that its manager let go. A `ttk`
/// container with content then unmaps that content: Tk does the same when
/// the container gets an UnmapNotify (ManagerEventHandler in ttkManager.c,
/// which calls Tk_UnmapWindow for each content window). The flag for layout
/// makes the manager of the container arrange its content again.
pub fn unmapForgotten(w: *Widget) void {
    setMapped(w, false);
    if (w.class.ttk and w.container_manager != null) w.dirty.layout = true;
}

/// Makes the requested size of a widget current now, as Tk does when a
/// widget is configured: `winfo reqwidth` right after a widget is made
/// gives its size.
pub fn measureNow(w: *Widget) void {
    measureNode(w);
}

fn measureNode(w: *Widget) void {
    if (!w.dirty.measure) return;
    // A widget that is packed `-in` a sibling marks that sibling again
    // when its size changes, so the loop measures the children again.
    var rounds: u8 = 0;
    while (rounds < 8) : (rounds += 1) {
        for (w.children.items) |c| measureNode(c);
        var again = false;
        for (w.children.items) |c| again = again or c.dirty.measure;
        if (!again) break;
    }
    w.dirty.measure = false;
    const old = w.req;
    const old_lw = widget.layoutWidth(w);
    var size: geom.Size = .{};
    if (w.class.measure) |f| size = f(w);
    // A layout of the script on the style of a `ttk` widget sets its size.
    // A `ttk::frame` and a `ttk::labelframe` keep the size of -width and
    // -height: wish 8.6 and 9.1 give such a frame 1 by 1 for a layout of a
    // 9 by 9 image.
    if (w.class.ttk and !std.mem.eql(u8, w.class.tk_class, "TFrame") and !std.mem.eql(u8, w.class.tk_class, "TLabelframe")) {
        if (@import("ttk/style.zig").layoutSize(w.app, w)) |s| size = s;
    }
    // A container with `display: flex` in its style manages its children
    // with no manager before its measure.
    flex.sync(w);
    const content = hasContent(w);
    if (content) w.keep_req = false;
    // As in Tk, the last content that went away does not change the
    // request. A new own size does: a configure requests it at once in Tk.
    const own_new = w.own_due or size.w != w.own.w or size.h != w.own.h;
    // `pack propagate` or `grid propagate` with 0 makes no request either:
    // the container keeps the size that its content gave it.
    const keeps = w.keep_req or (content and !propagates(w));
    if ((own_new or !keeps) and (size.w > 0 or size.h > 0 or !content or propagates(w))) setReq(w, size);
    if (own_new) w.keep_req = false;
    w.own = size;
    w.own_due = false;
    if (w.container_manager) |m| m.measure(w) else holdWidth(w, old.w, old_lw);
    if (w.shared_manager) |m| m.measure(w);
    if (w.style.flex.container != .normal) contain(w);
    if (w.class.req_floor) |f| {
        const fl = f(w);
        setReq(w, .{ .w = @max(w.req.w, fl.w), .h = @max(w.req.h, fl.h) });
    }
    if (w.req.w != old.w or w.req.h != old.h) {
        w.dirty.layout = true;
        if (w.parent) |p| {
            p.dirty.measure = true;
            p.dirty.layout = true;
        }
        // The container after `-in` can be a deeper widget than the
        // parent: the path from it up to the parent needs a measure.
        if (w.manager) |m| if (m.container_of) |f| if (f(w)) |c| if (c != w.parent) {
            c.dirty.layout = true;
            var x: ?*Widget = c;
            while (x) |y| : (x = y.parent) {
                if (y == w.parent) break;
                y.dirty.measure = true;
            }
        };
    }
}

/// The containment of a container of `@container` (CSS Containment Level
/// 2, section 3.1, and Level 3, section 3.1): the content does not give
/// it a width, and with `container-type: size` no height. The requested
/// size is then the size with no content: `-width` and `-height`, or the
/// border and the padding. So the answer of a query does not change the
/// size that it asks about.
fn contain(w: *Widget) void {
    // The items of `display: flex` are no content for `propagates`, so
    // this reads the setting of each manager. With `propagate 0` the
    // content gives no size already.
    var managed = false;
    for ([_]?*const Manager{ w.container_manager, w.shared_manager }) |mm| if (mm) |m| {
        if (!propagatesOf(w, m)) return;
        managed = true;
    };
    if (!managed) return;
    const i = insets(w);
    var req = w.req;
    req.w = ownPixels(w, "-width") orelse i.horizontal();
    if (w.style.flex.container == .size) req.h = ownPixels(w, "-height") orelse i.vertical();
    setReq(w, req);
}

/// The value of a size option above 0, or null.
fn ownPixels(w: *const Widget, name: []const u8) ?i32 {
    const v = (options.maybe(w, name) orelse return null).value;
    return if (v == .pixels and v.pixels > 0) v.pixels else null;
}

/// True when a manager of the container `w` (place, or pack or grid
/// after `-in`) has content of another parent (pack-15.1).
fn hasForeign(w: *const Widget) bool {
    if (place.hasForeign(w)) return true;
    inline for (.{ w.container_manager, w.shared_manager }) |mm| {
        if (mm) |m| if (m.has_foreign) |f| if (f(w)) return true;
    }
    return false;
}

fn arrangeNode(w: *Widget, changed: *bool, moved_above: bool) void {
    // A widget placed in a descendant of its parent follows each widget
    // between the two: a move or a change of the mapped flag of one of
    // them places it again (geometry.test 4.2 to 4.9).
    const moved = moved_above or w.dirty.layout;
    if (moved and !w.dirty.layout and hasForeign(w)) w.dirty.layout = true;
    if (w.dirty.layout) {
        w.dirty.layout = false;
        if (w.container_manager) |m| {
            const before = if (w.app.dbg.trace.mask != 0) debug.boxesBefore(w) else debug.Boxes{};
            m.arrange(w);
            if (w.app.dbg.trace.mask != 0) debug.arranged(w, m.name, before);
            w.app.arrange_count += 1;
            changed.* = true;
        }
        if (w.shared_manager) |m| {
            m.arrange(w);
            changed.* = true;
        }
        if (w.placed.items.len > 0) {
            place.arrange(w);
            changed.* = true;
        }
        if (w.class.is_toplevel) @import("titlebar_content.zig").arrange(w);
        if (w.class.arrange_extra) |f| {
            f(w);
            changed.* = true;
        }
    }
    for (w.children.items) |c| arrangeNode(c, changed, moved);
    // A child whose container after `-in` is a later sibling, or a widget
    // in one, gets its place after its own visit. The loop visits it again
    // for its content. Each round settles one level of such a chain, and a
    // chain has no loop (`wouldLoop`), so the count of children is a bound.
    // A chain of more than 64 levels goes on in the next pass.
    for (0..@min(w.children.items.len, 64)) |_| {
        var again = false;
        for (w.children.items) |c| if (c.dirty.layout) {
            again = true;
            arrangeNode(c, changed, false);
        };
        if (!again) break;
    }
}

/// Maps a toplevel that is not mapped yet, as MapFrame of generic/
/// tkFrame.c does at idle time for a new toplevel. The next layout
/// measures it again, and the next frame reports the Map event.
pub fn mapTop(top: *Widget) void {
    if (top.mapped) return;
    top.mapped = true;
    top.has_window = true;
    top.dirty.measure = true;
    top.dirty.layout = true;
    top.dirty.paint = true;
    @import("dispatch.zig").queueRehover(top.app);
}

/// Measures bottom-up and arranges top-down, for the widgets with the
/// measure or layout flag. Returns true when an arrange ran.
pub fn run(top: *Widget) bool {
    var changed = false;
    // An arrange can flag a measure: a flex container that wraps has a
    // height for its width (flex.zig). The next round measures with the
    // known width. A few rounds cover nested containers.
    var rounds: u8 = 0;
    while (rounds < 4) : (rounds += 1) {
        measureNode(top);
        arrangeNode(top, &changed, false);
        if (!top.dirty.measure) break;
    }
    // A window that moves under the pointer, or away from it, gets Enter
    // or Leave, as the X server gives them after a map or a move.
    if (changed and top.mapped) @import("dispatch.zig").queueRehover(top.app);
    return changed;
}

/// True when a manager of the container has content in it.
pub fn hasContent(w: *const Widget) bool {
    return contentOf(w, w.container_manager) or contentOf(w, w.shared_manager);
}

fn contentOf(w: *const Widget, m: ?*const Manager) bool {
    const x = m orelse return false;
    const f = x.has_content orelse return false;
    return f(w);
}

fn propagatesOf(w: *const Widget, m: *const Manager) bool {
    const f = m.propagates orelse return true;
    return f(w);
}

/// True when the content of the container sets its requested size.
pub fn propagates(w: *const Widget) bool {
    for ([_]?*const Manager{ w.container_manager, w.shared_manager }) |m| {
        if (contentOf(w, m) and propagatesOf(w, m.?)) return true;
    }
    return false;
}

/// The data of the manager `m` in the container `c`, from either slot.
pub fn dataOf(c: *const Widget, m: *const Manager) ?*anyopaque {
    if (c.container_manager == m) return c.container_data;
    if (c.shared_manager == m) return c.shared_data;
    return null;
}

/// Keeps `d` as the data of `m` in `c`, in the slot that `claim` gave it.
pub fn setData(c: *Widget, m: *const Manager, d: *anyopaque) void {
    if (c.shared_manager == m) {
        c.shared_data = d;
        return;
    }
    c.container_manager = m;
    c.container_data = d;
}

/// The manager `m` lets go of `c`. A second manager takes the first slot.
pub fn dropData(c: *Widget, m: *const Manager) void {
    if (c.shared_manager == m) {
        c.shared_manager = null;
        c.shared_data = null;
    } else if (c.container_manager == m) {
        c.container_manager = c.shared_manager;
        c.container_data = c.shared_data;
        c.shared_manager = null;
        c.shared_data = null;
    }
}

fn conflict(c: *Widget, m: *const Manager, old: *const Manager) ztcl.Error {
    const it = c.app.it;
    if (it.tcl9()) return it.failCode("TK GEOMETRY FIGHT", "cannot use geometry manager \"{s}\" inside \"{s}\": {s} is already managing its content windows", .{ m.name, c.path, old.name });
    return it.failCode("TK GEOMETRY FIGHT", "cannot use geometry manager {s} inside {s} which already has slaves managed by {s}", .{ m.name, c.path, old.name });
}

/// Grid or pack took the last content away from `c`: `c` keeps its
/// requested size (`Widget.keep_req`), and gets `<<NoManagedChild>>` at
/// the next idle time in Tcl 9 mode, as Unlink of generic/tkGrid.c and
/// generic/tkPack.c at core-9-1-0 do.
pub fn noManagedChild(c: *Widget) void {
    const app = c.app;
    if (!c.alive()) return;
    c.keep_req = true;
    if (!app.it.tcl9()) return;
    if (std.mem.indexOfAny(u8, c.path, "{}\\ \t\n") != null) return;
    const script = std.fmt.allocPrint(app.gpa, "if {{[winfo exists {{{s}}}]}} {{event generate {{{s}}} <<NoManagedChild>>}}", .{ c.path, c.path }) catch return;
    defer app.gpa.free(script);
    _ = app.loop.addIdle(script) catch {};
}

/// The error of a management loop: `w` cannot go inside `c`, because
/// `c` is in the content of `w`. Tk 9 quotes the names.
pub fn failLoop(it: *ztcl.Interp, w: *const Widget, c: *const Widget) ztcl.Error {
    if (it.tcl9()) return it.failCode("TK GEOMETRY LOOP", "can't put \"{s}\" inside \"{s}\": would cause management loop", .{ w.path, c.path });
    return it.failCode("TK GEOMETRY LOOP", "can't put {s} inside {s}, would cause management loop", .{ w.path, c.path });
}

/// Gives `m` a slot for its data in `c`: for its content, or for the
/// settings of a container with no content of `m`, such as the weight of a
/// column. As in Tk, pack and grid each keep their settings in one
/// container, and `checkShare` tests whether both can have content there.
/// They also keep settings in a container with the content of another
/// manager, such as a panedwindow. A notebook shares its container with the
/// content of pack or grid. Another manager with no content lets go of `c`
/// first, and one with content gives the message of `wish`.
pub fn claim(c: *Widget, m: *const Manager) ztcl.Error!void {
    if (c.container_manager == m or c.shared_manager == m) return;
    const old = c.container_manager orelse return;
    const with_pages = m.coexists or old.coexists or (if (c.shared_manager) |y| y.coexists else false);
    if (with_pages and (m.coexists or m.shares) and (old.coexists or old.shares)) {
        const second = c.shared_manager orelse {
            c.shared_manager = m;
            return;
        };
        // There are two slots: one of the two with no content lets go.
        for ([_]*const Manager{ second, old }) |x| {
            if (contentOf(c, x)) continue;
            x.release(c);
            c.shared_manager = m;
            return;
        }
        return conflict(c, m, if (old.coexists) second else old);
    }
    if (m.shares and c.shared_manager == null and (old.shares or contentOf(c, old))) {
        c.shared_manager = m;
        return;
    }
    while (c.container_manager) |x| {
        if (contentOf(c, x)) return conflict(c, m, x);
        if (c.shared_manager) |y| if (contentOf(c, y)) return conflict(c, m, y);
        x.release(c);
    }
}

/// Checks that `m` can have content in `c`, which it shares with another
/// manager, while `m` propagates when `on`: the other manager has no
/// content, or does not propagate (packgrid.test).
pub fn checkShare(c: *Widget, m: *const Manager, adding: bool, on: bool) ztcl.Error!void {
    const other = if (c.container_manager == m) c.shared_manager else if (c.shared_manager == m) c.container_manager else null;
    const o = other orelse return;
    if (o.coexists or m.coexists) return;
    if (!on or !(adding or contentOf(c, m))) return;
    if (contentOf(c, o) and propagatesOf(c, o)) return conflict(c, m, o);
}

/// Called when a widget is deleted: the manager forgets the widget, and
/// a container gives up its content.
pub fn destroyed(w: *Widget) void {
    if (w.manager) |m| m.forget(w);
    grid.dropCell(w);
    pack.dropData(w);
    flex.dropData(w);
    place.dropData(w);
    if (w.isToplevel()) @import("embed.zig").destroyed(w);
    if (w.container_manager == &@import("embed.zig").manager) @import("embed.zig").containerDestroyed(w);
    while (w.container_manager orelse w.shared_manager) |m| m.release(w);
    place.releaseContainer(w);
}
