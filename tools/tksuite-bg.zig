//! The second app of a run of the Tk suite on Windows (tools/tksuite.tcl).
//! The tests start `[interpreter]` as one program, and Windows runs no
//! script with a #! line, and ztcl runs no .cmd file with arguments. This
//! program reads the program and its flags from the file that
//! ZTK_TEST_BG_ARGS names, one on each line, runs them with its own
//! arguments after them, and exits with the code of that program.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const io = init.io;
    const own = try init.minimal.args.toSlice(a);
    const path = init.environ_map.get("ZTK_TEST_BG_ARGS") orelse return 2;
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, a, .limited(1 << 16));
    var argv: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |l| try argv.append(a, l);
    if (argv.items.len == 0) return 2;
    try argv.appendSlice(a, own[1..]);
    var child = try std.process.spawn(io, .{ .argv = argv.items });
    const term = try child.wait(io);
    return switch (term) {
        .exited => |code| code,
        else => 1,
    };
}
