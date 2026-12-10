//! Label: a line of text or an image that the user does not edit.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Label = @import("../Handle.zig").Handle("label", spec.Options("label", struct {
    text: ?[]const u8 = null,
    anchor: ?t.Anchor = null,
    wraplength: ?i32 = null,
    foreground: ?[]const u8 = null,
    background: ?[]const u8 = null,
    a11y: t.A11y = .{},
}));
