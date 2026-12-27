//! Tests of the items of `CANVAS postscript` that Tk does not have
//! (`canvas/psitem.zig`, `draw/ps.zig`, ztk#1282): the operators of a
//! path, a gradient, a picture, `-transform`, and `-crop` in both forms
//! of the page, and with Ghostscript the pixels of the page against
//! `ztk::snapshot`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const Harness = tst.Harness;
const t = std.testing;

/// The canvas, `ps DIALECT ...` for the page with no date, and
/// `body DIALECT ...` for the operators of the items.
const setup =
    \\canvas .c -width 200 -height 100 -background white -highlightthickness 0 -borderwidth 0
    \\pack .c
    \\proc ps {dialect args} {
    \\    regsub {%%CreationDate: [^\n]*\n} [.c postscript -dialect $dialect -x 0 -y 0 -width 200 -height 100 \
    \\        -pagewidth 200 -pagex 0 -pagey 0 -pageanchor sw {*}$args] {}
    \\}
    \\proc body {dialect args} {
    \\    set text [ps $dialect {*}$args]
    \\    set from [string first "clip newpath\n" $text [string first "%%Page: " $text]]
    \\    string range $text $from+13 [string first [expr {$dialect eq "tk" ? "restore showpage" : "end\nrestore"}] $text $from]-1
    \\}
;

test "postscript: a path with a hole is moveto, lineto, closepath, and eofill" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval(".c create path {M10 10 H60 V50 H10 Z M20 20 H50 V40 H20 Z} -fill red -fillrule evenodd -outline blue -width 2");
    // A plain path is native PostScript (ztk#1249): the page writes it
    // itself, and `psitem.zig` leaves it out.
    const shape =
        \\newpath
        \\10 10 moveto
        \\60 10 lineto
        \\60 50 lineto
        \\10 50 lineto
        \\closepath
        \\20 20 moveto
        \\50 20 lineto
        \\50 40 lineto
        \\20 40 lineto
        \\closepath
        \\
    ;
    const ops = shape ++ "1 0 0 setrgbcolor\ngsave eofill grestore\n0 0 1 setrgbcolor\n10 setmiterlimit 2 setlinewidth 0 setlinecap 0 setlinejoin\n[] 0 setdash stroke\n";
    try t.expectEqualStrings("% item 1\n" ++ ops, try h.eval("body ztk"));
    // The page of Tk has y up: the operators turn the path itself, and
    // the path is written again for the stroke.
    const tk_shape =
        \\10 90 moveto
        \\60 90 lineto
        \\60 50 lineto
        \\10 50 lineto
        \\closepath
        \\20 80 moveto
        \\50 80 lineto
        \\50 60 lineto
        \\20 60 lineto
        \\closepath
        \\
    ;
    try t.expectEqualStrings("gsave\n" ++ tk_shape ++ "1.000 0.000 0.000 setrgbcolor AdjustColor\neofill\n" ++ tk_shape ++
        "0 setlinecap 0 setlinejoin 10 setmiterlimit\n2 setlinewidth\n[] 0 setdash\n0.000 0.000 1.000 setrgbcolor AdjustColor\nstroke\ngrestore\n", try h.eval("body tk"));
    try t.expectEqualStrings("0 1 1", try h.eval(
        \\.c itemconfigure 1 -fillrule nonzero
        \\list [string match *LanguageLevel* [ps ztk]] [string match "*\ngsave fill grestore\n*" [body ztk]] [string match "*\n0.3 setgray\n*" [body ztk -colormode gray]]
    ));
    // `-colormap` gives the PostScript of the name of a color.
    try t.expectEqualStrings("1 1", try h.eval(
        \\set cm(red) {0.25 setgray}
        \\list [string match "*\n0.25 setgray\ngsave fill grestore\n*" [body ztk -colormap ::cm]] [string match "*\n0.25 setgray\nfill\n*" [body tk -colormap ::cm]]
    ));
}

