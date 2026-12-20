//! The pinyin input method of the Chinese layout of the on-screen
//! keyboard (ztk#2431): the letters of a reading give the characters of
//! its first syllable as the candidates. The table is data/pinyin.txt,
//! which tools/unihan-pinyin.tcl writes from Unihan
//! (docs/references/unihan-pinyin.md).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const data = @embedFile("data/pinyin.txt");

/// The characters of the syllable `py`, as UTF-8, or null.
fn charsOf(py: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |l| {
        if (l.len == 0 or l[0] == '#') continue;
        const tab = std.mem.indexOfScalar(u8, l, '\t') orelse continue;
        if (std.mem.eql(u8, l[0..tab], py)) return l[tab + 1 ..];
    }
    return null;
}

/// The length of the longest syllable of the table at the start of the
/// reading `r`, or 0.
pub fn syllable(r: []const u8) usize {
    var n = @min(r.len, 6);
    while (n > 0) : (n -= 1) {
        if (charsOf(r[0..n]) != null) return n;
    }
    return 0;
}

/// The candidates of the reading `r`: the characters of its first
/// syllable, as UTF-8, else of each syllable that starts with `r` while
/// the reading is short of a syllable. The list of the last case is cut
/// at `buf`.
pub fn candidates(r: []const u8, buf: []u8) []const u8 {
    const n = syllable(r);
    if (n > 0) return charsOf(r[0..n]).?;
    var k: usize = 0;
    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |l| {
        if (l.len == 0 or l[0] == '#') continue;
        const tab = std.mem.indexOfScalar(u8, l, '\t') orelse continue;
        if (!std.mem.startsWith(u8, l[0..tab], r)) continue;
        const c = l[tab + 1 ..];
        if (k + c.len > buf.len) break;
        @memcpy(buf[k .. k + c.len], c);
        k += c.len;
    }
    return buf[0..k];
}

test "pinyin: the candidates of a reading" {
    const t = std.testing;
    var buf: [256]u8 = undefined;
    try t.expect(std.mem.indexOf(u8, candidates("zhong", &buf), "中") != null);
    try t.expect(std.mem.indexOf(u8, candidates("lv", &buf), "绿") != null);
    // The first syllable of a longer reading.
    try t.expectEqual(@as(usize, 2), syllable("nihao"));
    try t.expect(std.mem.indexOf(u8, candidates("nihao", &buf), "你") != null);
    // A reading short of a syllable gives the syllables that start with it.
    try t.expect(std.mem.indexOf(u8, candidates("zho", &buf), "中") != null);
    // The commonest character of a syllable comes first.
    try t.expect(std.mem.startsWith(u8, candidates("shi", &buf), "是"));
    try t.expect(std.mem.startsWith(u8, candidates("de", &buf), "的"));
}
