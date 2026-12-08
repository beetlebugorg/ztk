//! `ztk::draw`: the pictures of the drawing API for scripts
//! (docs/commands/draw.md). A picture is a retained list of fills and
//! strokes of paths (`draw.Picture`). The app keeps each picture by name.
//! A canvas item of the type picture shows one at a point, with the
//! transform of the item. The picture keeps the triangles of each path,
//! so a move, a scroll, or a turn of the item makes no new triangles.
//! The path data is the `d` text of SVG (`pathdata.parse`). Each change
//! of a picture paints each canvas again.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const Value = ztcl.Value;
const App = @import("app.zig").App;
const draw = @import("draw/draw.zig");
const pathdata = @import("draw/pathdata.zig");
const geom = @import("base/geom.zig");
const canvas = @import("canvas/canvas.zig");

const usage = "ztk::draw create|fill|stroke|clear|delete|names|info ?arg ...?";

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
    const subs = [_][]const u8{ "create", "fill", "stroke", "clear", "delete", "info" };
    for (subs) |x| {
        if (std.mem.eql(u8, sub, x)) break;
    } else return it.fail("bad subcommand \"{s}\": must be create, fill, stroke, clear, delete, names, or info", .{sub});
    if (argv.len < 3) return it.wrongArgs(usage);
    const name = try it.str(argv[2]);
    if (std.mem.eql(u8, sub, "create")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw create NAME");
        if (name.len == 0) return it.fail("a picture needs a name", .{});
        if (app.pictures.contains(name)) return it.fail("picture \"{s}\" already exists", .{name});
        const key = try gpa.dupe(u8, name);
        errdefer gpa.free(key);
        const pic = try gpa.create(draw.Picture);
        pic.* = .{};
        errdefer gpa.destroy(pic);
        try app.pictures.put(gpa, key, pic);
        return argv[2];
    }
    const pic = app.pictures.get(name) orelse return it.fail("picture \"{s}\" does not exist", .{name});
    if (std.mem.eql(u8, sub, "delete")) {
        if (argv.len != 3) return it.wrongArgs("ztk::draw delete NAME");
        const kv = app.pictures.fetchSwapRemove(name).?;
        kv.value.deinit(gpa);
        gpa.destroy(kv.value);
        gpa.free(kv.key);
        repaint(app);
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
        const b = pic.bounds(gpa);
        var bb: [4]Value = undefined;
        if (b) |v| for (&bb, v) |*o, x| {
            o.* = .{ .double = x };
        };
        const items = [_]Value{
            .{ .str = "commands" }, .{ .int = @intCast(pic.cmds.items.len) },
            .{ .str = "bbox" },     if (b != null) try ztcl.value.newList(al, &bb) else Value.empty,
        };
        return ztcl.value.newList(al, &items);
    }
    const is_fill = std.mem.eql(u8, sub, "fill");
    if (!is_fill and !std.mem.eql(u8, sub, "stroke")) return it.fail("bad subcommand \"{s}\": must be create, fill, stroke, clear, delete, names, or info", .{sub});
    if (argv.len < 4 or argv.len % 2 != 0) return if (is_fill)
        it.wrongArgs("ztk::draw fill NAME PATHDATA ?-color COLOR? ?-opacity N?")
    else
        it.wrongArgs("ztk::draw stroke NAME PATHDATA ?-color COLOR? ?-width N? ?-cap butt|round|square? ?-join miter|round|bevel? ?-miterlimit N? ?-dash LIST? ?-opacity N?");
    const segs = pathdata.parse(gpa, try it.str(argv[3])) catch return it.fail("bad path data \"{s}\"", .{try it.str(argv[3])});
    defer gpa.free(segs);
    var paint: draw.Paint = .{};
    var st: draw.Stroke = .{ .width_px = 1, .miter_limit = 4 };
    var dash: std.ArrayListUnmanaged(f32) = .empty;
    defer dash.deinit(gpa);
    var i: usize = 4;
    while (i + 1 < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-color")) {
            const text = try it.str(v);
            const c = geom.Color.parseTkAlpha(text) orelse return it.fail("unknown color name \"{s}\"", .{text});
            paint.color = .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255, @as(f32, @floatFromInt(c.a)) / 255 };
        } else if (std.mem.eql(u8, opt, "-opacity")) {
            paint.opacity = @floatCast(std.math.clamp(try it.real(v), 0, 1));
        } else if (is_fill) {
            return it.fail("bad option \"{s}\": must be -color or -opacity", .{opt});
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
        } else return it.fail("bad option \"{s}\": must be -color, -width, -cap, -join, -miterlimit, -dash, or -opacity", .{opt});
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

/// Paints each canvas again: one of its items can show the picture.
fn repaint(app: *App) void {
    var wi = app.widgets.valueIterator();
    while (wi.next()) |w| if (canvas.isCanvas(w.*)) w.*.invalidate(.{ .paint = true });
}
