//! TtkScrollbar: the scrollbar of the ttk theme (`ttk::scrollbar`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkScrollbar = @import("../Handle.zig").Handle("ttk::scrollbar", spec.Options("ttk::scrollbar", struct {
    a11y: t.A11y = .{},
}));
