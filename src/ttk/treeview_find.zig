//! `search` and `sort` of `ttk::treeview` in Tk 9.1.
//!
//! `search PARENT ?OPTION ...? PATTERN` looks for PATTERN in the cells of
//! the children of PARENT, or of each item under it with `-recurse`. The
//! cells form a grid: the items in the order of the tree, and in each
//! item the shown columns. The search walks the grid forward or backward
//! from the start cell to the stop cell, and with `-wraparound` it goes
//! on at the other end up to the stop cell, which is by default the cell
//! just before the start. `-columns` limits the columns that it tests,
//! and the start and the stop cells keep their place in the grid. An
//! item gives one result, the first of its cells that matches; `-cell`
//! gives each cell, as a list of cells also when the result is one. A
//! match is an equal string, `string match` with `-glob`, or a regular
//! expression with `-regexp`, with `-nocase`; or an equal number with
//! `-integer` or `-real`, which skip an empty cell. An
//! empty pattern of an equal string matches each cell.
//!
//! `sort PARENT ?OPTION ...?` sorts the children of PARENT by the values
//! of a column with `lsort`, which keeps equal values in their order. A
//! cell that is empty goes first with `-ignoreempty`, or last when the
//! order is decreasing. `-recurse` sorts the children of each item under
//! PARENT too.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("../options.zig");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const ttk_style = @import("style.zig");
const tv = @import("treeview.zig");
const tree9 = @import("treeview_tree.zig");
const sel9 = @import("treeview_sel.zig");

const Widget = widget.Widget;
const Value = ztcl.Value;
const Item = tv.Item;

/// An option by its full name or by a unique start, with the messages
/// of Tcl_GetIndexFromObj.
fn pickOption(it: *ztcl.Interp, word: []const u8, list: []const []const u8) ztcl.Error!usize {
    for (list, 0..) |w, i| if (std.mem.eql(u8, w, word)) return i;
    var found: ?usize = null;
    var many = false;
    for (list, 0..) |w, i| if (word.len > 0 and std.mem.startsWith(u8, w, word)) {
        if (found != null) many = true;
        found = i;
    };
    if (found != null and !many) return found.?;
    const words = try ttk_style.joinOr(it.alloc(), list);
    return it.fail("{s} option \"{s}\": must be {s}", .{ if (many) "ambiguous" else "bad", word, words });
}

/// The value of a cell: the text in the tree column, else the value of
/// a data column.
fn cellText(it: *ztcl.Interp, item: *const Item, col: usize) ztcl.Error![]const u8 {
    if (col == 0) return item.text;
    const vals = try it.list(.{ .str = item.values });
    return if (col - 1 < vals.len) try it.str(vals[col - 1]) else "";
}

// ---- search ----

const search_opts = [_][]const u8{ "-all", "-ascii", "-backwards", "-cell", "-columns", "-dictionary", "-exact", "-forwards", "-glob", "-hidden", "-integer", "-nocase", "-not", "-real", "-recurse", "-recursive", "-regexp", "-start", "-stop", "-unicode", "-wraparound" };

const Kind = enum { text, integer, real };
const Mode = enum { exact, glob, regexp };

const Search = struct {
    kind: Kind = .text,
    mode: Mode = .exact,
    nocase: bool = false,
    back: bool = false,
    all: bool = false,
    cell: bool = false,
    not: bool = false,
    hidden: bool = false,
    recurse: bool = false,
    wrap: bool = false,
    columns: ?Value = null,
    start: ?Value = null,
    stop: ?Value = null,
};

/// Lowers an ASCII letter; other code points stay.
fn lower(c: u21) u21 {
    return if (c < 128) std.ascii.toLower(@intCast(c)) else c;
}

fn points(a: std.mem.Allocator, s: []const u8) ![]u21 {
    var out: std.ArrayList(u21) = .empty;
    var view = std.unicode.Utf8View.init(s) catch {
        for (s) |b| try out.append(a, b);
        return out.items;
    };
    var i = view.iterator();
    while (i.nextCodepoint()) |c| try out.append(a, c);
    return out.items;
}

fn eqPoint(x: u21, y: u21, nocase: bool) bool {
    return if (nocase) lower(x) == lower(y) else x == y;
}

