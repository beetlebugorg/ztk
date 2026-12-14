// The document example of docs/commands/document.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    ui: *ztk.Ui,
    io: std.Io,
    gpa: std.mem.Allocator,
    title: ztk.Label = undefined,
    text: ztk.Text = undefined,

    fn readFile(a: *App, p: ztk.Path) void {
        const data = std.Io.Dir.cwd().readFileAlloc(a.io, p.data, a.gpa, .unlimited) catch return;
        defer a.gpa.free(data);
        a.text.widget.textReplace("1.0", "end", data) catch {};
        a.text.widget.textEditReset() catch {};
    }
    fn writeFile(a: *App, p: ztk.Path) void {
        const data = a.text.widget.textGet("1.0", "end-1c") catch return;
        std.Io.Dir.cwd().writeFile(a.io, .{ .sub_path = p.data, .data = data }) catch {};
    }
    fn clear(a: *App, _: ztk.Press) void {
        a.text.widget.textDelete("1.0", "end") catch {};
        a.text.widget.textEditReset() catch {};
    }
    // The label shows the title of the window, which the document sets.
    fn showTitle(a: *App, _: ztk.Press) void {
        const t = a.ui.root().wmGetTitle() catch return;
        a.title.set(.{ .text = t }) catch {};
    }
    fn new(a: *App, _: ztk.Press) void {
        _ = a.ui.documentNew("doc") catch {};
    }
    fn open(a: *App, _: ztk.Press) void {
        _ = a.ui.documentOpen("doc", "") catch {};
    }
    fn save(a: *App, _: ztk.Press) void {
        _ = a.ui.documentSave("doc") catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    var app: App = .{ .ui = &ui, .io = init.io, .gpa = init.gpa };
    app.title = try ztk.Label.create(&ui, root, .{ .anchor = .w });
    const bar = try ztk.Frame.create(&ui, root, .{});
    const buttons = [_]struct { []const u8, ztk.Callback(ztk.Press) }{
        .{ "New", .from(&app, App.new) },
        .{ "Open…", .from(&app, App.open) },
        .{ "Save", .from(&app, App.save) },
    };
    for (buttons) |b| {
        const w = try ztk.Button.create(&ui, bar, .{ .text = b[0], .command = b[1] });
        try w.pack(.{ .side = .left, .padx = 0, .padx_right = 6 });
    }
    app.text = try ztk.Text.create(&ui, root, .{ .width = 30, .height = 5, .undo = true });
    try app.title.pack(.{ .fill = .x, .padx = 8, .pady = 8, .pady_bottom = 0 });
    try bar.pack(.{ .fill = .x, .padx = 8, .pady = 8, .pady_bottom = 0 });
    try app.text.pack(.{ .fill = .both, .expand = true, .padx = 8, .pady = 8 });
    // history: each edit, undo, and redo of the text sets the modified state.
    _ = try ui.documentCreate(.{ .name = "doc", .app = "Notes", .filetypes = "{Text .txt}", .defaultextension = ".txt", .history = app.text.widget });
    try ui.documentSetReadCommand("doc", .from(&app, App.readFile));
    try ui.documentSetWriteCommand("doc", .from(&app, App.writeFile));
    try ui.documentSetNewCommand("doc", .from(&app, App.clear));
    try ui.documentSetChangedCommand("doc", .from(&app, App.showTitle));
    app.showTitle(.{ .widget = root });
    try ui.run();
}
