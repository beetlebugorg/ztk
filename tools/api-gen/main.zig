//! Writes the Go, Rust, and C bindings from the Zig API (docs/dev/zig-api.md):
//! `zig build bindings`.
//!
//! The Zig API (src/api/) is the source. For each kind of `api.kinds` and
//! each language, api-gen writes one file: the options type, the handle
//! type, the maker, `set`, and the native calls of the kind; and one file
//! of the shared parts of each language (the enums, the base of the C ABI).
//! The doc comments of src/api/ become the comments of each language. The
//! handwritten base of each binding stays: bindings/go/ztk.go,
//! bindings/rust/src/lib.rs, and the handwritten methods of some kinds.
//!
//! - model.zig: the model of the API as JSON: the kinds, the groups of
//!   calls, the enums, the codes, and the ops of the batch, with the doc
//!   texts (ztk#2248).
//! - templates.zig: renders each template of templates/ with the model:
//!   the C headers (bindings/c/ztk.h, ztk/core.h, ztk/KIND.h, and a header
//!   of each group of calls and of the batch), the Go files
//!   (bindings/go/KIND_gen.go, GROUP_gen.go, enums_gen.go, abi_gen.go,
//!   batch_gen.go, ztkgo.h, tk/tk.go), the Rust files
//!   (bindings/rust/src/widgets/, calls/, enums.rs, abi_gen.rs,
//!   batch_gen.rs), and bindings/langs.json, the names of each widget and
//!   option in each language for the command reference. libztk makes the
//!   functions of the headers at comptime (src/abi_export.zig).
//! - godefault.zig: bindings/go/default_gen.go, the functions of the
//!   package over the default app, from the Go files of the step above.
//! - gocgo.zig: fewer C names and smaller cgo preambles in the Go files,
//!   and bindings/go/getters_gen.c (ztk#1826).
//!
//! - The headers of the C ABI also go to bindings/go/include/: the Go
//!   module has only the files of its folder, so `go get` gives cgo the
//!   headers with no checkout of ztk.
//!
//! Each file starts with the line `common.marker`. At the end api-gen
//! removes the files with that line that it did not write, such as the
//! file of a kind that is gone. The files are not in git (ztk#2327):
//! `zig build libztk` runs api-gen with OUT_DIR, a folder of the cache,
//! for the C ABI, and `zig build bindings` writes them into bindings/ for
//! the tests of the bindings and for the tag of a release
//! (tools/release-tag.tcl).
//!
//! Usage: api-gen BINDINGS_DIR SRC_DIR TEMPLATES_DIR ?OUT_DIR?. api-gen
//! reads the handwritten files of BINDINGS_DIR and the templates of
//! TEMPLATES_DIR, and writes into OUT_DIR, by default BINDINGS_DIR.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const common = @import("common.zig");
const Writer = common.Writer;

