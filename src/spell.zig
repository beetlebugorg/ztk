//! Spell check of the text widgets (ztk#1080): the misspelled words of each
//! line, from the spell check of the platform, and their wavy underline.
//!
//! A widget with `-spellcheck 1` keeps a `State`. Its cache holds the
//! misspelled words of each line by a hash of the text of the line, so the
//! platform checks each text of a line once, whatever the count of paints. A line
//! that is not in the cache waits until the edits pause for `pause_us`:
//! a key does not wait for a check, and the line under the insert cursor
//! gets its underline once the typing stops. A change of the option or of
//! the language clears the cache.
//!
//! `-autocorrect 1` replaces a word that a separator ends with the
//! correction of the platform (`correction`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const options = @import("options.zig");
const geom = @import("base/geom.zig");
const scene = @import("scene.zig");
const path = @import("path.zig");
const paint = @import("paint.zig");
const plat = @import("platform/platform.zig");
const widget = @import("widget.zig");
const ztcl = @import("ztcl");
const Widget = widget.Widget;
const Value = ztcl.Value;

pub const Range = plat.SpellRange;

/// The pause after an edit before a check, in microseconds.
pub const pause_us: i64 = 300_000;
/// The most lines in the cache. A larger cache starts again empty.
const max_lines = 1024;
/// A longer line gets no check, as a line of a log or of data.
const max_line_bytes = 16 << 10;

/// The count of the words that the user added or ignored. A cache of
/// another count starts again, so each widget drops the underline of
/// such a word.
var generation: u32 = 0;

pub const State = struct {
    w: *Widget,
    /// The misspelled words of a line, by the hash of its text.
    cache: std.AutoHashMapUnmanaged(u64, []Range) = .empty,
    /// The time of the last edit, on the clock of the loop.
    edited_us: i64 = 0,
    timer: ?u64 = null,
    /// The hash of the language that the cache is for.
    lang: u64 = 0,
    /// The `generation` of the cache.
    gen: u32 = 0,

    pub fn deinit(s: *State) void {
        const w = s.w;
        s.clear(w.app.gpa);
        s.cache.deinit(w.app.gpa);
        if (s.timer) |id| _ = w.app.loop.cancel(id);
        s.timer = null;
    }

    pub fn clear(s: *State, gpa: std.mem.Allocator) void {
        var it = s.cache.valueIterator();
        while (it.next()) |v| gpa.free(v.*);
        s.cache.clearRetainingCapacity();
    }

    /// Notes an edit: the lines that changed wait for the pause.
    pub fn edited(s: *State) void {
        const clock = s.w.app.loop.clock;
        s.edited_us = clock.now(clock.ctx);
    }

    /// The misspelled words of `line`, or null while the line waits for
    /// the pause after an edit; a timer then paints the widget again.
    /// `lang` is a language tag, empty for the language of the user.
    pub fn ranges(s: *State, lang: []const u8, line: []const u8) ?[]const Range {
        const w = s.w;
        const gpa = w.app.gpa;
        if (line.len > max_line_bytes) return &.{};
        const lh = std.hash.Wyhash.hash(0, lang);
        if (lh != s.lang or s.gen != generation) {
            s.clear(gpa);
            s.lang = lh;
            s.gen = generation;
        }
        const key = std.hash.Wyhash.hash(1, line);
        if (s.cache.get(key)) |r| return r;
        const clock = w.app.loop.clock;
        const now = clock.now(clock.ctx);
        const due = s.edited_us +| pause_us;
        if (now < due) {
            s.arm(due - now);
            return null;
        }
        var out: std.ArrayListUnmanaged(Range) = .empty;
        w.app.platform.spellCheck(lang, line, &out);
        const owned = out.toOwnedSlice(gpa) catch {
            out.deinit(gpa);
            return null;
        };
        if (s.cache.count() >= max_lines) s.clear(gpa);
        s.cache.put(gpa, key, owned) catch {
            gpa.free(owned);
            return null;
        };
        return owned;
    }

    fn arm(s: *State, delay_us: i64) void {
        if (s.timer != null) return;
        s.timer = s.w.app.loop.addNativeWeak(delay_us, fire, s) catch null;
    }

    fn fire(ctx: ?*anyopaque) void {
        const s: *State = @ptrCast(@alignCast(ctx.?));
        s.timer = null;
        if (s.w.alive()) s.w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
    }
};

