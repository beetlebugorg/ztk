//! Text along a path (ticket D4 of docs/dev/canvas-scene.md, ztk#1260):
//! the options `-along`, `-alongoffset`, `-alongalign`, and
//! `-alongnormal` of a text item.
//!
//! `Track` is the base line: the segments of the base item under its
//! `-transform`, cut into short spans. A span has its start as a length
//! from the start of the path, its two ends, and the direction at each
//! end. A curve gives its true directions, so a glyph on a curve turns
//! smoothly from span to span. A point of the track is a binary search.
//!
//! `Walk` steps through the lines of the layout of the text (`TextCache`)
//! and gives a unit for each cluster of glyphs, as the "typographic
//! characters" of SVG. The rules are those of `textPath` in SVG 2. The
//! middle of a unit goes to the point of the path at the offset plus the
//! distance of the middle from the anchor of the text. The unit turns to
//! the direction of the path there. A unit whose middle is off the path
//! does not show. A path of one closed subpath has no end: a unit past
//! the end goes on at the start, for at most one turn of the path. The
//! base line of the text is on the path.
//!
//! `-anchor` names the left or the right edge of the text on its base
//! line. The `text-anchor` of SVG names the start or the end of the
//! reading direction, so for text from right to left `w` is `end` and `e`
//! is `start`. The part of a closed path that SVG gives to each pair of
//! `text-anchor` and `direction` is then one rule: after the offset for
//! `w`, before it for `e`, and a half on each side for the middle.
//!
//! A text with spans (`spans.zig`) keeps the font, the color, the
//! underline, and the base line of each span. A line has one run with the
//! glyphs of all its spans, so a unit is a cluster of that run, and
//! `Unit.part` is its piece.
//!
//! These cases are choices of ztk. A path of the length 0 shows no text.
//! Several subpaths join to one length, with no wrap. Each next line of a
//! text is one line height further on the normal, with the heights of its
//! own spans. A glyph at a corner
//! has the direction of the segment after the corner.
//!
//! In a canvas with `-yorigin bottom`, y goes up and the text still reads
//! as in the window. The track stays in canvas space, and `Walk.spaceAt`
//! makes the matrix of a unit in the space with negated y and turns it
//! back, so the matrix has a reflection and each consumer works in canvas
//! space. `Walk.flip` tells it.
//!
//! The texts with one value of `-along` have the same base line. A
//! `Group` keeps the value, the base item, the track, and the texts, and
//! `State` finds a group by its value and by its base item. These changes
//! mark the texts of a group, and the next layout finds the base again:
//!
//! - the shape of the base item (`moved`), and its delete (`gone`),
//! - the base item loses the tag (`retagged`) or its place (`placed`),
//! - a new match is below the base item (`placed`, `retagged`).
//!
//! An item asks only for the groups of its ID and of its tags, and for
//! each group with a tag expression, so the work of a change does not
//! grow with the count of the texts that it does not change. `State.work`
//! counts it, and `charge` spends it from the compute limit. A canvas with
//! no such text pays one test of a count.
//!
//! The coordinates of a script can be huge. A path with a point past
//! `far` has no track, a curve has a bounded count of spans, and each
//! other step is linear in the glyphs and the segments.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const widget = @import("../widget.zig");
const pathdata = @import("../draw/pathdata.zig");
const shape = @import("../text/shape.zig");
const items = @import("items.zig");
const pathitem = @import("pathitem.zig");
const search = @import("search.zig");
const tags_mod = @import("tags.zig");
const xform = @import("xform.zig");
const canvas = @import("canvas.zig");
const Widget = widget.Widget;
const ItemT = canvas.ItemT;
const TextCache = canvas.TextCache;
const dataOf = canvas.dataOf;
const P = pathdata.P;
const Seg = pathdata.Seg;

/// The largest coordinate of a track.
const far = 1e12;

/// The most spans that the curves of a path share, and the most of one.
const max_spans = 1 << 16;
const max_curve = 1000;

/// A point of a track and the direction there, a unit vector.
pub const Frame = struct { p: P, t: P };

