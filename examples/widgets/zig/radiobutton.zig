// The radiobutton example of docs/widgets/toggles.md in Zig.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    format: ztk.Var([]const u8),
    quality: ztk.Var([]const u8),
    sum: ztk.Label = undefined,
    buf: [64]u8 = undefined,

    fn show(app: *App, _: ztk.Press) void {
        const f = app.format.get() catch return;
        const q = app.quality.get() catch return;
        const text = std.fmt.bufPrint(&app.buf, "{s} · {s}", .{ f, q }) catch return;
        app.sum.set(.{ .text = text }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Export image");
    _ = try ui.styleAdd("Label.muted { color: var(--muted); }");
    var app: App = .{ .format = try ui.variable([]const u8, "PNG"), .quality = try ui.variable([]const u8, "Best") };
    const fmt = try ztk.Frame.create(&ui, root, .{});
    for ([_][]const u8{ "PNG", "JPEG", "WebP" }) |f| {
        const r = try ztk.Radiobutton.create(&ui, fmt, .{ .text = f, .variable = app.format, .value = f, .indicatoron = false, .command = .from(&app, App.show) });
        try r.pack(.{ .side = .left });
    }
    try fmt.pack(.{ .anchor = .w, .padx = 16, .pady = 16, .pady_bottom = 8 });
    for ([_][]const u8{ "Draft", "Normal", "Best" }) |q| {
        const r = try ztk.Radiobutton.create(&ui, root, .{ .text = q, .variable = app.quality, .value = q, .command = .from(&app, App.show) });
        try r.pack(.{ .anchor = .w, .padx = 16 });
    }
    app.sum = try ztk.Label.create(&ui, root, .{});
    try app.sum.widget.classAdd("muted");
    try app.sum.pack(.{ .anchor = .w, .padx = 16, .pady = 8 });
    app.show(.{ .widget = root });
    try ui.run();
}
