//! The exports of the native C ABI of ztk (bindings/c/ztk.h), made at
//! comptime from the model of the API (src/api/): the kinds of
//! `api.kinds`, the calls of `api.call_groups`, and `ztk_batch`. libztk
//! imports this file, and `@export` gives each C function its name.
//!
//! Each function has a Zig body that takes its C arguments as one tuple,
//! and `Thunk` gives it a C function with the C parameter types of the
//! call: one template for each count of parameters, since a function
//! type of `@Fn` has no body. The C structs of the options are extern
//! structs of `@Struct`, with the fields in the order of the headers that
//! tools/api-gen writes: a flag `set_NAME` before each value that is not a
//! handle, a string, or a callback. A call with a typed core function
//! (`.f`) runs it through `ztkCall` (src/api/adapt.zig); another call
//! makes the words of Tcl from its `head` and runs them (ztk#2248).
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const abi = @import("abi.zig");
const api = @import("api.zig");
const Widget = @import("widget.zig").Widget;

const Ui = abi.Ui;
const Value = abi.Value;
const Error = abi.Error;

// The shared functions and the helpers.

fn widgetOf(ui: *Ui, p: [*:0]const u8, out: *u64) callconv(.c) c_int {
    out.* = ui.handle(std.mem.span(p)) catch |e| return ui.fail(e);
    return 0;
}

fn widgetPath(ui: *Ui, h: u64, out: *[*:0]const u8) callconv(.c) c_int {
    // 0 is the main window, as the parent of a create.
    if (h == 0) {
        out.* = ".";
        return 0;
    }
    const w = ui.widget(h) catch |e| return ui.fail(e);
    out.* = ui.paths.get(h).?.path.ptr[0..w.path.len :0];
    return 0;
}

fn lastError(ui: *Ui) callconv(.c) [*:0]const u8 {
    return @ptrCast(&ui.err);
}

fn setRelease(ui: *Ui, release: Ui.Release) callconv(.c) void {
    ui.release = release;
}

fn allowWebview(ui: *Ui) callconv(.c) c_int {
    ui.app.webview_allowed = true;
    return 0;
}

fn varNew(ui: *Ui, initial: ?[*:0]const u8, out: *u64) callconv(.c) c_int {
    out.* = ui.varNew(if (initial) |s| std.mem.span(s) else "") catch |e| return ui.fail(e);
    return 0;
}

fn varSet(ui: *Ui, v: u64, text: [*:0]const u8) callconv(.c) c_int {
    ui.varSet(v, std.mem.span(text)) catch |e| return ui.fail(e);
    return 0;
}

