//! The `font` command of Tk: `actual`, `configure`, `create`, `delete`,
//! `families`, `measure`, `metrics`, and `names`, with the messages of
//! `wish` 8.6.16. The App keeps the named fonts in a `Store`. A widget
//! with a named font as its `-font` gets the attributes of that font,
//! and a change of a named font restyles each widget.
//!
//! The standard fonts (TkDefaultFont and the others) are named fonts
//! with no attribute set: each one gives the font of its widget, as in
//! the theme, until a script sets an attribute.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const font_mod = @import("text/font.zig");
const paint = @import("paint.zig");
const options = @import("options.zig");
const Value = ztcl.Value;
const FontDesc = font_mod.FontDesc;

/// The attributes of a named font. A null attribute comes from the base
/// font of the widget.
pub const Attrs = struct {
    family: ?[]const u8 = null,
    /// Tk units: points when positive, pixels when negative.
    size: ?f64 = null,
    bold: ?bool = null,
    italic: ?bool = null,
    underline: bool = false,
    overstrike: bool = false,
};

const Named = struct { attrs: Attrs, fixed: bool = false };

pub const Store = struct {
    fonts: std.StringArrayHashMapUnmanaged(Named) = .empty,
    /// The named fonts that `font delete` removed while a widget still
    /// used them: a widget keeps the font, as the reference count of Tk
    /// keeps it (font-17.5). `lookup` drops one that no widget uses.
    deleted: std.StringArrayHashMapUnmanaged(Named) = .empty,
    /// The family texts of all attributes. A style can point into one, so
    /// they stay until the end of the App.
    strings: std.ArrayListUnmanaged([]u8) = .empty,
    next: u32 = 1,
    /// True while an idle call to send `<<TkWorldChanged>>` waits.
    world_pending: bool = false,

    pub fn deinit(s: *Store, gpa: std.mem.Allocator) void {
        for (s.fonts.keys()) |k| gpa.free(k);
        s.fonts.deinit(gpa);
        for (s.deleted.keys()) |k| gpa.free(k);
        s.deleted.deinit(gpa);
        for (s.strings.items) |t| gpa.free(t);
        s.strings.deinit(gpa);
    }

    fn keep(s: *Store, gpa: std.mem.Allocator, text: []const u8) ![]const u8 {
        const t = try gpa.dupe(u8, text);
        errdefer gpa.free(t);
        try s.strings.append(gpa, t);
        return t;
    }
};

const standard = [_][]const u8{ "TkDefaultFont", "TkTextFont", "TkFixedFont", "TkMenuFont", "TkHeadingFont", "TkCaptionFont", "TkSmallCaptionFont", "TkIconFont", "TkTooltipFont" };

fn isStandard(name: []const u8) bool {
    for (standard) |n| if (eq(n, name)) return true;
    return false;
}

/// Adds the standard named fonts. The App calls it once at the start.
pub fn init(app: *App) !void {
    for (standard) |n| {
        const k = try app.gpa.dupe(u8, n);
        errdefer app.gpa.free(k);
        try app.named_fonts.fonts.put(app.gpa, k, .{ .attrs = .{}, .fixed = std.mem.eql(u8, n, "TkFixedFont") });
    }
}

fn apply(app: *App, a: Attrs, fixed: bool, base: FontDesc) FontDesc {
    var d = base;
    if (fixed) d.family = "monospace";
    if (a.family) |f| d.family = f;
    if (a.size) |sz| {
        if (sz > 0) d.size = @floatCast(sz * app.scaling) else if (sz < 0) d.size = @floatCast(-sz);
    }
    if (a.bold) |b| d.weight = if (b) 700 else 400;
    if (a.italic) |i| d.italic = i;
    return d;
}

/// The named font `name`: a live one, or a deleted one that a widget
/// still uses. A deleted one that no widget uses goes away here.
fn lookup(app: *App, name: []const u8) ?Named {
    if (app.named_fonts.fonts.get(name)) |n| return n;
    const n = app.named_fonts.deleted.get(name) orelse return null;
    if (inUse(app, name)) return n;
    if (app.named_fonts.deleted.fetchOrderedRemove(name)) |kv| app.gpa.free(kv.key);
    return null;
}

/// True when the value of a font option of a live widget is `name`.
fn inUse(app: *App, name: []const u8) bool {
    var wi = app.widgets.valueIterator();
    while (wi.next()) |wp| {
        const w = wp.*;
        if (!w.alive()) continue;
        for (w.class.specs, 0..) |sp, k| {
            if (sp.type != .font or k >= w.opts.len) continue;
            if (std.mem.eql(u8, std.mem.trim(u8, w.opts[k].text, " \t\n"), name)) return true;
        }
    }
    return false;
}

