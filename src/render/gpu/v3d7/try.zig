//! Draws random primitives with the V3D 7.1 of a Raspberry Pi 5 under Linux,
//! and compares each byte with `refRun`, the reference of the raster spec.
//! It talks to the driver of the kernel, with no Mesa.
//!
//! `drm` is `src/uk/pi/v3d7drm.zig` of ztcl, `prim` is `raster/prim.zig`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const prim = @import("prim");
const drm = @import("drm");
const v3d = drm.v3d;
const programs = @import("programs.zig");
const print = std.debug.print;

const Prim = prim.Prim;
const page = 1 << 20;
/// The masks and the textures: here for the reference, and a copy for the chip.
var cpu: [page]u8 align(4096) = undefined;
const Bus = struct {
    addr: u32,
    pub fn of(b: Bus, a: u64) u32 {
        return b.addr +% @as(u32, @truncate(a -% @intFromPtr(&cpu)));
    }
};

fn step(r: std.Random, limit: u32) prim.Step {
    return .{ .mag = r.uintLessThan(u32, limit), .neg = r.uintLessThan(u32, 2) };
}
fn random(r: std.Random, kind: prim.Kind, W: u32, H: u32) Prim {
    const x = r.uintLessThan(u32, W);
    const y = r.uintLessThan(u32, H);
    const w = 1 + r.uintLessThan(u32, @min(W - x, 180));
    const h = 1 + r.uintLessThan(u32, @min(H - y, 120));
    var p: Prim = .{ .x0 = @intCast(x), .y0 = @intCast(y), .x1 = @intCast(x + w), .y1 = @intCast(y + h), .kind = kind, .a = if (r.boolean()) 255 else r.int(u8), .color = @bitCast(r.int(u32)) };
    const base = @intFromPtr(&cpu);
    switch (kind) {
        .fill => {},
        .mask, .lcd, .erase, .texmask => {
            p.m_sx = if (kind == .lcd) 3 else 1;
            p.m_sy = if (r.uintLessThan(u32, 8) == 0) 0 else 560 + r.uintLessThan(u32, 200);
            p.m_addr = base + r.uintLessThan(u32, page - 200 * 800);
        },
        else => {},
    }
    switch (kind) {
        .tex, .texmask, .bilin => {
            p.t_w = @intCast(1 + r.uintLessThan(u32, 256));
            p.t_h = @intCast(1 + r.uintLessThan(u32, 256));
            p.t_stride = 1024 + 4 * r.uintLessThan(u32, 100);
            p.t_addr = base + 4 * r.uintLessThan(u32, (page - 256 * 1424) / 4);
            p.edge = r.uintLessThan(u8, 2);
            if (kind != .bilin or p.t_w > 1 and p.t_h > 1) {} else p.edge = 1;
            p.tu0 = r.intRangeAtMost(i32, -40 << 16, 300 << 16);
            p.tv0 = r.intRangeAtMost(i32, -40 << 16, 300 << 16);
            p.ux = step(r, 3 << 16);
            p.uy = step(r, 3 << 16);
            p.vx = step(r, 3 << 16);
            p.vy = step(r, 3 << 16);
        },
        .rbox => {
            const ro = @as(i32, @intCast(r.uintLessThan(u32, @min(w, h) * 128 + 1)));
            const bw = @as(i32, @intCast(r.uintLessThan(u32, @min(w, h) * 128 + 1)));
            p.tu0 = @intCast(x * 256 + r.uintLessThan(u32, 256));
            p.tv0 = @intCast(y * 256 + r.uintLessThan(u32, 256));
            p.ux = .{ .mag = (x + w) * 256, .neg = (y + h) * 256 };
            p.uy = .{ .mag = @bitCast(ro), .neg = @bitCast(bw) };
            p.vx = .{ .mag = @intCast(@max(ro - bw, 0)) };
            p.m_sx = r.int(u32);
        },
        else => {},
    }
    return p;
}

const max = 1000;
var items: [max]v3d.Item = undefined;
var words: [max][prim.max_uniforms]u32 = undefined;

fn put(p: *const Prim, n: usize, bus: Bus, alpha: bool) void {
    const copy = prim.copies(p, alpha);
    const sh: [4]u32 = .{ 0, 8, 16, 24 };
    const k = if (copy) prim.copyUniforms(p, bus, sh, &words[n]) else prim.uniforms(p, bus, sh, @intFromBool(alpha), &words[n]);
    items[n] = .{ .rect = .{ p.x0, p.y0, p.x1, p.y1 }, .program = if (copy) prim.copy_program else @backingInt(p.kind), .uniforms = words[n][0..k] };
}

