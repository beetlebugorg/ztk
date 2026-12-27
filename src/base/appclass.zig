//! The class of `.` from the name of a program, as Tk makes it with
//! Tcl_UtfToTitle: the first letter in title case and each letter after
//! it in lower case. `FooBAR` gives `Foobar`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ucd = @import("ztcl").ucd;

/// The class of `name` in `buf`. A name that is longer than `buf` ends
/// after the last full character that fits, and a byte that is no UTF-8
/// stays as it is.
pub fn of(buf: []u8, name: []const u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < name.len) {
        const len = std.unicode.utf8ByteSequenceLength(name[i]) catch 0;
        const cp: ?u21 = if (len > 0 and i + len <= name.len) std.unicode.utf8Decode(name[i..][0..len]) catch null else null;
        if (cp) |c| {
            const to = if (i == 0) ucd.toTitle(c) else ucd.toLowerAfterTitle(c);
            const w = std.unicode.utf8CodepointSequenceLength(to) catch return buf[0..n];
            if (n + w > buf.len) return buf[0..n];
            n += std.unicode.utf8Encode(to, buf[n..]) catch return buf[0..n];
            i += len;
        } else {
            if (n == buf.len) return buf[0..n];
            buf[n] = name[i];
            n += 1;
            i += 1;
        }
    }
    return buf[0..n];
}

test "the class of a program has one capital letter" {
    var buf: [16]u8 = undefined;
    // The first three values come from wish 8.6.14 and 9.1.0 with -name.
    const cases = [_][2][]const u8{
        .{ "FooBAR", "Foobar" },                           .{ "\xc3\xa9COLE x", "\xc3\x89cole x" }, .{ "a", "A" },
        .{ "", "" },                                       .{ "x\xff", "X\xff" },                   .{ "ABCDEFGHIJKLMNOPQRS", "Abcdefghijklmnop" },
        .{ "abcdefghijklmno\xc3\xa9", "Abcdefghijklmno" },
    };
    for (cases) |c| try std.testing.expectEqualStrings(c[1], of(&buf, c[0]));
}
