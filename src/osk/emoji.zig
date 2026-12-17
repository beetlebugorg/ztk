//! The emoji picker of the on-screen keyboard (ztk#2430). The emoji key
//! of the bottom row opens it in the place of the keys, in the same
//! layer and with the same height. The table comes from the Unicode file
//! emoji-test.txt at build time (tools/emoji-gen): the emoji of each
//! group in the order of a keyboard, the CLDR short name of each, and
//! the five skin tones of an emoji that has them.
//!
//! The picker has two views. The grid shows the recent emoji, then each
//! group, each section from a new row, in one list that scrolls up and
//! down: a drag of the finger and the wheel move it. A bar under the grid
//! has the key ABC (back to the letters), a tab for the recent emoji and
//! for each group (a tap scrolls to the section), the search key, and
//! backspace. The search view has a field and its results in the top
//! row, and three rows of letters that type into the field and leave the
//! text widget as it is. A result matches when each word of the field starts a
//! word of the name. A tap on an emoji sends its text as one `commit`
//! event and puts it first in the recent list. A press of 500 ms on an
//! emoji with skin tones shows the emoji and its five tones above it,
//! and a release on one types it.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const Widget = @import("../widget.zig").Widget;
const event = @import("../base/event.zig");
const geom = @import("../base/geom.zig");
const paint_ = @import("../paint.zig");
const scene = @import("../scene.zig");
const kb = @import("keyboard.zig");
pub const table = @import("emoji_table");
const Value = ztcl.Value;

const key_h = kb.key_h;
const pad = kb.pad;
/// The height of a row of the grid and the least width of a cell.
const cell_h: i32 = 44;
const cell_w: i32 = 44;
/// A move of the finger past this distance makes a press a scroll.
const drag_px: f32 = 8;
const max_recent = 32;
const max_query = 64;
const max_results = 64;
/// The letters of the search view. CLDR names are in English.
const search_rows = [_][]const u8{ "q w e r t y u i o p", "a s d f g h j k l", "z x c v b n m {space} {backspace}" };

/// An emoji of the table with a tone: 0 is the emoji, 1 to 5 its tones.
pub const Item = struct { idx: u16, tone: u8 = 0 };

/// A thing under the finger.
const Hit = union(enum) {
    cell: Item,
    result: Item,
    /// A tab of the bar: 0 is the recent list, 1 the first group.
    tab: u8,
    abc,
    search,
    backspace,
    back,
    letter: u8,
    space,
    del,
};

const Press = struct {
    id: u32,
    hit: Hit,
    r: geom.Rect,
    x0: f32,
    y0: f32,
    scroll0: i32,
    down_us: i64,
    drag: bool = false,
    long: bool = false,
    sel: ?usize = null,
};

pub const State = struct {
    open: bool = false,
    searching: bool = false,
    /// The scroll of the grid, in pixels from its top.
    scroll: i32 = 0,
    query: [max_query]u8 = undefined,
    query_len: usize = 0,
    recent: [max_recent]Item = undefined,
    n_recent: usize = 0,
    press: ?Press = null,

    pub fn show(s: *State) void {
        s.open = true;
        s.searching = false;
        s.scroll = 0;
        s.press = null;
    }

    pub fn close(s: *State) void {
        s.open = false;
        s.searching = false;
        s.press = null;
    }

    fn addRecent(s: *State, item: Item) void {
        var n = s.n_recent;
        for (s.recent[0..s.n_recent], 0..) |r, i| if (std.meta.eql(r, item)) {
            n = i;
            break;
        };
        if (n == max_recent) n -= 1;
        std.mem.copyBackwards(Item, s.recent[1 .. n + 1], s.recent[0..n]);
        s.recent[0] = item;
        if (n == s.n_recent) s.n_recent += 1;
    }
};