/// Parses the value of a `-font` option: a named font, a list of
/// `-option value` pairs, or a description of Tk such as `{Helvetica} 12
/// bold`. Gives null for a value that is none of these.
pub fn parse(app: *App, text: []const u8, base: FontDesc) ?FontDesc {
    const t = std.mem.trim(u8, text, " \t\n");
    if (lookup(app, t)) |n| {
        // A named font with its own size follows the font scale of the
        // system. With no size, it has the root size, which follows it too.
        var d = apply(app, n.attrs, n.fixed, base);
        if (n.attrs.size != null) d.size = @floatCast(d.size * app.font_scale);
        return d;
    }
    // Then the stock fonts of Windows, as Tk_AllocFontFromObj tries
    // TkpGetNativeFont after the named fonts: a widget with -font
    // systemfixed is monospace too (winfont-5.9).
    if (std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) if (nativeFont(app, t)) |d| return d;
    // A failed name of X can be a list of options with a family that has a dash.
    if (isXlfd(t)) {
        if (parseXlfd(app, t)) |a| return apply(app, a, false, base);
        if (parseOptions(app, t)) |a| return apply(app, a, false, base);
    } else if (t.len > 0 and t[0] == '-') {
        const a = parseOptions(app, t) orelse return null;
        return apply(app, a, false, base);
    }
    return font_mod.Fonts.parseTk(t, base, app.scaling);
}

/// True for a name of X, by the rules of ParseFontNameObj (tkFont.c): it
/// starts with `*` or `-*`, or its first dash after the first character
/// has no space before it (`-foundry-family`).
fn isXlfd(t: []const u8) bool {
    if (t.len == 0) return false;
    if (t[0] == '*') return true;
    if (t[0] != '-') return false;
    if (t.len > 1 and t[1] == '*') return true;
    const dash = std.mem.indexOfScalarPos(u8, t, 1, '-') orelse return false;
    return !std.ascii.isWhitespace(t[dash - 1]);
}

/// The leading number of a text, or 0: the rule of `atoi`.
fn atoi(f: []const u8) i64 {
    var n: usize = 0;
    if (n < f.len and (f[n] == '-' or f[n] == '+')) n += 1;
    while (n < f.len and std.ascii.isDigit(f[n])) n += 1;
    return std.fmt.parseInt(i64, f[0..n], 10) catch 0;
}

/// True for a field of a name of X that has a value: not empty, not `*`.
fn specified(f: ?[]const u8) bool {
    const t = f orelse return false;
    return t.len > 0 and !eq(t, "*");
}

/// Reads the fields of a name of X: the family, the weight, the slant, and
/// the size. It follows TkFontParseXLFD (tkFont.c): the fields are in
/// lower case; a number in the add-style field shifts the later fields
/// right by one, as in `-adobe-times-medium-r-*-12-*-*`; a size in
/// tenths of a point counts as tenths of a pixel; a pixel size wins. A
/// field with no value stays unset. Gives null when Tk gives an error: fewer
/// than 2 fields, or a size that is no number.
fn parseXlfd(app: *App, t: []const u8) ?Attrs {
    var field: [16]?[]const u8 = @splat(null);
    var buf: [256]u8 = undefined;
    const body = if (t[0] == '-') t[1..] else t;
    const low = if (body.len <= buf.len) std.ascii.lowerString(&buf, body) else body;
    var fields = std.mem.splitScalar(u8, low, '-');
    var i: usize = 0;
    while (fields.next()) |f| : (i += 1) {
        if (i >= 14) break;
        field[i] = f;
    }
    // The last index in use, as `i` of Tk.
    var last: usize = i -| 1;
    if (last > 5 and specified(field[5]) and atoi(field[5].?) != 0) {
        var j: usize = 13;
        while (j >= 5) : (j -= 1) field[j + 1] = field[j];
        field[5] = null;
        last += 1;
    }
    if (last < 1) return null;
    var a: Attrs = .{};
    if (specified(field[1])) a.family = app.named_fonts.keep(app.gpa, field[1].?) catch null;
    if (specified(field[2])) a.bold = eq(field[2].?, "bold") or eq(field[2].?, "demi") or eq(field[2].?, "demibold");
    if (specified(field[3])) a.italic = eq(field[3].?, "i") or eq(field[3].?, "o");
    var size: f64 = 12;
    if (specified(field[7])) {
        const f = field[7].?;
        if (f[0] == '[') {
            size = bracketSize(f[1..]);
        } else if (intSize(f)) |n| {
            size = n / 10;
        } else return null;
    }
    if (specified(field[6])) {
        const f = field[6].?;
        if (f[0] == '[') {
            size = bracketSize(f[1..]);
        } else if (intSize(f)) |n| {
            size = n;
        } else return null;
    }
    if (!std.math.isFinite(size) or @abs(size) > 10000) return null;
    // Tk makes the size negative: a size in pixels.
    if (size != 0) a.size = -size;
    return a;
}

