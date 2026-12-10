//! Listbox: a list of lines of text that the user selects from. `insert`,
//! `delete`, `item`, and `size` change and read the lines; `selection`
//! gives the selected lines.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const Error = t.Error;
const TclValue = @import("ztcl").Value;

pub const Listbox = struct {
    widget: Widget,

    pub const Options = spec.Options("listbox", struct {
        /// The height in lines.
        height: ?i32 = null,
        /// The width in characters.
        width: ?i32 = null,
        selectmode: ?t.SelectMode = null,
        state: ?t.EditState = null,
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "listbox", Options);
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

    /// The place of a line: its number from 0, or the end of the list.
    pub const Index = union(enum) {
        at: usize,
        end,

        fn word(i: Index) TclValue {
            return switch (i) {
                .at => |n| .{ .int = @intCast(n) },
                .end => .{ .str = "end" },
            };
        }
    };

    /// Inserts `lines` before `at`.
    pub fn insert(l: Listbox, at: Index, lines: []const []const u8) Error!void {
        const words = try l.widget.ui.arena.allocator().alloc(TclValue, lines.len + 2);
        words[0] = .{ .str = "insert" };
        words[1] = at.word();
        for (lines, words[2..]) |line, *w| w.* = .{ .str = line };
        _ = try l.widget.op(words);
    }

    /// Deletes the lines from `first` to `last`, both included.
    pub fn delete(l: Listbox, first: Index, last: Index) Error!void {
        _ = try l.widget.op(&.{ .{ .str = "delete" }, first.word(), last.word() });
    }

    /// The count of lines.
    pub fn size(l: Listbox) Error!usize {
        return std.fmt.parseInt(usize, try l.widget.op(&.{.{ .str = "size" }}), 10) catch error.Refused;
    }

    /// The text of one line. Valid until the next call on the `Ui`.
    pub fn item(l: Listbox, at: Index) Error![]const u8 {
        return l.widget.op(&.{ .{ .str = "get" }, at.word() });
    }

    /// The numbers of the selected lines, in order, in the arena of the
    /// `Ui`.
    pub fn selection(l: Listbox) Error![]usize {
        const s = try l.widget.op(&.{.{ .str = "curselection" }});
        var list: std.ArrayList(usize) = .empty;
        var it = std.mem.tokenizeScalar(u8, s, ' ');
        while (it.next()) |n| try list.append(l.widget.ui.arena.allocator(), std.fmt.parseInt(usize, n, 10) catch return error.Refused);
        return list.items;
    }

    /// Selects the lines from `first` to `last` too.
    pub fn select(l: Listbox, first: Index, last: Index) Error!void {
        _ = try l.widget.op(&.{ .{ .str = "selection" }, .{ .str = "set" }, first.word(), last.word() });
    }

    /// Clears the selection.
    pub fn clearSelection(l: Listbox) Error!void {
        _ = try l.widget.op(&.{ .{ .str = "selection" }, .{ .str = "clear" }, .{ .int = 0 }, .{ .str = "end" } });
    }

    /// Scrolls the list so that line `at` shows.
    pub fn see(l: Listbox, at: Index) Error!void {
        _ = try l.widget.op(&.{ .{ .str = "see" }, at.word() });
    }
};
