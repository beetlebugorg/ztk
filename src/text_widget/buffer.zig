//! The buffer of the `text` widget: an array of lines, and the marks.
//!
//! Each line is its own byte array in UTF-8, without its newline, with a
//! count of its characters. The text of the buffer is the lines joined
//! with newlines, and a last newline. Line k of the array is line k+1 of
//! a Tk index, and the position after the last newline is `end`: the
//! line `lines.len` at character 0. A position is a line and a count of
//! characters, so `line.char` indexes need no search of the text.
//!
//! An insert splits one line at the position and puts the new lines into
//! the array. A delete joins the first and the last line of the range
//! and frees the lines between them. The array is a gap buffer (`Lines`):
//! the free records are one run at the place of the last edit, so an
//! edit moves the records between that place and its own place, and
//! edits near each other move few records. With one array of records
//! and no gap, each insert at the first line moved the records of each
//! later line. A line of ASCII text maps a character to a byte with no
//! scan.
//!
//! A mark is a position with a gravity. An insert at a mark moves the
//! mark to the end of the new text when its gravity is right. A delete
//! moves each mark in the range to the start of the range. Each mark has
//! a key, and marks at one position are in the order of their keys, as
//! the segments of Tk are: a mark that is set comes before the other
//! marks at its position, and the marks that a delete moves come after
//! the marks at the start of the range, in their order. An edit also moves the ranges of the tags of
//! `tags.zig`.
//!
//! The peers of a text (`peer create`) share one buffer, and each peer
//! has its own `insert`, `current`, and `sel`. The buffer holds those of
//! one peer; each other peer keeps them in a `Parked`, and an edit
//! moves the marks and the ranges of each `Parked` as it moves the others.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tseg = @import("ztcl").text;

/// A position: the line from 0 and the count of characters before it in
/// the line.
pub const Pos = struct {
    line: u32 = 0,
    ch: u32 = 0,

    pub fn order(a: Pos, b: Pos) std.math.Order {
        if (a.line != b.line) return std.math.order(a.line, b.line);
        return std.math.order(a.ch, b.ch);
    }

    pub fn lt(a: Pos, b: Pos) bool {
        return a.order(b) == .lt;
    }

    pub fn eql(a: Pos, b: Pos) bool {
        return a.line == b.line and a.ch == b.ch;
    }
};

pub const Line = struct {
    bytes: std.ArrayListUnmanaged(u8) = .empty,
    chars: u32 = 0,

    fn ascii(l: *const Line) bool {
        return l.bytes.items.len == l.chars;
    }
};

/// The line records as a gap buffer: `buf` has the records before the
/// gap, the gap of `gap_len` free records at `gap`, and the records
/// after it. Line `i` is `buf[i]` before the gap and `buf[i + gap_len]`
/// after it. A pointer from `at` is valid until the next insert or
/// remove.
pub const Lines = struct {
    buf: []Line = &.{},
    gap: usize = 0,
    gap_len: usize = 0,

    pub fn len(l: *const Lines) usize {
        return l.buf.len - l.gap_len;
    }

    pub fn at(l: *const Lines, i: usize) *Line {
        return &l.buf[if (i < l.gap) i else i + l.gap_len];
    }

    pub fn deinit(l: *Lines, gpa: std.mem.Allocator) void {
        gpa.free(l.buf);
        l.* = .{};
    }

    /// Moves the gap to line `to`: the records between the old and the
    /// new place go to the other side.
    fn moveGap(l: *Lines, to: usize) void {
        if (to < l.gap) {
            std.mem.copyBackwards(Line, l.buf[to + l.gap_len .. l.gap + l.gap_len], l.buf[to..l.gap]);
        } else if (to > l.gap) {
            std.mem.copyForwards(Line, l.buf[l.gap..to], l.buf[l.gap + l.gap_len .. to + l.gap_len]);
        }
        l.gap = to;
    }

    /// Puts `new` before line `i`. With no room in the gap, the buffer
    /// grows to more than two times its size, with the gap at `i`.
    pub fn insertSlice(l: *Lines, gpa: std.mem.Allocator, i: usize, new: []const Line) !void {
        if (new.len > l.gap_len) {
            const count = l.len();
            const size = @max(16, (count + new.len) * 2);
            const buf = try gpa.alloc(Line, size);
            const after = count - i;
            for (0..i) |k| buf[k] = l.at(k).*;
            for (0..after) |k| buf[size - after + k] = l.at(i + k).*;
            gpa.free(l.buf);
            l.buf = buf;
            l.gap = i;
            l.gap_len = size - count;
        } else l.moveGap(i);
        @memcpy(l.buf[l.gap..][0..new.len], new);
        l.gap += new.len;
        l.gap_len -= new.len;
    }

    /// Takes `count` lines from line `i` out. The caller freed their
    /// text.
    pub fn remove(l: *Lines, i: usize, count: usize) void {
        l.moveGap(i);
        l.gap_len += count;
    }
};