/// `string match` on code points: `*`, `?`, `[...]`, and `\`.
fn glob(p: []const u21, s: []const u21, nocase: bool) bool {
    var pi: usize = 0;
    var si: usize = 0;
    while (pi < p.len) {
        switch (p[pi]) {
            '*' => {
                while (pi < p.len and p[pi] == '*') pi += 1;
                if (pi == p.len) return true;
                var k = si;
                while (k <= s.len) : (k += 1) if (glob(p[pi..], s[k..], nocase)) return true;
                return false;
            },
            '?' => {
                if (si >= s.len) return false;
                pi += 1;
                si += 1;
            },
            '[' => {
                if (si >= s.len) return false;
                const c = if (nocase) lower(s[si]) else s[si];
                pi += 1;
                var ok = false;
                while (pi < p.len and p[pi] != ']') {
                    var lo = p[pi];
                    var hi = lo;
                    if (pi + 2 < p.len and p[pi + 1] == '-' and p[pi + 2] != ']') {
                        hi = p[pi + 2];
                        pi += 2;
                    }
                    pi += 1;
                    if (nocase) {
                        lo = lower(lo);
                        hi = lower(hi);
                    }
                    if (c >= @min(lo, hi) and c <= @max(lo, hi)) ok = true;
                }
                if (pi < p.len) pi += 1;
                if (!ok) return false;
                si += 1;
            },
            else => {
                var c = p[pi];
                if (c == '\\' and pi + 1 < p.len) {
                    pi += 1;
                    c = p[pi];
                }
                if (si >= s.len or !eqPoint(c, s[si], nocase)) return false;
                pi += 1;
                si += 1;
            },
        }
    }
    return si == s.len;
}

const Pattern = struct {
    text: []const u8,
    pts: []const u21,
    int: i64 = 0,
    real: f64 = 0,
};

fn matches(it: *ztcl.Interp, o: Search, p: Pattern, s: []const u8) ztcl.Error!?bool {
    switch (o.kind) {
        .integer => {
            if (s.len == 0) return null;
            const n = it.int(.{ .str = s }) catch return options.notInt(it, s);
            return n == p.int;
        },
        .real => {
            if (s.len == 0) return null;
            const t = std.mem.trim(u8, s, " \t\n");
            const n = std.fmt.parseFloat(f64, t) catch return it.fail("expected floating-point number but got \"{s}\"", .{s});
            return n == p.real;
        },
        .text => {},
    }
    switch (o.mode) {
        .exact => {
            if (p.text.len == 0) return true;
            if (!o.nocase) return std.mem.eql(u8, p.text, s);
            const sp = try points(it.alloc(), s);
            if (sp.len != p.pts.len) return false;
            for (sp, p.pts) |x, y| if (!eqPoint(x, y, true)) return false;
            return true;
        },
        .glob => return glob(p.pts, try points(it.alloc(), s), o.nocase),
        .regexp => return try ztcl.regex.matches(it, p.text, s, o.nocase),
    }
}

/// The items of a search: the children of the parent, and with
/// `-recurse` the items under them, in the order of the tree.
fn searchItems(a: std.mem.Allocator, o: Search, item: *Item, out: *std.ArrayList(*Item)) !void {
    for (item.children.items) |c| {
        if (c.hidden and !o.hidden) continue;
        try out.append(a, c);
        if (o.recurse and (c.open or o.hidden)) try searchItems(a, o, c, out);
    }
}

