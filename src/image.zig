//! The stand-in `image` command: photo images only. `image create photo`
//! makes an RGBA image from a PNG file (`-file`), from base64 PNG data
//! (`-data`), or blank with `-width` and `-height`. Each image has a
//! command with `blank`, `cget`, `configure`, `get`, `put`, and `write`
//! is left out. The canvas draws an image as one box quad for each run of
//! equal pixels in a row, so the renderers need no image kind. Each
//! change counts up `generation`, and the widgets that draw images paint
//! again.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const png = @import("base/png.zig");
const imagefile = @import("imagefile.zig");
const geom = @import("base/geom.zig");
const App = @import("app.zig").App;
const icon_mod = @import("icon.zig");
const Value = ztcl.Value;

pub const Photo = struct {
    name: []u8,
    width: u32 = 0,
    height: u32 = 0,
    /// RGBA, rows from the top. Owned.
    pixels: []u8 = &.{},
    /// The sizes that the script set, or 0.
    set_w: u32 = 0,
    set_h: u32 = 0,
    file: []u8 = &.{},
    data: []u8 = &.{},
    /// Counts up at each change of the pixels.
    version: u32 = 0,
    /// A number of this photo alone, so the image page of the atlas never
    /// gives it the place of a photo that was deleted.
    serial: u32 = 0,
    /// A bitmap image keeps its options, and its pixels are made from them.
    bitmap: ?*Bitmap = null,
    /// An icon image (`icon.zig`): a picture of a path, drawn in the
    /// color of the widget. Its pixels are clear.
    icon: ?*icon_mod.Icon = null,
    /// The pixels in one logical pixel along each side (`-density`, a ztk
    /// option): 2 for an image made for a Retina screen. A widget lays
    /// the image out at its logical size and draws its pixels 1:1 on a
    /// screen of that scale.
    density: u8 = 1,

    /// The width in logical pixels.
    /// Whether the image is a photo: not a bitmap and not an icon.
    pub fn isPhoto(p: *const Photo) bool {
        return p.bitmap == null and p.icon == null;
    }

    pub fn logicalWidth(p: *const Photo) u32 {
        return (p.width + p.density - 1) / p.density;
    }

    /// The height in logical pixels.
    pub fn logicalHeight(p: *const Photo) u32 {
        return (p.height + p.density - 1) / p.density;
    }

    /// `pix` is the allocator of the pixels: `pixelGpa`, or `gpa` at the
    /// end of the App, where the memory count is gone.
    fn deinit(p: *Photo, gpa: std.mem.Allocator, pix: std.mem.Allocator) void {
        if (p.bitmap) |b| {
            for (&b.opts) |o| gpa.free(o);
            gpa.destroy(b);
        }
        if (p.icon) |ic| {
            ic.deinit(gpa);
            gpa.destroy(ic);
        }
        gpa.free(p.name);
        pix.free(p.pixels);
        gpa.free(p.file);
        gpa.free(p.data);
    }

    /// Changes the size and keeps the pixels that fit. New pixels are clear.
    fn resize(p: *Photo, gpa: std.mem.Allocator, w: u32, h: u32) !void {
        if (w == p.width and h == p.height) return;
        const px = try gpa.alloc(u8, @as(usize, w) * h * 4);
        @memset(px, 0);
        const cw = @min(w, p.width);
        for (0..@min(h, p.height)) |y| {
            @memcpy(px[y * w * 4 ..][0 .. cw * 4], p.pixels[y * p.width * 4 ..][0 .. cw * 4]);
        }
        gpa.free(p.pixels);
        p.pixels = px;
        p.width = w;
        p.height = h;
    }
};

/// The options of a bitmap image, in the order of `bitmap_opts`.
pub const Bitmap = struct {
    opts: [6][]u8 = .{ &.{}, &.{}, &.{}, &.{}, &.{}, &.{} },
};

const bitmap_opts = [_][]const u8{ "-background", "-data", "-file", "-foreground", "-maskdata", "-maskfile" };

/// The bits of an XBM text: width, height, and one bit for each pixel,
/// rows from the top, the low bit first in each byte.
pub const Xbm = struct { w: u32, h: u32, bits: []const u8 };

pub fn parseXbm(a: std.mem.Allocator, text: []const u8) ?Xbm {
    var w: ?u32 = null;
    var h: ?u32 = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, std.mem.trim(u8, line, " \t"), "#define")) continue;
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        _ = words.next();
        const name = words.next() orelse continue;
        const num = std.fmt.parseInt(u32, words.next() orelse continue, 0) catch continue;
        if (std.mem.endsWith(u8, name, "_width")) w = num;
        if (std.mem.endsWith(u8, name, "_height")) h = num;
    }
    const wd = w orelse return null;
    const ht = h orelse return null;
    if (wd == 0 or ht == 0 or wd > 4096 or ht > 4096) return null;
    const brace = std.mem.indexOfScalar(u8, text, '{') orelse return null;
    const n = (wd + 7) / 8 * ht;
    const bits = a.alloc(u8, n) catch return null;
    var k: usize = 0;
    var toks = std.mem.tokenizeAny(u8, text[brace + 1 ..], " \t\r\n,};");
    while (toks.next()) |t| {
        if (k == n) break;
        bits[k] = @truncate(std.fmt.parseInt(u16, t, 0) catch return null);
        k += 1;
    }
    if (k != n) return null;
    return .{ .w = wd, .h = ht, .bits = bits };
}

fn xbmBit(x: Xbm, col: usize, row: usize) bool {
    const stride = (x.w + 7) / 8;
    return (x.bits[row * stride + col / 8] >> @intCast(col % 8)) & 1 != 0;
}

