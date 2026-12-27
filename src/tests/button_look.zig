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

test "button look: the ring has -highlightcolor with the focus and adds to the size (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\button .a -text Ring
        \\button .b -text Ring -highlightthickness 3 -highlightbackground #ff0000 -highlightcolor #0000ff
        \\pack .a .b -padx 10 -pady 10
        \\focus -force .b
        \\update
    );
    const a = h.app.find(".a").?;
    const w = h.app.find(".b").?;
    try t.expectEqual(a.geom.w + 6, w.geom.w);
    try t.expectEqual(a.geom.h + 6, w.geom.h);
    const at = px(&h, w.geom.x + 1, w.geom.y + @divTrunc(w.geom.h, 2));
    // The focus outline of the theme can blend over the ring: blue wins.
    t.expect(at[2] > 200 and @as(i32, at[2]) - at[0] > 80) catch |e| {
        std.debug.print(".b focus: {any}\n", .{at});
        return e;
    };
}

/// A hash of the pixels of a widget.
fn hashOf(h: *Harness, path: []const u8) u64 {
    const w = h.app.find(path).?;
    var hs = std.hash.Wyhash.init(0);
    var y = w.geom.y;
    while (y < w.geom.y + w.geom.h) : (y += 1) {
        var x = w.geom.x;
        while (x < w.geom.x + w.geom.w) : (x += 1) hs.update(&px(h, x, y));
    }
    return hs.final();
}

test "button look: setting the default -highlightthickness or -selectcolor again changes nothing (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\foreach c {button label checkbutton radiobutton} {
        \\    $c .d$c -text Same
        \\    $c .e$c -text Same -highlightthickness [.d$c cget -highlightthickness]
        \\    pack .d$c .e$c
        \\}
        \\checkbutton .s1 -text Sel
        \\checkbutton .s2 -text Sel -selectcolor [.s1 cget -selectcolor]
        \\pack .s1 .s2
        \\.s1 select; .s2 select
        \\focus .
        \\update
    );
    for ([_][2][]const u8{ .{ ".dbutton", ".ebutton" }, .{ ".dlabel", ".elabel" }, .{ ".dcheckbutton", ".echeckbutton" }, .{ ".dradiobutton", ".eradiobutton" }, .{ ".s1", ".s2" } }) |pr| {
        const d = h.app.find(pr[0]).?;
        const e = h.app.find(pr[1]).?;
        try t.expectEqual(d.geom.w, e.geom.w);
        try t.expectEqual(d.geom.h, e.geom.h);
        t.expectEqual(hashOf(&h, pr[0]), hashOf(&h, pr[1])) catch |err| {
            std.debug.print("{s} differs\n", .{pr[1]});
            return err;
        };
    }
}

test "button look: a disabled checkbutton dims the mark on -selectcolor (#744)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\checkbutton .a -text Sel -selectcolor #fde68a
        \\checkbutton .b -text Sel -selectcolor #fde68a -state disabled
        \\pack .a .b
        \\.a select; .b select
        \\update
    );
    // The mark is black on a light fill: the disabled one has less dark ink.
    var dark: [2]usize = .{ 0, 0 };
    for ([_][]const u8{ ".a", ".b" }, 0..) |p, k| {
        const w = h.app.find(p).?;
        var y = w.geom.y;
        while (y < w.geom.y + w.geom.h) : (y += 1) {
            var x = w.geom.x;
            while (x < w.geom.x + 22) : (x += 1) {
                const c = px(&h, x, y);
                if (@as(u32, c[0]) + c[1] + c[2] < 150) dark[k] += 1;
            }
        }
    }
    t.expect(dark[0] > 5 and dark[1] < dark[0]) catch |e| {
        std.debug.print("dark ink {any}\n", .{dark});
        return e;
    };
}
