// The flex-toolbar example of docs/flex.md in Zig: a toolbar with the flex command: a space that grows pushes the search field to the right end.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Toolbar");
    const bar = try ztk.Frame.create(&ui, root, .{});
    try bar.pack(.{ .fill = .x });
    try bar.widget.flexContainer(.{ .gap = "8", .padding = "8", .align_ = "center" });
    const new = try ztk.TtkButton.create(&ui, bar.widget, .{ .text = "New" });
    const open = try ztk.TtkButton.create(&ui, bar.widget, .{ .text = "Open" });
    const space = try ztk.Frame.create(&ui, bar.widget, .{});
    const find = try ztk.TtkEntry.create(&ui, bar.widget, .{ .width = 12 });
    try new.widget.flexItem(.{ .shrink = 0 });
    try open.widget.flexItem(.{ .shrink = 0 });
    try space.widget.flexItem(.{ .grow = 1 });
    try find.widget.flexItem(.{ .basis = "120" });
    try ui.run();
}
