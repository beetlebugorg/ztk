//! The `grid` geometry manager. The solver works on one axis. It gives
//! each line its minimum size (the `-minsize`, or the largest item of
//! one line plus the `-pad`), makes the lines of a uniform group
//! proportional to their weights, adds the extra space of items that span
//! lines (in the order of the span, by weight), and then fits the layout
//! to the space that the container has. Extra space goes to the lines by
//! weight. Missing space comes from the lines by weight, and a line that
//! reaches its `-minsize` leaves the group. Each division of space uses
//! the running sum of the weights, so the integer remainder goes to the
//! later lines. The rules for the rounding come from runs of `wish`, and
//! `tools/oracle-grid.tcl` compares both on random layouts.
//! The command code keeps one `Container` for each container widget and
//! one `Cell` for each widget that grid manages or has managed.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const num = @import("base/num.zig");
const ztcl = @import("ztcl");
const geom = @import("base/geom.zig");
const layout = @import("layout.zig");
const options = @import("options.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

pub const Sticky = packed struct(u8) {
    n: bool = false,
    e: bool = false,
    s: bool = false,
    w: bool = false,
    _pad: u4 = 0,
};

/// The grid data of one managed widget.
pub const Cell = struct {
    column: u16 = 0,
    row: u16 = 0,
    columnspan: u16 = 1,
    rowspan: u16 = 1,
    padx: [2]i32 = .{ 0, 0 },
    pady: [2]i32 = .{ 0, 0 },
    ipadx: i32 = 0,
    ipady: i32 = 0,
    sticky: Sticky = .{},
    in: *Widget,
    /// False after `grid remove`: the cell keeps its options for the next `grid` of the widget.
    managed: bool = true,
};

/// One row or one column of a container.
pub const Line = struct {
    minsize: i32 = 0,
    pad: i32 = 0,
    weight: i32 = 0,
    /// Owned by the allocator of the container, or the empty literal.
    uniform: []const u8 = "",
};

/// The size that one widget needs on one axis, with its padding.
pub const Item = struct { first: u16, span: u16, size: i32 };

const stack_lines = 32;

fn ceilDiv(a: i32, b: i32) i32 {
    return @divTrunc(a + b - 1, b);
}

fn weightOf(lines: []const Line, s: usize) i64 {
    return @max(lines[s - 1].weight, 0);
}

fn uniformPass(size: []i32, lines: []const Line) void {
    for (lines, 0..) |l, i| {
        if (l.uniform.len == 0) continue;
        // Handle each group once: at its first line.
        var seen = false;
        for (lines[0..i]) |p| if (std.mem.eql(u8, p.uniform, l.uniform)) {
            seen = true;
        };
        if (seen) continue;
        var k: i32 = 0;
        for (lines, 0..) |m, j| if (std.mem.eql(u8, m.uniform, l.uniform)) {
            k = @max(k, ceilDiv(size[j], @max(m.weight, 1)));
        };
        for (lines, 0..) |m, j| if (std.mem.eql(u8, m.uniform, l.uniform)) {
            size[j] = num.px(@as(i64, k) * @max(m.weight, 1));
        };
    }
}

/// The solver for one axis. It is a pure function. `offsets[i]` is the
/// start of line i, and `offsets[lines.len]` is the end. With `available`
/// null, the result is the minimum layout. With `available`, the layout
/// grows or shrinks to that size, as far as the weights allow. A
/// container with at most 32 lines needs no allocation.
///
/// It follows ResolveConstraints and AdjustOffsets of Tk 8.6.16
/// (generic/tkGrid.c): the minimum of each line from the items of one
/// line, the uniform groups, then the bounds of each line end from the
/// left (the least end that fits each item) and from the right (the most),
/// and the ends between two fixed ends get the space by weight, a part at
/// a time, so that no end passes its bound. The results of Tk depend on
/// these steps and their rounding (grid-16.13 to 16.18), so they are the
/// same here.
pub fn solve(gpa: std.mem.Allocator, lines: []const Line, items: []const Item, available: ?i32, offsets: []i32) !void {
    const n = lines.len;
    std.debug.assert(offsets.len == n + 1);
    // Three arrays of n + 1 (index 0 is the end before line 0): the
    // minimum size, the least end, and the most end of each line.
    var stack: [(stack_lines + 1) * 3]i32 = undefined;
    var heap: []i32 = &.{};
    defer if (heap.len != 0) gpa.free(heap);
    var buf: []i32 = undefined;
    if (n <= stack_lines) {
        buf = stack[0 .. (n + 1) * 3];
    } else {
        heap = try gpa.alloc(i32, (n + 1) * 3);
        buf = heap;
    }
    const ms = buf[0 .. n + 1];
    const mo = buf[n + 1 .. 2 * (n + 1)];
    const xo = buf[2 * (n + 1) ..];
    // Step 1: the minimum of each line, from its minsize and the items
    // of that line alone with the pad of the line.
    ms[0] = 0;
    for (lines, 1..) |l, s| ms[s] = num.px(@max(l.minsize, 0));
    for (items) |it| {
        if (it.span != 1 or it.first >= n) continue;
        const s: usize = @as(usize, it.first) + 1;
        ms[s] = @max(ms[s], num.add(num.px(it.size), lines[it.first].pad));
    }
    // Step 2: the uniform groups.
    uniformPass(ms[1..], lines);
    resolveEnds(ms, mo, xo, lines, items);
    offsets[0] = 0;
    for (1..n + 1) |s| offsets[s] = @max(mo[s], offsets[s - 1]);
    if (available) |avail| adjust(offsets, lines, num.px(avail), ms);
}

/// True when the item spans lines and ends at line end s - 1.
fn endsAt(it: Item, n: usize, s: usize) bool {
    return it.span > 1 and @as(usize, it.first) + it.span == s and s <= n;
}

/// Steps 3 to 5 of ResolveConstraints: `mo` gets the end of each line.
fn resolveEnds(ms: []i32, mo: []i32, xo: []i32, lines: []const Line, items: []const Item) void {
    const n = lines.len;
    mo[0] = 0;
    xo[0] = 0;
    // Step 3: the least end of each line, from the left.
    var offset: i32 = 0;
    for (1..n + 1) |s| {
        mo[s] = num.add(ms[s], offset);
        for (items) |it| if (endsAt(it, n, s)) {
            mo[s] = @max(mo[s], num.add(num.px(it.size), mo[s - it.span]));
        };
        offset = mo[s];
    }
    // Step 4: the most end of each line, from the right.
    for (1..n + 1) |s| xo[s] = offset;
    var slot: usize = n;
    while (slot > 1) {
        for (items) |it| if (endsAt(it, n, slot) and slot > it.span) {
            const st = slot - it.span;
            xo[st] = @min(xo[st], offset -| num.px(it.size));
        };
        offset -|= ms[slot];
        slot -= 1;
        if (xo[slot] < offset) offset = xo[slot] else xo[slot] = offset;
    }
    // Step 5: each run of ends with a range gets its space by weight.
    // Each pass fixes at least one end. The bounds keep a script from
    // holding the host in a loop.
    var start: usize = 1;
    var passes: u32 = 0;
    while (start <= n and passes < 100_000) : (passes += 1) {
        if (mo[start] >= xo[start]) {
            start += 1;
            continue;
        }
        var end = start + 1;
        while (end <= n and mo[end] < xo[end]) end += 1;
        if (end > n) end = n;
        var total: i64 = 0;
        var need: i64 = 0;
        for (start..end + 1) |s| {
            total += weightOf(lines, s);
            need += ms[s];
        }
        var have: i64 = @as(i64, xo[end]) - mo[start - 1];
        const no_weights = total == 0;
        if (no_weights) total = @intCast(end - start + 1);
        var tries: u32 = 0;
        fit: while (tries < 10_000) : (tries += 1) {
            var prev_min: i64 = mo[start - 1];
            var prev_grow: i64 = 0;
            var acc: i64 = 0;
            for (start..end + 1) |s| {
                const w: i64 = if (no_weights) 1 else weightOf(lines, s);
                acc += w;
                var grow = @divTrunc((have - need) * acc, total) - prev_grow;
                prev_grow += grow;
                if (w > 0 and prev_min + ms[s] + grow > xo[s]) {
                    // The end of line s would pass its bound: give the run
                    // only the space that keeps it there, and try again.
                    grow = @as(i64, xo[s]) - ms[s] - prev_min;
                    var nh = @divTrunc(grow * total, w);
                    if (nh > total) nh = @divTrunc(nh, total) * total;
                    if (nh <= 0) {
                        nh = (have - need) - 1;
                        if (nh > 3 * total) nh = @divTrunc(nh * 3, 4);
                        if (nh > total) nh = @divTrunc(nh, total) * total;
                        if (nh <= 0) nh = 1;
                    }
                    have = nh + need;
                    continue :fit;
                }
                prev_min += ms[s] + grow;
                if (prev_min < mo[s]) prev_min = mo[s];
            }
            break;
        }
        var prev_grow: i64 = 0;
        var acc: i64 = 0;
        for (start..end + 1) |s| {
            acc += if (no_weights) 1 else weightOf(lines, s);
            const grow = @divTrunc((have - need) * acc, total) - prev_grow;
            prev_grow += grow;
            ms[s] = num.px(ms[s] + grow);
            if (mo[s - 1] +| ms[s] > mo[s]) mo[s] = mo[s - 1] +| ms[s];
        }
        var s = end;
        while (s > start) : (s -= 1) {
            if (xo[s] -| ms[s] < xo[s - 1]) xo[s - 1] = xo[s] -| ms[s];
        }
    }
}

/// AdjustOffsets of Tk: the layout grows to `size` by weight, or shrinks
/// by weight in rounds, and a line with a weight stops at its minsize.
/// With no weight, the layout keeps its size. `temp` is scratch of n + 1.
fn adjust(off: []i32, lines: []const Line, size: i32, temp: []i32) void {
    const n = lines.len;
    if (n == 0) return;
    var diff: i64 = @as(i64, size) - off[n];
    if (diff == 0) return;
    var total: i64 = 0;
    for (lines) |l| total += @max(l.weight, 0);
    if (total == 0) return;
    if (diff > 0) {
        var w: i64 = 0;
        var shift: i64 = 0;
        for (lines, 1..) |l, s| {
            w += @max(l.weight, 0);
            shift = @divTrunc(diff * w, total);
            off[s] = num.px(off[s] + shift);
        }
        return;
    }
    // The least size: the minsize of a line with a weight, the current
    // size of a line with none.
    var least: i64 = 0;
    for (lines, 1..) |l, s| {
        temp[s] = if (l.weight > 0) floorOf(l) else off[s] - off[s - 1];
        least += temp[s];
    }
    if (size <= least) {
        var o: i32 = 0;
        for (1..n + 1) |s| {
            o +|= temp[s];
            off[s] = o;
        }
        return;
    }
    var rounds: u32 = 0;
    while (diff < 0 and rounds < 100_000) : (rounds += 1) {
        total = 0;
        for (lines, 1..) |l, s| {
            const current = off[s] - off[s - 1];
            if (current > floorOf(l)) {
                total += @max(l.weight, 0);
                temp[s] = @max(l.weight, 0);
            } else temp[s] = 0;
        }
        if (total == 0) break;
        var new_diff = diff;
        for (lines, 1..) |l, s| {
            if (temp[s] == 0) continue;
            const current = off[s] - off[s - 1];
            const max_diff = @divTrunc(total * (floorOf(l) - current), temp[s]);
            if (max_diff > new_diff) new_diff = max_diff;
        }
        var w: i64 = 0;
        for (1..n + 1) |s| {
            w += temp[s];
            off[s] = num.px(off[s] + @divTrunc(new_diff * w, total));
        }
        diff -= new_diff;
    }
}

/// The size below which a line with a weight does not shrink.
fn floorOf(l: Line) i32 {
    return @max(l.minsize, 0);
}

// ---- The data of a container ----

pub const Container = struct {
    gpa: std.mem.Allocator,
    /// The managed widgets, oldest first.
    slaves: std.ArrayListUnmanaged(*Widget) = .empty,
    cols: std.ArrayListUnmanaged(Line) = .empty,
    rows: std.ArrayListUnmanaged(Line) = .empty,
    propagate: bool = true,
    anchor: options.Anchor = .nw,

    fn deinit(c: *Container) void {
        for (c.cols.items) |l| if (l.uniform.len != 0) c.gpa.free(l.uniform);
        for (c.rows.items) |l| if (l.uniform.len != 0) c.gpa.free(l.uniform);
        c.cols.deinit(c.gpa);
        c.rows.deinit(c.gpa);
        c.slaves.deinit(c.gpa);
    }
};

fn cellOf(w: *const Widget) ?*Cell {
    return @ptrCast(@alignCast(w.manager_data orelse return null));
}

fn containerOf(w: *const Widget) ?*Container {
    return @ptrCast(@alignCast(layout.dataOf(w, &manager) orelse return null));
}

/// The widgets that grid manages in a container, oldest first, or empty.
pub fn slavesOf(w: *const Widget) []const *Widget {
    const c = containerOf(w) orelse return &.{};
    return c.slaves.items;
}

/// The cell of a widget that grid manages, or null.
pub fn managedCell(w: *const Widget) ?*const Cell {
    if (w.manager != &manager) return null;
    const c = cellOf(w) orelse return null;
    return if (c.managed) c else null;
}

fn ensureContainer(w: *Widget) !*Container {
    if (containerOf(w)) |c| return c;
    try layout.claim(w, &manager);
    const c = try w.app.gpa.create(Container);
    c.* = .{ .gpa = w.app.gpa };
    layout.setData(w, &manager, c);
    return c;
}

/// The number of columns and rows: the larger of the content and the last line that has a setting.
fn lastUsed(list: []const Line) usize {
    var n = list.len;
    while (n > 0) : (n -= 1) {
        const l = list[n - 1];
        if (l.minsize != 0 or l.pad != 0 or l.weight != 0 or l.uniform.len != 0) break;
    }
    return n;
}

fn dims(c: *const Container) struct { cols: usize, rows: usize } {
    var nc = lastUsed(c.cols.items);
    var nr = lastUsed(c.rows.items);
    for (c.slaves.items) |s| {
        const cell = cellOf(s).?;
        nc = @max(nc, @as(usize, cell.column) + cell.columnspan);
        nr = @max(nr, @as(usize, cell.row) + cell.rowspan);
    }
    return .{ .cols = nc, .rows = nr };
}

fn lineAt(list: []const Line, i: usize) Line {
    return if (i < list.len) list[i] else .{};
}

const Layout = struct {
    gpa: std.mem.Allocator,
    ncols: usize,
    nrows: usize,
    col_off: []i32,
    row_off: []i32,
    /// The origin of the layout inside the container.
    x0: i32,
    y0: i32,

    fn deinit(l: *Layout) void {
        l.gpa.free(l.col_off);
        l.gpa.free(l.row_off);
    }
};

const Axis = enum { x, y };

fn solveAxis(gpa: std.mem.Allocator, c: *const Container, axis: Axis, n: usize, available: ?i32, offsets: []i32) !void {
    var line_buf: [stack_lines]Line = undefined;
    var item_buf: [stack_lines * 2]Item = undefined;
    const lines_src = if (axis == .x) c.cols.items else c.rows.items;
    var lines: []Line = undefined;
    var lines_heap: []Line = &.{};
    defer if (lines_heap.len != 0) gpa.free(lines_heap);
    if (n <= stack_lines) {
        lines = line_buf[0..n];
    } else {
        lines_heap = try gpa.alloc(Line, n);
        lines = lines_heap;
    }
    for (lines, 0..) |*l, i| l.* = lineAt(lines_src, i);
    var items: []Item = undefined;
    var items_heap: []Item = &.{};
    defer if (items_heap.len != 0) gpa.free(items_heap);
    if (c.slaves.items.len <= item_buf.len) {
        items = item_buf[0..c.slaves.items.len];
    } else {
        items_heap = try gpa.alloc(Item, c.slaves.items.len);
        items = items_heap;
    }
    for (c.slaves.items, items) |s, *it| {
        const cell = cellOf(s).?;
        // A widget with `display: none` gets no space.
        if (layout.styleHidden(s)) {
            it.* = .{ .first = if (axis == .x) cell.column else cell.row, .span = if (axis == .x) cell.columnspan else cell.rowspan, .size = 0 };
            continue;
        }
        if (axis == .x) {
            it.* = .{ .first = cell.column, .span = cell.columnspan, .size = num.px(@as(i64, widget_mod.layoutWidth(s)) + 2 * @as(i64, cell.ipadx) + cell.padx[0] + cell.padx[1]) };
        } else {
            it.* = .{ .first = cell.row, .span = cell.rowspan, .size = num.px(@as(i64, s.req.h) + 2 * @as(i64, cell.ipady) + cell.pady[0] + cell.pady[1]) };
        }
    }
    try solve(gpa, lines, items, available, offsets);
}

/// Solves both axes for the current size of the container.
fn computeLayout(w: *Widget, c: *const Container, fit: bool) !Layout {
    const gpa = w.app.gpa;
    const d = dims(c);
    const ins = layout.insets(w);
    const cw = w.geom.w - ins.horizontal();
    const ch = w.geom.h - ins.vertical();
    const col_off = try gpa.alloc(i32, d.cols + 1);
    errdefer gpa.free(col_off);
    const row_off = try gpa.alloc(i32, d.rows + 1);
    errdefer gpa.free(row_off);
    try solveAxis(gpa, c, .x, d.cols, if (fit) cw else null, col_off);
    try solveAxis(gpa, c, .y, d.rows, if (fit) ch else null, row_off);
    var x0: i32 = ins.left;
    var y0: i32 = ins.top;
    if (fit) {
        const dx = cw - col_off[d.cols];
        const dy = ch - row_off[d.rows];
        switch (c.anchor) {
            .nw, .w, .sw => {},
            .n, .center, .s => x0 += @divTrunc(dx, 2),
            .ne, .e, .se => x0 += dx,
        }
        switch (c.anchor) {
            .nw, .n, .ne => {},
            .w, .center, .e => y0 += @divTrunc(dy, 2),
            .sw, .s, .se => y0 += dy,
        }
    }
    return .{ .gpa = gpa, .ncols = d.cols, .nrows = d.rows, .col_off = col_off, .row_off = row_off, .x0 = x0, .y0 = y0 };
}

/// True when the widget is a container that has managed content.
pub fn hasContent(w: *const Widget) bool {
    const c = containerOf(w) orelse return false;
    return c.slaves.items.len > 0;
}

fn measure(w: *Widget) void {
    const c = containerOf(w) orelse return;
    if (!c.propagate or c.slaves.items.len == 0) return;
    var l = computeLayout(w, c, false) catch return;
    defer l.deinit();
    const ins = layout.insets(w);
    layout.setReq(w, .{ .w = l.col_off[l.ncols] + ins.horizontal(), .h = l.row_off[l.nrows] + ins.vertical() });
}

fn arrange(w: *Widget) void {
    const c = containerOf(w) orelse return;
    if (c.slaves.items.len == 0) return;
    var l = computeLayout(w, c, true) catch return;
    defer l.deinit();
    for (c.slaves.items) |s| {
        if (layout.styleHidden(s)) {
            layout.setMapped(s, false);
            continue;
        }
        const cell = cellOf(s).?;
        const c0: usize = cell.column;
        const r0: usize = cell.row;
        const cx0 = l.x0 + l.col_off[c0] + cell.padx[0];
        const cx1 = l.x0 + l.col_off[c0 + cell.columnspan] - cell.padx[1];
        const cy0 = l.y0 + l.row_off[r0] + cell.pady[0];
        const cy1 = l.y0 + l.row_off[r0 + cell.rowspan] - cell.pady[1];
        const aw = cx1 - cx0;
        const ah = cy1 - cy0;
        var width = num.add(widget_mod.layoutWidth(s), num.px(2 * @as(i64, cell.ipadx)));
        var height = num.add(s.req.h, num.px(2 * @as(i64, cell.ipady)));
        if (cell.sticky.e and cell.sticky.w) width = aw;
        if (cell.sticky.n and cell.sticky.s) height = ah;
        width = @min(width, aw);
        height = @min(height, ah);
        var x = cx0;
        if (!cell.sticky.w) x = if (cell.sticky.e) cx1 - width else cx0 + @divTrunc(aw - width, 2);
        var y = cy0;
        if (!cell.sticky.n) y = if (cell.sticky.s) cy1 - height else cy0 + @divTrunc(ah - height, 2);
        if (width < 1 or height < 1) {
            // A widget with no room is unmapped and keeps its old geometry.
            layout.setMapped(s, false);
            continue;
        }
        _ = layout.setGeomIn(w, s, .{ .x = num.px(x), .y = num.px(y), .w = num.px(width), .h = num.px(height) }, w.mapped);
    }
}

fn unlink(c: *Container, s: *Widget) void {
    for (c.slaves.items, 0..) |x, i| if (x == s) {
        _ = c.slaves.orderedRemove(i);
        return;
    };
}

fn forgetWidget(s: *Widget) void {
    const cell = cellOf(s) orelse return;
    if (cell.managed) {
        if (containerOf(cell.in)) |c| {
            unlink(c, s);
            if (c.slaves.items.len == 0 and c.propagate) layout.noManagedChild(cell.in);
        }
        cell.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
        cell.managed = false;
    }
    s.manager = null;
    layout.unmapForgotten(s);
}

fn release(w: *Widget) void {
    const c = containerOf(w) orelse return;
    for (c.slaves.items) |s| {
        const cell = cellOf(s).?;
        cell.managed = false;
        s.manager = null;
        layout.setMapped(s, false);
    }
    c.deinit();
    w.app.gpa.destroy(c);
    layout.dropData(w, &manager);
}

/// Ends the management of a widget and frees its cell.
fn forgetAtDelete(s: *Widget) void {
    forgetWidget(s);
    dropCell(s);
}

/// Frees the cell of a widget, also when `grid remove` kept it.
pub fn dropCell(s: *Widget) void {
    if (cellOf(s)) |cell| {
        s.app.gpa.destroy(cell);
        s.manager_data = null;
    }
}

pub const manager: layout.Manager = .{ .name = "grid", .measure = measure, .arrange = arrange, .forget = forgetAtDelete, .release = release, .has_content = hasContent, .propagates = propagates, .container_of = containerWidget, .has_foreign = hasForeign, .shares = true };

fn containerWidget(w: *const Widget) ?*Widget {
    const c = cellOf(w) orelse return null;
    return c.in;
}

fn propagates(w: *const Widget) bool {
    const c = containerOf(w) orelse return true;
    return c.propagate;
}

// ---- The command ----

const subcommands = [_][]const u8{ "anchor", "bbox", "columnconfigure", "configure", "content", "forget", "info", "location", "propagate", "remove", "rowconfigure", "size", "slaves" };
const sub_list = "anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, size, or slaves";
/// Tk 9 leaves the old name `slaves` out of its messages, and still takes it.
const sub_list9 = "anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, or size";

const Sub = enum { anchor, bbox, columnconfigure, configure, content, forget, info, location, propagate, remove, rowconfigure, size, slaves };

pub fn findPrefix(comptime T: type, names: []const []const u8, text: []const u8) ?struct { idx: usize, ambiguous: bool } {
    _ = T;
    var found: ?usize = null;
    var count: usize = 0;
    for (names, 0..) |n, i| {
        if (std.mem.eql(u8, n, text)) return .{ .idx = i, .ambiguous = false };
        if (std.mem.startsWith(u8, n, text)) {
            found = i;
            count += 1;
        }
    }
    if (found) |f| return .{ .idx = f, .ambiguous = count > 1 };
    return null;
}

fn strOf(it: *ztcl.Interp, v: Value) ztcl.Error![]const u8 {
    return try it.str(v);
}

/// The word of the container in a usage text: `window` in Tk 9.
fn masterWord(it: *ztcl.Interp) []const u8 {
    return if (it.tcl9()) "window" else "master";
}

fn findWidget(it: *ztcl.Interp, app: *App, path: []const u8) ztcl.Error!*Widget {
    return app.find(path) orelse options.badWindow(it, path);
}

/// `grid option arg ?arg ...?`
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    app.segmentsChanged();
    if (argv.len < 2) return it.wrongArgs("grid option arg ?arg ...?");
    const first = try strOf(it, argv[1]);
    if (first.len > 0 and (first[0] == '.' or std.mem.eql(u8, first, "x") or std.mem.eql(u8, first, "^"))) {
        return configureCmd(it, app, argv[1..]);
    }
    if (argv.len < 3) return it.wrongArgs("grid option arg ?arg ...?");
    const found = findPrefix(Sub, &subcommands, first) orelse
        return options.failCode(it, "TCL LOOKUP INDEX option", first, "bad option \"{s}\": must be {s}", .{ first, if (it.tcl9()) sub_list9 else sub_list });
    if (found.ambiguous) return options.failCode(it, "TCL LOOKUP INDEX option", first, "ambiguous option \"{s}\": must be {s}", .{ first, if (it.tcl9()) sub_list9 else sub_list });
    const sub: Sub = @fromBackingInt(@intCast(found.idx));
    const rest = argv[2..];
    return switch (sub) {
        .configure => configureCmd(it, app, rest),
        .forget => forgetCmd(it, app, rest, true),
        .remove => forgetCmd(it, app, rest, false),
        .info => infoCmd(it, app, rest),
        .size => sizeCmd(it, app, rest),
        .slaves => slavesCmd(it, app, rest, "slaves"),
        .content => slavesCmd(it, app, rest, "content"),
        .propagate => propagateCmd(it, app, rest),
        .anchor => anchorCmd(it, app, rest),
        .bbox => bboxCmd(it, app, rest),
        .location => locationCmd(it, app, rest),
        .columnconfigure => lineCmd(it, app, rest, .x),
        .rowconfigure => lineCmd(it, app, rest, .y),
    };
}

