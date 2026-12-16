//! The on-screen keyboard (docs/dev/onscreen-keyboard.md, ztk#717), step 1.
//! It is a layer at the bottom of a window, after the widgets, and no
//! widget of the tree. `textinput.sync` calls `focus` when a text widget
//! gets or loses the focus: the keyboard shows (with the mode `on`, or
//! `auto` on the direct backend) and gives the window an `insets` event
//! with its height, so `lift.zig` moves the field up. Its keys are a
//! function of the layout record (`layouts.zig`), the level (base or
//! shift), and the size of the window: `keys` computes the boxes, and
//! the paint and the touch code both use them. A touch inside the layer
//! goes to the layer before the gesture and the hit test. A character key sends
//! a `commit` event, a special key a `key` event, as a real keyboard
//! does. A press held for 500 ms on a key with variants shows them above
//! the key, and a release on a variant types it. A dead key waits for
//! the next character and joins the two with `layouts.compose`.
//!
//! The form follows the size of the window (ztk#2429): a window less than
//! 600 logical pixels on its short side is a phone, else a tablet, and
//! each is in portrait when it is at least as high as it is wide. A phone
//! has keys of the width of a finger, with the rows of fewer keys in the
//! middle, as the keyboards of phones have; in landscape the keys are
//! lower. A tablet in portrait adds the number row, has keys for two
//! thumbs, and with `-split 1` a gap in the middle of each row. A tablet
//! in landscape stretches each row over the width. The layer has the
//! same height on each page of a form: a page with fewer rows has higher
//! keys. A resize sends the window the new inset. The pages `123` and
//! `#+=` and the page of digits are records of `layouts.zig`; the field
//! with the focus selects its page and its bottom row. Two taps of shift
//! within 400 ms lock the capitals. A pressed key shows a popup above it
//! with its character.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const App = @import("../app.zig").App;
const Widget = @import("../widget.zig").Widget;
const plat = @import("../platform/platform.zig");
const event = @import("../base/event.zig");
const geom = @import("../base/geom.zig");
const keysym = @import("../base/keysym.zig");
const paint = @import("../paint.zig");
const scene = @import("../scene.zig");
const layouts = @import("layouts.zig");
const emoji = @import("emoji.zig");
const Value = ztcl.Value;

pub const Mode = enum { auto, on, off };

/// The form of the keyboard: the size and the rows of its keys.
pub const Form = enum { phone, @"phone-landscape", tablet, @"tablet-landscape" };

/// The page of keys.
pub const Page = enum { letters, @"123", @"#+=", digits };

/// The kind of text of a field: `ztk::keyboard field W -inputtype T`.
pub const Field = enum { text, number, email, url };

/// The height of a key and the room between keys of a form, in logical
/// pixels, and the count of rows of its letters.
const Geo = struct { key_h: i32, pad: i32, rows: i32 };

fn geo(f: Form) Geo {
    return switch (f) {
        .phone => .{ .key_h = 50, .pad = 6, .rows = 4 },
        .@"phone-landscape" => .{ .key_h = 38, .pad = 4, .rows = 4 },
        .tablet => .{ .key_h = 60, .pad = 8, .rows = 5 },
        .@"tablet-landscape" => .{ .key_h = 48, .pad = 4, .rows = 4 },
    };
}

/// A window with a short side under this size has the phone form.
const phone_max: i32 = 600;
/// The height of the layer of the tablet in landscape: the form of
/// step 1 of ztk#717.
pub const height: i32 = 4 * (48 + 4) + 4;
/// The size of a key and the room between keys of that form.
pub const key_h: i32 = 48;
pub const pad: i32 = 4;
/// The time of a long press, in microseconds.
pub const long_us: i64 = 500_000;
/// Two taps of shift in this time lock the capitals.
const caps_us: i64 = 400_000;

const FieldEntry = struct { path: []u8, kind: Field };

/// The finger on a key.
const Press = struct {
    id: u32,
    key: usize,
    down_us: i64,
    long: bool = false,
    /// The variant under the finger, when the variants show.
    sel: ?usize = null,
};

pub const State = struct {
    mode: Mode = .auto,
    /// The names of `-languages`. Empty: the layout of the locale only.
    langs: std.ArrayListUnmanaged([]u8) = .empty,
    /// The layout in use. Null until the first use.
    cur: ?*const layouts.Layout = null,
    shifted: bool = false,
    /// The capitals are locked: a letter keeps the shift.
    caps: bool = false,
    /// The time of the last tap of shift.
    shift_us: i64 = -1_000_000_000,
    page: Page = .letters,
    /// `-form`: null follows the size of the window.
    form: ?Form = null,
    split: bool = false,
    /// The kind of the field with the focus, and the kinds that
    /// `ztk::keyboard field` set.
    field: Field = .text,
    fields: std.ArrayListUnmanaged(FieldEntry) = .empty,
    visible: bool = false,
    /// A `show` of a script keeps the layer when the focus leaves.
    forced: bool = false,
    win: ?*const anyopaque = null,
    /// The dead key that waits for the next character.
    dead: ?[]const u8 = null,
    press: ?Press = null,
    /// The emoji picker, in the place of the keys while it is open.
    emoji: emoji.State = .{},

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        for (s.langs.items) |l| gpa.free(l);
        s.langs.deinit(gpa);
        for (s.fields.items) |f| gpa.free(f.path);
        s.fields.deinit(gpa);
    }
};

