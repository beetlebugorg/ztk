// The game-frames example of docs/game-loop.md in Zig: one ball moves in
// each step of the game, the other in each frame of the display.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

// The step of the game in seconds: the loop runs 60 steps in each second.
const dt = 1.0 / 60.0;

const App = struct {
    ui: *ztk.Ui,
    c: ztk.Widget = undefined,
    scale: ztk.Var([]const u8) = undefined,
    // The left edges of the two balls; the program keeps them.
    step_x: f64 = 0,
    frame_x: f64 = 0,

    fn place(app: *App, tag: []const u8, x: f64, y: f64) void {
        var buf: [96]u8 = undefined;
        const coords = std.fmt.bufPrint(&buf, "{d} {d} {d} {d}", .{ x, y, x + 16, y + 16 }) catch return;
        app.c.canvasCoords(tag, coords) catch {};
    }

    fn step(app: *App, _: ztk.Press) void {
        app.step_x = wrap(app.step_x + 60.0 * dt);
        app.place("step", app.step_x, 34);
    }

    fn draw(app: *App, _: ztk.Press) void {
        app.frame_x = wrap(app.frame_x + 1);
        app.place("frame", app.frame_x, 76);
        const info = app.ui.gameInfo() catch return;
        var buf: [128]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, "frame {s}  step {s}  dropped {s}", .{ field(info, "frames"), field(info, "time"), field(info, "dropped") }) catch return;
        app.c.canvasSetItem("hud", "-text", text) catch {};
    }

    fn speed(app: *App, _: ztk.Press) void {
        const s = app.scale.get() catch return;
        app.ui.gameSetScale(std.fmt.parseFloat(f64, s) catch return) catch {};
    }

    fn wrap(x: f64) f64 {
        return if (x > 320) x - 336 else x;
    }

    // The value of a key of the dict of `game info`.
    fn field(info: []const u8, key: []const u8) []const u8 {
        var it = std.mem.tokenizeScalar(u8, info, ' ');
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
    const canvas = try ztk.Canvas.create(&ui, root, .{ .width = 320, .height = 120, .background = "#101820", .highlightthickness = 0 });
    app.c = canvas.widget;
    try canvas.pack(.{});
    _ = try app.c.canvasCreateItem(.{ .kind = "oval", .coords = "0 34 16 50", .fill = "#ffe27a", .width = 0, .tags = "step" });
    _ = try app.c.canvasCreateItem(.{ .kind = "oval", .coords = "0 76 16 92", .fill = "#7ad7ff", .width = 0, .tags = "frame" });
    _ = try app.c.canvasCreateItem(.{ .kind = "text", .coords = "8 8", .fill = "white", .tags = "hud" });
    try app.c.canvasSetItem("hud", "-anchor", "nw");
    const bar = try ztk.TtkFrame.create(&ui, root, .{ .padding = "6" });
    try bar.pack(.{ .fill = .x });
    app.scale = try ui.variable([]const u8, "1");
    for ([_][2][]const u8{ .{ "0", "Stop" }, .{ "0.5", "Half" }, .{ "1", "Normal" }, .{ "2", "Twice" } }) |s| {
        const r = try ztk.TtkRadiobutton.create(&ui, bar.widget, .{ .text = s[1], .variable = app.scale, .value = s[0], .command = .from(&app, App.speed) });
        try r.pack(.{ .side = .left, .padx = 4 });
    }
    try ui.gameLoop(.{ .update = .from(&app, App.step), .rate = 60 });
    try ui.gameDraw(.from(&app, App.draw));
    try ui.run();
}
