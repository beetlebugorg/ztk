//! Tests of `-spans` of a label (ztk#631): the spans paint in the look of
//! their CSS part, the layout keeps its size, and a label with no spans
//! paints as before.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const Harness = @import("../testing.zig").Harness;
const t = std.testing;

/// The pixels of the widget `path` in the last frame.
fn pixels(h: *Harness, path: []const u8) ![]u8 {
    const img = h.head.image(h.win).?;
    const w = h.app.find(path).?;
    const gw: usize = @intCast(w.geom.w);
    const gh: usize = @intCast(w.geom.h);
    const out = try t.allocator.alloc(u8, gw * gh * 4);
    for (0..gh) |y| {
        const row = (@as(usize, @intCast(w.geom.y)) + y) * img.width + @as(usize, @intCast(w.geom.x));
        @memcpy(out[y * gw * 4 ..][0 .. gw * 4], img.pixels[row * 4 ..][0 .. gw * 4]);
    }
    return out;
}

/// The rows and the columns of the pixels of one color: min y, max y,
/// min x, max x, or null with none.
fn extent(h: *Harness, path: []const u8, px: []const u8, r: u8, g: u8, b: u8) ?[4]usize {
    const gw: usize = @intCast(h.app.find(path).?.geom.w);
    var e: ?[4]usize = null;
    var i: usize = 0;
    while (i + 3 < px.len) : (i += 4) {
        if (px[i] != r or px[i + 1] != g or px[i + 2] != b) continue;
        const x = (i / 4) % gw;
        const y = (i / 4) / gw;
        if (e) |*v| {
            v[0] = @min(v[0], y);
            v[1] = @max(v[1], y);
            v[2] = @min(v[2], x);
            v[3] = @max(v[3], x);
        } else e = .{ y, y, x, x };
    }
    return e;
}

/// The count of yellow pixels of `path` after `script`.
fn yellow(h: *Harness, path: []const u8, script: []const u8) !usize {
    _ = try h.eval(script);
    _ = try h.eval("update");
    try h.update();
    const px = try pixels(h, path);
    defer t.allocator.free(px);
    return count(px, 0xff, 0xff, 0);
}

fn count(px: []const u8, r: u8, g: u8, b: u8) usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i + 3 < px.len) : (i += 4) {
        if (px[i] == r and px[i + 1] == g and px[i + 2] == b) n += 1;
    }
    return n;
}

test "label: -spans paints the parts of the text and keeps the size (ztk#631)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Label::hit { color: #ff0000; background: #ffff00 } }
        \\label .l -text {Find the match} -font {Helvetica 14} -background white -foreground black
        \\ttk::label .t -text {Find the match}
        \\pack .l .t
        \\update
    );
    try h.update();
    const before = try pixels(&h, ".l");
    defer t.allocator.free(before);
    const w0 = try h.eval("winfo reqwidth .l");
    const w0c = try t.allocator.dupe(u8, w0);
    defer t.allocator.free(w0c);
    try t.expectEqual(@as(usize, 0), count(before, 0xff, 0xff, 0));

    _ = try h.eval(".l configure -spans {9 14 hit}; update");
    try h.update();
    try t.expectEqualStrings(w0c, try h.eval("winfo reqwidth .l"));
    const with = try pixels(&h, ".l");
    defer t.allocator.free(with);
    try t.expect(count(with, 0xff, 0xff, 0) > 20);
    try t.expect(!std.mem.eql(u8, before, with));

    // No spans: bit for bit as before.
    _ = try h.eval(".l configure -spans {}; update");
    try h.update();
    const after = try pixels(&h, ".l");
    defer t.allocator.free(after);
    try t.expectEqualSlices(u8, before, after);

    // ttk::label has the option too.
    try t.expectEqualStrings("0 4 hit", try h.eval(".t configure -spans {0 4 hit}; .t cget -spans"));
    try t.expectEqualStrings("bad span list \"0 4\": must be start end part ?start end part ...?", try h.evalError(".l configure -spans {0 4}"));
    try t.expectEqualStrings("bad span list \"a 4 hit\": must be start end part ?start end part ...?", try h.evalError(".l configure -spans {a 4 hit}"));
}

