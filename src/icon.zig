//! The image type `icon`: a picture of SVG path data that a widget draws
//! in its own text color, as a template image of macOS. `image create
//! icon NAME -data PATHDATA` makes one; a label, a button, a menu entry,
//! or any other widget with `-image` shows it.
//!
//! The path is in the units of `-viewbox` (0 0 24 24, the grid of most
//! icon sets), and the icon is `-size` logical pixels on a side. With
//! `-stroke 0` the path is filled; with a width it is stroked with round
//! caps and joins, that width in viewbox units, so it grows with the
//! size. The icon is a `draw.Picture`: its triangles are made once for
//! each scale, and it is sharp at each scale of the screen.
//!
//! The color is the `-foreground` of the icon, or, when it is empty, the
//! color of the text of the widget that draws it: the icon follows the
//! light and the dark scheme, a disabled button, and a hover with no
//! second image. The photo of an icon has clear pixels of its size, so
//! code that reads pixels (a tray icon, `wm iconphoto`) sees a clear
//! image and never fails.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const geom = @import("base/geom.zig");
const draw = @import("draw/draw.zig");
const pathdata = @import("draw/pathdata.zig");
const scene = @import("scene.zig");
const image = @import("image.zig");
const App = @import("app.zig").App;

pub const Icon = struct {
    data: []u8 = &.{},
    size: u32 = 16,
    viewbox: [4]f64 = .{ 0, 0, 24, 24 },
    stroke: f64 = 0,
    /// The text of `-foreground`, and its color; null for the widget's.
    foreground: []u8 = &.{},
    fg: ?geom.Color = null,
    pic: draw.Picture = .{},

    pub fn deinit(ic: *Icon, gpa: std.mem.Allocator) void {
        gpa.free(ic.data);
        gpa.free(ic.foreground);
        ic.pic.deinit(gpa);
    }
};

const opts = [_][]const u8{ "-data", "-foreground", "-size", "-stroke", "-viewbox" };
const opts_text = "-data, -foreground, -size, -stroke, or -viewbox";

/// The options of an icon, one pair at a time, then its picture and its
/// clear pixels again.
pub fn configure(app: *App, it: *ztcl.Interp, p: *image.Photo, args: []const Value) ztcl.Error!void {
    const ic = p.icon.?;
    const gpa = app.gpa;
    if (args.len % 2 != 0) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{try it.str(args[args.len - 1])});
    var k: usize = 0;
    while (k < args.len) : (k += 2) {
        const name = try it.str(args[k]);
        const v = args[k + 1];
        const text = try it.str(v);
        if (std.mem.eql(u8, name, "-data")) {
            const segs = pathdata.parse(gpa, text) catch return it.fail("bad path data \"{s}\"", .{text});
            gpa.free(segs);
            gpa.free(ic.data);
            ic.data = try gpa.dupe(u8, text);
        } else if (std.mem.eql(u8, name, "-foreground")) {
            const c: ?geom.Color = if (text.len == 0) null else geom.Color.parseTkAlpha(text) orelse return @import("options.zig").colorError(it, text);
            gpa.free(ic.foreground);
            ic.foreground = try gpa.dupe(u8, text);
            ic.fg = c;
        } else if (std.mem.eql(u8, name, "-size")) {
            const n = try it.int(v);
            if (n < 1 or n > 1024) return it.fail("bad size \"{s}\": must be 1 to 1024", .{text});
            ic.size = @intCast(n);
        } else if (std.mem.eql(u8, name, "-stroke")) {
            const s = try it.real(v);
            if (!(s >= 0)) return it.fail("bad stroke \"{s}\": must be 0 or more", .{text});
            ic.stroke = s;
        } else if (std.mem.eql(u8, name, "-viewbox")) {
            const l = try it.list(v);
            if (l.len != 4) return it.fail("bad viewbox \"{s}\": must be x y width height", .{text});
            var vb: [4]f64 = undefined;
            for (l, &vb) |x, *o| o.* = try it.real(x);
            if (!(vb[2] > 0 and vb[3] > 0)) return it.fail("bad viewbox \"{s}\": the width and the height must be more than 0", .{text});
            ic.viewbox = vb;
        } else return it.fail("unknown option \"{s}\": must be {s}", .{ name, opts_text });
    }
    rebuild(app, p) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else it.fail("bad path data \"{s}\"", .{ic.data});
}

