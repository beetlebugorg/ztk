// The listbox example of docs/widgets/listbox.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const boxes = [_][]const u8{ "Inbox", "Drafts", "Sent", "Archive" };
const mail = [_][]const []const u8{
    &.{ "Lunch on Friday?", "Your invoice for November", "Build 412 passed" },
    &.{"Re: the new logo"},
    &.{},
    &.{ "Trip photos", "Tickets for Lisbon", "Welcome to the team" },
};

const App = struct {
    side: ztk.Listbox = undefined,
    mail: ztk.Listbox = undefined,
    sb: ztk.Scrollbar = undefined,

    // A new box in the side list shows its mail.
    fn pick(app: *App, _: ztk.Event) void {
        app.show();
    }

    fn show(app: *App) void {
        const sel = app.side.selection() catch return;
        if (sel.len == 0) return;
        app.mail.delete(.{ .at = 0 }, .end) catch {};
        app.mail.insert(.end, mail[sel[0]]) catch {};
    }

    fn scrolled(app: *App, ev: ztk.Scroll) void {
        app.sb.widget.scrollbarSetView(ev.first, ev.last) catch {};
    }

    fn view(app: *App, ev: ztk.View) void {
        switch (ev.action) {
            .moveto => app.mail.widget.listboxYviewMoveto(ev.fraction) catch {},
            .scroll => app.mail.widget.listboxYviewScroll(ev.number, ev.what) catch {},
        }
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Mail");
    var app: App = .{};
    app.side = try ztk.Listbox.create(&ui, root, .{ .width = 8, .activestyle = "none", .exportselection = false });
    try app.side.insert(.end, &boxes);
    try app.side.widget.classAdd("sidebar");
    app.mail = try ztk.Listbox.create(&ui, root, .{ .emptytext = "No messages", .yscrollcommand = .from(&app, App.scrolled) });
    app.sb = try ztk.Scrollbar.create(&ui, root, .{ .command = .from(&app, App.view) });
    try app.side.widget.bind("<<ListboxSelect>>", .from(&app, App.pick));
    try app.side.select(.{ .at = 0 }, .{ .at = 0 });
    app.show();
    try app.side.pack(.{ .side = .left, .fill = .y, .padx = 8, .pady = 8 });
    try app.sb.pack(.{ .side = .right, .fill = .y, .pady = 8 });
    try app.mail.pack(.{ .side = .left, .fill = .both, .expand = true, .pady = 8 });
    try ui.run();
}
