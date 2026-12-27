//! The on-screen keyboard (docs/dev/onscreen-keyboard.md, ztk#717), step 1.
//! It is a layer at the bottom of a window, after the widgets, and no
//! widget of the tree. `textinput.sync` calls `focus` when a text widget
//! gets or loses the focus: the keyboard shows (with the mode `on`, or
//! `auto` on the direct backend and on a TclOS board) and gives the window an `insets` event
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
//! within 400 ms lock the capitals.
//!
//! The answers to a press (ztk#2432): the pressed key changes its color
//! in the frame of the touch. The popup of a character sits above the
//! key and to the side away from the thumb: a key in the left half of
//! the layer has its popup to the right, as the left thumb pressed it.
//! It shows the text that goes in, with a waiting dead key joined. A
//! finger slides to correct: the key under the finger changes with the
//! motion, and the key under it at the release goes in. After the
//! release the popup stays 150 ms and fades, and the outline of the sent
//! key flashes for 120 ms. With `-strip 1` a strip at the top of the
//! layer shows the last 8 texts typed since the layer showed. A layout
//! with a table of letter pairs grows the hit area of the letters likely
//! after the character before the cursor, a fixed model with no state of its own, so a touch
//! at one point gives one key for one text. A press of 300 ms on the
//! space bar moves the cursor with the finger: 12 pixels for each
//! character across and the height of a key for each line. A held
//! backspace deletes a character at the press, then each 100 ms after
//! 500 ms, and a word each 250 ms after 1 s. `tick` of each frame runs the timed parts.
//! `-haptics 1` plays a light haptic of the device host of the embedder
//! for each sent key, and `-command` runs a script for each sent key.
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
const shape = @import("../text/shape.zig");
const scene = @import("../scene.zig");
const layouts = @import("layouts.zig");
const hangul_mod = @import("hangul.zig");
const pinyin = @import("pinyin.zig");
const kana = @import("kana.zig");
const emoji = @import("emoji.zig");
const Style = @import("../style.zig").Style;
const Value = ztcl.Value;

pub const Mode = enum { auto, on, off };

/// The form of the keyboard: the size and the rows of its keys.
pub const Form = enum { phone, @"phone-landscape", tablet, @"tablet-landscape" };

/// The page of keys.
pub const Page = enum { letters, @"123", @"#+=", digits, position };

/// The kind of text of a field: `ztk::keyboard field W -inputtype T`.
pub const Field = enum { text, number, email, url, position };

/// The page that shows first in a field of the kind `f`.
fn firstPage(f: Field) Page {
    return switch (f) {
        .number => .digits,
        .position => .position,
        else => .letters,
    };
}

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
/// The time of the popup after the release, and of the flash of the
/// outline of a sent key.
pub const linger_us: i64 = 150_000;
pub const flash_us: i64 = 120_000;
/// A press of this time on the space bar moves the cursor.
pub const cursor_us: i64 = 300_000;
/// The pixels of a slide for one character of the cursor.
const cursor_px: f32 = 12;
/// A held backspace: the first repeat, the time between characters, the
/// start of whole words, and the time between words.
pub const repeat_us: i64 = 500_000;
const repeat_step_us: i64 = 100_000;
pub const word_us: i64 = 1_000_000;
const word_step_us: i64 = 250_000;
/// The texts of the strip, and the height of the strip.
const strip_max = 8;
const strip_h: i32 = 34;

const FieldEntry = struct { path: []u8, kind: Field };

/// The finger on a key.
const Press = struct {
    id: u32,
    key: usize,
    down_us: i64,
    long: bool = false,
    /// The variant under the finger, when the variants show.
    sel: ?usize = null,
    /// The last place of the finger.
    x: f32 = 0,
    y: f32 = 0,
    /// The letters likely next at the press (`layouts.likely`).
    likely: []const u8 = "",
    /// The space bar moves the cursor from the point `cx`, `cy`, and
    /// sent `sx` steps across and `sy` lines.
    cursor: bool = false,
    cx: f32 = 0,
    cy: f32 = 0,
    sx: i32 = 0,
    sy: i32 = 0,
    /// The characters and the words that a held backspace deleted.
    chars: u32 = 0,
    words: u32 = 0,
};

/// A short text, as the popup after the release and the strip keep it.
const Short = struct {
    buf: [16]u8 = undefined,
    len: u8 = 0,

    fn of(t: []const u8) Short {
        var x: Short = .{};
        const n = @min(t.len, x.buf.len);
        @memcpy(x.buf[0..n], t[0..n]);
        x.len = @intCast(n);
        return x;
    }
    fn text(x: *const Short) []const u8 {
        return x.buf[0..x.len];
    }
};

/// The popup of a released key, until `until`.
const Linger = struct { text: Short, r: geom.Rect, until: i64 };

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
    /// `-maxwidth`: the widest the rows go, in logical pixels; 0 is the
    /// full width of the window (ztk#2444).
    max_width: i32 = 0,
    /// `-anchor`: where a narrower keyboard sits.
    anchor: Anchor = .center,
    /// The hash of the path of the last field with the focus.
    field_id: u64 = 0,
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
    /// The hangul syllable that composes, shown before the cursor.
    hangul: hangul_mod.State = .{},
    /// The letters of a reading of pinyin, shown before the cursor, and
    /// their count.
    reading: [32]u8 = undefined,
    reading_n: u8 = 0,
    press: ?Press = null,
    /// The emoji picker, in the place of the keys while it is open.
    emoji: emoji.State = .{},
    linger: ?Linger = null,
    /// The outline of a sent key flashes until `until`.
    flash: ?struct { r: geom.Rect, until: i64 } = null,
    /// `-strip`, and its texts, the newest last.
    strip: bool = false,
    recent: [strip_max]Short = undefined,
    recent_n: usize = 0,
    haptics: bool = false,
    /// `-command`: a command prefix, owned.
    command: ?[]u8 = null,

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        for (s.langs.items) |l| gpa.free(l);
        s.langs.deinit(gpa);
        for (s.fields.items) |f| gpa.free(f.path);
        s.fields.deinit(gpa);
        if (s.command) |c| gpa.free(c);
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
        // The direct backend, and a TclOS board, whose only input is a
        // touch screen until a USB keyboard comes (its backend has the
        // name headless). The web build is freestanding too, but its page
        // has the keyboard of the browser (ztk#2472).
        .auto => std.mem.eql(u8, app.platform.vtable.name, "direct") or
            (@import("builtin").os.tag == .freestanding and !@import("builtin").cpu.arch.isWasm()),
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
pub const Anchor = enum { center, left, right };

