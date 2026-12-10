//! Combobox: an entry with a list of values to pick from
//! (`ttk::combobox`).
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Combobox = @import("../Handle.zig").Handle("ttk::combobox", spec.Options("ttk::combobox", struct {
    a11y: t.A11y = .{},
}));