pub fn search(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = tv.data(w);
    const a = it.alloc();
    const args = argv[2..];
    if (args.len < 2 or args.len > 24) return tree9.usage(it, w, "search", "parent ?-options ...? pattern");
    const parent = try tv.find(w, it, args[0]);
    const opts = args[1 .. args.len - 1];
    var o: Search = .{};
    var i: usize = 0;
    while (i < opts.len) : (i += 1) {
        const k = try pickOption(it, try it.str(opts[i]), &search_opts);
        const name = search_opts[k];
        const eq = std.mem.eql;
        if (eq(u8, name, "-columns") or eq(u8, name, "-start") or eq(u8, name, "-stop")) {
            if (i + 1 >= opts.len) return if (name[2] == 'o') it.fail("no column specified", .{}) else it.fail("no {s} item or cell specified", .{name[1..]});
            i += 1;
            switch (name[2]) {
                'o' => o.columns = opts[i],
                't' => if (name[3] == 'a') {
                    o.start = opts[i];
                } else {
                    o.stop = opts[i];
                },
                else => unreachable,
            }
            continue;
        }
        if (eq(u8, name, "-all")) o.all = true else if (eq(u8, name, "-ascii") or eq(u8, name, "-unicode")) {
            o.kind = .text;
        } else if (eq(u8, name, "-dictionary")) {
            o.kind = .text;
            o.nocase = true;
        } else if (eq(u8, name, "-integer")) o.kind = .integer else if (eq(u8, name, "-real")) o.kind = .real else if (eq(u8, name, "-backwards")) {
            o.back = true;
        } else if (eq(u8, name, "-forwards")) o.back = false else if (eq(u8, name, "-cell")) o.cell = true else if (eq(u8, name, "-exact")) {
            o.mode = .exact;
        } else if (eq(u8, name, "-glob")) o.mode = .glob else if (eq(u8, name, "-regexp")) o.mode = .regexp else if (eq(u8, name, "-hidden")) {
            o.hidden = true;
        } else if (eq(u8, name, "-nocase")) o.nocase = true else if (eq(u8, name, "-not")) o.not = true else if (eq(u8, name, "-wraparound")) {
            o.wrap = true;
        } else o.recurse = true;
    }
    // The pattern.
    const ptext = try it.str(args[args.len - 1]);
    var pat: Pattern = .{ .text = ptext, .pts = try points(a, ptext) };
    switch (o.kind) {
        .integer => pat.int = it.int(args[args.len - 1]) catch return options.notInt(it, ptext),
        .real => pat.real = std.fmt.parseFloat(f64, std.mem.trim(u8, ptext, " \t\n")) catch return it.fail("expected floating-point number but got \"{s}\"", .{ptext}),
        .text => if (o.mode == .regexp) {
            _ = try ztcl.regex.matches(it, ptext, "", o.nocase);
        },
    }
    // The grid.
    const cols = try tv.shownCols(w, a);
    const tested = try a.alloc(bool, cols.len);
    if (o.columns) |cv| {
        @memset(tested, false);
        for (try it.list(cv)) |c| {
            const k = try tv.columnArg(w, it, c);
            if (std.mem.indexOfScalar(usize, cols, k)) |p| tested[p] = true;
        }
    } else @memset(tested, true);
    var items: std.ArrayList(*Item) = .empty;
    try searchItems(a, o, parent, &items);
    // The start and the stop, checked before the walk.
    const start = try place(w, it, o, parent, o.start, "start", cols, items.items, o.back);
    const stop = try place(w, it, o, parent, o.stop, "stop", cols, items.items, !o.back);
    const n = items.items.len * cols.len;
    if (n == 0) return Value.empty;
    const first: usize = start orelse if (o.back) n - 1 else 0;
    const last: usize = stop orelse if (o.wrap)
        (if (o.back) (first + 1) % n else (first + n - 1) % n)
    else if (o.back) 0 else n - 1;
    var out: std.ArrayList(Value) = .empty;
    var prev: ?*Item = null;
    var p = first;
    var steps: usize = 0;
    while (steps < n) : (steps += 1) {
        const item = items.items[p / cols.len];
        const cp = p % cols.len;
        if (tested[cp] and !(prev == item and !o.cell)) {
            const hit = try matches(it, o, pat, try cellText(it, item, cols[cp]));
            if (hit) |h| if (h != o.not) {
                const v: Value = if (o.cell) try sel9.cellValue(it, d, .{ .item = item, .col = cols[cp] }) else try tv.idValue(it, item);
                if (!o.all) return if (o.cell) try ztcl.value.newList(a, &.{v}) else v;
                try out.append(a, v);
                prev = item;
            };
        }
        if (p == last) break;
        if (o.back) {
            if (p == 0) {
                if (!o.wrap) break;
                p = n - 1;
            } else p -= 1;
        } else {
            if (p == n - 1) {
                if (!o.wrap) break;
                p = 0;
            } else p += 1;
        }
    }
    return if (o.all) try ztcl.value.newList(a, out.items) else Value.empty;
}

/// The place in the grid of `-start` or `-stop`: an item, or a cell with
/// `-cell`. An item starts at its first column forward and at its last
/// column backward (`low` gives the first column).
fn place(w: *Widget, it: *ztcl.Interp, o: Search, parent: *Item, v: ?Value, what: []const u8, cols: []const usize, items: []const *Item, high: bool) ztcl.Error!?usize {
    const val = v orelse return null;
    const d = tv.data(w);
    var item: *Item = undefined;
    var col: ?usize = null;
    if (o.cell) {
        const words = try it.list(val);
        if (words.len != 2) return it.failCode("TTK TREE CELL", "Cell id must be a list of two elements", .{});
        item = try tv.find(w, it, words[0]);
        col = try tv.columnArg(w, it, words[1]);
    } else item = try tv.find(w, it, val);
    if (item == d.root) return it.fail("cannot {s} with root item", .{what});
    if (item == parent or !tv.isAncestor(parent, item)) return it.fail("Item {s} is not a descendant of {s}", .{ item.id, parent.id });
    const row = std.mem.indexOfScalar(*Item, items, item) orelse return null;
    if (cols.len == 0) return null;
    const cp: usize = if (col) |c| std.mem.indexOfScalar(usize, cols, c) orelse (if (high) cols.len - 1 else 0) else if (high) cols.len - 1 else 0;
    return row * cols.len + cp;
}

// ---- sort ----

const sort_opts = [_][]const u8{ "-ascii", "-column", "-command", "-decreasing", "-dictionary", "-ignoreempty", "-increasing", "-integer", "-nocase", "-real", "-recurse", "-recursive", "-unicode" };

