//! The places where the word keys of a text widget stop: Control-Left,
//! Control-Right, and their forms with Shift and Meta (ztk#2522).
//!
//! The search reads the characters that show, as `get -displaychars`
//! does: an embed and an elided character are not in the text, so a word
//! goes on over them. It goes line by line, and a stop is the place after
//! a count of characters that show.
//!
//! In Tk 8.6 a word is a run of the characters of `\w`. The move to the
//! left stops at the start of the last word before the cursor and does
//! not look at the one character right before the cursor, so with the
//! cursor after the first letter of a word it goes to the word before.
//! The move to the right stops at the end of the next word.
//!
//! In Tk 9.1 a word is a segment of UAX #29, also a comma or a run of
//! spaces. A move to the left goes to the last boundary before the
//! character before the cursor, a move to the right to the next one, and
//! at a space it goes one boundary more, but only one. The end of a word
//! is the next boundary at a space, else the boundary after it. The end of
//! the text is no boundary for a move to the right, so the search goes on
//! in the next line. The move to the right goes to the end of a word, and
//! then to the start of the next word. With a selection it stays at the
//! end of the word.
//!
//! Tk 9.1 splits Chinese, Japanese, and Thai with a dictionary of ICU.
//! ztk has no dictionary: each Chinese character is a word. In the locale C,
//! ICU ends a word at the full stop of `a.b`. ztk joins it, as ICU does in
//! each other locale.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const buffer = @import("../text_widget/buffer.zig");
const cluster = @import("../cluster.zig");
const text = @import("text.zig");
const Value = ztcl.Value;
const Widget = widget.Widget;
const Pos = buffer.Pos;
const Allocator = std.mem.Allocator;

/// The characters that show, with the place of each one.
const Shown = struct {
    chars: std.ArrayList(u21) = .empty,
    at: std.ArrayList(Pos) = .empty,

    fn deinit(s: *Shown, gpa: Allocator) void {
        s.chars.deinit(gpa);
        s.at.deinit(gpa);
    }

    /// Adds the characters from `a` to `z`.
    fn add(s: *Shown, w: *Widget, a: Pos, z: Pos) !void {
        const buf = text.data(w).buf;
        var p = a;
        while (p.lt(z)) {
            if (!text.hidden(w, p, .both)) {
                try s.chars.append(w.app.gpa, buf.charAt(p));
                try s.at.append(w.app.gpa, p);
            }
            const next = buf.forward(p, 1);
            if (next.eql(p)) return;
            p = next;
        }
    }

    /// The place after `n` characters, and after the characters
    /// there that do not show, as `+ N display chars` gives it.
    fn place(s: *const Shown, w: *Widget, from: Pos, n: usize) Pos {
        const buf = text.data(w).buf;
        var p = if (n == 0) from else buf.forward(s.at.items[n - 1], 1);
        while (p.lt(buf.last()) and text.hidden(w, p, .both)) p = buf.forward(p, 1);
        return p;
    }
};

/// The end of the next word of Tk 8.6: after the first character of a word
/// with a character of no word behind it.
fn wordEnd(chars: []const u21) ?usize {
    if (chars.len == 0) return null;
    for (1..chars.len) |i| {
        if (ztcl.ucd.isWordChar(chars[i - 1]) and !ztcl.ucd.isWordChar(chars[i])) return i;
    }
    return null;
}

/// The start of the last word of Tk 8.6.
fn wordStart(chars: []const u21) ?usize {
    var i = chars.len;
    while (i > 0 and !ztcl.ucd.isWordChar(chars[i - 1])) i -= 1;
    if (i == 0) return null;
    while (i > 0 and ztcl.ucd.isWordChar(chars[i - 1])) i -= 1;
    return i;
}

/// The boundaries of the words of Tk 9.1, as counts of characters. The
/// first one is 0, and the last one is the end.
fn boundaries(gpa: Allocator, chars: []const u21) !std.ArrayList(usize) {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    for (chars) |c| {
        var b: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(c, &b) catch std.unicode.utf8Encode(0xFFFD, &b) catch unreachable;
        try bytes.appendSlice(gpa, b[0..n]);
    }
    var out: std.ArrayList(usize) = .empty;
    errdefer out.deinit(gpa);
    try out.append(gpa, 0);
    var words: ztcl.text.Words = .{ .s = bytes.items };
    var at: usize = 0;
    while (words.next()) |part| {
        const end = at + buffer.countChars(part);
        try out.append(gpa, end);
        at = end;
    }
    return out;
}

fn space(c: u21) bool {
    return ztcl.ucd.isSpace(c);
}

/// The start of the last word before the character `limit` in Tk 9.1, for
/// a limit up to the count of the characters.
fn segmentStart(gpa: Allocator, chars: []const u21, limit: usize) !?usize {
    if (limit == 0) return null;
    var b = try boundaries(gpa, chars);
    defer b.deinit(gpa);
    var i = b.items.len - 1;
    while (b.items[i] >= limit) i -= 1;
    if (i > 0 and space(chars[b.items[i]])) i -= 1;
    return b.items[i];
}

