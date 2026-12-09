//! Text layout for one line of left-to-right text. `shape` decodes the
//! UTF-8, maps each code point to a glyph, and places each glyph at the
//! sum of the advances and the kerning before it. Positions are device
//! pixels and are not rounded per advance. An invalid UTF-8 byte gives
//! the glyph 0 and uses one byte. `measure` caches the widths.
//!
//! The text goes in extended grapheme clusters (UAX #29, `ztcl.text`).
//! Each glyph of a cluster has the byte offset of the cluster start, so
//! the caret stops only at cluster boundaries. A code point of width 0
//! after the first one of a cluster does not move the pen: a combining
//! mark goes where the anchors of the face put it (GPOS mark-to-base and
//! mark-to-mark, `ttf.Face.markOffset`). With no anchors for the pair, a
//! mark with an advance of 0 stays at the pen (fonts draw such marks to
//! the left of the origin), and a mark with an advance is centered on
//! the base. ZWJ and the variation selectors get no glyph. The layout has
//! no ligatures and no right-to-left text.
//!
//! A code point that the face of the font lacks comes from the first
//! fallback face that has it (`Fonts.addFallback`), and its glyph has
//! the number of that face.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("../base/num.zig");
const font_mod = @import("font.zig");
const Font = font_mod.Font;
const Fonts = font_mod.Fonts;
const seg = @import("ztcl").text;

/// Device pixels from the line origin.
pub const Glyph = @import("system.zig").Glyph;

pub const Run = struct {
    font: *Font,
    glyphs: []Glyph,
    /// Logical pixels, rounded up.
    width: i32,
    /// The end of the last advance, in device pixels.
    end_x: f32,

    pub fn deinit(r: *Run, gpa: std.mem.Allocator) void {
        gpa.free(r.glyphs);
        r.glyphs = &.{};
    }

    fn logical(r: *const Run, dev: f32) i32 {
        return num.pxRound(dev / r.font.scale);
    }

    /// The x position of the caret before byte `index`, in logical pixels.
    pub fn caretX(r: *const Run, text: []const u8, index: usize) i32 {
        _ = text;
        for (r.glyphs) |g| if (g.cluster >= index) return r.logical(g.x);
        return r.logical(r.end_x);
    }

    /// The byte index of the caret stop nearest to x.
    pub fn indexAt(r: *const Run, text: []const u8, x: i32) usize {
        var best: usize = text.len;
        var best_d: f32 = @abs(r.end_x / r.font.scale - @as(f32, @floatFromInt(x)));
        for (r.glyphs) |g| {
            const d = @abs(g.x / r.font.scale - @as(f32, @floatFromInt(x)));
            if (d < best_d) {
                best_d = d;
                best = g.cluster;
            }
        }
        return best;
    }
};

const Decoded = struct { cp: u21, len: u3, valid: bool };

fn decode(text: []const u8, i: usize) Decoded {
    const len = std.unicode.utf8ByteSequenceLength(text[i]) catch return .{ .cp = 0, .len = 1, .valid = false };
    if (i + len > text.len) return .{ .cp = 0, .len = 1, .valid = false };
    const cp = std.unicode.utf8Decode(text[i..][0..len]) catch return .{ .cp = 0, .len = 1, .valid = false };
    return .{ .cp = cp, .len = @intCast(len), .valid = true };
}

fn ceilWidth(dev: f32, scale: f32) i32 {
    return num.pxCeil(dev / scale - 1e-3);
}

pub fn shape(gpa: std.mem.Allocator, font: *Font, text: []const u8) !Run {
    var glyphs: std.ArrayListUnmanaged(Glyph) = .empty;
    errdefer glyphs.deinit(gpa);
    // A font of the system with a shaper of the system.
    if (font.system) |s| if (s.vtable.shape) |f| {
        const end = try f(s.ctx, gpa, font.sys_face, font.size * font.scale, text, &glyphs);
        // The glyphs of the fallback faces of the system: the chain of
        // `font` gets a font for each face up to the last one used.
        var most: u8 = 0;
        for (glyphs.items) |g| most = @max(most, g.face);
        if (most > 0) if (font.fonts) |fs| try fs.linkSystem(font, most);
        const owned = try glyphs.toOwnedSlice(gpa);
        return .{ .font = font, .glyphs = owned, .width = ceilWidth(end, font.scale), .end_x = end };
    };
    try glyphs.ensureTotalCapacityPrecise(gpa, text.len);
    const pen = try layout(font, text, gpa, &glyphs);
    const owned = try glyphs.toOwnedSlice(gpa);
    return .{ .font = font, .glyphs = owned, .width = ceilWidth(pen, font.scale), .end_x = pen };
}