test "label: -spans follows the wrap, the ellipsis, the clusters, and the state (ztk#631)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add {
        \\  Label::hit { color: #ff0000; background: #ffff00 }
        \\  Label.cut { text-overflow: ellipsis }
        \\}
        \\label .l -font {Helvetica 14} -background white -foreground black -padx 0 -pady 0 -bd 0
        \\pack .l
    );
    // A Tcl list: a braced word counts.
    try t.expect(try yellow(&h, ".l", ".l configure -text {Find it} -spans {{0} 4 hit}") > 20);

    // The wrap puts in a line break and takes out the spaces: the span
    // still marks "bbb", at the start of the second line.
    _ = try yellow(&h, ".l", ".l configure -text {aaaaaaaaaaaaaaaaaaaa bbb  ccc} -wraplength [expr {[font measure {Helvetica 14} aaaaaaaaaaaaaaaaaaaa] + 4}] -spans {21 24 hit}");
    {
        const px = try pixels(&h, ".l");
        defer t.allocator.free(px);
        const e = extent(&h, ".l", px, 0xff, 0xff, 0).?;
        const gh: usize = @intCast(h.app.find(".l").?.geom.h);
        const bbb = try std.fmt.parseInt(usize, try h.eval("font measure {Helvetica 14} bbb"), 10);
        try t.expect(e[0] >= gh / 2 - 2);
        const sw = e[3] - e[2] + 1;
        if (sw + 2 < bbb or sw > bbb + 2) std.debug.print("span {d} bbb {d}\n", .{ sw, bbb });
        try t.expect(sw + 2 >= bbb and sw <= bbb + 2);
        try t.expect(count(px, 0xff, 0, 0) > 0);
    }
    _ = try h.eval(".l configure -wraplength 0");

    // The mark of -underline shows over the background of a span.
    _ = try yellow(&h, ".l", ".l configure -text {Open} -underline -1 -spans {0 3 hit}");
    const plain = try pixels(&h, ".l");
    defer t.allocator.free(plain);
    _ = try yellow(&h, ".l", ".l configure -underline 1");
    const marked = try pixels(&h, ".l");
    defer t.allocator.free(marked);
    try t.expect(!std.mem.eql(u8, plain, marked));
    _ = try h.eval(".l configure -underline -1");

    // A combining mark: the span takes the whole cluster.
    try t.expect(try yellow(&h, ".l", ".l configure -text \"e\\u0301x\" -spans {0 1 hit}") > 10);
    // A line from right to left.
    try t.expect(try yellow(&h, ".l", ".l configure -text \"\\u05e9\\u05dc\\u05d5\\u05dd abc\" -spans {0 2 hit}") > 10);

    // Disabled: the span keeps the colors of its rule.
    try t.expect(try yellow(&h, ".l", ".l configure -state disabled -text {Find it} -spans {0 2 hit}") > 10);
    _ = try h.eval(".l configure -state normal");

    // The ellipsis: the span stops at the cut.
    _ = try h.eval("ztk::class .l add cut; pack .l -fill none; pack propagate . 0; . configure -width 60 -height 40");
    _ = try yellow(&h, ".l", ".l configure -text {aaaaaaaaaaaaaaaaaaaaaaaa} -spans {0 24 hit}");
    {
        const px = try pixels(&h, ".l");
        defer t.allocator.free(px);
        const e = extent(&h, ".l", px, 0xff, 0xff, 0).?;
        const gw: usize = @intCast(h.app.find(".l").?.geom.w);
        try t.expect(e[3] + 6 < gw);
    }
}

test "label: -spans draws each letter one time where spans overlap (ztk#631)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\ztk::style add { Label::red { color: #ff0000 } Label::blue { color: #0000ff; text-decoration: underline } Label::green { color: #008000 } }
        \\label .l -text {Find the match} -font {Helvetica 14} -background white -foreground black
        \\pack .l
        \\update
    );
    // The spans on the left look the same as the spans on the right, which
    // do not overlap.
    for ([_][2][]const u8{
        .{ "0 9 red 0 9 red", "0 9 red" },
        .{ "0 9 red 5 14 blue", "0 5 red 5 14 blue" },
        .{ "0 14 red 5 8 blue", "0 5 red 5 8 blue 8 14 red" },
        .{ "5 8 blue 0 14 red", "0 14 red" },
        .{ "0 14 red 2 6 blue 4 10 green", "0 2 red 2 4 blue 4 10 green 10 14 red" },
        .{ "0 14 red 9 12 blue 2 6 green", "0 2 red 2 6 green 6 9 red 9 12 blue 12 14 red" },
    }) |c| {
        errdefer std.debug.print("spans: {s}\n", .{c[0]});
        var px: [2][]u8 = undefined;
        for (c, &px) |spans, *out| {
            var buf: [200]u8 = undefined;
            _ = try h.eval(try std.fmt.bufPrint(&buf, ".l configure -spans {{{s}}}; update", .{spans}));
            try h.update();
            out.* = try pixels(&h, ".l");
        }
        defer for (px) |x| t.allocator.free(x);
        try t.expectEqualSlices(u8, px[1], px[0]);
    }
}
