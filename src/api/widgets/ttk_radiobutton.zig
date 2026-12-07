//! TtkRadiobutton: the radiobutton of the ttk theme (`ttk::radiobutton`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkRadiobutton = @import("../Handle.zig").Handle("ttk::radiobutton", spec.Options("ttk::radiobutton", struct {
    a11y: t.A11y = .{},
}));
