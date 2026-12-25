//! Drag and drop (ztk#62), with the names of the `tkdnd` package of Tk:
//!
//!     tkdnd::drop_target register .w ?{DND_Files DND_Text}?
//!     tkdnd::drop_target unregister .w
//!     bind .w <<Drop>> {puts %D}
//!     ztk::dnd drag .w -files [list $path] ?-text text? ?-move bool? ?-command cmd?
//!
//! A widget of the list accepts the types of its entry (`*` is both). The
//! window of its toplevel accepts the union of the types of its widgets,
//! through `dropTypes` of the platform. X11 and Wayland call the
//! function of `setDropTest` during the drag, for the types of the
//! widget under the pointer. Elsewhere in the window, the source gets
//! the answer that no drop is possible. A `drop` event of the backend
//! goes to the widget at its point, or to the nearest parent on the
//! list, as virtual events with the data in `%D` and `%d`:
//! `<<DropEnter>>` and `<<DropLeave>>` when the drag comes to a target
//! and goes from it, `<<DropPosition>>` as it moves, and at the drop
//! `<<Drop:DND_Files>>` or `<<Drop:DND_Text>>`, then `<<Drop>>`. The data
//! of files is a list of the full host paths, with `/` between the
//! parts, and the data of text is the text. `%x` and `%y` are in the
//! target, and `%X` and `%Y` are in the toplevel.
//!
//! `ztk::dnd drag` on a backend with `dragStart` runs the drag of the
//! system, which also reaches the targets of the same app. A backend
//! with no `dragStart` (the web, phones, headless) gets an in-app drag, and
//! so does a drag that starts in an event of `ztk::inject`: the drag of
//! the system waits for the real mouse, and no button of it is down.
//! An in-app drag works as follows:
//! the command keeps the data in `State.session` and returns. While the
//! session is open, `pointer` sees each motion, release, and key of the
//! App before the dispatcher: a motion moves the drag over the targets
//! of the toplevel, the release of button 1 drops on the target under
//! the pointer, and Escape cancels. The dispatcher still gets each
//! event, so the source keeps its grab and its bindings. At the end,
//! `-command` runs with the action appended: `copy`, `move` (with
//! `-move 1`), or `none` when no target accepts the data.
//!
//! The drag picture of an in-app drag (ztk#736): while the session is
//! open, the frame of the toplevel paints the dragged items over the
//! other widgets (`paintDrag`). The widget gives the boxes of its items
//! through `Class.drag_items` (`dragimage.zig`), and the picture paints
//! the widget itself clipped to each box, so it is the real item at the
//! scale of the screen. More items than one make a stack of up to three
//! with a badge of the count. The picture has a soft shadow that grows
//! in the first 120 ms (the lift), 85 % opacity, and the hot spot at the
//! point of the grab. A refused or cancelled drag moves the picture back
//! to the source in 180 ms (none with reduced motion). `-image photo`
//! paints the photo in place of the items. The source has the class
//! `dnd-source` until the end, and the pointer has the shape `grabbing`
//! over a target that accepts the data and `not-allowed` elsewhere.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const ztcl = @import("ztcl");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;
const plat = @import("platform/platform.zig");
const event = @import("base/event.zig");
const bind = @import("bind.zig");
const dispatch = @import("dispatch.zig");
const num = @import("base/num.zig");
const scene = @import("scene.zig");
const geom = @import("base/geom.zig");
const paint = @import("paint.zig");
const anim = @import("anim.zig");
const dragimage = @import("dragimage.zig");
const Value = ztcl.Value;

const Entry = struct { path: []u8, types: plat.DropTypes };

/// An in-app drag of a backend with no `dragStart`. The strings belong to
/// the gpa of the App.
const Session = struct {
    /// The files, separated by 0, as in a `drop` event.
    files: []u8,
    text: []u8,
    allow_move: bool,
    /// The script of `-command`, or empty.
    command: []u8,
    /// The path of the source widget.
    source: []u8,
    /// The photo of `-image`, or empty for a picture of the items.
    image: []u8,
    /// The boxes of the items, in the coordinates of the source; none
    /// for a picture of the whole source.
    items: dragimage.Items,
    /// The point of the source where the drag took it.
    grab_x: i32,
    grab_y: i32,
    /// The time of the start, for the lift.
    start_us: i64,
    /// The pointer in the toplevel.
    x: f32,
    y: f32,

    fn deinit(s: Session, app: *App) void {
        if (app.find(s.source)) |w| if (w.alive()) {
            removeClass(app, w, source_class);
            w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        };
        s.free(app);
    }

    /// Frees the strings only, at the end of the App, when the widgets
    /// are gone.
    fn free(s: Session, app: *App) void {
        app.gpa.free(s.files);
        app.gpa.free(s.text);
        app.gpa.free(s.command);
        app.gpa.free(s.source);
        app.gpa.free(s.image);
    }

    fn offers(s: Session) plat.DropTypes {
        return .{ .files = s.files.len > 0, .text = s.text.len > 0 };
    }
};

