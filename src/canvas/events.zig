//! The events of the items of a canvas (`canvas.zig`). The current item is
//! the top item under the pointer that is not hidden or disabled; a change
//! sends Leave to the old item and Enter to the new one, while no button is
//! down. The item bindings run before the bindings of the widget, with the
//! tags `all`, the tags of the item, and the id of the item.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const bind = @import("../bind.zig");
const Widget = widget.Widget;
const ItemT = @import("canvas.zig").ItemT;
const changed = @import("canvas.zig").changed;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const itemBox = @import("extent.zig").itemBox;
const itemDist = @import("search.zig").itemDist;
const origin = @import("view.zig").origin;

// ---- Events ----

fn itemTags(item: *const ItemT, current: bool, a: std.mem.Allocator) ![]const []const u8 {
    var out: std.ArrayListUnmanaged([]const u8) = .empty;
    try out.append(a, "all");
    for (item.tagNames()) |t| try out.append(a, try a.dupe(u8, t));
    if (current) try out.append(a, "current");
    try out.append(a, try std.fmt.allocPrint(a, "{d}", .{item.id}));
    return out.items;
}

fn runItem(w: *Widget, item: *ItemT, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const a = w.app.it.alloc();
    const t = itemTags(item, d.current == item, a) catch return;
    bind.runTags(w.app, &d.bindings, t, ev);
}

/// The item under a point of the window that gets events.
pub fn pick(w: *Widget, x: i32, y: i32) ?*ItemT {
    const d = dataOf(w);
    const o = origin(w);
    const cx = o[0] + @as(f64, @floatFromInt(x));
    const cy = o[1] + @as(f64, @floatFromInt(y));
    const halo_v = options.get(w, "-closeenough").value;
    const halo: f64 = if (halo_v == .double) @max(halo_v.double, 0) else 1;
    const gpa = w.app.gpa;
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
        const st = effState(w, item);
        if (st == .hidden or st == .disabled) continue;
        if (item.type == .window) continue;
        const b = itemBox(w, item) orelse continue;
        if (cx < @as(f64, @floatFromInt(b[0])) - halo or cx > @as(f64, @floatFromInt(b[2])) + halo or cy < @as(f64, @floatFromInt(b[1])) - halo or cy > @as(f64, @floatFromInt(b[3])) + halo) continue;
        if (itemDist(w, item, cx, cy) <= halo) return item;
    }
    return null;
}

/// Picks the current item again, and sends Leave and Enter for a change.
fn repick(w: *Widget, ev: *const bind.WidgetEvent) void {
    const d = dataOf(w);
    const new = if (d.pointer_in) pick(w, d.last_x, d.last_y) else null;
    if (new == d.current) return;
    if (d.current) |old| {
        var lv = ev.*;
        lv.type = .leave;
        runItem(w, old, &lv);
        if (!w.alive()) return;
        // The Leave binding can delete the item.
        if (d.current == old) d.current = null;
    }
    d.current = new;
    if (new) |n| {
        var en = ev.*;
        en.type = .enter;
        runItem(w, n, &en);
    }
    if (w.alive()) changed(w);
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
            if (!buttonsDown(ev.mods)) repick(w, ev);
            if (ev.type == .motion) if (d.current) |c| runItem(w, c, ev);
        },
        .leave => {
            d.pointer_in = false;
            if (!buttonsDown(ev.mods)) repick(w, ev);
        },
        .button_press => {
            d.last_x = ev.x;
            d.last_y = ev.y;
            if (d.current) |c| runItem(w, c, ev);
        },
        .button_release, .mouse_wheel => {
            if (d.current) |c| runItem(w, c, ev);
            if (!w.alive()) return;
            if (ev.type == .button_release) {
                d.last_x = ev.x;
                d.last_y = ev.y;
                var m = ev.*;
                m.mods = .{};
                repick(w, &m);
            }
        },
        .key_press, .key_release => if (d.focus_item) |f| runItem(w, f, ev),
        .virtual => if (d.current) |c| runItem(w, c, ev),
        else => {},
    }
}
