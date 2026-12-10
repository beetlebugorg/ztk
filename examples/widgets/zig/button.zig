// The button example of docs/widgets/basic.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    info: ztk.Label = undefined,
    start: ztk.Button = undefined,
    stop: ztk.Button = undefined,

    fn startPrint(app: *App, _: ztk.Press) void {
        app.start.set(.{ .state = .disabled }) catch {};
        app.stop.set(.{ .state = .normal }) catch {};
        app.info.set(.{ .text = "Printing layer 1 of 180" }) catch {};
    }

    fn stopPrint(app: *App, _: ztk.Press) void {
        app.stop.set(.{ .state = .disabled }) catch {};
        app.start.set(.{ .state = .normal }) catch {};
        app.info.set(.{ .text = "Stopped · the bed cools down" }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Print queue");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    var app: App = .{};
    const file = try ztk.Label.create(&ui, root, .{ .text = "bracket-v2.gcode", .font = "TkDefaultFont 13 bold" });
    app.info = try ztk.Label.create(&ui, root, .{ .text = "Ready · 42 minutes · PLA" });
    try app.info.widget.classAdd("muted");
    const bar = try ztk.Frame.create(&ui, root, .{});
    app.start = try ztk.Button.create(&ui, bar, .{ .text = "Start print", .command = .from(&app, App.startPrint) });
    app.stop = try ztk.Button.create(&ui, bar, .{ .text = "Stop", .state = .disabled, .command = .from(&app, App.stopPrint) });
    try app.start.widget.classAdd("primary");
    try file.pack(.{ .anchor = .w, .padx = 16, .pady = 16, .pady_bottom = 0 });
    try app.info.pack(.{ .anchor = .w, .padx = 16 });
    try bar.pack(.{ .anchor = .w, .padx = 12, .pady = 12 });
    try app.start.pack(.{ .side = .left, .padx = 4 });
    try app.stop.pack(.{ .side = .left, .padx = 4 });
    try ui.run();
}
