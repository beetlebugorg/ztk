//! The parts of xdg-shell and xdg-decoration for the title bar that the
//! core draws (`titlebar.zig`). `states` reads the state array of
//! `xdg_toplevel.configure`: an array of 32-bit values in the byte order
//! of the host. `caps` reads the array of `xdg_toplevel.wm_capabilities`
//! (version 5) in the same form: a compositor that sends the event offers
//! only the actions in it. `clampToBounds` keeps a size that the client
//! chooses inside the size of `xdg_toplevel.configure_bounds` (version 4).
//! `margin` gives the margin of the surface around the window geometry
//! (the shadow and the outer resize area, as `SHADOW_MARGIN` of the
//! cairo plugin of libdecor 0.2.5): none when maximized or in full
//! screen, and none on a tiled edge.
//! `requestOf` gives the opcode and the argument form of the
//! `xdg_toplevel` request of each `WindowAction`. The bits of
//! `plat.Edges` are the values of `xdg_toplevel.resize_edge`, so a
//! resize sends them with no table.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("../platform.zig");
const geom = @import("../../base/geom.zig");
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
            5 => d.tiled_edges.left = true,
            6 => d.tiled_edges.right = true,
            7 => d.tiled_edges.top = true,
            8 => d.tiled_edges.bottom = true,
            9 => d.suspended = true,
            else => {},
        }
    }
    d.tiled = @as(u4, @bitCast(d.tiled_edges)) != 0;
    return d;
}

/// The margin of each side of a window with a drawn frame, in logical pixels.
pub const shadow_margin: i32 = 24;

/// The margin of the surface around the window geometry. `client` is
/// false for a window that the compositor frames, and `opaque_buffer`
/// true for a buffer with no alpha channel: both have no margin.
pub fn margin(client: bool, d: plat.Decorations, opaque_buffer: bool) geom.Insets {
    if (!client or opaque_buffer or d.maximized or d.fullscreen) return .{};
    const t = d.tiled_edges;
    return .{
        .top = if (t.top) 0 else shadow_margin,
        .right = if (t.right) 0 else shadow_margin,
        .bottom = if (t.bottom) 0 else shadow_margin,
        .left = if (t.left) 0 else shadow_margin,
    };
}

/// The actions of `xdg_toplevel.wm_capabilities`: 1 the window menu,
/// 2 maximize, 3 full screen, 4 minimize.
pub fn caps(array: []const u8) plat.Caps {
    var c: plat.Caps = .{ .window_menu = false, .maximize = false, .fullscreen = false, .minimize = false };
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

/// A size that the client chooses, kept inside the bounds of the
/// compositor. A bound of 0 is no bound.
pub fn clampToBounds(size: [2]i32, bounds: [2]i32) [2]i32 {
    var r = size;
    for (0..2) |i| if (bounds[i] > 0 and r[i] > bounds[i]) {
        r[i] = bounds[i];
    };
    return r;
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
    try t.expectEqual(plat.Edges{ .left = true }, d.tiled_edges);
    const none = states(&.{});
    try t.expect(!none.maximized and !none.active);
    try t.expect(states(buf[0..3]).maximized == false);
    std.mem.writeInt(u32, buf[0..4], 9, native);
    try t.expect(states(buf[0..4]).suspended);
    try t.expect(!d.suspended);
}

test "titlebar decor: the capabilities of a toplevel" {
    const t = std.testing;
    var buf: [12]u8 = undefined;
    for ([_]u32{ 1, 4, 77 }, 0..) |v, i| std.mem.writeInt(u32, buf[i * 4 ..][0..4], v, native);
    const c = caps(&buf);
    try t.expect(c.window_menu and c.minimize and !c.maximize and !c.fullscreen);
    const none = caps(&.{});
    try t.expect(!none.window_menu and !none.maximize and !none.fullscreen and !none.minimize);
    // A compositor that does not send the event offers each action.
    const all: plat.Caps = .{};
    try t.expect(all.window_menu and all.maximize and all.fullscreen and all.minimize);
}

test "titlebar decor: the margin of each state" {
    const t = std.testing;
    try t.expectEqual(geom.Insets.all(24), margin(true, .{}, false));
    try t.expectEqual(geom.Insets{}, margin(false, .{}, false));
    try t.expectEqual(geom.Insets{}, margin(true, .{}, true));
    try t.expectEqual(geom.Insets{}, margin(true, .{ .maximized = true }, false));
    try t.expectEqual(geom.Insets{}, margin(true, .{ .fullscreen = true }, false));
    // Tiled at the left and the top: the margin stays on the free edges.
    const m = margin(true, .{ .tiled = true, .tiled_edges = .{ .left = true, .top = true } }, false);
    try t.expectEqual(geom.Insets{ .top = 0, .right = 24, .bottom = 24, .left = 0 }, m);
}

test "titlebar decor: the bounds of a configure" {
    const t = std.testing;
    try t.expectEqual([2]i32{ 800, 600 }, clampToBounds(.{ 2000, 600 }, .{ 800, 900 }));
    try t.expectEqual([2]i32{ 300, 200 }, clampToBounds(.{ 300, 200 }, .{ 800, 900 }));
    try t.expectEqual([2]i32{ 2000, 1000 }, clampToBounds(.{ 2000, 1000 }, .{ 0, 0 }));
}
