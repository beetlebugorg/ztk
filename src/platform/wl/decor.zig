//! The parts of xdg-shell and xdg-decoration for the title bar that the
//! core draws (`titlebar.zig`). `states` reads the state array of
//! `xdg_toplevel.configure`: an array of 32-bit values in the byte order
//! of the host. `requestOf` gives the opcode and the argument form of the
//! `xdg_toplevel` request of each `WindowAction`. The bits of
//! `plat.Edges` are the values of `xdg_toplevel.resize_edge`, so a
//! resize sends them with no table. `caps` reads the capability array
//! of `xdg_toplevel.wm_capabilities` (version 5): an action that the
//! array does not name is absent.
//! The design follows libdecor 0.2.5 (MIT); no code is copied.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("../platform.zig");
const native = @import("builtin").cpu.arch.endian();

/// The modes of `zxdg_toplevel_decoration_v1`.
pub const mode_client: u32 = 1;
pub const mode_server: u32 = 2;

/// The requests of `xdg_toplevel` (xdg-shell version 2).
pub const op = struct {
    pub const show_window_menu: u16 = 4;
    pub const move: u16 = 5;
    pub const resize: u16 = 6;
    pub const set_maximized: u16 = 9;
    pub const unset_maximized: u16 = 10;
    pub const set_minimized: u16 = 13;
};

/// The window states of `xdg_toplevel.configure`.
pub fn states(array: []const u8) plat.Decorations {
    var d: plat.Decorations = .{ .active = false };
    var i: usize = 0;
    while (i + 4 <= array.len) : (i += 4) {
        switch (std.mem.readInt(u32, array[i..][0..4], native)) {
            1 => d.maximized = true,
            2 => d.fullscreen = true,
            4 => d.active = true,
            5, 6, 7, 8 => d.tiled = true,
            9 => d.suspended = true,
            else => {},
        }
    }
    return d;
}

/// The capabilities of `xdg_toplevel.wm_capabilities`: 1 window menu,
/// 2 maximize, 3 fullscreen, 4 minimize.
pub fn caps(array: []const u8) plat.WmCaps {
    var c: plat.WmCaps = .{ .window_menu = false, .maximize = false, .fullscreen = false, .minimize = false };
    var i: usize = 0;
    while (i + 4 <= array.len) : (i += 4) {
        switch (std.mem.readInt(u32, array[i..][0..4], native)) {
            1 => c.window_menu = true,
            2 => c.maximize = true,
            3 => c.fullscreen = true,
            4 => c.minimize = true,
            else => {},
        }
    }
    return c;
}

/// The argument form of a request: no argument, the seat and the serial,
/// those and the edges, or those and a point.
pub const Args = enum { none, seat_serial, seat_serial_edges, seat_serial_point };

pub const Request = struct { op: u16, args: Args, edges: u32 = 0, x: i32 = 0, y: i32 = 0 };

pub fn requestOf(a: plat.WindowAction) Request {
    return switch (a) {
        .move => .{ .op = op.move, .args = .seat_serial },
        .resize => |e| .{ .op = op.resize, .args = .seat_serial_edges, .edges = @as(u4, @bitCast(e)) },
        .maximize => .{ .op = op.set_maximized, .args = .none },
        .unmaximize => .{ .op = op.unset_maximized, .args = .none },
        .minimize => .{ .op = op.set_minimized, .args = .none },
        .menu => |p| .{ .op = op.show_window_menu, .args = .seat_serial_point, .x = p.x, .y = p.y },
    };
}

test "titlebar decor: the requests of the title bar" {
    const t = std.testing;
    try t.expectEqual(Request{ .op = 5, .args = .seat_serial }, requestOf(.move));
    try t.expectEqual(@as(u16, 9), requestOf(.maximize).op);
    try t.expectEqual(@as(u16, 10), requestOf(.unmaximize).op);
    try t.expectEqual(@as(u16, 13), requestOf(.minimize).op);
    const m = requestOf(.{ .menu = .{ .x = 30, .y = 12 } });
    try t.expectEqual(Request{ .op = 4, .args = .seat_serial_point, .x = 30, .y = 12 }, m);
    // The values of resize_edge: top 1, bottom 2, left 4, right 8, and the sums of the corners.
    const cases = [_]struct { e: plat.Edges, v: u32 }{
        .{ .e = .{ .top = true }, .v = 1 },
        .{ .e = .{ .bottom = true }, .v = 2 },
        .{ .e = .{ .left = true }, .v = 4 },
        .{ .e = .{ .top = true, .left = true }, .v = 5 },
        .{ .e = .{ .bottom = true, .left = true }, .v = 6 },
        .{ .e = .{ .right = true }, .v = 8 },
        .{ .e = .{ .top = true, .right = true }, .v = 9 },
        .{ .e = .{ .bottom = true, .right = true }, .v = 10 },
    };
    for (cases) |c| {
        const r = requestOf(.{ .resize = c.e });
        try t.expectEqual(@as(u16, 6), r.op);
        try t.expectEqual(Args.seat_serial_edges, r.args);
        try t.expectEqual(c.v, r.edges);
    }
}

test "titlebar decor: the states of a configure" {
    const t = std.testing;
    var buf: [16]u8 = undefined;
    for ([_]u32{ 1, 4, 5, 99 }, 0..) |v, i| std.mem.writeInt(u32, buf[i * 4 ..][0..4], v, native);
    const d = states(&buf);
    try t.expect(d.maximized and d.active and d.tiled and !d.fullscreen);
    const none = states(&.{});
    try t.expect(!none.maximized and !none.active);
    try t.expect(states(buf[0..3]).maximized == false);
}

test "titlebar decor: suspended and the tiled states" {
    const t = std.testing;
    var buf: [8]u8 = undefined;
    for ([_]u32{ 9, 7 }, 0..) |v, i| std.mem.writeInt(u32, buf[i * 4 ..][0..4], v, native);
    const d = states(&buf);
    try t.expect(d.suspended and d.tiled and !d.active);
    try t.expect(!states(buf[4..]).suspended);
}

test "titlebar decor: the capabilities of the compositor" {
    const t = std.testing;
    var buf: [12]u8 = undefined;
    for ([_]u32{ 4, 1, 77 }, 0..) |v, i| std.mem.writeInt(u32, buf[i * 4 ..][0..4], v, native);
    const c = caps(&buf);
    try t.expect(c.minimize and c.window_menu and !c.maximize and !c.fullscreen);
    const none = caps(&.{});
    try t.expect(!none.minimize and !none.maximize and !none.window_menu);
    // A compositor before version 5 sends no array: each action is there.
    const all: plat.WmCaps = .{};
    try t.expect(all.minimize and all.maximize and all.window_menu);
}
