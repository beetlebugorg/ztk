//! The splash of `--direct`, on by default: the lamplighter walks in,
//! reaches up with his pole, and lights a street lamp; its light then
//! runs over the words "powered by ztk". The scene is the one of the 404
//! page of the site of ztk. An app gives its own art with `--splash FILE`
//! (a PNG or an SVG), or none with `--splash none`.
//!
//! The app paints the splash over its first frames (`App.paintSplash`),
//! so the first frame of the app is not late: it is under the splash.
//! After `hold_us` the splash fades into the app in `fade_us`. A key or a
//! touch starts the fade at once. A jingle (`jingle`) goes with it when
//! the program has the audio capability of ztcl. The CPU and the GPU outputs draw the
//! same scene: boxes for the lamplighter, blurred circles for the light,
//! and two images, the lamp (off and on) and the words, made at the start.
//!
//! The BSD-2-Clause license of this file covers the code. It gives no
//! right to the lamplighter: the character (its name, its look, and its
//! story) is Copyright (C) 2026 Jeremy Collins, all rights reserved; see
//! docs/mascot.md, "The rights". The jingle is part of the character.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const builtin = @import("builtin");
const geom = @import("base/geom.zig");
const scene = @import("scene.zig");
const Atlas = @import("text/atlas.zig").Atlas;
const Image = @import("render/renderer.zig").Image;
const svg = @import("base/svg.zig");
const png = @import("base/png.zig");
const font_mod = @import("text/font.zig");
const shape = @import("text/shape.zig");

/// The art of the splash.
pub const Art = union(enum) {
    none,
    lamplighter,
    /// A PNG or an SVG file of the app.
    file: []const u8,

    /// "none", "lamplighter", or the path of a file.
    pub fn parse(text: []const u8) Art {
        if (std.mem.eql(u8, text, "none")) return .none;
        if (std.mem.eql(u8, text, "lamplighter")) return .lamplighter;
        return .{ .file = text };
    }
};

/// The jingle of the lamplighter, from the first frame: three steps up
/// while he walks, then a chord when the lamp lights. It plays only with
/// the capability `audio` of ztcl (`ztk --allow audio`) and a sound
/// device; otherwise the splash is silent. Each note is a sine wave of
/// the audio engine, freed after the jingle.
pub const jingle =
    \\if {[info commands ztcl::audio] ne ""} { catch {
    \\    set ids {}
    \\    foreach {ms freq len} {450 587.33 150 650 739.99 150 850 880 150 1150 880 650 1150 1174.66 650} {
    \\        set s [ztcl::audio load -wave sine -freq $freq -length $len -attack 6 -decay 90 -sustain 0.4 -release 140 -gain 0.22]
    \\        lappend ids $s
    \\        ztcl::audio play $s -in $ms
    \\    }
    \\    after 2500 [list apply {{ids} {foreach s $ids {catch {ztcl::audio unload $s}}}} $ids]
    \\} }
;

/// The time of the fade into the app.
pub const fade_us: i64 = 300_000;
/// The story, from the first frame: the walk, the reach of the pole to
/// the lamp, the lamp lit, the pole back, and the light on the words.
pub const walk_us: i64 = 900_000;
pub const lit_us: i64 = 1_150_000;
pub const back_us: i64 = 250_000;
pub const words_us: i64 = 500_000;
/// The time of the splash before the fade.
pub const hold_us: i64 = 2_000_000;

/// The widest image: the image page of the atlas has 1024 texels.
const max_logo = 1000;

/// The colors of the lamplighter (docs/mascot.md) and of the night.
const night: geom.Color = rgb(0x2a2450);
const words_color: geom.Color = rgb(0xd9d4f2);
const cloak = rgb(0x4a86a8);
const face = rgb(0xf2d2ac);
const hat = rgb(0x1a1426);
const pole = rgb(0xc8b088);
const flame = rgb(0xff9a3c);
const gold = rgb(0xffd27a);
const lamp_off = rgb(0x4c4466);
const post = rgb(0x1a1426);

