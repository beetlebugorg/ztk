//! The `flex` geometry manager: the flex layout of CSS for the children
//! of a container (docs/flex.md, docs/dev/css-layout.md). The math is in
//! `flex_solve.zig`. This file builds the input of the solver from the
//! widgets, sets the geometry of the items, and has the command.
//!
//! A container has a list of items. An item comes from the command
//! (`flex .bar.x -grow 1`) or from the style of the container: a
//! container with `display: flex` manages each child that has no manager,
//! in the order of creation, when the layout pass measures it (`sync`).
//! In such a container each item, also an item of the command, has its
//! place in the order of creation of the children, as in CSS (#944); a
//! container with no `display: flex` keeps the order of the command.
//! An option of the command wins over the CSS value of the same property.
//! The CSS items do not count as content for `layout.claim`, so `pack` or
//! `grid` of a child becomes the manager of a container that has only CSS items. The
//! requested size of an item is its content size for `flex-basis: auto`.
//! The requested size of the container puts each item on one line, with
//! the gaps, the margins, the padding, and the insets. A container that
//! wraps has a height for its width: after a solve it measures the cross
//! size of its lines at its main size, and when that differs from its
//! request, it flags itself and its ancestors for one more measure.
//!
//! A resize must be cheap. The container keeps the memory of the solver
//! and the input of each item, so a relayout allocates nothing. Each
//! change of the items, of their sizes, or of the options measures the
//! container again and marks it stale. `arrange` skips the solve when the
//! container is not stale and has the same size, insets, and map state.
//! An item with `display: none` in its own style stays in the list, but
//! the solver does not see it: it takes no space, makes no gap, and is
//! not mapped. A change of its style back to another value shows it at
//! its place in the list.
//! An item outside the box of its container is not mapped, because a
//! widget is clipped to its parent, so its content gets no layout and no
//! paint. `layout.setGeom` skips each item whose rectangle is the same,
//! so such an item gets no paint and no `<Configure>`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const sort = @import("base/sort.zig");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const options = @import("options.zig");
const grid = @import("grid.zig");
const css_value = @import("css/value.zig");
const solve = @import("flex_solve.zig");
const grid_solve = @import("grid_solve.zig");
const style = @import("style.zig");
const scroll = @import("scroll.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

/// The flex options of one widget. A null option uses the CSS value.
pub const Entry = struct {
    in: *Widget,
    /// True while flex manages the widget.
    managed: bool = false,
    /// True when the style of the container took the widget.
    css: bool = false,
    /// True after `flex forget`: the style of the container does not take
    /// the widget again.
    excluded: bool = false,
    grow: ?f32 = null,
    shrink: ?f32 = null,
    /// -1 is `auto`.
    basis: ?i32 = null,
    align_self: ?solve.Align = null,
    order: ?i32 = null,
    /// Top, right, bottom, left.
    margin: ?[4]i32 = null,
};

/// The item list and the options of a container.
pub const Container = struct {
    list: std.ArrayListUnmanaged(*Widget) = .empty,
    propagate: bool = true,
    direction: ?solve.Direction = null,
    wrap: ?solve.Wrap = null,
    justify: ?solve.Justify = null,
    align_items: ?solve.Align = null,
    align_content: ?solve.Content = null,
    /// The row gap and the column gap.
    gap: ?[2]i32 = null,
    /// Top, right, bottom, left, inside the insets of the style.
    padding: [4]i32 = .{ 0, 0, 0, 0 },
    /// The memory of the solver, the input of each item, and the result.
    /// A container keeps them, so a relayout allocates nothing.
    scratch: solve.Scratch = .{},
    grid_scratch: grid_solve.Scratch = .{},
    /// The tracks that a parent grid gives a subgrid on each axis, in
    /// pixels, and its gap there.
    sub: [2]grid_solve.Tracks = .{ .{}, .{} },
    sub_gap: [2]f64 = .{ 0, 0 },
    items: std.ArrayListUnmanaged(solve.Item) = .empty,
    rects: std.ArrayListUnmanaged(solve.Rect) = .empty,
    /// The count of solves of `arrange`, for the tests.
    solves: u64 = 0,
    /// False when the items, their sizes, and the options are the same
    /// as at the last solve. Each such change measures the container
    /// again, and `measure` sets the flag.
    stale: bool = true,
    /// The size, the insets, and the map state of the last solve.
    last: [5]i32 = .{ -1, -1, -1, -1, -1 },
    /// The main size of the content box at the last solve, or -1 before
    /// the first. A container that wraps measures its cross size at it.
    main: i32 = -1,
    /// True when an item of the last `fill` has a ratio, and the width of
    /// the content box at the last solve then, or -1: the container asks
    /// for the height of its items at that width.
    ratio: bool = false,
    ratio_w: i32 = -1,
    /// True when an item joined the list since its last sort. With
    /// `display: flex`, `sync` sorts the list by `Widget.serial`.
    unsorted: bool = false,
    /// The views of the x axis and the y axis of a container that
    /// scrolls, in the pixels of the widget, and two views that never
    /// move, for an axis that the user does not scroll.
    views: [2]scroll.View = .{ .{ .elastic = true }, .{ .elastic = true } },
    still: [2]scroll.View = .{ .{}, .{} },
    /// The offsets of the last placement of the items.
    placed: [2]i32 = .{ 0, 0 },
    /// The time of the last scroll of the user, for the thumbs.
    flash_us: i64 = std.math.minInt(i64) / 2,

    fn deinit(c: *Container, gpa: std.mem.Allocator) void {
        c.list.deinit(gpa);
        c.scratch.deinit(gpa);
        c.grid_scratch.deinit(gpa);
        c.items.deinit(gpa);
        c.rects.deinit(gpa);
    }

    /// Fills `items` from the widgets of the list that are not hidden.
    /// On the axis `auto_min`, the axis that the container scrolls, an
    /// item does not shrink below its content size, or its size when
    /// that is smaller: the automatic minimum size of CSS.
    /// `avail`, the content box of the container, gives the lengths in
    /// percent. In the measure an axis that is not known is null: a size
    /// in percent of it is `auto`, and a margin in percent is 0, as in
    /// CSS.
    fn fill(c: *Container, gpa: std.mem.Allocator, areas: *const css_value.Areas, auto_min: ?u1, avail: Avail, main: u1) ![]solve.Item {
        try c.items.resize(gpa, c.list.items.len);
        var n: usize = 0;
        c.ratio = false;
        for (c.list.items) |s| {
            if (hidden(s)) continue;
            var it = itemOf(s);
            if (it.ratio > 0) c.ratio = true;
            // `grid-area: NAME` gives the lines of the area of the name
            // in `grid-template-areas` of the container.
            if (s.style.flex.area != 0) if (areas.find(s.style.flex.area)) |ar| {
                for (&it.place, ar.lines) |*pl, l| pl.* = .{ .start = .{ .line = l[0] }, .end = .{ .line = l[1] } };
            };
            percents(&it, s, avail, main);
            // An item that clips or scrolls itself has no automatic
            // minimum, as in CSS: it can shrink and scroll its own items.
            if (auto_min) |a| {
                if (!clips(s)) it.auto_min = a;
                if (!clips(s)) it.min[a] = @max(it.min[a], @min(it.content[a], it.size[a] orelse it.content[a]));
            }
            c.items.items[n] = it;
            n += 1;
        }
        c.items.shrinkRetainingCapacity(n);
        return c.items.items;
    }
};

fn entryOf(w: *const Widget) ?*Entry {
    return @ptrCast(@alignCast(w.flex_data orelse return null));
}

fn containerOf(w: *const Widget) ?*Container {
    if (w.container_manager != &manager) return null;
    return @ptrCast(@alignCast(w.container_data orelse return null));
}

fn newContainer(w: *Widget) !*Container {
    const c = try w.app.gpa.create(Container);
    c.* = .{};
    w.container_data = c;
    w.container_manager = &manager;
    return c;
}

fn ensureContainer(w: *Widget) !*Container {
    if (containerOf(w)) |c| return c;
    try layout.claim(w, &manager);
    return newContainer(w);
}

fn entryFor(s: *Widget, in: *Widget) !*Entry {
    if (entryOf(s)) |e| return e;
    const e = try s.app.gpa.create(Entry);
    e.* = .{ .in = in };
    s.flex_data = e;
    return e;
}

/// Only the items of the command count as content, so another manager
/// can manage a container that has CSS items only.
fn hasContent(w: *const Widget) bool {
    const c = containerOf(w) orelse return false;
    for (c.list.items) |s| if (!entryOf(s).?.css) return true;
    return false;
}

fn propagates(w: *const Widget) bool {
    const c = containerOf(w) orelse return true;
    return c.propagate;
}

fn containerWidget(w: *const Widget) ?*Widget {
    const e = entryOf(w) orelse return null;
    return e.in;
}

/// Makes the items of a container follow its style: with `display: flex`
/// it manages each child with no manager, and without it the container
/// lets go of its CSS items. The layout pass calls it before the measure
/// of each widget.
pub fn sync(w: *Widget) void {
    w.app.ensureStyle(w);
    const c0 = containerOf(w);
    const on = w.style.flex.display or w.style.flex.grid;
    if (!on and c0 == null) return;
    if (!on) {
        const c = c0 orelse return;
        var i: usize = c.list.items.len;
        while (i > 0) {
            i -= 1;
            const s = c.list.items[i];
            if (entryOf(s).?.css) forgetWidget(s);
        }
        return;
    }
    const c = c0 orelse blk: {
        // Another manager with content keeps the container.
        if (layout.hasContent(w)) return;
        while (w.container_manager) |m| m.release(w);
        break :blk newContainer(w) catch return;
    };
    for (w.children.items) |s| {
        if (s.manager != null or s.isToplevel() or !s.alive() or s.forgotten) continue;
        if (entryOf(s)) |e| if (e.excluded) continue;
        const e = entryFor(s, w) catch return;
        c.list.append(w.app.gpa, s) catch return;
        c.unsorted = true;
        e.* = .{ .in = w, .managed = true, .css = true, .grow = e.grow, .shrink = e.shrink, .basis = e.basis, .align_self = e.align_self, .order = e.order, .margin = e.margin };
        s.manager = &manager;
        s.dirty.layout = true;
        w.dirty.layout = true;
    }
    // The items of the command and of the style follow the order of
    // creation of the children, as in CSS, so an item that the command
    // adds before the first style pass, or again after `flex forget`,
    // keeps its place among its siblings (#944).
    if (c.unsorted) {
        c.unsorted = false;
        sort.stable(*Widget, c.list.items, {}, bySerial);
        c.stale = true;
        w.dirty.layout = true;
    }
}

fn bySerial(_: void, a: *Widget, b: *Widget) bool {
    return a.serial < b.serial;
}

/// The width and the height of the content box of a container, each null
/// when it is not known.
const Avail = [2]?f64;

fn configOf(w: *Widget, c: *const Container, avail: Avail) solve.Container {
    const f = &w.style.flex;
    var gap = c.gap orelse .{ f.row_gap, f.column_gap };
    // A gap in percent: of the height for the row gap, of the width for
    // the column gap. With no size yet (the measure), it is 0.
    if (c.gap == null) {
        if (f.pct.row_gap >= 0) gap[0] = if (avail[1]) |h| toPx(snap(@as(f64, f.pct.row_gap) * h)) else 0;
        if (f.pct.column_gap >= 0) gap[1] = if (avail[0]) |x| toPx(snap(@as(f64, f.pct.column_gap) * x)) else 0;
    }
    return .{
        .direction = c.direction orelse f.direction,
        .wrap = c.wrap orelse f.wrap,
        .justify = c.justify orelse f.justify,
        .align_items = c.align_items orelse f.align_items,
        .align_content = c.align_content orelse f.align_content,
        .row_gap = @floatFromInt(gap[0]),
        .column_gap = @floatFromInt(gap[1]),
    };
}

fn opt(v: i32) ?f64 {
    return if (v < 0) null else @floatFromInt(v);
}

/// True when the style of an item has `display: none`.
fn hidden(s: *Widget) bool {
    s.app.ensureStyle(s);
    return s.style.flex.none;
}

fn itemOf(s: *Widget) solve.Item {
    s.app.ensureStyle(s);
    const e = entryOf(s).?;
    const f = &s.style.flex;
    const m = e.margin orelse .{ f.margin.top, f.margin.right, f.margin.bottom, f.margin.left };
    const basis = e.basis orelse f.basis;
    return .{
        .content = .{ @floatFromInt(widget_mod.layoutWidth(s)), @floatFromInt(s.req.h) },
        .size = .{ opt(f.width), opt(f.height) },
        .min = .{ @floatFromInt(s.style.min_width), @floatFromInt(s.style.min_height) },
        .max = .{ opt(f.max_width), opt(f.max_height) },
        .basis = opt(basis),
        .grow = e.grow orelse f.grow,
        .shrink = e.shrink orelse f.shrink,
        .margin = .{ @floatFromInt(m[0]), @floatFromInt(m[1]), @floatFromInt(m[2]), @floatFromInt(m[3]) },
        .align_self = e.align_self orelse f.align_self,
        .order = e.order orelse f.order,
        .place = f.place,
        .justify_self = f.justify_self,
        .ratio = if (f.ratio[1] > 0) @as(f64, f.ratio[0]) / f.ratio[1] else 0,
    };
}

/// Puts the lengths in percent of the style of an item into its input.
/// An option of the command wins, as over a length in pixels.
fn percents(it: *solve.Item, s: *Widget, avail: Avail, main: u1) void {
    const p = &s.style.flex.pct;
    // The product is snapped to 1/1024 of a pixel: 10% in f32 is a bit
    // more than 0.1, and the solver rounds a size up.
    const of = struct {
        fn f(x: f32, size: f64) f64 {
            return snap(@as(f64, x) * size);
        }
    }.f;
    const e = entryOf(s).?;
    if (e.margin == null) for (p.margin, 0..) |pc, k| {
        if (pc) |m| it.margin[k] = if (avail[0]) |w| of(m, w) else 0;
    };
    if (avail[0]) |w| {
        padPercent(it, s, w, avail[1] != null);
        if (p.width >= 0) it.size[0] = of(p.width, w);
        if (p.min_width >= 0) it.min[0] = of(p.min_width, w);
        if (p.max_width >= 0) it.max[0] = of(p.max_width, w);
    }
    if (avail[1]) |h| {
        if (p.height >= 0) it.size[1] = of(p.height, h);
        if (p.min_height >= 0) it.min[1] = of(p.min_height, h);
        if (p.max_height >= 0) it.max[1] = of(p.max_height, h);
    }
    if (p.basis >= 0 and e.basis == null) if (avail[main]) |size| {
        it.basis = of(p.basis, size);
    };
}

/// The padding in percent of the width `w` of the container. The content
/// size of the item grows or shrinks by the change, and with `set`, in
/// the arrange step, the widget takes the padding.
fn padPercent(it: *solve.Item, s: *Widget, w: f64, set: bool) void {
    const p = &s.style.flex.pct;
    if (p.padding[0] < 0 and p.padding[1] < 0 and p.padding[2] < 0 and p.padding[3] < 0) return;
    const old = s.style.padding;
    var side: [4]i32 = .{ old.top, old.right, old.bottom, old.left };
    for (&side, p.padding) |*o, pc| if (pc >= 0) {
        o.* = toPx(snap(@as(f64, pc) * w));
    };
    it.content[0] += @floatFromInt((side[1] + side[3]) - (old.right + old.left));
    it.content[1] += @floatFromInt((side[0] + side[2]) - (old.top + old.bottom));
    const now: geom.Insets = .{ .top = side[0], .right = side[1], .bottom = side[2], .left = side[3] };
    if (!set or std.meta.eql(now, old)) return;
    s.style.padding = now;
    // The items of the widget move, and its request changes.
    s.invalidate(.{ .layout = true, .measure = true });
}

fn snap(v: f64) f64 {
    return @round(v * 1024) / 1024;
}

/// The main axis of a container: 0 for a row, 1 for a column.
fn mainAxis(cfg: solve.Container) u1 {
    return if (cfg.direction == .row or cfg.direction == .row_reverse) 0 else 1;
}

/// The input of the grid solver from the style of the container.
/// Gives each item of the grid `w` with `subgrid` the sizes of the
/// tracks of its span, as tracks in pixels, and the gap of the grid. An
/// item whose tracks change lays out again.
fn subgrids(w: *Widget, c: *Container, g: grid_solve.Container) void {
    var n: usize = 0;
    for (c.list.items) |s| {
        if (hidden(s)) continue;
        defer n += 1;
        const sf = &s.style.flex;
        if (!sf.grid or !(sf.subgrid[0] or sf.subgrid[1])) continue;
        const sc = containerOf(s) orelse continue;
        var changed = false;
        for (0..2) |k| {
            const a: u1 = @intCast(k);
            if (!sf.subgrid[a]) continue;
            var ts: grid_solve.Tracks = .{};
            for (c.grid_scratch.itemTracks(n, a)) |x| {
                if (ts.len == grid_solve.max_tracks) break;
                ts.t[ts.len] = .{ .kind = .px, .v = x };
                ts.len += 1;
            }
            const gap = if (a == 0) g.column_gap else g.row_gap;
            if (!std.meta.eql(ts, sc.sub[a]) or gap != sc.sub_gap[a]) changed = true;
            sc.sub[a] = ts;
            sc.sub_gap[a] = gap;
        }
        if (changed) {
            sc.stale = true;
            s.invalidate(.{ .layout = true });
        }
    }
    _ = w;
}

fn gridOf(w: *Widget, cfg: solve.Container) grid_solve.Container {
    const f = &w.style.flex;
    if (f.subgrid[0] or f.subgrid[1]) if (containerOf(w)) |c| {
        var g = gridPlain(w, cfg);
        if (f.subgrid[0]) {
            g.columns = c.sub[0];
            g.column_gap = c.sub_gap[0];
        }
        if (f.subgrid[1]) {
            g.rows = c.sub[1];
            g.row_gap = c.sub_gap[1];
        }
        return g;
    };
    return gridPlain(w, cfg);
}

fn gridPlain(w: *Widget, cfg: solve.Container) grid_solve.Container {
    const f = &w.style.flex;
    return .{ .columns = f.columns, .rows = f.rows, .auto_columns = f.auto_columns, .auto_rows = f.auto_rows, .row_gap = cfg.row_gap, .column_gap = cfg.column_gap, .align_items = cfg.align_items, .flow_column = f.flow_column, .dense = f.dense, .justify_items = f.justify_items };
}

fn innerInsets(w: *Widget, c: *const Container) geom.Insets {
    var i = layout.insets(w);
    i.top = num.add(i.top, c.padding[0]);
    i.right = num.add(i.right, c.padding[1]);
    i.bottom = num.add(i.bottom, c.padding[2]);
    i.left = num.add(i.left, c.padding[3]);
    return i;
}

fn toPx(v: f64) i32 {
    if (!(v > 0)) return 0;
    if (v > @as(f64, @floatFromInt(num.max_px))) return num.max_px;
    return @intFromFloat(@ceil(v));
}

fn measure(w: *Widget) void {
    const c = containerOf(w) orelse return;
    c.stale = true;
    if (!c.propagate or c.list.items.len == 0) return;
    const cfg = configOf(w, c, .{ null, null });
    const items = c.fill(w.app.gpa, &w.style.flex.areas, autoMin(w, cfg), .{ null, null }, mainAxis(cfg)) catch return;
    if (w.style.flex.grid) {
        var size = grid_solve.measure(w.app.gpa, &c.grid_scratch, gridOf(w, cfg), items) catch return;
        if (heightAt(w, c)) |x| size[1] = x;
        const ins = innerInsets(w, c);
        layout.setReq(w, .{ .w = num.add(toPx(size[0]), ins.horizontal()), .h = num.add(toPx(size[1]), ins.vertical()) });
        return;
    }
    var size = solve.measure(cfg, items);
    // Height for width: once the main size is known, a container that
    // wraps asks for the cross size of its lines at that size.
    if (cfg.wrap != .nowrap and c.main >= 0) {
        const m = mainAxis(cfg);
        size[1 - m] = crossOf(w, c, m, @floatFromInt(c.main)) catch size[1 - m];
    }
    if (heightAt(w, c)) |x| size[1] = x;
    const ins = innerInsets(w, c);
    layout.setReq(w, .{ .w = num.add(toPx(size[0]), ins.horizontal()), .h = num.add(toPx(size[1]), ins.vertical()) });
}

/// The cross size of a container that wraps, at the size `size` of its
/// main axis `m`. A length in percent of that axis counts here, since it
/// can change the lines. It fills `items` again.
fn crossOf(w: *Widget, c: *Container, m: u1, size: f64) !f64 {
    var avail: Avail = .{ null, null };
    avail[m] = size;
    const cfg = configOf(w, c, avail);
    const items = try c.fill(w.app.gpa, &w.style.flex.areas, autoMin(w, cfg), avail, m);
    return solve.crossAt(w.app.gpa, &c.scratch, cfg, items, size);
}

/// The height of the content of a container that has an item with
/// `aspect-ratio`, at the width of its last solve. Null with no such item
/// and before the first solve. It fills the items again, with the lengths
/// in percent of that width.
fn heightAt(w: *Widget, c: *Container) ?f64 {
    if (!c.ratio or c.ratio_w < 0) return null;
    const width: f64 = @floatFromInt(c.ratio_w);
    const cfg = configOf(w, c, .{ width, null });
    const items = c.fill(w.app.gpa, &w.style.flex.areas, if (w.style.flex.grid) null else autoMin(w, cfg), .{ width, null }, mainAxis(cfg)) catch return null;
    if (w.style.flex.grid) return grid_solve.heightAt(w.app.gpa, &c.grid_scratch, gridOf(w, cfg), items, width) catch null;
    return solve.heightAt(w.app.gpa, &c.scratch, cfg, items, width) catch null;
}

/// A container with an item that has a ratio measures its height again
/// when its width changes. The height does not change the width of its
/// content box in a row, a column, or a grid, so the next pass ends it.
/// `layout.run` limits the passes.
fn askHeight(w: *Widget, c: *Container, width: f64) void {
    const now: i32 = @intFromFloat(width);
    if (now == c.ratio_w) return;
    c.ratio_w = now;
    if (!c.propagate) return;
    var x: ?*Widget = w;
    while (x) |y| : (x = y.parent) y.dirty.measure = true;
}

fn arrange(w: *Widget) void {
    const c = containerOf(w) orelse return;
    if (c.list.items.len == 0) return;
    const gpa = w.app.gpa;
    const ins = innerInsets(w, c);
    const sig = [5]i32{ w.geom.w, w.geom.h, ins.left, ins.top, @intFromBool(w.mapped) };
    // The same input gives the same rectangles: no solve. A scroll only
    // moves the items, so a step of a scroll costs no layout of the items.
    if (c.stale or !std.mem.eql(i32, &sig, &c.last)) {
        c.stale = false;
        c.last = sig;
        const avail = [2]f64{ @floatFromInt(@max(w.geom.w - ins.horizontal(), 0)), @floatFromInt(@max(w.geom.h - ins.vertical(), 0)) };
        const known: Avail = .{ avail[0], avail[1] };
        const cfg = configOf(w, c, known);
        const items = c.fill(gpa, &w.style.flex.areas, if (w.style.flex.grid) null else autoMin(w, cfg), known, mainAxis(cfg)) catch return;
        c.rects.resize(gpa, items.len) catch return;
        if (w.style.flex.grid) {
            const g = gridOf(w, cfg);
            grid_solve.arrange(gpa, &c.grid_scratch, g, items, avail, c.rects.items) catch return;
            subgrids(w, c, g);
        } else {
            solve.arrange(gpa, &c.scratch, cfg, items, avail, c.rects.items) catch return;
        }
        if (c.ratio) askHeight(w, c, avail[0]);
        c.solves += 1;
        extents(w, c, ins);
        if (!w.style.flex.grid and cfg.wrap != .nowrap) askAgain(w, c, mainAxis(cfg), avail);
    } else if (std.mem.eql(i32, &offsets(w, c), &c.placed)) return;
    place(w, c, ins);
}

/// Sets the sizes of the views of a container that scrolls: the content
/// is the box of the items with their margins, and the insets.
fn extents(w: *Widget, c: *Container, ins: geom.Insets) void {
    var end = [2]i32{ 0, 0 };
    for (c.rects.items, c.items.items) |rr, it| {
        end[0] = @max(end[0], num.add(num.add(rr.x, rr.w), toPx(it.margin[1])));
        end[1] = @max(end[1], num.add(num.add(rr.y, rr.h), toPx(it.margin[2])));
    }
    const total = [2]i32{ num.add(num.add(end[0], ins.left), ins.right), num.add(num.add(end[1], ins.top), ins.bottom) };
    const vis = [2]i32{ w.geom.w, w.geom.h };
    for (0..2) |a| c.views[a].setSize(@floatFromInt(if (scrolls(w, @intCast(a))) @max(total[a], vis[a]) else vis[a]), @floatFromInt(vis[a]));
}

/// The offsets of the views now, in whole pixels.
fn offsets(w: *Widget, c: *Container) [2]i32 {
    var o = [2]i32{ 0, 0 };
    for (0..2) |a| {
        if (!scrolls(w, @intCast(a))) continue;
        o[a] = num.pxRound(@floatCast(c.views[a].shown(w)));
    }
    return o;
}

/// Sets the geometry of each item from the result of the last solve,
/// moved by the offsets of the views.
fn place(w: *Widget, c: *Container, ins: geom.Insets) void {
    const off = offsets(w, c);
    // A scroll moves the items at once: no slide of `layout-animation`.
    const app = w.app;
    const keep = app.no_slide;
    defer app.no_slide = keep;
    if (!std.mem.eql(i32, &off, &c.placed)) app.no_slide = true;
    c.placed = off;
    const rects = c.rects.items;
    var k: usize = 0;
    for (c.list.items) |s| {
        if (hidden(s)) {
            layout.setMapped(s, false);
            continue;
        }
        if (k >= rects.len) break;
        const rr = rects[k];
        k += 1;
        const x = num.add(rr.x, ins.left) - off[0];
        const y = num.add(rr.y, ins.top) - off[1];
        // A widget is clipped to its parent, so an item outside the box
        // of its container shows nothing. It is not mapped, and its own
        // content gets no layout until it is in view again.
        const outside = x >= w.geom.w or y >= w.geom.h or num.add(x, rr.w) <= 0 or num.add(y, rr.h) <= 0;
        if (rr.w <= 0 or rr.h <= 0) {
            layout.setMapped(s, false);
            continue;
        }
        // An item outside the box keeps its real size: `winfo` gives it,
        // and it shows when the container grows.
        if (outside) {
            _ = layout.setGeomIn(w, s, .{ .x = x, .y = y, .w = rr.w, .h = rr.h }, false);
            continue;
        }
        _ = layout.setGeomIn(w, s, .{ .x = x, .y = y, .w = rr.w, .h = rr.h }, w.mapped);
    }
}

// ---- Scroll ----

/// The used `overflow` of each axis. As in CSS, `visible` beside an axis
/// that clips or scrolls is `auto`, and `clip` beside it is `hidden`.
fn overflowOf(w: *const Widget) [2]style.Overflow {
    var o = w.style.flex.overflow;
    const plain = struct {
        fn f(x: style.Overflow) bool {
            return x == .visible or x == .clip;
        }
    }.f;
    if (plain(o[0]) != plain(o[1])) {
        for (&o) |*x| x.* = switch (x.*) {
            .visible => .auto,
            .clip => .hidden,
            else => x.*,
        };
    }
    return o;
}

/// True when the container has a scroll offset on the axis: `scroll`,
/// `auto`, or `hidden` (which a script scrolls, and the user does not).
pub fn scrolls(w: *const Widget, a: u1) bool {
    if (w.container_manager != &manager) return false;
    return switch (overflowOf(w)[a]) {
        .scroll, .auto, .hidden => true,
        else => false,
    };
}

/// True when the user scrolls the container on the axis: `scroll` or `auto`.
fn userScrolls(w: *const Widget, a: u1) bool {
    if (w.container_manager != &manager) return false;
    const o = overflowOf(w)[a];
    return o == .scroll or o == .auto;
}

/// True when the container keeps its items strictly inside its box: an
/// `overflow` other than `visible` on an axis. A shadow or an outline of
/// an item does not reach out of it.
pub fn clips(w: *const Widget) bool {
    if (containerOf(w) == null) return false;
    const o = w.style.flex.overflow;
    return o[0] != .visible or o[1] != .visible;
}

/// The main axis, when the container scrolls on it.
fn autoMin(w: *const Widget, cfg: solve.Container) ?u1 {
    const m: u1 = if (cfg.direction == .row or cfg.direction == .row_reverse) 0 else 1;
    return if (scrolls(w, m)) m else null;
}

/// The logical pixels of one step of a wheel: 3 lines of 16.
pub const wheel_px: f64 = 48;

/// The logical pixels of one step of a wheel with the lines of the
/// settings of the system: 16 for each line, as the ScrollViewer of
/// WinUI moves (ztk#1079).
pub fn wheelStep(lines: ?f32) f64 {
    const n = lines orelse return wheel_px;
    return @as(f64, n) * 16;
}

/// The views that a finger on a container that scrolls drags
/// (`gesture.zig`, as `Widget.Class.pan`).
pub fn pan(w: *Widget) ?scroll.Pan {
    const c = containerOf(w) orelse return null;
    if (!userScrolls(w, 0) and !userScrolls(w, 1)) return null;
    return .{
        .x = if (userScrolls(w, 0)) &c.views[0] else &c.still[0],
        .y = if (userScrolls(w, 1)) &c.views[1] else &c.still[1],
        .layout = true,
    };
}

/// True when the view of the axis can move by `d`: it is not at that end.
fn canMove(v: *const scroll.View, d: f64) bool {
    if (v.total <= v.visible) return false;
    return if (d > 0) v.pos < v.maxPos() else v.pos > 0;
}

/// One scroll of the system as a scroll of a container: the axis, the
/// pixels, and true for a step of a touchpad.
pub const Step = struct { axis: u1, px: f64, fine: bool };

/// Scrolls the first container from `under` up to its toplevel that
/// the user scrolls on the axis and that is not at the end in the way of
/// `d` pixels, so an inner container takes the wheel until its end.
/// `fine` is a step of a touchpad: it moves at once. In a gesture with
/// phases (`dispatch.Latch`), that container keeps the axis until the next
/// gesture, and when each container is at its end, the outermost one
/// stretches past it. True when a container took the step.
pub fn wheel(under: *Widget, a: u1, d: f64, fine: bool) bool {
    if (d == 0) return false;
    const app = under.app;
    const latch = &app.dispatch.latch;
    const phased = fine and latch.live;
    const stretches = phased and app.platform.systemMomentum() and !@import("anim.zig").reduced(app);
    var found: ?*Widget = null;
    var cur: ?*Widget = under;
    while (cur) |w| : (cur = if (w.isToplevel()) null else w.parent) {
        if (!userScrolls(w, a)) continue;
        const v = &(containerOf(w) orelse continue).views[a];
        if (canMove(v, d)) {
            found = w;
            break;
        }
        if (stretches and v.total > v.visible) found = w;
    }
    const w = found orelse return false;
    if (phased) latch.pages[a] = .{ .taken = true, .widget = w };
    move(w, a, d, fine);
    return true;
}

/// Gives a step of a gesture to the container `w` that has its axis, also
/// at an end.
pub fn wheelOn(w: *Widget, a: u1, d: f64) void {
    if (d != 0 and userScrolls(w, a)) move(w, a, d, true);
}

fn move(w: *Widget, a: u1, d: f64, fine: bool) void {
    const app = w.app;
    const c = containerOf(w) orelse return;
    if (fine) {
        // Only a gesture with phases stretches a container.
        const saved = app.in_touchpad;
        app.in_touchpad = app.dispatch.latch.live;
        defer app.in_touchpad = saved;
        c.views[a].scrollPixels(w, d);
    } else c.views[a].scrollBy(w, d, false);
    c.flash_us = app.platform.nowUs();
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true, .scroll = true });
}

