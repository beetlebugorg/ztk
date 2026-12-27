//! Fonts and font descriptions. `Fonts` holds the faces that the program
//! adds, and a cache of `Font` values, one for each face, size, and
//! scale. The package has two faces: the variable fonts of Inter and
//! JetBrains Mono. A family name of a monospace font (see
//! `isMono`) selects JetBrains Mono, and each other name selects Inter.
//! A third face, of symbols, is the first fallback face of each font.
//! The weight of the description is the value of the axis `wght` of a
//! variable face (docs/dev/variable-fonts.md): a `Font` keeps its
//! normalized coordinates, its advances from `HVAR`, and its kerning with
//! the deltas of `GPOS`, and the atlas asks for its outlines at them. With a finder of the
//! installed fonts (`fontdir.zig`, the program gives one on Linux), each
//! other family name first asks the finder for the nearest face of that
//! family, and the face goes into `faces`. With a text engine of the
//! system (`system.zig`, DirectWrite on Windows), `get` opens a face of
//! the system for the description, and the methods of `Font` ask the
//! system for its glyphs and metrics. The names Inter and JetBrains Mono
//! keep the faces of the package there too.
//! In the Tk themes (`setTkFaces`), with no text engine of the system,
//! the families of Courier, Helvetica, and Times, their aliases, and the
//! generic names go to Liberation Mono, Sans, and Serif: fonts with the
//! advance widths of those families, so text has the sizes of Tk on X11.
//! Another family that no face has goes to Liberation Sans, as Tk gives
//! its default family to an unknown name. A Tk face has no line gap: the
//! linespace of Tk is ascent + descent.
//! `parseTk` reads the font values of Tk.
//!
//! Two tables of `Fonts` serve all the sizes of a face (ztk#1055). The
//! advances of a variable face at a point on its axes fill one table, a
//! glyph at its first use, so a new weight costs no delta of `HVAR` for
//! the glyphs that no text has. The kerning reads the flat tables of
//! `ttf.KernIndex`, built once for each face, in place of a search of
//! the coverage and class tables of each subtable for each pair.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const build_options = @import("build_options");
const num = @import("../base/num.zig");
const ttf = @import("ttf.zig");
const system_mod = @import("system.zig");
pub const System = system_mod.System;
const fontdir = @import("fontdir.zig");
pub const Finder = fontdir.Finder;

pub const FontDesc = struct {
    family: []const u8 = "system-ui",
    /// Logical pixels.
    size: f32 = 13,
    /// 100 to 900.
    weight: u16 = 400,
    italic: bool = false,
    /// The width of the digits: `tabular` gives each ASCII digit the
    /// width of the widest digit, so a number that changes keeps its
    /// width. `auto` lets the style choose (`style.zig`); `Fonts.get`
    /// reads it as `proportional`.
    numeric: Numeric = .auto,
    /// `letter-spacing`: logical pixels after each character.
    tracking: f32 = 0,
    /// `line-height`: logical pixels, or below 0 a factor of the size
    /// (-1.5 for `line-height: 1.5`). 0 is `normal`: the height of the face.
    leading: f32 = 0,
};

pub const Numeric = enum { auto, tabular, proportional };

/// The shear of a slanted font: tan 12°, the angle of most italics.
pub const slant_shear: f32 = 0.2126;

/// Logical pixels, rounded up.
fn roundI16(v: f32) i16 {
    return @intFromFloat(std.math.clamp(@round(v), std.math.minInt(i16), std.math.maxInt(i16)));
}

/// The vertical sizes of a font in logical pixels. `lift` is how far the
/// middle of the capitals is below the middle of the line box: a single
/// line of text in the middle of a box moves up by it, so that its
/// capitals, not its line box, are in the middle (`paint.label`). The
/// ascent of a face has room for accents above the capitals, so the line
/// box is not even around them. 0 when the face gives no cap height.
/// `underline` and `strikeout` are the lines of `-underline` and
/// `-overstrike` (`decorationLine`).
pub const Metrics = struct {
    ascent: i32,
    descent: i32,
    line_height: i32,
    lift: f32 = 0,
    underline: Line = .{ .y = 1 },
    strikeout: Line = .{ .y = 0 },

    /// The top row of a line of a text from its baseline, down, and its
    /// height.
    pub const Line = struct { y: i32, h: i32 = 1 };
};

/// A line of a face at `scale` logical pixels for each font unit, in
/// whole logical pixels of at least one. A face with no line of its own
/// gets one of a sixteenth of the line height `lh`, with its top at
/// `y`. No line is thicker than `most`, so a bad value of a face does
/// not cover the text.
fn decorationLine(m: system_mod.FaceMetrics.Line, scale: f32, lh: i32, y: i32, most: i32) Metrics.Line {
    if (m.thickness <= 0) return .{ .y = y, .h = std.math.clamp(@divTrunc(num.add(lh, 8), 16), 1, most) };
    return .{
        .y = num.pxRound(-@as(f32, @floatFromInt(m.top)) * scale),
        .h = std.math.clamp(num.pxRound(@as(f32, @floatFromInt(m.thickness)) * scale), 1, most),
    };
}

