//! The events of the items of a canvas (`canvas.zig`). The current item is
//! the top item under the pointer that is not hidden or disabled; a change
//! sends Leave to the old item and Enter to the new one, while no button is
//! down. With a button down the current item stays, and gets Leave and Enter
//! as the pointer leaves it and comes back. The item bindings run before the bindings of the widget, with the
//! tags `all`, the tags of the item, the id of the item, and each tag
//! expression with a binding that the item matches. `bind` compiles an
//! expression once; an event only runs its program.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const bind = @import("../bind.zig");
const items = @import("items.zig");
const tags_mod = @import("tags.zig");
const Widget = widget.Widget;
const Data = @import("canvas.zig").Data;
const ItemT = @import("canvas.zig").ItemT;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const itemBox = @import("extent.zig").itemBox;
const itemDist = @import("search.zig").itemDist;
const origin = @import("view.zig").origin;

// ---- Events ----

/// A tag expression of `CANVAS bind`, compiled at the bind.
pub const BindExpr = struct {
    /// Owns `text` and `prog`.
    arena: std.heap.ArenaAllocator,
    /// The expression as the script wrote it: its key in the bindings.
    text: []const u8,
    prog: []const tags_mod.Op,

    const Ctx = struct { item: *const ItemT, current: bool };

    /// True when `item` matches. As in Tk, `all` has no meaning of its
    /// own here: only the tags of the item and `current` count.
    pub fn matches(e: *const BindExpr, item: *const ItemT, current: bool) bool {
        return tags_mod.eval(e.prog, Ctx{ .item = item, .current = current }, struct {
            fn has(c: Ctx, tag: []const u8) bool {
                return c.item.hasTag(tag) or (c.current and std.mem.eql(u8, tag, "current"));
            }
        }.has);
    }
};

/// Keeps the program of the expression `text` while it has a binding.
pub fn keepExpr(w: *Widget, text: []const u8, bound: bool) !void {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    for (d.bind_exprs.items, 0..) |*e, i| if (std.mem.eql(u8, e.text, text)) {
        if (!bound) {
            var gone = d.bind_exprs.orderedRemove(i);
            gone.arena.deinit();
        }
        return;
    };
    if (!bound) return;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    errdefer arena.deinit();
    const copy = try arena.allocator().dupe(u8, text);
    const q = tags_mod.parse(arena.allocator(), copy) catch return error.OutOfMemory;
    try d.bind_exprs.append(gpa, .{ .arena = arena, .text = copy, .prog = q.expr });
}

fn itemTags(d: *const Data, item: *const ItemT, a: std.mem.Allocator) ![]const []const u8 {
    const current = d.current == item;
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    try out.append(a, "all");
    for (item.tagNames()) |t| try out.append(a, try a.dupe(u8, t));
    if (current) try out.append(a, "current");
    try out.append(a, try std.fmt.allocPrint(a, "{d}", .{item.id}));
    for (d.bind_exprs.items) |*e| if (e.matches(item, current)) try out.append(a, try a.dupe(u8, e.text));
    return out.items;
}

fn runItem(w: *Widget, item: *ItemT, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const a = w.app.it.alloc();
    const t = itemTags(d, item, a) catch return;
    bind.runTags(w.app, &d.bindings, t, ev);
}

/// What `hits` takes: hidden items and disabled items, which are left
/// out by default.
pub const HitFlags = struct { hidden: bool = false, disabled: bool = false };

/// The items whose true shape is within `halo` of the canvas point
/// (cx, cy), from the top down. With `out` null, it stops at the first
/// hit and gives it; else it appends each hit to `out`.
pub fn hits(w: *Widget, cx: f64, cy: f64, halo: f64, flags: HitFlags, gpa: std.mem.Allocator, out: ?*std.ArrayListUnmanaged(*ItemT)) !?*ItemT {
    const d = dataOf(w);
    const layers = @import("layers.zig");
    // The items of a screen layer paint over the others, so they come
    // first, at the window point (ztk#1266).
    if (layers.anyScreen(w)) {
        const wp = @import("view.zig").toWindow(w, cx, cy);
        const wh = halo * d.zoom;
        var top_s = d.order.reverse();
        while (top_s.next()) |item| {
            if (!layers.onScreen(w, item)) continue;
            if (hitOne(w, item, wp[0], wp[1], wh, flags)) {
                if (out) |o| try o.append(gpa, item) else return item;
            }
        }
    }
    const cands = @import("search.zig").near(w, gpa, .{ cx - halo, cy - halo, cx + halo, cy + halo }, .point);
    defer if (cands) |cs| gpa.free(cs);
    var top = d.order.reverse();
    var ci: usize = if (cands) |cs| cs.len else 0;
    while (true) {
        const item = if (cands) |cs| blk: {
            if (ci == 0) break;
            ci -= 1;
            break :blk cs[ci];
        } else top.next() orelse break;
        if (layers.onScreen(w, item)) continue;
        if (!hitOne(w, item, cx, cy, halo, flags)) continue;
        if (out) |o| try o.append(gpa, item) else return item;
    }
    return null;
}

