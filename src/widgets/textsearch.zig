//! The subcommands `search` and `dump` of the `text` widget.
//!
//! `search` copies the searchable characters from 1.0 to `end` into one
//! string, with the index of each byte, so a pattern with a newline
//! matches over the end of a line. An embed is not searchable, and an
//! elided character is not searchable unless `-elide` is given, so a
//! match can hold them, and its count counts them. An exact pattern is a substring search, with
//! ASCII case folding for `-nocase`. A regular expression goes through
//! the regex engine of ztcl with `^` and `$` at each line, and with `.`
//! stopped at a newline unless `-nolinestop` is given. A search with no
//! stop index wraps around the end (or the start, for `-backwards`).
//!
//! A forward search looks for the next match from the end of the last
//! one, and an empty match at that end does not count. A backward search
//! finds the match at each start in its range, drops each match that
//! another one encloses, and gives the last start; with `-all`, it then
//! gives each earlier match that ends at or before the start of the one
//! after it. With `-overlap`, the search finds the
//! match at each start and drops a match that an earlier match encloses,
//! but not one on the last line of an earlier match from another line.
//!
//! `dump` walks the lines of the range. At each position it gives the
//! tags that end there, the tags that start there, and the marks there,
//! and then the text up to the next of these positions or the end of
//! the line, with the newline.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const buffer = @import("../text_widget/buffer.zig");
const index = @import("../text_widget/index.zig");
const text = @import("text.zig");
const textembed = @import("textembed.zig");
const Widget = widget.Widget;
const Value = ztcl.Value;
const Pos = buffer.Pos;

const switch_names = [_][]const u8{ "--", "-all", "-backwards", "-count", "-elide", "-exact", "-forwards", "-nocase", "-nolinestop", "-overlap", "-regexp", "-strictlimits" };

/// The searchable text: the characters from the first line of the view
/// to `end`, with no embed and, unless `-elide` is given, no elided
/// character. `pos[b]` is the index of the character at byte `b`, and
/// `pos[s.len]` is `end`.
const Flat = struct {
    s: []const u8,
    pos: []Pos,

    fn make(w: *Widget, a: std.mem.Allocator, with_elided: bool) !Flat {
        const d = text.data(w);
        const any_elide = !with_elided and d.buf.tags.anyElide();
        var s: std.ArrayList(u8) = .empty;
        var pos: std.ArrayList(Pos) = .empty;
        const n = d.buf.lineCount();
        var l: u32 = d.buf.first;
        while (l < n) : (l += 1) {
            const line = d.buf.lineText(l);
            var b: usize = 0;
            var ch: u32 = 0;
            while (b <= line.len) : (ch += 1) {
                const p: Pos = .{ .line = l, .ch = ch };
                const len: usize = if (b == line.len) 1 else std.unicode.utf8ByteSequenceLength(line[b]) catch 1;
                const bytes = if (b == line.len) "\n" else line[b..@min(b + len, line.len)];
                b += len;
                if (bytes.len == 3 and buffer.decodeAt(bytes, 0) == textembed.codepoint) continue;
                if (any_elide and d.buf.tags.elided(p)) continue;
                try s.appendSlice(a, bytes);
                for (bytes) |_| try pos.append(a, p);
            }
        }
        try pos.append(a, .{ .line = n, .ch = 0 });
        return .{ .s = s.items, .pos = pos.items };
    }

    /// The first byte at or after the index `p`.
    fn byteOf(f: Flat, p: Pos) usize {
        var lo: usize = 0;
        var hi: usize = f.s.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (f.pos[mid].lt(p)) lo = mid + 1 else hi = mid;
        }
        return lo;
    }

    /// The index after the last character before byte `b`.
    fn endOf(f: Flat, w: *Widget, lo: usize, b: usize) Pos {
        if (b <= lo) return f.pos[lo];
        var k = b - 1;
        while (k > lo and f.s[k] & 0xC0 == 0x80) k -= 1;
        return text.data(w).buf.forward(f.pos[k], 1);
    }

    fn charLen(f: Flat, b: usize) usize {
        if (b >= f.s.len) return 1;
        return std.unicode.utf8ByteSequenceLength(f.s[b]) catch 1;
    }
};

const Match = struct { lo: usize, hi: usize };

