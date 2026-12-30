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
const options = @import("options.zig");
const kinds = @import("kinds.zig");
const App = @import("app.zig").App;
const icon_mod = @import("icon.zig");
const Value = ztcl.Value;
const photo_list = @import("photo_list.zig");

pub const Photo = struct {
    name: []u8,
    /// The command of the image, which `rename` can move: its `ctx` is
    /// the photo, and its delete deletes the image, as the command token
    /// of an image of Tk.
    command: ?*ztcl.interp.Command = null,
    width: u32 = 0,
    height: u32 = 0,
    /// RGBA, rows from the top. Owned.
    pixels: []u8 = &.{},
    /// The sizes that the script set, or 0.
    set_w: u32 = 0,
    set_h: u32 = 0,
    file: []u8 = &.{},
    data: []u8 = &.{},
    /// `data` has the bytes of a byte array, and not a text: a text of a
    /// large picture costs more time than its pixels.
    data_binary: bool = false,
    /// The options -format and -palette, owned, and -gamma, which Tk keeps
    /// for the dither of a display with few colors: ztk keeps them for
    /// `cget` alone.
    format: []u8 = &.{},
    palette: []u8 = &.{},
    gamma: f64 = 1.0,
    /// The option -metadata of Tk 9: a dict, owned.
    metadata: []u8 = &.{},
    /// The kinds of -data, -format, and -metadata (`kinds.zig`): -data can
    /// be a byte array, and the others a list. Owned.
    data_kinds: []u8 = &.{},
    format_kinds: []u8 = &.{},
    metadata_kinds: []u8 = &.{},
    /// Counts up at each change of the pixels.
    version: u32 = 0,
    /// The size that the widgets of the image last asked for: `changed`
    /// measures them again only when the size differs (ztk#2438). A new
    /// photo has a size that no photo has, so an empty photo that replaces
    /// another one measures its widgets too.
    told_w: u32 = std.math.maxInt(u32),
    told_h: u32 = 0,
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
    /// An image of the type `test` or `oldtest` of the Tk test suite.
    tst: ?*TestImage = null,
    /// The count of the commands that run with this photo (`hold`), and
    /// whether the image was deleted: the last command then frees it.
    holds: u32 = 0,
    deleted: bool = false,

    /// Whether the image is a photo: not a bitmap and not an icon.
    pub fn isPhoto(p: *const Photo) bool {
        return p.bitmap == null and p.icon == null;
    }

    /// The width in logical pixels.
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
            if (b.bad) |m| gpa.free(m);
            gpa.destroy(b);
        }
        if (p.icon) |ic| {
            ic.deinit(gpa);
            gpa.destroy(ic);
        }
        if (p.tst) |t| {
            gpa.free(t.var_name);
            gpa.destroy(t);
        }
        gpa.free(p.name);
        pix.free(p.pixels);
        gpa.free(p.file);
        gpa.free(p.data);
        gpa.free(p.format);
        gpa.free(p.palette);
        gpa.free(p.metadata);
        gpa.free(p.data_kinds);
        gpa.free(p.format_kinds);
        gpa.free(p.metadata_kinds);
    }

    /// Keeps the text and the kinds of an option.
    fn keep(gpa: std.mem.Allocator, it: *ztcl.Interp, text: *[]u8, word: *[]u8, v: Value) !void {
        const t = try gpa.dupe(u8, try it.str(v));
        errdefer gpa.free(t);
        const k = try kinds.of(gpa, v);
        gpa.free(text.*);
        gpa.free(word.*);
        text.* = t;
        word.* = k;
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

/// Keeps `p` allocated until `release`, for a command that evaluates a
/// script: the read of a file runs `open`, where a trace of the script can
/// delete the image. Such an image is out of the list at once, and
/// `release` frees it.
fn hold(p: *Photo) void {
    p.holds += 1;
}

fn release(app: *App, p: *Photo) void {
    p.holds -= 1;
    if (p.deleted and p.holds == 0) destroy(app, p);
}

fn destroy(app: *App, p: *Photo) void {
    p.deinit(app.gpa, pixelGpa(app));
    app.gpa.destroy(p);
}

/// Takes the image at `i` out of the list, and frees it when no command
/// runs with it.
fn removeAt(app: *App, i: usize) void {
    canvasGoes(app, app.images.list.items[i]);
    const p = app.images.list.orderedRemove(i);
    p.deleted = true;
    if (p.holds == 0) destroy(app, p);
    app.images.generation +%= 1;
    paintAll(app);
}

/// Each toplevel paints again, so each widget that shows an image draws it.
fn paintAll(app: *App) void {
    var it = app.widgets.valueIterator();
    while (it.next()) |w| if (w.*.isToplevel() and w.*.alive()) {
        w.*.dirty.paint = true;
    };
}

/// Deletes the image `name` and its command. Gives false for no image.
fn deleteNamed(app: *App, it: *ztcl.Interp, name: []const u8) bool {
    const reg = &app.images;
    const p = reg.named(name) orelse return false;
    // A trace of the delete of the command can delete the image, and so
    // can a trace of the variable that the log of a test image sets.
    hold(p);
    defer release(app, p);
    if (!traceDelete(app, it, p)) return true;
    if (p.tst != null) for (0..canvasUsers(app, p.name)) |_| testLog(it, p, "free");
    testLog(it, p, "delete");
    // The command map keys the command by the name of the photo, so the
    // command goes before that name is freed.
    dropCommand(it, p);
    if (std.mem.indexOfScalar(*Photo, reg.list.items, p)) |i| removeAt(app, i);
    return true;
}

/// The options of a bitmap image, in the order of `bitmap_opts`.
pub const Bitmap = struct {
    opts: [6][]u8 = .{ &.{}, &.{}, &.{}, &.{}, &.{}, &.{} },
    /// A widget or an item shows the image: Tk has an instance of it.
    used: bool = false,
    /// The message of a color that is not valid, owned: the image shows
    /// nothing, and each instance gives the error in the background, as
    /// ImgBmapConfigureInstance of tkImgBmap.c does.
    bad: ?[]u8 = null,
};

/// A widget or an item starts to show the image `p`: for a bitmap with a
/// color that is not valid, the background error of its instance.
pub fn instance(app: *App, p: *Photo) void {
    const b = p.bitmap orelse return;
    b.used = true;
    if (b.bad != null) queueBad(app, p);
}

fn queueBad(app: *App, p: *Photo) void {
    const words = [_]Value{ .{ .str = "::ztk::priv::imageerror" }, .{ .str = p.name } };
    const script = ztcl.value.newList(app.it.alloc(), &words) catch return;
    const text = app.it.str(script) catch return;
    _ = app.loop.addIdle(text) catch {};
}

/// An image of the type `test` or `oldtest` of the Tk test suite, as its
/// tests use it: a blank image, 30 by 15 at first, whose command has the
/// subcommand `changed x y width height imageWidth imageHeight`. With
/// `-variable`, the image adds the events of its canvas items to that
/// global variable: `{NAME get}` when an item starts to show it, `{NAME
/// free}` when an item stops, `{NAME delete}` when the image goes, and
/// `{NAME display x y width height}` when an item draws a part of it
/// that is new or that changed.
pub const TestImage = struct {
    var_name: []u8 = &.{},
    old: bool = false,
    /// The part to draw again, in the pixels of the image, or null.
    pending: ?[4]i64 = null,
    /// The frame that drew `pending`: each item of that frame logs it,
    /// and a later frame drops it.
    pending_frame: ?u64 = null,
};

/// An item of a canvas starts (`get`) or stops (`free`) showing the
/// image `name`: the event of a test image.
pub fn testUse(app: *App, name: []const u8, comptime event: []const u8) void {
    if (name.len == 0) return;
    const p = app.images.find(name) orelse return;
    const t = p.tst orelse return;
    hold(p);
    defer release(app, p);
    testLog(app.it, p, event);
    if (comptime std.mem.eql(u8, event, "get")) addPending(t, .{ 0, 0, p.width, p.height });
}

fn addPending(t: *TestImage, r: [4]i64) void {
    if (t.pending_frame != null) {
        t.pending = null;
        t.pending_frame = null;
    }
    const old = t.pending orelse {
        t.pending = r;
        return;
    };
    const x0 = @min(old[0], r[0]);
    const y0 = @min(old[1], r[1]);
    const x1 = @max(old[0] + old[2], r[0] + r[2]);
    const y1 = @max(old[1] + old[3], r[1] + r[3]);
    t.pending = .{ x0, y0, x1 - x0, y1 - y0 };
}

/// The part of the test image `p` that changed and that the frame of the
/// app draws again, or null. A part that an earlier frame drew is gone.
pub fn testPending(app: *const App, p: *const Photo) ?[4]i64 {
    const t = p.tst orelse return null;
    const r = t.pending orelse return null;
    if (t.pending_frame) |f| if (f != app.frames) {
        t.pending = null;
        t.pending_frame = null;
        return null;
    };
    return r;
}

/// An item of a canvas draws the part `r` of the test image `p` in the
/// frame of the app.
pub fn testDisplay(app: *App, p: *const Photo, r: [4]i64) void {
    const t = p.tst orelse return;
    t.pending_frame = app.frames;
    const ev = std.fmt.allocPrint(app.it.alloc(), "display {d} {d} {d} {d}", .{ r[0], r[1], r[2], r[3] }) catch return;
    testLog(app.it, p, ev);
}

/// True when a widget, a part of a widget, or an element of a ttk style
/// has the image `name`: an option of a widget whose name ends in `image`,
/// an item of a canvas, an entry of a menu, an image in a text, an item
/// of a treeview, or `ttk::style element create`.
fn inUse(app: *App, name: []const u8) bool {
    if (@import("ttk/style.zig").usesImage(app, name)) return true;
    var wi = app.widgets.valueIterator();
    while (wi.next()) |wp| {
        const w = wp.*;
        if (!w.alive()) continue;
        for (w.class.specs, w.opts) |sp, slot| {
            if (!slot.set or !std.mem.endsWith(u8, sp.name, "image")) continue;
            if (if (w.class.ttk) listHas(app, slot.text, name) else std.mem.eql(u8, slot.text, name)) return true;
        }
        if (comptime @import("features.zig").on("canvas")) if (@import("canvas/canvas.zig").usesImage(w, name)) return true;
        if (@import("widgets/textembed.zig").usesImage(w, name)) return true;
        if (@import("widgets/menu.zig").usesImage(w, name)) return true;
        if (@import("ttk/treeview.zig").usesImage(w, name)) return true;
    }
    return false;
}

/// True when `text` names the image `name`: the text is the name, or it
/// is an image list of ttk, a base image and then pairs of a state and an
/// image.
pub fn listHas(app: *App, text: []const u8, name: []const u8) bool {
    if (text.len == 0) return false;
    if (std.mem.eql(u8, text, name)) return true;
    if (std.mem.indexOfAny(u8, text, " \t\n") == null) return false;
    const it = app.it;
    const words = it.list(.{ .str = it.alloc().dupe(u8, text) catch return false }) catch return false;
    for (words, 0..) |wd, i| {
        if (i > 0 and i % 2 != 0) continue;
        if (std.mem.eql(u8, it.str(wd) catch return false, name)) return true;
    }
    return false;
}

/// The items of each canvas that show `p` keep its size.
fn canvasGoes(app: *App, p: *const Photo) void {
    if (comptime @import("features.zig").on("canvas")) @import("canvas/canvas.zig").imageGoes(app, p);
}

/// The count of the canvas items that show the image `name`.
fn canvasUsers(app: *App, name: []const u8) usize {
    if (comptime !@import("features.zig").on("canvas")) return 0;
    return @import("canvas/canvas.zig").imageUsers(app, name);
}

/// The image types `test` and `oldtest` of the Tk test suite, on with
/// `::ztk::priv::testimages on` (tools/tktest.tcl), for each interpreter
/// of the process, as the test commands of Tk are in each interpreter
/// that loads Tk.
var test_types: bool = false;

/// True when the image types of the Tk test suite are on.
pub fn testTypesOn() bool {
    return test_types;
}

/// `::ztk::priv::testimages on|off`: the image types of the Tk test suite.
pub fn cmdTestImages(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::testimages on|off");
    const v = try it.str(argv[1]);
    test_types = @import("options.zig").parseBool(v) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{v});
    return Value.empty;
}

