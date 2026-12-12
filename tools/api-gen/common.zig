//! The shared part of api-gen: the kinds and their types, the names in
//! each language, and the doc comments of src/api/, which each language
//! gets as its own comments.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
pub const api = @import("ztk").api;
pub const Writer = std.Io.Writer;

pub const Field = enum { string, int, float, boolean, enumeration, callback, variable, a11y };

/// The event of a callback field (src/api/event.zig).
pub const Ev = enum { press, scroll, view, data, validate, event };

pub fn evOf(comptime FT: type) Ev {
    return switch (Child(FT).Of) {
        api.Press => .press,
        api.Scroll => .scroll,
        api.View => .view,
        // An Action is a Data with the field %a: one type in each language.
        api.Data, api.Action => .data,
        api.Validate => .validate,
        api.Event => .event,
        else => @compileError("api-gen: no event " ++ @typeName(Child(FT).Of)),
    };
}

/// The name of the event of a callback field in a type name: "" for a
/// press, "Scroll", "Data", or "Validate".
pub fn evPrefix(comptime FT: type) []const u8 {
    return switch (evOf(FT)) {
        .press => "",
        .scroll => "Scroll",
        .view => "View",
        .data => "Data",
        .validate => "Validate",
        .event => "Event",
    };
}

/// The type of the event of a callback field: "Press", "Scroll", ...
pub fn evType(comptime FT: type) []const u8 {
    if (Child(FT).Of == api.Action) return "Action";
    return switch (evOf(FT)) {
        .press => "Press",
        .scroll => "Scroll",
        .view => "View",
        .data => "Data",
        .validate => "Validate",
        .event => "Event",
    };
}

/// The same name, in lower case and with `_`: "", "scroll_", ...
pub fn evSnake(comptime FT: type) []const u8 {
    return switch (evOf(FT)) {
        .press => "",
        .scroll => "scroll_",
        .view => "view_",
        .data => "data_",
        .validate => "validate_",
        .event => "event_",
    };
}

pub fn Child(comptime FT: type) type {
    return switch (@typeInfo(FT)) {
        .optional => |o| o.child,
        else => FT,
    };
}

pub fn fieldOf(comptime FT: type) Field {
    if (FT == api.A11y) return .a11y;
    const T = Child(FT);
    return switch (@typeInfo(T)) {
        .int => .int,
        .float => .float,
        .bool => .boolean,
        .@"enum" => .enumeration,
        .pointer => .string,
        else => if (@typeInfo(T) == .@"struct" and @hasDecl(T, "Of"))
            .callback
        else if (@typeInfo(T) == .@"struct" and @hasDecl(T, "is_var"))
            .variable
        else
            @compileError("api-gen: no binding type for " ++ @typeName(T)),
    };
}

/// The type of the value of a `Var` field in Go and in Rust.
pub fn varType(comptime FT: type, comptime go: bool) []const u8 {
    const V = Child(FT).Value;
    return switch (@typeInfo(V)) {
        .bool => "bool",
        .int => if (go) "int" else "i64",
        .float => if (go) "float64" else "f64",
        else => if (go) "string" else "String",
    };
}

/// The enums of the options, in the order of the output.
pub const enums = .{ api.Side, api.Fill, api.BorderMode, api.Anchor, api.Relief, api.State, api.EntryState, api.Justify, api.Orient, api.EditState, api.DrawCap, api.DrawJoin, api.SelectMode, api.Wrap, api.ViewAction, api.ScrollUnit, api.Stretch, api.DocumentChangeKind };

/// "api.ui.Side" → "Side".
pub fn shortName(comptime T: type) []const u8 {
    const full = @typeName(T);
    const dot = comptime std.mem.lastIndexOfScalar(u8, full, '.') orelse return full;
    return full[dot + 1 ..];
}

/// The length of `camel(name)`.
pub fn camelLen(comptime name: []const u8) usize {
    return name.len - std.mem.count(u8, name, "_");
}

/// The name of a class with no namespace: "ttk::notebook" → "notebook".
pub fn baseName(class: []const u8) []const u8 {
    return if (std.mem.lastIndexOfScalar(u8, class, ':')) |i| class[i + 1 ..] else class;
}

