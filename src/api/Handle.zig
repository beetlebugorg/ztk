//! `Handle(class, Options)`: the type of a typed handle of a widget
//! class, such as `Label`. Each widget file of `widgets/` is one line of
//! it and its `Options`.
//!
//! A handle has the calls of `Widget` and typed options: `create` makes
//! the widget, `set` changes the fields that it names, and `get(.field)`
//! gives the value of one field in the type of the field.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const types = @import("types.zig");
const Ui = @import("Ui.zig");
const Widget = @import("Widget.zig");
const Error = types.Error;

pub fn Handle(comptime class_name: []const u8, comptime Opts: type) type {
    return struct {
        widget: Widget,

        const Self = @This();
        /// The Tk class command.
        pub const class = class_name;
        pub const Options = Opts;
        pub const Field = std.meta.FieldEnum(Options);

        /// Makes the widget under `parent`: a `Widget` or a handle.
        pub fn create(ui: *Ui, parent: anytype, opts: Options) Error!Self {
            return .{ .widget = try ui.create(class, Widget.of(parent), opts) };
        }

        /// Changes the fields of `opts` that are not null.
        pub fn set(h: Self, opts: Options) Error!void {
            return h.widget.configure(opts);
        }

        /// The value of one field, such as `get(.text)`. A string is valid
        /// until the next call on the `Ui`.
        pub fn get(h: Self, comptime field: Field) Error!Value(field) {
            const T = Value(field);
            const s = try h.widget.cget(@tagName(field));
            return switch (@typeInfo(T)) {
                .int => std.fmt.parseInt(T, s, 10) catch error.Refused,
                .float => std.fmt.parseFloat(T, s) catch error.Refused,
                .bool => !std.mem.eql(u8, s, "0"),
                .@"enum" => std.meta.stringToEnum(T, s) orelse error.Refused,
                .pointer => s,
                else => @compileError("get: no value for the field " ++ @tagName(field)),
            };
        }

        /// The type of the value of a field.
        pub fn Value(comptime field: Field) type {
            const FT = @FieldType(Options, @tagName(field));
            return switch (@typeInfo(FT)) {
                .optional => |o| o.child,
                else => FT,
            };
        }

        pub fn pack(h: Self, opts: types.Pack) Error!void {
            return h.widget.pack(opts);
        }

        pub fn grid(h: Self, opts: types.Grid) Error!void {
            return h.widget.grid(opts);
        }

        pub fn accessible(h: Self, a: types.A11y) Error!void {
            return h.widget.accessible(a);
        }

        pub fn exists(h: Self) bool {
            return h.widget.exists();
        }

        /// Destroys the widget and its children.
        pub fn destroy(h: Self) Error!void {
            return h.widget.destroy();
        }
    };
}
