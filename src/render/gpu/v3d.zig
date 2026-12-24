//! The device of `device.zig` on the V3D of a Raspberry Pi with no OS:
//! the driver is `ztcl.pi.v3d`, in the board layer of ztcl. The programs
//! are the shaders of the primitives of ztk (`raster/shaders/`), and each
//! primitive becomes one item of a tile job. Only the image for the Pi
//! (`pi.zig`) imports this file.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const v3d = @import("ztcl").pi.v3d;
const dev = @import("device.zig");
const Image = @import("raster").Image;

comptime {
    std.debug.assert(@sizeOf(dev.Fill) == @sizeOf(v3d.Fill));
    std.debug.assert(@offsetOf(dev.Fill, "rgba") == @offsetOf(v3d.Fill, "rgba"));
}

const rprim = @import("raster").prim;

const vtable: dev.Device.VTable = .{ .name = "v3d", .fill = fill, .tiles = tiles, .wait = wait, .scene = scene, .max_prims = v3d.max_prims };

/// Turns on the V3D and gives its device, or null with the reason in
/// `v3d.status`.
pub fn open() ?dev.Device {
    v3d.init();
    if (!v3d.ready()) return null;
    if (!v3d.loadPrograms(&(rprim.programs ++ rprim.page_programs))) return null;
    return .{ .vtable = &vtable };
}

fn fill(_: ?*anyopaque, out: Image, clear: [4]u8, fills: []const dev.Fill) bool {
    const f: []const v3d.Fill = @ptrCast(fills);
    return v3d.fill(@intFromPtr(out.pixels.ptr), out.width, out.height, clear, f);
}

/// The items of the tile job and their uniforms, until `submitTiles`
/// copies them.
var items: [v3d.max_prims]v3d.Item = undefined;
var unis: [v3d.max_prims][rprim.max_uniforms]u32 = undefined;

const Bus = struct {
    pub fn of(_: Bus, addr: u64) u32 {
        return v3d.busOf(addr);
    }
};

fn tiles(_: ?*anyopaque, out: Image, clear: [4]u8, prims: []const rprim.Prim, list: []const u16, alpha: bool) bool {
    if (prims.len > items.len) return false;
    const ln = v3d.lanes();
    const sh: [4]u32 = .{ ln[0], ln[1], ln[2], ln[3] };
    var n: usize = 0;
    for (prims) |*p| {
        // A primitive of weight 0 changes no pixel.
        if (p.a == 0) continue;
        const nu = rprim.uniforms(p, Bus{}, sh, @intFromBool(alpha), &unis[n]);
        items[n] = .{ .rect = .{ p.x0, p.y0, p.x1, p.y1 }, .program = @backingInt(p.kind), .uniforms = unis[n][0..nu] };
        cleanInputs(p);
        n += 1;
    }
    return v3d.submitTiles(@intFromPtr(out.pixels.ptr), out.width, out.height, clear, items[0..n], list);
}

/// The bytes that the primitive P reads from its mask and its texture go
/// to memory, where the QPU reads them.
fn cleanInputs(p: *const rprim.Prim) void {
    const w: usize = p.x1 -| p.x0;
    const h: usize = p.y1 -| p.y0;
    if (w == 0 or h == 0) return;
    switch (p.kind) {
        .fill, .rbox => {},
        .mask, .lcd, .erase => {
            // Row by row: a mask with sy 0 is one row.
            const row = (w - 1) * p.m_sx + 3;
            var y: usize = 0;
            while (y < h) : (y += 1) {
                v3d.cleanRange(@as(usize, @intCast(p.m_addr)) + y * p.m_sy, row + 1);
                if (p.m_sy == 0) break;
            }
        },
        .tex, .texmask, .bilin => {
            v3d.cleanRange(@intCast(p.t_addr), @as(usize, p.t_h) * p.t_stride);
            if (p.kind == .texmask) {
                var y: usize = 0;
                while (y < h) : (y += 1) {
                    v3d.cleanRange(@as(usize, @intCast(p.m_addr)) + y * p.m_sy, (w - 1) * p.m_sx + 4);
                    if (p.m_sy == 0) break;
                }
            }
        },
    }
}

fn wait(_: ?*anyopaque) bool {
    return v3d.waitTiles();
}

const parts = dev.parts;

comptime {
    for (.{ .{ parts.Vertex, v3d.Vertex }, .{ parts.PictureVertex, v3d.PictureVertex }, .{ parts.Draw, v3d.Draw } }) |t| {
        std.debug.assert(@sizeOf(t[0]) == @sizeOf(t[1]));
        for (@typeInfo(t[0]).@"struct".field_names) |f| std.debug.assert(@offsetOf(t[0], f) == @offsetOf(t[1], f));
    }
    std.debug.assert(parts.max_colors <= v3d.max_colors);
    std.debug.assert(rprim.programs.len + rprim.page_programs.len <= v3d.max_programs);
}

/// The kept vertices that went to memory already.
var clean: struct { ptr: usize = 0, round: u32 = 0, len: usize = 0 } = .{};

/// The colors of the meshes for a screen.
var turned: [parts.max_colors][4]u8 = undefined;

/// The most parts of one scene.
const max_parts = 1024;
var scene_parts: [max_parts]v3d.Part = undefined;