const Finder = struct {
    it: *ztcl.Interp,
    f: Flat,
    hay: []const u8,
    pat: []const u8,
    re: ?*ztcl.regex.Regex,

    /// The first match that starts in `[at, to)`.
    fn next(x: *const Finder, m: *?ztcl.regex.Matcher, at: usize, to: usize) ztcl.Error!?Match {
        if (at >= to) return null;
        if (x.re) |r| {
            if (m.* == null) m.* = try ztcl.regex.Matcher.init(x.it, r, x.hay);
            if (!try m.*.?.search(at)) return null;
            const lo = m.*.?.caps[0].?;
            if (lo >= to) return null;
            return try x.byLines(r, .{ .lo = lo, .hi = m.*.?.caps[1].? });
        }
        const k = std.mem.indexOfPos(u8, x.hay, at, x.pat) orelse return null;
        if (k >= to) return null;
        return .{ .lo = k, .hi = k + x.pat.len };
    }

    /// The count of lines that `byLines` tries one by one.
    const sure = 64;

    /// The match that Tk gives in place of `full`, the match in the whole
    /// text. Tk matches a line alone, and adds the next line only when
    /// nothing matches or when the match ends at the end of the line. Then
    /// it adds lines until one line more makes the match no longer, and the
    /// match before did not end at the end of its last line. So
    /// `(?s)a.*b` stops in the line of its `a` when a `b` is there.
    ///
    /// Each line more is one more match from the start, so a match over
    /// many lines costs their square. After `sure` lines with the same
    /// result, the steps double: a pattern that takes that many lines one
    /// by one takes the lines between too.
    fn byLines(x: *const Finder, r: *ztcl.regex.Regex, full: Match) ztcl.Error!Match {
        const first = std.mem.indexOfScalarPos(u8, x.hay, full.lo, '\n') orelse return full;
        if (full.hi <= first + 1) return full;
        var ends: std.ArrayList(usize) = .empty;
        const a = x.it.alloc();
        try ends.append(a, first + 1);
        while (ends.getLast() < x.hay.len) {
            const nl = std.mem.indexOfScalarPos(u8, x.hay, ends.getLast(), '\n') orelse x.hay.len - 1;
            try ends.append(a, nl + 1);
            // No match is longer than `full`, and one line more shows it.
            if (nl + 1 > full.hi) break;
        }
        const e = ends.items;
        const start = if (std.mem.lastIndexOfScalar(u8, x.hay[0..full.lo], '\n')) |i| i + 1 else 0;
        const l: Lines = .{ .x = x, .r = r, .start = start, .at = full.lo, .ends = e };
        // `k` is the last line of the part, and `m` is its match.
        var k: usize = 0;
        var m = try l.match(0) orelse blk: {
            // The part grows by a line to `sure` lines. After that, a
            // binary search finds the first part with a match.
            var lo: usize = 0;
            var hi: usize = 1;
            while (hi < e.len and try l.match(hi) == null) {
                lo = hi;
                hi += if (hi < sure) 1 else hi;
            }
            if (hi >= e.len) hi = e.len - 1;
            while (lo + 1 < hi) {
                const mid = (lo + hi) / 2;
                if (try l.match(mid) == null) lo = mid else hi = mid;
            }
            k = hi;
            break :blk try l.match(hi) orelse return full;
        };
        if (k == 0 and m.hi < e[0]) return m;
        // The lines in a row that the match took to their end.
        var taken: usize = 0;
        while (k + 1 < e.len) {
            var step = if (taken < sure) 1 else @min(taken, e.len - 1 - k);
            var next_m = try l.match(k + step);
            if (step > 1 and (next_m == null or next_m.?.lo != m.lo or next_m.?.hi != e[k + step])) {
                step = 1;
                taken = 0;
                next_m = try l.match(k + 1);
            }
            const n = next_m orelse break;
            if (n.lo != m.lo) break;
            const longer = n.hi > m.hi;
            const at_end = m.hi == e[k];
            k += step;
            m = n;
            taken = if (longer and n.hi == e[k]) taken + step else 0;
            if (!longer and !at_end) break;
        }
        return m;
    }

    /// The parts of the text that `byLines` matches: from the start of a
    /// line to the end of a line in `ends`.
    const Lines = struct {
        x: *const Finder,
        r: *ztcl.regex.Regex,
        start: usize,
        at: usize,
        ends: []const usize,

        /// The match in the part to the line `k`, with its start in the
        /// first line.
        fn match(l: Lines, k: usize) ztcl.Error!?Match {
            var m = try ztcl.regex.Matcher.init(l.x.it, l.r, l.x.hay[l.start..l.ends[k]]);
            if (!try m.search(l.at - l.start)) return null;
            const lo = l.start + m.caps[0].?;
            if (lo >= l.ends[0]) return null;
            return .{ .lo = lo, .hi = l.start + m.caps[1].? };
        }
    };

    /// The matches that start in `[from, to)`. With `each`, the match at
    /// each start, so matches overlap. Without it, the next search starts
    /// at the end of a match, and an empty match at the end of the last
    /// match does not count, but at the start of a line it does.
    fn scan(x: *const Finder, from: usize, to: usize, each: bool, out: *std.ArrayList(Match)) ztcl.Error!void {
        const a = x.it.alloc();
        var m: ?ztcl.regex.Matcher = null;
        var at = from;
        var prev_hi: ?usize = null;
        while (try x.next(&m, at, to)) |r| {
            if (!each and r.hi == r.lo and prev_hi != null and prev_hi.? == r.lo and x.hay[r.lo - 1] != '\n') {
                at = r.lo + x.f.charLen(r.lo);
                continue;
            }
            try out.append(a, r);
            at = if (each or r.hi == r.lo) r.lo + x.f.charLen(r.lo) else r.hi;
            prev_hi = if (r.hi > r.lo) r.hi else null;
        }
    }
};