pub const Track = struct {
    spans: []Span = &.{},
    total: f64 = 0,
    /// One subpath with a close: the text goes on past the end.
    closed: bool = false,

    const Span = struct { at: f64, len: f64, a: P, b: P, ta: P, tb: P };

    pub fn deinit(tr: *Track, gpa: std.mem.Allocator) void {
        gpa.free(tr.spans);
        tr.* = .{};
    }

    /// The track of `segs`, which have no arc (`mapped`). A path with no
    /// length gives a track with the total 0.
    pub fn build(gpa: std.mem.Allocator, segs: []const Seg) !Track {
        var tr: Track = .{};
        var out: std.ArrayListUnmanaged(Span) = .empty;
        errdefer out.deinit(gpa);
        for (segs) |s| if (!near(s)) return tr;
        const budget = std.math.clamp(max_spans / @max(segs.len, 1), 4, max_curve);
        var cur: P = .{ 0, 0 };
        var begin: P = cur;
        for (segs) |s| switch (s) {
            .move => |p| {
                cur = p;
                begin = p;
            },
            .line => |p| {
                try tr.add(gpa, &out, cur, p, null, null);
                cur = p;
            },
            .quad => |q| {
                try tr.curve(gpa, &out, budget, .{ cur, lerp(cur, q[0], 2.0 / 3.0), lerp(q[1], q[0], 2.0 / 3.0), q[1] });
                cur = q[1];
            },
            .cubic => |c| {
                try tr.curve(gpa, &out, budget, .{ cur, c[0], c[1], c[2] });
                cur = c[2];
            },
            .arc => |a| {
                try tr.add(gpa, &out, cur, a.to, null, null);
                cur = a.to;
            },
            .close => {
                try tr.add(gpa, &out, cur, begin, null, null);
                cur = begin;
            },
        };
        tr.closed = oneLoop(segs);
        tr.spans = try out.toOwnedSlice(gpa);
        return tr;
    }

    fn add(tr: *Track, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Span), a: P, b: P, ta: ?P, tb: ?P) !void {
        const len = std.math.hypot(b[0] - a[0], b[1] - a[1]);
        if (!(len > 1e-9)) return;
        const chord: P = .{ (b[0] - a[0]) / len, (b[1] - a[1]) / len };
        try out.append(gpa, .{ .at = tr.total, .len = len, .a = a, .b = b, .ta = ta orelse chord, .tb = tb orelse chord });
        tr.total += len;
    }

    fn curve(tr: *Track, gpa: std.mem.Allocator, out: *std.ArrayListUnmanaged(Span), most: usize, c: [4]P) !void {
        var len: f64 = 0;
        for (c[0..3], c[1..4]) |a, b| len += std.math.hypot(b[0] - a[0], b[1] - a[1]);
        const want = @ceil(@sqrt(len / pathitem.tolerance));
        const n: usize = @intFromFloat(std.math.clamp(want, 1, @as(f64, @floatFromInt(most))));
        var prev = c[0];
        var tp = slope(c, 0);
        for (1..n + 1) |i| {
            const u = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(n));
            const q = pathdata.cubicAt(c[0], c[1], c[2], c[3], u);
            const tq = slope(c, u);
            try tr.add(gpa, out, prev, q, tp, tq);
            prev = q;
            tp = tq;
        }
    }

    /// The point at the length `s` from the start, which is in
    /// [0, total]. The track has a length.
    pub fn frame(tr: *const Track, s: f64) Frame {
        var lo: usize = 0;
        var hi: usize = tr.spans.len;
        while (hi - lo > 1) {
            const mid = lo + (hi - lo) / 2;
            if (tr.spans[mid].at <= s) lo = mid else hi = mid;
        }
        const k = tr.spans[lo];
        const u = std.math.clamp((s - k.at) / k.len, 0, 1);
        const t = lerp(k.ta, k.tb, u);
        return .{
            .p = lerp(k.a, k.b, u),
            .t = unit(t) orelse .{ (k.b[0] - k.a[0]) / k.len, (k.b[1] - k.a[1]) / k.len },
        };
    }

    /// The length of the point for the distance `d` from the anchor of
    /// the text, whose place is at `offset`. `part` is the part of the
    /// text before its anchor, from 0 to 1. Null for a point off the path.
    pub fn place(tr: *const Track, offset: f64, d: f64, part: f64) ?f64 {
        if (!(tr.total > 0)) return null;
        const s = offset + d;
        if (tr.closed) {
            const lo = -part * tr.total;
            if (!(d >= lo and d <= lo + tr.total)) return null;
            return @mod(s, tr.total);
        }
        return if (s >= 0 and s <= tr.total) s else null;
    }
};

fn lerp(a: P, b: P, u: f64) P {
    return .{ a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u };
}

fn unit(v: P) ?P {
    const l = std.math.hypot(v[0], v[1]);
    return if (l > 1e-9) .{ v[0] / l, v[1] / l } else null;
}

/// The direction of a cubic at `u`, or null at a point where it stands
/// still: the span then has the direction of its chord.
fn slope(c: [4]P, u: f64) ?P {
    const v = 1 - u;
    var d: P = undefined;
    for (&d, 0..) |*o, k| o.* = v * v * (c[1][k] - c[0][k]) + 2 * u * v * (c[2][k] - c[1][k]) + u * u * (c[3][k] - c[2][k]);
    return unit(d);
}

fn near(s: Seg) bool {
    const ok = struct {
        fn f(ps: []const P) bool {
            for (ps) |p| for (p) |v| if (!(@abs(v) <= far)) return false;
            return true;
        }
    }.f;
    return switch (s) {
        .move, .line => |p| ok(&.{p}),
        .quad => |q| ok(&q),
        .cubic => |c| ok(&c),
        .arc => |a| ok(&.{a.to}),
        .close => true,
    };
}

/// True for one subpath that ends with its close.
fn oneLoop(segs: []const Seg) bool {
    if (segs.len < 3 or segs[segs.len - 1] != .close) return false;
    for (segs[1 .. segs.len - 1]) |s| if (s == .move or s == .close) return false;
    return true;
}

/// The segments of an item under its `-transform`, each arc as cubics.
/// Null for an item with no path. The result is of `a`, an arena.
pub fn mapped(a: std.mem.Allocator, base: *ItemT) !?[]Seg {
    const segs = (try pathitem.segsOf(a, base)) orelse return null;
    const m = base.style.attr.transform orelse xform.identity;
    var out: std.ArrayListUnmanaged(Seg) = .empty;
    try out.ensureTotalCapacity(a, segs.len);
    var cur: P = .{ 0, 0 };
    var begin: P = cur;
    for (segs) |s| {
        switch (s) {
            .move => |p| try out.append(a, .{ .move = xform.apply(m, p[0], p[1]) }),
            .line => |p| try out.append(a, .{ .line = xform.apply(m, p[0], p[1]) }),
            .quad => |q| try out.append(a, .{ .quad = .{ xform.apply(m, q[0][0], q[0][1]), xform.apply(m, q[1][0], q[1][1]) } }),
            .cubic => |c| try out.append(a, .{ .cubic = .{ xform.apply(m, c[0][0], c[0][1]), xform.apply(m, c[1][0], c[1][1]), xform.apply(m, c[2][0], c[2][1]) } }),
            .arc => |r| {
                var c: [4][3]P = undefined;
                const n = pathdata.arcCubics(cur, r, &c);
                for (c[0..n]) |k| try out.append(a, .{ .cubic = .{ xform.apply(m, k[0][0], k[0][1]), xform.apply(m, k[1][0], k[1][1]), xform.apply(m, k[2][0], k[2][1]) } });
                if (n == 0) try out.append(a, .{ .line = xform.apply(m, r.to[0], r.to[1]) });
            },
            .close => try out.append(a, .close),
        }
        if (s == .move) begin = s.move;
        cur = s.end() orelse begin;
    }
    return out.items;
}

