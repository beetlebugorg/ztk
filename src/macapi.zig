//! The direct APIs of macOS (ztk#65): commands that exist on each
//! platform and give the error `ZTK MAC UNAVAILABLE` on a backend with no
//! such entry, so a script can test them with `ztk::has mac`.
//!
//!   ztk::mac::dockmenu ?menu?          the menu of the Dock icon; "" removes it
//!   ztk::mac::tabbing window ?-mode automatic|preferred|disallowed? ?-group name?
//!   ztk::mac::titlebar window ?-style s? ?-transparent b? ?-fullsize b? ?-title b?
//!                                      the title bar; gives the height of the
//!                                      title bar over a full size content
//!   ztk::mac::lookup window text x y   the popover of Look Up for text, at
//!                                      the start of its baseline in window
//!                                      points
//!
//! The services menu is in the application menu of the backend, and a
//! file dialog with `-parent` is a sheet of its window.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const plat = @import("platform/platform.zig");
const menu = @import("widgets/menu.zig");
const options = @import("options.zig");
const Value = ztcl.Value;

/// The entry NAME of the platform, or null. The web build has no backend
/// with these entries, so on wasm it is null at compile time and the
/// build leaves out the code after it (ztk#845).
fn entry(app: *App, comptime name: []const u8) @TypeOf(@field(app.platform.vtable.*, name)) {
    if (comptime @import("builtin").cpu.arch.isWasm()) return null;
    return @field(app.platform.vtable.*, name);
}

fn unavailable(it: *ztcl.Interp, name: []const u8) ztcl.Error {
    return it.failCode("ZTK MAC UNAVAILABLE", "{s} is only on macOS", .{name});
}

pub fn cmdDockMenu(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len > 2) return it.wrongArgs("ztk::mac::dockmenu ?menu?");
    const f = entry(app, "macDockMenu") orelse return unavailable(it, "ztk::mac::dockmenu");
    const name = if (argv.len == 2) try it.str(argv[1]) else "";
    if (name.len == 0) {
        f(app.platform.ptr, 0);
        return Value.empty;
    }
    const w = app.find(name) orelse return options.badWindow(it, name);
    const id = menu.nativeMenuOf(w) orelse return it.fail("\"{s}\" is not a menu", .{name});
    f(app.platform.ptr, id);
    return Value.empty;
}

pub fn cmdTabbing(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const usage = "ztk::mac::tabbing window ?-mode automatic|preferred|disallowed? ?-group name?";
    if (argv.len < 2 or argv.len % 2 != 0) return it.wrongArgs(usage);
    const f = entry(app, "macTabbing") orelse return unavailable(it, "ztk::mac::tabbing");
    const path = try it.str(argv[1]);
    const top = app.find(path) orelse return options.badWindow(it, path);
    if (!top.isToplevel()) return it.fail("\"{s}\" is not a toplevel", .{path});
    const win = app.winOf(top) orelse return it.fail("\"{s}\" has no window", .{path});
    var mode: plat.Tabbing = .automatic;
    var group: []const u8 = "";
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = try it.str(argv[i + 1]);
        if (std.mem.eql(u8, opt, "-mode")) {
            mode = std.meta.stringToEnum(plat.Tabbing, v) orelse return it.fail("bad mode \"{s}\": must be automatic, disallowed, or preferred", .{v});
        } else if (std.mem.eql(u8, opt, "-group")) {
            group = v;
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -group or -mode", .{opt});
    }
    f(app.platform.ptr, win, mode, group);
    return Value.empty;
}

pub fn cmdTitlebar(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const usage = "ztk::mac::titlebar window ?-style style? ?-transparent boolean? ?-fullsize boolean? ?-title boolean?";
    if (argv.len < 2 or argv.len % 2 != 0) return it.wrongArgs(usage);
    const f = entry(app, "macTitlebar") orelse return unavailable(it, "ztk::mac::titlebar");
    const path = try it.str(argv[1]);
    const top = app.find(path) orelse return options.badWindow(it, path);
    if (!top.class.is_toplevel) return it.fail("\"{s}\" is not a toplevel", .{path});
    const win = app.winOf(top) orelse return it.fail("\"{s}\" has no window", .{path});
    var tb: plat.Titlebar = .{};
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        if (std.mem.eql(u8, opt, "-style")) {
            const v = try it.str(argv[i + 1]);
            tb.style = std.meta.stringToEnum(plat.Titlebar.Style, v) orelse return it.fail("bad style \"{s}\": must be automatic, compact, expanded, preference, or unified", .{v});
        } else if (std.mem.eql(u8, opt, "-transparent")) {
            tb.transparent = try boolArg(it, argv[i + 1]);
        } else if (std.mem.eql(u8, opt, "-fullsize")) {
            tb.fullsize = try boolArg(it, argv[i + 1]);
        } else if (std.mem.eql(u8, opt, "-title")) {
            tb.title = try boolArg(it, argv[i + 1]);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -fullsize, -style, -title, or -transparent", .{opt});
    }
    const height = f(app.platform.ptr, win, tb);
    return .{ .int = @intFromFloat(@round(height)) };
}

pub fn cmdLookup(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 5) return it.wrongArgs("ztk::mac::lookup window text x y");
    const f = entry(app, "macLookUp") orelse return unavailable(it, "ztk::mac::lookup");
    const path = try it.str(argv[1]);
    const w = app.find(path) orelse return options.badWindow(it, path);
    const win = app.winOf(w) orelse return it.fail("\"{s}\" has no window", .{path});
    const text = try it.str(argv[2]);
    const x = try number(it, argv[3]);
    const y = try number(it, argv[4]);
    if (text.len > 0) f(app.platform.ptr, win, text, @floatCast(x), @floatCast(y));
    return Value.empty;
}

fn number(it: *ztcl.Interp, v: Value) ztcl.Error!f64 {
    const text = try it.str(v);
    return std.fmt.parseFloat(f64, text) catch it.fail("expected floating-point number but got \"{s}\"", .{text});
}

fn boolArg(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const text = try it.str(v);
    return options.parseBool(text) orelse it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{text});
}