/// The left edge and the width of the keyboard in a window of width `w`:
/// the full width, or `-maxwidth` at its `-anchor` (ztk#2444).
pub const Span = struct { x0: i32, w: i32 };

pub fn kbSpan(app: *const App, w: i32) Span {
    const m = app.osk.max_width;
    if (m <= 0 or m >= w) return .{ .x0 = 0, .w = w };
    return .{ .x0 = switch (app.osk.anchor) {
        .left => 0,
        .right => w - m,
        .center => @divTrunc(w - m, 2),
    }, .w = m };
}

pub fn formOf(app: *App, w: i32, h: i32) Form {
    if (app.osk.form) |f| return f;
    const phone = @min(w, h) < phone_max;
    const portrait = h >= w;
    if (phone) return if (portrait) .phone else .@"phone-landscape";
    return if (portrait) .tablet else .@"tablet-landscape";
}

/// The height of the layer in a window of width `w` and height `h`.
pub fn layerHeight(app: *App, w: i32, h: i32) i32 {
    return keysHeight(app, w, h) + barHeight(app);
}

/// The height of the row over the keys: the strip, or the candidates of
/// a layout with an input method.
fn barHeight(app: *App) i32 {
    return if (app.osk.strip or hasReading(current(app))) strip_h else 0;
}

/// A layout whose letters make a reading with candidates.
fn hasReading(l: *const layouts.Layout) bool {
    return l.compose == .pinyin or l.compose == .kana;
}

/// The text of the reading as it shows before the cursor: its letters
/// for pinyin, its kana for Japanese.
fn shownReading(app: *App, buf: []u8) []const u8 {
    const s = &app.osk;
    const r = s.reading[0..s.reading_n];
    return if (current(app).compose == .kana) kana.toKana(r, buf) else r;
}

fn charCount(t: []const u8) usize {
    return std.unicode.utf8CountCodepoints(t) catch t.len;
}

/// Puts the reading of `n` letters in the place of the one that shows.
fn setReading(app: *App, win: *plat.Window, n: usize) void {
    const s = &app.osk;
    var ob: [128]u8 = undefined;
    const old = charCount(shownReading(app, &ob));
    var i: usize = 0;
    while (i < old) : (i += 1) sendKey(app, win, "BackSpace");
    s.reading_n = @intCast(n);
    var nb: [128]u8 = undefined;
    const shown = shownReading(app, &nb);
    if (shown.len > 0) commitText(app, win, shown);
}

// ---- Candidates ----

pub const Cand = struct { text: []const u8, r: geom.Rect };
const max_cands = 16;
const cand_w: i32 = 44;

/// The candidates of the reading that composes, in the row over the
/// keys of a window of width `w` and height `h`.
fn cands(app: *App, w: i32, h: i32, buf: []u8, out: *[max_cands]Cand) []Cand {
    const s = &app.osk;
    const l = current(app);
    if (s.reading_n == 0 or !hasReading(l)) return out[0..0];
    const sp = kbSpan(app, w);
    const y = h - layerHeight(app, w, h);
    var n: usize = 0;
    var x = sp.x0 + 8;
    if (l.compose == .pinyin) {
        const list = pinyin.candidates(s.reading[0..s.reading_n], buf);
        var it = (std.unicode.Utf8View.init(list) catch return out[0..0]).iterator();
        while (it.nextCodepointSlice()) |c| {
            if (n == max_cands or x + cand_w > sp.x0 + sp.w) break;
            out[n] = .{ .text = c, .r = .{ .x = x, .y = y + 2, .w = cand_w, .h = strip_h - 4 } };
            n += 1;
            x += cand_w + 4;
        }
        return out[0..n];
    }
    // Japanese: the words of the reading, then its katakana and its
    // hiragana, each as wide as its text.
    var hb: [128]u8 = undefined;
    const hira = kana.toKana(s.reading[0..s.reading_n], &hb);
    const kata = kana.toKatakana(hira, buf[buf.len / 2 ..]);
    const hira_c = buf[buf.len / 2 + kata.len ..][0..@min(hira.len, buf.len / 2 - kata.len)];
    @memcpy(hira_c, hira[0..hira_c.len]);
    var texts: [max_cands][]const u8 = undefined;
    var nt: usize = 0;
    var ws = std.mem.tokenizeScalar(u8, kana.words(hira), ' ');
    while (ws.next()) |t| {
        if (nt == max_cands - 2) break;
        texts[nt] = t;
        nt += 1;
    }
    texts[nt] = kata;
    texts[nt + 1] = hira_c;
    nt += 2;
    for (texts[0..nt]) |t| {
        const cw: i32 = @max(cand_w, @as(i32, @intCast(charCount(t))) * 22 + 16);
        if (x + cw > sp.x0 + sp.w) break;
        out[n] = .{ .text = t, .r = .{ .x = x, .y = y + 2, .w = cw, .h = strip_h - 4 } };
        n += 1;
        x += cw + 4;
    }
    return out[0..n];
}

/// Ends the reading when the text before the cursor no longer ends with
/// it: the script or a click changed it.
fn checkReading(app: *App) void {
    const s = &app.osk;
    if (s.reading_n == 0) return;
    var b: [128]u8 = undefined;
    if (!std.mem.endsWith(u8, beforeCursor(app), shownReading(app, &b))) s.reading_n = 0;
}

/// Types a letter of a reading of pinyin.
fn typeReading(app: *App, win: *plat.Window, c: u8) void {
    const s = &app.osk;
    checkReading(app);
    if (s.reading_n == s.reading.len) return;
    s.reading[s.reading_n] = c;
    // The new letter can change the kana that show: the whole reading
    // takes the place of the one before.
    s.reading_n += 1;
    const n = s.reading_n;
    s.reading_n -= 1;
    setReading(app, win, n);
}

