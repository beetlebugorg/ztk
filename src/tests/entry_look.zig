//! Tests of the look of the entry widgets (#763): -justify places the
//! text in a field wider than the text, and the classic entry and
//! spinbox draw the ring of -highlightthickness.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn px(h: *Harness, x: usize, y: usize) [3]u8 {
    const img = h.head.image(h.win).?;
    return img.pixels[(y * img.width + x) * 4 ..][0..3].*;
}

fn dark(p: [3]u8) bool {
    return @as(u32, p[0]) + p[1] + p[2] < 300;
}

/// The first and the last column with dark ink in the middle rows of
/// the widget, inside its border.
fn inkSpan(h: *Harness, path: []const u8) [2]i32 {
    const w = h.app.find(path).?;
    var lo: i32 = std.math.maxInt(i32);
    var hi: i32 = -1;
    var y = w.geom.y + 6;
    while (y < w.geom.y + w.geom.h - 6) : (y += 1) {
        var x = w.geom.x + 6;
        while (x < w.geom.x + w.geom.w - 6) : (x += 1) {
            if (dark(px(h, @intCast(x), @intCast(y)))) {
                lo = @min(lo, x - w.geom.x);
                hi = @max(hi, x - w.geom.x);
            }
        }
    }
    return .{ lo, hi };
}

test "entry look: -justify places the text in each entry widget" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\set v Ada
        \\foreach c {entry ttk::entry spinbox ttk::spinbox ttk::combobox} n {e te s ts tc} {
        \\    foreach j {left center right} {
        \\        $c .$n$j -textvariable v -width 24 -justify $j
        \\        pack .$n$j -pady 2
        \\    }
        \\}
        \\focus .
        \\update
    );
    for ([_][]const u8{ "e", "te", "s", "ts", "tc" }) |n| {
        var b1: [16]u8 = undefined;
        var b2: [16]u8 = undefined;
        var b3: [16]u8 = undefined;
        const l = inkSpan(&h, try std.fmt.bufPrint(&b1, ".{s}left", .{n}));
        const c = inkSpan(&h, try std.fmt.bufPrint(&b2, ".{s}center", .{n}));
        const r = inkSpan(&h, try std.fmt.bufPrint(&b3, ".{s}right", .{n}));
        t.expect(l[0] + 20 < c[0] and c[0] + 20 < r[0]) catch |e| {
            std.debug.print("{s}: left {any} center {any} right {any}\n", .{ n, l, c, r });
            return e;
        };
    }
}

test "entry look: the classic entry and spinbox draw the highlight ring" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\entry .e -highlightthickness 4 -highlightbackground #ff0000 -highlightcolor #0000ff
        \\spinbox .s -highlightthickness 4 -highlightbackground #ff0000 -highlightcolor #0000ff
        \\pack .e .s -padx 10 -pady 10
        \\focus .
        \\update
    );
    for ([_][]const u8{ ".e", ".s" }) |p| {
        const w = h.app.find(p).?;
        // The outer ring has the color of -highlightbackground with no focus.
        const at = px(&h, @intCast(w.geom.x + 1), @intCast(w.geom.y + @divTrunc(w.geom.h, 2)));
        t.expect(at[0] > 200 and at[1] < 60 and at[2] < 60) catch |e| {
            std.debug.print("{s}: no focus {any}\n", .{ p, at });
            return e;
        };
    }
    _ = try h.eval("focus -force .e; update");
    const w = h.app.find(".e").?;
    const at = px(&h, @intCast(w.geom.x + 1), @intCast(w.geom.y + @divTrunc(w.geom.h, 2)));
    t.expect(at[2] > 200 and at[0] < 60) catch |e| {
        std.debug.print(".e: focus {any}\n", .{at});
        return e;
    };
}
