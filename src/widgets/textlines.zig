//! The line rule of `search -regexp` of the `text` widget.
//!
//! Tk matches a line alone, and adds the next line only when nothing
//! matches or when the match ends at the end of the line. Then it adds
//! lines until one line more makes the match no longer, and the match
//! before did not end at the end of its last line. So `(?s)a.*b` stops in
//! the line of its `a` when a `b` is there. `Rule.match` gives that match
//! from `full`, the match in the whole text.
//!
//! The rule as it stands costs one match from the start for each line, so
//! the square of the lines. Most patterns are plain: a match that ends at
//! some place does not depend on the lines after it. For a plain pattern,
//! the ends of the matches from one start are one set, and the match in
//! the text to a line end is the last (or, for a non-greedy pattern, the
//! first) of the set up to there. Then
//!
//! - no match in the text to the line before the end of `full` means that
//!   `full` is the match: two matches in all,
//! - the first line with a match comes from a binary search,
//! - one walk over the text from the start of the match gives the last end
//!   at each line end, and with it the line where the rule stops.
//!
//! The walk is a simulation of the program of the pattern for one start.
//! It asks the matcher of ztcl once for each pair of an instruction and a
//! character, and keeps the answer. For a program with no assert, it also
//! keeps each list of threads as a state, with the next state for each
//! character below 256, so most steps are one read of a table.
//!
//! These patterns are not plain, and `Rule.stepped` matches them line by
//! line: a pattern with a back reference or a lookahead, a pattern that can
//! end with `$`, `\Z`, `\m`, `\M`, `\y`, or `\Y` right after a newline, where
//! the next line decides, and a pattern with `\A` or a word assert when the
//! match starts at a place where the start of the search changes it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Regex = ztcl.regex.Regex;
const Error = ztcl.Error;

pub const Match = struct { lo: usize, hi: usize };

