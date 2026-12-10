//! The pool of the coordinates of the items of a canvas (ticket A4 of
//! docs/dev/canvas-scene.md).
//!
//! The coordinates of all items live in pages of `f64`. An item has a
//! slice of one page. A page does not move, so the slice of an item stays
//! good while the pool grows. The pages start at 64 numbers and double up
//! to 65,536, so a canvas of a few items has one small page. An item with
//! more numbers than a page gets a page of its own.
//!
//! A change of the count of an item takes new room at the end and leaves
//! the old room as waste; a change of the values only writes them in
//! place. When the waste passes one half of the room in use, the canvas
//! copies the coordinates of each item into one new page (`compact`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const first_page = 64;
const last_page = 65536;

pub const Pool = struct {
    pages: std.ArrayListUnmanaged([]f64) = .empty,
    /// The numbers in use in the last page.
    used: usize = 0,
    /// The numbers given out, and those of them that items still have.
    given: usize = 0,
    live: usize = 0,

    /// Room for `n` numbers, not set.
    pub fn alloc(p: *Pool, gpa: std.mem.Allocator, n: usize) ![]f64 {
        if (n == 0) return &.{};
        const room = if (p.pages.items.len == 0) 0 else p.pages.items[p.pages.items.len - 1].len - p.used;
        if (n > room) {
            const size = if (p.pages.items.len == 0) first_page else @min(p.pages.items[p.pages.items.len - 1].len * 2, last_page);
            const page = try gpa.alloc(f64, @max(size, n));
            p.pages.append(gpa, page) catch |e| {
                gpa.free(page);
                return e;
            };
            // The rest of the page before is waste.
            p.given += room;
            p.used = 0;
        }
        const page = p.pages.items[p.pages.items.len - 1];
        const s = page[p.used..][0..n];
        p.used += n;
        p.given += n;
        p.live += n;
        return s;
    }

    /// Gives back the room of `s`, a slice of `alloc` or a part of one.
    pub fn release(p: *Pool, s: []const f64) void {
        p.live -= s.len;
    }

    /// True when the waste is more than one half of the room given out.
    pub fn wasteful(p: *const Pool) bool {
        return p.given > first_page and p.live * 2 < p.given;
    }

    pub fn deinit(p: *Pool, gpa: std.mem.Allocator) void {
        for (p.pages.items) |page| gpa.free(page);
        p.pages.deinit(gpa);
        p.* = .{};
    }

    /// A pool with one page of `n` numbers, for a compaction: its `alloc`
    /// of the live numbers then makes no allocation and does not fail.
    pub fn initCapacity(gpa: std.mem.Allocator, n: usize) !Pool {
        var p: Pool = .{};
        if (n == 0) return p;
        const page = try gpa.alloc(f64, n);
        p.pages.append(gpa, page) catch |e| {
            gpa.free(page);
            return e;
        };
        return p;
    }

    /// Room from the page of `initCapacity`, which has it.
    pub fn take(p: *Pool, n: usize) []f64 {
        if (n == 0) return &.{};
        const s = p.pages.items[0][p.used..][0..n];
        p.used += n;
        p.given += n;
        p.live += n;
        return s;
    }
};

test "coords: slices stay in place, a big item has its own page, and the waste is counted" {
    const gpa = std.testing.allocator;
    var p: Pool = .{};
    defer p.deinit(gpa);
    const a = try p.alloc(gpa, 4);
    @memcpy(a, &[_]f64{ 1, 2, 3, 4 });
    var keep: [40][]f64 = undefined;
    for (&keep, 0..) |*k, i| {
        k.* = try p.alloc(gpa, 4);
        @memset(k.*, @floatFromInt(i));
    }
    // The first slice did not move while the pool grew.
    try std.testing.expectEqualSlices(f64, &.{ 1, 2, 3, 4 }, a);
    for (keep, 0..) |k, i| try std.testing.expectEqual(@as(f64, @floatFromInt(i)), k[3]);
    const big = try p.alloc(gpa, 100_000);
    try std.testing.expectEqual(@as(usize, 100_000), big.len);
    try std.testing.expect(!p.wasteful());
    p.release(big);
    try std.testing.expect(p.wasteful());
    var q = try Pool.initCapacity(gpa, p.live);
    defer q.deinit(gpa);
    try std.testing.expectEqual(@as(usize, 4), q.take(4).len);
}
