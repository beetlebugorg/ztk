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

test "the programs of a page mix their texels as the primitives do" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var diag: ztcl.subset.Diag = .{};
    var prng = std.Random.DefaultPrng.init(12);
    const rnd = prng.random();
    rnd.bytes(&mem);
    for (mem[0..2048]) |*m| m.* = switch (rnd.uintLessThan(u8, 4)) {
        0 => 0,
        1 => 255,
        else => m.*,
    };
    for (prim.page_programs, 0..) |text, k| {
        const images = k != 1;
        const tiles = k == 2;
        const sh = ztcl.qpu.gen.compileFor(arena.allocator(), text, .four, &diag) catch |e| {
            std.debug.print("program {d}, line {d}: {s}\n", .{ k, diag.line, diag.msg });
            return e;
        };
        try std.testing.expectEqual(2, sh.varyings);
        const stride: u32 = if (images) 64 else 16;
        for (0..200) |n| {
            const a: u8 = if (n % 3 == 0) 255 else rnd.int(u8);
            const color = [3]u8{ rnd.int(u8), rnd.int(u8), rnd.int(u8) };
            const u0_: u32 = rnd.uintLessThan(u32, 8);
            const v0: u32 = rnd.uintLessThan(u32, 20);
            var part: [2]sim.Vec = undefined;
            var color_in: sim.Vec = undefined;
            for (0..16) |l| {
                part[0][l] = @bitCast(@as(f32, @floatFromInt(u0_ + l % 4)) + 0.5 - 2.25);
                part[1][l] = @bitCast(@as(f32, @floatFromInt(v0 + l / 4)) + 0.5 - 1.75);
                color_in[l] = rnd.int(u32);
            }
            const samples: [4]sim.Vec = @splat(color_in);
            const page = Bus.of(.{}, @intFromPtr(&mem));
            // A tile of 5 by 3 texels, at places some tiles from its corner.
            const f = struct {
                fn of(x: f32) u32 {
                    return @bitCast(x);
                }
            }.of;
            const uni: []const u32 = if (tiles) &.{ a, 0, 8, 16, 24, page, stride, f(5), f(1.0 / 5.0), f(3), f(1.0 / 3.0) } else if (images) &.{ a, 0, 8, 16, 24, page, stride } else &.{ color[0], color[1], color[2], a, 0, 8, 16, 24, page, stride };
            var b: sim.Batch = .{
                .x = @splat(0),
                .y = @splat(0),
                .color = color_in,
                .samples = &samples,
                .uniforms = uni,
                .vary = &.{ .{ .part = part[0], .constant = 2.25 }, .{ .part = part[1], .constant = 1.75 } },
                .mem = &mem,
                .mem_base = bus_base,
            };
            sim.run(sh.code, &b) catch |e| {
                std.debug.print("program {d} at {d}: {s}\n", .{ k, b.at, b.why });
                return e;
            };
            for (0..16) |l| {
                const tx: u32 = @intCast(u0_ + l % 4);
                const ty: u32 = @intCast(v0 + l / 4);
                const at = (if (tiles) ty % 3 else ty) * stride + (if (tiles) tx % 5 else tx) * @as(u32, if (images) 4 else 1);
                var want: [4]u8 = @bitCast(color_in[l]);
                const w = prim.mul8(if (images) mem[at + 3] else mem[at], a);
                prim.blend(false, &want, if (images) mem[at..][0..3].* else color, w);
                if (w != 0) want[3] = 255;
                try std.testing.expectEqual(want, @as([4]u8, @bitCast(b.color[l])));
                try std.testing.expectEqual(w != 0, (b.wrote >> @intCast(l)) & 1 == 1);
            }
        }
    }
}
