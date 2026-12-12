// The canvas example of docs/widgets/canvas.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    c: ztk.Widget = undefined,
    // The tag of the note under the pointer, such as "note2", and the
    // last place of the pointer.
    tag: [16]u8 = undefined,
    tag_len: usize = 0,
    x: i32 = 0,
    y: i32 = 0,

    fn press(app: *App, ev: ztk.Event) void {
        app.x = ev.x;
        app.y = ev.y;
        // The tags of an item are "note", its own tag, and "current".
        const tags = app.c.canvasGettags("current") catch return;
        var it = std.mem.tokenizeScalar(u8, tags, ' ');
        _ = it.next();
        const own = it.next() orelse return;
        app.tag_len = @min(own.len, app.tag.len);
        @memcpy(app.tag[0..app.tag_len], own[0..app.tag_len]);
        app.c.canvasRaise(app.tag[0..app.tag_len]) catch {};
    }

    fn drag(app: *App, ev: ztk.Event) void {
        app.c.canvasMove(app.tag[0..app.tag_len], ev.x - app.x, ev.y - app.y) catch {};
        app.x = ev.x;
        app.y = ev.y;
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Sprint board");
    var app: App = .{};
    const canvas = try ztk.Canvas.create(&ui, root, .{ .highlightthickness = 0 });
    try canvas.pack(.{ .fill = .both, .expand = true });
    const c = canvas.widget;
    app.c = c;
    const notes = [_][2][]const u8{
        .{ "Fix the login bug", "#fde68a" },
        .{ "Write the release notes", "#bfdbfe" },
        .{ "Ship 1.2", "#bbf7d0" },
    };
    var x: i32 = 16;
    var buf: [128]u8 = undefined;
    for (notes, 1..) |note, n| {
        const tags = try std.fmt.bufPrint(&buf, "note note{d}", .{n});
        var xy: [64]u8 = undefined;
        _ = try c.canvasCreateItem(.{ .kind = "rectangle", .coords = try std.fmt.bufPrint(&xy, "{d} 48 {d} 128", .{ x, x + 100 }), .fill = note[1], .outline = "", .tags = tags });
        const id = try c.canvasCreateItem(.{ .kind = "text", .coords = try std.fmt.bufPrint(&xy, "{d} 58", .{x + 10}), .text = note[0], .fill = "#1f2937", .tags = tags });
        var id_buf: [16]u8 = undefined;
        const item = try std.fmt.bufPrint(&id_buf, "{s}", .{id});
        try c.canvasSetItem(item, "-width", "80");
        try c.canvasSetItem(item, "-anchor", "nw");
        x += 112;
    }
    const hint = try c.canvasCreateItem(.{ .kind = "text", .coords = "16 24", .text = "Drag a note" });
    var hint_buf: [16]u8 = undefined;
    try c.canvasSetItem(try std.fmt.bufPrint(&hint_buf, "{s}", .{hint}), "-anchor", "w");
    try c.canvasBind("note", "<Button-1>", .from(&app, App.press));
    try c.canvasBind("note", "<B1-Motion>", .from(&app, App.drag));
    try ui.run();
}