/// The options of `grid configure` for one window, in typed form: the
/// options of `types.Grid` of the API, with a widget in place of a
/// handle. The pads are as in `pack.Options`.
pub const Options = struct {
    row: ?i32 = null,
    column: ?i32 = null,
    rowspan: ?i32 = null,
    columnspan: ?i32 = null,
    sticky: ?[]const u8 = null,
    padx: ?i32 = null,
    padx_right: ?i32 = null,
    pady: ?i32 = null,
    pady_bottom: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    in_: ?*Widget = null,
};

/// The options of a command after their checks.
pub const Opts = struct {
    column: ?i64 = null,
    row: ?i64 = null,
    columnspan: ?i64 = null,
    rowspan: ?i64 = null,
    padx: ?[2]i32 = null,
    pady: ?[2]i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    sticky: ?Sticky = null,
    in: ?*Widget = null,
};

const opt_names = [_][]const u8{ "-column", "-columnspan", "-in", "-ipadx", "-ipady", "-padx", "-pady", "-row", "-rowspan", "-sticky" };
const opt_list = "-column, -columnspan, -in, -ipadx, -ipady, -padx, -pady, -row, -rowspan, or -sticky";

pub fn parseSticky(it: *ztcl.Interp, text: []const u8) ztcl.Error!Sticky {
    var s: Sticky = .{};
    for (text) |ch| switch (ch) {
        'n', 'N' => s.n = true,
        'e', 'E' => s.e = true,
        's', 'S' => s.s = true,
        'w', 'W' => s.w = true,
        ' ', ',', '\t', '\n' => {},
        else => return it.failCode("TK VALUE STICKY", "bad stickyness value \"{s}\": must be a string containing n, e, s, and/or w", .{text}),
    };
    return s;
}