pub const Font = struct {
    /// The TrueType face. A font of the system keeps the first face here,
    /// and each method asks the system.
    face: *const ttf.Face,
    /// The text engine of the system and its face, for a font of the system.
    system: ?System = null,
    sys_face: u32 = 0,
    /// Logical pixels.
    size: f32,
    /// Device pixels for each logical pixel.
    scale: f32,
    /// The font of the next fallback face at the same size and scale,
    /// for a code point that this face lacks. For a font of the system,
    /// the chain of the fallback faces that its shaper found so far
    /// (`System.VTable.fallback`), which `shape` extends.
    fallback: ?*Font = null,
    /// The fonts that made a font of the system, for the fonts of its
    /// fallback chain.
    fonts: ?*Fonts = null,
    /// The normalized coordinates of a variable face, one for each axis,
    /// and the advance of each glyph at them, in font units. Empty for a
    /// face with no axes. `Fonts` owns the advances, and the fonts of
    /// one face at the same coordinates share them. A glyph gets its
    /// advance at its first use: `unread` marks the others.
    coords: [ttf.vary.max_axes]i16 = @splat(0),
    advances: []i32 = &.{},
    /// The underline and the strikeout of a TrueType face, with the
    /// deltas of `MVAR` at the coordinates.
    underline: system_mod.FaceMetrics.Line = .{},
    strikeout: system_mod.FaceMetrics.Line = .{},
    /// A cache of the glyphs of the ASCII characters. 0xffff is "not read yet".
    ascii: [128]u16 = @splat(0xffff),
    /// The flat kerning tables of the face (`ttf.KernIndex`), which
    /// `Fonts` owns, or null for the searches of the tables.
    kern_index: ?*const ttf.KernIndex = null,
    /// A direct-mapped cache of kerning pairs.
    kern_cache: [256]KernEntry = @splat(.{}),
    /// Each ASCII digit has the width of the widest digit (`shape.tabulate`).
    tabular: bool = false,
    /// An italic of a face with no italic: the atlas slants each glyph by
    /// `slant_shear` (`atlas.glyphBitmap`).
    slant: bool = false,
    /// For a font with tabular digits, the font with the same glyphs, and
    /// for that font, its twin with tabular digits (`Fonts.tabularOf`).
    base: ?*Font = null,
    twin: ?*Font = null,
    /// The advance of the widest digit in device pixels. Below 0 is "not read yet".
    digit_w: f32 = -1,
    /// The blue zones of the face for slight hinting, read at the first
    /// hinted glyph (`text/hint.zig`).
    blues: ?@import("hint.zig").Blues = null,
    /// `letter-spacing` and `line-height` of the description
    /// (`FontDesc`), and the font with no spacing that this font spaces
    /// (`Fonts.spacedOf`).
    tracking: f32 = 0,
    leading: f32 = 0,
    spaced_of: ?*Font = null,

    const KernEntry = struct { key: u32 = 0xffff_ffff, value: i16 = 0 };
    const unread = std.math.minInt(i32);

    pub fn glyph(f: *Font, cp: u21) u16 {
        if (cp < 128) {
            if (f.ascii[cp] == 0xffff) f.ascii[cp] = f.glyphOf(cp);
            return f.ascii[cp];
        }
        return f.glyphOf(cp);
    }

    /// The kerning of a pair in font units.
    pub fn kern(f: *Font, left: u16, right: u16) i16 {
        const key = (@as(u32, left) << 16) | right;
        const slot = &f.kern_cache[(key *% 2654435761) >> 24];
        if (slot.key == key) return slot.value;
        const v: i16 = if (f.system) |s| std.math.cast(i16, s.kern(f.sys_face, left, right)) orelse 0 else if (f.kern_index) |ix| roundI16(f.face.kerningIndexed(ix, left, right, if (f.advances.len > 0) f.axisCoords() else &.{})) else if (f.advances.len > 0) roundI16(f.face.kerningAt(left, right, f.axisCoords())) else f.face.kerning(left, right);
        slot.* = .{ .key = key, .value = v };
        return v;
    }

    fn glyphOf(f: *const Font, cp: u21) u16 {
        if (f.system) |s| return s.glyph(f.sys_face, cp);
        return f.face.glyphIndex(cp);
    }

    /// The advance of a glyph in font units.
    pub fn advance(f: *const Font, gid: u16) i32 {
        if (f.system) |s| return s.advance(f.sys_face, gid);
        if (gid < f.advances.len) {
            const a = &f.advances[gid];
            if (a.* == unread) a.* = @intFromFloat(@round(f.face.advanceAt(gid, f.axisCoords())));
            return a.*;
        }
        return f.face.advance(gid);
    }

    /// The vertical metrics of the face, in font units.
    pub fn faceMetrics(f: *const Font) system_mod.FaceMetrics {
        if (f.system) |s| return s.metrics(f.sys_face);
        return .{ .units_per_em = f.face.units_per_em, .ascent = f.face.ascent, .descent = f.face.descent, .line_gap = f.face.line_gap, .cap_height = f.face.cap_height, .underline = f.underline, .strikeout = f.strikeout };
    }

    /// Reads the underline and the strikeout of the face. The deltas of
    /// `MVAR` have the tags `undo`, `unds`, `stro`, and `strs`.
    fn readLines(f: *Font) void {
        const at = f.axisCoords();
        const u = f.face.underline;
        const s = f.face.strikeout;
        f.underline = .{ .top = lineValue(f.face, u.top, "undo", at), .thickness = lineValue(f.face, u.thickness, "unds", at) };
        f.strikeout = .{ .top = lineValue(f.face, s.top, "stro", at), .thickness = lineValue(f.face, s.thickness, "strs", at) };
    }

    fn lineValue(face: *const ttf.Face, base: i16, tag: *const [4]u8, at: []const i16) i32 {
        return roundI16(@as(f32, @floatFromInt(base)) + face.metricDelta(tag, at));
    }

    /// The coordinates for the methods of the face: empty with no axes.
    pub fn axisCoords(f: *const Font) []const i16 {
        return f.coords[0..f.face.axes.count];
    }

    /// The advance of the widest ASCII digit in device pixels.
    pub fn digitWidth(f: *Font) f32 {
        if (f.digit_w < 0) {
            var most: i32 = 0;
            for ('0'..'9' + 1) |c| most = @max(most, f.advance(f.glyph(@intCast(c))));
            f.digit_w = @as(f32, @floatFromInt(most)) * f.unitScale();
        }
        return f.digit_w;
    }

    /// Device pixels for each font unit.
    pub fn unitScale(f: *const Font) f32 {
        return f.size * f.scale / @as(f32, @floatFromInt(f.faceMetrics().units_per_em));
    }
};

const AdvanceKey = struct { face: *const ttf.Face, coords: [ttf.vary.max_axes]i16 };

const FontKey = struct { face: u8, size: u32, scale: u32, sys: u32 = 0, coords: [ttf.vary.max_axes]i16 = @splat(0), slant: bool = false };

/// A line that `shape.cached` shaped, for the cache of `Fonts`.
pub const ShapedRun = struct {
    glyphs: []system_mod.Glyph,
    width: i32,
    end_x: f32,
};

