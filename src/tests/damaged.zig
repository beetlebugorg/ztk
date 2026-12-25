//! Damaged pictures and fonts against the readers of ztk. `run` reads one
//! file as the program does: a picture through `imagefile.decode`, an SVG
//! for a canvas through `svgread.read`, and a font through `Fonts.addFile`
//! with the glyphs, the kerning, and the images of some characters. It
//! runs on an allocator that counts and stops at a limit.
//!
//! The tests read each file of the small set (`damaged_files.zig`), and
//! some changes by chance of each right file. A file fails when it traps,
//! when it leaks, when a right file is refused or a bad one read, when it
//! takes more than `max_ms`, or when it asks for more than `max_bytes`.
//! `zig build damaged` makes the long run, with one process for each file.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const files = @import("damaged_files.zig");
const imagefile = @import("../imagefile.zig");
const svgread = @import("../draw/svgread.zig");
const fontdir = @import("../text/fontdir.zig");
const font_mod = @import("../text/font.zig");
const color = @import("../text/color.zig");
const Atlas = @import("../text/atlas.zig").Atlas;
const Glyphs = @import("../text/fontrender.zig").Glyphs;
const Alignment = std.mem.Alignment;

pub const Kind = files.Kind;
pub const File = files.File;
pub const small = files.small;
pub const mutate = files.mutate;

pub const jpeg = @embedFile("../base/codecs/testdata/red-blue.jpg");
pub const max_work = imagefile.svg.max_work;
pub const inter = @embedFile("inter_regular");
pub const jpeg_prog = @embedFile("../base/codecs/testdata/progressive.jpg");

