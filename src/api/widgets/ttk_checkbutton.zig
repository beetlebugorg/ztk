//! TtkCheckbutton: the checkbutton of the ttk theme (`ttk::checkbutton`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkCheckbutton = @import("../Handle.zig").Handle("ttk::checkbutton", spec.Options("ttk::checkbutton", struct {
    a11y: t.A11y = .{},
}));