/// The keys Up, Down, Prior, and Next with no binding scroll the
/// container of `from` that the user scrolls: a line of `wheel_px`, or
/// a page. True when a container took the key.
pub fn key(from: *Widget, keysym: u32) bool {
    const d: f64 = switch (keysym) {
        0xff52 => -wheel_px,
        0xff54 => wheel_px,
        0xff55, 0xff56 => 0,
        else => return false,
    };
    var cur: ?*Widget = from;
    while (cur) |w| : (cur = if (w.isToplevel()) null else w.parent) {
        if (!userScrolls(w, 1)) continue;
        const c = containerOf(w) orelse continue;
        const page = @max(c.views[1].visible * 0.9, wheel_px);
        const step = if (d != 0) d else if (keysym == 0xff55) -page else page;
        if (wheel(w, 1, step, false)) return true;
    }
    return false;
}

/// Scrolls each container around `w` that scrolls, so that the box of
/// `w` is in view: the focus moves to a widget out of view.
pub fn reveal(w: *Widget) void {
    var r: geom.Rect = .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h };
    var cur = w;
    while (!cur.isToplevel()) {
        r.x = num.add(r.x, cur.geom.x);
        r.y = num.add(r.y, cur.geom.y);
        const p = cur.parent orelse return;
        cur = p;
        const c = containerOf(p) orelse continue;
        const ins = layout.insets(p);
        const lo = [2]i32{ r.x - ins.left, r.y - ins.top };
        const hi = [2]i32{ num.add(r.x, r.w) - (p.geom.w - ins.right), num.add(r.y, r.h) - (p.geom.h - ins.bottom) };
        var moved = false;
        for (0..2) |k| {
            const a: u1 = @intCast(k);
            if (!scrolls(p, a)) continue;
            const v = &c.views[a];
            // The start of the box wins when the box is larger than the view.
            const d: i32 = if (lo[a] < 0) lo[a] else if (hi[a] > 0) @min(hi[a], lo[a]) else 0;
            if (d == 0) continue;
            const before = v.pos;
            v.moveTo(p, v.pos + @as(f64, @floatFromInt(d)), scroll.step_us);
            const moved_by: i32 = @intFromFloat(v.pos - before);
            if (a == 0) r.x -= moved_by else r.y -= moved_by;
            moved = true;
        }
        if (moved) p.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true, .scroll = true });
    }
}

