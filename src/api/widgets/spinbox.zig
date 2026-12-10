//! Spinbox: an entry of a number with an up arrow and a down arrow. Its
//! `textvariable` holds the text of the number.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;

pub const Spinbox = @import("../Handle.zig").Handle("spinbox", spec.Options("spinbox", struct {
    from: ?f64 = null,
    to: ?f64 = null,
    /// The step of an arrow.
    increment: ?f64 = null,
    /// True: an arrow past `to` goes to `from`, and back.
    wrap: ?bool = null,
    /// The width in characters.
    width: ?i32 = null,
    state: ?t.EntryState = null,
    justify: ?t.Justify = null,
    /// The text: `ui.variable([]const u8, "")`.
    textvariable: ?Var([]const u8) = null,
    /// Runs at each click of an arrow.
    command: ?t.Callback(t.Press) = null,
    a11y: t.A11y = .{},
}));
