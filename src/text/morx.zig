//! The ligatures of the AAT table `morx` (Apple TrueType Reference,
//! "The 'morx' table" and "State tables"). Apple Color Emoji keeps its
//! emoji sequences there and not in `GSUB`, so the text path asks this
//! reader for a face with no `GSUB` ligatures (ztk#774).
//!
//! `Morx.parse` walks each chain and keeps each ligature subtable (type
//! 2) whose feature flags meet the default flags of its chain.
//! `Morx.ligature` runs the state machine of each subtable over a
//! sequence of glyphs. The class of a glyph comes from an AAT lookup
//! table (formats 2, 4, 6, 8, and 10); a glyph with no class is class 1.
//! Each entry gives the next state and flags: "set component" pushes the
//! place of the glyph, "do not advance" keeps the place, and "perform
//! action" pops the pushed places and reads one action for each. An
//! action adds `components[glyph + offset]` to a sum, and a "store" or
//! "last" action looks the sum up in `ligatures`. The result is the
//! first ligature that starts at the first glyph, with the count of
//! glyphs that it replaces. The end of the text (class 0) comes after the
//! last glyph. A machine that does not advance stops after a bound of
//! steps. Each read checks its offset against the table, so a bad table
//! gives `error.BadFont` or no ligature.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const Err = error{BadFont};

/// The most ligature subtables that a face keeps.
pub const max_subs = 16;
/// The most pushed places of one subtable.
const max_stack = 64;

pub const Ligature = struct { glyph: u16, len: usize };

const flag_set_component: u16 = 0x8000;
const flag_dont_advance: u16 = 0x4000;
const flag_perform_action: u16 = 0x2000;
const action_last: u32 = 0x8000_0000;
const action_store: u32 = 0x4000_0000;

fn be16(d: []const u8, o: usize) Err!u16 {
    if (o > d.len or d.len - o < 2) return error.BadFont;
    return std.mem.readInt(u16, d[o..][0..2], .big);
}

fn be32(d: []const u8, o: usize) Err!u32 {
    if (o > d.len or d.len - o < 4) return error.BadFont;
    return std.mem.readInt(u32, d[o..][0..4], .big);
}

/// The offset `base + more` in `d`, checked with no wrap where usize has
/// 32 bits.
fn within(d: []const u8, base: usize, more: u64) Err!usize {
    if (base > d.len or more > d.len - base) return error.BadFont;
    return base + @as(usize, @intCast(more));
}

pub const Morx = struct {
    t: []const u8 = &.{},
    /// The offset of the body of each ligature subtable, after its
    /// header of 12 bytes, and the end of the subtable.
    subs: [max_subs][2]u32 = undefined,
    count: u8 = 0,

    pub fn parse(t: []const u8) Err!Morx {
        var m: Morx = .{ .t = t };
        const version = try be16(t, 0);
        if (version != 2 and version != 3) return error.BadFont;
        const chains = try be32(t, 4);
        var at: usize = 8;
        var c: u32 = 0;
        while (c < chains) : (c += 1) {
            const default_flags = try be32(t, at);
            const chain_len = try be32(t, at + 4);
            const features = try be32(t, at + 8);
            const subtables = try be32(t, at + 12);
            const chain_end = try within(t, at, chain_len);
            if (chain_len < 16) return error.BadFont;
            var s = try within(t, at + 16, @as(u64, features) * 12);
            var k: u32 = 0;
            while (k < subtables) : (k += 1) {
                const len = try be32(t, s);
                const coverage = try be32(t, s + 4);
                const sub_flags = try be32(t, s + 8);
                if (len < 12 or s > chain_end or len > chain_end - s) return error.BadFont;
                // A subtable for vertical text only does not apply.
                const vertical_only = coverage & 0x8000_0000 != 0 and coverage & 0x2000_0000 == 0;
                if (coverage & 0xff == 2 and sub_flags & default_flags != 0 and !vertical_only and m.count < max_subs) {
                    m.subs[m.count] = .{ @intCast(s + 12), @intCast(s + len) };
                    m.count += 1;
                }
                s += len;
            }
            at = chain_end;
        }
        return m;
    }

    /// The ligature that starts at `seq[0]`, from the first subtable that
    /// makes one, or null.
    pub fn ligature(m: *const Morx, seq: []const u16) ?Ligature {
        if (seq.len < 2) return null;
        for (m.subs[0..m.count]) |sub| {
            const body = m.t[0..sub[1]];
            if (run(body, sub[0], seq) catch null) |l| return l;
        }
        return null;
    }
};