/// The class of the source widget during an in-app drag.
const source_class = "dnd-source";

/// The opacity of the drag image.
const image_opacity: f32 = 0.85;

fn addClass(app: *App, w: *Widget, name: []const u8) void {
    for (w.classes.items) |cl| if (std.mem.eql(u8, cl, name)) return;
    const owned = app.gpa.dupe(u8, name) catch return;
    w.classes.append(app.gpa, owned) catch {
        app.gpa.free(owned);
        return;
    };
    w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
}

fn removeClass(app: *App, w: *Widget, name: []const u8) void {
    for (w.classes.items, 0..) |cl, i| if (std.mem.eql(u8, cl, name)) {
        app.gpa.free(w.classes.orderedRemove(i));
        w.invalidate(.{ .style = true, .measure = true, .layout = true, .paint = true });
        return;
    };
}

/// The place of a widget in its toplevel.
fn inTop(w: *Widget) struct { x: i32, y: i32 } {
    var x: i32 = 0;
    var y: i32 = 0;
    var p: ?*Widget = w;
    while (p) |n| : (p = n.parent) {
        if (n.isToplevel()) break;
        x +|= n.geom.x;
        y +|= n.geom.y;
    }
    return .{ .x = x, .y = y };
}

/// The time of the lift and of the way back.
const lift_us = 120_000;
const back_len_us = 180_000;
/// The offset of each piece of a stack below the first.
const stack_step = 6;

/// Paints the drag picture of an open in-app drag, or of a drag on its
/// way back, over the widgets of `top`.
pub fn paintDrag(app: *App, top: *Widget, b: *scene.Builder) !void {
    const now = app.platform.nowUs();
    if (app.dnd.session) |s| {
        try paintInsertLine(app, top, b, s);
        return paintPicture(app, top, b, s, s.x, s.y, now);
    }
    const s = app.dnd.back orelse return;
    const w = app.find(s.source) orelse return endBack(app);
    const t = @as(f32, @floatFromInt(now - app.dnd.back_us)) / back_len_us;
    if (t >= 1 or !w.alive() or anim.reduced(app)) return endBack(app);
    const at = inTop(w);
    const hx: f32 = @floatFromInt(at.x + s.grab_x);
    const hy: f32 = @floatFromInt(at.y + s.grab_y);
    const e = 1 - (1 - t) * (1 - t) * (1 - t);
    app.anim_more = true;
    try paintPicture(app, top, b, s, s.x + (hx - s.x) * e, s.y + (hy - s.y) * e, now);
}

/// The thickness of the insert line, and the size of the dot at its start.
const line_px = 2;
const dot_px = 6;

/// Paints the insert line of the target under the drag (`dropline.zig`),
/// in the accent color of the target: the color of its focus.
fn paintInsertLine(app: *App, top: *Widget, b: *scene.Builder, s: Session) !void {
    const w = app.find(app.dnd.over) orelse return;
    if (!w.alive() or !w.mapped or w.toplevel() != top) return;
    const hook = w.class.drop_line orelse return;
    const at = inTop(w);
    const r = hook(w, num.pxFloor(s.x) - at.x, num.pxFloor(s.y) - at.y) orelse return;
    if (r.w <= 0) return;
    const color = paint.focusColor(w);
    const x = at.x + r.x;
    const y = at.y + r.y;
    try b.box(.{ .x = x, .y = y - @divTrunc(line_px, 2), .w = r.w, .h = line_px }, .{ .fill = color });
    const d: f32 = dot_px / 2;
    try b.box(.{ .x = x - dot_px / 2, .y = y - dot_px / 2, .w = dot_px, .h = dot_px }, .{ .fill = color, .radii = .{ d, d, d, d } });
}

fn endBack(app: *App) void {
    const s = app.dnd.back orelse return;
    app.dnd.back = null;
    s.deinit(app);
}