pub const Rule = struct {
    it: *ztcl.Interp,
    r: *Regex,
    hay: []const u8,
    /// True when no match depends on the text after a line end.
    plain: bool,
    /// The program has `\A`, or `^` at the start of the text only.
    text_start: bool,
    /// The program has a word assert.
    words: bool,
    /// `yes[pc]`: the characters below 256 that the instruction accepts.
    yes: []?*[256]Answer,
    /// The answers for the other characters: the key is `pc << 32 | c`.
    high: std.AutoHashMapUnmanaged(u64, bool) = .empty,
    /// True when `walk` uses `states`: the program has no assert, and there
    /// are fewer than `max_states`.
    tables: bool = true,
    states: std.ArrayList(*State) = .empty,
    ids: std.StringHashMapUnmanaged(u32) = .empty,
    /// The scratch of `walk`.
    cur: std.ArrayList(u32) = .empty,
    nxt: std.ArrayList(u32) = .empty,
    work: std.ArrayList(u32) = .empty,
    mark: []u32,
    gen: u32 = 0,
    steps: u64 = 0,

    const Answer = enum { unknown, no, yes };

    const max_states = 256;

    /// The instructions of the threads at a place, and for each character
    /// `state << 1 | hit` of the next place, or `unknown`.
    const State = struct {
        pcs: []const u32,
        next: [256]u32 = @splat(unknown),

        const unknown = std.math.maxInt(u32);
    };

    pub fn init(it: *ztcl.Interp, r: *Regex, hay: []const u8) Error!Rule {
        const a = it.alloc();
        const yes = try a.alloc(?*[256]Answer, r.prog.len);
        @memset(yes, null);
        const mark = try a.alloc(u32, r.prog.len);
        @memset(mark, 0);
        var x: Rule = .{ .it = it, .r = r, .hay = hay, .plain = !r.has_backref, .text_start = false, .words = false, .yes = yes, .mark = mark };
        for (r.prog) |i| switch (i) {
            .look => x.plain = false,
            .assert => |s| {
                x.tables = false;
                switch (s) {
                    .text_start, .bol => x.text_start = true,
                    .word_start, .word_end, .word_b, .not_word_b => x.words = true,
                    else => {},
                }
            },
            else => {},
        };
        if (x.plain) for (r.prog, 0..) |i, pc| switch (i) {
            .char, .set => if (try x.accepts(@intCast(pc), '\n') and try x.endsAhead(@intCast(pc + 1))) {
                x.plain = false;
                break;
            },
            else => {},
        };
        return x;
    }

    /// True when a path from `pc` to the end of the program takes no
    /// character and has an assert that reads the next character.
    fn endsAhead(x: *Rule, pc0: u32) Error!bool {
        const a = x.it.alloc();
        // The two halves: a path with no such assert yet, and with one.
        const seen = try a.alloc(bool, 2 * x.r.prog.len);
        defer a.free(seen);
        @memset(seen, false);
        x.work.clearRetainingCapacity();
        try x.work.append(a, 2 * pc0);
        while (x.work.pop()) |k| {
            if (seen[k]) continue;
            seen[k] = true;
            const ahead = k & 1;
            switch (x.r.prog[k / 2]) {
                .jmp => |t| try x.work.append(a, 2 * t + ahead),
                .split => |sp| {
                    try x.work.append(a, 2 * sp.first + ahead);
                    try x.work.append(a, 2 * sp.second + ahead);
                },
                .assert => |s| try x.work.append(a, k + 2 | switch (s) {
                    .text_start, .bol, .line_bol => 0,
                    else => @as(u32, 1),
                }),
                .match => if (ahead == 1) return true,
                else => {},
            }
        }
        return false;
    }

    /// True when the instruction `pc` takes the character `c`. The matcher
    /// of ztcl gives the answer, with a program of this instruction alone.
    fn accepts(x: *Rule, pc: u32, c: u21) Error!bool {
        const inst = x.r.prog[pc];
        if (inst == .char) return inst.char == c;
        const a = x.it.alloc();
        if (c < 256) {
            const t = x.yes[pc] orelse blk: {
                const t = try a.create([256]Answer);
                t.* = @splat(.unknown);
                x.yes[pc] = t;
                break :blk t;
            };
            if (t[c] == .unknown) t[c] = if (try x.ask(inst, c)) .yes else .no;
            return t[c] == .yes;
        }
        const g = try x.high.getOrPut(a, @as(u64, pc) << 32 | c);
        if (!g.found_existing) {
            errdefer _ = x.high.remove(@as(u64, pc) << 32 | c);
            g.value_ptr.* = try x.ask(inst, c);
        }
        return g.value_ptr.*;
    }

    fn ask(x: *Rule, inst: std.meta.Child(@FieldType(Regex, "prog")), c: u21) Error!bool {
        const prog = [_]@TypeOf(inst){ inst, .match };
        var one: Regex = .{
            .prog = &prog,
            .root = x.r.root,
            .ncap = 1,
            .nodes = 1,
            .opts = x.r.opts,
            .shortest = false,
            .has_backref = false,
            .info = 0,
        };
        var b: [4]u8 = undefined;
        const s = b[0..ztcl.ucd.encode(c, &b)];
        var m = try ztcl.regex.Matcher.init(x.it, &one, s);
        m.want = 1;
        return m.search(0);
    }

    /// The match that Tk gives in place of `full`, the match that a search
    /// from `at` found in the whole text.
    pub fn match(x: *Rule, at: usize, full: Match) Error!Match {
        const first = std.mem.indexOfScalarPos(u8, x.hay, full.lo, '\n') orelse return full;
        if (full.hi <= first + 1) return full;
        const l = try x.linesOf(full, first);
        // The matches of the rule start their search at `full.lo`, where
        // an assert of the text before is as at the start of the text.
        const same = at == full.lo or (!x.text_start and !(x.words and wordBefore(x.hay, full.lo)));
        if (!x.plain or !same) return l.stepped(full, sure);
        // The line that has the end of `full`: the match in the text to
        // this line, or to a later one, is `full`.
        var last: usize = 0;
        while (l.ends[last] < full.hi) last += 1;
        const m0 = try l.match(0);
        if (m0) |m| if (x.r.shortest or m.hi < l.ends[0]) return m;
        var lo = full.lo;
        var stop = last;
        if (m0 == null or m0.?.lo != full.lo) {
            var k: usize = 0;
            var m = m0;
            if (m0 == null) {
                if (last == 1 or try l.match(last - 1) == null) return full;
                // The first line with a match.
                var hi = last - 1;
                while (k + 1 < hi) {
                    const mid = (k + hi) / 2;
                    if (try l.match(mid) == null) k = mid else hi = mid;
                }
                k = hi;
                m = try l.match(k);
                if (x.r.shortest) return m.?;
            }
            lo = m.?.lo;
            if (lo != full.lo) {
                // An earlier start has a match in a later line, and there
                // the rule ends.
                var hi = last;
                while (k + 1 < hi) {
                    const mid = (k + hi) / 2;
                    if ((try l.match(mid)).?.lo == lo) k = mid else hi = mid;
                }
                stop = hi - 1;
            }
        }
        return .{ .lo = lo, .hi = try x.walk(lo, full.lo, l.ends[0 .. stop + 1]) };
    }

    /// The end that the rule gives to the matches from `lo`, for a search
    /// from `from`. The text to the last of `ends` has such a match.
    fn walk(x: *Rule, lo: usize, from: usize, ends: []const usize) Error!usize {
        x.steps = 0;
        x.cur.clearRetainingCapacity();
        x.nextGen();
        // The last end of a match, and the one at the line end before.
        var hi: ?usize = null;
        var before: ?usize = null;
        if (try x.add(&x.cur, 0, lo, from)) hi = lo;
        // With `tables`, the state of the threads. Else they are in `cur`.
        var at: ?u32 = if (x.tables) try x.stateOf(x.cur.items) else null;
        var i = lo;
        for (ends, 0..) |e, k| {
            while (i < e) {
                const c = ztcl.ucd.next(x.hay, i);
                if (at) |id| {
                    const st = x.states.items[id];
                    if (st.pcs.len == 0) break;
                    if (c.cp < 256 and st.next[c.cp] != State.unknown) {
                        const n = st.next[c.cp];
                        x.steps += st.pcs.len;
                        i += c.len;
                        if (n & 1 != 0) hi = i;
                        at = n >> 1;
                        continue;
                    }
                    x.cur.clearRetainingCapacity();
                    try x.cur.appendSlice(x.it.alloc(), st.pcs);
                }
                if (x.cur.items.len == 0) break;
                i += c.len;
                x.nxt.clearRetainingCapacity();
                x.nextGen();
                var hit = false;
                for (x.cur.items) |pc| {
                    if (try x.accepts(pc, c.cp) and try x.add(&x.nxt, pc + 1, i, from)) hit = true;
                }
                if (hit) hi = i;
                x.steps += x.cur.items.len;
                std.mem.swap(std.ArrayList(u32), &x.cur, &x.nxt);
                if (at) |id| {
                    at = try x.stateOf(x.cur.items);
                    if (at) |to| if (c.cp < 256) {
                        x.states.items[id].next[c.cp] = to << 1 | @intFromBool(hit);
                    };
                }
            }
            if (x.steps >= 1 << 16) try x.charge();
            // No thread is left before the line end, so no end is after it.
            if (i < e) break;
            const h = hi orelse continue;
            if (before) |b| {
                if (h == b and b != ends[k - 1]) break;
            } else if (k == 0 and h < e) break;
            before = h;
        }
        try x.charge();
        return hi.?;
    }

    /// The state of a list of threads, or null when there is no room.
    fn stateOf(x: *Rule, pcs: []const u32) Error!?u32 {
        const a = x.it.alloc();
        if (x.ids.get(std.mem.sliceAsBytes(pcs))) |id| return id;
        if (x.states.items.len >= max_states) {
            x.tables = false;
            return null;
        }
        const st = try a.create(State);
        st.* = .{ .pcs = try a.dupe(u32, pcs) };
        const id: u32 = @intCast(x.states.items.len);
        try x.states.append(a, st);
        try x.ids.put(a, std.mem.sliceAsBytes(st.pcs), id);
        return id;
    }

    /// Takes the steps of the walk from the compute limit, as the matcher
    /// of ztcl does.
    fn charge(x: *Rule) Error!void {
        const n = x.steps / 32;
        x.steps %= 32;
        try x.it.spendUnits(n);
    }

    fn nextGen(x: *Rule) void {
        x.gen +%= 1;
        if (x.gen == 0) {
            @memset(x.mark, 0);
            x.gen = 1;
        }
    }

    /// Adds the instructions that take a character and that the program
    /// reaches from `pc0` at `pos`. Gives true for the end of the program.
    fn add(x: *Rule, list: *std.ArrayList(u32), pc0: u32, pos: usize, from: usize) Error!bool {
        const a = x.it.alloc();
        var matched = false;
        x.work.clearRetainingCapacity();
        try x.work.append(a, pc0);
        while (x.work.pop()) |pc| {
            if (x.mark[pc] == x.gen) continue;
            x.mark[pc] = x.gen;
            x.steps += 1;
            switch (x.r.prog[pc]) {
                .jmp => |t| try x.work.append(a, t),
                .split => |sp| {
                    try x.work.append(a, sp.second);
                    try x.work.append(a, sp.first);
                },
                .assert => |s| {
                    const line = pos == 0 or x.hay[pos - 1] == '\n';
                    const b = pos > from and wordBefore(x.hay, pos);
                    const n = pos < x.hay.len and ztcl.ucd.isWordChar(ztcl.ucd.next(x.hay, pos).cp);
                    if (switch (s) {
                        .text_start => pos == from,
                        .bol => pos == from and line,
                        .line_bol => line,
                        .eol, .text_end => pos == x.hay.len,
                        .line_eol => pos == x.hay.len or x.hay[pos] == '\n',
                        .word_start => !b and n,
                        .word_end => b and !n,
                        .word_b => b != n,
                        .not_word_b => b == n,
                    }) try x.work.append(a, pc + 1);
                },
                // A plain pattern has no lookahead.
                .look => unreachable,
                .match => matched = true,
                .char, .set => try list.append(a, pc),
            }
        }
        return matched;
    }

    /// The line ends from the first line of `full` to one line after it.
    fn linesOf(x: *Rule, full: Match, first: usize) Error!Lines {
        const a = x.it.alloc();
        var ends: std.ArrayList(usize) = .empty;
        try ends.append(a, first + 1);
        while (ends.getLast() < x.hay.len) {
            const nl = std.mem.indexOfScalarPos(u8, x.hay, ends.getLast(), '\n') orelse x.hay.len - 1;
            try ends.append(a, nl + 1);
            // No match is longer than `full`, and one line more shows it.
            if (nl + 1 > full.hi) break;
        }
        const start = if (std.mem.lastIndexOfScalar(u8, x.hay[0..full.lo], '\n')) |i| i + 1 else 0;
        return .{ .x = x, .start = start, .at = full.lo, .ends = ends.items };
    }
};