/// The text of an item.
pub fn text(item: Item) []const u8 {
    const e = table.list[item.idx];
    if (item.tone == 0 or e.tones == 0xffff) return e.text;
    return table.tones[e.tones][item.tone - 1];
}

fn hasTones(item: Item) bool {
    return table.list[item.idx].tones != 0xffff;
}

/// The index of the first emoji of each group, and the end of the list.
const group_start = blk: {
    @setEvalBranchQuota(100_000);
    var out: [table.groups.len + 1]u16 = undefined;
    var g: usize = 0;
    for (table.list, 0..) |e, i| {
        while (g <= e.group) : (g += 1) out[g] = i;
    }
    while (g <= table.groups.len) : (g += 1) out[g] = table.list.len;
    break :blk out;
};

/// The number of emoji of section `sec`: 0 is the recent list.
fn sectionLen(s: *const State, sec: usize) usize {
    if (sec == 0) return s.n_recent;
    return group_start[sec] - group_start[sec - 1];
}

fn sectionItem(s: *const State, sec: usize, i: usize) Item {
    if (sec == 0) return s.recent[i];
    return .{ .idx = @intCast(group_start[sec - 1] + i) };
}

// ---- Geometry ----

const Geo = struct {
    top: i32,
    w: i32,
    grid: geom.Rect,
    bar_y: i32,
    cols: i32,
    cw: i32,

    /// The picker lays out at the width of the keyboard from x 0; the
    /// paint, the touches, and the boxes of `cmd` move it by `x0`.
    fn of(top: *Widget) Geo {
        const w = kb.kbSpan(top.app, top.geom.w).w;
        const y0 = top.geom.h - kb.layerHeight(top.app, top.geom.w, top.geom.h);
        const cols = @max(1, @divTrunc(w - 2 * pad, cell_w));
        return .{
            .top = y0,
            .w = w,
            .grid = .{ .x = 0, .y = y0 + pad, .w = w, .h = 3 * (key_h + pad) - pad },
            .bar_y = y0 + pad + 3 * (key_h + pad),
            .cols = cols,
            .cw = @divTrunc(w - 2 * pad, cols),
        };
    }

    /// The first row of each section, and the number of rows at the end.
    fn rows(g: Geo, s: *const State) [table.groups.len + 2]i32 {
        var out: [table.groups.len + 2]i32 = undefined;
        var r: i32 = 0;
        for (0..table.groups.len + 1) |sec| {
            out[sec] = r;
            const n: i32 = @intCast(sectionLen(s, sec));
            r += @divTrunc(n + g.cols - 1, g.cols);
        }
        out[table.groups.len + 1] = r;
        return out;
    }

    fn maxScroll(g: Geo, s: *const State) i32 {
        const rs = g.rows(s);
        return @max(0, rs[table.groups.len + 1] * cell_h - g.grid.h);
    }

    fn cell(g: Geo, s: *const State, row: i32, col: i32) geom.Rect {
        return .{ .x = pad + col * g.cw, .y = g.grid.y + row * cell_h - s.scroll, .w = g.cw, .h = cell_h };
    }
};

/// A key of the bar or of the search view.
const KeyBox = struct { hit: Hit, r: geom.Rect };
const max_keys = 40;

/// The keys of a row from a list of weights, from left to right.
fn keyRow(out: []KeyBox, n: *usize, hits: []const Hit, weights: []const i32, x0: i32, w: i32, y: i32) void {
    var total: i32 = 0;
    for (weights) |wt| total += wt;
    const count: i32 = @intCast(hits.len);
    const avail = @max(w - x0 - pad * (count + 1), count);
    var x = x0 + pad;
    for (hits, weights) |h, wt| {
        const kw = @divTrunc(avail * wt, total);
        out[n.*] = .{ .hit = h, .r = .{ .x = x, .y = y, .w = kw, .h = key_h } };
        n.* += 1;
        x += kw + pad;
    }
}

