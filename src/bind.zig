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
//! `History` has the last 32 events that `deliver` got. Each binding of
//! a sequence follows them (`Seq`): a run through the patterns starts at
//! an event that fits the first one, goes on at an event that fits the
//! next one, and ends at the event that fits the last one, which starts
//! over. So `gg` runs at each second press of g. A run skips an event of
//! another type and the press of a modifier key. It ends with no match at
//! an event of another widget, at a button event for a key pattern or a
//! key press for a button pattern, and at an event of the type of its
//! next pattern that does not fit it. No run starts at an event while
//! another run waits for the second pattern, so `ab` does not match a a b.
//! A Double pattern before the last one takes two events, at any time and
//! place. The first pattern counts the events that fit it, also with
//! other events between them, and does not start again at zero. While a
//! run is at the first event of a Double pattern, no run behind it goes
//! to its next pattern, and none starts. The last pattern takes one event
//! that has the count itself. Of 3,400 random cases, 3,388 give the
//! result of wish 8.6.16 and 9.1.
//! `substitute` fills the `%` fields. `deliver` runs the scripts of the
//! tags of a widget in order, and a script can stop the later tags with
//! `break`. A script with no `%` field gets its compiled script from the
//! text cache of the interpreter at each run, so it compiles once while
//! the cache has it.
//! Copyright (c) 2026 Jeremy Collins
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
    reparent = 21,
    configure = 22,
    gravity = 24,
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

pub const Pattern = struct {
    type: EventType,
    /// The modifiers that the pattern needs.
    mods: event.Mods = .{},
    /// 2 for Double, 3 for Triple, 4 for Quadruple.
    count: u8 = 1,
    /// A button number or a key symbol. 0 is any.
    detail: u32 = 0,
    /// The name of a virtual event.
    virtual: []const u8 = "",
    /// The patterns of the earlier events of a sequence, the first event
    /// first. A pattern of the prefix has no prefix.
    prefix: []const Pattern = &.{},
    /// The name of the modifier Mod1 in the pattern: Tk lists `<Alt-a>`,
    /// `<Meta-a>`, and `<Mod1-a>` as three bindings. Each needs Mod1.
    mod1_name: Mod1Name = .alt,
    /// The modifier Extended of Tk on Windows, for a key of the extended
    /// keyboard. No backend reports it, so the pattern fits no event.
    extended: bool = false,
    /// The bits `ModName.own` of its modifiers, for `event generate`. They
    /// do not count in a match.
    own_mods: u32 = 0,
    /// The modifiers Button6 to Button9 of Tk 9, bit 0 for Button6. No
    /// backend reports them, so the pattern fits no event.
    xbuttons: u4 = 0,
    /// True when the interpreter of the pattern follows Tcl 9: the names
    /// of keys and the order of the matches follow Tk 9.1.
    tcl9: bool = false,

    pub fn eql(a: Pattern, b: Pattern) bool {
        if (a.prefix.len != b.prefix.len) return false;
        for (a.prefix, b.prefix) |x, y| if (!x.eql(y)) return false;
        return a.type == b.type and @as(u16, @bitCast(a.mods)) == @as(u16, @bitCast(b.mods)) and
            a.count == b.count and a.detail == b.detail and std.mem.eql(u8, a.virtual, b.virtual) and
            (!a.mods.mod1 or a.mod1_name == b.mod1_name) and a.extended == b.extended and a.xbuttons == b.xbuttons;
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
    count_any: u8,
    /// The serial of the widget (`Widget.serial`): a new widget can get
    /// the memory of a destroyed one, but never its serial.
    widget: u64,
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
        h.ring[@intCast(h.n % h.ring.len)] = .{ .type = ev.type, .detail = detailOf(ev), .mods = ev.mods, .count = ev.count, .count_any = ev.count_any, .widget = ev.widget.serial };
        h.n += 1;
        return h.n - 1;
    }
};

fn detailOf(ev: *const WidgetEvent) u32 {
    return if (isButtonType(ev.type)) ev.button else if (isKeyType(ev.type)) ev.keysym else 0;
}

/// A modifier key: Shift_L to Hyper_R.
pub fn isModifierKey(sym: u32) bool {
    return sym >= 0xffe1 and sym <= 0xffee;
}

const Step = enum { fit, skip, stop };

/// Compares an event of the history with one pattern of a sequence.
/// Only the `last` pattern reads the count of the event.
fn step(p: Pattern, r: Past, last: bool) Step {
    if (r.type == p.type) {
        const need: u16 = @bitCast(p.mods);
        const got: u16 = @bitCast(r.mods);
        // Tk skips an event of a lower count than a Double pattern.
        if ((p.detail == 0 or p.detail == r.detail) and need & got == need) return if (!last or countOf(p, r.count, r.count_any) >= p.count) .fit else .skip;
        return if (r.type == .key_press and isModifierKey(r.detail)) .skip else .stop;
    }
    if (isKeyType(p.type) and isButtonType(r.type)) return .stop;
    if (isButtonType(p.type) and r.type == .key_press and !isModifierKey(r.detail)) return .stop;
    return .skip;
}

/// The count of an event for a pattern: a pattern with no button counts
/// the events of each button.
fn countOf(p: Pattern, count: u8, any: u8) u8 {
    return if (p.detail == 0 and any > 0) any else count;
}

/// The runs of the events through the patterns of one sequence binding.
const Seq = struct {
    /// The app of the events. The bindings of a class can serve each app of a hub.
    app: ?*const App = null,
    /// The number of the first event that the runs have not seen.
    upto: u64 = 0,
    /// The widget of the last event.
    widget: u64 = 0,
    /// Bit `k` is a run that waits for pattern `k`.
    runs: u64 = 0,
    /// Bit `j` is 1 when a run waited for the last pattern before the
    /// event `upto - 1 - j`. A binding of an outer event reads it after
    /// a nested event.
    ready: u32 = 0,
    /// The events that the pattern of each run needs after its next one,
    /// 0 to 3, as two bits: bit `k` of each number is for pattern `k`.
    more: [2]u64 = .{ 0, 0 },
    /// The events that fit the first pattern, up to its count.
    first: u8 = 0,

    /// The longest sequence that can match.
    const max_len = 64;

    /// Moves the runs through the events since the last call.
    fn follow(q: *Seq, p: Pattern, app: *const App) void {
        const n = p.prefix.len + 1;
        const h = &app.history;
        if (n > max_len) return;
        const lost = q.app != app or h.n < q.upto or h.n - q.upto > h.ring.len;
        if (lost) q.* = .{ .app = app, .upto = h.n -| h.ring.len };
        while (q.upto < h.n) : (q.upto += 1) {
            const r = h.ring[@intCast(q.upto % h.ring.len)];
            if (r.widget != q.widget) {
                q.runs = 0;
                q.first = 0;
            }
            q.widget = r.widget;
            const last = q.runs >> @intCast(n - 1) & 1;
            q.ready = q.ready << 1 | @as(u32, @intCast(last));
            var next: u64 = 0;
            // True when a run is inside a Double pattern at this event.
            var inside = false;
            var k = n - 1;
            while (k > 0) : (k -= 1) {
                const bit = @as(u64, 1) << @intCast(k);
                if (q.runs & bit == 0) continue;
                const ends = k == n - 1;
                switch (step(if (ends) p else p.prefix[k], r, ends)) {
                    .fit => if (ends) {} else if (q.need(k) > 0) {
                        q.setNeed(k, q.need(k) - 1);
                        next |= bit;
                        inside = true;
                    } else if (inside or q.runs & bit << 1 != 0) {
                        // The run waits: another run is in its next place.
                        next |= bit;
                    } else {
                        next |= bit << 1;
                        q.enter(p, k + 1);
                    },
                    .skip => next |= bit,
                    .stop => {},
                }
            }
            if (step(p.prefix[0], r, false) == .fit) {
                const count = @max(p.prefix[0].count, 1);
                q.first = @min(q.first + 1, count);
                if (q.first == count and q.runs & 2 == 0 and !inside) {
                    next |= 2;
                    q.enter(p, 1);
                }
            }
            q.runs = next;
        }
    }

    fn need(q: *const Seq, k: usize) u2 {
        const b: u6 = @intCast(k);
        return @intCast((q.more[0] >> b & 1) | (q.more[1] >> b & 1) << 1);
    }

    fn setNeed(q: *Seq, k: usize, v: u2) void {
        const b: u6 = @intCast(k);
        for (&q.more, [2]u64{ v & 1, v >> 1 }) |*m, x| m.* = m.* & ~(@as(u64, 1) << b) | x << b;
    }

    /// A run comes to pattern `k`.
    fn enter(q: *Seq, p: Pattern, k: usize) void {
        if (k < p.prefix.len) q.setNeed(k, @intCast(std.math.clamp(p.prefix[k].count, 1, 4) - 1));
    }

    /// True when the events before `ev` fit each pattern but the last.
    fn before(q: *const Seq, p: Pattern, ev: *const WidgetEvent) bool {
        const n = p.prefix.len + 1;
        if (n > max_len) return false;
        const cur = ev.widget.app.history.cur orelse
            return q.widget == ev.widget.serial and q.runs >> @intCast(n - 1) & 1 != 0;
        const back = q.upto - 1 - cur;
        return back < 32 and q.ready >> @intCast(back) & 1 != 0;
    }
};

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
    /// The state of a generated event as `%s` gives it, with the bits of
    /// Tk past the 16 of X11. Null is `mods`.
    state: ?u32 = null,
    time_ms: u32 = 0,
    width: i32 = 0,
    height: i32 = 0,
    /// The click count.
    count: u8 = 1,
    /// The count of the presses or the releases of any button, for a
    /// pattern with no detail, such as `<Double-ButtonRelease>`. 0 is the
    /// count above.
    count_any: u8 = 0,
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
    /// The fields of `event generate` that no event of a backend has:
    /// `%a`, `%B`, `%c` of Expose, `%d` and `%m` of Enter, Leave, FocusIn,
    /// and FocusOut, `%f`, `%o`, `%p`, `%R`, `%S`, `%E`, and the `%s` of
    /// Visibility. Empty or null: the substitution as before.
    above: []const u8 = "",
    border: ?i32 = null,
    expose_count: ?i32 = null,
    detail: []const u8 = "",
    mode: []const u8 = "",
    focus: ?bool = null,
    override: ?bool = null,
    place: []const u8 = "",
    root_id: []const u8 = "",
    sub_id: []const u8 = "",
    send_event: bool = false,
    state_name: []const u8 = "",
};