/// "wrap_length" → "WrapLength".
pub fn camel(w: *Writer, name: []const u8) !void {
    var up = true;
    for (name) |c| {
        if (c == '_') {
            up = true;
            continue;
        }
        try w.writeByte(if (up) std.ascii.toUpper(c) else c);
        up = false;
    }
}

pub const abi_codes = @import("ztk").abi.codes;
/// The precompiled paths of the C ABI (src/abi_fast.zig).
pub const abi_fast = @import("ztk").abi.fast;

pub const Arg = enum { widget, size, enumeration, options };
pub const Ret = enum { none, widget, size, string, enumeration };
pub const OptField = enum { string, enumeration, int, skip };

pub fn isWidget(comptime T: type) bool {
    return @typeInfo(T) == .pointer and std.mem.endsWith(u8, @typeName(T), "widget.Widget");
}

pub fn argOf(comptime T: type) Arg {
    if (isWidget(T)) return .widget;
    if (T == usize) return .size;
    if (@typeInfo(T) == .@"struct") return .options;
    if (@typeInfo(T) == .@"enum") return .enumeration;
    @compileError("api-gen: no C type for the argument " ++ @typeName(T));
}

pub fn Payload(comptime f: anytype) type {
    const R = @typeInfo(@TypeOf(f)).@"fn".return_type.?;
    return @typeInfo(R).error_union.payload;
}

pub fn retOf(comptime T: type) Ret {
    if (T == void) return .none;
    if (T == usize) return .size;
    if (T == []const u8) return .string;
    if (@typeInfo(T) == .@"enum") return .enumeration;
    if (@typeInfo(T) == .optional and isWidget(@typeInfo(T).optional.child)) return .widget;
    @compileError("api-gen: no C type for the result " ++ @typeName(T));
}

pub fn optFieldOf(comptime FT: type) OptField {
    const T = Child(FT);
    return switch (@typeInfo(T)) {
        .pointer => .string,
        .@"enum" => .enumeration,
        .int => .int,
        else => .skip,
    };
}

/// "pageAt" → "page_at", "TabOptions" → "tab_options".
pub fn snake(w: *Writer, name: []const u8) !void {
    for (name, 0..) |c, i| {
        if (std.ascii.isUpper(c)) {
            if (i > 0) try w.writeByte('_');
            try w.writeByte(std.ascii.toLower(c));
        } else try w.writeByte(c);
    }
}

