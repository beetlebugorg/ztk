//! `ztk::draw`: the pictures of the drawing API for scripts
//! (docs/commands/draw.md). A picture is a retained list of fills and
//! strokes of paths (`draw.Picture`). The app keeps each picture by name.
//! A canvas item of the type picture shows one at a point, with the
//! transform of the item. The picture keeps the triangles of each path,
//! so a move, a scroll, or a turn of the item makes no new triangles.
//! The path data is the `d` text of SVG (`pathdata.parse`). Each change
//! of a picture paints each canvas again.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const App = @import("app.zig").App;
const draw = @import("draw/draw.zig");
const pathdata = @import("draw/pathdata.zig");
const svg = @import("draw/svg.zig");
const pdf = @import("draw/pdf.zig");
const pdfpage = @import("draw/pdfpage.zig");
const image = @import("image.zig");
const imagefile = @import("imagefile.zig");
const geom = @import("base/geom.zig");
const scene = @import("scene.zig");
const shape = @import("text/shape.zig");

/// The fonts, the photos, and the pictures of the app, for the texts,
/// the images, and the pictures by name of a picture
/// (`scene.Builder.pictureWith`).
pub fn res(app: *App) scene.PictureRes {
    return .{ .ctx = app, .atlas = &app.atlas, .text = resText, .image = resImage, .picture = resPicture };
}

fn resText(ctx: *anyopaque, font: []const u8, str: []const u8, scale: f32) ?shape.Run {
    const app: *App = @ptrCast(@alignCast(ctx));
    const desc = @import("fontcmd.zig").parse(app, font, .{}) orelse return null;
    const f = app.fonts.get(desc, scale) catch return null;
    return shape.cached(&app.fonts, f, str) catch null;
}

/// The size of the texts of a picture in the fonts of the app, at the
/// scale 1, for `draw.Picture.boundsWith`.
pub fn textMeasure(app: *App) draw.Picture.TextMeasure {
    return .{ .ctx = app, .measure = measureText };
}

fn measureText(ctx: *anyopaque, font: []const u8, str: []const u8) ?[3]f64 {
    const run = resText(ctx, font, str, 1) orelse return null;
    const mt = @import("text/font.zig").Fonts.metrics(run.font);
    return .{ @floatFromInt(run.width), @floatFromInt(mt.ascent), @floatFromInt(mt.descent) };
}

fn resImage(ctx: *anyopaque, name: []const u8) ?scene.ImageSrc {
    const app: *App = @ptrCast(@alignCast(ctx));
    const ph = app.images.find(name) orelse return null;
    if (ph.width == 0 or ph.height == 0) return null;
    return .{ .key = (@as(u64, ph.serial) << 32) | ph.version, .width = ph.width, .height = ph.height, .rgba = ph.pixels };
}

fn resPicture(ctx: *anyopaque, name: []const u8) ?*draw.Picture {
    const app: *App = @ptrCast(@alignCast(ctx));
    return app.picture(name);
}

const usage = "ztk::draw create|fill|stroke|rect|text|image|push|pop|picture|clear|delete|render|svg|pdf|pdfpage|names|info ?arg ...?";
const bad_sub = "bad subcommand \"{s}\": must be create, fill, stroke, rect, text, image, push, pop, picture, clear, delete, render, svg, pdf, pdfpage, names, or info";

