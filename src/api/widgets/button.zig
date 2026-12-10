//! Button: a click, or Enter or Space with the focus, runs `command`.
//! `widget.invoke()` runs it as a click would.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");

pub const Button = @import("../Handle.zig").Handle("button", spec.Options("button", struct {
    text: ?[]const u8 = null,
    /// Runs on a press of the button.
    command: ?t.Callback(t.Press) = null,
    state: ?t.State = null,
    /// The width in characters, or 0 for the width of the text.
    width: ?i32 = null,
    anchor: ?t.Anchor = null,
    a11y: t.A11y = .{},
}));
