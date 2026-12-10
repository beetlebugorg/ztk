//! TtkPanedwindow: the panedwindow of the ttk theme (`ttk::panedwindow`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkPanedwindow = @import("../Handle.zig").Handle("ttk::panedwindow", spec.Options("ttk::panedwindow", struct {
    a11y: t.A11y = .{},
}));
