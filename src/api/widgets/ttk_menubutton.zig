//! TtkMenubutton: the menubutton of the ttk theme (`ttk::menubutton`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkMenubutton = @import("../Handle.zig").Handle("ttk::menubutton", spec.Options("ttk::menubutton", struct {
    a11y: t.A11y = .{},
}));
