//! The paned windows: `panedwindow` and `ttk::panedwindow`. Each one is a
//! widget and the geometry manager of its panes. The panes are in a row
//! (`-orient horizontal`) or a column, with a sash between two panes.
//!
//! `panedwindow`: the size of a pane along the axis is its `-width` or
//! `-height`, else the requested size of its widget, plus its padding. A
//! move of a sash first keeps the shown size of each pane, then grows the
//! pane on one side and shrinks the panes on the other side, the nearest
//! first, down to their `-minsize`. When the widget is larger or smaller
//! than its panes, the panes that `-stretch` allows change: each one in
//! order gets the rest of the difference in proportion to its size
//! without padding among the panes left, rounded toward zero, and stops
//! at its padding. What still does not fit comes off the panes in order
//! from the first, as in wish. The sash slot is `-sashwidth` (or
//! `-handlesize` with `-showhandle`, when that is larger) plus two times
//! `-sashpad`. `sash coord` gives the top-left corner of the sash in it.
//!
//! `ttk::panedwindow`: the sashes have positions. A change of the size
//! of the widget adds the difference to the panes in proportion to their
//! `-weight`, rounded toward zero, with the rest on the last weighted
//! pane. `sashpos` puts a sash between its neighbors and pushes them when
//! it must, so each sash keeps room for the ones after it.
//!
//! A press on a sash starts a drag. The panes follow the pointer at each
//! motion, and the render thread moves the sash with the pointer, so the
//! sash follows it while the UI thread is busy. With `-opaqueresize 0` a
//! drag moves the proxy line, and the release moves the sash. The modern
//! theme draws a thin line (part `::sash`), and the sash under the pointer
//! or in a drag fades to the part `::sash-active`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const num = @import("../base/num.zig");
const geom = @import("../base/geom.zig");
const widget = @import("../widget.zig");
const options = @import("../options.zig");
const kinds = @import("../kinds.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const anim = @import("../anim.zig");
const easing = @import("../base/easing.zig");
const layout = @import("../layout.zig");
const grid = @import("../grid.zig");
const style_mod = @import("../style.zig");
const ttk_style = @import("../ttk/style.zig");
const ttk_widgets = @import("../ttk/widgets.zig");
const Cursor = @import("../platform/platform.zig").Cursor;
const App = @import("../app.zig").App;
const Spec = options.Spec;
const Widget = widget.Widget;
const Value = ztcl.Value;

const orient_words = [_][]const u8{ "horizontal", "vertical" };

/// The options of `wish` 8.6.16 for `panedwindow`, in its order.
pub const specs = [_]Spec{
    .{ .name = "-background", .db_name = "background", .db_class = "Background", .type = .color, .default = "#d9d9d9", .from_style = true, .style_prop = .background },
    .{ .name = "-bd", .type = .synonym, .target = "-borderwidth" },
    .{ .name = "-bg", .type = .synonym, .target = "-background" },
    .{ .name = "-borderwidth", .db_name = "borderWidth", .db_class = "BorderWidth", .type = .pixels, .default = "1" },
    .{ .name = "-cursor", .db_name = "cursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-handlepad", .db_name = "handlePad", .db_class = "HandlePad", .type = .pixels, .default = "8", .now9 = "6p" },
    .{ .name = "-handlesize", .db_name = "handleSize", .db_class = "HandleSize", .type = .pixels, .default = "8", .now9 = "6p" },
    .{ .name = "-height", .db_name = "height", .db_class = "Height", .type = .pixels, .allow_empty = true },
    .{ .name = "-opaqueresize", .db_name = "opaqueResize", .db_class = "OpaqueResize", .type = .boolean, .default = "1" },
    .{ .name = "-orient", .db_name = "orient", .db_class = "Orient", .type = .word, .default = "horizontal", .words = &orient_words },
    .{ .name = "-proxybackground", .db_name = "proxyBackground", .db_class = "ProxyBackground", .type = .color, .allow_empty = true },
    .{ .name = "-proxyborderwidth", .db_name = "proxyBorderWidth", .db_class = "ProxyBorderWidth", .type = .pixels, .keep_text = true, .default = "2" },
    .{ .name = "-proxyrelief", .db_name = "proxyRelief", .db_class = "Relief", .type = .relief, .default = "flat", .allow_empty = true, .listed_default = "" },
    .{ .name = "-relief", .db_name = "relief", .db_class = "Relief", .type = .relief, .default = "flat" },
    .{ .name = "-sashcursor", .db_name = "sashCursor", .db_class = "Cursor", .type = .cursor, .allow_empty = true },
    .{ .name = "-sashpad", .db_name = "sashPad", .db_class = "SashPad", .type = .pixels, .default = "0" },
    .{ .name = "-sashrelief", .db_name = "sashRelief", .db_class = "Relief", .type = .relief, .default = "flat" },
    .{ .name = "-sashwidth", .db_name = "sashWidth", .db_class = "Width", .type = .pixels, .default = "3", .now9 = "2.25p" },
    .{ .name = "-showhandle", .db_name = "showHandle", .db_class = "ShowHandle", .type = .boolean, .default = "0" },
    .{ .name = "-width", .db_name = "width", .db_class = "Width", .type = .pixels, .allow_empty = true },
};

const s = ttk_widgets.s;

/// The options of `ttk::panedwindow`, in the order of `wish`.
const ttk_specs = options.withHidden(&[_]Spec{
    .{ .name = "-orient", .db_name = "orient", .db_class = "Orient", .type = .word, .default = "vertical", .words = &orient_words, .create_only = true },
    // Integers in Tk (TK_OPTION_INT of ttkPanedwindow.c).
    ttk_widgets.noEmpty(s("-width", "width", "Width", .int, "0")),
    ttk_widgets.noEmpty(s("-height", "height", "Height", .int, "0")),
    ttk_widgets.takefocus_none,
    s("-cursor", "cursor", "Cursor", .cursor, ""),
    s("-style", "style", "Style", .string, ""),
    .{ .name = "-class", .type = .string, .allow_empty = true, .create_only = true },
}, &specs);

pub const class: widget.Class = .{
    .command = "panedwindow",
    .tk_class = "Panedwindow",
    .role = "group",
    .specs = &specs,
    .init = init,
    .deinit = deinit,
    .configured = configured,
    .measure = measureSelf,
    .paint = paintPaned,
    .subcommand = subcommand,
    .cursor = cursorAt,
};

const ttk_subs = [_][]const u8{ "add", "configure", "cget", "forget", "identify", "insert", "instate", "pane", "panes", "sashpos", "state" };
pub const ttk_class = ttk_widgets.derive(class, "ttk::panedwindow", "TPanedwindow", ttk_specs, &ttk_subs, "*");

const Stretch = enum { always, first, last, middle, never };

const Pane = struct {
    w: *Widget,
    minsize: i32 = 0,
    padx: i32 = 0,
    pady: i32 = 0,
    /// The sides in the order n, e, s, w: bit 0 is n.
    sticky: u4 = 0b1111,
    stretch: Stretch = .last,
    /// `-width` and `-height`, or null. The text is owned.
    width: ?i32 = null,
    height: ?i32 = null,
    width_text: []u8 = &.{},
    height_text: []u8 = &.{},
    /// The texts of `-minsize`, `-padx`, and `-pady` with Tcl 9, which
    /// keeps them as given (paneOptionSpecs of tkPanedWindow.c of Tk 9.1).
    /// Empty: the number. Owned.
    pad_text: [3][]u8 = .{ &.{}, &.{}, &.{} },
    hide: bool = false,
    /// `-after` and `-before`: a pane of the same window, or null. Stored as in
    /// tkPanedWindow.c, ConfigurePanes, so that `paneconfigure` reports them.
    after: ?*Widget = null,
    before: ?*Widget = null,
    /// `-weight` of `ttk::panedwindow`.
    weight: i64 = 0,
    /// The size along the axis after a sash move, without the padding, or null.
    size: ?i32 = null,
    /// The request of a pane of `ttk::panedwindow` along the axis. A mapped pane does not change it.
    req_along: i32 = 0,
    req_seen: bool = false,
    /// The place of the pane along the axis and its size with the padding, from the last arrange.
    pos: i32 = 0,
    dim: i32 = 0,
    /// The corner of the sash after the pane, and of its handle, from the last arrange.
    sash: [2]i32 = .{ 0, 0 },
    handle: [2]i32 = .{ 0, 0 },
    /// The point of the last `sash mark`.
    mark: [2]i32 = .{ 0, 0 },
};

const Data = struct {
    panes: std.ArrayListUnmanaged(*Pane) = .empty,
    proxy: [2]i32 = .{ 0, 0 },
    proxy_shown: bool = false,
    /// The sash of a drag, and the distance of the pointer from its corner.
    drag: ?usize = null,
    drag_off: i32 = 0,
    /// The sash under the pointer, and the last one, which fades out.
    hot: ?usize = null,
    last_hot: ?usize = null,
    /// The fade of the hot sash: its start and its direction.
    fade_start: i64 = 0,
    fade_in: bool = false,
    fade_from: f32 = 0,
    /// The last arranged size along the axis of a `ttk::panedwindow`.
    last_avail: ?i32 = null,
    sash_part: paint.PartAnim = .{},
};

fn data(w: *const Widget) *Data {
    return @ptrCast(@alignCast(w.data.?));
}

fn init(w: *Widget) anyerror!void {
    const d = try w.app.gpa.create(Data);
    d.* = .{};
    w.data = d;
}

fn freePane(app: *App, p: *Pane) void {
    app.gpa.free(p.width_text);
    for (p.pad_text) |t| app.gpa.free(t);
    app.gpa.free(p.height_text);
    app.gpa.destroy(p);
}

fn deinit(w: *Widget) void {
    const d = data(w);
    for (d.panes.items) |p| freePane(w.app, p);
    d.panes.deinit(w.app.gpa);
    w.app.gpa.destroy(d);
    w.data = null;
}

fn configured(w: *Widget, changed: []const usize) ztcl.Error!void {
    for (changed) |i| {
        const n = w.class.specs[i].name;
        if (std.mem.eql(u8, n, "-orient")) {
            const d = data(w);
            for (d.panes.items) |p| p.size = null;
            d.last_avail = null;
        } else if (w.class.ttk and (std.mem.eql(u8, n, "-width") or std.mem.eql(u8, n, "-height"))) {
            placeSashesAtSize(w);
        }
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// A change of `-width` or `-height` places the sashes again for the size
/// that the option gives, or for the size of the window when the option is
/// 0, as PanedPostConfigure does with PlaceSashes (ttkPanedwindow.c). The
/// widget can be unmapped: `sashpos` then works from this size.
fn placeSashesAtSize(w: *Widget) void {
    const d = data(w);
    if (d.panes.items.len == 0) return;
    const hz = horizontal(w);
    const o = if (hz) options.get(w, "-width") else options.get(w, "-height");
    const own: i32 = switch (o.value) {
        .pixels => |v| @intCast(@min(v, num.max_px)),
        .int => |v| @intCast(std.math.clamp(v, 0, num.max_px)),
        else => 0,
    };
    const avail = if (own > 0) own else @max(if (hz) w.geom.w else w.geom.h, 0);
    // The panes keep their request first, so a new size changes only the share.
    for (d.panes.items) |p| if (!p.req_seen) {
        layout.measureNow(p.w);
        p.req_along = if (hz) p.w.req.w else p.w.req.h;
        p.req_seen = true;
    };
    stretchTtk(w, avail);
    for (d.panes.items) |p| p.size = p.dim;
    d.last_avail = avail;
}

// ---- Option values ----

fn horizontal(w: *const Widget) bool {
    const v = options.get(w, "-orient").value;
    return v == .word and v.word == 0;
}

fn pix(w: *const Widget, comptime name: []const u8) i32 {
    const v = options.get(w, name).value;
    return if (v == .pixels) v.pixels else 0;
}

fn flag(w: *const Widget, comptime name: []const u8) bool {
    const v = options.get(w, name).value;
    return v == .boolean and v.boolean;
}

fn bw(w: *const Widget) i32 {
    if (w.class.ttk) return 0;
    return @max(pix(w, "-borderwidth"), 0);
}

/// The thickness of a sash of `ttk::panedwindow`, from the default theme of `wish`.
const ttk_sash: i32 = 5;

/// The thickness of the sash of a `ttk::panedwindow`: `min-width` of the
/// part `::sash` of the theme, or 5 pixels as in Tk.
fn ttkSash(w: *const Widget) i32 {
    const app = w.app;
    const st = app.styles.compute(w, "sash", &w.style, app.env);
    return if (st.min_width > 0) st.min_width else ttk_sash;
}
/// The most weight of a pane of a ttk::panedwindow.
const max_weight: i64 = 1 << 20;

/// The sash slot, the offset of the sash in it, and the offset of the handle.
const SashGeo = struct { slot: i32, sash_off: i32, handle_off: i32, width: i32, handle: i32 };

fn sashGeo(w: *const Widget) SashGeo {
    if (w.class.ttk) {
        const t = ttkSash(w);
        return .{ .slot = t, .sash_off = 0, .handle_off = 0, .width = t, .handle = 0 };
    }
    const sw: i32 = @max(pix(w, "-sashwidth"), 0);
    const hs: i32 = @max(pix(w, "-handlesize"), 0);
    const pad: i32 = @max(pix(w, "-sashpad"), 0);
    if (flag(w, "-showhandle") and hs > sw) return .{ .slot = hs + 2 * pad, .sash_off = @divTrunc(hs - sw, 2) + pad, .handle_off = pad, .width = sw, .handle = hs };
    return .{ .slot = sw + 2 * pad, .sash_off = pad, .handle_off = @divTrunc(sw - hs, 2) + pad, .width = sw, .handle = hs };
}

/// The size of the pane along the axis with its padding, before a stretch.
fn baseDim(w: *const Widget, p: *const Pane) i32 {
    const hz = horizontal(w);
    if (w.class.ttk) return p.size orelse p.req_along;
    const content = p.size orelse (if (hz) (p.width orelse p.w.req.w) else (p.height orelse p.w.req.h));
    return @max(content + 2 * (if (hz) p.padx else p.pady), p.minsize);
}

fn crossDim(w: *const Widget, p: *const Pane) i32 {
    if (horizontal(w)) {
        if (w.class.ttk) return p.w.req.h;
        return (p.height orelse p.w.req.h) + 2 * p.pady;
    }
    if (w.class.ttk) return p.w.req.w;
    return (p.width orelse p.w.req.w) + 2 * p.padx;
}

// ---- The geometry manager ----

fn containerData(w: *const Widget) ?*Data {
    if (w.container_manager != &manager) return null;
    return data(w);
}

fn measure(w: *Widget) void {
    layout.setReq(w, reqSize(w));
}

/// The requested size: the panes and the sashes, or `-width` and `-height`.
fn reqSize(w: *Widget) geom.Size {
    const d = data(w);
    const hz = horizontal(w);
    const g = sashGeo(w);
    var along: i32 = 0;
    var cross: i32 = 0;
    var n: i32 = 0;
    for (d.panes.items) |p| {
        if (p.hide) continue;
        // A pane is a sibling or a cousin, so the measure of the
        // panedwindow can come first: `winfo reqwidth` after `add`.
        layout.measureNow(p.w);
        // As in Tk, only an unmapped pane (PaneRequest in ttkPanedwindow.c) changes its request.
        if (w.class.ttk and (!p.req_seen or !p.w.mapped)) {
            p.req_along = if (hz) p.w.req.w else p.w.req.h;
            p.req_seen = true;
        }
        // `ttk::panedwindow` asks for the requested sizes, also after a sash move.
        along += baseDim(w, p);
        cross = @max(cross, crossDim(w, p));
        n += 1;
    }
    if (n > 1) along += (n - 1) * g.slot;
    const b = bw(w);
    var size: geom.Size = if (hz) .{ .w = along + 2 * b, .h = cross + 2 * b } else .{ .w = cross + 2 * b, .h = along + 2 * b };
    const ow = options.get(w, "-width");
    const oh = options.get(w, "-height");
    if (ow.value == .pixels and (w.class.ttk and ow.value.pixels > 0 or !w.class.ttk and ow.set and ow.text.len > 0)) size.w = ow.value.pixels;
    if (oh.value == .pixels and (w.class.ttk and oh.value.pixels > 0 or !w.class.ttk and oh.set and oh.text.len > 0)) size.h = oh.value.pixels;
    // The sizes of a ttk panedwindow are integers.
    if (ow.value == .int and ow.value.int > 0) size.w = @intCast(@min(ow.value.int, num.max_px));
    if (oh.value == .int and oh.value.int > 0) size.h = @intCast(@min(oh.value.int, num.max_px));
    return size;
}

fn measureSelf(w: *Widget) geom.Size {
    return reqSize(w);
}

fn stretches(st: Stretch, i: usize, first: usize, last: usize) bool {
    return switch (st) {
        .always => true,
        .first => i == first,
        .last => i == last,
        .middle => i > first and i < last,
        .never => false,
    };
}

/// Sets `dim` of each shown pane of a `panedwindow`: its size, changed by the stretch.
fn stretchClassic(w: *Widget, avail: i32) void {
    const d = data(w);
    const g = sashGeo(w);
    var first: ?usize = null;
    var last: usize = 0;
    var total: i32 = 0;
    var n: i32 = 0;
    for (d.panes.items, 0..) |p, i| {
        if (p.hide) continue;
        if (first == null) first = i;
        last = i;
        p.dim = baseDim(w, p);
        total += p.dim;
        n += 1;
    }
    const f = first orelse return;
    if (n > 1) total += (n - 1) * g.slot;
    var reserve: i64 = avail - total;
    if (reserve == 0) return;
    var amount: i64 = 0;
    var count: i64 = 0;
    for (d.panes.items, 0..) |p, i| if (!p.hide and stretches(p.stretch, i, f, last)) {
        amount += p.dim - padAlong(w, p);
        count += 1;
    };
    if (count != 0) for (d.panes.items, 0..) |p, i| {
        if (p.hide or !stretches(p.stretch, i, f, last)) continue;
        const c = p.dim - padAlong(w, p);
        const delta: i64 = if (amount > 0) @divTrunc(reserve * c, amount) else @divTrunc(reserve, count);
        amount -= c;
        count -= 1;
        reserve -= delta;
        p.dim = @intCast(@max(@as(i64, p.dim) + delta, padAlong(w, p)));
    };
    // As in wish, a pane that does not fit after the stretch takes the
    // rest from the panes in order from the first, down to their padding.
    var over: i64 = -@as(i64, avail);
    for (d.panes.items) |p| {
        if (!p.hide) over += p.dim;
    }
    if (n > 1) over += (n - 1) * g.slot;
    for (d.panes.items) |p| {
        if (over <= 0) break;
        if (p.hide) continue;
        const cut = @min(over, p.dim - padAlong(w, p));
        if (cut <= 0) continue;
        p.dim -= @intCast(cut);
        over -= cut;
    }
}

/// The padding of a pane along the axis: the part of its size that a
/// stretch does not take.
fn padAlong(w: *const Widget, p: *const Pane) i32 {
    return 2 * (if (horizontal(w)) p.padx else p.pady);
}

/// Sets `dim` of each pane of a `ttk::panedwindow` from its size and the weights.
fn stretchTtk(w: *Widget, avail: i32) void {
    const d = data(w);
    const panes = d.panes.items;
    if (panes.len == 0) return;
    var total: i32 = @as(i32, @intCast(panes.len - 1)) * ttkSash(w);
    var weights: i64 = 0;
    for (panes) |p| {
        p.dim = baseDim(w, p);
        total += p.dim;
        weights += @max(p.weight, 0);
    }
    const delta: i64 = avail - total;
    if (delta == 0) return;
    if (weights == 0) {
        const p = panes[panes.len - 1];
        p.dim = @intCast(@max(@as(i64, p.dim) + delta, 0));
        return;
    }
    // Each weighted pane gets its share, rounded toward zero. The rest goes
    // one pixel at a time to the first weighted panes, or for a smaller
    // widget from the last weighted panes.
    var rest = delta;
    for (panes) |p| if (p.weight > 0) {
        const share = @divTrunc(delta * p.weight, weights);
        rest -= share;
        p.dim = @intCast(@as(i64, p.dim) + share);
    };
    var k: usize = 0;
    while (rest != 0 and k < panes.len) : (k += 1) {
        const p = if (rest > 0) panes[k] else panes[panes.len - 1 - k];
        if (p.weight <= 0) continue;
        p.dim += if (rest > 0) 1 else -1;
        rest += if (rest > 0) -1 else 1;
    }
    for (panes) |p| p.dim = @max(p.dim, 0);
}

fn arrange(w: *Widget) void {
    const d = data(w);
    const hz = horizontal(w);
    const b = bw(w);
    const g = sashGeo(w);
    const avail = @max((if (hz) w.geom.w else w.geom.h) - 2 * b, 0);
    const cross = @max((if (hz) w.geom.h else w.geom.w) - 2 * b, 0);
    if (w.class.ttk) {
        // The first arrange keeps the requested sizes. A later one adds the change of the size.
        if (d.last_avail != null or w.mapped) {
            stretchTtk(w, avail);
        } else {
            for (d.panes.items) |p| p.dim = baseDim(w, p);
        }
        if (w.mapped) d.last_avail = avail;
    } else if (w.mapped) {
        stretchClassic(w, avail);
    } else {
        // An unmapped panedwindow keeps the sizes that its panes ask for,
        // as in wish: `sash dragto` and `sash coord` work before a map.
        for (d.panes.items) |p| p.dim = baseDim(w, p);
    }
    var at = b;
    for (d.panes.items) |p| {
        if (p.hide) {
            layout.setMapped(p.w, false);
            continue;
        }
        p.pos = at;
        const hpad = if (w.class.ttk) 0 else p.padx;
        const vpad = if (w.class.ttk) 0 else p.pady;
        const handle_cross = b + pix(w, "-handlepad");
        if (hz) {
            p.sash = .{ at + p.dim + g.sash_off, b };
            p.handle = .{ at + p.dim + g.handle_off, handle_cross };
        } else {
            p.sash = .{ b, at + p.dim + g.sash_off };
            p.handle = .{ handle_cross, at + p.dim + g.handle_off };
        }
        // The cell of the pane inside its padding.
        var cell: geom.Rect = if (hz)
            .{ .x = at + hpad, .y = b + vpad, .w = p.dim - 2 * hpad, .h = cross - 2 * vpad }
        else
            .{ .x = b + hpad, .y = at + vpad, .w = cross - 2 * hpad, .h = p.dim - 2 * vpad };
        at += p.dim + g.slot;
        // A pane past the end of the widget is cut there.
        const end = b + avail;
        if (hz and cell.x + cell.w > end) cell.w = end - cell.x;
        if (!hz and cell.y + cell.h > end) cell.h = end - cell.y;
        if (cell.w <= 0 or cell.h <= 0) {
            layout.setMapped(p.w, false);
            continue;
        }
        var r = cell;
        if (!w.class.ttk) {
            const rw = p.width orelse p.w.req.w;
            const rh = p.height orelse p.w.req.h;
            const n = p.sticky & 1 != 0;
            const e = p.sticky & 2 != 0;
            const so = p.sticky & 4 != 0;
            const we = p.sticky & 8 != 0;
            if (!(e and we)) {
                r.w = @min(rw, cell.w);
                r.x = if (we) cell.x else if (e) cell.x + cell.w - r.w else cell.x + @divTrunc(cell.w - r.w, 2);
            }
            if (!(n and so)) {
                r.h = @min(rh, cell.h);
                r.y = if (n) cell.y else if (so) cell.y + cell.h - r.h else cell.y + @divTrunc(cell.h - r.h, 2);
            }
        }
        _ = layout.setGeomIn(w, p.w, r, w.mapped);
    }
}

fn indexOf(d: *const Data, c: *const Widget) ?usize {
    for (d.panes.items, 0..) |p, i| if (p.w == c) return i;
    return null;
}

fn forgetPane(w: *Widget, i: usize) void {
    const d = data(w);
    const p = d.panes.orderedRemove(i);
    const c = p.w;
    // tkPanedWindow.c, Unlink (bug 928413): no pane keeps a -after or -before of a window that leaves.
    for (d.panes.items) |q| {
        if (q.after == c) q.after = null;
        if (q.before == c) q.before = null;
    }
    if (c.manager == &manager) {
        c.manager = null;
        c.manager_data = null;
    }
    if (c.alive()) layout.setMapped(c, false);
    freePane(w.app, p);
    if (d.hot) |h| if (h + 1 >= d.panes.items.len) {
        d.hot = null;
    };
    d.drag = null;
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The manager forgets a pane widget that is deleted or that another manager takes.
fn forget(c: *Widget) void {
    const w: *Widget = @ptrCast(@alignCast(c.manager_data orelse return));
    c.manager_data = null;
    if (w.data == null) return;
    const i = indexOf(data(w), c) orelse return;
    forgetPane(w, i);
}

fn release(w: *Widget) void {
    if (w.data != null) {
        const d = data(w);
        while (d.panes.items.len > 0) forgetPane(w, d.panes.items.len - 1);
    }
    w.container_manager = null;
    w.container_data = null;
}

fn hasContent(w: *const Widget) bool {
    const d = containerData(w) orelse return false;
    return d.panes.items.len > 0;
}

fn propagates(_: *const Widget) bool {
    return true;
}

pub const manager: layout.Manager = .{ .name = "panedwindow", .measure = measure, .arrange = arrange, .forget = forget, .release = release, .has_content = hasContent, .propagates = propagates, .container_of = containerWidget };

/// The container of a pane: a pane can be a descendant of the parent of
/// the container, not only a child.
fn containerWidget(c: *const Widget) ?*Widget {
    return @ptrCast(@alignCast(c.manager_data orelse return null));
}

/// Makes the widget the manager of `c`, at the place `at` of the list.
fn manage(w: *Widget, c: *Widget, at: usize) ztcl.Error!*Pane {
    const it = w.app.it;
    // The pane leaves its old manager first: that manager may be the
    // one that holds `w` as a container, as when pack took the pane.
    // Another panedwindow lets go of it too (panedwindow-23.30a).
    if (c.manager) |m| if (m != &manager or c.manager_data != @as(?*anyopaque, w)) m.forget(c);
    if (w.container_manager != &manager) {
        try layout.claim(w, &manager);
        w.container_manager = &manager;
        w.container_data = w.data;
    }
    const p = try w.app.gpa.create(Pane);
    p.* = .{ .w = c };
    data(w).panes.insert(w.app.gpa, at, p) catch |e| {
        w.app.gpa.destroy(p);
        return e;
    };
    c.manager = &manager;
    c.forgotten = false;
    c.manager_data = w;
    _ = it;
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return p;
}

/// Checks that `c` can be a pane of `w`.
fn checkPane(it: *ztcl.Interp, w: *Widget, c: *Widget) ztcl.Error!void {
    if (w.class.ttk) {
        if (c == w or c.isToplevel() or !grid.isDescendant(w, c.parent.?)) return options.failMaintain(it, c.path, w.path);
        return;
    }
    // Tk 9 says "cannot" in place of "can't".
    const cant = if (it.tcl9()) "cannot" else "can't";
    if (c == w) return it.failCode("TK GEOMETRY SELF", "{s} add {s} to itself", .{ cant, c.path });
    if (c.isToplevel()) return it.failCode("TK GEOMETRY TOPLEVEL", "{s} add toplevel {s} to {s}", .{ cant, c.path, w.path });
    if (!grid.isDescendant(w, c.parent.?)) return it.fail("{s} add {s} to {s}", .{ cant, c.path, w.path });
}

// ---- Sash moves ----

/// Moves sash `i` of a `panedwindow` by `diff` along the axis.
fn moveSash(w: *Widget, i: usize, diff_in: i32) void {
    const d = data(w);
    const hz = horizontal(w);
    // Each shown pane keeps the size that it shows.
    for (d.panes.items) |p| if (!p.hide) {
        p.size = @max(p.dim - 2 * (if (hz) p.padx else p.pady), 0);
    };
    var diff = diff_in;
    if (diff == 0 or i + 1 >= d.panes.items.len) return;
    const panes = d.panes.items;
    // The pane that grows, and the panes that shrink, nearest first.
    if (diff > 0) {
        var room: i32 = 0;
        for (panes[i + 1 ..]) |p| if (!p.hide) {
            room += @max(p.size.? - p.minsize, 0);
        };
        diff = @min(diff, room);
        var left = diff;
        for (panes[i + 1 ..]) |p| {
            if (p.hide or left == 0) continue;
            const take = @min(left, @max(p.size.? - p.minsize, 0));
            p.size = p.size.? - take;
            left -= take;
        }
        var k: usize = i + 1;
        while (k > 0) : (k -= 1) if (!panes[k - 1].hide) {
            panes[k - 1].size = panes[k - 1].size.? + diff;
            break;
        };
    } else {
        var room: i32 = 0;
        for (panes[0 .. i + 1]) |p| if (!p.hide) {
            room += @max(p.size.? - p.minsize, 0);
        };
        diff = -@min(-diff, room);
        var left = -diff;
        var k: usize = i + 1;
        while (k > 0 and left > 0) : (k -= 1) {
            const p = panes[k - 1];
            if (p.hide) continue;
            const take = @min(left, @max(p.size.? - p.minsize, 0));
            p.size = p.size.? - take;
            left -= take;
        }
        for (panes[i + 1 ..]) |p| if (!p.hide) {
            p.size = p.size.? - diff;
            break;
        };
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// The position of sash `i` along the axis.
fn sashAt(w: *const Widget, i: usize) i32 {
    const p = data(w).panes.items[i];
    return if (horizontal(w)) p.sash[0] else p.sash[1];
}

/// Puts sash `i` at `pos` along the axis.
fn placeSash(w: *Widget, i: usize, pos: i32) i32 {
    if (w.class.ttk) return setSashpos(w, i, pos);
    // The layout of the last change is needed for the shown sizes.
    _ = layout.run(w.toplevel());
    moveSash(w, i, pos - sashAt(w, i));
    _ = layout.run(w.toplevel());
    return sashAt(w, i);
}

/// Whether a pass of the layout saw each pane of a `ttk::panedwindow`.
fn laidOut(w: *const Widget) bool {
    if (w.mapped) return true;
    for (data(w).panes.items) |p| if (!p.req_seen) return false;
    return true;
}

/// `sashpos i pos` of a `ttk::panedwindow`: the sash goes between its
/// neighbors, and pushes the sashes on each side that are too near.
fn setSashpos(w: *Widget, i: usize, pos_in: i32) i32 {
    const d = data(w);
    const panes = d.panes.items;
    const n = panes.len;
    var avail: i32 = @max(if (horizontal(w)) w.geom.w else w.geom.h, 0);
    // An unmapped widget has the size of its last placement of the sashes
    // (`placeSashesAtSize`), which `-width` or `-height` set.
    // It has no size before that.
    if (!w.mapped) avail = d.last_avail orelse 0;
    const t = ttkSash(w);
    // After the first layout the sashes have room at least. Before it the
    // size is 0, so a sash that moves down goes below 0, as in Tk.
    const count: i32 = @intCast(n - 1);
    if (laidOut(w)) avail = @max(avail, count * t);
    // The sash positions now, from the pane sizes.
    var at = std.ArrayListUnmanaged(i32).empty;
    defer at.deinit(w.app.gpa);
    for (0..n - 1) |k| at.append(w.app.gpa, ttkSashpos(w, k)) catch return pos_in;
    // A move up pushes the sashes above that are too near, down to the start
    // of the widget. A move down pushes the sashes below, up to its end.
    var want = pos_in;
    var k = i;
    if (pos_in < at.items[i]) {
        while (k == i or want < at.items[k]) : (k -= 1) {
            at.items[k] = @max(want, @as(i32, @intCast(k)) * t);
            want -|= t;
            if (k == 0) break;
        }
    } else while (k < n - 1 and (k == i or want > at.items[k])) : (k += 1) {
        at.items[k] = @min(want, avail - (count - @as(i32, @intCast(k))) * t);
        want +|= t;
    }
    var start: i32 = 0;
    for (panes, 0..) |p, j| {
        const end = if (j + 1 < n) at.items[j] else avail;
        p.dim = end - start;
        p.size = @max(p.dim, 0);
        start = end + t;
    }
    d.last_avail = avail;
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
    return at.items[i];
}

fn ttkSashpos(w: *const Widget, i: usize) i32 {
    const d = data(w);
    // Before the first layout of a shown widget, each sash is at 0, as in `wish`.
    if (d.last_avail == null) return if (laidOut(w)) @as(i32, @intCast(i)) * ttkSash(w) else 0;
    var x: i32 = 0;
    for (d.panes.items[0 .. i + 1]) |p| x += p.dim;
    return x + @as(i32, @intCast(i)) * ttkSash(w);
}

/// The sash at a point, and whether the point is on its handle.
const Hit = struct { index: usize, handle: bool };

fn hitAt(w: *const Widget, x: i32, y: i32) ?Hit {
    const d = data(w);
    const g = sashGeo(w);
    const hz = horizontal(w);
    if (d.panes.items.len < 2) return null;
    if (!w.class.ttk) {
        // tkPanedWindow.c, PanedWindowIdentifyCoords: along the sash the point
        // lies in [bd, size - bd], both ends in. The range along the axis
        // is the slot of the sash; Tk ends it at the handle, which differs
        // only when -handlesize is larger than -sashwidth.
        const size = if (w.mapped) w.geom else geom.Rect{ .x = 0, .y = 0, .w = w.req.w, .h = w.req.h };
        const cross = if (hz) y else x;
        const b = bw(w);
        if (cross < b or cross > (if (hz) size.h else size.w) - b) return null;
    }
    for (d.panes.items[0 .. d.panes.items.len - 1], 0..) |p, i| {
        if (p.hide) continue;
        if (w.class.ttk) {
            const at = ttkSashpos(w, i);
            const v = if (hz) x else y;
            if (v >= at and v < at + ttkSash(w)) return .{ .index = i, .handle = false };
            continue;
        }
        // The sash and its padding fill the slot. Inside it, the handle is
        // a range of the other axis.
        const v = if (hz) x else y;
        const cross = if (hz) y else x;
        const start = (if (hz) p.sash[0] else p.sash[1]) - g.sash_off;
        if (v < start or v > start + g.slot) continue;
        const hc = if (hz) p.handle[1] else p.handle[0];
        const on_handle = flag(w, "-showhandle") and cross >= hc and cross <= hc + g.handle;
        return .{ .index = i, .handle = on_handle };
    }
    return null;
}

// ---- The pointer shape and the paint ----

fn cursorAt(w: *const Widget) ?Cursor {
    const d = data(w);
    if (d.hot == null and d.drag == null) return null;
    const own = options.maybe(w, "-sashcursor");
    if (own) |slot| if (slot.text.len > 0) if (Cursor.fromTk(slot.text)) |c| return c;
    return if (horizontal(w)) .ew_resize else .ns_resize;
}

const fade_us: i64 = 120_000;

/// The progress of the fade of the hot sash, from 0 to 1.
fn fade(w: *Widget) f32 {
    const d = data(w);
    const app = w.app;
    if (anim.reduced(app)) return if (d.fade_in) 1 else 0;
    const since = app.platform.nowUs() - d.fade_start;
    const lin: f32 = if (since >= fade_us or app.part_end) 1 else @as(f32, @floatFromInt(since)) / @as(f32, @floatFromInt(fade_us));
    if (lin < 1) {
        app.anim_more = true;
        app.notePartMove(d.fade_start, .{ .duration_ms = @intCast(@divTrunc(fade_us, 1000)), .timing = easing.Timing.ease_out }, lin);
    }
    const p = easing.Timing.ease_out.eval(lin);
    return if (d.fade_in) d.fade_from + (1 - d.fade_from) * p else d.fade_from * (1 - p);
}

/// The shown fade of the hot sash, for the tests.
pub fn fadeOf(w: *Widget) f32 {
    return fade(w);
}

fn setHot(w: *Widget, hot: ?usize) void {
    const d = data(w);
    if (std.meta.eql(d.hot, hot)) return;
    const shown = if (d.hot != null) fade(w) else 0;
    if (d.hot != null) d.last_hot = d.hot;
    d.hot = hot;
    d.fade_from = if (hot != null) 0 else shown;
    d.fade_in = hot != null;
    d.fade_start = w.app.platform.nowUs();
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn sashRect(w: *const Widget, i: usize) geom.Rect {
    const d = data(w);
    const g = sashGeo(w);
    const b = bw(w);
    const hz = horizontal(w);
    const p = d.panes.items[i];
    const at = if (w.class.ttk) ttkSashpos(w, i) else if (hz) p.sash[0] else p.sash[1];
    if (hz) return .{ .x = at, .y = b, .w = g.width, .h = w.geom.h - 2 * b };
    return .{ .x = b, .y = at, .w = w.geom.w - 2 * b, .h = g.width };
}

/// The line in the middle of a sash rectangle.
fn lineOf(r: geom.Rect, hz: bool) geom.Rect {
    if (hz) return .{ .x = r.x + @divTrunc(r.w - 1, 2), .y = r.y, .w = 1, .h = r.h };
    return .{ .x = r.x, .y = r.y + @divTrunc(r.h - 1, 2), .w = r.w, .h = 1 };
}

fn paintPaned(w: *Widget, b: *scene.Builder) anyerror!void {
    const app = w.app;
    const st = anim.shown(app, w);
    try paint.box(w, b, st);
    const d = data(w);
    if (d.panes.items.len < 2) return;
    const hz = horizontal(w);
    const sash = paint.partStyle(w, "sash", &d.sash_part).style;
    const active = app.styles.compute(w, "sash-active", &w.style, app.env);
    const shown_hot = d.drag orelse d.hot;
    const t: f32 = if (d.drag != null) 1 else fade(w);
    // The last hot sash fades out after the pointer leaves it.
    const fading = if (shown_hot == null and t > 0) d.last_hot else shown_hot;
    for (d.panes.items[0 .. d.panes.items.len - 1], 0..) |p, i| {
        if (p.hide) continue;
        var next_shown = false;
        for (d.panes.items[i + 1 ..]) |q| if (!q.hide) {
            next_shown = true;
            break;
        };
        if (!next_shown) break;
        const r = sashRect(w, i);
        const first = b.scene.quads.items.len;
        if (fading != null and fading.? == i and t > 0) {
            const mixed = anim.mix(&sash, &active, t);
            try paint.styledBox(b, r, &mixed);
        } else {
            try paint.styledBox(b, lineOf(r, hz), &sash);
        }
        // The grip of a ttk sash: the part `::grip` of the theme, a small
        // box in the middle of the sash, so the sash is easy to see.
        // `min-width` is across the line and `min-height` is along it.
        if (w.class.ttk) {
            const grip = app.styles.compute(w, "grip", &w.style, app.env);
            if (grip.min_width > 0 and grip.min_height > 0) {
                const across = @min(grip.min_width, if (hz) r.w else r.h);
                const along = @min(grip.min_height, if (hz) r.h else r.w);
                const gr: geom.Rect = if (hz)
                    .{ .x = r.x + @divTrunc(r.w - across, 2), .y = r.y + @divTrunc(r.h - along, 2), .w = across, .h = along }
                else
                    .{ .x = r.x + @divTrunc(r.w - along, 2), .y = r.y + @divTrunc(r.h - across, 2), .w = along, .h = across };
                try paint.styledBox(b, gr, &grip);
            }
        }
        if (!w.class.ttk and flag(w, "-showhandle")) {
            const g = sashGeo(w);
            try paint.styledBox(b, .{ .x = p.handle[0], .y = p.handle[1], .w = g.handle, .h = g.handle }, &active);
        }
        if (d.drag) |di| if (di == i and opaqueDrag(w)) {
            const at: f32 = @floatFromInt((if (hz) b.off.x + r.x else b.off.y + r.y) + d.drag_off);
            const avail: i32 = if (hz) w.geom.w else w.geom.h;
            const here = if (hz) r.x else r.y;
            try app.addDrag(b, first, if (hz) 0 else 1, false, at, @floatFromInt(-here), @floatFromInt(avail - here));
        };
    }
    if (d.proxy_shown) {
        const g = sashGeo(w);
        const r: geom.Rect = if (hz) .{ .x = d.proxy[0], .y = d.proxy[1], .w = g.width, .h = w.geom.h - 2 * bw(w) } else .{ .x = d.proxy[0], .y = d.proxy[1], .w = w.geom.w - 2 * bw(w), .h = g.width };
        try paint.styledBox(b, r, &active);
    }
}

fn opaqueDrag(w: *const Widget) bool {
    return w.class.ttk or flag(w, "-opaqueresize");
}

// ---- The pane options of `panedwindow` ----

const pane_opts = [_][]const u8{ "-after", "-before", "-height", "-hide", "-minsize", "-padx", "-pady", "-sticky", "-stretch", "-width" };
const stretch_words = [_][]const u8{ "always", "first", "last", "middle", "never" };

fn parseSticky(it: *ztcl.Interp, text: []const u8) ztcl.Error!u4 {
    var v: u4 = 0;
    for (text) |c| switch (c) {
        'n', 'N' => v |= 1,
        'e', 'E' => v |= 2,
        's', 'S' => v |= 4,
        'w', 'W' => v |= 8,
        ' ', ',', '\t' => {},
        else => return it.failCode("TK VALUE STICKY", "bad stickyness value \"{s}\": must be a string containing zero or more of n, e, s, and w", .{text}),
    };
    return v;
}

fn stickyText(a: std.mem.Allocator, v: u4) ![]const u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    if (v & 1 != 0) try out.append(a, 'n');
    if (v & 2 != 0) try out.append(a, 'e');
    if (v & 4 != 0) try out.append(a, 's');
    if (v & 8 != 0) try out.append(a, 'w');
    return out.items;
}

fn parsePix(it: *ztcl.Interp, app: *App, text: []const u8) ztcl.Error!i32 {
    return parsePixOr(it, app, text, false);
}

/// A screen distance of a pane option. Tk 9 gives another message, with
/// `or ""` for an option that takes the empty string (-width, -height).
fn parsePixOr(it: *ztcl.Interp, app: *App, text: []const u8, empty_ok: bool) ztcl.Error!i32 {
    if (options.parsePixels(text, app.scaling)) |v| return v;
    if (it.tcl9()) return it.fail("expected screen distance {s}but got \"{s}\"", .{ if (empty_ok) "or \"\" " else "", text });
    return it.fail("bad screen distance \"{s}\"", .{text});
}

/// The parsed pane options of one command, before they change a pane.
const PaneOpts = struct {
    after: ?*Widget = null,
    before: ?*Widget = null,
    after_set: bool = false,
    before_set: bool = false,
    height: ?[]const u8 = null,
    width: ?[]const u8 = null,
    hide: ?bool = null,
    minsize: ?i32 = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
    /// The texts of `-minsize`, `-padx`, and `-pady`.
    pad_text: [3]?[]const u8 = .{ null, null, null },
    sticky: ?u4 = null,
    stretch: ?Stretch = null,
};

fn optIndex(it: *ztcl.Interp, name: []const u8) ztcl.Error!usize {
    for (pane_opts, 0..) |o, i| if (std.mem.eql(u8, o, name)) return i;
    var found: ?usize = null;
    for (pane_opts, 0..) |o, i| if (name.len > 1 and std.mem.startsWith(u8, o, name)) {
        if (found != null) return options.failCode(it, "TK LOOKUP OPTION", name, "unknown option \"{s}\"", .{name});
        found = i;
    };
    return found orelse options.failCode(it, "TK LOOKUP OPTION", name, "unknown option \"{s}\"", .{name});
}

/// The stretch word for a text: a full word or a unique prefix.
fn stretchWord(text: []const u8) ?Stretch {
    if (text.len == 0) return null;
    var found: ?Stretch = null;
    for (stretch_words) |wd| if (std.mem.startsWith(u8, wd, text)) {
        if (found != null) return null;
        found = std.meta.stringToEnum(Stretch, wd);
    };
    return found;
}

fn parsePaneOpts(it: *ztcl.Interp, w: *Widget, args: []const Value) ztcl.Error!PaneOpts {
    const app = w.app;
    var o: PaneOpts = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const name = try it.str(args[i]);
        const k = try optIndex(it, name);
        if (i + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        const text = try it.str(args[i + 1]);
        switch (k) {
            0, 1 => {
                const ref: ?*Widget = if (text.len == 0) null else app.find(text) orelse return options.badWindow(it, text);
                // tkPanedWindow.c, ConfigurePanes: a -after or -before window must be a pane.
                if (ref) |r| if (indexOf(data(w), r) == null) return options.failCode(it, "TK PANEDWINDOW UNMANAGED", null, "window \"{s}\" is not managed by {s}", .{ text, w.path });
                if (k == 0) {
                    o.after = ref;
                    o.after_set = true;
                } else {
                    o.before = ref;
                    o.before_set = true;
                }
            },
            2 => o.height = text,
            3 => o.hide = options.parseBool(text) orelse return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{text}),
            4 => {
                o.minsize = try parsePix(it, app, text);
                o.pad_text[0] = text;
            },
            5 => {
                o.padx = try parsePix(it, app, text);
                o.pad_text[1] = text;
            },
            6 => {
                o.pady = try parsePix(it, app, text);
                o.pad_text[2] = text;
            },
            7 => o.sticky = try parseSticky(it, text),
            8 => o.stretch = stretchWord(text) orelse return options.failWord(it, "stretch", text, &stretch_words, "always, first, last, middle, or never"),
            9 => o.width = text,
            else => unreachable,
        }
    }
    if (o.width) |t| if (t.len > 0) {
        _ = try parsePixOr(it, app, t, true);
    };
    if (o.height) |t| if (t.len > 0) {
        _ = try parsePixOr(it, app, t, true);
    };
    return o;
}

fn setText(app: *App, slot: *[]u8, v: *?i32, text: []const u8) !void {
    const copy = try app.gpa.dupe(u8, text);
    app.gpa.free(slot.*);
    slot.* = copy;
    v.* = if (text.len == 0) null else options.parsePixels(text, app.scaling);
}

fn applyPaneOpts(w: *Widget, p: *Pane, o: PaneOpts) !void {
    const app = w.app;
    if (o.minsize) |v| p.minsize = @max(v, 0);
    if (o.padx) |v| p.padx = @max(v, 0);
    if (o.pady) |v| p.pady = @max(v, 0);
    for (o.pad_text, &p.pad_text) |given, *slot| if (given) |t| {
        const copy = try app.gpa.dupe(u8, if (w.app.it.tcl9()) t else "");
        app.gpa.free(slot.*);
        slot.* = copy;
    };
    if (o.sticky) |v| p.sticky = v;
    if (o.stretch) |v| p.stretch = v;
    if (o.after_set) p.after = o.after;
    if (o.before_set) p.before = o.before;
    if (o.hide) |v| p.hide = v;
    if (o.width) |t| {
        try setText(app, &p.width_text, &p.width, t);
        if (horizontal(w)) p.size = null;
    }
    if (o.height) |t| {
        try setText(app, &p.height_text, &p.height, t);
        if (!horizontal(w)) p.size = null;
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
}

/// Moves pane `p` next to `o.after` or `o.before` when one is given.
fn reorder(w: *Widget, p: *Pane, o: PaneOpts) void {
    const ref = o.after orelse o.before orelse return;
    const d = data(w);
    if (ref == p.w) return;
    const ri = indexOf(d, ref) orelse return;
    const pi = indexOf(d, p.w).?;
    _ = d.panes.orderedRemove(pi);
    const ri2 = indexOf(d, ref) orelse ri;
    const at = if (o.after != null) ri2 + 1 else ri2;
    d.panes.insertAssumeCapacity(at, p);
}

fn paneText(a: std.mem.Allocator, p: *const Pane, k: usize) ![]const u8 {
    return switch (k) {
        0 => if (p.after) |r| r.path else "",
        1 => if (p.before) |r| r.path else "",
        2 => p.height_text,
        3 => if (p.hide) "1" else "0",
        4, 5, 6 => if (p.pad_text[k - 4].len > 0) p.pad_text[k - 4] else try std.fmt.allocPrint(a, "{d}", .{switch (k) {
            4 => p.minsize,
            5 => p.padx,
            else => p.pady,
        }}),
        7 => try stickyText(a, p.sticky),
        8 => @tagName(p.stretch),
        9 => p.width_text,
        else => unreachable,
    };
}

fn paneEntry(it: *ztcl.Interp, p: *const Pane, k: usize) ztcl.Error!Value {
    const a = it.alloc();
    const name = pane_opts[k];
    const val = try paneValue(it, p, k);
    const dflt: Value = switch (k) {
        3, 4, 5, 6 => .{ .int = 0 },
        7 => .{ .str = "nsew" },
        8 => .{ .str = "last" },
        else => Value.empty,
    };
    const db: [2][]const u8 = switch (k) {
        3 => .{ "hide", "Hide" },
        8 => .{ "stretch", "Stretch" },
        else => .{ "", "" },
    };
    const items = [_]Value{ .{ .str = name }, .{ .str = db[0] }, .{ .str = db[1] }, dflt, val };
    return ztcl.value.newList(a, &items);
}

fn paneValue(it: *ztcl.Interp, p: *const Pane, k: usize) ztcl.Error!Value {
    const text = try it.alloc().dupe(u8, try paneText(it.alloc(), p, k));
    // -after, -before, -sticky, and -stretch are words. The others are
    // numbers, as Tk reads them (ztk#2515).
    if (k == 0 or k == 1 or k == 7 or k == 8) return .{ .str = text };
    return kinds.intOf(text) orelse try kinds.doubleOf(it, text) orelse .{ .str = text };
}

// ---- The subcommands ----

const classic_subs = [_][]const u8{ "add", "cget", "configure", "forget", "identify", "panecget", "paneconfigure", "panes", "proxy", "sash" };

fn subcommand(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    if (w.class.ttk) return try ttkSub(w, it, argv);
    const app = w.app;
    const d = data(w);
    const k = try ttk_style.pick(it, try it.str(argv[1]), &classic_subs, "bad command");
    const a = it.alloc();
    switch (k) {
        0 => {
            if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} add widget ?widget ...?\"", .{w.path});
            var n: usize = 2;
            while (n < argv.len) : (n += 1) {
                const t = try it.str(argv[n]);
                if (t.len > 0 and t[0] == '-') break;
            }
            const o = try parsePaneOpts(it, w, argv[n..]);
            for (argv[2..n]) |v| {
                const c = app.find(try it.str(v)) orelse return options.badWindow(it, try it.str(v));
                try checkPane(it, w, c);
            }
            var last: ?*Widget = null;
            for (argv[2..n], 0..) |v, vi| {
                const c = app.find(try it.str(v)).?;
                // tkPanedWindow.c, ConfigurePanes: a window that the command names again is set one time.
                var dup = false;
                for (argv[2..][0..vi]) |u| if (app.find(try it.str(u)).? == c) {
                    dup = true;
                };
                if (dup) continue;
                var opts = o;
                // The windows of one command go in order after the first.
                if (last) |l| {
                    opts.after = l;
                    opts.before = null;
                }
                const p = if (indexOf(d, c)) |i| d.panes.items[i] else blk: {
                    const at = d.panes.items.len;
                    break :blk try manage(w, c, at);
                };
                try applyPaneOpts(w, p, o);
                try d.panes.ensureUnusedCapacity(app.gpa, 1);
                reorder(w, p, opts);
                last = c;
            }
            return Value.empty;
        },
        3 => {
            if (argv.len < 3) return options.failCode(it, "TCL WRONGARGS", null, "wrong # args: should be \"{s} forget widget ?widget ...?\"", .{w.path});
            for (argv[2..]) |v| {
                // wish gives the message of a bad window as the result,
                // with no error, and forgets no later window.
                const c = app.find(try it.str(v)) orelse return .{ .str = try std.fmt.allocPrint(it.alloc(), "bad window path name \"{s}\"", .{try it.str(v)}) };
                if (indexOf(d, c)) |i| {
                    forgetPane(w, i);
                    c.forgotten = true;
                }
            }
            return Value.empty;
        },
        4 => {
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify x y\"", .{w.path});
            _ = layout.run(w.toplevel());
            // An unmapped panedwindow shows the sashes of the sizes that its panes ask for.
            // Lay out at the requested size, the size that hitAt uses, and restore the size.
            if (!w.mapped) {
                const saved = w.geom;
                measure(w);
                w.geom = .{ .x = 0, .y = 0, .w = w.req.w, .h = w.req.h };
                arrange(w);
                w.geom = saved;
            }
            const hit = hitAt(w, @intCast(std.math.clamp(try it.int(argv[2]), -1 << 24, 1 << 24)), @intCast(std.math.clamp(try it.int(argv[3]), -1 << 24, 1 << 24))) orelse return Value.empty;
            const items = [_]Value{ .{ .int = @intCast(hit.index) }, .{ .str = if (hit.handle) "handle" else "sash" } };
            return try ztcl.value.newList(a, &items);
        },
        5 => {
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} panecget pane option\"", .{w.path});
            const path = try it.str(argv[2]);
            const c = app.find(path) orelse return options.badWindow(it, path);
            const i = indexOf(d, c) orelse return it.fail("not managed by this window", .{});
            const name = try it.str(argv[3]);
            const opt = optIndex(it, name) catch return it.fail("not managed by this window", .{});
            return try paneValue(it, d.panes.items[i], opt);
        },
        6 => {
            if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} paneconfigure pane {s}\"", .{ w.path, if (it.tcl9()) "?-option value ...?" else "?option? ?value option value ...?" });
            const path = try it.str(argv[2]);
            const c = app.find(path) orelse return options.badWindow(it, path);
            // tkPanedWindow.c, PanedWindowWidgetObjCmd: a query of a window that
            // this panedwindow does not manage is empty. A set takes the window.
            const found = indexOf(d, c);
            if (found == null and argv.len <= 4) return Value.empty;
            const o = if (argv.len > 4) try parsePaneOpts(it, w, argv[3..]) else PaneOpts{};
            if (found == null) try checkPane(it, w, c);
            const p = if (found) |i| d.panes.items[i] else try manage(w, c, d.panes.items.len);
            if (argv.len == 3) {
                var out: [pane_opts.len]Value = undefined;
                for (&out, 0..) |*slot, j| slot.* = try paneEntry(it, p, j);
                return try ztcl.value.newList(a, &out);
            }
            if (argv.len == 4) return try paneEntry(it, p, try optIndex(it, try it.str(argv[3])));
            try applyPaneOpts(w, p, o);
            try d.panes.ensureUnusedCapacity(app.gpa, 1);
            reorder(w, p, o);
            return Value.empty;
        },
        7 => {
            var out: std.ArrayListUnmanaged(Value) = .empty;
            for (d.panes.items) |p| try out.append(a, .{ .str = p.w.path });
            return try ztcl.value.newList(a, out.items);
        },
        8 => return try proxyCmd(w, it, argv),
        9 => return try sashCmd(w, it, argv),
        else => return null,
    }
}

