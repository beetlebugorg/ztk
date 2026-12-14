// The checkbutton example of docs/widgets/toggles.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    all: ztk.Checkbutton = undefined,
    folders: [3]ztk.Var(bool) = undefined,

    // All folders turns each folder on or off.
    fn setAll(app: *App, _: ztk.Press) void {
        const on = (app.all.value() catch return) == .on;
        for (app.folders) |f| f.set(on) catch {};
    }

    // All folders shows on, off, or mixed from the count of the folders.
    fn count(app: *App, _: ztk.Press) void {
        var n: usize = 0;
        for (app.folders) |f| {
            if (f.get() catch false) n += 1;
        }
        app.all.setValue(if (n == 0) .off else if (n == 3) .on else .mixed) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Backup");
    var app: App = .{};
    const nightly = try ztk.Checkbutton.create(&ui, root, .{ .text = "Back up every night", .variable = try ui.variable(bool, true) });
    try nightly.widget.classAdd("switch");
    app.all = try ztk.Checkbutton.create(&ui, root, .{ .text = "All folders", .variable = try ui.variable(bool, false), .command = .from(&app, App.setAll) });
    try nightly.pack(.{ .anchor = .w, .padx = 16, .pady = 16, .pady_bottom = 4 });
    try app.all.pack(.{ .anchor = .w, .padx = 16, .pady = 16, .pady_bottom = 4 });
    const names = [_][]const u8{ "Documents", "Photos", "Music" };
    for (names, 0..) |name, i| {
        app.folders[i] = try ui.variable(bool, i != 2);
        const c = try ztk.Checkbutton.create(&ui, root, .{ .text = name, .variable = app.folders[i], .command = .from(&app, App.count) });
        try c.pack(.{ .anchor = .w, .padx = 40, .padx_right = 16 });
    }
    app.count(.{ .widget = root });
    try ui.run();
}
