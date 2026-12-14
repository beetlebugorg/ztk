//! Tests of the look of the entry widgets (#763): -justify places the
//! text in a field wider than the text, and the classic entry and
//! spinbox draw the ring of -highlightthickness, and so do the message,
//! labelframe, and menubutton (#787).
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

/// The colors of the left column of the border of `path`, from the top
/// down, as one hash.
fn borderSig(h: *Harness, path: []const u8) u64 {
    const w = h.app.find(path).?;
    var hs = std.hash.Wyhash.init(0);
    var y = w.geom.y;
    while (y < w.geom.y + w.geom.h) : (y += 1) {
        var x = w.geom.x;
        while (x < w.geom.x + 3) : (x += 1) hs.update(&px(h, @intCast(x), @intCast(y)));
        var x2 = w.geom.x + w.geom.w - 3;
        while (x2 < w.geom.x + w.geom.w) : (x2 += 1) hs.update(&px(h, @intCast(x2), @intCast(y)));
    }
    return hs.final();
}

test "entry look: each -relief of the classic entry and spinbox has its own border" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\foreach c {entry spinbox} n {e s} {
        \\    foreach r {flat raised sunken groove ridge solid} {
        \\        $c .$n$r -relief $r -borderwidth 3 -width 10
        \\        pack .$n$r -pady 4
        \\    }
        \\}
        \\focus .
        \\update
    );
    const rs = [_][]const u8{ "flat", "raised", "sunken", "groove", "ridge", "solid" };
    for ([_][]const u8{ "e", "s" }) |n| {
        var sigs: [rs.len]u64 = undefined;
        for (rs, 0..) |r, i| {
            var buf: [16]u8 = undefined;
            sigs[i] = borderSig(&h, try std.fmt.bufPrint(&buf, ".{s}{s}", .{ n, r }));
        }
        for (0..rs.len) |i| for (i + 1..rs.len) |j| {
            t.expect(sigs[i] != sigs[j]) catch |e| {
                std.debug.print("{s}: {s} and {s} look the same\n", .{ n, rs[i], rs[j] });
                return e;
            };
        };
    }
}

/// A hash of the right part of `path`, where the spinbox has its buttons.
fn buttonSig(h: *Harness, path: []const u8) u64 {
    const w = h.app.find(path).?;
    var hs = std.hash.Wyhash.init(0);
    var y = w.geom.y + 2;
    while (y < w.geom.y + w.geom.h - 2) : (y += 1) {
        var x = w.geom.x + w.geom.w - 18;
        while (x < w.geom.x + w.geom.w - 2) : (x += 1) hs.update(&px(h, @intCast(x), @intCast(y)));
    }
    return hs.final();
}

test "entry look: the button options of the classic spinbox change the buttons" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\spinbox .a
        \\spinbox .b -buttonbackground #ff8800
        \\spinbox .c -buttonuprelief sunken
        \\spinbox .d -buttondownrelief sunken
        \\spinbox .e -buttonuprelief raised -buttondownrelief raised
        \\pack .a .b .c .d .e -pady 4
        \\focus .
        \\update
    );
    const ps = [_][]const u8{ ".a", ".b", ".c", ".d", ".e" };
    var sigs: [ps.len]u64 = undefined;
    for (ps, 0..) |p, i| sigs[i] = buttonSig(&h, p);
    for (0..ps.len) |i| for (i + 1..ps.len) |j| {
        t.expect(sigs[i] != sigs[j]) catch |e| {
            std.debug.print("{s} and {s} look the same\n", .{ ps[i], ps[j] });
            return e;
        };
    };
}

test "entry look: the message, labelframe, and menubutton draw the highlight ring (#787)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\. configure -background white
        \\message .m -text Hi -highlightthickness 4 -highlightbackground #ff0000
        \\labelframe .l -text L -width 40 -height 30 -highlightthickness 4 -highlightbackground #ff0000
        \\menubutton .b -text M -highlightthickness 4 -highlightbackground #ff0000
        \\pack .m .l .b -padx 10 -pady 10
        \\focus .
        \\update
    );
    for ([_][]const u8{ ".m", ".l", ".b" }) |p| {
        const w = h.app.find(p).?;
        const at = px(&h, @intCast(w.geom.x + 1), @intCast(w.geom.y + w.geom.h - 2));
        t.expect(at[0] > 200 and at[1] < 60 and at[2] < 60) catch |e| {
            std.debug.print("{s}: {any}\n", .{ p, at });
            return e;
        };
    }
}

test "entry look: -indicatoron 0 of the script hides the chevron of a menubutton (#787)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\menubutton .a -text M -background white -foreground white
        \\menubutton .b -text M -background white -foreground white -indicatoron 0
        \\pack .a .b
        \\update
    );
    var counts: [2]usize = .{ 0, 0 };
    for ([_][]const u8{ ".a", ".b" }, 0..) |p, k| {
        const w = h.app.find(p).?;
        const ox: usize = @intCast(w.geom.x);
        const oy: usize = @intCast(w.geom.y);
        const x0: usize = @intCast(@divTrunc(w.geom.w * 2, 3));
        for (x0..@intCast(w.geom.w - 3)) |x| for (3..@intCast(w.geom.h - 3)) |y| {
            const c = px(&h, ox + x, oy + y);
            if (@as(u32, c[0]) + c[1] + c[2] < 700) counts[k] += 1;
        };
    }
    try t.expect(counts[0] > 0);
    try t.expectEqual(@as(usize, 0), counts[1]);
}
