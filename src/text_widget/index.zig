//! The indexes of the `text` widget, as `text.n` gives them: a base and
//! a list of modifiers.
//!
//! The parse first looks up the whole text as a name (a mark, or
//! `tag.first` and `tag.last`). Else the base ends at the first space,
//! `+`, or `-`, and it is `line.char` (the line in the form of `strtol`
//! with base 0, and the char as a number or `end`), `@x,y`, a prefix of
//! `end`, or a name. Each modifier then moves the position:
//!
//! - `+ count ?submodifier? units` and `- count ...`, with the units
//!   `chars`, `indices`, `lines`, or a prefix of them, and the
//!   submodifier `display` or `any`. The unit `graphemes` (a prefix of
//!   1 letter or more) is a ztk extension: it counts the extended
//!   grapheme clusters of UAX #29, with a newline as one cluster;
//! - `?submodifier? linestart`, `lineend`, `wordstart`, and `wordend`,
//!   with a prefix of 5 letters or more.
//!
//! A line before line 1 gives 1.0, and a line after the last line gives
//! `end`. A move by lines keeps the count of characters of the position,
//! at most the length of the new line. The display forms of `lines`,
//! `linestart`, and `lineend` use the display lines of the layout of the
//! widget through `Ctx.display`, so a wrapped line has more than one.
//! A move by display lines keeps the x offset of the position. With no
//! `display` function, the display forms act as the forms of the text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const buffer = @import("buffer.zig");
const Buffer = buffer.Buffer;
const Pos = buffer.Pos;

pub const Error = error{ BadIndex, NoTag };

/// The lookups of the widget for the parse.
pub const Ctx = struct {
    buf: *const Buffer,
    ptr: *anyopaque,
    /// The position of a name, or null. `error.NoTag` is for a tag with
    /// no characters.
    named: *const fn (ptr: *anyopaque, name: []const u8) Error!?Pos,
    /// The position nearest to a point of the widget.
    at: *const fn (ptr: *anyopaque, x: i64, y: i64) Pos,
    /// The display forms: `n` display lines from `p`, or the start or the
    /// end of the display line of `p`.
    display: ?*const fn (ptr: *anyopaque, op: Display, p: Pos, n: i64) Pos = null,
    /// True for a character that a move by `skip` does not count.
    hidden: ?*const fn (ptr: *anyopaque, p: Pos, skip: Skip) bool = null,
    /// False when the text has no embed: a move by `any chars` then
    /// counts each character.
    embeds: bool = false,
};

/// The characters that a move by characters does not count: the embeds
/// for `any chars`, the elided characters for `display indices`, and both
/// for `display chars`. `chars` and `indices` count each character.
pub const Skip = enum { embeds, elided, both };

/// Moves `n` characters that count from `p0`, to the start with `back`:
/// past each character that `hidden` leaves out.
fn displayStep(c: Ctx, p0: Pos, n: u64, back: bool, skip: Skip) Pos {
    const buf = c.buf;
    var p = p0;
    var k = n;
    if (!back) {
        while (k > 0 and p.lt(buf.end())) {
            if (!c.hidden.?(c.ptr, p, skip)) k -= 1;
            p = buf.forward(p, 1);
        }
        // The move lands on a character that counts, as in Tk:
        // `1.0 + 0 display chars` of an elided 1.0 is the first shown
        // character (textDisp-32.2), and `1.0 + 1 any chars` is after an
        // embed at 1.1.
        while (p.lt(buf.end()) and c.hidden.?(c.ptr, p, skip)) p = buf.forward(p, 1);
    } else if (n == 0) {
        // `- 0 display chars` leaves a run of characters that do not
        // count at its start.
        if (p.lt(buf.end()) and c.hidden.?(c.ptr, p, skip)) {
            while (buf.start().lt(p) and c.hidden.?(c.ptr, buf.backward(p, 1), skip)) p = buf.backward(p, 1);
        }
    } else {
        while (k > 0 and buf.start().lt(p)) {
            const q = buf.backward(p, 1);
            if (!c.hidden.?(c.ptr, q, skip)) k -= 1;
            p = q;
        }
    }
    return p;
}

pub const Display = enum { lines, linestart, lineend };

/// A letter, a digit, or a connector punctuation such as `_`, by the
/// Unicode data of ztcl, as `string is wordchar` (textIndex-21.13).
fn isWordChar(c: u21) bool {
    return @import("ztcl").ucd.isWordChar(c);
}

fn isBreak(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == '+' or c == '-';
}

fn isSpace(c: u8) bool {
    return std.ascii.isWhitespace(c);
}

