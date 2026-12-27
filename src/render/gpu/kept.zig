//! The primitives of the boxes and the shadows that stay from frame to
//! frame. The mask of a round corner, a border, or a shadow comes from a
//! float formula for each pixel on the CPU (`raster/lower.zig`), which is
//! slow on a small board. The cards and the buttons over a picture that
//! moves are the same quads in each frame, so their masks are too.
//!
//! The key is the whole quad and the size of the image, so a kept result
//! is the one that `lower` would give. When there is no more room, a new
//! quad gets nothing kept, and the next frame starts with an empty list:
//! the primitives of a frame point into the memory here until its end.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const raster = @import("raster");
const lowering = raster.lowering;
const Prim = raster.prim.Prim;
const Quad = raster.Quad;

pub const Kept = struct {
    /// The memory of the masks.
    mem: []align(64) u8,
    used: usize,
    entries: [max_entries]Entry,
    n: usize,
    prims: [max_prims]Prim,
    n_prims: usize,
    /// The index of an entry plus 1 by the hash of its key, 0 for none.
    table: [table_len]u16,
    full: bool,
    /// The quads that were kept, and those that were new, for the tests.
    hits: u64,
    misses: u64,

    const max_entries = 512;
    const max_prims = 4096;
    const table_len = 1024;
    const Entry = struct { quad: Quad, size: [2]u32, first: u32, count: u32 };

    /// Field by field: the lists are too large for the stack of a core of
    /// a board.
    pub fn init(k: *Kept, mem: []align(64) u8) void {
        k.mem = mem;
        k.hits = 0;
        k.misses = 0;
        k.clear();
    }

    fn clear(k: *Kept) void {
        k.full = false;
        k.used = 0;
        k.n = 0;
        k.n_prims = 0;
        @memset(&k.table, 0);
    }

    /// Before the first quad of a frame.
    pub fn frame(k: *Kept) void {
        if (k.full) k.clear();
    }

    /// The primitives of Q as `lowering.lower` gives them, valid until the
    /// next `frame`, or null when Q has no mask of its own or no room.
    pub fn lower(k: *Kept, q: *const Quad, pages: raster.Pages, img: raster.Image) ?[]const Prim {
        const kind = q.kind;
        if (kind != @backingInt(raster.Kind.box) and kind != @backingInt(raster.Kind.shadow)) return null;
        const size = [2]u32{ img.width, img.height };
        const key = std.mem.asBytes(q);
        var at: usize = @intCast(std.hash.Wyhash.hash(0, key) % table_len);
        while (k.table[at] != 0) : (at = (at + 1) % table_len) {
            const e = &k.entries[k.table[at] - 1];
            if (std.mem.eql(u8, std.mem.asBytes(&e.quad), key) and std.meta.eql(e.size, size)) {
                k.hits += 1;
                return k.prims[e.first..][0..e.count];
            }
        }
        k.misses += 1;
        if (k.full) return null;
        var o: lowering.Out = .{ .mem = k.mem[k.used..] };
        if (k.n == max_entries or !lowering.lower(q, pages, img, &o) or k.n_prims + o.n > max_prims) {
            k.full = true;
            return null;
        }
        const first = k.n_prims;
        @memcpy(k.prims[first..][0..o.n], o.slice());
        k.n_prims += o.n;
        k.used = @min(k.mem.len, k.used + std.mem.alignForward(usize, o.used, 64));
        k.entries[k.n] = .{ .quad = q.*, .size = size, .first = @intCast(first), .count = @intCast(o.n) };
        k.n += 1;
        k.table[at] = @intCast(k.n);
        return k.prims[first..][0..o.n];
    }
};

const t = std.testing;

