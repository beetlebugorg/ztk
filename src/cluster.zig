//! `::tk::startOfCluster` and `::tk::endOfCluster` of Tk 9: the start
//! and the end of the grapheme cluster at a character index of a string,
//! as generic/tkIcu.c of Tk 9.1 gives them with ICU. The clusters come
//! from the segmentation of ztcl (`ztcl.text`). The entry and the spinbox
//! bindings of Tk 9 call them, so a move of the cursor skips a whole
//! cluster, such as a letter with a combining mark.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const seg = ztcl.text;

/// The index of a cluster command: a number, end, or end-N, as a
/// character index of a string of `len` characters. Null for an empty
/// index.
pub fn indexOf(it: *ztcl.Interp, word: []const u8, len: usize) ztcl.Error!?i64 {
    if (word.len == 0) return null;
    const last: i64 = @as(i64, @intCast(len)) - 1;
    if (std.mem.eql(u8, word, "end")) return last;
    if (std.mem.startsWith(u8, word, "end-") or std.mem.startsWith(u8, word, "end+")) {
        const n = std.fmt.parseInt(i64, word[4..], 10) catch return it.fail("bad index \"{s}\": must be integer?[+-]integer? or end?[+-]integer?", .{word});
        return if (word[3] == '-') last - n else last + n;
    }
    return std.fmt.parseInt(i64, word, 10) catch it.fail("bad index \"{s}\": must be integer?[+-]integer? or end?[+-]integer?", .{word});
}

/// The byte offset of the character `ci` of `s`.
fn byteOf(s: []const u8, ci: usize) usize {
    var b: usize = 0;
    var n: usize = 0;
    while (b < s.len and n < ci) : (n += 1) b += std.unicode.utf8ByteSequenceLength(s[b]) catch 1;
    return b;
}

/// The count of characters in `s[0..b]`.
fn charOf(s: []const u8, b: usize) usize {
    var i: usize = 0;
    var n: usize = 0;
    while (i < b) : (n += 1) i += std.unicode.utf8ByteSequenceLength(s[i]) catch 1;
    return n;
}

fn chars(s: []const u8) usize {
    return charOf(s, s.len);
}

const usage_start = "::tk::startOfCluster str start ?locale?";
const usage_end = "::tk::endOfCluster str start ?locale?";

/// `::tk::startOfCluster str start ?locale?`: the start of the cluster
/// that holds the character `start`; the length of the string past its
/// end, and the empty string for an index below 0 or an empty index.
pub fn cmdStart(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 3 or argv.len > 4) return it.wrongArgs(usage_start);
    const s = try it.str(argv[1]);
    const len = chars(s);
    const i = try indexOf(it, try it.str(argv[2]), len) orelse return Value.empty;
    if (i < 0) return Value.empty;
    const ci: usize = @intCast(i);
    if (ci >= len) return .{ .int = @intCast(len) };
    return .{ .int = @intCast(charOf(s, clusterStartBytes(s, byteOf(s, ci)))) };
}

/// `::tk::endOfCluster str start ?locale?`: the end of the cluster that
/// holds the character `start`; the empty string past the end of the
/// string, and 0 for an index below 0 or an empty index.
pub fn cmdEnd(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 3 or argv.len > 4) return it.wrongArgs(usage_end);
    const s = try it.str(argv[1]);
    const len = chars(s);
    const i = try indexOf(it, try it.str(argv[2]), len) orelse return .{ .int = 0 };
    if (i < 0) return .{ .int = 0 };
    const ci: usize = @intCast(i);
    if (ci >= len) return Value.empty;
    return .{ .int = @intCast(charOf(s, seg.graphemeEnd(s, clusterStartBytes(s, byteOf(s, ci))))) };
}

/// The byte offset of the start of the cluster that holds the byte `b`.
fn clusterStartBytes(s: []const u8, b: usize) usize {
    var at: usize = 0;
    while (at < s.len) {
        const e = seg.graphemeEnd(s, at);
        if (e > b) return at;
        at = e;
    }
    return at;
}

test "cluster: a letter with a combining mark is one cluster" {
    const s = "e\u{301}x";
    try std.testing.expectEqual(@as(usize, 0), clusterStartBytes(s, 1));
    try std.testing.expectEqual(@as(usize, 3), seg.graphemeEnd(s, 0));
    try std.testing.expectEqual(@as(usize, 3), clusterStartBytes(s, 3));
}