fn rgb(v: u24) geom.Color {
    return .{ .r = @intCast(v >> 16), .g = @intCast((v >> 8) & 0xff), .b = @intCast(v & 0xff) };
}

pub const Splash = struct {
    /// The art of the app, RGBA with straight alpha; null for the lamplighter.
    logo: ?Image = null,
    /// The words, and the lamp off and on.
    words: ?Image = null,
    lamp: [2]?Image = .{ null, null },
    /// The unit of the scene in device pixels: the lamplighter is 28 high.
    k: f32 = 0,
    /// The words under the street, on a screen taller than wide.
    stacked: bool = false,
    background: geom.Color,
    /// The size of the screen in device pixels.
    width: u32,
    height: u32,
    /// The key of the first image in the atlas; the others follow.
    key: u64,

    pub fn deinit(s: *Splash, gpa: std.mem.Allocator) void {
        if (s.logo) |l| gpa.free(l.pixels);
        if (s.words) |w| gpa.free(w.pixels);
        for (s.lamp) |l| if (l) |i| gpa.free(i.pixels);
    }

    /// Adds the splash over the scene of `b`, `t` microseconds after the
    /// start, with the opacity `alpha`. The images go into `atlas`.
    pub fn paint(s: *const Splash, b: *scene.Builder, atlas: *Atlas, t: i64, alpha: f32) !void {
        const sc = b.scale;
        const lw: i32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(s.width)) / sc));
        const lh: i32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(s.height)) / sc));
        try b.box(.{ .x = 0, .y = 0, .w = lw, .h = lh }, .{ .fill = s.background, .opacity = alpha });
        const sw: f32 = @floatFromInt(s.width);
        const sh: f32 = @floatFromInt(s.height);
        if (s.logo) |l| {
            const uv = (try atlas.image(s.key, l.width, l.height, l.pixels)) orelse return;
            const x0 = @round((sw - @as(f32, @floatFromInt(l.width))) / 2);
            const y0 = @round((sh - @as(f32, @floatFromInt(l.height))) / 2);
            try b.image(devRect(x0, y0, l.width, l.height, sc), uv, alpha);
            return;
        }
        const w = s.words orelse return;
        const k = s.k;
        const ww: f32 = @floatFromInt(w.width);
        // The street: the lamplighter left of the lamp, then the words; on
        // a screen taller than wide, the words under the street. The lamp
        // is 44 high from its roof to the ground, and the lamplighter
        // starts 21.5 left of it.
        const wh: f32 = @floatFromInt(w.height);
        const lx = if (s.stacked) @round(sw / 2 + 7 * k) else @round((sw - (35.5 * k + ww)) / 2 + 21.5 * k);
        const ground = if (s.stacked) @round((sh + 44 * k - 8 * k - wh) / 2) else @round((sh + 44 * k) / 2);
        const ly = ground - 34 * k;
        const words_x = if (s.stacked) @round((sw - ww) / 2) else lx + 14 * k;
        const words_y = if (s.stacked) ground + 8 * k else ground - 17 * k - wh / 2;
        const ms: f32 = @as(f32, @floatFromInt(@max(t, 0))) / 1000;
        // The frames of the 404 page were 60 a second.
        const frames = ms * 60 / 1000;
        const lit = ease(t, lit_us, 300_000);
        // The light of the lamp, and the words in it, dim before.
        if (lit > 0) try glow(b, lx, ly + k, 34 * k * (0.6 + 0.4 * lit), gold, 120 * lit * alpha, sc);
        const wuv = (try atlas.image(s.key + 1, w.width, w.height, w.pixels)) orelse return;
        const wr = devRect(words_x, words_y, w.width, w.height, sc);
        try b.image(wr, wuv, alpha * 0.14);
        const shown = ease(t, lit_us, words_us);
        if (shown > 0) {
            var clip = wr;
            clip.w = @intFromFloat(@ceil(@as(f32, @floatFromInt(wr.w)) * shown));
            b.pushClip(clip);
            try b.image(wr, wuv, alpha);
            b.popClip();
        }
        // The lamp, off, then on.
        for (s.lamp, 0..) |li, n| {
            const l = li orelse continue;
            const a: f32 = if (n == 0) 1 else lit;
            if (a <= 0) continue;
            const uv = (try atlas.image(s.key + 2 + n, l.width, l.height, l.pixels)) orelse continue;
            try b.image(devRect(lx - 8 * k - 1, ly - 10 * k - 1, l.width, l.height, sc), uv, alpha * a);
        }
        // The lamplighter walks in from the left edge, slowing down.
        const stand = lx - 14 * k;
        const from = -12 * k;
        const go = ease(t, 0, walk_us);
        const x = from + (stand - from) * (1 - (1 - go) * (1 - go));
        const y = ground;
        const walking = t < walk_us;
        const hw = 6.5 * k;
        const hh = 19 * k;
        const bob: f32 = if (walking) @sin(frames * 0.5) * k else 0;
        try rect(b, x - hw, y - hh * 0.72, x + hw, y, cloak, k * 0.5, sc, alpha);
        try rect(b, x - hw * 0.7, y - hh, x + hw * 0.7, y - hh * 0.68 + bob, face, k * 0.4, sc, alpha);
        try rect(b, x - hw - k, y - hh - 2 * k, x + hw + k, y - hh, hat, k * 0.4, sc, alpha);
        // The pole: up in the walk, to the lamp in the reach, and back.
        const up = [2]f32{ x + 7 * k, y - hh - 6 * k };
        const at_lamp = [2]f32{ lx - 2 * k, ly + 7 * k };
        const reach = ease(t, walk_us, lit_us - walk_us) * (1 - ease(t, lit_us + 100_000, back_us));
        const px = up[0] + (at_lamp[0] - up[0]) * reach;
        const py = up[1] + (at_lamp[1] - up[1]) * reach;
        try line(b, x + 3 * k, y - 4 * k, px, py, 1.3 * k, pole, sc, alpha);
        const fl = (2.4 + @sin(frames * 0.4) * 0.8) * k;
        try glow(b, px, py - k, 10 * k + fl, flame, 90 * alpha, sc);
        try oval(b, px - fl - k, py - fl - 3 * k, px + fl + k, py + fl, flame, sc, alpha);
        try oval(b, px - 1.2 * k, py - 2 * k, px + 1.2 * k, py + k, gold, sc, alpha);
    }
};

