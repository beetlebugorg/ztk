//! Fonts and font descriptions. `Fonts` holds the faces that the program
//! adds, and a cache of `Font` values, one for each face, size, and
//! scale. The package has three faces: Inter Regular and Bold, and
//! JetBrains Mono Regular. A family name of a monospace font (see
//! `isMono`) selects JetBrains Mono, and each other name selects Inter,
//! where a weight of 600 or more selects Bold. With a finder of the
//! installed fonts (`fontdir.zig`, the program gives one on Linux), each
//! other family name first asks the finder for the nearest face of that
//! family, and the face goes into `faces`. With a text engine of the
//! system (`system.zig`, DirectWrite on Windows), `get` opens a face of
//! the system for the description, and the methods of `Font` ask the
//! system for its glyphs and metrics. The names Inter and JetBrains Mono
//! keep the faces of the package there too.
//! `parseTk` reads the font values of Tk.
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
};

/// Logical pixels, rounded up.
pub const Metrics = struct { ascent: i32, descent: i32, line_height: i32 };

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
    /// for a code point that this face lacks. A font of the system has
    /// none: the system picks its own fallback faces.
    fallback: ?*Font = null,
    /// A cache of the glyphs of the ASCII characters. 0xffff is "not read yet".
    ascii: [128]u16 = @splat(0xffff),
    /// A direct-mapped cache of kerning pairs.
    kern_cache: [256]KernEntry = @splat(.{}),

    const KernEntry = struct { key: u32 = 0xffff_ffff, value: i16 = 0 };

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
        const v: i16 = if (f.system) |s| std.math.cast(i16, s.kern(f.sys_face, left, right)) orelse 0 else f.face.kerning(left, right);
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
        return f.face.advance(gid);
    }

    /// The vertical metrics of the face, in font units.
    pub fn faceMetrics(f: *const Font) system_mod.FaceMetrics {
        if (f.system) |s| return s.metrics(f.sys_face);
        return .{ .units_per_em = f.face.units_per_em, .ascent = f.face.ascent, .descent = f.face.descent, .line_gap = f.face.line_gap };
    }

    /// Device pixels for each font unit.
    pub fn unitScale(f: *const Font) f32 {
        return f.size * f.scale / @as(f32, @floatFromInt(f.faceMetrics().units_per_em));
    }
};

const FontKey = struct { face: u8, size: u32, scale: u32, sys: u32 = 0 };

