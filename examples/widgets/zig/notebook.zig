// The notebook example of docs/widgets/panes.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Preferences");
    const n = try ztk.Notebook.create(&ui, root, .{});
    var pages: [3]ztk.Frame = undefined;
    for ([_][]const u8{ "General", "Network", "Advanced" }, &pages) |title, *p| {
        p.* = try ztk.Frame.create(&ui, n, .{ .padx = 16, .pady = 12 });
        try n.add(p.*, .{ .text = title, .underline = 0 });
    }
    const switches = [_][]const u8{ "Open at login", "Show in the menu bar", "Play sounds" };
    for (switches, 0..) |text, i| {
        const c = try ztk.Checkbutton.create(&ui, pages[0], .{ .text = text, .variable = try ui.variable(bool, i == 0) });
        try c.widget.classAdd("switch");
        try c.pack(.{ .anchor = .w, .pady = 4 });
    }
    const proxy = try ui.variable([]const u8, "none");
    for ([_][2][]const u8{ .{ "none", "No proxy" }, .{ "system", "Use the system proxy" } }) |v| {
        const r = try ztk.Radiobutton.create(&ui, pages[1], .{ .text = v[1], .variable = proxy, .value = v[0] });
        try r.pack(.{ .anchor = .w, .pady = 4 });
    }
    try n.setTab(pages[2], .{ .state = .disabled });
    try n.pack(.{ .fill = .both, .expand = true, .padx = 8, .pady = 8 });
    try ui.run();
}