pub const Gravity = enum { left, right };

pub const Mark = struct {
    pos: Pos,
    gravity: Gravity = .right,
    /// The order at one position: the smaller key first.
    seq: i64 = 0,
};

/// The count of characters in UTF-8 text. A byte that does not start a
/// sequence counts as one character.
pub fn countChars(s: []const u8) u32 {
    // 32 bytes at a time: a byte starts a character unless it is a
    // continuation byte (10xxxxxx). A load of a large text counts each
    // line (ztk#2321).
    const L = 32;
    const V = @Vector(L, u8);
    var n: u32 = 0;
    var i: usize = 0;
    while (i + L <= s.len) : (i += L) {
        const v: V = s[i..][0..L].*;
        const cont = (v & @as(V, @splat(0xC0))) == @as(V, @splat(0x80));
        n += L - @as(u32, @popCount(@as(u32, @bitCast(cont))));
    }
    return n + countCharsScalar(s[i..]);
}

/// `countChars` one byte at a time, for the tail and the tests.
pub fn countCharsScalar(s: []const u8) u32 {
    var n: u32 = 0;
    for (s) |c| {
        if (c & 0xC0 != 0x80) n += 1;
    }
    return n;
}

test "buffer: countChars gives the count of the scalar loop on random text" {
    var prng = std.Random.DefaultPrng.init(2321);
    const r = prng.random();
    var buf: [700]u8 = undefined;
    var k: usize = 0;
    while (k < 2000) : (k += 1) {
        const len = r.uintLessThan(usize, buf.len + 1);
        for (buf[0..len]) |*c| c.* = switch (r.uintLessThan(u8, 4)) {
            0 => r.int(u8),
            1 => 0x80 | r.uintLessThan(u8, 0x40),
            2 => if (r.boolean()) '\n' else '\r',
            else => 'a' + r.uintLessThan(u8, 26),
        };
        // Each start in the buffer: the edges of the 32-byte blocks move.
        const start = r.uintLessThan(usize, @min(len, 33) + 1);
        const s = buf[@min(start, len)..len];
        try std.testing.expectEqual(countCharsScalar(s), countChars(s));
    }
}

/// The byte offset of character `ch` in UTF-8 text, or the length.
pub fn byteOf(s: []const u8, ch: u32) usize {
    var n: u32 = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] & 0xC0 != 0x80) {
            if (n == ch) return i;
            n += 1;
        }
    }
    return s.len;
}

/// The code point at byte `i` of UTF-8 text, or the byte for a bad sequence.
pub fn decodeAt(s: []const u8, i: usize) u21 {
    const n = std.unicode.utf8ByteSequenceLength(s[i]) catch return s[i];
    if (i + n > s.len) return s[i];
    return std.unicode.utf8Decode(s[i .. i + n]) catch s[i];
}

/// The `insert` and `current` marks and the ranges of `sel` of a peer
/// whose state is out of the buffer.
pub const Parked = struct {
    insert: Mark = .{ .pos = .{} },
    current: Mark = .{ .pos = .{} },
    sel: std.ArrayListUnmanaged(tags_mod.Range) = .empty,
    /// The lines of the peer (`-startline` and `-endline`), as in `Buffer`.
    first: u32 = 0,
    stop: ?u32 = null,
};

