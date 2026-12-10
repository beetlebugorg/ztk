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
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const options = @import("options.zig");
const grid = @import("grid.zig");
const solve = @import("flex_solve.zig");
const style = @import("style.zig");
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
    /// True when an item joined the list since its last sort. With
    /// `display: flex`, `sync` sorts the list by `Widget.serial`.
    unsorted: bool = false,

    fn deinit(c: *Container, gpa: std.mem.Allocator) void {
        c.list.deinit(gpa);
        c.scratch.deinit(gpa);
        c.items.deinit(gpa);
        c.rects.deinit(gpa);
    }

    /// Fills `items` from the widgets of the list that are not hidden.
    fn fill(c: *Container, gpa: std.mem.Allocator) ![]solve.Item {
        try c.items.resize(gpa, c.list.items.len);
        var n: usize = 0;
        for (c.list.items) |s| {
            if (hidden(s)) continue;
            c.items.items[n] = itemOf(s);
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
    if (!w.style.flex.display and c0 == null) return;
    if (!w.style.flex.display) {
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
        if (w.container_manager) |m| {
            if (layout.hasContent(w)) return;
            m.release(w);
        }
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
        std.mem.sort(*Widget, c.list.items, {}, bySerial);
        c.stale = true;
        w.dirty.layout = true;
    }
}

fn bySerial(_: void, a: *Widget, b: *Widget) bool {
    return a.serial < b.serial;
}

fn configOf(w: *Widget, c: *const Container) solve.Container {
    const f = &w.style.flex;
    const gap = c.gap orelse .{ f.row_gap, f.column_gap };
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
    };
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
    const items = c.fill(w.app.gpa) catch return;
    const cfg = configOf(w, c);
    var size = solve.measure(cfg, items);
    // Height for width: once the main size is known, a container that
    // wraps asks for the cross size of its lines at that size.
    if (cfg.wrap != .nowrap and c.main >= 0) {
        const m: usize = if (cfg.direction == .row or cfg.direction == .row_reverse) 0 else 1;
        size[1 - m] = solve.crossAt(w.app.gpa, &c.scratch, cfg, items, @floatFromInt(c.main)) catch size[1 - m];
    }
    const ins = innerInsets(w, c);
    layout.setReq(w, .{ .w = num.add(toPx(size[0]), ins.horizontal()), .h = num.add(toPx(size[1]), ins.vertical()) });
}

fn arrange(w: *Widget) void {
    const c = containerOf(w) orelse return;
    if (c.list.items.len == 0) return;
    const gpa = w.app.gpa;
    const ins0 = innerInsets(w, c);
    const key = [5]i32{ w.geom.w, w.geom.h, ins0.left, ins0.top, @intFromBool(w.mapped) };
    // The same input gives the same rectangles: no solve, and no change.
    if (!c.stale and std.mem.eql(i32, &key, &c.last)) return;
    c.stale = false;
    c.last = key;
    const items = c.fill(gpa) catch return;
    c.rects.resize(gpa, items.len) catch return;
    const rects = c.rects.items;
    const ins = innerInsets(w, c);
    const avail = [2]f64{ @floatFromInt(@max(w.geom.w - ins.horizontal(), 0)), @floatFromInt(@max(w.geom.h - ins.vertical(), 0)) };
    const cfg = configOf(w, c);
    solve.arrange(gpa, &c.scratch, cfg, items, avail, rects) catch return;
    c.solves += 1;
    if (cfg.wrap != .nowrap) askAgain(w, c, cfg, avail);
    var k: usize = 0;
    for (c.list.items) |s| {
        if (hidden(s)) {
            layout.setMapped(s, false);
            continue;
        }
        const rr = rects[k];
        k += 1;
        const x = num.add(rr.x, ins.left);
        const y = num.add(rr.y, ins.top);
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

/// The height for width of a container that wraps. When its main size
/// changes, the cross size of its lines can change, so it and its
/// ancestors are flagged for a measure. `layout.run` then measures and
/// arranges one more time. The measure uses the same main size, so the
/// pass after it makes no new request.
fn askAgain(w: *Widget, c: *Container, cfg: solve.Container, avail: [2]f64) void {
    const m: usize = if (cfg.direction == .row or cfg.direction == .row_reverse) 0 else 1;
    const main: i32 = @intFromFloat(avail[m]);
    if (main == c.main) return;
    c.main = main;
    if (!c.propagate) return;
    const cross = solve.crossAt(w.app.gpa, &c.scratch, cfg, c.items.items, avail[m]) catch return;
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

const sub_list = "configure, container, content, forget, info, propagate, or slaves";
const subcommands = [_][]const u8{ "configure", "container", "content", "forget", "info", "propagate", "slaves" };
const item_opts = [_][]const u8{ "-align", "-basis", "-grow", "-margin", "-order", "-shrink" };
const item_list = "-align, -basis, -grow, -margin, -order, or -shrink";
const cont_opts = [_][]const u8{ "-align", "-aligncontent", "-direction", "-gap", "-justify", "-padding", "-wrap" };
const cont_list = "-align, -aligncontent, -direction, -gap, -justify, -padding, or -wrap";

fn findWidget(it: *ztcl.Interp, app: *App, path: []const u8) ztcl.Error!*Widget {
    return app.find(path) orelse it.fail("bad window path name \"{s}\"", .{path});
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
            if (rest.len != 1) return it.fail("wrong # args: should be \"flex {s} window\"", .{subcommands[found.idx]});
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
                const n = std.fmt.parseInt(i32, std.mem.trim(u8, text, " \t"), 0) catch return it.fail("expected integer but got \"{s}\"", .{text});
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
        const cfg = configOf(w, &c);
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