fn varGet(ui: *Ui, v: u64, out: *[*]const u8, out_len: *usize) callconv(.c) c_int {
    const r = ui.varGet(v) catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

fn varWatch(ui: *Ui, v: u64, f: Ui.Callback, data: ?*anyopaque, out: *[*]const u8, out_len: *usize) callconv(.c) c_int {
    const r = ui.varWatch(v, f, data) catch |e| return ui.fail(e);
    out.* = r.ptr;
    out_len.* = r.len;
    return 0;
}

fn varUnwatch(ui: *Ui, v: u64, id: [*:0]const u8) callconv(.c) c_int {
    ui.varUnwatch(v, std.mem.span(id)) catch |e| return ui.fail(e);
    return 0;
}

fn widgetDestroy(ui: *Ui, w: u64) callconv(.c) c_int {
    ui.destroy(w) catch |e| return ui.fail(e);
    return 0;
}

fn toEnum(comptime T: type, v: c_int) error{BadArgument}!T {
    return std.enums.fromInt(T, v) orelse error.BadArgument;
}

fn tag(comptime T: type, v: c_int) error{BadArgument}![]const u8 {
    return @tagName(try toEnum(T, v));
}

fn varWord(ui: *Ui, v: u64) Error!Value {
    return .{ .str = try ui.app.it.alloc().dupe(u8, try ui.varName(v)) };
}

fn parseInt(text: []const u8) error{Refused}!i64 {
    return std.fmt.parseInt(i64, text, 10) catch error.Refused;
}

fn parseFloat(text: []const u8) error{Refused}!f64 {
    return std.fmt.parseFloat(f64, text) catch error.Refused;
}

/// The words of a call: the head, the path, the index, the arguments,
/// and the option pairs.
const Words = struct {
    buf: [64]Value = undefined,
    n: usize = 0,

    fn add(ws: *Words, v: Value) Error!void {
        if (ws.n == ws.buf.len) return error.OutOfMemory;
        ws.buf[ws.n] = v;
        ws.n += 1;
    }

    fn pair(ws: *Words, name: []const u8, v: Value) Error!void {
        try ws.add(.{ .str = name });
        try ws.add(v);
    }

    fn items(ws: *const Words) []const Value {
        return ws.buf[0..ws.n];
    }
};

/// A string of the caller as a word, in the heap of the interpreter: a
/// command can keep a word, as `set` keeps a value in a variable, and the
/// memory of the caller goes away when the call returns.
fn own(ui: *Ui, s: [*:0]const u8) Error!Value {
    return .{ .str = try ui.app.it.alloc().dupe(u8, std.mem.span(s)) };
}

/// The path of the widget of the handle `h`.
fn path(ui: *Ui, h: u64) Error!Value {
    return .{ .str = (try ui.widget(h)).path };
}

/// The pad of two values of Tk: "a b".
fn pad(ui: *Ui, a: i64, b: i64) Error!Value {
    return .{ .str = try std.fmt.allocPrint(ui.app.it.alloc(), "{d} {d}", .{ a, b }) };
}

// The types of the fields, as tools/api-gen/common.zig sorts them.

fn Child(comptime FT: type) type {
    return switch (@typeInfo(FT)) {
        .optional => |o| o.child,
        else => FT,
    };
}

fn isCallback(comptime T: type) bool {
    return @typeInfo(T) == .@"struct" and @hasDecl(T, "Of");
}

fn tkName(comptime field: []const u8) []const u8 {
    return comptime std.mem.trimEnd(u8, field, "_");
}

fn snakeOf(comptime name: []const u8) []const u8 {
    comptime {
        var out: []const u8 = "";
        for (name, 0..) |c, i| {
            if (std.ascii.isUpper(c)) {
                if (i > 0) out = out ++ "_";
                out = out ++ .{std.ascii.toLower(c)};
            } else out = out ++ .{c};
        }
        return out;
    }
}

fn shortName(comptime T: type) []const u8 {
    const full = @typeName(T);
    const dot = comptime std.mem.lastIndexOfScalar(u8, full, '.') orelse return full;
    return full[dot + 1 ..];
}

fn kindName(comptime k: type) []const u8 {
    @setEvalBranchQuota(100_000);
    const class = k.class;
    const b = comptime if (std.mem.lastIndexOfScalar(u8, class, ':')) |i| class[i + 1 ..] else class;
    const classic = [_][]const u8{ "button", "checkbutton", "radiobutton", "label", "frame", "labelframe", "entry", "spinbox", "scale", "scrollbar", "menubutton", "panedwindow" };
    if (comptime std.mem.startsWith(u8, class, "ttk::")) {
        inline for (classic) |c| if (comptime std.mem.eql(u8, c, b)) return "ttk_" ++ b;
    }
    return b;
}

/// A struct of the fields `names` and `types`, laid out as C lays it out.
fn Extern(comptime names: []const []const u8, comptime types: []const type) type {
    var attrs: [names.len]std.lang.Type.Struct.FieldAttributes = undefined;
    for (&attrs, types) |*a, T| a.* = .{ .default_value_ptr = @ptrCast(&std.mem.zeroes(T)) };
    return @Struct(.@"extern", null, names, types[0..names.len], &attrs);
}

/// Adds a field and its flag `set_NAME`.
fn withFlag(comptime names: *[]const []const u8, comptime types: *[]const type, comptime n: []const u8, comptime T: type) void {
    names.* = names.* ++ .{"set_" ++ n};
    types.* = types.* ++ .{bool};
    names.* = names.* ++ .{n};
    types.* = types.* ++ .{T};
}

// A C function from a Zig body: `Thunk(Ps, R, body)` gives a function of
// the C parameter types `Ps` that calls `body` with its arguments as one
// tuple.

fn Thunk(comptime Ps: []const type, comptime R: type, comptime body: anytype) type {
    const T = @Tuple(Ps);
    return switch (Ps.len) {
        1 => struct {
            fn f(a: Ps[0]) callconv(.c) R {
                return body(T{a});
            }
        },
        2 => struct {
            fn f(a: Ps[0], b: Ps[1]) callconv(.c) R {
                return body(T{ a, b });
            }
        },
        3 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2]) callconv(.c) R {
                return body(T{ a, b, c });
            }
        },
        4 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3]) callconv(.c) R {
                return body(T{ a, b, c, d });
            }
        },
        5 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4]) callconv(.c) R {
                return body(T{ a, b, c, d, e });
            }
        },
        6 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4], g: Ps[5]) callconv(.c) R {
                return body(T{ a, b, c, d, e, g });
            }
        },
        7 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4], g: Ps[5], h: Ps[6]) callconv(.c) R {
                return body(T{ a, b, c, d, e, g, h });
            }
        },
        8 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4], g: Ps[5], h: Ps[6], i: Ps[7]) callconv(.c) R {
                return body(T{ a, b, c, d, e, g, h, i });
            }
        },
        9 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4], g: Ps[5], h: Ps[6], i: Ps[7], j: Ps[8]) callconv(.c) R {
                return body(T{ a, b, c, d, e, g, h, i, j });
            }
        },
        10 => struct {
            fn f(a: Ps[0], b: Ps[1], c: Ps[2], d: Ps[3], e: Ps[4], g: Ps[5], h: Ps[6], i: Ps[7], j: Ps[8], k: Ps[9]) callconv(.c) R {
                return body(T{ a, b, c, d, e, g, h, i, j, k });
            }
        },
        else => @compileError("abi_export: a call with " ++ std.fmt.comptimePrint("{d}", .{Ps.len}) ++ " parameters"),
    };
}