/// The class of `glyph` in the lookup table at `at`: 1 when it has none.
fn classOf(t: []const u8, at: usize, glyph: u16) Err!u16 {
    const format = try be16(t, at);
    switch (format) {
        2, 4, 6 => {
            const unit: usize = try be16(t, at + 2);
            const n: usize = try be16(t, at + 4);
            const first = at + 12;
            if (unit < (if (format == 6) @as(usize, 4) else 6)) return error.BadFont;
            if (first + n * unit > t.len) return error.BadFont;
            // A binary search: the units go up by their last glyph.
            var lo: usize = 0;
            var hi: usize = n;
            while (lo < hi) {
                const mid = lo + (hi - lo) / 2;
                const u = first + mid * unit;
                if (format == 6) {
                    const g = try be16(t, u);
                    if (g == glyph) return be16(t, u + 2);
                    if (g < glyph) lo = mid + 1 else hi = mid;
                    continue;
                }
                const last = try be16(t, u);
                const start = try be16(t, u + 2);
                if (glyph > last) {
                    lo = mid + 1;
                } else if (glyph < start) {
                    hi = mid;
                } else {
                    if (format == 2) return be16(t, u + 4);
                    const arr = at + @as(usize, try be16(t, u + 4));
                    return be16(t, arr + (@as(usize, glyph) - start) * 2);
                }
            }
            return 1;
        },
        8 => {
            const first = try be16(t, at + 2);
            const n = try be16(t, at + 4);
            if (glyph < first or glyph - first >= n) return 1;
            return be16(t, at + 6 + (@as(usize, glyph) - first) * 2);
        },
        10 => {
            const unit: usize = try be16(t, at + 2);
            const first = try be16(t, at + 4);
            const n = try be16(t, at + 6);
            if (glyph < first or glyph - first >= n) return 1;
            const o = at + 8 + (@as(usize, glyph) - first) * unit;
            switch (unit) {
                1 => {
                    if (o >= t.len) return error.BadFont;
                    return t[o];
                },
                2 => return be16(t, o),
                4 => return @truncate(try be32(t, o)),
                else => return error.BadFont,
            }
        },
        else => return error.BadFont,
    }
}