pub const Fonts = struct {
    gpa: std.mem.Allocator,
    faces: std.ArrayListUnmanaged(*ttf.Face) = .empty,
    /// The fallback faces, in the order of the search. The shaper asks
    /// them for a code point that the face of a font lacks.
    fallbacks: std.ArrayListUnmanaged(*ttf.Face) = .empty,
    /// The text engine of the system, when the platform gives one.
    system: ?System = null,
    /// The text engine of the last fallback font of each built-in font,
    /// for a character that no face has (the fonts of the browser in the
    /// web build). Its shaper shapes each stretch of such characters
    /// (`shape.zig`).
    last_resort: ?System = null,
    cache: std.AutoHashMapUnmanaged(FontKey, *Font) = .empty,
    /// The fonts with tabular digits (`tabularOf`).
    twins: std.ArrayListUnmanaged(*Font) = .empty,
    /// The installed fonts, when the program gives them.
    finder: ?Finder = null,
    /// The blocks of 128 code points that `coverMiss` asked the finder
    /// for, so each block asks once.
    covered: std.AutoHashMapUnmanaged(u32, void) = .empty,
    /// The code points that `coverColor` asked the finder for. A block has
    /// signs with and without a color image, so each one asks once.
    colored: std.AutoHashMapUnmanaged(u21, void) = .empty,
    /// The number in `faces` of each face of the finder, by its id.
    found: std.AutoHashMapUnmanaged(u32, u8) = .empty,
    /// Each advance of `shape.layout` is a whole logical pixel, as in
    /// the classic look of Tk on X11. `setWholeAdvances` sets it.
    whole_advances: bool = false,
    /// Goes up with each change of the faces that can change a measure
    /// (`clearWidths`), for a layout that is kept outside this cache.
    face_serial: u64 = 0,
    /// The flat kerning tables of each face that a font of `get` uses,
    /// built at the first such font. A face whose tables are bad has
    /// null, and its fonts search the tables.
    kern_index: std.AutoHashMapUnmanaged(*const ttf.Face, ?*ttf.KernIndex) = .empty,
    /// The advance of each glyph of a variable face at a point on its
    /// axes, for `Font.advances`: one table for all the sizes.
    advance_tables: std.AutoHashMapUnmanaged(AdvanceKey, []i32) = .empty,
    /// The cache of `measure`.
    widths: std.StringHashMapUnmanaged(i32) = .empty,
    /// The cache of `shape.cached`: the glyphs of a line for a font, with
    /// the same key as `widths`. A label paints the same text on each
    /// frame, and a system shaper (Core Text) is slow to shape it again.
    runs: std.StringHashMapUnmanaged(ShapedRun) = .empty,
    /// The built-in faces that `faces` has. With no embedded fonts, a
    /// slot that is not read yet has the regular face in `faces` until
    /// its first use.
    loaded: [builtin_count]bool = @splat(false),
    /// A built-in face that a call wanted while the loader could not give
    /// it (a call of the web build that cannot suspend). The text of that
    /// call measured with no face; `loadMissing` reads the face later.
    missing: [builtin_count]bool = @splat(false),
    loader: ?Loader = null,
    /// The Tk themes are on: `get` gives the families of Tk the faces
    /// of `tk_files`. `setTkFaces` sets it.
    tk_faces: bool = false,
    /// The number in `faces` of each face of `tk_files`, after its first
    /// use.
    tk_idx: [tk_files.len]?u8 = @splat(null),
    /// The faces of the font files of the app (`font load`), by family.
    app_faces: std.ArrayListUnmanaged(AppFace) = .empty,
    /// The bytes of the font files of the app, owned.
    app_data: std.ArrayListUnmanaged([]u8) = .empty,

    /// A face of a font file of the app: its family, owned, and its
    /// number in `faces`.
    pub const AppFace = struct { family: []u8, weight: u16, italic: bool, idx: u8 };
    /// The largest font file of the app.
    pub const max_file_bytes = 32 << 20;
    /// The most faces of one font collection.
    const max_file_faces = 16;

    /// The web build has no font in the program: the page gives the
    /// bytes of each built-in face (ztk#845). `loader` reads them.
    pub const embedded = !(@hasDecl(build_options, "fonts_external") and build_options.fonts_external);
    const inter = if (embedded) @embedFile("inter_variable") else "";
    const mono = if (embedded) @embedFile("mono_variable") else "";
    /// The symbol face (ztk#630): arrows, technical signs, shapes,
    /// symbols, and dingbats of Noto Sans Symbols 2, Noto Sans Symbols,
    /// and Noto Sans Math, which Inter and JetBrains Mono lack. It is the
    /// first fallback face, so these signs come in outlines before a
    /// face of the system, such as a color emoji face, is asked. It has no
    /// code point with Emoji_Presentation=Yes, which keeps its color form.
    /// The web build, with no embedded font, does not have it.
    pub const symbols = if (embedded) @embedFile("symbols_font") else "";
    /// The faces of the Tk themes (Liberation 2.1.5): the regular and the
    /// bold face of Mono, Sans, and Serif, in the order of `TkFamily`.
    const tk_files = if (embedded) [_][]const u8{
        @embedFile("tk_mono_regular"),  @embedFile("tk_mono_bold"),
        @embedFile("tk_sans_regular"),  @embedFile("tk_sans_bold"),
        @embedFile("tk_serif_regular"), @embedFile("tk_serif_bold"),
    } else [_][]const u8{};
    /// The index of the monospace face in `faces`.
    pub const mono_face = 1;
    /// The count of built-in faces: Inter and monospace.
    pub const builtin_count = 2;

    /// With no embedded fonts: gives the bytes of the built-in face
    /// `slot` (0 Inter, 1 monospace), which stay valid. It can
    /// wait for the page to fetch them. An error leaves the face unread.
    pub const Loader = *const fn (slot: u8) error{FontNotLoaded}![]const u8;

    pub fn init(gpa: std.mem.Allocator) !Fonts {
        return initWith(gpa, null);
    }

    /// `init` with the loader of a build with no embedded fonts. The
    /// Inter face is read at once, and the monospace face at its first use.
    pub fn initWith(gpa: std.mem.Allocator, loader: ?Loader) !Fonts {
        var f: Fonts = .{ .gpa = gpa, .loader = loader };
        errdefer f.deinit();
        if (embedded) {
            // Each face is marked at once, so that deinit frees it after a
            // failure of the next one.
            for ([_][]const u8{ inter, mono }, 0..) |data, k| {
                try f.addBuiltin(data);
                f.loaded[k] = true;
            }
            try f.addFallback(symbols, 0);
            return f;
        }
        const l = loader orelse return error.NoFont;
        try f.addBuiltin(l(0) catch return error.NoFont);
        f.loaded[0] = true;
        // The slot of mono, until its first use.
        try f.faces.append(gpa, f.faces.items[0]);
        return f;
    }

    /// Reads the built-in face `slot` at its first use.
    fn loadBuiltin(f: *Fonts, slot: usize) !void {
        const l = f.loader orelse return error.NoFont;
        const data = l(@intCast(slot)) catch {
            f.missing[slot] = true;
            return error.NoFont;
        };
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.initVariable(data);
        f.faces.items[slot] = face;
        f.loaded[slot] = true;
        f.missing[slot] = false;
        f.clearWidths();
    }

    /// True when a call wanted a built-in face that did not come.
    pub fn anyMissing(f: *const Fonts) bool {
        return std.mem.indexOfScalar(bool, &f.missing, true) != null;
    }

    /// Reads each face of `missing`. Gives true when one came: the measures
    /// of the text with no face are then wrong, and the caller lays out
    /// again before a draw.
    pub fn loadMissing(f: *Fonts) bool {
        var any = false;
        for (0..builtin_count) |slot| if (f.missing[slot] and !f.loaded[slot]) {
            f.missing[slot] = false;
            f.loadBuiltin(slot) catch continue;
            any = true;
        };
        return any;
    }

    pub fn deinit(f: *Fonts) void {
        var it = f.cache.valueIterator();
        while (it.next()) |v| {
            f.gpa.destroy(v.*);
        }
        f.cache.deinit(f.gpa);
        for (f.twins.items) |x| f.gpa.destroy(x);
        f.twins.deinit(f.gpa);
        var kit = f.kern_index.valueIterator();
        while (kit.next()) |v| if (v.*) |ix| {
            ix.deinit(f.gpa);
            f.gpa.destroy(ix);
        };
        f.kern_index.deinit(f.gpa);
        var ait = f.advance_tables.valueIterator();
        while (ait.next()) |v| f.gpa.free(v.*);
        f.advance_tables.deinit(f.gpa);
        f.found.deinit(f.gpa);
        // A slot of a built-in face that is not read has the regular face.
        for (f.faces.items, 0..) |face, k| {
            if (k < builtin_count and k > 0 and !f.loaded[k]) continue;
            f.gpa.destroy(face);
        }
        f.faces.deinit(f.gpa);
        for (f.app_faces.items) |af| f.gpa.free(af.family);
        f.app_faces.deinit(f.gpa);
        for (f.app_data.items) |d| f.gpa.free(d);
        f.app_data.deinit(f.gpa);
        for (f.fallbacks.items) |face| f.gpa.destroy(face);
        f.fallbacks.deinit(f.gpa);
        f.covered.deinit(f.gpa);
        f.colored.deinit(f.gpa);
        f.clearWidths();
        f.widths.deinit(f.gpa);
        f.runs.deinit(f.gpa);
    }

    /// Clears the widths and the shaped runs: a change of the faces can
    /// change both.
    pub fn clearWidths(f: *Fonts) void {
        f.face_serial +%= 1;
        f.dropWidths();
    }

    /// Empties the two caches when they are full. The measures stay the
    /// same, so `face_serial` stays too.
    pub fn dropWidths(f: *Fonts) void {
        var it = f.widths.keyIterator();
        while (it.next()) |k| f.gpa.free(k.*);
        f.widths.clearRetainingCapacity();
        f.clearRuns();
    }

    /// Turns the faces of the Tk themes on or off.
    pub fn setTkFaces(f: *Fonts, on: bool) void {
        if (f.tk_faces == on) return;
        f.tk_faces = on;
        f.clearWidths();
    }

    pub const TkFamily = enum(u8) { mono, sans, serif };

    /// The family of Tk for a family name in the Tk themes, or null: the
    /// alias sets of Courier, Helvetica, and Times (`alias_sets`), and the
    /// generic names. With no family of its own, a font of a Tk theme
    /// (system-ui) is Helvetica, as TkDefaultFont of Tk on X11.
    pub fn tkFamily(family: []const u8) ?TkFamily {
        const sets = [_]struct { TkFamily, []const []const u8 }{
            .{ .mono, &.{ "courier", "courier new", "monospace", "mono", "ui-monospace", "fixed" } },
            .{ .sans, &.{ "helvetica", "arial", "geneva", "system-ui", "sans-serif" } },
            .{ .serif, &.{ "times", "times new roman", "new york", "serif" } },
        };
        for (sets) |set| for (set[1]) |n| if (std.ascii.eqlIgnoreCase(family, n)) return set[0];
        return null;
    }

    /// The Tk family of a description when the Tk faces are on.
    fn tkOf(f: *const Fonts, desc: FontDesc) ?TkFamily {
        if (!f.tk_faces or tk_files.len == 0 or f.system != null) return null;
        return tkFamily(desc.family);
    }

    /// The Tk family of a family that no face has, when the Tk faces are
    /// on: Courier for a monospace family, else Helvetica, the default
    /// family of Tk on X11. Inter and JetBrains Mono keep their faces.
    fn tkOther(f: *const Fonts, desc: FontDesc) ?TkFamily {
        if (!f.tk_faces or tk_files.len == 0 or f.system != null) return null;
        if (isPackaged(desc.family)) return null;
        return if (isMono(desc.family)) .mono else .sans;
    }

    /// The number in `faces` of the Tk face of a family and a weight. The
    /// face is read at its first use.
    fn tkFace(f: *Fonts, fam: TkFamily, weight: u16) !usize {
        // A target with no Tk faces (wasm) never reaches here: tkOf and
        // tkOther give null. The early return keeps the index of the empty
        // tk_idx out of the code of that target.
        if (comptime tk_files.len == 0) return error.FileNotFound;
        const k = @as(usize, @backingInt(fam)) * 2 + @intFromBool(weight >= 600);
        if (f.tk_idx[k]) |i| return i;
        if (f.faces.items.len >= fallback_base) return error.TooManyFonts;
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.init(tk_files[k]);
        face.line_gap = 0;
        try f.faces.append(f.gpa, face);
        const i: u8 = @intCast(f.faces.items.len - 1);
        f.tk_idx[k] = i;
        return i;
    }

    pub fn setWholeAdvances(f: *Fonts, on: bool) void {
        if (f.whole_advances == on) return;
        f.whole_advances = on;
        f.clearWidths();
    }

    pub fn clearRuns(f: *Fonts) void {
        var it = f.runs.iterator();
        while (it.next()) |e| {
            f.gpa.free(e.key_ptr.*);
            f.gpa.free(e.value_ptr.glyphs);
        }
        f.runs.clearRetainingCapacity();
    }

    /// Adds a built-in face, which can be a variable font.
    fn addBuiltin(f: *Fonts, data: []const u8) !void {
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.initVariable(data);
        try f.faces.append(f.gpa, face);
    }

    /// Adds a font from memory. The bytes must stay valid.
    pub fn add(f: *Fonts, data: []const u8) !void {
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.init(data);
        try f.faces.append(f.gpa, face);
    }

    /// Adds the faces of a font file of the app: each font of a collection
    /// (up to 16), or the one font. `data` comes from `gpa`, and `Fonts`
    /// owns it, after an error too. `family` names each face, or else the
    /// name table of each face does. `weight` and `italic` replace those
    /// of `OS/2` when given (`@font-face`). Gives the family of the first
    /// face.
    pub fn addFile(f: *Fonts, data: []u8, family: ?[]const u8, weight: ?u16, italic: ?bool) ![]const u8 {
        var kept = false;
        defer if (!kept) f.gpa.free(data);
        const collection = data.len >= 12 and std.mem.eql(u8, data[0..4], "ttcf");
        const count: u32 = if (collection) @min(std.mem.readInt(u32, data[8..12], .big), max_file_faces) else 1;
        if (count == 0) return error.BadFont;
        try f.app_data.ensureUnusedCapacity(f.gpa, 1);
        const first = f.app_faces.items.len;
        errdefer {
            // A failed file adds no face.
            for (f.app_faces.items[first..]) |af| {
                f.gpa.destroy(f.faces.items[af.idx]);
                f.gpa.free(af.family);
            }
            f.faces.shrinkRetainingCapacity(f.faces.items.len - (f.app_faces.items.len - first));
            f.app_faces.shrinkRetainingCapacity(first);
        }
        var k: u32 = 0;
        while (k < count) : (k += 1) {
            if (f.faces.items.len >= fallback_base) return error.TooManyFonts;
            const face = try f.gpa.create(ttf.Face);
            face.* = ttf.Face.initIndex(data, k) catch |e| {
                f.gpa.destroy(face);
                return e;
            };
            const name = family orelse face.family();
            if (name.len == 0) {
                f.gpa.destroy(face);
                return error.NoFamily;
            }
            const owned = f.gpa.dupe(u8, name) catch |e| {
                f.gpa.destroy(face);
                return e;
            };
            f.faces.append(f.gpa, face) catch |e| {
                f.gpa.free(owned);
                f.gpa.destroy(face);
                return e;
            };
            f.app_faces.append(f.gpa, .{ .family = owned, .weight = weight orelse face.weight, .italic = italic orelse face.italic, .idx = @intCast(f.faces.items.len - 1) }) catch |e| {
                _ = f.faces.pop();
                f.gpa.free(owned);
                f.gpa.destroy(face);
                return e;
            };
        }
        f.app_data.appendAssumeCapacity(data);
        kept = true;
        f.clearWidths();
        return f.app_faces.items[first].family;
    }

    /// Marks each face of the font files of the app with the family
    /// `family` as a pixel font (`ttf.Face.pixel`).
    pub fn markPixel(f: *Fonts, family: []const u8) void {
        for (f.app_faces.items) |af| {
            if (std.ascii.eqlIgnoreCase(af.family, family)) f.faces.items[af.idx].pixel = true;
        }
    }

    /// The face of a font file of the app for a description: the face of
    /// the family with the same slant and the nearest weight, or null.
    fn appFace(f: *const Fonts, desc: FontDesc) ?*const AppFace {
        var best: ?*const AppFace = null;
        var cost: u32 = std.math.maxInt(u32);
        for (f.app_faces.items) |*af| {
            if (!std.ascii.eqlIgnoreCase(af.family, desc.family)) continue;
            const c = @as(u32, if (af.italic != desc.italic) 2000 else 0) + @abs(@as(i32, af.weight) - @as(i32, desc.weight));
            if (c < cost) {
                cost = c;
                best = af;
            }
        }
        return best;
    }

    /// The families of the font files of the app, each once, in the
    /// order of their files.
    pub fn appFamilies(f: *const Fonts, a: std.mem.Allocator) ![]const []const u8 {
        var out: std.ArrayListUnmanaged([]const u8) = .empty;
        outer: for (f.app_faces.items) |af| {
            for (out.items) |x| if (std.ascii.eqlIgnoreCase(x, af.family)) continue :outer;
            try out.append(a, af.family);
        }
        return out.items;
    }

    /// Adds a fallback face from memory: the font `index` of a font
    /// collection, or the index 0 of a single font. The bytes must stay
    /// valid. Each font that the cache has gets the new face at the end
    /// of its fallback fonts.
    pub fn addFallback(f: *Fonts, data: []const u8, index: u32) !void {
        if (f.fallbacks.items.len >= max_fallbacks) return error.TooManyFonts;
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.initIndex(data, index);
        try f.fallbacks.append(f.gpa, face);
        errdefer _ = f.fallbacks.pop();
        // The widths of a text with a code point of the new face change.
        f.clearWidths();
        var it = f.cache.iterator();
        var list: std.ArrayListUnmanaged(*Font) = .empty;
        defer list.deinit(f.gpa);
        while (it.next()) |e| if (e.key_ptr.face < fallback_base and e.value_ptr.*.system == null) try list.append(f.gpa, e.value_ptr.*);
        for (list.items) |font| try f.link(font);
        // A twin copied the first fallback of its plain font when it was made.
        for (f.twins.items) |x| {
            const plain = x.base orelse continue;
            if (plain.system == null) x.fallback = plain.fallback;
        }
    }

    /// For a code point that no face of a font has: asks the finder for
    /// a face of the system that has it, and adds that face as a
    /// fallback. True when it added one. Each block of 128 code points
    /// asks once. The headless backend has no finder, so its output stays
    /// the same on each machine.
    pub fn coverMiss(f: *Fonts, cp: u21) bool {
        const fd = f.finder orelse return false;
        const gop = f.covered.getOrPut(f.gpa, cp >> 7) catch return false;
        if (gop.found_existing) return false;
        const hit = fd.cover(cp, false) orelse return false;
        f.addFallback(hit.data, hit.index) catch return false;
        return true;
    }

    /// `coverMiss` for a code point with the emoji variation selector that
    /// no face of a font has as a color image: asks for a face of color
    /// images. It does not count as a question of `coverMiss`, which can
    /// give a face of outlines for the same sign (ztk#630).
    pub fn coverColor(f: *Fonts, cp: u21) bool {
        const fd = f.finder orelse return false;
        const gop = f.colored.getOrPut(f.gpa, cp) catch return false;
        if (gop.found_existing) return false;
        const hit = fd.cover(cp, true) orelse return false;
        f.addFallback(hit.data, hit.index) catch return false;
        return true;
    }

    /// The most fallback faces.
    pub const max_fallbacks = 16;
    /// The first face number of a fallback face in a `FontKey`.
    const fallback_base = 128;

    /// Gives a font of the system the fonts of its first `n` fallback
    /// faces of the system (`System.VTable.fallback`), each with the next
    /// one. A font of the chain is the font of its place after its first
    /// font: the key has the face of the first font and the place.
    pub fn linkSystem(f: *Fonts, font: *Font, n: u8) !void {
        const s = font.system orelse return;
        const next = s.vtable.fallback orelse return;
        var prev = font;
        var k: u8 = 1;
        while (k <= n) : (k += 1) {
            if (prev.fallback) |x| {
                prev = x;
                continue;
            }
            const id = next(s.ctx, font.sys_face, k) orelse return;
            var coords: [ttf.vary.max_axes]i16 = @splat(0);
            coords[0] = k;
            const key: FontKey = .{ .face = 254, .size = @bitCast(font.size), .scale = @bitCast(font.scale), .sys = font.sys_face, .coords = coords };
            const fb = f.cache.get(key) orelse blk: {
                const x = try f.gpa.create(Font);
                errdefer f.gpa.destroy(x);
                x.* = .{ .face = font.face, .size = font.size, .scale = font.scale, .system = s, .sys_face = id };
                try f.cache.put(f.gpa, key, x);
                break :blk x;
            };
            prev.fallback = fb;
            prev = fb;
        }
    }

    /// Gives `font` its fallback fonts: one font for each fallback face
    /// at the size and the scale of `font`, each with the next one.
    fn link(f: *Fonts, font: *Font) !void {
        var prev = font;
        for (f.fallbacks.items, 0..) |face, k| {
            // A slanted font has slanted fallbacks, so a CJK hint of an
            // italic part also slants.
            const key: FontKey = .{ .face = @intCast(fallback_base + k), .size = @bitCast(font.size), .scale = @bitCast(font.scale), .slant = font.slant and !face.italic };
            const fb = f.cache.get(key) orelse blk: {
                const x = try f.gpa.create(Font);
                errdefer f.gpa.destroy(x);
                x.* = .{ .face = face, .size = font.size, .scale = font.scale, .slant = key.slant };
                try f.cache.put(f.gpa, key, x);
                break :blk x;
            };
            prev.fallback = fb;
            prev = fb;
        }
        // The last fallback: a font of `last_resort` at the same size and
        // scale, monospace for the monospace face. The fonts of the
        // fallback faces are shared by each font of a size, so with any
        // the last one is the sans-serif font for each.
        const s = f.last_resort orelse return;
        const is_mono = f.fallbacks.items.len == 0 and f.faces.items.len > mono_face and font.face == f.faces.items[mono_face];
        const id = s.open(.{ .family = if (is_mono) "monospace" else "sans-serif", .size = font.size }) orelse return;
        const key: FontKey = .{ .face = 253, .size = @bitCast(font.size), .scale = @bitCast(font.scale), .sys = id };
        const last = f.cache.get(key) orelse blk: {
            const x = try f.gpa.create(Font);
            errdefer f.gpa.destroy(x);
            x.* = .{ .face = font.face, .size = font.size, .scale = font.scale, .system = s, .sys_face = id };
            try f.cache.put(f.gpa, key, x);
            break :blk x;
        };
        prev.fallback = last;
    }

    /// The font for a description at a scale. The result is cached and
    /// stays valid until `deinit`.
    pub fn get(f: *Fonts, desc: FontDesc, scale: f32) !*Font {
        if (desc.tracking != 0 or desc.leading != 0) {
            var plain = desc;
            plain.tracking = 0;
            plain.leading = 0;
            return f.spacedOf(try f.get(plain, scale), desc.tracking, desc.leading);
        }
        if (desc.numeric == .tabular) {
            var plain = desc;
            plain.numeric = .auto;
            return f.tabularOf(try f.get(plain, scale));
        }
        var idx: usize = 0;
        if (isMono(desc.family) and f.faces.items.len > mono_face) idx = mono_face;
        if (idx >= f.faces.items.len) idx = 0;
        // A family of a font file of the app comes first, then the
        // installed fonts.
        const app_face = f.appFace(desc);
        if (app_face) |af| {
            idx = af.idx;
        } else if (f.tkOf(desc)) |fam| {
            idx = f.tkFace(fam, desc.weight) catch idx;
        } else if (f.system == null) if (f.installed(desc)) |hit| {
            idx = f.faceOf(hit) catch idx;
        } else if (f.tkOther(desc)) |fam| {
            idx = f.tkFace(fam, desc.weight) catch idx;
        };
        if (f.faces.items.len == 0) return error.NoFont;
        // A built-in face is read at its first use, so no text is drawn
        // or measured with another face in its place.
        if (idx < builtin_count and !f.loaded[idx]) try f.loadBuiltin(idx);
        // The size can come from a script, and the scale from a backend.
        const size = num.clampF(desc.size, 0, num.max_font_size);
        const safe_scale = if (std.math.isNan(scale)) 1 else std.math.clamp(scale, 0.25, 16);
        // A face of the system, when the system has one for the description.
        // The names of the faces of the package keep those faces: a system
        // without the family gives its default face for it, which can
        // lack the glyphs and the fixed width of the family of the script.
        const sys_face: ?u32 = if (app_face != null) null else if (f.system) |s| (if (isPackaged(desc.family)) null else s.open(.{ .family = desc.family, .size = size, .weight = desc.weight, .italic = desc.italic })) else null;
        const face = f.faces.items[idx];
        var coords: [ttf.vary.max_axes]i16 = @splat(0);
        if (sys_face == null) weightCoords(face, desc.weight, &coords);
        // An italic with no italic face gets a slant of the upright face,
        // as a browser does. A face of the system slants its own glyphs.
        const slant = desc.italic and sys_face == null and !face.italic;
        const key: FontKey = if (sys_face) |id| .{ .face = 255, .size = @bitCast(size), .scale = @bitCast(safe_scale), .sys = id } else .{ .face = @intCast(idx), .size = @bitCast(size), .scale = @bitCast(safe_scale), .coords = coords, .slant = slant };
        if (f.cache.get(key)) |font| return font;
        const font = try f.gpa.create(Font);
        errdefer f.gpa.destroy(font);
        font.* = .{ .face = face, .size = size, .scale = safe_scale, .system = if (sys_face != null) f.system else null, .sys_face = sys_face orelse 0, .coords = coords, .fonts = f, .slant = slant };
        if (face.hvar != null and !std.mem.allEqual(i16, &coords, 0)) font.advances = try f.advancesAt(face, coords);
        if (sys_face == null) {
            font.kern_index = f.kernIndexOf(face);
            font.readLines();
        }
        try f.cache.put(f.gpa, key, font);
        if (sys_face == null) try f.link(font);
        return font;
    }

    /// The twin of a font with `letter-spacing` or `line-height`. It
    /// shares the glyphs and the advances of `plain` as the twin of
    /// `tabularOf` does; `shape.shape` adds the spacing, and `metrics`
    /// the height of the line.
    fn spacedOf(f: *Fonts, plain: *Font, tracking: f32, leading: f32) !*Font {
        for (f.twins.items) |x| if (x.spaced_of == plain and x.tracking == tracking and x.leading == leading) return x;
        const font = try f.gpa.create(Font);
        errdefer f.gpa.destroy(font);
        font.* = plain.*;
        font.base = plain.base orelse plain;
        font.twin = null;
        font.spaced_of = plain;
        font.tracking = if (std.math.isFinite(tracking)) std.math.clamp(tracking, -1000, 1000) else 0;
        font.leading = if (std.math.isFinite(leading)) std.math.clamp(leading, -100, 10000) else 0;
        try f.twins.append(f.gpa, font);
        return font;
    }

    /// The twin of a font with tabular digits. It shares the advances of
    /// `plain`, and the atlas keeps the glyphs of the two fonts under
    /// `plain` (`Font.base`), so the twin draws no glyph again.
    fn tabularOf(f: *Fonts, plain: *Font) !*Font {
        if (plain.twin) |t| return t;
        const font = try f.gpa.create(Font);
        errdefer f.gpa.destroy(font);
        font.* = plain.*;
        font.tabular = true;
        font.digit_w = -1;
        font.base = plain;
        try f.twins.append(f.gpa, font);
        plain.twin = font;
        return font;
    }

    /// The table of the advances of `face` at `coords`, made at the first
    /// call for the pair. `Font.advance` fills it, a glyph at a time.
    fn advancesAt(f: *Fonts, face: *const ttf.Face, coords: [ttf.vary.max_axes]i16) ![]i32 {
        const key: AdvanceKey = .{ .face = face, .coords = coords };
        if (f.advance_tables.get(key)) |adv| return adv;
        const adv = try f.gpa.alloc(i32, face.glyph_count);
        errdefer f.gpa.free(adv);
        @memset(adv, Font.unread);
        try f.advance_tables.put(f.gpa, key, adv);
        return adv;
    }

    /// The flat kerning tables of a face, built at the first call. Null
    /// for a face with no kerning, with bad tables, or with no memory.
    fn kernIndexOf(f: *Fonts, face: *const ttf.Face) ?*const ttf.KernIndex {
        if (face.kern_count == 0) return null;
        const slot = f.kern_index.getOrPut(f.gpa, face) catch return null;
        if (slot.found_existing) return slot.value_ptr.*;
        slot.value_ptr.* = null;
        const ix = f.gpa.create(ttf.KernIndex) catch return null;
        ix.* = ttf.KernIndex.build(f.gpa, face) catch {
            f.gpa.destroy(ix);
            return null;
        };
        slot.value_ptr.* = ix;
        return ix;
    }

    /// The coordinates of a variable face for a CSS weight: the axis
    /// `wght` at the weight, each other axis at its default.
    fn weightCoords(face: *const ttf.Face, weight: u16, out: *[ttf.vary.max_axes]i16) void {
        const w = face.axes.find("wght") orelse return;
        var user: [ttf.vary.max_axes]f64 = @splat(std.math.nan(f64));
        user[w] = @floatFromInt(weight);
        face.axes.normalize(user[0..face.axes.count], out);
    }

    /// The family names of the faces of the package, Inter and JetBrains
    /// Mono. With a text engine of the system these names keep the faces
    /// of the package.
    pub fn isPackaged(family: []const u8) bool {
        return std.ascii.eqlIgnoreCase(family, "inter") or std.ascii.eqlIgnoreCase(family, "jetbrains mono");
    }

    /// The family names of the built-in faces. These names keep the
    /// built-in faces with a finder too.
    pub fn isBuiltin(family: []const u8) bool {
        const names = [_][]const u8{ "system-ui", "sans-serif", "monospace", "mono", "ui-monospace", "fixed", "inter", "jetbrains mono" };
        for (names) |n| if (std.ascii.eqlIgnoreCase(family, n)) return true;
        return false;
    }

    /// The face of the finder for a description, or null.
    fn installed(f: *Fonts, desc: FontDesc) ?fontdir.Found {
        const fd = f.finder orelse return null;
        if (isBuiltin(desc.family)) return null;
        return fd.find(desc.family, desc.weight, desc.italic);
    }

    /// The number in `faces` of a face of the finder. The face is read
    /// at its first use.
    fn faceOf(f: *Fonts, hit: fontdir.Found) !usize {
        if (f.found.get(hit.id)) |k| return k;
        if (f.faces.items.len >= fallback_base) return error.TooManyFonts;
        const face = try f.gpa.create(ttf.Face);
        errdefer f.gpa.destroy(face);
        face.* = try ttf.Face.initIndex(hit.data, hit.index);
        try f.found.ensureUnusedCapacity(f.gpa, 1);
        try f.faces.append(f.gpa, face);
        const k: u8 = @intCast(f.faces.items.len - 1);
        f.found.putAssumeCapacity(hit.id, k);
        return k;
    }

    /// The sets of names that TkFontGetAliasList (tkFont.c) gives, with
    /// the Unix name first. `font actual` gives that name for each name
    /// of a set, so the names of one set give one family.
    const alias_sets = [_][]const []const u8{
        &.{ "Times", "Times New Roman", "New York" },
        &.{ "Helvetica", "Arial", "Geneva" },
        &.{ "Courier", "Courier New" },
        &.{ "mincho", "\u{FF2D}\u{FF33} \u{660E}\u{671D}", "\u{672C}\u{660E}\u{671D}\u{2212}\u{FF2D}" },
        &.{ "gothic", "\u{FF2D}\u{FF33} \u{30B4}\u{30B7}\u{30C3}\u{30AF}", "\u{4E38}\u{30B4}\u{30B7}\u{30C3}\u{30AF}\u{2212}\u{FF2D}" },
        &.{ "dingbats", "zapfdingbats", "itc zapfdingbats", "zapf dingbats" },
    };

    /// The family of the face that `get` uses for a description, for
    /// `font actual`: the name of an installed family as the font has
    /// it; the Unix name of the alias set of the family (see
    /// `alias_sets`); else JetBrains Mono for a monospace family, else
    /// Inter.
    pub fn actualFamily(f: *Fonts, desc: FontDesc) []const u8 {
        if (f.appFace(desc)) |af| return af.family;
        if (f.tkOf(desc)) |fam| return switch (fam) {
            .mono => "Courier",
            .sans => "Helvetica",
            .serif => "Times",
        };
        if (std.ascii.eqlIgnoreCase(desc.family, "system-ui")) return "Inter";
        if (f.system != null) return desc.family;
        if (f.installed(desc)) |hit| return hit.family;
        if (f.tkOther(desc)) |fam| return switch (fam) {
            .mono => "Courier",
            .sans => "Helvetica",
            .serif => "Times",
        };
        for (alias_sets) |set| {
            for (set) |n| if (std.ascii.eqlIgnoreCase(desc.family, n)) return set[0];
        }
        return if (isMono(desc.family)) "JetBrains Mono" else "Inter";
    }

    /// The family names of the installed fonts, sorted, or none.
    pub fn installedFamilies(f: *Fonts) []const []const u8 {
        if (f.system != null) return &.{};
        const fd = f.finder orelse return &.{};
        return fd.families();
    }

    /// True for a family name of a monospace font: `monospace` (the
    /// family of TkFixedFont), `mono` (the other generic name of
    /// fontconfig, which Tk on X11 resolves), `fixed`, and the usual
    /// monospace families of Tk scripts. The case does not matter.
    pub fn isMono(family: []const u8) bool {
        const names = [_][]const u8{ "monospace", "mono", "fixed", "courier", "courier new", "menlo", "monaco", "consolas", "dejavu sans mono", "liberation mono", "jetbrains mono", "ui-monospace" };
        for (names) |n| if (std.ascii.eqlIgnoreCase(family, n)) return true;
        return false;
    }

    pub fn metrics(font: *const Font) Metrics {
        const m = font.faceMetrics();
        const upem: f32 = @floatFromInt(m.units_per_em);
        const asc = num.pxCeil(@as(f32, @floatFromInt(m.ascent)) * font.size / upem);
        const desc = num.pxCeil(-@as(f32, @floatFromInt(m.descent)) * font.size / upem);
        const gap = num.pxCeil(@as(f32, @floatFromInt(m.line_gap)) * font.size / upem);
        const lh = num.add(num.add(asc, desc), gap);
        // The capitals have their middle at asc - cap / 2 from the top of
        // the line box, and the line box at lh / 2.
        const cap = @as(f32, @floatFromInt(m.cap_height)) * font.size / upem;
        const lift: f32 = if (m.cap_height > 0 and std.math.isFinite(cap)) @as(f32, @floatFromInt(asc)) - (cap + @as(f32, @floatFromInt(lh))) / 2 else 0;
        // `line-height`: the difference to the height of the face goes
        // half above and half below the glyphs, as the half-leading of CSS.
        const want = if (font.leading == 0) lh else @max(num.pxRound(if (font.leading < 0) -font.leading * font.size else font.leading), 0);
        const extra = want - lh;
        const half = @divFloor(extra, 2);
        const above = asc + half;
        const below = desc + extra - half;
        // The lines stay between the top and the bottom of the line box,
        // or of the face when the box is higher, so that the next line and
        // the clip of a widget do not cut them. The underline also has at
        // least a row of space under the baseline. That row goes first: with
        // too few rows below the baseline (Press Start 2P has none, and a
        // small `line-height` can leave none), the underline passes the
        // bottom of the line box. A line is at most a sixth of the line height.
        const per_unit = font.size / upem;
        const most = @max(1, @divTrunc(@min(lh, want), 6));
        const low = @min(desc, below);
        var under = decorationLine(m.underline, per_unit, lh, 1, most);
        under.y = @max(1, @min(under.y, low - under.h));
        var strike = decorationLine(m.strikeout, per_unit, lh, -@divTrunc(asc * 3, 10), most);
        strike.y = @max(-@min(asc, above), @min(strike.y, low - strike.h));
        return .{ .ascent = above, .descent = below, .line_height = want, .lift = lift + @as(f32, @floatFromInt(half)) - @as(f32, @floatFromInt(extra)) / 2, .underline = under, .strikeout = strike };
    }

    /// Parses a font value of Tk: "Helvetica 12 bold", {Liberation Sans} 10,
    /// "TkDefaultFont". A positive size is points. A negative size is pixels.
    /// The family text points into `text` or `base`.
    pub fn parseTk(text: []const u8, base: FontDesc, scaling: f64) ?FontDesc {
        var words: [16][]const u8 = undefined;
        var n: usize = 0;
        var i: usize = 0;
        const t = std.mem.trim(u8, text, " \t\n");
        if (t.len == 0) return null;
        while (i < t.len) {
            while (i < t.len and std.ascii.isWhitespace(t[i])) i += 1;
            if (i >= t.len) break;
            if (n == words.len) return null;
            if (t[i] == '{') {
                const close = std.mem.indexOfScalarPos(u8, t, i + 1, '}') orelse return null;
                words[n] = t[i + 1 .. close];
                i = close + 1;
            } else {
                const start = i;
                while (i < t.len and !std.ascii.isWhitespace(t[i])) i += 1;
                words[n] = t[start..i];
            }
            n += 1;
        }
        if (n == 0) return null;
        const named = [_][]const u8{ "TkDefaultFont", "TkTextFont", "TkFixedFont", "TkMenuFont", "TkHeadingFont" };
        for (named, 0..) |nm, k| if (n == 1 and std.mem.eql(u8, words[0], nm)) {
            var d = base;
            if (k == 2) d.family = "monospace";
            return d;
        };
        var d = base;
        d.family = words[0];
        // A named font as the family of a list, such as {TkFixedFont 9},
        // keeps the face of that named font with the new size and style.
        // Tk resolves TkFixedFont to the monospace family of the platform.
        for (named, 0..) |nm, k| if (std.mem.eql(u8, words[0], nm)) {
            d.family = if (k == 2) "monospace" else base.family;
        };
        if (n >= 2) {
            const sz = std.fmt.parseFloat(f64, words[1]) catch return null;
            if (!std.math.isFinite(sz) or @abs(sz) > 10000) return null;
            d.size = @floatCast(if (sz >= 0) sz * scaling else -sz);
            d.weight = 400;
            d.italic = false;
        }
        for (words[@min(n, 2)..n]) |w| {
            if (std.mem.eql(u8, w, "bold")) d.weight = 700 else if (std.mem.eql(u8, w, "italic")) d.italic = true else if (std.mem.eql(u8, w, "normal") or std.mem.eql(u8, w, "roman") or std.mem.eql(u8, w, "underline") or std.mem.eql(u8, w, "overstrike")) {} else return null;
        }
        return d;
    }
};

