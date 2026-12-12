// The flex-page example of docs/flex.md in Zig: a header, three columns, and a footer, from the CSS of two frames.
// Copyright (c) 2026 Jeremy Collins
// SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    const root = ui.root();
    try ui.title("Page");
    _ = try ui.styleAdd(
        \\Frame.page { display: flex; flex-direction: column; }
        \\Frame.page > Label { padding: 8px; background-color: var(--accent); color: var(--accent-fg); }
        \\Frame.middle { display: flex; flex: 1; gap: 8px; padding: 8px; }
        \\Frame.middle > Label { width: 80px; border: 1px solid var(--border); border-radius: 6px; }
        \\Frame.middle > Label.main { flex: 1; }
    );
    const page = try ztk.Frame.create(&ui, root, .{});
    try page.widget.classAdd("page");
    try page.pack(.{ .fill = .both, .expand = true });
    _ = try ztk.Label.create(&ui, page.widget, .{ .text = "Header" });
    const middle = try ztk.Frame.create(&ui, page.widget, .{});
    try middle.widget.classAdd("middle");
    _ = try ztk.Label.create(&ui, middle.widget, .{ .text = "Nav" });
    const main_ = try ztk.Label.create(&ui, middle.widget, .{ .text = "Content" });
    try main_.widget.classAdd("main");
    _ = try ztk.Label.create(&ui, middle.widget, .{ .text = "Side" });
    _ = try ztk.Label.create(&ui, page.widget, .{ .text = "Footer" });
    try ui.run();
}
