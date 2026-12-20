//! The composition of hangul for the Korean layout of the on-screen
//! keyboard (ztk#2431): the jamo of the keys, in the compatibility block
//! (U+3131 to U+3163), join into a syllable (U+AC00 to U+D7A3) by the
//! rules of the two-set layout. A vowel joins the consonant before it, a
//! consonant after a vowel is the final, two vowels or two finals can
//! join, and a vowel after a final moves that final to its own syllable.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The initial consonants, the vowels, and the finals, in the order of
/// the syllables of Unicode. The first final is none.
const initials = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ";
const vowels = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ";
const finals = "ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ";

/// Two jamo that join into one: the two parts and the result.
const Pair = struct { u21, u21, u21 };

const vowel_pairs = [_]Pair{
    .{ 'ㅗ', 'ㅏ', 'ㅘ' },
    .{ 'ㅗ', 'ㅐ', 'ㅙ' },
    .{ 'ㅗ', 'ㅣ', 'ㅚ' },
    .{ 'ㅜ', 'ㅓ', 'ㅝ' },
    .{ 'ㅜ', 'ㅔ', 'ㅞ' },
    .{ 'ㅜ', 'ㅣ', 'ㅟ' },
    .{ 'ㅡ', 'ㅣ', 'ㅢ' },
};

const final_pairs = [_]Pair{
    .{ 'ㄱ', 'ㅅ', 'ㄳ' },
    .{ 'ㄴ', 'ㅈ', 'ㄵ' },
    .{ 'ㄴ', 'ㅎ', 'ㄶ' },
    .{ 'ㄹ', 'ㄱ', 'ㄺ' },
    .{ 'ㄹ', 'ㅁ', 'ㄻ' },
    .{ 'ㄹ', 'ㅂ', 'ㄼ' },
    .{ 'ㄹ', 'ㅅ', 'ㄽ' },
    .{ 'ㄹ', 'ㅌ', 'ㄾ' },
    .{ 'ㄹ', 'ㅍ', 'ㄿ' },
    .{ 'ㄹ', 'ㅎ', 'ㅀ' },
    .{ 'ㅂ', 'ㅅ', 'ㅄ' },
};

/// The place of `c` in the list `set` of jamo, or null.
fn indexIn(set: []const u8, c: u21) ?u21 {
    var it = (std.unicode.Utf8View.init(set) catch unreachable).iterator();
    var i: u21 = 0;
    while (it.nextCodepoint()) |x| : (i += 1) if (x == c) return i;
    return null;
}

fn join(pairs: []const Pair, a: u21, b: u21) ?u21 {
    for (pairs) |p| if (p[0] == a and p[1] == b) return p[2];
    return null;
}

pub fn isVowel(c: u21) bool {
    return indexIn(vowels, c) != null;
}

pub fn isJamo(c: u21) bool {
    return c >= 0x3131 and c <= 0x3163;
}

/// The syllable or the jamo that shows while a syllable composes.
pub const State = struct {
    /// The initial consonant, the vowel, and the final; 0 for none.
    l: u21 = 0,
    v: u21 = 0,
    t: u21 = 0,
    /// The jamo in the order of the keys, for BackSpace.
    keys: [6]u21 = undefined,
    n: u8 = 0,

    pub fn empty(s: State) bool {
        return s.n == 0;
    }

    /// The character that shows: a syllable, or a lone jamo.
    pub fn shown(s: State) u21 {
        if (s.l != 0 and s.v != 0) {
            const li = indexIn(initials, s.l).?;
            const vi = indexIn(vowels, s.v).?;
            const ti: u21 = if (s.t == 0) 0 else indexIn(finals, s.t).? + 1;
            return 0xAC00 + (li * 21 + vi) * 28 + ti;
        }
        return if (s.l != 0) s.l else s.v;
    }

    fn push(s: *State, c: u21) void {
        if (s.n < s.keys.len) {
            s.keys[s.n] = c;
            s.n += 1;
        }
    }
};

/// The result of a key: the characters that are done, and the state of
/// the syllable that composes after them.
pub const Step = struct {
    done: [2]u21 = .{ 0, 0 },
    next: State,
};