/// Puts the candidate `text` in the place of the first syllable of the
/// reading; the rest of the reading stays.
fn pick(app: *App, win: *plat.Window, text: []const u8) void {
    const s = &app.osk;
    const r = s.reading[0..s.reading_n];
    // A candidate of Japanese is for the whole reading; one of pinyin for
    // its first syllable, or the whole of a reading short of a syllable.
    const syl = if (current(app).compose == .kana) 0 else pinyin.syllable(r);
    const used = if (syl > 0) syl else r.len;
    setReading(app, win, 0);
    var rest: [32]u8 = undefined;
    const rest_n = r.len - used;
    @memcpy(rest[0..rest_n], r[used..]);
    s.reading_n = 0;
    commitTyped(app, win, text);
    for (rest[0..rest_n]) |c| typeReading(app, win, c);
}

/// The height of the keys of the layer, under the strip.
fn keysHeight(app: *App, w: i32, h: i32) i32 {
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
                .position => layouts.bottom_position_letters,
                else => layouts.bottom,
            } };
        },
        .@"123" => .{ &layouts.numbers, layouts.bottom_pages },
        .@"#+=" => .{ &layouts.symbols, layouts.bottom_pages },
        .digits => .{ &layouts.digits, layouts.bottom_digits },
        .position => .{ &layouts.position, layouts.bottom_position },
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
    const lh = keysHeight(app, w, h);
    const nrows: i32 = @intCast(rows.len);
    const kh = @max(@divTrunc(lh - g.pad, nrows) - g.pad, 1);
    const sp = kbSpan(app, w);
    const gap: i32 = if (app.osk.split and f == .tablet) @divTrunc(sp.w, 4) else 0;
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
            // With no other language the space bar takes the room of the
            // globe key (ztk#2580).
            if (k == .globe and nextLayout(app) == null) continue;
            if (k == .emoji and !hasEmoji(app)) continue;
            out[n] = .{ .key = k, .r = .{ .x = 0, .y = 0, .w = 0, .h = kh } };
            total += weight(k);
            n += 1;
        }
        if (n == first) continue;
        const last = r == rows.len - 1;
        const stretch = last or f == .@"tablet-landscape" or max_units < total;
        const row_gap = if (last) 0 else gap;
        const span = @max(sp.w - g.pad - row_gap, 1);
        const units = if (stretch) total else max_units;
        const y = h - lh + g.pad + @as(i32, @intCast(r)) * (kh + g.pad);
        var x: i32 = sp.x0 + g.pad + if (stretch) 0 else @divTrunc(span - @divTrunc(span * total, units), 2);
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

/// False on a system whose fonts have no emoji: the key and the picker
/// would show empty boxes. With no fonts of the system to search, as in
/// the headless backend, the key stays.
fn hasEmoji(app: *App) bool {
    if (app.fonts.finder == null) return true;
    const font = app.fonts.get(.{}, 1) catch return true;
    // The thumb and not a face: DejaVu Sans has the faces and few others.
    return shape.has(font, 0x1f44d);
}

fn isLetters(app: *App) bool {
    return app.osk.page == .letters;
}

fn inside(r: geom.Rect, px: i32, py: i32) bool {
    return px >= r.x and px < r.x + r.w and py >= r.y and py < r.y + r.h;
}

/// The hit area of a key: its box and half the room to the next key, so
/// a touch between two keys goes to the nearer one.
fn hitBox(app: *App, w: i32, h: i32, r: geom.Rect) geom.Rect {
    const hp = @divTrunc(geo(formOf(app, w, h)).pad + 1, 2);
    return .{ .x = r.x - hp, .y = r.y - hp, .w = r.w + 2 * hp, .h = r.h + 2 * hp };
}

/// The grown hit area of a likely letter: a fifth of the width more on
/// each side, and an eighth of the height. The center of each other key
/// stays outside it.
fn grownBox(app: *App, w: i32, h: i32, r: geom.Rect) geom.Rect {
    const b = hitBox(app, w, h, r);
    const dx = @divTrunc(r.w, 5);
    const dy = @divTrunc(r.h, 8);
    return .{ .x = b.x - dx, .y = b.y - dy, .w = b.w + 2 * dx, .h = b.h + 2 * dy };
}

/// True when the key is a letter of `likely`.
fn isLikely(k: layouts.Key, likely: []const u8) bool {
    const t = switch (k) {
        .text => |t| t,
        else => return false,
    };
    return t.len == 1 and std.ascii.isAlphabetic(t[0]) and std.mem.indexOfScalar(u8, likely, std.ascii.toLower(t[0])) != null;
}

/// The key under a point: first a likely letter in its grown area, then
/// a key in its hit area.
fn keyAt(app: *App, w: i32, h: i32, list: []const KeyBox, likely: []const u8, x: f32, y: f32) ?usize {
    const px: i32 = @intFromFloat(@floor(std.math.clamp(x, -1e6, 1e6)));
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    if (likely.len > 0 and app.osk.page == .letters) {
        for (list, 0..) |k, i| if (isLikely(k.key, likely) and inside(grownBox(app, w, h, k.r), px, py)) return i;
    }
    for (list, 0..) |k, i| if (inside(hitBox(app, w, h, k.r), px, py)) return i;
    return null;
}

/// Whether the field with the focus hides its text: an entry or a
/// ttk::entry with a `-show` that is not empty. The keyboard then shows
/// no popup, keeps no strip, and guesses no next letter, so no letter
/// of a password shows on the screen.
fn masked(app: *App) bool {
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    const script =
        \\apply {{} {
        \\    set w [focus]
        \\    if {$w eq "" || [catch {$w cget -show} s]} { return 0 }
        \\    expr {$s ne ""}
        \\}}
    ;
    const v = it.eval(script) catch return false;
    const t = it.str(v) catch return false;
    return std.mem.eql(u8, t, "1");
}

/// The text before the cursor of the field with the focus, up to 64
/// characters of its line. Empty when no field has the focus.
fn beforeCursor(app: *App) []const u8 {
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    const script =
        \\apply {{} {
        \\    set w [focus]
        \\    if {$w eq ""} return
        \\    if {[winfo class $w] eq "Text"} { return [$w get "insert linestart" insert] }
        \\    set i [$w index insert]
        \\    string range [$w get] [expr {max(0, $i - 64)}] [expr {$i - 1}]
        \\}}
    ;
    const v = it.eval(script) catch return "";
    return it.str(v) catch "";
}