/// Makes the pixels of a bitmap image from its options: a set bit has
/// the foreground, a clear bit has the background or no color, and a
/// clear bit of the mask has no color.
fn renderBitmap(app: *App, it: *ztcl.Interp, p: *Photo) ztcl.Error!void {
    const b = p.bitmap.?;
    const a = it.alloc();
    const src = try bitmapText(it, b.opts[1], b.opts[2]);
    const mask_src = try bitmapText(it, b.opts[4], b.opts[5]);
    var xbm: Xbm = .{ .w = 0, .h = 0, .bits = &.{} };
    if (src.len > 0) xbm = parseXbm(a, src) orelse return it.fail("format error in bitmap data", .{});
    var mask: ?Xbm = null;
    if (mask_src.len > 0) {
        mask = parseXbm(a, mask_src) orelse return it.fail("format error in bitmap data", .{});
        if (mask.?.w != xbm.w or mask.?.h != xbm.h) return it.fail("bitmap and mask have different sizes", .{});
    }
    const fg = if (b.opts[3].len > 0) (geom.Color.parseTk(b.opts[3]) orelse return it.fail("unknown color name \"{s}\"", .{b.opts[3]})) else geom.Color{ .r = 0, .g = 0, .b = 0 };
    const bg: ?geom.Color = if (b.opts[0].len > 0) (geom.Color.parseTk(b.opts[0]) orelse return it.fail("unknown color name \"{s}\"", .{b.opts[0]})) else null;
    const px = try pixelGpa(app).alloc(u8, @as(usize, xbm.w) * xbm.h * 4);
    for (0..xbm.h) |row| for (0..xbm.w) |col| {
        const o = (row * xbm.w + col) * 4;
        const on = xbmBit(xbm, col, row);
        const shown = if (mask) |m| xbmBit(m, col, row) else true;
        const c: ?geom.Color = if (!shown) null else if (on) fg else bg;
        if (c) |cc| {
            px[o] = cc.r;
            px[o + 1] = cc.g;
            px[o + 2] = cc.b;
            px[o + 3] = 255;
        } else @memset(px[o .. o + 4], 0);
    };
    pixelGpa(app).free(p.pixels);
    p.pixels = px;
    p.width = xbm.w;
    p.height = xbm.h;
    changed(app, p);
}

/// The XBM text of -data, or of the file of -file when -data is empty.
pub fn bitmapText(it: *ztcl.Interp, data: []const u8, file: []const u8) ztcl.Error![]const u8 {
    if (data.len > 0) return data;
    if (file.len == 0) return "";
    const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = file } };
    return binaryBytes(it, try it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words))));
}

fn configureBitmap(app: *App, it: *ztcl.Interp, p: *Photo, args: []const Value) ztcl.Error!void {
    const b = p.bitmap.?;
    if (args.len % 2 != 0) return it.fail("value for \"{s}\" missing", .{try it.str(args[args.len - 1])});
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        const i = for (bitmap_opts, 0..) |o, i| {
            if (std.mem.eql(u8, o, name)) break i;
        } else return it.fail("unknown option \"{s}\"", .{name});
        const v = try app.gpa.dupe(u8, try it.str(args[k + 1]));
        app.gpa.free(b.opts[i]);
        b.opts[i] = v;
    }
    try renderBitmap(app, it, p);
}

/// The command of one bitmap image: cget and configure.
fn cmdBitmap(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const name = try it.str(argv[0]);
    const p = app.images.find(name) orelse return it.fail("invalid command name \"{s}\"", .{name});
    if (argv.len < 2) return it.fail("wrong # args: should be \"{s} option ?arg ...?\"", .{name});
    const sub = try it.str(argv[1]);
    const a = it.alloc();
    const b = p.bitmap.?;
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.fail("wrong # args: should be \"{s} cget option\"", .{name});
        const o = try it.str(argv[2]);
        for (bitmap_opts, 0..) |n, i| if (std.mem.eql(u8, n, o)) return .{ .str = try a.dupe(u8, b.opts[i]) };
        return it.fail("unknown option \"{s}\"", .{o});
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 2) {
            const items = try a.alloc(Value, bitmap_opts.len);
            for (bitmap_opts, items, 0..) |n, *slot, i| {
                const row = [_]Value{ .{ .str = n }, .{ .str = "" }, .{ .str = "" }, .{ .str = "" }, .{ .str = try a.dupe(u8, b.opts[i]) } };
                slot.* = try ztcl.value.newList(a, &row);
            }
            return ztcl.value.wrapList(a, items);
        }
        try configureBitmap(app, it, p, argv[2..]);
        return Value.empty;
    }
    return it.fail("bad option \"{s}\": must be cget or configure", .{sub});
}

/// The allocator of the pixels of the photos and of the image decoders:
/// the allocator of the App, with each byte in the memory count of the
/// root interpreter too. The pixels of a photo are the largest memory
/// that a script can ask for, and the allocator of the App is outside
/// that count, so `ztk::limit -memory` and the memory limit of ztcl did
/// not see an image of gigabytes (ztk#404). A request that the count
/// refuses gives no memory, and the script ends with the memory error.
pub const PixelAlloc = struct {
    child: std.mem.Allocator,
    counter: *ztcl.interp.Counting,

    const Alignment = std.mem.Alignment;
    const vtable: std.mem.Allocator.VTable = .{ .alloc = alloc, .resize = resize, .remap = remap, .free = free };

    fn charge(self: *PixelAlloc, len: usize, add: bool) bool {
        return ztcl.interp.Counting.chargeSpan(self.counter, len, add);
    }

    fn alloc(ctx: *anyopaque, len: usize, alignment: Alignment, ra: usize) ?[*]u8 {
        const self: *PixelAlloc = @ptrCast(@alignCast(ctx));
        if (!self.charge(len, true)) return null;
        return self.child.rawAlloc(len, alignment, ra) orelse {
            _ = self.charge(len, false);
            return null;
        };
    }

    fn resize(ctx: *anyopaque, memory: []u8, alignment: Alignment, new_len: usize, ra: usize) bool {
        const self: *PixelAlloc = @ptrCast(@alignCast(ctx));
        if (new_len > memory.len and !self.charge(new_len - memory.len, true)) return false;
        if (!self.child.rawResize(memory, alignment, new_len, ra)) {
            if (new_len > memory.len) _ = self.charge(new_len - memory.len, false);
            return false;
        }
        if (new_len < memory.len) _ = self.charge(memory.len - new_len, false);
        return true;
    }

    fn remap(ctx: *anyopaque, memory: []u8, alignment: Alignment, new_len: usize, ra: usize) ?[*]u8 {
        const self: *PixelAlloc = @ptrCast(@alignCast(ctx));
        if (new_len > memory.len and !self.charge(new_len - memory.len, true)) return null;
        const out = self.child.rawRemap(memory, alignment, new_len, ra) orelse {
            if (new_len > memory.len) _ = self.charge(new_len - memory.len, false);
            return null;
        };
        if (new_len < memory.len) _ = self.charge(memory.len - new_len, false);
        return out;
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: Alignment, ra: usize) void {
        const self: *PixelAlloc = @ptrCast(@alignCast(ctx));
        self.child.rawFree(memory, alignment, ra);
        _ = self.charge(memory.len, false);
    }
};