fn exportAs(comptime f: anytype, comptime name: []const u8) void {
    @export(f, .{ .name = name });
}

// The kinds: create, set, a get of each option, and the native calls.

const KField = enum { string, int, float, boolean, enumeration, callback, variable, a11y };

fn kfieldOf(comptime FT: type) KField {
    if (FT == api.A11y) return .a11y;
    const T = Child(FT);
    return switch (@typeInfo(T)) {
        .int => .int,
        .float => .float,
        .bool => .boolean,
        .@"enum" => .enumeration,
        .pointer => .string,
        else => if (isCallback(T)) .callback else if (@typeInfo(T) == .@"struct" and @hasDecl(T, "is_var")) .variable else @compileError("abi_export: no C type for " ++ @typeName(T)),
    };
}

/// `ztk_KIND_options`.
fn KindOptions(comptime k: type) type {
    comptime {
        var names: []const []const u8 = &.{};
        var types: []const type = &.{};
        for (@typeInfo(k.Options).@"struct".field_names) |n| {
            const FT = @FieldType(k.Options, n);
            switch (kfieldOf(FT)) {
                .string => {
                    names = names ++ .{n};
                    types = types ++ .{?[*:0]const u8};
                },
                .int => withFlag(&names, &types, n, i64),
                .float => withFlag(&names, &types, n, f64),
                .boolean => withFlag(&names, &types, n, bool),
                .enumeration => withFlag(&names, &types, n, c_int),
                .callback => {
                    names = names ++ .{ n, n ++ "_data" };
                    types = types ++ .{ Ui.CallbackOf(Child(FT).Of), ?*anyopaque };
                },
                .variable => {
                    names = names ++ .{n};
                    types = types ++ .{u64};
                },
                .a11y => {
                    names = names ++ .{ "a11y_name", "a11y_description" };
                    types = types ++ .{ ?[*:0]const u8, ?[*:0]const u8 };
                },
            }
        }
        return Extern(names, types);
    }
}