test "postscript: a gradient is a shfill, and a conic gradient, a pattern, and an opacity are images" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval(
        \\.c paint create sky -stops {0 red 1 blue}
        \\.c create rectangle 10 10 50 30 -fills {{paint sky}} -outline {}
    );
    const ops =
        \\gsave
        \\newpath
        \\10 10 moveto
        \\50 10 lineto
        \\50 30 lineto
        \\10 30 lineto
        \\closepath
        \\eoclip newpath
        \\<< /ShadingType 2 /ColorSpace /DeviceRGB
        \\/Coords [10 10 50 10] /Domain [0 1] /Extend [true true]
        \\/Function << /FunctionType 2 /Domain [0 1] /N 1 /C0 [1 0 0] /C1 [0 0 1] >>
        \\>> shfill
        \\grestore
        \\grestore
        \\
    ;
    try t.expectEqualStrings("% item 1\ngsave\n" ++ ops, try h.eval("body ztk"));
    try t.expectEqualStrings("gsave\n[1 0 0 -1 0 100] concat\n" ++ ops, try h.eval("body tk"));
    try t.expectEqualStrings("1 1", try h.eval("lmap d {tk ztk} {string match \"*\\n%%LanguageLevel: 3\\n*%%EndComments*\" [ps $d]}"));
    // Each item with no operators of its own is one image, under a clip
    // for a fill.
    try t.expectEqualStrings("{1 1 0} {1 1 0} {1 1 0} {1 0 0}", try h.eval(
        \\image create photo dots -width 2 -height 2
        \\dots put {{red green} {blue white}}
        \\.c paint create turn -type conic -stops {0 red 1 blue}
        \\.c paint create tile -type pattern -image dots -units canvas
        \\lmap o {{-fills {{paint turn}} -outline {}} {-fills {{paint tile}} -outline {}} {-fill red -opacity 0.5 -outline {}} {-fill red -opacity 0.5 -outline black}} {
        \\    .c delete all
        \\    .c create rectangle 10 10 50 30 {*}$o
        \\    set b [body tk]
        \\    list [regexp -all {80 40 8 \[80 0 0 40 0 0\]|84 44 8 \[84 0 0 44 0 0\]} $b] [regexp -all {eoclip} $b] [regexp -all shfill $b]
        \\}
    ));
}

test "postscript: a picture draws its groups with concat and rectclip" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval(
        \\ztk::draw create g
        \\ztk::draw push g -transform {2 0 0 2 5 6} -clip {0 0 40 30}
        \\ztk::draw fill g {M0 0 H10 V8 Z} -color red
        \\ztk::draw pop g
        \\.c create picture 20 20 -picture g -transform {0 1 -1 0 150 0}
    );
    const ops =
        \\/ztkBase matrix currentmatrix def
        \\gsave
        \\[0 1 -1 0 150 0] concat
        \\gsave
        \\[1 0 0 1 20 20] concat
        \\gsave
        \\0 0 40 30 rectclip
        \\[2 0 0 2 5 6] concat
        \\newpath
        \\0 0 moveto
        \\10 0 lineto
        \\10 8 lineto
        \\closepath
        \\1 0 0 setrgbcolor
        \\eofill
        \\grestore
        \\grestore
        \\grestore
        \\grestore
        \\
    ;
    try t.expectEqualStrings("% item 1\ngsave\n" ++ ops, try h.eval("body ztk"));
    try t.expectEqualStrings("gsave\n[1 0 0 -1 0 100] concat\n" ++ ops, try h.eval("body tk"));
    // A group with an opacity, or a text, is an image of the item.
    try t.expectEqualStrings("{1 0} {1 0}", try h.eval(
        \\lmap s {{ztk::draw push g -opacity 0.5; ztk::draw rect g 0 0 10 10; ztk::draw pop g} {ztk::draw text g 0 20 Hi}} {
        \\    ztk::draw clear g
        \\    eval $s
        \\    list [regexp -all colorimage [body ztk]] [regexp -all eofill [body ztk]]
        \\}
    ));
}

