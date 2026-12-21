//! Tests of the test commands of testcmds.zig: none by default, and the
//! records of `testembed` with `--test-commands`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const testcmds = @import("../testcmds.zig");
const t = std.testing;

test "testcmds: no test command without --test-commands (ztk#1851)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("0", try h.eval("llength [info commands testembed]"));
    // A container makes no record when the flag is off.
    _ = try h.eval("frame .f -container 1; update");
    try t.expectEqual(@as(usize, 0), h.app.embed_records.items.len);
}

test "testcmds: testembed lists the embedded windows of the app, newest first (ztk#1851)" {
    testcmds.on = true;
    defer testcmds.on = false;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The results of the Tk 8.6.16 and 9.1.0 test binaries.
    _ = try h.eval("frame .f1 -container 1 -width 20 -height 20; frame .f2 -container 1 -width 20 -height 20; pack .f1 .f2");
    try t.expectEqualStrings("{XXX .f2 {} {}} {XXX .f1 {} {}}", try h.eval("testembed"));
    _ = try h.eval("toplevel .t1 -use [winfo id .f1]");
    try t.expectEqualStrings("{XXX .f2 {} {}} {XXX .f1 {} .t1}", try h.eval("testembed"));
    _ = try h.eval("update");
    try t.expectEqualStrings("{XXX .f2 {} {}} {XXX .f1 XXX .t1}", try h.eval("testembed"));
    try t.expectEqualStrings("1", try h.eval("expr {[lindex [testembed all] 1 0] == [winfo id .f1]}"));
    _ = try h.eval("destroy .t1; update");
    try t.expectEqualStrings("{XXX .f2 {} {}}", try h.eval("testembed"));
    _ = try h.eval("destroy .f2");
    try t.expectEqualStrings("", try h.eval("testembed"));
    try t.expectEqualStrings("wrong # args: should be \"testembed ?all?\"", try h.evalError("testembed a b"));
}