// ---- The texts along a path of a canvas ----

/// The place of a text item in its group.
pub const Cache = struct {
    group: *Group,
    /// The index in `Group.users`.
    at: usize,
};

/// The texts with one value of `-along`, which has one base line.
pub const Group = struct {
    /// Owns `text` and `q`.
    arena: std.heap.ArenaAllocator,
    text: []const u8 = "",
    /// The parsed text, or null for a text with an error.
    q: ?tags_mod.Query = null,
    /// The index in `State.broad`, for a text that is not the ID or a tag
    /// of the items that it matches.
    broad_at: ?usize = null,
    users: std.ArrayListUnmanaged(*ItemT) = .empty,
    base: ?*ItemT = null,
    /// The index in the list of `State.bases`.
    base_at: usize = 0,
    track: Track = .{},
    /// False when the next layout must find the base item again.
    valid: bool = false,
    /// Each text is marked, and none of them has a layout since then.
    marked: bool = false,

    fn matches(g: *const Group, w: *Widget, item: *const ItemT) bool {
        return search.matchesQuery(dataOf(w), g.q orelse return false, item);
    }
};

pub const State = struct {
    /// The groups by their text. A group has one text item or more.
    groups: std.StringHashMapUnmanaged(*Group) = .empty,
    /// The groups with a tag expression, `all`, or `current`.
    broad: std.ArrayListUnmanaged(*Group) = .empty,
    /// The base items, with their groups.
    bases: std.AutoArrayHashMapUnmanaged(*ItemT, std.ArrayListUnmanaged(*Group)) = .empty,
    /// The count of the texts and the groups that the changes visited.
    work: u64 = 0,
    /// The part of `work` that `charge` spent.
    paid: u64 = 0,

    pub fn deinit(st: *State, gpa: std.mem.Allocator) void {
        var gi = st.groups.valueIterator();
        while (gi.next()) |g| free(gpa, g.*);
        st.groups.deinit(gpa);
        st.broad.deinit(gpa);
        for (st.bases.values()) |*l| l.deinit(gpa);
        st.bases.deinit(gpa);
    }

    /// True when the canvas has a text along a path with a layout.
    pub fn any(st: *const State) bool {
        return st.groups.count() > 0;
    }

    fn free(gpa: std.mem.Allocator, g: *Group) void {
        g.track.deinit(gpa);
        g.users.deinit(gpa);
        g.arena.deinit();
        gpa.destroy(g);
    }

    /// Puts a text item into the group of its `-along`.
    fn join(st: *State, gpa: std.mem.Allocator, item: *ItemT) !*Cache {
        const c = try gpa.create(Cache);
        errdefer gpa.destroy(c);
        const text = item.style.attr.along;
        const g = st.groups.get(text) orelse try st.newGroup(gpa, text);
        errdefer if (g.users.items.len == 0) st.dropGroup(gpa, g);
        try g.users.append(gpa, item);
        c.* = .{ .group = g, .at = g.users.items.len - 1 };
        item.exm().along = c;
        return c;
    }

    fn newGroup(st: *State, gpa: std.mem.Allocator, text: []const u8) !*Group {
        const g = try gpa.create(Group);
        errdefer gpa.destroy(g);
        g.* = .{ .arena = .init(gpa) };
        errdefer g.arena.deinit();
        const a = g.arena.allocator();
        g.text = try a.dupe(u8, text);
        g.q = tags_mod.parse(a, g.text) catch |e| if (e == error.OutOfMemory) return error.OutOfMemory else null;
        try st.broad.ensureUnusedCapacity(gpa, 1);
        try st.groups.putNoClobber(gpa, g.text, g);
        if (g.q) |q| if (isBroad(q, g.text)) {
            g.broad_at = st.broad.items.len;
            st.broad.appendAssumeCapacity(g);
        };
        return g;
    }

    /// False for a query that finds its items by the text itself: an ID in
    /// its usual form, or one tag.
    fn isBroad(q: tags_mod.Query, text: []const u8) bool {
        var buf: [16]u8 = undefined;
        return switch (q) {
            .id => |id| !std.mem.eql(u8, idText(&buf, id), text),
            .tag => std.mem.eql(u8, text, "current"),
            .all, .expr => true,
        };
    }

    /// Takes a group with no text item away.
    fn dropGroup(st: *State, gpa: std.mem.Allocator, g: *Group) void {
        st.leaveBase(gpa, g);
        _ = st.groups.remove(g.text);
        if (g.broad_at) |i| {
            _ = st.broad.swapRemove(i);
            if (i < st.broad.items.len) st.broad.items[i].broad_at = i;
        }
        free(gpa, g);
    }

    fn setBase(st: *State, gpa: std.mem.Allocator, g: *Group, base: ?*ItemT) !void {
        if (g.base == base) return;
        st.leaveBase(gpa, g);
        const b = base orelse return;
        const got = try st.bases.getOrPut(gpa, b);
        if (!got.found_existing) got.value_ptr.* = .empty;
        got.value_ptr.append(gpa, g) catch |e| {
            if (!got.found_existing) _ = st.bases.swapRemove(b);
            return e;
        };
        g.base = b;
        g.base_at = got.value_ptr.items.len - 1;
    }

    fn leaveBase(st: *State, gpa: std.mem.Allocator, g: *Group) void {
        const old = g.base orelse return;
        g.base = null;
        const l = st.bases.getPtr(old).?;
        _ = l.swapRemove(g.base_at);
        if (g.base_at < l.items.len) l.items[g.base_at].base_at = g.base_at;
        if (l.items.len > 0) return;
        l.deinit(gpa);
        _ = st.bases.swapRemove(old);
    }
};