/// The first number of the text after `[`, as atof reads it. Gives 0 when
/// there is no number.
fn bracketSize(s: []const u8) f64 {
    const t = std.mem.trimStart(u8, s, " \t");
    var end: usize = 0;
    var best: f64 = 0;
    while (end < @min(t.len, 64)) {
        end += 1;
        if (std.fmt.parseFloat(f64, t[0..end])) |v| {
            best = v;
        } else |_| {}
    }
    return best;
}

/// An integer XLFD size: white space and 0x numbers are allowed. Gives null
/// when the text is no integer, or when the size is above the limit.
fn intSize(s: []const u8) ?f64 {
    const n = std.fmt.parseInt(i64, std.mem.trim(u8, s, " \t\n"), 0) catch return null;
    if (n > 10000 or n < -10000) return null;
    return @floatFromInt(n);
}

/// Parses `-family f -size n -weight w -slant s -underline b -overstrike b`
/// with no error message. The family text stays until the end of the App.
fn parseOptions(app: *App, text: []const u8) ?Attrs {
    const it = app.it;
    const words = it.list(.{ .str = text }) catch return null;
    if (words.len % 2 != 0) return null;
    var a: Attrs = .{};
    var i: usize = 0;
    while (i < words.len) : (i += 2) {
        setAttr(app, &a, it.str(words[i]) catch return null, words[i + 1]) catch return null;
    }
    return a;
}

const option_names = "-family, -size, -weight, -slant, -underline, or -overstrike";

const attr_names = [_][]const u8{ "-family", "-size", "-weight", "-slant", "-underline", "-overstrike" };

fn setAttr(app: *App, a: *Attrs, name: []const u8, v: Value) ztcl.Error!void {
    const it = app.it;
    const s = try it.str(v);
    try checkAttr(it, name, s);
    if (eq(name, "-family")) {
        a.family = app.named_fonts.keep(app.gpa, s) catch return it.memError();
    } else if (eq(name, "-size")) {
        a.size = sizeOf(s).?;
    } else if (eq(name, "-weight")) {
        a.bold = eq(s, "bold");
    } else if (eq(name, "-slant")) {
        a.italic = eq(s, "italic");
    } else if (eq(name, "-underline")) {
        a.underline = options.parseBool(s).?;
    } else if (eq(name, "-overstrike")) {
        a.overstrike = options.parseBool(s).?;
    }
}

/// Sets the attribute pairs of `create` and `configure`. A name is checked
/// before its value, as in `wish`.
fn setPairs(app: *App, a: *Attrs, pairs: []const Value) ztcl.Error!void {
    const it = app.it;
    var i: usize = 0;
    while (i < pairs.len) : (i += 2) {
        const name = try it.str(pairs[i]);
        for (attr_names) |n| {
            if (eq(n, name)) break;
        } else return badAttr(it, name);
        if (i + 1 >= pairs.len) return options.failCode(it, "TK FONT NO_ATTRIBUTE", null, "value for \"{s}\" option missing", .{name});
        try setAttr(app, a, name, pairs[i + 1]);
    }
}

/// The size of a font in Tk units, or null for a bad size. A fraction is
/// allowed, as before in ztk, where Tk 8.6 needs an integer.
fn sizeOf(s: []const u8) ?f64 {
    const t = std.mem.trim(u8, s, " \t\n");
    const n = std.fmt.parseFloat(f64, t) catch blk: {
        const i = std.fmt.parseInt(i64, t, 0) catch return null;
        break :blk @as(f64, @floatFromInt(i));
    };
    if (!std.math.isFinite(n) or @abs(n) > 10000) return null;
    return n;
}

/// Checks one attribute of a font, with the message and the code of `wish`.
fn checkAttr(it: *ztcl.Interp, name: []const u8, s: []const u8) ztcl.Error!void {
    if (eq(name, "-family")) return;
    if (eq(name, "-size")) {
        if (sizeOf(s) == null) return options.notInt(it, s);
        // Tk 8.6 needs an integer; Tk 9 takes a fraction.
        if (!it.tcl9()) _ = std.fmt.parseInt(i64, std.mem.trim(u8, s, " \t\n"), 0) catch return options.notInt(it, s);
    } else if (eq(name, "-weight")) {
        if (!eq(s, "bold") and !eq(s, "normal")) return options.failCode(it, "TK LOOKUP -weight", s, "bad -weight value \"{s}\": must be normal, or bold", .{s});
    } else if (eq(name, "-slant")) {
        if (!eq(s, "italic") and !eq(s, "roman")) return options.failCode(it, "TK LOOKUP -slant", s, "bad -slant value \"{s}\": must be roman, or italic", .{s});
    } else if (eq(name, "-underline") or eq(name, "-overstrike")) {
        if (options.parseBool(s) == null) return options.failCode(it, "TCL VALUE NUMBER", null, "expected boolean value but got \"{s}\"", .{s});
    } else return badAttr(it, name);
}

