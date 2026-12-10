//! The small helpers of the native views of UIKit: a message with no
//! result, a comparison of words, and an error message for a request.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

/// Sends `selector` to `target` with up to two arguments and no result.
pub fn send(target: Id, selector: [*:0]const u8, args: anytype) void {
    const Fn = switch (args.len) {
        0 => fn (Id, Sel) callconv(.c) void,
        1 => fn (Id, Sel, @TypeOf(args[0])) callconv(.c) void,
        2 => fn (Id, Sel, @TypeOf(args[0]), @TypeOf(args[1])) callconv(.c) void,
        else => @compileError("send takes up to two arguments"),
    };
    objc.call(Fn, target, selector, args);
}

pub fn eql(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// Writes an error message of a request to `out` and gives false.
pub fn fail(gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(u8), comptime fmt: []const u8, args: anytype) bool {
    out.clearRetainingCapacity();
    out.print(gpa, fmt, args) catch {};
    return false;
}
