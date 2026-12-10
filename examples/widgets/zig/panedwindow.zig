// The panedwindow example of docs/widgets/panes.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Mail");
    const p = try ztk.Panedwindow.create(&ui, root, .{});
    const folders = try ztk.Listbox.create(&ui, p, .{ .width = 8, .activestyle = "none" });
    try folders.insert(.end, &.{ "Inbox", "Drafts", "Sent", "Archive" });
    try folders.select(.{ .at = 0 }, .{ .at = 0 });
    try folders.widget.classAdd("sidebar");
    const right = try ztk.TtkPanedwindow.create(&ui, p, .{ .orient = "vertical" });
    const list = try ztk.Listbox.create(&ui, right, .{ .height = 3 });
    try list.insert(.end, &.{ "Lunch on Friday?", "Your invoice for November", "Build 412 passed" });
    try list.select(.{ .at = 0 }, .{ .at = 0 });
    const body = try ztk.Message.create(&ui, right, .{ .width = 220, .text = "Lunch on Friday at noon? Drag a sash to resize the panes." });
    try right.widget.panedwindowAdd(.{ .child = list.widget, .weight = 1 });
    try right.widget.panedwindowAdd(.{ .child = body.widget, .weight = 2 });
    try p.widget.panedwindowAdd(.{ .child = folders.widget, .stretch = .never });
    try p.widget.panedwindowAdd(.{ .child = right.widget, .stretch = .always });
    try p.pack(.{ .fill = .both, .expand = true, .padx = 8, .pady = 8 });
    try ui.run();
}
