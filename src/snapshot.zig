//! `ztk::snapshot` and `ztk::tree`: a picture and a description of the
//! widgets, for tests and for tools that drive an app (the MCP bridge of
//! dockyard).
//!
//! `ztk::snapshot pathName` gives a PNG image of the widget as base64
//! text, a lossless WebP image with `-format webp` (base/webp.zig), or a
//! PDF file with `-format pdf` (draw/pdf.zig). It
//! runs the pending frames (as `update` does), then draws the
//! last scene of the toplevel of the widget with the CPU renderer and the
//! atlas of the App, and crops the image to the rectangle of the widget
//! in device pixels. So the image is the same on each backend, and no
//! backend has to read pixels back from its GPU.
//!
//! The PDF has one page with the pixels of the PNG as one image. The page
//! has the size of the widget at 0.75 point for each logical pixel, as
//! the pages of `ztk::draw pdf` and `CANVAS pdf`, so at the scale 2 the
//! image has two pixels for each unit of the page.
//!
//! On iOS and Android, the system draws the views of `ztk::ios` and
//! `ztk::android`, so the scene does not have them. When a native screen
//! shows, `ztk::snapshot .` asks the backend for the picture of the window
//! with the request `snapshot` of the native views
//! (platform/ios/views/snapshot.zig, platform/android/views/snapshot.zig),
//! in device pixels.
//! With no native screen, the backend gives nothing and the scene is the
//! picture, as on the other platforms.
//!
//! The menus of a posted chain draw in popup windows of their own
//! (widgets/menupop.zig). The picture of a toplevel has the last frame of
//! each popup of its menus over it, at its place, as a screen shows it,
//! and the picture of a posted menu is its box in that picture.
//!
//! `ztk::tree ?pathName?` gives one list for each widget below pathName
//! (default "."), in the order of a depth-first walk: the path, the
//! class, the x and y in the toplevel, the width, the height, and 1 when
//! the widget is mapped. The numbers are logical pixels.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const app_mod = @import("app.zig");
const widget = @import("widget.zig");
const cpu = @import("render/cpu.zig");
const png = @import("base/png.zig");
const webp = @import("base/webp.zig");
const draw = @import("draw/draw.zig");
const pdf = @import("draw/pdf.zig");
const Image = @import("render/renderer.zig").Image;
const menupop = @import("widgets/menupop.zig");
const embed = @import("embed.zig");
const scene_mod = @import("scene.zig");
const App = app_mod.App;
const Value = ztcl.Value;

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::snapshot", cmdSnapshot);
    try it.register("ztk::tree", cmdTree);
}

/// The position of `w` in its toplevel, in logical pixels.
pub fn posInTop(w: *const widget.Widget) [2]i32 {
    var p: [2]i32 = .{ 0, 0 };
    var x: ?*const widget.Widget = w;
    while (x) |c| : (x = c.parent) {
        if (c.isToplevel()) break;
        p[0] +|= c.geom.x;
        p[1] +|= c.geom.y;
    }
    return p;
}

pub const Format = enum { png, webp, pdf };

pub fn cmdSnapshot(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const usage = "ztk::snapshot pathName ?-format png|webp|pdf?";
    if (argv.len != 2 and argv.len != 4) return it.wrongArgs(usage);
    var format: Format = .png;
    if (argv.len == 4) {
        const opt = try it.str(argv[2]);
        if (!std.mem.eql(u8, opt, "-format")) return it.fail("bad option \"{s}\": must be -format", .{opt});
        const name = try it.str(argv[3]);
        format = std.meta.stringToEnum(Format, name) orelse return it.fail("bad format \"{s}\": must be png, webp, or pdf", .{name});
    }
    return .{ .str = try snapshotBase64(it, try it.str(argv[1]), format) };
}

