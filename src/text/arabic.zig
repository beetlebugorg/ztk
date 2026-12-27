//! The contextual forms of the Arabic letters, for the layout of ztk,
//! which has no GSUB. Each letter of U+0621 to U+064A has a joining type
//! (Unicode, ArabicShaping.txt): dual (D) joins on both sides, right (R)
//! joins only to the letter before it, and U joins to none. A mark of
//! joining type T is transparent: the letters on its two sides join over
//! it. The tatweel U+0640 joins on both sides and has no forms.
//!
//! A letter joins to the letter before it (in logical order) when that
//! one is D or the tatweel, and it is D or R. It joins to the letter
//! after it when it is D and that one is D, R, or the tatweel. With both
//! joins its form is medial, with only the join before it final, with
//! only the join after it initial, and else isolated. `form` gives the
//! code point of that form in the Arabic Presentation Forms-B (U+FE80 to
//! U+FEF4): the forms of each letter follow in the order isolated,
//! final, initial, medial, two for a letter of type R and one for the
//! hamza. A font that has these code points draws the joined text; with
//! none, the layout keeps the code point of the letter. A lam before an
//! alef makes one glyph with it, the ligature of U+FEF5 to U+FEFC.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const Join = enum { none, d, r, u, t, causing };

/// The joining type of `cp`.
fn joinType(cp: u21) Join {
    return switch (cp) {
        0x0621 => .u,
        0x0622...0x0625, 0x0627, 0x0629, 0x062F...0x0632, 0x0648, 0x0649 => .r,
        0x0626, 0x0628, 0x062A...0x062E, 0x0633...0x063A, 0x0641...0x0647, 0x064A => .d,
        0x0640 => .causing,
        0x0610...0x061A, 0x064B...0x065F, 0x0670, 0x06D6...0x06DC, 0x06DF...0x06E4, 0x06E7, 0x06E8, 0x06EA...0x06ED => .t,
        else => .none,
    };
}

/// The first presentation form (isolated) of each letter of U+0621 to
/// U+064A, or 0 for a code point with no forms.
const first_form = blk: {
    var t: [0x064A - 0x0621 + 1]u21 = @splat(0);
    var next: u21 = 0xFE80;
    for (0x0621..0x064B) |c| {
        const n: u21 = switch (joinType(c)) {
            .u => 1,
            .r => 2,
            .d => 4,
            else => 0,
        };
        if (n == 0) continue;
        t[c - 0x0621] = next;
        next += n;
    }
    std.debug.assert(next == 0xFEF5);
    break :blk t;
};

/// The code point that `bytes` hold, or null when they are not the bytes
/// of one code point: text can end in the middle of one.
fn decode(bytes: []const u8) ?u21 {
    const n = std.unicode.utf8ByteSequenceLength(bytes[0]) catch return null;
    if (n != bytes.len) return null;
    return std.unicode.utf8Decode(bytes) catch null;
}

/// The joining type of the code point before byte `i` of `text`, past
/// the transparent marks, or .none at the start.
fn before(text: []const u8, i: usize) Join {
    var k = i;
    while (k > 0) {
        var s = k - 1;
        while (s > 0 and text[s] & 0xC0 == 0x80) s -= 1;
        const cp = decode(text[s..k]) orelse return .none;
        const j = joinType(cp);
        if (j != .t) return j;
        k = s;
    }
    return .none;
}

/// The joining type of the code point after the one at byte `i` of
/// `text`, past the transparent marks, or .none at the end.
fn after(text: []const u8, i: usize) Join {
    var k = i + (std.unicode.utf8ByteSequenceLength(text[i]) catch 1);
    while (k < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[k]) catch return .none;
        if (k + len > text.len) return .none;
        const cp = std.unicode.utf8Decode(text[k..][0..len]) catch return .none;
        const j = joinType(cp);
        if (j != .t) return j;
        k += len;
    }
    return .none;
}

/// The code point of the form of `cp`, the code point at byte `i` of
/// `text`, from its neighbors; `cp` itself for a code point with no forms.
pub fn form(text: []const u8, i: usize, cp: u21) u21 {
    if (cp < 0x0621 or cp > 0x064A) return cp;
    const self = joinType(cp);
    const first = first_form[cp - 0x0621];
    if (first == 0) return cp;
    const b = before(text, i);
    const prev = (self == .d or self == .r) and (b == .d or b == .causing);
    const a = after(text, i);
    const next = self == .d and (a == .d or a == .r or a == .causing);
    return first + @as(u21, if (prev and next) 3 else if (next) 2 else if (prev) 1 else 0);
}