/// True for a code point that has no glyph inside a cluster: ZWJ and the
/// variation selectors.
fn invisible(cp: u21) bool {
    return cp == 0x200D or (cp >= 0xFE00 and cp <= 0xFE0F) or (cp >= 0xE0100 and cp <= 0xE01EF);
}

/// A glyph and the font that has it: the font of the run (`face` 0) or
/// its fallback font number `face`.
const Picked = struct { font: *Font, gid: u16, face: u8 };

/// The glyph of `cp`: from `first` when that font has it, else from
/// `font`, else from the first fallback font of `font` that has it.
/// With none, the glyph 0 of `font`.
fn pick(font: *Font, first: Picked, cp: u21) Picked {
    if (first.font != font) {
        const g = first.font.glyph(cp);
        if (g != 0) return .{ .font = first.font, .gid = g, .face = first.face };
    }
    const g = font.glyph(cp);
    if (g != 0 or font.system != null) return .{ .font = font, .gid = g, .face = 0 };
    var f = font.fallback;
    var k: u8 = 1;
    while (f) |x| : (k += 1) {
        const fg = x.glyph(cp);
        if (fg != 0) return .{ .font = x, .gid = fg, .face = k };
        f = x.fallback;
    }
    return .{ .font = font, .gid = 0, .face = 0 };
}

/// The end of the stretch of clusters from the cluster that ends at
/// `end`, whose first code points fall to the fallback font `last`, with
/// the spaces between them: a phrase of Arabic or Hebrew stays one
/// stretch, so its words keep their order from right to left.
fn stretchEnd(font: *Font, last: *Font, text: []const u8, end: usize) usize {
    const none: Picked = .{ .font = font, .gid = 0, .face = 0 };
    var stop = end;
    var k = end;
    while (k < text.len) {
        const d = decode(text, k);
        if (!d.valid) break;
        const e = seg.graphemeEnd(text, k);
        if (d.cp == ' ') {
            k = e;
            continue;
        }
        if (pick(font, none, d.cp).font != last) break;
        k = e;
        stop = e;
    }
    return stop;
}

/// The glyph of `cp` from the first fallback font of `font` with color
/// images that has it, or null: for a base with the emoji variation
/// selector (U+FE0F) after it, which asks for the color form where the
/// face of the font has a text form.
fn pickColor(font: *Font, cp: u21) ?Picked {
    if (font.system != null) return null;
    var f = font.fallback;
    var k: u8 = 1;
    while (f) |x| : (k += 1) {
        if (x.face.hasColor()) {
            const g = x.glyph(cp);
            if (g != 0) return .{ .font = x, .gid = g, .face = k };
        }
        f = x.fallback;
    }
    return null;
}

/// True when the cluster `text` has the emoji variation selector.
fn wantsEmoji(text: []const u8) bool {
    return std.mem.indexOf(u8, text, "\u{FE0F}") != null;
}

/// True for an emoji modifier (a skin tone). After a base with a color
/// image it gets no glyph: the face has the toned image only as a
/// ligature, which this layout does not read.
fn toneModifier(cp: u21) bool {
    return cp >= 0x1F3FB and cp <= 0x1F3FF;
}

/// The most code points of a cluster that `colorCluster` reads.
const max_cluster = 32;

/// True for a code point of an emoji sequence that has no glyph of its
/// own when no ligature took it: ZWJ, a skin tone, and a tag character.
fn sequencePart(cp: u21) bool {
    return cp == 0x200D or toneModifier(cp) or (cp >= 0xE0020 and cp <= 0xE007F);
}