/// `::ztk::priv::photostringmatch data`: the match of the list format
/// of Tk 9, as `testphotostringmatch` of tkTest.c gives it: the width and
/// the height, or the error.
pub fn cmdPhotoStringMatch(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::photostringmatch imageData");
    const wh = (try photo_list.match(it, argv[1])) orelse return it.fail("", .{});
    return ztcl.value.newList(it.alloc(), &.{ .{ .int = wh[0] }, .{ .int = wh[1] } });
}

fn checkTestOptions(it: *ztcl.Interp, args: []const Value) ztcl.Error!void {
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        if (!std.mem.eql(u8, o, "-variable")) return it.fail("bad option name \"{s}\"", .{o});
        if (i + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{o});
    }
}

fn makeTest(app: *App, it: *ztcl.Interp, p: *Photo, old: bool, args: []const Value) !void {
    const gpa = app.gpa;
    const t = try gpa.create(TestImage);
    t.* = .{ .old = old };
    p.tst = t;
    // checkTestOptions let only `-variable VALUE` pairs through.
    var i: usize = 0;
    while (i + 1 < args.len) : (i += 2) {
        gpa.free(t.var_name);
        t.var_name = &.{};
        t.var_name = try gpa.dupe(u8, try it.str(args[i + 1]));
    }
    try resizeTest(app, p, 30, 15);
}

fn resizeTest(app: *App, p: *Photo, w: u32, h: u32) !void {
    const px = try pixelGpa(app).alloc(u8, @as(usize, w) * h * 4);
    @memset(px, 0);
    pixelGpa(app).free(p.pixels);
    p.pixels = px;
    p.width = w;
    p.height = h;
}

/// Adds `{NAME event}` to the `-variable` of a test image.
fn testLog(it: *ztcl.Interp, p: *const Photo, event: []const u8) void {
    const t = p.tst orelse return;
    if (t.var_name.len == 0) return;
    const a = it.alloc();
    const entry = std.fmt.allocPrint(a, "{s} {s}", .{ p.name, event }) catch return;
    const words = [_]Value{ .{ .str = "uplevel" }, .{ .str = "#0" }, ztcl.value.newList(a, &.{ .{ .str = "lappend" }, .{ .str = t.var_name }, .{ .str = entry } }) catch return };
    _ = it.callWords(&words) catch {};
}

/// A widget that shows an image lays it out again at a change of its size.
fn sizeChanged(app: *App) void {
    app.images.generation +%= 1;
    var iter = app.widgets.valueIterator();
    while (iter.next()) |w| if (w.*.alive()) {
        w.*.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    };
    app.requestFrame();
}

/// The command of a test image: `NAME changed x y width height imageWidth imageHeight`.
fn cmdTest(it: *ztcl.Interp, argv: []const Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    const p = commandPhoto(it, argv, cmd) orelse return it.fail("invalid command name \"{s}\"", .{try it.str(argv[0])});
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} option ?arg ...?\"", .{try it.str(argv[0])});
    const sub = try it.str(argv[1]);
    if (!std.mem.eql(u8, sub, "changed")) return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be changed", .{sub});
    if (argv.len != 8) return it.wrongArgs("changed x y width height imageWidth imageHeight");
    var nums: [6]i64 = undefined;
    for (argv[2..8], &nums) |v, *n| n.* = try it.int(v);
    const w: u32 = @intCast(std.math.clamp(nums[4], 0, 10000));
    const h: u32 = @intCast(std.math.clamp(nums[5], 0, 10000));
    const t = p.tst.?;
    if (w != p.width or h != p.height) {
        resizeTest(app, p, w, h) catch return error.OutOfMemory;
        sizeChanged(app);
        addPending(t, .{ 0, 0, w, h });
    } else {
        // The changed part, inside the image.
        const x0 = std.math.clamp(nums[0], 0, w);
        const y0 = std.math.clamp(nums[1], 0, h);
        const x1 = std.math.clamp(nums[0] + nums[2], 0, w);
        const y1 = std.math.clamp(nums[1] + nums[3], 0, h);
        if (x1 > x0 and y1 > y0) addPending(t, .{ x0, y0, x1 - x0, y1 - y0 });
    }
    changed(app, p);
    return Value.empty;
}

/// `::ztk::priv::imageerror name`: the background error of a bitmap image
/// with a color that is not valid, with the line of Tk in errorInfo.
pub fn cmdImageError(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 2) return Value.empty;
    const app = App.of(it);
    const name = try it.str(argv[1]);
    const p = app.images.find(name) orelse return Value.empty;
    const b = p.bitmap orelse return Value.empty;
    const msg = b.bad orelse return Value.empty;
    const info: Value = .{ .str = try std.fmt.allocPrint(it.alloc(), "{s}\n    (while configuring image \"{s}\")", .{ msg, name }) };
    const saved = try it.alloc().dupe(u8, msg);
    try it.setVar("::errorInfo", info);
    try it.setVar("::errorCode", .{ .str = "NONE" });
    _ = it.fail("{s}", .{saved}) catch {};
    it.last_info = info;
    it.err.code = .{ .str = "NONE" };
    app.finishedError();
    return Value.empty;
}

const bitmap_opts = [_][]const u8{ "-background", "-data", "-file", "-foreground", "-maskdata", "-maskfile" };

/// The defaults of `bitmap_opts`, as configSpecs of tkImgBmap.c.
const bitmap_defaults = [_][]const u8{ "", "", "", "#000000", "", "" };

fn bitmapRow(a: std.mem.Allocator, b: *const Bitmap, i: usize) ztcl.Error!Value {
    const row = [_]Value{ .{ .str = bitmap_opts[i] }, .{ .str = "" }, .{ .str = "" }, .{ .str = bitmap_defaults[i] }, .{ .str = try a.dupe(u8, b.opts[i]) } };
    return textRow(a, &row);
}

/// A row of `configure` as one text: Tk makes the rows of a bitmap, and
/// the rows of a photo but -data, -format, and -metadata, with the older
/// option table (Tk_ConfigureInfo), which gives text (ztk#2515).
fn textRow(a: std.mem.Allocator, row: []const Value) ztcl.Error!Value {
    return .{ .str = try ztcl.value.listToString(a, row) };
}

/// The bits of an XBM text: width, height, and one bit for each pixel,
/// rows from the top, the low bit first in each byte.
pub const Xbm = struct { w: u32, h: u32, bits: []const u8 };

pub fn parseXbm(a: std.mem.Allocator, text: []const u8) ?Xbm {
    return readXbm(a, text) catch null;
}

/// `X10` for a bitmap of shorts, as Tk tells it apart.
pub const XbmError = error{ Format, X10 };

/// The words of XBM text, as NextBitmapWord of tkImgBmap.c gives them:
/// apart by white space and commas, up to 100 bytes each.
const XbmWords = struct {
    t: []const u8,
    pos: usize = 0,

    fn next(w: *XbmWords) XbmError![]const u8 {
        while (w.pos < w.t.len and (std.ascii.isWhitespace(w.t[w.pos]) or w.t[w.pos] == ',')) w.pos += 1;
        const start = w.pos;
        while (w.pos < w.t.len and !std.ascii.isWhitespace(w.t[w.pos]) and w.t[w.pos] != ',' and w.t[w.pos] != 0) w.pos += 1;
        const word = w.t[start..w.pos];
        if (word.len == 0 or word.len > 100) return error.Format;
        return word;
    }
};

/// The number at the start of a word as `strtol(word, &end, 0)` reads
/// it, and the count of its bytes: 0 when there is none.
fn strtol(word: []const u8) struct { v: i64, len: usize } {
    var k: usize = 0;
    var neg = false;
    if (k < word.len and (word[k] == '-' or word[k] == '+')) {
        neg = word[k] == '-';
        k += 1;
    }
    var base: u8 = 10;
    if (k + 1 < word.len and word[k] == '0' and (word[k + 1] == 'x' or word[k + 1] == 'X') and k + 2 < word.len and std.ascii.isHex(word[k + 2])) {
        base = 16;
        k += 2;
    } else if (k < word.len and word[k] == '0') base = 8;
    const digits = k;
    var v: i64 = 0;
    while (k < word.len) : (k += 1) {
        const d = std.fmt.charToDigit(word[k], base) catch break;
        v = v *| base +| d;
    }
    if (k == digits) return .{ .v = 0, .len = 0 };
    return .{ .v = if (neg) -v else v, .len = k };
}

