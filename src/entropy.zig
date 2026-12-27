//! The random bytes of the system for `ztcl::crypto random` and the other
//! commands of the capability `random`. The interpreter has no source of its
//! own: the host gives it one, and a script reads it only with the grant.
//! Each program of ztk with a host sets it, next to the clock.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");

pub const host: ztcl.interp.RandomHost = .{ .fill = fill };

fn fill(_: ?*anyopaque, buf: []u8) bool {
    ztcl.isoproto.entropy(buf);
    return true;
}