const tags_mod = @import("tags.zig");

pub const Buffer = struct {
    gpa: std.mem.Allocator,
    /// The parked states of the peers (`Parked`).
    parked: std.ArrayListUnmanaged(*Parked) = .empty,
    lines: Lines = .{},
    /// The marks in the order of their names: `insert` and `current`
    /// first, then the order of creation.
    marks: std.StringArrayHashMapUnmanaged(Mark) = .empty,
    /// The keys of the order of the marks: `mark set` gives a mark a key below
    /// each other key, so the mark comes first at its position, and a
    /// delete gives the marks that it moves keys above each other key.
    seq: i64 = 0,
    seq_hi: i64 = 0,
    tags: @import("tags.zig").TagSet = .{},
    /// The lines of the active peer: from line `first` to the line before
    /// `stop`, or to the last line with no `stop`. A position stays a
    /// position of the whole buffer; the functions of the view (`lineCount`,
    /// `start`, `end`, `clamp`, `forward`, `backward`, `get`) keep to these
    /// lines. An edit moves the lines of each peer as Tk moves the line of
    /// `-startline` and of `-endline`.
    first: u32 = 0,
    stop: ?u32 = null,

    pub fn init(gpa: std.mem.Allocator) !Buffer {
        var b: Buffer = .{ .gpa = gpa };
        try b.lines.insertSlice(gpa, 0, &.{.{}});
        try b.setMark("insert", .{}, null);
        try b.setMark("current", .{}, null);
        // `insert` comes before `current`, as in Tk.
        b.seq -= 1;
        b.marks.getPtr("insert").?.seq = b.seq;
        return b;
    }

    pub fn deinit(b: *Buffer) void {
        for (0..b.lines.len()) |i| b.lines.at(i).bytes.deinit(b.gpa);
        b.lines.deinit(b.gpa);
        for (b.marks.keys()) |k| b.gpa.free(k);
        b.marks.deinit(b.gpa);
        b.tags.deinit(b.gpa);
        b.parked.deinit(b.gpa);
    }

    /// The line after the last line of the view: the count of lines with
    /// text with no `stop`, without the empty line of `end`.
    pub fn lineCount(b: *const Buffer) u32 {
        return b.stop orelse b.total();
    }

    /// The count of lines with text in the whole buffer.
    pub fn total(b: *const Buffer) u32 {
        return @intCast(b.lines.len());
    }

    /// The first position of the view (`1.0`).
    pub fn start(b: *const Buffer) Pos {
        return .{ .line = b.first, .ch = 0 };
    }

    /// The position is in the view, `end` included.
    pub fn inView(b: *const Buffer, p: Pos) bool {
        return p.line >= b.first and p.line <= b.lineCount();
    }

    /// The position after the last newline.
    pub fn end(b: *const Buffer) Pos {
        return .{ .line = b.lineCount(), .ch = 0 };
    }

    /// The position of the last newline (`end - 1 chars`).
    pub fn last(b: *const Buffer) Pos {
        if (b.lineCount() <= b.first) return b.start();
        const n = b.lineCount() - 1;
        return .{ .line = n, .ch = b.lines.at(n).chars };
    }

    /// The count of characters in a line, without its newline. The line
    /// of `end` has none.
    pub fn lineChars(b: *const Buffer, line: u32) u32 {
        if (line >= b.total()) return 0;
        return b.lines.at(line).chars;
    }

    pub fn lineText(b: *const Buffer, line: u32) []const u8 {
        if (line >= b.total()) return "";
        return b.lines.at(line).bytes.items;
    }

    /// The byte offset of a position in its line.
    pub fn byteAt(b: *const Buffer, p: Pos) usize {
        if (p.line >= b.total()) return 0;
        const l = b.lines.at(p.line);
        if (l.ascii()) return @min(p.ch, l.chars);
        return byteOf(l.bytes.items, p.ch);
    }

    /// A position in the buffer: the line in range, and the character at
    /// most at the newline of its line.
    pub fn clamp(b: *const Buffer, p: Pos) Pos {
        if (p.line < b.first) return b.start();
        if (p.line >= b.lineCount()) return b.end();
        return .{ .line = p.line, .ch = @min(p.ch, b.lines.at(p.line).chars) };
    }

    /// The character at a position: a newline at the end of a line, and 0
    /// at `end`.
    pub fn charAt(b: *const Buffer, p: Pos) u21 {
        if (p.line >= b.lineCount()) return 0;
        const l = b.lines.at(p.line);
        if (p.ch >= l.chars) return '\n';
        const s = l.bytes.items;
        const i = if (l.ascii()) p.ch else byteOf(s, p.ch);
        return decodeAt(s, i);
    }

    /// The position `n` characters after `p`, at most `end`.
    pub fn forward(b: *const Buffer, p: Pos, n: u64) Pos {
        var pos = b.clamp(p);
        var left = n;
        while (left > 0) {
            if (pos.line >= b.lineCount()) return b.end();
            const room: u64 = b.lines.at(pos.line).chars - pos.ch;
            if (left <= room) {
                pos.ch += @intCast(left);
                return pos;
            }
            left -= room + 1;
            const down = pos.line + 1;
            pos = .{ .line = down, .ch = 0 };
        }
        return if (pos.line >= b.lineCount()) b.end() else pos;
    }

    /// The position `n` characters before `p`, at least 1.0.
    pub fn backward(b: *const Buffer, p: Pos, n: u64) Pos {
        var pos = b.clamp(p);
        var left = n;
        while (left > 0) {
            if (left <= pos.ch) {
                pos.ch -= @intCast(left);
                return pos;
            }
            if (pos.line <= b.first) return b.start();
            left -= pos.ch + 1;
            const up = pos.line - 1;
            pos = .{ .line = up, .ch = b.lines.at(up).chars };
        }
        return pos;
    }

    /// The position after the grapheme cluster at `p` (UAX #29). The
    /// newline at the end of a line is a cluster of its own.
    pub fn nextCluster(b: *const Buffer, p: Pos) Pos {
        const pos = b.clamp(p);
        if (pos.line >= b.lineCount()) return b.end();
        const l = b.lines.at(pos.line);
        if (pos.ch >= l.chars or l.ascii()) return b.forward(pos, 1);
        const s = l.bytes.items;
        const e = tseg.graphemeEnd(s, byteOf(s, pos.ch));
        return .{ .line = pos.line, .ch = countChars(s[0..e]) };
    }

    /// The start of the grapheme cluster before `p`, at least 1.0.
    pub fn prevCluster(b: *const Buffer, p: Pos) Pos {
        const pos = b.clamp(p);
        if (pos.line >= b.lineCount() or pos.ch == 0) return b.backward(pos, 1);
        const l = b.lines.at(pos.line);
        if (l.ascii()) return b.backward(pos, 1);
        const s = l.bytes.items;
        const from = tseg.graphemeBefore(s, byteOf(s, pos.ch));
        return .{ .line = pos.line, .ch = countChars(s[0..from]) };
    }

    /// The word segment of UAX #29 at `p`, in its line, as [a, z).
    pub fn wordSegment(b: *const Buffer, p: Pos) [2]Pos {
        const pos = b.clamp(p);
        if (pos.line >= b.lineCount() or pos.ch >= b.lines.at(pos.line).chars) return .{ pos, b.forward(pos, 1) };
        const s = b.lines.at(pos.line).bytes.items;
        const r = tseg.wordAt(s, byteOf(s, pos.ch));
        return .{ .{ .line = pos.line, .ch = countChars(s[0..r[0]]) }, .{ .line = pos.line, .ch = countChars(s[0..r[1]]) } };
    }

    /// The count of characters from `a` to `b`, with `a` before `b`.
    pub fn charsBetween(b: *const Buffer, a: Pos, z: Pos) u64 {
        if (a.line == z.line) return z.ch - a.ch;
        var n: u64 = b.lineChars(a.line) - a.ch + 1;
        var l = a.line + 1;
        while (l < z.line) : (l += 1) n += b.lines.at(l).chars + 1;
        return n + z.ch;
    }

    /// Appends the text from `a` to `z` to `out`.
    pub fn get(b: *const Buffer, a: Pos, z: Pos, out: *std.ArrayList(u8), gpa: std.mem.Allocator) !void {
        var p = a;
        while (p.lt(z)) {
            if (p.line >= b.lineCount()) return;
            const s = b.lines.at(p.line).bytes.items;
            const from = b.byteAt(p);
            if (p.line == z.line) {
                try out.appendSlice(gpa, s[from..b.byteAt(z)]);
                return;
            }
            try out.appendSlice(gpa, s[from..]);
            try out.append(gpa, '\n');
            p = .{ .line = p.line + 1, .ch = 0 };
        }
    }

    /// Inserts text at a position before `end` and gives the position
    /// after the new text. The marks move by their gravity.
    pub fn insert(b: *Buffer, at: Pos, text: []const u8) !Pos {
        const gpa = b.gpa;
        // A position of the whole buffer: an undo can edit out of the view.
        const p: Pos = if (at.line >= b.total()) .{ .line = b.total() - 1, .ch = b.lines.at(b.total() - 1).chars } else .{ .line = at.line, .ch = @min(at.ch, b.lines.at(at.line).chars) };
        const nl = std.mem.count(u8, text, "\n");
        const first = b.lines.at(p.line);
        const split = b.byteAt(p);
        var end_pos: Pos = undefined;
        if (nl == 0) {
            try first.bytes.insertSlice(gpa, split, text);
            const n = countChars(text);
            first.chars += n;
            end_pos = .{ .line = p.line, .ch = p.ch + n };
        } else {
            // The new lines: the pieces after the first newline, and the
            // tail of the split line on the last one.
            var fresh = try gpa.alloc(Line, nl);
            defer gpa.free(fresh);
            var made: usize = 0;
            errdefer for (fresh[0..made]) |*l| l.bytes.deinit(gpa);
            var pieces = std.mem.splitScalar(u8, text, '\n');
            const head = pieces.next().?;
            while (pieces.next()) |piece| : (made += 1) {
                fresh[made] = .{};
                // The size of the line, with the tail of the split line on
                // the last one: one allocation for each line.
                const extra = if (made + 1 == nl) first.bytes.items.len - split else 0;
                try fresh[made].bytes.ensureTotalCapacityPrecise(gpa, piece.len + extra);
                fresh[made].bytes.appendSliceAssumeCapacity(piece);
                fresh[made].chars = countChars(piece);
            }
            const lastl = &fresh[nl - 1];
            const last_ch = lastl.chars;
            const tail = first.bytes.items[split..];
            try lastl.bytes.appendSlice(gpa, tail);
            lastl.chars += countChars(tail);
            try b.lines.insertSlice(gpa, p.line + 1, fresh);
            const f = b.lines.at(p.line);
            f.bytes.shrinkRetainingCapacity(split);
            try f.bytes.appendSlice(gpa, head);
            f.chars = p.ch + countChars(head);
            end_pos = .{ .line = p.line + @as(u32, @intCast(nl)), .ch = last_ch };
        }
        b.moveMarksInsert(p, end_pos);
        moveLinesInsert(&b.first, &b.stop, p, end_pos);
        for (b.parked.items) |k| moveLinesInsert(&k.first, &k.stop, p, end_pos);
        b.tags.onInsert(p, end_pos);
        return end_pos;
    }

    /// Moves the marks for an insert at `p` that ends at `e`.
    fn moveMarksInsert(b: *Buffer, p: Pos, e: Pos) void {
        for (b.marks.values()) |*m| markInsert(m, p, e);
        for (b.parked.items) |k| {
            markInsert(&k.insert, p, e);
            markInsert(&k.current, p, e);
            tags_mod.rangesInsert(&k.sel, p, e);
        }
    }

    fn markInsert(m: *Mark, p: Pos, e: Pos) void {
        const o = m.pos.order(p);
        if (o == .lt or (o == .eq and m.gravity == .left)) return;
        m.pos = shiftInsert(m.pos, p, e);
    }

    /// Deletes the text from `a` to `z`, with `z` at most the last
    /// newline. The marks in the range go to `a`.
    pub fn delete(b: *Buffer, a: Pos, z: Pos) void {
        if (!a.lt(z)) return;
        const gpa = b.gpa;
        const fb = b.byteAt(a);
        const zb = b.byteAt(z);
        if (a.line == z.line) {
            const l = b.lines.at(a.line);
            l.bytes.replaceRangeAssumeCapacity(fb, zb - fb, "");
            l.chars -= z.ch - a.ch;
        } else {
            const zl = b.lines.at(z.line);
            const tail = zl.bytes.items[zb..];
            const f = b.lines.at(a.line);
            f.bytes.shrinkRetainingCapacity(fb);
            // A join needs room in the first line. An allocation failure
            // keeps the head and drops the tail, and the lines still match.
            f.bytes.appendSlice(gpa, tail) catch {};
            f.chars = a.ch + countChars(f.bytes.items[fb..]);
            for (a.line + 1..z.line + 1) |i| b.lines.at(i).bytes.deinit(gpa);
            b.lines.remove(a.line + 1, z.line - a.line);
        }
        b.orderMoved(a, z);
        for (b.marks.values()) |*m| m.pos = shiftDelete(m.pos, a, z);
        b.tags.onDelete(a, z);
        for (b.parked.items) |k| {
            k.insert.pos = shiftDelete(k.insert.pos, a, z);
            k.current.pos = shiftDelete(k.current.pos, a, z);
            tags_mod.rangesDelete(&k.sel, a, z);
            moveLinesDelete(&k.first, &k.stop, a, z);
        }
        moveLinesDelete(&b.first, &b.stop, a, z);
    }

    /// Gives the marks in `(a, z]`, which a delete of `a` to `z` moves to
    /// `a`, keys after the marks at `a`, in their order.
    fn orderMoved(b: *Buffer, a: Pos, z: Pos) void {
        const base = b.seq_hi;
        while (true) {
            var best: ?*Mark = null;
            for (b.marks.values()) |*m| {
                if (!a.lt(m.pos) or z.lt(m.pos) or m.seq > base) continue;
                if (best == null or markLess(m.*, best.?.*)) best = m;
            }
            const m = best orelse return;
            b.seq_hi += 1;
            m.seq = b.seq_hi;
        }
    }

    pub fn getMark(b: *const Buffer, name: []const u8) ?Mark {
        return b.marks.get(name);
    }

    /// Sets a mark to a position. A new mark has right gravity, or the
    /// gravity given.
    pub fn setMark(b: *Buffer, name: []const u8, p: Pos, gravity: ?Gravity) !void {
        const gop = try b.marks.getOrPut(b.gpa, name);
        if (!gop.found_existing) {
            gop.key_ptr.* = b.gpa.dupe(u8, name) catch |e| {
                b.marks.swapRemoveAt(gop.index);
                return e;
            };
            gop.value_ptr.* = .{ .pos = p };
        }
        b.seq -= 1;
        gop.value_ptr.pos = p;
        gop.value_ptr.seq = b.seq;
        if (gravity) |g| gop.value_ptr.gravity = g;
    }

    /// Removes a mark. `insert` and `current` stay.
    pub fn unsetMark(b: *Buffer, name: []const u8) void {
        if (std.mem.eql(u8, name, "insert") or std.mem.eql(u8, name, "current")) return;
        const i = b.marks.getIndex(name) orelse return;
        const key = b.marks.keys()[i];
        b.marks.orderedRemoveAt(i);
        b.gpa.free(key);
    }

    /// The name of the first mark after the mark `after` (by position and
    /// key), or the first mark at or after the position `at`.
    pub fn nextMark(b: *const Buffer, at: Pos, after: ?Mark) ?[]const u8 {
        var best: ?usize = null;
        for (b.marks.values(), 0..) |m, i| {
            if (after) |x| {
                if (!markLess(x, m)) continue;
            } else if (m.pos.lt(at)) continue;
            if (best == null or markLess(m, b.marks.values()[best.?])) best = i;
        }
        return if (best) |i| b.marks.keys()[i] else null;
    }

    /// The name of the last mark before the mark `before`, or the last
    /// mark before the position `at`.
    pub fn prevMark(b: *const Buffer, at: Pos, before: ?Mark) ?[]const u8 {
        var best: ?usize = null;
        for (b.marks.values(), 0..) |m, i| {
            if (before) |x| {
                if (!markLess(m, x)) continue;
            } else if (!m.pos.lt(at)) continue;
            if (best == null or markLess(b.marks.values()[best.?], m)) best = i;
        }
        return if (best) |i| b.marks.keys()[i] else null;
    }
};