fn rect(b: *scene.Builder, x0: f32, y0: f32, x1: f32, y1: f32, color: geom.Color, r: f32, sc: f32, alpha: f32) !void {
    try b.box(devBox(x0, y0, x1 - x0, y1 - y0, sc), .{ .fill = color, .radii = @splat(r / sc), .opacity = alpha });
}

/// An oval as a box with the radius of its smaller side.
fn oval(b: *scene.Builder, x0: f32, y0: f32, x1: f32, y1: f32, color: geom.Color, sc: f32, alpha: f32) !void {
    try rect(b, x0, y0, x1, y1, color, @min(x1 - x0, y1 - y0) / 2, sc, alpha);
}

/// A line with round ends, as round boxes along it.
fn line(b: *scene.Builder, x0: f32, y0: f32, x1: f32, y1: f32, width: f32, color: geom.Color, sc: f32, alpha: f32) !void {
    const len = @sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
    const n: u32 = @intFromFloat(@min(200, @ceil(len / @max(1, width / 3))));
    const r = width / 2;
    for (0..n + 1) |i| {
        const f = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(n, 1)));
        const cx = x0 + (x1 - x0) * f;
        const cy = y0 + (y1 - y0) * f;
        try rect(b, cx - r, cy - r, cx + r, cy + r, color, r, sc, alpha);
    }
}

/// A warm light: a small circle, blurred wide.
fn glow(b: *scene.Builder, cx: f32, cy: f32, radius: f32, color: geom.Color, a: f32, sc: f32) !void {
    const r0 = radius / 6;
    var c = color;
    c.a = @intFromFloat(@round(std.math.clamp(a, 0, 255)));
    try b.shadow(devBox(cx - r0, cy - r0, 2 * r0, 2 * r0, sc), @splat(r0 / sc), .{ .blur = radius / sc, .spread = r0 / sc, .color = c });
}

