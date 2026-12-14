//! The model of the API for the templates of the bindings (ztk#2248):
//! one JSON value from the Zig API (src/api/) and its doc comments.
//!
//! A walk at comptime over `api.kinds`, `api.call_groups`, the enums, the
//! error codes, and the ops of the batch writes each fact that a template
//! reads: names as they are in Zig, kinds of fields and arguments as
//! words, and doc texts. The templates of tools/api-gen/templates/ turn
//! them into the C, Go, and Rust files, with the helpers of main.zig for
//! the forms of the names. A missing doc text is "".
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const calls = @import("calls.zig");
const batch = @import("batch.zig");
const api = common.api;
const Gen = common.Gen;
const S = std.json.Stringify;

/// The names of the handwritten base of the Go package ztk (ztk.go), for
/// the aliases of the package tk.
const go_base_types = [_][]const u8{ "App", "UI", "Widget", "Options", "A11y", "Pack", "Grid", "Place", "GridLine" };
const go_base_values = [_][]const u8{ "ErrDestroyed", "ErrNoDisplay", "New" };

/// The model as JSON text.
pub fn json(g: *Gen) ![]const u8 {
    @setEvalBranchQuota(2_000_000);
    var out: std.Io.Writer.Allocating = .init(g.arena);
    var s: S = .{ .writer = &out.writer };
    try s.beginObject();

    try s.objectField("codes");
    try s.beginArray();
    inline for (common.abi_codes) |c| try s.write(c);
    try s.endArray();

    try s.objectField("enums");
    try s.beginArray();
    inline for (common.enums) |E| {
        try s.beginObject();
        try enumFields(&s, E);
        try field(&s, "kinds_use", comptime common.kindsUse(E));
        try field(&s, "calls_use", comptime common.callsUse(E));
        try field(&s, "events_use", comptime common.eventsUse(E));
        try s.endObject();
    }
    try s.endArray();

    try s.objectField("kinds");
    try s.beginArray();
    inline for (api.kinds) |k| try kindOf(g, &s, k);
    try s.endArray();

    try s.objectField("groups");
    try s.beginArray();
    inline for (api.call_groups) |G| try groupOf(g, &s, G);
    try s.endArray();

    try field(&s, "go_base_types", go_base_types);
    try field(&s, "go_base_values", go_base_values);

    try s.objectField("ops");
    try s.beginArray();
    inline for (batch.ops, 0..) |op, id| {
        try s.beginObject();
        try field(&s, "name", op.name);
        try field(&s, "id", id);
        try field(&s, "result", @tagName(op.res));
        try field(&s, "old", op.old);
        try field(&s, "args", op.args.len);
        try s.endObject();
    }
    try s.endArray();

    try s.endObject();
    return out.written();
}

fn field(s: *S, name: []const u8, v: anytype) !void {
    try s.objectField(name);
    try s.write(v);
}

fn doc(s: *S, text: ?[]const u8) !void {
    try field(s, "doc", text orelse "");
}

fn enumOf(s: *S, comptime E: type) !void {
    try s.beginObject();
    try enumFields(s, E);
    try s.endObject();
}

/// The name and the values of an enum, in the object that is open.
fn enumFields(s: *S, comptime E: type) !void {
    try field(s, "name", comptime common.shortName(E));
    try s.objectField("values");
    try s.beginArray();
    const info = @typeInfo(E).@"enum";
    inline for (info.field_names, info.field_values) |n, v| {
        try s.beginObject();
        try field(s, "name", n);
        try field(s, "value", v);
        try s.endObject();
    }
    try s.endArray();
}

