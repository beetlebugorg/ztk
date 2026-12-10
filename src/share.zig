//! The `ztk::share::sheet` command: the share sheet of the system
//! (ztk#903).
//!
//!     ztk::share::sheet show ?-text TEXT? ?-url URL? ?-file PATH?
//!         ?-parent WIDGET? ?-command SCRIPT?
//!
//! `show` gives the items to the backend (`Platform.shareShow`) and
//! returns at once. The sheet opens next to the box of the widget of
//! `-parent` (`.` by default), which an iPad and a Mac need for the
//! popover. The backend sends one `shared` event at the end, and
//! `handleEvent` runs the script of `-command` with one more word: a
//! dict with `status` (`done`, `cancelled`, or `shown`) and `service`.
//!
//! One sheet is open at a time: a second `show` before the end is an
//! error. `-file` needs the file capability of ztcl, and the path goes
//! through `scriptpaths.toHost`, so a script in the jail of `--root`
//! shares only a file of its root.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const event = @import("base/event.zig");
const geom = @import("base/geom.zig");
const plat = @import("platform/platform.zig");
const bind = @import("bind.zig");
const scriptpaths = @import("scriptpaths.zig");
const posInTop = @import("snapshot.zig").posInTop;
const Value = ztcl.Value;

/// The state of the open sheet, in `App.share`.
pub const State = struct {
    open: bool = false,
    /// The script of `-command`, or null.
    command: ?[]u8 = null,

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        if (s.command) |c| gpa.free(c);
        s.* = .{};
    }
};

const usage = "ztk::share::sheet show ?-text text? ?-url url? ?-file path? ?-parent widget? ?-command script?";

pub fn cmdSheet(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs(usage);
    const sub = try it.str(argv[1]);
    if (!std.mem.eql(u8, sub, "show"))
        return it.failWords(&.{ "TCL", "LOOKUP", "SUBCOMMAND", sub }, "unknown or ambiguous subcommand \"{s}\": must be show", .{sub});
    if (argv.len % 2 != 0) return it.wrongArgs(usage);
    var items: plat.ShareItems = .{};
    var parent: []const u8 = ".";
    var command: []const u8 = "";
    var i: usize = 2;
    while (i < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const val = try it.str(argv[i + 1]);
        if (std.mem.eql(u8, opt, "-text")) {
            items.text = val;
        } else if (std.mem.eql(u8, opt, "-url")) {
            items.url = val;
        } else if (std.mem.eql(u8, opt, "-file")) {
            if (val.len == 0) continue;
            // The web build has no file system and no share sheet.
            if (comptime @import("builtin").cpu.arch.isWasm())
                return it.failCode("ZTK SHARE SHEET FILE", "this platform cannot share a file yet", .{});
            if (it.capabilities & @backingInt(ztcl.interp.Capability.file) == 0)
                return it.failCode("ZTK SHARE SHEET FILE", "ztk::share::sheet -file needs the file commands", .{});
            // The web build has no files of a host: the backend gives
            // no_file.
            items.file = if (comptime @import("builtin").cpu.arch.isWasm()) val else try scriptpaths.toHost(it, val);
        } else if (std.mem.eql(u8, opt, "-parent")) {
            parent = val;
        } else if (std.mem.eql(u8, opt, "-command")) {
            command = val;
        } else {
            return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", opt }, "bad option \"{s}\": must be -command, -file, -parent, -text, or -url", .{opt});
        }
    }
    if (items.text.len == 0 and items.url.len == 0 and items.file.len == 0)
        return it.failCode("ZTK SHARE SHEET EMPTY", "nothing to share: give -text, -url, or -file", .{});
    const w = app.lookup(parent) orelse return it.fail("bad window path name \"{s}\"", .{parent});
    if (!app.platform.hasShare())
        return it.failCode("ZTK SHARE SHEET UNSUPPORTED", "this platform has no share sheet", .{});
    if (app.share.open)
        return it.failCode("ZTK SHARE SHEET BUSY", "a share sheet is open", .{});
    const pos = posInTop(w);
    const anchor: geom.Rect = .{ .x = pos[0], .y = pos[1], .w = w.geom.w, .h = w.geom.h };
    const copy = if (command.len > 0) try app.gpa.dupe(u8, command) else null;
    // The backend can answer at once, so the state is set first.
    app.share.deinit(app.gpa);
    app.share = .{ .open = true, .command = copy };
    switch (app.platform.shareShow(app.winOf(w.toplevel()), anchor, items)) {
        .ok => {},
        .failed => {
            app.share.deinit(app.gpa);
            return it.failCode("ZTK SHARE SHEET FAILED", "the system did not show the share sheet", .{});
        },
        .no_file => {
            app.share.deinit(app.gpa);
            return it.failCode("ZTK SHARE SHEET FILE", "this platform cannot share a file yet", .{});
        },
    }
    return .{ .str = "" };
}

/// The end of the sheet: runs the script of `-command` with the dict of
/// the answer.
pub fn handleEvent(app: *App, ev: anytype) void {
    if (!app.share.open) return;
    const command = app.share.command;
    app.share = .{};
    const script = command orelse return;
    defer app.gpa.free(script);
    var d: std.ArrayList(u8) = .empty;
    defer d.deinit(app.gpa);
    d.print(app.gpa, "status {s} service ", .{@tagName(@as(event.ShareStatus, ev.status))}) catch return;
    bind.appendQuoted(app.gpa, &d, ev.service) catch return;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(app.gpa);
    out.appendSlice(app.gpa, script) catch return;
    out.append(app.gpa, ' ') catch return;
    bind.appendQuoted(app.gpa, &out, d.items) catch return;
    app.callback(out.items);
}
