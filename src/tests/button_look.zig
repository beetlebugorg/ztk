//! Tests of options of the classic button, label, checkbutton, and
//! radiobutton that the modern theme drew with no change (#744): the
//! ring of -highlightthickness, -wraplength of a checkbutton and a
//! radiobutton, and -selectcolor of a selected indicator.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

fn px(h: *Harness, x: i32, y: i32) [3]u8 {
    const img = h.head.image(h.win).?;
    const i: usize = (@as(usize, @intCast(y)) * img.width + @as(usize, @intCast(x))) * 4;
    return img.pixels[i..][0..3].*;
}

test "button look: button, label, checkbutton, and radiobutton draw the highlight ring (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\foreach {p c} {.b button .l label .c checkbutton .r radiobutton} {
        \\    $c $p -text Ring -highlightthickness 3 -highlightbackground #ff0000
        \\    pack $p -padx 10 -pady 10
        \\}
        \\focus .
        \\update
    );
    for ([_][]const u8{ ".b", ".l", ".c", ".r" }) |p| {
        const w = h.app.find(p).?;
        const at = px(&h, w.geom.x + 1, w.geom.y + @divTrunc(w.geom.h, 2));
        t.expect(at[0] > 200 and at[1] < 60 and at[2] < 60) catch |e| {
            std.debug.print("{s}: {any}\n", .{ p, at });
            return e;
        };
    }
}

/// The number of rows with dark ink in the widget.
fn inkRows(h: *Harness, path: []const u8) usize {
    const w = h.app.find(path).?;
    var n: usize = 0;
    var y = w.geom.y;
    while (y < w.geom.y + w.geom.h) : (y += 1) {
        var x = w.geom.x + 24;
        while (x < w.geom.x + w.geom.w) : (x += 1) {
            const p = px(h, x, y);
            if (@as(u32, p[0]) + p[1] + p[2] < 300) {
                n += 1;
                break;
            }
        }
    }
    return n;
}

test "button look: -wraplength wraps the text of a checkbutton and a radiobutton (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\checkbutton .c1 -text {A text that is long enough to wrap} -background white
        \\checkbutton .c2 -text {A text that is long enough to wrap} -background white -wraplength 60
        \\radiobutton .r2 -text {A text that is long enough to wrap} -background white -wraplength 60
        \\pack .c1 .c2 .r2 -anchor w
        \\update
    );
    const one = inkRows(&h, ".c1");
    for ([_][]const u8{ ".c2", ".r2" }) |p| {
        const n = inkRows(&h, p);
        t.expect(n > 2 * one) catch |e| {
            std.debug.print("{s}: {d} rows, one line {d}\n", .{ p, n, one });
            return e;
        };
    }
}

test "button look: -selectcolor fills a selected indicator (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\checkbutton .c -text Sel -selectcolor #00ff00
        \\radiobutton .r -text Sel -selectcolor #00ff00 -value 1 -variable v
        \\pack .c .r
        \\.c select
        \\.r select
        \\update
    );
    for ([_][]const u8{ ".c", ".r" }) |p| {
        const w = h.app.find(p).?;
        var green: usize = 0;
        var y = w.geom.y;
        while (y < w.geom.y + w.geom.h) : (y += 1) {
            var x = w.geom.x;
            while (x < w.geom.x + w.geom.w) : (x += 1) {
                const c = px(&h, x, y);
                if (c[1] > 200 and c[0] < 60 and c[2] < 60) green += 1;
            }
        }
        t.expect(green > 20) catch |e| {
            std.debug.print("{s}: {d} green pixels\n", .{ p, green });
            return e;
        };
    }
}
