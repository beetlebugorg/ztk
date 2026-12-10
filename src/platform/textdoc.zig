//! The document that a keyboard or an input method of the system sees,
//! on iOS through `UITextInput` (ztk#1538): the text of the focused
//! widget around its insert cursor, from `textContext`, with the marked
//! text of an input method at the cursor. UIKit counts in UTF-16 units,
//! so the document keeps UTF-16.
//!
//! The widget owns the text; the document is a copy that runs ahead of
//! it. Each edit of the keyboard changes the copy at once, because the
//! keyboard reads the text again before the core has run the edit, and
//! gives the actions that make the same change in the widget: a commit
//! of text, a composition (preedit), a delete of characters before the
//! cursor, or a move of the cursor. A later `setContext` with the text of
//! the widget replaces the copy; it gives true when the copy was wrong,
//! so the backend tells the keyboard.
//!
//! A replace of a range, the edit of autocorrect and of a swiped word,
//! moves the cursor to the end of the range, deletes the range, commits
//! the new text, and moves the cursor back to where it was. A selection
//! of more than one character has no form in the actions: the cursor goes
//! to its start.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// An edit for the widget. The texts are UTF-8 and belong to the caller
/// of the edit, which frees them with `Doc.freeActions`.
pub const Action = union(enum) {
    commit: []u8,
    /// The composition text, and its caret as a byte offset in it. An
    /// empty text ends the composition.
    preedit: struct { text: []u8, caret: u32 },
    /// Delete this many characters (Unicode scalars) before the cursor.
    delete: u32,
    /// Move the cursor by this many characters.
    move: i32,
};