/// The alef that follows a lam in the ligature lam with alef, with the
/// first code point of the ligature (isolated; the final form is next).
fn alefLig(cp: u21) ?u21 {
    return switch (cp) {
        0x0622 => 0xFEF5,
        0x0623 => 0xFEF7,
        0x0625 => 0xFEF9,
        0x0627 => 0xFEFB,
        else => null,
    };
}

/// The code point of the start of the next code point after byte `i`
/// past the transparent marks, or null at the end.
fn nextCp(text: []const u8, i: usize) ?u21 {
    var k = i + (std.unicode.utf8ByteSequenceLength(text[i]) catch 1);
    while (k < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[k]) catch return null;
        if (k + len > text.len) return null;
        const cp = std.unicode.utf8Decode(text[k..][0..len]) catch return null;
        if (joinType(cp) != .t) return cp;
        k += len;
    }
    return null;
}

/// For a lam at byte `i` before an alef: the code point of the ligature
/// lam with alef, final when the lam joins to the letter before it. The
/// alef then draws no glyph of its own (`afterLam`).
pub fn lamAlef(text: []const u8, i: usize, cp: u21) ?u21 {
    if (cp != 0x0644) return null;
    const lig = alefLig(nextCp(text, i) orelse return null) orelse return null;
    const b = before(text, i);
    return lig + @as(u21, if (b == .d or b == .causing) 1 else 0);
}

/// For an alef at byte `i` after a lam: the byte index of that lam.
pub fn afterLam(text: []const u8, i: usize, cp: u21) ?usize {
    if (alefLig(cp) == null) return null;
    var k = i;
    while (k > 0) {
        var s = k - 1;
        while (s > 0 and text[s] & 0xC0 == 0x80) s -= 1;
        const p = decode(text[s..k]) orelse return null;
        if (p == 0x0644) return s;
        if (joinType(p) != .t) return null;
        k = s;
    }
    return null;
}

test "arabic: lam with alef" {
    // السلام: the lam before the last alef joins to the seen before it.
    const w = "سلام";
    try std.testing.expectEqual(@as(?u21, 0xFEFC), lamAlef(w, 2, 0x0644));
    try std.testing.expectEqual(@as(?usize, 2), afterLam(w, 4, 0x0627));
    try std.testing.expectEqual(@as(?u21, 0xFEFB), lamAlef("لا", 0, 0x0644));
    try std.testing.expectEqual(@as(?u21, null), lamAlef("لم", 0, 0x0644));
    try std.testing.expectEqual(@as(?usize, null), afterLam("با", 2, 0x0627));
}

test "arabic: the forms of a word" {
    // مرحبا: meem initial, reh final, hah initial, beh medial, alef final.
    const w = "مرحبا";
    var got: [5]u21 = undefined;
    var it = (try std.unicode.Utf8View.init(w)).iterator();
    var k: usize = 0;
    var i: usize = 0;
    while (it.nextCodepoint()) |cp| : (k += 1) {
        got[k] = form(w, i, cp);
        i += std.unicode.utf8CodepointSequenceLength(cp) catch unreachable;
    }
    try std.testing.expectEqualSlices(u21, &.{ 0xFEE3, 0xFEAE, 0xFEA3, 0xFE92, 0xFE8E }, &got);
    // A letter alone is isolated, and a mark between two letters keeps the join.
    try std.testing.expectEqual(@as(u21, 0xFE8F), form("ب", 0, 0x0628));
    try std.testing.expectEqual(@as(u21, 0xFE91), form("بَب", 0, 0x0628));
    try std.testing.expectEqual(@as(u21, 0x0041), form("A", 0, 0x0041));
}

test "arabic: broken bytes before a letter join nothing" {
    for ([_][]const u8{ "\xf0\x9f\x98", "\xe6\xbc", "\xd8", "\x80", "\x80\x80\x80\x80\x80", "\xff", "a\x80" }) |junk| {
        var buf: [16]u8 = undefined;
        const text = try std.fmt.bufPrint(&buf, "{s}\u{628}", .{junk});
        try std.testing.expectEqual(form("\u{628}", 0, 0x628), form(text, junk.len, 0x628));
        const alef = try std.fmt.bufPrint(&buf, "{s}\u{627}", .{junk});
        try std.testing.expectEqual(null, afterLam(alef, junk.len, 0x627));
    }
}
