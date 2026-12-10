//! TtkEntry: the entry of the ttk theme (`ttk::entry`): one line of text
//! to edit.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const TtkEntry = @import("../Handle.zig").Handle("ttk::entry", spec.Options("ttk::entry", struct {
    a11y: t.A11y = .{},
}));