fn Kind(comptime k: type) type {
    return struct {
        const O = KindOptions(k);
        const has_a11y = @hasField(k.Options, "a11y");

        fn pairs(ui: *Ui, o: *const O, h: u64, buf: []Value) Error![]const Value {
            var n: usize = 0;
            inline for (@typeInfo(k.Options).@"struct".field_names) |f| {
                const FT = @FieldType(k.Options, f);
                const v: ?Value = switch (comptime kfieldOf(FT)) {
                    .string => if (@field(o, f)) |s| Value{ .str = std.mem.span(s) } else null,
                    .int => if (@field(o, "set_" ++ f)) Value{ .int = @field(o, f) } else null,
                    .float => if (@field(o, "set_" ++ f)) Value{ .double = @field(o, f) } else null,
                    .boolean => if (@field(o, "set_" ++ f)) Value{ .int = @intFromBool(@field(o, f)) } else null,
                    .enumeration => if (@field(o, "set_" ++ f)) Value{ .str = try tag(Child(FT), @field(o, f)) } else null,
                    .callback => if (@field(o, f) != null) try ui.callbackValueOf(Child(FT).Of, @field(o, f), @field(o, f ++ "_data"), h) else null,
                    .variable => if (@field(o, f) != 0) try varWord(ui, @field(o, f)) else null,
                    .a11y => null,
                };
                if (v) |x| {
                    if (n + 2 > buf.len) return error.OutOfMemory;
                    buf[n] = .{ .str = "-" ++ comptime tkName(f) };
                    buf[n + 1] = x;
                    n += 2;
                }
            }
            return buf[0..n];
        }

        fn create(ui: *Ui, parent: u64, o: ?*const O, out: *u64) callconv(.c) c_int {
            const opts: O = if (o) |x| x.* else .{};
            var buf: [256]Value = undefined;
            const from = ui.holds.items.len;
            const ps = pairs(ui, &opts, 0, &buf) catch |e| return ui.fail(e);
            const h = ui.create(k.class, parent, ps) catch |e| return ui.fail(e);
            ui.fixHolds(from, h);
            if (has_a11y) ui.a11y(h, opts.a11y_name, opts.a11y_description) catch |e| return ui.fail(e);
            out.* = h;
            return 0;
        }

        fn set(ui: *Ui, w: u64, o: *const O) callconv(.c) c_int {
            var buf: [256]Value = undefined;
            const ps = pairs(ui, o, w, &buf) catch |e| return ui.fail(e);
            ui.configure(w, ps) catch |e| return ui.fail(e);
            if (has_a11y) ui.a11y(w, o.a11y_name, o.a11y_description) catch |e| return ui.fail(e);
            return 0;
        }

        fn Get(comptime f: []const u8) type {
            const FT = @FieldType(k.Options, f);
            const opt = "-" ++ comptime tkName(f);
            return struct {
                fn string(ui: *Ui, w: u64, out: *[*]const u8, out_len: *usize) callconv(.c) c_int {
                    const r = ui.cget(w, opt) catch |e| return ui.fail(e);
                    out.* = r.ptr;
                    out_len.* = r.len;
                    return 0;
                }
                fn int(ui: *Ui, w: u64, out: *i64) callconv(.c) c_int {
                    const r = ui.cget(w, opt) catch |e| return ui.fail(e);
                    out.* = parseInt(r) catch return ui.badValue("integer", r);
                    return 0;
                }
                fn float(ui: *Ui, w: u64, out: *f64) callconv(.c) c_int {
                    const r = ui.cget(w, opt) catch |e| return ui.fail(e);
                    out.* = std.fmt.parseFloat(f64, r) catch return ui.badValue("floating-point number", r);
                    return 0;
                }
                fn boolean(ui: *Ui, w: u64, out: *bool) callconv(.c) c_int {
                    const r = ui.cget(w, opt) catch |e| return ui.fail(e);
                    out.* = abi.parseBool(r) orelse return ui.badValue("boolean", r);
                    return 0;
                }
                fn enumeration(ui: *Ui, w: u64, out: *c_int) callconv(.c) c_int {
                    const r = ui.cget(w, opt) catch |e| return ui.fail(e);
                    out.* = @backingInt(std.meta.stringToEnum(Child(FT), r) orelse return ui.badValue("a value of " ++ opt, r));
                    return 0;
                }
            };
        }

        fn exportAll() void {
            const kn = comptime kindName(k);
            exportAs(&create, "ztk_" ++ kn ++ "_create");
            exportAs(&set, "ztk_" ++ kn ++ "_set");
            inline for (@typeInfo(k.Options).@"struct".field_names) |f| {
                const G = Get(f);
                const name = "ztk_" ++ kn ++ "_get_" ++ comptime tkName(f);
                switch (comptime kfieldOf(@FieldType(k.Options, f))) {
                    .string => exportAs(&G.string, name),
                    .int => exportAs(&G.int, name),
                    .float => exportAs(&G.float, name),
                    .boolean => exportAs(&G.boolean, name),
                    .enumeration => exportAs(&G.enumeration, name),
                    else => {},
                }
            }
            if (@hasDecl(k, "c_calls")) Native(k).exportAll();
        }
    };
}

// The native calls of a kind (`c_calls`): a function of `k.Native` with
// typed arguments.

const NArg = enum { widget, size, enumeration, options };

fn isWidgetPtr(comptime T: type) bool {
    return @typeInfo(T) == .pointer and std.mem.endsWith(u8, @typeName(T), "widget.Widget");
}

fn nargOf(comptime T: type) NArg {
    if (isWidgetPtr(T)) return .widget;
    if (T == usize) return .size;
    if (@typeInfo(T) == .@"struct") return .options;
    if (@typeInfo(T) == .@"enum") return .enumeration;
    @compileError("abi_export: no C type for the argument " ++ @typeName(T));
}

const NOpt = enum { string, enumeration, int, skip };

fn noptOf(comptime FT: type) NOpt {
    return switch (@typeInfo(Child(FT))) {
        .pointer => .string,
        .@"enum" => .enumeration,
        .int => .int,
        else => .skip,
    };
}

/// The C struct of an options argument of a native call.
fn NativeOptions(comptime O: type) type {
    comptime {
        var names: []const []const u8 = &.{};
        var types: []const type = &.{};
        for (@typeInfo(O).@"struct".field_names) |n| {
            switch (noptOf(@FieldType(O, n))) {
                .string => {
                    names = names ++ .{n};
                    types = types ++ .{?[*:0]const u8};
                },
                .enumeration => withFlag(&names, &types, n, c_int),
                .int => withFlag(&names, &types, n, i64),
                .skip => {},
            }
        }
        return Extern(names, types);
    }
}