/// The keys of the current view: the bar under the grid, or the back key
/// and the letters of the search view.
fn keys(s: *const State, g: Geo, out: *[max_keys]KeyBox) []KeyBox {
    var n: usize = 0;
    var hits: [16]Hit = undefined;
    var weights: [16]i32 = undefined;
    if (!s.searching) {
        var m: usize = 0;
        hits[m] = .abc;
        weights[m] = 15;
        m += 1;
        for (0..table.groups.len + 1) |t| {
            hits[m] = .{ .tab = @intCast(t) };
            weights[m] = 10;
            m += 1;
        }
        hits[m] = .search;
        weights[m] = 10;
        m += 1;
        hits[m] = .backspace;
        weights[m] = 15;
        m += 1;
        keyRow(out, &n, hits[0..m], weights[0..m], 0, g.w, g.bar_y);
        return out[0..n];
    }
    out[n] = .{ .hit = .back, .r = .{ .x = pad, .y = g.top + pad, .w = key_h, .h = key_h } };
    n += 1;
    for (search_rows, 0..) |text_, r| {
        var m: usize = 0;
        var it = std.mem.tokenizeScalar(u8, text_, ' ');
        while (it.next()) |word| {
            if (std.mem.eql(u8, word, "{space}")) {
                hits[m] = .space;
                weights[m] = 25;
            } else if (std.mem.eql(u8, word, "{backspace}")) {
                hits[m] = .del;
                weights[m] = 15;
            } else {
                hits[m] = .{ .letter = word[0] };
                weights[m] = 10;
            }
            m += 1;
        }
        const y = g.top + pad + @as(i32, @intCast(r + 1)) * (key_h + pad);
        keyRow(out, &n, hits[0..m], weights[0..m], 0, g.w, y);
    }
    return out[0..n];
}

/// The search field of the search view.
fn fieldBox(g: Geo) geom.Rect {
    return .{ .x = 2 * pad + key_h, .y = g.top + pad, .w = @min(200, @divTrunc(g.w, 4)), .h = key_h };
}

/// The box of result `i` of the search view.
fn resultBox(g: Geo, i: usize) geom.Rect {
    const f = fieldBox(g);
    return .{ .x = f.x + f.w + pad + @as(i32, @intCast(i)) * cell_w, .y = g.top + pad, .w = cell_w, .h = key_h };
}

fn resultsShown(g: Geo, n: usize) usize {
    const f = fieldBox(g);
    const room = @max(0, g.w - (f.x + f.w + pad));
    return @min(n, @as(usize, @intCast(@divTrunc(room, cell_w))));
}

// ---- Search ----

/// True when each word of `query` starts a word of `name`, with no case.
pub fn matches(name: []const u8, query: []const u8) bool {
    var qs = std.mem.tokenizeScalar(u8, query, ' ');
    var any = false;
    while (qs.next()) |q| {
        any = true;
        var found = false;
        var ws = std.mem.tokenizeAny(u8, name, " :-,.()\u{2019}");
        while (ws.next()) |w| {
            if (w.len >= q.len and std.ascii.eqlIgnoreCase(w[0..q.len], q)) {
                found = true;
                break;
            }
        }
        if (!found) return false;
    }
    return any;
}

/// The emoji whose name matches `query`, in the order of the table.
pub fn search(query: []const u8, out: []u16) []u16 {
    var n: usize = 0;
    for (table.list, 0..) |e, i| {
        if (n == out.len) break;
        if (matches(e.name, query)) {
            out[n] = @intCast(i);
            n += 1;
        }
    }
    return out[0..n];
}

// ---- Hits ----

fn inside(r: geom.Rect, x: f32, y: f32) bool {
    const px: i32 = @intFromFloat(@floor(std.math.clamp(x, -1e6, 1e6)));
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    return px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h;
}

const Found = struct { hit: Hit, r: geom.Rect };

