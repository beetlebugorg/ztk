//! Tests of `-underline`: the line under one letter of a label, a
//! button, a check button, a radio button, a menubutton, their ttk forms,
//! a tab of a notebook, and an entry of a menu. A test draws the widget
//! with the option and with -1, and the two pictures must differ in one
//! row only, the row of the line, below the letter.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const testing_h = @import("../testing.zig");
const Image = @import("../render/renderer.zig").Image;
const t = std.testing;

/// Draws `script` (with `UL` in place of the index) twice, with `under`
/// and with -1, and gives the box of the pixels that differ.
const Box = struct { x0: usize, x1: usize, y0: usize, y1: usize, n: usize };

fn diffBox(script: []const u8, under: []const u8) !Box {
    var imgs: [2]Image = undefined;
    var bufs: [2]?[]u8 = .{ null, null };
    defer for (bufs) |b| if (b) |p| t.allocator.free(p);
    for (&imgs, [_][]const u8{ under, "-1" }, 0..) |*img, u, k| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        const s = try std.mem.replaceOwned(u8, t.allocator, script, "UL", u);
        defer t.allocator.free(s);
        _ = try h.eval(s);
        try h.update();
        const src = h.head.image(h.win).?;
        bufs[k] = try t.allocator.dupe(u8, src.pixels);
        img.* = .{ .width = src.width, .height = src.height, .pixels = bufs[k].? };
    }
    var r: Box = .{ .x0 = std.math.maxInt(usize), .x1 = 0, .y0 = std.math.maxInt(usize), .y1 = 0, .n = 0 };
    try t.expectEqual(imgs[0].width, imgs[1].width);
    for (0..imgs[0].height) |y| for (0..imgs[0].width) |x| {
        const i = (y * imgs[0].width + x) * 4;
        if (std.mem.eql(u8, imgs[0].pixels[i..][0..4], imgs[1].pixels[i..][0..4])) continue;
        r.n += 1;
        r.x0 = @min(r.x0, x);
        r.x1 = @max(r.x1, x);
        r.y0 = @min(r.y0, y);
        r.y1 = @max(r.y1, y);
    };
    return r;
}

/// The line is one row, a few pixels wide.
fn expectLine(script: []const u8, under: []const u8) !void {
    const r = try diffBox(script, under);
    errdefer std.debug.print("{s}: {any}\n", .{ script, r });
    try t.expect(r.n > 0);
    try t.expectEqual(r.y0, r.y1);
    try t.expect(r.x1 - r.x0 + 1 >= 3 and r.x1 - r.x0 + 1 <= 16);
}

test "underline: a line under one letter of each kind of widget" {
    try expectLine("label .w -text Password -underline UL; pack .w", "4");
    try expectLine("button .w -text Connect -underline UL; pack .w", "0");
    try expectLine("checkbutton .w -text Remember -underline UL; pack .w", "2");
    try expectLine("radiobutton .w -text Remember -underline UL; pack .w", "2");
    try expectLine("menubutton .w -text File -underline UL; pack .w", "0");
    try expectLine("ttk::label .w -text Password -underline UL; pack .w", "4");
    try expectLine("ttk::button .w -text Connect -underline UL; pack .w", "0");
    try expectLine("ttk::checkbutton .w -text Remember -underline UL; pack .w", "2");
    try expectLine("ttk::radiobutton .w -text Remember -underline UL; pack .w", "2");
    try expectLine("ttk::labelframe .w -text Options -underline UL; frame .w.f -width 60 -height 20; pack .w.f; pack .w", "0");
    try expectLine("ttk::notebook .n; ttk::frame .n.a; .n add .n.a -text General -underline UL; pack .n", "0");
    try expectLine("menu .mb; menu .mb.f; .mb add cascade -label File -menu .mb.f -underline UL; . configure -menu .mb; frame .x -width 100 -height 20; pack .x", "1");
}

test "underline: the index counts characters, and wraps keep their letter" {
    // The second letter of a text that starts with two bytes.
    const a = try diffBox("label .w -text \u{e9}t\u{e9} -underline UL; pack .w", "1");
    const b = try diffBox("label .w -text \u{e9}t\u{e9} -underline UL; pack .w", "0");
    try t.expect(a.x0 > b.x1);
    // Past the end, or on the line break, there is no line.
    try t.expectEqual(@as(usize, 0), (try diffBox("label .w -text ab -underline UL; pack .w", "2")).n);
    try t.expectEqual(@as(usize, 0), (try diffBox("label .w -text a\\nb -underline UL; pack .w", "1")).n);
    // A letter after a break of -wraplength is on the second line.
    const w = try diffBox("label .w -text {aaaa bbbb} -wraplength 1 -underline UL; pack .w", "6");
    const one = try diffBox("label .w -text {aaaa bbbb} -wraplength 1 -underline UL; pack .w", "1");
    try t.expect(w.y0 > one.y0);
}

test "underline: golden picture of a label and a button" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\::tk::AmpWidget label .l -text "Chat p&assword"
        \\::tk::AmpWidget button .b -text "&Connect"
        \\pack .l .b -padx 8 -pady 4
    );
    try h.update();
    try testing_h.expectGolden("underline-label-button", h.head.image(h.win).?, .{});
}