fn scene(_: ?*anyopaque, out: Image, p: *const parts.Parts) bool {
    if (p.list.items.len > max_parts or p.prims.items.len > items.len) return false;
    const ln = v3d.lanes();
    // For a screen of XRGB8888, red and blue change their places.
    const sh: [4]u32 = if (p.bgr) .{ ln[2], ln[1], ln[0], ln[3] } else .{ ln[0], ln[1], ln[2], ln[3] };
    var clear = p.clear;
    var colors = p.colors.items;
    if (p.bgr) {
        clear = .{ clear[2], clear[1], clear[0], clear[3] };
        for (p.colors.items, turned[0..p.colors.items.len]) |c, *o| o.* = .{ c[2], c[1], c[0], c[3] };
        colors = turned[0..p.colors.items.len];
    }
    for (p.prims.items, 0..) |*x, i| {
        const nu = rprim.uniforms(x, Bus{}, sh, 0, &unis[i]);
        items[i] = .{ .rect = .{ x.x0, x.y0, x.x1, x.y1 }, .program = @backingInt(x.kind), .uniforms = unis[i][0..nu] };
        cleanInputs(x);
    }
    // The uniforms of the pages go after those of the primitives.
    var n = p.prims.items.len;
    const vertices: []const v3d.Vertex = @ptrCast(p.vertices.items);
    const kept: []const v3d.Vertex = @ptrCast(p.kept.items);
    const pictures: []const v3d.PictureVertex = @ptrCast(p.pictures.items);
    const draws: []const v3d.Draw = @ptrCast(p.draws.items);
    for (p.list.items, scene_parts[0..p.list.items.len]) |*x, *o| o.* = switch (x.*) {
        .mesh => |m| .{ .mesh = .{ .vertices = if (m.kept) kept else vertices, .draws = draws[m.first..m.end], .offset = m.offset, .clip = m.clip } },
        .prims => |m| .{ .items = items[m.first..m.end] },
        .pictures => |m| blk: {
            if (n == unis.len) return false;
            const g = &m.page;
            const u: []const u32 = switch (g.kind) {
                .images => &.{ g.a, sh[0], sh[1], sh[2], sh[3], v3d.busOf(g.addr), g.stride },
                .glyphs => &.{ g.color[0], g.color[1], g.color[2], g.a, sh[0], sh[1], sh[2], sh[3], v3d.busOf(g.addr), g.stride },
                .tiles => &.{ g.a, sh[0], sh[1], sh[2], sh[3], v3d.busOf(g.addr), g.stride, bits(g.tile[0]), inverse(g.tile[0]), bits(g.tile[1]), inverse(g.tile[1]) },
            };
            @memcpy(unis[n][0..u.len], u);
            n += 1;
            const list = pictures[m.first..m.end];
            cleanTexels(g, list);
            break :blk .{ .pictures = .{ .vertices = list, .program = @intCast(rprim.programs.len + @backingInt(g.kind)), .uniforms = unis[n - 1][0..u.len], .clip = m.clip } };
        },
    };
    v3d.cleanRange(@intFromPtr(vertices.ptr), vertices.len * @sizeOf(v3d.Vertex));
    // Of the kept vertices, only the new ones: the chip has the others.
    const have = if (clean.ptr == @intFromPtr(kept.ptr) and clean.round == p.kept_round) @min(clean.len, kept.len) else 0;
    v3d.cleanRange(@intFromPtr(kept.ptr) + have * @sizeOf(v3d.Vertex), (kept.len - have) * @sizeOf(v3d.Vertex));
    clean = .{ .ptr = @intFromPtr(kept.ptr), .round = p.kept_round, .len = kept.len };
    v3d.cleanRange(@intFromPtr(pictures.ptr), pictures.len * @sizeOf(v3d.PictureVertex));
    return v3d.drawScene(@intFromPtr(out.pixels.ptr), out.width, out.height, &.{ .clear = clear, .colors = colors, .parts = scene_parts[0..p.list.items.len] });
}

fn bits(n: u16) u32 {
    return @bitCast(@as(f32, @floatFromInt(n)));
}

fn inverse(n: u16) u32 {
    return @bitCast(1 / @as(f32, @floatFromInt(n)));
}

/// The texels of the pictures LIST of the page G go to memory: the first
/// and the third corner of each are its ends.
fn cleanTexels(g: *const parts.Page, list: []const v3d.PictureVertex) void {
    if (g.kind == .tiles) {
        for (0..g.tile[1]) |y| v3d.cleanRange(@as(usize, @intCast(g.addr)) + y * g.stride, @as(usize, g.tile[0]) * 4);
        return;
    }
    const size: usize = if (g.kind == .images) 4 else 1;
    var i: usize = 0;
    while (i < list.len) : (i += 6) {
        const x0: usize = @intFromFloat(list[i].u);
        const x1: usize = @intFromFloat(list[i + 2].u);
        const y1: usize = @intFromFloat(list[i + 2].v);
        var y: usize = @intFromFloat(list[i].v);
        while (y < y1) : (y += 1) v3d.cleanRange(@as(usize, @intCast(g.addr)) + y * g.stride + x0 * size, (x1 - x0) * size);
    }
}
