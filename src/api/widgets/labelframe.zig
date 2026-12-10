//! Labelframe: a frame with a border and a label, for a group of widgets.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Labelframe = @import("../Handle.zig").Handle("labelframe", spec.Options("labelframe", struct {
    a11y: t.A11y = .{},
}));