/// The box of a key of the layer, in the window.
pub const KeyBox = struct { key: layouts.Key, r: geom.Rect };

const max_keys = 64;

/// True when the mode turns the keyboard on for this program.
pub fn enabled(app: *App) bool {
    const s = &app.osk;
    return switch (s.mode) {
        .on => true,
        .off => false,
        .auto => std.mem.eql(u8, app.platform.vtable.name, "direct"),
    };
}

/// The layout in use: the first of the list, or the one of the locale.
pub fn current(app: *App) *const layouts.Layout {
    const s = &app.osk;
    if (s.cur) |c| return c;
    var found: ?*const layouts.Layout = null;
    if (s.langs.items.len > 0) found = layouts.find(s.langs.items[0]);
    if (found == null) found = ofLocale(app);
    s.cur = found orelse layouts.find("en-US").?;
    return s.cur.?;
}

/// The layout of `msgcat::mclocale`, else of the variable `LANG`.
fn ofLocale(app: *App) ?*const layouts.Layout {
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    const words = [_]Value{.{ .str = "::msgcat::mclocale" }};
    if (it.evalWords(&words)) |v| {
        if (it.str(v)) |name| {
            if (layouts.find(name)) |l| return l;
        } else |_| {}
    } else |_| {}
    if (it.getVarQuiet("::env(LANG)") catch null) |v| {
        if (it.str(v)) |name| return layouts.find(name) else |_| {}
    }
    return null;
}

pub fn nowUs(app: *App) i64 {
    return app.platform.nowUs();
}

/// The window of the layer, when it shows in `top`.
pub fn shows(app: *App, top: *Widget) bool {
    const s = &app.osk;
    if (!s.visible) return false;
    const win = app.winOf(top) orelse return false;
    return s.win == @as(*const anyopaque, win);
}

/// The weight of a key, in tenths of a standard key.
fn weight(k: layouts.Key) i32 {
    return switch (k) {
        .text, .dead => 10,
        .shift, .backspace, .@"return" => 15,
        .symbols, .globe, .emoji, .abc, .numbers => 12,
        .more => 15,
        .space => 40,
    };
}

/// The form of a window of width `w` and height `h`.
pub fn formOf(app: *App, w: i32, h: i32) Form {
    if (app.osk.form) |f| return f;
    const phone = @min(w, h) < phone_max;
    const portrait = h >= w;
    if (phone) return if (portrait) .phone else .@"phone-landscape";
    return if (portrait) .tablet else .@"tablet-landscape";
}

/// The height of the layer in a window of width `w` and height `h`.
pub fn layerHeight(app: *App, w: i32, h: i32) i32 {
    const g = geo(formOf(app, w, h));
    return g.rows * (g.key_h + g.pad) + g.pad;
}

/// The rows of the page in use, the bottom row last, in `buf`.
fn rowsOf(app: *App, f: Form, buf: *[8][]const u8) []const []const u8 {
    const s = &app.osk;
    var n: usize = 0;
    const page: []const []const u8, const bottom: []const u8 = switch (s.page) {
        .letters => blk: {
            const l = current(app);
            if (f == .tablet) {
                buf[n] = if (s.shifted) layouts.number_row_shift else layouts.number_row;
                n += 1;
            }
            break :blk .{ if (s.shifted) l.shift else l.base, switch (s.field) {
                .email => layouts.bottom_email,
                .url => layouts.bottom_url,
                else => layouts.bottom,
            } };
        },
        .@"123" => .{ &layouts.numbers, layouts.bottom_pages },
        .@"#+=" => .{ &layouts.symbols, layouts.bottom_pages },
        .digits => .{ &layouts.digits, layouts.bottom_digits },
    };
    for (page) |r| {
        if (n == buf.len - 1) break;
        buf[n] = r;
        n += 1;
    }
    buf[n] = bottom;
    return buf[0 .. n + 1];
}

fn rowWeight(text: []const u8) i32 {
    var total: i32 = 0;
    var it = std.mem.tokenizeScalar(u8, text, ' ');
    while (it.next()) |word| total += weight(layouts.parse(word));
    return total;
}