/// How long the thumbs stay after a scroll, and their fade.
const show_us: i64 = 900_000;
const fade_us: i64 = 250_000;

/// Paints the thumbs of a container that scrolls over its items, while it
/// scrolls and for a moment after, as the overlay scrollbar of the theme
/// does (`widgets/scrollbar.zig`). The thumb has the color of the text of
/// the container.
pub fn paintThumbs(w: *Widget, b: *@import("scene.zig").Builder) !void {
    const c = containerOf(w) orelse return;
    if (!clips(w)) return;
    const app = w.app;
    // A smooth move, and the band past an end, place the items again in
    // each frame.
    if (c.views[0].moving or c.views[1].moving or c.views[0].stretch != 0 or c.views[1].stretch != 0) {
        w.dirty.layout = true;
        if (app.part_move != .blocked) app.part_move = .mixed;
    }
    // A finger that drags the container, or a glide, shows the thumbs.
    const g = &app.dispatch.gesture;
    if (c.views[0].moving or c.views[1].moving or (g.target == w and g.mode == .pan)) c.flash_us = app.platform.nowUs();
    const since = app.platform.nowUs() - c.flash_us;
    if (since < 0 or since >= show_us + fade_us) return;
    app.anim_more = true;
    const alpha: f32 = if (since <= show_us) 1 else 1 - @as(f32, @floatFromInt(since - show_us)) / @as(f32, @floatFromInt(fade_us));
    var color = w.style.color;
    color.a = @intFromFloat(@round(@as(f32, @floatFromInt(color.a)) * 0.45 * alpha));
    for (0..2) |k| {
        const th = thumbOf(w, c, @intCast(k)) orelse continue;
        const rad: f32 = @floatFromInt(@divTrunc(thick, 2));
        try b.box(th.rect, .{ .fill = color, .radii = .{ rad, rad, rad, rad } });
    }
}

