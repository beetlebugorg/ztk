//! The calls of api.calls (src/api/calls.zig) in each language: the
//! calls that are not options of a kind, such as `pack`, `bind`, `winfo
//! width`, and `ztk::toast`. Each group of calls is one file in each
//! language: the C structs of the options and the C functions
//! (bindings/c/ztk/GROUP.h, from templates/c/group.h.hbs), which libztk
//! makes at comptime (src/abi_export.zig), and the Go
//! types and the methods on Widget, or on the UI for a call on the app,
//! that call the C function (bindings/go/GROUP_gen.go). The Rust file of
//! a group comes from templates/rust/group.rs.hbs.
//!
//! A field of the options is text, an int, a double, a boolean, an enum
//! of types.zig, or a widget (a handle in C, 0 for none). The second value
//! of a pad (`padx_right`, `pady_bottom`) is an int that the glue joins to
//! the first: `-padx {left right}`. A positional field is text, an int,
//! or a callback, and an argument of the function.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const api = common.api;
const Gen = common.Gen;
const Writer = common.Writer;
const Child = common.Child;
const camel = common.camel;
const snake = common.snake;
const shortName = common.shortName;
const tkName = common.tkName;
const groups = api.call_groups;

const Kind = enum { string, int, float, boolean, enumeration, widget, callback };

pub fn kindOf(comptime FT: type) Kind {
    const T = Child(FT);
    if (T == api.Widget) return .widget;
    if (@typeInfo(T) == .@"struct" and @hasDecl(T, "Of")) return .callback;
    return switch (@typeInfo(T)) {
        .pointer => .string,
        .int => .int,
        .float => .float,
        .bool => .boolean,
        .@"enum" => .enumeration,
        else => @compileError("api-gen: no call field type " ++ @typeName(T)),
    };
}

/// The count of the positional fields of the options type `O`: those of
/// the first call with it.
fn positionalOf(comptime O: type) usize {
    inline for (api.calls) |c| {
        if (c.Options == O) return c.positional;
    }
    return 0;
}

/// The options type `O` with no positional fields: the struct of pairs.
pub fn Rest(comptime O: type) type {
    const info = @typeInfo(O).@"struct";
    const n = positionalOf(O);
    return @Struct(.auto, null, info.field_names[n..], info.field_types[n..], info.field_attrs[n..]);
}

/// The positional fields of a call.
pub fn posNames(comptime c: type) []const [:0]const u8 {
    return if (c.Options == void) &.{} else @typeInfo(c.Options).@"struct".field_names[0..c.positional];
}

pub fn posKind(comptime c: type, comptime n: []const u8) Kind {
    return kindOf(@FieldType(c.Options, n));
}

/// True when a call has a struct of pairs.
pub fn hasOpts(comptime c: type) bool {
    return c.Options != void and @typeInfo(Rest(c.Options)).@"struct".field_names.len > 0;
}

pub fn onWidget(comptime c: type) bool {
    return c.target == .widget;
}

/// The callback of an event in C: "ztk_event_callback".
fn evC(comptime FT: type) []const u8 {
    return "ztk_" ++ common.evSnake(FT) ++ "callback";
}

/// "Pack" → "pack", "GridLine" → "grid_line": the C name of an options type.
fn cTypeName(comptime O: type) []const u8 {
    comptime {
        var buf: [64]u8 = undefined;
        var w: Writer = .fixed(&buf);
        snake(&w, shortName(O)) catch unreachable;
        const out = w.buffered()[0..].*;
        return &out;
    }
}

/// The name of a call in camel case: "grid_columnconfigure" → "GridColumnconfigure".
fn camelName(comptime name: []const u8) []const u8 {
    comptime {
        var buf: [64]u8 = undefined;
        var w: Writer = .fixed(&buf);
        camel(&w, name) catch unreachable;
        const out = w.buffered()[0..].*;
        return &out;
    }
}

/// The options types of the calls of the group `G`, each one time. A type
/// belongs to the first group that uses it.
pub fn optionTypes(comptime G: type) []const type {
    comptime {
        var out: []const type = &.{};
        for (G.calls) |c| {
            if (!hasOpts(c)) continue;
            if (!std.mem.eql(u8, ownerOf(c.Options), G.name)) continue;
            for (out) |O| {
                if (O == c.Options) break;
            } else out = out ++ .{c.Options};
        }
        return out;
    }
}