/// Keeps the matches, in the order of the text, that no earlier match
/// encloses. With `overlap`, a match on the last line of an earlier match
/// from another line stays, as in Tk.
fn dropEnclosed(f: Flat, ms: *std.ArrayList(Match), overlap: bool) void {
    var k: usize = 0;
    for (ms.items) |m| {
        if (k > 0) {
            const p = ms.items[k - 1];
            const line = f.pos[m.lo].line;
            const stays = overlap and line != f.pos[p.lo].line and line == f.pos[@min(p.hi, f.s.len - 1)].line;
            if (!stays and p.lo <= m.lo and m.hi <= p.hi) continue;
        }
        ms.items[k] = m;
        k += 1;
    }
    ms.shrinkRetainingCapacity(k);
}

fn keepEndingBy(ms: *std.ArrayList(Match), limit: usize) void {
    var k: usize = 0;
    for (ms.items) |m| if (m.hi <= limit) {
        ms.items[k] = m;
        k += 1;
    };
    ms.shrinkRetainingCapacity(k);
}

/// The matches of a backward search in `[lo, hi)`, the last first. Of the
/// matches at each start, it keeps those that no other match encloses:
/// with `overlap`, all of them, and without it, each one that ends at or
/// before the start of the one after it.
fn backward(x: *const Finder, lo: usize, hi: usize, all: bool, overlap: bool, strict_end: ?usize, out: *std.ArrayList(Match)) ztcl.Error!void {
    const a = x.it.alloc();
    var c: std.ArrayList(Match) = .empty;
    try x.scan(lo, hi, true, &c);
    if (strict_end) |z| keepEndingBy(&c, z);
    dropEnclosed(x.f, &c, false);
    if (c.items.len == 0) return;
    if (!all) return out.append(a, c.items[c.items.len - 1]);
    if (overlap) {
        std.mem.reverse(Match, c.items);
        return out.appendSlice(a, c.items);
    }
    var limit: usize = std.math.maxInt(usize);
    var i = c.items.len;
    while (i > 0) {
        i -= 1;
        const m = c.items[i];
        if (m.hi > limit) continue;
        try out.append(a, m);
        limit = m.lo;
    }
}

