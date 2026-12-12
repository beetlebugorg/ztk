// The treeview example of docs/widgets/tree.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

// A file of the tree: its id in the treeview, its name, and its size.
const File = struct { id: [16]u8 = undefined, id_len: usize = 0, name: []const u8, size: []const u8 };

const App = struct {
    tree: ztk.Widget = undefined,
    info: ztk.Label = undefined,
    files: [4]File = .{
        .{ .name = "Report.pdf", .size = "1.2 MB" },
        .{ .name = "Budget.ods", .size = "88 KB" },
        .{ .name = "beach.png", .size = "2.4 MB" },
        .{ .name = "notes.txt", .size = "4 KB" },
    },

    fn selected(app: *App, _: ztk.Event) void {
        const row = app.tree.treeviewGetSelection() catch return;
        for (app.files) |f| {
            if (!std.mem.eql(u8, f.id[0..f.id_len], row)) continue;
            var buf: [64]u8 = undefined;
            const text = std.fmt.bufPrint(&buf, "{s}  {s}", .{ f.name, f.size }) catch return;
            app.info.set(.{ .text = text }) catch {};
        }
    }

    // Adds the file I under PARENT, with the date of its change.
    fn add(app: *App, parent: []const u8, i: usize, date: []const u8) !void {
        var buf: [64]u8 = undefined;
        const values = try std.fmt.bufPrint(&buf, "{{{s}}} {s}", .{ app.files[i].size, date });
        const id = try app.tree.treeviewInsert(.{ .parent = parent, .index = "end", .text = app.files[i].name, .values = values });
        app.files[i].id_len = @min(id.len, 16);
        @memcpy(app.files[i].id[0..app.files[i].id_len], id[0..app.files[i].id_len]);
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Files");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    var app: App = .{};
    const tree = try ztk.Treeview.create(&ui, root, .{ .columns = "size modified", .height = 6 });
    const t = tree.widget;
    app.tree = t;
    try t.treeviewSetHeading("#0", "-text", "Name");
    try t.treeviewSetHeading("#0", "-anchor", "w");
    try t.treeviewSetHeading("size", "-text", "Size");
    try t.treeviewSetHeading("size", "-anchor", "w");
    try t.treeviewSetHeading("modified", "-text", "Modified");
    try t.treeviewSetHeading("modified", "-anchor", "w");
    try t.treeviewSetColumn("#0", "-width", "150");
    try t.treeviewSetColumn("size", "-width", "70");
    try t.treeviewSetColumn("size", "-anchor", "e");
    try t.treeviewSetColumn("modified", "-width", "90");
    // The ids of the folders stay valid until the next call of the
    // treeview, so each one is copied.
    var docs_buf: [16]u8 = undefined;
    const docs = try std.fmt.bufPrint(&docs_buf, "{s}", .{try t.treeviewInsert(.{ .parent = "", .index = "end", .text = "Documents", .open = true })});
    try app.add(docs, 0, "2026-11-24");
    try app.add(docs, 1, "2026-11-20");
    var pics_buf: [16]u8 = undefined;
    const pics = try std.fmt.bufPrint(&pics_buf, "{s}", .{try t.treeviewInsert(.{ .parent = "", .index = "end", .text = "Pictures", .values = "{} 2026-11-18" })});
    try app.add(pics, 2, "2026-11-18");
    try app.add("", 3, "Today");
    app.info = try ztk.Label.create(&ui, root, .{});
    try app.info.widget.classAdd("muted");
    try t.bind("<<TreeviewSelect>>", .from(&app, App.selected));
    try app.info.pack(.{ .side = .bottom, .anchor = .w, .padx = 16, .pady = 0, .pady_bottom = 8 });
    try tree.pack(.{ .fill = .both, .expand = true, .padx = 8, .pady = 8 });
    try t.treeviewSetSelection(app.files[0].id[0..app.files[0].id_len]);
    try t.focus();
    try ui.run();
}
