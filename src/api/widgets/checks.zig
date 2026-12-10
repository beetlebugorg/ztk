//! The native calls of the checkbuttons (`checkbutton` and
//! `ttk::checkbutton`): the value on, off, or mixed. The mixed value is
//! the third state of a check box, such as "All folders" above folders of
//! which some are on. The calls go to `src/widgets/check.zig`, with no Tcl
//! words.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const Widget = @import("../Widget.zig");
const ui_widget = @import("../../widget.zig");
const t = @import("../types.zig");

pub const native = @import("../../widgets/check.zig");

/// The native calls of a kind of checkbutton `Self`, a struct with the
/// field `widget`.
pub fn Calls(comptime Self: type) type {
    return struct {
        /// The file of `Native`, for the doc comments of the bindings.
        pub const native_src = "widgets/check.zig";
        /// The native calls of the C ABI and the names of their arguments
        /// after the checkbutton, and the C name of a getter.
        pub const c_calls = .{
            .{ "value", "", "get_value" },
            .{ "setValue", "value" },
        };

        /// The value that the checkbutton shows.
        pub fn value(c: Self) Error!native.Tristate {
            return native.value(try node(c.widget)) catch |e| mapError(e);
        }

        /// Sets the value: the variable gets the on, the off, or the
        /// tristate value. The command does not run.
        pub fn setValue(c: Self, v: native.Tristate) Error!void {
            native.setValue(try node(c.widget), v) catch |e| return mapError(e);
        }
    };
}

/// The errors of the calls of a checkbutton.
pub const Error = t.Error;

fn node(w: Widget) Error!*ui_widget.Widget {
    return w.ui.app.find(w.path) orelse error.Destroyed;
}

fn mapError(e: native.Error) Error {
    return switch (e) {
        error.BadArgument => error.Refused,
        inline else => |x| x,
    };
}
