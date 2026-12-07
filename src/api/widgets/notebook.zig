//! Notebook: pages with a tab each; a click on a tab shows its page. A
//! page is a widget made with the notebook as its parent, such as a
//! `Frame`, and `add` gives it its tab. This is `ttk::notebook`: Tk has
//! no classic notebook.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const Error = t.Error;

pub const Notebook = struct {
    widget: Widget,

    pub const Options = struct {
        /// The width of the page area in pixels.
        width: ?i32 = null,
        /// The height of the page area in pixels.
        height: ?i32 = null,
        a11y: t.A11y = .{},
    };

    const B = Base(@This(), "ttk::notebook", Options);
    pub const class = B.class;
    pub const Field = B.Field;
    pub const Value = B.Value;
    pub const create = B.create;
    pub const set = B.set;
    pub const get = B.get;
    pub const pack = B.pack;
    pub const grid = B.grid;
    pub const accessible = B.accessible;
    pub const exists = B.exists;
    pub const destroy = B.destroy;

    /// The options of a tab.
    pub const Tab = struct {
        text: ?[]const u8 = null,
        /// `disabled`: the tab shows but takes no click.
        state: ?t.EditState = null,
    };

    /// Adds `page`, a widget or a handle whose parent is the notebook, as
    /// the last page, with the tab `tab`.
    pub fn add(n: Notebook, page: anytype, tab: Tab) Error!void {
        try n.widget.command(&.{ n.widget.path, "add", Widget.of(page).path }, tab);
    }

    /// Shows `page`, as a click on its tab does.
    pub fn select(n: Notebook, page: anytype) Error!void {
        _ = try n.widget.op(&.{ .{ .str = "select" }, .{ .str = Widget.of(page).path } });
    }

    /// The number of the page that shows, from 0, or null with no page.
    pub fn selected(n: Notebook) Error!?usize {
        if ((try n.count()) == 0) return null;
        return std.fmt.parseInt(usize, try n.widget.op(&.{ .{ .str = "index" }, .{ .str = "current" } }), 10) catch error.Refused;
    }

    /// The count of pages.
    pub fn count(n: Notebook) Error!usize {
        return std.fmt.parseInt(usize, try n.widget.op(&.{ .{ .str = "index" }, .{ .str = "end" } }), 10) catch error.Refused;
    }

    /// Changes the tab of `page`: the fields of `tab` that are not null.
    pub fn setTab(n: Notebook, page: anytype, tab: Tab) Error!void {
        try n.widget.command(&.{ n.widget.path, "tab", Widget.of(page).path }, tab);
    }

    /// Takes `page` out of the notebook. The widget stays, hidden.
    pub fn forget(n: Notebook, page: anytype) Error!void {
        _ = try n.widget.op(&.{ .{ .str = "forget" }, .{ .str = Widget.of(page).path } });
    }
};