/// The base64 PNG `text` of a window at `scale` in another format.
fn convert(it: *ztcl.Interp, text: []const u8, format: Format, scale: f64) ztcl.Error![]const u8 {
    const gpa = App.of(it).gpa;
    const dec = std.base64.standard.Decoder;
    const n = dec.calcSizeForSlice(text) catch return it.fail("bad PNG of the snapshot", .{});
    const bytes = try gpa.alloc(u8, n);
    defer gpa.free(bytes);
    dec.decode(bytes, text) catch return it.fail("bad PNG of the snapshot", .{});
    const img = png.decode(gpa, bytes) catch return it.fail("bad PNG of the snapshot", .{});
    defer gpa.free(img.pixels);
    return encode(it, img, format, scale);
}

/// The file of `img` in `format` as base64 text, in the memory of the
/// interpreter. `scale` is the pixels for each logical pixel.
fn encode(it: *ztcl.Interp, img: Image, format: Format, scale: f64) ztcl.Error![]const u8 {
    const gpa = App.of(it).gpa;
    const bytes = switch (format) {
        .png => png.encode(gpa, img) catch return error.OutOfMemory,
        .webp => webp.encode(gpa, img) catch return error.OutOfMemory,
        .pdf => try pdfFile(it, img, scale),
    };
    defer gpa.free(bytes);
    const enc = std.base64.standard.Encoder;
    const out = try it.alloc().alloc(u8, enc.calcSize(bytes.len));
    return enc.encode(out, bytes);
}

/// A PDF file of one page with `img` over the whole page, from the App
/// allocator.
fn pdfFile(it: *ztcl.Interp, img: Image, scale: f64) ztcl.Error![]u8 {
    const gpa = App.of(it).gpa;
    // The image reader of the PDF writer has this limit, and the picture
    // leaves out an image that it does not read.
    const max = 1 << 15;
    if (img.width > max or img.height > max) return it.fail("the image is too large for a PDF: at most {d} pixels on a side", .{max});
    const file = png.encode(gpa, img) catch return error.OutOfMemory;
    defer gpa.free(file);
    // The picture has one image and no text or picture by name.
    const R = struct {
        fn picture(_: *anyopaque, _: []const u8) ?*draw.Picture {
            return null;
        }
        fn font(_: *anyopaque, _: []const u8) ?pdf.FontFile {
            return null;
        }
        fn image(ctx: *anyopaque, a: std.mem.Allocator, _: []const u8) ?[]u8 {
            const b: *const []const u8 = @ptrCast(@alignCast(ctx));
            return a.dupe(u8, b.*) catch null;
        }
    };
    var bytes: []const u8 = file;
    const w = @as(f64, @floatFromInt(img.width)) / scale;
    const h = @as(f64, @floatFromInt(img.height)) / scale;
    var pic: draw.Picture = .{};
    defer pic.deinit(gpa);
    try pic.image(gpa, "snapshot", .{ 0, 0, w, h }, .{});
    return pdf.write(gpa, &pic, w, h, .{ .ctx = @ptrCast(&bytes), .picture = R.picture, .png = R.image, .font = R.font }) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("the PDF could not be written: {s}", .{@errorName(e)});
}

/// The interpreter of the app, for `screenshot`. main.zig sets it on iOS.
pub var host_interp: ?*ztcl.Interp = null;

/// The job and the request of `screenshot`, which ztcl gives only as the
/// types of the parameters of that field.
const shot_fn = @typeInfo(@typeInfo(@typeInfo(@FieldType(ztcl.device.Host, "screenshot")).optional.child).pointer.child).@"fn";
const ShotJob = shot_fn.param_types[1].?;
const ShotRequest = shot_fn.param_types[2].?;

