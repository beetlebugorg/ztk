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

/// The size of a key and the room between keys, in logical pixels.
pub const key_h: i32 = 48;
pub const pad: i32 = 4;
const rows_n: i32 = 4;
/// The height of the layer.
pub const height: i32 = rows_n * (key_h + pad) + pad;
/// The time of a long press, in microseconds.
pub const long_us: i64 = 500_000;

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
        .symbols, .globe, .emoji => 12,
        .space => 40,
    };
}

/// The boxes of the keys of the current level in a window of width `w`
/// and height `h`, in `out`.
pub fn keys(app: *App, w: i32, h: i32, out: *[max_keys]KeyBox) []KeyBox {
    const l = current(app);
    const rows = if (app.osk.shifted) l.shift else l.base;
    var n: usize = 0;
    var r: usize = 0;
    while (r < rows.len + 1) : (r += 1) {
        const text = if (r < rows.len) rows[r] else layouts.bottom;
        const first = n;
        var total: i32 = 0;
        var it = std.mem.tokenizeScalar(u8, text, ' ');
        while (it.next()) |word| {
            if (n == max_keys) break;
            const k = layouts.parse(word);
            out[n] = .{ .key = k, .r = .{ .x = 0, .y = 0, .w = 0, .h = key_h } };
            total += weight(k);
            n += 1;
        }
        const count: i32 = @intCast(n - first);
        if (count == 0) continue;
        const avail = @max(w - pad * (count + 1), count);
        const y = h - height + pad + @as(i32, @intCast(r)) * (key_h + pad);
        var x: i32 = pad;
        var i: usize = first;
        while (i < n) : (i += 1) {
            // A right-to-left record lists its keys from right to left.
            const idx = if (l.dir == .rtl) first + (n - 1 - i) else i;
            const kw = @divTrunc(avail * weight(out[idx].key), total);
            out[idx].r = .{ .x = x, .y = y, .w = kw, .h = key_h };
            x += kw + pad;
        }
    }
    return out[0..n];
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
pub fn variantBox(key: geom.Rect, count: usize, i: usize, w: i32) geom.Rect {
    const total: i32 = @as(i32, @intCast(count)) * key_h;
    const x0 = std.math.clamp(key.x, 0, @max(w - total, 0));
    return .{ .x = x0 + @as(i32, @intCast(i)) * key_h, .y = key.y - key_h - pad, .w = key_h, .h = key_h };
}

// ---- Show and hide ----

fn sendInsets(app: *App, win: *plat.Window, kb: i32) void {
    const top = app.topOfWindow(win) orelse return;
    const st = app.wmOf(top);
    app.handleEvent(.{ .insets = .{ .window = win, .safe = st.insets, .keyboard = kb } });
}

fn showIn(app: *App, win: *plat.Window) void {
    const s = &app.osk;
    if (s.visible and s.win == @as(*const anyopaque, win)) return;
    if (s.visible) hideNow(app);
    s.visible = true;
    s.win = win;
    s.shifted = false;
    s.dead = null;
    s.emoji.close();
    sendInsets(app, win, height);
}

fn hideNow(app: *App) void {
    const s = &app.osk;
    if (!s.visible) return;
    s.visible = false;
    s.press = null;
    s.forced = false;
    const win: *plat.Window = @ptrCast(@alignCast(@constCast(s.win.?)));
    s.win = null;
    sendInsets(app, win, 0);
    if (app.topOfWindow(win)) |top| top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// A text widget of `win` got the focus (`on`) or no widget has it:
/// from `textinput.sync`.
pub fn focus(app: *App, win: *plat.Window, on: bool) void {
    if (on) {
        if (enabled(app)) showIn(app, win);
    } else if (!app.osk.forced) hideNow(app);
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
    // The shift of one letter.
    s.shifted = false;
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
        .shift => s.shifted = !s.shifted,
        .backspace => sendKey(app, win, "BackSpace"),
        .@"return" => sendKey(app, win, "Return"),
        .space => typeText(app, win, " "),
        .globe => nextLanguage(app),
        .emoji => s.emoji.show(),
        // The symbols level comes in step 3.
        .symbols => {},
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
            if (y < @as(f32, @floatFromInt(top.geom.h - height))) return false;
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
    const bar: geom.Rect = .{ .x = 0, .y = top.geom.h - height, .w = top.geom.w, .h = height };
    var bar_st = st;
    bar_st.background = mix(bg, fg, 40);
    bar_st.radius = .{ 0, 0, 0, 0 };
    try paint.styledBox(b, bar, &bar_st);
    for (list, 0..) |k, i| {
        try paint.styledBox(b, k.r, &st);
        const lit = (s.shifted and k.key == .shift) or (s.dead != null and k.key == .dead and std.mem.eql(u8, s.dead.?, k.key.dead));
        const down = if (s.press) |p| p.key == i else false;
        if (lit or down) {
            var mark = st;
            mark.background = .{ .r = st.color.r, .g = st.color.g, .b = st.color.b, .a = if (down) 70 else 40 };
            mark.background2 = null;
            try paint.styledBox(b, k.r, &mark);
        }
        try paint.label(top, b, k.r, label(l, k.key), &st, .center, .left);
    }
    const p = s.press orelse return;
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

fn str(it: *ztcl.Interp, s: []const u8) ztcl.Error!Value {
    return .{ .str = try it.alloc().dupe(u8, s) };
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
        const text = try std.fmt.allocPrint(it.alloc(), "visible {d} language {s} level {s} height {d}", .{
            @intFromBool(s.visible), current(app).name, if (s.shifted) "shift" else "base", if (s.visible) height else 0,
        });
        return .{ .str = text };
    }
    if (eq(u8, sub, "language")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard language ?name?");
        if (argv.len == 3) try setLanguage(app, it, try it.str(argv[2]));
        return str(it, current(app).name);
    }
    if (eq(u8, sub, "configure")) {
        if (argv.len < 4 or argv.len % 2 != 0) return it.wrongArgs("ztk::keyboard configure ?-mode auto|on|off? ?-languages list?");
        var i: usize = 2;
        while (i < argv.len) : (i += 2) {
            const opt = try it.str(argv[i]);
            if (eq(u8, opt, "-mode")) {
                const m = try it.str(argv[i + 1]);
                s.mode = std.meta.stringToEnum(Mode, m) orelse return it.fail("bad mode \"{s}\": must be auto, on, or off", .{m});
                if (s.mode == .off) hideNow(app);
            } else if (eq(u8, opt, "-languages")) {
                try setLanguages(app, it, argv[i + 1]);
            } else return it.fail("bad option \"{s}\": must be -languages or -mode", .{opt});
        }
        return Value.empty;
    }
    if (eq(u8, sub, "level")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard level ?base|shift?");
        if (argv.len == 3) {
            const v = try it.str(argv[2]);
            if (eq(u8, v, "shift")) s.shifted = true else if (eq(u8, v, "base")) s.shifted = false else return it.fail("bad level \"{s}\": must be base or shift", .{v});
        }
        return str(it, if (s.shifted) "shift" else "base");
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
                const row = try std.fmt.allocPrint(it.alloc(), "{s} {{{s}}} {d} {d} {d} {d}", .{ kind, switch (k.key) {
                    .text => |t| t,
                    .dead => |d| d,
                    else => "",
                }, k.r.x, k.r.y, k.r.w, k.r.h });
                try out.append(it.alloc(), .{ .str = row });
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
                const row = try std.fmt.allocPrint(it.alloc(), "{{{s}}} {d} {d} {d} {d}", .{ v, r.x, r.y, r.w, r.h });
                try out.append(it.alloc(), .{ .str = row });
            }
        };
        return ztcl.value.newList(it.alloc(), out.items);
    }
    return it.fail("bad option \"{s}\": must be configure, emoji, hide, language, show, or state", .{sub});
}

test "the keys of each layout fit a window and are 48 high" {
    for (&layouts.all) |*l| {
        var rows: usize = 0;
        for (l.base) |_| rows += 1;
        try std.testing.expectEqual(@as(usize, 3), rows);
    }
    try std.testing.expectEqual(@as(i32, 212), height);
}
