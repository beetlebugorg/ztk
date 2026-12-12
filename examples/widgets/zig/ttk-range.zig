// The ttk-range example of docs/widgets/ttk.md in Zig: a combobox, a
// spinbox, a scale, and two progress bars, one on the variable of the
// scale.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    quality: ztk.Combobox = undefined,
    busy: ztk.Progressbar = undefined,

    fn selected(app: *App, _: ztk.Event) void {
        const q = app.quality.widget.entryGet() catch return;
        std.debug.print("quality: {s}\n", .{q});
    }

    fn start(app: *App, _: ztk.Press) void {
        app.busy.widget.progressbarStart(50) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Export video");
    var app: App = .{};
    const f = try ztk.TtkFrame.create(&ui, root, .{ .padding = "16" });
    // The scale and the bar Level share the variable.
    const level = try ui.variable([]const u8, "60");
    app.quality = try ztk.Combobox.create(&ui, f.widget, .{ .values = "720p 1080p 4K", .state = "readonly", .width = 8 });
    try app.quality.widget.comboboxSetCurrent("1");
    try app.quality.widget.bind("<<ComboboxSelected>>", .from(&app, App.selected));
    const copies = try ztk.TtkSpinbox.create(&ui, f.widget, .{ .from = 1, .to = 10, .width = 4 });
    try copies.widget.entrySetText("1");
    const volume = try ztk.TtkScale.create(&ui, f.widget, .{ .from = 0, .to = 100, .variable = level });
    const bar = try ztk.Progressbar.create(&ui, f.widget, .{ .maximum = 100, .variable = level });
    app.busy = try ztk.Progressbar.create(&ui, f.widget, .{ .mode = "indeterminate" });
    const rows = [_]struct { []const u8, ztk.Widget, []const u8 }{
        .{ "Quality", app.quality.widget, "w" },
        .{ "Copies", copies.widget, "w" },
        .{ "Volume", volume.widget, "ew" },
        .{ "Level", bar.widget, "ew" },
        .{ "Upload", app.busy.widget, "ew" },
    };
    for (rows, 0..) |r, i| {
        const row: i32 = @intCast(i);
        const l = try ztk.TtkLabel.create(&ui, f.widget, .{ .text = r[0] });
        try l.grid(.{ .row = row, .column = 0, .sticky = "w", .padx = 0, .padx_right = 12, .pady = 4 });
        try r[1].grid(.{ .row = row, .column = 1, .sticky = r[2], .pady = 4 });
    }
    try f.widget.gridSetColumn(1, .{ .weight = 1 });
    try f.pack(.{ .fill = .both, .expand = true });
    _ = try ui.after(500, .from(&app, App.start));
    try ui.run();
}