fn idText(buf: *[16]u8, id: u32) []const u8 {
    return std.fmt.bufPrint(buf, "{d}", .{id}) catch unreachable;
}

/// True for a text item with a value of `-along`.
pub fn on(item: *const ItemT) bool {
    return item.type == .text and item.style.attr.along.len > 0;
}

/// Marks the texts of a group: the next layout finds the base again.
/// False when they have their marks since the last layout.
fn mark(w: *Widget, g: *Group) bool {
    if (g.marked) return false;
    g.marked = true;
    g.valid = false;
    const d = dataOf(w);
    d.along.work += g.users.items.len;
    for (g.users.items) |u| {
        u.box_state = .stale;
        d.spatial.stale(w.app.gpa, u);
    }
    return true;
}

/// Notes a change of the shape or the transform of `item`: the texts
/// along it get a new place. The caller tests `State.any`.
pub fn moved(w: *Widget, item: *ItemT) void {
    const l = dataOf(w).along.bases.getPtr(item) orelse return;
    for (l.items) |g| _ = mark(w, g);
}

/// Notes a new item, or a new place of `item` in the display order.
pub fn placed(w: *Widget, item: *ItemT) void {
    const st = &dataOf(w).along;
    if (!st.any()) return;
    var hit = false;
    // The next match can now be below it. An ID has no next match.
    if (st.bases.getPtr(item)) |l| for (l.items) |g| {
        if (g.q.? != .id and mark(w, g)) hit = true;
    };
    if (offer(w, item)) hit = true;
    if (hit) canvas.changed(w);
}

/// Notes new tags of `item`.
pub fn retagged(w: *Widget, item: *ItemT) void {
    const d = dataOf(w);
    if (!d.along.any()) return;
    var hit = false;
    if (d.along.bases.getPtr(item)) |l| for (l.items) |g| {
        d.along.work += 1;
        if (!g.matches(w, item) and mark(w, g)) hit = true;
    };
    // `create` sets the tags before the item has a place, and then calls
    // `placed`.
    if (d.store.get(item.id) == item and offer(w, item)) hit = true;
    if (hit) canvas.changed(w);
}

/// Notes a new order of all items.
pub fn sorted(w: *Widget) void {
    const st = &dataOf(w).along;
    if (!st.any()) return;
    var hit = false;
    for (st.bases.values()) |l| for (l.items) |g| {
        if (g.q.? != .id and mark(w, g)) hit = true;
    };
    if (hit) canvas.changed(w);
}

/// Marks each group whose first match is now `item`.
fn offer(w: *Widget, item: *ItemT) bool {
    const st = &dataOf(w).along;
    var hit = false;
    var buf: [16]u8 = undefined;
    if (st.groups.get(idText(&buf, item.id))) |g| if (offerTo(w, g, item)) {
        hit = true;
    };
    for (item.tagNames()) |t| if (st.groups.get(t)) |g| if (offerTo(w, g, item)) {
        hit = true;
    };
    for (st.broad.items) |g| if (offerTo(w, g, item)) {
        hit = true;
    };
    return hit;
}

fn offerTo(w: *Widget, g: *Group, item: *ItemT) bool {
    const d = dataOf(w);
    d.along.work += 1;
    if (g.marked or g.base == item or !g.matches(w, item)) return false;
    if (g.base) |b| if (!d.order.isBelow(item, b)) return false;
    return mark(w, g);
}

/// Notes a new value of `-along` of `item`: its next layout puts it into
/// the group of the value.
pub fn refChanged(w: *Widget, item: *ItemT) void {
    if (item.type == .text) drop(w, item);
}

/// Takes a text out of its group.
fn drop(w: *Widget, item: *ItemT) void {
    const c = item.ex().along orelse return;
    const gpa = w.app.gpa;
    const g = c.group;
    _ = g.users.swapRemove(c.at);
    if (c.at < g.users.items.len) g.users.items[c.at].exm().along.?.at = c.at;
    if (g.users.items.len == 0) dataOf(w).along.dropGroup(gpa, g);
    gpa.destroy(c);
    item.exm().along = null;
}

/// Notes that `item` goes away, before its memory does.
pub fn gone(w: *Widget, item: *ItemT) void {
    const st = &dataOf(w).along;
    if (!st.any()) return;
    st.work += 1;
    drop(w, item);
    var hit = false;
    while (st.bases.getPtr(item)) |l| {
        const g = l.items[l.items.len - 1];
        if (mark(w, g)) hit = true;
        st.leaveBase(w.app.gpa, g);
    }
    if (hit) canvas.changed(w);
}

/// Spends the work since the last call from the compute limit: one unit
/// for each text or group.
pub fn charge(w: *Widget, it: *ztcl.Interp) ztcl.Error!void {
    const st = &dataOf(w).along;
    const n = st.work - st.paid;
    if (n == 0) return;
    st.paid = st.work;
    try it.spendUnits(n);
}