test "a named font as the family of a font list" {
    const base: FontDesc = .{};
    const fixed = Fonts.parseTk("TkFixedFont 9 bold", base, 1).?;
    try std.testing.expectEqualStrings("monospace", fixed.family);
    try std.testing.expectEqual(@as(f32, 9), fixed.size);
    try std.testing.expectEqual(@as(u16, 700), fixed.weight);
    try std.testing.expectEqualStrings("system-ui", Fonts.parseTk("{TkDefaultFont} 11", base, 1).?.family);
    try std.testing.expectEqualStrings("Helvetica", Fonts.parseTk("Helvetica 12", base, 1).?.family);
}

test "the Tk faces give the families of Tk their metrics" {
    if (!Fonts.embedded) return;
    var f = try Fonts.init(std.testing.allocator);
    defer f.deinit();
    const courier: FontDesc = .{ .family = "courier", .size = 12 };
    const before = (try f.get(courier, 1)).face;
    f.setTkFaces(true);
    try std.testing.expect(before != (try f.get(courier, 1)).face);
    try std.testing.expectEqualStrings("Courier", f.actualFamily(courier));
    try std.testing.expectEqualStrings("Helvetica", f.actualFamily(.{ .family = "Arial" }));
    try std.testing.expectEqualStrings("Helvetica", f.actualFamily(.{ .family = "snarky" }));
    try std.testing.expectEqualStrings("Times", f.actualFamily(.{ .family = "Times New Roman" }));
    try std.testing.expectEqualStrings("Inter", f.actualFamily(.{ .family = "Inter" }));
    // Liberation Sans at 12 pixels: ascent 11 and descent 3, with no
    // line gap, as Helvetica of Tk on X11.
    const m = Fonts.metrics(try f.get(.{ .family = "Helvetica", .size = 12 }, 1));
    try std.testing.expectEqual(@as(i32, 14), m.line_height);
    // Courier has 0.6 em for each character, so 7.2 pixels at 12 pixels.
    const mono = try f.get(courier, 1);
    try std.testing.expectEqual(@as(i32, 1229), mono.advance(mono.glyph('m')));
    // A bold Tk family has its own face.
    const bold = try f.get(.{ .family = "Helvetica", .size = 12, .weight = 700 }, 1);
    try std.testing.expect(bold.face != (try f.get(.{ .family = "Helvetica", .size = 12 }, 1)).face);
}
