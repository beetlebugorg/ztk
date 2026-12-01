//! `ztk run [flags] [ARG...]`: runs the project of the current folder,
//! as `ztcl run` does, with Tk.
//!
//! The command reads `ztcl.project` with the reader of ztcl, which runs
//! no Tcl, and makes the payload of `ztcl run` (`runcmd.payloadOf`):
//! `main`, then each file below the paths of `files` and `data`, and the
//! manifest. main.zig then runs it as the payload of a bundled app
//! (`appbin.mount`): the files are at `//zipfs:/app/`, read-only, and the
//! program has the capabilities of `allow`, `embedded`, and no other. A
//! file that the project file does not list is not in the payload.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Io = std.Io;
const ztcl = @import("ztcl");
const runcmd = ztcl.runcmd;

const max_file = 64 << 20;

/// The payload of the project of the folder `dir`, or null after a
/// message on `err`.
pub fn prepare(io: Io, a: std.mem.Allocator, dir: Io.Dir, err: *Io.Writer) !?[]u8 {
    dir.access(io, "ztcl.project", .{}) catch {
        try err.print("ztk run: no ztcl.project in this folder: run a script with ztk FILE\n", .{});
        return null;
    };
    const proj = try runcmd.readProject(io, a, dir, "ztk run", err) orelse return null;
    if (proj.kind == .library) {
        try err.print("ztk run: a library has no main script: run a script of it with ztk FILE\n", .{});
        return null;
    }
    const m = proj.main orelse {
        try err.print("ztk run: the project file has no main\n", .{});
        return null;
    };
    const main_data = dir.readFileAlloc(io, m, a, .limited(max_file)) catch |e| {
        try err.print("ztk run: {s}: {s}\n", .{ m, @errorName(e) });
        return null;
    };
    var files: std.ArrayList(runcmd.File) = .empty;
    for ([_][]const []const u8{ proj.files, proj.data }) |list| for (list) |path| {
        if (!try runcmd.addPathOf(io, a, dir, "ztk run", path, &files, err)) return null;
    };
    return switch (try runcmd.payloadOf(a, proj, main_data, files.items)) {
        .ok => |p| p,
        .err => |msg| {
            try err.print("ztk run: {s}\n", .{msg});
            return null;
        },
    };
}
