//! The state of the input method of one window on macOS, with no AppKit
//! calls, so its tests run on each system. The view calls
//! `interpretKeyEvents:` for a key while the core has text input on, and
//! AppKit answers with the methods of `NSTextInputClient`: marked text
//! (`setMarkedText:`), the final text (`insertText:`), or a command such
//! as `moveLeft:` (`doCommandBySelector:`). This file decides what each
//! answer gives the core:
//!
//! - Marked text is a `preedit` event, and an empty marked text ends it.
//! - Text that ends a composition, or text with no key, is a `commit`.
//!   `unmarkText` commits the marked text as it is.
//! - A key that the input method did not use, with no composition before
//!   or after it, stays a `key` event, so the bindings of the script see
//!   its keysym. Plain typing is such a key.
//! - Text with a replacement range replaces that range of the widget: the
//!   accent menu of a held key replaces the letter before the cursor, and
//!   the reconversion of Japanese marks a word again. The edit is a move
//!   of the cursor, a delete, and a commit (`textdoc.Doc.replace`).
//!
//! The input method also reads the text: the selected range, the marked
//! range, and the text of a range (`attributedSubstringForProposedRange:`).
//! The document is `textdoc.Doc`, as on iOS: the text of the focused
//! widget around its cursor from `textContext`, with the marked text at
//! the cursor, in UTF-16 units as AppKit counts. Each answer changes the
//! copy at once, as the input method reads it again before the core runs
//! the edit, and the next `textContext` replaces it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const textdoc = @import("../textdoc.zig");

pub const Action = textdoc.Action;
pub const Actions = std.ArrayListUnmanaged(Action);

pub const Ime = struct {
    doc: textdoc.Doc,
    /// True between `beginKey` and `endKey`.
    in_key: bool = false,
    /// True when the composition of the key in progress was on when the key came.
    marked_before: bool = false,
    /// True when the input method used the key in progress.
    used: bool = false,

    pub fn init(gpa: std.mem.Allocator) Ime {
        return .{ .doc = .init(gpa) };
    }

    pub fn deinit(m: *Ime) void {
        m.doc.deinit();
    }

    pub fn hasMarked(m: *const Ime) bool {
        return m.doc.composing;
    }

    pub fn beginKey(m: *Ime) void {
        m.in_key = true;
        m.marked_before = m.hasMarked();
        m.used = m.marked_before;
    }

    /// True when the key stays a `key` event.
    pub fn endKey(m: *Ime) bool {
        m.in_key = false;
        return !m.used and !m.hasMarked();
    }

    /// The text of the focused widget around its cursor (`textContext`).
    pub fn setContext(m: *Ime, before: []const u8, after: []const u8) void {
        _ = m.doc.setContext(before, after) catch {};
    }

    /// `setMarkedText:selectedRange:replacementRange:`. `caret16` is the
    /// location of the selected range in UTF-16 units of `text`. With a
    /// replacement range and no composition, the range of the widget
    /// becomes the composition first.
    pub fn setMarked(m: *Ime, out: *Actions, text: []const u8, caret16: usize, replace: ?[2]usize) !void {
        if (m.in_key) m.used = true;
        const u = try std.unicode.utf8ToUtf16LeAlloc(m.doc.gpa, text);
        defer m.doc.gpa.free(u);
        if (replace) |r| if (!m.doc.composing) try m.doc.markRange(out, r[0], r[1]);
        try m.doc.setMarked(out, u, caret16);
    }

    /// `unmarkText`: the composition ends, and its text stays in the widget.
    pub fn unmark(m: *Ime, out: *Actions) !void {
        try m.doc.unmark(out);
    }

    /// `insertText:replacementRange:`. Plain typing during a key with no
    /// composition gives no action, and the key event has the text.
    pub fn insert(m: *Ime, out: *Actions, text: []const u8, replace: ?[2]usize) !void {
        const u = try std.unicode.utf8ToUtf16LeAlloc(m.doc.gpa, text);
        defer m.doc.gpa.free(u);
        const plain = m.in_key and !m.marked_before and !m.doc.composing and replace == null;
        if (plain) {
            // The key types the text; the copy follows at once.
            var none: Actions = .empty;
            defer {
                textdoc.Doc.freeActions(m.doc.gpa, none.items);
                none.deinit(m.doc.gpa);
            }
            return m.doc.insert(&none, u);
        }
        if (m.in_key) m.used = true;
        // A replacement during a composition is the marked text itself.
        if (replace) |r| if (!m.doc.composing) return m.doc.replace(out, r[0], r[1], u);
        try m.doc.insert(out, u);
    }

    /// `doCommandBySelector:`. A command during a composition belongs to
    /// the input method. Else the key stays a key event.
    pub fn command(m: *Ime) void {
        if (m.in_key and m.hasMarked()) m.used = true;
    }

    /// The input method goes off: the composition ends with no text.
    pub fn discard(m: *Ime, out: *Actions) !void {
        try m.doc.setMarked(out, &.{}, 0);
    }

    /// `selectedRange`: the cursor, in UTF-16 units of the document.
    pub fn selectedRange(m: *const Ime) [2]usize {
        const c = m.doc.caret();
        return .{ c, 0 };
    }

    /// `markedRange`: its location and length, or null.
    pub fn markedRange(m: *const Ime) ?[2]usize {
        const r = m.doc.markedRange() orelse return null;
        return .{ r[0], r[1] - r[0] };
    }

    /// The text of a range of the document, which the caller frees, and
    /// the range that it has: the part of the range in the document.
    pub fn substring(m: *const Ime, location: usize, length: usize) !struct { text: []u16, start: usize } {
        const n = m.doc.len();
        const s = @min(location, n);
        const e = @min(s +| length, n);
        return .{ .text = try m.doc.text(s, e), .start = s };
    }
};

