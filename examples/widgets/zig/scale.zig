// The scale example of docs/widgets/range.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    vol: ztk.Var(f64),
    shown: ztk.Var([]const u8),
    mute: ztk.Var(bool),
    scale: ztk.Scale = undefined,
    buf: [16]u8 = undefined,

    fn showVolume(app: *App, _: ztk.Press) void {
        const v = app.vol.get() catch return;
        const text = std.fmt.bufPrint(&app.buf, "{d}", .{@as(i64, @intFromFloat(v))}) catch return;
        app.shown.set(text) catch {};
    }

    fn toggleMute(app: *App, _: ztk.Press) void {
        const on = app.mute.get() catch return;
        app.scale.set(.{ .state = if (on) .disabled else .normal }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Sound");
    try (ztk.Toplevel{ .widget = root }).set(.{ .padx = 16, .pady = 16 });
    var app: App = .{ .vol = try ui.variable(f64, 40), .shown = try ui.variable([]const u8, "40"), .mute = try ui.variable(bool, false) };
    _ = try app.vol.watch(.from(&app, App.showVolume));
    const l = try ztk.Label.create(&ui, root, .{ .text = "Volume" });
    const v = try ztk.Label.create(&ui, root, .{ .textvariable = app.shown });
    app.scale = try ztk.Scale.create(&ui, root, .{ .orient = .horizontal, .from = 0, .to = 100, .variable = app.vol, .tickinterval = 25, .showvalue = false });
    const m = try ztk.Checkbutton.create(&ui, root, .{ .text = "Mute", .variable = app.mute, .command = .from(&app, App.toggleMute) });
    try m.widget.classAdd("switch");
    try l.grid(.{ .row = 0, .column = 0, .sticky = "w" });
    try v.grid(.{ .row = 0, .column = 1, .sticky = "e" });
    try app.scale.grid(.{ .row = 1, .column = 0, .columnspan = 2, .sticky = "ew", .pady = 8 });
    try m.grid(.{ .row = 2, .column = 0, .columnspan = 2, .sticky = "w" });
    try root.gridSetColumn(0, .{ .weight = 1 });
    try ui.run();
}