fn badAttr(it: *ztcl.Interp, name: []const u8) ztcl.Error {
    return options.failCode(it, "TCL LOOKUP INDEX option", name, "bad option \"{s}\": must be {s}", .{ name, option_names });
}

const font_styles = [_][]const u8{ "normal", "bold", "roman", "italic", "underline", "overstrike" };

fn failFont(it: *ztcl.Interp, text: []const u8) ztcl.Error {
    return options.failCode(it, "TK LOOKUP FONT", text, "font \"{s}\" {s}", .{ text, options.notExist(it) });
}

/// Checks the value of a `-font` option, with the messages and the codes
/// of `wish`: a named font, a list of `-option value` pairs, a name of X
/// (one word with three dashes or more), or a list of a family, a size,
/// and styles.
pub fn check(app: *App, text: []const u8) ztcl.Error!void {
    const it = app.it;
    if (app.named_fonts.fonts.contains(text)) return;
    const words = it.list(.{ .str = text }) catch |e| {
        if (e != error.TclError) return e;
        return failFont(it, text);
    };
    if (words.len == 0) return failFont(it, text);
    // A name of X that fails both parses is the family of a description
    // (ParseFontNameObj, tkFont.c), so it falls to the check of the list.
    if (isXlfd(text)) {
        if (parseXlfd(app, text) != null or parseOptions(app, text) != null) return;
    } else if (text[0] == '-') {
        var i: usize = 0;
        while (i < words.len) : (i += 2) {
            const name = try it.str(words[i]);
            for (attr_names) |n| {
                if (eq(n, name)) break;
            } else return badAttr(it, name);
            if (i + 1 >= words.len) return options.failCode(it, "TK FONT NO_ATTRIBUTE", null, "value for \"{s}\" option missing", .{name});
            try checkAttr(it, name, try it.str(words[i + 1]));
        }
        return;
    }
    if (words.len >= 2) {
        const s = try it.str(words[1]);
        if (sizeOf(s) == null) return options.notInt(it, s);
    }
    if (words.len > 2) for (words[2..]) |wv| {
        for (try it.list(wv)) |sv| {
            const s = try it.str(sv);
            for (font_styles) |f| {
                if (eq(f, s)) break;
            } else return options.failCode(it, "TK LOOKUP FONT_STYLE", s, "unknown font style \"{s}\"", .{s});
        }
    };
}

/// The font of the root, for a font value with no widget.
pub fn baseDesc(app: *App) FontDesc {
    if (app.root) |r| if (r.styled) return r.style.font;
    return .{};
}

/// The stock fonts of Windows that Tk takes by name (TkpGetNativeFont of
/// Tk): the fixed ones are monospace (winfont-1.2, winfont-7.4).
fn nativeFont(app: *App, name: []const u8) ?FontDesc {
    const fixed = [_][]const u8{ "ansifixed", "oemfixed", "systemfixed" };
    const prop = [_][]const u8{ "ansi", "device", "system", "defaultgui" };
    var d = baseDesc(app);
    for (fixed) |f| if (std.mem.eql(u8, name, f)) {
        d.family = "Courier New";
        return d;
    };
    for (prop) |f| if (std.mem.eql(u8, name, f)) return d;
    return null;
}

fn resolve(app: *App, v: Value) ztcl.Error!FontDesc {
    const it = app.it;
    const s = try it.str(v);
    // An empty font does not exist, in Tk 8.6 and 9.1 (unixfont-1.1,
    // winfont-1.1).
    const win32 = std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32");
    if (win32) if (nativeFont(app, s)) |d| return d;
    if (parse(app, s, baseDesc(app))) |d| return d;
    // A font that starts with "-" is a list of options: Tk names its
    // first word as a bad option.
    if (s.len > 1 and s[0] == '-') {
        const word = s[0 .. std.mem.indexOfAny(u8, s, " \t") orelse s.len];
        return options.failCode(it, "TCL LOOKUP INDEX option", word, "bad option \"{s}\": must be -family, -size, -weight, -slant, -underline, or -overstrike", .{word});
    }
    return parse(app, s, baseDesc(app)) orelse options.failCode(it, "TK LOOKUP FONT", s, "font \"{s}\" {s}", .{ s, options.notExist(it) });
}