fn wordBefore(s: []const u8, pos: usize) bool {
    if (pos == 0) return false;
    var k = pos - 1;
    while (k > 0 and pos - k < 4 and s[k] & 0xC0 == 0x80) k -= 1;
    return ztcl.ucd.isWordChar(ztcl.ucd.next(s, k).cp);
}

/// The count of lines that `stepped` tries one by one.
const sure = 64;

/// The parts of the text that the rule matches: from the start of a line
/// to the end of a line in `ends`.
const Lines = struct {
    x: *Rule,
    start: usize,
    at: usize,
    ends: []const usize,

    /// The match in the part to the line `k`, with its start in the first
    /// line.
    fn match(l: Lines, k: usize) Error!?Match {
        var m = try ztcl.regex.Matcher.init(l.x.it, l.x.r, l.x.hay[l.start..l.ends[k]]);
        m.want = 1;
        if (!try m.search(l.at - l.start)) return null;
        const lo = l.start + m.caps[0].?;
        if (lo >= l.ends[0]) return null;
        return .{ .lo = lo, .hi = l.start + m.caps[1].? };
    }

    /// The rule with a match for each line more. After `limit` lines with
    /// the same result, the steps double: a pattern that takes that many
    /// lines one by one takes the lines between too, in most texts.
    fn stepped(l: Lines, full: Match, limit: usize) Error!Match {
        const e = l.ends;
        // `k` is the last line of the part, and `m` is its match.
        var k: usize = 0;
        var m = try l.match(0) orelse blk: {
            // The part grows by a line to `limit` lines. After that, a
            // binary search finds the first part with a match.
            var lo: usize = 0;
            var hi: usize = 1;
            while (hi < e.len and try l.match(hi) == null) {
                lo = hi;
                hi += if (hi < limit) 1 else hi;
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
            var step = if (taken < limit) 1 else @min(taken, e.len - 1 - k);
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
};

test "textlines: the match of the rule is that of one line more at a time" {
    var interp: ztcl.Interp = undefined;
    const it = &interp;
    try it.init(std.testing.allocator);
    defer it.deinit();
    var rng = std.Random.DefaultPrng.init(2503);
    const rnd = rng.random();
    const atoms = [_][]const u8{ "a", "b", ".", "\\n", "[^c]", "(ab)", "(a|\\nb)", "(?:.*\\n)", "\\s", "^", "$", "\\m", "\\M", "\\y", "\\Y", "\\A", "é", "[^a]", "(?:a\\n|b)" };
    const quants = [_][]const u8{ "", "", "", "*", "+", "?", "*?", "+?", "{2}", "{1,3}" };
    const chars = [_][]const u8{ "a", "b", "a", "b", "\n", "\n", "c", "é", " " };
    var fast: usize = 0;
    for (0..10_000) |_| {
        var pat: std.ArrayList(u8) = .empty;
        defer pat.deinit(std.testing.allocator);
        for (0..rnd.intRangeAtMost(usize, 1, 5)) |_| {
            const atom = atoms[rnd.uintLessThan(usize, atoms.len)];
            try pat.appendSlice(std.testing.allocator, atom);
            // Tcl takes no quantifier after an assert.
            const assert = atom[0] == '^' or atom[0] == '$' or (atom[0] == '\\' and std.mem.indexOfScalar(u8, "mMyYA", atom[1]) != null);
            if (!assert) try pat.appendSlice(std.testing.allocator, quants[rnd.uintLessThan(usize, quants.len)]);
        }
        var s: std.ArrayList(u8) = .empty;
        defer s.deinit(std.testing.allocator);
        for (0..rnd.intRangeAtMost(usize, 1, 24)) |_| try s.appendSlice(std.testing.allocator, chars[rnd.uintLessThan(usize, chars.len)]);
        try s.append(std.testing.allocator, '\n');
        const r = try ztcl.regex.compile(it, pat.items, .{ .linestop = rnd.boolean(), .lineanchor = true });
        var x = try Rule.init(it, r, s.items);
        var m = try ztcl.regex.Matcher.init(it, r, s.items);
        var at: usize = 0;
        while (at < s.items.len and try m.search(at)) {
            const full: Match = .{ .lo = m.caps[0].?, .hi = m.caps[1].? };
            if (full.lo >= s.items.len) break;
            const got = try x.match(at, full);
            const first = std.mem.indexOfScalarPos(u8, s.items, full.lo, '\n').?;
            const want = if (full.hi <= first + 1) full else try (try x.linesOf(full, first)).stepped(full, std.math.maxInt(usize));
            if (x.plain and full.hi > first + 1) fast += 1;
            std.testing.expectEqual(want, got) catch |err| {
                std.debug.print("pattern {s} text {f} at {d} full {any}\n", .{ pat.items, std.ascii.hexEscape(s.items, .lower), at, full });
                return err;
            };
            at = @max(full.lo + 1, at + 1);
            while (at < s.items.len and s.items[at] & 0xC0 == 0x80) at += 1;
        }
    }
    try std.testing.expect(fast > 1_000);
}