/// The boxes of the keys of the current page and level in a window of
/// width `w` and height `h`, in `out`. The rows fill the height of the
/// layer. In each form but the tablet in landscape, a key of the weight
/// 10 has the same width in each row, and a shorter row is in the
/// middle; the bottom row fills the width.
pub fn keys(app: *App, w: i32, h: i32, out: *[max_keys]KeyBox) []KeyBox {
    const l = current(app);
    const f = formOf(app, w, h);
    const g = geo(f);
    var rb: [8][]const u8 = undefined;
    const rows = rowsOf(app, f, &rb);
    const lh = layerHeight(app, w, h);
    const nrows: i32 = @intCast(rows.len);
    const kh = @max(@divTrunc(lh - g.pad, nrows) - g.pad, 1);
    const gap: i32 = if (app.osk.split and f == .tablet) @divTrunc(w, 4) else 0;
    var max_units: i32 = 0;
    for (rows[0 .. rows.len - 1]) |t| max_units = @max(max_units, rowWeight(t));
    var n: usize = 0;
    for (rows, 0..) |text, r| {
        const first = n;
        var total: i32 = 0;
        var it = std.mem.tokenizeScalar(u8, text, ' ');
        while (it.next()) |word| {
            if (n == max_keys) break;
            const k = layouts.parse(word);
            out[n] = .{ .key = k, .r = .{ .x = 0, .y = 0, .w = 0, .h = kh } };
            total += weight(k);
            n += 1;
        }
        if (n == first) continue;
        const last = r == rows.len - 1;
        const stretch = last or f == .@"tablet-landscape" or max_units < total;
        const row_gap = if (last) 0 else gap;
        const span = @max(w - g.pad - row_gap, 1);
        const units = if (stretch) total else max_units;
        const y = h - lh + g.pad + @as(i32, @intCast(r)) * (kh + g.pad);
        var x: i32 = g.pad + if (stretch) 0 else @divTrunc(span - @divTrunc(span * total, units), 2);
        var acc: i32 = 0;
        var i: usize = first;
        while (i < n) : (i += 1) {
            // A right-to-left record lists its keys from right to left.
            // The bottom row keeps its place, with return at the right,
            // as the keyboards of the phones have it (ztk#2431).
            const idx = if (l.dir == .rtl and isLetters(app) and !last) first + (n - 1 - i) else i;
            const wt = weight(out[idx].key);
            const cell = @divTrunc(span * wt, units);
            const gx: i32 = if (row_gap > 0 and acc * 2 >= total) row_gap else 0;
            out[idx].r = .{ .x = x + gx, .y = y, .w = @max(cell - g.pad, 1), .h = kh };
            x += cell;
            acc += wt;
        }
    }
    return out[0..n];
}

fn isLetters(app: *App) bool {
    return app.osk.page == .letters;
}

fn keyAt(list: []const KeyBox, x: f32, y: f32) ?usize {
    const px: i32 = @intFromFloat(@floor(std.math.clamp(x, -1e6, 1e6)));
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    for (list, 0..) |k, i| {
        if (px >= k.r.x and px < k.r.x + k.r.w and py >= k.r.y and py < k.r.y + k.r.h) return i;
    }
    return null;
}

/// The text of the key that the variants of a long press belong to.
fn keyText(k: layouts.Key) []const u8 {
    return switch (k) {
        .text => |t| t,
        else => "",
    };
}

/// The box of variant `i` of a pressed key.
/// A cell is square, with the height of the key, and at least 44 wide.
pub fn variantBox(key: geom.Rect, count: usize, i: usize, w: i32) geom.Rect {
    const c = @max(key.h, 44);
    const total: i32 = @as(i32, @intCast(count)) * c;
    const x0 = std.math.clamp(key.x, 0, @max(w - total, 0));
    return .{ .x = x0 + @as(i32, @intCast(i)) * c, .y = key.y - c - 4, .w = c, .h = c };
}

/// The popup of a pressed key: above the key, wider than it, with its
/// lower edge on the key, and inside the window.
pub fn popupBox(key: geom.Rect, w: i32) geom.Rect {
    const pw = @max(key.w + 16, 44);
    const ph = @max(key.h, 44) + 8;
    const x = std.math.clamp(key.x + @divTrunc(key.w - pw, 2), 0, @max(w - pw, 0));
    return .{ .x = x, .y = key.y - ph + 4, .w = pw, .h = ph };
}

// ---- Show and hide ----

/// Gives the window the inset of the layer: its height, or 0 when it
/// hides.
fn sendInsets(app: *App, win: *plat.Window, on: bool) void {
    const top = app.topOfWindow(win) orelse return;
    const st = app.wmOf(top);
    const kb = if (on) layerHeight(app, top.geom.w, top.geom.h) else 0;
    app.handleEvent(.{ .insets = .{ .window = win, .safe = st.insets, .keyboard = kb } });
}

/// The window of `top` changed its size: the form and the height of the
/// layer can change, as when a phone turns.
pub fn resized(app: *App, top: *Widget) void {
    if (!shows(app, top)) return;
    app.osk.press = null;
    sendInsets(app, app.winOf(top).?, true);
}

fn showIn(app: *App, win: *plat.Window) void {
    const s = &app.osk;
    if (s.visible and s.win == @as(*const anyopaque, win)) return;
    if (s.visible) hideNow(app);
    s.visible = true;
    s.win = win;
    s.shifted = false;
    s.caps = false;
    s.dead = null;
    s.emoji.close();
    sendInsets(app, win, true);
}