/// `screenshot` of the device table of ztcl on iOS (`ztcl::screen capture
/// -command`, ztcl#2378): the picture of the screen of the app, as
/// `ztk::snapshot .` gives it. iOS has no picture of the system or of
/// another app, so `-display`, `-window`, and `-interactive` are
/// UNSUPPORTED. The job ends before the function returns.
pub fn screenshot(_: ?*anyopaque, job: ShotJob, req: ShotRequest) bool {
    const it = host_interp orelse return false;
    if (req.interactive or req.display.len > 0 or req.window != null) {
        job.failed(.unsupported, "iOS gives only the screen of the app: -display, -window, and -interactive need another platform");
        return true;
    }
    // The snapshot can set the result of the interpreter: keep it.
    const saved = it.result;
    defer it.result = saved;
    const text = snapshotBase64(it, ".", .png) catch {
        job.failed(.unsupported, it.str(it.result) catch "the app has no picture");
        return true;
    };
    const dec = std.base64.standard.Decoder;
    const n = dec.calcSizeForSlice(text) catch return false;
    const bytes = it.alloc().alloc(u8, n) catch return false;
    dec.decode(bytes, text) catch return false;
    job.done(bytes);
    return true;
}

/// The file of the widget `path` in `format` as base64 text, in the memory
/// of the interpreter.
fn snapshotBase64(it: *ztcl.Interp, path: []const u8, format: Format) ztcl.Error![]const u8 {
    const app = App.of(it);
    if (app.lookup(path) == null) return @import("options.zig").badWindow(it, path);
    try app.flush();
    @import("guest.zig").ownPicture(app);
    // The render thread can still have the frame of the flush: wait for
    // it, so the last frame is complete.
    app.flushRender();
    // A script in the flush can delete the widget.
    const w = app.lookup(path) orelse return @import("options.zig").badWindow(it, path);
    const gpa = app.gpa;
    // With a native screen of ztk::ios, UIKit draws the window: the
    // backend gives its picture, which has the native views.
    if (std.mem.eql(u8, path, ".")) if (app.platform.vtable.native) |f| {
        var out: std.ArrayListUnmanaged(u8) = .empty;
        defer out.deinit(gpa);
        if (!f(app.platform.ptr, gpa, &.{"snapshot"}, &out)) return it.fail("{s}", .{out.items});
        if (out.items.len > 0) {
            if (format == .png) return try it.alloc().dupe(u8, out.items);
            const scale = if (app.winOf(w.toplevel())) |win| win.scale else 1;
            return convert(it, out.items, format, scale);
        }
    };
    // A posted menu is a box over the picture of its toplevel.
    const pop_top = menupop.topOf(app, w);
    const shot = try renderTop(it, app, pop_top orelse w, path);
    const full = shot.image;
    defer gpa.free(full.pixels);
    const win_scale = shot.scale;
    try drawPopups(app, (pop_top orelse w).toplevel(), full, win_scale);
    try drawEmbedded(it, app, (pop_top orelse w).toplevel(), full, win_scale, 0);

    // The rectangle of the widget in device pixels, inside the image.
    const box: [4]i32 = if (pop_top != null) b: {
        const r = menupop.boxOf(app, w).?;
        break :b .{ r.x, r.y, r.w, r.h };
    } else b: {
        const pos = posInTop(w);
        break :b .{ pos[0], pos[1], w.geom.w, w.geom.h };
    };
    const s = win_scale;
    const x0 = clampPx(@as(f64, @floatFromInt(box[0])) * s, full.width);
    const y0 = clampPx(@as(f64, @floatFromInt(box[1])) * s, full.height);
    const x1 = clampPx(@as(f64, @floatFromInt(box[0] +| box[2])) * s, full.width);
    const y1 = clampPx(@as(f64, @floatFromInt(box[1] +| box[3])) * s, full.height);
    if (x1 <= x0 or y1 <= y0) return it.fail("window \"{s}\" has no visible area", .{path});
    const cw = x1 - x0;
    const ch = y1 - y0;
    const crop: Image = .{ .width = cw, .height = ch, .pixels = try gpa.alloc(u8, @as(usize, cw) * ch * 4) };
    defer gpa.free(crop.pixels);
    var row: u32 = 0;
    while (row < ch) : (row += 1) {
        const from = (@as(usize, y0 + row) * full.width + x0) * 4;
        @memcpy(crop.pixels[@as(usize, row) * cw * 4 ..][0 .. cw * 4], full.pixels[from..][0 .. cw * 4]);
    }
    return encode(it, crop, format, win_scale);
}

