// The spinbox example of docs/widgets/entry.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    copies: ztk.Spinbox = undefined,
    paper: ztk.Spinbox = undefined,
    status: ztk.Label = undefined,
    buf: [256]u8 = undefined,

    fn print(app: *App, _: ztk.Press) void {
        const n = app.copies.widget.entryGet() catch return;
        const p = app.paper.widget.entryGet() catch return;
        const text = std.fmt.bufPrint(&app.buf, "{s} × {s} sent to the printer", .{ n, p }) catch return;
        app.status.set(.{ .text = text }) catch {};
    }
};

fn cell(row: i32, column: i32, sticky: []const u8, pady: i32) ztk.Grid {
    return .{ .row = row, .column = column, .sticky = sticky, .padx = 8, .pady = pady };
}

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Print");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    try (ztk.Toplevel{ .widget = root }).set(.{ .padx = 16, .pady = 16 });
    var app: App = .{};
    const lc = try ztk.Label.create(&ui, root, .{ .text = "Copies" });
    app.copies = try ztk.Spinbox.create(&ui, root, .{ .from = 1, .to = 99, .width = 6 });
    const ls = try ztk.Label.create(&ui, root, .{ .text = "Paper" });
    app.paper = try ztk.Spinbox.create(&ui, root, .{ .values = "A4 A5 Letter Legal", .state = .readonly, .width = 8 });
    app.status = try ztk.Label.create(&ui, root, .{});
    try app.status.widget.classAdd("muted");
    const go = try ztk.Button.create(&ui, root, .{ .text = "Print", .command = .from(&app, App.print) });
    try go.widget.classAdd("primary");
    try lc.grid(cell(0, 0, "e", 4));
    try app.copies.grid(cell(0, 1, "w", 4));
    try ls.grid(cell(1, 0, "e", 4));
    try app.paper.grid(cell(1, 1, "w", 4));
    try go.grid(cell(2, 1, "w", 8));
    try app.status.grid(cell(3, 1, "w", 0));
    try ui.run();
}