/// Ends a session: a drag that went to no target goes back to its source.
fn endSession(app: *App, s: Session, dropped: bool) void {
    if (dropped or anim.reduced(app)) return s.deinit(app);
    if (app.dnd.back) |old| old.deinit(app);
    app.dnd.back = s;
    app.dnd.back_us = app.platform.nowUs();
    if (app.find(s.source)) |w| w.toplevel().invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn paintPicture(app: *App, top: *Widget, b: *scene.Builder, s: Session, px: f32, py: f32, now: i64) !void {
    const w = app.find(s.source) orelse return;
    if (!w.alive() or !w.mapped or w.toplevel() != top) return;
    const n0 = b.scene.quads.items.len;
    const lift = @min(@as(f32, @floatFromInt(@max(now - s.start_us, 0))) / lift_us, 1);
    if (lift < 1) app.anim_more = true;
    const ox = num.pxFloor(px);
    const oy = num.pxFloor(py);
    if (s.image.len > 0) {
        const ph = app.images.find(s.image) orelse return;
        const x = ox - @as(i32, @intCast(ph.logicalWidth() / 2));
        const y = oy - @as(i32, @intCast(ph.logicalHeight() / 2));
        try shadowOf(b, .{ .x = x, .y = y, .w = @intCast(ph.logicalWidth()), .h = @intCast(ph.logicalHeight()) }, lift);
        try @import("widgets/label.zig").drawImage(b, app.atlas, ph, x, y, 1, .{ .r = 0, .g = 0, .b = 0, .a = 255 });
    } else if (s.items.n == 0) {
        const r: geom.Rect = .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h };
        try paintPiece(app, b, w, &.{r}, r, ox - s.grab_x, oy - s.grab_y, lift);
    } else {
        // The first piece has the hot spot; the others go below it, the
        // last first.
        const first = pieceBounds(&s.items, 0);
        var k: usize = dragimage.max_pieces;
        while (k > 0) {
            k -= 1;
            var boxes: [dragimage.max_boxes]geom.Rect = undefined;
            var n: usize = 0;
            for (s.items.boxes[0..s.items.n], s.items.piece[0..s.items.n]) |r, p| if (p == k) {
                boxes[n] = r;
                n += 1;
            };
            if (n == 0) continue;
            const pb = pieceBounds(&s.items, k);
            const step: i32 = @intCast(k * stack_step);
            // Each piece of the stack lies at the place of the first.
            const x = ox - (s.grab_x - first.x) + step - pb.x;
            const y = oy - (s.grab_y - first.y) + step - pb.y;
            try paintPiece(app, b, w, boxes[0..n], pb, x, y, lift);
        }
        if (s.items.count > 1) try paintBadge(app, top, b, s.items.count, ox - (s.grab_x - first.x) + first.w, oy - (s.grab_y - first.y));
    }
    for (b.scene.quads.items[n0..]) |*q| q.params[3] *= image_opacity;
}

/// The room around the widget for the shadow, the stack, and the badge.
const picture_pad = 48;
/// The largest side of a picture of the system, in logical pixels.
const picture_max = 1024;

/// The picture of a drag of the system: the picture of the in-app drag,
/// with the lift done, drawn by the CPU renderer on a clear background
/// at the scale of the window and cut to its pixels. The pixels belong
/// to the App allocator.
pub fn systemPicture(app: *App, w: *Widget, items: dragimage.Items, gx: i32, gy: i32, image: []const u8, scale: f32) !?plat.DragImage {
    if (!w.mapped or scale <= 0) return null;
    var cw: i32 = w.geom.w;
    var ch: i32 = w.geom.h;
    var hx: i32 = gx;
    var hy: i32 = gy;
    if (image.len > 0) {
        const ph = app.images.find(image) orelse return null;
        cw = @intCast(ph.logicalWidth());
        ch = @intCast(ph.logicalHeight());
        hx = @divTrunc(cw, 2);
        hy = @divTrunc(ch, 2);
    }
    cw = @min(cw + 2 * picture_pad, picture_max);
    ch = @min(ch + 2 * picture_pad, picture_max);
    hx += picture_pad;
    hy += picture_pad;
    const wpx: u32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(cw)) * scale));
    const hpx: u32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(ch)) * scale));
    if (wpx == 0 or hpx == 0) return null;
    var sc: scene.Scene = .{};
    defer sc.deinit(app.gpa);
    sc.reset(wpx, hpx);
    sc.clear = .{ 0, 0, 0, 0 };
    var b = scene.Builder.init(app.gpa, &sc, scale);
    const now = app.platform.nowUs();
    const s: Session = .{
        .files = &.{},
        .text = &.{},
        .allow_move = false,
        .command = &.{},
        .source = @constCast(w.path),
        .image = @constCast(image),
        .items = items,
        .grab_x = gx,
        .grab_y = gy,
        .start_us = now - lift_us,
        .x = 0,
        .y = 0,
    };
    try paintPicture(app, w.toplevel(), &b, s, @floatFromInt(hx), @floatFromInt(hy), now);
    if (sc.quads.items.len == 0) return null;
    const full = try app.gpa.alloc(u8, @as(usize, wpx) * hpx * 4);
    defer app.gpa.free(full);
    var img: @import("render/renderer.zig").Image = .{ .width = wpx, .height = hpx, .pixels = full };
    @import("render/cpu.zig").render(&sc, app.atlas, &img);
    // The box of the pixels that are not clear.
    var x0: u32 = wpx;
    var y0: u32 = hpx;
    var x1: u32 = 0;
    var y1: u32 = 0;
    for (0..hpx) |y| for (0..wpx) |x| {
        if (full[(y * wpx + x) * 4 + 3] == 0) continue;
        x0 = @min(x0, @as(u32, @intCast(x)));
        y0 = @min(y0, @as(u32, @intCast(y)));
        x1 = @max(x1, @as(u32, @intCast(x + 1)));
        y1 = @max(y1, @as(u32, @intCast(y + 1)));
    };
    if (x1 <= x0 or y1 <= y0) return null;
    const ow = x1 - x0;
    const oh = y1 - y0;
    const out = try app.gpa.alloc(u8, @as(usize, ow) * oh * 4);
    for (0..oh) |y| for (0..ow) |x| {
        const i = ((y0 + y) * wpx + x0 + x) * 4;
        const o = (y * ow + x) * 4;
        // RGBA to BGRA; both are premultiplied.
        out[o] = full[i + 2];
        out[o + 1] = full[i + 1];
        out[o + 2] = full[i];
        out[o + 3] = full[i + 3];
    };
    return .{
        .width = ow,
        .height = oh,
        .pixels = out,
        .hot_x = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(hx)) * scale))) - @as(i32, @intCast(x0)),
        .hot_y = @as(i32, @intFromFloat(@round(@as(f32, @floatFromInt(hy)) * scale))) - @as(i32, @intCast(y0)),
        .scale = scale,
    };
}