fn nativeOptions(comptime O: type, o: *const NativeOptions(O)) error{BadArgument}!O {
    var r: O = .{};
    inline for (@typeInfo(O).@"struct".field_names) |n| {
        const T = Child(@FieldType(O, n));
        switch (comptime noptOf(@FieldType(O, n))) {
            .string => if (@field(o, n)) |v| {
                @field(r, n) = std.mem.span(v);
            },
            .enumeration => if (@field(o, "set_" ++ n)) {
                @field(r, n) = try toEnum(T, @field(o, n));
            },
            .int => if (@field(o, "set_" ++ n)) {
                @field(r, n) = std.math.cast(T, @field(o, n)) orelse return error.BadArgument;
            },
            .skip => {},
        }
    }
    return r;
}

fn Native(comptime k: type) type {
    return struct {
        fn Call(comptime c: anytype) type {
            const f = @field(k.Native, c[0]);
            const params = @typeInfo(@TypeOf(f)).@"fn".param_types;
            const R = @typeInfo(@typeInfo(@TypeOf(f)).@"fn".return_type.?).error_union.payload;
            const outs: []const type = comptime if (R == void)
                &.{}
            else if (R == usize)
                &.{*usize}
            else if (R == []const u8)
                &.{ *[*]const u8, *usize }
            else if (@typeInfo(R) == .@"enum")
                &.{*c_int}
            else if (@typeInfo(R) == .optional and isWidgetPtr(@typeInfo(R).optional.child))
                &.{*u64}
            else
                @compileError("abi_export: no C type for the result " ++ @typeName(R));
            const Ps: []const type = comptime blk: {
                var ps: []const type = &.{*Ui};
                for (params) |P| ps = ps ++ .{switch (nargOf(P.?)) {
                    .widget => u64,
                    .size => usize,
                    .enumeration => c_int,
                    .options => *const NativeOptions(P.?),
                }};
                break :blk ps ++ outs;
            };
            return struct {
                fn body(a: @Tuple(Ps)) c_int {
                    const ui: *Ui = a[0];
                    var args: std.meta.ArgsTuple(@TypeOf(f)) = undefined;
                    inline for (params, 0..) |P, i| {
                        args[i] = switch (comptime nargOf(P.?)) {
                            .widget => ui.widget(a[i + 1]) catch |e| return ui.fail(e),
                            .size => a[i + 1],
                            .enumeration => toEnum(P.?, a[i + 1]) catch |e| return ui.fail(e),
                            .options => nativeOptions(P.?, a[i + 1]) catch |e| return ui.fail(e),
                        };
                    }
                    const r = @call(.auto, f, args) catch |e| return ui.fail(e);
                    const o = params.len + 1;
                    if (R == void) {} else if (R == usize) {
                        a[o].* = r;
                    } else if (R == []const u8) {
                        a[o].* = r.ptr;
                        a[o + 1].* = r.len;
                    } else if (@typeInfo(R) == .@"enum") {
                        a[o].* = @backingInt(r);
                    } else {
                        a[o].* = if (r) |x| ui.handleOf(x) catch |e| return ui.fail(e) else 0;
                    }
                    return 0;
                }
                const thunk = Thunk(Ps, c_int, body).f;
            };
        }

        fn exportAll() void {
            const kn = comptime kindName(k);
            inline for (k.c_calls) |c| {
                const name = comptime if (c.len > 2) c[2] else snakeOf(c[0]);
                const C = Call(c);
                exportAs(&C.thunk, "ztk_" ++ kn ++ "_" ++ name);
                if (c.len > 3) exportAs(&C.thunk, "ztk_" ++ kn ++ "_" ++ c[3]);
            }
        }
    };
}

// The calls of `api.call_groups`.

const CKind = enum { string, int, float, boolean, enumeration, widget, callback };

fn ckindOf(comptime FT: type) CKind {
    const T = Child(FT);
    if (T == api.Widget) return .widget;
    if (isCallback(T)) return .callback;
    return switch (@typeInfo(T)) {
        .pointer => .string,
        .int => .int,
        .float => .float,
        .bool => .boolean,
        .@"enum" => .enumeration,
        else => @compileError("abi_export: no call field type " ++ @typeName(T)),
    };
}

/// The count of the positional fields of the options type `O`: those of
/// the first call with it.
fn positionalOf(comptime O: type) usize {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (api.calls) |c| {
            if (c.Options == O) return c.positional;
        }
        return 0;
    }
}

/// True for a field of `O` that is one word with no value (`Spec.flags`).
fn isFlag(comptime O: type, comptime n: []const u8) bool {
    comptime {
        @setEvalBranchQuota(1_000_000);
        for (api.calls) |c| if (c.Options == O) {
            for (c.flags) |f| if (std.mem.eql(u8, f, n)) return true;
        };
        return false;
    }
}

