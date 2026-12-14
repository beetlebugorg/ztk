//! `Handle(class, Options)`: the type of a typed handle of a widget
//! class, such as `Label`. Each widget file of `widgets/` with no calls of
//! its own is one line of it and its `Options`.
//!
//! A handle has the calls of `Widget` and typed options: `create` makes
//! the widget, `set` changes the fields that it names, and `get(.field)`
//! gives the value of one field in the type of the field.
//!
//! `Base(Self, class, Options)` has those calls for any type `Self` with
//! the field `widget`. A widget with calls of its own, such as `Listbox`,
//! is a struct that takes them from `Base` by name, beside its own:
//!
//!     pub const Listbox = struct {
//!         widget: Widget,
//!         const B = Base(Listbox, "listbox", Options);
//!         pub const create = B.create;
//!         ...
//!         pub fn insert(l: Listbox, ...) Error!void { ... }
//!     };
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const types = @import("types.zig");
const Ui = @import("Ui.zig");
const Widget = @import("Widget.zig");
const spec = @import("spec.zig");
const Error = types.Error;

pub fn Handle(comptime class_name: []const u8, comptime Opts: type) type {
    return struct {
        widget: Widget,

        const B = Base(@This(), class_name, Opts);
        pub const class = B.class;
        pub const Options = B.Options;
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
    };
}

/// The calls of a handle, for a type `Self` with the field `widget`.
pub fn Base(comptime Self: type, comptime class_name: []const u8, comptime Opts: type) type {
    return struct {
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
            const s = try h.widget.cget(spec.tkName(@tagName(field)));
            return switch (@typeInfo(T)) {
                .int => std.fmt.parseInt(T, s, 10) catch badValue(h.widget.ui, "integer", s),
                .float => std.fmt.parseFloat(T, s) catch badValue(h.widget.ui, "floating-point number", s),
                .bool => !std.mem.eql(u8, s, "0"),
                .@"enum" => std.meta.stringToEnum(T, s) orelse badValue(h.widget.ui, "a value of " ++ @typeName(T), s),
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

/// A value of `cget` that the type of a field can not hold, such as "" of
/// `-endline` for an integer: `Ui.lastError` says so, in place of the
/// result of an older call (ztk#1868).
fn badValue(ui: *Ui, comptime what: []const u8, s: []const u8) Error {
    ui.it.fail("expected " ++ what ++ " but got \"{s}\"", .{s}) catch {};
    return error.Refused;
}