/// The name of an event type in a pattern, such as `Key` or `Button`.
pub fn typeName(t: EventType) []const u8 {
    return switch (t) {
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
        .configure => "Configure",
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
}

/// The `%D` of `<TouchpadScroll>` for deltas in pixels.
pub fn packTouch(dx: i32, dy: i32) i32 {
    const x = std.math.clamp(dx, -0x8000, 0x7fff);
    const y = std.math.clamp(dy, -0x8000, 0x7fff);
    return @bitCast((@as(u32, @bitCast(x)) << 16) | (@as(u32, @bitCast(y)) & 0xffff));
}

// ---- Parsing ----

pub const Mod1Name = enum { alt, meta, mod1 };

const ModName = struct {
    name: []const u8,
    set: *const fn (*event.Mods, *u8) void,
    mod1: ?Mod1Name = null,
    /// The bit of Tk for the name itself in the state of a generated event:
    /// `event generate . <Alt-a>` gives 131072 and not Mod1.
    own: u32 = 0,
    /// A bit of `Pattern.xbuttons`: Button6 to Button9 of Tk 9.
    xbutton: u4 = 0,
    /// A name of Tk 9 only: B6 to B9, Num, and Fn.
    tk9: bool = false,
};

fn setShift(m: *event.Mods, _: *u8) void {
    m.shift = true;
}
fn setLock(m: *event.Mods, _: *u8) void {
    m.lock = true;
}
fn setControl(m: *event.Mods, _: *u8) void {
    m.control = true;
}
fn setMod1(m: *event.Mods, _: *u8) void {
    m.mod1 = true;
}
fn setMod2(m: *event.Mods, _: *u8) void {
    m.mod2 = true;
}
fn setMod3(m: *event.Mods, _: *u8) void {
    m.mod3 = true;
}
fn setMod4(m: *event.Mods, _: *u8) void {
    m.mod4 = true;
}
fn setMod5(m: *event.Mods, _: *u8) void {
    m.mod5 = true;
}
fn setB1(m: *event.Mods, _: *u8) void {
    m.button1 = true;
}
fn setB2(m: *event.Mods, _: *u8) void {
    m.button2 = true;
}
fn setB3(m: *event.Mods, _: *u8) void {
    m.button3 = true;
}
fn setB4(m: *event.Mods, _: *u8) void {
    m.button4 = true;
}
fn setB5(m: *event.Mods, _: *u8) void {
    m.button5 = true;
}
fn setDouble(_: *event.Mods, c: *u8) void {
    c.* = @max(c.*, 2);
}
fn setTriple(_: *event.Mods, c: *u8) void {
    c.* = @max(c.*, 3);
}
fn setQuad(_: *event.Mods, c: *u8) void {
    c.* = @max(c.*, 4);
}
/// The state of a generated event with no `-state`: the bits of X11, with
/// the bit of Tk for Alt or Meta in place of Mod1 (`Pattern.own_mods`).
pub fn stateBits(mods: event.Mods, own: u32) u32 {
    var m = mods;
    if (own & (3 << 16) != 0) m.mod1 = false;
    return @as(u16, @bitCast(m)) | own;
}

fn setNone(_: *event.Mods, _: *u8) void {}

const mod_names = [_]ModName{
    .{ .name = "Control", .set = setControl },
    .{ .name = "Shift", .set = setShift },
    .{ .name = "Lock", .set = setLock },
    .{ .name = "Alt", .set = setMod1, .mod1 = .alt, .own = 1 << 17 },
    .{ .name = "Meta", .set = setMod1, .mod1 = .meta, .own = 1 << 16 },
    .{ .name = "M", .set = setMod1, .mod1 = .meta, .own = 1 << 16 },
    .{ .name = "Mod1", .set = setMod1, .mod1 = .mod1 },
    .{ .name = "M1", .set = setMod1, .mod1 = .mod1 },
    // The names of Tk on macOS: Command is Mod1 and Option is Mod2.
    .{ .name = "Command", .set = setMod1 },
    .{ .name = "Option", .set = setMod2 },
    .{ .name = "Mod2", .set = setMod2 },
    .{ .name = "M2", .set = setMod2 },
    .{ .name = "Mod3", .set = setMod3 },
    .{ .name = "M3", .set = setMod3 },
    .{ .name = "Mod4", .set = setMod4 },
    .{ .name = "M4", .set = setMod4 },
    .{ .name = "Mod5", .set = setMod5 },
    .{ .name = "M5", .set = setMod5 },
    .{ .name = "Button1", .set = setB1 },
    .{ .name = "B1", .set = setB1 },
    .{ .name = "Button2", .set = setB2 },
    .{ .name = "B2", .set = setB2 },
    .{ .name = "Button3", .set = setB3 },
    .{ .name = "B3", .set = setB3 },
    .{ .name = "Button4", .set = setB4 },
    .{ .name = "B4", .set = setB4 },
    .{ .name = "Button5", .set = setB5 },
    .{ .name = "B5", .set = setB5 },
    .{ .name = "Button6", .set = setNone, .xbutton = 1, .tk9 = true },
    .{ .name = "B6", .set = setNone, .xbutton = 1, .tk9 = true },
    .{ .name = "Button7", .set = setNone, .xbutton = 2, .tk9 = true },
    .{ .name = "B7", .set = setNone, .xbutton = 2, .tk9 = true },
    .{ .name = "Button8", .set = setNone, .xbutton = 4, .tk9 = true },
    .{ .name = "B8", .set = setNone, .xbutton = 4, .tk9 = true },
    .{ .name = "Button9", .set = setNone, .xbutton = 8, .tk9 = true },
    .{ .name = "B9", .set = setNone, .xbutton = 8, .tk9 = true },
    .{ .name = "Num", .set = setMod3, .tk9 = true },
    .{ .name = "Fn", .set = setMod4, .tk9 = true },
    .{ .name = "Double", .set = setDouble },
    .{ .name = "Triple", .set = setTriple },
    .{ .name = "Quadruple", .set = setQuad },
    .{ .name = "Any", .set = setNone },
    .{ .name = "Extended", .set = setNone },
};

const TypeName = struct { name: []const u8, t: EventType };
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

fn findMod(name: []const u8, tcl9: bool) ?ModName {
    for (mod_names) |m| if (std.mem.eql(u8, m.name, name) and (tcl9 or !m.tk9)) return m;
    return null;
}

fn findType(name: []const u8) ?EventType {
    for (type_names) |t| if (std.mem.eql(u8, t.name, name)) return t.t;
    return null;
}

fn isKeyType(t: EventType) bool {
    return t == .key_press or t == .key_release;
}

fn isButtonType(t: EventType) bool {
    return t == .button_press or t == .button_release;
}

/// Parses an event pattern: "<Control-Button-1>", "<<Copy>>", "a", or
/// a sequence of patterns: "<Control-x><Control-s>", "abc". The name and
/// the prefix of the result are in the arena of the interpreter.
pub fn parsePattern(it: *ztcl.Interp, text: []const u8) ztcl.Error!Pattern {
    if (text.len >= 4 and std.mem.startsWith(u8, text, "<<") and std.mem.endsWith(u8, text, ">>")) {
        const name = text[2 .. text.len - 2];
        if (std.mem.indexOf(u8, name, ">>") != null) return it.fail("virtual events may not be composed", .{});
        if (name.len == 0 or std.mem.indexOfAny(u8, name, "<>") != null) return it.failCode("TK EVENT VIRTUAL MALFORMED", "virtual event \"{s}\" is badly formed", .{text});
        return .{ .type = .virtual, .virtual = try it.alloc().dupe(u8, name) };
    }
    if (text.len == 0) return it.fail("no events specified in binding", .{});
    var list: std.ArrayListUnmanaged(Pattern) = .empty;
    const a = it.alloc();
    var rest = text;
    while (rest.len > 0) {
        var n: usize = undefined;
        if (rest[0] == '<') {
            if (std.mem.startsWith(u8, rest, "<<")) {
                if (std.mem.indexOf(u8, rest[2..], ">>") == null) return it.fail("missing \">\" in virtual binding", .{});
                return it.fail("virtual events may not be composed", .{});
            }
            n = 1 + (std.mem.indexOfScalar(u8, rest, '>') orelse {
                // Tk reads the fields before it looks for the `>`, so a
                // `<` with no field gives the error of no event type
                // (ParseEventDescription of generic/tkBind.c).
                if (std.mem.trim(u8, rest[1..], " \t\n-").len == 0) return it.fail("no event type or button # or keysym", .{});
                return it.fail("missing \">\" in binding", .{});
            });
        } else {
            n = std.unicode.utf8ByteSequenceLength(rest[0]) catch return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{text});
            if (n > rest.len) return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{text});
        }
        try list.append(a, try parseOne(it, rest[0..n]));
        rest = rest[n..];
    }
    var p = list.items[list.items.len - 1];
    p.prefix = list.items[0 .. list.items.len - 1];
    return p;
}

