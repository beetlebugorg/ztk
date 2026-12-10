//! TtkLabel: the label of the ttk theme (`ttk::label`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkLabel = @import("../Handle.zig").Handle("ttk::label", spec.Options("ttk::label", struct {
    a11y: t.A11y = .{},
}));
