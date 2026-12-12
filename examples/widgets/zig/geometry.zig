// The geometry example of docs/widgets/geometry.md in Zig: pack, grid,
// and place in one window.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Contact");
    _ = try ui.styleAdd("Label.badge { background: var(--accent); color: var(--accent-fg); border-radius: 9px; padding: 1px 8px; font-size: 11px; }");

    // pack: a toolbar at the top, a status line at the bottom.
    const bar = try ztk.Frame.create(&ui, root, .{});
    for ([_][]const u8{ "New", "Open" }) |text| {
        const b = try ztk.Button.create(&ui, bar.widget, .{ .text = text });
        try b.pack(.{ .side = .left, .padx = 0, .padx_right = 8 });
    }
    try bar.pack(.{ .side = .top, .fill = .x, .padx = 16, .pady = 16, .pady_bottom = 8 });
    const status = try ztk.Label.create(&ui, root, .{ .text = "Ready", .anchor = .w });
    try status.pack(.{ .side = .bottom, .fill = .x, .padx = 16, .pady = 8 });

    // grid: a form with a column that grows.
    const form = try ztk.Frame.create(&ui, root, .{});
    for ([_][]const u8{ "Name", "Email" }, 0..) |text, row| {
        const l = try ztk.Label.create(&ui, form.widget, .{ .text = text });
        const e = try ztk.Entry.create(&ui, form.widget, .{});
        const r: i32 = @intCast(row);
        try l.grid(.{ .row = r, .column = 0, .sticky = "e", .padx = 4, .pady = 4 });
        try e.grid(.{ .row = r, .column = 1, .sticky = "ew", .padx = 4, .pady = 4 });
    }
    try form.widget.gridSetColumn(1, .{ .weight = 1 });
    try form.pack(.{ .fill = .both, .expand = true, .padx = 12 });

    // place: a badge in the corner of the form.
    const badge = try ztk.Label.create(&ui, root, .{ .text = "New" });
    try badge.widget.classAdd("badge");
    try badge.widget.place(.{ .in_ = form.widget, .relx = 1.0, .x = 4, .y = -6, .anchor = .ne });
    try ui.run();
}