/// The base line of a text, or null: no item matches `-along`, the item
/// has no path, or the path has no length.
pub fn trackOf(w: *Widget, item: *ItemT) !?*const Track {
    const d = dataOf(w);
    const st = &d.along;
    const gpa = w.app.gpa;
    const c = item.ex().along orelse try st.join(gpa, item);
    const g = c.group;
    if (!g.valid) {
        g.marked = false;
        // The search reads the items with the tag, or each item.
        const seen = if (g.broad_at != null) d.order.count else d.tag_index.countOf(g.text);
        st.work += 1 + seen / 16;
        g.track.deinit(gpa);
        var arena = std.heap.ArenaAllocator.init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const base = try search.firstIn(w, a, g.text);
        try st.setBase(gpa, g, base);
        if (base) |b| if (try mapped(a, b)) |segs| {
            g.track = try Track.build(gpa, segs);
        };
        g.valid = true;
    }
    return if (g.track.total > 0) &g.track else null;
}

// ---- The units of a text ----

/// One cluster of glyphs on the path. Its own space has the x axis along
/// the path, y down in the window, and the point 0 0 at the middle of the unit on the
/// base line of the first line of the text.
pub const Unit = struct {
    line: usize,
    /// The glyphs of the run of the line, `first` to `end`.
    first: usize,
    end: usize,
    /// The byte in the line where the cluster starts.
    cluster: usize,
    rtl: bool,
    /// The middle in the run and the half of the width, in canvas units.
    mid: f64,
    half: f64,
    /// The base line of its line.
    y: f64,
    /// Where the `y` of its glyphs counts from.
    pen: f64,
    /// The piece of the line for a text with spans, and its index.
    part: ?*const shape.Run.Part,
    piece: usize,
    /// The space of the unit to the space of the item.
    m: xform.Mat,

    /// The box of the unit in its own space.
    pub fn box(u: Unit, wk: *const Walk) [4]f64 {
        const top = u.y - wk.tc.rise(u.line);
        return .{ -u.half, top, u.half, top + wk.tc.height(u.line) };
    }

    /// The font of the glyphs.
    pub fn font(u: Unit, wk: *const Walk) @FieldType(shape.Run, "font") {
        return if (u.part) |p| p.run.font else wk.tc.runs[u.line].font;
    }

    /// The base line of its span.
    pub fn base(u: Unit) f64 {
        return if (u.part) |p| u.y - p.up else u.y;
    }

    /// The edge where the text of the unit starts, or with `after` the
    /// edge where it ends.
    pub fn edge(u: Unit, after: bool) f64 {
        return if (u.rtl == after) -u.half else u.half;
    }
};

