//! `::tk::pkgconfig list|get key` of Tk 9.1: the keys of the build of Tk,
//! as Tk registers them with Tcl_RegisterConfig (generic/tkPkgConfig.c
//! of Tk 9.1.0), with the messages of Tcl_PkgConfigObjCmd of
//! tclPkgConfig.c. The paths of an install are empty: ztk is one program
//! with its scripts inside, as `::tcl::pkgconfig` of ztcl gives them. The
//! font system is "ztk": ztk draws its text itself, with no X11, GDI, or
//! Cocoa fonts. The library gives the command its name with Tcl 9 only:
//! Tk 8.6.16 has no such command.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;

const keys = [_][2][]const u8{
    .{ "fontsystem", "ztk" },
    .{ "libdir,runtime", "" },
    .{ "bindir,runtime", "" },
    .{ "scriptdir,runtime", "" },
    .{ "includedir,runtime", "" },
    .{ "docdir,runtime", "" },
    .{ "demodir,runtime", "" },
    .{ "libdir,install", "" },
    .{ "bindir,install", "" },
    .{ "scriptdir,install", "" },
    .{ "includedir,install", "" },
    .{ "docdir,install", "" },
    .{ "demodir,install", "" },
};

pub fn cmdPkgconfig(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 2 or argv.len > 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"::tk::pkgconfig subcommand ?arg?\"", .{});
    const sub = try it.str(argv[1]);
    const names = [_][]const u8{ "get", "list" };
    var hit: usize = 0;
    var count: usize = 0;
    for (names, 0..) |n, i| {
        if (std.mem.eql(u8, n, sub)) {
            hit = i;
            count = 1;
            break;
        }
        if (sub.len > 0 and std.mem.startsWith(u8, n, sub)) {
            hit = i;
            count += 1;
        }
    }
    if (count != 1) return it.fail("{s} subcommand \"{s}\": must be get or list", .{ if (count > 1) "ambiguous" else "bad", sub });
    const a = it.alloc();
    if (hit == 1) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"::tk::pkgconfig list\"", .{});
        var out: std.ArrayList(Value) = .empty;
        for (keys) |kv| try out.append(a, .{ .str = kv[0] });
        return try ztcl.value.newList(a, out.items);
    }
    if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"::tk::pkgconfig get key\"", .{});
    const key = try it.str(argv[2]);
    for (keys) |kv| if (std.mem.eql(u8, kv[0], key)) return .{ .str = kv[1] };
    return it.failWords(&.{ "TCL", "LOOKUP", "CONFIG", key }, "key not known", .{});
}