/// The bits of XBM text, as TkGetBitmapData of tkImgBmap.c reads them:
/// the words that end in `_width` and `_height` give the size, `char`
/// then `{` starts the data, and a `{` before `char` is an X10 bitmap.
pub fn readXbm(a: std.mem.Allocator, text: []const u8) XbmError!Xbm {
    var ws: XbmWords = .{ .t = text };
    var wd: i64 = 0;
    var ht: i64 = 0;
    while (true) {
        const word = try ws.next();
        if (std.mem.endsWith(u8, word, "_width") or std.mem.endsWith(u8, word, "_height") or std.mem.endsWith(u8, word, "_x_hot") or std.mem.endsWith(u8, word, "_y_hot")) {
            const n = try ws.next();
            const r = strtol(n);
            if (r.len == 0 or r.len != n.len) return error.Format;
            if (std.mem.endsWith(u8, word, "_width")) wd = r.v else if (std.mem.endsWith(u8, word, "_height")) ht = r.v;
        } else if (std.mem.eql(u8, word, "char")) {
            // The array starts at `{`. A first value written next to it,
            // as in `{0x05,`, is read as the first value.
            while (true) {
                const b = try ws.next();
                if (b[0] != '{') continue;
                if (b.len > 1) ws.pos -= b.len - 1;
                break;
            }
            break;
        } else if (std.mem.eql(u8, word, "{")) return error.X10;
    }
    if (wd <= 0 or ht <= 0 or wd > 4096 or ht > 4096) return error.Format;
    const w: u32 = @intCast(wd);
    const h: u32 = @intCast(ht);
    const n = (w + 7) / 8 * h;
    const bits = a.alloc(u8, n) catch return error.Format;
    for (bits) |*b| {
        const r = strtol(try ws.next());
        if (r.len == 0) return error.Format;
        b.* = @truncate(@as(u64, @bitCast(r.v)));
    }
    return .{ .w = w, .h = h, .bits = bits };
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
    var xbm: Xbm = .{ .w = 0, .h = 0, .bits = &.{} };
    const xbmFail = struct {
        fn of(i: *ztcl.Interp, e: XbmError) ztcl.Error {
            return switch (e) {
                error.Format => i.fail("format error in bitmap data", .{}),
                error.X10 => i.fail("format error in bitmap data; looks like it's an obsolete X10 bitmap file", .{}),
            };
        }
    }.of;
    if (src.len > 0) xbm = readXbm(a, src) catch |e| return xbmFail(it, e);
    var mask: ?Xbm = null;
    // ImgBmapConfigureModel of tkImgBmap.c: the check comes before the
    // read of the mask.
    if ((b.opts[4].len > 0 or b.opts[5].len > 0) and src.len == 0) return it.fail("{s}", .{if (it.tcl9()) "cannot have a mask without a bitmap" else "can't have mask without bitmap"});
    const mask_src = try bitmapText(it, b.opts[4], b.opts[5]);
    if (mask_src.len > 0) {
        mask = readXbm(a, mask_src) catch |e| return xbmFail(it, e);
        if (mask.?.w != xbm.w or mask.?.h != xbm.h) return it.fail("bitmap and mask have different sizes", .{});
    }
    // A bad color is no error of the configure: each instance gives it
    // in the background, and shows nothing (ImgBmapConfigureInstance).
    if (b.bad) |m| app.gpa.free(m);
    b.bad = null;
    if (b.opts[3].len > 0 and geom.Color.parseTk(b.opts[3]) == null) {
        var buf: [256]u8 = undefined;
        b.bad = try app.gpa.dupe(u8, @import("options.zig").colorMessage(&buf, b.opts[3]));
    } else if (b.opts[0].len > 0 and geom.Color.parseTk(b.opts[0]) == null) {
        var buf: [256]u8 = undefined;
        b.bad = try app.gpa.dupe(u8, @import("options.zig").colorMessage(&buf, b.opts[0]));
    }
    const fg = if (b.opts[3].len > 0) (geom.Color.parseTk(b.opts[3]) orelse geom.Color{ .r = 0, .g = 0, .b = 0 }) else geom.Color{ .r = 0, .g = 0, .b = 0 };
    const bg: ?geom.Color = if (b.opts[0].len > 0) geom.Color.parseTk(b.opts[0]) else null;
    const px = try pixelGpa(app).alloc(u8, @as(usize, xbm.w) * xbm.h * 4);
    for (0..xbm.h) |row| for (0..xbm.w) |col| {
        const o = (row * xbm.w + col) * 4;
        const on = xbmBit(xbm, col, row);
        const shown = if (mask) |m| xbmBit(m, col, row) else true;
        const c: ?geom.Color = if (!shown or b.bad != null) null else if (on) fg else bg;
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
    if (b.used and b.bad != null) queueBad(app, p);
}

/// The XBM text of -data, or of the file of -file when -data is empty.
pub fn bitmapText(it: *ztcl.Interp, data: []const u8, name: []const u8) ztcl.Error![]const u8 {
    if (data.len > 0) return data;
    if (name.len == 0) return "";
    // A copy: a script that the read runs can change the option of the
    // image that owns the name.
    const file = try it.alloc().dupe(u8, name);
    const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = file } };
    const v = it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words))) catch |e| {
        if (e != error.TclError) return e;
        // The message of TkGetBitmapData of tkImgBmap.c: the reason of
        // `open` after the name of the file.
        const msg = it.str(it.result) catch "";
        // A `~user` that does not exist fails in the translation of the
        // name: Tk then has the error ENOENT.
        const no_user = std.mem.startsWith(u8, msg, "user \"") and std.mem.endsWith(u8, msg, "doesn't exist");
        const why = if (no_user) "no such file or directory" else if (std.mem.lastIndexOf(u8, msg, "\": ")) |k| msg[k + 3 ..] else msg;
        return it.fail("couldn't read bitmap file \"{s}\": {s}", .{ file, why });
    };
    return binaryBytes(it, v);
}

/// The index in `bitmap_opts` of the option that `given` names in full or
/// by the start of one name.
fn bitmapOption(it: *ztcl.Interp, given: []const u8) ztcl.Error!usize {
    var found: ?usize = null;
    if (given.len > 1) for (bitmap_opts, 0..) |o, i| {
        if (std.mem.eql(u8, o, given)) return i;
        if (!std.mem.startsWith(u8, o, given)) continue;
        if (found != null) return it.fail("ambiguous option \"{s}\"", .{given});
        found = i;
    };
    return found orelse it.fail("unknown option \"{s}\"", .{given});
}

fn configureBitmap(app: *App, it: *ztcl.Interp, p: *Photo, args: []const Value) ztcl.Error!void {
    const b = p.bitmap.?;
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        const i = try bitmapOption(it, name);
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const v = try app.gpa.dupe(u8, try it.str(args[k + 1]));
        app.gpa.free(b.opts[i]);
        b.opts[i] = v;
    }
    try renderBitmap(app, it, p);
}

/// The command of one bitmap image: cget and configure.
fn cmdBitmap(it: *ztcl.Interp, argv: []const Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const name = try it.str(argv[0]);
    const p = commandPhoto(it, argv, cmd) orelse return it.fail("invalid command name \"{s}\"", .{name});
    hold(p);
    defer release(app, p);
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} option ?arg ...?\"", .{name});
    const given = try it.str(argv[1]);
    const a = it.alloc();
    const b = p.bitmap.?;
    // A unique prefix, as Tcl_GetIndexFromObj of ImgBmapCmd takes it.
    const sub = try pick(it, given, &.{ "cget", "configure" }, "option");
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} cget option\"", .{name});
        return .{ .str = try a.dupe(u8, b.opts[try bitmapOption(it, try it.str(argv[2]))]) };
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 2) {
            const items = try a.alloc(Value, bitmap_opts.len);
            for (items, 0..) |*slot, i| slot.* = try bitmapRow(a, b, i);
            return textRow(a, items);
        }
        if (argv.len == 3) return bitmapRow(a, b, try bitmapOption(it, try it.str(argv[2])));
        try configureBitmap(app, it, p, argv[2..]);
        return Value.empty;
    }
    unreachable;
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
    /// True after the first `image names` made the Tk icons.
    icons_listed: bool = false,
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
    /// An empty name gives null: an empty `-image` is no image, also when
    /// a script made an image with the name {} (`named` finds it).
    pub fn find(r: *const Registry, name: []const u8) ?*Photo {
        return if (name.len == 0) null else r.named(name);
    }

    fn named(r: *const Registry, name: []const u8) ?*Photo {
        for (r.list.items) |p| if (std.mem.eql(u8, key(p.name), key(name))) return p;
        return null;
    }
};

/// The key of the command of an image in the command table of ztcl,
/// which has no leading `::`: `::img::test` is the command `test` of the
/// namespace `img`.
pub fn key(name: []const u8) []const u8 {
    return std.mem.trimStart(u8, name, ":");
}

/// The word of `words` that `given` names in full or by a unique prefix,
/// with the messages of Tcl_GetIndexFromObj: "bad WHAT" or "ambiguous
/// WHAT", and the list of the words.
fn pick(it: *ztcl.Interp, given: []const u8, words: []const []const u8, what: []const u8) ztcl.Error![]const u8 {
    var found: ?[]const u8 = null;
    var n: usize = 0;
    for (words) |wd| {
        if (std.mem.eql(u8, wd, given)) return wd;
        if (std.mem.startsWith(u8, wd, given)) {
            n += 1;
            found = wd;
        }
    }
    if (n == 1 and given.len > 0) return found.?;
    var list: std.ArrayList(u8) = .empty;
    const a = it.alloc();
    for (words, 0..) |wd, i| {
        if (i > 0) try list.appendSlice(a, if (i + 1 == words.len) (if (words.len > 2) ", or " else " or ") else ", ");
        try list.appendSlice(a, wd);
    }
    const code = try std.fmt.allocPrint(a, "TCL LOOKUP INDEX {s}", .{what});
    return options.failCode(it, code, given, "{s} {s} \"{s}\": must be {s}", .{ if (n >= 2) "ambiguous" else "bad", what, given, list.items });
}

/// The photo of the command that runs, by its `ctx`, so that a command
/// that `rename` moved still finds its image.
pub fn commandPhoto(it: *ztcl.Interp, argv: []const Value, cmd: ?*ztcl.interp.Cmd) ?*Photo {
    const name = it.str(argv[0]) catch return null;
    const c: ?*ztcl.interp.Command = it.findCommand(name) orelse if (cmd) |site| site.resolved else null;
    if (c) |x| if (x.on_delete) |f| if (f == commandGone) if (x.ctx) |ctx| return @ptrCast(@alignCast(ctx));
    return App.of(it).images.find(name);
}

/// The name of a command for the image `name`: with no `::` at its start,
/// and each run of more than two colons as `::`, as the lookup of a command
/// reads it. The name of a picture inside another name can have such a run.
fn commandName(a: std.mem.Allocator, name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    for (key(name)) |c| {
        if (c == ':' and std.mem.endsWith(u8, out.items, "::")) continue;
        try out.append(a, c);
    }
    return out.toOwnedSlice(a);
}

/// Registers the command of `p` at its name.
fn addCommand(it: *ztcl.Interp, p: *Photo, f: ztcl.interp.NativeFn) !void {
    const k = try commandName(it.alloc(), p.name);
    try it.register(k, f);
    const c = it.findCommand(k).?;
    c.ctx = p;
    c.on_delete = commandGone;
    p.command = c;
}

/// Runs the traces of `trace add command NAME delete` of the image `p`,
/// before its delete, as Tk does. A trace can delete the image: false when
/// it is gone.
fn traceDelete(app: *App, it: *ztcl.Interp, p: *const Photo) bool {
    const c = p.command orelse return true;
    const serial = p.serial;
    ztcl.trace.commandEvent(it, c, c.name, "", 2) catch {};
    for (app.images.list.items) |q| if (q == p and q.serial == serial) return true;
    return false;
}

/// Deletes the command of `p`, at the name that `rename` gave it.
fn dropCommand(it: *ztcl.Interp, p: *Photo) void {
    const c = p.command orelse return;
    p.command = null;
    c.on_delete = null;
    c.ctx = null;
    if (it.commands.get(c.name)) |x| if (x == c) {
        _ = it.commands.remove(c.name);
        it.epoch += 1;
        return;
    };
    // `interp hide` moved the command to the table of hidden commands.
    var iter = it.hidden.iterator();
    while (iter.next()) |e| if (e.value_ptr.* == c) {
        _ = it.hidden.remove(e.key_ptr.*);
        break;
    };
    it.epoch += 1;
}

/// A script deleted the command of an image (`rename i {}`): the image
/// goes too, as ImgBmapCmdDeletedProc of Tk does.
pub fn commandGone(it: *ztcl.Interp, c: *ztcl.interp.Command) void {
    // A delete of an import key, such as `rename ::ns::i1 {}` after
    // `namespace import ::i1`, removes only that key: the image stays, as
    // in Tk (widget.zig commandGone has the same rule).
    if (c.imported) return;
    const p: *Photo = @ptrCast(@alignCast(c.ctx orelse return));
    c.ctx = null;
    p.command = null;
    const app = App.of(it);
    const i = std.mem.indexOfScalar(*Photo, app.images.list.items, p) orelse return;
    removeAt(app, i);
    app.requestFrame();
}

pub fn changed(app: *App, p: *Photo) void {
    p.version +%= 1;
    app.images.generation +%= 1;
    paintAll(app);
    // A widget that shows the image asks for its size again, as the
    // image-changed callback of a label does in Tk.
    // A change of the pixels alone, as in each frame of an animation,
    // measures nothing.
    if (p.width != p.told_w or p.height != p.told_h) {
        p.told_w = p.width;
        p.told_h = p.height;
        var all = app.widgets.valueIterator();
        while (all.next()) |w| if (w.*.alive() and showsImage(w.*, p)) {
            w.*.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        };
        canvasSized(app, p.name);
    }
    app.requestFrame();
}

