//! Text: lines of text that the user edits, with tags and marks. A place
//! in the text is an index of Tk: "1.0" is the first character, "end" the
//! end, "end-1c" the last character, and "insert" the cursor.
//! `content` and `setContent` give and replace the whole text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const Error = t.Error;

pub const Text = struct {
    widget: Widget,

    pub const Options = spec.Options("text", struct {
        /// The width in characters.
        width: ?i32 = null,
        /// The height in lines.
        height: ?i32 = null,
        wrap: ?t.Wrap = null,
        state: ?t.EditState = null,
        /// True: the text keeps the changes for undo and redo.
        undo: ?bool = null,
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "text", Options);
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

    /// Inserts `s` at the index `at`, such as "end" or "1.0".
    pub fn insert(x: Text, at: []const u8, s: []const u8) Error!void {
        _ = try x.widget.op(&.{ .{ .str = "insert" }, .{ .str = at }, .{ .str = s } });
    }

    /// Deletes the characters from `from` to before `to`.
    pub fn delete(x: Text, from: []const u8, to: []const u8) Error!void {
        _ = try x.widget.op(&.{ .{ .str = "delete" }, .{ .str = from }, .{ .str = to } });
    }

    /// The characters from `from` to before `to`. Valid until the next
    /// call on the `Ui`.
    pub fn range(x: Text, from: []const u8, to: []const u8) Error![]const u8 {
        return x.widget.op(&.{ .{ .str = "get" }, .{ .str = from }, .{ .str = to } });
    }

    /// The whole text, with no newline at the end. Valid until the next
    /// call on the `Ui`.
    pub fn content(x: Text) Error![]const u8 {
        return x.range("1.0", "end-1c");
    }

    /// Replaces the whole text with `s`.
    pub fn setContent(x: Text, s: []const u8) Error!void {
        try x.delete("1.0", "end");
        try x.insert("end", s);
    }

    /// Scrolls the text so that the index `at` shows.
    pub fn see(x: Text, at: []const u8) Error!void {
        _ = try x.widget.op(&.{ .{ .str = "see" }, .{ .str = at } });
    }
};