fn pieceBounds(items: *const dragimage.Items, k: usize) geom.Rect {
    var one: dragimage.Items = .{};
    for (items.boxes[0..items.n], items.piece[0..items.n]) |r, p| if (p == k) {
        one.boxes[one.n] = r;
        one.piece[one.n] = 0;
        one.n += 1;
    };
    return one.bounds();
}

fn shadowOf(b: *scene.Builder, r: geom.Rect, lift: f32) !void {
    try b.shadow(r, .{ 4, 4, 4, 4 }, .{ .dy = 2 + 4 * lift, .blur = 4 + 12 * lift, .color = .{ .r = 0, .g = 0, .b = 0, .a = @intFromFloat(40 + 50 * lift) } });
}

/// Paints the widget clipped to the boxes of one piece, with the widget
/// origin at `x`, `y` of the toplevel, over a shadow of the piece.
fn paintPiece(app: *App, b: *scene.Builder, w: *Widget, boxes: []const geom.Rect, bounds: geom.Rect, x: i32, y: i32, lift: f32) !void {
    for (boxes) |r| try shadowOf(b, .{ .x = x + r.x, .y = y + r.y, .w = r.w, .h = r.h }, lift);
    _ = bounds;
    // paintNode adds the place of the widget in its parent.
    b.pushOffset(x - w.geom.x, y - w.geom.y);
    defer b.popOffset();
    for (boxes) |r| {
        b.pushClip(.{ .x = w.geom.x + r.x, .y = w.geom.y + r.y, .w = r.w, .h = r.h });
        defer b.popClip();
        try app.paintNode(w, b);
    }
}

/// The count of the items of a stack, in a badge at the top right corner
/// of the first piece.
fn paintBadge(app: *App, top: *Widget, b: *scene.Builder, count: usize, right: i32, y: i32) !void {
    var buf: [16]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d}", .{count}) catch return;
    var st = app.styles.compute(top, "dnd-badge", &top.style, app.env);
    const size = paint.textSize(app, text, st.font);
    const h = size.h + 4;
    const wd = @max(size.w + 10, h);
    st.radius = .{ @floatFromInt(@divTrunc(h, 2)), @floatFromInt(@divTrunc(h, 2)), @floatFromInt(@divTrunc(h, 2)), @floatFromInt(@divTrunc(h, 2)) };
    const r: geom.Rect = .{ .x = right - @divTrunc(wd, 2), .y = y - @divTrunc(h, 2), .w = wd, .h = h };
    try paint.styledBox(b, r, &st);
    try paint.label(top, b, r, text, &st, .center, .center);
}

/// A mount of the files of one drop of the web page.
const Mount = struct { point: []u8, bytes: []u8 };

pub const State = struct {
    targets: std.ArrayListUnmanaged(Entry) = .empty,
    /// The path of the target under the drag, or empty.
    over: []u8 = &.{},
    session: ?Session = null,
    /// A drag of the system (`dragStart`) runs.
    system: bool = false,
    /// A refused or cancelled drag on its way back to the source, from
    /// the pointer at `back_x`, `back_y` since `back_us`.
    back: ?Session = null,
    back_us: i64 = 0,
    /// More than 0 while `ztk::inject` delivers an event.
    injecting: u32 = 0,
    /// The mounts of `mountFiles`, the oldest first.
    mounts: std.ArrayListUnmanaged(Mount) = .empty,
    /// The number of the last drop of `mountFiles`.
    drops: u32 = 0,

    pub fn deinit(s: *State, app: *App) void {
        for (s.targets.items) |e| app.gpa.free(e.path);
        s.targets.deinit(app.gpa);
        app.gpa.free(s.over);
        if (s.session) |x| x.free(app);
        s.session = null;
        if (s.back) |x| x.free(app);
        s.back = null;
        for (s.mounts.items) |m| {
            unmount(app, m.point);
            app.gpa.free(m.point);
            app.gpa.free(m.bytes);
        }
        s.mounts.deinit(app.gpa);
    }

    fn find(s: *State, path: []const u8) ?usize {
        for (s.targets.items, 0..) |e, i| if (std.mem.eql(u8, e.path, path)) return i;
        return null;
    }
};

