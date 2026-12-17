//! Writes the primitives of the integer raster spec (docs/dev/raster-spec.md)
//! for the CPU, at build time: the QPU shader of each primitive
//! (src/render/raster/shaders/prim_*.tcl, after the procs of prim.tcl),
//! compiled by the shader compiler of ztcl to a Zig function of 16 lanes.
//! The CPU and the QPU then run the same source, op for op. The raster
//! imports the file as `prim_lanes`.
//!
//! Usage: prim-gen OUT.zig SHADERS
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3) {
        std.debug.print("usage: prim-gen OUT.zig SHADERS\n", .{});
        std.process.exit(2);
    }
    const gen = ztcl.qpu.gen;
    var dir = try std.Io.Dir.cwd().openDir(init.io, args[2], .{});
    defer dir.close(init.io);
    const prelude = try dir.readFileAlloc(init.io, "prim.tcl", a, .unlimited);
    var w: std.ArrayList(u8) = .empty;
    try w.appendSlice(a, "// Written by tools/prim-gen from src/render/raster/shaders. Do not edit.\n\n");
    try w.appendSlice(a, gen.lanes_src);
    inline for (.{ "fill", "mask", "lcd", "tex", "texmask", "bilin", "erase", "rbox" }) |name| {
        var diag: ztcl.subset.Diag = .{};
        try w.append(a, '\n');
        const body = try dir.readFileAlloc(init.io, "prim_" ++ name ++ ".tcl", a, .unlimited);
        const text = try std.mem.concat(a, u8, &.{ prelude, body });
        gen.compileZig(a, text, name, &w, &diag) catch |e| {
            std.debug.print("prim-gen: {s}, line {d}: {s}\n", .{ name, diag.line, diag.msg });
            return e;
        };
    }
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = w.items });
}
