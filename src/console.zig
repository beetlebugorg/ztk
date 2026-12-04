//! The console of ztk and the folder of `tk_library`.
//!
//! `src/library/console.tcl` has the console: the `console` command in
//! the main interp, as in Tk on Windows and macOS, `consoleinterp`, and
//! `tk::ConsoleInit` and `tk::ConsoleOutput`. The window is a toplevel
//! `.console` with a `ztk::terminal` that runs the shell of ztcl in the
//! main interp. `register` evaluates the script after `tk.tcl`, so each
//! app has the command and a script takes the branch of Tk for a platform
//! with a console.
//!
//! `register` also puts the script in a zip archive in memory and mounts
//! it at `//zipfs:/lib/tk`, and `tk_library` names that folder, as
//! `tcl_library` names the folder of ztcl. An app that sources
//! `[file join $tk_library console.tcl]` gets the same procs again. The
//! archive is read-only and needs no capability. `deinit` takes the
//! mount away and frees the archive.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;

pub const script = @embedFile("library/console.tcl");

/// The mount point below `//zipfs:/`.
const point = "lib/tk";

pub fn register(app: *App) !void {
    const it = app.it;
    if (app.tk_lib.len == 0) {
        const entries = [_]ztcl.zipwrite.Entry{.{ .name = "console.tcl", .data = script }};
        const zip = try ztcl.zipwrite.write(app.gpa, &entries, false);
        errdefer app.gpa.free(zip);
        ztcl.vfs.mountBytes(it, point, "", zip) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return error.BadArchive,
        };
        app.tk_lib = zip;
    }
    // `tk.tcl` set the variable to "" when the embedder did not set it.
    const lib = try it.getVarOpt("::tk_library");
    if (lib == null or (try it.str(lib.?)).len == 0) try it.setVar("::tk_library", .{ .str = "//zipfs:/" ++ point });
    try it.register("ztk::priv::console_tee", cmdTee);
    _ = try it.eval(script);
}

/// `::ztk::priv::console_tee`: from now on, the text of each `puts` to
/// the output of the embedder also goes to `::tk::ConsoleOutput`. The
/// `puts` of ztk writes to the output of the interp, not to a channel,
/// so a transform of `chan push` cannot see it. A second call does
/// nothing.
fn cmdTee(it: *ztcl.Interp, argv: []const ztcl.Value, _: ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value {
    if (argv.len != 1) return it.wrongArgs("::ztk::priv::console_tee");
    const app = App.of(it);
    if (app.console_prev != null) return ztcl.Value.empty;
    const prev = it.output orelse ztcl.interp.Output{ .write = drop };
    app.console_prev = prev;
    it.output = .{ .ctx = app, .write = teeOut, .err = teeErr, .err_ctx = app };
    return ztcl.Value.empty;
}

fn drop(_: ?*anyopaque, _: []const u8) void {}

fn teeOut(ctx: ?*anyopaque, bytes: []const u8) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const prev = app.console_prev.?;
    prev.write(prev.ctx, bytes);
    toConsole(app, "stdout", bytes);
}

fn teeErr(ctx: ?*anyopaque, bytes: []const u8) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    const prev = app.console_prev.?;
    if (prev.err) |f| f(prev.err_ctx, bytes) else prev.write(prev.ctx, bytes);
    toConsole(app, "stderr", bytes);
}

/// Calls `::tk::ConsoleOutput chan bytes`, and keeps the result of the
/// interp, which belongs to the `puts` that writes.
fn toConsole(app: *App, chan: []const u8, bytes: []const u8) void {
    const it = app.it;
    const a = it.alloc();
    var line: std.ArrayList(u8) = .empty;
    line.appendSlice(a, "::tk::ConsoleOutput ") catch return;
    line.appendSlice(a, chan) catch return;
    line.append(a, ' ') catch return;
    ztcl.value.appendElement(a, &line, bytes, false) catch return;
    const saved = it.result;
    defer it.result = saved;
    _ = it.eval(line.items) catch {};
}

pub fn deinit(app: *App) void {
    if (app.console_prev) |p| {
        app.it.output = p;
        app.console_prev = null;
    }
    if (app.tk_lib.len == 0) return;
    const ms = &app.it.vfs.mounts;
    for (ms.items, 0..) |m, i| if (std.mem.eql(u8, m.point, point)) {
        _ = ms.orderedRemove(i);
        break;
    };
    app.gpa.free(app.tk_lib);
    app.tk_lib = &.{};
}
