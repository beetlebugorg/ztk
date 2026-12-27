//! ztk::chart: what a series paints.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const t = std.testing;
const Harness = @import("../testing.zig").Harness;

test "chart: a line shows a dot for each value that stands alone between gaps (ztk#2377)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("ztk::chart .c -width 460 -height 260 -legend none; pack .c; update");
    const cases = [_]struct { []const u8, usize }{
        .{ "7", 1 },
        .{ "7 {}", 1 },
        .{ "{} 7", 1 },
        .{ "7 {} 7", 2 },
        .{ "7 {} 7 {}", 2 },
        .{ "7 {} {} 7 8 {} 9", 2 },
        .{ "7 8 {}", 0 },
        .{ "{} {}", 0 },
    };
    for (cases) |c| {
        errdefer std.debug.print("values {s}\n", .{c[0]});
        var buf: [200]u8 = undefined;
        _ = try h.eval(try std.fmt.bufPrint(&buf, "foreach s [.c series names] {{ .c series delete $s }}; .c series add a -kind line -color #cc0000 -values {{{s}}}; update", .{c[0]}));
        var dots: usize = 0;
        for (h.app.lastScene().quads.items) |q| {
            if (q.fill[0] == 0.8 and q.fill[1] == 0 and q.rect[2] == 6 and q.rect[3] == 6) dots += 1;
        }
        try t.expectEqual(c[1], dots);
    }
}

test "chart: series delete and series names count their words (ztk#2604)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    try t.expectEqualStrings("1 1 1 {a b}", try h.eval("ztk::chart .c; .c series add a; .c series add b; list [catch {.c series names a}] [catch {.c series delete a b}] [catch {.c series delete}] [.c series names]"));
    try t.expectEqualStrings("wrong # args: should be \".c series delete name\"", try h.eval("catch {.c series delete a b} m; set m"));
    try t.expectEqualStrings("b", try h.eval(".c series delete a; .c series names"));
}