/// `strtol` with base 0 at the start of `s`: the value and the count of
/// bytes, or null with no digits.
fn strtol(s: []const u8) ?struct { v: i64, n: usize } {
    var i: usize = 0;
    var neg = false;
    if (i < s.len and (s[i] == '-' or s[i] == '+')) {
        neg = s[i] == '-';
        i += 1;
    }
    var base: u8 = 10;
    if (i + 1 < s.len and s[i] == '0' and (s[i + 1] == 'x' or s[i + 1] == 'X') and i + 2 < s.len and std.ascii.isHex(s[i + 2])) {
        base = 16;
        i += 2;
    } else if (i < s.len and s[i] == '0') {
        base = 8;
    }
    const start = i;
    var v: i64 = 0;
    while (i < s.len) : (i += 1) {
        const d = std.fmt.charToDigit(s[i], base) catch break;
        v = std.math.add(i64, std.math.mul(i64, v, base) catch std.math.maxInt(i64), d) catch std.math.maxInt(i64);
    }
    if (i == start) return null;
    return .{ .v = if (neg) -v else v, .n = i };
}

fn prefixOf(wd: []const u8, full: []const u8, min: usize) bool {
    return wd.len >= min and wd.len <= full.len and std.mem.eql(u8, wd, full[0..wd.len]);
}

/// The position of line `line` (from 1, in the view of the peer) and char
/// `ch`, in the buffer.
pub fn lineChar(buf: *const Buffer, line: i64, ch: ?i64) Pos {
    if (line < 1) return buf.start();
    if (line > buf.lineCount() - buf.first) return buf.end();
    const l: u32 = buf.first + @as(u32, @intCast(line - 1));
    const n = buf.lineChars(l);
    const c: u32 = if (ch) |v| @intCast(std.math.clamp(v, 0, n)) else n;
    return .{ .line = l, .ch = c };
}

pub fn parse(c: Ctx, s: []const u8) Error!Pos {
    if (try c.named(c.ptr, s)) |p| return p;
    const buf = c.buf;
    var p: Pos = undefined;
    var rest: []const u8 = undefined;
    if (s.len > 0 and (std.ascii.isDigit(s[0]) or s[0] == '-')) {
        const l = strtol(s) orelse return error.BadIndex;
        if (l.n >= s.len or s[l.n] != '.') return error.BadIndex;
        const after = s[l.n + 1 ..];
        if (std.mem.startsWith(u8, after, "end")) {
            p = lineChar(buf, l.v, null);
            rest = after[3..];
        } else {
            const ch = strtol(after) orelse return error.BadIndex;
            p = lineChar(buf, l.v, ch.v);
            rest = after[ch.n..];
        }
    } else if (s.len > 0 and s[0] == '@') {
        const x = strtol(s[1..]) orelse return error.BadIndex;
        const comma = 1 + x.n;
        if (comma >= s.len or s[comma] != ',') return error.BadIndex;
        const y = strtol(s[comma + 1 ..]) orelse return error.BadIndex;
        p = c.at(c.ptr, x.v, y.v);
        rest = s[comma + 1 + y.n ..];
    } else {
        var e: usize = 0;
        while (e < s.len and !isBreak(s[e])) e += 1;
        // A tag name with spaces, `+`, or `-` in it: `tag.first` or
        // `tag.last` ends at a `.first` or `.last` before the end or a
        // modifier (textIndex-4.3).
        if (try tagRange(c, s, e)) |r| return modifiers(c, r.p, r.rest);
        const base = s[0..e];
        if (prefixOf(base, "end", 1)) {
            p = buf.end();
        } else {
            p = (try c.named(c.ptr, base)) orelse return error.BadIndex;
        }
        rest = s[e..];
    }
    if (rest.len > 0 and !isBreak(rest[0])) return error.BadIndex;
    return modifiers(c, p, rest);
}

fn tagRange(c: Ctx, s: []const u8, e: usize) Error!?struct { p: Pos, rest: []const u8 } {
    var k: usize = e;
    while (k < s.len) : (k += 1) {
        if (s[k] != '.') continue;
        for ([_][]const u8{ ".first", ".last" }) |suffix| {
            if (!std.mem.startsWith(u8, s[k..], suffix)) continue;
            const end = k + suffix.len;
            if (end < s.len and !isBreak(s[end])) continue;
            if (try c.named(c.ptr, s[0..end])) |p| return .{ .p = p, .rest = s[end..] };
        }
    }
    return null;
}

