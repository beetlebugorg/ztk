//! TtkFrame: the frame of the ttk theme (`ttk::frame`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkFrame = @import("../Handle.zig").Handle("ttk::frame", spec.Options("ttk::frame", struct {
    a11y: t.A11y = .{},
}));