/// The allocator of the pixels of the photos of `app` (`PixelAlloc`).
pub fn pixelGpa(app: *App) std.mem.Allocator {
    const reg = &app.images;
    if (reg.pix == null) {
        var root = app.it;
        while (root.parent) |p| root = p;
        reg.pix = .{ .child = app.gpa, .counter = &root.counter };
    }
    return .{ .ptr = &reg.pix.?, .vtable = &PixelAlloc.vtable };
}

pub const Registry = struct {
    list: std.ArrayListUnmanaged(*Photo) = .empty,
    next: u32 = 1,
    /// Counts up at each change of an image.
    generation: u32 = 0,
    /// The serial of the last photo made.
    serials: u32 = 0,
    /// The state of `pixelGpa`, made at its first use.
    pix: ?PixelAlloc = null,

    pub fn deinit(r: *Registry, gpa: std.mem.Allocator) void {
        for (r.list.items) |p| {
            p.deinit(gpa, gpa);
            gpa.destroy(p);
        }
        r.list.deinit(gpa);
    }

    /// The photo of `name`. `::a` and `a` are the same name.
    pub fn find(r: *const Registry, name: []const u8) ?*Photo {
        for (r.list.items) |p| if (std.mem.eql(u8, key(p.name), key(name))) return p;
        return null;
    }

    fn index(r: *const Registry, name: []const u8) ?usize {
        for (r.list.items, 0..) |p, i| if (std.mem.eql(u8, key(p.name), key(name))) return i;
        return null;
    }
};

/// The key of the command of an image in the command table of ztcl,
/// which has no leading `::`: `::img::test` is the command `test` of the
/// namespace `img`.
fn key(name: []const u8) []const u8 {
    return std.mem.trimStart(u8, name, ":");
}

pub fn changed(app: *App, p: *Photo) void {
    p.version +%= 1;
    app.images.generation +%= 1;
    // Each toplevel paints again, so each widget that shows the image draws it.
    var it = app.widgets.valueIterator();
    while (it.next()) |w| if (w.*.isToplevel() and w.*.alive()) {
        w.*.dirty.paint = true;
    };
    app.requestFrame();
}

const photo_opts = "-data, -density, -file, -format, -gamma, -height, -palette, or -width";

/// The options of `-format {svg -scale S ...}`, as Tk 9 has them. Another
/// format name gives the default options: the decoder finds the format
/// from the data.
fn svgOptions(it: *ztcl.Interp, format: []const u8) ztcl.Error!imagefile.svg.Options {
    var o: imagefile.svg.Options = .{};
    const words = try it.list(.{ .str = format });
    if (words.len == 0 or !std.ascii.eqlIgnoreCase(try it.str(words[0]), "svg")) return o;
    var k: usize = 1;
    while (k < words.len) : (k += 2) {
        const name = try it.str(words[k]);
        if (k + 1 >= words.len) return it.fail("value for \"{s}\" missing", .{name});
        const v = words[k + 1];
        const eql = std.mem.eql;
        if (eql(u8, name, "-dpi") or eql(u8, name, "-scale")) {
            const num = v.asNumber() orelse return it.fail("expected floating-point number but got \"{s}\"", .{try it.str(v)});
            const x: f64 = if (num == .int) @floatFromInt(num.int) else num.double;
            if (!(x > 0)) return it.fail("bad value \"{s}\" for {s}: must be more than 0", .{ try it.str(v), name });
            if (name[1] == 'd') o.dpi = @floatCast(x) else o.scale = @floatCast(x);
        } else if (eql(u8, name, "-scaletowidth") or eql(u8, name, "-scaletoheight")) {
            const n = try it.int(v);
            if (n < 1 or n > imagefile.svg.max_side) return it.fail("bad value \"{d}\" for {s}: must be 1 to {d}", .{ n, name, imagefile.svg.max_side });
            if (name[8] == 'w') o.scale_to_width = @intCast(n) else o.scale_to_height = @intCast(n);
        } else return it.fail("bad option \"{s}\": must be -dpi, -scale, -scaletoheight, or -scaletowidth", .{name});
    }
    return o;
}

fn loadPng(app: *App, it: *ztcl.Interp, p: *Photo, bytes: []const u8, svg_opts: imagefile.svg.Options) ztcl.Error!void {
    const img = imagefile.decodeWith(pixelGpa(app), bytes, svg_opts) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        return it.fail("couldn't recognize image data", .{});
    };
    pixelGpa(app).free(p.pixels);
    p.pixels = img.pixels;
    p.width = img.width;
    p.height = img.height;
}

/// Base64 text to bytes, as Tk reads it: white space and the padding are
/// left out, and extra bits at the end do not matter. Gives null for a
/// text with another character, which is then binary data.
fn base64Lenient(a: std.mem.Allocator, text: []const u8) !?[]u8 {
    const out = try a.alloc(u8, text.len / 4 * 3 + 3);
    var n: usize = 0;
    var acc: u32 = 0;
    var bits: u5 = 0;
    for (text) |c| {
        const v: u32 = switch (c) {
            'A'...'Z' => c - 'A',
            'a'...'z' => c - 'a' + 26,
            '0'...'9' => c - '0' + 52,
            '+' => 62,
            '/' => 63,
            '=', ' ', '\t', '\r', '\n' => continue,
            else => return null,
        };
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[n] = @truncate(acc >> bits);
            n += 1;
            acc &= (@as(u32, 1) << bits) - 1;
        }
    }
    return out[0..n];
}

/// True when a list is rows of color names, as `put` takes them.
fn colorRows(it: *ztcl.Interp, rows: []const Value) bool {
    if (rows.len == 0) return false;
    const first = it.list(rows[0]) catch return false;
    if (first.len == 0) return false;
    const t = it.str(first[0]) catch return false;
    return geom.Color.parseTk(t) != null;
}

/// Decodes image data: base64 text or the bytes of a file, in PNG, GIF,
/// PPM, JPEG, or WebP (`imagefile.zig`). The caller frees `pixels`
/// with the gpa of the App.
fn decodeData(app: *App, it: *ztcl.Interp, text: []const u8, svg_opts: imagefile.svg.Options) ztcl.Error!?@import("render/renderer.zig").Image {
    const bytes = (try base64Lenient(it.alloc(), text)) orelse try binaryBytes(it, .{ .str = text });
    return imagefile.decodeWith(pixelGpa(app), bytes, svg_opts) catch |e| if (e == error.OutOfMemory) error.OutOfMemory else null;
}