pub fn cmdDraw(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 2) return it.wrongArgs(usage);
    const sub = try it.str(argv[1]);
    const gpa = app.gpa;
    if (std.mem.eql(u8, sub, "names")) {
        if (argv.len != 2) return it.wrongArgs("ztk::draw names");
        const al = it.alloc();
        const out = try al.alloc(Value, app.pictures.count());
        for (app.pictures.keys(), out) |k, *o| o.* = .{ .str = try al.dupe(u8, k) };
        return ztcl.value.newList(al, out);
    }
    const subs = [_][]const u8{ "create", "fill", "stroke", "rect", "text", "image", "push", "pop", "picture", "clear", "delete", "render", "svg", "pdf", "pdfpage", "info" };
    for (subs) |x| {
        if (std.mem.eql(u8, sub, x)) break;
    } else return it.fail(bad_sub, .{sub});
    if (argv.len < 3) return it.wrongArgs(usage);
    const name = try it.str(argv[2]);
    if (std.mem.eql(u8, sub, "create")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw create NAME");
        if (name.len == 0) return it.fail("a picture needs a name", .{});
        _ = app.createPicture(name) catch |e| switch (e) {
            error.PictureExists => return it.fail("picture \"{s}\" already exists", .{name}),
            else => return error.OutOfMemory,
        };
        return argv[2];
    }
    const pic = app.picture(name) orelse return it.fail("picture \"{s}\" does not exist", .{name});
    if (std.mem.eql(u8, sub, "delete")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw delete NAME");
        _ = app.deletePicture(name);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "clear")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw clear NAME");
        pic.clear(gpa);
        repaint(app);
        return Value.empty;
    }
    if (std.mem.eql(u8, sub, "info")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw info NAME");
        const al = it.alloc();
        const b = pic.boundsWith(gpa, textMeasure(app));
        var bb: [4]Value = undefined;
        if (b) |v| for (&bb, v) |*o, x| {
            o.* = .{ .double = x };
        };
        const items = [_]Value{
            .{ .str = "commands" }, .{ .int = @intCast(pic.ops.items.len) },
            .{ .str = "bbox" },     if (b != null) try ztcl.value.newList(al, &bb) else Value.empty,
        };
        return ztcl.value.newList(al, &items);
    }
    if (std.mem.eql(u8, sub, "render")) return cmdRender(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "pdfpage")) return cmdPdfPage(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "pdf")) {
        if (argv.len != 5) return it.wrongArgs("ztk::draw pdf NAME WIDTH HEIGHT");
        const wd = try it.real(argv[3]);
        const ht = try it.real(argv[4]);
        if (!(wd > 0 and ht > 0 and wd <= 200000 and ht <= 200000)) return it.fail("the size must be more than 0 and at most 200000", .{});
        const bytes = try pdfBytes(app, it, pic, wd, ht);
        return ztcl.value.newBytes(it.alloc(), bytes);
    }
    if (std.mem.eql(u8, sub, "svg")) {
        if (argv.len != 5) return it.wrongArgs("ztk::draw svg NAME WIDTH HEIGHT");
        const wd = try it.real(argv[3]);
        const ht = try it.real(argv[4]);
        if (!(wd > 0 and ht > 0)) return it.fail("the size must be more than 0", .{});
        const text = try svgText(app, it.alloc(), pic, wd, ht);
        return .{ .str = text };
    }
    if (std.mem.eql(u8, sub, "rect")) return cmdRect(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "text")) return cmdText(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "image")) return cmdImage(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "push")) return cmdPush(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "picture")) return cmdPicture(it, app, pic, argv);
    if (std.mem.eql(u8, sub, "pop")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw pop NAME");
        try pic.pop(gpa);
        repaint(app);
        return Value.empty;
    }
    const is_fill = std.mem.eql(u8, sub, "fill");
    if (!is_fill and !std.mem.eql(u8, sub, "stroke")) return it.fail(bad_sub, .{sub});
    if (argv.len < 4 or argv.len % 2 != 0) return if (is_fill)
        it.wrongArgs("ztk::draw fill NAME PATHDATA ?-color COLOR? ?-opacity N?")
    else
        it.wrongArgs("ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap butt|round|square? ?-join miter|round|bevel? ?-miterlimit N? ?-dash LIST? ?-opacity N?");
    const segs = pathdata.parse(gpa, try it.str(argv[3])) catch return it.fail("bad path data \"{s}\"", .{try it.str(argv[3])});
    defer gpa.free(segs);
    var paint: draw.Paint = .{};
    // The lengths of -dash are pixels, not multiples of the width
    // (ztk#2355).
    var st: draw.Stroke = .{ .width_px = 1, .miter_limit = 4, .dash_width_px = 1 };
    var dash: std.ArrayListUnmanaged(f32) = .empty;
    defer dash.deinit(gpa);
    var i: usize = 4;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-color")) {
            const text = try it.str(v);
            const c = geom.Color.parseTkAlpha(text) orelse return @import("options.zig").colorError(it, text);
            paint.color = .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
        } else if (std.mem.eql(u8, opt, "-opacity")) {
            paint.opacity = @floatCast(std.math.clamp(try it.real(v), 0, 1));
        } else if (is_fill) {
            return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -color or -opacity", .{opt});
        } else if (std.mem.eql(u8, opt, "-width")) {
            const wd = try it.real(v);
            if (!(wd >= 0)) return it.fail("bad width \"{s}\"", .{try it.str(v)});
            st.width_px = @floatCast(wd);
        } else if (std.mem.eql(u8, opt, "-miterlimit")) {
            const ml = try it.real(v);
            if (!(ml >= 1)) return it.fail("bad miter limit \"{s}\": must be 1 or more", .{try it.str(v)});
            st.miter_limit = @floatCast(ml);
        } else if (std.mem.eql(u8, opt, "-cap")) {
            const t = try it.str(v);
            st.cap = std.meta.stringToEnum(@TypeOf(st.cap), t) orelse return it.fail("bad cap \"{s}\": must be butt, round, or square", .{t});
        } else if (std.mem.eql(u8, opt, "-join")) {
            const t = try it.str(v);
            st.join = std.meta.stringToEnum(@TypeOf(st.join), t) orelse return it.fail("bad join \"{s}\": must be miter, round, or bevel", .{t});
        } else if (std.mem.eql(u8, opt, "-dash")) {
            dash.clearRetainingCapacity();
            for (try it.list(v)) |d| {
                const x = try it.real(d);
                if (!(x >= 0)) return it.fail("bad dash length \"{s}\"", .{try it.str(d)});
                try dash.append(gpa, @floatCast(x));
            }
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -color, -width, -cap, -join, -miterlimit, -dash, or -opacity", .{opt});
    }
    var path: draw.Path = .{};
    defer path.deinit(gpa);
    try path.segs.appendSlice(gpa, segs);
    if (is_fill) try pic.fill(gpa, &path, paint) else {
        st.dasharray = dash.items;
        try pic.stroke(gpa, &path, st, paint);
    }
    repaint(app);
    return Value.empty;
}