/// The picture of the path, and clear pixels of the size of the icon.
fn rebuild(app: *App, p: *image.Photo) !void {
    const ic = p.icon.?;
    const gpa = app.gpa;
    ic.pic.clear(gpa);
    if (ic.data.len > 0) {
        const segs = try pathdata.parse(gpa, ic.data);
        defer gpa.free(segs);
        var path: draw.Path = .{};
        defer path.deinit(gpa);
        try path.segs.appendSlice(gpa, segs);
        // The color is a placeholder: `paint` draws each shape in the
        // color of the widget.
        const placeholder: draw.Paint = .{};
        if (ic.stroke > 0) {
            const width: f32 = @floatCast(ic.stroke * @as(f64, @floatFromInt(ic.size)) / ic.viewbox[2]);
            try ic.pic.stroke(gpa, &path, .{ .width_px = width, .cap = .round, .join = .round, .miter_limit = 4 }, placeholder);
        } else {
            try ic.pic.fill(gpa, &path, placeholder);
        }
    }
    const pix = image.pixelGpa(app);
    const n = @as(usize, ic.size) * ic.size * 4;
    const px = try pix.alloc(u8, n);
    @memset(px, 0);
    pix.free(p.pixels);
    p.pixels = px;
    p.width = ic.size;
    p.height = ic.size;
    p.density = 1;
    image.changed(app, p);
}

/// Draws icon `p` with its top left at x, y in logical pixels, in its
/// `-foreground` or else in `color`.
pub fn paint(b: *scene.Builder, p: *const image.Photo, x: i32, y: i32, color: geom.Color, opacity: f32) !void {
    const ic = p.icon orelse return;
    const c = ic.fg orelse color;
    const k = @as(f64, @floatFromInt(ic.size)) / @max(ic.viewbox[2], ic.viewbox[3]);
    const m = draw.Mat.translate(@floatFromInt(x), @floatFromInt(y)).mul(draw.Mat.scale(k, k)).mul(draw.Mat.translate(-ic.viewbox[0], -ic.viewbox[1]));
    const f: [4]f32 = .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
    try b.pictureTinted(&ic.pic, m, f, opacity);
}

/// The command of one icon image: cget and configure.
pub fn cmd(it: *ztcl.Interp, argv: []const Value, site: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const name = try it.str(argv[0]);
    const p = image.commandPhoto(it, argv, site) orelse return it.fail("invalid command name \"{s}\"", .{name});
    if (argv.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} option ?arg ...?\"", .{name});
    const sub = try it.str(argv[1]);
    const a = it.alloc();
    if (std.mem.eql(u8, sub, "cget")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} cget option\"", .{name});
        return get(it, p, try it.str(argv[2]));
    }
    if (std.mem.eql(u8, sub, "configure")) {
        if (argv.len == 2) {
            const items = try a.alloc(Value, opts.len);
            for (opts, items) |n, *slot| {
                const row = [_]Value{ .{ .str = n }, .{ .str = "" }, .{ .str = "" }, .{ .str = "" }, try get(it, p, n) };
                slot.* = try ztcl.value.newList(a, &row);
            }
            return ztcl.value.wrapList(a, items);
        }
        try configure(app, it, p, argv[2..]);
        return Value.empty;
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be cget or configure", .{sub});
}

fn get(it: *ztcl.Interp, p: *const image.Photo, o: []const u8) ztcl.Error!Value {
    const ic = p.icon.?;
    const a = it.alloc();
    if (std.mem.eql(u8, o, "-data")) return .{ .str = try a.dupe(u8, ic.data) };
    if (std.mem.eql(u8, o, "-foreground")) return .{ .str = try a.dupe(u8, ic.foreground) };
    if (std.mem.eql(u8, o, "-size")) return .{ .int = ic.size };
    if (std.mem.eql(u8, o, "-stroke")) return .{ .double = ic.stroke };
    if (std.mem.eql(u8, o, "-viewbox")) {
        var items: [4]Value = undefined;
        for (ic.viewbox, &items) |v, *s| s.* = .{ .double = v };
        return ztcl.value.newList(a, &items);
    }
    return it.fail("unknown option \"{s}\": must be {s}", .{ o, opts_text });
}
