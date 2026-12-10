//! Terminal: a terminal that runs a shell or a program (`ztk::terminal`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Terminal = @import("../Handle.zig").Handle("ztk::terminal", spec.Options("ztk::terminal", struct {
    a11y: t.A11y = .{},
}));