/// The next word of `s` from `i`, after spaces: the bytes up to a space,
/// `+`, or `-`.
fn word(s: []const u8, i: *usize) []const u8 {
    while (i.* < s.len and isSpace(s[i.*])) i.* += 1;
    const start = i.*;
    while (i.* < s.len and !isBreak(s[i.*])) i.* += 1;
    return s[start..i.*];
}

fn isSubmodifier(w: []const u8) bool {
    return prefixOf(w, "display", 1) or prefixOf(w, "any", 1);
}

fn isDisplay(w: []const u8) bool {
    return prefixOf(w, "display", 1);
}

fn modifiers(c: Ctx, start: Pos, s: []const u8) Error!Pos {
    const buf = c.buf;
    var p = start;
    var i: usize = 0;
    while (true) {
        while (i < s.len and isSpace(s[i])) i += 1;
        if (i >= s.len) return p;
        if (s[i] == '+' or s[i] == '-') {
            const neg = s[i] == '-';
            i += 1;
            while (i < s.len and isSpace(s[i])) i += 1;
            const n = strtol(s[i..]) orelse return error.BadIndex;
            // The count can have its own sign, as in `+-3c`.
            i += n.n;
            var unit = word(s, &i);
            var disp = false;
            var any = false;
            if (isSubmodifier(unit)) {
                disp = isDisplay(unit);
                any = !disp;
                unit = word(s, &i);
            } else if (std.mem.startsWith(u8, unit, "display") and unit.len > 7) {
                disp = true;
                unit = unit[7..];
            }
            if (unit.len == 0) return error.BadIndex;
            const count: i64 = if (neg) -n.v else n.v;
            const is_chars = prefixOf(unit, "chars", 1);
            if (c.hidden != null and (disp or (any and is_chars and c.embeds)) and (is_chars or prefixOf(unit, "indices", 1))) {
                p = displayStep(c, p, @abs(count), count < 0 or (neg and count == 0), if (!disp) .embeds else if (is_chars) .both else .elided);
            } else if (prefixOf(unit, "chars", 1) or prefixOf(unit, "indices", 1)) {
                p = if (count >= 0) buf.forward(p, @intCast(count)) else buf.backward(p, @abs(count));
            } else if (prefixOf(unit, "graphemes", 1)) {
                var k: u64 = @abs(count);
                while (k > 0) : (k -= 1) {
                    const q = if (count >= 0) buf.nextCluster(p) else buf.prevCluster(p);
                    if (q.eql(p)) break;
                    p = q;
                }
            } else if (prefixOf(unit, "lines", 1) and disp and c.display != null) {
                p = c.display.?(c.ptr, .lines, p, count);
            } else if (prefixOf(unit, "lines", 1)) {
                // The sum saturates: a count at the edge of 64 bits passed
                // the range before the clamp.
                const target = std.math.clamp(@as(i64, p.line) +| count, buf.first, buf.lineCount());
                if (target >= buf.lineCount()) {
                    p = buf.end();
                } else {
                    const l: u32 = @intCast(target);
                    p = .{ .line = l, .ch = @min(p.ch, buf.lineChars(l)) };
                }
            } else return error.BadIndex;
        } else {
            var w = word(s, &i);
            var disp = false;
            if (isSubmodifier(w)) {
                disp = isDisplay(w);
                w = word(s, &i);
            } else if (std.mem.startsWith(u8, w, "display") and w.len > 7) {
                // `displaylinestart` is `display linestart`.
                disp = true;
                w = w[7..];
            }
            if (disp and c.display != null and (prefixOf(w, "linestart", 5) or prefixOf(w, "lineend", 5))) {
                // The end of a view with `-endline` is the start of a line that
                // the view does not show: it stays.
                if (p.line < buf.lineCount() or buf.stop == null) p = c.display.?(c.ptr, if (prefixOf(w, "linestart", 5)) .linestart else .lineend, p, 0);
            } else if (prefixOf(w, "linestart", 5)) {
                if (p.line < buf.lineCount()) p.ch = 0;
            } else if (prefixOf(w, "lineend", 5)) {
                if (p.line < buf.lineCount()) p.ch = buf.lineChars(p.line);
            } else if (prefixOf(w, "wordstart", 5)) {
                p = wordStart(buf, p);
            } else if (prefixOf(w, "wordend", 5)) {
                p = wordEnd(buf, p);
            } else return error.BadIndex;
        }
    }
}

/// The character of an embedded window or image.
const embed_char = 0xFFFC;