pub fn cmdSearch(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    var i: usize = 2;
    var all = false;
    var back = false;
    var regexp = false;
    var nocase = false;
    var nolinestop = false;
    var overlap = false;
    var strict = false;
    var with_elided = false;
    var count_var: ?[]const u8 = null;
    while (i < argv.len) {
        const s = try it.str(argv[i]);
        if (s.len == 0 or s[0] != '-') break;
        const k = text.unique(&switch_names, s) orelse {
            var n: usize = 0;
            for (switch_names) |name| {
                if (std.mem.startsWith(u8, name, s)) n += 1;
            }
            return options.failCode(it, "TCL LOOKUP INDEX switch", s, "{s} switch \"{s}\": must be --, -all, -backwards, -count, -elide, -exact, -forwards, -nocase, -nolinestop, -overlap, -regexp, or -strictlimits", .{ if (n > 1) "ambiguous" else "bad", s });
        };
        i += 1;
        switch (k) {
            0 => break,
            1 => all = true,
            2 => back = true,
            3 => {
                if (i >= argv.len) return it.fail("no value given for \"-count\" option", .{});
                count_var = try it.str(argv[i]);
                i += 1;
            },
            4 => with_elided = true,
            5 => regexp = false,
            6 => back = false,
            7 => nocase = true,
            8 => nolinestop = true,
            9 => overlap = true,
            10 => regexp = true,
            11 => strict = true,
            else => {},
        }
    }
    if (nolinestop and !regexp) return it.fail("the \"-nolinestop\" option requires the \"-regexp\" option to be present", .{});
    const rest = argv[i..];
    if (rest.len != 2 and rest.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} search ?switches? pattern index ?stopIndex?\"", .{w.path});
    if (overlap and !all) return it.fail("the \"-overlap\" option requires the \"-all\" option to be present", .{});
    const pat0 = try it.str(rest[0]);
    const start = try text.getIndex(w, it, rest[1]);
    const stop: ?Pos = if (rest.len == 3) try text.getIndex(w, it, rest[2]) else null;
    const flat = try Flat.make(w, a, with_elided);
    var x: Finder = .{ .it = it, .f = flat, .hay = flat.s, .pat = pat0, .re = null };
    if (regexp) {
        x.re = try ztcl.regex.compile(it, pat0, .{ .nocase = nocase, .linestop = !nolinestop, .lineanchor = true });
    } else if (nocase) {
        x.hay = try std.ascii.allocLowerString(a, flat.s);
        x.pat = try std.ascii.allocLowerString(a, pat0);
    }
    const len = flat.s.len;
    const sb = flat.byteOf(start);
    var found: std.ArrayList(Match) = .empty;
    if (!back) {
        const zb = if (stop) |z| flat.byteOf(z) else len;
        try x.scan(sb, zb, overlap, &found);
        if (strict) keepEndingBy(&found, zb);
        if (stop == null and (all or found.items.len == 0)) {
            var wrap: std.ArrayList(Match) = .empty;
            try x.scan(0, sb, overlap, &wrap);
            if (strict) keepEndingBy(&wrap, sb);
            try found.appendSlice(a, wrap.items);
        }
        if (overlap) dropEnclosed(flat, &found, true);
    } else {
        const lo_b: usize = if (stop) |z| flat.byteOf(z) else 0;
        try backward(&x, lo_b, sb, all, overlap, if (strict) sb else null, &found);
        if (stop == null and (all or found.items.len == 0)) try backward(&x, sb, len, all, overlap, null, &found);
    }
    if (!all and found.items.len > 1) found.shrinkRetainingCapacity(1);
    var idx: std.ArrayList(Value) = .empty;
    var counts: std.ArrayList(Value) = .empty;
    const buf = text.data(w).buf;
    for (found.items) |m| {
        var b: [32]u8 = undefined;
        const p = flat.pos[m.lo];
        try idx.append(a, .{ .str = try a.dupe(u8, index.format(&b, buf, p)) });
        try counts.append(a, .{ .int = @intCast(buf.charsBetween(p, flat.endOf(w, m.lo, m.hi))) });
    }
    if (count_var) |v| {
        if (found.items.len > 0) try it.setVar(v, if (all) try ztcl.value.newList(a, counts.items) else counts.items[0]);
    }
    if (found.items.len == 0) return Value.empty;
    if (!all) return idx.items[0];
    return try ztcl.value.newList(a, idx.items);
}

// ---- dump ----

const dump_names = [_][]const u8{ "-all", "-command", "-image", "-mark", "-tag", "-text", "-window" };

