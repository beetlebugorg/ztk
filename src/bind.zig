//! Event patterns, the binding table, and the commands `bind` and
//! `bindtags`. A pattern is one event: a type, the modifiers that it
//! needs, a click count, and a detail (a button or a key symbol). A
//! sequence such as `<Control-x><Control-s>` is the pattern of its last
//! event with the patterns of the earlier events as its prefix. The
//! table keeps the scripts of each tag in the order that they were made.
//! `match` picks the most specific pattern that fits an event: a longer
//! sequence first, then a detail, then a higher count, then more
//! modifiers, then a physical pattern before a virtual one, and the
//! newest pattern for equal rank.
//!
//! `History` has the last 32 events that `deliver` got. A sequence fits
//! when its last pattern fits the event and a walk back through the
//! history finds an event for each pattern of the prefix, as in wish
//! 8.6.16. The walk skips an event of another type and the press of a
//! modifier key. It stops with no match at an event of another widget,
//! at a button event for a key pattern or a key event for a button
//! pattern, and at an event of the type of the pattern that does not
//! fit it. A sequence does not fit when the event before its first
//! event also fits its first pattern.
//! `substitute` fills the `%` fields. `deliver` runs the scripts of the
//! tags of a widget in order, and a script can stop the later tags with
//! `break`. A script with no `%` field gets its compiled script from the
//! text cache of the interpreter at each run, so it compiles once while
//! the cache has it.
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const debug = @import("debug.zig");
const options = @import("options.zig");
const event = @import("base/event.zig");
const keysym = @import("base/keysym.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

pub const EventType = enum(u8) {
    key_press = 2,
    key_release = 3,
    button_press = 4,
    button_release = 5,
    motion = 6,
    enter = 7,
    leave = 8,
    focus_in = 9,
    focus_out = 10,
    expose = 12,
    visibility = 15,
    create = 16,
    destroy = 17,
    unmap = 18,
    map = 19,
    map_request = 20,
    reparent = 21,
    configure = 22,
    configure_request = 23,
    gravity = 24,
    resize_request = 25,
    circulate = 26,
    property = 28,
    colormap = 32,
    virtual = 35,
    activate = 36,
    deactivate = 37,
    mouse_wheel = 38,
    /// `<TouchpadScroll>` of Tk 9.0: the number of Tk.
    touchpad_scroll = 39,
};

/// The words of a pattern for the modifier Mod1, which Tk keeps apart:
/// `<Meta-a>`, `<Alt-a>`, and `<Mod1-a>` are three bindings. Extended
/// is a flag of Windows.
pub const Names = packed struct(u8) {
    meta: bool = false,
    alt: bool = false,
    mod1: bool = false,
    extended: bool = false,
    _pad: u4 = 0,
};

pub const Pattern = struct {
    type: EventType,
    /// The modifiers that the pattern needs.
    mods: event.Mods = .{},
    /// The names of Mod1 that the pattern shows, and Extended.
    names: Names = .{},
    /// 2 for Double, 3 for Triple, 4 for Quadruple.
    count: u8 = 1,
    /// A button number or a key symbol. 0 is any.
    detail: u32 = 0,
    /// The name of a virtual event.
    virtual: []const u8 = "",
    /// The patterns of the earlier events of a sequence, the first event
    /// first. A pattern of the prefix has no prefix.
    prefix: []const Pattern = &.{},

    fn eql(a: Pattern, b: Pattern) bool {
        if (a.prefix.len != b.prefix.len) return false;
        for (a.prefix, b.prefix) |x, y| if (!x.eql(y)) return false;
        return a.type == b.type and @as(u16, @bitCast(a.mods)) == @as(u16, @bitCast(b.mods)) and
            @as(u8, @bitCast(a.names)) == @as(u8, @bitCast(b.names)) and
            a.count == b.count and a.detail == b.detail and std.mem.eql(u8, a.virtual, b.virtual);
    }

    /// A copy with its own name and prefix.
    pub fn dupe(p: Pattern, gpa: std.mem.Allocator) !Pattern {
        var out = p;
        out.virtual = if (p.virtual.len > 0) try gpa.dupe(u8, p.virtual) else "";
        errdefer if (out.virtual.len > 0) gpa.free(out.virtual);
        out.prefix = if (p.prefix.len > 0) try gpa.dupe(Pattern, p.prefix) else &.{};
        return out;
    }

    /// Frees the name and the prefix of a copy of `dupe`.
    pub fn free(p: Pattern, gpa: std.mem.Allocator) void {
        if (p.virtual.len > 0) gpa.free(p.virtual);
        if (p.prefix.len > 0) gpa.free(p.prefix);
    }
};

/// One event of the history: the fields that a pattern checks.
const Past = struct {
    type: EventType,
    detail: u32,
    mods: event.Mods,
    count: u8,
    widget: *const Widget,
};

/// The last events that `deliver` got, for the sequences.
pub const History = struct {
    ring: [32]Past = undefined,
    /// The count of all events. Event `i` is in `ring[i % 32]`.
    n: u64 = 0,
    /// The number of the event that `deliver` handles now, or null
    /// outside `deliver`.
    cur: ?u64 = null,

    fn push(h: *History, ev: *const WidgetEvent) u64 {
        h.ring[@intCast(h.n % h.ring.len)] = .{ .type = ev.type, .detail = detailOf(ev), .mods = ev.mods, .count = ev.count, .widget = ev.widget };
        h.n += 1;
        return h.n - 1;
    }

    /// The event before event `i`, or null when the ring does not have it.
    fn before(h: *const History, i: u64) ?struct { u64, Past } {
        if (i == 0 or h.n - (i - 1) > h.ring.len) return null;
        return .{ i - 1, h.ring[@intCast((i - 1) % h.ring.len)] };
    }
};

fn detailOf(ev: *const WidgetEvent) u32 {
    return if (isButtonType(ev.type)) ev.button else if (isKeyType(ev.type)) ev.keysym else 0;
}

/// A modifier key: Shift_L to Hyper_R.
fn isModifierKey(sym: u32) bool {
    return sym >= 0xffe1 and sym <= 0xffee;
}

const Step = enum { fit, skip, stop };

/// Compares an event of the history with a pattern of a prefix.
fn step(p: Pattern, r: Past, w: *const Widget) Step {
    if (r.widget != w) return .stop;
    if (r.type != p.type) {
        if (isKeyType(p.type) and isButtonType(r.type)) return .stop;
        if (isButtonType(p.type) and isKeyType(r.type)) return .stop;
        return .skip;
    }
    const need: u16 = @bitCast(p.mods);
    const got: u16 = @bitCast(r.mods);
    if (p.names.extended) return .stop;
    if ((p.detail == 0 or p.detail == r.detail) and need & got == need and (p.count <= 1 or r.count >= p.count)) return .fit;
    if (r.type == .key_press and isModifierKey(r.detail)) return .skip;
    return .stop;
}

/// True when the events before the event `ev` fit the prefix.
fn prefixFits(prefix: []const Pattern, ev: *const WidgetEvent) bool {
    const h = &ev.widget.app.history;
    var i = h.cur orelse h.n;
    var k = prefix.len;
    while (k > 0) {
        const b = h.before(i) orelse return false;
        i = b[0];
        switch (step(prefix[k - 1], b[1], ev.widget)) {
            .fit => k -= 1,
            .skip => {},
            .stop => return false,
        }
    }
    // The event before the sequence must not fit the first pattern.
    while (h.before(i)) |b| {
        i = b[0];
        switch (step(prefix[0], b[1], ev.widget)) {
            .fit => return false,
            .skip => {},
            .stop => break,
        }
    }
    return true;
}

/// One event for a widget, with the data of the `%` fields.
pub const WidgetEvent = struct {
    type: EventType,
    widget: *Widget,
    x: i32 = 0,
    y: i32 = 0,
    root_x: i32 = -1,
    root_y: i32 = -1,
    button: u8 = 0,
    keysym: u32 = 0,
    keycode: u32 = 0,
    text: []const u8 = "",
    mods: event.Mods = .{},
    time_ms: u32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    /// The click count.
    count: u8 = 1,
    serial: u32 = 0,
    virtual: []const u8 = "",
    data: []const u8 = "",
    /// The wheel delta of `%D`: 120 for one step up, and a fraction of it
    /// for a touchpad or a wheel with fine steps.
    delta: f32 = 0,
    /// The `%D` of `<TouchpadScroll>`, as Tk 9 packs it: the pixels across
    /// in the high 16 bits and the pixels down in the low 16 bits, each
    /// positive toward the start of the view (`tk::PreciseScrollDeltas`).
    touch: i32 = 0,
    /// The fields of an X event that only `%` reads, as `event generate`
    /// sets them: an index of `notify_details`, `notify_modes`, `places`,
    /// and `visibilities`, the flags, the border width, and the count of
    /// an Expose event.
    notify_detail: u8 = 0,
    notify_mode: u8 = 0,
    place: u8 = 0,
    visibility: u8 = 0,
    focus: bool = false,
    override: bool = false,
    send_event: bool = false,
    border: i32 = 0,
    expose_count: i32 = 0,
    /// The window ids of `%a`, `%R`, and `%S`.
    above: u32 = 0,
    root: u32 = 0,
    subwindow: u32 = 0,
};

/// The values of `%d` of a crossing or focus event, of `%m`, of `%p`,
/// and of `%s` of a Visibility event, in the order of X.
pub const notify_details = [_][]const u8{ "NotifyAncestor", "NotifyVirtual", "NotifyInferior", "NotifyNonlinear", "NotifyNonlinearVirtual", "NotifyPointer", "NotifyPointerRoot", "NotifyDetailNone" };
pub const notify_modes = [_][]const u8{ "NotifyNormal", "NotifyGrab", "NotifyUngrab", "NotifyWhileGrabbed" };
pub const places = [_][]const u8{ "PlaceOnTop", "PlaceOnBottom" };
pub const visibilities = [_][]const u8{ "VisibilityUnobscured", "VisibilityPartiallyObscured", "VisibilityFullyObscured" };

/// The `%D` of `<TouchpadScroll>` for deltas in pixels.
pub fn packTouch(dx: i32, dy: i32) i32 {
    const x = std.math.clamp(dx, -0x8000, 0x7fff);
    const y = std.math.clamp(dy, -0x8000, 0x7fff);
    return @bitCast((@as(u32, @bitCast(x)) << 16) | (@as(u32, @bitCast(y)) & 0xffff));
}

// ---- Parsing ----

/// A modifier word of a pattern: the modifiers that it needs, the name
/// that it shows, and the count of a click.
const ModName = struct { name: []const u8, mods: event.Mods = .{}, names: Names = .{}, count: u8 = 0 };

const mod_names = [_]ModName{
    .{ .name = "Control", .mods = .{ .control = true } },
    .{ .name = "Shift", .mods = .{ .shift = true } },
    .{ .name = "Lock", .mods = .{ .lock = true } },
    // Meta, Alt, and Mod1 are three names in a pattern, as in Tk, and
    // all three need the modifier Mod1 of an event.
    .{ .name = "Meta", .mods = .{ .mod1 = true }, .names = .{ .meta = true } },
    .{ .name = "M", .mods = .{ .mod1 = true }, .names = .{ .meta = true } },
    .{ .name = "Alt", .mods = .{ .mod1 = true }, .names = .{ .alt = true } },
    .{ .name = "Mod1", .mods = .{ .mod1 = true }, .names = .{ .mod1 = true } },
    .{ .name = "M1", .mods = .{ .mod1 = true }, .names = .{ .mod1 = true } },
    // The names of Tk on macOS: Command is Mod1 and Option is Mod2.
    .{ .name = "Command", .mods = .{ .mod1 = true }, .names = .{ .mod1 = true } },
    .{ .name = "Option", .mods = .{ .mod2 = true } },
    .{ .name = "Mod2", .mods = .{ .mod2 = true } },
    .{ .name = "M2", .mods = .{ .mod2 = true } },
    .{ .name = "Mod3", .mods = .{ .mod3 = true } },
    .{ .name = "M3", .mods = .{ .mod3 = true } },
    .{ .name = "Mod4", .mods = .{ .mod4 = true } },
    .{ .name = "M4", .mods = .{ .mod4 = true } },
    .{ .name = "Mod5", .mods = .{ .mod5 = true } },
    .{ .name = "M5", .mods = .{ .mod5 = true } },
    // An extended key of Windows. No backend of ztk marks one, so a
    // pattern with Extended never fits.
    .{ .name = "Extended", .names = .{ .extended = true } },
    .{ .name = "Button1", .mods = .{ .button1 = true } },
    .{ .name = "B1", .mods = .{ .button1 = true } },
    .{ .name = "Button2", .mods = .{ .button2 = true } },
    .{ .name = "B2", .mods = .{ .button2 = true } },
    .{ .name = "Button3", .mods = .{ .button3 = true } },
    .{ .name = "B3", .mods = .{ .button3 = true } },
    .{ .name = "Button4", .mods = .{ .button4 = true } },
    .{ .name = "B4", .mods = .{ .button4 = true } },
    .{ .name = "Button5", .mods = .{ .button5 = true } },
    .{ .name = "B5", .mods = .{ .button5 = true } },
    .{ .name = "Double", .count = 2 },
    .{ .name = "Triple", .count = 3 },
    .{ .name = "Quadruple", .count = 4 },
    .{ .name = "Any" },
};

/// A type word of a pattern. `t` is null for CirculateRequest, a name
/// of Tk with no event: the pattern then needs a detail.
const TypeName = struct { name: []const u8, t: ?EventType };
const type_names = [_]TypeName{
    .{ .name = "ButtonPress", .t = .button_press },
    .{ .name = "Button", .t = .button_press },
    .{ .name = "ButtonRelease", .t = .button_release },
    .{ .name = "Motion", .t = .motion },
    .{ .name = "Enter", .t = .enter },
    .{ .name = "Leave", .t = .leave },
    .{ .name = "KeyPress", .t = .key_press },
    .{ .name = "Key", .t = .key_press },
    .{ .name = "KeyRelease", .t = .key_release },
    .{ .name = "FocusIn", .t = .focus_in },
    .{ .name = "FocusOut", .t = .focus_out },
    .{ .name = "Configure", .t = .configure },
    // The requests of a window manager of X11. They never come.
    .{ .name = "ConfigureRequest", .t = .configure_request },
    .{ .name = "MapRequest", .t = .map_request },
    .{ .name = "ResizeRequest", .t = .resize_request },
    .{ .name = "CirculateRequest", .t = null },
    .{ .name = "Destroy", .t = .destroy },
    .{ .name = "Map", .t = .map },
    .{ .name = "Unmap", .t = .unmap },
    .{ .name = "MouseWheel", .t = .mouse_wheel },
    // Event types of X11 that ztk accepts in a pattern. Visibility comes
    // after Map; the others never come.
    .{ .name = "Visibility", .t = .visibility },
    .{ .name = "Expose", .t = .expose },
    .{ .name = "Create", .t = .create },
    .{ .name = "Reparent", .t = .reparent },
    .{ .name = "Gravity", .t = .gravity },
    .{ .name = "Circulate", .t = .circulate },
    .{ .name = "Property", .t = .property },
    .{ .name = "Colormap", .t = .colormap },
    .{ .name = "Activate", .t = .activate },
    // The scroll of a touchpad in pixels, of Tk 9.0. ztk gives each
    // scroll as MouseWheel, so this event never comes. A script of Tk 9
    // binds both (gitk does), and the bind must not fail.
    .{ .name = "TouchpadScroll", .t = .touchpad_scroll },
    .{ .name = "Deactivate", .t = .deactivate },
};

fn findMod(name: []const u8) ?ModName {
    for (mod_names) |m| if (std.mem.eql(u8, m.name, name)) return m;
    return null;
}

fn findType(name: []const u8) ?TypeName {
    for (type_names) |t| if (std.mem.eql(u8, t.name, name)) return t;
    return null;
}

fn isKeyType(t: EventType) bool {
    return t == .key_press or t == .key_release;
}

fn isButtonType(t: EventType) bool {
    return t == .button_press or t == .button_release;
}

/// Parses an event pattern: "<Control-Button-1>", "<<Copy>>", "a", or
/// a sequence of patterns: "<Control-x><Control-s>", "a b". The name and
/// the prefix of the result are in the arena of the interpreter.
///
/// The rules and the messages are those of wish 8.6.16. White space
/// between two patterns is skipped. A character outside "<>" is a key
/// press, and only a printable ASCII character is valid. In "<...>" the
/// words are split at "-" and white space: first the modifiers, then
/// the type, then the detail. The last word is never a modifier, so
/// "<Control-M>" is the key M. A virtual event "<<name>>" must be alone.
pub fn parsePattern(it: *ztcl.Interp, text: []const u8) ztcl.Error!Pattern {
    var list: std.ArrayListUnmanaged(Pattern) = .empty;
    const a = it.alloc();
    var virtual = false;
    var i: usize = 0;
    while (true) {
        while (i < text.len and isSpace(text[i])) i += 1;
        if (i == text.len) break;
        if (std.mem.startsWith(u8, text[i..], "<<")) {
            const start = i + 2;
            const close = std.mem.indexOfScalarPos(u8, text, start, '>') orelse text.len;
            if (close + 1 >= text.len or text[close + 1] != '>')
                return options.failCode(it, "TK EVENT MALFORMED", null, "missing \">\" in virtual binding", .{});
            if (close == start)
                return options.failCode(it, "TK EVENT MALFORMED", null, "virtual event \"<<>>\" is badly formed", .{});
            try list.append(a, .{ .type = .virtual, .virtual = try a.dupe(u8, text[start..close]) });
            virtual = true;
            i = close + 2;
        } else if (text[i] == '<') {
            try list.append(a, try parseOne(it, text, &i));
        } else {
            const c = text[i];
            if (c < 0x21 or c > 0x7e) return options.failCode(it, "TK EVENT BAD_CHAR", null, "bad ASCII character 0x{x}", .{c});
            try list.append(a, .{ .type = .key_press, .detail = c });
            i += 1;
        }
    }
    if (list.items.len == 0) return options.failCode(it, "TK EVENT NO_EVENTS", null, "no events specified in binding", .{});
    if (virtual and list.items.len > 1)
        return options.failCode(it, "TK EVENT VIRTUAL COMPOSITION", null, "virtual events may not be composed", .{});
    var p = list.items[list.items.len - 1];
    p.prefix = list.items[0 .. list.items.len - 1];
    return p;
}

fn isSpace(c: u8) bool {
    return c == ' ' or (c >= '\t' and c <= '\r');
}

/// The next word of "<...>" at `i.*`: up to "-", ">", white space, or
/// the end.
fn word(text: []const u8, i: *usize) []const u8 {
    const start = i.*;
    while (i.* < text.len and !isSpace(text[i.*]) and text[i.*] != '>' and text[i.*] != '-') i.* += 1;
    return text[start..i.*];
}

fn skipDashes(text: []const u8, i: *usize) void {
    while (i.* < text.len and (text[i.*] == '-' or isSpace(text[i.*]))) i.* += 1;
}

/// Parses the pattern "<...>" at `i.*` and moves `i.*` past it.
fn parseOne(it: *ztcl.Interp, text: []const u8, i: *usize) ztcl.Error!Pattern {
    i.* += 1;
    var p: Pattern = .{ .type = .key_press };
    var w = word(text, i);
    while (i.* >= text.len or text[i.*] != '>') {
        const m = findMod(w) orelse break;
        p.mods = @bitCast(@as(u16, @bitCast(p.mods)) | @as(u16, @bitCast(m.mods)));
        p.names = @bitCast(@as(u8, @bitCast(p.names)) | @as(u8, @bitCast(m.names)));
        if (m.count != 0) p.count = m.count;
        skipDashes(text, i);
        w = word(text, i);
    }
    var typed: ?EventType = null;
    if (findType(w)) |t| {
        // CirculateRequest is a name of Tk with no event.
        typed = t.t;
        skipDashes(text, i);
        w = word(text, i);
    }
    if (w.len > 0) {
        const button_digit = w.len == 1 and w[0] >= '1' and w[0] <= '5';
        if (typed != null and isButtonType(typed.?)) {
            if (!button_digit) return options.failCode(it, "TK EVENT BUTTON", null, "bad button number \"{s}\"", .{w});
            p.detail = w[0] - '0';
        } else if (button_digit and (typed == null or !isKeyType(typed.?))) {
            if (typed != null) return options.failCode(it, "TK EVENT NON_BUTTON", null, "specified button \"{s}\" for non-button event", .{w});
            typed = .button_press;
            p.detail = w[0] - '0';
        } else {
            if (typed != null and !isKeyType(typed.?))
                return options.failCode(it, "TK EVENT NON_KEY", null, "specified keysym \"{s}\" for non-key event", .{w});
            p.detail = keysymOf(w) orelse return options.failCode(it, "TK EVENT KEYSYM", null, "bad event type or keysym \"{s}\"", .{w});
            if (typed == null) typed = .key_press;
        }
    }
    p.type = typed orelse return options.failCode(it, "TK EVENT UNMODIFIABLE", null, "no event type or button # or keysym", .{});
    skipDashes(text, i);
    if (i.* >= text.len or text[i.*] != '>') {
        if (std.mem.indexOfScalarPos(u8, text, i.*, '>') != null)
            return options.failCode(it, "TK EVENT PAST_DETAIL", null, "extra characters after detail in binding", .{});
        return options.failCode(it, "TK EVENT MALFORMED", null, "missing \">\" in binding", .{});
    }
    i.* += 1;
    return p;
}

/// The key symbol of a word: a name of the table, "0x" and a number in
/// lowercase hex, or "U" and the hex code point of a character, the
/// forms of X11. "U" and a Latin-1 character is the character, and a
/// control character has no key symbol.
fn keysymOf(name: []const u8) ?u32 {
    if (keysym.fromName(name)) |s| return s;
    if (std.mem.startsWith(u8, name, "0x") and name.len > 2) {
        const v = std.fmt.parseInt(u32, name[2..], 16) catch return null;
        return if (v == 0) null else v;
    }
    if (name.len > 1 and name[0] == 'U' and std.ascii.isHex(name[1])) {
        const v = std.fmt.parseInt(u32, name[1..], 16) catch return null;
        if (v < 0x20 or (v > 0x7e and v < 0xa0) or v > 0x10ffff) return null;
        return if (v < 0x100) v else 0x0100_0000 + v;
    }
    return null;
}

/// The name of a key symbol in a pattern, or null for one with no name.
fn keysymName(sym: u32, buf: []u8) ?[]const u8 {
    if (keysym.toName(sym)) |n| return n;
    if (sym >= 0x0100_0100 and sym <= 0x0110_ffff)
        return std.fmt.bufPrint(buf, "U{X:0>4}", .{sym - 0x0100_0000}) catch null;
    return null;
}

/// The canonical text of a pattern, as `bind tag` lists it.
pub fn formatPattern(p: Pattern, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    writePattern(&w, p) catch return buf[0..0];
    return w.buffered();
}

fn writePattern(w: *std.Io.Writer, p: Pattern) !void {
    for (p.prefix) |q| try writePattern(w, q);
    if (p.type == .virtual) {
        try w.print("<<{s}>>", .{p.virtual});
        return;
    }
    const m = p.mods;
    const n = p.names;
    // A printable ASCII key with no modifier and no count is the
    // character alone, but "<" and the space.
    if (p.type == .key_press and p.count == 1 and @as(u16, @bitCast(m)) == 0 and @as(u8, @bitCast(n)) == 0 and
        p.detail > 0x20 and p.detail < 0x7f and p.detail != '<')
    {
        try w.writeByte(@intCast(p.detail));
        return;
    }
    try w.writeByte('<');
    switch (p.count) {
        2 => try w.writeAll("Double-"),
        3 => try w.writeAll("Triple-"),
        4 => try w.writeAll("Quadruple-"),
        else => {},
    }
    if (m.control) try w.writeAll("Control-");
    if (m.shift) try w.writeAll("Shift-");
    if (m.lock) try w.writeAll("Lock-");
    if (n.meta) try w.writeAll("Meta-");
    if (n.alt) try w.writeAll("Alt-");
    if (n.extended) try w.writeAll("Extended-");
    if (n.mod1 or (m.mod1 and !n.meta and !n.alt)) try w.writeAll("Mod1-");
    if (m.mod2) try w.writeAll("Mod2-");
    if (m.mod3) try w.writeAll("Mod3-");
    if (m.mod4) try w.writeAll("Mod4-");
    if (m.mod5) try w.writeAll("Mod5-");
    if (m.button1) try w.writeAll("B1-");
    if (m.button2) try w.writeAll("B2-");
    if (m.button3) try w.writeAll("B3-");
    if (m.button4) try w.writeAll("B4-");
    if (m.button5) try w.writeAll("B5-");
    const type_text: []const u8 = switch (p.type) {
        .key_press => "Key",
        .key_release => "KeyRelease",
        .button_press => "Button",
        .button_release => "ButtonRelease",
        .motion => "Motion",
        .enter => "Enter",
        .leave => "Leave",
        .focus_in => "FocusIn",
        .focus_out => "FocusOut",
        .destroy => "Destroy",
        .unmap => "Unmap",
        .map => "Map",
        .map_request => "MapRequest",
        .configure => "Configure",
        .configure_request => "ConfigureRequest",
        .resize_request => "ResizeRequest",
        .mouse_wheel => "MouseWheel",
        .virtual => "",
        .visibility => "Visibility",
        .expose => "Expose",
        .create => "Create",
        .reparent => "Reparent",
        .gravity => "Gravity",
        .circulate => "Circulate",
        .property => "Property",
        .colormap => "Colormap",
        .activate => "Activate",
        .touchpad_scroll => "TouchpadScroll",
        .deactivate => "Deactivate",
    };
    try w.writeAll(type_text);
    if (p.detail != 0) {
        if (isButtonType(p.type)) {
            try w.print("-{d}", .{p.detail});
        } else {
            // As in wish, a key symbol with no name shows no detail.
            var nb: [16]u8 = undefined;
            if (keysymName(p.detail, &nb)) |name| try w.print("-{s}", .{name});
        }
    }
    try w.writeByte('>');
}

// ---- The table ----

const Entry = struct {
    pattern: Pattern,
    /// Owned.
    script: []u8,
    has_percent: bool,
};

pub const Table = struct {
    gpa: std.mem.Allocator,
    tags: std.StringHashMapUnmanaged(std.ArrayListUnmanaged(Entry)) = .empty,

    pub fn init(gpa: std.mem.Allocator) Table {
        return .{ .gpa = gpa };
    }

    pub fn deinit(t: *Table) void {
        var it = t.tags.iterator();
        while (it.next()) |e| {
            for (e.value_ptr.items) |*en| freeEntry(t.gpa, en);
            e.value_ptr.deinit(t.gpa);
            t.gpa.free(e.key_ptr.*);
        }
        t.tags.deinit(t.gpa);
    }

    fn freeEntry(gpa: std.mem.Allocator, e: *Entry) void {
        gpa.free(e.script);
        e.pattern.free(gpa);
    }

    /// Sets, appends to ("+script"), or deletes ("") a binding.
    pub fn set(t: *Table, tag: []const u8, p: Pattern, script: []const u8) !void {
        const gpa = t.gpa;
        const append = script.len > 0 and script[0] == '+';
        const body = if (append) script[1..] else script;
        var entries: *std.ArrayListUnmanaged(Entry) = undefined;
        if (t.tags.getPtr(tag)) |l| {
            entries = l;
        } else {
            if (body.len == 0) return;
            const key = try gpa.dupe(u8, tag);
            errdefer gpa.free(key);
            try t.tags.put(gpa, key, .empty);
            entries = t.tags.getPtr(tag).?;
        }
        for (entries.items, 0..) |*e, i| {
            if (!e.pattern.eql(p)) continue;
            if (body.len == 0 and !append) {
                freeEntry(gpa, e);
                _ = entries.orderedRemove(i);
                return;
            }
            const text = if (append) try std.fmt.allocPrint(gpa, "{s}\n{s}", .{ e.script, body }) else try gpa.dupe(u8, body);
            gpa.free(e.script);
            e.script = text;
            e.has_percent = std.mem.indexOfScalar(u8, text, '%') != null;
            return;
        }
        if (body.len == 0) return;
        const copy = try gpa.dupe(u8, body);
        errdefer gpa.free(copy);
        const pat = try p.dupe(gpa);
        errdefer pat.free(gpa);
        try entries.append(gpa, .{ .pattern = pat, .script = copy, .has_percent = std.mem.indexOfScalar(u8, copy, '%') != null });
    }

    pub fn get(t: *const Table, tag: []const u8, p: Pattern) ?[]const u8 {
        const entries = t.tags.get(tag) orelse return null;
        for (entries.items) |e| if (e.pattern.eql(p)) return e.script;
        return null;
    }

    /// The patterns of a tag, newest first. The caller frees the slice.
    pub fn list(t: *const Table, tag: []const u8, gpa: std.mem.Allocator) ![]Pattern {
        const l = t.tags.get(tag) orelse return try gpa.alloc(Pattern, 0);
        const out = try gpa.alloc(Pattern, l.items.len);
        for (l.items, 0..) |e, i| out[l.items.len - 1 - i] = e.pattern;
        return out;
    }

    fn fits(p: Pattern, ev: *const WidgetEvent) bool {
        if (p.type != ev.type or p.names.extended) return false;
        if (p.type == .virtual) return std.mem.eql(u8, p.virtual, ev.virtual);
        if (p.detail != 0) {
            const have: u32 = if (isButtonType(ev.type)) ev.button else if (isKeyType(ev.type)) ev.keysym else 0;
            if (p.detail != have) return false;
        }
        const need: u16 = @bitCast(p.mods);
        const got: u16 = @bitCast(ev.mods);
        if (need & got != need) return false;
        if (p.count > 1 and ev.count < p.count) return false;
        return p.prefix.len == 0 or prefixFits(p.prefix, ev);
    }

    fn virtualRank(p: Pattern, ev: *const WidgetEvent) ?u32 {
        if (p.type != .virtual or ev.type == .virtual) return null;
        const app = ev.widget.app;
        var best: ?u32 = null;
        for (app.virtual_events.items) |d| {
            // As in wish 8.6.16, a sequence of more than one event runs
            // no binding of its virtual event.
            if (d.pattern.prefix.len > 0) continue;
            if (!std.mem.eql(u8, d.name, p.virtual) or !fits(d.pattern, ev)) continue;
            const r = rank(d.pattern) & ~@as(u32, 1);
            if (best == null or r > best.?) best = r;
        }
        return best;
    }

    fn rank(p: Pattern) u32 {
        const mods: u16 = @bitCast(p.mods);
        return (@as(u32, @min(p.prefix.len, 63)) << 20) | (@as(u32, @intFromBool(p.detail != 0)) << 16) | (@as(u32, p.count) << 12) | (@as(u32, @popCount(mods)) << 4) | @as(u32, @intFromBool(p.type != .virtual));
    }

    fn matchEntry(t: *Table, tag: []const u8, ev: *const WidgetEvent) ?*Entry {
        const l = t.tags.getPtr(tag) orelse return null;
        var best: ?*Entry = null;
        var best_rank: u32 = 0;
        for (l.items) |*e| {
            // A binding of a virtual event that `event add` defined matches
            // a physical event of one of its sequences, with the rank of
            // that sequence below a physical binding of equal rank.
            const r = if (fits(e.pattern, ev)) rank(e.pattern) else virtualRank(e.pattern, ev) orelse continue;
            // The newest entry wins a tie, so `>=` and a forward walk.
            if (best == null or r >= best_rank) {
                best = e;
                best_rank = r;
            }
        }
        return best;
    }

    /// The script of the most specific pattern of the tag that matches.
    pub fn match(t: *Table, tag: []const u8, ev: *const WidgetEvent) ?[]const u8 {
        return (t.matchEntry(tag, ev) orelse return null).script;
    }

    /// True when the tag has a binding for a key press or a key release.
    pub fn hasKeyBinding(t: *const Table, tag: []const u8) bool {
        const l = t.tags.get(tag) orelse return false;
        for (l.items) |e| if (isKeyType(e.pattern.type)) return true;
        return false;
    }

    pub fn removeTag(t: *Table, tag: []const u8) void {
        if (t.tags.fetchRemove(tag)) |kv| {
            var l = kv.value;
            for (l.items) |*e| freeEntry(t.gpa, e);
            l.deinit(t.gpa);
            t.gpa.free(kv.key);
        }
    }
};

// ---- Substitution ----

pub fn appendQuoted(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    try ztcl.value.appendElement(a, out, s, true);
}

/// Appends a text for `%`, as Tk quotes it: backslashes before the
/// characters that Tcl reads, and braces only for an empty text and for a
/// text that starts with "#" and needs no other quote.
pub fn appendPercent(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    if (s.len == 0) return out.appendSlice(a, "{}");
    var start: usize = 0;
    if (s[0] == '#') {
        if (!needsQuote(s[1..])) {
            try out.append(a, '{');
            try out.appendSlice(a, s);
            return out.append(a, '}');
        }
        try out.appendSlice(a, "\\#");
        start = 1;
    }
    for (s[start..]) |c| switch (c) {
        ' ', '{', '}', '\\', '$', '[', ']', ';', '"' => {
            try out.append(a, '\\');
            try out.append(a, c);
        },
        '\t' => try out.appendSlice(a, "\\t"),
        '\n' => try out.appendSlice(a, "\\n"),
        '\r' => try out.appendSlice(a, "\\r"),
        11 => try out.appendSlice(a, "\\v"),
        12 => try out.appendSlice(a, "\\f"),
        else => try out.append(a, c),
    };
}

fn needsQuote(s: []const u8) bool {
    for (s) |c| switch (c) {
        ' ', '{', '}', '\\', '$', '[', ']', ';', '"', '\t', '\n', '\r', 11, 12 => return true,
        else => {},
    };
    return false;
}

/// Replaces the `%` fields of a script. `run` is the count of the
/// bindings that ran before for the event, for `%M`. A field that the
/// event has no value for gives "??", and an unknown field gives its
/// letter, as in Tk.
pub fn substitute(gpa: std.mem.Allocator, script: []const u8, ev: *const WidgetEvent, run: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const t = ev.type;
    const is_key = isKeyType(t);
    const is_button = isButtonType(t);
    const wheel = t == .mouse_wheel or t == .touchpad_scroll;
    const crossing = t == .enter or t == .leave;
    const focus = t == .focus_in or t == .focus_out;
    // The events with a pointer: a point on the screen, the state, the
    // time, and the root and child windows.
    const pointer = is_button or is_key or wheel or t == .motion or crossing or t == .virtual;
    const has_xy = pointer or t == .configure or t == .expose or t == .gravity or t == .reparent or t == .create;
    const has_size = t == .configure or t == .expose or t == .create;
    var i: usize = 0;
    while (i < script.len) : (i += 1) {
        const c = script[i];
        if (c != '%' or i + 1 >= script.len) {
            try out.append(gpa, c);
            continue;
        }
        i += 1;
        const f = script[i];
        const unknown = "??";
        switch (f) {
            '%' => try out.append(gpa, '%'),
            '#' => try out.print(gpa, "{d}", .{ev.serial}),
            'a' => if (t == .configure) try out.print(gpa, "0x{x:0>8}", .{ev.above}) else try out.appendSlice(gpa, unknown),
            'b' => if (is_button) try out.print(gpa, "{d}", .{ev.button}) else try out.appendSlice(gpa, unknown),
            'c' => if (t == .expose) try out.print(gpa, "{d}", .{ev.expose_count}) else try out.appendSlice(gpa, unknown),
            'd' => if (crossing or focus) {
                try out.appendSlice(gpa, notify_details[ev.notify_detail]);
            } else if (t == .virtual) try appendPercent(gpa, &out, ev.data) else try out.appendSlice(gpa, unknown),
            'f' => if (crossing) try out.append(gpa, if (ev.focus) '1' else '0') else try out.appendSlice(gpa, unknown),
            'h' => if (has_size) try out.print(gpa, "{d}", .{ev.height}) else try out.appendSlice(gpa, unknown),
            'i' => try out.print(gpa, "0x{x:0>8}", .{ev.widget.windowId()}),
            'k' => if (is_key) try out.print(gpa, "{d}", .{ev.keycode}) else try out.appendSlice(gpa, unknown),
            'm' => if (crossing or focus) try out.appendSlice(gpa, notify_modes[ev.notify_mode]) else try out.appendSlice(gpa, unknown),
            'o' => if (t == .configure or t == .map or t == .reparent or t == .create) try out.append(gpa, if (ev.override) '1' else '0') else try out.appendSlice(gpa, unknown),
            'p' => if (t == .circulate) try out.appendSlice(gpa, places[ev.place]) else try out.appendSlice(gpa, unknown),
            's' => if (pointer) {
                try out.print(gpa, "{d}", .{@as(u16, @bitCast(ev.mods))});
            } else if (t == .visibility) {
                try out.appendSlice(gpa, visibilities[ev.visibility]);
            } else if (t == .property) try out.appendSlice(gpa, "NewValue") else try out.appendSlice(gpa, unknown),
            't' => if (pointer or t == .property) try out.print(gpa, "{d}", .{ev.time_ms}) else try out.appendSlice(gpa, unknown),
            // The value mask of a ConfigureRequest event, which ztk does
            // not have: Tk gives 0.
            'v' => try out.append(gpa, '0'),
            'w' => if (has_size) try out.print(gpa, "{d}", .{ev.width}) else try out.appendSlice(gpa, unknown),
            'x' => if (has_xy) try out.print(gpa, "{d}", .{ev.x}) else try out.appendSlice(gpa, unknown),
            'y' => if (has_xy) try out.print(gpa, "{d}", .{ev.y}) else try out.appendSlice(gpa, unknown),
            'A' => if (is_key) try appendPercent(gpa, &out, ev.text) else try out.appendSlice(gpa, unknown),
            'B' => if (t == .configure or t == .create) try out.print(gpa, "{d}", .{ev.border}) else try out.appendSlice(gpa, unknown),
            // A virtual event gives its data, as in TkDND: the drop events
            // of ztk (`dnd.zig`).
            'D' => if (t == .touchpad_scroll) {
                try out.print(gpa, "{d}", .{ev.touch});
            } else if (wheel) {
                if (ev.delta == @trunc(ev.delta)) try out.print(gpa, "{d}", .{@as(i64, @intFromFloat(ev.delta))}) else try out.print(gpa, "{d}", .{ev.delta});
            } else if (t == .virtual) try appendPercent(gpa, &out, ev.data) else try out.appendSlice(gpa, unknown),
            'E' => try out.append(gpa, if (ev.send_event) '1' else '0'),
            'K' => if (is_key) {
                if (keysym.toName(ev.keysym)) |n| try out.appendSlice(gpa, n) else try out.print(gpa, "{d}", .{ev.keysym});
            } else try out.appendSlice(gpa, unknown),
            'M' => try out.print(gpa, "{d}", .{run}),
            'N' => if (is_key) try out.print(gpa, "{d}", .{ev.keysym}) else try out.appendSlice(gpa, unknown),
            // ztk has no properties of X: the atom of a generated event.
            'P' => if (t == .property) try out.appendSlice(gpa, "?bad\\ atom?") else try out.appendSlice(gpa, unknown),
            'R' => if (pointer) try out.print(gpa, "0x{x:0>8}", .{ev.root}) else try out.appendSlice(gpa, unknown),
            'S' => if (pointer) try out.print(gpa, "0x{x:0>8}", .{ev.subwindow}) else try out.appendSlice(gpa, unknown),
            'T' => try out.print(gpa, "{d}", .{@backingInt(t)}),
            'W' => try appendPercent(gpa, &out, ev.widget.path),
            'X' => if (pointer) try out.print(gpa, "{d}", .{ev.root_x}) else try out.appendSlice(gpa, unknown),
            'Y' => if (pointer) try out.print(gpa, "{d}", .{ev.root_y}) else try out.appendSlice(gpa, unknown),
            else => try out.append(gpa, f),
        }
    }
    return out.toOwnedSlice(gpa);
}

// ---- Delivery ----

const Code = enum { ok, brk, cont, err };

fn runEntry(app: *App, e: *Entry, ev: *const WidgetEvent, run: usize) Code {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    const saved_result = it.result;
    it.frame = &it.global;
    it.ns = "";
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
        it.result = saved_result;
    }
    var code: Code = .ok;
    if (e.has_percent) {
        const text = substitute(app.gpa, e.script, ev, run) catch return .err;
        defer app.gpa.free(text);
        const compiled = it.compile(it.alloc().dupe(u8, text) catch return .err) catch |err| return handle(app, err);
        _ = it.evalScript(compiled) catch |err| {
            code = handle(app, err);
        };
    } else {
        // The compiled script comes from the text cache of the
        // interpreter, which keeps it across a collection and gives the
        // same script for the same text. ztk keeps no pointer to it: a
        // pointer in a binding entry is no root of the collector, so the
        // script of an entry was freed at the next collection and the
        // next event read freed memory. The cache has its own copy of
        // the text, so a script can change the binding while it runs.
        const compiled = it.scriptOfText(e.script) catch |err| return handle(app, err);
        _ = it.evalScript(compiled) catch |err| {
            code = handle(app, err);
        };
    }
    return code;
}

