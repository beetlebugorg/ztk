//! Message: text on several lines, broken to fit a ratio of width to
//! height.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Message = @import("../Handle.zig").Handle("message", spec.Options("message", struct {
    a11y: t.A11y = .{},
}));