/// The items of each canvas that show the image `name` get its size again.
fn canvasSized(app: *App, name: []const u8) void {
    if (comptime @import("features.zig").on("canvas")) @import("canvas/canvas.zig").imageSized(app, name);
}

/// True when `-image` of the widget names the photo `p`.
fn showsImage(w: *const @import("widget.zig").Widget, p: *const Photo) bool {
    const slot = options.maybe(w, "-image") orelse return false;
    if (!slot.set or slot.text.len == 0) return false;
    return std.mem.eql(u8, options.imageName(w, slot.text), p.name);
}

/// The options of `-format {svg -scale S ...}`, as Tk 9 has them. Another
/// format name gives the default options: the decoder finds the format
/// from the data.
/// An error for a -format that names no format of ztk, with the
/// messages of MatchFileFormat and MatchStringFormat of tkImgPhoto.c.
/// As there, a format matches when the text starts with its name.
fn checkFormat(it: *ztcl.Interp, format: []const u8, src: Source) ztcl.Error!void {
    if (format.len == 0) return;
    for ([_][]const u8{ "png", "gif", "ppm", "jpeg", "webp", "svg", "heif", "avif" }) |n| {
        if (std.ascii.startsWithIgnoreCase(format, n)) return;
    }
    return switch (src) {
        .file => it.fail("image file format \"{s}\" is not supported", .{format}),
        .data => it.fail("image format \"{s}\" is not supported", .{format}),
    };
}

/// The name of the format of the image in `bytes`, or null for bytes of
/// no format.
fn formatName(bytes: []const u8) ?[]const u8 {
    if (imagefile.gif.isGif(bytes)) return "gif";
    if (imagefile.gif.isPpm(bytes)) return "ppm";
    if (std.mem.startsWith(u8, bytes, "\x89PNG")) return "png";
    if (imagefile.svg.isSvg(bytes)) return "svg";
    if (imagefile.isJpeg(bytes)) return "jpeg";
    if (imagefile.isWebp(bytes)) return "webp";
    if (imagefile.isAvif(bytes)) return "avif";
    return null;
}

/// The error for bytes that no format reads.
fn unrecognized(it: *ztcl.Interp, src: Source) ztcl.Error {
    return switch (src) {
        .file => |name| it.fail("couldn't recognize data in image file \"{s}\"", .{name}),
        .data => it.fail("couldn't recognize image data", .{}),
    };
}

fn svgOptions(it: *ztcl.Interp, format: []const u8) ztcl.Error!imagefile.svg.Options {
    var o: imagefile.svg.Options = .{};
    const words = try it.list(.{ .str = format });
    if (words.len == 0 or !std.ascii.eqlIgnoreCase(try it.str(words[0]), "svg")) return o;
    // The messages of the option parse of tkImgSVGnano.c at core-9-1-0:
    // a word "svg" is skipped anywhere, and only one of the three scale
    // options may be given.
    const names = [_][]const u8{ "-dpi", "-scale", "-scaletoheight", "-scaletowidth" };
    var scale_seen = false;
    var k: usize = 1;
    while (k < words.len) : (k += 1) {
        const name = try it.str(words[k]);
        if (std.ascii.eqlIgnoreCase(name, "svg")) continue;
        const i = for (names, 0..) |n, j| {
            if (std.mem.eql(u8, n, name)) break j;
        } else return options.failCode(it, "TCL LOOKUP INDEX option", name, "bad option \"{s}\": must be -dpi, -scale, -scaletoheight, or -scaletowidth", .{name});
        if (k + 1 >= words.len) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} value\"", .{name});
        k += 1;
        if (i != 0) {
            if (scale_seen) return it.fail("only one of -scale, -scaletoheight, -scaletowidth may be given", .{});
            scale_seen = true;
        }
        const v = words[k];
        if (i < 2) {
            const num = v.asNumber() orelse return it.fail("expected floating-point number but got \"{s}\"", .{try it.str(v)});
            const x: f64 = if (num == .int) @floatFromInt(num.int) else num.double;
            if (!(x > 0)) return it.fail("{s} value must be positive", .{name});
            if (i == 0) o.dpi = @floatCast(x) else o.scale = @floatCast(x);
        } else {
            const n = try it.int(v);
            if (n < 1) return it.fail("{s} value must be positive", .{name});
            const side: u32 = @intCast(@min(n, imagefile.svg.max_side));
            if (i == 3) o.scale_to_width = side else o.scale_to_height = side;
        }
    }
    return o;
}

/// Adds the metadata of a GIF to -metadata of the photo, with the keys
/// and the values of FileReadGIF of tkImgGIF.c at core-9-1-0.
fn mergeMeta(it: *ztcl.Interp, p: *Photo, m: imagefile.gif.Meta) ztcl.Error!void {
    const a = it.alloc();
    var words: std.ArrayListUnmanaged(Value) = .empty;
    try words.appendSlice(a, &.{ .{ .str = "dict" }, .{ .str = "replace" }, .{ .str = try a.dupe(u8, p.metadata) } });
    if (m.comment) |c| try words.appendSlice(a, &.{ .{ .str = "comment" }, try ztcl.value.newBytes(a, c) });
    if (m.region) |r| try words.appendSlice(a, &.{ .{ .str = "update region" }, try ztcl.value.newList(a, &.{ .{ .int = r[0] }, .{ .int = r[1] }, .{ .int = r[2] }, .{ .int = r[3] } }) });
    if (m.control) {
        if (m.delay != 0) try words.appendSlice(a, &.{ .{ .str = "delay time" }, .{ .int = m.delay } });
        const names = [_][]const u8{ "", "do not dispose", "restore to background color", "restore to previous" };
        if (m.disposal >= 1 and m.disposal <= 3) try words.appendSlice(a, &.{ .{ .str = "disposal method" }, .{ .str = names[m.disposal] } });
        if (m.user) try words.appendSlice(a, &.{ .{ .str = "user interaction" }, .{ .int = 1 } });
    }
    // The pHYs chunk of a PNG, as ReadPNG of Tk 9 gives it: DPI for the
    // unit of the meter, and aspect when the two axes differ.
    if (m.phys) |ph| if (ph.x > 0 and ph.y > 0) {
        if (ph.unit == 1) try words.appendSlice(a, &.{ .{ .str = "DPI" }, .{ .double = @as(f64, @floatFromInt(ph.x)) * 0.0254 } });
        if (ph.x != ph.y) try words.appendSlice(a, &.{ .{ .str = "aspect" }, .{ .double = @as(f64, @floatFromInt(ph.y)) / @as(f64, @floatFromInt(ph.x)) } });
    };
    if (words.items.len == 3) return;
    const v = try it.evalWords(words.items);
    const gpa = App.of(it).gpa;
    try Photo.keep(gpa, it, &p.metadata, &p.metadata_kinds, v);
}

/// Where the bytes of an image come from, for the messages of Tk: a file
/// by its name, or data.
const Source = union(enum) { file: []const u8, data };

/// The frame of `-format {gif -index N}`, with the messages of the option
/// parse of FileReadGIF in tkImgGIF.c.
fn gifIndex(it: *ztcl.Interp, format: []const u8) ztcl.Error!u32 {
    const words = try it.list(.{ .str = format });
    if (words.len == 0 or !std.ascii.startsWithIgnoreCase(try it.str(words[0]), "gif")) return 0;
    var index: i64 = 0;
    var k: usize = 1;
    while (k < words.len) : (k += 1) {
        _ = try pick(it, try it.str(words[k]), &.{"-index"}, "option name");
        if (k + 1 >= words.len) return it.fail("no value given for \"{s}\" option", .{try it.str(words[k])});
        k += 1;
        index = try it.int(words[k]);
    }
    return if (index < 0) std.math.maxInt(u32) else @intCast(@min(index, std.math.maxInt(u32)));
}

/// The image of bytes, with the messages of Tk 8.6: those of
/// tkImgPPM.c for a PPM file, of tkImgGIF.c for a GIF, and else those
/// of MatchFileFormat and MatchStringFormat of tkImgPhoto.c.
fn decodeImage(app: *App, it: *ztcl.Interp, bytes: []const u8, format: []const u8, src: Source, meta: ?*imagefile.gif.Meta) ztcl.Error!@import("render/renderer.zig").Image {
    const gif = imagefile.gif;
    const svg_opts = try svgOptions(it, format);
    // Only the format of -format reads the bytes, as in Tk.
    if (format.len > 0) if (formatName(bytes)) |n| if (!std.ascii.startsWithIgnoreCase(format, n)) return unrecognized(it, src);
    if (meta) |m| m.phys = png.readPhys(bytes);
    if (bytes.len >= 10 and gif.isGif(bytes)) {
        const index = try gifIndex(it, format);
        // FileReadGIF names data "inline data".
        const name = switch (src) {
            .file => |n| n,
            .data => "inline data",
        };
        return gif.decodeGifMeta(pixelGpa(app), bytes, index, meta) catch |e| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            error.Header => it.fail("couldn't read GIF header from file \"{s}\"", .{name}),
            error.Size => it.fail("GIF image file \"{s}\" has dimension(s) <= 0", .{name}),
            error.Truncated => it.fail("GIF file truncated", .{}),
            error.ColorMap => it.fail("error reading color map", .{}),
            error.Premature => it.fail("premature end of image data for this index", .{}),
            error.NoData => it.fail("no image data for this index", .{}),
            error.ExtCode => it.fail("error reading extension function code in GIF image", .{}),
            error.Ext => it.fail("error reading extension in GIF image", .{}),
            error.Dims => it.fail("couldn't read left/top/width/height in GIF image", .{}),
            error.Malformed => it.fail("malformed image", .{}),
            error.TooLarge => it.fail("not enough free memory for image buffer", .{}),
        };
    }
    if (gif.ppmHeader(bytes)) |hd| return gif.decodePpm(pixelGpa(app), bytes) catch |e| switch (src) {
        .file => |name| switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            error.PpmSize => it.fail("PPM image file \"{s}\" has dimension(s) <= 0", .{name}),
            error.PpmMax => it.fail("PPM image file \"{s}\" has bad maximum intensity value {d}", .{ name, hd.max }),
            error.PpmShort => it.fail("error reading PPM image file \"{s}\": not enough data", .{name}),
            error.PpmLarge, error.NotPpm => it.fail("PPM image file \"{s}\" is too large", .{name}),
        },
        .data => switch (e) {
            error.OutOfMemory => error.OutOfMemory,
            error.PpmSize => it.fail("PPM image data has dimension(s) <= 0", .{}),
            error.PpmMax => it.fail("PPM image data has bad maximum intensity value {d}", .{hd.max}),
            error.PpmShort => it.fail("truncated PPM data", .{}),
            error.PpmLarge, error.NotPpm => it.fail("PPM image data is too large", .{}),
        },
    };
    return imagefile.decodeWith(pixelGpa(app), bytes, svg_opts) catch |e| {
        if (e == error.OutOfMemory) return error.OutOfMemory;
        if (e == error.Unfinalized) return it.fail("unfinalized data stream in PNG data", .{});
        return unrecognized(it, src);
    };
}

