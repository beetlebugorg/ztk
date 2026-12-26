//! The module of tests/wasm-split.sh: a part `far` with calls, a table,
//! and data on both sides of the split.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const far = @import("far.zig");

extern "env" fn load_part(id: u32) u32;

pub const Fail = error{ NotLoaded, Odd };
var may_load = true;

export fn allow(on: bool) void {
    may_load = on;
}

/// The guard of far.checked: an error in place of a trap.
fn guardFar(_: u32) Fail!void {
    if (!may_load or load_part(0) == 0) return error.NotLoaded;
}
export var guard_ref: *const anyopaque = @ptrCast(&guardFar);

/// Data of the core that the part reads and writes.
pub var shared: [64]u32 = @splat(3);
pub const words = [_][]const u8{ "a word that both sides use", "one of the core" };

pub noinline fn helper(x: u32) u32 {
    shared[x % 64] += x;
    return shared[x % 64] * 2;
}

var table: [2]*const fn (u32) u32 = .{ &helper, &far.twice };

export fn viaTable(i: u32, x: u32) u32 {
    const t: *volatile [2]*const fn (u32) u32 = &table;
    return t[i & 1](x);
}
export fn readValue(i: u32) u32 {
    const f: *const volatile *const fn (u32) u32 = &value_ref;
    return f.*(i);
}
var value_ref: *const fn (u32) u32 = &far.value;
export fn direct(x: u32) u32 {
    return far.sum(x) +% helper(x);
}
export fn floats(x: f32, y: f64, z: u64) f64 {
    return far.mixed(x, y, z);
}
export fn checked(x: u32) i32 {
    const f: *const volatile *const fn (u32) Fail!void = &check_ref;
    f.*(x) catch |e| return if (e == error.NotLoaded) -1 else -2;
    return @intCast(shared[9]);
}
var check_ref: *const fn (u32) Fail!void = &far.checked;
export fn sharedAt(i: u32) u32 {
    return shared[i % 64];
}
export fn wordLen(i: u32) u32 {
    return words[i & 1].len;
}