fn stickyText(s: Sticky, buf: *[4]u8) []const u8 {
    var n: usize = 0;
    if (s.n) {
        buf[n] = 'n';
        n += 1;
    }
    if (s.e) {
        buf[n] = 'e';
        n += 1;
    }
    if (s.s) {
        buf[n] = 's';
        n += 1;
    }
    if (s.w) {
        buf[n] = 'w';
        n += 1;
    }
    return buf[0..n];
}

fn parseIndexValue(it: *ztcl.Interp, what: []const u8, text: []const u8, min: i64, kind: []const u8) ztcl.Error!i64 {
    const v = std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0) catch
        return it.fail("bad {s} value \"{s}\": must be {s}", .{ what, text, kind });
    if (v < min or v > 10000) return it.fail("bad {s} value \"{s}\": must be {s}", .{ what, text, kind });
    return v;
}

pub fn parsePad1(it: *ztcl.Interp, app: *App, text: []const u8, which: []const u8) ztcl.Error!i32 {
    const v = options.parsePixels(text, app.scaling);
    if (v == null or v.? < 0) return it.failCode("TK VALUE PADDING DIST", "bad {s} value \"{s}\": must be positive screen distance", .{ which, text });
    return v.?;
}

pub fn parsePad(it: *ztcl.Interp, app: *App, v: Value) ztcl.Error![2]i32 {
    const parts = try it.list(v);
    if (parts.len < 1 or parts.len > 2) return it.fail("wrong number of parts to pad specification", .{});
    const a = try parsePad1(it, app, try strOf(it, parts[0]), "pad");
    if (parts.len == 1) return .{ a, a };
    const b = try parsePad1(it, app, try strOf(it, parts[1]), "2nd pad");
    return .{ a, b };
}

