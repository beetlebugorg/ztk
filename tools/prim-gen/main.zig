//! Writes the primitives of the integer raster spec (docs/dev/raster-spec.md)
//! for the CPU, at build time: the QPU shader of each primitive of ztcl
//! (src/qpu/shaders/prim_*.tcl), compiled by the shader compiler of ztcl
//! to a Zig function of 16 lanes. The CPU and the QPU then run the same
//! source, op for op. The raster imports the file as `prim_lanes`.
//!
//! Usage: prim-gen OUT.zig
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2) {
        std.debug.print("usage: prim-gen OUT.zig\n", .{});
        std.process.exit(2);
    }
    const gen = ztcl.qpu.gen;
    const texts = ztcl.qpu.prim.texts;
    var w: std.ArrayList(u8) = .empty;
    try w.appendSlice(a, "// Written by tools/prim-gen from the QPU shaders of ztcl. Do not edit.\n\n");
    try w.appendSlice(a, gen.lanes_src);
    inline for (.{ "fill", "mask", "lcd", "tex", "texmask", "bilin", "erase", "rbox" }) |name| {
        var diag: ztcl.subset.Diag = .{};
        try w.append(a, '\n');
        gen.compileZig(a, @field(texts, name), name, &w, &diag) catch |e| {
            std.debug.print("prim-gen: {s}, line {d}: {s}\n", .{ name, diag.line, diag.msg });
            return e;
        };
    }
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[1], .data = w.items });
}
