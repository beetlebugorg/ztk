//! `ztk::priv::observe::snapshot TARGET`: one snapshot line of the observe
//! service of a program, for `ztk top`. Only `ztk top` registers it
//! (main.zig).
//!
//! TARGET is a process id, which gives the default address of that
//! process, or the path of a socket (the address of `--observe=PATH`).
//! The client of ztcl (`observe.snapshotOf`) checks the folder of a
//! default address (the user's, mode 0700, no symlink) and the user of
//! the peer of the socket before it sends the token from the file next
//! to the address. The token never goes on a command line. The line that
//! comes back is data: `observedata.parse` checks it before the panel
//! shows it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

/// The environment of the process, for the default address. main sets it.
pub var env: *const fn ([]const u8) ?[]const u8 = noEnv;

fn noEnv(_: []const u8) ?[]const u8 {
    return null;
}

pub fn cmdSnapshot(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("ztk::priv::observe::snapshot pid|address");
    if (comptime !ztcl.observe.supported) return it.fail("no observe client in this build", .{});
    const a = it.alloc();
    const target = try it.str(argv[1]);
    if (target.len == 0) return it.fail("no program: give a pid or an address", .{});
    const addr = if (std.fmt.parseInt(u32, target, 10)) |pid|
        try ztcl.observe.defaultAddress(a, pid, env)
    else |_|
        target;
    const line = ztcl.observe.snapshotOf(a, addr, env) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.NoService => it.fail("no observe service at {s}: start the program with --observe", .{addr}),
        error.BadToken => it.fail("the service at {s} refused the token", .{addr}),
        error.Unsafe => it.fail("the address {s} is not safe: the folder or the socket belongs to another user, or is open to others", .{addr}),
        error.Protocol => it.fail("the service at {s} gave no snapshot", .{addr}),
    };
    return .{ .str = line };
}