/// The folders where api-gen writes, and removes its old files.
const dirs = [_][]const u8{ "go", "go/tk", "rust/src", "rust/src/widgets", "rust/src/calls", "c", "c/ztk", "c/abi", "go/include", "go/include/ztk" };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4 and args.len != 5) {
        std.debug.print("usage: api-gen BINDINGS_DIR SRC_DIR TEMPLATES_DIR ?OUT_DIR?\n", .{});
        std.process.exit(2);
    }
    const io = init.io;
    const cwd = std.Io.Dir.cwd();
    var g: common.Gen = .{ .arena = arena };
    try loadDocs(&g, io, try cwd.openDir(io, args[2], .{}));
    // The names of the API (docs/dev/api-style.md): a break stops api-gen.
    if (try @import("style.zig").check(arena) > 0) std.process.exit(1);

    try @import("templates.zig").render(&g, init.gpa, io, try cwd.openDir(io, args[3], .{}), try @import("model.zig").json(&g));
    @import("calls.zig").check();

    const bindings = try cwd.createDirPathOpen(io, args[1], .{});
    const root = if (args.len == 5) try cwd.createDirPathOpen(io, args[4], .{}) else bindings;
    try @import("godefault.zig").write(&g, io, bindings);
    var written: std.StringHashMapUnmanaged(void) = .empty;
    const gocgo = @import("gocgo.zig");
    var files: std.ArrayList(gocgo.File) = .empty;
    var headers: std.ArrayList([]const u8) = .empty;
    for (g.files.items) |f| {
        try files.append(arena, .{ .path = f.path, .data = f.out.written() });
        if (std.mem.startsWith(u8, f.path, "c/ztk/") and std.mem.endsWith(u8, f.path, ".h"))
            try headers.append(arena, f.path["c/ztk/".len .. f.path.len - 2]);
    }
    try gocgo.slim(arena, &files, headers.items);
    for (files.items) |f| {
        if (std.fs.path.dirname(f.path)) |d| try root.createDirPath(io, d);
        const data = if (std.mem.endsWith(u8, f.path, ".go")) try alignGo(arena, try tabs(arena, try dropUnusedUnsafe(arena, try moveCWraps(arena, f.data)))) else f.data;
        try root.writeFile(io, .{ .sub_path = f.path, .data = data });
        try written.put(arena, f.path, {});
        // A copy of each header of the C ABI in the Go module.
        if (std.mem.eql(u8, f.path, "c/ztk.h") or std.mem.startsWith(u8, f.path, "c/ztk/")) {
            const copy = try std.fmt.allocPrint(arena, "go/include/{s}", .{f.path["c/".len..]});
            if (std.fs.path.dirname(copy)) |d| try root.createDirPath(io, d);
            try root.writeFile(io, .{ .sub_path = copy, .data = data });
            try written.put(arena, copy, {});
        }
    }
    // The old files of api-gen: only a file with the marker goes.
    for (dirs) |d| {
        var dir = root.openDir(io, d, .{ .iterate = true }) catch continue;
        var it = dir.iterate();
        while (try it.next(io)) |e| {
            if (e.kind != .file) continue;
            const rel = try std.fmt.allocPrint(arena, "{s}/{s}", .{ d, e.name });
            if (written.contains(rel)) continue;
            const text = dir.readFileAlloc(io, e.name, arena, .limited(1 << 22)) catch continue;
            const first = text[0 .. std.mem.indexOfScalar(u8, text, '\n') orelse text.len];
            if (std.mem.indexOf(u8, first, common.marker) == null) continue;
            try dir.deleteFile(io, e.name);
            std.debug.print("api-gen: removed {s}\n", .{rel});
        }
    }
}

/// The doc comments of src/api/types.zig and of each kind
/// (src/api/widgets/KIND.zig, and its native file when it has one).
fn loadDocs(g: *common.Gen, io: std.Io, src: std.Io.Dir) !void {
    const a = g.arena;
    try g.docs.add(a, "types", try src.readFileAlloc(io, "api/types.zig", a, .limited(1 << 22)));
    inline for (common.api.kinds) |k| {
        const kn = comptime common.kindName(k);
        try g.docs.add(a, kn, try src.readFileAlloc(io, "api/widgets/" ++ kn ++ ".zig", a, .limited(1 << 22)));
        if (@hasDecl(k, "native_src")) {
            try g.docs.add(a, kn ++ ".native", try src.readFileAlloc(io, k.native_src, a, .limited(1 << 22)));
        }
    }
}

/// Go code indents with tabs, and a Zig block string has no tab: each
/// group of 4 spaces at the start of a line becomes a tab.
fn tabs(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    var first = true;
    while (it.next()) |line| {
        if (!first) try out.append(a, '\n');
        first = false;
        var rest = line;
        while (std.mem.startsWith(u8, rest, "    ")) : (rest = rest[4..]) try out.append(a, '\t');
        try out.appendSlice(a, rest);
    }
    return out.items;
}