/// An allocator with a limit, which keeps the most bytes in use.
pub const Limited = struct {
    child: std.mem.Allocator,
    limit: usize,
    used: usize = 0,
    peak: usize = 0,
    refused: bool = false,

    pub fn allocator(l: *Limited) std.mem.Allocator {
        return .{ .ptr = l, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    fn take(l: *Limited, more: usize) bool {
        if (more > l.limit - l.used) {
            l.refused = true;
            return false;
        }
        l.used += more;
        l.peak = @max(l.peak, l.used);
        return true;
    }

    fn alloc(ctx: *anyopaque, len: usize, al: Alignment, ra: usize) ?[*]u8 {
        const l: *Limited = @ptrCast(@alignCast(ctx));
        if (!l.take(len)) return null;
        return l.child.rawAlloc(len, al, ra) orelse {
            l.used -= len;
            return null;
        };
    }

    fn resize(ctx: *anyopaque, m: []u8, al: Alignment, n: usize, ra: usize) bool {
        const l: *Limited = @ptrCast(@alignCast(ctx));
        if (n > m.len and !l.take(n - m.len)) return false;
        const done = l.child.rawResize(m, al, n, ra);
        if (done and n < m.len) l.used -= m.len - n;
        if (!done and n > m.len) l.used -= n - m.len;
        return done;
    }

    fn remap(ctx: *anyopaque, m: []u8, al: Alignment, n: usize, ra: usize) ?[*]u8 {
        const l: *Limited = @ptrCast(@alignCast(ctx));
        if (n > m.len and !l.take(n - m.len)) return null;
        const p = l.child.rawRemap(m, al, n, ra);
        if (p != null and n < m.len) l.used -= m.len - n;
        if (p == null and n > m.len) l.used -= n - m.len;
        return p;
    }

    fn free(ctx: *anyopaque, m: []u8, al: Alignment, ra: usize) void {
        const l: *Limited = @ptrCast(@alignCast(ctx));
        l.child.rawFree(m, al, ra);
        l.used -= m.len;
    }
};

/// Reads the file as the program does, with `work` steps for the raster of
/// an SVG. True when the reader took it.
pub fn run(gpa: std.mem.Allocator, kind: Kind, bytes: []const u8, work: u64) bool {
    switch (kind) {
        .picture => {
            const img = imagefile.decodeWith(gpa, bytes, .{ .work = work }) catch return false;
            defer gpa.free(img.pixels);
            return img.pixels.len == @as(usize, img.width) * img.height * 4;
        },
        .shapes => {
            const doc = svgread.read(gpa, bytes) catch return false;
            doc.deinit(gpa);
            return true;
        },
        .font => return runFont(gpa, bytes) catch false,
    }
}

fn runFont(gpa: std.mem.Allocator, bytes: []const u8) !bool {
    var infos: [4]fontdir.Info = undefined;
    _ = fontdir.readFaces(bytes, &infos);
    var fonts: font_mod.Fonts = .{ .gpa = gpa };
    defer fonts.deinit();
    // The slots of the two faces of the package, which `get` keeps apart.
    fonts.loaded = @splat(true);
    _ = fonts.addFile(try gpa.dupe(u8, bytes), "T", null, null) catch return false;
    for ([_]f32{ 13, 64 }) |size| {
        const font = try fonts.get(.{ .family = "T", .size = size }, 1);
        _ = font_mod.Fonts.metrics(font);
        const text = [_]u21{ 0, 'A', 'B', 'o', 'x', 0xe9, 0xffff, 0x1f600, 0x10ffff };
        for (text, 0..) |cp, i| {
            const g = font.glyph(cp);
            _ = font.advance(g);
            _ = font.kern(g, font.glyph(text[(i + 1) % text.len]));
            _ = font.face.ligature(&.{ g, g, g });
            _ = font.face.markOffset(g, g, i % 2 == 0);
            // The hints and the subpixels only at the first size.
            const all = [_]Glyphs{ .{}, .{ .hint = .slight }, .{ .hint = .full, .rgba = .rgb } };
            for (all[0..if (size < 20) all.len else 1]) |o| {
                const bm = Atlas.glyphBitmapWith(gpa, font, g, 0.25, o) catch continue;
                bm.deinit(gpa);
            }
            if (color.place(font, g)) |p| {
                const img = color.render(gpa, p) catch continue;
                gpa.free(img.pixels);
            }
        }
    }
    return true;
}

/// The most time of one file in the tests: a debug build on a busy machine
/// takes many times the time of a release build.
const max_ms = 10_000;
/// The steps of the raster of an SVG in the tests: a debug build takes many
/// times the time of a release build for each one.
const test_work = 1 << 26;
/// The most memory of one file in the tests.
const max_bytes = 512 << 20;

fn nowMs(io: std.Io) i64 {
    return std.Io.Clock.awake.now(io).toMilliseconds();
}

/// Reads one file and checks its time, its memory, its leaks, and its
/// answer. Prints the name of the file that fails.
fn check(f: File) !void {
    const t = std.testing;
    // `Limited` finds a leak itself. The testing allocator keeps a stack
    // trace of each allocation, and that takes most of the time.
    var l: Limited = .{ .child = std.heap.smp_allocator, .limit = max_bytes };
    const from = nowMs(t.io);
    const got = run(l.allocator(), f.kind, f.bytes, test_work);
    const ms = nowMs(t.io) - from;
    const wrong = switch (f.want) {
        .ok => !got,
        .bad => got,
        .any => false,
    };
    if (!wrong and !l.refused and l.used == 0 and ms <= max_ms) return;
    std.debug.print("damaged: {s}: read {}, {d} ms, {d} KB at most, {d} bytes left, over the limit {}\n", .{ f.name, got, ms, l.peak >> 10, l.used, l.refused });
    return error.DamagedFile;
}

test "damaged pictures and fonts: each file of the small set ends in time and in memory" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var failed: usize = 0;
    for (try small(arena.allocator(), jpeg, jpeg_prog)) |f| check(f) catch {
        failed += 1;
    };
    try std.testing.expectEqual(@as(usize, 0), failed);
}

test "damaged pictures and fonts: right files with changes by chance" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const all = try small(arena.allocator(), jpeg, jpeg_prog);
    var changed = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer changed.deinit();
    for (all) |f| if (f.want == .ok and f.bytes.len < 1 << 16) for (0..40) |seed| {
        _ = changed.reset(.retain_capacity);
        const bytes = try mutate(changed.allocator(), f.bytes, seed);
        const name = try std.fmt.allocPrint(changed.allocator(), "{s} with the seed {d}", .{ f.name, seed });
        try check(.{ .name = name, .kind = f.kind, .bytes = bytes, .want = .any });
    };
}

test "damaged pictures and fonts: CANVAS svg import with a font size out of the range of an integer" {
    var h: @import("../testing.zig").Harness = undefined;
    try h.init();
    defer h.deinit();
    _ = try h.eval("canvas .c");
    for ([_][]const u8{ "1e19", "1e30", "3e38in", "0.001" }) |size| {
        const cmd = try std.fmt.allocPrint(std.testing.allocator, ".c svg import {{<svg><text font-size='{s}'>a</text></svg>}}", .{size});
        defer std.testing.allocator.free(cmd);
        try std.testing.expectEqualStrings("text", try h.eval(try std.fmt.allocPrint(h.it.alloc(), ".c type [{s}]", .{cmd})));
    }
}

test "damaged pictures and fonts: a picture past its budget of work is an error" {
    const gpa = std.testing.allocator;
    const doc = "<svg width='64' height='64'><rect width='64' height='64'/></svg>";
    const img = try imagefile.decodeWith(gpa, doc, .{ .work = 100_000 });
    gpa.free(img.pixels);
    try std.testing.expectError(error.BadImage, imagefile.decodeWith(gpa, doc, .{ .work = 40_000 }));
}