/// The size of a thumb across its axis, and its space from the edge.
const thick: i32 = 6;
const edge: i32 = 2;
/// The band along the edge, in pixels, where the pointer shows the
/// thumbs and a press takes a thumb: wider than the thumb, for the hand.
const hit_band: i32 = 14;

/// A thumb of the axis `a` of a container: its box in the container, the
/// length of its track, and its own length.
const Thumb = struct { rect: geom.Rect, track: f64, len: f64 };

fn thumbOf(w: *const Widget, c: *const Container, a: u1) ?Thumb {
    if (!userScrolls(w, a)) return null;
    const v = &c.views[a];
    if (v.total <= v.visible or v.visible <= 0) return null;
    const len_all: f64 = @floatFromInt((if (a == 0) w.geom.w else w.geom.h) - 2 * edge - thick);
    if (len_all <= 0) return null;
    const len = @max(len_all * v.visible / v.total, @min(24, len_all));
    const at = (len_all - len) * std.math.clamp(@as(f64, @floatFromInt(c.placed[a])) / v.maxPos(), 0, 1);
    const p0: i32 = edge + @as(i32, @intFromFloat(@round(at)));
    const n: i32 = @intFromFloat(@round(len));
    const r: geom.Rect = if (a == 0)
        .{ .x = p0, .y = w.geom.h - edge - thick, .w = n, .h = thick }
    else
        .{ .x = w.geom.w - edge - thick, .y = p0, .w = thick, .h = n };
    return .{ .rect = r, .track = len_all - len, .len = len };
}