pub const Walk = struct {
    item: *const ItemT,
    tc: *const TextCache,
    track: *const Track,
    scale: f64,
    /// The width of the widest line.
    width: f64,
    offset: f64,
    /// The part of the text before its anchor: 0, 0.5, or 1.
    part: f64,
    /// True when the y of the item goes up in the window.
    flip: bool,
    line: usize = 0,
    glyph: usize = 0,
    /// The piece of the glyph, and the glyph where the piece ends.
    piece: usize = 0,
    piece_end: usize = 0,

    /// The units of `item` with the layout for `scale`, or null when the
    /// text has no base line.
    pub fn init(w: *Widget, item: *ItemT, scale: f32) !?Walk {
        const track = (try trackOf(w, item)) orelse return null;
        const tc = try @import("extent.zig").textLayout(w, item, scale);
        const a = &item.style.attr;
        var wk: Walk = .{
            .item = item,
            .tc = tc,
            .track = track,
            .scale = scale,
            .width = 0,
            .offset = offsetOf(a, track),
            .part = switch (a.anchor) {
                .nw, .w, .sw => 0,
                .n, .center, .s => 0.5,
                .ne, .e, .se => 1,
            },
            .flip = dataOf(w).flip and !@import("layers.zig").onScreen(w, item),
        };
        for (0..tc.runs.len) |li| wk.width = @max(wk.width, wk.lineWidth(li));
        wk.goTo(0);
        return wk;
    }

    /// Goes to the first glyph of the line `li`.
    fn goTo(wk: *Walk, li: usize) void {
        wk.line = li;
        wk.glyph = 0;
        wk.piece = 0;
        const parts = if (li < wk.tc.runs.len) wk.tc.runs[li].parts else return;
        wk.piece_end = if (parts.len > 0) parts[0].run.glyphs.len else 0;
    }

    /// The base line of a line, down from that of the first line.
    pub fn lineBase(wk: *const Walk, li: usize) f64 {
        return wk.tc.top(li) + wk.tc.rise(li) - wk.tc.rise(0);
    }

    pub fn lineWidth(wk: *const Walk, li: usize) f64 {
        return wk.tc.runs[li].end_x / wk.scale;
    }

    /// The left edge of a line from the anchor, after `-justify`.
    pub fn lineLeft(wk: *const Walk, li: usize) f64 {
        const k: f64 = switch (wk.item.style.attr.justify) {
            .left => 0,
            .center => 0.5,
            .right => 1,
        };
        return (wk.width - wk.lineWidth(li)) * k - wk.width * wk.part;
    }

    /// The space at the distance `d` from the anchor, or null off the path.
    pub fn spaceAt(wk: *const Walk, d: f64) ?xform.Mat {
        const a = &wk.item.style.attr;
        const f = wk.track.frame(wk.track.place(wk.offset, d, wk.part) orelse return null);
        // The normal to the side of the tops of the glyphs is (ty, -tx).
        if (wk.flip) {
            // The same with the y of the frame negated, then turned back.
            const x = f.p[0] - f.t[1] * a.along_normal;
            const y = f.p[1] + f.t[0] * a.along_normal;
            if (a.along_align == .none) return .{ 1, 0, 0, -1, x, y };
            return .{ f.t[0], f.t[1], f.t[1], -f.t[0], x, y };
        }
        const px = f.p[0] + f.t[1] * a.along_normal;
        const py = f.p[1] - f.t[0] * a.along_normal;
        if (a.along_align == .none) return .{ 1, 0, 0, 1, px, py };
        return .{ f.t[0], f.t[1], -f.t[1], f.t[0], px, py };
    }

    /// The next unit on the path, from the first line down and from left
    /// to right in the line.
    pub fn next(wk: *Walk) ?Unit {
        while (wk.line < wk.tc.runs.len) {
            const run = &wk.tc.runs[wk.line];
            if (wk.glyph >= run.glyphs.len) {
                wk.goTo(wk.line + 1);
                continue;
            }
            const i = wk.glyph;
            const g = run.glyphs[i];
            var j = i + 1;
            while (j < run.glyphs.len and run.glyphs[j].cluster == g.cluster) j += 1;
            wk.glyph = j;
            while (wk.piece + 1 < run.parts.len and i >= wk.piece_end) {
                wk.piece += 1;
                wk.piece_end += run.parts[wk.piece].run.glyphs.len;
            }
            const x0: f64 = g.x / wk.scale;
            const x1: f64 = (if (j < run.glyphs.len) run.glyphs[j].x else run.end_x) / wk.scale;
            const mid = (x0 + x1) / 2;
            const m = wk.spaceAt(wk.lineLeft(wk.line) + mid) orelse continue;
            return .{
                .line = wk.line,
                .first = i,
                .end = j,
                .cluster = g.cluster,
                .rtl = g.rtl,
                .mid = mid,
                .half = @abs(x1 - x0) / 2,
                .y = wk.lineBase(wk.line),
                .pen = wk.tc.runBase(wk.line) - wk.tc.runBase(0),
                .part = if (run.parts.len > 0) &run.parts[wk.piece] else null,
                .piece = wk.piece,
                .m = m,
            };
        }
        return null;
    }

    /// The place of the insert cursor before the byte `at` of the text: a
    /// space, and the x, the top, and the bottom of the cursor in it. Null
    /// when the text there is off the path.
    pub fn caret(wk0: *const Walk, at: usize) ?struct { m: xform.Mat, x: f64, top: f64, end: f64 } {
        const li = for (wk0.tc.lines, wk0.tc.starts, 0..) |l, s, i| {
            if (at >= s and at <= s + l.len) break i;
        } else return null;
        const top = wk0.lineBase(li) - wk0.tc.rise(li);
        const end = top + wk0.tc.height(li);
        const run = &wk0.tc.runs[li];
        if (run.glyphs.len == 0) return .{ .m = wk0.spaceAt(wk0.lineLeft(li)) orelse return null, .x = 0, .top = top, .end = end };
        const byte = at - wk0.tc.starts[li];
        var wk = wk0.*;
        wk.goTo(li);
        // The first cluster at the byte or after it, else the last one.
        var after: ?Unit = null;
        var last: ?Unit = null;
        while (wk.next()) |u| {
            if (u.line != li) break;
            if (u.cluster >= byte and (after == null or u.cluster < after.?.cluster)) after = u;
            if (last == null or u.cluster > last.?.cluster) last = u;
        }
        const u = after orelse last orelse return null;
        return .{ .m = u.m, .x = u.edge(after == null), .top = top, .end = end };
    }

    /// The width of the shown part of a line: its spaces at the end are
    /// no part of it, as in the hit test of Tk.
    fn shown(wk: *const Walk, u: Unit) bool {
        return u.cluster < std.mem.trimEnd(u8, wk.tc.lines[u.line], " ").len;
    }
};

/// The place of the anchor of the text, as a length of the track.
fn offsetOf(a: *const items.Attr, tr: *const Track) f64 {
    return if (a.along_percent) a.along_offset / 100 * tr.total else a.along_offset;
}

/// The box of the units of a text on its path, in the space of the item.
/// Null when no unit shows. A text with no character has the box of its
/// insert cursor.
pub fn extent(w: *Widget, item: *ItemT) ?[4]f64 {
    var wk = (Walk.init(w, item, 1) catch null) orelse return null;
    var b: [4]f64 = .{ std.math.inf(f64), std.math.inf(f64), -std.math.inf(f64), -std.math.inf(f64) };
    while (wk.next()) |u| grow(&b, u.m, u.box(&wk));
    if (item.style.attr.text.len == 0) if (wk.caret(0)) |c| {
        grow(&b, c.m, .{ c.x - 0.5, c.top, c.x + 0.5, c.end });
    };
    return if (b[0] < b[2] and b[1] < b[3]) b else null;
}

fn grow(b: *[4]f64, m: xform.Mat, r: [4]f64) void {
    for (corners(m, r)) |q| b.* = .{ @min(b[0], q[0]), @min(b[1], q[1]), @max(b[2], q[0]), @max(b[3], q[1]) };
}

/// The corners of the box `r` under `m`, in order around it.
pub fn corners(m: xform.Mat, r: [4]f64) [4]P {
    return .{ xform.apply(m, r[0], r[1]), xform.apply(m, r[2], r[1]), xform.apply(m, r[2], r[3]), xform.apply(m, r[0], r[3]) };
}

/// A point of the item in the space of a unit. The space is a turn and a
/// move, or with `Walk.flip` a reflection and a move, so the transpose of
/// its matrix is the inverse.
fn local(m: xform.Mat, x: f64, y: f64) P {
    const dx = x - m[4];
    const dy = y - m[5];
    return .{ dx * m[0] + dy * m[1], dx * m[2] + dy * m[3] };
}