fn devBox(x: f32, y: f32, w: f32, h: f32, sc: f32) geom.Rect {
    const x0 = @round(x / sc);
    const y0 = @round(y / sc);
    return .{ .x = @intFromFloat(x0), .y = @intFromFloat(y0), .w = @intFromFloat(@max(1, @round((x + w) / sc) - x0)), .h = @intFromFloat(@max(1, @round((y + h) / sc) - y0)) };
}

fn devRect(x: f32, y: f32, w: u32, h: u32, sc: f32) geom.Rect {
    return devBox(x, y, @floatFromInt(w), @floatFromInt(h), sc);
}

/// 0 before `from`, 1 after `from + len`, eased between.
fn ease(t: i64, from: i64, len: i64) f32 {
    if (t <= from) return 0;
    if (t >= from + len) return 1;
    const x: f32 = @as(f32, @floatFromInt(t - from)) / @as(f32, @floatFromInt(len));
    return x * x * (3 - 2 * x);
}

/// The opacity of the splash `t` microseconds after the fade starts: 1 at
/// 0, 0 at `fade_us`, eased.
pub fn opacity(t: i64) f32 {
    return 1 - ease(t, 0, fade_us);
}

/// Makes the splash of `art` for a screen of `width` x `height` device
/// pixels. Null for `.none`.
pub fn make(gpa: std.mem.Allocator, io: ?std.Io, fonts: *font_mod.Fonts, art: Art, width: u32, height: u32) !?Splash {
    // Linux, and the image of the Pi with no OS (`pi.zig`).
    const bare = builtin.os.tag == .freestanding and !builtin.cpu.arch.isWasm();
    if (builtin.os.tag != .linux and !bare) return null;
    return switch (art) {
        .none => null,
        .lamplighter => try lamplighter(gpa, fonts, width, height),
        .file => |path| if (comptime bare) null else try fromFile(gpa, io orelse return error.NoIo, path, width, height),
    };
}

/// The street of the lamplighter: the unit `k` fits the scene in the screen.
fn lamplighter(gpa: std.mem.Allocator, fonts: *font_mod.Fonts, width: u32, height: u32) !Splash {
    const short: f32 = @floatFromInt(@min(width, height));
    var k: f32 = @max(1, short * 0.42 / 44);
    var tries: u32 = 0;
    while (true) : (tries += 1) {
        const size = @round(8 * k);
        const light = try fonts.get(.{ .family = "Inter", .size = size, .weight = 400 }, 1);
        const bold = try fonts.get(.{ .family = "Inter", .size = size, .weight = 700 }, 1);
        var run1 = try shape.shape(gpa, light, "powered by ");
        defer run1.deinit(gpa);
        var run2 = try shape.shape(gpa, bold, "ztk");
        defer run2.deinit(gpa);
        const words_w: u32 = @intFromFloat(@ceil(run1.end_x + run2.end_x) + 2);
        const stacked = height > width;
        const fw: f32 = @floatFromInt(words_w);
        const total = if (stacked) @max(29.5 * k, fw) else 35.5 * k + fw;
        const limit = @min(@as(f32, max_logo), @as(f32, @floatFromInt(width)) * 0.92);
        if (total > limit and tries < 4) {
            k = @max(1, k * limit / total);
            continue;
        }
        const wh: u32 = @intFromFloat(@ceil(size * 1.35));
        const pixels = try gpa.alloc(u8, @as(usize, words_w) * wh * 4);
        errdefer gpa.free(pixels);
        @memset(pixels, 0);
        var words: Image = .{ .width = words_w, .height = wh, .pixels = pixels };
        const baseline = @round(size * 1.02);
        try blitRun(gpa, &words, &run1, 1, baseline, words_color);
        try blitRun(gpa, &words, &run2, 1 + run1.end_x, baseline, gold);
        const off = try lampImage(gpa, k, lamp_off);
        errdefer gpa.free(off.pixels);
        const on = try lampImage(gpa, k, gold);
        return .{
            .words = words,
            .lamp = .{ off, on },
            .k = k,
            .stacked = stacked,
            .background = night,
            .width = width,
            .height = height,
            .key = key(words_w, wh, 1),
        };
    }
}

