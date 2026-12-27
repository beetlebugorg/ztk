//! The native commands of the package `demo`: the web and Android builds
//! of ztk call `register` before the first script.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztcl = @import("ztcl");

pub fn register(it: *ztcl.Interp) !void {
    try it.register("demo::twice", cmdTwice);
}

/// demo::twice N: gives 2 * N.
fn cmdTwice(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 2) return it.wrongArgs("demo::twice n");
    const n = try it.int(argv[1]);
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d}", .{n * 2}) };
}