pub fn cmdDropTarget(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len < 3) return it.wrongArgs("tkdnd::drop_target register|unregister window ?types?");
    const sub = try it.str(argv[1]);
    const path = try it.str(argv[2]);
    const w = app.lookup(path) orelse return @import("options.zig").badWindow(it, path);
    const s = &app.dnd;
    if (std.mem.eql(u8, sub, "register")) {
        if (argv.len > 4) return it.wrongArgs("tkdnd::drop_target register window ?types?");
        var types: plat.DropTypes = .{ .files = true, .text = true };
        if (argv.len == 4) {
            types = .{};
            for (try it.list(argv[3])) |v| {
                const name = try it.str(v);
                if (std.mem.eql(u8, name, "DND_Files")) {
                    types.files = true;
                } else if (std.mem.eql(u8, name, "DND_Text")) {
                    types.text = true;
                } else if (std.mem.eql(u8, name, "*")) {
                    types = .{ .files = true, .text = true };
                } else return it.fail("bad type \"{s}\": must be DND_Files, DND_Text, or *", .{name});
            }
        }
        if (s.find(path)) |i| {
            s.targets.items[i].types = types;
        } else {
            const copy = app.gpa.dupe(u8, path) catch return error.OutOfMemory;
            s.targets.append(app.gpa, .{ .path = copy, .types = types }) catch {
                app.gpa.free(copy);
                return error.OutOfMemory;
            };
        }
        sync(app, w);
        return .{ .str = "" };
    }
    if (std.mem.eql(u8, sub, "unregister")) {
        if (argv.len != 3) return it.wrongArgs("tkdnd::drop_target unregister window");
        if (s.find(path)) |i| {
            app.gpa.free(s.targets.items[i].path);
            _ = s.targets.orderedRemove(i);
        }
        sync(app, w);
        return .{ .str = "" };
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be register or unregister", .{sub});
}

/// Sends the union of the types of the targets of the toplevel of `w`.
fn sync(app: *App, w: *Widget) void {
    const top = w.toplevel();
    const win = app.winOf(top) orelse return;
    var all: plat.DropTypes = .{};
    for (app.dnd.targets.items) |e| {
        const tw = app.lookup(e.path) orelse continue;
        if (tw.toplevel() != top) continue;
        all.files = all.files or e.types.files;
        all.text = all.text or e.types.text;
    }
    app.platform.dropTypes(win, all);
}

/// The nearest target at or above `w` that accepts a type of `want`, or null.
fn targetOf(app: *App, w: *Widget, want: plat.DropTypes) ?*Widget {
    var cur: ?*Widget = w;
    while (cur) |c| : (cur = c.parent) {
        const i = app.dnd.find(c.path) orelse continue;
        const t = app.dnd.targets.items[i].types;
        if ((t.files and want.files) or (t.text and want.text)) return c;
    }
    return null;
}

/// The types of the target at (x, y) of the toplevel for a drag of
/// `offer`, or none: the answer to a backend that asks during the drag.
pub fn typesAt(app: *App, top: *Widget, x: f32, y: f32, offer: plat.DropTypes) plat.DropTypes {
    const w = targetOf(app, dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y)), offer) orelse return .{};
    return app.dnd.targets.items[app.dnd.find(w.path) orelse return .{}].types;
}

fn fire(app: *App, w: *Widget, name: []const u8, data: []const u8, x: f32, y: f32) void {
    if (!w.alive()) return;
    const o = dispatch.rootOrigin(w);
    const ix = num.pxFloor(x);
    const iy = num.pxFloor(y);
    const ev: bind.WidgetEvent = .{ .type = .virtual, .widget = w, .virtual = name, .data = data, .x = num.px(@as(i64, ix) - o.x), .y = num.px(@as(i64, iy) - o.y), .root_x = ix, .root_y = iy, .serial = dispatch.nextSerial(app) };
    bind.deliver(app, &ev);
}

fn setOver(app: *App, w: ?*Widget, x: f32, y: f32) void {
    const s = &app.dnd;
    const path: []const u8 = if (w) |t| t.path else "";
    if (std.mem.eql(u8, path, s.over)) return;
    if (app.lookup(s.over)) |old| fire(app, old, "DropLeave", "", x, y);
    app.gpa.free(s.over);
    s.over = app.gpa.dupe(u8, path) catch &.{};
    if (w) |t| fire(app, t, "DropEnter", "", x, y);
}