/// True when a widget gets spell check: the option is on, the widget
/// accepts typed text, and the platform has a spell check.
pub fn wanted(w: *const Widget, on: bool) bool {
    return on and !w.state.disabled and !w.state.readonly and w.app.platform.hasSpellCheck();
}

/// Turns the spell check of a widget on or off, in the slot of its data:
/// a change clears the cache.
pub fn set(w: *Widget, slot: *?*State, on: bool) void {
    const gpa = w.app.gpa;
    if (on) {
        if (slot.* == null) {
            const s = gpa.create(State) catch return;
            s.* = .{ .w = w };
            slot.* = s;
        }
        return;
    }
    if (slot.*) |s| {
        s.deinit();
        gpa.destroy(s);
        slot.* = null;
    }
}

/// The wavy underline of a misspelled word from `x0` to `x1` (logical
/// pixels), with its top at `y`: a zigzag 1 pixel wide with a period of
/// 4 pixels and a height of 2, as the red wavy line of WinUI.
pub fn underline(b: *scene.Builder, gpa: std.mem.Allocator, x0: i32, x1: i32, y: i32, color: geom.Color) !void {
    if (x1 <= x0) return;
    var pts: std.ArrayListUnmanaged(path.Pt) = .empty;
    defer pts.deinit(gpa);
    const top: f32 = @as(f32, @floatFromInt(y)) + 0.5;
    var x: f32 = @floatFromInt(x0);
    const end: f32 = @floatFromInt(x1);
    var up = false;
    while (x < end) : (x += 2) {
        try pts.append(gpa, .{ .x = x, .y = if (up) top else top + 2 });
        up = !up;
    }
    try pts.append(gpa, .{ .x = end, .y = if (up) top else top + 2 });
    var sh: path.Shape = .{};
    defer sh.deinit(gpa);
    try sh.stroke(gpa, pts.items, 1, false);
    try paint.fillShape(b, &sh, color, 1);
}

/// The text of an option of a widget, or empty when its class has none.
fn optionText(w: *const Widget, name: []const u8) []const u8 {
    for (w.class.specs, 0..) |sp, i| if (std.mem.eql(u8, sp.name, name)) return w.opts[i].text;
    return "";
}

/// The language of the spell check of a widget: `-spelllanguage`, empty
/// for the language of the user.
pub fn language(w: *const Widget) []const u8 {
    return optionText(w, "-spelllanguage");
}

/// True when the spell check of a widget is on: `-spellcheck 1`, no
/// `-show` (a password), and `wanted`.
pub fn active(w: *const Widget) bool {
    if (optionText(w, "-show").len > 0) return false;
    for (w.class.specs, 0..) |sp, i| if (std.mem.eql(u8, sp.name, "-spellcheck")) {
        const v = w.opts[i].value;
        return wanted(w, v == .boolean and v.boolean);
    };
    return false;
}

/// True when `s` is one word separator that ends a word: a space, or
/// one of `.,;:!?`.
pub fn isSeparator(s: []const u8) bool {
    return s.len == 1 and std.mem.indexOfScalar(u8, " .,;:!?", s[0]) != null;
}

/// The word that ends `before`: the last bytes that are no space and no
/// separator. Empty when `before` ends with one of them.
pub fn wordBefore(before: []const u8) []const u8 {
    var i = before.len;
    while (i > 0 and !std.ascii.isWhitespace(before[i - 1]) and std.mem.indexOfScalar(u8, ".,;:!?", before[i - 1]) == null) i -= 1;
    return before[i..];
}