fn markLess(a: Mark, b: Mark) bool {
    const o = a.pos.order(b.pos);
    return o == .lt or (o == .eq and a.seq < b.seq);
}

/// The lines of a peer after an insert from `p` to `e`: a line after the
/// line of `p` moves down. The new lines of an insert in the line itself
/// come after it.
fn moveLinesInsert(first: *u32, stop: *?u32, p: Pos, e: Pos) void {
    const n = e.line - p.line;
    if (p.line < first.*) first.* += n;
    if (stop.*) |*l| if (p.line < l.*) {
        l.* += n;
    };
}

/// The lines of a peer after a delete from `a` to `z`: a line of the
/// delete goes to the line of `a` (text.test 32.4).
fn moveLinesDelete(first: *u32, stop: *?u32, a: Pos, z: Pos) void {
    first.* = lineDelete(first.*, a, z);
    if (stop.*) |*l| l.* = lineDelete(l.*, a, z);
}

fn lineDelete(l: u32, a: Pos, z: Pos) u32 {
    if (l <= a.line) return l;
    if (l <= z.line) return a.line;
    return l - (z.line - a.line);
}

/// A position at or after `p` after an insert from `p` to `e`.
pub fn shiftInsert(q: Pos, p: Pos, e: Pos) Pos {
    if (q.line == p.line) return .{ .line = e.line, .ch = e.ch + (q.ch - p.ch) };
    return .{ .line = q.line + (e.line - p.line), .ch = q.ch };
}