fn hitAt(s: *const State, g: Geo, x: f32, y: f32) ?Found {
    var buf: [max_keys]KeyBox = undefined;
    for (keys(s, g, &buf)) |k| if (inside(k.r, x, y)) return .{ .hit = k.hit, .r = k.r };
    if (s.searching) {
        var rb: [max_results]u16 = undefined;
        const res = search(s.query[0..s.query_len], &rb);
        for (0..resultsShown(g, res.len)) |i| {
            const r = resultBox(g, i);
            if (inside(r, x, y)) return .{ .hit = .{ .result = .{ .idx = res[i] } }, .r = r };
        }
        return null;
    }
    if (!inside(g.grid, x, y)) return null;
    const rs = g.rows(s);
    var it = Cells.init(s, g, rs);
    while (it.next()) |c| if (inside(c.r, x, y)) return .{ .hit = .{ .cell = c.item }, .r = c.r };
    return null;
}

/// The cells of the grid that show, at the scroll of the state.
const Cells = struct {
    s: *const State,
    g: Geo,
    rs: [table.groups.len + 2]i32,
    sec: usize = 0,
    i: usize = 0,

    fn init(s: *const State, g: Geo, rs: [table.groups.len + 2]i32) Cells {
        var c: Cells = .{ .s = s, .g = g, .rs = rs };
        // Starts at the section of the first row that shows.
        const first = @divTrunc(s.scroll, cell_h);
        while (c.sec < table.groups.len and c.rs[c.sec + 1] <= first) c.sec += 1;
        const skip = first - c.rs[c.sec];
        if (skip > 0) c.i = @intCast(skip * g.cols);
        return c;
    }

    fn next(c: *Cells) ?struct { item: Item, r: geom.Rect } {
        while (c.sec <= table.groups.len) {
            if (c.i >= sectionLen(c.s, c.sec)) {
                c.sec += 1;
                c.i = 0;
                continue;
            }
            const i: i32 = @intCast(c.i);
            const r = c.g.cell(c.s, c.rs[c.sec] + @divTrunc(i, c.g.cols), @mod(i, c.g.cols));
            if (r.y >= c.g.grid.y + c.g.grid.h) return null;
            const item = sectionItem(c.s, c.sec, c.i);
            c.i += 1;
            return .{ .item = item, .r = r };
        }
        return null;
    }
};

/// The box of tone `i` (0 is the emoji with no tone) above a pressed cell.
fn toneBox(cell: geom.Rect, i: usize, w: i32) geom.Rect {
    return kb.variantBox(cell, 6, i, 0, w);
}

fn toneAt(cell: geom.Rect, w: i32, x: f32, y: f32) ?usize {
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    if (py >= cell.y + cell.h) return null;
    for (0..6) |i| {
        const b = toneBox(cell, i, w);
        const px: i32 = @intFromFloat(@floor(std.math.clamp(x, -1e6, 1e6)));
        if (px >= b.x and px < b.x + b.w) return i;
    }
    return null;
}

fn pressItem(p: Press) ?Item {
    return switch (p.hit) {
        .cell, .result => |it| it,
        else => null,
    };
}

fn holdCheck(app: *App, p: *Press) void {
    if (p.long or p.drag or kb.nowUs(app) - p.down_us < kb.long_us) return;
    if (pressItem(p.*)) |it| if (hasTones(it)) {
        p.long = true;
    };
}

// ---- Actions ----

fn typeItem(app: *App, win: anytype, item: Item) void {
    app.osk.dead = null;
    app.osk.emoji.addRecent(item);
    kb.commitText(app, win, text(item));
}

