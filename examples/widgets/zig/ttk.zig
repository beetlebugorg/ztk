// The ttk example of docs/widgets/ttk.md in Zig: ttk buttons, an entry,
// and a labelframe, with a style for the main action.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    name: ztk.TtkEntry = undefined,
    status: ztk.TtkLabel = undefined,

    fn apply(app: *App, _: ztk.Press) void {
        const who = app.name.widget.entryGet() catch return;
        var buf: [256]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, "Saved for {s}", .{who}) catch return;
        app.status.set(.{ .text = text }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Sync settings");
    try ui.ttkStyleSet("Accent.TButton", "-foreground", "white");
    try ui.ttkStyleSet("Accent.TButton", "-background", "#2563eb");
    try ui.ttkStyleSetMap("Accent.TButton", "-background", "active #1d4ed8");
    var app: App = .{};
    const notify = try ui.variable([]const u8, "0");
    const wifi = try ui.variable([]const u8, "1");
    const every = try ui.variable([]const u8, "day");
    const f = try ztk.TtkFrame.create(&ui, root, .{ .padding = "16" });
    const lf = try ztk.TtkLabelframe.create(&ui, f.widget, .{ .text = "Account", .padding = "12" });
    app.name = try ztk.TtkEntry.create(&ui, lf.widget, .{ .width = 24 });
    const n = try ztk.TtkCheckbutton.create(&ui, lf.widget, .{ .text = "Email me", .variable = notify });
    const w = try ztk.TtkCheckbutton.create(&ui, lf.widget, .{ .text = "Wi-Fi only", .style = "Switch.TCheckbutton", .variable = wifi });
    const s = try ztk.TtkRadiobutton.create(&ui, lf.widget, .{ .text = "Hourly", .variable = every, .value = "hour" });
    const m = try ztk.TtkRadiobutton.create(&ui, lf.widget, .{ .text = "Daily", .variable = every, .value = "day" });
    const sep = try ztk.Separator.create(&ui, lf.widget, .{ .orient = "horizontal" });
    const ok = try ztk.TtkButton.create(&ui, lf.widget, .{ .text = "Apply", .style = "Accent.TButton", .command = .from(&app, App.apply) });
    app.status = try ztk.TtkLabel.create(&ui, f.widget, .{ .text = "Ready" });
    const grip = try ztk.Sizegrip.create(&ui, f.widget, .{});
    try app.name.widget.entryInsert("0", "ada@example.com");
    try app.name.grid(.{ .row = 0, .column = 0, .columnspan = 3, .sticky = "ew", .pady = 0, .pady_bottom = 8 });
    try n.grid(.{ .row = 1, .column = 0, .sticky = "w", .padx = 0, .padx_right = 12 });
    try w.grid(.{ .row = 1, .column = 1, .sticky = "w", .padx = 0, .padx_right = 12 });
    try s.grid(.{ .row = 2, .column = 0, .sticky = "w", .padx = 0, .padx_right = 12 });
    try m.grid(.{ .row = 2, .column = 1, .sticky = "w", .padx = 0, .padx_right = 12 });
    try sep.grid(.{ .row = 3, .column = 0, .columnspan = 3, .sticky = "ew", .pady = 8 });
    try ok.grid(.{ .row = 4, .column = 0, .sticky = "w" });
    try f.pack(.{ .fill = .both, .expand = true });
    try lf.pack(.{ .fill = .both, .expand = true });
    try app.status.pack(.{ .side = .left, .pady = 8, .pady_bottom = 0 });
    try grip.pack(.{ .side = .right, .anchor = .se });
    try ui.run();
}
