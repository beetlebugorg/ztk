// The flex-scroll example of docs/flex.md in Zig: 40 rows in a column that scrolls, from the CSS of a frame.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Scroll");
    _ = try ui.styleAdd(
        \\Frame.list { display: flex; flex-direction: column; overflow-y: auto; gap: 4px; padding: 8px; }
        \\Frame.list > Label { padding: 10px; border: 1px solid var(--border); border-radius: 6px; }
    );
    const list = try ztk.Frame.create(&ui, root, .{});
    try list.widget.classAdd("list");
    try list.pack(.{ .fill = .both, .expand = true });
    var buf: [16]u8 = undefined;
    for (1..41) |i| {
        const text = try std.fmt.bufPrint(&buf, "Row {d}", .{i});
        _ = try ztk.Label.create(&ui, list.widget, .{ .text = text, .anchor = .w });
    }
    try ui.run();
}