/// Places the cluster `text` with the color face of `first`: the glyphs
/// of its code points with no variation selector, then the ligatures of
/// the face (`ttf.Face.ligature`) from the left, so a flag, a toned
/// emoji, a keycap, and a ZWJ sequence become one glyph. A part that no
/// ligature took shows as its own glyph, except the parts of
/// `sequencePart`. False, with no glyph added, when the cluster is too
/// long or the face lacks a code point that needs a glyph.
fn colorCluster(first: Picked, text: []const u8, at: u32, pen: *f32, gpa: std.mem.Allocator, out: ?*std.ArrayListUnmanaged(Glyph)) !bool {
    const font = first.font;
    var ids: [max_cluster]u16 = undefined;
    // The code point of a glyph, or 0 for a ligature.
    var cps: [max_cluster]u21 = undefined;
    var n: usize = 0;
    var j: usize = 0;
    while (j < text.len) {
        const d = decode(text, j);
        j += d.len;
        if (!d.valid) return false;
        if (invisible(d.cp) and d.cp != 0x200D) continue;
        if (n == max_cluster) return false;
        ids[n] = if (n == 0) first.gid else font.glyph(d.cp);
        if (ids[n] == 0 and !sequencePart(d.cp)) return false;
        cps[n] = d.cp;
        n += 1;
    }
    var pos: usize = 0;
    while (pos < n) {
        const r = font.face.ligature(ids[pos..n]) orelse {
            pos += 1;
            continue;
        };
        ids[pos] = r.glyph;
        cps[pos] = 0;
        std.mem.copyForwards(u16, ids[pos + 1 .. n - (r.len - 1)], ids[pos + r.len .. n]);
        std.mem.copyForwards(u21, cps[pos + 1 .. n - (r.len - 1)], cps[pos + r.len .. n]);
        n -= r.len - 1;
    }
    const us = font.unitScale();
    for (ids[0..n], cps[0..n], 0..) |id, cp, k| {
        if (k > 0 and cp != 0 and sequencePart(cp)) continue;
        if (out) |o| try o.append(gpa, .{ .id = id, .x = pen.*, .y = 0, .cluster = at, .face = first.face });
        pen.* += @as(f32, @floatFromInt(font.advance(id))) * us;
    }
    return true;
}

/// Places the glyphs of `text` with the built-in faces, by clusters, and
/// gives the end of the pen. With no list, it only measures. A code
/// point that the face of the font lacks comes from a fallback face
/// (`pick`), with the advance of that face.
fn layout(font: *Font, text: []const u8, gpa: std.mem.Allocator, out: ?*std.ArrayListUnmanaged(Glyph)) !f32 {
    var pen: f32 = 0;
    var prev: ?Picked = null;
    var i: usize = 0;
    while (i < text.len) {
        const end = seg.graphemeEnd(text, i);
        const at = std.math.cast(u32, i) orelse std.math.maxInt(u32);
        var base_x = pen;
        var base_adv: f32 = 0;
        var base: Picked = .{ .font = font, .gid = 0, .face = 0 };
        // The last mark of the cluster and its place, for a mark on a mark.
        var last_mark: ?struct { gid: u16, face: u8, x: f32, y: f32 } = null;
        // A stretch of clusters that falls to a fallback font with a shaper
        // of its own (the fonts of the browser): that shaper places it.
        if (font.fallback != null) {
            const d0 = decode(text, i);
            if (d0.valid) {
                const first = pick(font, base, d0.cp);
                if (first.face > 0) if (first.font.system) |s| if (s.vtable.shape) |shaper| {
                    const stop = stretchEnd(font, first.font, text, end);
                    var part: std.ArrayListUnmanaged(Glyph) = .empty;
                    defer part.deinit(gpa);
                    const w = try shaper(s.ctx, gpa, first.font.sys_face, first.font.size * first.font.scale, text[i..stop], &part);
                    if (out) |o| for (part.items) |g| try o.append(gpa, .{ .id = g.id, .x = pen + g.x, .y = g.y, .cluster = at + g.cluster, .face = first.face, .color = g.color });
                    pen += w;
                    prev = null;
                    i = stop;
                    continue;
                };
            }
        }
        const emoji = font.fallback != null and wantsEmoji(text[i..end]);
        // A cluster of more than one code point whose base has a color
        // image: the ligatures of the face make it one glyph.
        if (font.fallback != null) {
            const d0 = decode(text, i);
            if (d0.valid and i + d0.len < end) {
                const first = if (emoji) pickColor(font, d0.cp) orelse pick(font, base, d0.cp) else pick(font, base, d0.cp);
                if (first.font.system == null and first.font.face.hasColor()) {
                    if (try colorCluster(first, text[i..end], at, &pen, gpa, out)) {
                        prev = first;
                        i = end;
                        continue;
                    }
                }
            }
        }
        var j = i;
        while (j < end) {
            const d = decode(text, j);
            if (j > i and d.valid and toneModifier(d.cp) and base.font.face.hasColor()) {
                j += d.len;
                continue;
            }
            const got: Picked = if (!d.valid)
                .{ .font = font, .gid = 0, .face = 0 }
            else if (emoji and j == i)
                pickColor(font, d.cp) orelse pick(font, base, d.cp)
            else
                pick(font, base, d.cp);
            const us = got.font.unitScale();
            const adv = @as(f32, @floatFromInt(got.font.advance(got.gid))) * us;
            if (j > i and d.valid and seg.props(d.cp).width == 0) {
                if (!invisible(d.cp)) {
                    var x = if (adv == 0) pen else base_x + (base_adv - adv) / 2;
                    var y: f32 = 0;
                    // The anchors of the face place the mark: on the last
                    // mark of the cluster, or on the base. The y of a
                    // glyph goes down, and the y of the font goes up.
                    // The anchors apply inside one face.
                    if (got.font.system == null) {
                        const on_mark = if (last_mark) |m| if (m.face == got.face) if (got.font.face.markOffset(m.gid, got.gid, true)) |off| .{ m, off } else null else null else null;
                        if (on_mark) |r| {
                            x = r[0].x + @as(f32, @floatFromInt(r[1][0])) * us;
                            y = r[0].y - @as(f32, @floatFromInt(r[1][1])) * us;
                        } else if (got.face == base.face) {
                            if (got.font.face.markOffset(base.gid, got.gid, false)) |off| {
                                x = base_x + @as(f32, @floatFromInt(off[0])) * us;
                                y = -@as(f32, @floatFromInt(off[1])) * us;
                            }
                        }
                    }
                    last_mark = .{ .gid = got.gid, .face = got.face, .x = x, .y = y };
                    if (out) |o| try o.append(gpa, .{ .id = got.gid, .x = x, .y = y, .cluster = at, .face = got.face });
                }
            } else {
                // The kerning applies inside one face.
                if (prev) |p| if (p.face == got.face) {
                    pen += @as(f32, @floatFromInt(got.font.kern(p.gid, got.gid))) * us;
                };
                base_x = pen;
                base_adv = adv;
                base = got;
                last_mark = null;
                if (out) |o| try o.append(gpa, .{ .id = got.gid, .x = pen, .y = 0, .cluster = at, .face = got.face });
                pen += adv;
                prev = got;
            }
            j += d.len;
        }
        i = end;
    }
    return pen;
}

