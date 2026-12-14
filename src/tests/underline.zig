//! Tests of `-underline` (#1069): label, button, checkbutton, radiobutton,
//! menubutton, their ttk forms, and the tabs of ttk::notebook draw a line
//! under the letter of the index.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The pixels that change in the box of `path` when `set` runs: their
/// count, and the count of rows that have them.
fn change(h: *Harness, path: []const u8, set: []const u8) ![2]usize {
    const w = h.app.find(path).?;
    const before = try t.allocator.dupe(u8, h.head.image(h.win).?.pixels);
    defer t.allocator.free(before);
    _ = try h.eval(set);
    const img = h.head.image(h.win).?;
    var n: usize = 0;
    var rows: usize = 0;
    var y: usize = @intCast(@max(w.geom.y, 0));
    while (y < @as(usize, @intCast(w.geom.y + w.geom.h))) : (y += 1) {
        var in_row = false;
        var x: usize = @intCast(@max(w.geom.x, 0));
        while (x < @as(usize, @intCast(w.geom.x + w.geom.w))) : (x += 1) {
            const i = (y * img.width + x) * 4;
            if (!std.mem.eql(u8, before[i..][0..3], img.pixels[i..][0..3])) {
                n += 1;
                in_row = true;
            }
        }
        if (in_row) rows += 1;
    }
    return .{ n, rows };
}

test "underline: a line under the letter of each widget and tab" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\label .l -text Password
        \\button .b -text Connect
        \\checkbutton .c -text Remember
        \\radiobutton .r -text Server
        \\menubutton .m -text Options
        \\ttk::label .tl -text Password
        \\ttk::button .tb -text Connect
        \\ttk::checkbutton .tc -text Remember
        \\ttk::notebook .n
        \\.n add [frame .n.f -width 80 -height 20] -text Files
        \\pack .l .b .c .r .m .tl .tb .tc .n -pady 4
        \\update
    );
    for ([_][]const u8{ ".l", ".b", ".c", ".r", ".m", ".tl", ".tb", ".tc" }) |p| {
        var buf: [64]u8 = undefined;
        const got = try change(&h, p, try std.fmt.bufPrint(&buf, "{s} configure -underline 1; update", .{p}));
        // A short line on one row: the width of the letter a, e, o.
        t.expect(got[0] >= 2 and got[1] == 1) catch |e| {
            std.debug.print("{s}: {d} pixels on {d} rows\n", .{ p, got[0], got[1] });
            return e;
        };
    }
    const tab = try change(&h, ".n", ".n tab 0 -underline 0; update");
    try t.expect(tab[0] >= 2 and tab[1] == 1);
    // -1 draws no line again.
    const off = try change(&h, ".l", ".l configure -underline -1; update");
    try t.expect(off[0] >= 2 and off[1] == 1);
    const none = try change(&h, ".l", ".l configure -underline 20; update");
    try t.expectEqual(@as(usize, 0), none[0]);
}
