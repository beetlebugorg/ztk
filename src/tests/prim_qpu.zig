//! The primitives of the integer raster spec (docs/dev/raster-spec.md) on
//! the CPU (`raster.prim.run`) and on the QPU (the shaders of
//! `raster/shaders/`, run in the emulator of ztcl) give the same bytes: random primitives over random
//! pixels, each pixel compared.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const ztcl = @import("ztcl");
const prim = raster.prim;
const sim = ztcl.qpu.sim;

/// The memory of the test: textures and masks. The emulator sees it at
/// the bus address `bus_base`.
var mem: [8192]u8 align(16) = undefined;
const bus_base: u32 = 0xC000_0000;

const Bus = struct {
    pub fn of(_: Bus, addr: u64) u32 {
        return bus_base + @as(u32, @intCast(addr - @intFromPtr(&mem)));
    }
};

test "the primitives give the same bytes on the CPU and in the shaders of the QPU" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const A = arena.allocator();
    var diag: ztcl.subset.Diag = .{};
    var code: [prim.programs.len][]const u64 = undefined;
    for (prim.programs, 0..) |text, i| {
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
            .kind = @fromBackingInt(@intCast(n % 8)),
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
            .rbox => {
                p.color[3] = if (n % 3 == 0) 255 else rnd.int(u8);
                p.m_sx = rnd.int(u32);
                const bx0: i32 = (@as(i32, p.x0) << 8) + rnd.intRangeAtMost(i32, -640, 640);
                const by0: i32 = (@as(i32, p.y0) << 8) + rnd.intRangeAtMost(i32, -640, 640);
                const bx1: i32 = bx0 + rnd.intRangeAtMost(i32, 128, 6400);
                const by1: i32 = by0 + rnd.intRangeAtMost(i32, 128, 1920);
                const ro = rnd.intRangeAtMost(i32, 0, @divTrunc(@min(bx1 - bx0, by1 - by0), 2));
                const bw = rnd.intRangeAtMost(i32, 0, @divTrunc(@min(bx1 - bx0, by1 - by0), 3));
                p.tu0 = bx0;
                p.tv0 = by0;
                p.ux = .{ .mag = @bitCast(bx1), .neg = @bitCast(by1) };
                p.uy = .{ .mag = @bitCast(ro), .neg = @bitCast(bw) };
                p.vx = .{ .mag = @bitCast(@as(i32, @max(ro - bw, 0))) };
            },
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
        var unis: [prim.max_uniforms]u32 = undefined;
        const nu = prim.uniforms(&p, Bus{}, .{ 0, 8, 16, 24 }, af, &unis);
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
                sim.run(code[@backingInt(p.kind)], &b) catch |e| {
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

test "the copy of an opaque picture gives the bytes of the tex primitive" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var diag: ztcl.subset.Diag = .{};
    const code = (ztcl.qpu.gen.compile(arena.allocator(), prim.gpu_programs[prim.copy_program], &diag) catch |e| {
        std.debug.print("line {d}: {s}\n", .{ diag.line, diag.msg });
        return e;
    }).code;
    var prng = std.Random.DefaultPrng.init(2440);
    const rnd = prng.random();
    rnd.bytes(&mem);
    for (0..mem.len / 4) |i| mem[i * 4 + 3] = 255;
    const W = 40;
    const H = 24;
    var cpu: [W * H * 4]u8 = undefined;
    for (0..200) |n| {
        rnd.bytes(&cpu);
        var gpu = cpu;
        const w = rnd.intRangeAtMost(u16, 1, 20);
        const h = rnd.intRangeAtMost(u16, 1, 14);
        const x0 = rnd.intRangeAtMost(u16, 0, W - 20);
        const y0 = rnd.intRangeAtMost(u16, 0, H - 14);
        // The fraction of the first texel changes no pixel.
        const p: prim.Prim = .{
            .x0 = x0,
            .y0 = y0,
            .x1 = x0 + w,
            .y1 = y0 + h,
            .kind = .tex,
            .a = 255,
            .solid = 1,
            .t_addr = @intFromPtr(&mem) + 64,
            .t_w = 32,
            .t_h = 24,
            .t_stride = 128,
            .tu0 = (rnd.intRangeAtMost(i32, 0, 12) << 16) + rnd.intRangeAtMost(i32, 0, 0xffff),
            .tv0 = (rnd.intRangeAtMost(i32, 0, 10) << 16) + rnd.intRangeAtMost(i32, 0, 0xffff),
            .ux = .{ .mag = 1 << 16 },
            .vy = .{ .mag = 1 << 16 },
        };
        try std.testing.expect(prim.copies(&p, false) and !prim.copies(&p, true));
        prim.refRun(false, &p, .{ .pixels = &cpu, .width = W, .height = H }, .{ 0, 0, W, H });
        // The order of the channels in a word of the tile, and another one.
        const sh: [4]u32 = if (n % 2 == 0) .{ 0, 8, 16, 24 } else .{ 16, 8, 0, 24 };
        var unis: [prim.max_uniforms]u32 = undefined;
        const nu = prim.copyUniforms(&p, Bus{}, sh, &unis);
        for (y0..p.y1) |y| {
            var x: u32 = x0;
            while (x < p.x1) : (x += 16) {
                var b: sim.Batch = .{ .x = undefined, .y = @splat(@intCast(y)), .color = @splat(0), .uniforms = unis[0..nu], .mem = &mem, .mem_base = bus_base };
                for (0..16) |l| b.x[l] = @min(x + @as(u32, @intCast(l)), p.x1 - 1);
                try sim.run(code, &b);
                for (0..16) |l| {
                    const lx = x + l;
                    if (lx >= p.x1) break;
                    for (0..4) |c| gpu[(y * W + lx) * 4 + c] = @truncate(b.color[l] >> @intCast(sh[c]));
                }
            }
        }
        try std.testing.expectEqualSlices(u8, &cpu, &gpu);
    }
}