/// A drag of a thumb: the container, the axis, and the place of the
/// pointer in the thumb along the axis, in pixels.
pub const ThumbDrag = struct { w: *Widget, a: u1, grip: f64 };

/// The point `x`, `y` of the toplevel in the box of `w`.
fn local(w: *const Widget, x: f64, y: f64) [2]f64 {
    const o = @import("dispatch.zig").rootOrigin(w);
    return .{ x - @as(f64, @floatFromInt(o.x)), y - @as(f64, @floatFromInt(o.y)) };
}

/// True when `p` is in the band of the thumb of the axis `a`: along the
/// right edge for the vertical thumb, the bottom edge for the other.
fn inBand(w: *const Widget, a: u1, p: [2]f64) bool {
    if (p[0] < 0 or p[1] < 0 or p[0] >= @as(f64, @floatFromInt(w.geom.w)) or p[1] >= @as(f64, @floatFromInt(w.geom.h))) return false;
    const band: f64 = @floatFromInt(hit_band);
    return if (a == 1) p[0] >= @as(f64, @floatFromInt(w.geom.w)) - band else p[1] >= @as(f64, @floatFromInt(w.geom.h)) - band;
}

/// The pointer at `x`, `y` of the toplevel, over `under`: each container
/// around it with a thumb whose band has the pointer shows its thumbs, as
/// an overlay scrollbar does under the pointer (ztk#2281).
pub fn hover(under: *Widget, x: f64, y: f64) void {
    var cur: ?*Widget = under;
    while (cur) |w| : (cur = if (w.isToplevel()) null else w.parent) {
        const c = containerOf(w) orelse continue;
        if (!clips(w)) continue;
        const p = local(w, x, y);
        for (0..2) |k| {
            const a: u1 = @intCast(k);
            if (thumbOf(w, c, a) == null or !inBand(w, a, p)) continue;
            const was = w.app.platform.nowUs() - c.flash_us;
            c.flash_us = w.app.platform.nowUs();
            if (was >= show_us) w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
            return;
        }
    }
}