fn ownerOf(comptime O: type) []const u8 {
    for (groups) |g| {
        for (g.calls) |c| if (c.Options == O) return g.name;
    }
    unreachable;
}

/// True when a call of `G` has a string: an option or an argument.
pub fn groupHas(comptime G: type, comptime k: Kind) bool {
    inline for (G.calls) |c| {
        inline for (comptime posNames(c)) |n| if (posKind(c, n) == k) return true;
    }
    inline for (comptime optionTypes(G)) |O| if (hasKind(O, k)) return true;
    return false;
}

pub fn hasKind(comptime O: type, comptime k: Kind) bool {
    inline for (@typeInfo(Rest(O)).@"struct".field_types) |FT| {
        if (kindOf(FT) == k) return true;
    }
    return false;
}

pub fn write(g: *Gen) !void {
    @setEvalBranchQuota(400_000);
    // A group has the file names of a kind (menu.h, menu_gen.go): its
    // name must not be the name of a kind.
    comptime for (groups) |G| {
        for (api.kinds) |k| {
            if (std.mem.eql(u8, G.name, common.kindName(k))) @compileError("api-gen: the group " ++ G.name ++ " has the name of a kind");
        }
        if (std.mem.eql(u8, G.name, "core") or std.mem.eql(u8, G.name, "words")) @compileError("api-gen: the group " ++ G.name ++ " has the name of a file of the bindings");
    };
    inline for (groups) |G| {
        try goFile(g, try g.file("go/{s}_gen.go", .{G.name}), G);
    }
}