fn underlineOf(app: *App, v: Value) [2]bool {
    return linesOf(app, app.it.str(v) catch return .{ false, false });
}

/// The underline and the overstrike of the font description `s`.
pub fn linesOf(app: *App, s: []const u8) [2]bool {
    if (lookup(app, std.mem.trim(u8, s, " "))) |n| return .{ n.attrs.underline, n.attrs.overstrike };
    const t = std.mem.trim(u8, s, " \t\n");
    if (t.len > 0 and t[0] == '-' and !isXlfd(t)) {
        const a = parseOptions(app, t) orelse return .{ false, false };
        return .{ a.underline, a.overstrike };
    }
    if (isXlfd(t)) return .{ false, false };
    return .{ std.mem.indexOf(u8, s, "underline") != null, std.mem.indexOf(u8, s, "overstrike") != null };
}

/// The family that Tk on Windows gives for a family of the core fonts of
/// X11: Windows has Arial, Courier New, and Times New Roman in their
/// place (font-4.10, winfont-2.6) in Tk 8.6.
fn winFamily(app: *App, family: []const u8, asked: []const u8) []const u8 {
    if (!std.mem.eql(u8, @import("wm.zig").windowingOf(app), "win32")) return family;
    // Tk 9.1 keeps the name that the script asked for: Times stays Times,
    // and Arial, Courier New, and Times New Roman stay themselves
    // (winfont-2.6 to 2.9, winfont-7.2).
    if (app.it.tcl9()) {
        for ([_][]const u8{ "Arial", "Courier New", "Times New Roman" }) |w| {
            if (std.ascii.eqlIgnoreCase(asked, w)) return w;
        }
        return family;
    }
    if (std.mem.eql(u8, family, "Helvetica")) return "Arial";
    if (std.mem.eql(u8, family, "Courier")) return "Courier New";
    if (std.mem.eql(u8, family, "Times")) return "Times New Roman";
    return family;
}

/// The attribute list of `font actual` and `font configure`.
fn attrList(app: *App, d: FontDesc, lines: [2]bool, only: ?[]const u8, given: ?[]const u8, given_size: ?f64) ztcl.Error!Value {
    const it = app.it;
    const a = it.alloc();
    // A named font gives the size that the script set: a negative size
    // is in pixels, as in Tk.
    const pts: i64 = if (given_size) |g| @intFromFloat(@round(g)) else @intFromFloat(@round(@as(f64, d.size) / app.scaling));
    const family = given orelse winFamily(app, app.fonts.actualFamily(d), d.family);
    const items = [_][2]Value{
        .{ .{ .str = "-family" }, .{ .str = family } },
        .{ .{ .str = "-size" }, .{ .int = pts } },
        .{ .{ .str = "-weight" }, .{ .str = if (d.weight >= 600) "bold" else "normal" } },
        .{ .{ .str = "-slant" }, .{ .str = if (d.italic) "italic" else "roman" } },
        .{ .{ .str = "-underline" }, .{ .int = @intFromBool(lines[0]) } },
        .{ .{ .str = "-overstrike" }, .{ .int = @intFromBool(lines[1]) } },
    };
    if (only) |o| {
        for (items) |p| if (eq(p[0].str, o)) return p[1];
        return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be {s}", .{ o, option_names });
    }
    var out = try a.alloc(Value, items.len * 2);
    for (items, 0..) |p, k| {
        out[2 * k] = p[0];
        out[2 * k + 1] = p[1];
    }
    return ztcl.value.wrapList(a, out);
}

/// Gives the count of words (0 or 2) of `-displayof window` at the start of
/// `words`, as TkGetDisplayOf does (tkCmds.c): the option can be cut to 2
/// characters or more (`-d`), and the window must exist.
fn displayofSkip(app: *App, words: []const Value) ztcl.Error!usize {
    const it = app.it;
    if (words.len < 1) return 0;
    const w = try it.str(words[0]);
    if (w.len < 2 or !std.mem.startsWith(u8, "-displayof", w)) return 0;
    if (words.len < 2) return options.failCode(it, "TK NO_VALUE DISPLAYOF", null, "value for \"-displayof\" missing", .{});
    const path = try it.str(words[1]);
    if (app.lookup(path) == null) return options.failCode(it, "TK LOOKUP WINDOW", path, "bad window path name \"{s}\"", .{path});
    return 2;
}