/// A drag at (x, y) of the toplevel: Enter, Leave, and Position.
fn moveTo(app: *App, top: *Widget, x: f32, y: f32, want: plat.DropTypes) void {
    const under = dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y));
    const t = targetOf(app, under, want);
    setOver(app, t, x, y);
    if (t) |w| fire(app, w, "DropPosition", "", x, y);
}

/// A drop at (x, y) of the toplevel. Files go to a target of files, and
/// text to a target of text. Gives false when no target accepts the data.
fn dropAt(app: *App, top: *Widget, x: f32, y: f32, files: []const u8, text: []const u8) bool {
    const under = dispatch.widgetAt(top, num.pxFloor(x), num.pxFloor(y));
    var as_files = files.len > 0;
    var t = targetOf(app, under, .{ .files = as_files, .text = !as_files });
    if (t == null and as_files and text.len > 0) {
        as_files = false;
        t = targetOf(app, under, .{ .text = true });
    }
    setOver(app, null, x, y);
    const w = t orelse return false;
    // A binding can run `update`, and the next poll frees the strings of
    // the event: the second event below needs a copy.
    const own = app.gpa.dupe(u8, text) catch return false;
    defer app.gpa.free(own);
    var data: []const u8 = own;
    var list: std.ArrayListUnmanaged(u8) = .empty;
    defer list.deinit(app.gpa);
    if (as_files) {
        var it = std.mem.splitScalar(u8, files, 0);
        while (it.next()) |p| {
            if (list.items.len > 0) list.append(app.gpa, ' ') catch return false;
            bind.appendQuoted(app.gpa, &list, p) catch return false;
        }
        data = list.items;
    }
    fire(app, w, if (as_files) "Drop:DND_Files" else "Drop:DND_Text", data, x, y);
    fire(app, w, "Drop", data, x, y);
    return true;
}

/// Turns a `drop` event of the backend into the virtual events.
pub fn handleEvent(app: *App, d: anytype, top: *Widget) void {
    switch (d.phase) {
        .enter, .over => moveTo(app, top, d.x, d.y, .{ .files = d.offers_files, .text = d.offers_text }),
        .leave => setOver(app, null, 0, 0),
        .drop => _ = dropAt(app, top, d.x, d.y, d.files, d.text),
    }
}

/// Sees an input event of `top` before the dispatcher while an in-app
/// drag is open.
pub fn pointer(app: *App, ev: event.Event, top: *Widget) void {
    const s = app.dnd.session orelse return;
    switch (ev) {
        .motion => |m| {
            app.dnd.session.?.x = m.x;
            app.dnd.session.?.y = m.y;
            top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
            moveTo(app, top, m.x, m.y, s.offers());
        },
        .button => |b| if (b.button == 1 and !b.pressed) {
            app.dnd.session = null;
            const dropped = dropAt(app, top, b.x, b.y, s.files, s.text);
            defer endSession(app, s, dropped);
            finish(app, s.command, if (!dropped) .none else if (s.allow_move) .move else .copy);
        },
        .key => |k| if (k.pressed and k.keysym == 0xff1b) cancel(app),
        else => {},
    }
}

/// Ends an open in-app drag with the action `none`.
fn cancel(app: *App) void {
    const s = app.dnd.session orelse return;
    app.dnd.session = null;
    defer endSession(app, s, false);
    setOver(app, null, 0, 0);
    finish(app, s.command, .none);
}

/// A drop of a system drag on a target of the same app is in the queue of
/// the backend when `dragStart` returns. The drop events go to the
/// target now, so `-command` runs after the target has the data. The
/// other events stay in the queue.
fn deliverDrops(app: *App) void {
    app.platform.poll(app.gpa, &app.events) catch return;
    var drops: std.ArrayListUnmanaged(event.Event) = .empty;
    defer drops.deinit(app.gpa);
    var i = app.event_head;
    while (i < app.events.items.len) {
        if (app.events.items[i] == .drop) {
            drops.append(app.gpa, app.events.orderedRemove(i)) catch return;
        } else i += 1;
    }
    for (drops.items) |ev| app.handleEvent(ev);
}

/// The event loop of the app during a drag of the system.
const Pump = struct {
    app: *App,
    err: ?ztcl.Error = null,

    fn call(ctx: *anyopaque) bool {
        const p: *Pump = @ptrCast(@alignCast(ctx));
        const worked = p.app.doOneEvent(true) catch |e| {
            p.err = e;
            return false;
        };
        // After `destroy .`, the program ends with no wait for the target.
        return p.app.lookup(".") != null and (worked or p.app.canWait());
    }
};

/// Runs `-command` with the action appended.
fn finish(app: *App, command: []const u8, action: plat.DragAction) void {
    if (command.len == 0) return;
    const script = std.mem.concat(app.gpa, u8, &.{ command, " ", @tagName(action) }) catch return;
    defer app.gpa.free(script);
    app.callback(script);
}

