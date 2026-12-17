//! The device of `device.zig` on the V3D of a Raspberry Pi with no OS:
//! the driver is `ztcl.pi.v3d`, in the board layer of ztcl. Only the image
//! for the Pi (`pi.zig`) imports this file.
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

const qprim = @import("ztcl").qpu.prim;
const rprim = @import("raster").prim;

comptime {
    std.debug.assert(@sizeOf(rprim.Prim) == @sizeOf(qprim.Prim));
    for (@typeInfo(rprim.Prim).@"struct".field_names) |f| {
        std.debug.assert(@offsetOf(rprim.Prim, f) == @offsetOf(qprim.Prim, f));
    }
}

const vtable: dev.Device.VTable = .{ .name = "v3d", .fill = fill, .tiles = tiles, .wait = wait, .max_prims = v3d.max_prims };

/// Turns on the V3D and gives its device, or null with the reason in
/// `v3d.status`.
pub fn open() ?dev.Device {
    v3d.init();
    if (!v3d.ready()) return null;
    return .{ .vtable = &vtable };
}

fn fill(_: ?*anyopaque, out: Image, clear: [4]u8, fills: []const dev.Fill) bool {
    const f: []const v3d.Fill = @ptrCast(fills);
    return v3d.fill(@intFromPtr(out.pixels.ptr), out.width, out.height, clear, f);
}

fn tiles(_: ?*anyopaque, out: Image, clear: [4]u8, prims: []const rprim.Prim, list: []const u16, alpha: bool) bool {
    const p: []const qprim.Prim = @ptrCast(prims);
    return v3d.submitTiles(@intFromPtr(out.pixels.ptr), out.width, out.height, clear, p, list, alpha);
}

fn wait(_: ?*anyopaque) bool {
    return v3d.waitTiles();
}