test "postscript: -transform is a concat with each digit, and -crop writes its part of the photo" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    _ = try h.eval(".c create rectangle 10 10 50 30 -transform {0.70710678 0.5 -0.5 0.70710678 20 0}");
    try t.expectEqualStrings("1 1", try h.eval("list [string match {*gsave \\[0.70710678 0.5 -0.5 0.70710678 20 0\\] concat\n*grestore\n} [body ztk]] [string match {gsave\n\\[0.70710678 -0.5 0.5 0.70710678 -30 29.289322 \\] concat\n*grestore\n} [body tk]]"));
    // A matrix with no area would be an error of the fonts of the page.
    try t.expectEqualStrings("{} {}", try h.eval(".c delete all; .c create text 10 10 -text Hi -transform {1 0 0 0 0 9}; list [body ztk] [body tk]"));
    _ = try h.eval(
        \\.c delete all
        \\image create photo ph -width 4 -height 3
        \\ph put {{red red green green} {red red green green} {blue blue white white}}
        \\.c create image 10 10 -anchor nw -image ph -crop {1 1 2 2}
    );
    try t.expect(std.mem.indexOf(u8, try h.eval("body tk"), "2 2 8 [2 0 0 -2 0 2]\n{<\nff00000080000000ffffffff\n>}") != null);
    try t.expectEqualStrings("{10 10 1 1 rectfill} {11 10 1 1 rectfill} {10 11 1 1 rectfill} {11 11 1 1 rectfill}", try h.eval("regexp -all -inline {[^\\n]*rectfill} [body ztk]"));
}

test "postscript: Ghostscript draws the page as the screen shows it" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(setup);
    // No text: the fonts of a printer are not those of the screen.
    _ = try h.eval(
        \\.c paint create sky -stops {0 red 1 blue}
        \\.c paint create wave -from {0 0} -to {0.25 0.25} -spread reflect -stops {0 white 0.5 orange 1 black}
        \\.c paint create sun -type radial -focus {0.3 0.3} -stops {0 white 1 green}
        \\.c paint create rings -type radial -radius 0.2 -spread repeat -stops {0 white 1 purple}
        \\.c paint create turn -type conic -stops {0 red 0.5 green 1 red}
        \\.c create path {M6 6 H36 V30 H6 Z M12 12 H30 V24 H12 Z} -fill red -fillrule evenodd -outline black -width 2
        \\.c create path {M45 6 C60 40 70 -20 78 30 Q60 50 45 30 A8 8 0 0 1 45 6 Z} -fill skyblue -outline navy
        \\.c create rectangle 85 6 115 30 -fills {{paint sky}} -outline {}
        \\.c create rectangle 122 6 152 30 -fills {{paint wave}} -outline {}
        \\.c create oval 160 6 192 30 -fills {{paint sun}} -outline {}
        \\.c create oval 6 40 36 64 -fills {{paint rings}} -outline {}
        \\.c create oval 42 40 74 64 -fills {{paint turn}} -outline {}
        \\.c create line 82 44 112 44 98 64 -strokes {{paint sky width 7} {paint white width 2}}
        \\.c create rectangle 130 42 150 60 -fills {{paint sky}} -outline black -width 2 -transform {0.9 0.3 -0.3 0.9 28 -38}
        \\.c create rectangle 10 72 40 90 -fill blue -outline {}
        \\.c create path {M20 68 L60 68 L40 96 Z} -fill red -outline black -width 4 -opacity 0.5
        \\ztk::draw create g
        \\ztk::draw push g -transform {1.2 0.4 -0.4 1.2 14 2} -clip {0 0 60 30}
        \\ztk::draw fill g {M0 0 H20 V12 H0 Z M4 4 H14 V8 H4 Z} -color #208020
        \\ztk::draw stroke g {M0 0 H20 V12 H0 Z} -color black -width 2
        \\ztk::draw pop g
        \\ztk::draw rect g 50 5 30 18 -color gold -bordercolor black -borderwidth 2 -radius 5
        \\.c create picture 90 68 -picture g
        \\update
        \\image create photo shot -data [ztk::snapshot .c]
    );
    const wd: usize = 200;
    const ht: usize = 100;
    try t.expectEqualStrings("200 100", try h.eval("list [image width shot] [image height shot]"));
    const screen = h.app.images.find("shot").?;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dir = buf[0..try tmp.dir.realPathFile(t.io, ".", &buf)];
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "ztk", "tk" }) |dialect| {
        const text = try h.eval(try std.fmt.allocPrint(arena, "ps {s}", .{dialect}));
        try tmp.dir.writeFile(t.io, .{ .sub_path = "page.eps", .data = text });
        const r = std.process.run(arena, t.io, .{ .argv = &.{
            "gs",                                                  "-q",
            "-dBATCH",                                             "-dNOPAUSE",
            "-dSAFER",                                             "-sDEVICE=ppmraw",
            "-r72",                                                "-g200x100",
            "-dGraphicsAlphaBits=4",                               try std.fmt.allocPrint(arena, "-sOutputFile={s}/page.ppm", .{dir}),
            try std.fmt.allocPrint(arena, "{s}/page.eps", .{dir}),
        } }) catch return tst.skip("no gs", .{});
        // Ghostscript writes each PostScript error to its output.
        try t.expectEqualStrings("", r.stdout);
        try t.expectEqual(@as(std.process.Child.Term, .{ .exited = 0 }), r.term);
        const ppm = try tmp.dir.readFileAlloc(t.io, "page.ppm", arena, .limited(1 << 20));
        const page = ppm[ppm.len - wd * ht * 3 ..];
        // The edges differ by the filter of each renderer, so a pixel is
        // off when a channel is out of the range of the pixels around it.
        var off: usize = 0;
        for (1..ht - 1) |y| for (1..wd - 1) |x| {
            var most: i32 = 0;
            for (0..3) |k| {
                var lo: i32 = 255;
                var hi: i32 = 0;
                for ([_]usize{ y - 1, y, y + 1 }) |sy| for ([_]usize{ x - 1, x, x + 1 }) |sx| {
                    const v: i32 = screen.pixels[(sy * wd + sx) * 4 + k];
                    lo = @min(lo, v);
                    hi = @max(hi, v);
                };
                const v: i32 = page[(y * wd + x) * 3 + k];
                most = @max(most, @max(lo - v, v - hi));
            }
            if (most > 40) off += 1;
        };
        // Ghostscript gives a clip no smooth edge: 60 pixels are off with
        // its version 10.02, 44 of them on the edge of the rings.
        t.expect(off < 70) catch |e| {
            std.debug.print("the form {s} has {d} pixels off\n", .{ dialect, off });
            return e;
        };
    }
}