/// Parses the pattern of one event: "<Control-Button-1>" or "a".
fn parseOne(it: *ztcl.Interp, text: []const u8) ztcl.Error!Pattern {
    if (text[0] != '<') {
        // A plain character is a key press.
        const view = std.unicode.Utf8View.init(text) catch return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{text});
        var cps = view.iterator();
        const first = cps.nextCodepoint() orelse return it.fail("no event type or button # or keysym", .{});
        if (first < 0x20 or first == 0x7f) return it.fail("bad ASCII character 0x{x}", .{first});
        return .{ .type = .key_press, .detail = keysym.fromCodepoint(first), .tcl9 = it.tcl9() };
    }
    const close = text.len - 1;
    const body = text[1..close];
    var p: Pattern = .{ .type = .key_press, .tcl9 = it.tcl9() };
    var have_type = false;
    var count: u8 = 1;
    // The fields are apart by runs of dashes and white space, as in Tk:
    // `<Control- a>`, `<Double 1>`, and `<a--->` are good.
    const seps = "- \t\n";
    var tokens = std.mem.tokenizeAny(u8, body, seps);
    var toks: [16][]const u8 = undefined;
    var n: usize = 0;
    while (tokens.next()) |t| {
        if (n == toks.len) return it.fail("extra characters after detail in binding", .{});
        toks[n] = t;
        n += 1;
    }
    const open_end = body.len > 0 and std.mem.indexOfScalar(u8, seps, body[body.len - 1]) != null;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const tok = toks[i];
        if (!have_type) {
            // A modifier name in the last place is a key: `<Control-M>`
            // is the key M, as in wish, where M alone is also Meta. With
            // a dash after it, it is a modifier with no event type.
            if (findMod(tok, p.tcl9)) |m| if (i < n - 1 or open_end or keysymOf(tok) == null) {
                if (i == n - 1 and !open_end) return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{tok});
                m.set(&p.mods, &count);
                if (m.mod1) |name| p.mod1_name = name;
                if (std.mem.eql(u8, m.name, "Extended")) {
                    p.extended = true;
                    p.own_mods |= 1 << 18;
                }
                p.own_mods |= m.own;
                p.xbuttons |= m.xbutton;
                continue;
            };
            if (findType(tok)) |t| {
                p.type = t;
                have_type = true;
                // The detail follows.
                if (i + 1 < n) {
                    i += 1;
                    try parseDetail(it, &p, toks[i]);
                    if (i + 1 < n) return it.fail("extra characters after detail in binding", .{});
                }
                break;
            }
            // A detail with no type: a button for a digit, a key otherwise.
            if (tok.len == 1 and tok[0] >= '1' and tok[0] <= '5') {
                p.type = .button_press;
                p.detail = tok[0] - '0';
            } else if (tok.len == 1 and tok[0] >= '6' and tok[0] <= '9') {
                // Tk 9 has the buttons 6 to 9.
                if (p.tcl9) {
                    p.type = .button_press;
                    p.detail = tok[0] - '0';
                } else return it.fail("bad button number \"{s}\"", .{tok});
            } else {
                p.type = .key_press;
                p.detail = keysymOf(tok) orelse return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{tok});
            }
            have_type = true;
            if (i + 1 < n) return it.fail("extra characters after detail in binding", .{});
            break;
        }
    }
    if (!have_type) return it.fail("no event type or button # or keysym", .{});
    p.count = count;
    return p;
}

fn keysymOf(name: []const u8) ?u32 {
    if (keysym.fromName(name)) |s| return s;
    const view = std.unicode.Utf8View.init(name) catch return null;
    var cps = view.iterator();
    const first = cps.nextCodepoint() orelse return null;
    if (cps.nextCodepoint() != null) return null;
    return keysym.fromCodepoint(first);
}

