//! The native commands of the package `demo` in the runtime of an
//! Android app: the commands of demo.zig, and two more for the test.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztcl = @import("ztcl");
const demo = @import("demo.zig");

extern fn demo_format(buf: [*]u8, len: usize, n: c_int) c_int;

pub fn register(it: *ztcl.Interp) !void {
    try demo.register(it);
    try it.register("demo::format", cmdFormat);
    try it.register("demo::folder", cmdFolder);
}

/// demo::format N: gives "c" and 2 * N, from snprintf in src/format.c.
fn cmdFormat(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return it.wrongArgs("demo::format n");
    const n = try it.int(argv[1]);
    var buf: [32]u8 = undefined;
    const len = demo_format(&buf, buf.len, @intCast(n));
    if (len < 0 or len >= buf.len) return it.fail("demo::format: no room", .{});
    return .{ .str = try it.alloc().dupe(u8, buf[0..@intCast(len)]) };
}

/// demo::folder: the folder of the files of the app on the device. The
/// script names it `/`, as the root of its file commands.
fn cmdFolder(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return it.wrongArgs("demo::folder");
    return .{ .str = it.fs.path };
}