pub const Doc = struct {
    gpa: std.mem.Allocator,
    before: std.ArrayListUnmanaged(u16) = .empty,
    after: std.ArrayListUnmanaged(u16) = .empty,
    marked: std.ArrayListUnmanaged(u16) = .empty,
    /// True while an input method composes `marked`.
    composing: bool = false,
    /// The caret in `marked`, in UTF-16 units.
    marked_caret: usize = 0,

    pub fn init(gpa: std.mem.Allocator) Doc {
        return .{ .gpa = gpa };
    }

    pub fn deinit(d: *Doc) void {
        d.before.deinit(d.gpa);
        d.after.deinit(d.gpa);
        d.marked.deinit(d.gpa);
    }

    pub fn freeActions(gpa: std.mem.Allocator, list: []const Action) void {
        for (list) |a| switch (a) {
            .commit => |t| gpa.free(t),
            .preedit => |p| gpa.free(p.text),
            else => {},
        };
    }

    /// The length of the document in UTF-16 units.
    pub fn len(d: *const Doc) usize {
        return d.before.items.len + d.marked.items.len + d.after.items.len;
    }

    /// The insert cursor in UTF-16 units.
    pub fn caret(d: *const Doc) usize {
        return d.before.items.len + (if (d.composing) d.marked_caret else 0);
    }

    /// The range of the marked text, or null.
    pub fn markedRange(d: *const Doc) ?[2]usize {
        if (!d.composing) return null;
        return .{ d.before.items.len, d.before.items.len + d.marked.items.len };
    }

    /// The UTF-16 unit at `i` of the document.
    fn at(d: *const Doc, i: usize) u16 {
        const b = d.before.items.len;
        const m = d.marked.items.len;
        if (i < b) return d.before.items[i];
        if (i < b + m) return d.marked.items[i - b];
        return d.after.items[i - b - m];
    }

    /// The text of `[start, end)` in UTF-16, which the caller frees.
    pub fn text(d: *const Doc, start: usize, end: usize) ![]u16 {
        const s = @min(start, d.len());
        const e = @min(@max(end, s), d.len());
        const out = try d.gpa.alloc(u16, e - s);
        for (out, s..) |*c, i| c.* = d.at(i);
        return out;
    }

    /// Replaces the copy with the text of the widget. The marked text
    /// stays at the cursor. True when the copy differed.
    pub fn setContext(d: *Doc, before: []const u8, after: []const u8) !bool {
        const same = eql16(d.before.items, before) and eql16(d.after.items, after);
        if (same) return false;
        try set16(d.gpa, &d.before, before);
        try set16(d.gpa, &d.after, after);
        return true;
    }

    /// Typed text, or a word of the keyboard: it takes the place of the
    /// marked text.
    pub fn insert(d: *Doc, out: *std.ArrayListUnmanaged(Action), t: []const u16) !void {
        if (d.composing) try d.endComposition(out);
        try d.before.appendSlice(d.gpa, t);
        try out.append(d.gpa, .{ .commit = try utf8(d.gpa, t) });
    }

    /// The key Delete of the keyboard.
    pub fn deleteBackward(d: *Doc, out: *std.ArrayListUnmanaged(Action)) !void {
        if (d.composing) {
            if (d.marked_caret == 0) return;
            const n = unitBefore(d.marked.items[0..d.marked_caret]);
            const at_ = d.marked_caret - n;
            d.marked.replaceRangeAssumeCapacity(at_, n, &.{});
            d.marked_caret = at_;
            if (d.marked.items.len == 0) {
                d.composing = false;
                d.marked_caret = 0;
                return out.append(d.gpa, .{ .preedit = .{ .text = try d.gpa.alloc(u8, 0), .caret = 0 } });
            }
            return d.preedit(out);
        }
        if (d.before.items.len == 0) return;
        d.before.shrinkRetainingCapacity(d.before.items.len - unitBefore(d.before.items));
        try out.append(d.gpa, .{ .delete = 1 });
    }

    /// `setMarkedText:selectedRange:`: the composition becomes `t`, with
    /// its caret at `sel`. An empty text ends the composition with no text.
    pub fn setMarked(d: *Doc, out: *std.ArrayListUnmanaged(Action), t: []const u16, sel: usize) !void {
        d.marked.clearRetainingCapacity();
        if (t.len == 0) {
            if (!d.composing) return;
            d.composing = false;
            d.marked_caret = 0;
            return out.append(d.gpa, .{ .preedit = .{ .text = try d.gpa.alloc(u8, 0), .caret = 0 } });
        }
        try d.marked.appendSlice(d.gpa, t);
        d.composing = true;
        d.marked_caret = @min(sel, t.len);
        try d.preedit(out);
    }

    /// `unmarkText`: the marked text becomes text of the widget.
    pub fn unmark(d: *Doc, out: *std.ArrayListUnmanaged(Action)) !void {
        if (!d.composing) return;
        const t = try d.gpa.dupe(u16, d.marked.items);
        defer d.gpa.free(t);
        try d.endComposition(out);
        try d.before.appendSlice(d.gpa, t);
        if (t.len > 0) try out.append(d.gpa, .{ .commit = try utf8(d.gpa, t) });
    }

    /// `replaceRange:withText:`, the edit of autocorrect: `[start, end)`
    /// of the document becomes `t`, and the cursor stays after the text
    /// that it was after.
    pub fn replace(d: *Doc, out: *std.ArrayListUnmanaged(Action), start_: usize, end_: usize, t: []const u16) !void {
        if (d.composing) try d.unmark(out);
        const n = d.len();
        const start = @min(start_, n);
        const end = @min(@max(end_, start), n);
        const c = d.caret();
        const all = try d.text(0, n);
        defer d.gpa.free(all);
        // To the end of the range, delete it, and type the new text.
        const to_end = signedChars(all, c, end);
        if (to_end != 0) try out.append(d.gpa, .{ .move = to_end });
        const del = chars(all[start..end]);
        if (del > 0) try out.append(d.gpa, .{ .delete = @intCast(del) });
        if (t.len > 0) try out.append(d.gpa, .{ .commit = try utf8(d.gpa, t) });
        // The new document, and the cursor where it was.
        var doc: std.ArrayListUnmanaged(u16) = .empty;
        defer doc.deinit(d.gpa);
        try doc.appendSlice(d.gpa, all[0..start]);
        try doc.appendSlice(d.gpa, t);
        try doc.appendSlice(d.gpa, all[end..]);
        const here = start + t.len;
        const want = if (c >= end) c - (end - start) + t.len else if (c <= start) c else here;
        const back = signedChars(doc.items, here, want);
        if (back != 0) try out.append(d.gpa, .{ .move = back });
        try d.split(doc.items, want);
    }

    /// `setComposingRegion` of Android: the text of `[start, end)`, a word
    /// that the widget has, becomes the marked text, so the keyboard can
    /// compose it again. The widget loses the text and shows it as a
    /// composition; the cursor goes to the end of the word.
    pub fn markRange(d: *Doc, out: *std.ArrayListUnmanaged(Action), start_: usize, end_: usize) !void {
        if (d.composing) try d.unmark(out);
        const n = d.len();
        const start = @min(start_, n);
        const end = @min(@max(end_, start), n);
        if (start == end) return;
        const all = try d.text(0, n);
        defer d.gpa.free(all);
        const c = d.caret();
        const to_end = signedChars(all, c, end);
        if (to_end != 0) try out.append(d.gpa, .{ .move = to_end });
        try out.append(d.gpa, .{ .delete = @intCast(chars(all[start..end])) });
        d.marked.clearRetainingCapacity();
        try d.marked.appendSlice(d.gpa, all[start..end]);
        d.composing = true;
        d.marked_caret = end - start;
        try d.split(all[0..start], start);
        d.after.clearRetainingCapacity();
        try d.after.appendSlice(d.gpa, all[end..]);
        try d.preedit(out);
    }

    /// The UTF-16 units of the `n` characters before the cursor, or after
    /// it with `forward`: for a count of Unicode scalars.
    pub fn unitsOf(d: *const Doc, n: usize, forward: bool) usize {
        var k: usize = 0;
        var units: usize = 0;
        if (forward) {
            const t = d.after.items;
            while (k < n and units < t.len) : (k += 1) units += if (t[units] >= 0xD800 and t[units] <= 0xDBFF and units + 1 < t.len) 2 else 1;
        } else {
            const t = d.before.items;
            while (k < n and units < t.len) : (k += 1) units += unitBefore(t[0 .. t.len - units]);
        }
        return units;
    }

    /// `setSelectedTextRange:`: the cursor goes to `start`.
    pub fn select(d: *Doc, out: *std.ArrayListUnmanaged(Action), start_: usize) !void {
        if (d.composing) return;
        const n = d.len();
        const start = @min(start_, n);
        const c = d.caret();
        if (start == c) return;
        const all = try d.text(0, n);
        defer d.gpa.free(all);
        const m = signedChars(all, c, start);
        if (m != 0) try out.append(d.gpa, .{ .move = m });
        try d.split(all, start);
    }

    fn split(d: *Doc, all: []const u16, at_: usize) !void {
        d.before.clearRetainingCapacity();
        d.after.clearRetainingCapacity();
        try d.before.appendSlice(d.gpa, all[0..at_]);
        try d.after.appendSlice(d.gpa, all[at_..]);
    }

    fn endComposition(d: *Doc, out: *std.ArrayListUnmanaged(Action)) !void {
        d.composing = false;
        d.marked_caret = 0;
        d.marked.clearRetainingCapacity();
        try out.append(d.gpa, .{ .preedit = .{ .text = try d.gpa.alloc(u8, 0), .caret = 0 } });
    }

    fn preedit(d: *Doc, out: *std.ArrayListUnmanaged(Action)) !void {
        const t = try utf8(d.gpa, d.marked.items);
        errdefer d.gpa.free(t);
        const head = try utf8(d.gpa, d.marked.items[0..d.marked_caret]);
        defer d.gpa.free(head);
        try out.append(d.gpa, .{ .preedit = .{ .text = t, .caret = @intCast(head.len) } });
    }
};