fn loadPng(app: *App, it: *ztcl.Interp, p: *Photo, bytes: []const u8, format: []const u8, src: Source, meta: ?*imagefile.gif.Meta) ztcl.Error!void {
    const img = try decodeImage(app, it, bytes, format, src, meta);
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
/// `P5` or `P6`, then white space: the start of a PPM file.
fn looksPpm(t: []const u8) bool {
    return t.len >= 3 and t[0] == 'P' and (t[1] == '5' or t[1] == '6') and std.ascii.isWhitespace(t[2]);
}

fn decodeData(app: *App, it: *ztcl.Interp, data: Value, format: []const u8) ztcl.Error!@import("render/renderer.zig").Image {
    return decodeImage(app, it, try dataBytes(it, data), format, .data, null);
}

/// The bytes of -data or of `put`: the text itself when it is PPM, as
/// StringMatchPPM of Tk reads the bytes of the string, else base64 text
/// or the bytes of a file as a binary string.
fn dataBytes(it: *ztcl.Interp, data: Value) ztcl.Error![]const u8 {
    const raw = try binaryBytes(it, data);
    if (imagefile.gif.ppmHeader(raw) != null) return raw;
    // A byte of 0x80 or more ends the base64 text, as its character does.
    return (try base64Lenient(it.alloc(), if (data == .bytes) raw else try it.str(data))) orelse raw;
}

/// The value of -data of `p`: a copy, since a script can set -data again.
fn heldData(it: *ztcl.Interp, p: *const Photo) ztcl.Error!Value {
    const a = it.alloc();
    const copy = try a.dupe(u8, p.data);
    return if (p.data_binary) ztcl.value.newBytes(a, copy) else .{ .str = copy };
}

/// The bytes of a binary string of Tcl: each character below 256 is one
/// byte. The string keeps the characters as UTF-8.
pub fn binaryBytes(it: *ztcl.Interp, v: Value) ztcl.Error![]const u8 {
    if (v == .bytes) return v.bytes.data;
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
    var file_set = false;
    var data_set = false;
    var format_set = false;
    while (k < args.len) : (k += 2) {
        const name = try photoOption(it, try it.str(args[k]));
        if (k + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        if (std.mem.eql(u8, name, "-data")) {
            const raw = args[k + 1] == .bytes;
            const data = try gpa.dupe(u8, if (raw) args[k + 1].bytes.data else try it.str(args[k + 1]));
            gpa.free(p.data);
            p.data = data;
            p.data_binary = raw;
            data_set = true;
            continue;
        }
        const v = try it.str(args[k + 1]);
        if (std.mem.eql(u8, name, "-file")) {
            gpa.free(p.file);
            p.file = try gpa.dupe(u8, v);
            file_set = true;
        } else if (std.mem.eql(u8, name, "-width") or std.mem.eql(u8, name, "-height")) {
            const n = std.fmt.parseInt(i64, std.mem.trim(u8, v, " "), 0) catch return options.notInt(it, v);
            const c: u32 = @intCast(std.math.clamp(n, 0, 8192));
            if (name[1] == 'w') p.set_w = c else p.set_h = c;
        } else if (std.mem.eql(u8, name, "-density")) {
            const n = std.fmt.parseInt(i64, std.mem.trim(u8, v, " "), 0) catch return options.notInt(it, v);
            if (n < 1 or n > 4) return it.fail("bad density \"{s}\": must be 1 to 4", .{v});
            p.density = @intCast(n);
        } else if (std.mem.eql(u8, name, "-format")) {
            // The decoder finds the format from the data; the options of
            // svg set the size of an SVG image.
            format_set = true;
            try Photo.keep(gpa, it, &p.format, &p.format_kinds, args[k + 1]);
        } else if (std.mem.eql(u8, name, "-gamma")) {
            const g = std.fmt.parseFloat(f64, std.mem.trim(u8, v, " ")) catch return it.fail("expected floating-point number but got \"{s}\"", .{v});
            // A gamma that is not positive is 1, as in Tk.
            p.gamma = if (g <= 0) 1 else g;
        } else if (std.mem.eql(u8, name, "-palette")) {
            gpa.free(p.palette);
            p.palette = try gpa.dupe(u8, v);
        } else if (std.mem.eql(u8, name, "-metadata")) {
            try checkMetadata(it, args[k + 1]);
            try Photo.keep(gpa, it, &p.metadata, &p.metadata_kinds, args[k + 1]);
        } else unreachable;
    }
    // The -format of an earlier call applies too.
    const format = p.format;
    // The options of an svg format are checked also with no data.
    if (format_set) _ = try svgOptions(it, format);
    const tcl9 = it.tcl9();
    // As runs of wish 8.6 and 9.1 give it: a change of -file, -data, or
    // -format reads the file, or the data when the photo has no file. An
    // empty name reads no file (wm.test iconphoto-1.5.2), and empty data
    // keeps the pixels.
    const load: enum { none, file, data } = if (p.file.len > 0)
        (if (file_set or format_set) .file else .none)
    else if (p.data.len > 0 and (file_set or data_set or format_set)) .data else .none;
    // The metadata of a GIF that Tk 9 adds to -metadata.
    var meta: imagefile.gif.Meta = .{};
    defer if (meta.comment) |c| pixelGpa(app).free(c);
    if (tcl9 and load == .file and photo_list.isDefault(format)) return it.fail("-file option isn't supported for default images", .{});
    if (load != .none and !(tcl9 and load == .data)) try checkFormat(it, format, if (load == .file) .{ .file = p.file } else .data);
    switch (load) {
        .none => {},
        .data => if (tcl9) {
            // Tk 9: the formats of files, then the list format.
            const img = try stringImage9(app, it, try heldData(it, p), format, &meta);
            pixelGpa(app).free(p.pixels);
            p.pixels = img.pixels;
            p.width = img.width;
            p.height = img.height;
        } else {
            // -data is base64 text, or the bytes of the file as a binary
            // string, as in Tk 8.6.
            try loadPng(app, it, p, try dataBytes(it, try heldData(it, p)), format, .data, null);
        },
        .file => {
            // The file comes through `open`, so the file capability and
            // --root of the program apply, as for any file of the script.
            // A copy of the name: a trace on `open` can configure -file.
            const file = try it.alloc().dupe(u8, p.file);
            const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = file } };
            const v = try it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
            try loadPng(app, it, p, try binaryBytes(it, v), format, .{ .file = file }, if (tcl9) &meta else null);
        },
    }
    if (tcl9 and load != .none) try mergeMeta(it, p, meta);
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

/// The options of a photo in the order of `configure`: -data and -format
/// first, then the table of ImgPhotoConfigureModel of tkImgPhoto.c, then -density of ztk.
const photo_names = [_][]const u8{ "-data", "-format", "-file", "-gamma", "-height", "-palette", "-width", "-density" };

/// The options of Tcl 9 mode: Tk 9 adds -metadata.
const photo_names9 = [_][]const u8{ "-data", "-format", "-file", "-gamma", "-height", "-metadata", "-palette", "-width", "-density" };

fn photoNames(it: *const ztcl.Interp) []const []const u8 {
    return if (it.tcl9()) &photo_names9 else &photo_names;
}

/// The value of -metadata must be a dict (ImgPhotoConfigureModel of
/// tkImgPhoto.c at core-9-1-0).
fn checkMetadata(it: *ztcl.Interp, v: Value) ztcl.Error!void {
    const words = it.list(v) catch return it.fail("value for \"-metadata\" not a dict", .{});
    if (words.len % 2 != 0) return it.fail("value for \"-metadata\" not a dict", .{});
}

/// The full name of a photo option from a unique prefix, as
/// Tk_ConfigureWidget takes it, with Tk's message for a name it does not
/// know. -data and -format win a prefix, as the first scan of
/// ImgPhotoConfigureModel gives them.
fn photoOption(it: *ztcl.Interp, given: []const u8) ztcl.Error![]const u8 {
    for (photoNames(it)) |n| if (std.mem.eql(u8, n, given)) return n;
    if (given.len > 1) for (photoNames(it)) |n| if (std.mem.startsWith(u8, n, given)) return n;
    return it.fail("unknown option \"{s}\"", .{given});
}

/// The line of `configure` for one option: the name, two empty names of
/// the database, the default, and the value.
fn photoInfo(it: *ztcl.Interp, p: *Photo, name: []const u8) ztcl.Error!Value {
    const a = it.alloc();
    const def: []const u8 = if (std.mem.eql(u8, name, "-gamma")) "1" else if (std.mem.eql(u8, name, "-width") or std.mem.eql(u8, name, "-height")) "0" else if (std.mem.eql(u8, name, "-density")) "1" else "";
    const row = [_]Value{ .{ .str = name }, Value.empty, Value.empty, .{ .str = def }, try photoCget(it, p, name) };
    // -data, -format, and -metadata are not in the older table.
    for ([_][]const u8{ "-data", "-format", "-metadata" }) |n| if (std.mem.eql(u8, n, name)) {
        const kept = if (n[1] == 'd') p.data else if (n[1] == 'f') p.format else p.metadata;
        if (kept.len > 0) return ztcl.value.newList(a, &row);
    };
    return textRow(a, &row);
}

fn photoCget(it: *ztcl.Interp, p: *Photo, given: []const u8) ztcl.Error!Value {
    const a = it.alloc();
    const name = try photoOption(it, given);
    if (std.mem.eql(u8, name, "-file")) return .{ .str = try a.dupe(u8, p.file) };
    if (std.mem.eql(u8, name, "-data")) return heldData(it, p);
    if (std.mem.eql(u8, name, "-width")) return .{ .str = try std.fmt.allocPrint(a, "{d}", .{p.set_w}) };
    if (std.mem.eql(u8, name, "-height")) return .{ .str = try std.fmt.allocPrint(a, "{d}", .{p.set_h}) };
    if (std.mem.eql(u8, name, "-density")) return .{ .int = p.density };
    if (std.mem.eql(u8, name, "-format")) return blk: {
        const text = try a.dupe(u8, p.format);
        // The reader of Tk 9.1 makes a list of the format of an image with
        // data or a file (ztk#2515).
        break :blk if (it.tcl9() and (p.data.len > 0 or p.file.len > 0)) kinds.restoreList(it, text, p.format_kinds) else kinds.restore(it, text, p.format_kinds);
    };
    if (std.mem.eql(u8, name, "-palette")) return .{ .str = try a.dupe(u8, p.palette) };
    if (std.mem.eql(u8, name, "-metadata")) return kinds.restoreList(it, try a.dupe(u8, p.metadata), p.metadata_kinds);
    if (std.mem.eql(u8, name, "-gamma")) {
        // Tcl_PrintDouble: a whole number keeps its ".0".
        if (p.gamma == @trunc(p.gamma) and @abs(p.gamma) < 1e15) return .{ .str = try std.fmt.allocPrint(a, "{d}.0", .{p.gamma}) };
        return .{ .str = try (Value{ .double = p.gamma }).toStr(a) };
    }
    unreachable;
}

/// The command of one photo image.
fn cmdPhoto(it: *ztcl.Interp, argv: []const Value, cmd: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const name = try it.str(argv[0]);
    const p = commandPhoto(it, argv, cmd) orelse return it.fail("invalid command name \"{s}\"", .{name});
    hold(p);
    defer release(app, p);
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} option ?arg ...?\"", .{name});
    const sub = try pick(it, try it.str(argv[1]), &.{ "blank", "cget", "configure", "copy", "data", "get", "put", "read", "redither", "transparency", "write" }, "option");
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "redither")) {
        // ztk draws in full color: there is no dither to make again.
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} redither\"", .{name});
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "transparency") and it.tcl9()) return transparency9(app, it, p, name, argv);
    if (std.mem.eql(u8, sub, "put")) return putPhoto(app, it, p, name, argv);
    if (std.mem.eql(u8, sub, "transparency")) {
        if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transparency option ?arg ...?\"", .{name});
        const op = try pick(it, try it.str(argv[2]), &.{ "get", "set" }, "option");
        const set = op[0] == 's';
        if (argv.len != @as(usize, if (set) 6 else 5)) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transparency {s}\"", .{ name, if (set) "set x y boolean" else "get x y" });
        const x = try it.int(argv[3]);
        const y = try it.int(argv[4]);
        const on = if (set) (options.parseBool(try it.str(argv[5])) orelse return it.fail("expected boolean value but got \"{s}\"", .{try it.str(argv[5])})) else false;
        if (x < 0 or y < 0 or x >= p.width or y >= p.height) return it.fail("{s} transparency {s}: coordinates out of range", .{ name, op });
        const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
        if (!set) return .{ .int = @intFromBool(p.pixels[o + 3] == 0) };
        p.pixels[o + 3] = if (on) 0 else 255;
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "read")) {
        // `read file ?-format f? ?-from x1 y1 ?x2 y2?? ?-to x y? ?-shrink?`:
        // the region of the file goes at -to, and the photo grows to hold
        // it, or takes its size with -shrink (PHOTO_READ of tkImgPhoto.c).
        const wrong = "wrong # args: should be \"{s} read fileName ?-option value ...?\"";
        const allowed: []const []const u8 = if (it.tcl9()) &.{ "-format", "-from", "-metadata", "-shrink", "-to" } else &.{ "-format", "-from", "-shrink", "-to" };
        var file: ?Value = null;
        var to: [4]i64 = .{ 0, 0, 0, 0 };
        var from: [4]i64 = .{ 0, 0, 0, 0 };
        var nfrom: usize = 0;
        var shrink = false;
        var format: []const u8 = "";
        var k: usize = 2;
        while (k < argv.len) : (k += 1) {
            const o = (try subWord(it, try it.str(argv[k]), allowed, file != null)) orelse {
                if (file != null) return it.failCode("TCL WRONGARGS", wrong, .{name});
                file = argv[k];
                continue;
            };
            if (std.mem.eql(u8, o, "-to")) {
                _ = try subRegion(it, argv, &k, o, &to);
            } else if (std.mem.eql(u8, o, "-from")) {
                nfrom = try subRegion(it, argv, &k, o, &from);
            } else if (std.mem.eql(u8, o, "-shrink")) {
                shrink = true;
            } else {
                if (k + 1 >= argv.len) return it.fail("the \"{s}\" option requires a value", .{o});
                k += 1;
                if (std.mem.eql(u8, o, "-format")) format = try it.str(argv[k]);
            }
        }
        const path = file orelse return it.failCode("TCL WRONGARGS", wrong, .{name});
        if (it.tcl9() and photo_list.isDefault(format)) return it.fail("-file option isn't supported for default images", .{});
        try checkFormat(it, format, .{ .file = try it.str(path) });
        const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, path };
        const bytes = try binaryBytes(it, try it.eval(try it.str(try ztcl.value.newList(a, &words))));
        const img = try decodeImage(app, it, bytes, format, .{ .file = try it.str(path) }, null);
        defer pixelGpa(app).free(img.pixels);
        const iw: i64 = img.width;
        const ih: i64 = img.height;
        if (from[0] > iw or from[1] > ih or from[2] > iw or from[3] > ih) return it.fail("coordinates for -from option extend outside source image", .{});
        if (nfrom < 3) {
            from[2] = iw;
            from[3] = ih;
        }
        const rw = from[2] - from[0];
        const rh = from[3] - from[1];
        // An empty region changes nothing, also with -shrink, as in wish.
        if (rw == 0 or rh == 0) return Value.empty;
        try growFor(app, it, p, to[0] +| rw, to[1] +| rh, img.width, img.height);
        if (shrink) try shrinkTo(app, p, to[0] +| rw, to[1] +| rh);
        var yy: i64 = 0;
        while (yy < rh) : (yy += 1) {
            var xx: i64 = 0;
            while (xx < rw) : (xx += 1) {
                const o: usize = @intCast(((from[1] + yy) * iw + from[0] + xx) * 4);
                const px = img.pixels[o..][0..4];
                setPx(p, to[0] +| xx, to[1] +| yy, .{ .r = px[0], .g = px[1], .b = px[2], .a = px[3] });
            }
        }
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "blank")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} blank\"", .{name});
        @memset(p.pixels, 0);
        changed(app, p);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} cget option\"", .{name});
        return photoCget(it, p, try it.str(argv[2]));
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 2) {
            // The 7 options of Tk; -density of ztk answers alone.
            const names = photoNames(it);
            var out: [8]Value = undefined;
            const n_out = names.len - 1;
            for (out[0..n_out], names[0..n_out]) |*o, n| o.* = try photoInfo(it, p, n);
            return ztcl.value.newList(a, out[0..n_out]);
        }
        if (argv.len == 3) return photoInfo(it, p, try photoOption(it, try it.str(argv[2])));
        try configurePhoto(app, it, p, argv[2..]);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "data")) return @import("photo_export.zig").data(it, p, name, argv[2..]);
    if (std.mem.eql(u8, sub, "write")) return @import("photo_export.zig").write(it, p, name, argv[2..]);
    if (std.mem.eql(u8, sub, "get") and it.tcl9()) return get9(it, p, name, argv);
    if (std.mem.eql(u8, sub, "get")) {
        if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} get x y\"", .{name});
        const x = try it.int(argv[2]);
        const y = try it.int(argv[3]);
        if (x < 0 or y < 0 or x >= p.width or y >= p.height) return it.fail("{s} get: coordinates out of range", .{name});
        const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
        return ztcl.value.newList(a, &.{ .{ .int = p.pixels[o] }, .{ .int = p.pixels[o + 1] }, .{ .int = p.pixels[o + 2] } });
    }
    if (std.mem.eql(u8, sub, "copy")) return copyPhoto(app, it, p, argv);
    unreachable;
}