/// The names of the option pairs of `O`: the fields after the positional ones.
fn restNames(comptime O: type) []const [:0]const u8 {
    return @typeInfo(O).@"struct".field_names[positionalOf(O)..];
}

fn posNames(comptime c: type) []const [:0]const u8 {
    return if (c.Options == void) &.{} else @typeInfo(c.Options).@"struct".field_names[0..c.positional];
}

fn hasOpts(comptime c: type) bool {
    return c.Options != void and restNames(c.Options).len > 0;
}

/// `ztk_NAME_options` of the options type `O` of a call.
pub fn CallOptions(comptime O: type) type {
    comptime {
        @setEvalBranchQuota(1_000_000);
        var names: []const []const u8 = &.{};
        var types: []const type = &.{};
        for (restNames(O)) |n| {
            switch (ckindOf(@FieldType(O, n))) {
                .string => {
                    names = names ++ .{n};
                    types = types ++ .{?[*:0]const u8};
                },
                .int => withFlag(&names, &types, n, i64),
                .float => withFlag(&names, &types, n, f64),
                .boolean => withFlag(&names, &types, n, bool),
                .enumeration => withFlag(&names, &types, n, c_int),
                .widget => {
                    names = names ++ .{n};
                    types = types ++ .{u64};
                },
                // An optional callback: the function and its data, as in
                // the options of a widget. NULL keeps none.
                .callback => {
                    names = names ++ .{ n, n ++ "_data" };
                    types = types ++ .{ Ui.CallbackOf(Child(@FieldType(O, n)).Of), ?*anyopaque };
                },
            }
        }
        return Extern(names, types);
    }
}

fn callPairs(comptime O: type, ui: *Ui, o: *const CallOptions(O), h: u64, ws: *Words) Error!void {
    inline for (comptime restNames(O)) |n| {
        if (comptime api.Widget.padBase(n) != null) continue;
        const t = "-" ++ comptime tkName(n);
        if (comptime isFlag(O, n)) {
            if (@field(o, "set_" ++ n) and @field(o, n)) try ws.add(.{ .str = t });
            continue;
        }
        const second = comptime api.Widget.padSecond(@TypeOf(o.*), n);
        const done = if (second) |s| blk: {
            if (!@field(o, "set_" ++ s)) break :blk false;
            try ws.pair(t, try pad(ui, @field(o, n), @field(o, s)));
            break :blk true;
        } else false;
        if (!done) switch (comptime ckindOf(@FieldType(O, n))) {
            .string => if (@field(o, n)) |s| try ws.pair(t, try own(ui, s)),
            .int => if (@field(o, "set_" ++ n)) try ws.pair(t, .{ .int = @field(o, n) }),
            .float => if (@field(o, "set_" ++ n)) try ws.pair(t, .{ .double = @field(o, n) }),
            .boolean => if (@field(o, "set_" ++ n)) try ws.pair(t, .{ .int = @intFromBool(@field(o, n)) }),
            .enumeration => if (@field(o, "set_" ++ n)) try ws.pair(t, .{ .str = try tag(Child(@FieldType(O, n)), @field(o, n)) }),
            .widget => if (@field(o, n) != 0) try ws.pair(t, try path(ui, @field(o, n))),
            .callback => if (@field(o, n) != null) try ws.pair(t, try ui.callbackValueOf(Child(@FieldType(O, n)).Of, @field(o, n), @field(o, n ++ "_data"), h)),
        };
    }
}

/// The C parameter types of the arguments of the call `c`, after the Ui,
/// and before the outs.
fn argTypes(comptime c: type) []const type {
    comptime {
        var ps: []const type = &.{};
        if (c.target == .widget) ps = ps ++ .{u64};
        if (c.index) ps = ps ++ .{i64};
        for (posNames(c)) |n| {
            const FT = @FieldType(c.Options, n);
            ps = ps ++ switch (ckindOf(FT)) {
                .string => .{[*:0]const u8},
                .int => .{i64},
                .float => .{f64},
                .boolean => .{bool},
                .widget => .{u64},
                .enumeration => .{c_int},
                .callback => .{ Ui.CallbackOf(Child(FT).Of), ?*anyopaque },
            };
        }
        if (hasOpts(c)) ps = ps ++ .{*const CallOptions(c.Options)};
        return ps;
    }
}

fn outTypes(comptime R: type) []const type {
    return switch (R) {
        void => &.{},
        []const u8 => &.{ *[*]const u8, *usize },
        i64 => &.{*i64},
        f64 => &.{*f64},
        bool => &.{*bool},
        else => @compileError("abi_export: no result " ++ @typeName(R)),
    };
}

