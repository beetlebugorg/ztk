//! Window items (`canvas.zig`): the canvas is the geometry manager of the
//! child of each window item. It places the child at the coordinates of the
//! item, with its anchor, width, and height, in the view of the canvas, and
//! does not propagate the size of the children to the canvas.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const layout = @import("../layout.zig");
const items = @import("items.zig");
const Widget = widget.Widget;
const ItemT = @import("canvas.zig").ItemT;
const dataOf = @import("canvas.zig").dataOf;
const effState = @import("search.zig").effState;
const inset = @import("view.zig").inset;
const pixSize = @import("extent.zig").pixSize;
const reparse = @import("create.zig").reparse;
const ownVals = @import("create.zig").ownVals;
const shownOrigin = @import("view.zig").shownOrigin;

// ---- Window items: the canvas as a geometry manager ----

pub const manager: layout.Manager = .{
    .name = "canvas",
    .measure = managerMeasure,
    .arrange = arrange,
    .forget = forget,
    .release = release,
    .has_content = hasContent,
    .propagates = noPropagate,
};

fn managerMeasure(_: *Widget) void {}

fn noPropagate(_: *const Widget) bool {
    return false;
}

fn hasContent(c: *const Widget) bool {
    return dataOf(c).windows > 0;
}

pub fn setWindow(w: *Widget, item: *ItemT, name: []const u8) ztcl.Error!void {
    if (item.ex().win) |old| unmanage(old);
    item.exm().win = null;
    if (name.len == 0) return;
    const child = w.app.find(name).?;
    try layout.claim(w, &manager);
    w.container_manager = &manager;
    // A window has one manager, so it leaves another canvas too.
    if (child.manager) |m| if (m != &manager or child.manager_data != @as(?*anyopaque, w)) m.forget(child);
    // A window in another item leaves it.
    var oi8 = dataOf(w).order.iterator();
    while (oi8.next()) |x| if (x.ex().win == child) {
        x.exm().win = null;
    };
    child.manager = &manager;
    child.manager_data = w;
    item.exm().win = child;
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
}

pub fn unmanage(c: *Widget) void {
    if (c.manager == &manager) {
        c.manager = null;
        c.manager_data = null;
        if (c.alive()) layout.setMapped(c, false);
    }
}

fn arrange(container: *Widget) void {
    const d = dataOf(container);
    const o = shownOrigin(container);
    var oi9 = d.order.iterator();
    while (oi9.next()) |item| {
        const c = item.ex().win orelse continue;
        if (!c.alive()) continue;
        const s = pixSize(container, item);
        const p = item.coords();
        if (p.len < 2) continue;
        // The window does not scale with the zoom; its point does.
        const z = d.zoom;
        const at = items.anchorPixel(item.style.attr.anchor, (p[0] - o[0]) * z, (p[1] - o[1]) * z, s[0], s[1]);
        var r: geom.Rect = .{ .x = num.pxRound(at[0]), .y = num.pxRound(at[1]), .w = num.pxRound(s[0]), .h = num.pxRound(s[1]) };
        // A window shows when a part of it is in the window of the canvas,
        // its border included, as DisplayWinItem of generic/tkCanvWind.c.
        // A window out of it goes away at its last place, but takes its
        // new size, so it gets a <Configure> as in Tk.
        const visible = effState(container, item) != .hidden and r.x + r.w > 0 and r.y + r.h > 0 and r.x < container.geom.w and r.y < container.geom.h;
        if (!visible) {
            layout.setMapped(c, false);
            _ = layout.setGeom(c, .{ .x = c.geom.x, .y = c.geom.y, .w = r.w, .h = r.h }, false);
            @import("extent.zig").markStale(container, item);
            continue;
        }
        // A window that is a child of an ancestor of the canvas gets the
        // offset of the canvas in that ancestor.
        var up: ?*Widget = container;
        while (up) |x| : (up = x.parent) {
            if (x == c.parent) break;
            r.x +|= x.geom.x;
            r.y +|= x.geom.y;
        }
        _ = layout.setGeom(c, r, container.mapped);
        @import("extent.zig").markStale(container, item);
    }
}

fn forget(c: *Widget) void {
    const w: *Widget = @ptrCast(@alignCast(c.manager_data orelse return));
    if (w.data == null) return;
    var oi10 = dataOf(w).order.iterator();
    while (oi10.next()) |item| if (item.ex().win == c) {
        item.exm().win = null;
        const k = item.optIndex(.window).?;
        // With no memory for a copy of the style, the name stays: the
        // window is gone, and the item draws nothing.
        const vals = ownVals(w, item) catch continue;
        if (vals[k]) |s| w.app.gpa.free(s);
        vals[k] = null;
        reparse(w, item);
    };
    c.manager = null;
    c.manager_data = null;
}

fn release(container: *Widget) void {
    const d = dataOf(container);
    var oi11 = d.order.iterator();
    while (oi11.next()) |item| if (item.ex().win) |c| {
        unmanage(c);
        item.exm().win = null;
    };
    container.container_manager = null;
}
