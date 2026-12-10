//! Sizegrip: a grip in a corner that a drag uses to resize the window
//! (`ttk::sizegrip`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Sizegrip = @import("../Handle.zig").Handle("ttk::sizegrip", spec.Options("ttk::sizegrip", struct {
    a11y: t.A11y = .{},
}));