fn coordArg(it: *ztcl.Interp, v: Value) ztcl.Error!i32 {
    return @intCast(std.math.clamp(try it.int(v), -1 << 24, 1 << 24));
}

fn pair(it: *ztcl.Interp, x: i32, y: i32) ztcl.Error!Value {
    const items = [_]Value{ .{ .int = x }, .{ .int = y } };
    return ztcl.value.newList(it.alloc(), &items);
}

fn proxyCmd(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} proxy option ?arg ...?\"", .{w.path});
    const d = data(w);
    const subs = [_][]const u8{ "coord", "forget", "place" };
    switch (try ttk_style.pick(it, try it.str(argv[2]), &subs, "bad option")) {
        0 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} proxy coord\"", .{w.path});
            return try pair(it, d.proxy[0], d.proxy[1]);
        },
        1 => {
            if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} proxy forget\"", .{w.path});
            d.proxy_shown = false;
        },
        else => {
            if (argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} proxy place x y\"", .{w.path});
            proxyPlace(w, try coordArg(it, argv[3]), try coordArg(it, argv[4]));
        },
    }
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    return Value.empty;
}

fn proxyPlace(w: *Widget, x: i32, y: i32) void {
    const d = data(w);
    const b = bw(w);
    const sw = sashGeo(w).width;
    if (horizontal(w)) {
        d.proxy = .{ std.math.clamp(x, 0, @max(w.geom.w - sw, 0)), b };
    } else {
        d.proxy = .{ b, std.math.clamp(y, 0, @max(w.geom.h - sw, 0)) };
    }
    d.proxy_shown = true;
    w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

fn sashIndex(w: *Widget, it: *ztcl.Interp, v: Value) ztcl.Error!usize {
    const i = try it.int(v);
    const n = data(w).panes.items.len;
    if (i < 0 or n < 2 or i >= n - 1) return it.fail("invalid sash index", .{});
    return @intCast(i);
}

fn sashCmd(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sash option ?arg ...?\"", .{w.path});
    const d = data(w);
    const subs = [_][]const u8{ "coord", "dragto", "mark", "place" };
    const k = try ttk_style.pick(it, try it.str(argv[2]), &subs, "bad option");
    switch (k) {
        0 => {
            if (argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sash coord index\"", .{w.path});
            const i = try sashIndex(w, it, argv[3]);
            _ = layout.run(w.toplevel());
            const p = d.panes.items[i];
            return try pair(it, p.sash[0], p.sash[1]);
        },
        2 => {
            if (argv.len != 4 and argv.len != 6) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sash mark index ?x y?\"", .{w.path});
            const i = try sashIndex(w, it, argv[3]);
            const p = d.panes.items[i];
            if (argv.len == 4) return try pair(it, p.mark[0], p.mark[1]);
            p.mark = .{ try coordArg(it, argv[4]), try coordArg(it, argv[5]) };
            return Value.empty;
        },
        else => {
            if (argv.len != 6) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sash {s} index x y\"", .{ w.path, subs[k] });
            const i = try sashIndex(w, it, argv[3]);
            const x = try coordArg(it, argv[4]);
            const y = try coordArg(it, argv[5]);
            const p = d.panes.items[i];
            const hz = horizontal(w);
            if (k == 1) {
                const diff = if (hz) x - p.mark[0] else y - p.mark[1];
                _ = layout.run(w.toplevel());
                moveSash(w, i, diff);
                p.mark = .{ x, y };
            } else {
                _ = placeSash(w, i, if (hz) x else y);
            }
            return Value.empty;
        },
    }
}