/// A color of Tk or "#rrggbbaa" as sRGB with straight alpha, 0 to 1.
fn colorArg(it: *ztcl.Interp, v: Value) ztcl.Error![4]f32 {
    const text = try it.str(v);
    const c = geom.Color.parseTkAlpha(text) orelse return @import("options.zig").colorError(it, text);
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
}

fn boolArg(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const t = try it.str(v);
    return @import("options.zig").parseBool(t) orelse it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
}

fn opacityArg(it: *ztcl.Interp, v: Value) ztcl.Error!f32 {
    return @floatCast(std.math.clamp(try it.real(v), 0, 1));
}

/// A list of `n` numbers, such as the rect "x y width height".
fn numsArg(comptime n: usize, it: *ztcl.Interp, v: Value, what: []const u8) ztcl.Error![n]f64 {
    const l = try it.list(v);
    if (l.len != n) return it.fail("bad {s} \"{s}\": must be a list of {d} numbers", .{ what, try it.str(v), n });
    var out: [n]f64 = undefined;
    for (l, &out) |x, *o| {
        o.* = try it.real(x);
        if (!std.math.isFinite(o.*)) return it.fail("bad {s} \"{s}\": must be a list of {d} numbers", .{ what, try it.str(v), n });
    }
    return out;
}

/// The transform "a b c d e f" of a canvas item: x' = a x + c y + e,
/// y' = b x + d y + f.
fn matArg(it: *ztcl.Interp, v: Value) ztcl.Error!draw.Mat {
    const m = try numsArg(6, it, v, "transform");
    return .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] };
}

