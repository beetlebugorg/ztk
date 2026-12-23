//! The undo and redo stacks of the `text` widget.
//!
//! An action is an insert or a delete of text at a position, with the
//! text. A separator ends a compound action: an undo applies the inverse
//! of each action back to the last separator, and moves the actions to
//! the redo stack. A new edit clears the redo stack.
//!
//! An undo takes the separator before its actions off the undo stack too,
//! as in `wish`. With `-autoseparators 0`, an edit after an undo then
//! joins the action before it. A redo puts a separator before and after
//! the actions that come back, and `edit redo` with an empty redo stack
//! still puts one on the undo stack (`before`).
//!
//! With `-autoseparators`, a separator goes in when the kind of edit
//! changes between insert, delete, and replace, and at the first edit
//! after an undo or a redo.
//!
//! `-maxundo` bounds the count of compound actions, and the oldest go
//! first. The stack counts the separators of the edits in `depth`, and a
//! cut runs only when an edit or an undo adds a separator over the limit.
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

pub const Kind = enum { insert, delete, replace, sep };

pub const Action = struct {
    kind: Kind,
    /// The start of the text, and its text.
    pos: Pos = .{},
    text: []u8 = &.{},
    /// The id of the action: 0 for a separator.
    id: u64 = 0,

    /// The position after the text, when the text is at `pos`.
    pub fn end(a: Action) Pos {
        var e = a.pos;
        var k: usize = 0;
        while (k < a.text.len) {
            if (a.text[k] == '\n') {
                e.line += 1;
                e.ch = 0;
            } else e.ch += 1;
            k += std.unicode.utf8ByteSequenceLength(a.text[k]) catch 1;
        }
        return e;
    }
};

pub const Stack = struct {
    undo: std.ArrayListUnmanaged(Action) = .empty,
    redo: std.ArrayListUnmanaged(Action) = .empty,
    /// The kind of the last edit, or `sep` after an undo and a reset.
    last: Kind = .sep,
    /// The count of the separators that edits and undos added.
    depth: i64 = 0,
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
        s.last = .sep;
        s.depth = 0;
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

    fn endsWithSep(list: *const std.ArrayListUnmanaged(Action)) bool {
        return list.items.len == 0 or list.items[list.items.len - 1].kind == .sep;
    }

    /// Adds a separator to a stack, unless it is empty or ends in one.
    fn addSep(list: *std.ArrayListUnmanaged(Action), gpa: std.mem.Allocator) !void {
        if (!endsWithSep(list)) try list.append(gpa, .{ .kind = .sep });
    }

    /// Adds a separator to the undo stack, unless it ends in one, and
    /// drops the oldest compound actions past `max` (0: no limit).
    pub fn separator(s: *Stack, gpa: std.mem.Allocator, max: i64) !void {
        if (endsWithSep(&s.undo)) return;
        try s.undo.append(gpa, .{ .kind = .sep });
        s.depth += 1;
        if (max > 0 and s.depth > max) s.trim(gpa, max);
    }

    /// Records an edit by a script or by the user.
    pub fn record(s: *Stack, gpa: std.mem.Allocator, kind: Kind, pos: Pos, text: []const u8, auto: bool, max: i64) !void {
        clear(&s.redo, gpa);
        if (auto and s.last != kind) try s.separator(gpa, max);
        const copy = try gpa.dupe(u8, text);
        errdefer gpa.free(copy);
        s.serial += 1;
        try s.undo.append(gpa, .{ .kind = kind, .pos = pos, .text = copy, .id = s.serial });
        s.last = kind;
    }

    /// Drops the oldest compound actions past `max`: the actions below the
    /// separator `max + 1` from the top. The position stays: the last
    /// action stays.
    fn trim(s: *Stack, gpa: std.mem.Allocator, max: i64) void {
        var seps: i64 = 0;
        var k = s.undo.items.len;
        while (k > 0) {
            k -= 1;
            if (s.undo.items[k].kind != .sep) continue;
            seps += 1;
            if (seps <= max) continue;
            for (s.undo.items[0..k]) |a| gpa.free(a.text);
            s.undo.replaceRangeAssumeCapacity(0, k, &.{});
            break;
        }
        s.depth = max;
    }

    /// Puts a separator on both stacks before an undo, and on the undo
    /// stack before a redo.
    pub fn before(s: *Stack, gpa: std.mem.Allocator, redo: bool, max: i64) !void {
        if (redo) return addSep(&s.undo, gpa);
        try s.separator(gpa, max);
        try addSep(&s.redo, gpa);
    }

    /// Puts the actions of an undo or a redo, in the order of `pop`, on
    /// the other stack with a separator after them. The stack owns the
    /// texts then.
    pub fn finish(s: *Stack, gpa: std.mem.Allocator, redo: bool, group: []const Action) void {
        const to = if (redo) &s.undo else &s.redo;
        for (group) |act| to.append(gpa, act) catch gpa.free(act.text);
        addSep(to, gpa) catch {};
        s.depth += if (redo) 1 else -1;
        s.last = .sep;
    }

    /// Takes the actions of the last compound action of `from`, the last
    /// action first, with the separators around it. The caller frees the
    /// texts.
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
    try s.record(gpa, .insert, .{}, "abc", true, 0);
    try s.record(gpa, .insert, .{ .ch = 3 }, "def", true, 0);
    try s.record(gpa, .delete, .{}, "ab", true, 0);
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
        try s.record(gpa, .insert, .{}, "x", true, 2);
        try s.separator(gpa, 2);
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
    try s.record(gpa, .insert, .{}, "a", true, 0);
    try s.separator(gpa, 0);
    const saved = s.position();
    try s.record(gpa, .insert, .{ .ch = 1 }, "b", true, 0);
    try t.expect(s.position() != saved);
    // An undo moves the group to the redo stack: the position is the save.
    const g = try Stack.pop(&s.undo, gpa);
    for (g) |act| try s.redo.append(gpa, act);
    gpa.free(g);
    try t.expectEqual(saved, s.position());
    // A new edit drops the redo stack and gives a new position.
    try s.record(gpa, .insert, .{ .ch = 1 }, "c", true, 0);
    try t.expect(s.position() != saved);
    // A reset keeps the position.
    const now = s.position();
    s.reset(gpa);
    try t.expectEqual(now, s.position());
}