/// A press at `x`, `y` of the toplevel, over `under`, on a thumb that
/// shows: the drag of that thumb. A press on the band but off the thumb
/// moves the thumb under the pointer first, as a click on the track of
/// an overlay scrollbar does.
pub fn thumbPress(under: *Widget, x: f64, y: f64) ?ThumbDrag {
    var cur: ?*Widget = under;
    while (cur) |w| : (cur = if (w.isToplevel()) null else w.parent) {
        const c = containerOf(w) orelse continue;
        if (!clips(w)) continue;
        const since = w.app.platform.nowUs() - c.flash_us;
        if (since < 0 or since >= show_us + fade_us) continue;
        const p = local(w, x, y);
        for (0..2) |k| {
            const a: u1 = @intCast(k);
            const th = thumbOf(w, c, a) orelse continue;
            if (!inBand(w, a, p)) continue;
            const start: f64 = @floatFromInt(if (a == 0) th.rect.x else th.rect.y);
            const along = p[a];
            var d: ThumbDrag = .{ .w = w, .a = a, .grip = along - start };
            if (d.grip < 0 or d.grip > th.len) {
                d.grip = th.len / 2;
                thumbMove(d, x, y);
            }
            c.flash_us = w.app.platform.nowUs();
            return d;
        }
    }
    return null;
}

/// The pointer at `x`, `y` of the toplevel in a drag of a thumb: the view
/// moves at once so the thumb stays under the pointer.
pub fn thumbMove(d: ThumbDrag, x: f64, y: f64) void {
    const w = d.w;
    if (!w.alive()) return;
    const c = containerOf(w) orelse return;
    const th = thumbOf(w, c, d.a) orelse return;
    if (th.track <= 0) return;
    const v = &c.views[d.a];
    const p = local(w, x, y);
    const at = std.math.clamp((p[d.a] - d.grip - @as(f64, @floatFromInt(edge))) / th.track, 0, 1);
    v.jump(at * v.maxPos());
    c.flash_us = w.app.platform.nowUs();
    w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true, .scroll = true });
}

/// The height for width of a container that wraps. When its main size
/// changes, the cross size of its lines can change, so it and its
/// ancestors are flagged for a measure. `layout.run` then measures and
/// arranges one more time. The measure uses the same main size, so the
/// pass after it makes no new request.
fn askAgain(w: *Widget, c: *Container, m: u1, avail: [2]f64) void {
    const main: i32 = @intFromFloat(avail[m]);
    if (main == c.main) return;
    c.main = main;
    if (!c.propagate) return;
    const cross = crossOf(w, c, m, avail[m]) catch return;
    const ins = innerInsets(w, c);
    const want = num.add(toPx(cross), if (m == 0) ins.vertical() else ins.horizontal());
    const have = if (m == 0) w.req.h else w.req.w;
    if (@max(want, 1) == have) return;
    var x: ?*Widget = w;
    while (x) |y| : (x = y.parent) y.dirty.measure = true;
}

fn unlink(c: *Container, s: *Widget) void {
    for (c.list.items, 0..) |x, i| if (x == s) {
        _ = c.list.orderedRemove(i);
        return;
    };
}

/// Ends the management of a widget. Its options stay until it is deleted.
fn forgetWidget(s: *Widget) void {
    const e = entryOf(s) orelse return;
    if (e.managed) {
        if (containerOf(e.in)) |c| unlink(c, s);
        e.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        e.managed = false;
    }
    e.css = false;
    if (s.manager == &manager) s.manager = null;
    s.mapped = false;
}

fn forgetAtDelete(s: *Widget) void {
    forgetWidget(s);
    dropData(s);
}

/// Frees the flex options of a widget.
pub fn dropData(s: *Widget) void {
    if (entryOf(s)) |e| {
        s.app.gpa.destroy(e);
        s.flex_data = null;
    }
}

fn release(w: *Widget) void {
    const c = containerOf(w) orelse return;
    for (c.list.items) |s| {
        const e = entryOf(s).?;
        e.managed = false;
        e.css = false;
        s.manager = null;
        s.mapped = false;
    }
    c.deinit(w.app.gpa);
    w.app.gpa.destroy(c);
    w.container_data = null;
    w.container_manager = null;
}

pub const manager: layout.Manager = .{ .name = "flex", .measure = measure, .arrange = arrange, .forget = forgetAtDelete, .release = release, .has_content = hasContent, .propagates = propagates, .container_of = containerWidget };

// ---- The command ----

