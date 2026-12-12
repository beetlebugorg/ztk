// The flex-cards example of docs/flex.md in Zig: six cards that wrap, from the CSS of a frame.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Cards");
    _ = try ui.styleAdd(
        \\Frame.cards { display: flex; flex-wrap: wrap; align-content: flex-start; gap: 8px; padding: 8px; }
        \\Frame.cards > Label { flex: 1 1 100px; padding: 12px; border: 1px solid var(--border); border-radius: 8px; }
    );
    const cards = try ztk.Frame.create(&ui, root, .{});
    try cards.widget.classAdd("cards");
    try cards.pack(.{ .fill = .both, .expand = true });
    for ([_][]const u8{ "Mercury", "Venus", "Earth", "Mars", "Jupiter", "Saturn" }) |planet| {
        _ = try ztk.Label.create(&ui, cards.widget, .{ .text = planet });
    }
    try ui.run();
}