fn parseDetail(it: *ztcl.Interp, p: *Pattern, tok: []const u8) ztcl.Error!void {
    if (isButtonType(p.type)) {
        const v = std.fmt.parseInt(u32, tok, 10) catch return it.fail("bad button number \"{s}\"", .{tok});
        if (v < 1 or v > @as(u32, if (p.tcl9) 9 else 5)) return it.fail("bad button number \"{s}\"", .{tok});
        p.detail = v;
    } else if (isKeyType(p.type)) {
        p.detail = keysymOf(tok) orelse return it.failCode("TK EVENT KEYSYM", "bad event type or keysym \"{s}\"", .{tok});
    } else if (tok.len == 1 and std.ascii.isDigit(tok[0])) {
        return it.fail("specified button \"{s}\" for non-button event", .{tok});
    } else if (keysymOf(tok) != null) {
        return it.fail("specified keysym \"{s}\" for non-key event", .{tok});
    } else return it.fail("extra characters after detail in binding", .{});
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
    var name_buf: [12]u8 = undefined;
    // A plain printable key with no modifier and no count is the character alone.
    // Tk lists a printable ASCII key as the character, except "<".
    if (p.type == .key_press and p.detail != 0 and p.count == 1 and @as(u16, @bitCast(m)) == 0 and !p.extended and p.xbuttons == 0) {
        if (p.detail >= 0x21 and p.detail <= 0x7e and p.detail != '<') {
            try w.writeByte(@intCast(p.detail));
            return;
        }
    }
    try w.writeByte('<');
    // The count goes first, as Tk lists it: `<Double-Alt-Button-1>`.
    switch (p.count) {
        2 => try w.writeAll("Double-"),
        3 => try w.writeAll("Triple-"),
        4 => try w.writeAll("Quadruple-"),
        else => {},
    }
    if (m.control) try w.writeAll("Control-");
    if (m.shift) try w.writeAll("Shift-");
    if (m.lock) try w.writeAll("Lock-");
    // The order of Tk: Meta and Alt, the buttons, then Mod1 to Mod5.
    if (m.mod1 and p.mod1_name == .meta) try w.writeAll("Meta-");
    if (m.mod1 and p.mod1_name == .alt) try w.writeAll("Alt-");
    if (m.button1) try w.writeAll("B1-");
    if (m.button2) try w.writeAll("B2-");
    if (m.button3) try w.writeAll("B3-");
    if (m.button4) try w.writeAll("B4-");
    if (m.button5) try w.writeAll("B5-");
    if (p.xbuttons & 1 != 0) try w.writeAll("B6-");
    if (p.xbuttons & 2 != 0) try w.writeAll("B7-");
    if (p.xbuttons & 4 != 0) try w.writeAll("B8-");
    if (p.xbuttons & 8 != 0) try w.writeAll("B9-");
    if (m.mod1 and p.mod1_name == .mod1) try w.writeAll("Mod1-");
    if (m.mod2) try w.writeAll("Mod2-");
    if (m.mod3) try w.writeAll("Mod3-");
    if (m.mod4) try w.writeAll("Mod4-");
    if (m.mod5) try w.writeAll("Mod5-");
    if (p.extended) try w.writeAll("Extended-");
    try w.writeAll(typeName(p.type));
    if (p.detail != 0) {
        if (isButtonType(p.type)) {
            try w.print("-{d}", .{p.detail});
        } else if (if (p.tcl9) keysym.toName9(p.detail, &name_buf) else keysym.toName(p.detail)) |name| {
            try w.print("-{s}", .{name});
        } else try w.print("-{d}", .{p.detail});
    }
    try w.writeByte('>');
}

// ---- The table ----

const Entry = struct {
    pattern: Pattern,
    /// Owned.
    script: []u8,
    has_percent: bool,
    /// The parts of a binding that holds a command value of ztcl
    /// (ztcl#2395, ztk#2247), in order: a text, or the command value
    /// with the field words of its event. Owned, each part held. Null
    /// for a binding of text alone.
    parts: ?[]Value = null,
    /// The state of a pattern with a prefix.
    seq: Seq = .{},
    /// True for a class binding that works only at the level 9.1 of the
    /// app, checked at each event (`Table.onlyNine`).
    nine: bool = false,
};