// ---- The subcommands of `ttk::panedwindow` ----

fn paneArg(w: *Widget, it: *ztcl.Interp, v: Value, insert: bool) ztcl.Error!usize {
    const d = data(w);
    const t = try it.str(v);
    const n = d.panes.items.len;
    // `end` is the index after the last pane: an insert puts a pane
    // there, and any other subcommand finds no pane at it.
    const i: i64 = if (std.mem.eql(u8, t, "end")) @intCast(n) else if (t.len > 0 and t[0] == '.') {
        const c = w.app.find(t) orelse return options.badManagedSpec(it, t);
        return indexOf(d, c) orelse it.failCode(if (it.tcl9()) "TTK MANAGED MANAGER" else "TTK SLAVE MANAGER", "{s} is not managed by {s}", .{ t, w.path });
    } else std.fmt.parseInt(i64, t, 10) catch
        // Tk 9.1 reads "", end-1, and a large integer as an index too.
        (if (it.tcl9()) options.managedIndex9(t, @as(i64, @intCast(n)) - 1 + @intFromBool(insert)) orelse return options.badManagedSpec(it, t) else return options.badManagedSpec(it, t));
    if (i < 0 or i > n or (!insert and i == n)) {
        if (it.tcl9()) return it.failCode("TTK MANAGED INDEX", "Managed window index \"{s}\" out of bounds", .{t});
        return it.failCode("TTK SLAVE INDEX", "Slave index {s} out of bounds", .{t});
    }
    return @intCast(i);
}

