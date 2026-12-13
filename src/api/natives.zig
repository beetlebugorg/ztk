//! The native commands that the calls of the model (src/api/calls.zig)
//! run with no lookup (ztk#2250): the first word of the `head` of a call
//! names its command, and the C ABI calls the function of this table with
//! the words of the call as values (src/abi_export.zig). A proc or a
//! rename of the command in a script does not change the call, as for
//! the calls with a typed core.
//!
//! The table holds each command that src/cmds.zig and the modules
//! register with no condition. A test checks that each name is
//! registered with the function of the table.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");

pub const Native = fn (*ztcl.Interp, []const ztcl.Value, ?*ztcl.interp.Cmd) ztcl.Error!ztcl.Value;
pub const Entry = struct { name: []const u8, f: *const Native };

pub const table = [_]Entry{
    .{ .name = "ztk::game", .f = @import("../game/game.zig").cmdGame },
    .{ .name = "ztk::debug", .f = @import("../debug.zig").cmdDebug },
    .{ .name = "ztk::documents", .f = @import("../documents.zig").cmdDocuments },
    .{ .name = "ztk::document", .f = @import("../document.zig").cmdDocument },
    .{ .name = "ztk::draw", .f = @import("../drawcmd.zig").cmdDraw },
    .{ .name = "ztk::inject", .f = @import("../inject.zig").cmdInject },
    .{ .name = "font", .f = @import("../fontcmd.zig").cmdFont },
    .{ .name = "ztk::shortcut", .f = @import("../shortcut.zig").cmdShortcut },
    .{ .name = "winfo", .f = @import("../cmds.zig").cmdWinfo },
    .{ .name = "ttk::style", .f = @import("../ttk/style.zig").command },
    .{ .name = "ztk::photo", .f = @import("../photo_ops.zig").command },
    .{ .name = "ztk::animate", .f = @import("../animate.zig").cmdAnimate },
    .{ .name = "ztk::clock", .f = @import("../animate.zig").cmdClock },
    .{ .name = "ztk::scene", .f = @import("../scenecmd.zig").cmdScene },
    .{ .name = "ztk::taskbar", .f = @import("../taskbar.zig").cmdTaskbar },
    .{ .name = "event", .f = @import("../dispatch.zig").cmdEvent },
    .{ .name = "bindtags", .f = @import("../bind.zig").cmdBindtags },
    .{ .name = "grab", .f = @import("../grab.zig").cmdGrab },
    .{ .name = "option", .f = @import("../optiondb.zig").cmdOption },
    .{ .name = "ztk::tray", .f = @import("../tray.zig").cmdTray },
    .{ .name = "tkwait", .f = @import("../loop.zig").cmdTkwait },
    .{ .name = "after", .f = @import("../loop.zig").cmdAfter },
    .{ .name = "ztk::hotkey", .f = @import("../hotkey.zig").cmdHotkey },
    .{ .name = "flex", .f = @import("../flex.zig").command },
    .{ .name = "ztk::recent", .f = @import("../recent.zig").cmdRecent },
    .{ .name = "ztk::limit", .f = @import("../cmds.zig").cmdLimit },
    .{ .name = "ztk::dnd", .f = @import("../dnd.zig").cmdDnd },
    .{ .name = "tkdnd::drop_target", .f = @import("../dnd.zig").cmdDropTarget },
    .{ .name = "ztk::platform", .f = @import("../wm.zig").cmdPlatform },
    .{ .name = "ztk::win::fileassoc", .f = @import("../winapi.zig").cmdFileAssoc },
    .{ .name = "ztk::titlebar", .f = @import("../titlebar_content.zig").cmdTitlebar },
    .{ .name = "ztk::snapshot", .f = @import("../snapshot.zig").cmdSnapshot },
    .{ .name = "ztk::tree", .f = @import("../snapshot.zig").cmdTree },
};

/// The function of the command `name`, or null.
pub fn of(comptime name: []const u8) ?*const Native {
    inline for (table) |e| {
        if (comptime std.mem.eql(u8, e.name, name)) return e.f;
    }
    return null;
}