/// The bytes of a binary string of Tcl: each character below 256 is one
/// byte. The string keeps the characters as UTF-8.
pub fn binaryBytes(it: *ztcl.Interp, v: Value) ztcl.Error![]const u8 {
    const t = try it.str(v);
    const out = try it.alloc().alloc(u8, t.len);
    var n: usize = 0;
    var view = std.unicode.Utf8View.initUnchecked(t);
    var iter = view.iterator();
    while (iter.nextCodepoint()) |cp| {
        out[n] = @truncate(cp);
        n += 1;
    }
    return out[0..n];
}

fn configurePhoto(app: *App, it: *ztcl.Interp, p: *Photo, args: []const Value) ztcl.Error!void {
    const gpa = app.gpa;
    var k: usize = 0;
    var load: enum { none, file, data } = .none;
    var format: []const u8 = "";
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        if (k + 1 >= args.len) return it.fail("value for \"{s}\" missing", .{name});
        const v = try it.str(args[k + 1]);
        if (std.mem.eql(u8, name, "-file")) {
            gpa.free(p.file);
            p.file = try gpa.dupe(u8, v);
            load = .file;
        } else if (std.mem.eql(u8, name, "-data")) {
            gpa.free(p.data);
            p.data = try gpa.dupe(u8, v);
            load = .data;
        } else if (std.mem.eql(u8, name, "-width") or std.mem.eql(u8, name, "-height")) {
            const n = std.fmt.parseInt(i64, std.mem.trim(u8, v, " "), 0) catch return it.fail("expected integer but got \"{s}\"", .{v});
            const c: u32 = @intCast(std.math.clamp(n, 0, 8192));
            if (name[1] == 'w') p.set_w = c else p.set_h = c;
        } else if (std.mem.eql(u8, name, "-density")) {
            const n = std.fmt.parseInt(i64, std.mem.trim(u8, v, " "), 0) catch return it.fail("expected integer but got \"{s}\"", .{v});
            if (n < 1 or n > 4) return it.fail("bad density \"{s}\": must be 1 to 4", .{v});
            p.density = @intCast(n);
        } else if (std.mem.eql(u8, name, "-format")) {
            // The decoder finds the format from the data; the options of
            // svg set the size of an SVG image.
            format = v;
        } else if (std.mem.eql(u8, name, "-gamma") or std.mem.eql(u8, name, "-palette")) {
            // Accepted and ignored.
        } else return it.fail("bad option \"{s}\": must be {s}", .{ name, photo_opts });
    }
    const svg_opts = try svgOptions(it, format);
    switch (load) {
        .none => {},
        .file => {
            // The file comes through `open`, so the file capability and
            // --root of the program apply, as for any file of the script.
            const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = p.file } };
            const v = try it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
            try loadPng(app, it, p, try binaryBytes(it, v), svg_opts);
        },
        .data => {
            // -data is base64 text, or the bytes of the file as a binary
            // string, as in Tk 8.6.
            const bytes = (try base64Lenient(it.alloc(), p.data)) orelse try binaryBytes(it, .{ .str = p.data });
            try loadPng(app, it, p, bytes, svg_opts);
        },
    }
    var w = if (p.set_w > 0) p.set_w else p.width;
    var h = if (p.set_h > 0) p.set_h else p.height;
    // A photo with no width has no height, and the other way: wish 8.6
    // gives 0 by 0 for `-width 0 -height 5`. The -height stays for cget
    // and for the next put.
    if (w == 0 or h == 0) {
        w = 0;
        h = 0;
    }
    try p.resize(pixelGpa(app), w, h);
    changed(app, p);
}

fn photoCget(it: *ztcl.Interp, p: *Photo, name: []const u8) ztcl.Error!Value {
    const a = it.alloc();
    if (std.mem.eql(u8, name, "-file")) return .{ .str = try a.dupe(u8, p.file) };
    if (std.mem.eql(u8, name, "-data")) return .{ .str = try a.dupe(u8, p.data) };
    if (std.mem.eql(u8, name, "-width")) return .{ .int = p.set_w };
    if (std.mem.eql(u8, name, "-height")) return .{ .int = p.set_h };
    if (std.mem.eql(u8, name, "-density")) return .{ .int = p.density };
    if (std.mem.eql(u8, name, "-format") or std.mem.eql(u8, name, "-palette")) return Value.empty;
    if (std.mem.eql(u8, name, "-gamma")) return .{ .str = "1.0" };
    return it.fail("unknown option \"{s}\"", .{name});
}

