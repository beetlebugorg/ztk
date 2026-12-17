//! The primitives of the integer raster spec (docs/dev/raster-spec.md) on
//! the CPU (`raster.prim.run`) and on the QPU (the shaders of ztcl, run in
//! its emulator) give the same bytes: random primitives over random
//! pixels, each pixel compared.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const ztcl = @import("ztcl");
const prim = raster.prim;
const qp = ztcl.qpu.prim;
const sim = ztcl.qpu.sim;

comptime {
    std.debug.assert(@sizeOf(prim.Prim) == @sizeOf(qp.Prim));
    for (@typeInfo(prim.Prim).@"struct".field_names) |f| {
        std.debug.assert(@offsetOf(prim.Prim, f) == @offsetOf(qp.Prim, f));
    }
}

/// The memory of the test: textures and masks. The emulator sees it at
/// the bus address `bus_base`.
var mem: [8192]u8 align(16) = undefined;
const bus_base: u32 = 0xC000_0000;

fn busOf(addr: u64) u32 {
    return bus_base + @as(u32, @intCast(addr - @intFromPtr(&mem)));
}

test "the primitives give the same bytes on the CPU and in the shaders of the QPU" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const A = arena.allocator();
    var diag: ztcl.subset.Diag = .{};
    var code: [7][]const u64 = undefined;
    inline for (.{ qp.texts.fill, qp.texts.mask, qp.texts.lcd, qp.texts.tex, qp.texts.texmask, qp.texts.bilin, qp.texts.erase }, 0..) |text, i| {
        code[i] = (ztcl.qpu.gen.compile(A, text, &diag) catch |e| {
            std.debug.print("shader {d}, line {d}: {s}\n", .{ i, diag.line, diag.msg });
            return e;
        }).code;
    }
    var prng = std.Random.DefaultPrng.init(2437);
    const rnd = prng.random();
    rnd.bytes(&mem);
    for (mem[0..2048]) |*m| m.* = switch (rnd.uintLessThan(u8, 4)) {
        0 => 0,
        1 => 255,
        else => m.*,
    };
    const W = 40;
    const H = 12;
    var cpu: [W * H * 4]u8 = undefined;
    for (0..600) |n| {
        rnd.bytes(&cpu);
        var gpu = cpu;
        const x0 = rnd.intRangeAtMost(u16, 0, 30);
        const y0 = rnd.intRangeAtMost(u16, 0, 8);
        var p: prim.Prim = .{
            .x0 = x0,
            .y0 = y0,
            .x1 = x0 + rnd.intRangeAtMost(u16, 1, 24),
            .y1 = y0 + rnd.intRangeAtMost(u16, 1, 6),
            .kind = @fromBackingInt(@intCast(n % 7)),
            .a = switch (n % 4) {
                0 => 255,
                1 => 0,
                else => rnd.int(u8),
            },
            .color = .{ rnd.int(u8), rnd.int(u8), rnd.int(u8), 0 },
        };
        const pw: u32 = p.x1 - p.x0;
        switch (p.kind) {
            .fill => {},
            .mask, .lcd, .texmask, .erase => {
                p.m_sx = if (p.kind == .lcd) 3 else rnd.intRangeAtMost(u32, 0, 1);
                p.m_sy = rnd.intRangeAtMost(u32, 0, 1) * pw * p.m_sx + rnd.intRangeAtMost(u32, 0, 3);
                p.m_addr = @intFromPtr(&mem) + rnd.intRangeAtMost(u32, 0, 600);
            },
            .tex, .bilin => {},
        }
        if (p.kind == .tex or p.kind == .texmask or p.kind == .bilin) {
            p.edge = rnd.int(u1);
            p.t_addr = @intFromPtr(&mem) + 4096;
            p.t_w = rnd.intRangeAtMost(u16, 1, 16);
            p.t_h = rnd.intRangeAtMost(u16, 1, 16);
            p.t_stride = 64;
            p.tu0 = rnd.intRangeAtMost(i32, -(4 << 16), 20 << 16);
            p.tv0 = rnd.intRangeAtMost(i32, -(4 << 16), 20 << 16);
            inline for (.{ "ux", "uy", "vx", "vy" }) |f| {
                @field(p, f) = .{ .mag = rnd.intRangeAtMost(u32, 0, 2 << 16), .neg = rnd.int(u1) };
            }
        }
        const af: u32 = @intCast(n / 6 % 2);
        const t: prim.Target = .{ .pixels = &cpu, .width = W, .height = H };
        if (af == 1) prim.refRun(true, &p, t, .{ 0, 0, W, H }) else prim.refRun(false, &p, t, .{ 0, 0, W, H });
        // A primitive of weight 0 changes nothing: the driver skips it.
        if (p.a == 0) continue;

        // The shader, 16 pixels of a row at a time. A lane past the end
        // of the row repeats its last pixel.
        var unis: [qp.max_uniforms]u32 = undefined;
        const nu = qp.uniforms(@ptrCast(&p), busOf, .{ 0, 8, 16, 24 }, af, &unis);
        const x1 = @min(p.x1, W);
        const y1 = @min(p.y1, H);
        var y: u32 = p.y0;
        while (y < y1) : (y += 1) {
            var x: u32 = p.x0;
            while (x < x1) : (x += 16) {
                var b: sim.Batch = .{ .x = undefined, .y = @splat(y), .color = undefined, .uniforms = unis[0..nu], .mem = &mem, .mem_base = bus_base };
                for (0..16) |l| {
                    const lx = @min(x + @as(u32, @intCast(l)), x1 - 1);
                    b.x[l] = lx;
                    b.color[l] = std.mem.readInt(u32, gpu[(y * W + lx) * 4 ..][0..4], .little);
                }
                sim.run(code[qp.shaderIndex(@fromBackingInt(@intCast(@backingInt(p.kind))))], &b) catch |e| {
                    std.debug.print("case {d}: {s} at {d}\n", .{ n, b.why, b.at });
                    return e;
                };
                for (0..16) |l| {
                    const lx = x + @as(u32, @intCast(l));
                    if (lx >= x1) break;
                    std.mem.writeInt(u32, gpu[(y * W + lx) * 4 ..][0..4], b.color[l], .little);
                }
            }
        }
        if (!std.mem.eql(u8, &cpu, &gpu)) {
            for (0..W * H) |i| if (!std.mem.eql(u8, cpu[i * 4 ..][0..4], gpu[i * 4 ..][0..4])) {
                std.debug.print("case {d} kind {s}: pixel {d},{d} cpu {any} gpu {any}\n", .{ n, @tagName(p.kind), i % W, i / W, cpu[i * 4 ..][0..4], gpu[i * 4 ..][0..4] });
                break;
            };
            return error.TestUnexpectedResult;
        }
    }
}
