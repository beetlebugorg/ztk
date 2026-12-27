//! Tests of the word keys of a text widget (ztk#2522): the places of
//! wish 8.6.16 and wish 9.1.0 for random texts with embedded windows and
//! elided characters (`textwords.tcl`), the word commands of Tk 9.1, the
//! deletes to a word, and `+ N display chars` at a window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn start(h: *Harness, tcl9: bool) !void {
    if (tcl9) try h.initTcl9() else try h.init();
}

fn expect(h: *Harness, script: []const u8, want: []const u8) !void {
    const got = try h.eval(script);
    t.expectEqualStrings(want, got) catch |e| {
        std.debug.print("in: {s}\n", .{script});
        return e;
    };
}

test "textwords: the word keys go to the places of wish" {
    // The keys with Meta are for Linux only.
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    for ([_]bool{ false, true }) |tcl9| {
        var h: Harness = undefined;
        try start(&h, tcl9);
        defer h.deinit();
        _ = try h.eval("set word_keys_test 1");
        _ = try h.eval(@embedFile("textwords.tcl"));
        const got = try h.eval("word_keys 40");
        const want: []const u8 = if (tcl9) @embedFile("textwords-91.txt") else @embedFile("textwords-86.txt");
        var g = std.mem.splitScalar(u8, got, '\n');
        var w = std.mem.splitScalar(u8, std.mem.trimEnd(u8, want, "\n"), '\n');
        var n: usize = 0;
        while (w.next()) |line| : (n += 1) try t.expectEqualStrings(line, g.next() orelse "");
        try t.expectEqual(@as(usize, 240), n);
        try t.expect(g.next() == null);
    }
}

test "textwords: the word commands of Tk 9.1" {
    var h: Harness = undefined;
    try start(&h, true);
    defer h.deinit();
    _ = try h.eval("proc all {op s} {lmap i {-1 0 1 2 3 4 5 6 end end-1} {tk::$op $s $i}}");
    for ([_][2][]const u8{
        .{ "all startOfPreviousWord {ab, cd}", "{} {} 0 0 2 2 4 4 4 2" },
        .{ "all endOfWord {ab, cd}", "3 3 3 3 {} {} {} {} {} {}" },
        .{ "all startOfNextWord {ab, cd}", "2 2 2 4 4 {} {} {} {} {}" },
        .{ "all startOfPreviousWord {don't x}", "{} {} 0 0 0 0 0 0 0 0" },
        .{ "all startOfNextWord {don't x}", "6 6 6 6 6 6 6 {} {} 6" },
        .{ "all startOfPreviousWord \"\\n\\nab\\n\"", "{} {} 0 0 2 2 2 2 2 2" },
        .{ "all endOfWord \"\\n\\nab\\n\"", "1 1 4 4 4 {} {} {} {} 4" },
        .{ "all startOfNextWord \"\\t \\u2003x\"", "3 3 3 3 {} {} {} {} {} 3" },
        .{ "tk::startOfNextWord {} 0", "" },
        .{ "tk::endOfWord {a b, c} 2 en", "4" },
        .{ "catch {tk::endOfWord a} m; set m", "wrong # args: should be \"::tk::endOfWord str start ?locale?\"" },
    }) |c| try expect(&h, c[0], c[1]);
}

test "textwords: hidden text after the cursor, and a delete with no next word" {
    for ([_]bool{ false, true }) |tcl9| {
        var h: Harness = undefined;
        try start(&h, tcl9);
        defer h.deinit();
        _ = try h.eval(
            \\pack [text .t]; update; focus -force .t; update
            \\.t tag configure h -elide 1
            \\proc key {e} {
            \\    .t delete 1.0 end; .t insert end "abc def"; .t tag add h 1.4 end; .t mark set insert 1.4
            \\    event generate .t $e
            \\    .t index insert
            \\}
            \\proc cut {} {
            \\    .t delete 1.0 end; .t insert end "ab\n, "; .t mark set insert 2.0
            \\    event generate .t <Meta-d>; .t get 1.0 end-1c
            \\}
        );
        // With no character that shows after the cursor, it goes to the end.
        try expect(&h, "key <Control-Right>", "1.7");
        if (builtin.os.tag == .linux) try expect(&h, "cut", "ab");
        try expect(&h, ".t tag remove h 1.0 end; .t delete 1.0 end; .t insert end ab; .t mark set insert 1.2; event generate .t <Control-Shift-Right>; list [.t index insert] [.t tag ranges sel]", "1.2 {1.2 2.0}");
    }
}

test "textwords: Meta deletes to a word" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    for ([_]bool{ false, true }) |tcl9| {
        var h: Harness = undefined;
        try start(&h, tcl9);
        defer h.deinit();
        _ = try h.eval(
            \\pack [text .t]; update; focus -force .t; update
            \\proc key {e} {
            \\    .t delete 1.0 end; .t insert 1.0 "ab, cd.ef gh  ij\nkl mn"; .t mark set insert 1.8
            \\    event generate .t $e
            \\    list [.t index insert] [.t get 1.0 1.end]
            \\}
        );
        try expect(&h, "key <Meta-d>", if (tcl9) "1.8 {ab, cd.egh  ij}" else "1.8 {ab, cd.e gh  ij}");
        try expect(&h, "key <Meta-BackSpace>", "1.4 {ab, f gh  ij}");
        try expect(&h, "key <Meta-Delete>", "1.4 {ab, f gh  ij}");
        try expect(&h, "key <Meta-less>", "1.0 {ab, cd.ef gh  ij}");
        try expect(&h, "key <Meta-greater>", "2.5 {ab, cd.ef gh  ij}");
    }
}

test "textwords: a move by characters that count lands after a window" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\text .t; .t insert end "abcdef\ngh"
        \\.t window create 1.1 -window [label .t.a]
        \\.t window create 1.1 -window [label .t.b]
        \\proc at {base sign mode} {lmap i {0 1 2 3} {.t index "$base $sign $i $mode"}}
    );
    try expect(&h, "at 1.0 + {any chars}", "1.0 1.3 1.4 1.5");
    try expect(&h, "at 1.1 + {display chars}", "1.3 1.4 1.5 1.6");
    try expect(&h, "at 1.1 + {display indices}", "1.1 1.2 1.3 1.4");
    try expect(&h, "at 1.4 - {any chars}", "1.4 1.3 1.0 1.0");
    try expect(&h, "at 1.2 - {display chars}", "1.1 1.0 1.0 1.0");
}