/// The command of one photo image.
fn cmdPhoto(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const name = try it.str(argv[0]);
    const p = app.images.find(name) orelse return it.fail("invalid command name \"{s}\"", .{name});
    if (argv.len < 2) return it.fail("wrong # args: should be \"{s} option ?arg ...?\"", .{name});
    const sub = try it.str(argv[1]);
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "read")) {
        // `read file ?-format f? ?-to x y? ?-shrink?`: the image of the file
        // goes at -to, and the photo grows to hold it.
        if (argv.len < 3) return it.fail("wrong # args: should be \"{s} read fileName ?-option value ...?\"", .{name});
        var to: [2]i64 = .{ 0, 0 };
        var format: []const u8 = "";
        var k: usize = 3;
        while (k < argv.len) : (k += 1) {
            const o = try it.str(argv[k]);
            if (std.mem.eql(u8, o, "-format")) {
                k += 1;
                if (k < argv.len) format = try it.str(argv[k]);
            } else if (std.mem.eql(u8, o, "-to")) {
                if (k + 2 >= argv.len) return it.fail("the \"-to\" option requires two values", .{});
                to = .{ try it.int(argv[k + 1]), try it.int(argv[k + 2]) };
                k += 2;
            } else if (std.mem.eql(u8, o, "-shrink")) {} else return it.fail("bad option \"{s}\": must be -format, -from, -shrink, or -to", .{o});
        }
        const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, argv[2] };
        const bytes = try binaryBytes(it, try it.eval(try it.str(try ztcl.value.newList(a, &words))));
        const img = imagefile.decodeWith(pixelGpa(app), bytes, try svgOptions(it, format)) catch |e| {
            if (e == error.OutOfMemory) return error.OutOfMemory;
            return it.fail("couldn't recognize data in image file \"{s}\"", .{try it.str(argv[2])});
        };
        defer pixelGpa(app).free(img.pixels);
        try growTo(app, p, to[0] +| img.width, to[1] +| img.height);
        for (0..img.height) |yy| for (0..img.width) |xx| {
            const o = (yy * img.width + xx) * 4;
            const px = img.pixels[o..][0..4];
            setPx(p, to[0] +| @as(i64, @intCast(xx)), to[1] +| @as(i64, @intCast(yy)), .{ .r = px[0], .g = px[1], .b = px[2], .a = px[3] });
        };
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "blank")) {
        @memset(p.pixels, 0);
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.fail("wrong # args: should be \"{s} cget option\"", .{name});
        return photoCget(it, p, try it.str(argv[2]));
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 3) {
            const o = try it.str(argv[2]);
            return ztcl.value.newList(a, &.{ .{ .str = try a.dupe(u8, o) }, Value.empty, Value.empty, Value.empty, try photoCget(it, p, o) });
        }
        try configurePhoto(app, it, p, argv[2..]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "data")) return @import("photo_export.zig").data(it, p, name, argv[2..]);
    if (std.mem.eql(u8, sub, "write")) return @import("photo_export.zig").write(it, p, name, argv[2..]);
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len != 4) return it.fail("wrong # args: should be \"{s} get x y\"", .{name});
        const x = try it.int(argv[2]);
        const y = try it.int(argv[3]);
        if (x < 0 or y < 0 or x >= p.width or y >= p.height) return it.fail("{s} get: coordinates out of range", .{name});
        const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
        return ztcl.value.newList(a, &.{ .{ .int = p.pixels[o] }, .{ .int = p.pixels[o + 1] }, .{ .int = p.pixels[o + 2] } });
    }
    if (std.mem.eql(u8, sub, "put")) {
        // `put color -to x1 y1 ?x2 y2?`, or `put {{row colors} ...} ?-to x y?`.
        if (argv.len < 3) return it.fail("wrong # args: should be \"{s} put data ?-option value ...?\"", .{name});
        var to: [4]i64 = .{ 0, 0, -1, -1 };
        var format: ?[]const u8 = null;
        var k: usize = 3;
        while (k < argv.len) : (k += 1) {
            if (std.mem.eql(u8, try it.str(argv[k]), "-format")) {
                if (k + 1 >= argv.len) return it.fail("value for \"-format\" missing", .{});
                format = try it.str(argv[k + 1]);
                k += 1;
                continue;
            }
            if (!std.mem.eql(u8, try it.str(argv[k]), "-to")) return it.fail("bad option \"{s}\": must be -format or -to", .{try it.str(argv[k])});
            var n: usize = 0;
            while (k + 1 < argv.len and n < 4) : (n += 1) {
                const v = std.fmt.parseInt(i64, try it.str(argv[k + 1]), 10) catch break;
                to[n] = v;
                k += 1;
            }
        }
        // Image data (PNG, GIF, or PPM, as base64 or bytes) goes at -to x y.
        // Data that is not a list of colors is image data, as in Tk.
        const as_list = it.list(argv[2]) catch null;
        const is_colors = format == null and as_list != null and colorRows(it, as_list.?);
        if (!is_colors) {
            const img = (try decodeData(app, it, try it.str(argv[2]), try svgOptions(it, format orelse ""))) orelse return it.fail("couldn't recognize image data", .{});
            defer pixelGpa(app).free(img.pixels);
            try growTo(app, p, to[0] +| img.width, to[1] +| img.height);
            for (0..img.height) |yy| for (0..img.width) |xx| {
                const o = (yy * img.width + xx) * 4;
                const px = img.pixels[o..][0..4];
                if (px[3] == 0) continue;
                setPx(p, to[0] +| @as(i64, @intCast(xx)), to[1] +| @as(i64, @intCast(yy)), .{ .r = px[0], .g = px[1], .b = px[2], .a = px[3] });
            };
            changed(app, p);
            return Value.empty;
        }
        const rows = as_list.?;
        // One color fills the -to rectangle.
        const single = rows.len == 1 and (try it.list(rows[0])).len == 1;
        if (single) {
            const t = try it.str((try it.list(rows[0]))[0]);
            const c = geom.Color.parseTk(t) orelse return it.fail("can't parse color \"{s}\"", .{t});
            const x2 = if (to[2] < 0) to[0] +| 1 else to[2];
            const y2 = if (to[3] < 0) to[1] +| 1 else to[3];
            try growTo(app, p, x2, y2);
            // The fill ends at the edge of the photo. With the raw end of
            // the rectangle, a far corner kept the loop busy for a time
            // with no limit, outside the compute limit.
            const xe = @min(x2, @as(i64, p.width));
            const ye = @min(y2, @as(i64, p.height));
            var y = @max(to[1], 0);
            while (y < ye) : (y += 1) {
                var x = @max(to[0], 0);
                while (x < xe) : (x += 1) setPx(p, x, y, c);
            }
        } else {
            for (rows, 0..) |row, ry| {
                const cols = try it.list(row);
                try growTo(app, p, to[0] +| @as(i64, @intCast(cols.len)), to[1] +| @as(i64, @intCast(ry)) +| 1);
                for (cols, 0..) |cv, rx| {
                    const t = try it.str(cv);
                    const c = geom.Color.parseTk(t) orelse return it.fail("can't parse color \"{s}\"", .{t});
                    setPx(p, to[0] +| @as(i64, @intCast(rx)), to[1] +| @as(i64, @intCast(ry)), c);
                }
            }
        }
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "copy")) return copyPhoto(app, it, p, argv);
    return it.fail("bad option \"{s}\": must be blank, cget, configure, copy, data, get, put, read, redither, transparency, or write", .{sub});
}

/// A block of pixels of the C photo API (`Tk_PhotoPutBlock` of
/// `FindPhoto.3`): `pitch` bytes from one row to the next, `pixel_size`
/// bytes from one pixel to the next, and the byte of red, green, blue,
/// and alpha at `offset` in a pixel. An alpha offset outside the pixel,
/// or equal to the offset of a color, means that the block has no alpha.
pub const Block = struct {
    pixels: [*]const u8,
    width: i32,
    height: i32,
    pitch: i32,
    pixel_size: i32,
    offset: [4]i32,
};