/// A call of the model: `run(ui, args)` with the C arguments of `argTypes`.
pub fn CallOf(comptime c: type) type {
    return struct {
        const Args = @Tuple(argTypes(c));

        pub fn run(ui: *Ui, a: Args) Error!c.Result {
            const on_widget = c.target == .widget;
            // A call with a typed core function runs it through the
            // adapter, with no words of Tcl.
            if (comptime @TypeOf(c.f) != @TypeOf(null)) {
                return abi.adapt.ztkCall(c).call(ui, a);
            }
            var out: Words = .{};
            comptime var has_w = !on_widget;
            comptime var skip = 0;
            const pos = comptime posNames(c);
            // The index of the first positional argument in `a`.
            const p0 = @as(usize, @intFromBool(on_widget)) + @intFromBool(c.index);
            inline for (c.head) |hw| {
                if (comptime std.mem.eql(u8, hw, "$w")) {
                    has_w = true;
                    try out.add(try path(ui, a[0]));
                } else if (comptime std.mem.eql(u8, hw, "$1")) {
                    skip = 1;
                    try out.add(try own(ui, a[p0]));
                } else try out.add(.{ .str = hw });
            }
            if (!has_w) try out.add(try path(ui, a[0]));
            if (c.index) try out.add(.{ .int = a[1] });
            comptime var j = p0;
            inline for (pos, 0..) |n, pi| {
                const FT = @FieldType(c.Options, n);
                if (pi >= skip) switch (comptime ckindOf(FT)) {
                    .string => try out.add(try own(ui, a[j])),
                    .int => try out.add(.{ .int = a[j] }),
                    .float => try out.add(.{ .double = a[j] }),
                    .boolean => try out.add(.{ .int = @intFromBool(a[j]) }),
                    .widget => try out.add(try path(ui, a[j])),
                    .enumeration => try out.add(.{ .str = @tagName(std.enums.fromInt(Child(FT), a[j]) orelse return error.BadArgument) }),
                    .callback => try out.add(if (c.once)
                        try ui.callbackValueOnceOf(Child(FT).Of, a[j], a[j + 1], if (on_widget) a[0] else 0)
                    else
                        try ui.callbackValueOf(Child(FT).Of, a[j], a[j + 1], if (on_widget) a[0] else 0)),
                };
                j += if (comptime ckindOf(FT) == .callback) 2 else 1;
            }
            if (comptime hasOpts(c)) try callPairs(c.Options, ui, a[a.len - 1], if (on_widget) a[0] else 0, &out);
            // A call of the command of the widget itself ($w first) runs it
            // from the handle, with no lookup of the command (Ui.runWidget).
            const own_cmd = comptime on_widget and c.head.len > 0 and std.mem.eql(u8, c.head[0], "$w");
            // A native command runs with no lookup (src/api/natives.zig).
            const native = comptime if (c.head.len > 0) api.natives.of(c.head[0]) else null;
            if (c.Result == void) {
                if (own_cmd) return ui.runWidget(a[0], out.items());
                if (native) |f| return ui.runNative(f, out.items());
                return ui.run(out.items());
            }
            const text = if (own_cmd) try ui.runWidgetText(a[0], out.items()) else if (native) |f| try ui.runNativeText(f, out.items()) else try ui.runText(out.items());
            return switch (c.Result) {
                []const u8 => text,
                i64 => parseInt(text),
                f64 => parseFloat(text),
                bool => abi.parseBool(text) orelse error.Refused,
                else => unreachable,
            };
        }

        const Ps = .{*Ui} ++ argTypes(c) ++ outTypes(c.Result);

        fn body(t: @Tuple(Ps)) c_int {
            const ui: *Ui = t[0];
            var a: Args = undefined;
            inline for (0..a.len) |i| a[i] = t[i + 1];
            const n = a.len + 1;
            switch (c.Result) {
                void => run(ui, a) catch |e| return ui.fail(e),
                []const u8 => {
                    const r = run(ui, a) catch |e| return ui.fail(e);
                    t[n].* = r.ptr;
                    t[n + 1].* = r.len;
                },
                else => t[n].* = run(ui, a) catch |e| return ui.fail(e),
            }
            return 0;
        }

        pub const thunk = Thunk(Ps, c_int, body).f;
    };
}

// ztk_batch: runs the calls of a list, each one an op and its arguments
// (bindings/c/ztk/batch.h). The ops are the `_set` of each kind, then
// the calls with no callback argument in the order of `api.call_groups`:
// first the ones with no result, then the ones with a result, as
// tools/api-gen/batch.zig lists them.

fn hasCallback(comptime c: type) bool {
    inline for (comptime posNames(c)) |n| {
        if (ckindOf(@FieldType(c.Options, n)) == .callback) return true;
    }
    return false;
}

