//! The width of the widest row of the list of a `ttk::combobox`, fast
//! enough for 10,000 rows when the list opens.
//!
//! A row with only its characters added up, with no kerning and no
//! ligature, is at least as wide as the shaped row, except for a pixel of
//! kerning that moves two letters apart (`slack`). The width of each
//! character comes from one shape, and a table keeps it. So one pass over
//! the bytes gives a bound of each row. Then only the rows whose bound is
//! above the widest shaped row so far are shaped, the row with the largest
//! bound first. When more than `max_shaped` rows are that near to the
//! widest one, the bound of the others counts, and the list is at most a
//! few pixels too wide.
//!
//! A width of `limit` or more is `limit`: the list has no room for more.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const paint = @import("../paint.zig");
const shape = @import("../text/shape.zig");
const font_mod = @import("../text/font.zig");
const App = @import("../app.zig").App;
const Value = ztcl.Value;

/// The room for a kerning pair that moves two letters apart, in logical pixels.
const slack: f32 = 1;
/// The most rows that one open of the list shapes.
const max_shaped = 256;

/// The widths of single characters in one font, in logical pixels.
const Table = struct {
    app: *App,
    font: *font_mod.Font,
    /// Below 0: not measured.
    ascii: [128]f32 = @splat(-1),
    other: std.AutoHashMapUnmanaged(u21, f32) = .empty,

    fn deinit(t: *Table) void {
        t.other.deinit(t.app.gpa);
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
            // A tab ends at a multiple of 8 zeros, so it is at most that wide.
            if (w.* < 0) w.* = if (c == '\t') 8 * @ceil(t.shaped("0")) else t.shaped(text[0..1]);
            return .{ w.*, 1 };
        }
        const n = @min(std.unicode.utf8ByteSequenceLength(c) catch 1, text.len);
        const cp = std.unicode.utf8Decode(text[0..n]) catch return .{ t.replacement(), 1 };
        return .{ t.wide(cp, text[0..n]), n };
    }

    fn replacement(t: *Table) f32 {
        return t.wide(std.unicode.replacement_character, "\u{FFFD}");
    }

    fn wide(t: *Table, char: u21, bytes: []const u8) f32 {
        // The ideographs have one width, and so have the Hangul syllables:
        // the width of the first one counts for its block. A list can have
        // thousands of them.
        const cp: u21 = switch (char) {
            0x3400...0x4DBF, 0x4E00...0x9FFF => 0x4E00,
            0xAC00...0xD7A3 => 0xAC00,
            else => char,
        };
        if (t.other.get(cp)) |w| return w;
        const w = t.shaped(bytes);
        t.other.put(t.app.gpa, cp, w) catch {};
        return w;
    }

    /// The bound of the widest line of `text`. It stops above `most`.
    fn bound(t: *Table, text: []const u8, most: f32) f32 {
        var widest_line: f32 = 0;
        var x: f32 = 0;
        var i: usize = 0;
        while (i < text.len) {
            if (text[i] == '\n') {
                widest_line = @max(widest_line, x);
                x = 0;
                i += 1;
                continue;
            }
            const w, const n = t.next(text[i..]);
            x += w;
            i += n;
            if (x > most) break;
        }
        return @max(widest_line, x);
    }
};

/// The width of the widest of `rows` in the font `desc`, at most `limit`,
/// in logical pixels.
pub fn widest(app: *App, desc: font_mod.FontDesc, rows: []const Value, limit: i32) ztcl.Error!i32 {
    if (rows.len == 0 or limit <= 0) return 0;
    const font = paint.measureFont(app, desc) orelse return 0;
    var table: Table = .{ .app = app, .font = font };
    defer table.deinit();
    // A shaped row can be narrower than its bound. A bound of 2 limits is
    // a row that no kerning makes narrower than the limit, and the row of
    // a megabyte stops there.
    const most: f32 = 2 * @as(f32, @floatFromInt(limit));
    const bounds = app.gpa.alloc(f32, rows.len) catch return limit;
    defer app.gpa.free(bounds);
    var first: usize = 0;
    for (rows, bounds, 0..) |v, *b, i| {
        b.* = table.bound(try app.it.str(v), most);
        if (b.* > most) return limit;
        if (b.* > bounds[first]) first = i;
    }
    var best = paint.textSize(app, try app.it.str(rows[first]), desc).w;
    var left: usize = max_shaped;
    for (rows, bounds) |v, b| {
        if (best >= limit) return limit;
        if (b + slack <= @as(f32, @floatFromInt(best))) continue;
        if (left == 0) {
            best = @intFromFloat(@ceil(b + slack));
            continue;
        }
        left -= 1;
        best = @max(best, paint.textSize(app, try app.it.str(v), desc).w);
    }
    return @min(best, limit);
}
