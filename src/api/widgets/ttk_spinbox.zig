//! TtkSpinbox: the spinbox of the ttk theme (`ttk::spinbox`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkSpinbox = @import("../Handle.zig").Handle("ttk::spinbox", spec.Options("ttk::spinbox", struct {
    a11y: t.A11y = .{},
}));