fn act(app: *App, top: *Widget, win: anytype, hit: Hit) void {
    const s = &app.osk.emoji;
    switch (hit) {
        .cell, .result => |item| typeItem(app, win, item),
        .tab => |t| {
            const g = Geo.of(top);
            const rs = g.rows(s);
            s.scroll = std.math.clamp(rs[t] * cell_h, 0, g.maxScroll(s));
        },
        .abc => s.close(),
        .search => {
            s.searching = true;
            s.query_len = 0;
        },
        .back => s.searching = false,
        .backspace => kb.sendKey(app, win, "BackSpace"),
        .letter => |c| if (s.query_len < max_query) {
            s.query[s.query_len] = c;
            s.query_len += 1;
        },
        .space => if (s.query_len < max_query and s.query_len > 0 and s.query[s.query_len - 1] != ' ') {
            s.query[s.query_len] = ' ';
            s.query_len += 1;
        },
        .del => if (s.query_len > 0) {
            s.query_len -= 1;
        },
    }
}

// ---- Input ----

/// A touch in the layer while the picker is open (keyboard.touch).
pub fn touch(app: *App, top: *Widget, id: u32, phase: event.TouchPhase, x: f32, y: f32) bool {
    const sp = kb.kbSpan(app, top.geom.w);
    const x0: f32 = @floatFromInt(sp.x0);
    // Beside a narrower keyboard a new touch goes to the app.
    if (phase == .began and (x < x0 or x >= x0 + @as(f32, @floatFromInt(sp.w)))) return false;
    return touchAt(app, top, id, phase, x - x0, y);
}

fn touchAt(app: *App, top: *Widget, id: u32, phase: event.TouchPhase, x: f32, y: f32) bool {
    const s = &app.osk.emoji;
    const win = app.winOf(top).?;
    const g = Geo.of(top);
    switch (phase) {
        .began => {
            if (y < @as(f32, @floatFromInt(g.top))) return false;
            s.press = null;
            if (hitAt(s, g, x, y)) |f| s.press = .{ .id = id, .hit = f.hit, .r = f.r, .x0 = x, .y0 = y, .scroll0 = s.scroll, .down_us = kb.nowUs(app) };
            kb.invalidate(top);
            return true;
        },
        .moved => {
            const p = &(s.press orelse return false);
            if (p.id != id) return false;
            holdCheck(app, p);
            if (p.long) {
                p.sel = toneAt(p.r, g.w, x, y);
            } else if (p.hit == .cell and (p.drag or @abs(y - p.y0) > drag_px)) {
                p.drag = true;
                const dy: i32 = @intFromFloat(std.math.clamp(y - p.y0, -1e6, 1e6));
                s.scroll = std.math.clamp(p.scroll0 - dy, 0, g.maxScroll(s));
            }
            kb.invalidate(top);
            return true;
        },
        .ended => {
            const p0 = s.press orelse return false;
            if (p0.id != id) return false;
            s.press = null;
            kb.invalidate(top);
            var p = p0;
            holdCheck(app, &p);
            if (p.drag) return true;
            if (p.long) {
                if (toneAt(p.r, g.w, x, y)) |t| {
                    var item = pressItem(p).?;
                    item.tone = @intCast(t);
                    typeItem(app, win, item);
                }
                return true;
            }
            if (hitAt(s, g, x, y)) |f| if (std.meta.eql(f.hit, p.hit)) act(app, top, win, p.hit);
            return true;
        },
        .cancelled => {
            if (s.press) |p| if (p.id == id) {
                s.press = null;
                kb.invalidate(top);
                return true;
            };
            return false;
        },
    }
}

/// The wheel over the layer scrolls the grid. True when the layer uses
/// the event.
pub fn wheel(app: *App, top: *Widget, sc: anytype) bool {
    if (!kb.shows(app, top)) return false;
    const s = &app.osk.emoji;
    if (!s.open) return false;
    const g = Geo.of(top);
    if (sc.y < @as(f32, @floatFromInt(g.top))) return false;
    if (s.searching) return true;
    const dy: f32 = if (sc.pixels) sc.dy else sc.dy * cell_h;
    s.scroll = std.math.clamp(s.scroll + @as(i32, @intFromFloat(std.math.clamp(dy, -1e6, 1e6))), 0, g.maxScroll(s));
    kb.invalidate(top);
    return true;
}