pub fn main() void {
    drm.open();
    var prng = std.Random.DefaultPrng.init(7);
    const r = prng.random();
    r.bytes(&cpu);
    const mem = drm.alloc(page);
    @memcpy(mem.mem[0..page], &cpu);
    const code = drm.alloc(65536);
    const loaded = v3d.load(code.mem, code.addr, &programs.list, &programs.vertex, &programs.bin_vertex);
    const bus: Bus = .{ .addr = mem.addr };
    const W = 800;
    const H = 480;
    const img = drm.alloc(W * H * 4);
    const want = std.heap.page_allocator.alloc(u8, W * H * 4) catch return;
    var bad_all: usize = 0;
    for (0..10) |which| for ([_]bool{ false, true }) |alpha| {
        // One kind, then all of them in one picture, one over the other.
        var bad: usize = 0;
        var worst: u8 = 0;
        for (0..12) |_| {
            const n: usize = if (which == 9) 400 else 60;
            const clear = [4]u8{ 10, 200, 90, if (alpha) 128 else 255 };
            for (0..W * H) |i| want[i * 4 ..][0..4].* = clear;
            for (0..n) |i| {
                const kind: prim.Kind = @fromBackingInt(@as(u8, @intCast(if (which >= 8) (if (which == 8) @as(usize, @backingInt(prim.Kind.tex)) else r.uintLessThan(usize, 8)) else which)));
                var p = random(r, kind, W, H);
                if (which == 8) {
                    // A picture of its own size, for the copy.
                    p.a = 255;
                    p.solid = 1;
                    p.tu0 = 0;
                    p.tv0 = 0;
                    p.t_w = 256;
                    p.t_h = 256;
                    p.ux = .{ .mag = 1 << 16 };
                    p.vy = .{ .mag = 1 << 16 };
                    p.uy = .{};
                    p.vx = .{};
                }
                if (p.a == 0) p.a = 1;
                if (which == 8 and !alpha) {
                    // The reference takes the texels as opaque.
                    var q = p;
                    q.kind = .tex;
                    copyRef(&q, want, W);
                } else if (alpha) prim.refRun(true, &p, .{ .pixels = want, .width = W, .height = H }, .{ 0, 0, W, H }) else prim.refRun(false, &p, .{ .pixels = want, .width = W, .height = H }, .{ 0, 0, W, H });
                put(&p, i, bus, alpha);
            }
            const t: v3d.Target = .{ .addr = img.addr, .width = W, .height = H, .stride = W * 4 };
            const job = drm.alloc(v3d.itemsSize(t, n));
            @memset(img.mem, 0xee);
            drm.run(&.{ job, img, code, mem }, img, v3d.buildItems(job.mem, job.addr, t, clear, &loaded, items[0..n]));
            for (want, img.mem[0..want.len], 0..) |a, b, i| if (a != b) {
                if (bad == 0) print("  first: {d},{d} byte {d}: {d}, not {d}\n", .{ i / 4 % W, i / 4 / W, i % 4, b, a });
                bad += 1;
                worst = @max(worst, if (a > b) a - b else b - a);
            };
            drm.free(job);
        }
        print("{s:>8} {s}: {d} wrong bytes, at most by {d}\n", .{ if (which == 9) "all" else if (which == 8) "copy" else @tagName(@as(prim.Kind, @fromBackingInt(@as(u8, @intCast(which))))), if (alpha) "alpha " else "opaque", bad, worst });
        bad_all += bad;
    };
    speed(&loaded, bus, code, mem);
    print("{s}\n", .{if (bad_all == 0) "all right" else "WRONG"});
}
fn copyRef(p: *const Prim, want: []u8, W: usize) void {
    for (p.y0..p.y1) |y| for (p.x0..p.x1) |x| {
        const s: *const [4]u8 = @ptrFromInt(p.t_addr + (y - p.y0) * p.t_stride + (x - p.x0) * 4);
        want[(y * W + x) * 4 ..][0..4].* = .{ s[0], s[1], s[2], 255 };
    };
}

/// Full HD: tiles of 256 by 256, then letters.
fn speed(loaded: *const v3d.Loaded, bus: Bus, code: drm.Bo, mem: drm.Bo) void {
    const W = 1920;
    const H = 1080;
    const img = drm.alloc(W * H * 4);
    const t: v3d.Target = .{ .addr = img.addr, .width = W, .height = H, .stride = W * 4 };
    const job = drm.alloc(v3d.itemsSize(t, max));
    inline for (.{ "copied tiles", "blended tiles", "tiles between sizes", "1,000 letters" }, 0..) |name, m| {
        var n: usize = 0;
        if (m < 3) {
            var y: u32 = 0;
            while (y < H) : (y += 256) {
                var x: u32 = 0;
                while (x < W) : (x += 256) {
                    var p: Prim = .{ .x0 = @intCast(x), .y0 = @intCast(y), .x1 = @intCast(@min(x + 256, W)), .y1 = @intCast(@min(y + 256, H)), .kind = if (m == 2) .bilin else .tex, .a = 255, .solid = if (m == 0) 1 else 0, .edge = 1 };
                    p.t_addr = @intFromPtr(&cpu) + n * 4096;
                    p.t_w = 256;
                    p.t_h = 256;
                    p.t_stride = 1024;
                    p.ux = .{ .mag = 1 << 16 };
                    p.vy = .{ .mag = 1 << 16 };
                    put(&p, n, bus, false);
                    n += 1;
                }
            }
        } else for (0..1000) |i| {
            const x: u16 = @intCast(i % 100 * 18);
            const y: u16 = @intCast(i / 100 * 40);
            put(&.{ .x0 = x, .y0 = y, .x1 = x + 12, .y1 = y + 18, .kind = .mask, .a = 255, .m_addr = @intFromPtr(&cpu) + i * 300, .m_sx = 1, .m_sy = 12 }, n, bus, false);
            n += 1;
        }
        const t0 = drm.now();
        for (0..100) |_| _ = v3d.buildItems(job.mem, job.addr, t, .{ 1, 2, 3, 255 }, loaded, items[0..n]);
        const t1 = drm.now();
        const j = v3d.buildItems(job.mem, job.addr, t, .{ 1, 2, 3, 255 }, loaded, items[0..n]);
        for (0..100) |_| drm.run(&.{ job, img, code, mem }, img, j);
        print("1920x1080 {s}: lists {d:.2} ms, chip {d:.2} ms\n", .{ name, (t1 - t0) / 100, (drm.now() - t1) / 100 });
    }
}