const sub_list = "configure, container, content, forget, info, propagate, scroll, see, or slaves";
const subcommands = [_][]const u8{ "configure", "container", "content", "forget", "info", "propagate", "slaves", "scroll", "see" };
const item_opts = [_][]const u8{ "-align", "-basis", "-grow", "-margin", "-order", "-shrink" };
const item_list = "-align, -basis, -grow, -margin, -order, or -shrink";
const cont_opts = [_][]const u8{ "-align", "-aligncontent", "-direction", "-gap", "-justify", "-padding", "-wrap" };
const cont_list = "-align, -aligncontent, -direction, -gap, -justify, -padding, or -wrap";

fn findWidget(it: *ztcl.Interp, app: *App, path: []const u8) ztcl.Error!*Widget {
    return app.find(path) orelse options.badWindow(it, path);
}

/// The Tcl name of an enum value: `space_between` is `space-between`.
fn wordOf(a: std.mem.Allocator, v: anytype) ztcl.Error!Value {
    const name = @tagName(v);
    const out = try a.dupe(u8, name);
    for (out) |*ch| if (ch.* == '_') {
        ch.* = '-';
    };
    return .{ .str = out };
}

fn wordList(comptime E: type) []const u8 {
    comptime {
        const fields = @typeInfo(E).@"enum".field_names;
        var s: []const u8 = "";
        for (fields, 0..) |f, i| {
            var n: [f.len]u8 = f[0..f.len].*;
            for (&n) |*ch| if (ch.* == '_') {
                ch.* = '-';
            };
            const sep = if (i == 0) "" else if (i == fields.len - 1) (if (fields.len == 2) " or " else ", or ") else ", ";
            s = s ++ sep ++ n;
        }
        return s;
    }
}

fn parseWord(comptime E: type, it: *ztcl.Interp, what: []const u8, text: []const u8) ztcl.Error!E {
    return style.flexWord(E, text) orelse it.fail("bad {s} \"{s}\": must be " ++ comptime wordList(E), .{ what, text });
}

fn parseNumber(it: *ztcl.Interp, v: Value, what: []const u8) ztcl.Error!f32 {
    const text = try it.str(v);
    const x = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " \t")) catch return it.fail("expected floating-point number but got \"{s}\"", .{text});
    if (std.math.isNan(x) or std.math.isInf(x) or x < 0) return it.fail("bad {s} value \"{s}\": must be a number that is 0 or more", .{ what, text });
    return @floatCast(@min(x, 1e6));
}

/// One to four screen distances in the order top, right, bottom, left,
/// with the rules of CSS for the missing values.
fn parseSides(it: *ztcl.Interp, app: *App, v: Value, what: []const u8) ztcl.Error![4]i32 {
    const parts = try it.list(v);
    if (parts.len < 1 or parts.len > 4) return it.fail("wrong number of parts to {s} specification", .{what});
    var n: [4]i32 = undefined;
    for (parts, 0..) |p, i| n[i] = try grid.parsePad1(it, app, try it.str(p), what);
    return switch (parts.len) {
        1 => .{ n[0], n[0], n[0], n[0] },
        2 => .{ n[0], n[1], n[0], n[1] },
        3 => .{ n[0], n[1], n[2], n[1] },
        else => n,
    };
}

fn sidesValue(a: std.mem.Allocator, s: [4]i32) ztcl.Error!Value {
    if (s[0] == s[1] and s[1] == s[2] and s[2] == s[3]) return .{ .int = s[0] };
    return .{ .str = try std.fmt.allocPrint(a, "{d} {d} {d} {d}", .{ s[0], s[1], s[2], s[3] }) };
}

/// `flex option arg ?arg ...?`
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("flex option arg ?arg ...?");
    const first = try it.str(argv[1]);
    if (first.len > 0 and first[0] == '.') return configure(it, app, argv[1..]);
    if (argv.len < 3) return it.wrongArgs("flex option arg ?arg ...?");
    const found = grid.findPrefix(void, &subcommands, first) orelse
        return it.fail("bad option \"{s}\": must be " ++ sub_list, .{first});
    if (found.ambiguous) return it.fail("ambiguous option \"{s}\": must be " ++ sub_list, .{first});
    const rest = argv[2..];
    switch (found.idx) {
        0 => return configure(it, app, rest),
        1 => return containerCmd(it, app, rest),
        2, 6 => {
            if (rest.len != 1) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"flex {s} window\"", .{subcommands[found.idx]});
            const w = try findWidget(it, app, try it.str(rest[0]));
            layout.measureNow(w);
            const a = it.alloc();
            const c = containerOf(w) orelse return Value.empty;
            const items = try a.alloc(Value, c.list.items.len);
            for (c.list.items, items) |s, *v| v.* = .{ .str = try a.dupe(u8, s.path) };
            return ztcl.value.wrapList(a, items);
        },
        3 => {
            for (rest) |v| _ = try findWidget(it, app, try it.str(v));
            for (rest) |v| {
                const w = app.find(try it.str(v)).?;
                // Also before the first layout, when the style did not
                // take the widget yet (ztk#1501).
                w.forgotten = true;
                if (w.manager == &manager) {
                    forgetWidget(w);
                    entryOf(w).?.excluded = true;
                }
            }
            return Value.empty;
        },
        4 => {
            if (rest.len != 1) return it.wrongArgs("flex info window");
            const w = try findWidget(it, app, try it.str(rest[0]));
            if (w.parent) |p| layout.measureNow(p);
            const e = entryOf(w) orelse return it.fail("window \"{s}\" isn't managed by flex", .{w.path});
            if (!e.managed or w.manager != &manager) return it.fail("window \"{s}\" isn't managed by flex", .{w.path});
            return info(it, w);
        },
        5 => {
            if (rest.len < 1 or rest.len > 2) return it.wrongArgs("flex propagate window ?boolean?");
            const w = try findWidget(it, app, try it.str(rest[0]));
            if (rest.len == 1) return .{ .int = @intFromBool(if (containerOf(w)) |c| c.propagate else true) };
            const b = try grid.boolArg(it, rest[1]);
            const c = try ensureContainer(w);
            if (c.propagate != b) {
                c.propagate = b;
                w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            }
            return Value.empty;
        },
        7 => {
            if (rest.len != 1 and rest.len != 3) return it.wrongArgs("flex scroll window ?x y?");
            const w = try findWidget(it, app, try it.str(rest[0]));
            if (rest.len == 1) {
                const a = it.alloc();
                const c = containerOf(w) orelse return ztcl.value.wrapList(a, try a.dupe(Value, &.{ .{ .int = 0 }, .{ .int = 0 } }));
                return ztcl.value.wrapList(a, try a.dupe(Value, &.{ .{ .int = @intFromFloat(@round(c.views[0].pos)) }, .{ .int = @intFromFloat(@round(c.views[1].pos)) } }));
            }
            var p: [2]f64 = undefined;
            for (0..2) |k| p[k] = @floatFromInt(try grid.parsePad1(it, app, try it.str(rest[1 + k]), "scroll"));
            const c = containerOf(w) orelse return Value.empty;
            // The sizes of the views come from the next layout, which
            // keeps the offset inside the content.
            for (0..2) |k| if (scrolls(w, @intCast(k))) {
                c.views[k].pos = @max(p[k], 0);
                c.views[k].moving = false;
                c.views[k].stretch = 0;
                c.views[k].setSize(c.views[k].total, c.views[k].visible);
            };
            w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true, .scroll = true });
            return Value.empty;
        },
        8 => {
            if (rest.len != 1) return it.wrongArgs("flex see window");
            const w = try findWidget(it, app, try it.str(rest[0]));
            _ = layout.run(w.toplevel());
            reveal(w);
            return Value.empty;
        },
        else => unreachable,
    }
}