test "postscript: an item with an opacity and an outline leaves the page around it as it was" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -borderwidth 0; pack .c; update
        \\set colors(blue) {0 1 0 setrgbcolor}
        \\.c create rectangle 0 0 200 100 -fill blue -outline {}
        \\.c create path {M30 10 L170 10 L100 90 Z} -fill red -outline black -width 2 -opacity 0.5
    );
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dir = buf[0..try tmp.dir.realPathFile(t.io, ".", &buf)];
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "ztk", "tk" }) |dialect| {
        const text = try h.eval(try std.fmt.allocPrint(arena, ".c postscript -dialect {s} -colormap colors -pagewidth 200 -pageanchor sw -pagex 0 -pagey 0", .{dialect}));
        try tmp.dir.writeFile(t.io, .{ .sub_path = "page.eps", .data = text });
        const r = std.process.run(arena, t.io, .{ .argv = &.{
            "gs",              "-q",   "-dBATCH",   "-dNOPAUSE",                                                        "-dSAFER",
            "-sDEVICE=ppmraw", "-r72", "-g200x100", try std.fmt.allocPrint(arena, "-sOutputFile={s}/page.ppm", .{dir}), try std.fmt.allocPrint(arena, "{s}/page.eps", .{dir}),
        } }) catch return tst.skip("no gs", .{});
        try t.expectEqualStrings("", r.stdout);
        const ppm = try tmp.dir.readFileAlloc(t.io, "page.ppm", arena, .limited(1 << 20));
        const page = ppm[ppm.len - 200 * 100 * 3 ..];
        // Beside the triangle, in the box of it, the color of the map
        // stays. The triangle itself mixes red with the blue of the screen.
        for ([_][2]usize{ .{ 15, 70 }, .{ 40, 70 }, .{ 160, 70 }, .{ 32, 20 } }) |q| {
            try t.expectEqualSlices(u8, &.{ 0, 255, 0 }, page[(q[1] * 200 + q[0]) * 3 ..][0..3]);
        }
        const mid = page[(40 * 200 + 100) * 3 ..][0..3];
        try t.expect(mid[0] > 100 and mid[1] < 30 and mid[2] > 100);
    }
}

