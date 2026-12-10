//! Entry: one line of text that the user edits. Its `textvariable` holds
//! the text.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;

pub const Entry = @import("../Handle.zig").Handle("entry", spec.Options("entry", struct {
    /// The width in characters.
    width: ?i32 = null,
    /// A character that the entry shows in place of each character of
    /// the text, such as "•" for a password.
    show: ?[]const u8 = null,
    state: ?t.EntryState = null,
    justify: ?t.Justify = null,
    /// The text of the entry: `ui.variable([]const u8, "")`.
    textvariable: ?Var([]const u8) = null,
    a11y: t.A11y = .{},
}));