const ops: []const type = blk: {
    @setEvalBranchQuota(1_000_000);
    var list: []const type = &.{};
    for (api.kinds) |k| list = list ++ .{struct {
        const kind = k;
    }};
    for (api.call_groups) |G| {
        for (G.calls) |c| {
            if (c.Result == void and !hasCallback(c)) list = list ++ .{c};
        }
    }
    for (api.call_groups) |G| {
        for (G.calls) |c| {
            if (c.Result != void and !hasCallback(c)) list = list ++ .{c};
        }
    }
    break :blk list;
};

fn slotWords(comptime R: type) usize {
    return switch (R) {
        void => 0,
        []const u8 => 2,
        else => 1,
    };
}

fn batch(ui: *Ui, list: [*]const u64, len: usize, done: *usize) callconv(.c) c_int {
    return batchRun(ui, list, len, done, null, 0);
}

fn batchRun(ui: *Ui, list: [*]const u64, len: usize, done: *usize, results: ?[*]u64, n_results: usize) callconv(.c) c_int {
    @setEvalBranchQuota(1_000_000);
    ui.batchReset();
    var i: usize = 0;
    var n: usize = 0;
    defer done.* = n;
    while (i < len) : (n += 1) {
        const op = list[i];
        const a = list[i + 1 .. len];
        switch (op) {
            inline 0...api.kinds.len - 1 => |id| {
                const k = ops[id].kind;
                if (a.len < 2) return ui.fail(error.BadArgument);
                i += 3;
                const rc = Kind(k).set(ui, a[0], @ptrFromInt(a[1]));
                if (rc != 0) return rc;
            },
            inline api.kinds.len...ops.len - 1 => |id| {
                const c = ops[id];
                const C = CallOf(c);
                const nargs = @typeInfo(C.Args).@"struct".field_names.len;
                const nall = nargs + @intFromBool(c.Result != void);
                if (a.len < nall) return ui.fail(error.BadArgument);
                i += nall + 1;
                var args: C.Args = undefined;
                inline for (0..nargs) |j| {
                    const T = @TypeOf(args[j]);
                    args[j] = switch (@typeInfo(T)) {
                        .pointer => @ptrFromInt(a[j]),
                        .bool => a[j] != 0,
                        .int => |info| if (T == u64) a[j] else if (info.bits == 64) @bitCast(a[j]) else @truncate(@as(i64, @bitCast(a[j]))),
                        .float => @bitCast(a[j]),
                        else => @compileError("abi_export: no batch word for " ++ @typeName(T)),
                    };
                }
                if (c.Result == void) {
                    C.run(ui, args) catch |e| return ui.fail(e);
                } else {
                    // The slot of the result: in the array, with room for its words.
                    const slot = a[nargs];
                    const res = results orelse return ui.fail(error.BadArgument);
                    if (slot >= n_results or n_results - slot < slotWords(c.Result)) return ui.fail(error.BadArgument);
                    const r = C.run(ui, args) catch |e| return ui.fail(e);
                    switch (c.Result) {
                        i64, f64 => res[slot] = @bitCast(r),
                        bool => res[slot] = @intFromBool(r),
                        []const u8 => {
                            const copy = ui.batchText(r) catch return ui.fail(error.OutOfMemory);
                            res[slot] = @intFromPtr(copy.ptr);
                            res[slot + 1] = copy.len;
                        },
                        else => unreachable,
                    }
                }
            },
            else => return ui.fail(error.BadArgument),
        }
    }
    return 0;
}

comptime {
    @setEvalBranchQuota(4_000_000);
    exportAs(&widgetOf, "ztk_widget_of");
    exportAs(&widgetPath, "ztk_widget_path");
    exportAs(&lastError, "ztk_last_error");
    exportAs(&setRelease, "ztk_set_release");
    exportAs(&allowWebview, "ztk_allow_webview");
    exportAs(&varNew, "ztk_var_new");
    exportAs(&varSet, "ztk_var_set");
    exportAs(&varGet, "ztk_var_get");
    exportAs(&varWatch, "ztk_var_watch");
    exportAs(&varUnwatch, "ztk_var_unwatch");
    exportAs(&widgetDestroy, "ztk_widget_destroy");
    for (api.kinds) |k| Kind(k).exportAll();
    for (api.call_groups) |G| {
        for (G.calls) |c| {
            const C = CallOf(c);
            exportAs(&C.thunk, "ztk_" ++ c.name);
            for (c.old) |o| exportAs(&C.thunk, "ztk_" ++ o);
        }
    }
    exportAs(&batch, "ztk_batch");
    exportAs(&batchRun, "ztk_batch_run");
}
