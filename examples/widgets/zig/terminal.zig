// The terminal example of docs/widgets/terminal.md in Zig: the shell of
// ztcl in a terminal widget.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("ztcl shell");
    const t = try ztk.Terminal.create(&ui, root, .{ .shell = true, .width = 60, .height = 14 });
    try t.pack(.{ .fill = .both, .expand = true });
    try t.widget.focus();
    try ui.run();
}
