//! Radiobutton: one choice of a group. The buttons of a group share one
//! `variable`; a click sets it to the `value` of the button, and the
//! button whose value is in the variable shows as chosen.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;

pub const Radiobutton = @import("../Handle.zig").Handle("radiobutton", spec.Options("radiobutton", struct {
    text: ?[]const u8 = null,
    /// The value that a click puts in `variable`.
    value: ?[]const u8 = null,
    /// The choice of the group: `ui.variable([]const u8, "")`.
    variable: ?Var([]const u8) = null,
    /// Runs on a click, after the variable changed.
    command: ?t.Callback(t.Press) = null,
    state: ?t.State = null,
    a11y: t.A11y = .{},
}));