pub fn cmdDump(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    var i: usize = 2;
    var want_text = false;
    var want_mark = false;
    var want_tag = false;
    var want_image = false;
    var want_window = false;
    var command: ?[]const u8 = null;
    while (i < argv.len) {
        const s = try it.str(argv[i]);
        if (s.len == 0 or s[0] != '-') break;
        const k = text.unique(&dump_names, s) orelse return options.failCode(it, "TCL LOOKUP INDEX option", s, "bad option \"{s}\": must be -all, -command, -image, -mark, -tag, -text, or -window", .{s});
        i += 1;
        switch (k) {
            0 => {
                want_text = true;
                want_mark = true;
                want_tag = true;
                want_image = true;
                want_window = true;
            },
            1 => {
                if (i >= argv.len) break;
                command = try it.str(argv[i]);
                i += 1;
            },
            2 => want_image = true,
            3 => want_mark = true,
            4 => want_tag = true,
            5 => want_text = true,
            else => want_window = true,
        }
    }
    const rest = argv[i..];
    if (rest.len != 1 and rest.len != 2) return it.failCode("TCL WRONGARGS", "Usage: {s} dump ?-all -image -text -mark -tag -window? ?-command script? index ?index2?", .{w.path});
    if (!want_text and !want_mark and !want_tag and !want_image and !want_window) {
        want_text = true;
        want_mark = true;
        want_tag = true;
        want_image = true;
        want_window = true;
    }
    const p1 = try text.getIndex(w, it, rest[0]);
    const p2 = if (rest.len == 2) try text.getIndex(w, it, rest[1]) else text.data(w).buf.forward(p1, 1);
    var dump: Dump = .{ .w = w, .command = command, .tags = want_tag, .marks = want_mark };
    // `p` is the place in the text. The walk keeps only `p` and reads the
    // text, the tags, and the marks again for each part, because
    // `-command` can change them. The dump goes on from `p` with the
    // text that the command leaves, as in Tk.
    var p = p1;
    while (true) {
        const b = text.data(w).buf;
        if (p.line >= b.lineCount() or !p.lt(p2)) break;
        const n = b.lineChars(p.line);
        if (p.ch > n) {
            p = .{ .line = p.line + 1, .ch = 0 };
            continue;
        }
        if (!try dump.edges(p, false)) return dump.result();
        const here = p;
        const buf = text.data(w).buf;
        if (textembed.at(w, p)) |e| {
            // An embed is one character.
            p.ch += 1;
            if (e.kind == .window and want_window) {
                if (!try dump.send("window", if (textembed.winOf(e, w)) |cw| cw.path else "", here)) return dump.result();
            } else if (e.kind == .image and want_image) {
                if (!try dump.send("image", e.id, here)) return dump.result();
            }
            continue;
        }
        if (p.line >= buf.lineCount()) break;
        const chars = buf.lineChars(p.line);
        if (p.ch > chars) continue;
        const next = nextStop(w, p);
        p = if (next > chars) .{ .line = p.line + 1, .ch = 0 } else .{ .line = p.line, .ch = next };
        if (p2.lt(p)) p = p2;
        if (want_text and here.lt(p)) {
            var part: std.ArrayList(u8) = .empty;
            try buf.get(here, p, &part, a);
            if (!try dump.send("text", part.items, here)) return dump.result();
        }
    }
    // A range to `end` gives the tag ends and the marks at `end` too.
    const end = text.data(w).buf.end();
    if (!p2.lt(end) and p1.lt(end)) _ = try dump.edges(end, true);
    return dump.result();
}

/// The first character after `p` in its line where a tag starts or ends,
/// or where a mark or an embed is. With none, a number past the newline.
fn nextStop(w: *Widget, p: Pos) u32 {
    const d = text.data(w);
    var next: u32 = std.math.maxInt(u32);
    for (d.buf.tags.order.items) |tag| if (tag.nextEdge(p)) |e| {
        if (e.line == p.line) next = @min(next, e.ch);
    };
    for (d.buf.marks.values()) |m| if (m.pos.line == p.line and m.pos.ch > p.ch) {
        next = @min(next, m.pos.ch);
    };
    for (d.embeds.items) |e| if (e.pos.line == p.line and e.pos.ch > p.ch) {
        next = @min(next, e.pos.ch);
    };
    return next;
}