fn parseOpts(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Options {
    var o: Options = .{};
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        const name = try strOf(it, args[i]);
        const found = findPrefix(void, &opt_names, name) orelse
            return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", name }, "bad option \"{s}\": must be " ++ opt_list, .{name});
        if (found.ambiguous) return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", name }, "ambiguous option \"{s}\": must be " ++ opt_list, .{name});
        const val = args[i + 1];
        const text = try strOf(it, val);
        switch (found.idx) {
            0 => o.column = @intCast(try parseIndexValue(it, "column", text, 0, "a non-negative integer")),
            1 => o.columnspan = @intCast(try parseIndexValue(it, "columnspan", text, 1, "a positive integer")),
            2 => o.in_ = try findWidget(it, app, text),
            3 => o.ipadx = try parsePad1(it, app, text, "ipadx"),
            4 => o.ipady = try parsePad1(it, app, text, "ipady"),
            5 => {
                const p = try parsePad(it, app, val);
                o.padx = p[0];
                o.padx_right = p[1];
            },
            6 => {
                const p = try parsePad(it, app, val);
                o.pady = p[0];
                o.pady_bottom = p[1];
            },
            7 => o.row = @intCast(try parseIndexValue(it, "row", text, 0, "a non-negative integer")),
            8 => o.rowspan = @intCast(try parseIndexValue(it, "rowspan", text, 1, "a positive integer")),
            9 => {
                _ = try parseSticky(it, text);
                o.sticky = text;
            },
            else => unreachable,
        }
    }
    return o;
}