pub fn sort(w: *Widget, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const a = it.alloc();
    const args = argv[2..];
    if (args.len < 1 or args.len > 16) return tree9.usage(it, w, "sort", "parent ?-options ...?");
    const parent = try tv.find(w, it, args[0]);
    var words: std.ArrayList(Value) = .empty;
    var col: ?usize = null;
    var recurse = false;
    var ignore_empty = false;
    var decreasing = false;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const name = sort_opts[try pickOption(it, try it.str(args[i]), &sort_opts)];
        const eq = std.mem.eql;
        if (eq(u8, name, "-column")) {
            if (i + 1 >= args.len) return it.fail("no column specified", .{});
            i += 1;
            col = try tv.columnArg(w, it, args[i]);
        } else if (eq(u8, name, "-command")) {
            if (i + 1 >= args.len) return it.fail("\"-command\" option must be followed by comparison command", .{});
            i += 1;
            try words.appendSlice(a, &.{ .{ .str = "-command" }, args[i] });
        } else if (eq(u8, name, "-recurse") or eq(u8, name, "-recursive")) {
            recurse = true;
        } else if (eq(u8, name, "-ignoreempty")) {
            ignore_empty = true;
        } else {
            if (eq(u8, name, "-decreasing")) decreasing = true;
            if (eq(u8, name, "-increasing")) decreasing = false;
            try words.append(a, .{ .str = if (eq(u8, name, "-unicode")) "-ascii" else name });
        }
    }
    // The default column is the first shown column.
    const k = col orelse blk: {
        const shown = try tv.shownCols(w, a);
        break :blk if (shown.len > 0) shown[0] else 1;
    };
    try sortChildren(w, it, try a.dupe(u8, parent.id), k, words.items, ignore_empty, decreasing, recurse);
    if (w.live()) tv.rowsChanged(w);
    return Value.empty;
}

/// The item with the id `id` now, or null.
fn itemOf(w: *Widget, id: []const u8) ?*Item {
    const d = tv.data(w);
    return if (id.len == 0) d.root else d.items.get(id);
}

/// Sorts the children of the item `id`. The script of `-command` can
/// delete and move items, or destroy the treeview, so the sort keeps only
/// ids and finds each item again after the script.
fn sortChildren(w: *Widget, it: *ztcl.Interp, id: []const u8, col: usize, opts: []const Value, ignore_empty: bool, decreasing: bool, recurse: bool) ztcl.Error!void {
    const a = it.alloc();
    const item = itemOf(w, id) orelse return;
    const kids = item.children.items;
    if (kids.len > 1) {
        var pairs: std.ArrayList(Value) = .empty;
        var empty: std.ArrayList([]const u8) = .empty;
        for (kids) |c| {
            const t = try a.dupe(u8, try cellText(it, c, col));
            const cid = try a.dupe(u8, c.id);
            if (ignore_empty and t.len == 0) {
                try empty.append(a, cid);
                continue;
            }
            try pairs.appendSlice(a, &.{ .{ .str = t }, .{ .str = cid } });
        }
        var cmd: std.ArrayList(Value) = .empty;
        try cmd.appendSlice(a, &.{ .{ .str = "lsort" }, .{ .str = "-stride" }, .{ .str = "2" }, .{ .str = "-index" }, .{ .str = "0" } });
        try cmd.appendSlice(a, opts);
        try cmd.append(a, try ztcl.value.newList(a, pairs.items));
        const sorted = try it.list(try it.eval(try it.str(try ztcl.value.newList(a, cmd.items))));
        if (!w.live()) return;
        const now = itemOf(w, id) orelse return;
        var ids: std.ArrayList([]const u8) = .empty;
        if (!decreasing) try ids.appendSlice(a, empty.items);
        var j: usize = 1;
        while (j < sorted.len) : (j += 2) try ids.append(a, try it.str(sorted[j]));
        if (decreasing) try ids.appendSlice(a, empty.items);
        var order: std.ArrayList(*Item) = .empty;
        for (ids.items) |x| if (itemOf(w, x)) |c| {
            if (c.parent == now) try order.append(a, c);
        };
        // The children that the script added stay after the sorted ones.
        if (order.items.len != now.children.items.len) {
            var sorted_set: std.AutoHashMapUnmanaged(*Item, void) = .empty;
            for (order.items) |c| try sorted_set.put(a, c, {});
            for (now.children.items) |c| if (!sorted_set.contains(c)) try order.append(a, c);
        }
        @memcpy(now.children.items, order.items);
    }
    if (!recurse) return;
    const parent = itemOf(w, id) orelse return;
    const below = try a.alloc([]const u8, parent.children.items.len);
    for (below, parent.children.items) |*x, c| x.* = try a.dupe(u8, c.id);
    for (below) |x| {
        try sortChildren(w, it, x, col, opts, ignore_empty, decreasing, true);
        if (!w.live()) return;
    }
}
