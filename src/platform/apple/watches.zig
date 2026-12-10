//! The lists of the watches of the device host (`network.zig`,
//! `ios/battery.zig`): the sink of the interpreter and the handle of
//! each watch.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const ztcl = @import("ztcl");

pub const Watch = struct { sink: *ztcl.device.Sink, handle: u32 };

/// The most watches of one kind.
pub const max = 32;

/// Removes the watch `handle` from a list. False when it has none.
pub fn remove(list: []Watch, count: *usize, handle: u32) bool {
    for (list[0..count.*], 0..) |x, i| {
        if (x.handle != handle) continue;
        count.* -= 1;
        list[i] = list[count.*];
        return true;
    }
    return false;
}