/// The letters likely next in the field with the focus.
fn likelyNow(app: *App) []const u8 {
    const l = current(app);
    if (l.pairs == null or app.osk.page != .letters or masked(app)) return "";
    return layouts.likely(l, beforeCursor(app));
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
pub fn variantBox(key: geom.Rect, count: usize, i: usize, left: i32, w: i32) geom.Rect {
    const c = @max(key.h, 44);
    const total: i32 = @as(i32, @intCast(count)) * c;
    const x0 = std.math.clamp(key.x, left, left + @max(w - total, 0));
    return .{ .x = x0 + @as(i32, @intCast(i)) * c, .y = key.y - c - 4, .w = c, .h = c };
}

/// The popup of a pressed key: wider than the key, above it, and moved
/// three quarters of a key away from the thumb that pressed it: to the
/// right for a key in the left half of the window, else to the left. It
/// stays inside the window.
pub fn popupBox(key: geom.Rect, left: i32, w: i32) geom.Rect {
    const pw = @max(key.w + 16, 44);
    const ph = @max(key.h, 44) + 8;
    const side = @divTrunc(key.w * 3, 4);
    const off = if (key.x + @divTrunc(key.w, 2) < left + @divTrunc(w, 2)) side else -side;
    const x = std.math.clamp(key.x + @divTrunc(key.w - pw, 2) + off, left, left + @max(w - pw, 0));
    return .{ .x = x, .y = key.y - ph - 6, .w = pw, .h = ph };
}

/// The text of the popup of a key: the text that goes in, with a
/// waiting dead key joined.
fn popupText(app: *App, k: layouts.Key) []const u8 {
    const s = &app.osk;
    if ((k == .text or k == .dead) and masked(app)) return "";
    return switch (k) {
        .text => |t| if (s.dead) |d| layouts.compose(current(app), d, t) orelse t else t,
        .dead => |d| d,
        else => "",
    };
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
    s.hangul = .{};
    s.reading_n = 0;
    s.recent_n = 0;
    s.emoji.close();
    sendInsets(app, win, true);
    announce(app, win, true);
}

/// Sends `<<KeyboardShown>>` or `<<KeyboardHidden>>` to the toplevel of
/// the window, with the height of the keyboard in logical pixels in %d
/// (0 when it hides), so a script can make room for the keys.
fn announce(app: *App, win: *plat.Window, on: bool) void {
    const top = app.topOfWindow(win) orelse return;
    const h = if (on) layerHeight(app, top.geom.w, top.geom.h) else 0;
    var buf: [16]u8 = undefined;
    const d = std.fmt.bufPrint(&buf, "{d}", .{h}) catch return;
    app.virtualEventData(top, if (on) "KeyboardShown" else "KeyboardHidden", d);
}

fn hideNow(app: *App) void {
    const s = &app.osk;
    if (!s.visible) return;
    s.visible = false;
    s.press = null;
    s.linger = null;
    s.flash = null;
    s.forced = false;
    const win: *plat.Window = @ptrCast(@alignCast(@constCast(s.win.?)));
    s.win = null;
    sendInsets(app, win, false);
    announce(app, win, false);
    if (app.topOfWindow(win)) |top| top.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}

/// A text widget of `win` got the focus (`on`) or no widget has it:
/// from `textinput.sync`.
pub fn focus(app: *App, win: *plat.Window, on: bool, field: ?*Widget) void {
    focusFor(app, win, on, field, if (field) |w| fieldOf(app, w) else .text);
}

fn focusFor(app: *App, win: *plat.Window, on: bool, field: ?*Widget, kind: Field) void {
    // The host shows the keyboard of a guest, over the whole window.
    if (@import("../guest.zig").containerOf(app)) |c| {
        const host = c.app.winOf(c.toplevel()) orelse return;
        return focusFor(c.app, host, on, c, kind);
    }
    if (on) {
        if (!enabled(app)) return;
        const s = &app.osk;
        // A person can go to another page, such as the signs. The next
        // time that the keyboard opens it has the first page of the field
        // again, and so has the next field: who ends a text with a sign does
        // not begin the next one with the signs.
        const id = if (field) |w| std.hash.Wyhash.hash(0, w.path) else 0;
        const again = !s.visible or id != s.field_id;
        s.field_id = id;
        if (again or kind != s.field or (kind == .number) != (s.page == .digits)) {
            s.field = kind;
            s.page = firstPage(kind);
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

/// Commits a text and adds it to the strip.
fn commitTyped(app: *App, win: *plat.Window, text: []const u8) void {
    const s = &app.osk;
    if (masked(app)) {
        s.recent_n = 0;
        commitText(app, win, text);
        return;
    }
    if (s.recent_n == strip_max) {
        std.mem.copyForwards(Short, s.recent[0 .. strip_max - 1], s.recent[1..strip_max]);
        s.recent_n -= 1;
    }
    s.recent[s.recent_n] = Short.of(text);
    s.recent_n += 1;
    commitText(app, win, text);
}

/// Sends `n` presses of BackSpace, and removes the last texts of the strip.
/// One BackSpace in a hangul syllable that composes takes back its last
/// jamo.
fn deleteBack(app: *App, win: *plat.Window, n: usize) void {
    const s = &app.osk;
    checkReading(app);
    if (s.reading_n > 0) {
        setReading(app, win, s.reading_n - 1);
        if (n == 1) return;
        return deleteBack(app, win, n - 1);
    }
    checkHangul(app);
    if (!s.hangul.empty()) {
        const before = s.hangul;
        s.hangul = .{};
        if (s.recent_n > 0) s.recent_n -= 1;
        sendKey(app, win, "BackSpace");
        if (n == 1) {
            s.hangul = hangul_mod.back(before);
            if (!s.hangul.empty()) commitCode(app, win, s.hangul.shown());
            return;
        }
        return deleteBack(app, win, n - 1);
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        if (s.recent_n > 0) s.recent_n -= 1;
        sendKey(app, win, "BackSpace");
    }
}

/// The count of characters of the last word before the cursor, with the
/// spaces after it: the characters that the deletion of a word deletes.
fn lastWord(text: []const u8) usize {
    var end = text.len;
    var n: usize = 0;
    while (end > 0 and text[end - 1] == ' ') : (n += 1) end -= 1;
    while (end > 0 and text[end - 1] != ' ') {
        end -= 1;
        // A UTF-8 continuation byte is part of the character before it.
        if (text[end] & 0xc0 != 0x80) n += 1;
    }
    return @max(n, 1);
}

/// A sent key: the haptic of the device host and the `-command` script.
fn sent(app: *App, what: []const u8) void {
    const s = &app.osk;
    if (s.haptics) if (app.it.hosts.device) |h| if (h.haptic) |f| {
        _ = f(h.ctx, .light);
    };
    const c = s.command orelse return;
    const it = app.it;
    const saved = it.result;
    defer it.result = saved;
    const prefix = (Value{ .str = c }).asList(it.alloc()) catch return;
    var words: std.ArrayListUnmanaged(Value) = .empty;
    words.appendSlice(it.alloc(), prefix) catch return;
    words.append(it.alloc(), .{ .str = what }) catch return;
    _ = it.evalWords(words.items) catch |e| app.backgroundError(e);
}

/// The name of a key for `-command`: its text, else the name of the key.
fn keyName(k: layouts.Key) []const u8 {
    return switch (k) {
        .text => |t| t,
        .dead => |d| d,
        else => @tagName(k),
    };
}

/// Commits one character.
fn commitCode(app: *App, win: *plat.Window, c: u21) void {
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(c, &buf) catch return;
    commitTyped(app, win, buf[0..n]);
}

/// Ends the hangul syllable that composes when the text before the
/// cursor no longer ends with it: the script or a click changed it.
fn checkHangul(app: *App) void {
    const s = &app.osk;
    if (s.hangul.empty()) return;
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(s.hangul.shown(), &buf) catch return;
    if (!std.mem.endsWith(u8, beforeCursor(app), buf[0..n])) s.hangul = .{};
}

/// Types a jamo of the Korean layout: it joins the syllable before the
/// cursor, which BackSpace and a commit replace.
fn typeHangul(app: *App, win: *plat.Window, c: u21) void {
    const s = &app.osk;
    checkHangul(app);
    const step = hangul_mod.add(s.hangul, c);
    if (!s.hangul.empty()) {
        if (s.recent_n > 0) s.recent_n -= 1;
        sendKey(app, win, "BackSpace");
    }
    for (step.done) |d| if (d != 0) commitCode(app, win, d);
    s.hangul = step.next;
    if (!s.hangul.empty()) commitCode(app, win, s.hangul.shown());
    if (!s.caps) s.shifted = false;
}

/// Types a character of a key: a waiting dead key joins it.
fn typeText(app: *App, win: *plat.Window, text: []const u8) void {
    const s = &app.osk;
    if (current(app).compose == .hangul) {
        const v = std.unicode.Utf8View.init(text) catch return;
        var cps = v.iterator();
        const c = cps.nextCodepoint();
        if (c != null and cps.nextCodepoint() == null and hangul_mod.isJamo(c.?)) return typeHangul(app, win, c.?);
    }
    // Another key ends the syllable that composes.
    s.hangul = .{};
    if (hasReading(current(app))) {
        // A small letter joins the reading; a capital types itself.
        if (text.len == 1 and std.ascii.isLower(text[0])) return typeReading(app, win, text[0]);
        checkReading(app);
        // Space puts the first candidate.
        if (s.reading_n > 0 and std.mem.eql(u8, text, " ")) {
            if (s.win) |wp| if (app.topOfWindow(@ptrCast(@alignCast(@constCast(wp))))) |top| {
                var cb: [256]u8 = undefined;
                var cl: [max_cands]Cand = undefined;
                const list = cands(app, top.geom.w, top.geom.h, &cb, &cl);
                if (list.len > 0) return pick(app, win, list[0].text);
            };
        }
        s.reading_n = 0;
    }
    if (s.dead) |d| {
        s.dead = null;
        if (layouts.compose(current(app), d, text)) |out| {
            commitTyped(app, win, out);
        } else {
            commitTyped(app, win, d);
            commitTyped(app, win, text);
        }
    } else commitTyped(app, win, text);
    // The shift of one letter; caps lock keeps it.
    if (!s.caps) s.shifted = false;
}

/// The layout that the globe key goes to: the next one of `-languages`
/// that is not the layout in use, or null.
fn nextLayout(app: *App) ?*const layouts.Layout {
    const langs = app.osk.langs.items;
    if (langs.len < 2) return null;
    const cur = current(app);
    var i: usize = 0;
    while (i < langs.len and layouts.find(langs[i]) != cur) i += 1;
    for (1..langs.len + 1) |step| {
        const l = layouts.find(langs[(i + step) % langs.len]) orelse continue;
        if (l != cur) return l;
    }
    return null;
}

fn nextLanguage(app: *App) void {
    const s = &app.osk;
    s.shifted = false;
    s.dead = null;
    s.hangul = .{};
    s.reading_n = 0;
    if (nextLayout(app)) |l| s.cur = l;
}

fn activate(app: *App, win: *plat.Window, k: layouts.Key) void {
    const s = &app.osk;
    switch (k) {
        .text => |t| typeText(app, win, t),
        .dead => |d| {
            s.dead = d;
            // One shift is for one key; caps lock keeps it.
            if (!s.caps) s.shifted = false;
        },
        .shift => tapShift(app),
        .backspace => deleteBack(app, win, 1),
        .@"return" => {
            s.hangul = .{};
            // Return keeps the letters of a reading as they are.
            if (s.reading_n > 0) {
                s.reading_n = 0;
                return;
            }
            sendKey(app, win, "Return");
        },
        .space => typeText(app, win, " "),
        .globe => nextLanguage(app),
        .emoji => s.emoji.show(),
        .symbols => setPage(app, if (s.field == .position) .position else .@"123"),
        .numbers => setPage(app, .@"123"),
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
    const w = top.geom.w;
    const h = top.geom.h;
    var buf: [max_keys]KeyBox = undefined;
    const list = keys(app, w, h, &buf);
    const l = current(app);
    switch (phase) {
        .began => {
            if (y < @as(f32, @floatFromInt(h - layerHeight(app, w, h)))) return false;
            // Beside a narrower keyboard the touch goes to the app.
            const sp = kbSpan(app, w);
            if (x < @as(f32, @floatFromInt(sp.x0)) or x >= @as(f32, @floatFromInt(sp.x0 + sp.w))) return false;
            // Two thumbs: the next finger comes down before the last one
            // is up. The key of the last one is typed now, as at its
            // lift, and is not lost.
            if (s.press) |p| if (p.id != id) {
                _ = touch(app, top, p.id, .ended, p.x, p.y);
                return touch(app, top, id, phase, x, y);
            };
            s.press = null;
            if (s.reading_n > 0) {
                var cb: [256]u8 = undefined;
                var cl: [max_cands]Cand = undefined;
                for (cands(app, w, h, &cb, &cl)) |c| if (inside(c.r, @intFromFloat(x), @intFromFloat(y))) {
                    pick(app, win, c.text);
                    invalidate(top);
                    return true;
                };
            }
            const likely = likelyNow(app);
            if (keyAt(app, w, h, list, likely, x, y)) |i|
                s.press = .{ .id = id, .key = i, .down_us = nowUs(app), .x = x, .y = y, .likely = likely };
            // Backspace deletes at the press, and repeats while held.
            if (s.press) |p| if (list[p.key].key == .backspace) {
                released(app, list[p.key].r, "", w);
                deleteBack(app, win, 1);
                sent(app, "backspace");
            };
            invalidate(top);
            return true;
        },
        .moved => {
            const p = &(s.press orelse return false);
            if (p.id != id) return false;
            p.x = x;
            p.y = y;
            holdCheck(app, p, list);
            if (p.long) {
                const vs = layouts.variants(l, keyText(list[p.key].key));
                p.sel = variantAt(list[p.key].r, vs, kbSpan(app, w), x, y);
            } else if (p.cursor) {
                moveCursor(app, win, p, list[p.key].r.h);
            } else if (list[p.key].key != .backspace) {
                // A slide to correct: the key under the finger is the
                // pressed key, and its long press starts again. Backspace
                // is no target of a slide.
                if (keyAt(app, w, h, list, p.likely, x, y)) |i| if (i != p.key and list[i].key != .backspace) {
                    p.key = i;
                    p.down_us = nowUs(app);
                };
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
            if (q.long) {
                const kb = list[p.key];
                const vs = layouts.variants(l, keyText(kb.key));
                if (variantAt(kb.r, vs, kbSpan(app, w), x, y)) |i| {
                    var it = std.mem.tokenizeScalar(u8, vs, ' ');
                    var n: usize = 0;
                    while (it.next()) |v| : (n += 1) if (n == i) {
                        released(app, kb.r, v, w);
                        typeText(app, win, v);
                        sent(app, v);
                    };
                }
                return true;
            }
            // A space bar that moved the cursor and backspace, which
            // deleted at the press, send no key at the release.
            if (q.cursor or list[p.key].key == .backspace) return true;
            const i = keyAt(app, w, h, list, p.likely, x, y) orelse return true;
            if (list[i].key == .backspace) return true;
            const kb = list[i];
            const text = popupText(app, kb.key);
            released(app, kb.r, text, w);
            activate(app, win, kb.key);
            sent(app, keyName(kb.key));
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

/// The release of a key: the flash of its outline, and the popup of its
/// text for 150 ms.
fn released(app: *App, r: geom.Rect, text: []const u8, w: i32) void {
    const s = &app.osk;
    const now = nowUs(app);
    s.flash = .{ .r = r, .until = now + flash_us };
    const sp = kbSpan(app, w);
    s.linger = if (text.len > 0) .{ .text = Short.of(text), .r = popupBox(r, sp.x0, sp.w), .until = now + linger_us } else null;
}

/// Sends the arrow keys of the slide of the finger on the space bar
/// since the last call.
fn moveCursor(app: *App, win: *plat.Window, p: *Press, kh: i32) void {
    app.osk.hangul = .{};
    app.osk.reading_n = 0;
    const fx: i32 = @intFromFloat(std.math.clamp((p.x - p.cx) / cursor_px, -1e6, 1e6));
    const fy: i32 = @intFromFloat(std.math.clamp((p.y - p.cy) / @as(f32, @floatFromInt(@max(kh, 1))), -1e6, 1e6));
    while (p.sx < fx) : (p.sx += 1) sendKey(app, win, "Right");
    while (p.sx > fx) : (p.sx -= 1) sendKey(app, win, "Left");
    while (p.sy < fy) : (p.sy += 1) sendKey(app, win, "Down");
    while (p.sy > fy) : (p.sy -= 1) sendKey(app, win, "Up");
}

/// The timed parts of a frame: the space bar that starts to move the
/// cursor, the repeats of a held backspace, and the end of the popup and
/// of the flash after a release. From `App.frame`.
pub fn tick(app: *App, top: *Widget, now: i64) void {
    const s = &app.osk;
    if (!shows(app, top) or s.emoji.open) return;
    if (s.linger) |g| if (now >= g.until) {
        s.linger = null;
        invalidate(top);
    };
    if (s.flash) |f| if (now >= f.until) {
        s.flash = null;
        invalidate(top);
    };
    const p = &(s.press orelse return);
    var buf: [max_keys]KeyBox = undefined;
    const list = keys(app, top.geom.w, top.geom.h, &buf);
    if (p.key >= list.len) return;
    const held = now - p.down_us;
    switch (list[p.key].key) {
        .space => if (!p.cursor and held >= cursor_us) {
            p.cursor = true;
            p.cx = p.x;
            p.cy = p.y;
            invalidate(top);
        },
        .backspace => if (held >= repeat_us) {
            const win = app.winOf(top).?;
            // A character each 100 ms from 500 ms to 1 s, then a word
            // each 250 ms.
            const chars: u32 = @intCast(@min(@divTrunc(@min(held, word_us) - repeat_us, repeat_step_us) + 1, @divTrunc(word_us - repeat_us, repeat_step_us)));
            const words: u32 = if (held >= word_us) @intCast(@divTrunc(held - word_us, word_step_us) + 1) else 0;
            while (p.chars < chars) : (p.chars += 1) {
                deleteBack(app, win, 1);
                sent(app, "backspace");
                if (s.press == null) return;
            }
            while (p.words < words) : (p.words += 1) {
                deleteBack(app, win, lastWord(beforeCursor(app)));
                sent(app, "backspace");
                if (s.press == null) return;
            }
            invalidate(top);
        },
        else => {},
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
fn variantAt(key: geom.Rect, vs: []const u8, sp: Span, x: f32, y: f32) ?usize {
    var it = std.mem.tokenizeScalar(u8, vs, ' ');
    var count: usize = 0;
    while (it.next()) |_| count += 1;
    const py: i32 = @intFromFloat(@floor(std.math.clamp(y, -1e6, 1e6)));
    if (py >= key.y + key.h) return null;
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const b = variantBox(key, count, i, sp.x0, sp.w);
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
    const sp = kbSpan(app, top.geom.w);
    const bar: geom.Rect = .{ .x = sp.x0, .y = top.geom.h - lh, .w = sp.w, .h = lh };
    var bar_st = st;
    bar_st.background = mix(bg, fg, 40);
    bar_st.radius = .{ 0, 0, 0, 0 };
    try paint.styledBox(b, bar, &bar_st);
    if (s.reading_n > 0 and hasReading(current(app))) {
        var cb: [256]u8 = undefined;
        var cl: [max_cands]Cand = undefined;
        var cst = st;
        cst.font.size = 22;
        for (cands(app, top.geom.w, top.geom.h, &cb, &cl)) |c| try paint.label(top, b, c.r, c.text, &cst, .center, .center);
    } else if (s.strip) try paintStrip(app, top, b, bar, &st);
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
        const moving = down and s.press.?.cursor;
        const text = switch (k.key) {
            // Caps lock has its own mark.
            .shift => if (s.caps) "\u{21ea}" else label(l, k.key),
            // The space bar that moves the cursor shows the arrows.
            .space => if (moving) "\u{2190} \u{2192}" else "",
            .symbols => if (f == .@"tablet-landscape") "?123" else "123",
            else => label(l, k.key),
        };
        try paint.label(top, b, k.r, text, &st, .center, .left);
    }
    const now = nowUs(app);
    // The flash of the outline of a sent key.
    if (s.flash) |fl| if (now < fl.until) {
        var ol = st;
        ol.background = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
        ol.background2 = null;
        ol.border_width = .{ 2, 2, 2, 2 };
        ol.border_color = fg;
        try paint.styledBox(b, fl.r, &ol);
        app.anim_more = true;
    };
    // The popup of a released key fades in 150 ms; a press hides it.
    if (s.linger) |g| if (now < g.until and s.press == null) {
        const left: u16 = @intCast(@divTrunc((g.until - now) * 255, linger_us));
        try paintPopup(top, b, g.r, g.text.text(), &st, bg, fg, @intCast(@min(left, 255)));
        app.anim_more = true;
    };
    const p = s.press orelse return;
    app.anim_more = true;
    // The popup of a pressed character, until the variants show.
    if (!p.long) switch (list[p.key].key) {
        .text, .dead => try paintPopup(top, b, popupBox(list[p.key].r, sp.x0, sp.w), popupText(app, list[p.key].key), &st, bg, fg, 255),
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
        const r = variantBox(list[p.key].r, count, i, sp.x0, sp.w);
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

/// A popup at `r` with `text`, with the opacity `alpha` of 255.
fn paintPopup(top: *Widget, b: *scene.Builder, r: geom.Rect, text: []const u8, st: *const Style, bg: geom.Color, fg: geom.Color, alpha: u8) !void {
    var pop = st.*;
    pop.radius = .{ 10, 10, 10, 10 };
    pop.border_width = .{ 1, 1, 1, 1 };
    pop.border_color = mix(bg, fg, 90);
    pop.border_color.a = alpha;
    pop.background.a = alpha;
    pop.color.a = alpha;
    pop.font.size = 24;
    try paint.styledBox(b, r, &pop);
    try paint.label(top, b, r, text, &pop, .center, .left);
}

/// The strip at the top of the layer: the last texts typed, the newest
/// at the right, in large type. A space shows as an open box.
fn paintStrip(app: *App, top: *Widget, b: *scene.Builder, bar: geom.Rect, st: *const Style) !void {
    const s = &app.osk;
    var buf: [strip_max * 16 + 8]u8 = undefined;
    var n: usize = 0;
    for (s.recent[0..s.recent_n]) |*r| {
        const t = if (std.mem.eql(u8, r.text(), " ")) "\u{2423}" else r.text();
        if (n + t.len > buf.len) break;
        @memcpy(buf[n .. n + t.len], t);
        n += t.len;
    }
    var ts = st.*;
    ts.font.size = 22;
    const r: geom.Rect = .{ .x = bar.x + 12, .y = bar.y + 2, .w = bar.w - 24, .h = strip_h - 4 };
    try paint.label(top, b, r, buf[0..n], &ts, .e, .right);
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
        const text = try std.fmt.allocPrint(it.alloc(), "visible {d} language {s} level {s} height {d} form {s} page {s} field {s} width {d}", .{
            @intFromBool(s.visible),                        current(app).name,                       levelName(s),
            if (s.visible) layerHeight(app, tw, th) else 0, @tagName(formOf(app, tw, th)),           @tagName(s.page),
            @tagName(s.field),                              if (s.visible) kbSpan(app, tw).w else 0,
        });
        return .{ .str = text };
    }
    if (eq(u8, sub, "language")) {
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard language ?name?");
        if (argv.len == 3) {
            try setLanguage(app, it, try it.str(argv[2]));
            // A new language ends the syllable or the reading that composes.
            s.hangul = .{};
            s.reading_n = 0;
        }
        return str(it, current(app).name);
    }
    if (eq(u8, sub, "configure")) {
        if (argv.len < 4 or argv.len % 2 != 0) return it.wrongArgs("ztk::keyboard configure ?-mode auto|on|off? ?-languages list? ?-form name? ?-split boolean? ?-strip boolean? ?-haptics boolean? ?-maxwidth pixels? ?-anchor center|left|right? ?-command script?");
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
            } else if (eq(u8, opt, "-strip") or eq(u8, opt, "-haptics")) {
                const v = try it.str(argv[i + 1]);
                const on = @import("../options.zig").parseBool(v) orelse return it.fail("expected boolean value but got \"{s}\"", .{v});
                if (eq(u8, opt, "-strip")) s.strip = on else s.haptics = on;
            } else if (eq(u8, opt, "-maxwidth")) {
                const v = try it.str(argv[i + 1]);
                const n = std.fmt.parseInt(i32, std.mem.trim(u8, v, " "), 10) catch return it.fail("expected integer but got \"{s}\"", .{v});
                if (n < 0) return it.fail("bad maxwidth \"{s}\": must be 0 or more", .{v});
                s.max_width = n;
            } else if (eq(u8, opt, "-anchor")) {
                const v = try it.str(argv[i + 1]);
                s.anchor = std.meta.stringToEnum(Anchor, v) orelse return it.fail("bad anchor \"{s}\": must be center, left, or right", .{v});
            } else if (eq(u8, opt, "-command")) {
                const v = try it.str(argv[i + 1]);
                const copy = if (v.len == 0) null else app.gpa.dupe(u8, v) catch return error.OutOfMemory;
                if (s.command) |c| app.gpa.free(c);
                s.command = copy;
            } else return it.fail("bad option \"{s}\": must be -anchor, -command, -form, -haptics, -languages, -maxwidth, -mode, -split, or -strip", .{opt});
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
        if (argv.len > 3) return it.wrongArgs("ztk::keyboard page ?letters|123|#+=|digits|position?");
        if (argv.len == 3) {
            const v = try it.str(argv[2]);
            setPage(app, std.meta.stringToEnum(Page, v) orelse return it.fail("bad page \"{s}\": must be letters, 123, #+=, digits, or position", .{v}));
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
        const has_popup = !p.long and (k.key == .text or k.key == .dead) and popupText(app, k.key).len > 0;
        const ks = kbSpan(app, top.geom.w);
        const r = popupBox(k.r, ks.x0, ks.w);
        const name = try ztcl.value.newList(it.alloc(), &.{try str(it, keyName(k.key))});
        const text = if (has_popup)
            try std.fmt.allocPrint(it.alloc(), "key {s} name {s} text {s} popup {{{d} {d} {d} {d}}} cursor {d}", .{ @tagName(k.key), try it.str(name), try it.str(try ztcl.value.newList(it.alloc(), &.{try str(it, popupText(app, k.key))})), r.x, r.y, r.w, r.h, @intFromBool(p.cursor) })
        else
            try std.fmt.allocPrint(it.alloc(), "key {s} name {s} text {{}} popup {{}} cursor {d}", .{ @tagName(k.key), try it.str(name), @intFromBool(p.cursor) });
        return .{ .str = text };
    }
    if (eq(u8, sub, "feedback")) {
        // For tests: the popup of a release while it shows, the flash,
        // the texts of the strip, and the letters likely next.
        if (argv.len != 2) return it.wrongArgs("ztk::keyboard feedback");
        const now = nowUs(app);
        var out: std.ArrayListUnmanaged(Value) = .empty;
        const a = it.alloc();
        try out.append(a, try str(it, "linger"));
        if (s.linger) |g| {
            if (now < g.until) try out.append(a, try ztcl.value.newList(a, &.{ try str(it, g.text.text()), try num(it, g.r.x), try num(it, g.r.y), try num(it, g.r.w), try num(it, g.r.h) })) else try out.append(a, Value.empty);
        } else try out.append(a, Value.empty);
        try out.append(a, try str(it, "flash"));
        try out.append(a, try num(it, @intFromBool(if (s.flash) |f| now < f.until else false)));
        var strip: std.ArrayListUnmanaged(Value) = .empty;
        for (s.recent[0..s.recent_n]) |*r| try strip.append(a, try str(it, r.text()));
        try out.append(a, try str(it, "strip"));
        try out.append(a, try ztcl.value.newList(a, strip.items));
        try out.append(a, try str(it, "likely"));
        try out.append(a, try str(it, likelyNow(app)));
        var cv: std.ArrayListUnmanaged(Value) = .empty;
        if (s.win) |wp| if (app.topOfWindow(@ptrCast(@alignCast(@constCast(wp))))) |top| {
            var cb: [256]u8 = undefined;
            var cl: [max_cands]Cand = undefined;
            for (cands(app, top.geom.w, top.geom.h, &cb, &cl)) |c| try cv.append(a, try ztcl.value.newList(a, &.{ try str(it, c.text), try num(it, c.r.x), try num(it, c.r.y), try num(it, c.r.w), try num(it, c.r.h) }));
        };
        try out.append(a, try str(it, "candidates"));
        try out.append(a, try ztcl.value.newList(a, cv.items));
        return ztcl.value.newList(a, out.items);
    }
    if (eq(u8, sub, "hits")) {
        // For tests and pictures: the hit area of each key, grown for a
        // likely letter, as the keys give the boxes.
        const top = (if (app.window) |w| app.topOfWindow(w) else null) orelse return it.fail("no window", .{});
        var buf: [max_keys]KeyBox = undefined;
        const list = keys(app, top.geom.w, top.geom.h, &buf);
        const likely = likelyNow(app);
        var out: std.ArrayListUnmanaged(Value) = .empty;
        for (list) |k| {
            const grown = likely.len > 0 and s.page == .letters and isLikely(k.key, likely);
            const r = if (grown) grownBox(app, top.geom.w, top.geom.h, k.r) else hitBox(app, top.geom.w, top.geom.h, k.r);
            try out.append(it.alloc(), try ztcl.value.newList(it.alloc(), &.{ try str(it, keyName(k.key)), try num(it, r.x), try num(it, r.y), try num(it, r.w), try num(it, r.h), try num(it, @intFromBool(grown)) }));
        }
        return ztcl.value.newList(it.alloc(), out.items);
    }
    if (eq(u8, sub, "field")) {
        if (argv.len != 3 and argv.len != 5) return it.wrongArgs("ztk::keyboard field pathName ?-inputtype type?");
        const path = try it.str(argv[2]);
        const w = app.find(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
        if (argv.len == 5) {
            if (!eq(u8, try it.str(argv[3]), "-inputtype")) return it.fail("bad option \"{s}\": must be -inputtype", .{try it.str(argv[3])});
            const v = try it.str(argv[4]);
            const kind = std.meta.stringToEnum(Field, v) orelse return it.fail("bad input type \"{s}\": must be text, number, email, url, or position", .{v});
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
                const ks = kbSpan(app, top.geom.w);
                const r = variantBox(list[p.key].r, cnt, n, ks.x0, ks.w);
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
