//! The input method of the Japanese layout of the on-screen keyboard
//! (ztk#2431): the romaji of the keys gives hiragana as it is typed, and
//! the candidates of a reading are its words in kanji, from the list by
//! hand data/kana.txt, then the reading in katakana and in hiragana.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const data = @embedFile("data/kana.txt");

/// The romaji of each kana, the longest first in each group of a start.
const Rule = struct { []const u8, []const u8 };

const rules = [_]Rule{
    .{ "kya", "きゃ" },
    .{ "kyu", "きゅ" },
    .{ "kyo", "きょ" },
    .{ "sha", "しゃ" },
    .{ "shu", "しゅ" },
    .{ "sho", "しょ" },
    .{ "shi", "し" },
    .{ "sya", "しゃ" },
    .{ "syu", "しゅ" },
    .{ "syo", "しょ" },
    .{ "cha", "ちゃ" },
    .{ "chu", "ちゅ" },
    .{ "cho", "ちょ" },
    .{ "chi", "ち" },
    .{ "tya", "ちゃ" },
    .{ "tyu", "ちゅ" },
    .{ "tyo", "ちょ" },
    .{ "tsu", "つ" },
    .{ "nya", "にゃ" },
    .{ "nyu", "にゅ" },
    .{ "nyo", "にょ" },
    .{ "hya", "ひゃ" },
    .{ "hyu", "ひゅ" },
    .{ "hyo", "ひょ" },
    .{ "mya", "みゃ" },
    .{ "myu", "みゅ" },
    .{ "myo", "みょ" },
    .{ "rya", "りゃ" },
    .{ "ryu", "りゅ" },
    .{ "ryo", "りょ" },
    .{ "gya", "ぎゃ" },
    .{ "gyu", "ぎゅ" },
    .{ "gyo", "ぎょ" },
    .{ "ja", "じゃ" },
    .{ "ju", "じゅ" },
    .{ "jo", "じょ" },
    .{ "ji", "じ" },
    .{ "jya", "じゃ" },
    .{ "jyu", "じゅ" },
    .{ "jyo", "じょ" },
    .{ "bya", "びゃ" },
    .{ "byu", "びゅ" },
    .{ "byo", "びょ" },
    .{ "pya", "ぴゃ" },
    .{ "pyu", "ぴゅ" },
    .{ "pyo", "ぴょ" },
    .{ "ka", "か" },
    .{ "ki", "き" },
    .{ "ku", "く" },
    .{ "ke", "け" },
    .{ "ko", "こ" },
    .{ "sa", "さ" },
    .{ "si", "し" },
    .{ "su", "す" },
    .{ "se", "せ" },
    .{ "so", "そ" },
    .{ "ta", "た" },
    .{ "ti", "ち" },
    .{ "tu", "つ" },
    .{ "te", "て" },
    .{ "to", "と" },
    .{ "na", "な" },
    .{ "ni", "に" },
    .{ "nu", "ぬ" },
    .{ "ne", "ね" },
    .{ "no", "の" },
    .{ "ha", "は" },
    .{ "hi", "ひ" },
    .{ "fu", "ふ" },
    .{ "hu", "ふ" },
    .{ "he", "へ" },
    .{ "ho", "ほ" },
    .{ "ma", "ま" },
    .{ "mi", "み" },
    .{ "mu", "む" },
    .{ "me", "め" },
    .{ "mo", "も" },
    .{ "ya", "や" },
    .{ "yu", "ゆ" },
    .{ "yo", "よ" },
    .{ "ra", "ら" },
    .{ "ri", "り" },
    .{ "ru", "る" },
    .{ "re", "れ" },
    .{ "ro", "ろ" },
    .{ "wa", "わ" },
    .{ "wo", "を" },
    .{ "ga", "が" },
    .{ "gi", "ぎ" },
    .{ "gu", "ぐ" },
    .{ "ge", "げ" },
    .{ "go", "ご" },
    .{ "za", "ざ" },
    .{ "zi", "じ" },
    .{ "zu", "ず" },
    .{ "ze", "ぜ" },
    .{ "zo", "ぞ" },
    .{ "da", "だ" },
    .{ "di", "ぢ" },
    .{ "du", "づ" },
    .{ "de", "で" },
    .{ "do", "ど" },
    .{ "ba", "ば" },
    .{ "bi", "び" },
    .{ "bu", "ぶ" },
    .{ "be", "べ" },
    .{ "bo", "ぼ" },
    .{ "pa", "ぱ" },
    .{ "pi", "ぴ" },
    .{ "pu", "ぷ" },
    .{ "pe", "ぺ" },
    .{ "po", "ぽ" },
    .{ "nn", "ん" },
    .{ "a", "あ" },
    .{ "i", "い" },
    .{ "u", "う" },
    .{ "e", "え" },
    .{ "o", "お" },
};

