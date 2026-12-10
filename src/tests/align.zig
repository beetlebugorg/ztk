//! Tests of the alignment of the widgets in the Ember theme (Q263): in a
//! labelframe, the first painted pixel of each widget is at the content
//! edge, and a slider has the thickness of a progressbar. The test scans
//! the pixels of the headless window, so a theme rule or a painter that
//! adds an inset of its own fails it.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn px(h: *Harness, x: usize, y: usize) [3]u8 {
    const img = h.head.image(h.win).?;
    return img.pixels[(y * img.width + x) * 4 ..][0..3].*;
}

fn differs(a: [3]u8, b: [3]u8) bool {
    var d: u32 = 0;
    for (a, b) |p, q| d += @abs(@as(i32, p) - @as(i32, q));
    return d > 30;
}

/// The first x from `x0` in row `y` whose pixel is not the background.
fn firstInk(h: *Harness, y: usize, x0: usize, bg: [3]u8) ?usize {
    const img = h.head.image(h.win).?;
    var x = x0;
    while (x < img.width) : (x += 1) if (differs(px(h, x, y), bg)) return x;
    return null;
}

/// The count of rows of the run of accent pixels in column `x` from `y0`.
fn barRows(h: *Harness, x: usize, y0: usize, y1: usize, color: [3]u8) usize {
    var n: usize = 0;
    var y = y0;
    while (y < y1) : (y += 1) {
        if (!differs(px(h, x, y), color)) n += 1;
    }
    return n;
}

fn int(h: *Harness, script: []const u8) !usize {
    return std.fmt.parseInt(usize, try h.eval(script), 10);
}

test "align: each widget of a labelframe starts at its content edge" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style theme ember
        \\. configure -background #eeeeee
        \\ttk::labelframe .lf -text Card -padding 10
        \\pack .lf -padx 20 -pady 20 -fill both -expand 1
        \\ttk::entry .lf.e
        \\ttk::checkbutton .lf.c -text Check
        \\ttk::scale .lf.s -from 0 -to 100 -value 50
        \\ttk::progressbar .lf.p -value 50
        \\ttk::notebook .lf.n -height 30
        \\.lf.n add [ttk::frame .lf.n.a] -text Home
        \\pack .lf.e .lf.c .lf.s .lf.p .lf.n -fill x -anchor w -pady 4
        \\wm geometry . 300x320
        \\update
    );
    // The content edge: the left of the entry box, which the theme
    // draws at the edge of the widget.
    const edge = try int(&h, "winfo rootx .lf.e");
    const rows = [_][]const u8{ ".lf.e", ".lf.c", ".lf.s", ".lf.p" };
    for (rows) |w| {
        var buf: [96]u8 = undefined;
        const y = try int(&h, try std.fmt.bufPrint(&buf, "expr {{[winfo rooty {s}] + [winfo height {s}] / 2}}", .{ w, w }));
        // The background of the row: the padding inside the frame.
        const x = firstInk(&h, y, edge - 4, px(&h, edge - 4, y)) orelse return error.NoInk;
        std.testing.expectEqual(edge, x) catch |e| {
            std.debug.print("{s}: first ink at {d}, content edge {d}\n", .{ w, x, edge });
            return e;
        };
    }
    // The notebook: its page and its first tab start at the edge.
    const ny = try int(&h, "expr {[winfo rooty .lf.n] + [winfo height .lf.n] - 8}");
    try t.expectEqual(edge, firstInk(&h, ny, edge - 4, px(&h, edge - 4, ny)).?);
    const ty = try int(&h, "expr {[winfo rooty .lf.n] + 10}");
    try t.expectEqual(edge, firstInk(&h, ty, edge - 4, px(&h, edge - 4, ty)).?);
    // The label of the labelframe starts at the edge of its frame.
    const fx = try int(&h, "winfo rootx .lf");
    const ly = try int(&h, "expr {[winfo rooty .lf] + 6}");
    const lx = firstInk(&h, ly, fx - 4, px(&h, fx - 4, ly)).?;
    try t.expect(lx >= fx and lx <= fx + 1);
    // A slider and a progressbar have one thickness: the accent rows of
    // the fill of each, in a column near their left ends.
    const accent = px(&h, edge + 4, try int(&h, "expr {[winfo rooty .lf.p] + [winfo height .lf.p] / 2}"));
    const sy = try int(&h, "winfo rooty .lf.s");
    const py = try int(&h, "winfo rooty .lf.p");
    const s_rows = barRows(&h, edge + 4, sy, sy + try int(&h, "winfo height .lf.s"), accent);
    const p_rows = barRows(&h, edge + 4, py, py + try int(&h, "winfo height .lf.p"), accent);
    try t.expect(p_rows > 0);
    try t.expectEqual(p_rows, s_rows);
}