/// Puts `b` at `x`, `y` in `p`, over a region of `w` by `h` pixels. A
/// region larger than the block repeats the block, as `FindPhoto.3`
/// says. With `overlay`, alpha of the block blends over the photo; else
/// the block pixels replace the photo pixels.
pub fn putBlock(app: *App, p: *Photo, b: Block, x: i32, y: i32, w: i32, h: i32, overlay: bool) !void {
    if (w <= 0 or h <= 0 or b.width <= 0 or b.height <= 0) return;
    try growTo(app, p, @as(i64, x) + w, @as(i64, y) + h);
    // An alpha offset that is the offset of a color is no alpha, as a
    // block of RGB pixels gives it, and so is one outside the pixel.
    const has_alpha = b.offset[3] >= 0 and b.offset[3] < b.pixel_size and
        b.offset[3] != b.offset[0] and b.offset[3] != b.offset[1] and b.offset[3] != b.offset[2];
    // Only the part of the region inside the photo: a region far larger
    // than the photo kept the loop busy for each pixel outside it.
    const x_from: i64 = @max(0, -@as(i64, x));
    const x_to: i64 = @min(@as(i64, w), @as(i64, p.width) - x);
    const y_from: i64 = @max(0, -@as(i64, y));
    const y_to: i64 = @min(@as(i64, h), @as(i64, p.height) - y);
    var yy = y_from;
    while (yy < y_to) : (yy += 1) {
        const row: usize = @intCast(@mod(yy, b.height) * b.pitch);
        var xx = x_from;
        while (xx < x_to) : (xx += 1) {
            const o = row + @as(usize, @intCast(@mod(xx, b.width) * b.pixel_size));
            const r = b.pixels[o + @as(usize, @intCast(b.offset[0]))];
            const g = b.pixels[o + @as(usize, @intCast(b.offset[1]))];
            const bl = b.pixels[o + @as(usize, @intCast(b.offset[2]))];
            const a: u8 = if (has_alpha) b.pixels[o + @as(usize, @intCast(b.offset[3]))] else 255;
            putPx(p, @as(i64, x) + xx, @as(i64, y) + yy, .{ r, g, bl, a }, overlay);
        }
    }
    changed(app, p);
}

/// Puts one pixel of red, green, blue, and alpha at `x`, `y` in `p`.
/// With `overlay`, its alpha blends it over the pixel of the photo; else
/// it replaces that pixel. A point outside the photo is skipped.
fn putPx(p: *Photo, x: i64, y: i64, c: [4]u8, overlay: bool) void {
    if (x < 0 or y < 0 or x >= p.width or y >= p.height) return;
    const d = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
    const dst = p.pixels[d..][0..4];
    if (!overlay or c[3] == 255) {
        dst.* = c;
        return;
    }
    const sa: u32 = c[3];
    const da: u32 = dst[3];
    const oa = sa + da * (255 - sa) / 255;
    if (oa == 0) return;
    for (0..3) |k| {
        const v = (@as(u32, c[k]) * sa + @as(u32, dst[k]) * da * (255 - sa) / 255) / oa;
        dst[k] = @intCast(@min(v, 255));
    }
    dst[3] = @intCast(oa);
}

/// The integers after the option at `argv[k]`, at most `max`: the read
/// stops at the first word that is not an integer. Gives the count and
/// moves `k` to the last integer.
fn readInts(it: *ztcl.Interp, argv: []const Value, k: *usize, out: []i64) ztcl.Error!usize {
    var n: usize = 0;
    while (n < out.len and k.* + 1 < argv.len) : (n += 1) {
        const v = std.fmt.parseInt(i64, try it.str(argv[k.* + 1]), 10) catch break;
        out[n] = v;
        k.* += 1;
    }
    return n;
}

