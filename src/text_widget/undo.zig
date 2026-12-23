//! The undo and redo stacks of the `text` widget.
//!
//! An action is an insert or a delete of text at a position, with the
//! text. A separator ends a compound action: an undo applies the inverse
//! of each action back to the last separator, and moves the actions to
//! the redo stack in the same groups. A new edit clears the redo stack.
//!
//! With `-autoseparators`, a separator goes in when the kind of edit
//! changes, as in `wish`: an insert, a delete, or a `replace`. So two
//! `replace` in a row are one compound action. An undo also takes the
//! separator before its actions: with `-autoseparators 0` the next edit
//! joins the action before it. `-maxundo` bounds the count of compound
//! actions, and the oldest go first.
//!
//! Each action has an id, new at its record, which an undo and a redo
//! keep. The position of the stack is the id of the last action of the
//! undo stack, or `base` with none: a document compares it with the
//! position of its last save (document.zig, ztk#2346). An undo back to the
//! save gives the same position, and a new edit gives a new one. A reset
//! keeps the position as `base`, as the text does not change.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Pos = @import("buffer.zig").Pos;

pub const Kind = enum { insert, delete, sep };

/// The last edit, as `lastEditMode` of tkText.c: an undo, a separator, and
/// an edit with no undo record keep it.
pub const Mode = enum { other, insert, delete, replace };

pub const Action = struct {
    kind: Kind,
    /// The start and the end of the text when the edit was made, and its
    /// text. An embed is in the range and not in the text.
    pos: Pos = .{},
    end: Pos = .{},
    text: []u8 = &.{},
    /// The id of the action: 0 for a separator.
    id: u64 = 0,
};

pub const Stack = struct {
    undo: std.ArrayListUnmanaged(Action) = .empty,
    redo: std.ArrayListUnmanaged(Action) = .empty,
    last: Mode = .other,
    /// The position with no action on the undo stack.
    base: u64 = 0,
    /// The id of the last action that the stack made.
    serial: u64 = 0,

    pub fn deinit(s: *Stack, gpa: std.mem.Allocator) void {
        s.reset(gpa);
        s.undo.deinit(gpa);
        s.redo.deinit(gpa);
    }

    fn clear(list: *std.ArrayListUnmanaged(Action), gpa: std.mem.Allocator) void {
        for (list.items) |a| gpa.free(a.text);
        list.clearRetainingCapacity();
    }

    pub fn reset(s: *Stack, gpa: std.mem.Allocator) void {
        s.base = s.position();
        clear(&s.undo, gpa);
        clear(&s.redo, gpa);
    }

    /// The id of the last action of the undo stack, or `base`.
    pub fn position(s: *const Stack) u64 {
        var k = s.undo.items.len;
        while (k > 0) {
            k -= 1;
            if (s.undo.items[k].kind != .sep) return s.undo.items[k].id;
        }
        return s.base;
    }

    pub fn canUndo(s: *const Stack) bool {
        for (s.undo.items) |a| if (a.kind != .sep) return true;
        return false;
    }

    pub fn canRedo(s: *const Stack) bool {
        for (s.redo.items) |a| if (a.kind != .sep) return true;
        return false;
    }

    /// Adds a separator to the undo stack, unless it ends in one.
    pub fn separator(s: *Stack, gpa: std.mem.Allocator) !void {
        if (s.undo.items.len == 0 or s.undo.items[s.undo.items.len - 1].kind == .sep) return;
        try s.undo.append(gpa, .{ .kind = .sep });
    }

    /// Records an edit by a script or by the user.
    pub fn record(s: *Stack, gpa: std.mem.Allocator, kind: Kind, pos: Pos, end: Pos, text: []const u8, auto: bool, max: i64) !void {
        clear(&s.redo, gpa);
        const mode: Mode = if (kind == .insert) .insert else .delete;
        if (auto and s.last != mode) try s.separator(gpa);
        const copy = try gpa.dupe(u8, text);
        errdefer gpa.free(copy);
        s.serial += 1;
        try s.undo.append(gpa, .{ .kind = kind, .pos = pos, .end = end, .text = copy, .id = s.serial });
        s.last = mode;
        if (max > 0) s.trim(gpa, max);
    }

    /// Drops the oldest compound actions past `max`. The position stays:
    /// the last action stays.
    pub fn trim(s: *Stack, gpa: std.mem.Allocator, max: i64) void {
        var groups: i64 = 0;
        var k = s.undo.items.len;
        var in_group = false;
        while (k > 0) {
            k -= 1;
            if (s.undo.items[k].kind == .sep) {
                in_group = false;
                continue;
            }
            if (!in_group) {
                groups += 1;
                in_group = true;
                if (groups > max) {
                    // Drop the actions up to and with this group.
                    var j = k + 1;
                    while (j < s.undo.items.len and s.undo.items[j].kind != .sep) j += 1;
                    for (s.undo.items[0..j]) |a| gpa.free(a.text);
                    s.undo.replaceRangeAssumeCapacity(0, j, &.{});
                    return;
                }
            }
        }
    }

    /// Takes the actions of the last compound action of `from`, the last
    /// action first, and the separator before them, as TkUndoRevert does. The caller frees the texts.
    pub fn pop(from: *std.ArrayListUnmanaged(Action), gpa: std.mem.Allocator) ![]Action {
        while (from.items.len > 0 and from.items[from.items.len - 1].kind == .sep) _ = from.pop();
        var k = from.items.len;
        while (k > 0 and from.items[k - 1].kind != .sep) k -= 1;
        const out = try gpa.alloc(Action, from.items.len - k);
        var i: usize = 0;
        var j = from.items.len;
        while (j > k) : (i += 1) {
            j -= 1;
            out[i] = from.items[j];
        }
        from.shrinkRetainingCapacity(k -| 1);
        return out;
    }
};