fn isRelative(s: []const u8) bool {
    return s.len == 1 and (s[0] == '-' or s[0] == 'x' or s[0] == '^');
}

/// True when `c` can have the content `w`: it is the parent of `w` or a
/// widget under the parent, in the same toplevel.
pub fn canHold(c: *const Widget, w: *const Widget) bool {
    return isDescendant(c, w.parent orelse return false) and @constCast(c).toplevel() == @constCast(w).toplevel();
}

pub fn isDescendant(w: *const Widget, of: *const Widget) bool {
    var x: ?*const Widget = w;
    while (x) |p| : (x = p.parent) if (p == of) return true;
    return false;
}

/// The first row after the content.
fn nextRow(c: *const Container) i64 {
    var r: i64 = 0;
    for (c.slaves.items) |s| {
        const cell = cellOf(s).?;
        r = @max(r, @as(i64, cell.row) + cell.rowspan);
    }
    return r;
}

fn configureCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    // Split the words from the options.
    var n_words: usize = 0;
    while (n_words < args.len) : (n_words += 1) {
        const s = try strOf(it, args[n_words]);
        if (s.len > 1 and s[0] == '-') {
            // Tk wants a window first: an option there is a bad argument.
            if (n_words == 0) return it.failCode("TK GRID BAD_PARAMETER", "bad argument \"{s}\": must be name of window", .{s});
            break;
        }
        // Tk looks up each window as it reads it, so a bad window before a
        // bad shortcut gives its own error.
        if (s.len > 1 and s[0] == '.' and app.find(s) == null) return options.badWindow(it, s);
        if (s.len == 0 or !(s[0] == '.' or isRelative(s))) {
            if (s.len <= 1) return it.failCode("TK GRID SHORTCUT_USAGE", "invalid window shortcut, \"{s}\" should be '-', 'x', or '^'", .{s});
            if (n_words == 0) return it.failCode("TK GRID BAD_PARAMETER", "bad argument \"{s}\": must be name of window", .{s});
            return it.fail("unexpected parameter \"{s}\" in configure list: should be window name or option", .{s});
        }
    }
    const words = args[0..n_words];
    const opt_args = args[n_words..];
    if (opt_args.len % 2 != 0) return it.fail("extra option or option with no value", .{});

    // The container: -in, or the parent of the first window.
    // A `-` extends the window before it, so it cannot follow `x` or `^`.
    var last: u8 = 0;
    for (words) |wd| {
        const s = try strOf(it, wd);
        if (s[0] == '-' and (last == 'x' or last == '^')) return it.fail("must specify window before shortcut '-'", .{});
        if (s[0] != '-') last = s[0];
    }
    // A `^` can come before the first window: `grid ^ .b` extends the
    // window above in the container of `.b`.
    var first_window: ?*Widget = null;
    var caret = false;
    for (words) |wd| {
        const s = try strOf(it, wd);
        if (s[0] == '^') caret = true;
        if (s[0] != '.') continue;
        const w = try findWidget(it, app, s);
        if (first_window == null) first_window = w;
    }
    const o = try lower(it, try parseOpts(it, app, opt_args));
    // With `-in`, a line of `^` and `x` needs no window.
    if (first_window == null) if (o.in) |c| if (caret) return place(it, app, words, c, o);
    if (first_window == null) {
        if (it.tcl9()) return it.failCode("TK GRID SHORTCUT_USAGE", "{s}", .{if (caret) "can't use '^', can't find container window" else "can't determine container window"});
        return it.failCode("TK GRID SHORTCUT_USAGE", "{s}", .{if (caret) "can't use '^', cant find master" else "can't determine master window"});
    }
    // Check each window name before the options.
    for (words) |wd| {
        const s = try strOf(it, wd);
        if (s[0] == '.') {
            const w = try findWidget(it, app, s);
            if (w.isToplevel()) return it.failCode("TK GEOMETRY TOPLEVEL", "can't manage \"{s}\": it's a top-level window", .{s});
        }
    }
    return place(it, app, words, first_window.?, o);
}

/// The checks of the typed options of a call, and their form for
/// `place`. A value out of the range of Tcl gives the message of its word.
fn lower(it: *ztcl.Interp, o: Options) ztcl.Error!Opts {
    inline for (.{ "padx", "padx_right", "pady", "pady_bottom", "ipadx", "ipady" }) |n| {
        if (@field(o, n)) |v| if (v < 0) {
            const word = comptime if (std.mem.indexOfScalar(u8, n, '_')) |k| n[0..k] else n;
            return it.failCode("TK VALUE PADDING DIST", "bad " ++ word ++ " value \"{d}\": must be positive screen distance", .{v});
        };
    }
    inline for (.{ "row", "column", "rowspan", "columnspan" }) |n| {
        if (@field(o, n)) |v| {
            const span = comptime std.mem.endsWith(u8, n, "span");
            if (v < @intFromBool(span) or v > 10000)
                return it.fail("bad " ++ n ++ " value \"{d}\": must be " ++ (if (span) "a positive integer" else "a non-negative integer"), .{v});
        }
    }
    return .{
        .column = if (o.column) |v| v else null,
        .row = if (o.row) |v| v else null,
        .columnspan = if (o.columnspan) |v| v else null,
        .rowspan = if (o.rowspan) |v| v else null,
        .padx = if (o.padx) |a| .{ a, o.padx_right orelse a } else if (o.padx_right) |b| .{ 0, b } else null,
        .pady = if (o.pady) |a| .{ a, o.pady_bottom orelse a } else if (o.pady_bottom) |b| .{ 0, b } else null,
        .ipadx = o.ipadx,
        .ipady = o.ipady,
        .sticky = if (o.sticky) |t| try parseSticky(it, t) else null,
        .in = o.in_,
    };
}

/// `grid configure` of one window with typed options: the core of the
/// Tcl command and of the native API (src/api/adapt.zig).
pub fn configure(w: *Widget, o: Options) ztcl.Error!void {
    const it = w.app.it;
    const lo = try lower(it, o);
    if (w.isToplevel()) return it.failCode("TK GEOMETRY TOPLEVEL", "can't manage \"{s}\": it's a top-level window", .{w.path});
    _ = try place(it, w.app, &.{.{ .str = w.path }}, w, lo);
}