/// `ztk::dnd drag window ?-files list? ?-text string? ?-move bool?
/// ?-command script?`: a drag of files or text from a binding of
/// `<B1-Motion>`. A backend with `dragStart` runs the modal loop of the
/// system until the user drops or cancels, runs `-command`, and gives
/// the action of the target: `copy`, `move`, or `none`. Other backends
/// open an in-app drag and give an empty result.
pub fn cmdDnd(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const usage = "ztk::dnd drag window ?-files list? ?-text string? ?-move bool? ?-image photo? ?-command script?";
    if (argv.len == 3 and std.mem.eql(u8, try it.str(argv[1]), "read")) return cmdRead(it, try it.str(argv[2]));
    if (argv.len < 3 or !std.mem.eql(u8, try it.str(argv[1]), "drag")) return it.wrongArgs("ztk::dnd drag window ?-option value ...?\" or \"ztk::dnd read path");
    if (argv.len % 2 != 1) return it.wrongArgs(usage);
    const path = try it.str(argv[2]);
    const w = app.find(path) orelse return @import("options.zig").badWindow(it, path);
    var d: plat.DragData = .{};
    var command: []const u8 = "";
    var image: []const u8 = "";
    var i: usize = 3;
    while (i < argv.len) : (i += 2) {
        const opt = try it.str(argv[i]);
        const v = argv[i + 1];
        if (std.mem.eql(u8, opt, "-files")) {
            const l = try it.list(v);
            const files = try it.alloc().alloc([]const u8, l.len);
            for (l, files) |x, *f| f.* = try it.str(x);
            d.files = files;
        } else if (std.mem.eql(u8, opt, "-text")) {
            d.text = try it.str(v);
        } else if (std.mem.eql(u8, opt, "-move")) {
            const t = try it.str(v);
            d.allow_move = @import("options.zig").parseBool(t) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{t});
        } else if (std.mem.eql(u8, opt, "-command")) {
            command = try it.str(v);
        } else if (std.mem.eql(u8, opt, "-image")) {
            image = try it.str(v);
            if (image.len > 0 and app.images.find(image) == null) return it.fail("image \"{s}\" doesn't exist", .{image});
        } else return options.failCode(it, "TCL LOOKUP INDEX option", opt, "bad option \"{s}\": must be -command, -files, -image, -move, or -text", .{opt});
    }
    if (d.files.len == 0 and d.text.len == 0) return it.fail("a drag needs -files or -text", .{});
    const top = w.toplevel();
    const win = app.winOf(top) orelse return it.fail("\"{s}\" has no window", .{path});
    const p = app.dispatch.pointer;
    const at = inTop(w);
    const gx = std.math.clamp(p.x - at.x, 0, @max(w.geom.w, 0));
    const gy = std.math.clamp(p.y - at.y, 0, @max(w.geom.h, 0));
    var items: dragimage.Items = .{};
    if (w.class.drag_items) |hook| hook(w, gx, gy, &items);
    if (app.platform.vtable.dragStart) |f| if (app.dnd.injecting == 0 and win.guest == null) {
        d.image = systemPicture(app, w, items, gx, gy, image, @floatCast(win.scale)) catch null;
        defer if (d.image) |im| app.gpa.free(im.pixels);
        // The timers of the app run during the drag, so another drag can
        // start: the open one stays as it is.
        if (app.dnd.system) return .{ .str = "" };
        app.dnd.system = true;
        defer app.dnd.system = false;
        const own = try app.gpa.dupe(u8, command);
        defer app.gpa.free(own);
        var pump: Pump = .{ .app = app };
        d.pump = .{ .ctx = &pump, .call = Pump.call };
        const action = f(app.platform.ptr, win, d);
        if (pump.err) |e| return e;
        deliverDrops(app);
        finish(app, own, action);
        return .{ .str = @tagName(action) };
    };
    // An in-app drag. Each motion of the source calls the command again,
    // so a drag that is open stays as it is.
    if (app.dnd.session != null) return .{ .str = "" };
    const g = app.gpa;
    var files: std.ArrayListUnmanaged(u8) = .empty;
    errdefer files.deinit(g);
    for (d.files, 0..) |f, k| {
        if (k > 0) try files.append(g, 0);
        try files.appendSlice(g, f);
    }
    const text = try g.dupe(u8, d.text);
    errdefer g.free(text);
    const cmd = try g.dupe(u8, command);
    errdefer g.free(cmd);
    const source = try g.dupe(u8, path);
    errdefer g.free(source);
    const img = try g.dupe(u8, image);
    errdefer g.free(img);
    const px: f32 = @floatFromInt(p.x);
    const py: f32 = @floatFromInt(p.y);
    if (app.dnd.back) |old| {
        app.dnd.back = null;
        old.deinit(app);
    }
    app.dnd.session = .{
        .files = try files.toOwnedSlice(g),
        .text = text,
        .allow_move = d.allow_move,
        .command = cmd,
        .source = source,
        .image = img,
        .items = items,
        .grab_x = gx,
        .grab_y = gy,
        .start_us = app.platform.nowUs(),
        .x = px,
        .y = py,
    };
    addClass(app, w, source_class);
    top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    moveTo(app, top, px, py, app.dnd.session.?.offers());
    return .{ .str = "" };
}