fn ttkPaneOpts(w: *Widget, it: *ztcl.Interp, p: ?*Pane, args: []const Value) ztcl.Error!?i64 {
    _ = w;
    _ = p;
    var weight: ?i64 = null;
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const name = try it.str(args[i]);
        if (!(name.len > 1 and std.mem.startsWith(u8, "-weight", name))) return it.fail("unknown option \"{s}\"", .{name});
        if (i + 1 >= args.len) return it.failCode("TK VALUE_MISSING", "value for \"{s}\" missing", .{name});
        // A weight above this limit has the limit: the sum of the weights
        // of the panes and the share of each pane stay inside 64 bits.
        const v = try it.int(args[i + 1]);
        if (v < 0) return it.failCode("TTK PANE WEIGHT", "-weight must be {s}", .{if (it.tcl9()) "non-negative" else "nonnegative"});
        weight = @min(v, max_weight);
    }
    return weight;
}

fn ttkSub(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!?Value {
    const app = w.app;
    const d = data(w);
    const name = try it.str(argv[1]);
    const a = it.alloc();
    if (std.mem.eql(u8, name, "add") or std.mem.eql(u8, name, "insert")) {
        const ins = name[0] == 'i';
        const first: usize = if (ins) 3 else 2;
        if (argv.len < first + 1 or (argv.len - first - 1) % 2 != 0) {
            if (ins) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} insert index {s} ?-option value ...?\"", .{ w.path, if (it.tcl9()) "window" else "slave" });
            return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} add window\"", .{w.path});
        }
        const path = try it.str(argv[first]);
        const c = app.find(path) orelse return options.badWindow(it, path);
        try checkPane(it, w, c);
        const weight = try ttkPaneOpts(w, it, null, argv[first + 1 ..]);
        if (!ins) {
            if (indexOf(d, c) != null) return it.fail("{s} already added", .{path});
            const p = try manage(w, c, d.panes.items.len);
            if (weight) |v| p.weight = v;
            return Value.empty;
        }
        var at = try paneArg(w, it, argv[2], true);
        if (indexOf(d, c)) |old| {
            const p = d.panes.orderedRemove(old);
            if (at > old) at -= 1;
            d.panes.insertAssumeCapacity(@min(at, d.panes.items.len), p);
            if (weight) |v| p.weight = v;
            w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            return Value.empty;
        }
        const p = try manage(w, c, @min(at, d.panes.items.len));
        if (weight) |v| p.weight = v;
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "forget")) {
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} forget pane\"", .{w.path});
        const i = try paneArg(w, it, argv[2], false);
        const c = data(w).panes.items[i].w;
        forgetPane(w, i);
        c.forgotten = true;
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "pane")) {
        if (argv.len < 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} pane pane ?-option value ...?\"", .{w.path});
        const p = d.panes.items[try paneArg(w, it, argv[2], false)];
        if (argv.len == 3) {
            const items = [_]Value{ .{ .str = "-weight" }, .{ .int = p.weight } };
            return try ztcl.value.newList(a, &items);
        }
        if (argv.len == 4) {
            _ = try ttkPaneOpts(w, it, p, &.{ argv[3], .{ .str = "0" } });
            return .{ .int = p.weight };
        }
        if (try ttkPaneOpts(w, it, p, argv[3..])) |v| p.weight = v;
        w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
        return Value.empty;
    }
    if (std.mem.eql(u8, name, "panes")) {
        if (argv.len != 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} panes \"", .{w.path});
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (d.panes.items) |p| try out.append(a, .{ .str = p.w.path });
        return try ztcl.value.newList(a, out.items);
    }
    if (std.mem.eql(u8, name, "sashpos")) {
        if (argv.len != 3 and argv.len != 4) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} sashpos index ?newpos?\"", .{w.path});
        const i = try options.intArg(it, argv[2]);
        if (i < 0 or d.panes.items.len < 2 or i >= d.panes.items.len - 1) return it.failCode("TTK PANE SASH_INDEX", "sash index {d} out of range", .{i});
        const idx: usize = @intCast(i);
        if (argv.len == 3) return .{ .int = ttkSashpos(w, idx) };
        return .{ .int = setSashpos(w, idx, try coordArg(it, argv[3])) };
    }
    if (std.mem.eql(u8, name, "identify")) {
        if (argv.len != 4 and argv.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"{s} identify ?what? x y\"", .{w.path});
        var element = false;
        if (argv.len == 5) {
            const what = [_][]const u8{ "element", "sash" };
            element = try ttk_style.pick(it, try it.str(argv[2]), &what, "bad option") == 0;
        }
        const hit = hitAt(w, try coordArg(it, argv[argv.len - 2]), try coordArg(it, argv[argv.len - 1])) orelse return Value.empty;
        if (element) return .{ .str = if (horizontal(w)) "hsash" else "vsash" };
        return .{ .int = @intCast(hit.index) };
    }
    return null;
}