fn goFile(g: *Gen, w: *Writer, comptime G: type) !void {
    @setEvalBranchQuota(400_000);
    try w.writeAll("// Code generated by tools/api-gen.zig. DO NOT EDIT.\n// Copyright (c) 2026 Jeremy Collins\n// SPDX-License-Identifier: BSD-2-Clause\n\npackage ztk\n\n");
    try common.comment(w, G.doc, "", "// ");
    try w.writeAll("\n/*\n#include <stdlib.h>\n#include \"ztk.h\"\n*/\nimport \"C\"\n");
    // main.zig drops the import when the file does not use it.
    try w.writeAll("\nimport \"unsafe\"\n");
    inline for (comptime optionTypes(G)) |O| {
        const T = comptime shortName(O);
        const cn = comptime cTypeName(O);
        const info = @typeInfo(Rest(O)).@"struct";
        try w.writeByte('\n');
        if (g.docs.get("types.{s}", .{T})) |d| try common.comment(w, d, "", "// ") else try w.print("// {s} are the options of a call.\n", .{T});
        try w.writeAll("// A nil field keeps its value.\n");
        try w.print("type {s} struct {{\n", .{T});
        inline for (info.field_names, info.field_types) |n, FT| {
            try w.writeAll("    ");
            try camel(w, n);
            try w.writeAll(switch (comptime kindOf(FT)) {
                .string => " *string\n",
                .int => " *int\n",
                .float => " *float64\n",
                .boolean => " *bool\n",
                .enumeration => " " ++ comptime shortName(Child(FT)) ++ "\n",
                .widget => " *Widget\n",
                .callback => unreachable,
            });
        }
        try w.print("}}\n\nfunc (o {s}) c(u *App) (*C.ztk_{s}_options, error) {{\n    c := (*C.ztk_{s}_options)(u.sc.alloc(C.sizeof_ztk_{s}_options))\n", .{ T, cn, cn, cn });
        if (comptime hasKind(O, .string)) try w.writeAll("    ps := &u.sc\n");
        inline for (info.field_names, info.field_types) |n, FT| {
            var cb: [64]u8 = undefined;
            var cw: Writer = .fixed(&cb);
            try camel(&cw, n);
            const F = cw.buffered();
            switch (comptime kindOf(FT)) {
                .string => try w.print("    if o.{s} != nil {{\n        c.{s} = ps.str(*o.{s})\n    }}\n", .{ F, n, F }),
                .int => try w.print("    if o.{s} != nil {{\n        c.set_{s} = true\n        c.{s} = C.int64_t(*o.{s})\n    }}\n", .{ F, n, n, F }),
                .float => try w.print("    if o.{s} != nil {{\n        c.set_{s} = true\n        c.{s} = C.double(*o.{s})\n    }}\n", .{ F, n, n, F }),
                .boolean => try w.print("    if o.{s} != nil {{\n        c.set_{s} = true\n        c.{s} = C.bool(*o.{s})\n    }}\n", .{ F, n, n, F }),
                .enumeration => try w.print("    if i, ok := o.{s}.index(); ok {{\n        c.set_{s} = true\n        c.{s} = C.int(i)\n    }}\n", .{ F, n, n }),
                .widget => try w.print("    if o.{s} != nil {{\n        h, err := u.handle(*o.{s})\n        if err != nil {{\n            return c, err\n        }}\n        c.{s} = h\n    }}\n", .{ F, F, n }),
                .callback => unreachable,
            }
        }
        try w.writeAll("    return c, nil\n}\n");
    }
    inline for (G.calls) |c| {
        const M = comptime camelName(c.name);
        try w.writeByte('\n');
        try w.print("// {s} ", .{M});
        try w.writeByte(std.ascii.toLower(c.doc[0]));
        try w.print("{s}\n", .{c.doc[1..]});
        if (c.deprecated.len > 0) try w.print("//\n// Deprecated: use {s}.\n", .{comptime camelName(c.deprecated)});
        try goSig(w, c, M);
        const ret: []const u8 = switch (c.Result) {
            void => "return err",
            []const u8 => "return \"\", err",
            i64 => "return 0, err",
            f64 => "return 0, err",
            bool => "return false, err",
            else => unreachable,
        };
        if (onWidget(c))
            try w.print("    u := w.ui\n    h, err := u.handle(w)\n    if err != nil {{\n        {s}\n    }}\n", .{ret})
        else
            try w.writeAll("    var err error\n");
        // The strings and the options go in the scratch of u.
        if (comptime hasOpts(c) or hasPos(c, .string)) try w.writeAll("    m := u.sc.mark()\n    defer u.sc.pop(m)\n");
        inline for (comptime posNames(c)) |n| {
            const FT = @FieldType(c.Options, n);
            switch (comptime kindOf(FT)) {
                .string => try w.print("    {s}C := u.sc.str({s})\n", .{ n, n }),
                .int, .float, .boolean => {},
                .enumeration => try w.print("    {s}I := -1\n    if i, ok := {s}.index(); ok {{\n        {s}I = i\n    }}\n", .{ n, n, n }),
                .widget => try w.print("    {s}H, err := u.handle({s})\n    if err != nil {{\n        {s}\n    }}\n", .{ n, n, ret }),
                .callback => try w.print("    {s}C, {s}Data := u.{s}({s})\n", .{ n, n, comptime goCallback(FT), n }),
            }
        }
        if (comptime hasOpts(c)) try w.print("    c, err := o.c(u)\n    if err != nil {{\n        {s}\n    }}\n", .{ret});
        // In a Batch, a call with no result goes in its list (batch.go).
        if (comptime @import("batch.zig").batchable(c)) {
            try w.print("    if u.bat != nil {{\n        return u.queue(op_{s}", .{c.name});
            if (onWidget(c)) try w.writeAll(", uint64(h)");
            if (c.index) try w.writeAll(", uint64(int64(index))");
            inline for (comptime posNames(c)) |n| {
                switch (comptime kindOf(@FieldType(c.Options, n))) {
                    .string => try w.print(", uint64(uintptr(unsafe.Pointer({s}C)))", .{n}),
                    .int => try w.print(", uint64(int64({s}))", .{n}),
                    .float => try w.print(", floatWord({s})", .{n}),
                    .boolean => try w.print(", boolWord({s})", .{n}),
                    .widget => try w.print(", uint64({s}H)", .{n}),
                    .enumeration => try w.print(", uint64(int64({s}I))", .{n}),
                    else => unreachable,
                }
            }
            if (comptime hasOpts(c)) try w.writeAll(", uint64(uintptr(unsafe.Pointer(c)))");
            try w.writeAll(")\n    }\n");
        }
        // While a Prepared records (batch.go), a call with a result goes
        // in its list with a slot for the result.
        if (comptime @import("batch.zig").resultOp(c)) {
            const zero: []const u8 = switch (c.Result) {
                []const u8 => "\"\"",
                bool => "false",
                else => "0",
            };
            try w.print("    if u.prep != nil {{\n        return {s}, u.queueResult(op_{s}_result, {d}", .{ zero, c.name, comptime @import("batch.zig").slotWords(@import("batch.zig").resOf(c)) });
            if (onWidget(c)) try w.writeAll(", uint64(h)");
            if (c.index) try w.writeAll(", uint64(int64(index))");
            inline for (comptime posNames(c)) |n| {
                switch (comptime kindOf(@FieldType(c.Options, n))) {
                    .string => try w.print(", uint64(uintptr(unsafe.Pointer({s}C)))", .{n}),
                    .int => try w.print(", uint64(int64({s}))", .{n}),
                    .float => try w.print(", floatWord({s})", .{n}),
                    .boolean => try w.print(", boolWord({s})", .{n}),
                    .widget => try w.print(", uint64({s}H)", .{n}),
                    .enumeration => try w.print(", uint64(int64({s}I))", .{n}),
                    else => unreachable,
                }
            }
            if (comptime hasOpts(c)) try w.writeAll(", uint64(uintptr(unsafe.Pointer(c)))");
            try w.writeAll(")\n    }\n");
        }
        // A call with a result goes through a C wrapper that gives the
        // result by value, as the getters of go.zig do.
        if (c.Result != void) try cWrap(w, c);
        try w.writeAll(if (c.Result == void) "    err = " else "    r := ");
        if (c.Result == void) try w.print("u.check(C.ztk_{s}(u.abi()", .{c.name}) else try w.print("C.ztk_go_{s}(u.abi()", .{c.name});
        if (onWidget(c)) try w.writeAll(", h");
        if (c.index) try w.writeAll(", C.int64_t(index)");
        inline for (comptime posNames(c)) |n| {
            switch (comptime posKind(c, n)) {
                .string => try w.print(", {s}C", .{n}),
                .int => try w.print(", C.int64_t({s})", .{n}),
                .float => try w.print(", C.double({s})", .{n}),
                .boolean => try w.print(", C.bool({s})", .{n}),
                .widget => try w.print(", {s}H", .{n}),
                .enumeration => try w.print(", C.int({s}I)", .{n}),
                .callback => try w.print(", {s}C, {s}Data", .{ n, n }),
            }
        }
        if (comptime hasOpts(c)) try w.writeAll(", c");
        try w.writeAll(switch (c.Result) {
            void => "))\n    return err\n}\n",
            []const u8 => ")\n    if err = u.check(r.rc); err != nil {\n        return \"\", err\n    }\n    return C.GoStringN(r.p, C.int(r.n)), nil\n}\n",
            i64 => ")\n    err = u.check(r.rc)\n    return int(r.v), err\n}\n",
            f64 => ")\n    err = u.check(r.rc)\n    return float64(r.v), err\n}\n",
            bool => ")\n    err = u.check(r.rc)\n    return bool(r.v), err\n}\n",
            else => unreachable,
        });
        inline for (c.old) |o| {
            const OM = comptime camelName(o);
            try w.print("\n// {s} is the old name of {s}, for one release.\n//\n// Deprecated: use {s}.\n", .{ OM, M, M });
            try goSig(w, c, OM);
            try w.print("    return {s}.{s}(", .{ if (onWidget(c)) "w" else "u", M });
            try argList(w, c);
            try w.writeAll(")\n}\n");
        }
    }
}