/// `dst copy src ?-from x1 y1 ?x2 y2?? ?-to x1 y1 ?x2 y2?? ?-zoom x ?y??
/// ?-subsample x ?y?? ?-shrink? ?-compositingrule overlay|set?` of
/// photo.n. The pixels of the region of the source go first into a
/// buffer, one pixel for each step of the subsample, so a copy of a
/// photo into itself reads the old pixels. A negative subsample reads
/// the axis from its far edge. The copy is the buffer with each pixel
/// zoomed, and a region of -to larger than the copy repeats it. The loop
/// covers only the part of the region inside the destination.
fn copyPhoto(app: *App, it: *ztcl.Interp, dst: *Photo, argv: []const Value) ztcl.Error!Value {
    const name = try it.str(argv[0]);
    if (argv.len < 3) return it.fail("wrong # args: should be \"{s} copy source-image ?-compositingrule rule? ?-from x1 y1 x2 y2? ?-to x1 y1 x2 y2? ?-zoom x y? ?-subsample x y?\"", .{name});
    const src_name = try it.str(argv[2]);
    const src = app.images.find(src_name) orelse return it.fail("image \"{s}\" doesn't exist or is not a photo image", .{src_name});
    if (!src.isPhoto()) return it.fail("image \"{s}\" doesn't exist or is not a photo image", .{src_name});
    var from: [4]i64 = undefined;
    var nfrom: usize = 0;
    var to: [4]i64 = undefined;
    var nto: usize = 0;
    var zoom: [2]i64 = .{ 1, 1 };
    var sub: [2]i64 = .{ 1, 1 };
    var shrink = false;
    var overlay = true;
    var k: usize = 3;
    while (k < argv.len) : (k += 1) {
        const o = try it.str(argv[k]);
        if (std.mem.eql(u8, o, "-from") or std.mem.eql(u8, o, "-to")) {
            const out = if (std.mem.eql(u8, o, "-from")) &from else &to;
            const n = try readInts(it, argv, &k, out);
            if (n == 0) return it.fail("the \"{s}\" option requires one to four integer values", .{o});
            for (out[0..n]) |v| if (v < 0) return it.fail("value(s) for the {s} option must be non-negative", .{o});
            // One value is x1 x1, and three values are x1 y1 x2 x2, as in Tk.
            if (n == 1) out[1] = out[0];
            if (n == 3) out[3] = out[2];
            if (std.mem.eql(u8, o, "-from")) nfrom = n else nto = n;
        } else if (std.mem.eql(u8, o, "-zoom") or std.mem.eql(u8, o, "-subsample")) {
            const out = if (std.mem.eql(u8, o, "-zoom")) &zoom else &sub;
            const n = try readInts(it, argv, &k, out);
            if (n == 0) return it.fail("the \"{s}\" option requires one or two integer values", .{o});
            if (n == 1) out[1] = out[0];
            if (std.mem.eql(u8, o, "-zoom") and (zoom[0] <= 0 or zoom[1] <= 0)) return it.fail("value(s) for the -zoom option must be positive", .{});
        } else if (std.mem.eql(u8, o, "-shrink")) {
            shrink = true;
        } else if (std.mem.eql(u8, o, "-compositingrule")) {
            if (k + 1 >= argv.len) return it.fail("the \"-compositingrule\" option requires a value", .{});
            k += 1;
            const r = try it.str(argv[k]);
            if (std.mem.eql(u8, r, "overlay")) overlay = true else if (std.mem.eql(u8, r, "set")) overlay = false else return it.fail("bad compositing rule \"{s}\": must be overlay or set", .{r});
        } else return it.fail("unrecognized option \"{s}\": must be -compositingrule, -from, -shrink, -subsample, -to, or -zoom", .{o});
    }
    // The region of the source.
    var r: [4]i64 = .{ 0, 0, src.width, src.height };
    if (nfrom > 0) {
        r[0] = from[0];
        r[1] = from[1];
        if (nfrom > 2) {
            r[2] = from[2];
            r[3] = from[3];
        }
    }
    if (nfrom > 2) {
        if (r[0] > r[2]) std.mem.swap(i64, &r[0], &r[2]);
        if (r[1] > r[3]) std.mem.swap(i64, &r[1], &r[3]);
        if (r[2] > src.width or r[3] > src.height)
            return it.fail("coordinates for -from option extend outside source image", .{});
    }
    // An empty region copies no pixel and does not grow the photo, as in wish, also
    // for a corner of -from past the edge of the source. -shrink with
    // -to still gives the destination its size.
    const empty_from = r[0] >= r[2] or r[1] >= r[3];
    if (empty_from and !(shrink and nto > 0)) return Value.empty;
    if (empty_from) r = .{ 0, 0, 0, 0 };
    // The buffer: one pixel for each step of the subsample.
    const steps = [2]i64{ ceilDiv(r[2] - r[0], sub[0]), ceilDiv(r[3] - r[1], sub[1]) };
    const bw: usize = @intCast(steps[0]);
    const bh: usize = @intCast(steps[1]);
    const gpa = app.gpa;
    const buf = try gpa.alloc(u8, bw * bh * 4);
    defer gpa.free(buf);
    for (0..bh) |by| {
        const sy = axisAt(r[1], r[3], sub[1], @intCast(by));
        for (0..bw) |bx| {
            const sx = axisAt(r[0], r[2], sub[0], @intCast(bx));
            const o = (@as(usize, @intCast(sy)) * src.width + @as(usize, @intCast(sx))) * 4;
            @memcpy(buf[(by * bw + bx) * 4 ..][0..4], src.pixels[o..][0..4]);
        }
    }
    // The size of the copy, and the region of the destination.
    const cw = steps[0] * zoom[0];
    const ch = steps[1] * zoom[1];
    var d: [4]i64 = .{ 0, 0, 0, 0 };
    if (nto > 0) {
        d[0] = to[0];
        d[1] = to[1];
    }
    if (nto > 2) {
        d[2] = to[2];
        d[3] = to[3];
        if (d[0] > d[2]) std.mem.swap(i64, &d[0], &d[2]);
        if (d[1] > d[3]) std.mem.swap(i64, &d[1], &d[3]);
    } else {
        d[2] = d[0] + cw;
        d[3] = d[1] + ch;
    }
    // An empty region of -to does not grow the destination, and -shrink
    // still gives it the size x2 y2, as in wish.
    const empty_to = empty_from or d[0] == d[2] or d[1] == d[3];
    if (!empty_to) try growTo(app, dst, d[2], d[3]);
    if (shrink) {
        const w: u32 = if (dst.set_w > 0) dst.set_w else @intCast(std.math.clamp(d[2], 0, 8192));
        const h: u32 = if (dst.set_h > 0) dst.set_h else @intCast(std.math.clamp(d[3], 0, 8192));
        try dst.resize(pixelGpa(app), w, h);
    }
    if (cw > 0 and ch > 0 and !empty_to) {
        var y = @max(d[1], 0);
        const y_end = @min(d[3], @as(i64, dst.height));
        while (y < y_end) : (y += 1) {
            const by: usize = @intCast(@divFloor(@mod(y - d[1], ch), zoom[1]));
            var x = @max(d[0], 0);
            const x_end = @min(d[2], @as(i64, dst.width));
            while (x < x_end) : (x += 1) {
                const bx: usize = @intCast(@divFloor(@mod(x - d[0], cw), zoom[0]));
                putPx(dst, x, y, buf[(by * bw + bx) * 4 ..][0..4].*, overlay);
            }
        }
    }
    changed(app, dst);
    return Value.empty;
}

/// The count of steps of `step` pixels in `len` pixels: 0 for a step of 0.
fn ceilDiv(len: i64, step: i64) i64 {
    if (step == 0) return 0;
    const s = if (step < 0) -step else step;
    return @divFloor(len + s - 1, s);
}

/// The pixel of step `i` on an axis from `lo` to `hi`: from `lo` for a
/// positive step, and from the far edge for a negative one.
fn axisAt(lo: i64, hi: i64, step: i64, i: i64) i64 {
    if (step < 0) return hi - 1 + i * step;
    return lo + i * step;
}

/// Makes each pixel of `p` clear (`Tk_PhotoBlank`).
pub fn blank(app: *App, p: *Photo) void {
    @memset(p.pixels, 0);
    changed(app, p);
}

/// Sets the size of `p` (`Tk_PhotoSetSize`). The size 0 lets the photo
/// grow with each put.
pub fn setSize(app: *App, p: *Photo, w: u32, h: u32) !void {
    p.set_w = w;
    p.set_h = h;
    try p.resize(pixelGpa(app), if (w > 0) w else p.width, if (h > 0) h else p.height);
    changed(app, p);
}

/// Gives `p` the pixels `px`, `w` by `h`, from `pixelGpa`; `p` owns them.
/// The sizes that the script set go back to 0, so the photo has the size
/// of its pixels.
pub fn replacePixels(app: *App, p: *Photo, w: u32, h: u32, px: []u8, density: u8) void {
    pixelGpa(app).free(p.pixels);
    p.pixels = px;
    p.width = w;
    p.height = h;
    p.set_w = 0;
    p.set_h = 0;
    p.density = density;
    changed(app, p);
}

/// Grows `p` to at least `w` by `h` pixels (`Tk_PhotoExpand`).
pub fn expand(app: *App, p: *Photo, w: u32, h: u32) !void {
    try p.resize(pixelGpa(app), @max(w, p.width), @max(h, p.height));
    changed(app, p);
}

