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

const vtable: dev.Device.VTable = .{ .name = "v3d", .fill = fill, .tiles = tiles, .wait = wait, .max_prims = v3d.max_prims };

/// Turns on the V3D and gives its device, or null with the reason in
/// `v3d.status`.
pub fn open() ?dev.Device {
    v3d.init();
    if (!v3d.ready()) return null;
    if (!v3d.loadPrograms(&rprim.programs)) return null;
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
    var once: dev.Once = .{};
    for (prims) |*p| {
        // A primitive of weight 0 changes no pixel.
        if (p.a == 0) continue;
        const nu = rprim.uniforms(p, Bus{}, sh, @intFromBool(alpha), &unis[n]);
        items[n] = .{ .rect = .{ p.x0, p.y0, p.x1, p.y1 }, .program = @backingInt(p.kind), .uniforms = unis[n][0..nu] };
        cleanInputs(p, &once);
        n += 1;
    }
    return v3d.submitTiles(@intFromPtr(out.pixels.ptr), out.width, out.height, clear, items[0..n], list);
}

/// The bytes that the primitive P reads from its mask and its texture go
/// to memory, where the QPU reads them.
fn cleanInputs(p: *const rprim.Prim, once: *dev.Once) void {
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
            // The whole texture, one time for the job: the image page
            // has 4 to 16 MB, and each tile of a chart reads it.
            const len = @as(usize, p.t_h) * p.t_stride;
            if (once.first(@intCast(p.t_addr), len)) v3d.cleanRange(@intCast(p.t_addr), len);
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
