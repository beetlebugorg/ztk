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
const ztcl = @import("ztcl");
const App = @import("app.zig").App;

pub const Node = plat.AccessNode;

/// The id of a widget: a hash of its path.
pub fn idOf(path: []const u8) u64 {
    return std.hash.Wyhash.hash(0, path);
}

fn nameOf(w: *Widget) []const u8 {
    if (w.a11y_name.len > 0) return w.a11y_name;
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
    if (!w.mapped or w.isToplevel()) return;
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
        if (!c.mapped or c.isToplevel()) continue;
        if (find(c, id)) |w| return w;
    }
    return null;
}

/// Sets the name and the description of `w` for a screen reader. An
/// empty name gives the text of the widget again.
pub fn setText(w: *Widget, name: ?[]const u8, description: ?[]const u8) !void {
    const gpa = w.app.gpa;
    if (name) |n| {
        const copy = if (n.len > 0) try gpa.dupe(u8, n) else "";
        if (w.a11y_name.len > 0) gpa.free(w.a11y_name);
        w.a11y_name = copy;
    }
    if (description) |d| {
        const copy = if (d.len > 0) try gpa.dupe(u8, d) else "";
        if (w.a11y_description.len > 0) gpa.free(w.a11y_description);
        w.a11y_description = copy;
    }
}

/// `ztk::accessible PATH ?-name TEXT? ?-description TEXT?`: sets what a
/// screen reader says about the widget. With no option, gives a dict of
/// both.
pub fn cmdAccessible(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    if (argv.len < 2 or argv.len % 2 != 0) return it.fail("wrong # args: should be \"ztk::accessible pathName ?-name text? ?-description text?\"", .{});
    const path = try it.str(argv[1]);
    const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    if (argv.len == 2) {
        const words = [_]ztcl.Value{ .{ .str = "-name" }, .{ .str = w.a11y_name }, .{ .str = "-description" }, .{ .str = w.a11y_description } };
        return ztcl.value.wrapList(it.alloc(), try it.alloc().dupe(ztcl.Value, &words));
    }
    var name: ?[]const u8 = null;
    var desc: ?[]const u8 = null;
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const k = try it.str(argv[i]);
        const v = try it.str(argv[i + 1]);
        if (std.mem.eql(u8, k, "-name")) name = v else if (std.mem.eql(u8, k, "-description")) desc = v else return it.fail("bad option \"{s}\": must be -name or -description", .{k});
    }
    try setText(w, name, desc);
    return ztcl.Value.empty;
}
