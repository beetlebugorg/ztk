//! Tests of the Zig API (src/api/ui.zig) on the headless backend.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const api = @import("../api/ui.zig");
const t = std.testing;

test "api: a frame and a label, set, get, pack, and destroy" {
    var ui: api.Ui = undefined;
    try ui.init(t.allocator, .{ .headless = true, .io = t.io });
    defer ui.deinit();
    try ui.title("Hello");
    const f = try ui.frame(ui.root(), .{ .width = 200, .height = 100 });
    try f.w.pack(.{ .fill = .both, .expand = true });
    const l = try ui.label(f.w, .{ .text = "Hello", .anchor = .w });
    try l.w.pack(.{ .side = .top, .padx = 4 });
    try t.expectEqualStrings("Hello", try l.text());
    try l.set(.{ .text = "Bye" });
    try t.expectEqualStrings("Bye", try l.text());
    // Only the fields that are not null change.
    try t.expectEqualStrings("w", try l.w.get("anchor"));
    try l.w.destroy();
    try t.expectError(error.Destroyed, l.set(.{ .text = "x" }));
    try t.expectError(error.Refused, ui.label(f.w, .{ .wraplength = -1, .text = "ok", .foreground = "not-a-color" }));
}

test "api: the accessible name, from Zig and from Tcl" {
    var ui: api.Ui = undefined;
    try ui.init(t.allocator, .{ .headless = true, .io = t.io });
    defer ui.deinit();
    const l = try ui.label(ui.root(), .{ .text = "★", .a11y = .{ .name = "Favorite", .description = "Marks the item" } });
    var buf: [64]u8 = undefined;
    const script = try std.fmt.bufPrint(&buf, "ztk::accessible {s}", .{l.w.path});
    try t.expectEqualStrings("-name Favorite -description {Marks the item}", try ui.it.str(try ui.it.eval(script)));
    _ = try ui.it.eval("label .x -text Plain; ztk::accessible .x -name {Plain label}");
    try t.expectEqualStrings("Plain label", try ui.it.str(try ui.it.eval("lindex [ztk::accessible .x] 1")));
}
