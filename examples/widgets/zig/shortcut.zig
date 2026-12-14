// The shortcut example of docs/commands/shortcut.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const actions = [_][]const u8{ "undo", "redo", "delete" };
const keys = [_][]const u8{ "Primary+Z", "Shift+Primary+Z Primary+Y", "Delete" };
const labels = [_][]const u8{ "Undo", "Redo", "Delete" };

const App = struct {
    ui: *ztk.Ui,
    status: ztk.Var([]const u8) = undefined,

    fn undo(a: *App, _: ztk.Press) void {
        a.status.set("Undo") catch {};
    }
    fn redo(a: *App, _: ztk.Press) void {
        a.status.set("Redo") catch {};
    }
    fn delete(a: *App, _: ztk.Press) void {
        a.status.set("Delete") catch {};
    }
    // The menu and the button run the action of the table.
    fn invokeUndo(a: *App, _: ztk.Press) void {
        _ = a.ui.shortcutInvoke("undo") catch {};
    }
    fn invokeRedo(a: *App, _: ztk.Press) void {
        _ = a.ui.shortcutInvoke("redo") catch {};
    }
    fn invokeDelete(a: *App, _: ztk.Press) void {
        _ = a.ui.shortcutInvoke("delete") catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    var app: App = .{ .ui = &ui };
    app.status = try ui.variable([]const u8, "Press a key");
    const commands = [_]ztk.Callback(ztk.Press){ .from(&app, App.undo), .from(&app, App.redo), .from(&app, App.delete) };
    const invokes = [_]ztk.Callback(ztk.Press){ .from(&app, App.invokeUndo), .from(&app, App.invokeRedo), .from(&app, App.invokeDelete) };
    for (actions, keys, labels, commands) |a, k, l, c| {
        try ui.shortcutAdd(.{ .action = a, .keys = k, .label = l });
        try ui.shortcutCommand(a, c);
    }
    const bar = try ztk.Menu.create(&ui, root, .{ .tearoff = false });
    const menu = try ztk.Menu.create(&ui, bar, .{ .tearoff = false });
    try bar.widget.menuAdd(.{ .kind = "cascade", .label = "Edit", .menu = menu.widget.path });
    for (actions, labels, invokes) |a, l, c| {
        const acc = try ui.shortcutAccelerator(a);
        try menu.widget.menuAdd(.{ .kind = "command", .label = l, .accelerator = acc, .command = c });
    }
    try bar.attach(root);
    const b = try ztk.TtkButton.create(&ui, root, .{ .text = "Undo", .command = invokes[0] });
    try b.widget.tooltip(try ui.shortcutTip("undo"));
    const status = try ztk.TtkLabel.create(&ui, root, .{ .textvariable = app.status });
    try b.pack(.{ .padx = 12, .pady = 12 });
    try status.pack(.{ .padx = 12, .pady = 12 });
    try root.shortcutBind();
    try ui.run();
}