/// The options of the subcommands of a photo in Tk 9 (optionNames of
/// generic/tkImgPhoto.c at core-9-1-0). Tk 8.6 has the same names with
/// no -alpha, -metadata, and -withalpha, which make no start ambiguous.
const sub_options9 = [_][]const u8{ "-alpha", "-background", "-compositingrule", "-format", "-from", "-grayscale", "-metadata", "-shrink", "-subsample", "-to", "-withalpha", "-zoom" };

/// The option that `word` names in full or by a unique start,
/// as ParseSubcommandOptions of tkImgPhoto.c finds it, if `allowed` has
/// it.
fn subOption(word: []const u8, allowed: []const []const u8) ?[]const u8 {
    var hit: ?[]const u8 = null;
    for (sub_options9) |n| if (std.mem.startsWith(u8, n, word)) {
        if (hit != null) return null;
        hit = n;
    };
    const h = hit orelse return null;
    for (allowed) |a| if (std.mem.eql(u8, a, h)) return h;
    return null;
}

/// The message of ParseSubcommandOptions for an option that the
/// subcommand does not take.
fn badSubOption(it: *ztcl.Interp, word: []const u8, allowed: []const []const u8) ztcl.Error {
    var msg: std.ArrayListUnmanaged(u8) = .empty;
    const a = it.alloc();
    try msg.print(a, "unrecognized option \"{s}\": must be ", .{word});
    for (allowed, 0..) |n, i| {
        if (i > 0) try msg.appendSlice(a, if (i + 1 == allowed.len) ", or " else ", ");
        try msg.appendSlice(a, n);
    }
    return it.fail("{s}", .{msg.items});
}

/// The image of the data of `put` or `-data` in Tk 9, as
/// MatchStringFormat of tkImgPhoto.c finds its format: the format of
/// `-format`, else the formats of files, then the list format
/// (photo_list.zig). The caller frees the pixels with `pixelGpa`.
fn stringImage9(app: *App, it: *ztcl.Interp, data: Value, format: []const u8, meta: ?*imagefile.gif.Meta) ztcl.Error!@import("render/renderer.zig").Image {
    if (format.len == 0 or photo_list.isDefault(format)) {
        if (format.len > 0) return listImage(app, it, data, format);
        const bytes = try dataBytes(it, data);
        // Data that a format of files knows by its start keeps the error
        // of its reader.
        const known = imagefile.gif.isGif(bytes) or imagefile.gif.ppmHeader(bytes) != null or std.mem.startsWith(u8, bytes, "\x89PNG");
        if (known) return decodeImage(app, it, bytes, "", .data, meta);
        if (decodeImage(app, it, bytes, "", .data, meta)) |img| return img else |e| if (e != error.TclError) return e;
        return listImage(app, it, data, null);
    }
    try checkFormat(it, format, .data);
    return decodeImage(app, it, try dataBytes(it, data), format, .data, meta);
}

fn listImage(app: *App, it: *ztcl.Interp, data: Value, format: ?[]const u8) ztcl.Error!@import("render/renderer.zig").Image {
    _ = (try photo_list.match(it, data)) orelse return it.fail("couldn't recognize image data", .{});
    const r = try photo_list.read(it, pixelGpa(app), data, format);
    return .{ .width = r.width, .height = r.height, .pixels = r.pixels };
}

/// The option that `word` names, or null for a word that is the name of
/// the image or the file. A word with '-' that names no option is that
/// name when `named` is false, as in Tk.
fn subWord(it: *ztcl.Interp, word: []const u8, allowed: []const []const u8, named: bool) ztcl.Error!?[]const u8 {
    if (word.len == 0 or word[0] != '-') return null;
    if (subOption(word, allowed)) |o| return o;
    if (named or word.len == 1) return badSubOption(it, word, allowed);
    return null;
}

/// The integers after the option at `argv[k]`, at most `out.len`: each
/// word that starts with a digit, or with '-' and a digit, must be an
/// integer of 32 bits, as the `int` of Tcl: a larger one is an error, and
/// one from 2,147,483,648 to 4,294,967,295 gives the negative number with
/// the same bits. Gives the count and moves `k` to the last integer.
fn subInts(it: *ztcl.Interp, argv: []const Value, k: *usize, out: []i64) ztcl.Error!usize {
    var n: usize = 0;
    while (n < out.len and k.* + 1 < argv.len) : (n += 1) {
        const t = try it.str(argv[k.* + 1]);
        const digit = t.len > 0 and (std.ascii.isDigit(t[0]) or (t[0] == '-' and t.len > 1 and std.ascii.isDigit(t[1])));
        if (!digit) break;
        const v = it.int(argv[k.* + 1]) catch |e| {
            // Digits past 64 bits are an integer too, but too large.
            _ = std.fmt.parseInt(i64, t, 0) catch |p| if (p == error.Overflow) return options.overflow(it);
            return e;
        };
        if (v < std.math.minInt(i32) or v > std.math.maxInt(u32)) return options.overflow(it);
        out[n] = @as(i32, @truncate(v));
        k.* += 1;
    }
    return n;
}

/// The values of -from or -to at `argv[k]` in `out`, with x2 below x1 as
/// a corner too. One value is x1 x1, and three values are x1 y1 x2 x2.
/// Gives the count of the values.
fn subRegion(it: *ztcl.Interp, argv: []const Value, k: *usize, opt: []const u8, out: *[4]i64) ztcl.Error!usize {
    const n = try subInts(it, argv, k, out);
    if (n == 0) return it.fail("the \"{s}\" option requires one to four integer values", .{opt});
    for (out[0..n]) |v| if (v < 0) return it.fail("value(s) for the {s} option must be non-negative", .{opt});
    if (n == 1) out[1] = out[0];
    if (n == 3) out[3] = out[2];
    if (n > 2) {
        if (out[0] > out[2]) std.mem.swap(i64, &out[0], &out[2]);
        if (out[1] > out[3]) std.mem.swap(i64, &out[1], &out[3]);
    }
    return n;
}

