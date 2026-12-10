//! Frame: a box for other widgets.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Frame = @import("../Handle.zig").Handle("frame", spec.Options("frame", struct {
    width: ?i32 = null,
    height: ?i32 = null,
    relief: ?t.Relief = null,
    borderwidth: ?i32 = null,
    background: ?[]const u8 = null,
    a11y: t.A11y = .{},
}));
