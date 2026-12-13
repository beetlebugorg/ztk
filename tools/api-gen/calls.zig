//! The calls of api.calls (src/api/calls.zig) in each language: the
//! calls that are not options of a kind, such as `pack`, `bind`, `winfo
//! width`, and `ztk::toast`. Each group of calls is one file in each
//! language: the C structs of the options and the C functions
//! (bindings/c/ztk/GROUP.h), the Zig glue that turns a struct into option
//! pairs and runs the Tk command (bindings/c/abi/GROUP.zig), and the Go
//! and Rust types and the methods on Widget, or on the UI for a call on
//! the app, that call the C function (bindings/go/GROUP_gen.go,
//! bindings/rust/src/calls/GROUP.rs).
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
fn Rest(comptime O: type) type {
    const info = @typeInfo(O).@"struct";
    const n = positionalOf(O);
    return @Struct(.auto, null, info.field_names[n..], info.field_types[n..], info.field_attrs[n..]);
}

/// The positional fields of a call.
pub fn posNames(comptime c: type) []const [:0]const u8 {
    return if (c.Options == void) &.{} else @typeInfo(c.Options).@"struct".field_names[0..c.positional];
}

fn posKind(comptime c: type, comptime n: []const u8) Kind {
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
fn optionTypes(comptime G: type) []const type {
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
fn groupHas(comptime G: type, comptime k: Kind) bool {
    inline for (G.calls) |c| {
        inline for (comptime posNames(c)) |n| if (posKind(c, n) == k) return true;
    }
    inline for (comptime optionTypes(G)) |O| if (hasKind(O, k)) return true;
    return false;
}

fn hasKind(comptime O: type, comptime k: Kind) bool {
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
    try base(try g.file("c/abi/words.zig", .{}));
    const m = try g.file("rust/src/calls/mod.rs", .{});
    try m.writeAll(
        \\// Code generated by tools/api-gen.zig. DO NOT EDIT.
        \\// Copyright (c) 2026 Jeremy Collins
        \\// SPDX-License-Identifier: BSD-2-Clause
        \\
        \\//! The calls that are not options of a kind: one module for each group.
        \\
    );
    inline for (groups) |G| try m.print("mod {s};\n", .{G.name});
    try m.writeByte('\n');
    inline for (groups) |G| {
        if (comptime optionTypes(G).len > 0) try m.print("pub use {s}::*;\n", .{G.name});
    }
    inline for (groups) |G| {
        try header(g, try g.file("c/ztk/{s}.h", .{G.name}), G);
        try glue(try g.file("c/abi/{s}.zig", .{G.name}), G);
        try goFile(g, try g.file("go/{s}_gen.go", .{G.name}), G);
        try rustFile(g, try g.file("rust/src/calls/{s}.rs", .{G.name}), G);
    }
}

fn header(g: *Gen, w: *Writer, comptime G: type) !void {
    @setEvalBranchQuota(400_000);
    var up: [32]u8 = undefined;
    const guard = std.ascii.upperString(&up, G.name);
    try w.writeAll("/* Code generated by tools/api-gen.zig. DO NOT EDIT.\n * Copyright (c) 2026 Jeremy Collins\n * SPDX-License-Identifier: BSD-2-Clause */\n\n");
    try cComment(w, G.doc ++ " A field of an options struct is set when it is a string that is not NULL, a widget that is not 0, or when its flag set_NAME is true.");
    try w.print("#ifndef ZTK_{s}_H\n#define ZTK_{s}_H\n#include \"core.h\"\n#ifdef __cplusplus\nextern \"C\" {{\n#endif\n", .{ guard, guard });
    inline for (comptime optionTypes(G)) |O| {
        try w.writeByte('\n');
        try cComment(w, g.docs.get("types.{s}", .{comptime shortName(O)}));
        try w.writeAll("typedef struct {\n");
        inline for (@typeInfo(Rest(O)).@"struct".field_names) |n| {
            switch (comptime kindOf(@FieldType(Rest(O), n))) {
                .string => try w.print("    const char *{s};\n", .{n}),
                .int => try w.print("    bool set_{s};\n    int64_t {s};\n", .{ n, n }),
                .float => try w.print("    bool set_{s};\n    double {s};\n", .{ n, n }),
                .boolean => try w.print("    bool set_{s};\n    bool {s};\n", .{ n, n }),
                .enumeration => try w.print("    bool set_{s};\n    int {s};\n", .{ n, n }),
                .widget => try w.print("    ztk_widget {s};\n", .{n}),
                .callback => unreachable,
            }
        }
        try w.print("}} ztk_{s}_options;\n", .{comptime cTypeName(O)});
    }
    inline for (G.calls) |c| {
        try w.writeByte('\n');
        try cComment(w, c.doc);
        if (c.deprecated.len > 0) try w.print("ZTK_DEPRECATED(\"use ztk_{s}\") ", .{c.deprecated});
        try cProto(w, c, c.name);
        try w.writeAll(";\n");
        inline for (c.old) |o| {
            try w.print("/* The old name of ztk_{s}, for one release. */\nZTK_DEPRECATED(\"use ztk_{s}\") ", .{ c.name, c.name });
            try cProto(w, c, o);
            try w.writeAll(";\n");
        }
    }
    try w.writeAll("\n#ifdef __cplusplus\n}\n#endif\n#endif\n");
}

/// The C prototype of the call `c` with the name `name`, with no `;`.
fn cProto(w: *Writer, comptime c: type, comptime name: []const u8) !void {
    try w.print("int ztk_{s}(ztk_ui *ui", .{name});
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
    try w.writeAll(switch (c.Result) {
        void => "",
        []const u8 => ", const char **out, size_t *out_len",
        i64 => ", int64_t *out",
        f64 => ", double *out",
        bool => ", bool *out",
        else => @compileError("api-gen: no C result"),
    });
    try w.writeByte(')');
}

fn cComment(w: *Writer, text: ?[]const u8) !void {
    const t = text orelse return;
    var lines = std.mem.splitScalar(u8, t, '\n');
    var first = true;
    while (lines.next()) |line| {
        // Breaks a long line at the last space before 76 columns.
        var rest = line;
        while (true) {
            var cut = rest.len;
            if (rest.len > 74) cut = std.mem.lastIndexOfScalar(u8, rest[0..74], ' ') orelse rest.len;
            try w.writeAll(if (first) "/*" else " *");
            first = false;
            if (cut > 0) try w.print(" {s}", .{rest[0..cut]});
            rest = if (cut < rest.len) rest[cut + 1 ..] else "";
            if (rest.len == 0) break;
            try w.writeByte('\n');
        }
        if (lines.peek() == null) try w.writeAll(" */");
        try w.writeByte('\n');
    }
}

/// The first field of a pad for its second field: "padx" for "padx_right".
fn padBase(comptime n: []const u8) ?[]const u8 {
    return api.Widget.padBase(n);
}

fn base(w: *Writer) !void {
    try w.writeAll(
        \\// Code generated by tools/api-gen.zig. DO NOT EDIT.
        \\// Copyright (c) 2026 Jeremy Collins
        \\// SPDX-License-Identifier: BSD-2-Clause
        \\
        \\//! The words of a call of the C ABI (bindings/c/abi/GROUP.zig): the head,
        \\//! the path, the index, the arguments, and the option pairs.
        \\
        \\const std = @import("std");
        \\const ztk = @import("ztk");
        \\const Ui = ztk.abi.Ui;
        \\const Value = ztk.abi.Value;
        \\
        \\pub const Words = struct {
        \\    buf: [64]Value = undefined,
        \\    n: usize = 0,
        \\
        \\    pub fn add(ws: *Words, v: Value) ztk.abi.Error!void {
        \\        if (ws.n == ws.buf.len) return error.OutOfMemory;
        \\        ws.buf[ws.n] = v;
        \\        ws.n += 1;
        \\    }
        \\
        \\    pub fn pair(ws: *Words, name: []const u8, v: Value) ztk.abi.Error!void {
        \\        try ws.add(.{ .str = name });
        \\        try ws.add(v);
        \\    }
        \\
        \\    pub fn items(ws: *const Words) []const Value {
        \\        return ws.buf[0..ws.n];
        \\    }
        \\};
        \\
        \\/// A string of the caller as a word, in the heap of the interpreter: a
        \\/// command can keep a word, as `set` keeps a value in a variable, and
        \\/// the memory of the caller goes away when the call returns.
        \\pub fn own(ui: *Ui, s: [*:0]const u8) ztk.abi.Error!Value {
        \\    return .{ .str = try ui.app.it.alloc().dupe(u8, std.mem.span(s)) };
        \\}
        \\
        \\/// The path of the widget of the handle `h`.
        \\pub fn path(ui: *Ui, h: u64) ztk.abi.Error!Value {
        \\    return .{ .str = (try ui.widget(h)).path };
        \\}
        \\
        \\/// The pad of two values of Tk: "a b".
        \\pub fn pad(ui: *Ui, a: i64, b: i64) ztk.abi.Error!Value {
        \\    return .{ .str = try std.fmt.allocPrint(ui.app.it.alloc(), "{d} {d}", .{ a, b }) };
        \\}
        \\
    );
}

fn glue(w: *Writer, comptime G: type) !void {
    @setEvalBranchQuota(400_000);
    try w.print(
        \\// Code generated by tools/api-gen.zig. DO NOT EDIT.
        \\// Copyright (c) 2026 Jeremy Collins
        \\// SPDX-License-Identifier: BSD-2-Clause
        \\
        \\//! The C functions of bindings/c/ztk/{s}.h.
        \\
        \\const std = @import("std");
        \\const ztk = @import("ztk");
        \\const root = @import("../abi_gen.zig");
        \\const words = @import("words.zig");
        \\const Ui = ztk.abi.Ui;
        \\const Words = words.Words;
        \\
    , .{G.name});
    try w.writeAll("const path = words.path;\nconst pad = words.pad;\nconst tag = root.tag;\n");
    // The structs of the options of the other groups that a call uses.
    inline for (G.calls) |c| {
        if (comptime hasOpts(c) and !std.mem.eql(u8, ownerOf(c.Options), G.name))
            try w.print("const ztk_{s}_options = @import(\"{s}.zig\").ztk_{s}_options;\nconst {s}Pairs = @import(\"{s}.zig\").{s}Pairs;\n", .{ comptime cTypeName(c.Options), comptime ownerOf(c.Options), comptime cTypeName(c.Options), comptime cTypeName(c.Options), comptime ownerOf(c.Options), comptime cTypeName(c.Options) });
    }
    inline for (comptime optionTypes(G)) |O| {
        const cn = comptime cTypeName(O);
        try w.print("\npub const ztk_{s}_options = extern struct {{\n", .{cn});
        inline for (@typeInfo(Rest(O)).@"struct".field_names) |n| {
            switch (comptime kindOf(@FieldType(Rest(O), n))) {
                .string => try w.print("    {s}: ?[*:0]const u8 = null,\n", .{n}),
                .int => try w.print("    set_{s}: bool = false,\n    {s}: i64 = 0,\n", .{ n, n }),
                .float => try w.print("    set_{s}: bool = false,\n    {s}: f64 = 0,\n", .{ n, n }),
                .boolean => try w.print("    set_{s}: bool = false,\n    {s}: bool = false,\n", .{ n, n }),
                .enumeration => try w.print("    set_{s}: bool = false,\n    {s}: c_int = 0,\n", .{ n, n }),
                .widget => try w.print("    {s}: u64 = 0,\n", .{n}),
                .callback => unreachable,
            }
        }
        try w.print("}};\n\npub fn {s}Pairs(ui: *Ui, o: *const ztk_{s}_options, ws: *Words) ztk.abi.Error!void {{\n", .{ cn, cn });
        if (comptime !hasWidget(O) and !hasKind(Rest(O), .string)) try w.writeAll("    _ = ui;\n");
        inline for (@typeInfo(Rest(O)).@"struct".field_names) |n| {
            const t = comptime tkName(n);
            if (comptime padBase(n) != null) continue;
            const second = comptime api.Widget.padSecond(Rest(O), n);
            if (second) |s| {
                try w.print("    if (o.set_{s}) {{\n        try ws.pair(\"-{s}\", try pad(ui, o.{s}, o.{s}));\n    }} else ", .{ s, t, n, s });
            } else try w.writeAll("    ");
            switch (comptime kindOf(@FieldType(Rest(O), n))) {
                .string => try w.print("if (o.{s}) |s| try ws.pair(\"-{s}\", try words.own(ui, s));\n", .{ n, t }),
                .int => try w.print("if (o.set_{s}) try ws.pair(\"-{s}\", .{{ .int = o.{s} }});\n", .{ n, t, n }),
                .float => try w.print("if (o.set_{s}) try ws.pair(\"-{s}\", .{{ .double = o.{s} }});\n", .{ n, t, n }),
                .boolean => try w.print("if (o.set_{s}) try ws.pair(\"-{s}\", .{{ .int = @intFromBool(o.{s}) }});\n", .{ n, t, n }),
                .enumeration => try w.print("if (o.set_{s}) try ws.pair(\"-{s}\", .{{ .str = try tag(ztk.{s}, o.{s}) }});\n", .{ n, t, comptime shortName(Child(@FieldType(Rest(O), n))), n }),
                .widget => try w.print("if (o.{s} != 0) try ws.pair(\"-{s}\", try path(ui, o.{s}));\n", .{ n, t, n }),
                .callback => unreachable,
            }
        }
        try w.writeAll("}\n");
    }
    inline for (G.calls) |c| {
        // The parameters, in the export and in its run function.
        var pb: [512]u8 = undefined;
        var pw: Writer = .fixed(&pb);
        var ab: [256]u8 = undefined;
        var aw: Writer = .fixed(&ab);
        if (onWidget(c)) {
            try pw.writeAll(", w: u64");
            try aw.writeAll(", w");
        }
        if (c.index) {
            try pw.writeAll(", index: i64");
            try aw.writeAll(", index");
        }
        inline for (comptime posNames(c)) |n| {
            const FT = @FieldType(c.Options, n);
            switch (comptime kindOf(FT)) {
                .string => try pw.print(", {s}: [*:0]const u8", .{n}),
                .int => try pw.print(", {s}: i64", .{n}),
                .float => try pw.print(", {s}: f64", .{n}),
                .boolean => try pw.print(", {s}: bool", .{n}),
                .widget => try pw.print(", {s}: u64", .{n}),
                .enumeration => try pw.print(", {s}: c_int", .{n}),
                .callback => try pw.print(", {s}: Ui.{s}Callback, {s}_data: ?*anyopaque", .{ n, comptime common.evPrefix(FT), n }),
            }
            try aw.print(", {s}", .{n});
            if (comptime kindOf(FT) == .callback) try aw.print(", {s}_data", .{n});
        }
        if (comptime hasOpts(c)) {
            try pw.print(", o: *const ztk_{s}_options", .{comptime cTypeName(c.Options)});
            try aw.writeAll(", o");
        }
        const p = pw.buffered();
        const a = aw.buffered();
        switch (c.Result) {
            void => try w.print("\nexport fn ztk_{s}(ui: *Ui{s}) c_int {{\n    {s}Run(ui{s}) catch |e| return ui.fail(e);\n    return 0;\n}}\n", .{ c.name, p, c.name, a }),
            []const u8 => try w.print("\nexport fn ztk_{s}(ui: *Ui{s}, out: *[*]const u8, out_len: *usize) c_int {{\n    const r = {s}Run(ui{s}) catch |e| return ui.fail(e);\n    out.* = r.ptr;\n    out_len.* = r.len;\n    return 0;\n}}\n", .{ c.name, p, c.name, a }),
            i64 => try w.print("\nexport fn ztk_{s}(ui: *Ui{s}, out: *i64) c_int {{\n    out.* = {s}Run(ui{s}) catch |e| return ui.fail(e);\n    return 0;\n}}\n", .{ c.name, p, c.name, a }),
            f64 => try w.print("\nexport fn ztk_{s}(ui: *Ui{s}, out: *f64) c_int {{\n    out.* = {s}Run(ui{s}) catch |e| return ui.fail(e);\n    return 0;\n}}\n", .{ c.name, p, c.name, a }),
            bool => try w.print("\nexport fn ztk_{s}(ui: *Ui{s}, out: *bool) c_int {{\n    out.* = {s}Run(ui{s}) catch |e| return ui.fail(e);\n    return 0;\n}}\n", .{ c.name, p, c.name, a }),
            else => unreachable,
        }
        inline for (c.old) |o| try w.print("\ncomptime {{\n    @export(&ztk_{s}, .{{ .name = \"ztk_{s}\" }});\n}}\n", .{ c.name, o });
        try w.print("\nfn {s}Run(ui: *Ui{s}) ztk.abi.Error!{s} {{\n", .{ c.name, p, comptime zigResult(c.Result) });
        // A call with a typed core function runs it through the adapter
        // (src/api/adapt.zig), with no words of Tcl.
        if (comptime @TypeOf(c.f) != @TypeOf(null)) {
            if (comptime !onWidget(c) or c.Result != void or posNames(c).len != 0 or !hasOpts(c)) @compileError(c.name ++ ": ztkCall needs a widget and options");
            try w.print("    return ztk.abi.adapt.ztkCall(ztk.api.call_decls.{s}).run(ui, w, o);\n}}\n", .{c.name});
            continue;
        }
        // A precompiled path (src/abi_fast.zig) runs first when it has one.
        if (comptime onWidget(c) and @hasDecl(common.abi_fast, c.name)) {
            try w.print("    if (try ztk.abi.fast.{s}(ui, w", .{c.name});
            inline for (comptime posNames(c)) |n| try w.print(", {s}", .{n});
            if (comptime hasOpts(c)) try w.writeAll(", o");
            try w.writeAll(if (c.Result == void) ")) return;\n" else ")) |r| return r;\n");
        }
        try w.writeAll("    var out: Words = .{};\n");
        comptime var has_w = !onWidget(c);
        // A word `$1` of the head is the first positional field, a string.
        comptime var skip = 0;
        inline for (c.head) |hw| {
            if (comptime std.mem.eql(u8, hw, "$w")) {
                has_w = true;
                try w.writeAll("    try out.add(try path(ui, w));\n");
            } else if (comptime std.mem.eql(u8, hw, "$1")) {
                if (comptime posKind(c, posNames(c)[0]) != .string) @compileError(c.name ++ ": $1 needs a string");
                skip = 1;
                try w.print("    try out.add(try words.own(ui, {s}));\n", .{posNames(c)[0]});
            } else try w.print("    try out.add(.{{ .str = \"{s}\" }});\n", .{hw});
        }
        if (!has_w) try w.writeAll("    try out.add(try path(ui, w));\n");
        if (c.index) try w.writeAll("    try out.add(.{ .int = index });\n");
        inline for (comptime posNames(c)[skip..]) |n| {
            const FT = @FieldType(c.Options, n);
            switch (comptime kindOf(FT)) {
                .string => try w.print("    try out.add(try words.own(ui, {s}));\n", .{n}),
                .int => try w.print("    try out.add(.{{ .int = {s} }});\n", .{n}),
                .float => try w.print("    try out.add(.{{ .double = {s} }});\n", .{n}),
                .boolean => try w.print("    try out.add(.{{ .int = @intFromBool({s}) }});\n", .{n}),
                .widget => try w.print("    try out.add(try path(ui, {s}));\n", .{n}),
                .enumeration => try w.print("    try out.add(.{{ .str = @tagName(std.enums.fromInt(ztk.{s}, {s}) orelse return error.BadArgument) }});\n", .{ comptime shortName(Child(FT)), n }),
                .callback => if (c.once)
                    try w.print("    try out.add(try ui.callbackOnceOf(ztk.{s}, {s}, {s}_data, {s}));\n", .{ comptime common.evType(FT), n, n, if (comptime onWidget(c)) "w" else "0" })
                else
                    try w.print("    try out.add(try ui.callbackOf(ztk.{s}, {s}, {s}_data, {s}));\n", .{ comptime common.evType(FT), n, n, if (comptime onWidget(c)) "w" else "0" }),
            }
        }
        if (comptime hasOpts(c)) try w.print("    try {s}Pairs(ui, o, &out);\n", .{comptime cTypeName(c.Options)});
        // A call of the command of the widget itself ($w first) runs it
        // from the handle, with no lookup of the command (Ui.runWidget).
        if (comptime onWidget(c) and c.head.len > 0 and std.mem.eql(u8, c.head[0], "$w")) try w.writeAll(switch (c.Result) {
            void => "    try ui.runWidget(w, out.items());\n}\n",
            []const u8 => "    return ui.runWidgetText(w, out.items());\n}\n",
            i64 => "    return root.parseInt(try ui.runWidgetText(w, out.items()));\n}\n",
            f64 => "    return root.parseFloat(try ui.runWidgetText(w, out.items()));\n}\n",
            bool => "    return ztk.abi.parseBool(try ui.runWidgetText(w, out.items())) orelse error.Refused;\n}\n",
            else => unreachable,
        }) else try w.writeAll(switch (c.Result) {
            void => "    try ui.run(out.items());\n}\n",
            []const u8 => "    return ui.runText(out.items());\n}\n",
            i64 => "    return root.parseInt(try ui.runText(out.items()));\n}\n",
            f64 => "    return root.parseFloat(try ui.runText(out.items()));\n}\n",
            bool => "    return ztk.abi.parseBool(try ui.runText(out.items())) orelse error.Refused;\n}\n",
            else => unreachable,
        });
    }
}

fn zigResult(comptime R: type) []const u8 {
    return switch (R) {
        void => "void",
        []const u8 => "[]const u8",
        i64 => "i64",
        f64 => "f64",
        bool => "bool",
        else => @compileError("api-gen: no result"),
    };
}

fn hasWidget(comptime O: type) bool {
    if (hasKind(O, .widget)) return true;
    // A pad needs the Ui for its text.
    inline for (@typeInfo(Rest(O)).@"struct".field_names) |n| {
        if (api.Widget.padSecond(Rest(O), n) != null) return true;
    }
    return false;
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

fn rustFile(g: *Gen, w: *Writer, comptime G: type) !void {
    @setEvalBranchQuota(400_000);
    try w.writeAll("// Code generated by tools/api-gen.zig. DO NOT EDIT.\n// Copyright (c) 2026 Jeremy Collins\n// SPDX-License-Identifier: BSD-2-Clause\n\n");
    try common.comment(w, G.doc, "", "//! ");
    try w.writeAll("\nuse crate::abi_gen::*;\nuse crate::*;\nuse std::ffi::{");
    if (comptime groupHas(G, .string)) try w.writeAll("c_char, ");
    try w.writeAll("c_int");
    if (comptime groupHas(G, .callback)) try w.writeAll(", c_void");
    try w.writeAll("};\n");
    inline for (comptime optionTypes(G)) |O| {
        const T = comptime shortName(O);
        const info = @typeInfo(Rest(O)).@"struct";
        try w.writeByte('\n');
        if (g.docs.get("types.{s}", .{T})) |d| try common.comment(w, d, "", "/// ") else try w.print("/// The options of a call.\n", .{});
        try w.writeAll("/// A `None` field keeps its value.\n");
        try w.print("#[derive(Default, Clone, Debug)]\npub struct {s} {{\n", .{T});
        inline for (info.field_names, info.field_types) |n, FT| {
            try w.print("    pub {s}: ", .{comptime rid(n)});
            try w.writeAll(switch (comptime kindOf(FT)) {
                .string => "Option<String>,\n",
                .int => "Option<i32>,\n",
                .float => "Option<f64>,\n",
                .boolean => "Option<bool>,\n",
                .enumeration => "Option<" ++ comptime shortName(Child(FT)) ++ ">,\n",
                .widget => "Option<Widget>,\n",
                .callback => unreachable,
            });
        }
        try w.print("}}\n\n#[repr(C)]\npub(crate) struct C{s} {{\n", .{T});
        inline for (info.field_names, info.field_types) |n, FT| {
            switch (comptime kindOf(FT)) {
                .string => try w.print("    {s}: *const c_char,\n", .{comptime rid(n)}),
                .int => try w.print("    set_{s}: bool,\n    {s}: i64,\n", .{ n, comptime rid(n) }),
                .float => try w.print("    set_{s}: bool,\n    {s}: f64,\n", .{ n, comptime rid(n) }),
                .boolean => try w.print("    set_{s}: bool,\n    {s}: bool,\n", .{ n, comptime rid(n) }),
                .enumeration => try w.print("    set_{s}: bool,\n    {s}: c_int,\n", .{ n, comptime rid(n) }),
                .widget => try w.print("    {s}: u64,\n", .{comptime rid(n)}),
                .callback => unreachable,
            }
        }
        try w.print("}}\n\nimpl {s} {{\n    pub(crate) fn c(&self, u: *mut ZtkUi, keep: &mut Keep) -> Result<C{s}> {{\n", .{ T, T });
        if (comptime !hasKind(O, .widget)) try w.writeAll("        let _ = u;\n");
        if (comptime !hasKind(O, .string)) try w.writeAll("        let _ = keep;\n");
        try w.print("        Ok(C{s} {{\n", .{T});
        inline for (info.field_names, info.field_types) |n, FT| {
            switch (comptime kindOf(FT)) {
                .string => try w.print("            {s}: keep.opt(&self.{s}),\n", .{ comptime rid(n), comptime rid(n) }),
                .int => try w.print("            set_{s}: self.{s}.is_some(),\n            {s}: self.{s}.map_or(0, i64::from),\n", .{ n, comptime rid(n), comptime rid(n), comptime rid(n) }),
                .float => try w.print("            set_{s}: self.{s}.is_some(),\n            {s}: self.{s}.unwrap_or(0.0),\n", .{ n, comptime rid(n), comptime rid(n), comptime rid(n) }),
                .boolean => try w.print("            set_{s}: self.{s}.is_some(),\n            {s}: self.{s}.unwrap_or(false),\n", .{ n, comptime rid(n), comptime rid(n), comptime rid(n) }),
                .enumeration => try w.print("            set_{s}: self.{s}.is_some(),\n            {s}: self.{s}.map_or(0, |v| v.c()),\n", .{ n, comptime rid(n), comptime rid(n), comptime rid(n) }),
                .widget => try w.print("            {s}: match &self.{s} {{\n                Some(w) => handle(u, w)?,\n                None => 0,\n            }},\n", .{ comptime rid(n), comptime rid(n) }),
                .callback => unreachable,
            }
        }
        try w.writeAll("        })\n    }\n}\n");
    }
    inline for (.{ api.CallTarget.widget, api.CallTarget.ui }) |target| {
        comptime var any = false;
        inline for (G.calls) |c| any = any or c.target == target;
        if (any) {
            try w.writeAll(if (target == .widget) "\nimpl Widget {\n" else "\nimpl Ztk {\n");
            comptime var first = true;
            inline for (G.calls) |c| {
                if (c.target != target) continue;
                if (!first) try w.writeByte('\n');
                first = false;
                try rustMethod(w, c);
                inline for (c.old) |o| {
                    try w.print("\n    /// The old name of `{s}`, for one release.\n    #[deprecated(note = \"use {s}\")]\n", .{ c.name, c.name });
                    try rustSig(w, c, o);
                    try w.print("        self.{s}(", .{c.name});
                    try argList(w, c);
                    try w.writeAll(")\n    }\n");
                }
            }
            try w.writeAll("}\n");
        }
    }
    try w.writeAll("\nextern \"C\" {\n");
    inline for (G.calls) |c| {
        try w.print("    fn ztk_{s}(ui: *mut ZtkUi", .{c.name});
        if (onWidget(c)) try w.writeAll(", w: u64");
        if (c.index) try w.writeAll(", index: i64");
        inline for (comptime posNames(c)) |n| {
            const FT = @FieldType(c.Options, n);
            switch (comptime kindOf(FT)) {
                .string => try w.print(", {s}: *const c_char", .{n}),
                .int => try w.print(", {s}: i64", .{n}),
                .float => try w.print(", {s}: f64", .{n}),
                .boolean => try w.print(", {s}: bool", .{n}),
                .widget => try w.print(", {s}: u64", .{n}),
                .enumeration => try w.print(", {s}: c_int", .{n}),
                .callback => try w.print(", {s}: C{s}Callback, {s}_data: *mut c_void", .{ n, comptime common.evPrefix(FT), n }),
            }
        }
        if (comptime hasOpts(c)) try w.print(", o: *const C{s}", .{comptime shortName(c.Options)});
        try w.writeAll(switch (c.Result) {
            void => "",
            []const u8 => ", out: *mut *const u8, out_len: *mut usize",
            i64 => ", out: *mut i64",
            f64 => ", out: *mut f64",
            bool => ", out: *mut bool",
            else => unreachable,
        });
        try w.writeAll(") -> c_int;\n");
    }
    try w.writeAll("}\n");
}

/// The Rust signature of the call `c` with the name `name`, to its `{`.
fn rustSig(w: *Writer, comptime c: type, comptime name: []const u8) !void {
    try w.print("    pub fn {s}(&self", .{name});
    if (c.index) try w.writeAll(", index: i32");
    inline for (comptime posNames(c)) |n| {
        const FT = @FieldType(c.Options, n);
        switch (comptime kindOf(FT)) {
            .string => try w.print(", {s}: &str", .{n}),
            .int => try w.print(", {s}: i32", .{n}),
            .float => try w.print(", {s}: f64", .{n}),
            .boolean => try w.print(", {s}: bool", .{n}),
            .widget => try w.print(", {s}: &Widget", .{n}),
            .enumeration => try w.print(", {s}: {s}", .{ n, comptime shortName(Child(FT)) }),
            .callback => try w.print(", {s}: {s}Command", .{ n, comptime common.evPrefix(FT) }),
        }
    }
    if (comptime hasOpts(c)) try w.print(", o: {s}", .{comptime shortName(c.Options)});
    try w.writeAll(switch (c.Result) {
        void => ") -> Result<()> {\n",
        []const u8 => ") -> Result<String> {\n",
        i64 => ") -> Result<i64> {\n",
        f64 => ") -> Result<f64> {\n",
        bool => ") -> Result<bool> {\n",
        else => unreachable,
    });
}

fn rustMethod(w: *Writer, comptime c: type) !void {
    try w.print("    /// {s}\n", .{c.doc});
    if (c.deprecated.len > 0) try w.print("    #[deprecated(note = \"use {s}\")]\n", .{c.deprecated});
    try rustSig(w, c, c.name);
    if (onWidget(c))
        try w.writeAll("        let u = ui(self);\n        let h = handle(u, self)?;\n")
    else
        try w.writeAll("        let u = ui_of(self.interp);\n");
    if (comptime hasOpts(c) or hasPos(c, .string)) try w.writeAll("        let mut keep = Keep::new();\n");
    inline for (comptime posNames(c)) |n| {
        const FT = @FieldType(c.Options, n);
        switch (comptime kindOf(FT)) {
            .string => try w.print("        let {s} = keep.arg({s});\n", .{ n, n }),
            .int, .float, .boolean, .enumeration => {},
            .widget => try w.print("        let {s} = handle(u, {s})?;\n", .{ n, n }),
            .callback => try w.print("        let ({s}, {s}_data) = {s}callback(self.interp, {s});\n", .{ n, n, comptime common.evSnake(FT), n }),
        }
    }
    if (comptime hasOpts(c)) try w.writeAll("        let c = o.c(u, &mut keep)?;\n");
    try w.writeAll(switch (c.Result) {
        void => "",
        []const u8 => "        let mut out: *const u8 = std::ptr::null();\n        let mut n = 0usize;\n",
        i64 => "        let mut out = 0i64;\n",
        f64 => "        let mut out = 0f64;\n",
        bool => "        let mut out = false;\n",
        else => unreachable,
    });
    try w.print("        check(u, unsafe {{ ztk_{s}(u", .{c.name});
    if (onWidget(c)) try w.writeAll(", h");
    if (c.index) try w.writeAll(", i64::from(index)");
    inline for (comptime posNames(c)) |n| {
        switch (comptime posKind(c, n)) {
            .string => try w.print(", {s}", .{n}),
            .int => try w.print(", i64::from({s})", .{n}),
            .float, .boolean, .widget => try w.print(", {s}", .{n}),
            .enumeration => try w.print(", {s}.c()", .{n}),
            .callback => try w.print(", {s}, {s}_data", .{ n, n }),
        }
    }
    if (comptime hasOpts(c)) try w.writeAll(", &c");
    try w.writeAll(switch (c.Result) {
        void => ") })\n    }\n",
        []const u8 => ", &mut out, &mut n) })?;\n        Ok(String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(out, n) }).into_owned())\n    }\n",
        i64, f64, bool => ", &mut out) })?;\n        Ok(out)\n    }\n",
        else => unreachable,
    });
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
fn rid(comptime n: []const u8) []const u8 {
    const words = [_][]const u8{ "as", "async", "await", "box", "break", "const", "continue", "crate", "dyn", "else", "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "override", "priv", "pub", "ref", "return", "static", "struct", "super", "trait", "true", "type", "typeof", "unsafe", "use", "where", "while", "yield", "abstract", "become", "do", "final", "macro", "unsized", "virtual", "try", "gen" };
    inline for (words) |k| {
        if (comptime std.mem.eql(u8, n, k)) return "r#" ++ n;
    }
    return n;
}
