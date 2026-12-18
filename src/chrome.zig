//! The chrome of TclOS: a status strip that the OS draws below the view
//! of the app, as an emulator shows its own data at the edge of its
//! screen. The app never covers it and never draws it.
//!
//! The look is the night chassis of the theme Deck (`themes/deck.css`),
//! after the UI of Printdeck: a dark plate with a light line along its
//! top, the name of the OS in print with an LED, and a sunk LCD window
//! with dim amber keys and bright amber values. Each edge is sharp: no
//! blur and no gradient.
//!
//! The text is rasterized with the glyph rasterizer of ztk
//! (`text/raster.zig`), each glyph once for each face and size. The strip
//! goes straight into the rows of the framebuffer below the view, as
//! words of xrgb8888.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztk = @import("ztk.zig");
const ttf = ztk.ttf;
const graster = ztk.raster;
const path = @import("path.zig");

/// The rows of the strip.
pub const height: u32 = 36;

/// The night palette of Deck, 0xRRGGBB.
const chassis: u32 = 0x1c1c1a;
const shine: u32 = 0x34332f;
const edge: u32 = 0x060606;
const print: u32 = 0xc2bcb0;
const lcd: u32 = 0x080808;
const lcd_shade: u32 = 0x000000;
const ink: u32 = 0xff8c4a;
const ink_dim: u32 = 0x9a5e36;
const cell: u32 = 0x2a211a;
const led_on: u32 = 0xff7a3a;
const led_off: u32 = 0x3a3834;
const led_stop: u32 = 0xff5a4a;

/// The state of the LED: the frame rate is good, low, or bad.
pub const Led = enum { on, off, stop };

/// A task of the OS that the strip shows after the label: a ring that
/// fills, and a short text such as "trial 42 s" or "card 37%".
pub const Task = struct { text: []const u8, done: f32 };

/// One field of the LCD: a dim key and a bright value. A field with
/// `sep` draws a thin cell line before it.
/// `slot` is the count of characters that the value can take: the value
/// is right-aligned in that room, so no field moves when a value grows.
pub const Field = struct { key: []const u8 = "", value: []const u8, sep: bool = false, slot: u8 = 0 };

const Face = enum(u2) { mono, bold };
const Glyph = struct { bm: graster.Bitmap, adv: f32 };

var gpa: std.mem.Allocator = undefined;
var faces: [2]?ttf.Face = .{ null, null };
var cache: std.AutoHashMapUnmanaged(u32, Glyph) = .empty;

pub fn init(a: std.mem.Allocator) void {
    gpa = a;
    faces[@backingInt(Face.mono)] = ttf.Face.init(@embedFile("mono_regular")) catch null;
    faces[@backingInt(Face.bold)] = ttf.Face.init(@embedFile("inter_bold")) catch null;
}

fn glyph(face: Face, size: f32, c: u8) ?Glyph {
    const f = &(faces[@backingInt(face)] orelse return null);
    const k: u32 = (@as(u32, @backingInt(face)) << 30) | (@as(u32, @intFromFloat(size * 4)) << 8) | c;
    if (cache.get(k)) |g| return g;
    const id = f.glyphIndex(c);
    const scale = size / @as(f32, @floatFromInt(f.units_per_em));
    const o = f.outline(gpa, id) catch return null;
    defer o.deinit(gpa);
    const bm = graster.rasterize(gpa, o, scale, 0) catch return null;
    const g: Glyph = .{ .bm = bm, .adv = @as(f32, @floatFromInt(f.advance(id))) * scale };
    cache.put(gpa, k, g) catch return null;
    return g;
}

