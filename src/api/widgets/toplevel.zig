//! Toplevel: a window of its own.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Toplevel = @import("../Handle.zig").Handle("toplevel", spec.Options("toplevel", struct {
    a11y: t.A11y = .{},
}));