/// Removes `-displayof window` from the words after the subcommand.
fn dropDisplayof(app: *App, words: []const Value) ztcl.Error![]const Value {
    return words[try displayofSkip(app, words)..];
}

pub fn cmdFont(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs("font option ?arg?");
    const sub = try it.str(argv[1]);
    const subs = [_][]const u8{ "actual", "configure", "create", "delete", "families", "load", "measure", "metrics", "names" };
    var pick: ?[]const u8 = null;
    var many = false;
    for (subs) |c| if (std.mem.startsWith(u8, c, sub) and sub.len > 0) {
        if (eq(c, sub)) {
            pick = c;
            many = false;
            break;
        }
        if (pick != null) many = true;
        pick = c;
    };
    if (many) return options.failCode(it, "TCL LOOKUP INDEX option", sub, "ambiguous option \"{s}\": must be actual, configure, create, delete, families, measure, metrics, or names", .{sub});
    const c = pick orelse return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be actual, configure, create, delete, families, measure, metrics, or names", .{sub});
    const a = it.alloc();
    if (eq(c, "actual")) {
        if (argv.len < 3) return actualUsage(it);
        const rest = try dropDisplayof(app, argv[3..]);
        // The words after the font: ?option? ?--? ?char?, in the order of
        // FONT_ACTUAL in tkFont.c. An option starts with one dash.
        var only: ?[]const u8 = null;
        var char: ?[]const u8 = null;
        var n: usize = 0;
        if (n < rest.len) {
            const w = try it.str(rest[n]);
            if (w.len > 0 and w[0] == '-' and !(w.len > 1 and w[1] == '-')) {
                only = w;
                n += 1;
            }
        }
        if (n < rest.len and eq(try it.str(rest[n]), "--")) n += 1;
        if (n < rest.len) {
            char = try it.str(rest[n]);
            n += 1;
        }
        if (n < rest.len) return actualUsage(it);
        if (char) |ch| {
            var count: usize = 0;
            for (ch) |b| count += @intFromBool(b & 0xC0 != 0x80);
            if (count != 1) {
                // Tcl_AppendLimitedToObj: at most 40 bytes, or 37 and "...".
                if (ch.len <= 40) return it.failCode("TK VALUE FONT_SAMPLE", "expected a single character but got \"{s}\"", .{ch});
                var cut: usize = 37;
                while (cut > 0 and ch[cut] & 0xC0 == 0x80) cut -= 1;
                return it.failCode("TK VALUE FONT_SAMPLE", "expected a single character but got \"{s}...\"", .{ch[0..cut]});
            }
        }
        try check(app, try it.str(argv[2]));
        const d = try resolve(app, argv[2]);
        return attrList(app, d, underlineOf(app, argv[2]), only, null, null);
    }
    if (eq(c, "configure")) {
        if (argv.len < 3) return it.wrongArgs("font configure fontname ?-option value ...?");
        const name = try it.str(argv[2]);
        const n = app.named_fonts.fonts.getPtr(name) orelse return it.failWords(&.{ "TK", "LOOKUP", "FONT", name }, "named font \"{s}\" {s}", .{ name, options.notExist(it) });
        var d = apply(app, n.attrs, n.fixed, baseDesc(app));
        // A font that a script made has size 0 until the script sets one.
        // Its family is empty until the script sets one, as in wish.
        if (n.attrs.size == null and !isStandard(name)) d.size = 0;
        const fam: ?[]const u8 = n.attrs.family orelse if (isStandard(name)) null else "";
        if (argv.len == 3) return attrList(app, d, .{ n.attrs.underline, n.attrs.overstrike }, null, fam, n.attrs.size);
        if (argv.len == 4) return attrList(app, d, .{ n.attrs.underline, n.attrs.overstrike }, try it.str(argv[3]), fam, n.attrs.size);
        var attrs = n.attrs;
        try setPairs(app, &attrs, argv[3..]);
        n.attrs = attrs;
        changed(app);
        return Value.empty;
    }
    if (eq(c, "create")) {
        var i: usize = 2;
        var name_buf: [32]u8 = undefined;
        var name: []const u8 = undefined;
        if (argv.len > 2 and !std.mem.startsWith(u8, try it.str(argv[2]), "-")) {
            name = try it.str(argv[2]);
            i = 3;
            if (app.named_fonts.fonts.contains(name)) return it.fail("named font \"{s}\" already exists", .{name});
        } else {
            // The lowest free number, as `wish` does.
            var num: u32 = 1;
            while (true) : (num += 1) {
                name = std.fmt.bufPrint(&name_buf, "font{d}", .{num}) catch unreachable;
                if (!app.named_fonts.fonts.contains(name)) break;
            }
        }
        var attrs: Attrs = .{};
        try setPairs(app, &attrs, argv[i..]);
        const k = app.gpa.dupe(u8, name) catch return it.memError();
        app.named_fonts.fonts.put(app.gpa, k, .{ .attrs = attrs }) catch {
            app.gpa.free(k);
            return it.memError();
        };
        return .{ .str = try a.dupe(u8, name) };
    }
    if (eq(c, "delete")) {
        if (argv.len < 3) return it.wrongArgs("font delete fontname ?fontname ...?");
        for (argv[2..]) |v| {
            const name = try it.str(v);
            const kv = app.named_fonts.fonts.fetchOrderedRemove(name) orelse return it.failWords(&.{ "TK", "LOOKUP", "FONT", name }, "named font \"{s}\" {s}", .{ name, options.notExist(it) });
            if (inUse(app, kv.key)) {
                if (app.named_fonts.deleted.fetchOrderedRemove(kv.key)) |old| app.gpa.free(old.key);
                app.named_fonts.deleted.put(app.gpa, kv.key, kv.value) catch app.gpa.free(kv.key);
            } else app.gpa.free(kv.key);
        }
        changed(app);
        return Value.empty;
    }
    if (eq(c, "families")) {
        const rest = try dropDisplayof(app, argv[2..]);
        if (rest.len != 0) return it.wrongArgs("font families ?-displayof window?");
        // The built-in names and the installed families, sorted, each once.
        const fams = [_][]const u8{ "Courier", "Helvetica", "Inter", "JetBrains Mono", "Times" };
        const installed = app.fonts.installedFamilies();
        // The families of the font files of the app join them, sorted.
        const loaded = try app.fonts.appFamilies(a);
        const both = try a.alloc([]const u8, installed.len + loaded.len);
        @memcpy(both[0..installed.len], installed);
        @memcpy(both[installed.len..], loaded);
        sort.stable([]const u8, both, {}, struct {
            fn lt(_: void, x: []const u8, y: []const u8) bool {
                return std.mem.lessThan(u8, x, y);
            }
        }.lt);
        // A family of a file can be an installed family too.
        var nboth: usize = 0;
        for (both) |x| {
            if (nboth > 0 and eq(both[nboth - 1], x)) continue;
            both[nboth] = x;
            nboth += 1;
        }
        const more = both[0..nboth];
        var out: std.ArrayListUnmanaged(Value) = .empty;
        try out.ensureTotalCapacity(a, fams.len + more.len);
        var i: usize = 0;
        var j: usize = 0;
        while (i < fams.len or j < more.len) {
            const x: []const u8 = if (i < fams.len and (j >= more.len or !std.mem.lessThan(u8, more[j], fams[i]))) fams[i] else more[j];
            if (i < fams.len and std.mem.eql(u8, x, fams[i])) i += 1;
            if (j < more.len and std.mem.eql(u8, x, more[j])) j += 1;
            out.appendAssumeCapacity(.{ .str = x });
        }
        return ztcl.value.wrapList(a, out.items);
    }
    if (eq(c, "load")) return load(app, argv[2..]);
    if (eq(c, "measure")) {
        const usage = "font measure font ?-displayof window? text";
        if (argv.len < 3) return it.wrongArgs(usage);
        // As FONT_MEASURE in tkFont.c: `-displayof` counts only with 5 words or more.
        const skip: usize = if (argv.len > 4) try displayofSkip(app, argv[3..]) else 0;
        if (argv.len != 4 + skip) return it.wrongArgs(usage);
        const text_at: usize = 3 + skip;
        const d = try resolve(app, argv[2]);
        return .{ .int = paint.textAdvance(app, try it.str(argv[text_at]), d) };
    }
    if (eq(c, "metrics")) {
        if (argv.len < 3) return metricsUsage(it);
        const rest = try dropDisplayof(app, argv[3..]);
        const d = try resolve(app, argv[2]);
        const m = paint.fontMetrics(app, d);
        const fixed: i64 = @intFromBool(font_mod.Fonts.isMono(d.family));
        const items = [_][2]Value{
            .{ .{ .str = "-ascent" }, .{ .int = m.ascent } },
            .{ .{ .str = "-descent" }, .{ .int = m.descent } },
            .{ .{ .str = "-linespace" }, .{ .int = m.line_height } },
            .{ .{ .str = "-fixed" }, .{ .int = fixed } },
        };
        if (rest.len == 1) {
            const o = try it.str(rest[0]);
            for (items) |p| if (eq(p[0].str, o)) return p[1];
            // Tk 9 lists the metrics in the order of the alphabet.
            if (it.tcl9()) return it.fail("bad metric \"{s}\": must be -ascent, -descent, -fixed, or -linespace", .{o});
            return it.fail("bad metric \"{s}\": must be -ascent, -descent, -linespace, or -fixed", .{o});
        }
        if (rest.len > 1) return metricsUsage(it);
        var out = try a.alloc(Value, 8);
        for (items, 0..) |p, k| {
            out[2 * k] = p[0];
            out[2 * k + 1] = p[1];
        }
        return ztcl.value.wrapList(a, out);
    }
    // names
    if (argv.len != 2) return it.wrongArgs("font names");
    const keys = app.named_fonts.fonts.keys();
    const out = try a.alloc(Value, keys.len);
    for (keys, out) |k, *slot| slot.* = .{ .str = try a.dupe(u8, k) };
    return ztcl.value.wrapList(a, out);
}

