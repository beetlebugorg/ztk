//! Panedwindow: panes side by side or one above the other, with sashes
//! that a drag moves.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Panedwindow = @import("../Handle.zig").Handle("panedwindow", spec.Options("panedwindow", struct {
    a11y: t.A11y = .{},
}));
