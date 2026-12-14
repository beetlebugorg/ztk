//! The program ztk-widget-examples (`zig build widget-examples`): the Zig
//! version of each example of the widget pages. `ztk-widget-examples NAME`
//! runs the `main` of NAME.zig. tools/widget-langs.tcl checks that each
//! file of this folder is in `examples`.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");

const examples = .{
    .{ "button", @import("button.zig") },
    .{ "canvas", @import("canvas.zig") },
    .{ "dialogs", @import("dialogs.zig") },
    .{ "entry", @import("entry.zig") },
    .{ "flex-cards", @import("flex-cards.zig") },
    .{ "flex-page", @import("flex-page.zig") },
    .{ "flex-scroll", @import("flex-scroll.zig") },
    .{ "flex-toolbar", @import("flex-toolbar.zig") },
    .{ "game-frames", @import("game-frames.zig") },
    .{ "game-jumper", @import("game-jumper.zig") },
    .{ "geometry", @import("geometry.zig") },
    .{ "labelframe", @import("labelframe.zig") },
    .{ "panedwindow", @import("panedwindow.zig") },
    .{ "radiobutton", @import("radiobutton.zig") },
    .{ "checkbutton", @import("checkbutton.zig") },
    .{ "listbox", @import("listbox.zig") },
    .{ "menu", @import("menu.zig") },
    .{ "shortcut", @import("shortcut.zig") },
    .{ "document", @import("document.zig") },
    .{ "notebook", @import("notebook.zig") },
    .{ "scrollbar", @import("scrollbar.zig") },
    .{ "scale", @import("scale.zig") },
    .{ "spinbox", @import("spinbox.zig") },
    .{ "terminal", @import("terminal.zig") },
    .{ "text", @import("text.zig") },
    .{ "treeview", @import("treeview.zig") },
    .{ "ttk", @import("ttk.zig") },
    .{ "ttk-range", @import("ttk-range.zig") },
    .{ "tooltip", @import("tooltip.zig") },
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len == 2) {
        inline for (examples) |e| {
            if (std.mem.eql(u8, args[1], e[0])) return e[1].main(init);
        }
    }
    std.debug.print("usage: ztk-widget-examples NAME\n", .{});
    std.process.exit(2);
}