pub const Table = struct {
    gpa: std.mem.Allocator,
    /// The interpreter of the held parts, from the first `setValue`.
    it: ?*ztcl.Interp = null,
    tags: std.StringHashMapUnmanaged(std.ArrayListUnmanaged(Entry)) = .empty,
    /// The class bindings that the apps of a hub share (`share`), read
    /// only. A tag of `tags` hides the same tag of the base, and the first
    /// change of a tag of the base copies it into `tags` (`ownTag`).
    base: ?*const Table = null,

    const List = std.ArrayListUnmanaged(Entry);

    pub fn init(gpa: std.mem.Allocator) Table {
        return .{ .gpa = gpa };
    }

    pub fn deinit(t: *Table) void {
        var it = t.tags.iterator();
        while (it.next()) |e| {
            for (e.value_ptr.items) |*en| t.freeEntry(en);
            e.value_ptr.deinit(t.gpa);
            t.gpa.free(e.key_ptr.*);
        }
        t.tags.deinit(t.gpa);
    }

    fn freeEntry(t: *Table, e: *Entry) void {
        t.dropParts(e);
        t.gpa.free(e.script);
        e.pattern.free(t.gpa);
    }

    fn dropParts(t: *Table, e: *Entry) void {
        const parts = e.parts orelse return;
        for (parts) |v| t.it.?.release(v);
        t.gpa.free(parts);
        e.parts = null;
    }

    /// The entries of a tag: its own, or else those of the base.
    fn listOf(t: *const Table, tag: []const u8) ?*List {
        if (t.tags.getPtr(tag)) |l| return l;
        // The base is read only: a caller of a base entry reads it.
        if (t.base) |b| return b.tags.getPtr(tag);
        return null;
    }

    /// Copies a tag of the base into the table, before its first change.
    fn ownTag(t: *Table, tag: []const u8) !void {
        if (t.tags.contains(tag)) return;
        const b = t.base orelse return;
        const src = b.tags.get(tag) orelse return;
        var l: List = .empty;
        errdefer {
            for (l.items) |*e| t.freeEntry(e);
            l.deinit(t.gpa);
        }
        try l.ensureTotalCapacity(t.gpa, src.items.len);
        for (src.items) |e| {
            const script = try t.gpa.dupe(u8, e.script);
            errdefer t.gpa.free(script);
            l.appendAssumeCapacity(.{ .pattern = try e.pattern.dupe(t.gpa), .script = script, .has_percent = e.has_percent, .nine = e.nine });
        }
        const key = try t.gpa.dupe(u8, tag);
        errdefer t.gpa.free(key);
        try t.tags.put(t.gpa, key, l);
    }

    /// Moves each class tag of `t` with no held part into `shared`, the
    /// base of the hub: the first app gives its class bindings (ztk#2449).
    pub fn share(t: *Table, shared: *Table) !void {
        var names: std.ArrayListUnmanaged([]const u8) = .empty;
        defer names.deinit(t.gpa);
        var iter = t.tags.iterator();
        while (iter.next()) |e| if (shareable(e.key_ptr.*, e.value_ptr.items)) try names.append(t.gpa, e.key_ptr.*);
        try shared.tags.ensureUnusedCapacity(shared.gpa, @intCast(names.items.len));
        for (names.items) |n| {
            const kv = t.tags.fetchRemove(n).?;
            shared.tags.putAssumeCapacity(kv.key, kv.value);
        }
        t.base = shared;
    }

    /// Frees each tag of `t` that is the same as the tag of `shared`, so
    /// the app of a child reads it from the base of the hub.
    pub fn dedupe(t: *Table, shared: *const Table) !void {
        t.base = shared;
        var names: std.ArrayListUnmanaged([]const u8) = .empty;
        defer names.deinit(t.gpa);
        var iter = t.tags.iterator();
        while (iter.next()) |e| {
            const b = shared.tags.get(e.key_ptr.*) orelse continue;
            if (shareable(e.key_ptr.*, e.value_ptr.items) and sameList(e.value_ptr.items, b.items)) try names.append(t.gpa, e.key_ptr.*);
        }
        for (names.items) |n| {
            const kv = t.tags.fetchRemove(n).?;
            var l = kv.value;
            for (l.items) |*e| t.freeEntry(e);
            l.deinit(t.gpa);
            t.gpa.free(kv.key);
        }
    }

    /// A tag of a class or of `all`, not of a widget path, with no held
    /// command value.
    fn shareable(tag: []const u8, items: []const Entry) bool {
        if (tag.len == 0 or tag[0] == '.') return false;
        for (items) |e| if (e.parts != null) return false;
        return true;
    }

    fn sameList(a: []const Entry, b: []const Entry) bool {
        if (a.len != b.len) return false;
        for (a, b) |x, y| {
            if (x.nine != y.nine or !x.pattern.eql(y.pattern) or !std.mem.eql(u8, x.script, y.script)) return false;
        }
        return true;
    }

    /// Marks the bindings of `tag` for the event types `types`: they work
    /// only at the level 9.1.
    pub fn onlyNine(t: *Table, tag: []const u8, types: []const EventType) void {
        const l = t.tags.getPtr(tag) orelse return;
        for (l.items) |*e| {
            if (std.mem.indexOfScalar(EventType, types, e.pattern.type) != null) e.nine = true;
        }
    }

    /// Deletes the bindings of `tag` that work only at the level 9.1: a
    /// script of the level 8.6 reads or changes the tag.
    fn dropNine(t: *Table, tag: []const u8) !void {
        const shown = t.listOf(tag) orelse return;
        for (shown.items) |e| {
            if (e.nine) break;
        } else return;
        try t.ownTag(tag);
        const l = t.tags.getPtr(tag).?;
        var i = l.items.len;
        while (i > 0) {
            i -= 1;
            if (!l.items[i].nine) continue;
            t.freeEntry(&l.items[i]);
            _ = l.orderedRemove(i);
        }
    }

    fn entryOf(t: *Table, tag: []const u8, p: Pattern) ?*Entry {
        const l = t.listOf(tag) orelse return null;
        for (l.items) |*e| if (e.pattern.eql(p)) return e;
        return null;
    }

    /// `set` of a script value. A command value, or a list whose first
    /// item is one, keeps its command: the binding holds it as a part,
    /// and an append ("+script") to such a binding adds a part.
    pub fn setValue(t: *Table, it: *ztcl.Interp, tag: []const u8, p: Pattern, v: Value) !void {
        try t.ownTag(tag);
        const text = it.str(v) catch return error.OutOfMemory;
        const append = text.len > 0 and text[0] == '+';
        const held = !append and it.holdsCommandValue(v);
        const prev = t.entryOf(tag, p);
        // A new sequence matches only events after it, as in Tk.
        const app = App.of(it);
        defer if (prev == null) if (t.entryOf(tag, p)) |e| {
            e.seq = .{ .app = app, .upto = app.history.n };
        };
        const prev_parts = if (prev) |e| e.parts else null;
        if (!held and prev_parts == null) return t.set(tag, p, text);
        const a = it.alloc();
        var parts: std.ArrayList(Value) = .empty;
        if (held) {
            try parts.append(a, v);
        } else if (append) {
            if (prev_parts) |pp| try parts.appendSlice(a, pp) else if (prev) |e| try parts.append(a, .{ .str = try a.dupe(u8, e.script) });
            if (text.len > 1) try parts.append(a, .{ .str = try a.dupe(u8, text[1..]) });
        }
        if (prev) |e| t.dropParts(e);
        try t.set(tag, p, text);
        if (parts.items.len == 0) return;
        const e = t.entryOf(tag, p) orelse return;
        t.it = it;
        const own = try t.gpa.dupe(Value, parts.items);
        for (own) |x| try it.hold(x);
        e.parts = own;
    }

    /// The value of a binding for a query: its held command value when
    /// it has one part, else its text.
    pub fn getValue(t: *Table, tag: []const u8, p: Pattern) ?Value {
        const e = t.entryOf(tag, p) orelse return null;
        if (e.parts) |pp| if (pp.len == 1) return pp[0];
        return .{ .str = e.script };
    }

    /// Sets, appends to ("+script"), or deletes ("") a binding.
    pub fn set(t: *Table, tag: []const u8, p: Pattern, script: []const u8) !void {
        const gpa = t.gpa;
        try t.ownTag(tag);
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
                t.freeEntry(e);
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
        const entries = t.listOf(tag) orelse return null;
        for (entries.items) |e| if (e.pattern.eql(p)) return e.script;
        return null;
    }

    /// The patterns of a tag, newest first. The caller frees the slice.
    pub fn list(t: *const Table, tag: []const u8, gpa: std.mem.Allocator) ![]Pattern {
        const l = t.listOf(tag) orelse return try gpa.alloc(Pattern, 0);
        const out = try gpa.alloc(Pattern, l.items.len);
        for (l.items, 0..) |e, i| out[l.items.len - 1 - i] = e.pattern;
        return out;
    }

    fn fits(p: Pattern, ev: *const WidgetEvent) bool {
        if (p.type != ev.type or p.extended or p.xbuttons != 0) return false;
        if (p.type == .virtual) return std.mem.eql(u8, p.virtual, ev.virtual);
        if (p.detail != 0) {
            const have: u32 = if (isButtonType(ev.type)) ev.button else if (isKeyType(ev.type)) ev.keysym else 0;
            if (p.detail != have) return false;
        }
        const need: u16 = @bitCast(p.mods);
        const got: u16 = @bitCast(ev.mods);
        if (need & got != need) return false;
        return p.count <= 1 or countOf(p, ev.count, ev.count_any) >= p.count;
    }

    fn virtualRank(p: Pattern, ev: *const WidgetEvent) ?u64 {
        if (p.type != .virtual or ev.type == .virtual) return null;
        const app = ev.widget.app;
        var best: ?u64 = null;
        for (app.virtual_events.items) |d| {
            // As in wish 8.6.16, a sequence of more than one event runs
            // no binding of its virtual event.
            if (d.pattern.prefix.len > 0) continue;
            if (!fits(d.pattern, ev) or !std.mem.eql(u8, d.name, p.virtual)) continue;
            const r = rank(d.pattern) & ~@as(u64, 1);
            if (best == null or r > best.?) best = r;
        }
        return best;
    }

    /// The order of the patterns that fit an event, as the manual of bind
    /// gives it: more events with a button or a key, then the longer
    /// sequence in events, where Double is two events, then more
    /// modifiers. Tk 9.1 then prefers the sequence with more events of a
    /// higher count: Quadruple, then Triple, then Double, then single
    /// events (IsBetterMatch of generic/tkBind.c). Of two equal ranks the
    /// newer binding wins.
    fn rank(p: Pattern) u64 {
        var len: u64 = 0;
        var det: u64 = 0;
        var mods: u64 = 0;
        var counts: [4]u64 = @splat(0);
        for (p.prefix) |q| addRank(q, &len, &det, &mods, &counts);
        addRank(p, &len, &det, &mods, &counts);
        var weight: u64 = 0;
        if (p.tcl9) {
            var i: usize = 4;
            while (i > 0) {
                i -= 1;
                weight = (weight << 6) | @as(u64, @min(counts[i], 63));
            }
        }
        return (@as(u64, @min(det, 63)) << 48) | (@as(u64, @min(len, 63)) << 42) | (@as(u64, @min(mods, 1023)) << 32) | (weight << 4) | @intFromBool(p.type != .virtual);
    }

    fn addRank(q: Pattern, len: *u64, det: *u64, mods: *u64, counts: *[4]u64) void {
        const c: u64 = @max(q.count, 1);
        len.* += c;
        if (q.detail != 0) det.* += c;
        mods.* += @popCount(@as(u16, @bitCast(q.mods)));
        counts[@min(c, 4) - 1] += 1;
    }

    fn matchEntry(t: *Table, tag: []const u8, ev: *const WidgetEvent) ?*Entry {
        const l = t.listOf(tag) orelse return null;
        // The base is read only, so a sequence in it has no state.
        const own = t.base == null or t.tags.contains(tag);
        var best: ?*Entry = null;
        var best_rank: u64 = 0;
        for (l.items) |*e| {
            if (e.nine and !ev.widget.app.it.tcl9()) continue;
            if (e.pattern.prefix.len > 0) {
                var q = e.seq;
                q.follow(e.pattern, ev.widget.app);
                if (own) e.seq = q;
                if (!q.before(e.pattern, ev)) continue;
            }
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
        const l = t.listOf(tag) orelse return false;
        for (l.items) |e| if (isKeyType(e.pattern.type)) return true;
        return false;
    }

    pub fn removeTag(t: *Table, tag: []const u8) void {
        if (t.tags.fetchRemove(tag)) |kv| {
            var l = kv.value;
            for (l.items) |*e| t.freeEntry(e);
            l.deinit(t.gpa);
            t.gpa.free(kv.key);
        }
        // A tag of the base stays hidden: an empty list of its own.
        if (t.base) |b| if (b.tags.contains(tag)) {
            const key = t.gpa.dupe(u8, tag) catch return;
            t.tags.put(t.gpa, key, .empty) catch t.gpa.free(key);
        };
    }
};

// ---- Substitution ----

pub fn appendQuoted(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    try ztcl.value.appendElement(a, out, s, true);
}

/// A field quoted as one word with backslashes and no braces, as Tk quotes
/// the `%` fields: "foo bar" is `foo\ bar`, which gives "foo bar" in a
/// word in double quotes too. An empty field is `{}`.
fn appendField(a: std.mem.Allocator, out: *std.ArrayList(u8), s: []const u8) !void {
    if (s.len == 0) return out.appendSlice(a, "{}");
    for (s, 0..) |c, i| switch (c) {
        ' ', ';', '$', '[', ']', '{', '}', '"', '\\' => try out.appendSlice(a, &.{ '\\', c }),
        '\n' => try out.appendSlice(a, "\\n"),
        '\t' => try out.appendSlice(a, "\\t"),
        '\r' => try out.appendSlice(a, "\\r"),
        11 => try out.appendSlice(a, "\\v"),
        12 => try out.appendSlice(a, "\\f"),
        '#' => if (i == 0) try out.appendSlice(a, "\\#") else try out.append(a, c),
        else => try out.append(a, c),
    };
}

/// Replaces the `%` fields of a script.
pub fn substitute(gpa: std.mem.Allocator, script: []const u8, ev: *const WidgetEvent) ![]u8 {
    return substituteAs(gpa, script, ev, false);
}

/// `substitute`; with `raw`, a field is its value with no quotes, for a
/// word of a list.
fn substituteAs(gpa: std.mem.Allocator, script: []const u8, ev: *const WidgetEvent, raw: bool) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    while (i < script.len) : (i += 1) {
        const c = script[i];
        if (c != '%' or i + 1 >= script.len) {
            try out.append(gpa, c);
            continue;
        }
        i += 1;
        const f = script[i];
        const is_key = isKeyType(ev.type);
        const is_button = isButtonType(ev.type);
        const wheel = ev.type == .mouse_wheel or ev.type == .touchpad_scroll;
        const has_xy = is_button or is_key or wheel or ev.type == .motion or ev.type == .enter or ev.type == .leave or ev.type == .configure or ev.type == .virtual or ev.type == .expose or ev.type == .gravity or ev.type == .reparent or ev.type == .create;
        const has_state = is_button or is_key or wheel or ev.type == .motion or ev.type == .enter or ev.type == .leave or ev.type == .virtual;
        // Only the events of X with x_root and y_root have a place on the screen.
        const has_root = has_state;
        const has_size = ev.type == .configure or ev.type == .expose or ev.type == .create;
        const crossing = ev.type == .enter or ev.type == .leave or ev.type == .focus_in or ev.type == .focus_out;
        switch (f) {
            '%' => try out.append(gpa, '%'),
            'W' => try field(gpa, &out, raw, ev.widget.path),
            'x' => if (has_xy) try out.print(gpa, "{d}", .{ev.x}) else try out.appendSlice(gpa, "??"),
            'y' => if (has_xy) try out.print(gpa, "{d}", .{ev.y}) else try out.appendSlice(gpa, "??"),
            // The core keeps the place in the window; Tcl gets the screen.
            'X' => if (has_root) try out.print(gpa, "{d}", .{ev.root_x +| @import("wm.zig").rootOffset(ev.widget.app, ev.widget).x}) else try out.appendSlice(gpa, "??"),
            'Y' => if (has_root) try out.print(gpa, "{d}", .{ev.root_y +| @import("wm.zig").rootOffset(ev.widget.app, ev.widget).y}) else try out.appendSlice(gpa, "??"),
            'b' => if (is_button) try out.print(gpa, "{d}", .{ev.button}) else try out.appendSlice(gpa, "??"),
            'k' => if (is_key) try out.print(gpa, "{d}", .{ev.keycode}) else try out.appendSlice(gpa, "??"),
            // A key with no key symbol, such as one of `-keycode -1`, is "??".
            'K' => if (is_key and ev.keysym == 0) try out.appendSlice(gpa, "??") else if (is_key) {
                var name_buf: [12]u8 = undefined;
                const name = if (ev.widget.app.it.tcl9()) keysym.toName9(ev.keysym, &name_buf) else keysym.toName(ev.keysym);
                // In Tcl 9, the name of a key can be its character, such as `{`.
                if (name) |n| try field(gpa, &out, raw, n) else try out.print(gpa, "{d}", .{ev.keysym});
            } else try out.appendSlice(gpa, "??"),
            'A' => if (is_key) try field(gpa, &out, raw, ev.text) else try out.appendSlice(gpa, "??"),
            's' => if (ev.state_name.len > 0) try out.appendSlice(gpa, ev.state_name) else if (has_state) try out.print(gpa, "{d}", .{ev.state orelse @as(u16, @bitCast(ev.mods))}) else try out.appendSlice(gpa, "??"),
            't' => if (has_state or ev.type == .property) try out.print(gpa, "{d}", .{ev.time_ms}) else try out.appendSlice(gpa, "??"),
            'T' => try out.print(gpa, "{d}", .{@backingInt(ev.type)}),
            'h' => if (has_size) try out.print(gpa, "{d}", .{ev.height}) else try out.appendSlice(gpa, "??"),
            'w' => if (has_size) try out.print(gpa, "{d}", .{ev.width}) else try out.appendSlice(gpa, "??"),
            '#' => try out.print(gpa, "{d}", .{ev.serial}),
            'M' => try out.print(gpa, "{d}", .{ev.widget.app.bind_matched}),
            // The send_event field of bind.n: 0, as ztk sends no events
            // of other clients.
            'E' => try out.append(gpa, if (ev.send_event) '1' else '0'),
            // The focus field of an Enter or Leave event.
            'f' => if (ev.type == .enter or ev.type == .leave) try out.append(gpa, if (ev.focus orelse false) '1' else '0') else try out.appendSlice(gpa, "??"),
            'a' => if (ev.above.len > 0) try out.appendSlice(gpa, ev.above) else try out.appendSlice(gpa, "??"),
            'B' => if (ev.border) |b| try out.print(gpa, "{d}", .{b}) else try out.appendSlice(gpa, "??"),
            'c' => if (ev.expose_count) |c2| try out.print(gpa, "{d}", .{c2}) else try out.appendSlice(gpa, "??"),
            'i' => try out.print(gpa, "0x{x}", .{widget_mod.windowId(ev.widget)}),
            'm' => if (ev.mode.len > 0) try out.appendSlice(gpa, ev.mode) else try out.appendSlice(gpa, "??"),
            'o' => if (ev.override) |o| try out.append(gpa, if (o) '1' else '0') else try out.appendSlice(gpa, "??"),
            'p' => if (ev.place.len > 0) try out.appendSlice(gpa, ev.place) else try out.appendSlice(gpa, "??"),
            'R' => if (ev.root_id.len > 0) try out.appendSlice(gpa, ev.root_id) else if (has_state) try out.append(gpa, f) else try out.appendSlice(gpa, "??"),
            'S' => if (ev.sub_id.len > 0) try out.appendSlice(gpa, ev.sub_id) else if (has_state) try out.append(gpa, f) else try out.appendSlice(gpa, "??"),
            'N' => if (is_key) try out.print(gpa, "{d}", .{ev.keysym}) else try out.appendSlice(gpa, "??"),
            'D' => if (ev.type == .touchpad_scroll) {
                try out.print(gpa, "{d}", .{ev.touch});
            } else if (wheel) {
                if (ev.delta == @trunc(ev.delta)) try out.print(gpa, "{d}", .{@as(i64, @intFromFloat(ev.delta))}) else try out.print(gpa, "{d}", .{ev.delta});
            } else if (ev.type == .virtual) try field(gpa, &out, raw, ev.data) else try out.appendSlice(gpa, "??"),
            'd' => if (crossing and ev.detail.len > 0) try out.appendSlice(gpa, ev.detail) else if (ev.type == .virtual) try field(gpa, &out, raw, ev.data) else try out.appendSlice(gpa, "??"),
            else => try out.append(gpa, f),
        }
    }
    return out.toOwnedSlice(gpa);
}