/// Runs the ligature subtable whose body starts at `b` over `seq`.
fn run(t: []const u8, b: usize, seq: []const u16) Err!?Ligature {
    const classes = try be32(t, b);
    const class_at = try within(t, b, try be32(t, b + 4));
    const state_at = try within(t, b, try be32(t, b + 8));
    const entry_at = try within(t, b, try be32(t, b + 12));
    const action_at = try within(t, b, try be32(t, b + 16));
    const comp_at = try within(t, b, try be32(t, b + 20));
    const lig_at = try within(t, b, try be32(t, b + 24));
    if (classes < 4) return error.BadFont;

    var glyphs: [64]u16 = undefined;
    if (seq.len > glyphs.len) return null;
    @memcpy(glyphs[0..seq.len], seq);
    var stack: [max_stack]usize = undefined;
    var depth: usize = 0;
    var state: u32 = 0;
    var i: usize = 0;
    var steps: usize = 0;
    const max_steps = 4 * seq.len + 8;
    while (i <= seq.len) {
        steps += 1;
        if (steps > max_steps) return null;
        const class: u32 = if (i == seq.len) 0 else try classOf(t, class_at, glyphs[i]);
        const cls = if (class >= classes) 1 else class;
        const entry_index = try be16(t, try within(t, state_at, (@as(u64, state) * classes + cls) * 2));
        const e = entry_at + @as(usize, entry_index) * 6;
        const new_state = try be16(t, e);
        const flags = try be16(t, e + 2);
        var action_index: usize = try be16(t, e + 4);
        if (flags & flag_set_component != 0 and i < seq.len) {
            if (depth == max_stack) return null;
            stack[depth] = i;
            depth += 1;
        }
        if (flags & flag_perform_action != 0 and depth > 0) {
            // The ligature covers the pushed places up to the current
            // glyph, or the last glyph at the end of the text.
            const end = @min(i, seq.len - 1);
            var sum: u32 = 0;
            var first_pos: usize = stack[depth - 1];
            var made: ?u16 = null;
            while (true) {
                if (depth == 0) break;
                depth -= 1;
                const pos = stack[depth];
                first_pos = pos;
                const action = try be32(t, action_at + action_index * 4);
                action_index += 1;
                // The offset is the low 30 bits, with their sign.
                const offset: i32 = @as(i32, @bitCast(action << 2)) >> 2;
                const ci = @as(i64, glyphs[pos]) + offset;
                if (ci < 0) return error.BadFont;
                sum +%= try be16(t, try within(t, comp_at, @as(u64, @intCast(ci)) * 2));
                if (action & (action_last | action_store) != 0) {
                    made = try be16(t, try within(t, lig_at, @as(u64, sum) * 2));
                    glyphs[pos] = made.?;
                    sum = 0;
                }
                if (action & action_last != 0) break;
            }
            if (made) |g| if (first_pos == 0) return .{ .glyph = g, .len = end + 1 };
        }
        state = new_state;
        if (flags & flag_dont_advance == 0 or i == seq.len) i += 1;
    }
    return null;
}

test "morx: the class of a glyph in each format of lookup table" {
    const h = struct {
        fn hex(comptime s: []const u8) [s.len / 2]u8 {
            var out: [s.len / 2]u8 = undefined;
            _ = std.fmt.hexToBytes(&out, s) catch unreachable;
            return out;
        }
    }.hex;
    // Format 2: glyphs 10 to 12 are class 7, 20 to 20 class 8.
    const f2 = h("0002" ++ "0006" ++ "0002" ++ "000c00010000" ++ "000c000a0007" ++ "001400140008");
    try std.testing.expectEqual(@as(u16, 7), try classOf(&f2, 0, 11));
    try std.testing.expectEqual(@as(u16, 8), try classOf(&f2, 0, 20));
    try std.testing.expectEqual(@as(u16, 1), try classOf(&f2, 0, 13));
    // Format 4: glyphs 10 to 11 with the values 5 and 6 at byte 18.
    const f4 = h("0004" ++ "0006" ++ "0001" ++ "000600000000" ++ "000b000a0012" ++ "00050006");
    try std.testing.expectEqual(@as(u16, 6), try classOf(&f4, 0, 11));
    try std.testing.expectEqual(@as(u16, 1), try classOf(&f4, 0, 9));
    // Format 6: glyph 3 is class 4, glyph 9 is class 5.
    const f6 = h("0006" ++ "0004" ++ "0002" ++ "000800010000" ++ "00030004" ++ "00090005");
    try std.testing.expectEqual(@as(u16, 5), try classOf(&f6, 0, 9));
    try std.testing.expectEqual(@as(u16, 1), try classOf(&f6, 0, 4));
    // Format 10 with units of one byte: glyphs 4 and 5 are 6 and 7.
    const f10 = h("000a" ++ "0001" ++ "0004" ++ "0002" ++ "0607");
    try std.testing.expectEqual(@as(u16, 7), try classOf(&f10, 0, 5));
    try std.testing.expectEqual(@as(u16, 1), try classOf(&f10, 0, 6));
    // An unknown format.
    try std.testing.expectError(error.BadFont, classOf(&h("0003"), 0, 1));
}
