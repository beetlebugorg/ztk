//! Tests of the keys, the drags, and the undo stack of a text, and of a
//! drag past an edit: `text_keys.tcl` has the cases with the results of
//! wish 8.6.16 and 9.1.0, and runs in wish too.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "textkeys: the keys by word, page, and paragraph, the drags, and the undo stack, as in wish (ztk#2522, ztk#2524)" {
    for ([_]bool{ false, true }) |nine| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        try h.it.setTclVersion(if (nine) .v9_1 else .v8_6);
        const failed = try h.eval(@embedFile("text_keys.tcl"));
        try t.expectEqualStrings("0", failed);
    }
}

test "textkeys: a key of the app wins over a key of Emacs in a text on Linux (ztk#2524)" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("set log {}; text .t; pack .t; focus .t; update; proc key {k} {set ::log {}; .t delete 1.0 end; .t insert end {ab cd ef}; .t mark set insert 1.4; event generate .t <$k>; update; list $::log [.t get 1.0 end-1c] [.t index insert]}");
    try t.expectEqualStrings("find {ab cd ef} 1.4", try h.eval("bind . <Control-f> {lappend log find}; key Control-f"));
    try t.expectEqualStrings("{} {ab c} 1.4", try h.eval("key Control-k"));
    try t.expectEqualStrings("k {ab cd ef} 1.4", try h.eval("bind .t <Control-k> {lappend log k}; key Control-k"));
}