/// The width of a line in logical pixels. The result is cached.
pub fn measure(fonts: *Fonts, font: *Font, text: []const u8) i32 {
    if (text.len == 0) return 0;
    var stack: [256]u8 = undefined;
    const gpa = fonts.gpa;
    const key_len = 8 + text.len;
    const heap = if (key_len > stack.len) gpa.alloc(u8, key_len) catch return computeWidth(gpa, font, text) else null;
    defer if (heap) |h| gpa.free(h);
    const key = if (heap) |h| h else stack[0..key_len];
    std.mem.writeInt(u64, key[0..8], @intFromPtr(font), .little);
    @memcpy(key[8..], text);
    if (fonts.widths.get(key)) |w| return w;
    const w = computeWidth(gpa, font, text);
    if (fonts.widths.count() >= 4096) fonts.clearWidths();
    const owned = gpa.dupe(u8, key) catch return w;
    fonts.widths.put(gpa, owned, w) catch gpa.free(owned);
    return w;
}

/// The run of `text` in `font` from the cache of `fonts`, shaped at its
/// first use. The cache owns the glyphs: the caller does not deinit the
/// run, and keeps it only until the next call that can change the cache.
/// The cache holds at most 4096 lines, as the cache of `measure`.
pub fn cached(fonts: *Fonts, font: *Font, text: []const u8) !Run {
    var stack: [256]u8 = undefined;
    const gpa = fonts.gpa;
    const key_len = 8 + text.len;
    const heap = if (key_len > stack.len) try gpa.alloc(u8, key_len) else null;
    defer if (heap) |h| gpa.free(h);
    const key = if (heap) |h| h else stack[0..key_len];
    std.mem.writeInt(u64, key[0..8], @intFromPtr(font), .little);
    @memcpy(key[8..], text);
    if (fonts.runs.get(key)) |r| return .{ .font = font, .glyphs = r.glyphs, .width = r.width, .end_x = r.end_x };
    return put(fonts, font, text, key);
}

fn put(fonts: *Fonts, font: *Font, text: []const u8, key: []const u8) !Run {
    const gpa = fonts.gpa;
    var run = try shape(gpa, font, text);
    errdefer run.deinit(gpa);
    if (fonts.runs.count() >= 4096) fonts.clearRuns();
    const owned = try gpa.dupe(u8, key);
    errdefer gpa.free(owned);
    try fonts.runs.put(gpa, owned, .{ .glyphs = run.glyphs, .width = run.width, .end_x = run.end_x });
    return run;
}

fn computeWidth(gpa: std.mem.Allocator, font: *Font, text: []const u8) i32 {
    if (font.system) |s| if (s.vtable.shape != null) {
        var run = shape(gpa, font, text) catch return 0;
        defer run.deinit(gpa);
        return run.width;
    };
    const pen = layout(font, text, gpa, null) catch return 0;
    return ceilWidth(pen, font.scale);
}
