//! The budget of work of one file of a stranger. A small file can ask
//! for hours of work: a thousand shapes over a large image, or a text
//! that each element copies. A reader counts its work in steps of about
//! a nanosecond in a release build, and a file that asks for more than its
//! budget is an error, as a damaged file is. So a reader never gives a
//! picture with a part left out.
//!
//! The budget counts work and not time: the same file has the same
//! answer on each machine.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Budget = struct {
    left: u64,

    /// Takes `n` steps, or gives an error when fewer are left. After
    /// the error nothing is left.
    pub fn spend(b: *Budget, n: u64) error{BadImage}!void {
        if (n > b.left) {
            b.left = 0;
            return error.BadImage;
        }
        b.left -= n;
    }
};

test "budget: the last step is allowed, and one more is an error" {
    var b: Budget = .{ .left = 10 };
    try b.spend(4);
    try b.spend(6);
    try b.spend(0);
    try std.testing.expectError(error.BadImage, b.spend(1));
    b = .{ .left = 10 };
    try std.testing.expectError(error.BadImage, b.spend(std.math.maxInt(u64)));
    try std.testing.expectError(error.BadImage, b.spend(1));
}