fn testQuad(kind: raster.Kind, x: f32) Quad {
    var q = std.mem.zeroes(Quad);
    q.kind = @backingInt(kind);
    q.rect = .{ x, 20, 90, 60 };
    q.clip = .{ 0, 0, 400, 300 };
    // Radii that differ give a mask and no `rbox`.
    q.radii = .{ 12, 4, 9, 0 };
    q.border = .{ 1, 2, 1, 1 };
    q.fill = .{ 0.9, 0.5, 0.2, 0.8 };
    q.fill2 = q.fill;
    q.border_color = .{ 0, 0, 0, 1 };
    q.params = if (kind == .shadow) .{ 0, 0, 14, 1 } else .{ 0, 0, 0, 1 };
    return q;
}

/// The primitives of A and B are the same, with the same bytes of masks.
fn expectSame(a: []const Prim, b: []const Prim) !void {
    try t.expectEqual(a.len, b.len);
    for (a, b) |p, q| {
        var q2 = q;
        q2.m_addr = p.m_addr;
        try t.expectEqual(p, q2);
        if (p.kind != .mask) continue;
        const len = @as(usize, p.m_sy) * (p.y1 - p.y0);
        const x: [*]const u8 = @ptrFromInt(@as(usize, @intCast(p.m_addr)));
        const y: [*]const u8 = @ptrFromInt(@as(usize, @intCast(q.m_addr)));
        try t.expectEqualSlices(u8, x[0..len], y[0..len]);
    }
}

fn testKept(room: usize) !*Kept {
    const k = try t.allocator.create(Kept);
    k.init(try t.allocator.alignedAlloc(u8, .@"64", room));
    return k;
}

fn freeKept(k: *Kept) void {
    t.allocator.free(k.mem);
    t.allocator.destroy(k);
}

test "gpu: a kept box and shadow are those of a new frame, and a change makes new ones" {
    const k = try testKept(1 << 20);
    defer freeKept(k);
    const img: raster.Image = .{ .width = 400, .height = 300, .pixels = &.{} };
    const wide: raster.Image = .{ .width = 90, .height = 300, .pixels = &.{} };
    const mem = try t.allocator.alloc(u8, 1 << 20);
    defer t.allocator.free(mem);
    var quads = [_]Quad{ testQuad(.box, 30), testQuad(.shadow, 30), testQuad(.box, 30.5), testQuad(.box, 30) };
    quads[3].fill[3] = 0.4;
    quads[3].fill2 = quads[3].fill;
    var masks: usize = 0;
    for (0..3) |_| {
        k.frame();
        for ([_]raster.Image{ img, wide }) |to| for (&quads) |*q| {
            var o: lowering.Out = .{ .mem = mem };
            try t.expect(lowering.lower(q, .{}, to, &o));
            for (o.slice()) |p| masks += @intFromBool(p.kind == .mask);
            try expectSame(o.slice(), k.lower(q, .{}, to).?);
        };
    }
    try t.expect(masks > 0);
    try t.expectEqual(8, k.misses);
    try t.expectEqual(16, k.hits);
    // Another kind has pixels that can change behind the same quad.
    const glyph = testQuad(.glyph, 30);
    try t.expectEqual(null, k.lower(&glyph, .{}, img));
}

test "gpu: with no room the kept primitives stay valid until the next frame" {
    const k = try testKept(24 << 10);
    defer freeKept(k);
    const img: raster.Image = .{ .width = 400, .height = 300, .pixels = &.{} };
    const mem = try t.allocator.alloc(u8, 1 << 20);
    defer t.allocator.free(mem);
    const one = testQuad(.shadow, 10);
    var o: lowering.Out = .{ .mem = mem };
    try t.expect(lowering.lower(&one, .{}, img, &o));
    const first = k.lower(&one, .{}, img).?;
    var x: f32 = 11;
    while (!k.full) : (x += 1) {
        try t.expect(x < 300);
        const q = testQuad(.shadow, x);
        _ = k.lower(&q, .{}, img);
    }
    try expectSame(o.slice(), first);
    try expectSame(o.slice(), k.lower(&one, .{}, img).?);
    k.frame();
    try t.expectEqual(0, k.n);
    try expectSame(o.slice(), k.lower(&one, .{}, img).?);
}