const t = std.testing;

test "textw undo: groups, separators, and the limit" {
    const gpa = t.allocator;
    var s: Stack = .{};
    defer s.deinit(gpa);
    try s.record(gpa, .insert, .{}, .{}, "abc", true, 0);
    try s.record(gpa, .insert, .{ .ch = 3 }, .{}, "def", true, 0);
    try s.record(gpa, .delete, .{}, .{}, "ab", true, 0);
    const g = try Stack.pop(&s.undo, gpa);
    defer {
        for (g) |a| gpa.free(a.text);
        gpa.free(g);
    }
    try t.expectEqual(@as(usize, 1), g.len);
    try t.expectEqual(Kind.delete, g[0].kind);
    try t.expect(s.canUndo());
    s.reset(gpa);
    for (0..4) |_| {
        try s.record(gpa, .insert, .{}, .{}, "x", true, 2);
        try s.separator(gpa);
    }
    var n: usize = 0;
    while (s.canUndo()) : (n += 1) {
        const x = try Stack.pop(&s.undo, gpa);
        for (x) |a| gpa.free(a.text);
        gpa.free(x);
    }
    try t.expectEqual(@as(usize, 2), n);
}

test "textw undo: the position comes back with an undo and changes with an edit" {
    const gpa = t.allocator;
    var s: Stack = .{};
    defer s.deinit(gpa);
    try t.expectEqual(@as(u64, 0), s.position());
    try s.record(gpa, .insert, .{}, .{}, "a", true, 0);
    try s.separator(gpa);
    const saved = s.position();
    try s.record(gpa, .insert, .{ .ch = 1 }, .{}, "b", true, 0);
    try t.expect(s.position() != saved);
    // An undo moves the group to the redo stack: the position is the save.
    const g = try Stack.pop(&s.undo, gpa);
    for (g) |act| try s.redo.append(gpa, act);
    gpa.free(g);
    try t.expectEqual(saved, s.position());
    // A new edit drops the redo stack and gives a new position.
    try s.record(gpa, .insert, .{ .ch = 1 }, .{}, "c", true, 0);
    try t.expect(s.position() != saved);
    // A reset keeps the position.
    const now = s.position();
    s.reset(gpa);
    try t.expectEqual(now, s.position());
}