/// `PHOTO put data ?-format f? ?-metadata m? ?-to x1 y1 ?x2 y2??`: the
/// data goes at -to, and repeats to fill a region of 4 values. Its pixels
/// replace those of the photo. An error in the data changes no pixel.
fn putPhoto(app: *App, it: *ztcl.Interp, p: *Photo, name: []const u8, argv: []const Value) ztcl.Error!Value {
    const tcl9 = it.tcl9();
    const allowed: []const []const u8 = if (tcl9) &.{ "-format", "-metadata", "-to" } else &.{ "-format", "-to" };
    const wrong = "wrong # args: should be \"{s} put data ?-option value ...?\"";
    var to: [4]i64 = .{ 0, 0, 0, 0 };
    var nto: usize = 0;
    var format: ?[]const u8 = null;
    var data: ?Value = null;
    var k: usize = 2;
    while (k < argv.len) : (k += 1) {
        const word = try it.str(argv[k]);
        const opt = (try subWord(it, word, allowed, data != null)) orelse {
            if (data != null) return it.failCode("TCL WRONGARGS", wrong, .{name});
            data = argv[k];
            continue;
        };
        if (opt[1] == 't') {
            nto = try subRegion(it, argv, &k, opt, &to);
            continue;
        }
        if (k + 1 >= argv.len) return it.fail("the \"{s}\" option requires a value", .{opt});
        k += 1;
        if (opt[1] == 'f') format = try it.str(argv[k]);
    }
    const src = data orelse return it.failCode("TCL WRONGARGS", wrong, .{name});
    if (format) |f| if (f.len == 0) return it.fail("image format \"\" is not supported", .{});
    const img = if (tcl9) try stringImage9(app, it, src, format orelse "", null) else try stringImage8(app, it, src, format);
    defer pixelGpa(app).free(img.pixels);
    if (img.width == 0 or img.height == 0) return Value.empty;
    if (pastFixed(p, to[0], to[1])) {
        changed(app, p);
        return Value.empty;
    }
    if (nto < 3) {
        to[2] = to[0] +| img.width;
        to[3] = to[1] +| img.height;
        try growFor(app, it, p, to[2], to[3], img.width, img.height);
    } else {
        if (to[0] == to[2] or to[1] == to[3]) return Value.empty;
        try growTo(app, p, to[2], to[3]);
    }
    // The photo has its size, so the region ends at its edge.
    to[2] = @min(to[2], p.width);
    to[3] = @min(to[3], p.height);
    const w = @max(to[2] - to[0], 0);
    const h = @max(to[3] - to[1], 0);
    if (w == 0 or h == 0) {
        changed(app, p);
        return Value.empty;
    }
    const b: Block = .{ .pixels = img.pixels.ptr, .width = @intCast(img.width), .height = @intCast(img.height), .pitch = @intCast(img.width * 4), .pixel_size = 4, .offset = .{ 0, 1, 2, 3 } };
    putBlock(app, p, b, @intCast(to[0]), @intCast(to[1]), @intCast(w), @intCast(h), false) catch return error.OutOfMemory;
    return Value.empty;
}

/// The image of the data of `put` in Tk 8.6: image data as base64 text
/// or bytes, or a list of rows of colors. The caller frees the pixels
/// with `pixelGpa`.
fn stringImage8(app: *App, it: *ztcl.Interp, src: Value, format: ?[]const u8) ztcl.Error!@import("render/renderer.zig").Image {
    if (src == .bytes and imagefile.gif.ppmHeader(src.bytes.data) != null) return decodeData(app, it, src, format orelse "");
    const text = try it.str(src);
    const as_list = it.list(src) catch null;
    if (format != null or as_list == null or !colorRows(it, as_list.?)) {
        if (decodeData(app, it, src, format orelse "")) |img| return img else |e| {
            // Data that no format reads is a list of colors: `put
            // {{blahgle}}` gives the error of the color. Text that starts
            // as a PPM header keeps the error of the PPM reader
            // (imgPPM.test, 4.1 and 5.x).
            if (e != error.TclError or format != null or looksPpm(text)) return e;
        }
    }
    const rows = try it.list(src);
    const n0 = if (rows.len > 0) (try it.list(rows[0])).len else 0;
    // wish 8.6 has no message for a first row with no color.
    if (rows.len > 0 and n0 == 0) return it.fail("", .{});
    for (rows) |row| if ((try it.list(row)).len != n0) return it.fail("all elements of color list must have the same number of elements", .{});
    const px = try pixelGpa(app).alloc(u8, rows.len * n0 * 4);
    errdefer pixelGpa(app).free(px);
    for (rows, 0..) |row, y| for (try it.list(row), 0..) |cv, x| {
        const t = try it.str(cv);
        const c = geom.Color.parseTk(t) orelse return it.fail("can't parse color \"{s}\"", .{t});
        px[(y * n0 + x) * 4 ..][0..4].* = .{ c.r, c.g, c.b, c.a };
    };
    return .{ .width = @intCast(n0), .height = @intCast(rows.len), .pixels = px };
}

/// `PHOTO get x y ?-withalpha?` of Tk 9.
fn get9(it: *ztcl.Interp, p: *Photo, name: []const u8, argv: []const Value) ztcl.Error!Value {
    const allowed = [_][]const u8{"-withalpha"};
    const wrong = "wrong # args: should be \"{s} get x y ?-withalpha?\"";
    if (argv.len < 4) return it.failCode("TCL WRONGARGS", wrong, .{name});
    var alpha = false;
    for (argv[4..]) |v| {
        const word = try it.str(v);
        if (word.len == 0 or word[0] != '-') return it.failCode("TCL WRONGARGS", wrong, .{name});
        _ = subOption(word, &allowed) orelse return badSubOption(it, word, &allowed);
        alpha = true;
    }
    const x = try it.int(argv[2]);
    const y = try it.int(argv[3]);
    if (x < 0 or y < 0 or x >= p.width or y >= p.height) return it.fail("{s} get: coordinates out of range", .{name});
    const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
    const px = p.pixels[o..][0..4];
    const out = [4]Value{ .{ .int = px[0] }, .{ .int = px[1] }, .{ .int = px[2] }, .{ .int = px[3] } };
    return ztcl.value.newList(it.alloc(), out[0..if (alpha) 4 else 3]);
}

