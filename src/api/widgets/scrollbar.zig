//! Scrollbar: a bar that scrolls another widget, such as a listbox or a
//! text.
//! Its options are the options of its class in Tk (src/api/spec.zig).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Scrollbar = @import("../Handle.zig").Handle("scrollbar", spec.Options("scrollbar", struct {
    a11y: t.A11y = .{},
}));