/// The Go signature of the call `c` with the name `M`, to its `{`.
fn goSig(w: *Writer, comptime c: type, comptime M: []const u8) !void {
    if (onWidget(c)) try w.print("func (w Widget) {s}(", .{M}) else try w.print("func (u *App) {s}(", .{M});
    var sep: []const u8 = "";
    if (c.index) {
        try w.writeAll("index int");
        sep = ", ";
    }
    inline for (comptime posNames(c)) |n| {
        const FT = @FieldType(c.Options, n);
        try w.print("{s}{s} ", .{ sep, n });
        switch (comptime kindOf(FT)) {
            .string => try w.writeAll("string"),
            .int => try w.writeAll("int"),
            .float => try w.writeAll("float64"),
            .boolean => try w.writeAll("bool"),
            .widget => try w.writeAll("Widget"),
            .enumeration => try w.writeAll(comptime shortName(Child(FT))),
            .callback => try w.writeAll(switch (comptime common.evOf(FT)) {
                .event => "func(w Widget, e Event)",
                .press => "func(w Widget)",
                .data => "func(w Widget, text string)",
                else => @compileError("api-gen: no Go positional callback"),
            }),
        }
        sep = ", ";
    }
    if (comptime hasOpts(c)) try w.print("{s}o {s}", .{ sep, comptime shortName(c.Options) });
    try w.writeAll(switch (c.Result) {
        void => ") error {\n",
        []const u8 => ") (string, error) {\n",
        i64 => ") (int, error) {\n",
        f64 => ") (float64, error) {\n",
        bool => ") (bool, error) {\n",
        else => unreachable,
    });
}

