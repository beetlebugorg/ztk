//! The part of tests/wasm-split/app.zig.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const app = @import("app.zig");

/// A table that only the part reads, large enough to find in a file.
const big = blk: {
    @setEvalBranchQuota(20000);
    var t: [2048]u32 = undefined;
    for (&t, 0..) |*v, i| v.* = @as(u32, i) *% 2654435761 +% 0x51ab77;
    break :blk t;
};
var count: u32 = 40;

/// Only the part calls it, so it moves with no seed of its own.
noinline fn inner(x: u32) u32 {
    return big[x % big.len] ^ app.helper(x);
}
pub noinline fn sum(x: u32) u32 {
    count += 1;
    var s: u32 = count;
    for (0..x % 50) |i| s +%= inner(x + @as(u32, @intCast(i)));
    return s +% @as(u32, @intCast(app.words[0].len));
}
pub noinline fn twice(x: u32) u32 {
    count += 1;
    return x * 2 + count;
}
pub noinline fn mixed(x: f32, y: f64, z: u64) f64 {
    count += 1;
    return @as(f64, x) * y + @as(f64, @floatFromInt(z)) + @as(f64, @floatFromInt(big[@intCast(z % big.len)] & 7));
}
pub noinline fn checked(x: u32) app.Fail!void {
    if (x & 1 != 0) return error.Odd;
    app.shared[9] = sum(x) & 0xffff;
}