pub const Fonts = struct {
    gpa: std.mem.Allocator,
    faces: std.ArrayListUnmanaged(*ttf.Face) = .empty,
    /// The fallback faces, in the order of the search. The shaper asks
    /// them for a code point that the face of a font lacks.
    fallbacks: std.ArrayListUnmanaged(*ttf.Face) = .empty,
    /// The text engine of the system, when the platform gives one.
    system: ?System = null,
    cache: std.AutoHashMapUnmanaged(FontKey, *Font) = .empty,
    /// The installed fonts, when the program gives them.
    finder: ?Finder = null,
    /// The number in `faces` of each face of the finder, by its id.
    found: std.AutoHashMapUnmanaged(u32, u8) = .empty,
    /// The cache of `measure`.
    widths: std.StringHashMapUnmanaged(i32) = .empty,
    /// The built-in faces that `faces` has. With no embedded fonts, a
    /// slot that is not read yet has the regular face in `faces` until
    /// its first use.
    loaded: [3]bool = @splat(false),
    /// A built-in face that a call wanted while the loader could not give
    /// it (a call of the web build that cannot suspend). The text of that
    /// call measured with no face; `loadMissing` reads the face later.
    missing: [3]bool = @splat(false),
    loader: ?Loader = null,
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
    const regular = if (embedded) @embedFile("inter_regular") else "";
    const bold = if (embedded) @embedFile("inter_bold") else "";
    const mono = if (embedded) @embedFile("mono_regular") else "";
    /// The index of the monospace face in `faces`.
    pub const mono_face = 2;
    /// The count of built-in faces: regular, bold, and monospace.
    pub const builtin_count = 3;

    /// With no embedded fonts: gives the bytes of the built-in face
    /// `slot` (0 regular, 1 bold, 2 monospace), which stay valid. It can
    /// wait for the page to fetch them. An error leaves the face unread.
    pub const Loader = *const fn (slot: u8) error{FontNotLoaded}![]const u8;

    pub fn init(gpa: std.mem.Allocator) !Fonts {
        return initWith(gpa, null);
    }

    /// `init` with the loader of a build with no embedded fonts. The
    /// regular face is read at once, and the other two at their first use.
    pub fn initWith(gpa: std.mem.Allocator, loader: ?Loader) !Fonts {
        var f: Fonts = .{ .gpa = gpa, .loader = loader };
        errdefer f.deinit();
        if (embedded) {
            // Each face is marked at once, so that deinit frees it after a
            // failure of the next one.
            for ([_][]const u8{ regular, bold, mono }, 0..) |data, k| {
                try f.add(data);
                f.loaded[k] = true;
            }
            return f;
        }
        const l = loader orelse return error.NoFont;
        try f.add(l(0) catch return error.NoFont);
        f.loaded[0] = true;
        // The slots of bold and mono, until their first use.
        try f.faces.append(gpa, f.faces.items[0]);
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
        face.* = try ttf.Face.init(data);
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
        while (it.next()) |v| f.gpa.destroy(v.*);
        f.cache.deinit(f.gpa);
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
        f.clearWidths();
        f.widths.deinit(f.gpa);
    }

    pub fn clearWidths(f: *Fonts) void {
        var it = f.widths.keyIterator();
        while (it.next()) |k| f.gpa.free(k.*);
        f.widths.clearRetainingCapacity();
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
    }

    /// The most fallback faces.
    pub const max_fallbacks = 16;
    /// The first face number of a fallback face in a `FontKey`.
    const fallback_base = 128;

    /// Gives `font` its fallback fonts: one font for each fallback face
    /// at the size and the scale of `font`, each with the next one.
    fn link(f: *Fonts, font: *Font) !void {
        var prev = font;
        for (f.fallbacks.items, 0..) |face, k| {
            const key: FontKey = .{ .face = @intCast(fallback_base + k), .size = @bitCast(font.size), .scale = @bitCast(font.scale) };
            const fb = f.cache.get(key) orelse blk: {
                const x = try f.gpa.create(Font);
                errdefer f.gpa.destroy(x);
                x.* = .{ .face = face, .size = font.size, .scale = font.scale };
                try f.cache.put(f.gpa, key, x);
                break :blk x;
            };
            prev.fallback = fb;
            prev = fb;
        }
    }

    /// The font for a description at a scale. The result is cached and
    /// stays valid until `deinit`.
    pub fn get(f: *Fonts, desc: FontDesc, scale: f32) !*Font {
        const want_bold = desc.weight >= 600;
        var idx: usize = if (want_bold and f.faces.items.len > 1) 1 else 0;
        if (isMono(desc.family) and f.faces.items.len > mono_face) idx = mono_face;
        if (idx >= f.faces.items.len) idx = 0;
        // A family of a font file of the app comes first, then the
        // installed fonts.
        const app_face = f.appFace(desc);
        if (app_face) |af| {
            idx = af.idx;
        } else if (f.system == null) if (f.installed(desc)) |hit| {
            idx = f.faceOf(hit) catch idx;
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
        const key: FontKey = if (sys_face) |id| .{ .face = 255, .size = @bitCast(size), .scale = @bitCast(safe_scale), .sys = id } else .{ .face = @intCast(idx), .size = @bitCast(size), .scale = @bitCast(safe_scale) };
        if (f.cache.get(key)) |font| return font;
        const font = try f.gpa.create(Font);
        errdefer f.gpa.destroy(font);
        font.* = .{ .face = f.faces.items[idx], .size = size, .scale = safe_scale, .system = if (sys_face != null) f.system else null, .sys_face = sys_face orelse 0 };
        try f.cache.put(f.gpa, key, font);
        if (sys_face == null) try f.link(font);
        return font;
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
        const names = [_][]const u8{ "system-ui", "sans-serif", "monospace", "ui-monospace", "fixed", "inter", "jetbrains mono" };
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

    /// The family of the face that `get` uses for a description, for
    /// `font actual`: the name of an installed family as the font has
    /// it, Inter or JetBrains Mono for the generic names, or else the
    /// name of the description.
    pub fn actualFamily(f: *Fonts, desc: FontDesc) []const u8 {
        if (std.mem.eql(u8, desc.family, "monospace")) return "JetBrains Mono";
        if (std.mem.eql(u8, desc.family, "system-ui")) return "Inter";
        if (f.appFace(desc)) |af| return af.family;
        if (f.system == null) if (f.installed(desc)) |hit| return hit.family;
        return desc.family;
    }

    /// The family names of the installed fonts, sorted, or none.
    pub fn installedFamilies(f: *Fonts) []const []const u8 {
        if (f.system != null) return &.{};
        const fd = f.finder orelse return &.{};
        return fd.families();
    }

    /// True for a family name of a monospace font: `monospace` (the
    /// family of TkFixedFont), `fixed`, and the usual monospace families
    /// of Tk scripts. The case does not matter.
    pub fn isMono(family: []const u8) bool {
        const names = [_][]const u8{ "monospace", "fixed", "courier", "courier new", "menlo", "monaco", "consolas", "dejavu sans mono", "liberation mono", "jetbrains mono", "ui-monospace" };
        for (names) |n| if (std.ascii.eqlIgnoreCase(family, n)) return true;
        return false;
    }

    pub fn metrics(font: *const Font) Metrics {
        const m = font.faceMetrics();
        const upem: f32 = @floatFromInt(m.units_per_em);
        const asc = num.pxCeil(@as(f32, @floatFromInt(m.ascent)) * font.size / upem);
        const desc = num.pxCeil(-@as(f32, @floatFromInt(m.descent)) * font.size / upem);
        const gap = num.pxCeil(@as(f32, @floatFromInt(m.line_gap)) * font.size / upem);
        return .{ .ascent = asc, .descent = desc, .line_height = num.add(num.add(asc, desc), gap) };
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