fn isVowel(c: u8) bool {
    return c == 'a' or c == 'i' or c == 'u' or c == 'e' or c == 'o';
}

/// The hiragana of the romaji `r` in `buf`. A double consonant gives っ,
/// n before a consonant gives ん, and the letters that do not yet make
/// a kana stay as they are.
pub fn toKana(r: []const u8, buf: []u8) []const u8 {
    var i: usize = 0;
    var k: usize = 0;
    outer: while (i < r.len) {
        const c = r[i];
        // A double consonant other than n: a small tsu.
        if (i + 1 < r.len and r[i + 1] == c and !isVowel(c) and c != 'n') {
            k += put(buf[k..], "っ");
            i += 1;
            continue;
        }
        // n before a consonant other than y: ん.
        if (c == 'n' and i + 1 < r.len and !isVowel(r[i + 1]) and r[i + 1] != 'y' and r[i + 1] != 'n') {
            k += put(buf[k..], "ん");
            i += 1;
            continue;
        }
        for (rules) |rule| {
            if (std.mem.startsWith(u8, r[i..], rule[0])) {
                k += put(buf[k..], rule[1]);
                i += rule[0].len;
                continue :outer;
            }
        }
        k += put(buf[k..], r[i .. i + 1]);
        i += 1;
    }
    return buf[0..k];
}

fn put(dst: []u8, s: []const u8) usize {
    const n = @min(s.len, dst.len);
    @memcpy(dst[0..n], s[0..n]);
    return n;
}

/// The katakana of the hiragana `h` in `buf`: each hiragana from ぁ to ゖ
/// moves by 0x60.
pub fn toKatakana(h: []const u8, buf: []u8) []const u8 {
    var k: usize = 0;
    var it = (std.unicode.Utf8View.init(h) catch return h).iterator();
    while (it.nextCodepoint()) |c| {
        const o: u21 = if (c >= 0x3041 and c <= 0x3096) c + 0x60 else c;
        var tmp: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(o, &tmp) catch continue;
        if (k + n > buf.len) break;
        @memcpy(buf[k .. k + n], tmp[0..n]);
        k += n;
    }
    return buf[0..k];
}

/// The words of the reading `h` (hiragana) in the list, split by spaces,
/// or an empty text.
pub fn words(h: []const u8) []const u8 {
    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |l| {
        if (l.len == 0 or l[0] == '#') continue;
        const tab = std.mem.indexOfScalar(u8, l, '\t') orelse continue;
        if (std.mem.eql(u8, l[0..tab], h)) return l[tab + 1 ..];
    }
    return "";
}

test "kana: the romaji gives hiragana" {
    const t = std.testing;
    var buf: [64]u8 = undefined;
    try t.expectEqualStrings("にほんご", toKana("nihongo", &buf));
    try t.expectEqualStrings("きょう", toKana("kyou", &buf));
    try t.expectEqualStrings("がっこう", toKana("gakkou", &buf));
    try t.expectEqualStrings("しんぶん", toKana("shinbunn", &buf));
    try t.expectEqualStrings("こんにちは", toKana("konnnichiha", &buf));
    // Letters that do not yet make a kana stay.
    try t.expectEqualStrings("かn", toKana("kan", &buf));
    try t.expectEqualStrings("k", toKana("k", &buf));
    var kb: [64]u8 = undefined;
    try t.expectEqualStrings("ニホン", toKatakana("にほん", &kb));
}

test "kana: the words of a reading" {
    try std.testing.expect(std.mem.indexOf(u8, words("にほん"), "日本") != null);
    try std.testing.expectEqualStrings("", words("ぬぬぬ"));
}
