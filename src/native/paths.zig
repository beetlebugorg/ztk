//! The paths of files between a script and a native view.
//!
//! A native view reads and writes files with the paths of the host, and a
//! script uses the paths of the file commands of ztcl: in host mode the
//! same paths, and in the jail of a root folder a path from the root, so
//! `/a.png` is the file `a.png` of the root. `toHost` gives the path of
//! the host of a path of the script, through `fsroot.need`, so a path
//! with `..` cannot leave the root, and a file that is not there is an
//! error with the path of the script. `toScript` gives the path of the
//! script of a path of the host, or the path itself when it is outside
//! the root.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");

/// The path of the host of the file `path` of the script.
pub fn toHost(it: *ztcl.Interp, path: []const u8) ztcl.Error![]const u8 {
    const rel = try ztcl.fsroot.need(it, path);
    switch (try ztcl.fsroot.stat(it, rel)) {
        .ok => {},
        .err => return it.fail("no file \"{s}\"", .{path}),
    }
    if (it.fs.host) return rel;
    if (rel.len == 0) return it.fs.path;
    return std.fmt.allocPrint(it.alloc(), "{s}/{s}", .{ it.fs.path, rel });
}

/// The path of the script of a path of the host.
pub fn toScript(it: *ztcl.Interp, host: []const u8) std.mem.Allocator.Error![]const u8 {
    if (it.fs.host) return host;
    const root = it.fs.path;
    if (host.len > root.len and std.mem.startsWith(u8, host, root) and host[root.len] == '/')
        return host[root.len..];
    return host;
}
