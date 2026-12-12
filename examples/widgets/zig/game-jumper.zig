// The game-jumper example of docs/game-loop.md in Zig: a ball that jumps
// on a key or a tap, with the best count of jumps in a save.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

// The step of the game in seconds: the loop runs 60 steps in each second.
const dt = 1.0 / 60.0;

const App = struct {
    ui: *ztk.Ui,
    c: ztk.Widget = undefined,
    // The top left corner of the ball; the program keeps it.
    x: f64 = 150,
    y: f64 = 60,
    vy: f64 = 0,
    jumps: i64 = 0,
    best: i64 = 0,

    fn step(app: *App, _: ztk.Press) void {
        if (app.ui.gamePressed("jump") catch false) {
            app.vy = -260;
            app.jumps += 1;
        }
        app.vy += 700 * dt;
        app.x += 40 * dt;
        app.y += app.vy * dt;
        if (app.y + 20 > 170) {
            app.y = 150;
            app.vy = 0;
        }
        if (app.x > 320) {
            app.x -= 340;
            if (app.jumps > app.best) {
                app.best = app.jumps;
                var buf: [32]u8 = undefined;
                const save = std.fmt.bufPrint(&buf, "best {d}", .{app.best}) catch return;
                app.ui.gameSave("jumper", save) catch {};
            }
            app.jumps = 0;
        }
        var buf: [96]u8 = undefined;
        const coords = std.fmt.bufPrint(&buf, "{d} {d} {d} {d}", .{ app.x, app.y, app.x + 20, app.y + 20 }) catch return;
        app.c.canvasCoords("ball", coords) catch {};
        const score = std.fmt.bufPrint(&buf, "jumps {d}  best {d}", .{ app.jumps, app.best }) catch return;
        app.c.canvasSetItem("score", "-text", score) catch {};
    }

    fn draw(app: *App, _: ztk.Press) void {
        const info = app.ui.gameInfo() catch return;
        var buf: [64]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, "frame {s}", .{field(info, "frames")}) catch return;
        app.c.canvasSetItem("frames", "-text", text) catch {};
    }

    // The value of a key of a dict with no spaces in its values.
    fn field(dict: []const u8, key: []const u8) []const u8 {
        var it = std.mem.tokenizeScalar(u8, dict, ' ');
        while (it.next()) |k| {
            const v = it.next() orelse return "";
            if (std.mem.eql(u8, k, key)) return v;
        }
        return "";
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    var app: App = .{ .ui = &ui };
    const canvas = try ztk.Canvas.create(&ui, root, .{ .width = 320, .height = 180, .background = "#101820", .highlightthickness = 0 });
    app.c = canvas.widget;
    try canvas.pack(.{});
    _ = try app.c.canvasCreateItem(.{ .kind = "rectangle", .coords = "0 170 320 180", .fill = "#3b4456", .width = 0 });
    _ = try app.c.canvasCreateItem(.{ .kind = "oval", .coords = "150 60 170 80", .fill = "#ffe27a", .width = 0, .tags = "ball" });
    _ = try app.c.canvasCreateItem(.{ .kind = "text", .coords = "8 8", .fill = "white", .tags = "score" });
    try app.c.canvasSetItem("score", "-anchor", "nw");
    _ = try app.c.canvasCreateItem(.{ .kind = "text", .coords = "312 8", .fill = "#8a93a6", .tags = "frames" });
    try app.c.canvasSetItem("frames", "-anchor", "ne");
    try ui.gameAction(.{ .name = "jump", .keys = "space Up", .touch = "tap" });
    try root.gameView(.{ .fit = "letterbox" });
    app.best = std.fmt.parseInt(i64, App.field(try ui.gameLoad("jumper", "best 0"), "best"), 10) catch 0;
    try ui.gameLoop(.{ .update = .from(&app, App.step), .rate = 60 });
    try ui.gameDraw(.from(&app, App.draw));
    try ui.run();
}