/// Aligns the blocks of Go as gofmt does: in a top-level `struct {`,
/// `var (`, `const (`, or `type (` block, the second column of a run of
/// lines starts at one place. A line that is not a name and a rest, such
/// as a comment or a blank line, ends the run.
fn alignGo(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    var lines: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| try lines.append(a, l);
    var out: std.ArrayList(u8) = .empty;
    var in_block = false;
    var i: usize = 0;
    while (i < lines.items.len) {
        const l = lines.items[i];
        if (!in_block) {
            in_block = std.mem.endsWith(u8, l, " struct {") and l[0] != '\t' or
                std.mem.eql(u8, l, "var (") or std.mem.eql(u8, l, "const (") or std.mem.eql(u8, l, "type (");
            try out.appendSlice(a, l);
            try out.append(a, '\n');
            i += 1;
            continue;
        }
        if (std.mem.eql(u8, l, ")") or std.mem.eql(u8, l, "}")) in_block = false;
        // A run of lines "\tNAME rest".
        var j = i;
        var widest: usize = 0;
        while (j < lines.items.len) : (j += 1) {
            const n = cellName(lines.items[j]) orelse break;
            widest = @max(widest, n.len);
        }
        if (j == i) {
            try out.appendSlice(a, l);
            try out.append(a, '\n');
            i += 1;
            continue;
        }
        for (lines.items[i..j]) |r| {
            const n = cellName(r).?;
            const rest = std.mem.trimStart(u8, r[1 + n.len ..], " ");
            try out.append(a, '\t');
            try out.appendSlice(a, n);
            try out.appendNTimes(a, ' ', widest - n.len + 1);
            try out.appendSlice(a, rest);
            try out.append(a, '\n');
        }
        i = j;
    }
    // The text had no newline after its last line.
    if (out.items.len > 0) out.items.len -= 1;
    return out.items;
}

/// The name of a line "\tNAME rest" of a block, or null.
fn cellName(l: []const u8) ?[]const u8 {
    if (l.len < 2 or l[0] != '\t' or l[1] == '\t' or l[1] == '/') return null;
    var k: usize = 1;
    while (k < l.len and (std.ascii.isAlphanumeric(l[k]) or l[k] == '_')) k += 1;
    if (k == 1 or k >= l.len or l[k] != ' ') return null;
    return l[1..k];
}

/// The Go file `text` with no line `import "unsafe"` when nothing else of
/// the file names `unsafe.`: Go refuses an import that the file does not
/// use, and a file of api-gen needs it only for some of its parts.
fn dropUnusedUnsafe(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    const line = "\nimport \"unsafe\"\n";
    const at = std.mem.indexOf(u8, text, line) orelse return text;
    if (std.mem.indexOf(u8, text, "unsafe.") != null) return text;
    return std.mem.concat(a, u8, &.{ text[0..at], text[at + line.len ..] });
}

/// The Go file `text` with each line `//cwrap C` of its body moved into
/// its cgo preamble, before the line `*/` above `import "C"`, after an
/// include of ztkgo.h: the C wrappers of the methods, which a generator
/// writes beside the method that calls it. A file that calls a getter
/// of getters_gen.c (gocgo.zig) gets the include too.
fn moveCWraps(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    const tag = "//cwrap ";
    if (std.mem.indexOf(u8, text, "\n" ++ tag) == null and std.mem.indexOf(u8, text, "C.ztk_go_get_") == null) return text;
    const end = "*/\nimport \"C\"";
    const at = std.mem.indexOf(u8, text, end) orelse return text;
    var wraps: std.ArrayList(u8) = .empty;
    var body: std.ArrayList(u8) = .empty;
    try wraps.appendSlice(a, "#include \"ztkgo.h\"\n");
    var lines = std.mem.splitScalar(u8, text[at..], '\n');
    var first = true;
    while (lines.next()) |l| {
        if (std.mem.startsWith(u8, l, tag)) {
            try wraps.appendSlice(a, l[tag.len..]);
            try wraps.append(a, '\n');
            continue;
        }
        if (!first) try body.append(a, '\n');
        first = false;
        try body.appendSlice(a, l);
    }
    return std.mem.concat(a, u8, &.{ text[0..at], wraps.items, body.items });
}

test {
    _ = @import("style.zig");
    _ = @import("gocgo.zig");
}
