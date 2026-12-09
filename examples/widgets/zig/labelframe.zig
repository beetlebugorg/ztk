// The labelframe example of docs/widgets/basic.md in Zig.
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

fn tipRead(tip: *ztk.Labelframe, _: ztk.Press) void {
    tip.set(.{ .text = "Tip read" }) catch {};
}

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Printer tips");
    var tip = try ztk.Labelframe.create(&ui, root, .{ .text = "Before you print", .padx = 12, .pady = 8 });
    const m = try ztk.Message.create(&ui, tip, .{ .width = 280, .text = "Clean the bed with alcohol, and check that the filament turns freely on its spool. A first layer that sticks well saves the whole print." });
    const ok = try ztk.Button.create(&ui, root, .{ .text = "Got it", .command = .from(&tip, tipRead) });
    try m.pack(.{ .anchor = .w });
    try tip.pack(.{ .fill = .x, .padx = 16, .pady = 16, .pady_bottom = 8 });
    try ok.pack(.{ .anchor = .e, .padx = 16 });
    try ui.run();
}