fn field(gpa: std.mem.Allocator, out: *std.ArrayList(u8), raw: bool, v: []const u8) !void {
    if (raw) return out.appendSlice(gpa, v);
    return appendField(gpa, out, v);
}

// ---- Delivery ----

const Code = enum { ok, brk, cont, err };

/// True for Control with b, f, n, or p, the keys of Emacs that move the
/// insert cursor, when the app binds the key too: `bind . <Control-n>` for
/// a new window then does not also move the cursor (ztk#2503).
fn leftToApp(app: *App, tag: []const u8, e: *const Entry, ev: *const WidgetEvent) bool {
    if (ev.type != .key_press or e.pattern.type != .virtual or !ev.mods.control or ev.mods.mod1) return false;
    if (ev.keysym > 0x7f or std.mem.indexOfScalar(u8, "bfnp", @intCast(ev.keysym)) == null or !std.mem.eql(u8, tag, ev.widget.tk_class)) return false;
    for ([_][]const u8{ "PrevChar", "NextChar", "PrevLine", "NextLine" }) |n| {
        if (std.mem.eql(u8, n, e.pattern.virtual)) return appBindsKey(app, ev, &.{tag});
    }
    return false;
}

fn runEntry(app: *App, e: *Entry, ev: *const WidgetEvent) Code {
    app.hub.scripts +%= 1;
    if (e.parts) |pp| return runParts(app, pp, ev);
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
        const text = substitute(app.gpa, e.script, ev) catch return .err;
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

/// Runs the parts of a binding in order, at the global level, until one
/// breaks or fails. A command value gets its field words as words with
/// the values of the event, and its command runs with no parse.
fn runParts(app: *App, parts: []const Value, ev: *const WidgetEvent) Code {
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
    // A script can change the binding while it runs: the parts stay in
    // the arena of the call.
    const copy = it.alloc().dupe(Value, parts) catch return .err;
    for (copy) |v| {
        const sc = partScript(it, v, ev) catch |err| return handle(app, err);
        _ = it.evalScript(sc) catch |err| {
            const code = handle(app, err);
            if (code != .ok) return code;
        };
    }
    return .ok;
}

fn partScript(it: *ztcl.Interp, v: Value, ev: *const WidgetEvent) ztcl.Error!*ztcl.interp.Script {
    const a = it.alloc();
    if (!it.holdsCommandValue(v)) {
        const text = try it.str(v);
        if (std.mem.indexOfScalar(u8, text, '%') == null) return it.scriptOfText(text);
        return it.compile(try substituteAs(a, text, ev, false));
    }
    if (v != .list) return it.heldScript(v);
    const items = v.list.items();
    const out = try a.alloc(Value, items.len);
    for (items, out, 0..) |x, *o, k| {
        o.* = x;
        if (k == 0 or x != .str or std.mem.indexOfScalar(u8, x.str, '%') == null) continue;
        o.* = .{ .str = try substituteAs(a, x.str, ev, true) };
    }
    return it.heldScript(try ztcl.value.newList(a, out));
}

fn handle(app: *App, err: ztcl.Error) Code {
    switch (err) {
        error.TclBreak => return .brk,
        error.TclContinue => return .cont,
        error.TclReturn => return .ok,
        else => {
            // The trace ends with the line of Tk for a binding
            // (TkBindEventProc of tkBind.c).
            const it = app.it;
            if (err == error.TclError and it.err.active) it.err.info.appendSlice(it.alloc(), "\n    (command bound to event)") catch {};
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
    // A menu has no tag of its toplevel, as in Tk.
    if (!w.isToplevel() and !w.class.no_toplevel_tag) {
        buf[n] = w.toplevelPath();
        n += 1;
    }
    buf[n] = "all";
    n += 1;
    return buf[0..n];
}

/// True when a tag of the widget of `ev` has a binding that matches it.
/// A wheel binding of the class that does nothing now does not count.
pub fn bound(app: *App, ev: *const WidgetEvent) bool {
    var buf: [4][]const u8 = undefined;
    for (tagsOf(ev.widget, &buf)) |tag| {
        const e = app.bindings.matchEntry(tag, ev) orelse continue;
        if (idleWheel(ev, tag, e)) continue;
        return true;
    }
    return false;
}

/// True when `e` is the wheel or touchpad binding of the class of the
/// widget, and it does nothing for the widget now.
fn idleWheel(ev: *const WidgetEvent, tag: []const u8, e: *const Entry) bool {
    if (ev.type != .mouse_wheel and ev.type != .touchpad_scroll) return false;
    if (!std.mem.eql(u8, tag, ev.widget.tk_class)) return false;
    const idle = ev.widget.class.idle_wheel orelse return false;
    return idle(ev.widget, e.script);
}

/// True when a tag of the widget of `ev` other than a tag of `classes`
/// has a binding of the app for the key of `ev`: a pattern with the key or
/// with a modifier, or a virtual event with such a sequence. The binding
/// of `all` that opens a menu with Alt is one of ztk and does not count.
pub fn appBindsKey(app: *App, ev: *const WidgetEvent, classes: []const []const u8) bool {
    var buf: [4][]const u8 = undefined;
    next: for (tagsOf(ev.widget, &buf)) |tag| {
        for (classes) |c| if (std.mem.eql(u8, c, tag)) continue :next;
        const e = app.bindings.matchEntry(tag, ev) orelse continue;
        const p = e.pattern;
        if (p.type != .virtual and p.detail == 0 and @as(u16, @bitCast(p.mods)) == 0) continue;
        if (p.detail == 0 and std.mem.startsWith(u8, e.script, "::ztk::priv::menu alt ")) continue;
        return true;
    }
    return false;
}

/// True when a tag of the widget other than `skip` binds the event.
pub fn boundBeside(app: *App, ev: *const WidgetEvent, skip: []const u8) bool {
    var buf: [4][]const u8 = undefined;
    for (tagsOf(ev.widget, &buf)) |tag| {
        if (!std.mem.eql(u8, tag, skip) and app.bindings.matchEntry(tag, ev) != null) return true;
    }
    return false;
}

/// The form that a scroll of a trackpad takes (ztk#2426): the first tag
/// of the widget that binds `<TouchpadScroll>` (`touch`) or `<MouseWheel>`
/// (`wheel`) decides, so a `<MouseWheel>` binding of the widget comes
/// before a `<TouchpadScroll>` binding of its class. A tag that binds
/// both takes the event as `<TouchpadScroll>`. A binding of the class that
/// does nothing now does not count.
pub const ScrollForm = enum { touch, wheel, none };

pub fn scrollForm(app: *App, touch: *const WidgetEvent, wheel: *const WidgetEvent) ScrollForm {
    var buf: [4][]const u8 = undefined;
    for (tagsOf(touch.widget, &buf)) |tag| {
        if (app.bindings.matchEntry(tag, touch)) |e| if (!idleWheel(touch, tag, e)) return .touch;
        if (app.bindings.matchEntry(tag, wheel)) |e| if (!idleWheel(wheel, tag, e)) return .wheel;
    }
    return .none;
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
    // A widget of a dialog of ztk runs no binding of a script, and takes
    // only the input of the backend (capask.zig).
    if (w.sealed) {
        if (app.synthetic == 0) @import("capask.zig").deliver(app, ev);
        return;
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
    // A binding can deliver another event: it keeps its own count of %M.
    const saved = app.bind_matched;
    defer app.bind_matched = saved;
    var matched: u32 = 0;
    for (local) |tag| {
        // Only the Destroy event reaches a widget that is not alive.
        if (!w.alive() and ev.type != .destroy) return;
        const e = app.bindings.matchEntry(tag, ev) orelse continue;
        if (leftToApp(app, tag, e, ev)) continue;
        if (app.dbg.trace.mask != 0) debug.binding(app, w, tag, e.pattern, e.script);
        app.bind_matched = matched;
        matched += 1;
        const code = runEntry(app, e, ev);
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
    // A binding can deliver another event: it keeps its own count.
    const saved = app.bind_matched;
    defer app.bind_matched = saved;
    var matched: u32 = 0;
    for (tags) |tag| {
        if (!ev.widget.alive()) return;
        const e = table.matchEntry(tag, ev) orelse continue;
        app.bind_matched = matched;
        matched += 1;
        switch (runEntry(app, e, ev)) {
            .brk, .err => return,
            .cont, .ok => {},
        }
    }
}

// ---- The commands ----

/// A sequence of a virtual event from `event add`.
pub const VirtualDef = struct { name: []u8, pattern: Pattern };

pub fn freeVirtual(gpa: std.mem.Allocator, d: VirtualDef) void {
    gpa.free(d.name);
    d.pattern.free(gpa);
}

/// The keys of the standard virtual events of Tk (ztk#2557). The classes
/// bind the events, so `event delete` takes a key from each of them.
const standard_events =
    \\event add <<Cut>> <Control-Key-x> <Control-Lock-Key-X>
    \\event add <<Copy>> <Control-Key-c> <Control-Lock-Key-C>
    \\event add <<Paste>> <Control-Key-v> <Control-Lock-Key-V>
    \\event add <<Undo>> <Control-Key-z> <Control-Lock-Key-Z>
    \\event add <<Redo>> <Control-Key-Z> <Control-Lock-Key-z> <Control-Key-y> <Control-Lock-Key-Y>
    \\event add <<SelectAll>> <Control-Key-slash>
    \\event add <<SelectNone>> <Control-Key-backslash>
    \\event add <<PrevChar>> <Key-Left>
    \\event add <<NextChar>> <Key-Right>
    \\event add <<SelectPrevChar>> <Shift-Key-Left>
    \\event add <<SelectNextChar>> <Shift-Key-Right>
    \\event add <<PrevWord>> <Control-Key-Left>
    \\event add <<NextWord>> <Control-Key-Right>
    \\event add <<SelectPrevWord>> <Control-Shift-Key-Left>
    \\event add <<SelectNextWord>> <Control-Shift-Key-Right>
    \\event add <<LineStart>> <Key-Home>
    \\event add <<LineEnd>> <Key-End> <Control-Key-e> <Control-Lock-Key-E>
    \\event add <<SelectLineStart>> <Shift-Key-Home>
    \\event add <<SelectLineEnd>> <Shift-Key-End>
    \\event add <<PrevLine>> <Key-Up>
    \\event add <<NextLine>> <Key-Down>
    \\event add <<SelectPrevLine>> <Shift-Key-Up>
    \\event add <<SelectNextLine>> <Shift-Key-Down>
    \\event add <<NextWindow>> <Key-Tab>
    \\event add <<PrevWindow>> <Shift-Key-Tab> <Key-ISO_Left_Tab>
    \\event add <<ContextMenu>> <Button-3>
;

/// Those of Linux and Windows.
const pc_events =
    \\event add <<Cut>> <Shift-Key-Delete>
    \\event add <<Copy>> <Control-Key-Insert>
    \\event add <<Paste>> <Shift-Key-Insert>
    \\event add <<PrevPara>> <Control-Key-Up>
    \\event add <<NextPara>> <Control-Key-Down>
    \\event add <<SelectPrevPara>> <Control-Shift-Key-Up>
    \\event add <<SelectNextPara>> <Control-Shift-Key-Down>
    \\event add <<ToggleSelection>> <Control-Button-1>
;

/// Those of Tk on X11. The keys that ztk leaves out are Control-w and
/// Meta-w, and Control-y, which is Redo.
const linux_events =
    \\event add <<Cut>> <Key-F20>
    \\event add <<Copy>> <Key-F16>
    \\event add <<Paste>> <Key-F18>
    \\event add <<PasteSelection>> <ButtonRelease-2>
    \\event add <<PrevChar>> <Control-Key-b> <Control-Lock-Key-B>
    \\event add <<NextChar>> <Control-Key-f> <Control-Lock-Key-F>
    \\event add <<SelectPrevChar>> <Control-Key-B> <Control-Lock-Key-b>
    \\event add <<SelectNextChar>> <Control-Key-F> <Control-Lock-Key-f>
    \\event add <<LineStart>> <Control-Key-a> <Control-Lock-Key-A>
    \\event add <<SelectLineStart>> <Control-Key-A> <Control-Lock-Key-a>
    \\event add <<SelectLineEnd>> <Control-Key-E> <Control-Lock-Key-e>
    \\event add <<PrevLine>> <Control-Key-p> <Control-Lock-Key-P>
    \\event add <<NextLine>> <Control-Key-n> <Control-Lock-Key-N>
    \\event add <<SelectPrevLine>> <Control-Key-P> <Control-Lock-Key-p>
    \\event add <<SelectNextLine>> <Control-Key-N> <Control-Lock-Key-n>
;

/// Control-a selects all in the Windows look.
const win_events =
    \\event add <<SelectAll>> <Control-Key-a> <Control-Lock-Key-A>
;

/// The keys of the text system of Cocoa: Command is Mod1 and Option Mod2.
const mac_events =
    \\event add <<Cut>> <Command-Key-x>
    \\event add <<Copy>> <Command-Key-c>
    \\event add <<Paste>> <Command-Key-v>
    \\event add <<Undo>> <Command-Key-z>
    \\event add <<Redo>> <Command-Key-Z>
    \\event add <<SelectAll>> <Command-Key-a>
    \\event add <<PrevChar>> <Control-Key-b>
    \\event add <<NextChar>> <Control-Key-f>
    \\event add <<PrevWord>> <Option-Key-Left>
    \\event add <<NextWord>> <Option-Key-Right>
    \\event add <<SelectPrevWord>> <Option-Shift-Key-Left>
    \\event add <<SelectNextWord>> <Option-Shift-Key-Right>
    \\event add <<LineStart>> <Command-Key-Left> <Control-Key-a>
    \\event add <<LineEnd>> <Command-Key-Right>
    \\event add <<SelectLineStart>> <Command-Shift-Key-Left>
    \\event add <<SelectLineEnd>> <Command-Shift-Key-Right>
    \\event add <<PrevLine>> <Control-Key-p> <Control-Key-Up>
    \\event add <<NextLine>> <Control-Key-n> <Control-Key-Down>
    \\event add <<SelectPrevLine>> <Control-Shift-Key-Up>
    \\event add <<SelectNextLine>> <Control-Shift-Key-Down>
    \\event add <<PrevPara>> <Option-Key-Up>
    \\event add <<NextPara>> <Option-Key-Down>
    \\event add <<SelectPrevPara>> <Option-Shift-Key-Up>
    \\event add <<SelectNextPara>> <Option-Shift-Key-Down>
    \\event add <<ToggleSelection>> <Command-Button-1>
;

/// Defines the standard virtual events with the keys of the look.
pub fn registerEvents(app: *App) !void {
    const look = app.platform.nativeLook() orelse "";
    const lists: [3][]const u8 = if (std.mem.eql(u8, look, "windows"))
        .{ standard_events, pc_events, win_events }
    else if (std.mem.eql(u8, look, "macos") or app.host_mac)
        .{ standard_events, mac_events, "" }
    else
        .{ standard_events, pc_events, linux_events };
    for (lists) |l| if (l.len > 0) {
        _ = try app.it.eval(l);
    };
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
    if (!it.tcl9()) app.bindings.dropNine(tag) catch return error.OutOfMemory;
    if (argv.len == 2) {
        const pats = try app.bindings.list(tag, a);
        const items = try a.alloc(Value, pats.len);
        for (pats, items) |p, *slot| {
            var buf: [512]u8 = undefined;
            slot.* = .{ .str = try a.dupe(u8, formatPattern(p, &buf)) };
        }
        return ztcl.value.wrapList(a, items);
    }
    // A query, or a delete with an empty script, of a pattern that does
    // not parse gives an empty string, as in Tk (bind.test 1.5 and 1.10).
    const quiet = argv.len == 3 or (try it.str(argv[3])).len == 0;
    const p = parsePattern(it, try it.str(argv[2])) catch |e| {
        if (quiet and e == error.TclError) return Value.empty;
        return e;
    };
    if (argv.len == 3) {
        const v = app.bindings.getValue(tag, p) orelse return Value.empty;
        if (it.holdsCommandValue(v)) return v;
        return .{ .str = try a.dupe(u8, try it.str(v)) };
    }
    app.bindings.setValue(it, tag, p, argv[3]) catch return error.OutOfMemory;
    return Value.empty;
}

pub fn cmdBindtags(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2 or argv.len > 3) return it.wrongArgs("bindtags window ?taglist?");
    const path = try it.str(argv[1]);
    const w = app.lookup(path) orelse return options.badWindow(it, path);
    const a = it.alloc();
    if (argv.len == 2) {
        var buf: [4][]const u8 = undefined;
        const tags = tagsOf(w, &buf);
        const items = try a.alloc(Value, tags.len);
        for (tags, items) |t, *slot| slot.* = .{ .str = try a.dupe(u8, t) };
        return ztcl.value.wrapList(a, items);
    }
    // A list that does not parse leaves the default tags, as in Tk.
    const parts = it.list(argv[2]) catch |e| {
        w.setBindtags(&.{}, it) catch return error.OutOfMemory;
        return e;
    };
    w.setBindtags(parts, it) catch return error.OutOfMemory;
    return Value.empty;
}
