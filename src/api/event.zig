//! The events of the callbacks of the options (types.zig): the words
//! that Tk appends to the script of an option, and the event that they
//! give. The Zig API (Ui.zig) and the C ABI (abi.zig) share them.
//!
//! - `Press`: no words.
//! - `Scroll`: two fractions, first and last.
//! - `Data`: the last word (the status, the bytes, or the new menu).
//! - `Validate`: the script ends with the fields `%d %i %P %s %S %V`, so
//!   the words are those six values. The result is a boolean of Tk.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = @import("types.zig");

/// The words after the name of the command in the value of the option.
pub fn suffix(comptime E: type) []const u8 {
    return if (E == t.Validate) " %d %i %P %s %S %V" else "";
}

/// The event of `words` (the words after the name of the command), with
/// no widget: the caller sets it. Null when the words do not fit.
pub fn parse(comptime E: type, words: []const []const u8) ?E {
    var e: E = undefined;
    switch (E) {
        t.Press => {},
        t.Scroll => {
            if (words.len < 2) return null;
            e.first = std.fmt.parseFloat(f64, words[0]) catch return null;
            e.last = std.fmt.parseFloat(f64, words[1]) catch return null;
        },
        t.Data => e.data = if (words.len > 0) words[words.len - 1] else "",
        t.Validate => {
            if (words.len < 6) return null;
            e.action = std.fmt.parseInt(i32, words[0], 10) catch -1;
            e.index = std.fmt.parseInt(i32, words[1], 10) catch -1;
            e.new = words[2];
            e.old = words[3];
            e.change = words[4];
            e.reason = words[5];
        },
        else => @compileError("event: no words for " ++ @typeName(E)),
    }
    return e;
}

/// The event type of a callback option type such as `?Callback(Scroll)`.
pub fn Of(comptime T: type) type {
    const C = switch (@typeInfo(T)) {
        .optional => |o| o.child,
        else => T,
    };
    return C.Of;
}

/// True when `T` is a `Callback` type.
pub fn isCallback(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "Of") and T == t.Callback(T.Of);
}
