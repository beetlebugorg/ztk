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
    inline for (common.enums) |E| try enumOf(&s, E);
    try s.endArray();

    try s.objectField("kinds");
    try s.beginArray();
    inline for (api.kinds) |k| try kindOf(g, &s, k);
    try s.endArray();

    try s.objectField("groups");
    try s.beginArray();
    inline for (api.call_groups) |G| try groupOf(g, &s, G);
    try s.endArray();

    try s.objectField("ops");
    try s.beginArray();
    inline for (batch.ops) |op| {
        try s.beginObject();
        try field(&s, "name", op.name);
        try field(&s, "result", @tagName(op.res));
        try field(&s, "old", op.old);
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
    try s.endObject();
}

fn kindOf(g: *Gen, s: *S, comptime k: type) !void {
    const kn = comptime common.kindName(k);
    try s.beginObject();
    try field(s, "name", kn);
    try field(s, "class", k.class);
    try doc(s, g.docs.get("{s}", .{kn}));
    try s.objectField("options");
    try s.beginArray();
    inline for (@typeInfo(k.Options).@"struct".field_names) |n| {
        const FT = @FieldType(k.Options, n);
        const f = comptime common.fieldOf(FT);
        try s.beginObject();
        try field(s, "name", n);
        try field(s, "tk", comptime common.tkName(n));
        try field(s, "field", @tagName(f));
        try field(s, "ev", if (f == .callback) comptime common.evSnake(FT) else "");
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
        try field(s, "ret", @tagName(comptime common.retOf(common.Payload(f))));
        try s.endObject();
    }
    try s.endArray();
    try s.endObject();
}

fn groupOf(g: *Gen, s: *S, comptime G: type) !void {
    try s.beginObject();
    try field(s, "name", G.name);
    try field(s, "doc", G.doc);
    try s.objectField("opts");
    try s.beginArray();
    inline for (comptime calls.optionTypes(G)) |O| {
        try s.beginObject();
        try field(s, "name", comptime common.shortName(O));
        try doc(s, g.docs.get("types.{s}", .{comptime common.shortName(O)}));
        try s.objectField("fields");
        try s.beginArray();
        const R = calls.Rest(O);
        inline for (@typeInfo(R).@"struct".field_names) |n| {
            try s.beginObject();
            try field(s, "name", n);
            try field(s, "kind", @tagName(comptime calls.kindOf(@FieldType(R, n))));
            try s.endObject();
        }
        try s.endArray();
        try s.endObject();
    }
    try s.endArray();
    try s.objectField("calls");
    try s.beginArray();
    inline for (G.calls) |c| {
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
            try s.endObject();
        }
        try s.endArray();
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
    try s.endArray();
    try s.endObject();
}