/// A position after a delete from `a` to `z`.
pub fn shiftDelete(q: Pos, a: Pos, z: Pos) Pos {
    if (!a.lt(q)) return q;
    if (!z.lt(q)) return a;
    if (q.line == z.line) return .{ .line = a.line, .ch = a.ch + (q.ch - z.ch) };
    return .{ .line = q.line - (z.line - a.line), .ch = q.ch };
}

const t = std.testing;

fn allText(b: *const Buffer) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try b.get(.{}, b.end(), &out, t.allocator);
    return out.toOwnedSlice(t.allocator);
}

test "textw buffer: insert, delete, and the marks" {
    var b = try Buffer.init(t.allocator);
    defer b.deinit();
    const e = try b.insert(.{}, "hello\nw\u{e9}rld\nx");
    try t.expectEqual(Pos{ .line = 2, .ch = 1 }, e);
    try t.expectEqual(@as(u32, 3), b.lineCount());
    try t.expectEqual(@as(u32, 5), b.lineChars(1));
    try t.expectEqual(@as(u21, 0xe9), b.charAt(.{ .line = 1, .ch = 1 }));
    try t.expectEqual(Pos{ .line = 2, .ch = 1 }, b.getMark("insert").?.pos);
    try b.setMark("l", .{ .line = 1, .ch = 2 }, .left);
    try b.setMark("r", .{ .line = 1, .ch = 2 }, null);
    _ = try b.insert(.{ .line = 1, .ch = 2 }, "AB\nC");
    try t.expectEqual(Pos{ .line = 1, .ch = 2 }, b.getMark("l").?.pos);
    try t.expectEqual(Pos{ .line = 2, .ch = 1 }, b.getMark("r").?.pos);
    {
        const s = try allText(&b);
        defer t.allocator.free(s);
        try t.expectEqualStrings("hello\nw\u{e9}AB\nCrld\nx\n", s);
    }
    b.delete(.{ .line = 0, .ch = 3 }, .{ .line = 2, .ch = 1 });
    {
        const s = try allText(&b);
        defer t.allocator.free(s);
        try t.expectEqualStrings("helrld\nx\n", s);
    }
    try t.expectEqual(Pos{ .line = 0, .ch = 3 }, b.getMark("r").?.pos);
    try t.expectEqual(Pos{ .line = 1, .ch = 1 }, b.getMark("insert").?.pos);
    try t.expectEqual(Pos{ .line = 1, .ch = 0 }, b.forward(.{ .line = 0, .ch = 4 }, 3));
    try t.expectEqual(Pos{ .line = 0, .ch = 5 }, b.backward(.{ .line = 1, .ch = 0 }, 2));
    try t.expectEqual(b.end(), b.forward(.{}, 100));
    try t.expectEqual(@as(u64, 9), b.charsBetween(.{}, b.end()));
    try t.expectEqualStrings("l", b.nextMark(.{}, null).?);
    try t.expectEqualStrings("r", b.nextMark(.{}, b.getMark("l").?).?);
}

