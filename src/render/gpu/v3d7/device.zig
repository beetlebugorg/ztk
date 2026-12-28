//! The device of `device.zig` on the V3D 7.1 of a Raspberry Pi 5 with no
//! operating system. The driver is in `ztcl.pi5`, and `programs.zig` has the
//! program of each primitive. Only the image for the Pi 5 (`pi5.zig`) imports
//! this file.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const pi5 = @import("ztcl").pi5;
const v3d7 = pi5.v3d7;
const cache = pi5.cache;
const dev = @import("../device.zig");
const inputs = @import("../inputs.zig");
const programs = @import("programs.zig");
const prim = @import("raster").prim;
const Image = @import("raster").Image;

comptime {
    std.debug.assert(@sizeOf(dev.Fill) == @sizeOf(v3d7.Fill));
    std.debug.assert(@offsetOf(dev.Fill, "rgba") == @offsetOf(v3d7.Fill, "rgba"));
}

const max_prims = 1024;
const vtable: dev.Device.VTable = .{ .name = "v3d7", .fill = fill, .tiles = tiles, .wait = wait, .max_prims = max_prims };

/// Why the device is off, or how its last job failed.
pub var status: []const u8 = "off";
/// The jobs so far, their time with the lists, and the time of the chip.
pub var jobs: u64 = 0;
pub var all_us: i64 = 0;
pub var chip_us: i64 = 0;

var loaded: v3d7.Loaded = undefined;
var on = false;
const code_size = 64 << 10;
const job_at = pi5.room_at + code_size;
const job = pi5.room[code_size..];

pub fn open() ?dev.Device {
    pi5.v3d.init(pi5.table) catch |e| {
        status = @errorName(e);
        return null;
    };
    loaded = v3d7.load(pi5.room[0..code_size], pi5.room_at, &programs.list, &programs.vertex, &programs.bin_vertex);
    on = true;
    status = "on";
    return .{ .vtable = &vtable };
}

/// The chip reads and writes only the first GB, and an image has whole cache
/// lines and at most 255 tiles.
fn target(out: Image) ?v3d7.Target {
    const a = @intFromPtr(out.pixels.ptr);
    if (!on or out.width == 0 or out.height == 0 or out.width > 4096 or out.height > 4096) return null;
    if (a % 64 != 0 or out.width % 16 != 0 or a + @as(usize, out.width) * out.height * 4 > 1 << 30) return null;
    if (((out.width + 63) / 64) * ((out.height + 63) / 64) > 255) return null;
    return .{ .addr = @intCast(a), .width = out.width, .height = out.height, .stride = out.width * 4 };
}

fn run(j: v3d7.Job, t0: i64) bool {
    const t1 = pi5.timer.monoNow(null);
    pi5.v3d.run(j) catch |e| {
        status = @errorName(e);
        on = false;
        return false;
    };
    const t2 = pi5.timer.monoNow(null);
    jobs += 1;
    chip_us += t2 - t1;
    all_us += t2 - t0;
    return true;
}

fn fill(_: ?*anyopaque, out: Image, clear: [4]u8, fills: []const dev.Fill) bool {
    const t0 = pi5.timer.monoNow(null);
    const t = target(out) orelse return false;
    const f: []const v3d7.Fill = @ptrCast(fills);
    if (v3d7.size(t, f.len) > job.len) return false;
    const len = @as(usize, out.width) * out.height * 4;
    cache.range(.clean_invalidate, t.addr, len);
    cache.sync();
    if (!run(v3d7.build(job, job_at, t, clear, f), t0)) return false;
    cache.range(.invalidate, t.addr, len);
    cache.sync();
    return true;
}

var items: [max_prims]v3d7.Item = undefined;
var words: [max_prims][prim.max_uniforms]u32 = undefined;

const Bus = struct {
    pub fn of(_: Bus, addr: u64) u32 {
        return @intCast(addr);
    }
};

fn cleanRange(addr: usize, len: usize) void {
    cache.range(.clean, addr, len);
}

fn tiles(_: ?*anyopaque, out: Image, clear: [4]u8, prims: []const prim.Prim, list: []const u16, alpha: bool) bool {
    const t0 = pi5.timer.monoNow(null);
    var t = target(out) orelse return false;
    if (prims.len > max_prims or v3d7.itemsSize(t, prims.len) > job.len) return false;
    t.only = list;
    const lanes: [4]u32 = .{ 0, 8, 16, 24 };
    var n: usize = 0;
    for (prims) |*p| {
        // A primitive of weight 0 changes no pixel.
        if (p.a == 0) continue;
        const copy = prim.copies(p, alpha);
        const k = if (copy) prim.copyUniforms(p, Bus{}, lanes, &words[n]) else prim.uniforms(p, Bus{}, lanes, @intFromBool(alpha), &words[n]);
        items[n] = .{ .rect = .{ p.x0, p.y0, p.x1, p.y1 }, .program = if (copy) prim.copy_program else @backingInt(p.kind), .uniforms = words[n][0..k] };
        inputs.clean(p, cleanRange);
        n += 1;
    }
    // The dirty lines of the tiles go to memory first, so that no later write
    // of them covers the pixels of the chip.
    cache.tiles(.clean_invalidate, t.addr, out.width, out.height, list);
    if (!run(v3d7.buildItems(job, job_at, t, clear, &loaded, items[0..n]), t0)) return false;
    cache.tiles(.invalidate, t.addr, out.width, out.height, list);
    return true;
}

/// `tiles` ends with the job.
fn wait(_: ?*anyopaque) bool {
    return true;
}