fn handle(app: *App, err: ztcl.Error) Code {
    switch (err) {
        error.TclBreak => return .brk,
        error.TclContinue => return .cont,
        error.TclReturn => return .ok,
        else => {
            app.backgroundError(err);
            return .err;
        },
    }
}

/// The tags of a widget, in order.
pub fn tagsOf(w: *const Widget, buf: *[4][]const u8) []const []const u8 {
    if (w.bindtags) |custom| return custom;
    var n: usize = 0;
    buf[n] = w.path;
    n += 1;
    buf[n] = w.tk_class;
    n += 1;
    if (!w.isToplevel()) {
        buf[n] = w.toplevelPath();
        n += 1;
    }
    buf[n] = "all";
    n += 1;
    return buf[0..n];
}

/// True when a tag of the widget of `ev` has a binding that matches it.
pub fn bound(app: *App, ev: *const WidgetEvent) bool {
    var buf: [4][]const u8 = undefined;
    for (tagsOf(ev.widget, &buf)) |tag| {
        if (app.bindings.matchEntry(tag, ev) != null) return true;
    }
    return false;
}

/// Runs the bindings of an event for each tag of the widget.
pub fn deliver(app: *App, ev: *const WidgetEvent) void {
    if (app.closing) return;
    // The actions of `ztk::game` see each key and pointer event first.
    if (app.game) |g| g.see(app, ev);
    app.enter();
    defer app.leave();
    const w = ev.widget;
    const saved_cur = app.history.cur;
    app.history.cur = app.history.push(ev);
    defer app.history.cur = saved_cur;
    const saved_cause = app.dbg.trace.cause;
    defer app.dbg.trace.cause = saved_cause;
    if (app.dbg.trace.mask != 0) {
        const seq = debug.event(app, ev);
        if (seq != 0) app.dbg.trace.cause = seq;
    }
    if (w.class.event) |f| if (w.alive()) {
        f(w, ev);
        if (!w.alive() and ev.type != .destroy) return;
    };
    var buf: [4][]const u8 = undefined;
    const tags = tagsOf(w, &buf);
    // The tag list can change in a script, so copy the names that it holds.
    // The copies are in the arena of the interpreter, which lives until the callback ends.
    const a = app.it.alloc();
    const local = a.alloc([]const u8, tags.len) catch return;
    for (tags, local) |t, *slot| slot.* = a.dupe(u8, t) catch return;
    var run: usize = 0;
    for (local) |tag| {
        // Only the Destroy event reaches a widget that is not alive.
        if (!w.alive() and ev.type != .destroy) return;
        const e = app.bindings.matchEntry(tag, ev) orelse continue;
        if (app.dbg.trace.mask != 0) debug.binding(app, w, tag, e.pattern, e.script);
        const code = runEntry(app, e, ev, run);
        run += 1;
        switch (code) {
            .brk, .err => return,
            .cont, .ok => {},
        }
    }
}