fn kindOf(g: *Gen, s: *S, comptime k: type) !void {
    const kn = comptime common.kindName(k);
    try s.beginObject();
    try field(s, "name", kn);
    try field(s, "class", k.class);
    try field(s, "type", comptime common.typeName(k));
    try doc(s, g.docs.get("{s}", .{kn}));
    comptime var has_callback = false;
    comptime var has_strings = false;
    inline for (@typeInfo(k.Options).@"struct".field_types) |FT| {
        switch (comptime common.fieldOf(FT)) {
            .callback => has_callback = true,
            .string, .a11y => has_strings = true,
            else => {},
        }
    }
    try field(s, "has_callback", has_callback);
    try field(s, "has_strings", has_strings);
    try s.objectField("options");
    try s.beginArray();
    inline for (@typeInfo(k.Options).@"struct".field_names) |n| {
        const FT = @FieldType(k.Options, n);
        const f = comptime common.fieldOf(FT);
        try s.beginObject();
        try field(s, "name", n);
        try field(s, "tk", comptime common.tkName(n));
        try field(s, "tcl", comptime if (f == .a11y) "ztk::accessible" else "-" ++ std.mem.trimEnd(u8, n, "_"));
        try field(s, "zig_type", comptime zigType(FT));
        try field(s, "field", @tagName(f));
        try field(s, "ev", if (f == .callback) comptime common.evSnake(FT) else "");
        try field(s, "ev_prefix", if (f == .callback) comptime common.evPrefix(FT) else "");
        try field(s, "ev_kind", if (f == .callback) @tagName(comptime common.evOf(FT)) else "");
        try field(s, "enum", if (f == .enumeration) comptime common.shortName(common.Child(FT)) else "");
        try field(s, "var_rust", if (f == .variable) comptime common.varType(FT, false) else "");
        try field(s, "var_go", if (f == .variable) comptime common.varType(FT, true) else "");
        try doc(s, g.docs.get("{s}.{s}", .{ kn, n }));
        try s.endObject();
    }
    try s.endArray();
    try s.objectField("native");
    if (@hasDecl(k, "c_calls")) try nativeOf(g, s, k) else {
        try s.beginObject();
        try s.endObject();
    }
    try s.endObject();
}

fn nativeOf(g: *Gen, s: *S, comptime k: type) !void {
    const kn = comptime common.kindName(k);
    const ts = comptime common.cTypes(k);
    try s.beginObject();
    try s.objectField("enums");
    try s.beginArray();
    inline for (ts.enums) |E| try enumOf(s, E);
    try s.endArray();
    try s.objectField("opts");
    try s.beginArray();
    inline for (ts.opts) |O| {
        try s.beginObject();
        try field(s, "name", comptime common.shortName(O));
        try s.objectField("fields");
        try s.beginArray();
        inline for (@typeInfo(O).@"struct".field_names) |n| {
            const f = comptime common.optFieldOf(@FieldType(O, n));
            if (f == .skip) continue;
            try s.beginObject();
            try field(s, "name", n);
            try field(s, "kind", @tagName(f));
            try field(s, "enum", if (f == .enumeration) comptime common.shortName(common.Child(@FieldType(O, n))) else "");
            try s.endObject();
        }
        try s.endArray();
        try s.endObject();
    }
    try s.endArray();
    try s.objectField("calls");
    try s.beginArray();
    inline for (k.c_calls) |c| {
        const f = @field(k.Native, c[0]);
        try s.beginObject();
        try field(s, "zig", c[0]);
        try field(s, "name", comptime common.cCallName(c));
        try field(s, "old", comptime common.cCallOld(c) orelse "");
        try doc(s, g.docs.get("{s}.native.{s}", .{ kn, c[0] }) orelse g.docs.get("{s}.{s}", .{ kn, c[0] }));
        try s.objectField("params");
        try s.beginArray();
        inline for (comptime common.Params(f), comptime common.argNames(k, c)) |P, n| {
            const a = comptime common.argOf(P.?);
            try s.beginObject();
            try field(s, "name", n);
            try field(s, "arg", @tagName(a));
            try field(s, "type", if (a == .options or a == .enumeration) comptime common.shortName(P.?) else "");
            try s.endObject();
        }
        try s.endArray();
        const R = common.Payload(f);
        try field(s, "ret", @tagName(comptime common.retOf(R)));
        try field(s, "rtype", if (comptime common.retOf(R) == .enumeration) comptime common.shortName(R) else "");
        try s.endObject();
    }
    try s.endArray();
    try s.endObject();
}

