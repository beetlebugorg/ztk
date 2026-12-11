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
//! Copyright (c) 2026 Jeremy Collins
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

/// The name of a widget for a screen reader: the name of `tk accessible`,
/// else the text (-text), else the label of a scale (-label).
fn nameOf(w: *Widget) []const u8 {
    if (w.a11y) |t| if (t.get(.name).len > 0) return t.get(.name);
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-text")) return if (w.class.variable_text) |f| (f(w) orelse slot.text) else slot.text;
    }
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-label")) return slot.text;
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
            .role = if (getText(w, .role).len > 0) getText(w, .role) else w.class.role,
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
/// The texts of a widget for a screen reader. Each is owned by the App
/// allocator; an empty text is not set.
pub const Texts = struct {
    text: std.EnumArray(Key, []const u8) = .initFill(""),

    /// The keys: the attributes of `tk accessible` of Tk 9.1.
    pub const Key = enum { name, description, role, value, state, action, help };

    pub fn get(t: *const Texts, k: Key) []const u8 {
        return t.text.get(k);
    }

    pub fn destroy(t: *Texts, gpa: std.mem.Allocator) void {
        for (t.text.values) |v| if (v.len > 0) gpa.free(v);
        gpa.destroy(t);
    }
};

/// The text of `k`, or "".
pub fn getText(w: *const Widget, k: Texts.Key) []const u8 {
    return if (w.a11y) |t| t.get(k) else "";
}

/// Sets one text. An empty text clears it.
pub fn setOne(w: *Widget, k: Texts.Key, v: []const u8) !void {
    const gpa = w.app.gpa;
    if (w.a11y == null) {
        if (v.len == 0) return;
        const t = try gpa.create(Texts);
        t.* = .{};
        w.a11y = t;
    }
    const t = w.a11y.?;
    const copy = if (v.len > 0) try gpa.dupe(u8, v) else "";
    const old = t.text.get(k);
    if (old.len > 0) gpa.free(old);
    t.text.set(k, copy);
}

pub fn setText(w: *Widget, name: ?[]const u8, description: ?[]const u8) !void {
    if (name) |n| try setOne(w, .name, n);
    if (description) |d| try setOne(w, .description, d);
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
        const words = [_]ztcl.Value{ .{ .str = "-name" }, .{ .str = getText(w, .name) }, .{ .str = "-description" }, .{ .str = getText(w, .description) } };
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

/// `tk accessible SUBCOMMAND ?arg ...?`: the command of Tk 9.1, beside
/// `ztk::accessible`, so a script for Tk 9.1 runs unchanged.
///
/// - `set_acc_KEY PATH VALUE` and `get_acc_KEY PATH`, with KEY one of
///   role, name, description, value, state, action, or help. The name
///   and the role go to the screen reader; the others are kept for get.
/// - `add_acc_object PATH`, `emit_selection_change PATH`, and
///   `emit_focus_change PATH`: the tree of ztk follows the widgets on each
///   frame, so these check the path and do nothing more.
/// - `check_screenreader`: 1 when the backend gives the tree to a screen
///   reader, else 0.
pub fn tkAccessible(it: *ztcl.Interp, argv: []const ztcl.Value) ztcl.Error!ztcl.Value {
    const app = App.of(it);
    if (argv.len < 3) return it.wrongArgs("tk accessible subcommand ?arg ...?");
    const sub = try it.str(argv[2]);
    if (std.mem.eql(u8, sub, "check_screenreader")) {
        if (argv.len != 3) return it.wrongArgs("tk accessible check_screenreader");
        return .{ .int = @intFromBool(app.platform.vtable.setAccessTree != null) };
    }
    if (argv.len < 4) return it.wrongArgs("tk accessible subcommand window ?arg?");
    const path = try it.str(argv[3]);
    const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    for ([_][]const u8{ "add_acc_object", "emit_selection_change", "emit_focus_change" }) |n| {
        if (std.mem.eql(u8, sub, n)) {
            if (argv.len != 4) return it.fail("wrong # args: should be \"tk accessible {s} window\"", .{n});
            return ztcl.Value.empty;
        }
    }
    const set = std.mem.startsWith(u8, sub, "set_acc_");
    if (set or std.mem.startsWith(u8, sub, "get_acc_")) {
        if (std.meta.stringToEnum(Texts.Key, sub[8..])) |k| {
            if (set) {
                if (argv.len != 5) return it.fail("wrong # args: should be \"tk accessible {s} window value\"", .{sub});
                setOne(w, k, try it.str(argv[4])) catch return error.OutOfMemory;
                return ztcl.Value.empty;
            }
            if (argv.len != 4) return it.fail("wrong # args: should be \"tk accessible {s} window\"", .{sub});
            return .{ .str = try it.alloc().dupe(u8, getText(w, k)) };
        }
    }
    return it.fail("unknown or ambiguous subcommand \"{s}\": must be add_acc_object, check_screenreader, emit_focus_change, emit_selection_change, get_acc_action, get_acc_description, get_acc_help, get_acc_name, get_acc_role, get_acc_state, get_acc_value, set_acc_action, set_acc_description, set_acc_help, set_acc_name, set_acc_role, set_acc_state, or set_acc_value", .{sub});
}