fn info(it: *ztcl.Interp, w: *Widget) ztcl.Error!Value {
    const a = it.alloc();
    const x = itemOf(w);
    const e = entryOf(w).?;
    const basis: Value = if (x.basis) |b| .{ .int = @intFromFloat(b) } else .{ .str = "auto" };
    const m = [4]i32{ @intFromFloat(x.margin[0]), @intFromFloat(x.margin[1]), @intFromFloat(x.margin[2]), @intFromFloat(x.margin[3]) };
    const items = [_]Value{
        .{ .str = "-in" },     .{ .str = try a.dupe(u8, e.in.path) },
        .{ .str = "-align" },  try wordOf(a, x.align_self),
        .{ .str = "-basis" },  basis,
        .{ .str = "-grow" },   try numValue(a, x.grow),
        .{ .str = "-margin" }, try sidesValue(a, m),
        .{ .str = "-order" },  .{ .int = x.order },
        .{ .str = "-shrink" }, try numValue(a, x.shrink),
    };
    return ztcl.value.newList(a, &items);
}

fn numValue(a: std.mem.Allocator, v: f64) ztcl.Error!Value {
    if (v == @trunc(v)) return .{ .int = @intFromFloat(v) };
    return .{ .str = try std.fmt.allocPrint(a, "{d}", .{v}) };
}

const ItemOpts = struct {
    grow: ?f32 = null,
    shrink: ?f32 = null,
    basis: ?i32 = null,
    align_self: ?solve.Align = null,
    order: ?i32 = null,
    margin: ?[4]i32 = null,
};

fn optName(it: *ztcl.Interp, args: []const Value, i: usize, names: []const []const u8, comptime list: []const u8) ztcl.Error!usize {
    const name = try it.str(args[i]);
    if (i + 1 >= args.len or name.len == 0 or name[0] != '-') return it.fail("extra option \"{s}\" (option with no value?)", .{name});
    const found = grid.findPrefix(void, names, name) orelse return it.fail("bad option \"{s}\": must be " ++ list, .{name});
    if (found.ambiguous) return it.fail("bad option \"{s}\": must be " ++ list, .{name});
    return found.idx;
}

fn parseItemOpts(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!ItemOpts {
    var o: ItemOpts = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const idx = try optName(it, args, i, &item_opts, item_list);
        const v = args[i + 1];
        const text = try it.str(v);
        switch (idx) {
            0 => o.align_self = try parseWord(solve.Align, it, "align", text),
            1 => o.basis = if (std.mem.eql(u8, text, "auto")) -1 else try grid.parsePad1(it, app, text, "basis"),
            2 => o.grow = try parseNumber(it, v, "grow"),
            3 => o.margin = try parseSides(it, app, v, "margin"),
            4 => {
                const n = std.fmt.parseInt(i32, std.mem.trim(u8, text, " \t"), 0) catch return options.notInt(it, text);
                o.order = std.math.clamp(n, -1_000_000, 1_000_000);
            },
            5 => o.shrink = try parseNumber(it, v, "shrink"),
            else => unreachable,
        }
    }
    return o;
}

fn configure(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    var n: usize = 0;
    while (n < args.len) : (n += 1) {
        const s = try it.str(args[n]);
        if (s.len == 0 or s[0] != '.') break;
    }
    if (n == 0) return it.wrongArgs("flex option arg ?arg ...?");
    const words = args[0..n];
    for (words) |wd| {
        const w = try findWidget(it, app, try it.str(wd));
        if (w.isToplevel()) return it.fail("can't manage \"{s}\": it's a top-level window", .{w.path});
    }
    const o = try parseItemOpts(it, app, args[n..]);
    const gpa = app.gpa;
    for (words) |wd| {
        const w = app.find(try it.str(wd)).?;
        const container = w.parent.?;
        if (w.manager) |m| if (m != &manager) m.forget(w);
        // A CSS container becomes a container of the command, so the
        // claim of another manager gives the message of wish.
        if (containerOf(container) == null) _ = try ensureContainer(container);
        const cont = containerOf(container).?;
        const e = try entryFor(w, container);
        if (!e.managed) {
            try cont.list.append(gpa, w);
            cont.unsorted = true;
            e.managed = true;
        }
        e.in = container;
        e.css = false;
        e.excluded = false;
        if (o.grow) |v| e.grow = v;
        if (o.shrink) |v| e.shrink = v;
        if (o.basis) |v| e.basis = v;
        if (o.align_self) |v| e.align_self = v;
        if (o.order) |v| e.order = v;
        if (o.margin) |v| e.margin = v;
        w.manager = &manager;
        w.forgotten = false;
        w.dirty.layout = true;
        container.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    }
    return Value.empty;
}

/// `flex container window ?-option value ...?`
fn containerCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len < 1) return it.wrongArgs("flex container window ?-option value ...?");
    const w = try findWidget(it, app, try it.str(args[0]));
    const opts = args[1..];
    if (opts.len == 0) {
        layout.measureNow(w);
        app.ensureStyle(w);
        const a = it.alloc();
        const c: Container = if (containerOf(w)) |x| x.* else .{};
        const cfg = configOf(w, &c, .{ null, null });
        const gap = [2]i32{ @intFromFloat(cfg.row_gap), @intFromFloat(cfg.column_gap) };
        const items = [_]Value{
            .{ .str = "-align" },        try wordOf(a, cfg.align_items),
            .{ .str = "-aligncontent" }, try wordOf(a, cfg.align_content),
            .{ .str = "-direction" },    try wordOf(a, cfg.direction),
            .{ .str = "-gap" },          try grid.padValue(a, gap),
            .{ .str = "-justify" },      try wordOf(a, cfg.justify),
            .{ .str = "-padding" },      try sidesValue(a, c.padding),
            .{ .str = "-wrap" },         try wordOf(a, cfg.wrap),
        };
        return ztcl.value.newList(a, &items);
    }
    var next: Container = if (containerOf(w)) |x| x.* else .{};
    var i: usize = 0;
    while (i < opts.len) : (i += 2) {
        const idx = try optName(it, opts, i, &cont_opts, cont_list);
        const v = opts[i + 1];
        const text = try it.str(v);
        switch (idx) {
            0 => {
                const x = try parseWord(solve.Align, it, "align", text);
                if (x == .auto) return it.fail("bad align \"auto\": must be start, end, center, or stretch", .{});
                next.align_items = x;
            },
            1 => next.align_content = try parseWord(solve.Content, it, "aligncontent", text),
            2 => next.direction = try parseWord(solve.Direction, it, "direction", text),
            3 => {
                const parts = try it.list(v);
                if (parts.len < 1 or parts.len > 2) return it.fail("wrong number of parts to gap specification", .{});
                const r0 = try grid.parsePad1(it, app, try it.str(parts[0]), "gap");
                next.gap = .{ r0, if (parts.len == 2) try grid.parsePad1(it, app, try it.str(parts[1]), "gap") else r0 };
            },
            4 => next.justify = try parseWord(solve.Justify, it, "justify", text),
            5 => next.padding = try parseSides(it, app, v, "padding"),
            6 => next.wrap = try parseWord(solve.Wrap, it, "wrap", text),
            else => unreachable,
        }
    }
    const c = try ensureContainer(w);
    c.direction = next.direction;
    c.wrap = next.wrap;
    c.justify = next.justify;
    c.align_items = next.align_items;
    c.align_content = next.align_content;
    c.gap = next.gap;
    c.padding = next.padding;
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return Value.empty;
}
