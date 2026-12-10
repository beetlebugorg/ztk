//! Tests of `ztk::share::sheet` with the headless backend, which records
//! the items of each sheet, and `shareAnswer`, which ends the sheet as a
//! tap of the user.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "share: show gives the items and the box of the parent, and the end runs -command" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("1", try h.eval("ztk::has share::sheet"));
    _ = try h.eval(
        \\button .b -text Share
        \\place .b -x 10 -y 20 -width 80 -height 30
        \\update
        \\proc done {d} { lappend ::got $d }
        \\ztk::share::sheet show -text "a b" -url https://example.com/x -parent .b -command done
    );
    try t.expectEqual(@as(usize, 1), h.head.shares.items.len);
    const r = h.head.shares.items[0];
    try t.expectEqualStrings("a b", r.text);
    try t.expectEqualStrings("https://example.com/x", r.url);
    try t.expectEqualStrings("", r.file);
    try t.expectEqual(@as(i32, 10), r.anchor.x);
    try t.expectEqual(@as(i32, 20), r.anchor.y);
    try t.expectEqual(@as(i32, 80), r.anchor.w);
    // One sheet at a time.
    try t.expectEqualStrings("a share sheet is open", try h.evalError("ztk::share::sheet show -text x"));
    try t.expectEqualStrings("ZTK SHARE SHEET BUSY", try h.eval("set errorCode"));
    h.head.shareAnswer(.done, "com.apple.share.Mail");
    _ = try h.eval("update");
    try t.expectEqualStrings("{status done service com.apple.share.Mail}", try h.eval("set got"));
    // A new sheet after the end, with no -command.
    _ = try h.eval("ztk::share::sheet show -url https://example.com/y");
    h.head.shareAnswer(.cancelled, "");
    _ = try h.eval("update");
    _ = try h.eval("ztk::share::sheet show -text again -command done");
    h.head.shareAnswer(.cancelled, "");
    _ = try h.eval("update");
    try t.expectEqualStrings("status cancelled service {}", try h.eval("lindex $got 1"));
}

test "share: the errors of show, and -file through the root" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("nothing to share: give -text, -url, or -file", try h.evalError("ztk::share::sheet show"));
    try t.expectEqualStrings("bad option \"-bogus\": must be -command, -file, -parent, -text, or -url", try h.evalError("ztk::share::sheet show -bogus 1"));
    try t.expectEqualStrings("unknown or ambiguous subcommand \"hide\": must be show", try h.evalError("ztk::share::sheet hide"));
    try t.expectEqualStrings("bad window path name \".nope\"", try h.evalError("ztk::share::sheet show -text x -parent .nope"));
    try t.expectEqualStrings("ztk::share::sheet -file needs the file commands", try h.evalError("ztk::share::sheet show -file a.txt"));
    try h.it.allow(@backingInt(ztcl.interp.Capability.file));
    try ztcl.fsroot.setHost(&h.it);
    try t.expectEqualStrings("no file \"no-such-file.txt\"", try h.evalError("ztk::share::sheet show -file no-such-file.txt"));
    _ = try h.eval("ztk::share::sheet show -file build.zig");
    const want = try h.eval("file join [pwd] build.zig");
    try t.expectEqualStrings(want, h.head.shares.items[0].file);
}
