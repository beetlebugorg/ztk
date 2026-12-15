//! Menu: a menu bar, a menu of a menu bar, or a popup menu. `addCommand`,
//! `addCheckbutton`, `addRadiobutton`, `addSeparator`, and `addCascade`
//! add its entries; `attach` makes it the menu bar of a window. On macOS
//! the menu bar of the main window is the menu bar of the screen.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Var = @import("../Var.zig").Var;
const Base = @import("../Handle.zig").Base;
const Error = t.Error;

pub const Menu = struct {
    widget: Widget,

    pub const Options = spec.Options("menu", struct {
        /// True: the menu has a dashed line at the top that tears it off
        /// into a window, as in classic Tk. The default is true.
        tearoff: ?bool = null,
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "menu", Options);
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

    /// Adds an entry that runs `command` when the user picks it.
    pub fn addCommand(m: Menu, label: []const u8, command: t.Callback(t.Press)) Error!void {
        try m.widget.command(&.{ m.widget.path, "add", "command" }, struct {
            label: []const u8,
            command: t.Callback(t.Press),
        }{ .label = label, .command = command });
    }

    /// Adds an entry with a check mark: on while `variable` is true.
    pub fn addCheckbutton(m: Menu, label: []const u8, variable: Var(bool)) Error!void {
        try m.widget.command(&.{ m.widget.path, "add", "checkbutton" }, struct {
            label: []const u8,
            variable: Var(bool),
        }{ .label = label, .variable = variable });
    }

    /// Adds one choice of a group: a pick puts `value` in `variable`.
    pub fn addRadiobutton(m: Menu, label: []const u8, value: []const u8, variable: Var([]const u8)) Error!void {
        try m.widget.command(&.{ m.widget.path, "add", "radiobutton" }, struct {
            label: []const u8,
            value: []const u8,
            variable: Var([]const u8),
        }{ .label = label, .value = value, .variable = variable });
    }

    /// Adds a line between entries.
    pub fn addSeparator(m: Menu) Error!void {
        _ = try m.widget.op(&.{ .{ .str = "add" }, .{ .str = "separator" } });
    }

    /// Adds an entry that opens `sub`, a menu whose parent is this menu.
    pub fn addCascade(m: Menu, label: []const u8, sub: Menu) Error!void {
        try m.widget.command(&.{ m.widget.path, "add", "cascade" }, struct {
            label: []const u8,
            menu: []const u8,
        }{ .label = label, .menu = sub.widget.path });
    }

    /// Picks the entry `at`, from 0, as the user would.
    pub fn invoke(m: Menu, at: usize) Error!void {
        _ = try m.widget.op(&.{ .{ .str = "invoke" }, .{ .int = @intCast(at) } });
    }

    /// The count of entries, with the tear-off line when there is one.
    pub fn count(m: Menu) Error!usize {
        const s = try m.widget.op(&.{ .{ .str = "index" }, .{ .str = "end" } });
        // Tk 8.6 gives "none" for an empty menu, Tk 9 the empty string.
        if (s.len == 0 or std.mem.eql(u8, s, "none")) return 0;
        return (std.fmt.parseInt(usize, s, 10) catch return error.Refused) + 1;
    }

    /// Makes the menu the menu bar of `window`, such as `ui.root()`.
    pub fn attach(m: Menu, window: anytype) Error!void {
        const w = Widget.of(window);
        try w.configure(struct { menu: []const u8 }{ .menu = m.widget.path });
    }
};