/// The street lamp of the 404 page: a post, a head of `glass`, and a roof.
/// The head is at (8k + 1, 10k + 1) in the image.
fn lampImage(gpa: std.mem.Allocator, k: f32, glass: geom.Color) !Image {
    const w: u32 = @intFromFloat(@ceil(16 * k) + 2);
    const h: u32 = @intFromFloat(@ceil(44 * k) + 2);
    const pixels = try gpa.alloc(u8, @as(usize, w) * h * 4);
    @memset(pixels, 0);
    var img: Image = .{ .width = w, .height = h, .pixels = pixels };
    const ox = 8 * k + 1;
    const oy = 10 * k + 1;
    const P = [2]f32;
    const pt = struct {
        fn f(x: f32, y: f32, kk: f32, a: f32, b2: f32) P {
            return .{ a + x * kk, b2 + y * kk };
        }
    }.f;
    fillConvex(&img, &.{ pt(-1, 6, k, ox, oy), pt(1, 6, k, ox, oy), pt(1, 34, k, ox, oy), pt(-1, 34, k, ox, oy) }, post);
    fillConvex(&img, &.{ pt(-6.5, -4.5, k, ox, oy), pt(6.5, -4.5, k, ox, oy), pt(4.5, 6.5, k, ox, oy), pt(-4.5, 6.5, k, ox, oy) }, post);
    fillConvex(&img, &.{ pt(-5.4, -3.5, k, ox, oy), pt(5.4, -3.5, k, ox, oy), pt(3.6, 5.5, k, ox, oy), pt(-3.6, 5.5, k, ox, oy) }, glass);
    fillConvex(&img, &.{ pt(-8, -4, k, ox, oy), pt(0, -10, k, ox, oy), pt(8, -4, k, ox, oy) }, post);
    return img;
}

/// Fills a convex polygon, clockwise on the screen, with 4 x 4 samples in
/// each pixel.
fn fillConvex(img: *Image, pts: []const [2]f32, color: geom.Color) void {
    var x0: f32 = 1e9;
    var y0: f32 = 1e9;
    var x1: f32 = -1e9;
    var y1: f32 = -1e9;
    for (pts) |p| {
        x0 = @min(x0, p[0]);
        y0 = @min(y0, p[1]);
        x1 = @max(x1, p[0]);
        y1 = @max(y1, p[1]);
    }
    const ys: u32 = @intFromFloat(@max(0, @floor(y0)));
    const ye: u32 = @intFromFloat(@min(@as(f32, @floatFromInt(img.height)), @ceil(y1)));
    const xs: u32 = @intFromFloat(@max(0, @floor(x0)));
    const xe: u32 = @intFromFloat(@min(@as(f32, @floatFromInt(img.width)), @ceil(x1)));
    var py = ys;
    while (py < ye) : (py += 1) {
        var px = xs;
        while (px < xe) : (px += 1) {
            var n: u32 = 0;
            for (0..4) |sy| for (0..4) |sx| {
                const x = @as(f32, @floatFromInt(px)) + (@as(f32, @floatFromInt(sx)) + 0.5) / 4;
                const y = @as(f32, @floatFromInt(py)) + (@as(f32, @floatFromInt(sy)) + 0.5) / 4;
                if (inside(pts, x, y)) n += 1;
            };
            if (n == 0) continue;
            const at = (@as(usize, py) * img.width + px) * 4;
            over(img.pixels[at..][0..4], @floatFromInt(color.r), @floatFromInt(color.g), @floatFromInt(color.b), @as(f32, @floatFromInt(n)) / 16);
        }
    }
}

fn inside(pts: []const [2]f32, x: f32, y: f32) bool {
    for (pts, 0..) |a, i| {
        const b = pts[(i + 1) % pts.len];
        if ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]) < 0) return false;
    }
    return true;
}