/// The correction of the platform for `word`, with `-autocorrect 1` and
/// no `-show`. Null when there is none, or when it equals `word`.
pub fn correction(w: *Widget, word: []const u8, gpa: std.mem.Allocator) ?[]u8 {
    if (word.len == 0 or optionText(w, "-show").len > 0) return null;
    const on = for (w.class.specs, 0..) |sp, i| {
        if (std.mem.eql(u8, sp.name, "-autocorrect")) break w.opts[i].value == .boolean and w.opts[i].value.boolean;
    } else false;
    if (!on) return null;
    const fixed = w.app.platform.spellCorrect(language(w), word, gpa) orelse return null;
    if (std.mem.eql(u8, fixed, word) or fixed.len == 0) {
        gpa.free(fixed);
        return null;
    }
    return fixed;
}

/// The character offsets of the byte range `r` of `text`.
fn charRange(text: []const u8, r: Range) [2]usize {
    const a = @min(@as(usize, r.start), text.len);
    const b = @min(a + r.len, text.len);
    const ca = std.unicode.utf8CountCodepoints(text[0..a]) catch a;
    const cb = ca + (std.unicode.utf8CountCodepoints(text[a..b]) catch b - a);
    return .{ ca, cb };
}

pub fn register(it: *ztcl.Interp) !void {
    try it.register("ztk::priv::spell", cmdSpell);
}

const usage = "::ztk::priv::spell word window text char | suggest window word | learn window word add|ignore";

/// The spell check for the menu of a text field:
/// - `word W TEXT CHAR`: the first and the last character (exclusive) of
///   the misspelled word of TEXT at the character CHAR, its end included,
///   or an empty list. Empty when the spell check of W is off.
/// - `suggest W WORD`: the suggestions for WORD, at most 5.
/// - `learn W WORD add|ignore`: adds WORD to the dictionary of the user,
///   or ignores it until the end of the session.
fn cmdSpell(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len < 4) return it.wrongArgs(usage);
    const app = @import("app.zig").App.of(it);
    const sub = try it.str(argv[1]);
    const name = try it.str(argv[2]);
    const w = app.lookup(name) orelse return @import("options.zig").badWindow(it, name);
    const a = it.alloc();
    const eql = std.mem.eql;
    if (eql(u8, sub, "word")) {
        if (argv.len != 5) return it.wrongArgs("::ztk::priv::spell word window text char");
        if (!active(w)) return Value.empty;
        const text = try it.str(argv[3]);
        const at: usize = @intCast(@max(try it.int(argv[4]), 0));
        var out: std.ArrayListUnmanaged(Range) = .empty;
        defer out.deinit(app.gpa);
        app.platform.spellCheck(language(w), text, &out);
        for (out.items) |r| {
            const cr = charRange(text, r);
            if (at >= cr[0] and at <= cr[1]) {
                const items = try a.alloc(Value, 2);
                items[0] = .{ .int = @intCast(cr[0]) };
                items[1] = .{ .int = @intCast(cr[1]) };
                return ztcl.value.newList(a, items);
            }
        }
        return Value.empty;
    }
    if (eql(u8, sub, "suggest")) {
        if (argv.len != 4) return it.wrongArgs("::ztk::priv::spell suggest window word");
        const list = app.platform.spellSuggest(language(w), try it.str(argv[3]), app.gpa);
        defer {
            for (list) |x| app.gpa.free(x);
            app.gpa.free(list);
        }
        const items = try a.alloc(Value, list.len);
        for (list, items) |x, *v| v.* = .{ .str = try a.dupe(u8, x) };
        return ztcl.value.newList(a, items);
    }
    if (eql(u8, sub, "learn")) {
        if (argv.len != 5) return it.wrongArgs("::ztk::priv::spell learn window word add|ignore");
        const how = try it.str(argv[4]);
        if (!eql(u8, how, "add") and !eql(u8, how, "ignore")) return it.fail("bad mode \"{s}\": must be add or ignore", .{how});
        app.platform.spellLearn(language(w), try it.str(argv[3]), eql(u8, how, "add"));
        generation +%= 1;
        w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
        return Value.empty;
    }
    return options.failCode(it, "TCL LOOKUP INDEX option", sub, "bad option \"{s}\": must be word, suggest, or learn", .{sub});
}