/// The output of `dump`: a list, or a call of `-command` for each part.
const Dump = struct {
    w: *Widget,
    command: ?[]const u8,
    tags: bool,
    marks: bool,
    out: std.ArrayList(Value) = .empty,
    /// The result of the last `-command`, or empty after an error.
    last: []const u8 = "",

    const Edge = struct { key: []const u8, name: []const u8 };

    /// Sends one part. False when `-command` destroyed the text. The
    /// texts are copies: the names belong to the tags and the marks.
    fn send(x: *Dump, key: []const u8, value: []const u8, p: Pos) ztcl.Error!bool {
        const it = x.w.app.it;
        const a = it.alloc();
        var b: [32]u8 = undefined;
        const at = try a.dupe(u8, index.format(&b, text.data(x.w).buf, p));
        const part = [3]Value{ .{ .str = key }, .{ .str = try a.dupe(u8, value) }, .{ .str = at } };
        const cmd = x.command orelse {
            try x.out.appendSlice(a, &part);
            return true;
        };
        const words = try ztcl.value.newList(a, &part);
        const script = try std.fmt.allocPrint(a, "{s} {s}", .{ cmd, try it.str(words) });
        // As in Tk, the script runs at the global level, and its error
        // is a background error: the dump goes on.
        const app = x.w.app;
        const frame = it.frame;
        const ns = it.ns;
        const saved = it.result;
        it.frame = &it.global;
        it.ns = "";
        defer {
            it.frame = frame;
            it.ns = ns;
            it.result = saved;
        }
        x.last = "";
        if (it.eval(script)) |v| {
            x.last = try a.dupe(u8, try it.str(v));
        } else |e| {
            if (e == error.OutOfMemory) return e;
            app.backgroundError(e);
        }
        return x.w.live();
    }

    /// Sends the tag ends, the tag starts, and the marks at `p`. With
    /// `end`, `p` is the end of the text, where no tag starts. After a
    /// `-command`, the walk goes on after the part that it sent last, or
    /// after the same count of parts when that one is gone.
    fn edges(x: *Dump, p: Pos, end: bool) ztcl.Error!bool {
        const a = x.w.app.it.alloc();
        var list = try x.edgesAt(a, p, end);
        var gen = text.data(x.w).buf.gen;
        var k: usize = 0;
        while (k < list.len) {
            const e = list[k];
            if (!try x.send(e.key, e.name, p)) return false;
            k += 1;
            const now = text.data(x.w).buf.gen;
            if (now == gen) continue;
            gen = now;
            list = try x.edgesAt(a, p, end);
            for (list, 1..) |o, i| if (std.mem.eql(u8, o.key, e.key) and std.mem.eql(u8, o.name, e.name)) {
                k = i;
            };
        }
        return true;
    }

    /// The list of the parts, or the result of the last `-command`.
    fn result(x: *Dump) ztcl.Error!Value {
        if (x.command != null) return .{ .str = x.last };
        return ztcl.value.newList(x.w.app.it.alloc(), x.out.items);
    }

    fn edgesAt(x: *Dump, a: std.mem.Allocator, p: Pos, end: bool) ztcl.Error![]const Edge {
        var list: std.ArrayList(Edge) = .empty;
        const buf = text.data(x.w).buf;
        if (x.tags) {
            // Only the range before `tag.after(p)` can end at `p`, and only
            // the range at it can start there.
            for (buf.tags.order.items) |tag| {
                const i = tag.after(p);
                const all = tag.ranges.items;
                for (all[i -| 1..if (end) all.len else i]) |r| if (!r.z.lt(p)) {
                    try list.append(a, .{ .key = "tagoff", .name = try a.dupe(u8, tag.name) });
                };
            }
            if (!end) for (buf.tags.order.items) |tag| {
                const i = tag.after(p);
                if (i < tag.ranges.items.len and tag.ranges.items[i].a.eql(p)) {
                    try list.append(a, .{ .key = "tagon", .name = try a.dupe(u8, tag.name) });
                }
            };
        }
        if (x.marks) {
            // The marks at the position, in their order.
            var after: ?buffer.Mark = null;
            while (buf.nextMark(p, after)) |name| {
                const m = buf.getMark(name).?;
                if (!m.pos.eql(p)) break;
                try list.append(a, .{ .key = "mark", .name = try a.dupe(u8, name) });
                after = m;
            }
        }
        return list.items;
    }
};
