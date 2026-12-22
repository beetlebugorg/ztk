//! Tests of the underline and the overstrike of the font of a canvas text
//! (`canvas/fontlines.zig`): the quads of a level, a wrapped, a turned, and
//! a styled text and of a text on a path, and the exports. The text is
//! red, and a line is each red quad that is no glyph.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const scene = @import("../scene.zig");
const t = std.testing;

const setup =
    \\canvas .c -width 400 -height 300 -highlightthickness 0 -borderwidth 0 -background white
    \\pack .c
    \\font create Both -family Helvetica -size -24 -underline 1 -overstrike 1
    \\proc show {args} { .c delete all; set id [.c create text {*}$args -tags on]; update; set id }
    \\proc count {s part} { expr {([string length $s] - [string length [string map [list $part {}] $s]]) / [string length $part]} }
    \\
;

/// The red quads of the last scene that are no glyph, from the top down,
/// as left, top, right, and bottom in logical pixels.
fn lines(h: *Harness, scale: f32, buf: [][4]f32) [][4]f32 {
    var n: usize = 0;
    for (h.app.lastScene().quads.items) |q| {
        if (!(q.fill[0] > 0.9 and q.fill[1] < 0.1 and q.fill[2] < 0.1 and q.fill[3] > 0.3)) continue;
        if (q.kind == @backingInt(scene.Kind.glyph)) continue;
        if (n == buf.len) break;
        buf[n] = .{ q.rect[0] / scale, q.rect[1] / scale, (q.rect[0] + q.rect[2]) / scale, (q.rect[1] + q.rect[3]) / scale };
        n += 1;
    }
    std.mem.sort([4]f32, buf[0..n], {}, struct {
        fn less(_: void, a: [4]f32, b: [4]f32) bool {
            return if (a[1] == b[1]) a[0] < b[0] else a[1] < b[1];
        }
    }.less);
    return buf[0..n];
}

fn num(h: *Harness, script: []const u8) !f32 {
    return std.fmt.parseFloat(f32, try h.eval(script));
}

/// The rows of the lines of `Both` from the base line: the top of the
/// underline and of the overstrike, and the thickness, as a label has them.
fn rows(h: *Harness) ![3]f32 {
    const asc: i32 = @intFromFloat(try num(h, "font metrics Both -ascent"));
    const ls: i32 = @intFromFloat(try num(h, "font metrics Both -linespace"));
    const th = @max(1, @divTrunc(ls + 8, 16));
    return .{ 1, @floatFromInt(-@divTrunc(asc * 3, 10) - @divTrunc(th, 2)), @floatFromInt(th) };
}

fn expectBox(want: [4]f32, got: [4]f32, tol: f32) !void {
    for (want, got) |a, b| t.expectApproxEqAbs(a, b, tol) catch |e| {
        std.debug.print("want {any}, got {any}\n", .{ want, got });
        return e;
    };
}

test "canvas font lines: a level text has them in its color, over its width" {
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval(setup);
        const r = try rows(&h);
        const asc = try num(&h, "font metrics Both -ascent");
        const wd = try num(&h, "font measure Both {ab cd}");
        var buf: [16][4]f32 = undefined;
        // A named font, the words of a font, and the options of a font.
        for ([_][]const u8{ "Both", "{Helvetica -24 underline overstrike}", "{-family Helvetica -size -24 -underline 1 -overstrike 1}" }) |font| {
            var line: [200]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&line, "show 20 30 -anchor nw -fill red -text {{ab cd}} -font {s}", .{font}));
            const got = lines(&h, scale, &buf);
            try t.expectEqual(@as(usize, 2), got.len);
            const base = 30 + asc;
            // An edge is on the nearest device pixel.
            try expectBox(.{ 20, base + r[1], 20 + wd, base + r[1] + r[2] }, got[0], 1.01);
            try expectBox(.{ 20, base + r[0], 20 + wd, base + r[0] + r[2] }, got[1], 1.01);
            for (got) |g| for (g) |v| try t.expectApproxEqAbs(@round(v * scale), v * scale, 0.01);
        }
        _ = try h.eval("show 20 30 -anchor nw -fill red -text ab -font {Helvetica -24 underline}");
        try t.expectEqual(@as(usize, 1), lines(&h, scale, &buf).len);
        // No line: a font with none, an empty fill, and an empty text.
        for ([_][]const u8{ "-text ab -fill red -font {Helvetica -24}", "-text ab -fill {} -font Both", "-text {} -fill red -font Both" }) |o| {
            var line: [200]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&line, "show 20 30 {s}", .{o}));
            try t.expectEqual(@as(usize, 0), lines(&h, scale, &buf).len);
        }
    }
}