/// The image of the last frame of the toplevel of `w`, from the CPU
/// renderer, and the scale of its window. The pixels are owned by the
/// App allocator.
/// `name` is the path for the error messages.
pub fn renderTop(it: *ztcl.Interp, app: *App, w: *widget.Widget, name: []const u8) ztcl.Error!struct { image: Image, scale: f64 } {
    const top = w.toplevel();
    const win = app.winOf(top) orelse return it.fail("window \"{s}\" is not shown", .{name});
    const frame = app.renderOf(top).lastFrame();
    const scene = &frame.scene;
    if (scene.width == 0 or scene.height == 0) return it.fail("window \"{s}\" has no frame yet", .{name});
    var full: Image = .{ .width = scene.width, .height = scene.height, .pixels = try app.gpa.alloc(u8, @as(usize, scene.width) * scene.height * 4) };
    errdefer app.gpa.free(full.pixels);
    try drawFrame(app, frame, &full);
    return .{ .image = full, .scale = win.scale };
}

/// Draws a frame with the CPU renderer, with its animations (such as the
/// fade of a menu) at the time of the clock. The render thread keeps the
/// frame of its last draw, which can be an earlier step of an animation.
fn drawFrame(app: *App, frame: *const scene_mod.Frame, out: *Image) ztcl.Error!void {
    // The pixels of the textures that the program draws itself.
    try app.atlas.ext.readTextures(app.gpa);
    defer app.atlas.ext.freeRead(app.gpa);
    if (frame.anims.items.len == 0) return cpu.render(&frame.scene, app.atlas, out);
    const quads = try app.gpa.dupe(scene_mod.Quad, frame.scene.quads.items);
    defer app.gpa.free(quads);
    _ = scene_mod.animsInto(frame, quads, app.platform.nowUs());
    var copy = frame.scene;
    copy.quads = .fromOwnedSlice(quads);
    cpu.render(&copy, app.atlas, out);
}

/// Draws the last frame of each live popup of the menus of `top` over
/// `img`, the picture of `top` at `scale`, with source over and the
/// premultiplied alpha of the popup, as the headless backend composes a
/// screenshot.
/// Draws over `img` each toplevel that is embedded in a container of
/// `top` (`-use`), of this app or of an app of a child interpreter
/// (`safe::loadTk -use`), at the place of its container. The embedded
/// toplevel has a window of its own, as the child window of X, so the
/// scene of `top` does not have it. Its own embedded toplevels follow,
/// to a depth of 8.
fn drawEmbedded(it: *ztcl.Interp, app: *App, top: *widget.Widget, img: Image, scale: f64, depth: u8) ztcl.Error!void {
    if (depth >= 8) return;
    for (app.hub.apps.items) |a| {
        var vi = a.widgets.valueIterator();
        while (vi.next()) |p| {
            const c = p.*;
            if (c.toplevel() != top) continue;
            const inner = embed.topIn(c) orelse continue;
            if (!inner.mapped) continue;
            // The scene of the host has a guest already.
            if (inner.app.guest != null and inner == inner.app.root) continue;
            const ia = inner.app;
            if (ia != app) {
                try ia.flush();
                ia.flushRender();
            }
            const shot = renderTop(it, ia, inner, ".") catch continue;
            defer ia.gpa.free(shot.image.pixels);
            try drawEmbedded(it, ia, inner, shot.image, shot.scale, depth + 1);
            const pos = posInTop(c);
            blit(img, shot.image, clampPx(@as(f64, @floatFromInt(pos[0])) * scale, img.width), clampPx(@as(f64, @floatFromInt(pos[1])) * scale, img.height));
        }
    }
}