// ---- Paint ----

/// The tab of the section at the top of the grid.
fn currentTab(s: *const State, g: Geo) usize {
    const rs = g.rows(s);
    const first = @divTrunc(s.scroll + cell_h / 2, cell_h);
    var t: usize = 0;
    for (0..table.groups.len + 1) |sec| {
        if (sectionLen(s, sec) > 0 and rs[sec] <= first) t = sec;
    }
    return t;
}

fn keyLabel(hit: Hit, buf: *[1]u8) []const u8 {
    return switch (hit) {
        .abc => "ABC",
        .tab => |t| if (t == 0) "\u{1f558}" else table.list[group_start[t - 1]].text,
        .search => "\u{1f50d}",
        .backspace, .del => "\u{232b}",
        .back => "\u{2190}",
        .space => "",
        .letter => |c| blk: {
            buf[0] = c;
            break :blk buf[0..1];
        },
        .cell, .result => |it| text(it),
    };
}

/// Paints the picker in the layer (keyboard.paintLayer).
pub fn paint(app: *App, top: *Widget, b: *scene.Builder) !void {
    b.pushOffset(kb.kbSpan(app, top.geom.w).x0, 0);
    defer b.popOffset();
    return paintAt(app, top, b);
}

fn paintAt(app: *App, top: *Widget, b: *scene.Builder) !void {
    const s = &app.osk.emoji;
    const g = Geo.of(top);
    const bg = kb.opaque_(top.style.background);
    const fg = kb.opaque_(top.style.color);
    var st = top.style;
    st.background = bg;
    st.background2 = null;
    st.color = fg;
    st.border_width = .{ 0, 0, 0, 0 };
    st.radius = .{ 6, 6, 6, 6 };
    var bar_st = st;
    bar_st.background = kb.mix(bg, fg, 40);
    bar_st.radius = .{ 0, 0, 0, 0 };
    try paint_.styledBox(b, .{ .x = 0, .y = g.top, .w = g.w, .h = kb.layerHeight(app, top.geom.w, top.geom.h) }, &bar_st);
    var mark = st;
    mark.background = .{ .r = fg.r, .g = fg.g, .b = fg.b, .a = 70 };
    var lit = mark;
    lit.background.a = 40;
    // The emoji are larger than the text of the keys.
    var em = st;
    em.font.size = 24;
    var tab_st = st;
    tab_st.font.size = 18;
    const press = s.press;
    var lb: [1]u8 = undefined;

    var buf: [max_keys]KeyBox = undefined;
    const ks = keys(s, g, &buf);
    const tab = if (s.searching) null else currentTab(s, g);
    for (ks) |k| {
        try paint_.styledBox(b, k.r, &st);
        const down = if (press) |p| std.meta.eql(p.hit, k.hit) else false;
        const on = switch (k.hit) {
            .tab => |t| tab == t,
            else => false,
        };
        if (down) try paint_.styledBox(b, k.r, &mark) else if (on) try paint_.styledBox(b, k.r, &lit);
        const ls = if (k.hit == .tab or k.hit == .search) &tab_st else &st;
        try paint_.label(top, b, k.r, keyLabel(k.hit, &lb), ls, .center, .left);
    }

    if (s.searching) {
        const f = fieldBox(g);
        try paint_.styledBox(b, f, &st);
        const q = s.query[0..s.query_len];
        var qb: [max_query + 8]u8 = undefined;
        const shown = std.fmt.bufPrint(&qb, "{s}|", .{q}) catch q;
        try paint_.label(top, b, .{ .x = f.x + pad, .y = f.y, .w = f.w - 2 * pad, .h = f.h }, if (q.len == 0) "\u{1f50d}" else shown, &st, .w, .left);
        var rb: [max_results]u16 = undefined;
        const res = search(q, &rb);
        for (0..resultsShown(g, res.len)) |i| {
            const r = resultBox(g, i);
            const item: Item = .{ .idx = res[i] };
            if (press) |p| if (std.meta.eql(p.hit, Hit{ .result = item })) try paint_.styledBox(b, r, &mark);
            try paint_.label(top, b, r, text(item), &em, .center, .left);
        }
    } else {
        b.pushClip(g.grid);
        var it = Cells.init(s, g, g.rows(s));
        while (it.next()) |c| {
            if (press) |p| if (!p.drag and std.meta.eql(p.hit, Hit{ .cell = c.item })) try paint_.styledBox(b, c.r, &mark);
            try paint_.label(top, b, c.r, text(c.item), &em, .center, .left);
        }
        b.popClip();
    }

    const p = press orelse return;
    // The long press asks for frames until the tones show.
    if (!p.long and !p.drag) {
        if (kb.nowUs(app) - p.down_us >= kb.long_us) {
            if (pressItem(p)) |item| if (hasTones(item)) {
                s.press.?.long = true;
            };
        } else if (pressItem(p)) |item| if (hasTones(item)) {
            app.anim_more = true;
        };
    }
    if (!s.press.?.long) return;
    const item = pressItem(p).?;
    for (0..6) |i| {
        const r = toneBox(p.r, i, g.w);
        try paint_.styledBox(b, r, &st);
        if (p.sel == i) try paint_.styledBox(b, r, &mark);
        try paint_.label(top, b, r, text(.{ .idx = item.idx, .tone = @intCast(i) }), &em, .center, .left);
    }
}

