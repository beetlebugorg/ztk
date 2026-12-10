//! Tests of `wm iconphoto` with the headless backend, which records the
//! last icon that a window gets.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

test "iconphoto: the photos go to the backend" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\image create photo big -width 64 -height 64
        \\image create photo small -width 16 -height 16
        \\big put red -to 0 0 64 64
        \\wm iconphoto . -default big small
    );
    try h.update();
    try t.expectEqual(@as(usize, 2), h.head.icon_count);
    try t.expectEqual(@as(u32, 64), h.head.icon_widths[0]);
    try t.expectEqual(@as(u32, 16), h.head.icon_widths[1]);
    try t.expect(h.head.icon_default);
    try t.expect(h.head.icon_window == h.win);
    // With no image, Tk gives an error of the count of arguments.
    try t.expectEqualStrings("wrong # args: should be \"wm iconphoto window ?-default? image1 ?image2 ...?\"", try h.evalError("wm iconphoto ."));
    _ = try h.eval("wm iconphoto . small");
    try t.expectEqual(@as(usize, 1), h.head.icon_count);
    try t.expect(!h.head.icon_default);
    try t.expectEqualStrings("can't use \"nope\" as iconphoto: not a photo image", try h.evalError("wm iconphoto . nope"));
    try t.expectEqualStrings("wrong # args: should be \"wm iconphoto window ?-default? image1 ?image2 ...?\"", try h.evalError("wm iconphoto . -default"));
}

test "photo: the pixels count in the memory limit, and a GIF of 35 bytes is no image of 5 GiB" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    const too_much = "the script used too much memory";
    // The pixels came from the allocator of the App, outside the memory
    // count of the interpreter (ztk#404).
    try t.expectEqualStrings(too_much, try h.eval("catch {ztk::limit -memory 10000000 {image create photo big -width 4096 -height 4096}} e; set e"));
    try t.expectEqualStrings(too_much, try h.eval("image create photo grow; catch {ztk::limit -memory 10000000 {grow configure -width 4096 -height 4096}} e; set e"));
    try t.expectEqualStrings(too_much, try h.eval("image create photo free; catch {ztk::limit -memory 10000000 {free put red -to 0 0 4096 4096}} e; set e"));
    // A photo inside the limit, and the count goes back after its delete.
    try t.expectEqualStrings("0 64 64", try h.eval("list [catch {ztk::limit -memory 10000000 {image create photo small -width 64 -height 64}}] [image width small] [image height small]"));
    try t.expectEqualStrings("0 0 0", try h.eval("set r {}; foreach i {1 2 3} {lappend r [catch {ztk::limit -memory 10000000 {image create photo big -width 1024 -height 1024; image delete big}}]}; set r"));
    // The GIF of the issue: 35 bytes with an image block of 32,768 by
    // 32,768 pixels. The data cannot have that many pixels.
    try t.expectEqualStrings("couldn't recognize image data", try h.eval("set gif [binary decode hex 47494638396102000200800000000000ffffff2c00000000008000800002034401003b]; catch {image create photo im -data $gif} e; set e"));
    // The same GIF with its real size of 2 by 2 pixels.
    try t.expectEqualStrings("2 2", try h.eval("set gif [binary decode hex 47494638396102000200800000000000ffffff2c00000000020002000002034401003b]; image create photo ok -data $gif; list [image width ok] [image height ok]"));
}
