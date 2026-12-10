//! Separator: a line between groups of widgets (`ttk::separator`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Separator = @import("../Handle.zig").Handle("ttk::separator", spec.Options("ttk::separator", struct {
    a11y: t.A11y = .{},
}));
