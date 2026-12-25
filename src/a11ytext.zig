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
//! No function here runs a script, so a call of a reader changes nothing.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const seg = @import("ztcl").text;
const plat = @import("platform/platform.zig");
const Widget = @import("widget.zig").Widget;
const entry = @import("widgets/entry.zig");

/// The caret and the selection of the text of `w`, or null for a widget
/// with no text.
pub fn editOf(w: *Widget) ?plat.AccessEdit {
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
    if (!entry.isEntry(w)) return null;
    return spanIn(if (isPassword(w)) "" else entry.dataOf(w).edit.text(), unit, at, end, gpa);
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
        .char => .{ from, if (from < s.len) seg.graphemeEnd(s, from) else from },
        .word => wordAt(s, from),
        .line, .paragraph => .{ 0, s.len },
    };
    return .{
        .text = gpa.dupe(u8, s[r[0]..r[1]]) catch return null,
        .start = count(s[0..r[0]]),
        .end = count(s[0..r[1]]),
    };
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