/// The art of the app: centered on the color of its top-left pixel, made
/// smaller when it is larger than the screen or the logo limit.
fn fromFile(gpa: std.mem.Allocator, io: std.Io, path: []const u8, width: u32, height: u32) !Splash {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(64 << 20));
    defer gpa.free(bytes);
    const max_w = @min(width, max_logo);
    const max_h = @min(height, max_logo);
    var img: Image = if (svg.isSvg(bytes)) blk: {
        const probe = try svg.decode(gpa, bytes, .{});
        defer gpa.free(probe.pixels);
        const f = @min(@as(f32, @floatFromInt(max_w)) / @as(f32, @floatFromInt(probe.width)), @as(f32, @floatFromInt(max_h)) / @as(f32, @floatFromInt(probe.height)));
        if (f >= 1) break :blk .{ .width = probe.width, .height = probe.height, .pixels = try gpa.dupe(u8, probe.pixels) };
        break :blk try svg.decode(gpa, bytes, .{ .scale = f });
    } else try png.decode(gpa, bytes);
    errdefer gpa.free(img.pixels);
    if (img.width > max_w or img.height > max_h) {
        const small = try shrink(gpa, img, max_w, max_h);
        gpa.free(img.pixels);
        img = small;
    }
    const p = img.pixels;
    return .{
        .logo = img,
        .background = .{ .r = p[0], .g = p[1], .b = p[2] },
        .width = width,
        .height = height,
        .key = key(img.width, img.height, 2),
    };
}

fn key(w: u32, h: u32, kind: u64) u64 {
    // Far from the keys of the photo images of the app.
    return 0x5a1a_5000_0000_0000 | (kind << 40) | (@as(u64, w) << 20) | h;
}

/// SRC over DST, both RGBA with straight alpha.
fn over(dst: []u8, r: f32, g: f32, b: f32, a: f32) void {
    const da = @as(f32, @floatFromInt(dst[3])) / 255;
    const oa = a + da * (1 - a);
    if (oa <= 0) return;
    const mix = struct {
        fn f(s: f32, d: u8, sa: f32, dda: f32, outa: f32) u8 {
            return @intFromFloat(@round(std.math.clamp((s * sa + @as(f32, @floatFromInt(d)) * dda * (1 - sa)) / outa, 0, 255)));
        }
    }.f;
    dst[0] = mix(r, dst[0], a, da, oa);
    dst[1] = mix(g, dst[1], a, da, oa);
    dst[2] = mix(b, dst[2], a, da, oa);
    dst[3] = @intFromFloat(@round(oa * 255));
}

fn blitRun(gpa: std.mem.Allocator, dst: *Image, run: *const shape.Run, x0: f32, baseline: f32, color: geom.Color) !void {
    for (run.glyphs) |g| {
        const gx = x0 + g.x;
        const ix = @floor(gx);
        const bm = try Atlas.glyphBitmap(gpa, run.font, g.id, gx - ix);
        defer gpa.free(bm.pixels);
        const ox: i32 = @as(i32, @intFromFloat(ix)) + bm.left;
        const oy: i32 = @as(i32, @intFromFloat(@round(baseline + g.y))) + bm.top;
        for (0..bm.height) |y| for (0..bm.width) |x| {
            const cov = bm.pixels[y * bm.width + x];
            if (cov == 0) continue;
            const px = ox + @as(i32, @intCast(x));
            const py = oy + @as(i32, @intCast(y));
            if (px < 0 or py < 0 or px >= dst.width or py >= dst.height) continue;
            const at = (@as(usize, @intCast(py)) * dst.width + @as(usize, @intCast(px))) * 4;
            over(dst.pixels[at..][0..4], @floatFromInt(color.r), @floatFromInt(color.g), @floatFromInt(color.b), @as(f32, @floatFromInt(cov)) / 255);
        };
    }
}

