// The entry example of docs/widgets/entry.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    email: ztk.Var([]const u8),
    status: ztk.Var([]const u8),
    buf: [256]u8 = undefined,

    fn signIn(app: *App, _: ztk.Press) void {
        const who = app.email.get() catch return;
        const text = std.fmt.bufPrint(&app.buf, "Signed in as {s}", .{who}) catch return;
        app.status.set(text) catch {};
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
    try ui.title("Sign in");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    var app: App = .{ .email = try ui.variable([]const u8, "ada@example.com"), .status = try ui.variable([]const u8, "") };
    try (ztk.Toplevel{ .widget = root }).set(.{ .padx = 16, .pady = 16 });
    const le = try ztk.Label.create(&ui, root, .{ .text = "Email" });
    const e = try ztk.Entry.create(&ui, root, .{ .textvariable = app.email, .width = 24 });
    const lp = try ztk.Label.create(&ui, root, .{ .text = "Password" });
    const pw = try ztk.Entry.create(&ui, root, .{ .show = "•", .width = 24, .placeholder = "8 characters or more" });
    const go = try ztk.Button.create(&ui, root, .{ .text = "Sign in", .command = .from(&app, App.signIn) });
    try go.widget.classAdd("primary");
    const s = try ztk.Label.create(&ui, root, .{ .textvariable = app.status });
    try s.widget.classAdd("muted");
    try le.grid(cell(0, 0, "e", 4));
    try e.grid(cell(0, 1, "w", 4));
    try lp.grid(cell(1, 0, "e", 4));
    try pw.grid(cell(1, 1, "w", 4));
    try go.grid(cell(2, 1, "w", 8));
    try s.grid(cell(3, 1, "w", 0));
    try ui.run();
}
