//! Writes bindings/langs.json: the names of each widget of the Zig API in
//! each language, for the language switch of the command reference
//! (docs/site/fm/ztk.tcl). The site reads the file and compiles nothing.
//!
//! For each kind of `api.kinds` the file has the Tcl command, the names of
//! the maker and of the options type in Zig, C, Go, and Rust, and one row
//! for each option: the Tcl option, the field in Zig, C, and Rust, the
//! field in Go, and the type of the field in Zig, C, Go, and Rust. The
//! names and the types follow the writers of each language (go.zig and
//! the templates of tools/api-gen/templates): a change there needs the same change here.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const Writer = common.Writer;
const Gen = common.Gen;

pub fn write(g: *Gen) !void {
    const w = try g.file("langs.json", .{});
    try w.writeAll("{\n  \"widgets\": [");
    inline for (common.api.kinds, 0..) |k, i| {
        if (i > 0) try w.writeAll(",");
        try kind(w, k);
    }
    try w.writeAll("\n  ]\n}\n");
}

fn kind(w: *Writer, comptime k: type) !void {
    const kn = comptime common.kindName(k);
    const T = comptime common.typeName(k);
    try w.print(
        \\
        \\    {{"command": "{s}", "kind": "{s}", "type": "{s}",
        \\     "zig": "ztk.{s}.create", "c": "ztk_{s}_create", "c_options": "ztk_{s}_options",
        \\     "go": "ztk.New{s}", "go_options": "ztk.{s}Options", "rust": "ztk.{s}", "rust_options": "{s}Options",
        \\     "options": [
    , .{ k.class, kn, T, T, kn, kn, T, T, kn, T });
    const info = @typeInfo(k.Options).@"struct";
    inline for (info.field_names, info.field_types, 0..) |f, FT, i| {
        if (i > 0) try w.writeAll(",");
        const tcl = comptime if (common.fieldOf(FT) == .a11y) "ztk::accessible" else "-" ++ std.mem.trimEnd(u8, f, "_");
        try w.print("\n       [\"{s}\", \"{s}\", \"", .{ tcl, f });
        try common.camel(w, f);
        try w.print("\", \"{s}\", \"{s}\", \"{s}\", \"{s}\"]", .{ zigType(FT), cType(f, FT), goType(FT), rustType(FT) });
    }
    try w.writeAll("\n     ]}");
}

fn zigType(comptime FT: type) []const u8 {
    return comptime switch (common.fieldOf(FT)) {
        .string => "?[]const u8",
        .int, .float, .boolean => "?" ++ @typeName(common.Child(FT)),
        .enumeration => "?" ++ common.shortName(common.Child(FT)),
        .callback => "?Callback(" ++ common.shortName(common.Child(FT).Of) ++ ")",
        .variable => "?Var(" ++ @typeName(common.Child(FT).Value) ++ ")",
        .a11y => "A11y",
    };
}

fn cType(comptime f: []const u8, comptime FT: type) []const u8 {
    return comptime switch (common.fieldOf(FT)) {
        .string => "const char *",
        .int => "int64_t, set_" ++ f,
        .float => "double, set_" ++ f,
        .boolean => "bool, set_" ++ f,
        .enumeration => "int, set_" ++ f,
        .callback => "ztk_" ++ common.evSnake(FT) ++ "callback, " ++ f ++ "_data",
        .variable => "ztk_var",
        .a11y => "a11y_name, a11y_description",
    };
}

fn goType(comptime FT: type) []const u8 {
    return comptime switch (common.fieldOf(FT)) {
        .string => "*string",
        .int => "*int",
        .float => "*float64",
        .boolean => "*bool",
        .enumeration => common.shortName(common.Child(FT)),
        .callback => switch (common.evOf(FT)) {
            .press => "func(Widget)",
            .scroll => "func(w Widget, first, last float64)",
            .view => "func(w Widget, v View)",
            .data => "func(w Widget, text string)",
            .validate => "func(w Widget, v Validate) bool",
            .event => "func(w Widget, e Event)",
        },
        .variable => "*Var[" ++ common.varType(FT, true) ++ "]",
        .a11y => "A11y",
    };
}

fn rustType(comptime FT: type) []const u8 {
    return comptime switch (common.fieldOf(FT)) {
        .string => "Option<String>",
        .int => "Option<i32>",
        .float => "Option<f64>",
        .boolean => "Option<bool>",
        .enumeration => "Option<" ++ common.shortName(common.Child(FT)) ++ ">",
        .callback => "Option<" ++ common.evPrefix(FT) ++ "Command>",
        .variable => "Option<Var<" ++ common.varType(FT, false) ++ ">>",
        .a11y => "A11y",
    };
}