/// The rect of the arguments X Y WIDTH HEIGHT from `at`.
fn rectArgs(it: *ztcl.Interp, argv: []const Value, at: usize) ztcl.Error![4]f64 {
    var r: [4]f64 = undefined;
    for (&r, argv[at..][0..4]) |*o, v| {
        o.* = try it.real(v);
        if (!std.math.isFinite(o.*)) return it.fail("expected a number but got \"{s}\"", .{try it.str(v)});
    }
    return r;
}

fn cmdRect(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw rect NAME X Y WIDTH HEIGHT ?-color COLOR? ?-radius RADII? ?-smooth BOOL? ?-borderwidth N? ?-bordercolor COLOR? ?-opacity N?";
    if (argv.len < 7 or (argv.len - 7) % 2 != 0) return it.wrongArgs(use);
    const r = try rectArgs(it, argv, 3);
    var st: draw.RectStyle = .{};
    var i: usize = 7;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-color")) {
            st.color = try colorArg(it, v);
        } else if (std.mem.eql(u8, opt, "-radius")) {
            const l = try it.list(v);
            if (l.len == 1) {
                st.radii = @splat(@floatCast(@max(try it.real(l[0]), 0)));
            } else if (l.len == 4) {
                for (&st.radii, l) |*o, x| o.* = @floatCast(@max(try it.real(x), 0));
            } else return it.fail("bad radius \"{s}\": must be 1 or 4 numbers", .{try it.str(v)});
        } else if (std.mem.eql(u8, opt, "-smooth")) {
            st.smooth = try boolArg(it, v);
        } else if (std.mem.eql(u8, opt, "-borderwidth")) {
            st.border_width = @floatCast(@max(try it.real(v), 0));
        } else if (std.mem.eql(u8, opt, "-bordercolor")) {
            st.border_color = try colorArg(it, v);
        } else if (std.mem.eql(u8, opt, "-opacity")) {
            st.opacity = try opacityArg(it, v);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -color, -radius, -smooth, -borderwidth, -bordercolor, or -opacity", .{opt});
    }
    try pic.rect(app.gpa, r, st);
    repaint(app);
    return Value.empty;
}

fn cmdText(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw text NAME X Y TEXT ?-font FONT? ?-color COLOR? ?-opacity N?";
    if (argv.len < 6 or (argv.len - 6) % 2 != 0) return it.wrongArgs(use);
    const x = try it.real(argv[3]);
    const y = try it.real(argv[4]);
    const text = try it.str(argv[5]);
    var st: draw.TextStyle = .{};
    var i: usize = 6;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-font")) {
            st.font = try it.str(v);
        } else if (std.mem.eql(u8, opt, "-color")) {
            st.color = try colorArg(it, v);
        } else if (std.mem.eql(u8, opt, "-opacity")) {
            st.opacity = try opacityArg(it, v);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -font, -color, or -opacity", .{opt});
    }
    try pic.text(app.gpa, x, y, text, st);
    repaint(app);
    return Value.empty;
}

/// The look-ups of `draw/svg.zig` in the app: the pictures by name, the
/// photos as PNG, and the fonts of Tk.
pub fn svgResolve(app: *App) svg.Resolve {
    const R = struct {
        fn picture(ctx: *anyopaque, name: []const u8) ?*draw.Picture {
            const a: *App = @ptrCast(@alignCast(ctx));
            return a.picture(name);
        }
        fn png(ctx: *anyopaque, gpa: std.mem.Allocator, name: []const u8) ?[]u8 {
            const a: *App = @ptrCast(@alignCast(ctx));
            const ph = a.images.find(name) orelse return null;
            if (!ph.isPhoto() or ph.width == 0 or ph.height == 0) return null;
            return @import("base/png.zig").encode(gpa, .{ .width = ph.width, .height = ph.height, .pixels = ph.pixels }) catch null;
        }
        fn font(ctx: *anyopaque, desc: []const u8) svg.Font {
            const a: *App = @ptrCast(@alignCast(ctx));
            const fc = @import("fontcmd.zig");
            const d = fc.parse(a, desc, fc.baseDesc(a)) orelse fc.baseDesc(a);
            return .{ .family = d.family, .size = d.size, .weight = d.weight, .italic = d.italic };
        }
    };
    return .{ .ctx = app, .picture = R.picture, .png = R.png, .font = R.font };
}

