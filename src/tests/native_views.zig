//! The Tcl classes of the native views of a phone (`native/ios/`) on the
//! fake views of the headless backend (`platform/headless_native.zig`):
//! the requests that each class sends to the backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;

test "native views: an image view gets the pixels of a photo, its fit, and its height (#919)" {
    for ([_][]const u8{ "ios", "android" }) |ns| {
        var h: Harness = undefined;
        try h.initNative(ns);
        defer h.deinit();
        const log = &h.head.native.?.log;
        const pre = try std.fmt.allocPrint(t.allocator, "set p [image create photo -width 40 -height 30]; $p put red -to 0 0 40 30; set s [ztk::{s}::Screen new]", .{ns});
        defer t.allocator.free(pre);
        _ = try h.eval(pre);
        log.clearRetainingCapacity();
        const add = try std.fmt.allocPrint(t.allocator, "set i [$s add image -image $p -fit fill -height 120]; list [info object class $i] [$i cget -image] [$i cget -fit] [$i cget -height]", .{});
        defer t.allocator.free(add);
        const want_class = try std.fmt.allocPrint(t.allocator, "::ztk::{s}::Image", .{ns});
        defer t.allocator.free(want_class);
        const got = try h.eval(add);
        try t.expect(std.mem.startsWith(u8, got, want_class));
        try t.expect(std.mem.endsWith(u8, got, " fill 120"));
        // The photo goes to the backend as its size, its density, and
        // its pixels (the fake logs the size).
        try t.expectEqualStrings(
            \\new image
            \\set 2 image 40x30@1
            \\set 2 fit fill
            \\set 2 height 120
            \\add 1 2
            \\
        , log.items);
        // A new photo after a change, and no image.
        log.clearRetainingCapacity();
        _ = try h.eval("$p configure -width 8 -height 4; $i configure -image $p; $i configure -image {}");
        try t.expectEqualStrings(
            \\set 2 image 8x4@1
            \\set 2 image 
            \\
        , log.items);
        // A name of no photo is an error, and the view keeps its image.
        try t.expectEqualStrings("1 {image \"nosuch\" doesn't exist}", try h.eval("list [catch {$i configure -image nosuch} e] $e"));
        const bad = try std.fmt.allocPrint(t.allocator, "catch {{$s add photo}} e; set e", .{});
        defer t.allocator.free(bad);
        const kinds = if (std.mem.eql(u8, ns, "ios")) "segmented, slider, stack" else "segmented, stack";
        const want_bad = try std.fmt.allocPrint(t.allocator, "bad kind \"photo\": must be button, datepicker, image, label, picker, {s}, switch, textfield, or textview", .{kinds});
        defer t.allocator.free(want_bad);
        try t.expectEqualStrings(want_bad, try h.eval(bad));
    }
}