const t = std.testing;

fn freeAll(list: *Actions) void {
    textdoc.Doc.freeActions(t.allocator, list.items);
    list.clearRetainingCapacity();
}

test "macime: plain typing stays a key, a composition gives preedit then commit" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    // The key a: the input method inserts "a" with no composition.
    m.beginKey();
    try m.insert(&out, "a", null);
    try t.expectEqual(@as(usize, 0), out.items.len);
    try t.expect(m.endKey());
    // The copy has the a, before the core sends the text again.
    try t.expectEqual([2]usize{ 1, 0 }, m.selectedRange());
    // Option-e: a dead key marks the accent.
    m.beginKey();
    try m.setMarked(&out, "´", 1, null);
    try t.expectEqualStrings("´", out.items[0].preedit.text);
    try t.expectEqual(@as(u32, 2), out.items[0].preedit.caret);
    try t.expect(!m.endKey());
    try t.expectEqual([2]usize{ 1, 1 }, m.markedRange().?);
    freeAll(&out);
    // The key e ends it with é: the composition ends, and é is a commit.
    m.beginKey();
    try m.insert(&out, "é", null);
    try t.expectEqualStrings("", out.items[0].preedit.text);
    try t.expectEqualStrings("é", out.items[1].commit);
    try t.expect(!m.endKey());
    try t.expect(!m.hasMarked());
    freeAll(&out);
}

test "macime: a command key with no composition stays a key, and in one it goes to the input method" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    m.beginKey();
    m.command();
    try t.expect(m.endKey());
    // A pinyin composition: the arrow key moves in the candidates.
    m.beginKey();
    try m.setMarked(&out, "ni", 2, null);
    try t.expect(!m.endKey());
    m.beginKey();
    m.command();
    try t.expect(!m.endKey());
    freeAll(&out);
    // The candidate is chosen: the commit ends the composition.
    m.beginKey();
    try m.insert(&out, "你", null);
    try t.expectEqualStrings("你", out.items[1].commit);
    try t.expect(!m.endKey());
    freeAll(&out);
    // Text with no key, such as from the character viewer, is a commit.
    try m.insert(&out, "✓", null);
    try t.expectEqualStrings("✓", out.items[0].commit);
    freeAll(&out);
}