/// True when the true shape of `item` is within `halo` of (x, y), in the
/// space of the item, and `flags` let it be picked.
fn hitOne(w: *Widget, item: *ItemT, x: f64, y: f64, halo: f64, flags: HitFlags) bool {
    const st = effState(w, item);
    if (st == .hidden and !flags.hidden) return false;
    if (st == .disabled and !flags.disabled) return false;
    // A locked layer: no pick and no events, but it draws.
    if (!flags.disabled and @import("layers.zig").locked(w, item)) return false;
    if (item.type == .window) return false;
    const b = @import("search.zig").hitBox(w, item) orelse return false;
    // The box rounds to pixels, so the shape can reach past it by less than one.
    if (items.boxDist(b, x, y) > halo + 1) return false;
    return itemDist(w, item, x, y) <= halo;
}

/// The halo of `-closeenough` in canvas units: it is in window pixels,
/// as the pointer is.
pub fn closeEnough(w: *Widget) f64 {
    const halo_v = options.get(w, "-closeenough").value;
    return (if (halo_v == .double) @max(halo_v.double, 0) else 1) / dataOf(w).zoom;
}

/// The item under a point of the window that gets events.
pub fn pick(w: *Widget, x: i32, y: i32) ?*ItemT {
    const d = dataOf(w);
    const c = @import("view.zig").toCanvas(w, @floatFromInt(x), @floatFromInt(y));
    if (hits(w, c[0], c[1], closeEnough(w), .{}, w.app.gpa, null) catch null) |item| return item;
    // A finger: the nearest item with a binding of its own for a press,
    // within the reach of a tap (gesture.snap_reach).
    if (w.app.dispatch.gesture.mode != .none) return pickNear(w, c[0], c[1], @as(f64, @floatFromInt(@import("../gesture.zig").snap_reach)) / d.zoom);
    return null;
}

/// The nearest item within `reach` of (cx, cy), in canvas coordinates,
/// that has a binding of its own (its tags or its id, not `all`) for a
/// press of button 1.
fn pickNear(w: *Widget, cx: f64, cy: f64, reach: f64) ?*ItemT {
    const d = dataOf(w);
    const gpa = w.app.gpa;
    const cands = @import("search.zig").near(w, gpa, .{ cx - reach, cy - reach, cx + reach, cy + reach }, .point);
    defer if (cands) |cs| gpa.free(cs);
    var all = d.order.reverse();
    var ci: usize = if (cands) |cs| cs.len else 0;
    var best: ?*ItemT = null;
    var best_d = reach;
    while (true) {
        const item = if (cands) |cs| blk: {
            if (ci == 0) break;
            ci -= 1;
            break :blk cs[ci];
        } else all.next() orelse break;
        const st = effState(w, item);
        if (st == .hidden or st == .disabled) continue;
        if (@import("layers.zig").locked(w, item) or @import("layers.zig").onScreen(w, item)) continue;
        if (item.type == .window) continue;
        const b = itemBox(w, item) orelse continue;
        if (cx < @as(f64, @floatFromInt(b[0])) - reach or cx > @as(f64, @floatFromInt(b[2])) + reach or cy < @as(f64, @floatFromInt(b[1])) - reach or cy > @as(f64, @floatFromInt(b[3])) + reach) continue;
        if (!bindsPress(w, item)) continue;
        const dist = itemDist(w, item, cx, cy);
        if (dist <= best_d) {
            best_d = dist;
            best = item;
        }
    }
    return best;
}

