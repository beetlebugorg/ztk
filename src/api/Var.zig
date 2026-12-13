//! `Var(T)`: a typed handle of a Tcl variable, the value of a widget such
//! as the text of an entry or the state of a checkbutton.
//!
//!     const name = try ui.variable([]const u8, "");
//!     const e = try Entry.create(&ui, ui.root(), .{ .textvariable = name });
//!     const text = try name.get();
//!
//! `ui.variable` makes the variable `::ztk::api::vN` with its first value.
//! A widget that has the variable shows it, and a change in the widget
//! changes it: two widgets with one variable show the same value. A Tcl
//! script can read, set, or trace the variable by its `name`.
//!
//! T is `[]const u8`, `bool`, an integer, or a float. A bool is "1" or
//! "0" in Tcl, the values of a checkbutton.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const types = @import("types.zig");
const Ui = @import("Ui.zig");
const Error = types.Error;

pub fn Var(comptime T: type) type {
    return struct {
        ui: *Ui,
        /// The full name of the Tcl variable.
        name: []const u8,

        const Self = @This();
        /// The type of the value.
        pub const Value = T;
        /// Marks the type for `Widget.word`: an option gets the name.
        pub const is_var = true;

        /// The value. A string is valid until the next call on the `Ui`.
        pub fn get(v: Self) Error!T {
            const r = try v.ui.call(&.{ .{ .str = "set" }, .{ .str = v.name } });
            return parse(v.ui.it.str(r) catch return error.Refused);
        }

        /// Sets the value: each widget with the variable shows it.
        pub fn set(v: Self, x: T) Error!void {
            // The value keeps the bytes of a string word, so the text of a
            // number goes in the arena, not on the stack.
            const s = try text(v.ui.arena.allocator(), x);
            _ = try v.ui.call(&.{ .{ .str = "set" }, .{ .str = v.name }, .{ .str = s } });
        }

        /// Calls `cb` after each write of the variable, by a widget or by
        /// `set` (`trace add variable NAME write`), and gives the id of the
        /// watch for `unwatch`, valid while the `Ui` lives. The trace runs
        /// a command value (ztk#2247), and the id is its text.
        pub fn watch(v: Self, cb: types.Callback(types.Press)) Error![]const u8 {
            const c = try v.ui.holdValue(v.ui.root(), types.Press, cb);
            const id = try v.ui.arena.allocator().dupe(u8, v.ui.it.str(c) catch return error.Refused);
            _ = try v.ui.call(&.{ .{ .str = "trace" }, .{ .str = "add" }, .{ .str = "variable" }, .{ .str = v.name }, .{ .str = "write" }, c });
            return id;
        }

        /// Ends the watch `id` of `watch`, and frees its callback.
        pub fn unwatch(v: Self, id: []const u8) Error!void {
            _ = try v.ui.call(&.{ .{ .str = "trace" }, .{ .str = "remove" }, .{ .str = "variable" }, .{ .str = v.name }, .{ .str = "write" }, .{ .str = id } });
            v.ui.release(id);
        }

        /// The Tcl text of a value.
        pub fn text(a: std.mem.Allocator, x: T) Error![]const u8 {
            return switch (@typeInfo(T)) {
                .bool => if (x) "1" else "0",
                .int, .float => try std.fmt.allocPrint(a, "{d}", .{x}),
                else => x,
            };
        }

        fn parse(s: []const u8) Error!T {
            return switch (@typeInfo(T)) {
                .bool => s.len > 0 and !std.mem.eql(u8, s, "0"),
                .int => std.fmt.parseInt(T, s, 10) catch error.Refused,
                .float => std.fmt.parseFloat(T, s) catch error.Refused,
                else => s,
            };
        }
    };
}
