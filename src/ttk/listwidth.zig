//! The width of the widest row of the list of a `ttk::combobox`, fast
//! enough for 10,000 rows when the list opens.
//!
//! The widths of the characters of a row, added up, estimate its width.
//! The width of each character comes from one shape, and a table keeps
//! it, so one pass over the bytes estimates each row. Kerning, ligatures,
//! joined forms, and marks make the true width differ, so an estimate
//! only tells which rows to shape: those with the largest estimate first,
//! until no row can be wider than the widest shaped one. When more than
//! `max_shaped` rows are that near to it, such as 10,000 numbers of five
//! digits, the list gets the estimate of the next one, and at most 5% more
//! than the widest shaped row.
//!
//! A width of `limit` or more is `limit`: the list has no room for more.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("../base/sort.zig");
const ztcl = @import("ztcl");
const paint = @import("../paint.zig");
const shape = @import("../text/shape.zig");
const num = @import("../base/num.zig");
const font_mod = @import("../text/font.zig");
const App = @import("../app.zig").App;
const Value = ztcl.Value;

/// The most rows that one open of the list shapes.
const max_shaped = 256;
/// The bytes of a row that count. A row of more is wider than a screen.
const max_bytes = 4096;

/// A row: its estimate, with the room for what the estimate leaves out.
const Row = struct {
    most: f32,
    index: u32,

    fn wider(_: void, a: Row, b: Row) bool {
        return a.most > b.most;
    }
};

/// The widths of single characters in one font, in logical pixels.
const Table = struct {
    app: *App,
    font: *font_mod.Font,
    /// Below 0: not measured.
    ascii: [128]f32 = @splat(-1),
    other: std.AutoHashMapUnmanaged(u21, f32) = .empty,
    /// The emoji of more than one character, by the hash of their bytes.
    joined: std.AutoHashMapUnmanaged(u64, f32) = .empty,

    fn deinit(t: *Table) void {
        t.other.deinit(t.app.gpa);
        t.joined.deinit(t.app.gpa);
    }

    fn shaped(t: *Table, text: []const u8) f32 {
        var run = shape.shape(t.app.gpa, t.font, text) catch return 0;
        defer run.deinit(t.app.gpa);
        return @max(run.end_x / t.font.scale, 0);
    }

    /// The width of the character at the start of `text`, and its bytes.
    fn next(t: *Table, text: []const u8) struct { f32, usize } {
        const c = text[0];
        if (c < 128) {
            const w = &t.ascii[c];
            // The stop of a tab: 8 zeros.
            if (w.* < 0) w.* = if (c == '\t') 8 * @ceil(t.shaped("0")) else t.shaped(text[0..1]);
            return .{ w.*, 1 };
        }
        const all = joinedLen(text);
        if (all > 0) {
            const key = std.hash.Wyhash.hash(0, text[0..all]);
            if (t.joined.get(key)) |w| return .{ w, all };
            const w = t.shaped(text[0..all]);
            t.joined.put(t.app.gpa, key, w) catch {};
            return .{ w, all };
        }
        const n = std.unicode.utf8ByteSequenceLength(c) catch 1;
        if (n == 1 or n > text.len or !std.unicode.utf8ValidateSlice(text[0..n])) return .{ t.wide(bad_byte, text[0..1]), 1 };
        return .{ t.wide(std.unicode.utf8Decode(text[0..n]) catch bad_byte, text[0..n]), n };
    }

    /// The bytes of the emoji at the start of `text` when it has more than
    /// one character: parts with U+200D between them, or a skin tone. A
    /// font draws one glyph for it, or each part. 0: one character.
    fn joinedLen(text: []const u8) usize {
        var end = charLen(text) orelse return 0;
        const one = end;
        while (end < text.len) {
            const rest = text[end..];
            if (std.mem.startsWith(u8, rest, "\u{200d}")) {
                end += 3 + (charLen(rest[3..]) orelse return if (end > one) end else 0);
            } else if (rest.len >= 4 and std.mem.startsWith(u8, rest, "\xf0\x9f\x8f") and rest[3] >= 0xbb) {
                end += 4;
            } else if (std.mem.startsWith(u8, rest, "\u{fe0f}")) {
                end += 3;
            } else break;
        }
        return if (end > one) end else 0;
    }

    /// The bytes of the character at the start of `text`, or null.
    fn charLen(text: []const u8) ?usize {
        if (text.len == 0) return null;
        const n = std.unicode.utf8ByteSequenceLength(text[0]) catch return null;
        return if (n <= text.len and std.unicode.utf8ValidateSlice(text[0..n])) n else null;
    }

    /// The key of a byte that is no character. It is above Unicode.
    const bad_byte: u21 = 0x1FFFFF;

    fn wide(t: *Table, char: u21, bytes: []const u8) f32 {
        // The ideographs have one width, and so have the Hangul syllables:
        // the width of one of them counts for its block. A list can have
        // thousands of them.
        const cp: u21, const one: []const u8 = switch (char) {
            0x4E00...0x9FFF => .{ 0x4E00, "\u{4E00}" },
            0xAC00...0xD7A3 => .{ 0xAC00, "\u{AC00}" },
            else => .{ char, bytes },
        };
        if (t.other.get(cp)) |w| return w;
        const w = t.shaped(one);
        t.other.put(t.app.gpa, cp, w) catch {};
        return w;
    }

    /// The most that the widest line of `text` can be: the sum of its
    /// characters, and room for the kerning between them. A character
    /// that is not ASCII can also take another form beside the next one.
    fn estimate(t: *Table, text: []const u8) f32 {
        var most: f32 = 0;
        var x: f32 = 0;
        var room: f32 = 0.02;
        var i: usize = 0;
        while (i < text.len) {
            if (text[i] == '\n') {
                most = @max(most, x);
                x = 0;
                i += 1;
                continue;
            }
            if (text[i] >= 128) room = 0.1;
            const w, const n = t.next(text[i..]);
            // A tab ends at the next stop. The start can be less than the
            // estimate, so the room counts before the stop, and not twice.
            if (text[i] == '\t') {
                const at = x * (1 + room) + 1;
                x = if (w > 0) (@floor(at / w) + 1) * w / (1 + room) else at;
            } else x += w;
            i += n;
        }
        return @max(most, x) * (1 + room) + 1;
    }
};

/// The width of the widest of `rows` in the font `desc`, at most `limit`,
/// in logical pixels.
pub fn widest(app: *App, desc: font_mod.FontDesc, rows: []const Value, limit: i32) ztcl.Error!i32 {
    if (rows.len == 0 or limit <= 0) return 0;
    const font = paint.measureFont(app, desc) orelse return 0;
    var table: Table = .{ .app = app, .font = font };
    defer table.deinit();
    const order = app.gpa.alloc(Row, rows.len) catch return limit;
    defer app.gpa.free(order);
    for (rows, order, 0..) |v, *o, i| o.* = .{ .most = table.estimate(start(try app.it.str(v))), .index = @intCast(i) };
    sort.stable(Row, order, {}, Row.wider);
    var best: i32 = 0;
    for (order, 0..) |o, i| {
        const now: f32 = @floatFromInt(best);
        if (best >= limit or o.most <= now) break;
        if (i == max_shaped) {
            best = @max(best, num.pxCeil(@min(o.most, now * 1.05)));
            break;
        }
        best = @max(best, paint.textSize(app, start(try app.it.str(rows[o.index])), desc).w);
    }
    return @min(best, limit);
}

fn start(text: []const u8) []const u8 {
    return text[0..@min(text.len, max_bytes)];
}