/// The arguments of the call `c` in Go and Rust, as names.
fn argList(w: *Writer, comptime c: type) !void {
    var sep: []const u8 = "";
    if (c.index) {
        try w.writeAll("index");
        sep = ", ";
    }
    inline for (comptime posNames(c)) |n| {
        try w.print("{s}{s}", .{ sep, n });
        sep = ", ";
    }
    if (comptime hasOpts(c)) try w.print("{s}o", .{sep});
}

/// The method of UI that gives the C callback of a callback field.
fn goCallback(comptime FT: type) []const u8 {
    return switch (common.evOf(FT)) {
        .press => "callback",
        .scroll => "scrollCallback",
        .view => "viewCallback",
        .data => "dataCallback",
        .validate => "validateCallback",
        .event => "eventCallback",
    };
}

/// The line `//cwrap` of the C wrapper of the call `c`, which has a
/// result: it takes the arguments of `ztk_NAME` but the result, and gives
/// the result and the code by value (bindings/go/ztkgo.h).
fn cWrap(w: *Writer, comptime c: type) !void {
    const R = switch (c.Result) {
        []const u8 => "str",
        i64 => "i64",
        f64 => "f64",
        bool => "bool",
        else => unreachable,
    };
    try w.print("//cwrap static ztk_go_{s} ztk_go_{s}(ztk_ui *ui", .{ R, c.name });
    if (onWidget(c)) try w.writeAll(", ztk_widget w");
    if (c.index) try w.writeAll(", int64_t index");
    inline for (comptime posNames(c)) |n| {
        const FT = @FieldType(c.Options, n);
        switch (comptime kindOf(FT)) {
            .string => try w.print(", const char *{s}", .{n}),
            .int => try w.print(", int64_t {s}", .{n}),
            .float => try w.print(", double {s}", .{n}),
            .boolean => try w.print(", bool {s}", .{n}),
            .widget => try w.print(", ztk_widget {s}", .{n}),
            .enumeration => try w.print(", int {s}", .{n}),
            .callback => try w.print(", {s} {s}, void *{s}_data", .{ comptime evC(FT), n, n }),
        }
    }
    if (comptime hasOpts(c)) try w.print(", const ztk_{s}_options *opts", .{comptime cTypeName(c.Options)});
    try w.print(") {{ ztk_go_{s} r; r.rc = ztk_{s}(ui", .{ R, c.name });
    if (onWidget(c)) try w.writeAll(", w");
    if (c.index) try w.writeAll(", index");
    inline for (comptime posNames(c)) |n| {
        try w.print(", {s}", .{n});
        if (comptime kindOf(@FieldType(c.Options, n)) == .callback) try w.print(", {s}_data", .{n});
    }
    if (comptime hasOpts(c)) try w.writeAll(", opts");
    try w.writeAll(if (c.Result == []const u8) ", &r.p, &r.n); return r; }\n" else ", &r.v); return r; }\n");
}

/// True when the call `c` has a positional argument of the kind `kind`.
pub fn hasPos(comptime c: type, comptime kind: anytype) bool {
    inline for (comptime posNames(c)) |n| {
        if (comptime kindOf(@FieldType(c.Options, n)) == kind) return true;
    }
    return false;
}

/// A field name as a Rust identifier: a keyword of Rust, such as box or
/// override, gets the prefix r#.
pub fn rid(comptime n: []const u8) []const u8 {
    const words = [_][]const u8{ "as", "async", "await", "box", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "override", "priv", "pub", "ref", "return", "static", "struct", "super", "trait", "true", "type", "typeof", "unsafe", "use", "where", "while", "yield", "abstract", "become", "do", "final", "macro", "unsized", "virtual", "try", "gen" };
    inline for (words) |k| {
        if (comptime std.mem.eql(u8, n, k)) return "r#" ++ n;
    }
    return n;
}
