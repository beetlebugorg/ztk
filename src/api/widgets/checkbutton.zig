//! Checkbutton: a box that the user turns on or off. Its `variable` is
//! true while it is on. `command` runs at each click.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("../types.zig");
const spec = @import("../spec.zig");
const Var = @import("../Var.zig").Var;
const Widget = @import("../Widget.zig");
const Base = @import("../Handle.zig").Base;
const checks = @import("checks.zig");

pub const Checkbutton = struct {
    widget: Widget,

    pub const Options = spec.Options("checkbutton", struct {
        text: ?[]const u8 = null,
        /// Runs on a click, after the value changed.
        command: ?t.Callback(t.Press) = null,
        state: ?t.State = null,
        /// True while the box is on: `ui.variable(bool, false)`. While
        /// the box is mixed it holds `tristatevalue`, which is no bool:
        /// the native call `get_value` reads the three values.
        variable: ?Var(bool) = null,
        a11y: t.A11y = .{},
    });

    const B = Base(@This(), "checkbutton", Options);
    pub const class = B.class;
    pub const Field = B.Field;
    pub const Value = B.Value;
    pub const create = B.create;
    pub const set = B.set;
    pub const get = B.get;
    pub const pack = B.pack;
    pub const grid = B.grid;
    pub const accessible = B.accessible;
    pub const exists = B.exists;
    pub const destroy = B.destroy;

    /// The native calls, for the C ABI (tools/api-gen/).
    pub const Native = checks.native;
    const C = checks.Calls(@This());
    pub const native_src = C.native_src;
    pub const c_calls = C.c_calls;
    pub const Error = checks.Error;
    /// On, off, or mixed.
    pub const Tristate = checks.native.Tristate;
    pub const value = C.value;
    pub const setValue = C.setValue;
};
