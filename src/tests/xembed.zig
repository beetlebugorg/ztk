//! Tests of `toplevel -use` across processes (xembed.zig): the messages
//! of each side, given to one app as the display would give them.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const xembed = @import("../xembed.zig");
const t = std.testing;

fn msg(h: *Harness, fields: []const []const u8) ![]const u8 {
    var arena = std.heap.ArenaAllocator.init(t.allocator);
    defer arena.deinit();
    const ans = xembed.message(h.app, arena.allocator(), fields);
    return t.allocator.dupe(u8, ans);
}

test "xembed: a container takes the size that the toplevel of another process asks" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -container 1 -width 200 -height 50; pack .f; update");
    const id = try t.allocator.dupe(u8, try h.eval("winfo id .f"));
    defer t.allocator.free(id);
    t.allocator.free(try msg(&h, &.{ "attach", id, "0x1" }));
    const ans = try msg(&h, &.{ "req", id, "300", "120" });
    defer t.allocator.free(ans);
    try t.expectEqualStrings("300 120", ans);
    try t.expectEqualStrings("300 120", try h.eval("update; list [winfo width .f] [winfo height .f]"));
    // The toplevel goes, and the container goes with it.
    t.allocator.free(try msg(&h, &.{ "gone", id }));
    try t.expectEqualStrings("0", try h.eval("winfo exists .f"));
}

test "xembed: a container of a fixed size answers with its size" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -container 1; place .f -width 200 -height 200; update");
    const id = try t.allocator.dupe(u8, try h.eval("winfo id .f"));
    defer t.allocator.free(id);
    t.allocator.free(try msg(&h, &.{ "attach", id, "0x1" }));
    const ans = try msg(&h, &.{ "req", id, "300", "120" });
    defer t.allocator.free(ans);
    try t.expectEqualStrings("200 200", ans);
}

test "xembed: a key of the other process goes to the focus as a sent event" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("frame .f -container 1 -width 100 -height 50; pack .f; focus -force .; bind . <KeyPress> {set k {%A %E}}; update");
    const id = try t.allocator.dupe(u8, try h.eval("winfo id .f"));
    defer t.allocator.free(id);
    t.allocator.free(try msg(&h, &.{ "attach", id, "0x1" }));
    t.allocator.free(try msg(&h, &.{ "key", id, "press", "97" }));
    try t.expectEqualStrings("a 1", try h.eval("set k"));
}

test "xembed: a message for no window of the app does nothing" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    t.allocator.free(try msg(&h, &.{ "req", "0x1", "300", "120" }));
    t.allocator.free(try msg(&h, &.{ "attach", "junk", "0x1" }));
    t.allocator.free(try msg(&h, &.{"gone"}));
    try t.expectEqualStrings("1", try h.eval("winfo exists ."));
}
