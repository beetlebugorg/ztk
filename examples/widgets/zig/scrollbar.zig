// The scrollbar example of docs/widgets/range.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    link: ztk.Entry = undefined,
    sb: ztk.Scrollbar = undefined,
    copy: ztk.Button = undefined,

    fn scrolled(app: *App, ev: ztk.Scroll) void {
        app.sb.widget.scrollbarSetView(ev.first, ev.last) catch {};
    }

    fn view(app: *App, ev: ztk.View) void {
        switch (ev.action) {
            .moveto => app.link.widget.entryXviewMoveto(ev.fraction) catch {},
            .scroll => app.link.widget.entryXviewScroll(ev.number, ev.what) catch {},
        }
    }

    // Copy link puts the link on the clipboard.
    fn copied(app: *App, _: ztk.Press) void {
        const text = app.link.widget.entryGet() catch return;
        app.copy.widget.clipboardClear() catch {};
        app.copy.widget.clipboardAppend(text) catch {};
        app.copy.set(.{ .text = "Copied" }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Share");
    try (ztk.Toplevel{ .widget = root }).set(.{ .padx = 16, .pady = 16 });
    var app: App = .{};
    const l = try ztk.Label.create(&ui, root, .{ .text = "Anyone with the link can view the file." });
    app.link = try ztk.Entry.create(&ui, root, .{ .xscrollcommand = .from(&app, App.scrolled) });
    app.sb = try ztk.Scrollbar.create(&ui, root, .{ .orient = "horizontal", .command = .from(&app, App.view) });
    try app.link.widget.entryInsert("0", "https://files.example.com/s/7f3a9c2e/quarterly-report-final-v3.pdf?view=1");
    try app.link.widget.entryXviewMoveto(0);
    app.copy = try ztk.Button.create(&ui, root, .{ .text = "Copy link", .command = .from(&app, App.copied) });
    try app.copy.widget.classAdd("primary");
    try l.pack(.{ .anchor = .w });
    try app.link.pack(.{ .fill = .x, .pady = 8, .pady_bottom = 0 });
    try app.sb.pack(.{ .fill = .x, .pady = 8, .pady_bottom = 0 });
    try app.copy.pack(.{ .anchor = .e, .pady = 8 });
    try ui.run();
}