/// Runs the bindings of an event for each tag of a list, in a table of
/// its own: the item bindings of a canvas.
pub fn runTags(app: *App, table: *Table, tags: []const []const u8, ev: *const WidgetEvent) void {
    if (app.closing) return;
    app.enter();
    defer app.leave();
    var run: usize = 0;
    for (tags) |tag| {
        if (!ev.widget.alive()) return;
        const e = table.matchEntry(tag, ev) orelse continue;
        defer run += 1;
        switch (runEntry(app, e, ev, run)) {
            .brk, .err => return,
            .cont, .ok => {},
        }
    }
}

// ---- The commands ----

/// A sequence of a virtual event from `event add`.
pub const VirtualDef = struct { name: []u8, pattern: Pattern, text: []u8 };

pub fn freeVirtual(gpa: std.mem.Allocator, d: VirtualDef) void {
    gpa.free(d.name);
    gpa.free(d.text);
    d.pattern.free(gpa);
}

pub fn cmdBind(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2 or argv.len > 4) return it.wrongArgs("bind window ?pattern? ?command?");
    const tag = try it.str(argv[1]);
    // A tag that starts with "." names a window, which must exist, as in
    // Tk. A class or another name is valid with no window.
    if (tag.len > 0 and tag[0] == '.' and app.lookup(tag) == null)
        return options.failCode(it, "TK LOOKUP WINDOW", tag, "bad window path name \"{s}\"", .{tag});
    const a = it.alloc();
    if (argv.len == 2) {
        const pats = try app.bindings.list(tag, a);
        const items = try a.alloc(Value, pats.len);
        for (pats, items) |p, *slot| {
            var buf: [512]u8 = undefined;
            slot.* = .{ .str = try a.dupe(u8, formatPattern(p, &buf)) };
        }
        return ztcl.value.wrapList(a, items);
    }
    const script = if (argv.len == 4) try it.str(argv[3]) else "";
    // As in wish, a query or a delete of a bad pattern gives "".
    const p = parsePattern(it, try it.str(argv[2])) catch |e| {
        if (e != error.TclError or script.len > 0) return e;
        return Value.empty;
    };
    if (argv.len == 3) return .{ .str = try a.dupe(u8, app.bindings.get(tag, p) orelse "") };
    app.bindings.set(tag, p, script) catch return error.OutOfMemory;
    return Value.empty;
}

pub fn cmdBindtags(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2 or argv.len > 3) return it.wrongArgs("bindtags window ?taglist?");
    const path = try it.str(argv[1]);
    const w = app.lookup(path) orelse return it.fail("bad window path name \"{s}\"", .{path});
    const a = it.alloc();
    if (argv.len == 2) {
        var buf: [4][]const u8 = undefined;
        const tags = tagsOf(w, &buf);
        const items = try a.alloc(Value, tags.len);
        for (tags, items) |t, *slot| slot.* = .{ .str = try a.dupe(u8, t) };
        return ztcl.value.wrapList(a, items);
    }
    const parts = try it.list(argv[2]);
    w.setBindtags(parts, it) catch return error.OutOfMemory;
    return Value.empty;
}