// ---- ztk::keyboard emoji ----

/// The left edge of the keyboard, for the boxes that `cmd` gives in the
/// window.
var box_dx: i32 = 0;

fn box(it: *ztcl.Interp, t: []const u8, r: geom.Rect) ztcl.Error!Value {
    var l: std.ArrayListUnmanaged(Value) = .empty;
    try l.append(it.alloc(), .{ .str = try it.alloc().dupe(u8, t) });
    for ([_]i32{ r.x + box_dx, r.y, r.w, r.h }) |v| try l.append(it.alloc(), .{ .str = try std.fmt.allocPrint(it.alloc(), "{d}", .{v}) });
    return ztcl.value.newList(it.alloc(), l.items);
}

/// `ztk::keyboard emoji open|close|state|groups|search QUERY|cells|keys|tones`.
/// `cells`, `keys`, and `tones` give boxes in the window, for tests.
pub fn cmd(app: *App, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const s = &app.osk.emoji;
    const usage = "ztk::keyboard emoji open|close|state|groups|search|cells|keys|tones ?arg?";
    if (argv.len < 3) return it.wrongArgs(usage);
    const sub = try it.str(argv[2]);
    const eq = std.mem.eql;
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    if (eq(u8, sub, "search")) {
        if (argv.len != 4) return it.wrongArgs("ztk::keyboard emoji search query");
        var rb: [table.list.len]u16 = undefined;
        for (search(try it.str(argv[3]), &rb)) |i| try out.append(a, .{ .str = try a.dupe(u8, table.list[i].text) });
        return ztcl.value.newList(a, out.items);
    }
    if (argv.len != 3) return it.wrongArgs(usage);
    const top = (if (app.window) |w| app.topOfWindow(w) else null) orelse return it.fail("no window", .{});
    if (eq(u8, sub, "open") or eq(u8, sub, "close")) {
        if (eq(u8, sub, "open")) {
            if (!app.osk.visible) return it.fail("the keyboard does not show", .{});
            s.show();
        } else s.close();
        kb.invalidate(top);
        return Value.empty;
    }
    if (eq(u8, sub, "state")) {
        var rec: std.ArrayListUnmanaged(Value) = .empty;
        for (s.recent[0..s.n_recent]) |r| try rec.append(a, .{ .str = try a.dupe(u8, text(r)) });
        const num = struct {
            fn f(al: std.mem.Allocator, v: i64) !Value {
                return .{ .str = try std.fmt.allocPrint(al, "{d}", .{v}) };
            }
        }.f;
        const pairs = [_]Value{
            .{ .str = "open" },   try num(a, @intFromBool(s.open)),
            .{ .str = "search" }, try num(a, @intFromBool(s.searching)),
            .{ .str = "query" },  .{ .str = try a.dupe(u8, s.query[0..s.query_len]) },
            .{ .str = "scroll" }, try num(a, s.scroll),
            .{ .str = "recent" }, try ztcl.value.newList(a, rec.items),
        };
        return ztcl.value.newList(a, &pairs);
    }
    if (eq(u8, sub, "groups")) {
        for (table.groups) |n| try out.append(a, .{ .str = try a.dupe(u8, n) });
        return ztcl.value.newList(a, out.items);
    }
    const g = Geo.of(top);
    box_dx = kb.kbSpan(app, top.geom.w).x0;
    if (eq(u8, sub, "cells")) {
        if (s.searching) {
            var rb: [max_results]u16 = undefined;
            const res = search(s.query[0..s.query_len], &rb);
            for (0..resultsShown(g, res.len)) |i| try out.append(a, try box(it, text(.{ .idx = res[i] }), resultBox(g, i)));
        } else {
            var c = Cells.init(s, g, g.rows(s));
            while (c.next()) |cell| {
                if (cell.r.y + cell.r.h <= g.grid.y) continue;
                try out.append(a, try box(it, text(cell.item), cell.r));
            }
        }
        return ztcl.value.newList(a, out.items);
    }
    if (eq(u8, sub, "keys")) {
        var buf: [max_keys]KeyBox = undefined;
        for (keys(s, g, &buf)) |k| {
            const name = switch (k.hit) {
                .tab => |t| try std.fmt.allocPrint(a, "tab{d}", .{t}),
                .letter => |c| try std.fmt.allocPrint(a, "{c}", .{c}),
                else => @tagName(k.hit),
            };
            try out.append(a, try box(it, name, k.r));
        }
        return ztcl.value.newList(a, out.items);
    }
    if (eq(u8, sub, "tones")) {
        if (s.press) |p| if (p.long) {
            const item = pressItem(p).?;
            for (0..6) |i| try out.append(a, try box(it, text(.{ .idx = item.idx, .tone = @intCast(i) }), toneBox(p.r, i, g.w)));
        };
        return ztcl.value.newList(a, out.items);
    }
    return it.fail("bad option \"{s}\": must be cells, close, groups, keys, open, search, state, or tones", .{sub});
}