// ---- The bindings ----

const Action = enum { press, motion, release, hover, leave };

/// `::ztk::priv::paned action path ?x y?`
fn cmdPaned(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 3) return it.wrongArgs("::ztk::priv::paned action window ?x y?");
    const act = std.meta.stringToEnum(Action, try it.str(argv[1])) orelse return it.fail("bad action", .{});
    const w = app.find(try it.str(argv[2])) orelse return Value.empty;
    if (w.class.paint != paintPaned) return Value.empty;
    const d = data(w);
    const hz = horizontal(w);
    var x: i32 = 0;
    var y: i32 = 0;
    if (argv.len >= 5) {
        x = try coordArg(it, argv[3]);
        y = try coordArg(it, argv[4]);
    }
    const along = if (hz) x else y;
    switch (act) {
        .press => {
            const hit = hitAt(w, x, y) orelse return Value.empty;
            const i = hit.index;
            const at = if (w.class.ttk) ttkSashpos(w, i) else sashAt(w, i);
            d.drag = i;
            d.drag_off = along - at;
            if (!opaqueDrag(w)) proxyPlace(w, if (hz) at else 0, if (hz) 0 else at);
            setHot(w, i);
        },
        .motion => {
            const i = d.drag orelse {
                setHot(w, if (hitAt(w, x, y)) |h| h.index else null);
                return Value.empty;
            };
            const pos = along - d.drag_off;
            if (opaqueDrag(w)) {
                _ = placeSash(w, i, pos);
            } else proxyPlace(w, if (hz) pos else 0, if (hz) 0 else pos);
        },
        .release => {
            const i = d.drag orelse return Value.empty;
            if (!opaqueDrag(w)) {
                _ = placeSash(w, i, if (hz) d.proxy[0] else d.proxy[1]);
                d.proxy_shown = false;
            }
            d.drag = null;
            setHot(w, if (hitAt(w, x, y)) |h| h.index else null);
            w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        },
        .hover => if (d.drag == null) setHot(w, if (hitAt(w, x, y)) |h| h.index else null),
        .leave => if (d.drag == null) setHot(w, null),
    }
    return Value.empty;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("panedwindow", widget.classCommand(&class));
    // Tk also has the classic widget as `tk::panedwindow`.
    try it.register("tk::panedwindow", widget.classCommand(&class));
    try app.classes.put(app.gpa, "panedwindow", &class);
    try it.register("ttk::panedwindow", widget.classCommand(&ttk_class));
    try app.classes.put(app.gpa, "ttk::panedwindow", &ttk_class);
    try it.register("ztk::priv::paned", cmdPaned);
    _ = try it.eval(
        \\foreach ztk_class {Panedwindow TPanedwindow} {
        \\    bind $ztk_class <Button-1> {::ztk::priv::paned press %W %x %y}
        \\    bind $ztk_class <B1-Motion> {::ztk::priv::paned motion %W %x %y}
        \\    bind $ztk_class <ButtonRelease-1> {::ztk::priv::paned release %W %x %y}
        \\    bind $ztk_class <Motion> {::ztk::priv::paned hover %W %x %y}
        \\    bind $ztk_class <Leave> {::ztk::priv::paned leave %W}
        \\}
        \\bind Panedwindow <Button-2> {::ztk::priv::paned press %W %x %y}
        \\bind Panedwindow <B2-Motion> {::ztk::priv::paned motion %W %x %y}
        \\bind Panedwindow <ButtonRelease-2> {::ztk::priv::paned release %W %x %y}
        \\unset ztk_class
    );
}
