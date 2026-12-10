//! TtkButton: the button of the ttk theme (`ttk::button`). A click runs
//! `command`.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkButton = @import("../Handle.zig").Handle("ttk::button", spec.Options("ttk::button", struct {
    a11y: t.A11y = .{},
}));
