// The text example of docs/widgets/text.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    text: ztk.Text = undefined,
    sb: ztk.Scrollbar = undefined,

    fn scrolled(app: *App, ev: ztk.Scroll) void {
        app.sb.widget.scrollbarSetView(ev.first, ev.last) catch {};
    }

    fn view(app: *App, ev: ztk.View) void {
        switch (ev.action) {
            .moveto => app.text.widget.textYviewMoveto(ev.fraction) catch {},
            .scroll => app.text.widget.textYviewScroll(ev.number, ev.what) catch {},
        }
    }

    fn enter(app: *App, _: ztk.Event) void {
        app.text.set(.{ .cursor = "hand2" }) catch {};
    }

    fn leave(app: *App, _: ztk.Event) void {
        app.text.set(.{ .cursor = "xterm" }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Release notes");
    var app: App = .{};
    app.text = try ztk.Text.create(&ui, root, .{ .font = "TkDefaultFont", .wrap = .word, .undo = true, .padx = 12, .pady = 8, .yscrollcommand = .from(&app, App.scrolled) });
    app.sb = try ztk.Scrollbar.create(&ui, root, .{ .command = .from(&app, App.view) });
    const t = app.text.widget;
    try t.textSetTag(.{ .tagname = "title", .font = "TkDefaultFont 14 bold", .spacing3 = 6 });
    try t.textSetTag(.{ .tagname = "link", .foreground = "#3b82f6", .underline = true });
    try t.textSetTag(.{ .tagname = "step", .lmargin1 = 4, .lmargin2 = 22, .spacing1 = 2 });
    try t.textInsertTagged("end", "ztk 1.2", "title");
    try t.textInsertTagged("end", "\n", "title");
    try t.textInsert("end", "Text is faster now. ");
    try t.textInsertTagged("end", "Read more", "link");
    try t.textInsert("end", "\n\n");
    for ([_][]const u8{ "Type here.", "Control-z undoes a change.", "A double click selects a word." }) |line| {
        try t.textInsertTagged("end", "• ", "step");
        try t.textInsertTagged("end", line, "step");
        try t.textInsertTagged("end", "\n", "step");
    }
    try t.textTagBind("link", "<Enter>", .from(&app, App.enter));
    try t.textTagBind("link", "<Leave>", .from(&app, App.leave));
    try t.textTagAdd("sel", "link.first", "link.last");
    try app.sb.pack(.{ .side = .right, .fill = .y, .pady = 8 });
    try app.text.pack(.{ .side = .left, .fill = .both, .expand = true, .padx = 8, .padx_right = 0, .pady = 8 });
    try t.focus();
    try ui.run();
}