/// Restyles each widget after a change of a named font.
/// `font load fileName ?-family name?`: reads a font file of the app (a
/// TrueType or OpenType font, or a collection of them), from the folder
/// of `ztk::style load`, and gives its family.
fn load(app: *App, args: []const Value) ztcl.Error!Value {
    const it = app.it;
    const usage = "font load fileName ?-family name?";
    if (args.len != 1 and args.len != 3) return it.wrongArgs(usage);
    var family: ?[]const u8 = null;
    if (args.len == 3) {
        const opt = try it.str(args[1]);
        if (!eq(opt, "-family")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -family", .{opt});
        family = try it.str(args[2]);
        if (family.?.len == 0) return it.fail("the family name is empty", .{});
    }
    const root = app.style_root orelse return it.fail("font load is not allowed", .{});
    const name = try it.str(args[0]);
    if (name.len == 0 or name[0] == '/' or std.mem.indexOf(u8, name, "..") != null) {
        return it.fail("file \"{s}\" is outside the app folder", .{name});
    }
    const path = try std.fmt.allocPrint(it.alloc(), "{s}/{s}", .{ root, name });
    // The error set of `readAppFile` differs on each target: the web
    // build has no folder check.
    const data = app.readAppFile(path, app.gpa, font_mod.Fonts.max_file_bytes) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.OutsideStyleFolder) return it.fail("file \"{s}\" is outside the app folder", .{name});
        if (e == error.StreamTooLong) return it.fail("font file \"{s}\" is larger than 32 MiB", .{name});
        return it.fail("cannot read \"{s}\": {s}", .{ name, @errorName(e) });
    };
    const fam = app.fonts.addFile(data, family, null, null) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooManyFonts => return it.fail("too many fonts: \"{s}\" is not loaded", .{name}),
        error.NoFamily => return it.fail("font file \"{s}\" has no family name: use -family", .{name}),
        else => return it.fail("\"{s}\" is not a font file that ztk reads", .{name}),
    };
    changed(app);
    return .{ .str = try it.alloc().dupe(u8, fam) };
}