test "buffer: the lines as a gap buffer keep their order" {
    const gpa = std.testing.allocator;
    var lines: Lines = .{};
    defer lines.deinit(gpa);
    // The same inserts and removes on a plain list of numbers. `chars`
    // of a line is its number.
    var want: std.ArrayListUnmanaged(u32) = .empty;
    defer want.deinit(gpa);
    var prng = std.Random.DefaultPrng.init(409);
    const r = prng.random();
    var next: u32 = 0;
    var step: usize = 0;
    while (step < 3000) : (step += 1) {
        if (want.items.len == 0 or r.uintLessThan(u8, 3) != 0) {
            const at = r.uintAtMost(usize, want.items.len);
            const n = 1 + r.uintLessThan(usize, 5);
            var new: [5]Line = undefined;
            for (new[0..n]) |*l| {
                l.* = .{ .chars = next };
                try want.insert(gpa, at + (l - &new[0]), next);
                next += 1;
            }
            try lines.insertSlice(gpa, at, new[0..n]);
        } else {
            const at = r.uintLessThan(usize, want.items.len);
            const n = 1 + r.uintLessThan(usize, @min(7, want.items.len - at));
            want.replaceRangeAssumeCapacity(at, n, &.{});
            lines.remove(at, n);
        }
        try std.testing.expectEqual(want.items.len, lines.len());
        for (want.items, 0..) |w, i| try std.testing.expectEqual(w, lines.at(i).chars);
    }
}

