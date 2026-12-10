//! The images `::tk::icons::error`, `information`, `question`, and
//! `warning` of Tk dialogs, for scripts that show them. ztk makes an icon
//! the first time a script names it (`ensure`): it draws a picture of the
//! drawing API (a colored disc or triangle with a white mark) and renders
//! it into a 32 by 32 photo with `drawcmd.renderPixels`. A fresh app has
//! no such image until then; the first `image names` makes all four, so
//! its list has them, as in wish.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const App = @import("app.zig").App;
const draw = @import("draw/draw.zig");
const pathdata = @import("draw/pathdata.zig");
const image = @import("image.zig");

const white: [4]f32 = .{ 1, 1, 1, 1 };
const disc = "M16 2 A14 14 0 1 1 15.99 2 Z";

const Mark = union(enum) {
    stroke: []const u8,
    /// x, y, width, height, radius.
    rect: [5]f64,
};

const Icon = struct {
    name: []const u8,
    shape: []const u8,
    color: [4]f32,
    marks: []const Mark,
};

fn rgb(comptime hex: u24) [4]f32 {
    return .{ @as(f32, @floatFromInt(hex >> 16)) / 255, @as(f32, @floatFromInt((hex >> 8) & 0xff)) / 255, @as(f32, @floatFromInt(hex & 0xff)) / 255, 1 };
}

const icons = [_]Icon{
    .{ .name = "error", .shape = disc, .color = rgb(0xc8312b), .marks = &.{.{ .stroke = "M11 11 L21 21 M21 11 L11 21" }} },
    .{ .name = "information", .shape = disc, .color = rgb(0x2f6fd0), .marks = &.{ .{ .rect = .{ 14, 13, 4, 11, 1 } }, .{ .rect = .{ 14, 7, 4, 4, 2 } } } },
    .{ .name = "question", .shape = disc, .color = rgb(0x2f6fd0), .marks = &.{ .{ .stroke = "M11.5 12 C11.5 6 20.5 6 20.5 12 C20.5 16 16 15.5 16 19.5" }, .{ .rect = .{ 14, 22, 4, 4, 2 } } } },
    .{ .name = "warning", .shape = "M16 3 L30 28 L2 28 Z", .color = rgb(0xe0a020), .marks = &.{ .{ .rect = .{ 14, 11, 4, 10, 1 } }, .{ .rect = .{ 14, 22.5, 4, 4, 2 } } } },
};

/// Makes the icon `name` when it is one of the Tk icons and no image has
/// that name. A failure leaves no image, so the caller reports the name
/// as unknown.
pub fn ensure(app: *App, name: []const u8) void {
    const short = std.mem.trimStart(u8, name, ":");
    if (!std.mem.startsWith(u8, short, "tk::icons::")) return;
    if (app.images.find(name) != null) return;
    for (&icons) |*ic| if (std.mem.eql(u8, short["tk::icons::".len..], ic.name)) {
        make(app, ic) catch {};
        return;
    };
}

/// Makes each Tk icon that has no image: for the first `image names`.
pub fn ensureAll(app: *App) void {
    var buf: [64]u8 = undefined;
    for (&icons) |*ic| {
        const n = std.fmt.bufPrint(&buf, "::tk::icons::{s}", .{ic.name}) catch continue;
        if (app.images.find(n) == null) make(app, ic) catch {};
    }
}

fn path(gpa: std.mem.Allocator, d: []const u8) !draw.Path {
    const segs = try pathdata.parse(gpa, d);
    defer gpa.free(segs);
    var p: draw.Path = .{};
    try p.segs.appendSlice(gpa, segs);
    return p;
}

fn make(app: *App, ic: *const Icon) !void {
    const gpa = app.gpa;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    var shape = try path(gpa, ic.shape);
    defer shape.deinit(gpa);
    try pic.fill(gpa, &shape, .{ .color = ic.color });
    for (ic.marks) |m| switch (m) {
        .stroke => |d| {
            var p = try path(gpa, d);
            defer p.deinit(gpa);
            try pic.stroke(gpa, &p, .{ .width_px = 3.5, .miter_limit = 4, .cap = .round, .join = .round }, .{ .color = white });
        },
        .rect => |r| {
            const rad: f32 = @floatCast(r[4]);
            try pic.rect(gpa, r[0..4].*, .{ .color = white, .radii = .{ rad, rad, rad, rad } });
        },
    };
    const px = try @import("drawcmd.zig").renderPixels(app, &pic, 32, 32, 1);
    errdefer image.pixelGpa(app).free(px);
    const full = try std.fmt.allocPrint(gpa, "::tk::icons::{s}", .{ic.name});
    errdefer gpa.free(full);
    try image.addPhoto(app, full, 32, 32, px);
}