/// The start of the word at `p`: the first character of the run of word
/// characters in its line, or the character itself when it is in no word.
/// As in Tk, an embed does not end a word, and the search at an embed
/// goes on with the character before it.
pub fn wordStart(buf: *const Buffer, p: Pos) Pos {
    if (p.line >= buf.lineCount()) return p;
    var q = p;
    var in_word = false;
    while (true) {
        const c = buf.charAt(q);
        if (c != embed_char) {
            if (!isWordChar(c)) {
                if (in_word) q.ch += 1;
                return q;
            }
            in_word = true;
        }
        if (q.ch == 0) return q;
        q.ch -= 1;
    }
}

/// The position after the word at `p`, or the next character at a
/// character of no word. As in Tk, an embed does not end a word.
pub fn wordEnd(buf: *const Buffer, p: Pos) Pos {
    if (p.line >= buf.lineCount()) return p;
    var q = p;
    var in_word = false;
    while (true) : (q.ch += 1) {
        const c = buf.charAt(q);
        if (c == embed_char) continue;
        if (!isWordChar(c)) return if (in_word) q else buf.forward(q, 1);
        in_word = true;
    }
}

/// The text of a position: `line.char` with the line from 1, in the view
/// of the peer.
pub fn format(out: []u8, buf: *const Buffer, p: Pos) []const u8 {
    return std.fmt.bufPrint(out, "{d}.{d}", .{ @as(i64, p.line) - buf.first + 1, p.ch }) catch unreachable;
}

const t = std.testing;

fn noName(_: *anyopaque, _: []const u8) Error!?Pos {
    return null;
}

fn origin(_: *anyopaque, _: i64, _: i64) Pos {
    return .{};
}

test "textw index: the forms and the modifiers of wish" {
    var b = try Buffer.init(t.allocator);
    defer b.deinit();
    _ = try b.insert(.{}, "hello wo_rld\nab\u{e9}cd ef\nx");
    var dummy: u8 = 0;
    const c: Ctx = .{ .buf = &b, .ptr = &dummy, .named = noName, .at = origin };
    // The expected texts are from wish 8.6.16.
    const cases = [_][2][]const u8{
        .{ "end", "4.0" },                 .{ "e", "4.0" },                      .{ "0.5", "1.0" },
        .{ "-3.2", "1.0" },                .{ "1.100", "1.12" },                 .{ "1.end", "1.12" },
        .{ "9.0", "4.0" },                 .{ "2.3+2c", "2.5" },                 .{ "2.3 + 2 chars", "2.5" },
        .{ "2.3-10c", "1.6" },             .{ "1.0+5l", "4.0" },                 .{ "1.2 linee", "1.12" },
        .{ "1.2 words", "1.0" },           .{ "1.2 worde", "1.5" },              .{ "1.7 wordend", "1.12" },
        .{ "1.8 wordstart", "1.6" },       .{ "2.0 wordend", "2.5" },            .{ "2.5 wordstart", "2.5" },
        .{ "1.end wordstart", "1.12" },    .{ "1.12 wordend", "2.0" },           .{ "1.4 - 2 l", "1.4" },
        .{ "3.0-1l", "2.0" },              .{ "0x2.0", "2.0" },                  .{ "1.0++2c", "1.2" },
        .{ "1.2 +3 c", "1.5" },            .{ "1.2 + 3 d c", "1.5" },            .{ "1.2 + 3 any lines", "4.0" },
        .{ "1.0+-3c", "1.0" },             .{ "1.0 + 3 cha", "1.3" },            .{ "1.1+1char", "1.2" },
        .{ "2.3 +2 displaychars", "2.5" }, .{ "2.3 displaylinestart", "2.0" },   .{ "1.-3", "1.0" },
        .{ "end lineend", "4.0" },         .{ "1.0 lineend wordstart", "1.12" }, .{ "1.0 +2c lineend", "1.12" },
        .{ "2.0-1c", "1.12" },
    };
    var buf: [32]u8 = undefined;
    for (cases) |k| {
        const p = parse(c, k[0]) catch |e| {
            std.debug.print("{s}: {}\n", .{ k[0], e });
            return e;
        };
        try t.expectEqualStrings(k[1], format(&buf, c.buf, p));
    }
    const bad = [_][]const u8{ "ends", " 1.2", "1.2junk", "1.2 +3", "1.2 + 3c junk", "1.2 +3 dl", "1.2 lin", "+2.0", "2.0x", "", "1.", ".1", "1.0 +", "1.2c", "1.x", "foo", "1.0 + x c", "1.0 +3 x", "1.1 +1charsxx" };
    for (bad) |k| try t.expectError(error.BadIndex, parse(c, k));
}