/// The look-ups of `draw/pdf.zig` in the app: the pictures, the photos
/// as PNG, and the TrueType file and the size of a font of Tk.
pub fn pdfResolve(app: *App) pdf.Resolve {
    const R = struct {
        fn font(ctx: *anyopaque, desc: []const u8) ?pdf.FontFile {
            const a: *App = @ptrCast(@alignCast(ctx));
            const fc = @import("fontcmd.zig");
            const d = fc.parse(a, desc, fc.baseDesc(a)) orelse fc.baseDesc(a);
            const f = a.fonts.get(d, 1) catch return null;
            return .{
                .bytes = f.face.data,
                .size = d.size,
                .weight = if (f.face.axes.find("wght") != null) d.weight else null,
                .slant = if (f.slant) @import("text/font.zig").slant_shear else 0,
            };
        }
    };
    const sv = svgResolve(app);
    return .{ .ctx = app, .picture = sv.picture, .png = sv.png, .font = R.font };
}

/// The PDF file of `pic` on one page of `w` by `h` units, from the
/// memory of `it`.
pub fn pdfBytes(app: *App, it: *ztcl.Interp, pic: *const draw.Picture, w: f64, h: f64) ztcl.Error![]u8 {
    const bytes = pdf.write(app.gpa, pic, w, h, pdfResolve(app)) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("the PDF could not be written: {s}", .{@errorName(e)});
    defer app.gpa.free(bytes);
    return it.alloc().dupe(u8, bytes);
}

/// The SVG document of `pic`, `w` by `h` units, from `a`.
pub fn svgText(app: *App, a: std.mem.Allocator, pic: *const draw.Picture, w: f64, h: f64) error{OutOfMemory}![]u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    errdefer out.deinit();
    svg.write(app.gpa, &out.writer, pic, w, h, svgResolve(app)) catch return error.OutOfMemory;
    return out.toOwnedSlice();
}

/// Draws `pic` with the CPU renderer into an image of `w` by `h` units at
/// `scale` pixels for each unit. Gives the pixels as straight RGBA, rows
/// from the top, from `image.pixelGpa`; the caller owns them. The area is
/// clear where the picture draws nothing.
pub fn renderPixels(app: *App, pic: *draw.Picture, w: u32, h: u32, scale: f32) ![]u8 {
    const wpx: u32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(w)) * scale));
    const hpx: u32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(h)) * scale));
    const gpa = app.gpa;
    var sc: scene.Scene = .{};
    defer sc.deinit(gpa);
    sc.reset(wpx, hpx);
    sc.clear = .{ 0, 0, 0, 0 };
    var b = scene.Builder.init(gpa, &sc, 1);
    const r = res(app);
    try b.pictureWith(pic, draw.Mat.scale(scale, scale), &r);
    const px = try @import("image.zig").pixelGpa(app).alloc(u8, @as(usize, wpx) * hpx * 4);
    var img: @import("render/renderer.zig").Image = .{ .width = wpx, .height = hpx, .pixels = px };
    @import("render/cpu.zig").render(&sc, &app.atlas, &img);
    // The renderer gives premultiplied alpha on a clear target; a photo
    // keeps straight alpha.
    var i: usize = 0;
    while (i < px.len) : (i += 4) {
        const a = px[i + 3];
        if (a == 0 or a == 255) continue;
        for (0..3) |k| px[i + k] = @intCast(@min(255, (@as(u32, px[i + k]) * 255 + a / 2) / a));
    }
    return px;
}