fn bindsPress(w: *Widget, item: *ItemT) bool {
    const d = dataOf(w);
    const ev: bind.WidgetEvent = .{ .type = .button_press, .widget = w, .button = 1 };
    for (item.tagNames()) |t| {
        if (d.bindings.match(t, &ev) != null) return true;
    }
    for (d.bind_exprs.items) |*e| if (e.matches(item, d.current == item)) {
        if (d.bindings.match(e.text, &ev) != null) return true;
    };
    var buf: [24]u8 = undefined;
    const id = std.fmt.bufPrint(&buf, "{d}", .{item.id}) catch return false;
    return d.bindings.match(id, &ev) != null;
}

/// The box of an item with `-activewidth` changes when the item becomes the
/// current item, and when it stops being it.
fn activeBox(w: *Widget, item: *ItemT) void {
    if (item.style.attr.active_width > 0) @import("extent.zig").markStale(w, item);
}

/// Picks the current item again, and sends Leave and Enter for a change.
fn repick(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const new = if (d.pointer_in) pick(w, d.last_x, d.last_y) else null;
    if (new == d.current) return;
    // The Leave binding can delete the item that the pointer enters: its id
    // then finds no item, and no item is current until the next event, as in
    // Tk.
    const id: u32 = if (new) |n| n.id else 0;
    if (d.current) |old| {
        var lv = ev.*;
        lv.type = .leave;
        runItem(w, old, &lv);
        if (!w.alive()) return;
        // The Leave binding can delete the item.
        if (d.current == old) {
            d.current = null;
            activeBox(w, old);
        }
    }
    d.current = if (new != null) d.store.get(id) else null;
    @import("along.zig").picked(w);
    if (d.current) |n| {
        activeBox(w, n);
        var en = ev.*;
        en.type = .enter;
        runItem(w, n, &en);
    }
    if (w.alive()) changed(w);
}

/// Follows the pointer. With no button down it picks the current item
/// again. With a button down the item stays current: it gets Leave when
/// the pointer goes off it, and Enter when the pointer comes back.
fn track(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    if (buttonsDown(ev.mods)) {
        const cur = d.current orelse return;
        const on = d.pointer_in and pick(w, d.last_x, d.last_y) == cur;
        if (on != d.left) return;
        d.left = !on;
        var cross = ev.*;
        cross.type = if (on) .enter else .leave;
        runItem(w, cur, &cross);
        return;
    }
    const back = d.left;
    d.left = false;
    const old = d.current;
    repick(w, ev);
    if (!back or !w.alive()) return;
    // The button went up over the item that had its Leave.
    const cur = d.current orelse return;
    if (cur != old) return;
    var en = ev.*;
    en.type = .enter;
    runItem(w, cur, &en);
}

/// `ev` with the button of the event itself up: the other buttons tell
/// if a drag goes on.
fn others(ev: *const bind.WidgetEvent) bind.WidgetEvent {
    var m = ev.*;
    switch (ev.button) {
        1 => m.mods.button1 = false,
        2 => m.mods.button2 = false,
        3 => m.mods.button3 = false,
        4 => m.mods.button4 = false,
        5 => m.mods.button5 = false,
        else => {},
    }
    return m;
}

fn buttonsDown(m: anytype) bool {
    return m.button1 or m.button2 or m.button3 or m.button4 or m.button5;
}

/// The event hook of the class: it runs the item bindings before the bindings of the widget.
pub fn itemEvent(w: *Widget, ev: *const bind.WidgetEvent) void {
    if (!w.alive()) return;
    const d = dataOf(w);
    switch (ev.type) {
        .enter, .motion => {
            d.pointer_in = true;
            d.last_x = ev.x;
            d.last_y = ev.y;
            track(w, ev);
            if (!w.alive()) return;
            if (ev.type == .motion) if (d.current) |c| runItem(w, c, ev);
        },
        .leave => {
            d.pointer_in = false;
            track(w, ev);
        },
        .button_press => {
            // A press finds the item under it first: a press with no motion
            // before it (such as `event generate`) goes to that item.
            d.pointer_in = true;
            d.last_x = ev.x;
            d.last_y = ev.y;
            const m = others(ev);
            track(w, &m);
            if (!w.alive()) return;
            if (d.current) |c| runItem(w, c, ev);
        },
        .button_release, .mouse_wheel => {
            if (d.current) |c| runItem(w, c, ev);
            if (!w.alive()) return;
            if (ev.type == .button_release) {
                d.last_x = ev.x;
                d.last_y = ev.y;
                const m = others(ev);
                track(w, &m);
            }
        },
        .key_press, .key_release => if (d.focus_item) |f| runItem(w, f, ev),
        .virtual => if (d.current) |c| runItem(w, c, ev),
        else => {},
    }
}