/// Grids the windows and the relative words (`x`, `-`, `^`) of `words`
/// with the options `o`: the work of `grid configure` after its checks of
/// the words. `first_window` is the first window of `words`. The typed
/// grid of the C ABI calls it too.
pub fn place(it: *ztcl.Interp, app: *App, words: []const Value, first_window: *Widget, o: Opts) ztcl.Error!Value {
    const container = o.in orelse rememberedIn(first_window) orelse (first_window.parent orelse return it.failCode("TK GEOMETRY TOPLEVEL", "can't manage \"{s}\": it's a top-level window", .{first_window.path}));
    for (words) |wd| {
        const s = try strOf(it, wd);
        if (s[0] != '.') continue;
        const w = app.find(s).?;
        if (w == container) return it.fail("window can't be managed in itself", .{});
        if (!canHold(container, w)) {
            if (it.tcl9()) return it.fail("can't put \"{s}\" inside \"{s}\"", .{ w.path, container.path });
            return it.fail("can't put {s} inside {s}", .{ w.path, container.path });
        }
        // A management loop: the container is placed by this widget.
        if (layout.wouldLoop(w, container)) return layout.failLoop(it, w, container);
    }

    // The old manager of each window lets go first, so a container that it
    // leaves empty can change its manager. A page of a notebook leaves it
    // below, after the checks: a failed command keeps the page.
    for (words) |wd| {
        const s = try strOf(it, wd);
        if (s[0] != '.') continue;
        const w = app.find(s).?;
        if (w.manager) |m| if (m != &manager and !m.coexists) m.forget(w);
    }
    const cont = try ensureContainer(container);
    try layout.checkShare(container, &manager, true, cont.propagate);
    const gpa = app.gpa;
    var col: i64 = 0;
    const row_default: i64 = o.row orelse nextRow(cont);
    var i: usize = 0;
    while (i < words.len) : (i += 1) {
        const s = try strOf(it, words[i]);
        switch (s[0]) {
            'x', '^' => col += 1,
            // The window before it consumes the "-" words that follow it.
            '-' => return it.fail("can't use '-' as the first argument", .{}),
            else => {
                const w = app.find(s).?;
                if (w.manager) |m| if (m != &manager) m.forget(w);
                var cell: *Cell = undefined;
                var fresh = false;
                if (cellOf(w)) |c| {
                    cell = c;
                } else {
                    cell = try gpa.create(Cell);
                    cell.* = .{ .in = container, .managed = false };
                    w.manager_data = cell;
                    fresh = true;
                }
                if (cell.managed and cell.in != container) {
                    if (containerOf(cell.in)) |old| {
                        unlink(old, w);
                        if (old.slaves.items.len == 0 and old.propagate) layout.noManagedChild(cell.in);
                    }
                    cell.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
                    cell.managed = false;
                    fresh = true;
                }
                const had_position = !fresh;
                const was_managed = cell.managed;
                // Look ahead for the "-" words that extend this widget.
                var extend: usize = 0;
                var j = i + 1;
                while (j < words.len) : (j += 1) {
                    const t = try strOf(it, words[j]);
                    if (t.len == 1 and t[0] == '-') extend += 1 else break;
                }
                if (!had_position) {
                    cell.column = @intCast(@min(col, 10000));
                    cell.row = @intCast(@min(row_default, 10000));
                }
                if (o.column) |v| cell.column = @intCast(v);
                if (o.row) |v| cell.row = @intCast(v);
                if (o.columnspan) |v| cell.columnspan = @intCast(v);
                if (o.rowspan) |v| cell.rowspan = @intCast(v);
                if (o.padx) |v| cell.padx = v;
                if (o.pady) |v| cell.pady = v;
                if (o.ipadx) |v| cell.ipadx = v;
                if (o.ipady) |v| cell.ipady = v;
                if (o.sticky) |v| cell.sticky = v;
                // A script can give any count of words. A span stops at 10000.
                if (!was_managed) cell.columnspan = @intCast(@min(@as(usize, cell.columnspan) + extend, 10000));
                checkBounds(it, cell) catch |e| {
                    if (fresh and !cell.managed) dropCell(w);
                    return e;
                };
                cell.in = container;
                if (!cell.managed) {
                    cell.managed = true;
                    cont.slaves.append(gpa, w) catch return error.OutOfMemory;
                    // The newest widget is first in the list of `grid slaves`.
                }
                w.manager = &manager;
                w.forgotten = false;
                // The widget follows the container, so its map state follows.
                w.dirty.layout = true;
                // A window that was here keeps its place, and the next new
                // window does not go after it.
                if (!was_managed) col += cell.columnspan;
                i += extend;
                container.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
            },
        }
    }
    try extendUp(it, app, cont, words, row_default);
    return Value.empty;
}

/// Gives each run of `^` words one more row of the windows above it. The
/// words follow the place of the window before them, or start at the first
/// column of `row_default`. A window fits when it starts in the column of
/// the word, is no wider than the rest of the run, and ends in the row
/// above. The newest one goes first.
fn extendUp(it: *ztcl.Interp, app: *App, cont: *Container, words: []const Value, row_default: i64) ztcl.Error!void {
    var col: i64 = 0;
    var before: ?*const Cell = null;
    var i: usize = 0;
    while (i < words.len) {
        const s = try strOf(it, words[i]);
        if (s[0] != '^') {
            if (s[0] == 'x') col += 1;
            if (s[0] == '.') {
                const cell = cellOf(app.find(s).?).?;
                before = cell;
                col = @as(i64, cell.column) + cell.columnspan;
            }
            i += 1;
            continue;
        }
        var run: usize = 1;
        while (i + run < words.len and (try strOf(it, words[i + run]))[0] == '^') run += 1;
        const row = if (before) |c| @as(i64, c.row) + c.rowspan - 1 else row_default;
        const a = above: {
            var k = cont.slaves.items.len;
            while (k > 0) {
                k -= 1;
                const c = cellOf(cont.slaves.items[k]).?;
                if (c.column == col and c.columnspan <= run and @as(i64, c.row) + c.rowspan == row) break :above cont.slaves.items[k];
            }
            return it.fail("can't find {s} to extend with \"^\"", .{if (it.tcl9()) "content" else "slave"});
        };
        const cell = cellOf(a).?;
        if (cell.rowspan < 10000) cell.rowspan += 1;
        try checkBounds(it, cell);
        col += cell.columnspan;
        i += @intCast(cell.columnspan);
        cell.in.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    }
}

/// The highest end of a span of rows or columns, as in Tk.
fn checkBounds(it: *ztcl.Interp, cell: *const Cell) ztcl.Error!void {
    if (@as(i64, cell.column) + cell.columnspan >= max_index) return it.fail("column out of bounds", .{});
    if (@as(i64, cell.row) + cell.rowspan >= max_index) return it.fail("row out of bounds", .{});
}

/// The container of a widget that grid manages or that `grid remove`
/// took out, while it is alive: a new `grid` keeps it with no -in.
fn rememberedIn(w: *Widget) ?*Widget {
    const cell = cellOf(w) orelse return null;
    return if (holds(w.toplevel(), cell.in)) cell.in else null;
}

/// True when `x` is `top` or a widget under it. Compares the pointers
/// only, so a container that was deleted is never read.
fn holds(top: *const Widget, x: *const Widget) bool {
    if (top == x) return true;
    for (top.children.items) |k| if (holds(k, x)) return true;
    return false;
}

fn forgetCmd(it: *ztcl.Interp, app: *App, args: []const Value, free_cell: bool) ztcl.Error!Value {
    for (args) |a| _ = try findWidget(it, app, try strOf(it, a));
    for (args) |a| {
        const w = app.find(try strOf(it, a)).?;
        if (w.manager != &manager) continue;
        if (free_cell) {
            forgetAtDelete(w);
        } else forgetWidget(w);
        w.forgotten = true;
    }
    return Value.empty;
}

fn slaveCell(w: *Widget) ?*Cell {
    const c = cellOf(w) orelse return null;
    return if (c.managed and w.manager == &manager) c else null;
}