/// A smaller copy that fits `max_w` x `max_h`, with the shape kept: each
/// pixel is the mean of its box in the source.
fn shrink(gpa: std.mem.Allocator, src: Image, max_w: u32, max_h: u32) !Image {
    const f = @min(@as(f64, @floatFromInt(max_w)) / @as(f64, @floatFromInt(src.width)), @as(f64, @floatFromInt(max_h)) / @as(f64, @floatFromInt(src.height)));
    const w: u32 = @max(1, @as(u32, @intFromFloat(@floor(@as(f64, @floatFromInt(src.width)) * f))));
    const h: u32 = @max(1, @as(u32, @intFromFloat(@floor(@as(f64, @floatFromInt(src.height)) * f))));
    const out = try gpa.alloc(u8, @as(usize, w) * h * 4);
    for (0..h) |y| for (0..w) |x| {
        const sx0: usize = @intFromFloat(@as(f64, @floatFromInt(x)) / f);
        const sy0: usize = @intFromFloat(@as(f64, @floatFromInt(y)) / f);
        const sx1: usize = @min(src.width, @max(sx0 + 1, @as(usize, @intFromFloat(@as(f64, @floatFromInt(x + 1)) / f))));
        const sy1: usize = @min(src.height, @max(sy0 + 1, @as(usize, @intFromFloat(@as(f64, @floatFromInt(y + 1)) / f))));
        var sum: [4]u64 = @splat(0);
        for (sy0..sy1) |sy| for (sx0..sx1) |sx| {
            const p = src.pixels[(sy * src.width + sx) * 4 ..][0..4];
            for (0..4) |c| sum[c] += p[c];
        };
        const n: u64 = (sy1 - sy0) * (sx1 - sx0);
        for (0..4) |c| out[(y * w + x) * 4 + c] = @intCast(sum[c] / n);
    };
    return .{ .width = w, .height = h, .pixels = out };
}

test "splash: the street of the lamplighter, on the night" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    var s = (try make(gpa, std.testing.io, &fonts, .lamplighter, 800, 480)).?;
    defer s.deinit(gpa);
    const w = s.words.?;
    try std.testing.expect(!s.stacked and 35.5 * s.k + @as(f32, @floatFromInt(w.width)) <= 800 * 0.92);
    try std.testing.expect(44 * s.k <= 480);
    try std.testing.expectEqual(night, s.background);
    // The words: some pixels of the gold of "ztk" in the right half.
    var gold_px: usize = 0;
    for (w.width / 2..w.width) |x| for (0..w.height) |y| {
        const q = w.pixels[(y * w.width + x) * 4 ..][0..4];
        if (q[3] > 200 and q[0] == gold.r and q[1] == gold.g and q[2] == gold.b) gold_px += 1;
    };
    try std.testing.expect(gold_px > 50);
    // The glass of the lamp: off, then gold.
    for (s.lamp, [_]geom.Color{ lamp_off, gold }) |li, c| {
        const l = li.?;
        const cx: usize = @intFromFloat(8 * s.k + 1);
        const cy: usize = @intFromFloat(10 * s.k + 1 + s.k);
        const q = l.pixels[(cy * l.width + cx) * 4 ..][0..4];
        try std.testing.expect(q[3] == 255 and q[0] == c.r and q[1] == c.g and q[2] == c.b);
    }
}

test "splash: a tall screen puts the words under the street" {
    if (builtin.os.tag != .linux) return error.SkipZigTest;
    const gpa = std.testing.allocator;
    var fonts = try font_mod.Fonts.init(gpa);
    defer fonts.deinit();
    var s = (try make(gpa, std.testing.io, &fonts, .lamplighter, 480, 800)).?;
    defer s.deinit(gpa);
    try std.testing.expect(s.stacked and @as(f32, @floatFromInt(s.words.?.width)) <= 480 * 0.92 + 1 and 29.5 * s.k <= 480);
}

test "splash: the opacity falls from 1 to 0 in the fade" {
    try std.testing.expectEqual(@as(f32, 1), opacity(0));
    try std.testing.expectEqual(@as(f32, 0), opacity(fade_us));
    try std.testing.expect(opacity(fade_us / 2) > 0.4 and opacity(fade_us / 2) < 0.6);
    try std.testing.expectEqual(Art.none, Art.parse("none"));
    try std.testing.expectEqual(Art.lamplighter, Art.parse("lamplighter"));
}