/// The rows of the framebuffer that the strip draws on.
const Rows = struct {
    mem: []u8,
    stride: u32,
    w: u32,
    y0: u32,

    fn set(r: Rows, x: i32, y: i32, c: u32) void {
        if (x < 0 or y < 0 or x >= r.w or y >= height) return;
        const at = (@as(usize, r.y0) + @as(usize, @intCast(y))) * r.stride + @as(usize, @intCast(x)) * 4;
        std.mem.writeInt(u32, r.mem[at..][0..4], 0xff00_0000 | c, .little);
    }

    fn get(r: Rows, x: i32, y: i32) u32 {
        const at = (@as(usize, r.y0) + @as(usize, @intCast(y))) * r.stride + @as(usize, @intCast(x)) * 4;
        return std.mem.readInt(u32, r.mem[at..][0..4], .little);
    }

    fn fill(r: Rows, x0: i32, y0: i32, x1: i32, y1: i32, c: u32) void {
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) r.set(x, y, c);
        }
    }

    /// A box with corners cut by RAD pixels in steps, crisp at each edge.
    fn round(r: Rows, x0: i32, y0: i32, x1: i32, y1: i32, rad: i32, c: u32) void {
        var y = y0;
        while (y < y1) : (y += 1) {
            const dy = @max(y0 + rad - 1 - y, y - (y1 - rad));
            var cut: i32 = 0;
            if (dy > 0) {
                const d = rad - 1;
                while (cut < rad and (d - cut) * (d - cut) + dy * dy > d * d) cut += 1;
            }
            var x = x0 + cut;
            while (x < x1 - cut) : (x += 1) r.set(x, y, c);
        }
    }

    /// The color C over the pixel X Y with the weight COV (0 to 255).
    fn blend(r: Rows, x: i32, y: i32, c: u32, cov: u32) void {
        if (cov == 0 or x < 0 or y < 0 or x >= r.w or y >= height) return;
        const d = r.get(x, y);
        var out: u32 = 0;
        inline for (.{ 0, 8, 16 }) |sh| {
            const dc = (d >> sh) & 255;
            const cc = (c >> sh) & 255;
            out |= ((cc * cov + dc * (255 - cov) + 127) / 255) << sh;
        }
        r.set(x, y, out);
    }

    /// A ring of outer radius RO and stroke W around the center CX CY: a
    /// dim track, and an arc in C from 12 o'clock, clockwise, over the
    /// part DONE (0 to 1) of the circle. The bands come from `Shape.arc`,
    /// as the ring type of `ttk::progressbar` draws them (#2447). The
    /// cover of a pixel is the count of its 16 samples inside a band.
    fn ring(r: Rows, cx: f32, cy: f32, ro: f32, w: f32, done: f32, c: u32, track: u32) void {
        var buf: [16 * 1024]u8 = undefined;
        var fba = std.heap.FixedBufferAllocator.init(&buf);
        const a = fba.allocator();
        var on: path.Shape = .{};
        var off: path.Shape = .{};
        const sweep = std.math.clamp(done, 0, 1) * std.math.tau;
        on.arc(a, cx, cy, ro, w, 0, sweep) catch return;
        off.arc(a, cx, cy, ro, w, sweep, std.math.tau - sweep) catch return;
        const x0: i32 = @intFromFloat(@floor(cx - ro));
        const y0: i32 = @intFromFloat(@floor(cy - ro));
        const x1: i32 = @intFromFloat(@ceil(cx + ro));
        const y1: i32 = @intFromFloat(@ceil(cy + ro));
        var y = y0;
        while (y < y1) : (y += 1) {
            var x = x0;
            while (x < x1) : (x += 1) {
                var n_on: u32 = 0;
                var n_off: u32 = 0;
                for (0..4) |j| for (0..4) |k| {
                    const sx = @as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(k)) + 0.5) / 4;
                    const sy = @as(f32, @floatFromInt(y)) + (@as(f32, @floatFromInt(j)) + 0.5) / 4;
                    if (path.inside(&on, sx, sy)) n_on += 1 else if (path.inside(&off, sx, sy)) n_off += 1;
                };
                r.blend(x, y, track, n_off * 255 / 16);
                r.blend(x, y, c, n_on * 255 / 16);
            }
        }
    }

    /// Text from X with its baseline at row BASE; gives the x after it.
    fn text(r: Rows, face: Face, size: f32, x0: f32, base: i32, s: []const u8, c: u32) f32 {
        var x = x0;
        for (s) |ch| {
            const g = glyph(face, size, ch) orelse continue;
            const gx: i32 = @as(i32, @intFromFloat(@round(x))) + g.bm.left;
            const gy: i32 = base + g.bm.top;
            for (0..g.bm.height) |j| for (0..g.bm.width) |i| {
                const cov: u32 = g.bm.pixels[j * g.bm.width + i];
                if (cov == 0) continue;
                const px = gx + @as(i32, @intCast(i));
                const py = gy + @as(i32, @intCast(j));
                if (px < 0 or py < 0 or px >= r.w or py >= height) continue;
                const d = r.get(px, py);
                var out: u32 = 0;
                inline for (.{ 0, 8, 16 }) |sh| {
                    const dc = (d >> sh) & 255;
                    const cc = (c >> sh) & 255;
                    out |= ((cc * cov + dc * (255 - cov) + 127) / 255) << sh;
                }
                r.set(px, py, out);
            };
            x += @round(g.adv);
        }
        return x;
    }
};