test "canvas font lines: the box of the item stays, and the default font can have a line" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    try t.expectEqualStrings("1", try h.eval("show 20 30 -text {ab cd} -font {Helvetica -24}; set a [.c bbox on]; show 20 30 -text {ab cd} -font Both; expr {$a eq [.c bbox on]}"));
    _ = try h.eval("font configure TkDefaultFont -underline 1; show 20 30 -text ab -fill red");
    var buf: [16][4]f32 = undefined;
    try t.expectEqual(@as(usize, 1), lines(&h, 1, &buf).len);
}

test "canvas font lines: each line of a text has its own, and a tab has none" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    var buf: [16][4]f32 = undefined;
    _ = try h.eval("show 20 30 -anchor nw -fill red -font {Helvetica -24 underline} -justify right -text \"wide line\\n\\nab\"");
    const wide = try num(&h, "font measure Both {wide line}");
    const ab = try num(&h, "font measure Both ab");
    const got = lines(&h, 1, &buf);
    // The empty line has none.
    try t.expectEqual(@as(usize, 2), got.len);
    try t.expectApproxEqAbs(20 + wide, got[0][2], 1.01);
    try t.expectApproxEqAbs(20 + wide - ab, got[1][0], 1.01);
    try t.expectApproxEqAbs(20 + wide, got[1][2], 1.01);
    try t.expectApproxEqAbs(2 * try num(&h, "font metrics Both -linespace"), got[1][1] - got[0][1], 0.01);
    // The wrap.
    _ = try h.eval("show 20 30 -anchor nw -fill red -font {Helvetica -24 underline} -width [expr {[font measure Both wide] + 4}] -text {wide line}");
    try t.expectEqual(@as(usize, 2), lines(&h, 1, &buf).len);
    _ = try h.eval("show 20 30 -anchor nw -fill red -font {Helvetica -24 underline} -text \"ab\\tc\"");
    const tab = lines(&h, 1, &buf);
    try t.expectEqual(@as(usize, 2), tab.len);
    try t.expectApproxEqAbs(20 + ab, tab[0][2], 1.01);
    try t.expect(tab[1][0] > tab[0][2] + 5);
}

test "canvas font lines: they turn with the text and keep the stipple" {
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval(setup);
        const r = try rows(&h);
        const asc = try num(&h, "font metrics Both -ascent");
        const wd = try num(&h, "font measure Both {ab cd}");
        var buf: [16][4]f32 = undefined;
        // Down the page: the base line is on the left of the point.
        _ = try h.eval("show 200 30 -anchor nw -fill red -text {ab cd} -font {Helvetica -24 underline} -angle 270");
        const a = lines(&h, scale, &buf);
        try t.expectEqual(@as(usize, 1), a.len);
        try expectBox(.{ 200 - asc - r[0] - r[2], 30, 200 - asc - r[0], 30 + wd }, a[0], 1.01);
        // A move, and two times the size.
        _ = try h.eval("show 20 30 -anchor nw -fill red -text {ab cd} -font {Helvetica -24 overstrike} -transform {2 0 0 2 10 0}");
        const b = lines(&h, scale, &buf);
        try t.expectEqual(@as(usize, 1), b.len);
        const y = 60 + 2 * (asc + r[1]);
        try expectBox(.{ 50, y, 50 + 2 * wd, y + 2 * r[2] }, b[0], 2.01);
        _ = try h.eval("show 20 30 -anchor nw -fill red -text {ab cd} -font Both -stipple gray50");
        try t.expect(lines(&h, scale, &buf).len > 0);
    }
}

test "canvas font lines: each span has the lines of its own font" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    const r = try rows(&h);
    var buf: [16][4]f32 = undefined;
    // The middle span has the font of the item, with one underline.
    _ = try h.eval("show 20 30 -anchor nw -fill red -font {Helvetica -24 underline} -spans {{ab font {Helvetica -24}} {cd underline 1 baseline 6} {ef fill blue}}");
    const got = lines(&h, 1, &buf);
    try t.expectEqual(@as(usize, 1), got.len);
    const x = 20 + try num(&h, "font measure Both ab");
    try t.expectApproxEqAbs(x, got[0][0], 1.01);
    try t.expectApproxEqAbs(x + try num(&h, "font measure Both cd"), got[0][2], 1.01);
    // The base line of the item is 6 pixels lower than that of the span.
    try t.expectApproxEqAbs(30 + try num(&h, "font metrics Both -ascent") + r[0], got[0][1], 1.01);
}