/// The count of characters (Unicode scalars) in UTF-16 text: each unit
/// but the second of a pair.
pub fn chars(t: []const u16) usize {
    var n: usize = 0;
    for (t) |u| {
        if (u < 0xDC00 or u > 0xDFFF) n += 1;
    }
    return n;
}

/// The characters from `from` to `to`: positive to the right.
pub fn signedChars(all: []const u16, from: usize, to: usize) i32 {
    if (to >= from) return @intCast(chars(all[from..to]));
    return -@as(i32, @intCast(chars(all[to..from])));
}

/// The units of the last character of `t`: 2 for a pair, else 1.
fn unitBefore(t: []const u16) usize {
    if (t.len >= 2 and t[t.len - 1] >= 0xDC00 and t[t.len - 1] <= 0xDFFF and t[t.len - 2] >= 0xD800 and t[t.len - 2] <= 0xDBFF) return 2;
    return 1;
}

pub fn utf8(gpa: std.mem.Allocator, t: []const u16) ![]u8 {
    return std.unicode.utf16LeToUtf8Alloc(gpa, t) catch |e| switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        // A lone half of a pair: the bytes of U+FFFD in its place.
        else => {
            var list: std.ArrayListUnmanaged(u8) = .empty;
            errdefer list.deinit(gpa);
            var it = std.unicode.Utf16LeIterator.init(t);
            while (true) {
                const cp = it.nextCodepoint() catch 0xFFFD orelse break;
                var buf: [4]u8 = undefined;
                const k = std.unicode.utf8Encode(cp, &buf) catch 0;
                try list.appendSlice(gpa, buf[0..k]);
            }
            return list.toOwnedSlice(gpa);
        },
    };
}

