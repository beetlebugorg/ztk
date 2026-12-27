//! The mark of a build in each ztk program: its version, its commit, and
//! the version of its ztcl. `ztk bundle` reads the mark of a runtime from
//! the bytes of its file, because a runtime of another system does not run
//! here. A program of a build before this mark has none.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("build_options");
const ztcl_version = @import("ztcl").version;

const head = "ztk-build-mark:";

/// The mark of this program: the head, the three values with "|" between
/// them, and a line end.
const text = (head ++ options.version ++ "|" ++ options.commit ++ "|" ++ ztcl_version ++ "\n").*;

comptime {
    // The export keeps the mark in each program and library of ztk, also in
    // one that does not have `ztk bundle`.
    @export(&text, .{ .name = "ztk_build_mark" });
}

pub const Mark = struct {
    version: []const u8,
    commit: []const u8,
    ztcl: []const u8,

    /// True when a runtime with this mark is of the build of `with`. A build
    /// with no `-Dcommit`, such as each web build, has no commit to compare.
    pub fn same(m: Mark, with: Mark) bool {
        if (!std.mem.eql(u8, m.version, with.version) or !std.mem.eql(u8, m.ztcl, with.ztcl)) return false;
        return m.commit.len == 0 or with.commit.len == 0 or std.mem.eql(u8, m.commit, with.commit);
    }
};

/// The first mark in the bytes of a program, or null. The program also has
/// the head alone, for this search.
pub fn find(bytes: []const u8) ?Mark {
    var at: usize = 0;
    while (std.mem.indexOfPos(u8, bytes, at, head)) |p| {
        at = p + head.len;
        const rest = bytes[at..@min(bytes.len, at + 200)];
        const end = std.mem.indexOfScalar(u8, rest, '\n') orelse continue;
        for (rest[0..end]) |c| {
            if (c < 0x20 or c > 0x7e) break;
        } else {
            var parts = std.mem.splitScalar(u8, rest[0..end], '|');
            const m: Mark = .{ .version = parts.first(), .commit = parts.next() orelse continue, .ztcl = parts.next() orelse continue };
            if (parts.next() == null and m.version.len > 0) return m;
        }
    }
    return null;
}

/// The mark of this program.
pub fn mine() Mark {
    return find(&text).?;
}

test "mark: the mark of a program is found in its bytes" {
    const t = std.testing;
    try t.expectEqualStrings(options.version, mine().version);
    try t.expectEqualStrings(ztcl_version, mine().ztcl);
    const m = find("\x7fELF" ++ head ++ "\x00" ++ head ++ "1.2|" ++ head ++ "1.0.0-beta.3|abc|2.0\n\x00").?;
    try t.expectEqualStrings("1.0.0-beta.3", m.version);
    try t.expectEqualStrings("abc", m.commit);
    try t.expectEqualStrings("2.0", m.ztcl);
    for ([_][]const u8{ "", "ztk 1.0.0", head, head ++ "1|2|3", head ++ "1|2\n", head ++ "1|2|3|4\n", head ++ "|2|3\n", head ++ "1\x01|2|3\n" }) |s|
        try t.expect(find(s) == null);
}

test "mark: another version, another ztcl, or another commit is another build" {
    const t = std.testing;
    const a: Mark = .{ .version = "1", .commit = "abc", .ztcl = "2" };
    try t.expect(a.same(a));
    try t.expect(a.same(.{ .version = "1", .commit = "", .ztcl = "2" }));
    try t.expect(!a.same(.{ .version = "1", .commit = "abd", .ztcl = "2" }));
    try t.expect(!a.same(.{ .version = "0", .commit = "abc", .ztcl = "2" }));
    try t.expect(!a.same(.{ .version = "1", .commit = "abc", .ztcl = "1" }));
}