/// The distance from a point in the space of the item to the nearest unit.
pub fn dist(w: *Widget, item: *ItemT, x: f64, y: f64) f64 {
    var best: f64 = std.math.inf(f64);
    var wk = (Walk.init(w, item, 1) catch null) orelse return best;
    while (wk.next()) |u| {
        if (!wk.shown(u)) continue;
        const q = local(u.m, x, y);
        best = @min(best, items.boxDist(u.box(&wk), q[0], q[1]));
    }
    return best;
}

/// The byte index of the character at the nearest unit to a point of the
/// canvas. On the inner side of a curve the boxes of the units of the next
/// lines lie over each other: at the same distance, the unit whose middle
/// is nearest counts. Past the end of the last unit of a line, the index
/// is the end of the line.
pub fn byteAt(w: *Widget, item: *ItemT, x: f64, y: f64) usize {
    const inv = if (item.style.attr.transform) |m| xform.invert(m) orelse return 0 else xform.identity;
    const pt = xform.apply(inv, x, y);
    var wk = (Walk.init(w, item, 1) catch null) orelse return 0;
    var best: f64 = std.math.inf(f64);
    var best_mid: f64 = std.math.inf(f64);
    var at: usize = 0;
    while (wk.next()) |u| {
        const q = local(u.m, pt[0], pt[1]);
        const b = u.box(&wk);
        const d = items.boxDist(b, q[0], q[1]);
        const mid = std.math.hypot(q[0], q[1] - (b[1] + b[3]) / 2);
        if (!(d < best or (d == best and mid < best_mid))) continue;
        best = d;
        best_mid = mid;
        const start = wk.tc.starts[u.line];
        const run = &wk.tc.runs[u.line];
        const past = u.end == run.glyphs.len and !u.rtl and q[0] >= u.half;
        const before = u.first == 0 and u.rtl and q[0] < -u.half;
        at = start + if (past or before) wk.tc.lines[u.line].len else u.cluster;
    }
    return at;
}

/// The bytes of the units of a line, for an export that writes a text for
/// each unit. Glyphs go from left to right on the screen, so the end of a
/// cluster is the next start of a cluster in the bytes of the line.
pub const Bytes = struct {
    starts: std.ArrayListUnmanaged(bool) = .empty,
    line: ?usize = null,

    pub fn deinit(b: *Bytes, gpa: std.mem.Allocator) void {
        b.starts.deinit(gpa);
    }

    /// The text of `u`, or null when it has only white space.
    pub fn of(b: *Bytes, gpa: std.mem.Allocator, wk: *const Walk, u: Unit) !?[]const u8 {
        const line = wk.tc.lines[u.line];
        if (b.line != u.line) {
            b.line = null;
            try b.starts.resize(gpa, line.len);
            @memset(b.starts.items, false);
            for (wk.tc.runs[u.line].glyphs) |g| if (g.cluster < line.len) {
                b.starts.items[g.cluster] = true;
            };
            b.line = u.line;
        }
        if (u.cluster >= line.len) return null;
        var e = u.cluster + 1;
        while (e < line.len and !b.starts.items[e]) e += 1;
        const s = line[u.cluster..e];
        return if (std.mem.trim(u8, s, " \t\r\n").len == 0) null else s;
    }
};

/// The outlines of the glyphs in canvas space, for `path fromtext`.
pub fn outlines(w: *Widget, item: *ItemT, a: std.mem.Allocator, out: *std.ArrayListUnmanaged(Seg)) !void {
    const glyphs = @import("../draw/glyphs.zig");
    const base = item.style.attr.transform orelse xform.identity;
    var wk = (try Walk.init(w, item, 1)) orelse return;
    while (wk.next()) |u| {
        const run = &wk.tc.runs[u.line];
        const part: shape.Run = .{ .font = u.font(&wk), .glyphs = run.glyphs[u.first..u.end], .width = 0, .end_x = 0 };
        const m = xform.mul(base, u.m);
        try glyphs.runSegs(a, out, &part, -u.mid, u.pen, .{ .a = m[0], .b = m[1], .c = m[2], .d = m[3], .e = m[4], .f = m[5] });
    }
}

/// `move` of a text on a path: the offset changes by the part of (dx, dy)
/// along the direction of the path at the offset. A percentage stays one.
/// `among` tells whether the move has the base item too: the text then
/// goes with it. False when the text has no base line.
pub fn slide(w: *Widget, it: *ztcl.Interp, item: *ItemT, dx: f64, dy: f64, among: anytype) ztcl.Error!bool {
    dataOf(w).along.work += 1;
    const tr = (trackOf(w, item) catch return error.OutOfMemory) orelse return false;
    if (try among.has(item.ex().along.?.group.base.?)) return true;
    const a = &item.style.attr;
    // The move in the space of the item, before its transform.
    var v: P = .{ dx, dy };
    if (a.transform) |m| {
        const inv = xform.invert(m) orelse return true;
        v = .{ inv[0] * dx + inv[2] * dy, inv[1] * dx + inv[3] * dy };
    }
    const at = offsetOf(a, tr);
    const f = tr.frame(if (tr.closed) @mod(at, tr.total) else std.math.clamp(at, 0, tr.total));
    const d = v[0] * f.t[0] + v[1] * f.t[1];
    const to = std.math.clamp(a.along_offset + if (a.along_percent) d / tr.total * 100 else d, -1e9, 1e9);
    if (std.math.isNan(to)) return true;
    const text = try std.fmt.allocPrint(it.alloc(), "{d}{s}", .{ to, if (a.along_percent) "%" else "" });
    try @import("create.zig").configureItem(w, it, item, &.{ .{ .str = "-alongoffset" }, .{ .str = text } });
    @import("extent.zig").touch(w, item);
    return true;
}

