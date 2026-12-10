//! TtkScale: the scale of the ttk theme (`ttk::scale`): a slider for a
//! number.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkScale = @import("../Handle.zig").Handle("ttk::scale", spec.Options("ttk::scale", struct {
    a11y: t.A11y = .{},
}));