test "the table has the groups of Unicode and the tones of a hand" {
    try std.testing.expectEqual(@as(usize, 9), table.groups.len);
    try std.testing.expectEqualStrings("Smileys & Emotion", table.groups[0]);
    try std.testing.expectEqualStrings("Flags", table.groups[8]);
    var rb: [8]u16 = undefined;
    const wave = search("waving hand", &rb);
    try std.testing.expect(wave.len >= 1);
    const item: Item = .{ .idx = wave[0], .tone = 3 };
    try std.testing.expectEqualStrings("\u{1f44b}\u{1f3fd}", text(item));
    try std.testing.expect(matches("flag: Germany", "germ"));
    try std.testing.expect(!matches("grinning face", "rin"));
}

test "the recent list keeps the newest first and no copy" {
    var s: State = .{};
    s.addRecent(.{ .idx = 1 });
    s.addRecent(.{ .idx = 2 });
    s.addRecent(.{ .idx = 1 });
    try std.testing.expectEqual(@as(usize, 2), s.n_recent);
    try std.testing.expectEqual(@as(u16, 1), s.recent[0].idx);
    for (0..max_recent + 5) |i| s.addRecent(.{ .idx = @intCast(i + 10) });
    try std.testing.expectEqual(@as(usize, max_recent), s.n_recent);
}
