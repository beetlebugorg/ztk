// The menu example of docs/widgets/menus.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    status: ztk.Var([]const u8) = undefined,
    edit: ztk.Menu = undefined,
    grid: ztk.Var(bool) = undefined,
    size: ztk.Var([]const u8) = undefined,

    fn say(app: *App, text: []const u8) void {
        app.status.set(text) catch {};
    }
    fn new(app: *App, _: ztk.Press) void {
        app.say("New sketch");
    }
    fn open(app: *App, _: ztk.Press) void {
        app.say("Open a sketch");
    }
    fn close(app: *App, _: ztk.Press) void {
        app.say("Closed");
    }
    fn undo(app: *App, _: ztk.Press) void {
        app.say("Undid the last stroke");
    }
    fn gridShown(app: *App, _: ztk.Press) void {
        const on = app.grid.get() catch return;
        app.say(if (on) "Grid: 1" else "Grid: 0");
    }
    // A right click shows the Edit menu at the pointer.
    fn menu(app: *App, ev: ztk.Event) void {
        app.edit.widget.popup(ev.x_root, ev.y_root) catch {};
    }
    fn sized(app: *App, _: ztk.Press) void {
        const s = app.size.get() catch return;
        var buf: [32]u8 = undefined;
        app.say(std.fmt.bufPrint(&buf, "Size: {s}", .{s}) catch return);
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Sketch");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    var app: App = .{};
    app.status = try ui.variable([]const u8, "Click File, press F10, or right-click");
    app.grid = try ui.variable(bool, true);
    app.size = try ui.variable([]const u8, "Small");
    const bar = try ztk.Menu.create(&ui, root, .{ .tearoff = false });
    try bar.attach(root);
    const file = try ztk.Menu.create(&ui, bar, .{ .tearoff = false });
    app.edit = try ztk.Menu.create(&ui, bar, .{ .tearoff = false });
    const view = try ztk.Menu.create(&ui, bar, .{ .tearoff = false });
    try bar.widget.menuAdd(.{ .kind = "cascade", .label = "File", .menu = file.widget.path, .underline = 0 });
    try bar.widget.menuAdd(.{ .kind = "cascade", .label = "Edit", .menu = app.edit.widget.path, .underline = 0 });
    try bar.widget.menuAdd(.{ .kind = "cascade", .label = "View", .menu = view.widget.path, .underline = 0 });
    try file.widget.menuAdd(.{ .kind = "command", .label = "New", .accelerator = "Ctrl+N", .command = .from(&app, App.new) });
    try file.widget.menuAdd(.{ .kind = "command", .label = "Open...", .accelerator = "Ctrl+O", .command = .from(&app, App.open) });
    try file.addSeparator();
    try file.widget.menuAdd(.{ .kind = "command", .label = "Close", .accelerator = "Ctrl+W", .command = .from(&app, App.close) });
    try app.edit.widget.menuAdd(.{ .kind = "command", .label = "Undo", .accelerator = "Ctrl+Z", .command = .from(&app, App.undo) });
    try app.edit.widget.menuAdd(.{ .kind = "command", .label = "Redo", .state = "disabled" });
    try view.widget.menuAdd(.{ .kind = "checkbutton", .label = "Show grid", .variable = app.grid.name, .command = .from(&app, App.gridShown) });
    try view.widget.menuAdd(.{ .kind = "radiobutton", .label = "Small", .variable = app.size.name, .value = "Small", .command = .from(&app, App.sized) });
    try view.widget.menuAdd(.{ .kind = "radiobutton", .label = "Large", .variable = app.size.name, .value = "Large", .command = .from(&app, App.sized) });
    const mb = try ztk.Menubutton.create(&ui, root, .{ .text = "Brush size", .menu = view.widget.path, .direction = "below" });
    const status = try ztk.Label.create(&ui, root, .{ .textvariable = app.status, .anchor = .w });
    try status.widget.classAdd("muted");
    try status.pack(.{ .side = .bottom, .fill = .x, .padx = 16, .pady = 8 });
    try mb.pack(.{ .anchor = .nw, .padx = 16, .pady = 16 });
    try root.bind("<Button-3>", .from(&app, App.menu));
    try ui.run();
}