/// `ztk::draw render NAME PHOTO WIDTH HEIGHT ?-scale N?`: puts the picture
/// into the photo, which gets WIDTH by HEIGHT units at N pixels each.
/// The photos of the images of a page of `pdfpage`: the photo of image
/// K of the picture NAME is `::ztk::priv::pdf::NAME::K`, made again at
/// each command.
const PdfImages = struct {
    app: *App,
    d: *ztcl.pdf.Document,
    a: std.mem.Allocator,
    pic: []const u8,
    n: usize = 0,

    fn photo(ctx: *anyopaque, im: ztcl.pdf.display.Image, fill: [3]f32) anyerror!?[]const u8 {
        const self: *PdfImages = @ptrCast(@alignCast(ctx));
        const ref = im.ref orelse return null;
        const px = try ztcl.pdf.display.imagePixels(self.d, self.a, ref, fill);
        const pg = image.pixelGpa(self.app);
        var w: u32 = 0;
        var h: u32 = 0;
        var data: []u8 = undefined;
        switch (px) {
            .none => return null,
            .rgba => |r| {
                w = r.width;
                h = r.height;
                data = try pg.dupe(u8, r.data);
            },
            .jpeg => |j| {
                const dec = imagefile.decode(pg, j.data) catch return null;
                w = dec.width;
                h = dec.height;
                data = dec.pixels;
            },
        }
        errdefer pg.free(data);
        const name = try std.fmt.allocPrint(self.a, "::ztk::priv::pdf::{s}::{d}", .{ self.pic, self.n });
        self.n += 1;
        if (self.app.images.find(name)) |p| {
            image.replacePixels(self.app, p, w, h, data, 1);
        } else try image.addPhoto(self.app, try self.app.gpa.dupe(u8, name), w, h, data);
        return name;
    }
};

/// `ztk::draw pdfpage NAME DOC PAGE ?-scale S?`: sets the picture to
/// page PAGE (from 1) of the document of `ztcl::pdf` (draw/pdfpage.zig),
/// at S pixels for each point, with the crop box at 0 0. It gives the
/// size of the page in pixels.
fn cmdPdfPage(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw pdfpage NAME DOC PAGE ?-scale S?";
    if (argv.len != 5 and argv.len != 7) return it.wrongArgs(use);
    var scale: f64 = 1;
    if (argv.len == 7) {
        const o = try it.str(argv[5]);
        if (!std.mem.eql(u8, o, "-scale")) return it.failWord("TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -scale", .{o});
        scale = try it.real(argv[6]);
        if (!(scale > 0 and scale <= 64)) return it.fail("the scale must be more than 0 and at most 64", .{});
    }
    const d = try ztcl.pdf_cmd.readDocument(it, argv[3]);
    const pages = d.pageList() catch return it.failCode("ZTCL PDF DAMAGED", "the document has no page tree", .{});
    const n = try it.int(argv[4]);
    if (n < 1 or n > pages.len) return it.failCode("ZTCL PDF INDEX", "the document has no page {d}", .{n});
    const pg = pages[@intCast(n - 1)];
    const box = pg.crop_box orelse pg.media_box;
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    var cache: std.AutoHashMapUnmanaged(u32, *ztcl.pdf.fonts.Font) = .empty;
    const list = ztcl.pdf.display.page(d, arena.allocator(), @intCast(n - 1), &cache, true) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        error.TooLarge => it.failCode("ZTCL PDF SIZE", "the content of the page is larger than the limit", .{}),
    };
    try it.spendUnits((list.items.len + list.clips.len) / 16 + 1);
    pic.clear(app.gpa);
    var sink: PdfImages = .{ .app = app, .d = d, .a = arena.allocator(), .pic = try it.str(argv[2]) };
    _ = pdfpage.build(app.gpa, pic, list, .{ .box = box, .scale = scale }, .{ .ctx = &sink, .photo = PdfImages.photo }) catch |e| return switch (e) {
        error.OutOfMemory => error.OutOfMemory,
        else => it.fail("can not draw the page: {s}", .{@errorName(e)}),
    };
    repaint(app);
    const al = it.alloc();
    const size = [_]Value{ .{ .double = (box[2] - box[0]) * scale }, .{ .double = (box[3] - box[1]) * scale } };
    return ztcl.value.newList(al, &size);
}

