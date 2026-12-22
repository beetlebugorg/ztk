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