fn infoCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len != 1) return it.wrongArgs("grid info window");
    const w = try findWidget(it, app, try strOf(it, args[0]));
    const cell = slaveCell(w) orelse return Value.empty;
    const a = it.alloc();
    var sb: [4]u8 = undefined;
    const items = try a.alloc(Value, 20);
    const names = [_][]const u8{ "-in", "-column", "-row", "-columnspan", "-rowspan", "-ipadx", "-ipady", "-padx", "-pady", "-sticky" };
    for (names, 0..) |n, i| items[i * 2] = .{ .str = n };
    // A copy: the result outlives a destroy of the container.
    items[1] = .{ .str = try a.dupe(u8, cell.in.path) };
    items[3] = .{ .int = cell.column };
    items[5] = .{ .int = cell.row };
    items[7] = .{ .int = cell.columnspan };
    items[9] = .{ .int = cell.rowspan };
    items[11] = .{ .int = cell.ipadx };
    items[13] = .{ .int = cell.ipady };
    items[15] = try padValue(a, cell.padx);
    items[17] = try padValue(a, cell.pady);
    items[19] = .{ .str = try a.dupe(u8, stickyText(cell.sticky, &sb)) };
    return ztcl.value.wrapList(a, items);
}

pub fn padValue(a: std.mem.Allocator, p: [2]i32) !Value {
    if (p[0] == p[1]) return .{ .int = p[0] };
    return ztcl.value.newList(a, &.{ .{ .int = p[0] }, .{ .int = p[1] } });
}

/// A list of integers, as Tk gives a size or a place.
fn ints(it: *ztcl.Interp, ns: []const i64) ztcl.Error!Value {
    const out = try it.alloc().alloc(Value, ns.len);
    for (ns, out) |n, *o| o.* = .{ .int = n };
    return ztcl.value.wrapList(it.alloc(), out);
}

fn containerArg(it: *ztcl.Interp, app: *App, v: Value) ztcl.Error!*Widget {
    return findWidget(it, app, try strOf(it, v));
}

fn sizeCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len != 1) return it.wrongArgs("grid size window");
    const w = try containerArg(it, app, args[0]);
    const c = containerOf(w) orelse return ints(it, &.{ 0, 0 });
    const d = dims(c);
    return ints(it, &.{ @intCast(d.cols), @intCast(d.rows) });
}

fn slavesCmd(it: *ztcl.Interp, app: *App, args: []const Value, cmdname: []const u8) ztcl.Error!Value {
    if (args.len < 1 or args.len % 2 == 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"grid {s} window ?-option value ...?\"", .{cmdname});
    const w = try containerArg(it, app, args[0]);
    var want_row: ?i64 = null;
    var want_col: ?i64 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 2) {
        const name = try strOf(it, args[i]);
        if (std.mem.eql(u8, name, "-row")) {
            want_row = try it.int(args[i + 1]);
        } else if (std.mem.eql(u8, name, "-column")) {
            want_col = try it.int(args[i + 1]);
        } else return options.failCode(it, "TCL LOOKUP INDEX option", name, "bad option \"{s}\": must be -column or -row", .{name});
        const v = (if (name[1] == 'r') want_row else want_col).?;
        if (v < 0) return it.failCode("TK GRID NEG_INDEX", "{d} is an invalid value: should NOT be < 0", .{v});
    }
    const a = it.alloc();
    var list: std.ArrayListUnmanaged(Value) = .empty;
    if (containerOf(w)) |c| {
        var k = c.slaves.items.len;
        while (k > 0) {
            k -= 1;
            const s = c.slaves.items[k];
            const cell = cellOf(s).?;
            if (want_row) |r| if (!(r >= cell.row and r < @as(i64, cell.row) + cell.rowspan)) continue;
            if (want_col) |cc| if (!(cc >= cell.column and cc < @as(i64, cell.column) + cell.columnspan)) continue;
            try list.append(a, .{ .str = try a.dupe(u8, s.path) });
        }
    }
    return ztcl.value.wrapList(a, try list.toOwnedSlice(a));
}

pub fn boolArg(it: *ztcl.Interp, v: Value) ztcl.Error!bool {
    const text = try strOf(it, v);
    if (options.parseBool(text)) |b| return b;
    if (std.fmt.parseInt(i64, text, 0)) |n| return n != 0 else |_| {}
    return it.failCode("TCL VALUE NUMBER", "expected boolean value but got \"{s}\"", .{text});
}

fn propagateCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len < 1 or args.len > 2) return it.wrongArgs("grid propagate window ?boolean?");
    const w = try containerArg(it, app, args[0]);
    if (args.len == 1) {
        const on = if (containerOf(w)) |c| c.propagate else true;
        return .{ .int = @intFromBool(on) };
    }
    const b = try boolArg(it, args[1]);
    const c = try ensureContainer(w);
    if (b and !c.propagate) try layout.checkShare(w, &manager, false, true);
    if (c.propagate != b) {
        c.propagate = b;
        w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    }
    return Value.empty;
}

fn anchorCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len < 1 or args.len > 2) return it.wrongArgs("grid anchor window ?anchor?");
    const w = try containerArg(it, app, args[0]);
    if (args.len == 1) {
        const an = if (containerOf(w)) |c| c.anchor else .nw;
        return .{ .str = @tagName(an) };
    }
    const text = try strOf(it, args[1]);
    const an: options.Anchor = @fromBackingInt(@intCast(options.anchorIndex(text) orelse
        return options.failCode(it, "TCL LOOKUP INDEX anchor", text, "bad anchor \"{s}\": must be n, ne, e, se, s, sw, w, nw, or center", .{text})));
    const c = try ensureContainer(w);
    if (c.anchor != an) {
        c.anchor = an;
        w.invalidate(.{ .style = false, .measure = false, .layout = true, .paint = true });
    }
    return Value.empty;
}

fn clampIdx(v: i64, n: usize) usize {
    if (v < 0) return 0;
    return @intCast(@min(v, @as(i64, @intCast(n))));
}

fn bboxCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len != 1 and args.len != 3 and args.len != 5) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"grid bbox {s} ?column row ?column row??\"", .{masterWord(it)});
    const w = try containerArg(it, app, args[0]);
    var c1: ?i64 = null;
    var r1: ?i64 = null;
    var c2: ?i64 = null;
    var r2: ?i64 = null;
    if (args.len >= 3) {
        c1 = try it.int(args[1]);
        r1 = try it.int(args[2]);
        c2 = c1;
        r2 = r1;
    }
    if (args.len == 5) {
        c2 = try it.int(args[3]);
        r2 = try it.int(args[4]);
    }
    const zero = try ints(it, &.{ 0, 0, 0, 0 });
    const c = containerOf(w) orelse return zero;
    if (c.slaves.items.len == 0) return zero;
    measurePending(c);
    var l = computeLayout(w, c, true) catch return error.OutOfMemory;
    defer l.deinit();
    var xa: i32 = 0;
    var xb: i32 = l.col_off[l.ncols];
    var ya: i32 = 0;
    var yb: i32 = l.row_off[l.nrows];
    if (c1) |ci| {
        // The two corners can come in any order.
        const ca = clampIdx(@min(c2.?, ci), l.ncols);
        const cb = clampIdx(@max(c2.?, ci) +| 1, l.ncols);
        const ra = clampIdx(@min(r2.?, r1.?), l.nrows);
        const rb = clampIdx(@max(r2.?, r1.?) +| 1, l.nrows);
        xa = l.col_off[ca];
        xb = l.col_off[cb];
        ya = l.row_off[ra];
        yb = l.row_off[rb];
    }
    return ints(it, &.{ l.x0 + xa, l.y0 + ya, xb - xa, yb - ya });
}

