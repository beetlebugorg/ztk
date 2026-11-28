//! The accessible nodes of a window (section 4.9 of the plan, ztk#320).
//!
//! ztk draws its own widgets, so a screen reader sees none of them until
//! a backend gives the system a tree. `collect` makes that tree for one
//! window as a list: the window first, and then each mapped widget whose
//! class has a role, in the order of the widget tree. A node has its
//! parent as an index of the list, so a backend walks the tree with no
//! pointer of the core. A widget with no role, such as a plain frame,
//! gives no node, and its children hang on the nearest node above. A
//! toplevel inside the window has its own window and its own list.
//!
//! The name of a node is the text of the option `-text`, or the text of
//! the text variable. The id is a hash of the path of the widget, so it
//! stays the same while the widget lives. The rectangle is in logical
//! pixels of the window. The strings of a node point into the widgets:
//! they are valid until the next change of the widget tree.
//!
//! The web build has the same data as JSON (`web.zig`). The Win32
//! backend gives the list to UI Automation (`platform/winuia.zig`).
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("platform/platform.zig");
const Widget = @import("widget.zig").Widget;

pub const Node = plat.AccessNode;

/// The id of a widget: a hash of its path.
pub fn idOf(path: []const u8) u64 {
    return std.hash.Wyhash.hash(0, path);
}

fn nameOf(w: *Widget) []const u8 {
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-text")) return if (w.class.variable_text) |f| (f(w) orelse slot.text) else slot.text;
    }
    return "";
}

/// Adds the nodes of the window of `root` to `out`: `root` is "." or a
/// toplevel.
pub fn collect(gpa: std.mem.Allocator, root: *Widget, out: *std.ArrayListUnmanaged(Node)) !void {
    try out.append(gpa, .{
        .id = idOf(root.path),
        .role = "window",
        .name = "",
        .rect = .{ .x = 0, .y = 0, .w = root.geom.w, .h = root.geom.h },
        .parent = null,
        .focused = root.state.focus,
    });
    for (root.children.items) |c| try walk(gpa, c, 0, 0, 0, out);
}

fn walk(gpa: std.mem.Allocator, w: *Widget, ox: i32, oy: i32, parent: u32, out: *std.ArrayListUnmanaged(Node)) !void {
    if (!w.mapped or w.class.is_toplevel) return;
    const x = ox + w.geom.x;
    const y = oy + w.geom.y;
    var me = parent;
    if (w.class.role.len > 0) {
        me = @intCast(out.items.len);
        try out.append(gpa, .{
            .id = idOf(w.path),
            .role = w.class.role,
            .name = nameOf(w),
            .rect = .{ .x = x, .y = y, .w = w.geom.w, .h = w.geom.h },
            .parent = parent,
            .disabled = w.state.disabled,
            .selected = w.state.selected,
            .focused = w.state.focus,
        });
    }
    for (w.children.items) |c| try walk(gpa, c, x, y, me, out);
}

/// The mapped widget with the id `id` in the window of `root`, or null.
pub fn find(root: *Widget, id: u64) ?*Widget {
    if (idOf(root.path) == id) return root;
    for (root.children.items) |c| {
        if (!c.mapped or c.class.is_toplevel) continue;
        if (find(c, id)) |w| return w;
    }
    return null;
}