fn groupOf(g: *Gen, s: *S, comptime G: type) !void {
    try s.beginObject();
    try field(s, "name", G.name);
    try field(s, "doc", G.doc);
    try field(s, "has_string", comptime calls.groupHas(G, .string));
    try field(s, "has_callback", comptime calls.groupHas(G, .callback));
    try s.objectField("opts");
    try s.beginArray();
    inline for (comptime calls.optionTypes(G)) |O| {
        try s.beginObject();
        try field(s, "name", comptime common.shortName(O));
        try doc(s, g.docs.get("types.{s}", .{comptime common.shortName(O)}));
        try field(s, "has_widget", comptime calls.hasKind(O, .widget));
        try field(s, "has_string", comptime calls.hasKind(O, .string));
        try field(s, "has_callback", comptime calls.hasKind(O, .callback));
        try s.objectField("fields");
        try s.beginArray();
        const R = calls.Rest(O);
        inline for (@typeInfo(R).@"struct".field_names) |n| {
            try s.beginObject();
            try field(s, "name", n);
            const kd = comptime calls.kindOf(@FieldType(R, n));
            try field(s, "kind", @tagName(kd));
            try field(s, "rid", comptime calls.rid(n));
            try field(s, "enum", if (kd == .enumeration) comptime common.shortName(common.Child(@FieldType(R, n))) else "");
            try field(s, "ev", if (kd == .callback) comptime common.evSnake(@FieldType(R, n)) else "");
            try field(s, "ev_prefix", if (kd == .callback) comptime common.evPrefix(@FieldType(R, n)) else "");
            try field(s, "ev_kind", if (kd == .callback) @tagName(comptime common.evOf(@FieldType(R, n))) else "");
            try s.endObject();
        }
        try s.endArray();
        try s.endObject();
    }
    try s.endArray();
    try s.objectField("calls");
    try s.beginArray();
    inline for (G.calls) |c| try callOf(s, c);
    try s.endArray();
    try s.objectField("targets");
    try s.beginArray();
    inline for (.{ api.CallTarget.widget, api.CallTarget.ui }) |t| {
        comptime var any = false;
        inline for (G.calls) |c| any = any or c.target == t;
        if (any) {
            try s.beginObject();
            try field(s, "impl", if (t == .widget) "Widget" else "Ztk");
            try s.objectField("calls");
            try s.beginArray();
            inline for (G.calls) |c| if (c.target == t) try callOf(s, c);
            try s.endArray();
            try s.endObject();
        }
    }
    try s.endArray();
    try s.endObject();
}

fn callOf(s: *S, comptime c: type) !void {
    try s.beginObject();
    try field(s, "name", c.name);
    try field(s, "doc", c.doc);
    try field(s, "deprecated", c.deprecated);
    try field(s, "old", c.old);
    try field(s, "widget", comptime calls.onWidget(c));
    try field(s, "index", c.index);
    try s.objectField("pos");
    try s.beginArray();
    inline for (comptime calls.posNames(c)) |n| {
        const FT = @FieldType(c.Options, n);
        const kd = comptime calls.kindOf(FT);
        try s.beginObject();
        try field(s, "name", n);
        try field(s, "kind", @tagName(kd));
        try field(s, "ev", if (kd == .callback) comptime common.evSnake(FT) else "");
        try field(s, "ev_prefix", if (kd == .callback) comptime common.evPrefix(FT) else "");
        try field(s, "ev_kind", if (kd == .callback) @tagName(comptime common.evOf(FT)) else "");
        try field(s, "enum", if (kd == .enumeration) comptime common.shortName(common.Child(FT)) else "");
        try s.endObject();
    }
    try s.endArray();
    try field(s, "pos_string", comptime calls.hasPos(c, .string));
    try field(s, "batchable", comptime batch.batchable(c));
    try field(s, "result_op", comptime batch.resultOp(c));
    try field(s, "slot", if (comptime batch.resultOp(c)) comptime batch.slotWords(batch.resOf(c)) else 0);
    try field(s, "opts", if (comptime calls.hasOpts(c)) comptime common.shortName(c.Options) else "");
    try field(s, "result", switch (c.Result) {
        void => "none",
        []const u8 => "text",
        i64 => "int",
        f64 => "float",
        bool => "boolean",
        else => @compileError("api-gen: no result kind"),
    });
    try s.endObject();
}

/// The type of an option field in Zig, for bindings/langs.json.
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