/// Adds the jamo `c` to the syllable `s`.
pub fn add(s: State, c: u21) Step {
    var n = s;
    if (isVowel(c)) {
        if (s.v == 0 and s.t == 0) {
            // An initial and no vowel: the vowel joins it. A lone
            // vowel starts a syllable of its own.
            if (s.l != 0 or s.n == 0) {
                n.v = c;
                n.push(c);
                return .{ .next = n };
            }
        } else if (s.t == 0) {
            if (join(&vowel_pairs, s.v, c)) |vv| {
                n.v = vv;
                n.push(c);
                return .{ .next = n };
            }
        } else if (s.l != 0) {
            // A final before a vowel starts the next syllable: of a
            // pair of finals, the second one moves.
            var first: u21 = 0;
            var moved = s.t;
            for (final_pairs) |p| if (p[2] == s.t) {
                first = p[0];
                moved = p[1];
            };
            var prev = s;
            prev.t = first;
            var next: State = .{ .l = moved, .v = c };
            next.push(moved);
            next.push(c);
            return .{ .done = .{ prev.shown(), 0 }, .next = next };
        }
        var fresh: State = .{ .v = c };
        fresh.push(c);
        return .{ .done = .{ s.shown(), 0 }, .next = fresh };
    }
    // A consonant.
    if (s.l != 0 and s.v != 0) {
        if (s.t == 0) {
            if (indexIn(finals, c) != null) {
                n.t = c;
                n.push(c);
                return .{ .next = n };
            }
        } else if (join(&final_pairs, s.t, c)) |tt| {
            n.t = tt;
            n.push(c);
            return .{ .next = n };
        }
    }
    var fresh: State = .{ .l = c };
    fresh.push(c);
    if (s.n == 0) return .{ .next = fresh };
    return .{ .done = .{ s.shown(), 0 }, .next = fresh };
}

/// The syllable less its last key, as BackSpace gives it.
pub fn back(s: State) State {
    var out: State = .{};
    if (s.n <= 1) return out;
    for (s.keys[0 .. s.n - 1]) |c| out = add(out, c).next;
    return out;
}

fn typed(keys: []const u21, buf: []u21) []u21 {
    var s: State = .{};
    var k: usize = 0;
    for (keys) |c| {
        const st = add(s, c);
        for (st.done) |d| if (d != 0) {
            buf[k] = d;
            k += 1;
        };
        s = st.next;
    }
    if (!s.empty()) {
        buf[k] = s.shown();
        k += 1;
    }
    return buf[0..k];
}

test "hangul: syllables from the jamo of the keys" {
    var buf: [16]u21 = undefined;
    const t = std.testing;
    // 한국어: ㅎㅏㄴㄱㅜㄱㅇㅓ
    try t.expectEqualSlices(u21, &.{ '한', '국', '어' }, typed(&.{ 'ㅎ', 'ㅏ', 'ㄴ', 'ㄱ', 'ㅜ', 'ㄱ', 'ㅇ', 'ㅓ' }, &buf));
    // A pair of vowels: 과
    try t.expectEqualSlices(u21, &.{'과'}, typed(&.{ 'ㄱ', 'ㅗ', 'ㅏ' }, &buf));
    // A pair of finals, then a vowel moves the second: 닭 + ㅏ = 달가
    try t.expectEqualSlices(u21, &.{'닭'}, typed(&.{ 'ㄷ', 'ㅏ', 'ㄹ', 'ㄱ' }, &buf));
    try t.expectEqualSlices(u21, &.{ '달', '가' }, typed(&.{ 'ㄷ', 'ㅏ', 'ㄹ', 'ㄱ', 'ㅏ' }, &buf));
    // A lone vowel and a lone consonant stay jamo.
    try t.expectEqualSlices(u21, &.{ 'ㅏ', 'ㄱ', 'ㄱ' }, typed(&.{ 'ㅏ', 'ㄱ', 'ㄱ' }, &buf));
    // ㄸ is no final: 따 + ㄸ starts a new syllable.
    try t.expectEqualSlices(u21, &.{ '따', 'ㄸ' }, typed(&.{ 'ㄸ', 'ㅏ', 'ㄸ' }, &buf));
}

test "hangul: BackSpace removes the last key" {
    var s: State = .{};
    for ([_]u21{ 'ㄷ', 'ㅏ', 'ㄹ', 'ㄱ' }) |c| s = add(s, c).next;
    try std.testing.expectEqual(@as(u21, '닭'), s.shown());
    s = back(s);
    try std.testing.expectEqual(@as(u21, '달'), s.shown());
    s = back(s);
    try std.testing.expectEqual(@as(u21, '다'), s.shown());
    s = back(back(s));
    try std.testing.expect(s.empty());
}