fn locationCmd(it: *ztcl.Interp, app: *App, args: []const Value) ztcl.Error!Value {
    if (args.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"grid location {s} x y\"", .{masterWord(it)});
    const w = try containerArg(it, app, args[0]);
    const x = options.parsePixels(try strOf(it, args[1]), app.scaling) orelse return options.failPixels(it, null, try strOf(it, args[1]), false);
    const y = options.parsePixels(try strOf(it, args[2]), app.scaling) orelse return options.failPixels(it, null, try strOf(it, args[2]), false);
    const c = containerOf(w) orelse return ints(it, &.{ -1, -1 });
    measurePending(c);
    var l = computeLayout(w, c, true) catch return error.OutOfMemory;
    defer l.deinit();
    const cx = locate(l.col_off, x - l.x0);
    const ry = locate(l.row_off, y - l.y0);
    return ints(it, &.{ cx, ry });
}

/// The line at `v`: the pixel at the end of a line is still in it, as
/// in Tk.
fn locate(off: []const i32, v: i32) i64 {
    if (v < 0) return -1;
    var i: usize = 0;
    while (i + 1 < off.len) : (i += 1) if (v <= off[i + 1]) return @intCast(i);
    return @intCast(off.len - 1);
}

/// Measures the content gridded since the last update, so `bbox` and
/// `location` count it, as Tk does.
fn measurePending(c: *const Container) void {
    for (c.slaves.items) |s| if (s.dirty.measure) {
        s.app.ensureStyle(s);
        layout.measureNow(s);
    };
}

const max_index: i64 = 10000;

const line_names = [_][]const u8{ "-minsize", "-pad", "-uniform", "-weight" };
const line_list = "-minsize, -pad, -uniform, or -weight";

fn lineValue(it: *ztcl.Interp, l: Line, which: usize) ztcl.Error!Value {
    return switch (which) {
        0 => .{ .int = l.minsize },
        1 => .{ .int = l.pad },
        2 => .{ .str = try it.alloc().dupe(u8, l.uniform) },
        else => .{ .int = l.weight },
    };
}

fn lineCmd(it: *ztcl.Interp, app: *App, args: []const Value, axis: Axis) ztcl.Error!Value {
    const cmdname = if (axis == .x) "columnconfigure" else "rowconfigure";
    if (args.len < 2) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"grid {s} {s} index ?-option value ...?\"", .{ cmdname, masterWord(it) });
    const w = try containerArg(it, app, args[0]);
    // The index: a list of numbers, `all`, or widget paths.
    const idx_items = try it.list(args[1]);
    const a = it.alloc();
    var indexes: std.ArrayListUnmanaged(usize) = .empty;
    const c0 = containerOf(w);
    // A retrieval takes only integer indices, as in Tk.
    const retrieve = args.len <= 3;
    if (idx_items.len == 0) return it.fail("no {s} indices specified", .{if (axis == .x) "column" else "row"});
    for (idx_items) |iv| {
        const text = try strOf(it, iv);
        if (retrieve and (std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0) catch null) == null)
            return it.fail("expected integer but got \"{s}\" (when retrieving options only integer indices are allowed)", .{text});
        if (std.mem.eql(u8, text, "all")) {
            if (c0) |c| for (c.slaves.items) |s| {
                const cell = cellOf(s).?;
                const first: usize = if (axis == .x) cell.column else cell.row;
                const span: usize = if (axis == .x) cell.columnspan else cell.rowspan;
                for (first..first + span) |k| try addUnique(&indexes, a, k);
            };
        } else if (text.len > 0 and text[0] == '.') {
            const sw = app.find(text) orelse return it.fail("illegal index \"{s}\"", .{text});
            const cell = slaveCell(sw);
            if (cell == null or cell.?.in != w) return it.fail("the window \"{s}\" is not managed by \"{s}\"", .{ text, w.path });
            const first: usize = if (axis == .x) cell.?.column else cell.?.row;
            const span: usize = if (axis == .x) cell.?.columnspan else cell.?.rowspan;
            for (first..first + span) |k| try addUnique(&indexes, a, k);
        } else {
            const v = std.fmt.parseInt(i64, std.mem.trim(u8, text, " "), 0) catch {
                if (args.len <= 3) return it.fail("expected integer but got \"{s}\" (when retrieving options only integer indices are allowed)", .{text});
                return it.fail("illegal index \"{s}\"", .{text});
            };
            // A retrieval of a line past the last one gives its defaults.
            if (v < 0 or (v > max_index and !retrieve)) return it.fail("\"{s}\" is out of range", .{text});
            try addUnique(&indexes, a, @intCast(@min(v, max_index + 1)));
        }
    }
    const opt_args = args[2..];
    if (opt_args.len == 0 or opt_args.len == 1) {
        if (indexes.items.len != 1) return it.fail("must specify a single element on retrieval", .{});
        const l = if (c0) |c| lineAt(if (axis == .x) c.cols.items else c.rows.items, indexes.items[0]) else Line{};
        if (opt_args.len == 1) {
            const name = try strOf(it, opt_args[0]);
            const f = findPrefix(void, &line_names, name) orelse return it.fail("bad option \"{s}\": must be " ++ line_list, .{name});
            return lineValue(it, l, f.idx);
        }
        const items = try a.alloc(Value, 8);
        for (line_names, 0..) |n, i| {
            items[i * 2] = .{ .str = n };
            items[i * 2 + 1] = try lineValue(it, l, i);
        }
        return ztcl.value.wrapList(a, items);
    }
    if (opt_args.len % 2 != 0) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"grid {s} {s} index ?-option value ...?\"", .{ cmdname, masterWord(it) });
    // Parse all the options first, then apply.
    var set_minsize: ?i32 = null;
    var set_pad: ?i32 = null;
    var set_uniform: ?[]const u8 = null;
    var set_weight: ?i32 = null;
    var i: usize = 0;
    while (i < opt_args.len) : (i += 2) {
        const name = try strOf(it, opt_args[i]);
        const f = findPrefix(void, &line_names, name) orelse return it.fail("bad option \"{s}\": must be " ++ line_list, .{name});
        const text = try strOf(it, opt_args[i + 1]);
        switch (f.idx) {
            0 => set_minsize = options.parsePixels(text, app.scaling) orelse return options.failPixels(it, null, text, false),
            1 => {
                const v = options.parsePixels(text, app.scaling) orelse return options.failPixels(it, null, text, false);
                if (v < 0) return it.fail("invalid arg \"{s}\": should be non-negative", .{name});
                set_pad = v;
            },
            2 => set_uniform = text,
            else => {
                const v = try it.int(opt_args[i + 1]);
                if (v < 0) return it.fail("invalid arg \"{s}\": should be non-negative", .{name});
                set_weight = @intCast(@min(v, 1 << 20));
            },
        }
    }
    const c = try ensureContainer(w);
    const list = if (axis == .x) &c.cols else &c.rows;
    for (indexes.items) |k| {
        while (list.items.len <= k) try list.append(c.gpa, .{});
        const l = &list.items[k];
        if (set_minsize) |v| l.minsize = v;
        if (set_pad) |v| l.pad = v;
        if (set_weight) |v| l.weight = v;
        if (set_uniform) |u| {
            const owned: []const u8 = if (u.len == 0) "" else try c.gpa.dupe(u8, u);
            if (l.uniform.len != 0) c.gpa.free(l.uniform);
            l.uniform = owned;
        }
    }
    w.invalidate(.{ .style = false, .measure = true, .layout = true, .paint = true });
    return Value.empty;
}

fn addUnique(list: *std.ArrayListUnmanaged(usize), a: std.mem.Allocator, k: usize) !void {
    for (list.items) |x| if (x == k) return;
    try list.append(a, k);
}

/// True when the container manages a widget of another parent.
fn hasForeign(w: *const Widget) bool {
    for (slavesOf(w)) |s| if (s.parent != w) return true;
    return false;
}
