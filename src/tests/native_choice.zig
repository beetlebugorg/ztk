//! Tests of the segmented control and the picker of `ztk::ios` and
//! `ztk::android` (ztk#916) on the fake native views of the headless
//! backend: the requests of the classes, the order of `-items` and
//! `-selected`, and the kinds of `add`.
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
        try t.expectEqualStrings("set 2 selected 0\nsend 2\n", log.items);
        log.clearRetainingCapacity();
        _ = try h.eval("set p [$s add picker -items {10 9.5}]");
        try t.expectEqualStrings("new picker\nset 3 items 10\n9.5\nadd 1 3\n", log.items);
        try t.expectEqualStrings("1 {bad kind \"dial\": must be button, datepicker, image, label, picker, segmented, stack, switch, textfield, or textview}", try h.eval("list [catch {$s add dial} e] $e"));
    }
}