fn textWidth(face: Face, size: f32, s: []const u8) f32 {
    var w: f32 = 0;
    for (s) |ch| if (glyph(face, size, ch)) |g| {
        w += @round(g.adv);
    };
    return w;
}

const mono_size: f32 = 17;
const key_size: f32 = 13;

/// The room of a value: its slot of digits, or its own width.
fn valueWidth(f: Field) f32 {
    const own = textWidth(.mono, mono_size, f.value);
    if (f.slot == 0) return own;
    return @max(own, textWidth(.mono, mono_size, "0") * @as(f32, @floatFromInt(f.slot)));
}

fn fieldsWidth(fields: []const Field) f32 {
    var w: f32 = 0;
    for (fields, 0..) |f, k| {
        if (k > 0) w += if (f.sep) 23 else 12;
        if (f.key.len > 0) w += textWidth(.mono, key_size, f.key) + 5;
        w += valueWidth(f);
    }
    return w;
}

/// The count of the first fields of LEFT that fit in ROOM pixels with all
/// of RIGHT and a gap between them. The first 4 fields always stay.
fn fitCount(left: []const Field, right: []const Field, room: f32) usize {
    var n = left.len;
    while (n > 4 and fieldsWidth(left[0..n]) + 24 + fieldsWidth(right) > room) n -= 1;
    return n;
}

test "the fields of the two ends of the strip do not meet" {
    const t = std.testing;
    init(t.allocator);
    defer {
        var it = cache.valueIterator();
        while (it.next()) |g| g.bm.deinit(t.allocator);
        cache.deinit(t.allocator);
        cache = .empty;
    }
    const left = [_]Field{
        .{ .key = "FPS", .value = "60", .slot = 2 },               .{ .key = "MAX", .value = "17", .slot = 4 },
        .{ .key = "CPU", .value = "43%", .sep = true, .slot = 4 }, .{ .key = "MEM", .value = "78", .slot = 5 },
        .{ .key = "S", .value = "4", .sep = true, .slot = 4 },     .{ .key = "D", .value = "28", .slot = 4 },
        .{ .key = "C", .value = "1", .slot = 4 },
    };
    const right = [_]Field{ .{ .key = "TX", .value = "12", .slot = 5 }, .{ .key = "RX", .value = "9", .slot = 5 } };
    const all = fieldsWidth(&left) + 24 + fieldsWidth(&right);
    try t.expectEqual(left.len, fitCount(&left, &right, all));
    const n = fitCount(&left, &right, all - 1);
    try t.expect(n < left.len and n >= 4);
    try t.expect(fieldsWidth(left[0..n]) + 24 + fieldsWidth(&right) <= all - 1);
}