test "buffer: inserts at the first line and deletes of the first line" {
    var b = try Buffer.init(std.testing.allocator);
    defer b.deinit();
    var text: [16]u8 = undefined;
    var i: u32 = 0;
    while (i < 500) : (i += 1) {
        _ = try b.insert(.{}, try std.fmt.bufPrint(&text, "line {d}\n", .{i}));
    }
    // 500 lines and the empty line of `end`.
    try std.testing.expectEqual(@as(u32, 501), b.lineCount());
    try std.testing.expectEqualStrings("line 499", b.lineText(0));
    try std.testing.expectEqualStrings("line 0", b.lineText(499));
    try std.testing.expectEqualStrings("", b.lineText(500));
    // An insert in the middle and at the end, then deletes of the first
    // line.
    _ = try b.insert(.{ .line = 250, .ch = 0 }, "middle\n");
    _ = try b.insert(.{ .line = b.lineCount() - 1, .ch = 0 }, "last");
    try std.testing.expectEqualStrings("middle", b.lineText(250));
    try std.testing.expectEqualStrings("line 249", b.lineText(251));
    try std.testing.expectEqualStrings("last", b.lineText(501));
    i = 0;
    while (i < 400) : (i += 1) b.delete(.{}, .{ .line = 1, .ch = 0 });
    try std.testing.expectEqual(@as(u32, 102), b.lineCount());
    try std.testing.expectEqualStrings("line 100", b.lineText(0));
    try std.testing.expectEqualStrings("line 0", b.lineText(100));
    try std.testing.expectEqualStrings("last", b.lineText(101));
}
