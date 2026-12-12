// The dialogs example of docs/widgets/dialogs.md in Zig: a message box
// and a color chooser from the commands of two buttons.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    ui: *ztk.Ui,
    banner: ztk.Frame = undefined,

    fn close(app: *App, _: ztk.Press) void {
        const r = app.ui.messageBox(.{ .message = "Save the changes?", .detail = "The changes are lost when you close the window.", .type_ = "yesnocancel", .icon = "question" }) catch return;
        if (std.mem.eql(u8, r, "yes")) {
            _ = app.ui.toast(.{ .text = "Saved" }) catch {};
        } else if (std.mem.eql(u8, r, "no")) {
            _ = app.ui.toast(.{ .text = "Not saved" }) catch {};
        }
    }

    fn color(app: *App, _: ztk.Press) void {
        const c = app.ui.chooseColor(.{ .initialcolor = "#2563eb" }) catch return;
        if (c.len > 0) app.banner.set(.{ .background = c }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Draft.txt");
    try (ztk.Toplevel{ .widget = root }).set(.{ .padx = 16, .pady = 16 });
    var app: App = .{ .ui = &ui };
    app.banner = try ztk.Frame.create(&ui, root, .{ .padx = 12, .pady = 8 });
    const l = try ztk.Label.create(&ui, app.banner.widget, .{ .text = "Your changes are not saved." });
    try l.pack(.{ .anchor = .w });
    try app.banner.widget.classAdd("banner");
    const close = try ztk.Button.create(&ui, root, .{ .text = "Close…", .command = .from(&app, App.close) });
    const color = try ztk.Button.create(&ui, root, .{ .text = "Banner color…", .command = .from(&app, App.color) });
    try close.widget.classAdd("primary");
    try app.banner.pack(.{ .fill = .x, .pady = 0, .pady_bottom = 12 });
    try close.pack(.{ .side = .left, .anchor = .n, .padx = 0, .padx_right = 8 });
    try color.pack(.{ .side = .left, .anchor = .n, .padx = 0, .padx_right = 8 });
    try ui.run();
}