/// "pageAt" → "page_at", at comptime.
pub fn snakeOf(comptime name: []const u8) []const u8 {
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

/// The C name of a native call of `c_calls`, after `ztk_KIND_`: the third
/// element of its entry, or the snake case of the Zig function.
pub fn cCallName(comptime c: anytype) []const u8 {
    return if (c.len > 2) c[2] else snakeOf(c[0]);
}

/// The old C name of a native call after a rename, kept for one release:
/// the fourth element of its entry.
pub fn cCallOld(comptime c: anytype) ?[]const u8 {
    return if (c.len > 3) c[3] else null;
}

pub fn upperSnake(w: *Writer, name: []const u8) !void {
    for (name, 0..) |c, i| {
        if (std.ascii.isUpper(c) and i > 0 and !std.ascii.isUpper(name[i - 1])) try w.writeByte('_');
        try w.writeByte(std.ascii.toUpper(c));
    }
}

pub fn Params(comptime f: anytype) []const ?type {
    return @typeInfo(@TypeOf(f)).@"fn".param_types;
}

/// The kinds with C calls.
pub fn cKinds() []const type {
    comptime var out: []const type = &.{};
    inline for (api.kinds) |k| {
        if (@hasDecl(k, "c_calls")) out = out ++ .{k};
    }
    return out;
}

/// The options structs and the enums of the C calls of `k`, each once.
pub fn cTypes(comptime k: type) struct { opts: []const type, enums: []const type } {
    comptime var opts: []const type = &.{};
    comptime var es: []const type = &.{};
    inline for (k.c_calls) |c| {
        const f = @field(k.Native, c[0]);
        inline for (comptime Params(f)) |P| {
            if (argOf(P.?) == .enumeration and std.mem.indexOfScalar(type, es, P.?) == null) es = es ++ .{P.?};
            if (argOf(P.?) == .options and std.mem.indexOfScalar(type, opts, P.?) == null) {
                opts = opts ++ .{P.?};
                inline for (@typeInfo(P.?).@"struct".field_names) |n| {
                    const FT = @FieldType(P.?, n);
                    if (optFieldOf(FT) == .enumeration and std.mem.indexOfScalar(type, es, Child(FT)) == null) es = es ++ .{Child(FT)};
                }
            }
        }
        const R = Payload(f);
        if (retOf(R) == .enumeration and std.mem.indexOfScalar(type, es, R) == null) es = es ++ .{R};
    }
    return .{ .opts = opts, .enums = es };
}

pub fn kindName(comptime k: type) []const u8 {
    return comptime kindNameOf(k.class);
}

/// The name of the kind of a class: its name with no namespace, and
/// "ttk_" before a ttk widget that has a classic widget of the same name.
fn kindNameOf(comptime class: []const u8) []const u8 {
    @setEvalBranchQuota(100_000);
    const b = baseName(class);
    const classic = [_][]const u8{ "button", "checkbutton", "radiobutton", "label", "frame", "labelframe", "entry", "spinbox", "scale", "scrollbar", "menubutton", "panedwindow" };
    if (std.mem.startsWith(u8, class, "ttk::")) {
        for (classic) |c| if (std.mem.eql(u8, c, b)) return "ttk_" ++ b;
    }
    return b;
}

/// The Tk name of the option of a field: `type_` → `type`.
pub fn tkName(comptime field: []const u8) []const u8 {
    return comptime std.mem.trimEnd(u8, field, "_");
}

/// The C names of the arguments of a call: the kind, then `c[1]`.
pub fn argNames(comptime k: type, comptime c: anytype) []const []const u8 {
    comptime var out: []const []const u8 = &.{kindName(k)};
    comptime var it = std.mem.tokenizeScalar(u8, c[1], ' ');
    inline while (comptime it.next()) |n| out = out ++ .{n};
    return out;
}

/// The Go type of an options struct or an enum of the C ABI:
/// "Notebook" + "TabOptions".
pub fn goABIName(w: *Writer, comptime k: type, comptime T: type) !void {
    try camel(w, kindName(k));
    try w.writeAll(comptime shortName(T));
}

/// The first line of each file that api-gen writes, after the comment
/// mark of the language. api-gen removes a file with this line that it
/// no longer writes, and no other file.
pub const marker = "Code generated by tools/api-gen.zig. DO NOT EDIT.";

/// The files of one run, in memory until the end.
pub const Gen = struct {
    arena: std.mem.Allocator,
    files: std.ArrayList(File) = .empty,
    docs: Docs = .{},

    pub const File = struct { path: []const u8, out: *Writer.Allocating };

    /// A new file at `path`, relative to the bindings folder.
    pub fn file(g: *Gen, comptime fmt: []const u8, args: anytype) !*Writer {
        const o = try g.arena.create(Writer.Allocating);
        o.* = .init(g.arena);
        try g.files.append(g.arena, .{ .path = try std.fmt.allocPrint(g.arena, fmt, args), .out = o });
        return &o.writer;
    }
};

/// The doc comments of src/api/: the `//!` lines of a file under the
/// name of the file, and the `///` lines before a field, a `pub fn`, or a
/// `pub const` under "file.name", such as "button.text" or "types.Side".
pub const Docs = struct {
    map: std.StringHashMapUnmanaged([]const u8) = .empty,

    pub fn get(d: *const Docs, comptime fmt: []const u8, args: anytype) ?[]const u8 {
        var buf: [128]u8 = undefined;
        const key = std.fmt.bufPrint(&buf, fmt, args) catch return null;
        return d.map.get(key);
    }

    /// Reads the doc comments of `text` under the name `file`.
    pub fn add(d: *Docs, a: std.mem.Allocator, file: []const u8, text: []const u8) !void {
        var top: std.ArrayList(u8) = .empty;
        var cur: std.ArrayList(u8) = .empty;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (std.mem.startsWith(u8, line, "//!")) {
                const t = std.mem.trimStart(u8, line[3..], " ");
                if (std.mem.startsWith(u8, t, "SPDX-") or std.mem.startsWith(u8, t, "Copyright (c)")) continue;
                try appendLine(a, &top, t);
                continue;
            }
            if (std.mem.startsWith(u8, line, "///")) {
                try appendLine(a, &cur, std.mem.trimStart(u8, line[3..], " "));
                continue;
            }
            if (cur.items.len == 0) continue;
            if (nameOf(line)) |n| {
                const key = try std.fmt.allocPrint(a, "{s}.{s}", .{ file, n });
                const gop = try d.map.getOrPut(a, key);
                if (!gop.found_existing) gop.value_ptr.* = try trimEnd(a, cur.items);
            }
            cur = .empty;
        }
        if (top.items.len > 0) try d.map.put(a, try a.dupe(u8, file), try trimEnd(a, top.items));
    }

    fn appendLine(a: std.mem.Allocator, out: *std.ArrayList(u8), t: []const u8) !void {
        try out.appendSlice(a, t);
        try out.append(a, '\n');
    }

    fn trimEnd(a: std.mem.Allocator, t: []const u8) ![]const u8 {
        return a.dupe(u8, std.mem.trim(u8, t, "\n"));
    }

    /// The name of a field ("text: ?[]const u8"), a "pub fn NAME(", or a
    /// "pub const NAME =".
    fn nameOf(line: []const u8) ?[]const u8 {
        for ([_][]const u8{ "pub fn ", "pub const " }) |p| {
            if (std.mem.startsWith(u8, line, p)) return ident(line[p.len..]);
        }
        const n = ident(line) orelse return null;
        return if (line.len > n.len and line[n.len] == ':') n else null;
    }

    fn ident(t: []const u8) ?[]const u8 {
        var i: usize = 0;
        while (i < t.len and (std.ascii.isAlphanumeric(t[i]) or t[i] == '_')) i += 1;
        return if (i == 0) null else t[0..i];
    }
};

