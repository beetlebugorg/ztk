//! Toggleswitch: a switch with two states, on and off (`ttk::toggleswitch`
//! of Tk 9.1). Its options are the options of its class in Tk
//! (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Toggleswitch = @import("../Handle.zig").Handle("ttk::toggleswitch", spec.Options("ttk::toggleswitch", struct {
    a11y: t.A11y = .{},
}));