fn growTo(app: *App, p: *Photo, x2: i64, y2: i64) !void {
    const w: u32 = if (p.set_w > 0) p.set_w else @intCast(std.math.clamp(@max(x2, p.width), 0, 8192));
    const h: u32 = if (p.set_h > 0) p.set_h else @intCast(std.math.clamp(@max(y2, p.height), 0, 8192));
    try p.resize(pixelGpa(app), w, h);
}

fn setPx(p: *Photo, x: i64, y: i64, c: geom.Color) void {
    if (x < 0 or y < 0 or x >= p.width or y >= p.height) return;
    const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
    p.pixels[o..][0..4].* = .{ c.r, c.g, c.b, c.a };
}

/// `image create|delete|height|inuse|names|type|types|width`.
/// Adds a photo with the name `name` (from `app.gpa`) and the RGBA pixels
/// `px` (from `pixelGpa`), `w` by `h`, and its command. The photo owns
/// both. The name has no photo yet.
pub fn addPhoto(app: *App, name: []u8, w: u32, h: u32, px: []u8) !void {
    const gpa = app.gpa;
    const it = app.it;
    const reg = &app.images;
    try reg.list.ensureUnusedCapacity(gpa, 1);
    const cmd_name = try it.alloc().dupe(u8, key(name));
    const p = try gpa.create(Photo);
    reg.serials +%= 1;
    p.* = .{ .name = name, .serial = reg.serials, .width = w, .height = h, .pixels = px };
    reg.list.appendAssumeCapacity(p);
    it.register(cmd_name, cmdPhoto) catch |e| {
        _ = reg.list.pop();
        gpa.destroy(p);
        return e;
    };
    changed(app, p);
}

pub fn cmdImage(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("image option ?args?");
    const sub = try it.str(argv[1]);
    const a = it.alloc();
    const reg = &app.images;
    if (std.mem.eql(u8, sub, "create")) {
        if (argv.len < 3) return it.wrongArgs("image create type ?name? ?-option value ...?");
        const ty = try it.str(argv[2]);
        const is_bitmap = std.mem.eql(u8, ty, "bitmap");
        const is_icon = std.mem.eql(u8, ty, "icon");
        if (!std.mem.eql(u8, ty, "photo") and !is_bitmap and !is_icon) return it.fail("image type \"{s}\" doesn't exist", .{ty});
        var rest = argv[3..];
        var name: []const u8 = undefined;
        var buf: [32]u8 = undefined;
        if (rest.len > 0 and (try it.str(rest[0])).len > 0 and (try it.str(rest[0]))[0] != '-') {
            name = try it.str(rest[0]);
            rest = rest[1..];
        } else {
            while (true) {
                name = std.fmt.bufPrint(&buf, "image{d}", .{reg.next}) catch unreachable;
                reg.next += 1;
                if (reg.find(name) == null and it.findCommand(name) == null) break;
            }
        }
        const gpa = app.gpa;
        if (reg.find(name)) |old| {
            // A new image with the name of an old one replaces it.
            // The command map keys the command by the name of the old
            // photo, so the command goes before that name is freed.
            const i = reg.index(name).?;
            _ = it.commands.remove(key(old.name));
            it.epoch += 1;
            old.deinit(gpa, pixelGpa(app));
            gpa.destroy(old);
            _ = reg.list.orderedRemove(i);
        }
        const p = try gpa.create(Photo);
        reg.serials +%= 1;
        p.* = .{ .name = try gpa.dupe(u8, name), .serial = reg.serials };
        if (is_bitmap) p.bitmap = try gpa.create(Bitmap);
        if (is_bitmap) p.bitmap.?.* = .{};
        if (is_icon) {
            p.icon = try gpa.create(icon_mod.Icon);
            p.icon.?.* = .{};
        }
        (if (is_bitmap) configureBitmap(app, it, p, rest) else if (is_icon) icon_mod.configure(app, it, p, rest) else configurePhoto(app, it, p, rest)) catch |e| {
            p.deinit(gpa, pixelGpa(app));
            gpa.destroy(p);
            return e;
        };
        try reg.list.append(gpa, p);
        // The name is in the memory of the interpreter, as for a widget
        // (`widget.zig`): `image delete` frees `p.name`.
        try it.register(try it.alloc().dupe(u8, key(p.name)), if (is_bitmap) cmdBitmap else if (is_icon) icon_mod.cmd else cmdPhoto);
        return .{ .str = try a.dupe(u8, name) };
    }
    if (std.mem.eql(u8, sub, "delete")) {
        for (argv[2..]) |v| {
            const n = try it.str(v);
            @import("tkicons.zig").ensure(app, n);
            const i = reg.index(n) orelse return it.fail("image \"{s}\" doesn't exist", .{n});
            const p = reg.list.items[i];
            _ = it.commands.remove(key(p.name));
            it.epoch += 1;
            _ = reg.list.orderedRemove(i);
            p.deinit(app.gpa, pixelGpa(app));
            app.gpa.destroy(p);
            reg.generation +%= 1;
        }
        app.requestFrame();
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "names")) {
        // The Tk icons are in the list, as in wish.
        @import("tkicons.zig").ensureAll(app);
        if (argv.len != 2) return it.wrongArgs("image names");
        const items = try a.alloc(Value, reg.list.items.len);
        for (reg.list.items, items) |p, *s| s.* = .{ .str = try a.dupe(u8, p.name) };
        return ztcl.value.wrapList(a, items);
    }
    if (std.mem.eql(u8, sub, "types")) {
        if (argv.len != 2) return it.wrongArgs("image types");
        return .{ .str = "bitmap icon photo" };
    }
    const one = [_][]const u8{ "width", "height", "type", "inuse" };
    for (one) |o| if (std.mem.eql(u8, sub, o)) {
        if (argv.len != 3) return it.fail("wrong # args: should be \"image {s} name\"", .{o});
        const n = try it.str(argv[2]);
        @import("tkicons.zig").ensure(app, n);
        const p = reg.find(n) orelse return it.fail("image \"{s}\" doesn't exist", .{n});
        // The size in logical pixels, as a widget lays the image out.
        if (o[0] == 'w') return .{ .int = p.logicalWidth() };
        if (o[0] == 'h') return .{ .int = p.logicalHeight() };
        if (o[0] == 't') return .{ .str = if (p.bitmap != null) "bitmap" else if (p.icon != null) "icon" else "photo" };
        return .{ .int = 0 };
    };
    return it.fail("bad option \"{s}\": must be create, delete, height, inuse, names, type, types, or width", .{sub});
}