/// `PHOTO transparency get x y ?-alpha?` and `PHOTO transparency set x
/// y newVal ?-alpha?` of Tk 9: with -alpha, the alpha from 0 to 255; else
/// a boolean that is true for a clear pixel.
fn transparency9(app: *App, it: *ztcl.Interp, p: *Photo, name: []const u8, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transparency option ?arg ...?\"", .{name});
    const op = try pick(it, try it.str(argv[2]), &.{ "get", "set" }, "option");
    const set = op[0] == 's';
    const base: usize = if (set) 6 else 5;
    if (argv.len < base or argv.len > base + 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} transparency {s}\"", .{ name, if (set) "set x y newVal ?-option?" else "get x y ?-option?" });
    const x = try it.int(argv[3]);
    const y = try it.int(argv[4]);
    var alpha = false;
    if (argv.len > base) {
        const word = try it.str(argv[base]);
        const allowed = [_][]const u8{"-alpha"};
        if (word.len == 0 or word[0] != '-') return it.fail("unknown option \"{s}\": must be -alpha", .{word});
        _ = subOption(word, &allowed) orelse return badSubOption(it, word, &allowed);
        alpha = true;
    }
    if (x < 0 or y < 0 or x >= p.width or y >= p.height) return it.fail("{s} transparency {s}: coordinates out of range", .{ name, op });
    const o = (@as(usize, @intCast(y)) * p.width + @as(usize, @intCast(x))) * 4;
    if (!set) return if (alpha) .{ .int = p.pixels[o + 3] } else .{ .int = @intFromBool(p.pixels[o + 3] == 0) };
    if (alpha) {
        const v = try it.int(argv[5]);
        if (v < 0 or v > 255) return it.fail("invalid alpha value \"{d}\": must be integer between 0 and 255", .{v});
        p.pixels[o + 3] = @intCast(v);
    } else {
        const t = try it.str(argv[5]);
        const on = options.parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        p.pixels[o + 3] = if (on) 0 else 255;
    }
    changed(app, p);
    return Value.empty;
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
    if (pastFixed(p, x, y)) return;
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
    const wrong = "wrong # args: should be \"{s} copy source-image ?-compositingrule rule? ?-from x1 y1 x2 y2? ?-to x1 y1 x2 y2? ?-zoom x y? ?-subsample x y?\"";
    const allowed = [_][]const u8{ "-compositingrule", "-from", "-shrink", "-subsample", "-to", "-zoom" };
    var source: ?[]const u8 = null;
    var from: [4]i64 = undefined;
    var nfrom: usize = 0;
    var to: [4]i64 = undefined;
    var nto: usize = 0;
    var zoom: [2]i64 = .{ 1, 1 };
    var sub: [2]i64 = .{ 1, 1 };
    var shrink = false;
    var overlay = true;
    var k: usize = 2;
    while (k < argv.len) : (k += 1) {
        const word = try it.str(argv[k]);
        const o = (try subWord(it, word, &allowed, source != null)) orelse {
            if (source != null) return it.failCode("TCL WRONGARGS", wrong, .{name});
            source = word;
            continue;
        };
        if (std.mem.eql(u8, o, "-from")) {
            nfrom = try subRegion(it, argv, &k, o, &from);
        } else if (std.mem.eql(u8, o, "-to")) {
            nto = try subRegion(it, argv, &k, o, &to);
        } else if (std.mem.eql(u8, o, "-zoom") or std.mem.eql(u8, o, "-subsample")) {
            const out = if (std.mem.eql(u8, o, "-zoom")) &zoom else &sub;
            const n = try subInts(it, argv, &k, out);
            if (n == 0) return it.fail("the \"{s}\" option requires one or two integer values", .{o});
            if (n == 1) out[1] = out[0];
            if (std.mem.eql(u8, o, "-zoom") and (zoom[0] <= 0 or zoom[1] <= 0)) return it.fail("value(s) for the -zoom option must be positive", .{});
        } else if (std.mem.eql(u8, o, "-shrink")) {
            shrink = true;
        } else {
            if (k + 1 >= argv.len) return it.fail("the \"-compositingrule\" option requires a value", .{});
            k += 1;
            overlay = (try pick(it, try it.str(argv[k]), &.{ "overlay", "set" }, "compositing rule"))[0] == 'o';
        }
    }
    const src_name = source orelse return it.failCode("TCL WRONGARGS", wrong, .{name});
    const src = app.images.find(src_name) orelse return it.fail("image \"{s}\" {s} or is not a photo image", .{ src_name, options.notExist(it) });
    if (!src.isPhoto()) return it.fail("image \"{s}\" {s} or is not a photo image", .{ src_name, options.notExist(it) });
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
    // PHOTO_COPY of tkImgPhoto.c: a corner past the source is an error,
    // also with two values.
    if (nfrom > 0 and (r[0] > src.width or r[1] > src.height))
        return it.fail("coordinates for -from option extend outside source image", .{});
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
    // A copy with no zoom, no subsample, and no region of -to to fill
    // copies rows of the source with no buffer (ztk#2427). A copy into its
    // own photo keeps the buffer, as the copy can overlap.
    const rows = sub[0] == 1 and sub[1] == 1 and zoom[0] == 1 and zoom[1] == 1 and nto <= 2 and src != dst;
    const gpa = app.gpa;
    const buf = try gpa.alloc(u8, if (rows) 0 else bw * bh * 4);
    defer gpa.free(buf);
    if (!rows) for (0..bh) |by| {
        const sy = axisAt(r[1], r[3], sub[1], @intCast(by));
        for (0..bw) |bx| {
            const sx = axisAt(r[0], r[2], sub[0], @intCast(bx));
            const o = (@as(usize, @intCast(sy)) * src.width + @as(usize, @intCast(sx))) * 4;
            @memcpy(buf[(by * bw + bx) * 4 ..][0..4], src.pixels[o..][0..4]);
        }
    };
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
    if (!empty_to and !pastFixed(dst, d[0], d[1])) try growFor(app, it, dst, d[2], d[3], src.width, src.height);
    if (shrink) try shrinkTo(app, dst, d[2], d[3]);
    if (rows and cw > 0 and ch > 0 and !empty_to) {
        copyRows(src, dst, r[0], r[1], d, overlay);
    } else if (cw > 0 and ch > 0 and !empty_to) {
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

/// Copies the pixels of `src` from `sx0`, `sy0` to the region `d` of
/// `dst`, clipped to `dst`: one memory copy for each row, and a blend of
/// each pixel for a row of `overlay` with a pixel that is not opaque.
fn copyRows(src: *const Photo, dst: *Photo, sx0: i64, sy0: i64, d: [4]i64, overlay: bool) void {
    const x0 = @max(d[0], 0);
    const x1 = @min(d[2], @as(i64, dst.width));
    if (x0 >= x1) return;
    const n: usize = @intCast(x1 - x0);
    var y = @max(d[1], 0);
    const y1 = @min(d[3], @as(i64, dst.height));
    while (y < y1) : (y += 1) {
        const so = (@as(usize, @intCast(sy0 + y - d[1])) * src.width + @as(usize, @intCast(sx0 + x0 - d[0]))) * 4;
        const row = src.pixels[so..][0 .. n * 4];
        const opaque_row = !overlay or blk: {
            var k: usize = 3;
            while (k < row.len) : (k += 4) if (row[k] != 255) break :blk false;
            break :blk true;
        };
        if (opaque_row) {
            const o = (@as(usize, @intCast(y)) * dst.width + @as(usize, @intCast(x0))) * 4;
            @memcpy(dst.pixels[o..][0 .. n * 4], row);
        } else {
            for (0..n) |i| putPx(dst, x0 + @as(i64, @intCast(i)), y, row[i * 4 ..][0..4].*, overlay);
        }
    }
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

/// Grows `p` to at least `w` by `h` pixels (`Tk_PhotoExpand`). A side
/// with a size that the script or `Tk_PhotoSetSize` set does not grow,
/// as in Tk 8.6.
pub fn expand(app: *App, p: *Photo, w: u32, h: u32) !void {
    try p.resize(pixelGpa(app), if (p.set_w > 0) p.set_w else @max(w, p.width), if (p.set_h > 0) p.set_h else @max(h, p.height));
    changed(app, p);
}

/// True when the point `x`, `y` is past a side of `p` whose size the
/// script set. A block there changes no pixel, and the photo does not grow
/// along the other side, as in Tk.
fn pastFixed(p: *const Photo, x: i64, y: i64) bool {
    return (p.set_w > 0 and x >= p.set_w) or (p.set_h > 0 and y >= p.set_h);
}

/// The most pixels of a side that a photo grows to by itself. A photo
/// from a file can have a longer side, and keeps it.
const grow_side = 8192;

/// Grows `p` to hold `x2`, `y2`, up to `grow_side` on each side. The
/// photo never gets smaller. A side that the script set does not change.
fn growTo(app: *App, p: *Photo, x2: i64, y2: i64) !void {
    const w: u32 = if (p.set_w > 0) p.set_w else @max(p.width, clampSide(x2, grow_side));
    const h: u32 = if (p.set_h > 0) p.set_h else @max(p.height, clampSide(y2, grow_side));
    try p.resize(pixelGpa(app), w, h);
}

fn clampSide(v: i64, most: u32) u32 {
    return @intCast(std.math.clamp(v, 0, most));
}

/// Grows `p` to hold a part of a picture of `pw` by `ph` pixels that ends
/// at `x2`, `y2`. A side can grow to the side of the picture, also past
/// `grow_side`. A part that does not fit is an error: the photo shows no
/// cut picture.
fn growFor(app: *App, it: *ztcl.Interp, p: *Photo, x2: i64, y2: i64, pw: u32, ph: u32) ztcl.Error!void {
    const most_w = @max(grow_side, p.width, pw);
    const most_h = @max(grow_side, p.height, ph);
    if ((p.set_w == 0 and x2 > most_w) or (p.set_h == 0 and y2 > most_h)) return it.fail("not enough free memory for image buffer: this photo grows to at most {d} by {d} pixels", .{ most_w, most_h });
    const w: u32 = if (p.set_w > 0) p.set_w else @max(p.width, clampSide(x2, most_w));
    const h: u32 = if (p.set_h > 0) p.set_h else @max(p.height, clampSide(y2, most_h));
    try p.resize(pixelGpa(app), w, h);
}

/// Gives `p` the size `x2` by `y2` for -shrink, after `growFor`. A side
/// that the script set does not change.
fn shrinkTo(app: *App, p: *Photo, x2: i64, y2: i64) !void {
    const w: u32 = if (p.set_w > 0) p.set_w else clampSide(x2, @max(grow_side, p.width));
    const h: u32 = if (p.set_h > 0) p.set_h else clampSide(y2, @max(grow_side, p.height));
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
    const p = try gpa.create(Photo);
    reg.serials +%= 1;
    p.* = .{ .name = name, .serial = reg.serials, .width = w, .height = h, .pixels = px };
    reg.list.appendAssumeCapacity(p);
    addCommand(it, p, cmdPhoto) catch |e| {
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
    // A unique prefix, as Tcl_GetIndexFromObj of Tk_ImageObjCmd takes it.
    const sub = try pick(it, try it.str(argv[1]), &.{ "create", "delete", "height", "inuse", "names", "type", "types", "width" }, "option");
    const a = it.alloc();
    const reg = &app.images;
    if (std.mem.eql(u8, sub, "create")) {
        if (argv.len < 3) return it.wrongArgs("image create type ?name? ?-option value ...?");
        const ty = try it.str(argv[2]);
        const is_bitmap = std.mem.eql(u8, ty, "bitmap");
        const is_icon = std.mem.eql(u8, ty, "icon");
        const is_test = test_types and (std.mem.eql(u8, ty, "test") or std.mem.eql(u8, ty, "oldtest"));
        if (!std.mem.eql(u8, ty, "photo") and !is_bitmap and !is_icon and !is_test) return options.failCode(it, "TK LOOKUP IMAGE_TYPE", ty, "image type \"{s}\" {s}", .{ ty, options.notExist(it) });
        var rest = argv[3..];
        var name: []const u8 = undefined;
        var buf: [32]u8 = undefined;
        if (rest.len > 0 and !std.mem.startsWith(u8, try it.str(rest[0]), "-")) {
            name = try it.str(rest[0]);
            rest = rest[1..];
        } else {
            while (true) {
                name = std.fmt.bufPrint(&buf, "image{d}", .{reg.next}) catch unreachable;
                reg.next += 1;
                if (reg.named(name) == null and it.findCommand(name) == null) break;
            }
        }
        // The command of the main window keeps its name (image-1.11, 1.12).
        if (@import("widget.zig").isMainWindowCommand(it, name)) return it.fail("images may not be named the same as the main window", .{});
        const gpa = app.gpa;
        if (is_test) try checkTestOptions(it, rest);
        // A new image with the name of an old one replaces it.
        _ = deleteNamed(app, it, name);
        const p = try gpa.create(Photo);
        reg.serials +%= 1;
        p.* = .{ .name = try gpa.dupe(u8, name), .serial = reg.serials };
        if (is_bitmap) p.bitmap = try gpa.create(Bitmap);
        if (is_bitmap) {
            p.bitmap.?.* = .{};
            p.bitmap.?.opts[3] = try gpa.dupe(u8, bitmap_defaults[3]);
        }
        if (is_icon) {
            p.icon = try gpa.create(icon_mod.Icon);
            p.icon.?.* = .{};
        }
        if (is_test) {
            makeTest(app, it, p, ty[0] == 'o', rest) catch |e| {
                p.deinit(gpa, pixelGpa(app));
                gpa.destroy(p);
                return e;
            };
            try reg.list.append(gpa, p);
            try addCommand(it, p, cmdTest);
            // The items that name the image show the new one.
            for (0..canvasUsers(app, name)) |_| testUse(app, name, "get");
            sizeChanged(app);
            return .{ .str = try a.dupe(u8, name) };
        }
        (if (is_bitmap) configureBitmap(app, it, p, rest) else if (is_icon) icon_mod.configure(app, it, p, rest) else configurePhoto(app, it, p, rest)) catch |e| {
            p.deinit(gpa, pixelGpa(app));
            gpa.destroy(p);
            return e;
        };
        // The read of -file can run a script that made an image with this
        // name in the meantime.
        _ = deleteNamed(app, it, name);
        try reg.list.append(gpa, p);
        // The name is in the memory of the interpreter, as for a widget
        // (`widget.zig`): `image delete` frees `p.name`.
        try addCommand(it, p, if (is_bitmap) cmdBitmap else if (is_icon) icon_mod.cmd else cmdPhoto);
        // The items that named the image before it was there show it now.
        reg.generation +%= 1;
        canvasSized(app, p.name);
        return .{ .str = try a.dupe(u8, name) };
    }
    if (std.mem.eql(u8, sub, "delete")) {
        for (argv[2..]) |v| {
            const n = try it.str(v);
            @import("tkicons.zig").ensure(app, n);
            if (!deleteNamed(app, it, n)) return options.failCode(it, "TK LOOKUP IMAGE", n, "image \"{s}\" {s}", .{ n, options.notExist(it) });
        }
        app.requestFrame();
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "names")) {
        // The Tk icons are in the first list, as in wish. A script that
        // deletes them sees them no more (image-4.3).
        if (!reg.icons_listed) @import("tkicons.zig").ensureAll(app);
        reg.icons_listed = true;
        if (argv.len != 2) return it.wrongArgs("image names");
        const items = try a.alloc(Value, reg.list.items.len);
        for (reg.list.items, items) |p, *s| s.* = .{ .str = try a.dupe(u8, p.name) };
        return ztcl.value.wrapList(a, items);
    }
    if (std.mem.eql(u8, sub, "types")) {
        if (argv.len != 2) return it.wrongArgs("image types");
        // The order of wish: photo, then bitmap; `icon` is an addition of ztk.
        return .{ .str = if (test_types) "bitmap icon photo oldtest test" else "photo bitmap icon" };
    }
    const one = [_][]const u8{ "width", "height", "type", "inuse" };
    for (one) |o| if (std.mem.eql(u8, sub, o)) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"image {s} name\"", .{o});
        const n = try it.str(argv[2]);
        @import("tkicons.zig").ensure(app, n);
        const p = reg.named(n) orelse return options.failCode(it, "TK LOOKUP IMAGE", n, "image \"{s}\" {s}", .{ n, options.notExist(it) });
        // The size in logical pixels, as a widget lays the image out.
        if (o[0] == 'w') return .{ .int = p.logicalWidth() };
        if (o[0] == 'h') return .{ .int = p.logicalHeight() };
        if (o[0] == 'i') return .{ .int = @intFromBool(inUse(app, p.name)) };
        if (o[0] == 't') return .{ .str = if (p.tst) |t| (if (t.old) "oldtest" else "test") else if (p.bitmap != null) "bitmap" else if (p.icon != null) "icon" else "photo" };
        return .{ .int = 0 };
    };
    unreachable;
}
