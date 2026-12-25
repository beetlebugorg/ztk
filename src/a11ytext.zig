//! The text of a widget for a screen reader: the caret, the selection, and
//! the part of the text that the reader asks for.
//!
//! The entry, the combobox, and the spinbox have one line, the model of
//! `text/edit.zig`. A place is a count of characters (code points), as the
//! interfaces of the screen readers count. A word is a word of UAX #29
//! with a letter or a number, together with what comes after it up to the
//! next word, so each place of a text is in a word and a move by words
//! gives each part one time. The text before the first word is a part too.
//!
//! The text widget has many lines, so nothing here copies its whole text
//! unless the reader asks for the whole text. A place is the count of the
//! characters before it, with one for each newline: the sum of the counts
//! that the buffer has for each line. A line for the reader is a line on
//! the screen, so a long paragraph that wraps is read in the parts that the
//! arrows Up and Down go through.
//!
//! No function here runs a script, so a call of a reader changes nothing.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const seg = @import("ztcl").text;
const plat = @import("platform/platform.zig");
const Widget = @import("widget.zig").Widget;
const entry = @import("widgets/entry.zig");
const text = @import("widgets/text.zig");
const textview = @import("widgets/textview.zig");
const Buffer = @import("text_widget/buffer.zig").Buffer;
const Pos = @import("text_widget/buffer.zig").Pos;

pub const Unit = plat.AccessUnit;

/// The caret and the selection of the text of `w`, or null for a widget
/// with no text.
pub fn editOf(w: *Widget) ?plat.AccessEdit {
    if (isText(w)) return editOfText(w);
    if (!entry.isEntry(w)) return null;
    const read_only = w.state.disabled or w.state.readonly;
    if (isPassword(w)) return .{ .read_only = read_only, .password = true };
    const e = &entry.dataOf(w).edit;
    return .{
        .chars = @intCast(e.chars),
        .caret = @intCast(e.caret),
        .first = @intCast(e.sel_first),
        .last = @intCast(e.sel_last),
        .read_only = read_only,
    };
}