/// Sets a list of UTF-16 units to UTF-8 text.
pub fn set16(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(u16), s: []const u8) !void {
    list.clearRetainingCapacity();
    return append16(gpa, list, s);
}

/// Appends UTF-8 text to a list of UTF-16 units.
pub fn append16(gpa: std.mem.Allocator, list: *std.ArrayListUnmanaged(u16), s: []const u8) !void {
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    while (it.nextCodepoint()) |cp| {
        if (cp >= 0x10000) {
            const v = cp - 0x10000;
            try list.append(gpa, @intCast(0xD800 + (v >> 10)));
            try list.append(gpa, @intCast(0xDC00 + (v & 0x3FF)));
        } else try list.append(gpa, @intCast(cp));
    }
}

fn eql16(a: []const u16, s: []const u8) bool {
    var it = std.unicode.Utf8View.initUnchecked(s).iterator();
    var i: usize = 0;
    while (it.nextCodepoint()) |cp| {
        if (cp >= 0x10000) {
            const v = cp - 0x10000;
            if (i + 2 > a.len or a[i] != 0xD800 + (v >> 10) or a[i + 1] != 0xDC00 + (v & 0x3FF)) return false;
            i += 2;
        } else {
            if (i >= a.len or a[i] != cp) return false;
            i += 1;
        }
    }
    return i == a.len;
}

const testing = std.testing;

fn u16s(comptime s: []const u8) []const u16 {
    return std.unicode.utf8ToUtf16LeStringLiteral(s);
}

fn expectActions(want: []const u8, got: []const Action) !void {
    var buf: std.ArrayListUnmanaged(u8) = .empty;
    defer buf.deinit(testing.allocator);
    for (got) |a| {
        if (buf.items.len > 0) try buf.append(testing.allocator, ' ');
        switch (a) {
            .commit => |s| try buf.print(testing.allocator, "commit({s})", .{s}),
            .preedit => |p| try buf.print(testing.allocator, "preedit({s},{d})", .{ p.text, p.caret }),
            .delete => |n| try buf.print(testing.allocator, "delete({d})", .{n}),
            .move => |n| try buf.print(testing.allocator, "move({d})", .{n}),
        }
    }
    try testing.expectEqualStrings(want, buf.items);
}

fn run(d: *Doc, comptime f: anytype, args: anytype, want: []const u8) !void {
    var out: std.ArrayListUnmanaged(Action) = .empty;
    defer {
        Doc.freeActions(testing.allocator, out.items);
        out.deinit(testing.allocator);
    }
    try @call(.auto, f, .{ d, &out } ++ args);
    try expectActions(want, out.items);
}

fn expectDoc(d: *const Doc, want: []const u8, caret: usize) !void {
    const all = try d.text(0, d.len());
    defer testing.allocator.free(all);
    const s = try utf8(testing.allocator, all);
    defer testing.allocator.free(s);
    try testing.expectEqualStrings(want, s);
    try testing.expectEqual(caret, d.caret());
}

