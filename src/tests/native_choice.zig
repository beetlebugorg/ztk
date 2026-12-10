//! Tests of the segmented control and the picker of `ztk::ios` and
//! `ztk::android` (ztk#916) on the fake native views of the headless
//! backend: the requests of the classes, the order of `-items` and
//! `-selected`, and the kinds of `add`. Also the insert and the delete of
//! rows of a list screen (ztk#915).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "native choice: segmented and picker send their items first" {
    for ([_][]const u8{ "ios", "android" }) |ns| {
        var h: Harness = undefined;
        try h.initNative(ns);
        defer h.deinit();
        var buf: [256]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "set s [ztk::{s}::Screen new]", .{ns}));
        const log = &h.head.native.?.log;
        log.clearRetainingCapacity();
        _ = try h.eval("set seg [$s add segmented -selected 1 -items {Raw Graded} -command {apply {{c} {set ::seg $c}}}]");
        try t.expectEqualStrings("new segmented\nset 2 items Raw\nGraded\nset 2 selected 1\nadd 1 2\n", log.items);
        log.clearRetainingCapacity();
        _ = try h.eval("$seg invoke 0");
        try t.expectEqualStrings("set 2 selected 0\nsend 2 quiet\n", log.items);
        log.clearRetainingCapacity();
        _ = try h.eval("set p [$s add picker -items {10 9.5}]");
        try t.expectEqualStrings("new picker\nset 3 items 10\n9.5\nadd 1 3\n", log.items);
        const kinds = if (std.mem.eql(u8, ns, "ios")) "picker, segmented, slider, stack" else "picker, segmented, stack";
        try t.expectEqualStrings(try std.fmt.bufPrint(&buf, "1 {{bad kind \"dial\": must be button, datepicker, image, label, {s}, switch, textfield, or textview}}", .{kinds}), try h.eval("list [catch {$s add dial} e] $e"));
    }
}

test "native list: insertRows and deleteRows send the rows, and the list asks again" {
    for ([_][]const u8{ "ios", "android" }) |ns| {
        var h: Harness = undefined;
        try h.initNative(ns);
        defer h.deinit();
        var buf: [512]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf,
            \\oo::class create Plants {{
            \\    superclass ztk::{s}::ListScreen
            \\    variable items asked
            \\    constructor {{}} {{ set items {{Basil Mint}}; set asked {{}}; next -title Plants }}
            \\    method rows {{section}} {{ llength $items }}
            \\    method cell {{section row cell}} {{ lappend asked $row; $cell configure -text [lindex $items $row] }}
            \\    method plant {{}} {{ set items [linsert $items 1 Sage Dill]; my insertRows 0 {{1 2}} }}
            \\    method asked {{}} {{ return $asked }}
            \\}}
            \\set p [Plants new]
        , .{ns}));
        const log = &h.head.native.?.log;
        log.clearRetainingCapacity();
        _ = try h.eval("$p plant");
        try t.expectEqualStrings("insert 1 0 1 2\ncell 1 text Sage\ncell 1 text Dill\n", log.items);
        try t.expectEqualStrings("1 2", try h.eval("$p asked"));
        log.clearRetainingCapacity();
        _ = try h.eval("$p deleteRows 0 {0 3}");
        try t.expectEqualStrings("delete 1 0 0 3\n", log.items);
    }
}

test "native slider: range first, clamped value, and -command with the value" {
    var h: Harness = undefined;
    try h.initNative("ios");
    defer h.deinit();
    _ = try h.eval("set s [ztk::ios::Screen new]");
    const log = &h.head.native.?.log;
    log.clearRetainingCapacity();
    _ = try h.eval("set sl [$s add slider -value 0.6 -from 0.5 -to 0.75 -command {apply {{v} {lappend ::got $v}}}]");
    try t.expectEqualStrings("new slider\nset 2 from 0.5\nset 2 to 0.75\nset 2 value 0.6\nadd 1 2\n", log.items);
    try t.expectEqualStrings("0.6", try h.eval("$sl cget -value"));
    // invoke clamps the value to the range and runs -command at once.
    try t.expectEqualStrings("0.7 0.75", try h.eval("$sl invoke 0.7; $sl invoke 2; set ::got"));
    try t.expectEqualStrings("0.5", try h.eval("$sl configure -value -1; $sl cget -value"));
    // The events of a drag: each change, and the end of the drag.
    _ = try h.eval("set ::got {}; ztk::ios::_event 2 action; ztk::ios::_event 2 changed");
    try t.expectEqualStrings("0.5 0.5", try h.eval("set ::got"));
    try t.expectEqualStrings("1 {expected floating-point number but got \"loud\"}", try h.eval("list [catch {$sl configure -to loud} e] $e"));
    try t.expectEqualStrings("1 {unknown option \"-step\": must be -accessibilityHint, -accessibilityLabel, -command, -enabled, -from, -hidden, -to, or -value}", try h.eval("list [catch {$sl configure -step 1} e] $e"));
    try t.expectEqualStrings("1 {bad kind \"dial\": must be button, datepicker, image, label, picker, segmented, slider, stack, switch, textfield, or textview}", try h.eval("list [catch {$s add dial} e] $e"));
}