/// The boundary after the character `from`, or the one after it when
/// `chars` has a space there (`at_space`) or has none there (not
/// `at_space`).
fn segmentNext(gpa: Allocator, chars: []const u21, from: usize, at_space: bool) !?usize {
    if (from >= chars.len) return null;
    var b = try boundaries(gpa, chars);
    defer b.deinit(gpa);
    var i: usize = 0;
    while (b.items[i] <= from) i += 1;
    if (b.items[i] < chars.len and space(chars[b.items[i]]) == at_space) i += 1;
    const e = b.items[i];
    return if (e < chars.len) e else null;
}

const Stop = enum { word_end, segment_end, next_segment };

/// Null when there is none up to the end of the text.
fn forward(w: *Widget, from: Pos, stop: Stop) !?Pos {
    const gpa = w.app.gpa;
    const buf = text.data(w).buf;
    var s: Shown = .{};
    defer s.deinit(gpa);
    var p = from;
    while (p.line < buf.lineCount() and p.lt(buf.end())) {
        const z = buf.forward(.{ .line = p.line, .ch = buf.lineChars(p.line) }, 1);
        try s.add(w, p, z);
        const n: ?usize = switch (stop) {
            .word_end => wordEnd(s.chars.items),
            .segment_end => try segmentNext(gpa, s.chars.items, 0, false),
            .next_segment => try segmentNext(gpa, s.chars.items, 0, true),
        };
        if (n) |k| return s.place(w, from, k);
        if (z.eql(p) or z.line == p.line) break;
        p = z;
    }
    return null;
}

/// The stop of a move to the word before `p`.
pub fn left(w: *Widget, p: Pos) !Pos {
    const gpa = w.app.gpa;
    const buf = text.data(w).buf;
    const tcl9 = w.app.it.tcl9();
    var cur = p;
    while (buf.start().lt(cur)) {
        const from = buf.backward(.{ .line = cur.line, .ch = 0 }, 1);
        var s: Shown = .{};
        defer s.deinit(gpa);
        try s.add(w, from, cur);
        const chars = s.chars.items;
        const limit = if (cur.eql(p)) chars.len -| 1 else chars.len;
        const n = if (tcl9) try segmentStart(gpa, chars, limit) else wordStart(chars[0..limit]);
        if (n) |k| return s.place(w, from, k);
        if (!from.lt(cur)) break;
        cur = from;
    }
    return buf.start();
}

/// The stop of a move to the word after `p`. `select` is the move with
/// Shift.
pub fn right(w: *Widget, p: Pos, select: bool) !Pos {
    const buf = text.data(w).buf;
    // With no next word, a selection takes the last newline too.
    const none = if (select) buf.end() else buf.last();
    if (select and w.app.it.tcl9()) return try forward(w, p, .segment_end) orelse none;
    return try nextWord(w, p) orelse none;
}

/// The next word after `p`, or null when there is none.
pub fn nextWord(w: *Widget, p: Pos) !?Pos {
    if (!w.app.it.tcl9()) return forward(w, p, .word_end);
    return forward(w, try forward(w, p, .segment_end) orelse return null, .next_segment);
}

const Search = enum { start_of_previous, end, start_of_next };

fn search(it: *ztcl.Interp, argv: []const Value, comptime usage: []const u8, how: Search) ztcl.Error!Value {
    if (argv.len < 3 or argv.len > 4) return it.wrongArgs(usage);
    const a = it.alloc();
    const s = try it.str(argv[1]);
    var chars: std.ArrayList(u21) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        const n = std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
        const part = s[i..@min(i + n, s.len)];
        try chars.append(a, std.unicode.utf8Decode(part) catch 0xFFFD);
        i += part.len;
    }
    const c = chars.items;
    const at: usize = @intCast(std.math.clamp(try cluster.indexOf(it, try it.str(argv[2]), c.len) orelse -1, 0, @as(i64, @intCast(c.len))));
    const found = switch (how) {
        .start_of_previous => try segmentStart(a, c, at),
        .end => try segmentNext(a, c, at, false),
        .start_of_next => try segmentNext(a, c, at, true),
    };
    return if (found) |n| .{ .int = @intCast(n) } else Value.empty;
}

/// `::tk::startOfPreviousWord str start ?locale?` of Tk 9.1. The locale
/// changes nothing.
pub fn cmdStartOfPrevious(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return search(it, argv, "::tk::startOfPreviousWord str start ?locale?", .start_of_previous);
}

/// `::tk::endOfWord str start ?locale?` of Tk 9.1.
pub fn cmdEnd(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return search(it, argv, "::tk::endOfWord str start ?locale?", .end);
}

/// `::tk::startOfNextWord str start ?locale?` of Tk 9.1.
pub fn cmdStartOfNext(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    return search(it, argv, "::tk::startOfNextWord str start ?locale?", .start_of_next);
}