/// `ztk::dnd read path`: the bytes of a dropped file as a binary string.
/// A path of a mount (the files of a drop of the web page) comes from the
/// mount. Another path goes through `open`, so the file capability and
/// --root of the program apply, as for `image create photo -file`.
fn cmdRead(it: *ztcl.Interp, path: []const u8) ztcl.Error!Value {
    if (ztcl.vfs.isOurs(path)) {
        const hit = (try ztcl.vfs.find(it, path)) orelse
            return it.failCode("POSIX ENOENT {no such file or directory}", "couldn't open \"{s}\": no such file or directory", .{path});
        return .{ .str = try ztcl.more.fromBytes(it, try ztcl.vfs.read(it, hit, "read", path)) };
    }
    const words = [_]Value{ .{ .str = "::ztk::priv::readbinary" }, .{ .str = path } };
    return it.eval(try it.str(try ztcl.value.newList(it.alloc(), &words)));
}

/// The limits of the files of one drop of the web page.
pub const max_drop_files = 64;
pub const max_file_bytes = 16 << 20;
pub const max_drop_bytes = 32 << 20;
/// The number of drops whose files stay readable. A new drop past it
/// removes the files of the oldest drop.
pub const kept_drops = 4;

/// A browser gives a dropped file with its name and bytes, and no host
/// path. `mountFiles` puts the files of one drop into a zip archive in
/// memory and mounts it at `//zipfs:/drop/N`, so the script reads each
/// file with `open` and `read` at `//zipfs:/drop/N/NAME`. The mount is
/// read-only, and it has only the bytes of the drop. A name loses each
/// `/`, `\`, and NUL, and a repeated name gets the prefix `K-`. Gives
/// the paths, separated by 0, as in a `drop` event. The caller keeps
/// the files under the limits above.
pub fn mountFiles(app: *App, files: []const ztcl.zipwrite.Entry) ![]u8 {
    const g = app.gpa;
    const s = &app.dnd;
    if (files.len == 0 or files.len > max_drop_files) return error.TooMany;
    var total: usize = 0;
    for (files) |f| {
        if (f.data.len > max_file_bytes) return error.TooLarge;
        total += f.data.len;
    }
    if (total > max_drop_bytes) return error.TooLarge;
    var arena_state = std.heap.ArenaAllocator.init(g);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var names: std.ArrayListUnmanaged([]const u8) = .empty;
    const entries = try a.alloc(ztcl.zipwrite.Entry, files.len);
    for (files, entries, 0..) |f, *e, k| {
        var name = try safeName(a, f.name);
        for (names.items) |n| if (std.mem.eql(u8, n, name)) {
            name = try std.fmt.allocPrint(a, "{d}-{s}", .{ k + 1, name });
            break;
        };
        try names.append(a, name);
        e.* = .{ .name = name, .data = f.data };
    }
    const zip = try ztcl.zipwrite.write(a, entries, false);
    const bytes = try g.dupe(u8, zip);
    errdefer g.free(bytes);
    if (s.mounts.items.len >= kept_drops) {
        const old = s.mounts.orderedRemove(0);
        unmount(app, old.point);
        g.free(old.point);
        g.free(old.bytes);
    }
    s.drops += 1;
    const point = try std.fmt.allocPrint(g, "drop/{d}", .{s.drops});
    errdefer g.free(point);
    ztcl.vfs.mountBytes(app.it, point, "", bytes) catch return error.BadArchive;
    s.mounts.append(g, .{ .point = point, .bytes = bytes }) catch |e| {
        unmount(app, point);
        return e;
    };
    var out: std.ArrayListUnmanaged(u8) = .empty;
    errdefer out.deinit(g);
    for (names.items, 0..) |n, k| {
        if (k > 0) try out.append(g, 0);
        try out.print(g, "//zipfs:/{s}/{s}", .{ point, n });
    }
    return out.toOwnedSlice(g);
}

fn safeName(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    const out = try a.dupe(u8, if (name.len == 0) "file" else name);
    for (out) |*c| if (c.* == '/' or c.* == '\\' or c.* == 0) {
        c.* = '_';
    };
    if (std.mem.eql(u8, out, ".") or std.mem.eql(u8, out, "..")) return "file";
    return out;
}

fn unmount(app: *App, point: []const u8) void {
    const ms = &app.it.vfs.mounts;
    for (ms.items, 0..) |m, i| if (std.mem.eql(u8, m.point, point)) {
        _ = ms.orderedRemove(i);
        return;
    };
}
