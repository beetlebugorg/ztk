//! The adapter of the native API of ztk (`ztkCall`): a comptime function
//! that gives the C ABI function of a call of the model (src/api/calls.zig)
//! from the typed core function of the call (`.f`), with no words of Tcl.
//!
//! The core function is `f(w: *Widget, o: Options) Error!void`, or
//! `f(app: *App, ...)` for a call on the app (`.target = .ui`), which
//! has no handle. The
//! adapter reads the type of `o` with `@typeInfo` and fills each field
//! from the field of the same name of the C struct of the call, by its
//! type: a handle goes to `*Widget` through `Ui.widget`, an enum of the
//! API (a C int) goes to the enum of the core with the same tag name, an
//! int goes to the int of the core when it is in its range, and a C
//! string goes to a slice. The C struct has a flag `set_NAME` for each
//! field that is not a handle or a string. A value out of range gives
//! `error.BadArgument`. The call spends one compute unit, as the command
//! of Tcl does, and an error of the core keeps its message for
//! `ztk_last_error` (docs/dev/api-layers.md of ztcl, ztk#2246).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const abi = @import("../abi.zig");
const Widget = @import("../widget.zig").Widget;
const App = @import("../app.zig").App;

const Ui = abi.Ui;
const Error = abi.Error;

fn Unopt(comptime T: type) type {
    return if (@typeInfo(T) == .optional) @typeInfo(T).optional.child else T;
}

/// The type of the options of the core function `f`.
pub fn OptionsOf(comptime f: anytype) type {
    return @typeInfo(@TypeOf(f)).@"fn".param_types[1].?;
}

/// The options of the core of type `Core` from `o`, a C struct of the
/// options of the model struct `Model` (`types.Pack`), with `ui` for the
/// handles.
pub fn coreOptions(comptime Core: type, comptime Model: type, ui: *Ui, o: anytype) Error!Core {
    var r: Core = .{};
    inline for (@typeInfo(Core).@"struct".field_names) |n| {
        const T = @typeInfo(@FieldType(Core, n)).optional.child;
        const M = @typeInfo(@FieldType(Model, n)).optional.child;
        if (T == *Widget) {
            const h = @field(o, n);
            if (h != 0) @field(r, n) = try ui.widget(h);
        } else if (T == []const u8) {
            if (@field(o, n)) |s| @field(r, n) = std.mem.span(s);
        } else if (@field(o, "set_" ++ n)) {
            const v = @field(o, n);
            @field(r, n) = switch (@typeInfo(T)) {
                .@"enum" => switch (std.enums.fromInt(M, v) orelse return error.BadArgument) {
                    inline else => |t| @field(T, @tagName(t)),
                },
                .int => std.math.cast(T, v) orelse return error.BadArgument,
                .float, .bool => v,
                else => @compileError("adapt: no conversion for " ++ @typeName(T)),
            };
        }
    }
    return r;
}

/// The options of the core of type `Core` from `o`, a value of the model
/// struct (`types.Pack`) of the Zig API, with `find` for the widgets of
/// their paths.
pub fn zigOptions(comptime Core: type, o: anytype, app: anytype) error{ Destroyed, BadArgument }!Core {
    var r: Core = .{};
    inline for (@typeInfo(Core).@"struct".field_names) |n| {
        const T = @typeInfo(@FieldType(Core, n)).optional.child;
        if (@field(o, n)) |v| @field(r, n) = switch (@typeInfo(T)) {
            .pointer => if (T == *Widget) app.find(v.path) orelse return error.Destroyed else v,
            .@"enum" => switch (v) {
                inline else => |t| @field(T, @tagName(t)),
            },
            .int => std.math.cast(T, v) orelse return error.BadArgument,
            else => v,
        };
    }
    return r;
}

/// The ABI function of the call `C` of the model, which has the core
/// function `C.f`. `run(ui, h, o)` takes the handle of the widget and the
/// C struct of the options; `call(ui, a)` takes the C arguments of the
/// call as one tuple: the handle, then the positional arguments, then the
/// C struct of the options when the call has one. Each parameter of `f`
/// after the widget takes the next argument, by its type.
pub fn ztkCall(comptime C: type) type {
    const params = @typeInfo(@TypeOf(C.f)).@"fn".param_types;
    const R = @typeInfo(@typeInfo(@TypeOf(C.f)).@"fn".return_type.?).error_union.payload;
    return struct {
        pub fn run(ui: *Ui, h: u64, o: anytype) Error!R {
            return call(ui, .{ h, o });
        }

        pub fn call(ui: *Ui, a: anytype) Error!R {
            var args: std.meta.ArgsTuple(@TypeOf(C.f)) = undefined;
            // A call on the app has no handle: its arguments start at a[0].
            const on_app = comptime params[0].? == *App;
            const skip = comptime @intFromBool(on_app);
            if (on_app) args[0] = ui.app else args[0] = try ui.widget(a[0]);
            inline for (params[1..], 1..) |P, i| {
                const T = P.?;
                const v = a[i - skip];
                args[i] = switch (@typeInfo(T)) {
                    .@"struct" => try coreOptions(T, C.Options, ui, v),
                    .pointer => if (T == *Widget) try ui.widget(v) else std.mem.span(v),
                    .@"enum" => switch (std.enums.fromInt(Unopt(@FieldType(C.Options, @typeInfo(C.Options).@"struct".field_names[i - 1])), v) orelse return error.BadArgument) {
                        inline else => |t| @field(T, @tagName(t)),
                    },
                    .int => std.math.cast(T, v) orelse return error.BadArgument,
                    else => v,
                };
            }
            const app = ui.app;
            const it = app.it;
            // One compute unit for the call, as the command of Tcl.
            if (it.compute_limit == 0) it.limitOut() catch |e| return abi.refused(e);
            it.compute_limit -= 1;
            app.enter();
            defer app.leave();
            return @call(.auto, C.f, args) catch |e| abi.refused(e);
        }
    };
}