/// The part `unit` at the character `at` of the text of `w`.
pub fn spanOf(w: *Widget, unit: plat.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?plat.AccessSpan {
    if (isText(w)) return spanOfText(w, unit, at, end, gpa);
    if (!entry.isEntry(w)) return null;
    return spanIn(if (isPassword(w)) "" else entry.dataOf(w).edit.text(), unit, at, end, gpa);
}

fn isText(w: *const Widget) bool {
    return std.mem.eql(u8, w.class.role, "text area");
}

fn editOfText(w: *Widget) plat.AccessEdit {
    const buf = text.data(w).buf;
    var e: plat.AccessEdit = .{ .chars = placeOf(buf, buf.last()), .read_only = text.disabled(w) };
    if (buf.getMark("insert")) |m| e.caret = placeOf(buf, m.pos);
    // A reader knows one selection: from the first range to the last one.
    const sel = buf.tags.find("sel") orelse return e;
    const ranges = sel.ranges.items;
    if (ranges.len == 0) return e;
    e.first = placeOf(buf, ranges[0].a);
    e.last = placeOf(buf, ranges[ranges.len - 1].z);
    return e;
}

/// The count of characters before `p`. The last newline, which the text
/// widget adds to each text, has no place.
fn placeOf(buf: *const Buffer, p: Pos) u32 {
    const at = if (buf.last().lt(p)) buf.last() else p;
    if (at.lt(buf.start())) return 0;
    return @intCast(@min(buf.charsBetween(buf.start(), at), std.math.maxInt(i32)));
}

fn spanOfText(w: *Widget, unit: plat.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?plat.AccessSpan {
    const buf = text.data(w).buf;
    const last = buf.last();
    var p = buf.forward(buf.start(), at);
    if (last.lt(p)) p = last;
    const next: Pos = .{ .line = p.line + 1 };
    const r: [2]Pos = switch (unit) {
        .range => .{ p, buf.forward(p, end -| at) },
        .char => char: {
            // The end of a line is its newline.
            const s = buf.lineText(p.line);
            const at_byte = buf.byteAt(p);
            const from: Pos = if (at_byte < s.len) .{ .line = p.line, .ch = count(s[0..clusterAt(s, at_byte)[0]]) } else p;
            break :char .{ from, buf.nextCluster(from) };
        },
        .word, .word_end, .sentence, .sentence_end => word: {
            const s = buf.lineText(p.line);
            const b = partAt(s, unit, buf.byteAt(p));
            const z: Pos = if (b[1] == s.len) next else .{ .line = p.line, .ch = count(s[0..b[1]]) };
            break :word .{ .{ .line = p.line, .ch = count(s[0..b[0]]) }, z };
        },
        .line => line: {
            const a = textview.displayEdge(w, p, false);
            // `z` is before the last character of a wrapped line, or at the
            // newline.
            const z = textview.displayEdge(w, p, true);
            break :line .{ a, if (z.lt(p)) buf.forward(p, 1) else buf.forward(z, 1) };
        },
        .paragraph => .{ .{ .line = p.line }, next },
    };
    const z = if (last.lt(r[1])) last else r[1];
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    buf.get(r[0], z, &out, gpa) catch return null;
    const start = placeOf(buf, r[0]);
    const chars: u32 = @intCast(if (r[0].lt(z)) buf.charsBetween(r[0], z) else 0);
    return .{ .text = out.toOwnedSlice(gpa) catch return null, .start = start, .end = start + chars };
}

/// True for an entry with `-show`: a password field.
pub fn isPassword(w: *const Widget) bool {
    for (w.class.specs, w.opts) |sp, slot| {
        if (std.mem.eql(u8, sp.name, "-show")) return slot.set and slot.text.len > 0;
    }
    return false;
}

/// A part of the text `s`, which is one line.
pub fn spanIn(s: []const u8, unit: plat.AccessUnit, at: u32, end: u32, gpa: std.mem.Allocator) ?plat.AccessSpan {
    const from = byteOf(s, at);
    const r: [2]usize = switch (unit) {
        .range => .{ from, @max(from, byteOf(s, end)) },
        .char => clusterAt(s, from),
        .word, .word_end, .sentence, .sentence_end => partAt(s, unit, from),
        .line, .paragraph => .{ 0, s.len },
    };
    return .{
        .text = gpa.dupe(u8, s[r[0]..r[1]]) catch return null,
        .start = count(s[0..r[0]]),
        .end = count(s[0..r[1]]),
    };
}

/// The visible character that has the byte `at`: a letter with its accents,
/// also when `at` is one of the accents. The end of the text has none.
fn clusterAt(s: []const u8, at: usize) [2]usize {
    if (at >= s.len) return .{ s.len, s.len };
    var from: usize = 0;
    while (true) {
        const to = seg.graphemeEnd(s, from);
        if (to > at) return .{ from, to };
        from = to;
    }
}

fn partAt(s: []const u8, unit: Unit, at: usize) [2]usize {
    return switch (unit) {
        .word_end => wordEndAt(s, at),
        .sentence => sentenceAt(s, at),
        .sentence_end => sentenceEndAt(s, at),
        else => wordAt(s, at),
    };
}

/// The word that has the byte `at`, with what comes before it from the end
/// of the word before. What comes after the last word is a part too.
fn wordEndAt(s: []const u8, at: usize) [2]usize {
    var it: seg.Words = .{ .s = s };
    var pos: usize = 0;
    var from: usize = 0;
    while (it.next()) |part| {
        pos += part.len;
        if (!seg.wordLike(part)) continue;
        if (pos > at or pos == s.len) return .{ from, pos };
        from = pos;
    }
    return .{ from, s.len };
}

/// The sentence of UAX #29 that has the byte `at`, with the space after it.
/// The end of the text belongs to the last sentence.
fn sentenceAt(s: []const u8, at: usize) [2]usize {
    var it: seg.Sentences = .{ .s = s };
    var from: usize = 0;
    while (it.next()) |part| {
        const to = from + part.len;
        if (to > at or to == s.len) return .{ from, to };
        from = to;
    }
    return .{ from, s.len };
}

/// The sentence that has the byte `at`, with the space before it and not
/// the space after it.
fn sentenceEndAt(s: []const u8, at: usize) [2]usize {
    var it: seg.Sentences = .{ .s = s };
    var pos: usize = 0;
    var from: usize = 0;
    while (it.next()) |part| {
        const to = pos + std.mem.trimEnd(u8, part, " \t").len;
        pos += part.len;
        if (to > at or to == s.len) return .{ from, to };
        from = to;
    }
    return .{ from, s.len };
}

/// The word that has the byte `at`, with what comes after it up to the
/// next word. The end of the text belongs to the last word.
pub fn wordAt(s: []const u8, at: usize) [2]usize {
    var it: seg.Words = .{ .s = s };
    var pos: usize = 0;
    var from: usize = 0;
    while (it.next()) |part| : (pos += part.len) {
        if (!seg.wordLike(part)) continue;
        if (pos > at) return .{ from, pos };
        from = pos;
    }
    return .{ from, s.len };
}

/// The count of characters of `s`.
pub fn count(s: []const u8) u32 {
    var n: u32 = 0;
    for (s) |c| n += @intFromBool(c & 0xc0 != 0x80);
    return n;
}

/// The byte of the character `at`, at most the end.
fn byteOf(s: []const u8, at: u32) usize {
    var n: u32 = 0;
    for (s, 0..) |c, i| {
        if (c & 0xc0 == 0x80) continue;
        if (n == at) return i;
        n += 1;
    }
    return s.len;
}