fn hideNow(app: *App) void {
    const s = &app.osk;
    if (!s.visible) return;
    s.visible = false;
    s.press = null;
    s.forced = false;
    const win: *plat.Window = @ptrCast(@alignCast(@constCast(s.win.?)));
    s.win = null;
    sendInsets(app, win, false);
    if (app.topOfWindow(win)) |top| top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// A text widget of `win` got the focus (`on`) or no widget has it:
/// from `textinput.sync`.
pub fn focus(app: *App, win: *plat.Window, on: bool, field: ?*Widget) void {
    if (on) {
        if (!enabled(app)) return;
        const s = &app.osk;
        const kind = if (field) |w| fieldOf(app, w) else .text;
        if (kind != s.field or (kind == .number) != (s.page == .digits)) {
            s.field = kind;
            s.page = if (kind == .number) .digits else .letters;
            s.press = null;
            if (s.visible) if (app.topOfWindow(win)) |top| invalidate(top);
        }
        showIn(app, win);
    } else if (!app.osk.forced) hideNow(app);
}

/// The kind of a field: the one of `ztk::keyboard field`, else a number
/// for a spinbox with no `-values`, else text.
fn fieldOf(app: *App, w: *Widget) Field {
    for (app.osk.fields.items) |f| if (std.mem.eql(u8, f.path, w.path)) return f.kind;
    if (!std.mem.eql(u8, w.class.role, "spin button")) return .text;
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    const words = [_]Value{ .{ .str = w.path }, .{ .str = "cget" }, .{ .str = "-values" } };
    const v = it.evalWords(&words) catch return .text;
    const t = it.str(v) catch return .text;
    return if (std.mem.trim(u8, t, " \t\n").len == 0) .number else .text;
}

// ---- Keys ----

pub fn commitText(app: *App, win: *plat.Window, text: []const u8) void {
    app.handleEvent(.{ .commit = .{ .window = win, .text = text } });
}

/// A press and a release of a special key, as `ztk::inject key` builds them.
pub fn sendKey(app: *App, win: *plat.Window, name: []const u8) void {
    const sym = keysym.fromName(name) orelse return;
    const now: u32 = @truncate(@as(u64, @intCast(@max(nowUs(app), 0))) / 1000);
    var k: event.Event = .{ .key = .{ .window = win, .keysym = sym, .keycode = 0, .pressed = true, .repeat = false, .mods = .{}, .time_ms = now } };
    app.handleEvent(k);
    k.key.pressed = false;
    app.handleEvent(k);
}

/// Types a character of a key: a waiting dead key joins it.
fn typeText(app: *App, win: *plat.Window, text: []const u8) void {
    const s = &app.osk;
    if (s.dead) |d| {
        s.dead = null;
        if (layouts.compose(current(app), d, text)) |out| {
            commitText(app, win, out);
        } else {
            commitText(app, win, d);
            commitText(app, win, text);
        }
    } else commitText(app, win, text);
    // The shift of one letter; caps lock keeps it.
    if (!s.caps) s.shifted = false;
}

fn nextLanguage(app: *App) void {
    const s = &app.osk;
    s.shifted = false;
    s.dead = null;
    if (s.langs.items.len < 2) return;
    const cur = current(app);
    var i: usize = 0;
    while (i < s.langs.items.len) : (i += 1) {
        const l = layouts.find(s.langs.items[i]) orelse continue;
        if (l == cur) break;
    }
    var step: usize = 1;
    while (step <= s.langs.items.len) : (step += 1) {
        const name = s.langs.items[(i + step) % s.langs.items.len];
        if (layouts.find(name)) |l| {
            s.cur = l;
            return;
        }
    }
}

fn activate(app: *App, win: *plat.Window, k: layouts.Key) void {
    const s = &app.osk;
    switch (k) {
        .text => |t| typeText(app, win, t),
        .dead => |d| s.dead = d,
        .shift => tapShift(app),
        .backspace => sendKey(app, win, "BackSpace"),
        .@"return" => sendKey(app, win, "Return"),
        .space => typeText(app, win, " "),
        .globe => nextLanguage(app),
        .emoji => s.emoji.show(),
        .symbols, .numbers => setPage(app, .@"123"),
        .more => setPage(app, .@"#+="),
        .abc => setPage(app, .letters),
    }
}

fn setPage(app: *App, p: Page) void {
    const s = &app.osk;
    s.page = p;
    s.shifted = false;
    s.caps = false;
}

/// A tap of shift: off to on for one letter; a second tap in 400 ms
/// locks the capitals; else a tap turns it off.
fn tapShift(app: *App) void {
    const s = &app.osk;
    const now = nowUs(app);
    if (!s.shifted) {
        s.shifted = true;
        s.caps = false;
        s.shift_us = now;
    } else if (!s.caps and now - s.shift_us < caps_us) {
        s.caps = true;
    } else {
        s.shifted = false;
        s.caps = false;
    }
}

// ---- Input ----

/// A touch or a primary pointer press in window coordinates. True when
/// the layer uses the event, so the gesture code and the hit test do
/// not see it. `x` and `y` are before the lift.
pub fn touch(app: *App, top: *Widget, id: u32, phase: event.TouchPhase, x: f32, y: f32) bool {
    const s = &app.osk;
    if (!shows(app, top)) return false;
    if (s.emoji.open) return emoji.touch(app, top, id, phase, x, y);
    const win = app.winOf(top).?;
    var buf: [max_keys]KeyBox = undefined;
    const list = keys(app, top.geom.w, top.geom.h, &buf);
    const l = current(app);
    switch (phase) {
        .began => {
            if (y < @as(f32, @floatFromInt(top.geom.h - layerHeight(app, top.geom.w, top.geom.h)))) return false;
            s.press = null;
            if (keyAt(list, x, y)) |i| s.press = .{ .id = id, .key = i, .down_us = nowUs(app) };
            invalidate(top);
            return true;
        },
        .moved => {
            const p = &(s.press orelse return false);
            if (p.id != id) return false;
            holdCheck(app, p, list);
            if (p.long) {
                const vs = layouts.variants(l, keyText(list[p.key].key));
                p.sel = variantAt(list[p.key].r, vs, top.geom.w, x, y);
            }
            invalidate(top);
            return true;
        },
        .ended => {
            const p = s.press orelse return false;
            if (p.id != id) return false;
            s.press = null;
            invalidate(top);
            var q = p;
            holdCheck(app, &q, list);
            const kb = list[p.key];
            if (q.long) {
                const vs = layouts.variants(l, keyText(kb.key));
                if (variantAt(kb.r, vs, top.geom.w, x, y)) |i| {
                    var it = std.mem.tokenizeScalar(u8, vs, ' ');
                    var n: usize = 0;
                    while (it.next()) |v| : (n += 1) if (n == i) typeText(app, win, v);
                }
                return true;
            }
            if (keyAt(list, x, y) == p.key) activate(app, win, kb.key);
            invalidate(top);
            return true;
        },
        .cancelled => {
            if (s.press) |p| if (p.id == id) {
                s.press = null;
                invalidate(top);
                return true;
            };
            return false;
        },
    }
}

/// A primary button press, release, or drag of the pointer, as a touch
/// with the id `0xffff_ffff`. True when the layer uses the event.
pub fn pointer(app: *App, top: *Widget, ev: event.Event) bool {
    const id: u32 = 0xffff_ffff;
    return switch (ev) {
        .button => |b| b.button == 1 and touch(app, top, id, if (b.pressed) .began else .ended, b.x, b.y),
        .motion => |m| m.mods.button1 and touch(app, top, id, .moved, m.x, m.y),
        .scroll => |sc| emoji.wheel(app, top, sc),
        else => false,
    };
}

/// Starts the long press when the finger held a key with variants for 500 ms.
fn holdCheck(app: *App, p: *Press, list: []const KeyBox) void {
    if (p.long or nowUs(app) - p.down_us < long_us) return;
    if (layouts.variants(current(app), keyText(list[p.key].key)).len > 0) p.long = true;
}

/// The variant under a point: the cell that holds its x, when the finger
/// is at the height of the cells or of the key, and above the key.
fn variantAt(key: geom.Rect, vs: []const u8, w: i32, x: f32, y: f32) ?usize {
    var it = std.mem.tokenizeScalar(u8, vs, ' ');
    var count: usize = 0;
    while (it.next()) |_| count += 1;
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    if (py >= key.y + key.h) return null;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const b = variantBox(key, count, i, w);
        const px: i32 = @intFromFloat(@floor(std.math.clamp(x, -1e6, 1e6)));
        if (px >= b.x and px < b.x + b.w) return i;
    }
    return null;
}