fn changed(app: *App) void {
    @import("ttk/style.zig").fontChanged(app);
    @import("canvas/extent.zig").fontChanged(app);
    app.styles.generation += 1;
    app.requestFrame();
    // Each widget gets `<<TkWorldChanged>>` with `FontChanged` once the app
    // is idle, one time for a run of changes.
    if (app.named_fonts.world_pending) return;
    _ = app.loop.addNativeIdle(worldChanged, app) catch return;
    app.named_fonts.world_pending = true;
}

fn worldChanged(ctx: ?*anyopaque) void {
    const app: *App = @ptrCast(@alignCast(ctx.?));
    app.named_fonts.world_pending = false;
    app.enter();
    defer app.leave();
    var list: std.ArrayListUnmanaged(*@import("widget.zig").Widget) = .empty;
    defer list.deinit(app.gpa);
    list.ensureTotalCapacity(app.gpa, app.widgets.count()) catch return;
    var iter = app.widgets.valueIterator();
    while (iter.next()) |w| list.appendAssumeCapacity(w.*);
    for (list.items) |w| app.virtualEventData(w, "TkWorldChanged", "FontChanged");
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

/// The usage of `font actual`: Tk 9 writes the option as ?-option?.
fn actualUsage(it: *ztcl.Interp) ztcl.Error {
    if (it.tcl9()) return it.wrongArgs("font actual font ?-displayof window? ?-option? ?--? ?char?");
    return it.wrongArgs("font actual font ?-displayof window? ?option? ?--? ?char?");
}

/// The usage of `font metrics`, as `actualUsage`.
fn metricsUsage(it: *ztcl.Interp) ztcl.Error {
    if (it.tcl9()) return it.wrongArgs("font metrics font ?-displayof window? ?-option?");
    return it.wrongArgs("font metrics font ?-displayof window? ?option?");
}