test "macime: Korean syllables compose in place and each one commits" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    // ㅎ, 하, 한, then ㄱ starts the next syllable: 한 is committed.
    for ([_][]const u8{ "ㅎ", "하", "한" }) |s| {
        m.beginKey();
        try m.setMarked(&out, s, 1, null);
        try t.expect(!m.endKey());
    }
    try t.expectEqualStrings("한", out.items[out.items.len - 1].preedit.text);
    freeAll(&out);
    m.beginKey();
    try m.insert(&out, "한", null);
    try m.setMarked(&out, "ㄱ", 1, null);
    try t.expect(!m.endKey());
    try t.expectEqualStrings("한", out.items[1].commit);
    try t.expectEqualStrings("ㄱ", out.items[2].preedit.text);
    try t.expectEqual([2]usize{ 1, 1 }, m.markedRange().?);
    freeAll(&out);
}

test "macime: unmarkText keeps the marked text in the widget" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    m.beginKey();
    try m.setMarked(&out, "かな", 2, null);
    _ = m.endKey();
    freeAll(&out);
    try m.unmark(&out);
    try t.expectEqualStrings("", out.items[0].preedit.text);
    try t.expectEqualStrings("かな", out.items[1].commit);
    try t.expect(!m.hasMarked());
    freeAll(&out);
}

test "macime: the accent menu of a held key replaces the letter before the cursor" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    m.setContext("cafe", "");
    // AppKit sends é with the range of the e, {3, 1}.
    try m.insert(&out, "é", .{ 3, 4 });
    try t.expectEqual(@as(u32, 1), out.items[0].delete);
    try t.expectEqualStrings("é", out.items[1].commit);
    try t.expectEqual(@as(usize, 2), out.items.len);
    const s = try m.substring(0, 10);
    defer t.allocator.free(s.text);
    const u = try textdoc.utf8(t.allocator, s.text);
    defer t.allocator.free(u);
    try t.expectEqualStrings("café", u);
    freeAll(&out);
}

test "macime: the input method reads the text around the cursor" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    m.setContext("日本", "語です");
    try t.expectEqual([2]usize{ 2, 0 }, m.selectedRange());
    try t.expect(m.markedRange() == null);
    const s = try m.substring(1, 3);
    defer t.allocator.free(s.text);
    const u = try textdoc.utf8(t.allocator, s.text);
    defer t.allocator.free(u);
    try t.expectEqualStrings("本語で", u);
    try t.expectEqual(@as(usize, 1), s.start);
    // A range past the end is cut at the end.
    const e = try m.substring(4, 10);
    defer t.allocator.free(e.text);
    try t.expectEqual(@as(usize, 1), e.text.len);
    // Reconversion: the word 本語 becomes the composition again.
    try m.setMarked(&out, "本語", 2, .{ 1, 3 });
    try t.expectEqual([2]usize{ 1, 2 }, m.markedRange().?);
    try t.expectEqualStrings("本語", out.items[out.items.len - 1].preedit.text);
    freeAll(&out);
}

test "macime: turning the input method off ends a composition with no text" {
    var m: Ime = .init(t.allocator);
    defer m.deinit();
    var out: Actions = .empty;
    defer out.deinit(t.allocator);
    try m.discard(&out);
    try t.expectEqual(@as(usize, 0), out.items.len);
    try m.setMarked(&out, "ka", 2, null);
    freeAll(&out);
    try m.discard(&out);
    try t.expectEqualStrings("", out.items[0].preedit.text);
    try t.expectEqual(@as(usize, 1), out.items.len);
    try t.expect(!m.hasMarked());
    freeAll(&out);
}