test "textdoc: typed text and delete" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    try testing.expect(try d.setContext("ab", "z"));
    try testing.expect(!try d.setContext("ab", "z"));
    try run(&d, Doc.insert, .{u16s("cd")}, "commit(cd)");
    try expectDoc(&d, "abcdz", 4);
    try run(&d, Doc.deleteBackward, .{}, "delete(1)");
    try expectDoc(&d, "abcz", 3);
    // The widget agrees: nothing to tell the keyboard.
    try testing.expect(!try d.setContext("abc", "z"));
}

test "textdoc: a character outside the BMP is one character" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("a😀", "");
    try testing.expectEqual(@as(usize, 3), d.len());
    try run(&d, Doc.deleteBackward, .{}, "delete(1)");
    try expectDoc(&d, "a", 1);
}

test "textdoc: the marked text of an input method" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("x", "y");
    try run(&d, Doc.setMarked, .{ u16s("に"), 1 }, "preedit(に,3)");
    try run(&d, Doc.setMarked, .{ u16s("にほ"), 2 }, "preedit(にほ,6)");
    try expectDoc(&d, "xにほy", 3);
    try testing.expectEqual([2]usize{ 1, 3 }, d.markedRange().?);
    // The text of the widget has no marked text: it stays.
    try testing.expect(!try d.setContext("x", "y"));
    try run(&d, Doc.deleteBackward, .{}, "preedit(に,3)");
    try run(&d, Doc.unmark, .{}, "preedit(,0) commit(に)");
    try expectDoc(&d, "xにy", 2);
    try testing.expect(d.markedRange() == null);
}

test "textdoc: a word of the keyboard takes the place of the marked text" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    try run(&d, Doc.setMarked, .{ u16s("ka"), 2 }, "preedit(ka,2)");
    try run(&d, Doc.insert, .{u16s("か")}, "preedit(,0) commit(か)");
    try expectDoc(&d, "か", 1);
}

test "textdoc: autocorrect replaces a word before the cursor" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("I saw teh ", "end");
    // "teh" is [6, 9); the cursor at 10 stays after the space.
    try run(&d, Doc.replace, .{ 6, 9, u16s("the") }, "move(-1) delete(3) commit(the) move(1)");
    try expectDoc(&d, "I saw the end", 10);
    // A longer word moves the cursor by the difference.
    try run(&d, Doc.replace, .{ 6, 9, u16s("these") }, "move(-1) delete(3) commit(these) move(1)");
    try expectDoc(&d, "I saw these end", 12);
}

test "textdoc: a swiped word replaces the range at the cursor" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("go ", "");
    try run(&d, Doc.replace, .{ 3, 3, u16s("home") }, "commit(home)");
    try expectDoc(&d, "go home", 7);
}

test "textdoc: a word of the widget becomes marked text again" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("say helo", "");
    try run(&d, Doc.markRange, .{ 4, 8 }, "delete(4) preedit(helo,4)");
    try expectDoc(&d, "say helo", 8);
    try run(&d, Doc.setMarked, .{ u16s("hello"), 5 }, "preedit(hello,5)");
    try run(&d, Doc.unmark, .{}, "preedit(,0) commit(hello)");
    try expectDoc(&d, "say hello", 9);
}

test "textdoc: units of characters around the cursor" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("a😀", "😀b");
    try testing.expectEqual(@as(usize, 2), d.unitsOf(1, false));
    try testing.expectEqual(@as(usize, 3), d.unitsOf(2, false));
    try testing.expectEqual(@as(usize, 3), d.unitsOf(2, true));
}

test "textdoc: a move of the cursor" {
    var d = Doc.init(testing.allocator);
    defer d.deinit();
    _ = try d.setContext("abc", "def");
    try run(&d, Doc.select, .{1}, "move(-2)");
    try expectDoc(&d, "abcdef", 1);
    try run(&d, Doc.select, .{5}, "move(4)");
    try expectDoc(&d, "abcdef", 5);
}
