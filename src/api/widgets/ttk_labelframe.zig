//! TtkLabelframe: the labelframe of the ttk theme (`ttk::labelframe`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkLabelframe = @import("../Handle.zig").Handle("ttk::labelframe", spec.Options("ttk::labelframe", struct {
    a11y: t.A11y = .{},
}));