/// Copies `src` into `dst` with its corner at x, y, clipped to `dst`.
fn blit(dst: Image, src: Image, x: u32, y: u32) void {
    if (x >= dst.width or y >= dst.height) return;
    const w = @min(src.width, dst.width - x);
    const h = @min(src.height, dst.height - y);
    var row: u32 = 0;
    while (row < h) : (row += 1) {
        const from = @as(usize, row) * src.width * 4;
        const to = (@as(usize, y + row) * dst.width + x) * 4;
        @memcpy(dst.pixels[to..][0 .. @as(usize, w) * 4], src.pixels[from..][0 .. @as(usize, w) * 4]);
    }
}

fn drawPopups(app: *App, top: *widget.Widget, img: Image, scale: f64) ztcl.Error!void {
    const ps = &app.menu_pops;
    for (ps.live[0..ps.n], 0..) |p, k| {
        if (p.spec.top != top or !p.painted) continue;
        const frame = p.render.lastFrame();
        const scene = &frame.scene;
        if (scene.width == 0 or scene.height == 0) continue;
        var pic: Image = .{ .width = scene.width, .height = scene.height, .pixels = try app.gpa.alloc(u8, @as(usize, scene.width) * scene.height * 4) };
        defer app.gpa.free(pic.pixels);
        try drawFrame(app, frame, &pic);
        // The window of the popup has the margin around the box; its place
        // leaves the margin out.
        const o = menupop.absOf(ps, k);
        const ox: i64 = @intFromFloat(@round(@as(f64, @floatFromInt(o.x)) * scale));
        const oy: i64 = @intFromFloat(@round(@as(f64, @floatFromInt(o.y)) * scale));
        var y: u32 = 0;
        while (y < pic.height) : (y += 1) {
            const dy = oy + y;
            if (dy < 0 or dy >= img.height) continue;
            var x: u32 = 0;
            while (x < pic.width) : (x += 1) {
                const dx = ox + x;
                if (dx < 0 or dx >= img.width) continue;
                const src = pic.pixels[(@as(usize, y) * pic.width + x) * 4 ..][0..4];
                const d = img.pixels[(@as(usize, @intCast(dy)) * img.width + @as(usize, @intCast(dx))) * 4 ..][0..4];
                const ia: u32 = 255 - src[3];
                for (0..4) |i| d[i] = @intCast(@min(255, @as(u32, src[i]) + (@as(u32, d[i]) * ia + 127) / 255));
            }
        }
    }
}

fn clampPx(v: f64, max: u32) u32 {
    const r = @round(v);
    if (r <= 0) return 0;
    if (r >= @as(f64, @floatFromInt(max))) return max;
    return @intFromFloat(r);
}

pub fn cmdTree(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len > 2) return it.wrongArgs("ztk::tree ?pathName?");
    const app = App.of(it);
    const path = if (argv.len == 2) try it.str(argv[1]) else ".";
    const w = app.lookup(path) orelse return @import("options.zig").badWindow(it, path);
    var items: std.ArrayList(Value) = .empty;
    try walk(it, w, &items);
    return ztcl.value.wrapList(it.alloc(), items.items);
}

fn walk(it: *ztcl.Interp, w: *widget.Widget, items: *std.ArrayList(Value)) ztcl.Error!void {
    const a = it.alloc();
    const pos = posInTop(w);
    const fields = try a.alloc(Value, 7);
    fields[0] = .{ .str = try a.dupe(u8, w.path) };
    fields[1] = .{ .str = try a.dupe(u8, w.tk_class) };
    fields[2] = .{ .int = pos[0] };
    fields[3] = .{ .int = pos[1] };
    fields[4] = .{ .int = w.geom.w };
    fields[5] = .{ .int = w.geom.h };
    fields[6] = .{ .int = @intFromBool(w.mapped) };
    try items.append(a, try ztcl.value.wrapList(a, fields));
    // The sealed dialog of ztk (capask.zig) is no part of the app.
    for (w.children.items) |c| if (!c.sealed) try walk(it, c, items);
}
