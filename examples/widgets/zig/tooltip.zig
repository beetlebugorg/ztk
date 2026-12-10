// The tooltip example of docs/widgets/basic.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const Tool = struct { text: []const u8, tip: []const u8, done: []const u8, status: ztk.Var([]const u8) = undefined };

fn done(tool: *Tool, _: ztk.Press) void {
    tool.status.set(tool.done) catch {};
}

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Editor");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    const status = try ui.variable([]const u8, "Point at a button to see its tip.");
    var tools_list = [_]Tool{
        .{ .text = "Save", .tip = "Save the document (Ctrl+S)", .done = "Saved" },
        .{ .text = "Share", .tip = "Copy a link to the document", .done = "Link copied" },
        .{ .text = "Print", .tip = "Print on the default printer", .done = "Sent to the printer" },
    };
    const tools = try ztk.Frame.create(&ui, root, .{});
    for (&tools_list) |*t| {
        t.status = status;
        const b = try ztk.Button.create(&ui, tools, .{ .text = t.text, .command = .from(t, done) });
        try b.widget.tooltip(t.tip);
        try b.pack(.{ .side = .left, .padx = 4 });
    }
    const s = try ztk.Label.create(&ui, root, .{ .textvariable = status });
    try s.widget.classAdd("muted");
    try tools.pack(.{ .anchor = .w, .padx = 12, .pady = 12 });
    try s.pack(.{ .anchor = .w, .padx = 16 });
    try ui.run();
}
