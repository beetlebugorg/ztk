//! The calls of api.calls (src/api/calls.zig) in each language: the
//! calls that are not options of a kind, such as `pack`, `bind`, `winfo
//! width`, and `ztk::toast`. Each group of calls is one file in each
//! language: the C structs of the options and the C functions
//! (bindings/c/ztk/GROUP.h, from templates/c/group.h.hbs), which libztk
//! makes at comptime (src/abi_export.zig), and the Go and Rust types and
//! the methods on Widget, or on the UI for a call on the app, that call
//! the C function (templates/go/group_gen.go.hbs and
//! templates/rust/group.rs.hbs). This file has the facts of the calls
//! that model.zig gives the templates.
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
const Child = common.Child;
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

/// Checks the names of the groups at comptime.
pub fn check() void {
    @setEvalBranchQuota(400_000);
    // A group has the file names of a kind (menu.h, menu_gen.go): its
    // name must not be the name of a kind.
    comptime for (groups) |G| {
        for (api.kinds) |k| {
            if (std.mem.eql(u8, G.name, common.kindName(k))) @compileError("api-gen: the group " ++ G.name ++ " has the name of a kind");
        }
        if (std.mem.eql(u8, G.name, "core") or std.mem.eql(u8, G.name, "words")) @compileError("api-gen: the group " ++ G.name ++ " has the name of a file of the bindings");
    };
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