test "postscript: -clip cuts an item, and the clip does not draw" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // Four clips: only a fill, a -transform, an outline (its item is an
    // image), and a clip with no color, which leaves nothing.
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -borderwidth 0 -background white; pack .c; update
        \\.c create polygon 10 10 60 10 10 60 -fill gold -tags a
        \\.c create rectangle 0 0 100 90 -fill red -outline {} -clip a
        \\.c create rectangle 0 0 10 10 -fill gold -outline {} -transform {4 0 0 4 70 10} -tags b
        \\.c create line 60 30 130 30 -width 10 -fill blue -clip b
        \\.c create rectangle 145 15 175 45 -fill gold -outline black -width 10 -tags c
        \\.c create rectangle 120 30 200 100 -fill green1 -outline {} -clip c
        \\.c create rectangle 60 60 200 100 -fill {} -outline {} -tags d
        \\.c create rectangle 60 60 130 100 -fill red -outline {} -clip d
    );
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dir = buf[0..try tmp.dir.realPathFile(t.io, ".", &buf)];
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "ztk", "tk" }) |dialect| {
        const text = try h.eval(try std.fmt.allocPrint(arena, ".c postscript -dialect {s} -pagewidth 200 -pageanchor sw -pagex 0 -pagey 0", .{dialect}));
        try tmp.dir.writeFile(t.io, .{ .sub_path = "page.eps", .data = text });
        const r = std.process.run(arena, t.io, .{ .argv = &.{
            "gs",              "-q",   "-dBATCH",   "-dNOPAUSE",                                                        "-dSAFER",
            "-sDEVICE=ppmraw", "-r72", "-g200x100", try std.fmt.allocPrint(arena, "-sOutputFile={s}/page.ppm", .{dir}), try std.fmt.allocPrint(arena, "{s}/page.eps", .{dir}),
        } }) catch return tst.skip("no gs", .{});
        try t.expectEqualStrings("", r.stdout);
        const ppm = try tmp.dir.readFileAlloc(t.io, "page.ppm", arena, .limited(1 << 20));
        const page = ppm[ppm.len - 200 * 100 * 3 ..];
        const white: [3]u8 = .{ 255, 255, 255 };
        const red: [3]u8 = .{ 255, 0, 0 };
        const blue: [3]u8 = .{ 0, 0, 255 };
        const green: [3]u8 = .{ 0, 255, 0 };
        for ([_]struct { [2]usize, [3]u8 }{
            .{ .{ 20, 20 }, red },    .{ .{ 5, 20 }, white },   .{ .{ 50, 50 }, white },
            .{ .{ 90, 30 }, blue },   .{ .{ 64, 30 }, white },  .{ .{ 120, 30 }, white },
            .{ .{ 90, 15 }, white },  .{ .{ 142, 40 }, green }, .{ .{ 160, 40 }, green },
            .{ .{ 160, 20 }, white }, .{ .{ 190, 40 }, white }, .{ .{ 90, 80 }, white },
        }) |c| {
            const at = (c[0][1] * 200 + c[0][0]) * 3;
            try t.expectEqualSlices(u8, &c[1], page[at..][0..3]);
        }
    }
}