fn cmdRender(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw render NAME PHOTO WIDTH HEIGHT ?-scale N?";
    if (argv.len != 6 and argv.len != 8) return it.wrongArgs(use);
    const name = try it.str(argv[3]);
    const ph = app.images.find(name) orelse return it.fail("image \"{s}\" doesn't exist", .{name});
    if (!ph.isPhoto()) return it.fail("image \"{s}\" is not a photo", .{name});
    const w = try it.int(argv[4]);
    const h = try it.int(argv[5]);
    if (w < 1 or h < 1 or w > 4096 or h > 4096) return it.fail("the size must be 1 to 4096 units", .{});
    var scale: i64 = 1;
    if (argv.len == 8) {
        const opt = try it.str(argv[6]);
        if (!std.mem.eql(u8, opt, "-scale")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -scale", .{opt});
        scale = try it.int(argv[7]);
        if (scale < 1 or scale > 3) return it.fail("the scale must be 1, 2, or 3", .{});
    }
    const s: u32 = @intCast(scale);
    const px = renderPixels(app, pic, @intCast(w), @intCast(h), @floatFromInt(s)) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("the picture is too deep to draw", .{});
    image.replacePixels(app, ph, @as(u32, @intCast(w)) * s, @as(u32, @intCast(h)) * s, px, @intCast(s));
    return Value.empty;
}

fn cmdImage(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw image NAME PHOTO X Y WIDTH HEIGHT ?-opacity N? ?-nearest BOOL?";
    if (argv.len < 8 or (argv.len - 8) % 2 != 0) return it.wrongArgs(use);
    const photo = try it.str(argv[3]);
    const r = try rectArgs(it, argv, 4);
    var st: draw.ImageStyle = .{};
    var i: usize = 8;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-opacity")) {
            st.opacity = try opacityArg(it, v);
        } else if (std.mem.eql(u8, opt, "-nearest")) {
            st.nearest = try boolArg(it, v);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -opacity or -nearest", .{opt});
    }
    try pic.image(app.gpa, photo, r, st);
    repaint(app);
    return Value.empty;
}

fn cmdPush(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw push NAME ?-transform MATRIX? ?-clip RECT? ?-opacity N?";
    if ((argv.len - 3) % 2 != 0) return it.wrongArgs(use);
    var st: draw.State = .{};
    var i: usize = 3;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-transform")) {
            st.transform = try matArg(it, v);
        } else if (std.mem.eql(u8, opt, "-clip")) {
            st.clip = try numsArg(4, it, v, "clip");
        } else if (std.mem.eql(u8, opt, "-opacity")) {
            st.opacity = try opacityArg(it, v);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -transform, -clip, or -opacity", .{opt});
    }
    try pic.push(app.gpa, st);
    repaint(app);
    return Value.empty;
}

fn cmdPicture(it: *ztcl.Interp, app: *App, pic: *draw.Picture, argv: []const Value) ztcl.Error!Value {
    const use = "ztk::draw picture NAME OTHER ?-transform MATRIX?";
    if (argv.len != 4 and argv.len != 6) return it.wrongArgs(use);
    const other = try it.str(argv[3]);
    var m: draw.Mat = .identity;
    if (argv.len == 6) {
        const opt = try it.str(argv[4]);
        if (!std.mem.eql(u8, opt, "-transform")) return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -transform", .{opt});
        m = try matArg(it, argv[5]);
    }
    try pic.picture(app.gpa, .{ .name = other }, m);
    repaint(app);
    return Value.empty;
}

fn repaint(app: *App) void {
    app.picturesChanged();
}