pub fn invalidate(top: *Widget) void {
    top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

// ---- Paint ----

/// The label of a key.
fn label(l: *const layouts.Layout, k: layouts.Key) []const u8 {
    return switch (k) {
        .text => |t| t,
        .dead => |d| d,
        .shift => "\u{21e7}",
        .backspace => "\u{232b}",
        .symbols => "?123",
        .numbers => "123",
        .more => "#+=",
        .abc => "ABC",
        .globe => l.label,
        .emoji => "\u{1f600}",
        .space => "",
        .@"return" => "\u{23ce}",
    };
}

/// A mixed with B, by N of 255 parts of B.
pub fn mix(a: geom.Color, c: geom.Color, n: u16) geom.Color {
    const m = struct {
        fn f(x: u8, y: u8, k: u16) u8 {
            return @intCast((@as(u16, x) * (255 - k) + @as(u16, y) * k) / 255);
        }
    };
    return .{ .r = m.f(a.r, c.r, n), .g = m.f(a.g, c.g, n), .b = m.f(a.b, c.b, n), .a = 255 };
}

pub fn opaque_(c: geom.Color) geom.Color {
    return .{ .r = c.r, .g = c.g, .b = c.b, .a = 255 };
}

/// Paints the layer after the widgets of `top`.
pub fn paintLayer(app: *App, top: *Widget, b: *scene.Builder) !void {
    if (!shows(app, top)) return;
    if (app.osk.emoji.open) return emoji.paint(app, top, b);
    const s = &app.osk;
    const l = current(app);
    var buf: [max_keys]KeyBox = undefined;
    const list = keys(app, top.geom.w, top.geom.h, &buf);
    // The colors come from the root of the theme: the keys have its
    // background and its text color, on a bar of the two mixed.
    const bg = opaque_(top.style.background);
    const fg = opaque_(top.style.color);
    var st = top.style;
    st.background = bg;
    st.background2 = null;
    st.color = fg;
    st.border_width = .{ 0, 0, 0, 0 };
    st.radius = .{ 6, 6, 6, 6 };
    const lh = layerHeight(app, top.geom.w, top.geom.h);
    const f = formOf(app, top.geom.w, top.geom.h);
    const bar: geom.Rect = .{ .x = 0, .y = top.geom.h - lh, .w = top.geom.w, .h = lh };
    var bar_st = st;
    bar_st.background = mix(bg, fg, 40);
    bar_st.radius = .{ 0, 0, 0, 0 };
    try paint.styledBox(b, bar, &bar_st);
    for (list, 0..) |k, i| {
        try paint.styledBox(b, k.r, &st);
        const lit = (s.shifted and k.key == .shift and !s.caps) or (s.dead != null and k.key == .dead and std.mem.eql(u8, s.dead.?, k.key.dead));
        const down = if (s.press) |p| p.key == i else false;
        const locked = s.caps and k.key == .shift;
        if (lit or down or locked) {
            var mark = st;
            mark.background = .{ .r = st.color.r, .g = st.color.g, .b = st.color.b, .a = if (locked) 110 else if (down) 70 else 40 };
            mark.background2 = null;
            try paint.styledBox(b, k.r, &mark);
        }
        const text = switch (k.key) {
            // Caps lock has its own mark.
            .shift => if (s.caps) "\u{21ea}" else label(l, k.key),
            .symbols => if (f == .@"tablet-landscape") "?123" else "123",
            else => label(l, k.key),
        };
        try paint.label(top, b, k.r, text, &st, .center, .left);
    }
    const p = s.press orelse return;
    // The popup of a pressed character, until the variants show.
    if (!p.long) switch (list[p.key].key) {
        .text, .dead => {
            const r = popupBox(list[p.key].r, top.geom.w);
            var pop = st;
            pop.radius = .{ 10, 10, 10, 10 };
            pop.border_width = .{ 1, 1, 1, 1 };
            pop.border_color = mix(bg, fg, 90);
            try paint.styledBox(b, r, &pop);
            try paint.label(top, b, r, label(l, list[p.key].key), &st, .center, .left);
        },
        else => {},
    };
    // The long press asks for frames until the variants show.
    if (!p.long) {
        if (nowUs(app) - p.down_us >= long_us) {
            if (layouts.variants(l, keyText(list[p.key].key)).len > 0) s.press.?.long = true;
        } else app.anim_more = true;
    }
    if (!s.press.?.long) return;
    const vs = layouts.variants(l, keyText(list[p.key].key));
    var count: usize = 0;
    var cnt = std.mem.tokenizeScalar(u8, vs, ' ');
    while (cnt.next()) |_| count += 1;
    var it = std.mem.tokenizeScalar(u8, vs, ' ');
    var i: usize = 0;
    while (it.next()) |v| : (i += 1) {
        const r = variantBox(list[p.key].r, count, i, top.geom.w);
        try paint.styledBox(b, r, &st);
        if (p.sel == i) {
            var mark = st;
            mark.background = .{ .r = st.color.r, .g = st.color.g, .b = st.color.b, .a = 70 };
            mark.background2 = null;
            try paint.styledBox(b, r, &mark);
        }
        try paint.label(top, b, r, v, &st, .center, .left);
    }
}

// ---- The command ztk::keyboard ----

fn levelName(s: *const State) []const u8 {
    return if (s.caps) "caps" else if (s.shifted) "shift" else "base";
}

/// A script changed the form, the page, or the level: the layer and its
/// inset follow.
fn refresh(app: *App) void {
    const s = &app.osk;
    if (!s.visible) return;
    s.press = null;
    const win: *plat.Window = @ptrCast(@alignCast(@constCast(s.win.?)));
    sendInsets(app, win, true);
    if (app.topOfWindow(win)) |top| invalidate(top);
}

fn setField(app: *App, path: []const u8, kind: Field) ztcl.Error!void {
    const s = &app.osk;
    for (s.fields.items) |*f| if (std.mem.eql(u8, f.path, path)) {
        f.kind = kind;
        return;
    };
    const copy = app.gpa.dupe(u8, path) catch return error.OutOfMemory;
    s.fields.append(app.gpa, .{ .path = copy, .kind = kind }) catch {
        app.gpa.free(copy);
        return error.OutOfMemory;
    };
}

fn str(it: *ztcl.Interp, s: []const u8) ztcl.Error!Value {
    return .{ .str = try it.alloc().dupe(u8, s) };
}

fn num(it: *ztcl.Interp, n: i32) ztcl.Error!Value {
    return .{ .str = try std.fmt.allocPrint(it.alloc(), "{d}", .{n}) };
}

fn setLanguages(app: *App, it: *ztcl.Interp, v: Value) ztcl.Error!void {
    const s = &app.osk;
    const items = v.asList(it.alloc()) catch return it.fail("bad language list", .{});
    for (items) |item| {
        const name = try it.str(item);
        if (layouts.find(name) == null) return it.fail("no layout for language \"{s}\"", .{name});
    }
    for (s.langs.items) |old| app.gpa.free(old);
    s.langs.clearRetainingCapacity();
    for (items) |item| {
        const copy = app.gpa.dupe(u8, try it.str(item)) catch return error.OutOfMemory;
        s.langs.append(app.gpa, copy) catch {
            app.gpa.free(copy);
            return error.OutOfMemory;
        };
    }
    s.cur = null;
}

fn setLanguage(app: *App, it: *ztcl.Interp, name: []const u8) ztcl.Error!void {
    const l = layouts.find(name) orelse return it.fail("no layout for language \"{s}\"", .{name});
    app.osk.cur = l;
    app.osk.shifted = false;
    app.osk.dead = null;
    if (app.window) |w| if (app.topOfWindow(w)) |top| invalidate(top);
}

/// `ztk::keyboard show ?-layout NAME?|hide|state|language ?NAME?|configure ?-mode M? ?-languages L?|keys|variants|level ?base|shift?|layouts`.
/// `keys`, `variants`, `level`, and `layouts` are for tests.
pub fn cmdKeyboard(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    const s = &app.osk;
    if (argv.len < 2) return it.wrongArgs("ztk::keyboard option ?arg ...?");
    const sub = try it.str(argv[1]);
    const eq = std.mem.eql;
    if (eq(u8, sub, "show")) {
        if (argv.len != 2 and argv.len != 4) return it.wrongArgs("ztk::keyboard show ?-layout name?");
        if (argv.len == 4) {
            if (!eq(u8, try it.str(argv[2]), "-layout")) return it.fail("bad option \"{s}\": must be -layout", .{try it.str(argv[2])});
            try setLanguage(app, it, try it.str(argv[3]));
        }
        const win = app.window orelse return it.fail("no window to show the keyboard in", .{});
        showIn(app, win);
        s.forced = true;
        return Value.empty;
    }
    if (eq(u8, sub, "hide")) {
        if (argv.len != 2) return it.wrongArgs("ztk::keyboard hide");
        hideNow(app);
        return Value.empty;
    }
    if (eq(u8, sub, "state")) {
        if (argv.len != 2) return it.wrongArgs("ztk::keyboard state");
        const top = if (app.window) |w| app.topOfWindow(w) else null;
        const tw = if (top) |t| t.geom.w else 0;
        const th = if (top) |t| t.geom.h else 0;
        const text = try std.fmt.allocPrint(it.alloc(), "visible {d} language {s} level {s} height {d} form {s} page {s} field {s}", .{
            @intFromBool(s.visible),                        current(app).name,             levelName(s),
            if (s.visible) layerHeight(app, tw, th) else 0, @tagName(formOf(app, tw, th)), @tagName(s.page),
            @tagName(s.field),
        });
        return .{ .str = text };
    }
    if (eq(u8, sub, "language")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard language ?name?");
        if (argv.len == 3) try setLanguage(app, it, try it.str(argv[2]));
        return str(it, current(app).name);
    }
    if (eq(u8, sub, "configure")) {
        if (argv.len < 4 or argv.len % 2 != 0) return it.wrongArgs("ztk::keyboard configure ?-mode auto|on|off? ?-languages list? ?-form name? ?-split boolean?");
        var i: usize = 2;
        while (i < argv.len) : (i += 2) {
            const opt = try it.str(argv[i]);
            if (eq(u8, opt, "-mode")) {
                const m = try it.str(argv[i + 1]);
                s.mode = std.meta.stringToEnum(Mode, m) orelse return it.fail("bad mode \"{s}\": must be auto, on, or off", .{m});
                if (s.mode == .off) hideNow(app);
            } else if (eq(u8, opt, "-languages")) {
                try setLanguages(app, it, argv[i + 1]);
            } else if (eq(u8, opt, "-form")) {
                const m = try it.str(argv[i + 1]);
                s.form = if (eq(u8, m, "auto")) null else std.meta.stringToEnum(Form, m) orelse
                    return it.fail("bad form \"{s}\": must be auto, phone, phone-landscape, tablet, or tablet-landscape", .{m});
            } else if (eq(u8, opt, "-split")) {
                const v = try it.str(argv[i + 1]);
                s.split = @import("../options.zig").parseBool(v) orelse return it.fail("expected boolean value but got \"{s}\"", .{v});
            } else return it.fail("bad option \"{s}\": must be -form, -languages, -mode, or -split", .{opt});
        }
        refresh(app);
        return Value.empty;
    }
    if (eq(u8, sub, "level")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard level ?base|shift|caps?");
        if (argv.len == 3) {
            const v = try it.str(argv[2]);
            if (eq(u8, v, "shift")) {
                s.shifted = true;
                s.caps = false;
            } else if (eq(u8, v, "base")) {
                s.shifted = false;
                s.caps = false;
            } else if (eq(u8, v, "caps")) {
                s.shifted = true;
                s.caps = true;
            } else return it.fail("bad level \"{s}\": must be base, shift, or caps", .{v});
            refresh(app);
        }
        return str(it, levelName(s));
    }
    if (eq(u8, sub, "page")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard page ?letters|123|#+=|digits?");
        if (argv.len == 3) {
            const v = try it.str(argv[2]);
            setPage(app, std.meta.stringToEnum(Page, v) orelse return it.fail("bad page \"{s}\": must be letters, 123, #+=, or digits", .{v}));
            refresh(app);
        }
        return str(it, @tagName(s.page));
    }
    if (eq(u8, sub, "pressed")) {
        // The pressed key and the box of its popup, or an empty text.
        if (argv.len != 2) return it.wrongArgs("ztk::keyboard pressed");
        const p = s.press orelse return Value.empty;
        const top = (if (app.window) |w| app.topOfWindow(w) else null) orelse return Value.empty;
        var buf: [max_keys]KeyBox = undefined;
        const list = keys(app, top.geom.w, top.geom.h, &buf);
        if (p.key >= list.len) return Value.empty;
        const k = list[p.key];
        const has_popup = !p.long and (k.key == .text or k.key == .dead);
        const r = popupBox(k.r, top.geom.w);
        const text = if (has_popup)
            try std.fmt.allocPrint(it.alloc(), "key {s} popup {{{d} {d} {d} {d}}}", .{ @tagName(k.key), r.x, r.y, r.w, r.h })
        else
            try std.fmt.allocPrint(it.alloc(), "key {s} popup {{}}", .{@tagName(k.key)});
        return .{ .str = text };
    }
    if (eq(u8, sub, "field")) {
        if (argv.len != 3 and argv.len != 5) return it.wrongArgs("ztk::keyboard field pathName ?-inputtype type?");
        const path = try it.str(argv[2]);
        const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
        if (argv.len == 5) {
            if (!eq(u8, try it.str(argv[3]), "-inputtype")) return it.fail("bad option \"{s}\": must be -inputtype", .{try it.str(argv[3])});
            const v = try it.str(argv[4]);
            const kind = std.meta.stringToEnum(Field, v) orelse return it.fail("bad input type \"{s}\": must be text, number, email, or url", .{v});
            try setField(app, w.path, kind);
        }
        return str(it, @tagName(fieldOf(app, w)));
    }
    if (eq(u8, sub, "emoji")) return emoji.cmd(app, it, argv);
    if (eq(u8, sub, "layouts")) {
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (layouts.all) |l| try out.append(it.alloc(), try str(it, l.name));
        return ztcl.value.newList(it.alloc(), out.items);
    }
    if (eq(u8, sub, "keys") or eq(u8, sub, "variants")) {
        const top = (if (app.window) |w| app.topOfWindow(w) else null) orelse return it.fail("no window", .{});
        var buf: [max_keys]KeyBox = undefined;
        const list = keys(app, top.geom.w, top.geom.h, &buf);
        const l = current(app);
        var out: std.ArrayListUnmanaged(Value) = .empty;
        if (eq(u8, sub, "keys")) {
            for (list) |k| {
                const kind = @tagName(k.key);
                const t = switch (k.key) {
                    .text => |t| t,
                    .dead => |d| d,
                    else => "",
                };
                try out.append(it.alloc(), try ztcl.value.newList(it.alloc(), &.{ try str(it, kind), try str(it, t), try num(it, k.r.x), try num(it, k.r.y), try num(it, k.r.w), try num(it, k.r.h) }));
            }
        } else if (s.press) |p| if (p.long) {
            const vs = layouts.variants(l, keyText(list[p.key].key));
            var cnt: usize = 0;
            var c = std.mem.tokenizeScalar(u8, vs, ' ');
            while (c.next()) |_| cnt += 1;
            var vi = std.mem.tokenizeScalar(u8, vs, ' ');
            var n: usize = 0;
            while (vi.next()) |v| : (n += 1) {
                const r = variantBox(list[p.key].r, cnt, n, top.geom.w);
                try out.append(it.alloc(), try ztcl.value.newList(it.alloc(), &.{ try str(it, v), try num(it, r.x), try num(it, r.y), try num(it, r.w), try num(it, r.h) }));
            }
        };
        return ztcl.value.newList(it.alloc(), out.items);
    }
    return it.fail("bad option \"{s}\": must be configure, emoji, field, hide, language, show, or state", .{sub});
}

test "the keys of each layout fit a window and are 48 high" {
    for (&layouts.all) |*l| {
        var rows: usize = 0;
        for (l.base) |_| rows += 1;
        try std.testing.expectEqual(@as(usize, 3), rows);
    }
    try std.testing.expectEqual(@as(i32, 212), height);
}