/// Writes `text` as a comment: each line after `indent` and `mark`, such
/// as "    " and "/// ". No text writes nothing.
pub fn comment(w: *Writer, text: ?[]const u8, indent: []const u8, mark: []const u8) !void {
    const t = text orelse return;
    var it = std.mem.splitScalar(u8, t, '\n');
    while (it.next()) |line| {
        if (line.len == 0) {
            try w.print("{s}{s}\n", .{ indent, std.mem.trimEnd(u8, mark, " ") });
        } else try w.print("{s}{s}{s}\n", .{ indent, mark, line });
    }
}

/// The name of the type of a kind in Go and Rust: "Button".
pub fn typeName(comptime k: type) []const u8 {
    comptime {
        const b = kindName(k);
        var out: [b.len]u8 = undefined;
        var n: usize = 0;
        var up = true;
        for (b) |c| {
            if (c == '_') {
                up = true;
                continue;
            }
            out[n] = if (up) std.ascii.toUpper(c) else c;
            n += 1;
            up = false;
        }
        const final = out[0..n].*;
        return &final;
    }
}

/// True when an option of a call (api.calls) has the enum `E`: the
/// binding then needs the number of each value in the C ABI.
pub fn callsUse(comptime E: type) bool {
    inline for (api.calls) |c| {
        if (c.Options == void) continue;
        inline for (@typeInfo(c.Options).@"struct".field_types) |FT| {
            if (Child(FT) == E) return true;
        }
    }
    return false;
}

/// True when a field of the event of a callback has the enum `E`: the
/// binding then reads each value from its number in the C ABI.
pub fn eventsUse(comptime E: type) bool {
    inline for (@typeInfo(api.View).@"struct".field_types) |FT| {
        if (FT == E) return true;
    }
    return false;
}

/// True when an option of a kind has the enum `E`: the binding then needs
/// the number of each value in the C ABI.
pub fn kindsUse(comptime E: type) bool {
    inline for (api.kinds) |k| {
        inline for (@typeInfo(k.Options).@"struct".field_types) |FT| {
            if (fieldOf(FT) == .enumeration and Child(FT) == E) return true;
        }
    }
    return false;
}