// ---- Tests ----

const testing = std.testing;

fn testTrack(d: []const u8) !Track {
    const gpa = testing.allocator;
    const segs = try pathdata.parse(gpa, d);
    defer gpa.free(segs);
    return Track.build(gpa, segs);
}

test "canvas along: points and directions of a track" {
    const gpa = testing.allocator;
    var tr = try testTrack("M 0 0 H 10 V 20 M 100 0 H 110");
    defer tr.deinit(gpa);
    try testing.expectEqual(@as(f64, 40), tr.total);
    try testing.expect(!tr.closed);
    try testing.expectEqual(Frame{ .p = .{ 4, 0 }, .t = .{ 1, 0 } }, tr.frame(4));
    try testing.expectEqual(Frame{ .p = .{ 10, 5 }, .t = .{ 0, 1 } }, tr.frame(15));
    // The gap between two subpaths has no length.
    try testing.expectEqual(Frame{ .p = .{ 104, 0 }, .t = .{ 1, 0 } }, tr.frame(34));
    try testing.expectEqual(@as(?f64, null), tr.place(0, -1, 0));
    try testing.expectEqual(@as(?f64, null), tr.place(30, 11, 0));
    // A curve: the direction between its points follows the curve.
    var c = try testTrack("M 0 0 C 0 55.228 44.772 100 100 100");
    defer c.deinit(gpa);
    try testing.expectApproxEqAbs(@as(f64, 157.08), c.total, 0.1);
    const f = c.frame(c.total / 2);
    try testing.expectApproxEqAbs(@sqrt(0.5), f.t[0], 1e-3);
    try testing.expectApproxEqAbs(@sqrt(0.5), f.t[1], 1e-3);
}

test "canvas along: a closed path goes on past its end for one turn" {
    const gpa = testing.allocator;
    var tr = try testTrack("M 0 0 H 10 V 10 H 0 Z");
    defer tr.deinit(gpa);
    try testing.expect(tr.closed);
    try testing.expectEqual(@as(f64, 40), tr.total);
    try testing.expectEqual(@as(?f64, 5), tr.place(35, 10, 0));
    try testing.expectEqual(@as(?f64, null), tr.place(35, 41, 0));
    try testing.expectEqual(@as(?f64, 35), tr.place(0, -5, 0.5));
    try testing.expectEqual(@as(?f64, null), tr.place(0, -21, 0.5));
    try testing.expectEqual(@as(?f64, 30), tr.place(0, -10, 1));
    try testing.expectEqual(@as(?f64, null), tr.place(0, 1, 1));
    // The ends of the turn, with a negative offset and one past the
    // length: SVG tests the distance from the offset, then wraps.
    for ([_]struct { part: f64, lo: f64, hi: f64 }{
        // `w`: start from left to right, end from right to left.
        .{ .part = 0, .lo = 0, .hi = 40 },
        // The middle in both directions.
        .{ .part = 0.5, .lo = -20, .hi = 20 },
        // `e`: end from left to right, start from right to left.
        .{ .part = 1, .lo = -40, .hi = 0 },
    }) |c| for ([_]f64{ -50, -6, 0, 13, 60 }) |offset| {
        try testing.expectEqual(@as(?f64, null), tr.place(offset, c.lo - 0.5, c.part));
        try testing.expectEqual(@as(?f64, null), tr.place(offset, c.hi + 0.5, c.part));
        try testing.expectEqual(@as(?f64, @mod(offset + c.lo, 40)), tr.place(offset, c.lo, c.part));
        try testing.expectEqual(@as(?f64, @mod(offset + c.hi, 40)), tr.place(offset, c.hi, c.part));
    };
    // A segment after the close: the path has an end.
    var open = try testTrack("M 0 0 H 10 V 10 Z L 5 5");
    defer open.deinit(gpa);
    try testing.expect(!open.closed);
}

test "canvas along: a path with no length or a huge point has no track" {
    const gpa = testing.allocator;
    for ([_][]const u8{ "M 5 5", "M 5 5 L 5 5 Z", "M 5 5 C 5 5 5 5 5 5", "M 0 0 L 1e300 0", "M 0 0 C 0 0 1e200 1 2 2" }) |d| {
        var tr = try testTrack(d);
        defer tr.deinit(gpa);
        try testing.expectEqual(@as(f64, 0), tr.total);
        try testing.expectEqual(@as(?f64, null), tr.place(0, 0, 0));
    }
    const nan = std.math.nan(f64);
    var tr = try Track.build(gpa, &.{ .{ .move = .{ 0, 0 } }, .{ .line = .{ nan, 1 } } });
    defer tr.deinit(gpa);
    try testing.expectEqual(@as(usize, 0), tr.spans.len);
}

test "canvas along: the curves of a long path share a bounded count of spans" {
    const gpa = testing.allocator;
    const segs = try gpa.alloc(Seg, 40_000);
    defer gpa.free(segs);
    segs[0] = .{ .move = .{ 0, 0 } };
    for (segs[1..], 1..) |*s, i| {
        const x: f64 = @floatFromInt((i % 2) * 1_000_000);
        s.* = .{ .cubic = .{ .{ x, 0 }, .{ x, 1e6 }, .{ x, 1e6 } } };
    }
    var tr = try Track.build(gpa, segs);
    defer tr.deinit(gpa);
    try testing.expect(tr.spans.len <= 4 * segs.len);
    const f = tr.frame(tr.total);
    try testing.expect(std.math.isFinite(f.p[0]) and std.math.isFinite(f.t[1]));
}