test "canvas font lines: a text on a path has one shape for each line" {
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var h: Harness = undefined;
        try h.init();
        defer h.deinit();
        h.head.setScale(h.win, scale);
        _ = try h.eval(setup ++
            \\proc on {args} { .c delete all; .c create line 0 100 400 100 -tags base -fill {}; .c create text 0 0 -along base -alongoffset 50 -anchor w -fill red {*}$args -tags on; update }
        );
        const r = try rows(&h);
        const wd = try num(&h, "font measure Both {ab cd}");
        var buf: [16][4]f32 = undefined;
        _ = try h.eval("on -text {ab cd} -font Both");
        const got = lines(&h, scale, &buf);
        try t.expectEqual(@as(usize, 2), got.len);
        try expectBox(.{ 50, 100 + r[1], 50 + wd, 100 + r[1] + r[2] }, got[0], 1.01);
        try expectBox(.{ 50, 100 + r[0], 50 + wd, 100 + r[0] + r[2] }, got[1], 1.01);
        _ = try h.eval("on -text {ab cd} -font {Helvetica -24}");
        try t.expectEqual(@as(usize, 0), lines(&h, scale, &buf).len);
        // Two spans of three have a line, and each one is its own shape.
        _ = try h.eval("on -spans {{ab font Both} {cd font {Helvetica -24}} {ef font {Helvetica -24 overstrike}}}");
        try t.expectEqual(@as(usize, 3), lines(&h, scale, &buf).len);
        // Off the path no line shows.
        _ = try h.eval("on -text {ab cd} -font Both; .c itemconfigure on -alongoffset 2000; update");
        try t.expectEqual(@as(usize, 0), lines(&h, scale, &buf).len);
    }
}

test "canvas font lines: the exports have them" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup ++
        \\set area {-x 0 -y 0 -width 400 -height 300}
        \\proc svg {} { .c svg {*}$::area }
        \\proc ps {args} { set p [.c postscript {*}$::area {*}$args]; string range $p [string first "%%EndSetup" $p] end }
        \\proc on {args} { .c delete all; .c create line 0 100 400 100 -tags base -fill {}; .c create text 0 0 -along base -alongoffset 50 -anchor w -fill red {*}$args -tags on }
    );
    for ([_][2][]const u8{
        .{ "show 20 30 -fill #ff0000 -text ab -font {Helvetica -24}; list [count [svg] <rect] [count [ps -dialect ztk] rectfill]", "0 0" },
        .{ "show 20 30 -fill #ff0000 -text ab -font Both; list [count [svg] <rect] [count [ps -dialect ztk] rectfill]", "2 2" },
        .{ "show 20 30 -fill #ff0000 -text ab -font Both -angle 30; list [count [svg] <rect] [count [ps -dialect ztk] rectfill]", "2 2" },
        .{ "show 20 30 -fill #ff0000 -spans {{ab font Both} {cd font {Helvetica 9} underline 1}}; list [count [svg] <rect] [count [ps -dialect ztk] rectfill]", "3 3" },
        .{ "show 20 30 -fill #ff0000 -text ab -font Both; string range [.c pdf {*}$area] 0 4", "%PDF-" },
        .{ "on -text ab -font Both; list [count [ps -dialect ztk] {closepath fill}] [count [svg] <textPath]", "2 1" },
        .{ "set a [count [svg] <path]; on -text ab -font {Helvetica -24}; expr {$a - [count [svg] <path]}", "2" },
        // The form of Tk has no line of a font, as in wish.
        .{ "show 20 30 -text ab -font {Helvetica -24}; set a [ps -dialect tk]; show 20 30 -text ab -font Both; expr {$a eq [ps -dialect tk]}", "1" },
    }) |c| {
        t.expectEqualStrings(c[1], try h.eval(c[0])) catch |e| {
            std.debug.print("script {s}\n", .{c[0]});
            return e;
        };
    }
}
