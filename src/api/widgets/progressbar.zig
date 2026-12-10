//! Progressbar: a bar that shows the progress of a task
//! (`ttk::progressbar`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Progressbar = @import("../Handle.zig").Handle("ttk::progressbar", spec.Options("ttk::progressbar", struct {
    a11y: t.A11y = .{},
}));