test "postscript: a stroke with a gradient that repeats is whole under a small and a large -transform" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    // The first line vanished: the check and the writer counted different
    // periods. The edges of the second one were white.
    _ = try h.eval(
        \\canvas .c -width 200 -height 100 -highlightthickness 0 -borderwidth 0 -background white; pack .c; update
        \\set stops {0 red 0.5 red 0.5 blue 1 blue}
        \\.c paint create across -units canvas -from {0 0} -to {20 0} -spread repeat -stops $stops
        \\.c paint create down -units canvas -from {0 2} -to {0 3} -spread repeat -stops $stops
        \\.c create line 20 900 620 900 -strokes {{paint across width 40}} -transform {0.1 0 0 0.1 0 0}
        \\.c create line 2 2 15 2 -strokes {{paint down width 6}} -joinstyle miter -miterlimit 1 -transform {10 0 0 10 0 20}
    );
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dir = buf[0..try tmp.dir.realPathFile(t.io, ".", &buf)];
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const text = try h.eval(".c postscript -pagewidth 200 -pageanchor sw -pagex 0 -pagey 0");
    try t.expectEqual(2, std.mem.count(u8, text, "shfill"));
    try tmp.dir.writeFile(t.io, .{ .sub_path = "page.eps", .data = text });
    const r = std.process.run(arena, t.io, .{ .argv = &.{
        "gs",              "-q",   "-dBATCH",   "-dNOPAUSE",                                                        "-dSAFER",
        "-sDEVICE=ppmraw", "-r72", "-g200x100", try std.fmt.allocPrint(arena, "-sOutputFile={s}/page.ppm", .{dir}), try std.fmt.allocPrint(arena, "{s}/page.eps", .{dir}),
    } }) catch return tst.skip("no gs", .{});
    try t.expectEqualStrings("", r.stdout);
    const ppm = try tmp.dir.readFileAlloc(t.io, "page.ppm", arena, .limited(1 << 20));
    const page = ppm[ppm.len - 200 * 100 * 3 ..];
    const red: [3]u8 = .{ 255, 0, 0 };
    const blue: [3]u8 = .{ 0, 0, 255 };
    for ([_]struct { [2]usize, [3]u8 }{
        .{ .{ 32, 90 }, red }, .{ .{ 33, 90 }, blue }, .{ .{ 60, 90 }, red },
        .{ .{ 60, 12 }, red }, .{ .{ 60, 17 }, blue }, .{ .{ 60, 67 }, blue },
    }) |c| try t.expectEqualSlices(u8, &c[1], page[(c[0][1] * 200 + c[0][0]) * 3 ..][0..3]);
}

test "pdf: -clip cuts an item, and the clip does not draw (#2605)" {
    var h: Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval(
        \\canvas .c -width 200 -height 100
        \\.c create polygon 10 10 60 10 10 60 -fill gold -tags a
        \\.c create rectangle 0 0 100 90 -fill red -outline {} -clip a
        \\.c create rectangle 0 0 10 10 -fill gold -outline {} -transform {4 0 0 4 70 10} -tags b
        \\.c create line 60 30 130 30 -width 10 -fill blue -clip b
    );
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [512]u8 = undefined;
    const dir = buf[0..try tmp.dir.realPathFile(t.io, ".", &buf)];
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const b64 = try h.eval("binary encode base64 [.c pdf -x 0 -y 0 -width 200 -height 100]");
    const dec = std.base64.standard.Decoder;
    const data = try arena.alloc(u8, try dec.calcSizeForSlice(b64));
    try dec.decode(data, b64);
    try tmp.dir.writeFile(t.io, .{ .sub_path = "page.pdf", .data = data });
    const r = std.process.run(arena, t.io, .{ .argv = &.{
        "gs",                                                               "-q",                                                  "-dBATCH", "-dNOPAUSE", "-dSAFER", "-sDEVICE=ppmraw", "-g200x100", "-dPDFFitPage",
        try std.fmt.allocPrint(arena, "-sOutputFile={s}/page.ppm", .{dir}), try std.fmt.allocPrint(arena, "{s}/page.pdf", .{dir}),
    } }) catch return tst.skip("no gs", .{});
    try t.expectEqualStrings("", r.stdout);
    const ppm = try tmp.dir.readFileAlloc(t.io, "page.ppm", arena, .limited(1 << 20));
    const page = ppm[ppm.len - 200 * 100 * 3 ..];
    const white: [3]u8 = .{ 255, 255, 255 };
    for ([_]struct { [2]usize, [3]u8 }{
        .{ .{ 20, 20 }, .{ 255, 0, 0 } }, .{ .{ 5, 20 }, white },  .{ .{ 50, 50 }, white },
        .{ .{ 90, 30 }, .{ 0, 0, 255 } }, .{ .{ 64, 30 }, white }, .{ .{ 120, 30 }, white },
        .{ .{ 90, 15 }, white },
    }) |c| try t.expectEqualSlices(u8, &c[1], page[(c[0][1] * 200 + c[0][0]) * 3 ..][0..3]);
}
