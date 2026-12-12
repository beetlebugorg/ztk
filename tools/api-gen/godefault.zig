//! Writes bindings/go/default_gen.go and bindings/go/tk/default_gen.go: a function of the package for each
//! exported method of `*App`, which calls the method on the default app
//! of `Init`. So a Go program reads `ztk.NewButton(ztk.Root(), ...)`, as
//! the docs show. A maker of a widget is `NewKIND`, because the package
//! has the type `KIND` of that name; each other method keeps its name.
//!
//! It reads the Go files that api-gen writes and the handwritten files of
//! bindings/go, and finds each method by its line `func (u *App) NAME(`:
//! the signature of a method of the binding is on one line.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");

const head = "func (u *App) ";

pub fn write(g: *common.Gen, io: std.Io, bindings: std.Io.Dir) !void {
    const a = g.arena;
    var texts: std.ArrayList([]const u8) = .empty;
    for (g.files.items) |f| {
        if (std.mem.startsWith(u8, f.path, "go/") and std.mem.indexOfScalarPos(u8, f.path, 3, '/') == null and std.mem.endsWith(u8, f.path, ".go"))
            try texts.append(a, f.out.written());
    }
    var dir = try bindings.openDir(io, "go", .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    var names: std.ArrayList([]const u8) = .empty;
    while (try it.next(io)) |e| {
        if (e.kind != .file or !std.mem.endsWith(u8, e.name, ".go") or std.mem.endsWith(u8, e.name, "_test.go")) continue;
        try names.append(a, try a.dupe(u8, e.name));
    }
    std.mem.sort([]const u8, names.items, {}, lessThan);
    for (names.items) |n| {
        const text = try dir.readFileAlloc(io, n, a, .limited(1 << 22));
        if (std.mem.indexOf(u8, text[0 .. std.mem.indexOfScalar(u8, text, '\n') orelse text.len], common.marker) != null) continue;
        try texts.append(a, text);
    }

    // The names of the package: a function must not take one. A method
    // with unsafe.Pointer in its line, such as Interp, needs the import.
    var taken: std.StringHashMapUnmanaged(void) = .empty;
    var unsafe_import = false;
    for (texts.items) |text| {
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, head) and std.mem.indexOf(u8, l, "unsafe.") != null) unsafe_import = true;
            const rest = if (std.mem.startsWith(u8, l, "type ")) l[5..] else if (std.mem.startsWith(u8, l, "func ") and !std.mem.startsWith(u8, l, "func (")) l[5..] else continue;
            try taken.put(a, ident(rest), {});
        }
    }

    var made: std.ArrayList([]const u8) = .empty;
    const w = try g.file("go/default_gen.go", .{});
    try w.print("// {s}\n// Copyright (c) 2026 Jeremy Collins\n// SPDX-License-Identifier: BSD-2-Clause\n\npackage ztk\n\n", .{common.marker});
    if (unsafe_import) try w.writeAll("import \"unsafe\"\n\n");
    try w.writeAll("// The functions of the package: each calls the method of the same name,\n// or of KIND for NewKIND, on the default app of Init.\n");
    for (texts.items) |text| {
        var lines = std.mem.splitScalar(u8, text, '\n');
        var doc_start: ?usize = null;
        var doc_end: usize = 0;
        while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, "//")) {
                if (doc_start == null) doc_start = (lines.index orelse text.len) - l.len - 1;
                doc_end = lines.index orelse text.len;
                continue;
            }
            defer doc_start = null;
            if (!std.mem.startsWith(u8, l, head)) continue;
            const sig = l[head.len..];
            const name = ident(sig);
            if (name.len == 0 or !std.ascii.isUpper(name[0])) continue;
            const pub_name = if (taken.contains(name)) try std.fmt.allocPrint(a, "New{s}", .{name}) else name;
            if (!std.mem.eql(u8, pub_name, name) and taken.contains(pub_name)) continue;
            const open = name.len;
            const close = matching(sig, open) orelse continue;
            const params = sig[open + 1 .. close];
            const brace = std.mem.indexOfPos(u8, sig, close, " {") orelse continue;
            const results = std.mem.trim(u8, sig[close + 1 .. brace], " ");
            try w.writeByte('\n');
            if (doc_start) |ds| {
                const doc = text[ds..doc_end];
                // The first word of the doc is the name of the method.
                if (std.mem.startsWith(u8, doc, "// ") and std.mem.startsWith(u8, doc[3..], name) and !std.mem.eql(u8, pub_name, name))
                    try w.print("// {s}{s}", .{ pub_name, doc[3 + name.len ..] })
                else
                    try w.writeAll(doc);
            }
            try made.append(a, pub_name);
            try w.print("func {s}({s})", .{ pub_name, params });
            if (results.len > 0) try w.print(" {s}", .{results});
            try w.writeAll(" {\n    ");
            if (results.len > 0) try w.writeAll("return ");
            try w.print("Default().{s}(", .{name});
            var depth: usize = 0;
            var start: usize = 0;
            var first = true;
            for (params, 0..) |c, i| {
                switch (c) {
                    '(', '[', '{' => depth += 1,
                    ')', ']', '}' => depth -= 1,
                    else => {},
                }
                if ((c == ',' and depth == 0) or i == params.len - 1) {
                    const p = std.mem.trim(u8, params[start..if (c == ',') i else i + 1], " ");
                    start = i + 1;
                    if (p.len == 0) continue;
                    if (!first) try w.writeAll(", ");
                    first = false;
                    try w.writeAll(ident(p));
                    if (std.mem.indexOf(u8, p, "...") != null) try w.writeAll("...");
                }
            }
            try w.writeAll(")\n}\n");
        }
    }

    // The same functions in the package tk, as its other names.
    const t = try g.file("go/tk/default_gen.go", .{});
    try t.print("// {s}\n// Copyright (c) 2026 Jeremy Collins\n// SPDX-License-Identifier: BSD-2-Clause\n\npackage tk\n\nimport ztk \"github.com/beetlebugorg/ztk/bindings/go\"\n\n", .{common.marker});
    try t.writeAll("// The functions of the package ztk over the default app of Init.\nvar (\n    Init = ztk.Init\n    Default = ztk.Default\n");
    for (made.items) |n| try t.print("    {s} = ztk.{s}\n", .{ n, n });
    try t.writeAll(")\n");
    try t.writeAll("\n// Variable makes a variable of the default app of Init.\nfunc Variable[T string | bool | int | float64](initial T) (*ztk.Var[T], error) {\n    return ztk.Variable(initial)\n}\n");
}

fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

/// The identifier at the start of `s`.
fn ident(s: []const u8) []const u8 {
    var i: usize = 0;
    while (i < s.len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '_')) i += 1;
    return s[0..i];
}

/// The index of the `)` that closes the `(` at `open`.
fn matching(s: []const u8, open: usize) ?usize {
    var depth: usize = 0;
    for (s[open..], open..) |c, i| {
        if (c == '(') depth += 1;
        if (c == ')') {
            depth -= 1;
            if (depth == 0) return i;
        }
    }
    return null;
}