/// Draws the strip in rows Y0 to Y0 + `height` of the framebuffer MEM
/// (STRIDE bytes for each row, W pixels): the name with the LED at the
/// left, the name of the build (LABEL, if any) after the LED, then the
/// LCD window with LEFT from its left end and RIGHT at its right end.
pub fn draw(mem: []u8, stride: u32, w: u32, y0: u32, label: []const u8, led: Led, task: ?Task, left: []const Field, right: []const Field) void {
    if (faces[0] == null or faces[1] == null) return;
    const r: Rows = .{ .mem = mem, .stride = stride, .w = w, .y0 = y0 };
    const wi: i32 = @intCast(w);
    const h: i32 = height;
    // The plate: an edge line, a light line, and the face.
    r.fill(0, 0, wi, h, chassis);
    r.fill(0, 0, wi, 1, edge);
    r.fill(0, 1, wi, 2, shine);
    // The name in print, and the LED.
    var x = r.text(.bold, 16, 14, 25, "TclOS", print);
    const lx: i32 = @as(i32, @intFromFloat(x)) + 11;
    r.round(lx - 1, 11, lx + 11, 23, 6, edge);
    r.round(lx, 12, lx + 10, 22, 5, switch (led) {
        .on => led_on,
        .off => led_off,
        .stop => led_stop,
    });
    x = @floatFromInt(lx + 22);
    if (label.len > 0) x = r.text(.mono, key_size, x - 6, 25, label, print) + 12;
    if (task) |t| {
        r.ring(x + 8, 18, 8, 3, std.math.clamp(t.done, 0, 1), ink, cell);
        x = r.text(.mono, key_size, x + 22, 25, t.text, ink) + 12;
    }
    // The LCD window: an edge, the dark glass, and a shadow along its top.
    const wx0: i32 = @intFromFloat(x);
    const wx1: i32 = wi - 6;
    r.round(wx0, 5, wx1, h - 4, 5, edge);
    r.round(wx0 + 1, 6, wx1 - 1, h - 5, 4, lcd);
    r.fill(wx0 + 5, 6, wx1 - 5, 8, lcd_shade);
    // The fields of the two ends must not meet: with too little room, the
    // last fields of the left end (the stage times) go first.
    const n = fitCount(left, right, @floatFromInt(wx1 - wx0 - 24));
    put(r, @floatFromInt(wx0 + 12), 25, left[0..n]);
    put(r, @as(f32, @floatFromInt(wx1 - 12)) - fieldsWidth(right), 25, right);
}

fn put(r: Rows, x0: f32, base: i32, fields: []const Field) void {
    var x = x0;
    for (fields, 0..) |f, k| {
        if (k > 0) {
            if (f.sep) {
                x += 11;
                r.fill(@intFromFloat(x), 11, @as(i32, @intFromFloat(x)) + 1, @as(i32, height) - 10, cell);
                x += 12;
            } else x += 12;
        }
        if (f.key.len > 0) x = r.text(.mono, key_size, x, base, f.key, ink_dim) + 5;
        const room = valueWidth(f);
        _ = r.text(.mono, mono_size, x + room - textWidth(.mono, mono_size, f.value), base, f.value, ink);
        x += room;
    }
}

test "the strip draws inside its rows" {
    const t = std.testing;
    init(t.allocator);
    defer {
        var it = cache.valueIterator();
        while (it.next()) |g| g.bm.deinit(t.allocator);
        cache.deinit(t.allocator);
        cache = .empty;
    }
    const w = 400;
    const buf = try t.allocator.alloc(u8, w * 4 * (height + 4));
    defer t.allocator.free(buf);
    @memset(buf, 0x55);
    draw(buf, w * 4, w, 2, "pipe1", .on, .{ .text = "trial 42 s", .done = 0.7 }, &.{ .{ .key = "FPS", .value = "60" }, .{ .key = "CPU", .value = "43%", .sep = true } }, &.{.{ .key = "TX", .value = "12" }});
    // The rows above and below stay as they were.
    for (buf[0 .. 2 * w * 4]) |b| try t.expectEqual(@as(u8, 0x55), b);
    for (buf[(2 + height) * w * 4 ..]) |b| try t.expectEqual(@as(u8, 0x55), b);
    // The top line is the edge, and the glass of the LCD has amber ink.
    try t.expectEqual(@as(u32, 0xff00_0000 | edge), std.mem.readInt(u32, buf[2 * w * 4 ..][0..4], .little));
    var amber = false;
    for (0..height) |y| for (0..w) |x| {
        const p = std.mem.readInt(u32, buf[((2 + y) * w + x) * 4 ..][0..4], .little);
        if ((p >> 16) & 255 > 200 and (p >> 8) & 255 > 100 and p & 255 < 110) amber = true;
    };
    try t.expect(amber);
}
