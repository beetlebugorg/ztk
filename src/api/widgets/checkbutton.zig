//! Checkbutton: a box that the user turns on or off. Its `variable` is
//! true while it is on. `command` runs at each click.
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;

pub const Checkbutton = @import("../Handle.zig").Handle("checkbutton", spec.Options("checkbutton", struct {
    text: ?[]const u8 = null,
    /// Runs on a click, after the value changed.
    command: ?t.Callback(t.Press) = null,
    state: ?t.State = null,
    /// True while the box is on: `ui.variable(bool, false)`.
    variable: ?Var(bool) = null,
    a11y: t.A11y = .{},
}));
