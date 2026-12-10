//! The parts of VoiceOver that iOS (`ios/access.zig`) and macOS
//! (`macos/access.zig`) share: which node of `a11y.zig` is an element,
//! and the key of the cache of the elements of a view.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const plat = @import("../platform.zig");

/// The key of the element of node `id` in the view at `view`: the address
/// of the view mixed into the id, so two views keep apart.
pub fn keyOf(view: *anyopaque, id: u64) u64 {
    return id ^ (@as(u64, @intFromPtr(view)) *% 0x9e3779b97f4a7c15);
}

/// True for a node that is an element: no window, and no group with no
/// name.
pub fn isElement(n: plat.AccessNode) bool {
    if (n.parent == null) return false;
    const eql = std.mem.eql;
    if (eql(u8, n.role, "group") or eql(u8, n.role, "window")) return n.name.len > 0;
    return true;
}
