//! Scale: a slider for a number from `from` to `to`. Its `variable` holds
//! the number.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;

pub const Scale = @import("../Handle.zig").Handle("scale", spec.Options("scale", struct {
    from: ?f64 = null,
    to: ?f64 = null,
    /// The step of the number: 1 gives whole numbers, 0.1 one decimal.
    resolution: ?f64 = null,
    orient: ?t.Orient = null,
    /// The length of the slider in pixels.
    length: ?i32 = null,
    /// True: the number shows next to the slider.
    showvalue: ?bool = null,
    /// A title over the slider.
    label: ?[]const u8 = null,
    /// The number: `ui.variable(f64, 0)`.
    variable: ?Var(f64) = null,
    /// Runs at each change of the number.
    command: ?t.Callback(t.Press) = null,
    state: ?t.State = null,
    a11y: t.A11y = .{},
}));
