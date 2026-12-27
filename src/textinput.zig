//! The state of the input method, for the backend and for the widgets.
//! After each flush, `sync` gives the backend the text widget that has
//! the focus (an entry, a spinbox, a combobox, or a text) and its rectangle in
//! logical pixels of its window, or turns the input method off. The
//! backend hears only of a change. The rectangle is the box of the
//! widget: the caret position is known only to the paint code of the
//! entry. `preedit` keeps the composition text of the last `preedit`
//! event and the widget that had the focus then, for a widget that draws
//! it. A `commit` event becomes key events in `dispatch.zig`. For a
//! backend with `textContext` (a soft keyboard), `sync` also gives the
//! text around the insert cursor, from the `get` and `index insert` of
//! the widget, when it changed. For a backend with `textSelection` (the
//! Services of macOS), `sync` gives the selected text of the widget and
//! whether it accepts typed text, when they changed, and an empty text when
//! no text widget has the focus. For a backend with `textCaret` (the
//! candidates of an input method on iOS and Windows), `sync` gives the box of the
//! insert cursor from `bbox insert` of the widget, when it changed.
//! A widget with `wants_text` of its class (a web view on iOS) turns the
//! input method on while the hook says so; it has no text, caret, or
//! selection for the backend.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const geom = @import("base/geom.zig");
const App = @import("app.zig").App;
const Widget = @import("widget.zig").Widget;
const keyboard = @import("osk/keyboard.zig");

pub const State = struct {
    /// The window, the state, and the rectangle that the backend has.
    win: ?*const anyopaque = null,
    on: bool = false,
    rect: geom.Rect = .{},
    /// The composition text and its caret, in bytes.
    preedit: std.ArrayListUnmanaged(u8) = .empty,
    preedit_caret: u32 = 0,
    preedit_widget: ?*Widget = null,
    /// The hash of the last text of `textContext`, with its widget.
    context_hash: u64 = 0,
    /// The last rectangle of `textCaret`, and its window.
    caret: geom.Rect = .{},
    caret_win: ?*const anyopaque = null,
    /// The hash of the last selection of `textSelection`, and its window.
    selection_hash: u64 = 0,
    selection_win: ?*const anyopaque = null,

    pub fn deinit(s: *State, gpa: std.mem.Allocator) void {
        s.preedit.deinit(gpa);
    }

    /// A widget that is deleted must not stay in the state.
    pub fn forget(s: *State, w: *const Widget) void {
        if (s.preedit_widget == w) s.preedit_widget = null;
    }

    /// A window that the backend destroys must not stay in the state.
    pub fn forgetWindow(s: *State, win: *const anyopaque) void {
        if (s.win == win) {
            s.win = null;
            s.on = false;
        }
        if (s.selection_win == win) {
            s.selection_win = null;
            s.selection_hash = 0;
        }
        if (s.caret_win == win) s.caret_win = null;
    }
};

/// True while the class hook `wants_text` says the widget takes typed text.
pub fn wantsText(w: *const Widget) bool {
    const hook = w.class.wants_text orelse return false;
    return hook(w);
}

/// True for a widget for typed text: an entry, a spinbox, a combobox, or a text.
pub fn isTextWidget(w: *const Widget) bool {
    const r = w.class.role;
    return std.mem.eql(u8, r, "text field") or std.mem.eql(u8, r, "spin button") or std.mem.eql(u8, r, "combo box") or std.mem.eql(u8, r, "text area");
}

/// The box of a widget in logical pixels of its toplevel, where the
/// widget is in the layout. `shownBox` gives where it shows.
pub fn boxInWindow(w: *const Widget) geom.Rect {
    var r: geom.Rect = .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h };
    var cur: ?*const Widget = w;
    while (cur) |c| : (cur = c.parent) {
        if (c.isToplevel()) break;
        r.x += c.geom.x;
        r.y += c.geom.y;
    }
    return r;
}

/// The box of a widget where it shows: above the keyboard (`lift.zig`).
fn shownBox(app: *App, w: *Widget) geom.Rect {
    var r = boxInWindow(w);
    r.y -= @import("lift.zig").paint(app, w.toplevel());
    return r;
}

/// Gives the backend the text widget with the focus, when it changed.
pub fn sync(app: *App) void {
    const s = &app.text_input;
    const f: ?*Widget = if (app.focus.current) |c| (if (c.alive() and (isTextWidget(c) or wantsText(c))) c else null) else null;
    const win = if (f) |w| app.winOf(w.toplevel()) else null;
    const text_widget = if (f) |w| isTextWidget(w) else false;
    syncSelection(app, if (text_widget) f else null, win);
    if (f == null) {
        if (!s.on) {
            // The keyboard of ztk showed with no text input (#2433).
            if (app.platform.system_soft_keyboard and app.osk.visible) if (app.osk.win) |w| keyboard.focus(app, @ptrCast(@alignCast(@constCast(w))), false, null);
            return;
        }
        s.on = false;
        if (s.win) |old| {
            app.platform.textInput(@ptrCast(@alignCast(@constCast(old))), false, s.rect);
            keyboard.focus(app, @ptrCast(@alignCast(@constCast(old))), false, null);
        }
        return;
    }
    const target = win orelse return;
    const rect = shownBox(app, f.?);
    if (text_widget) {
        syncContext(app, f.?, target);
        syncCaret(app, f.?, target, rect);
    }
    if (s.on and s.win == @as(*const anyopaque, target) and std.meta.eql(s.rect, rect)) return;
    // The input method of the window that had it before goes off first.
    if (s.on) if (s.win) |old| if (old != @as(*const anyopaque, target)) app.platform.textInput(@ptrCast(@alignCast(@constCast(old))), false, s.rect);
    // The keyboard of ztk shows first: with it, a backend whose system
    // shows a keyboard of its own for a text field gets no text input,
    // so the two keyboards do not show at once (#2433).
    keyboard.focus(app, target, true, f.?);
    if (app.platform.system_soft_keyboard and app.osk.visible) {
        if (s.on) if (s.win) |old| app.platform.textInput(@ptrCast(@alignCast(@constCast(old))), false, s.rect);
        s.on = false;
        return;
    }
    s.* = .{ .win = target, .on = true, .rect = rect, .preedit = s.preedit, .preedit_caret = s.preedit_caret, .preedit_widget = s.preedit_widget, .context_hash = s.context_hash, .caret = s.caret, .caret_win = s.caret_win, .selection_hash = s.selection_hash, .selection_win = s.selection_win };
    app.platform.ownKeyboard(target, keyboard.enabled(app));
    app.platform.textInput(target, true, rect);
}

/// The text of a script of the widget command, in `buf`, or null on an
/// error. The script runs at the global level, as a callback does, and
/// leaves the result of the interp as it was.
fn evalText(app: *App, script: []const u8, buf: []u8) ?[]const u8 {
    const it = app.it;
    const saved_frame = it.frame;
    const saved_ns = it.ns;
    const saved_result = it.result;
    it.frame = &it.global;
    it.ns = "";
    app.enter();
    defer {
        it.frame = saved_frame;
        it.ns = saved_ns;
        it.result = saved_result;
        app.leave();
    }
    const v = it.eval(script) catch return null;
    const text = it.str(v) catch return null;
    const n = @min(text.len, buf.len);
    @memcpy(buf[0..n], text[0..n]);
    return buf[0..n];
}

/// Gives a backend with `textContext` the text around the insert cursor
/// of the focused text widget, up to 256 characters on each side, when
/// it changed.
fn syncContext(app: *App, w: *Widget, target: *@import("platform/platform.zig").Window) void {
    if (!app.platform.hasTextContext()) return;
    const s = &app.text_input;
    const a = app.gpa;
    const p = w.path;
    const is_text = std.mem.eql(u8, w.class.role, "text area");
    const before_script = (if (is_text)
        std.fmt.allocPrint(a, "{{{s}}} get {{insert - 256 chars}} insert", .{p})
    else
        std.fmt.allocPrint(a, "string range [{{{s}}} get] [expr {{max(0, [{{{s}}} index insert] - 256)}}] [expr {{[{{{s}}} index insert] - 1}}]", .{ p, p, p })) catch return;
    defer a.free(before_script);
    const after_script = (if (is_text)
        std.fmt.allocPrint(a, "{{{s}}} get insert {{insert + 256 chars}}", .{p})
    else
        std.fmt.allocPrint(a, "string range [{{{s}}} get] [{{{s}}} index insert] [expr {{[{{{s}}} index insert] + 255}}]", .{ p, p, p })) catch return;
    defer a.free(after_script);
    var bb: [1024]u8 = undefined;
    var ab: [1024]u8 = undefined;
    const before = evalText(app, before_script, &bb) orelse return;
    const after = evalText(app, after_script, &ab) orelse return;
    var h = std.hash.Wyhash.init(@intFromPtr(w));
    h.update(before);
    h.update(&.{0});
    h.update(after);
    const sum = h.final();
    if (s.context_hash == sum) return;
    s.context_hash = sum;
    app.platform.textContext(target, before, after);
}

/// Gives a backend with `textCaret` the box of the insert cursor of the
/// focused text widget, from its `bbox insert`, when it changed. `box` is
/// the box of the widget in its window.
fn syncCaret(app: *App, w: *Widget, target: *@import("platform/platform.zig").Window, box: geom.Rect) void {
    if (!app.platform.hasTextCaret()) return;
    const s = &app.text_input;
    var sb: [300]u8 = undefined;
    const script = std.fmt.bufPrint(&sb, "{{{s}}} bbox insert", .{w.path}) catch return;
    var rb: [64]u8 = undefined;
    const text = evalText(app, script, &rb) orelse return;
    var r: geom.Rect = .{};
    var parts = std.mem.tokenizeScalar(u8, text, ' ');
    var n: usize = 0;
    var v: [4]i32 = undefined;
    while (parts.next()) |p| : (n += 1) {
        if (n == 4) break;
        v[n] = std.fmt.parseInt(i32, p, 10) catch return;
    }
    // An empty box: the cursor is out of view.
    if (n == 4) r = .{ .x = box.x + v[0], .y = box.y + v[1], .w = 0, .h = v[3] };
    if (s.caret_win == @as(*const anyopaque, target) and std.meta.eql(s.caret, r)) return;
    s.caret = r;
    s.caret_win = target;
    app.platform.textCaret(target, r);
}

/// The longest selection that the Services get, in bytes.
const selection_max = 64 * 1024;

/// Gives a backend with `textSelection` the selected text of the focused
/// text widget and whether it accepts typed text, when they changed. The
/// window that had a selection before gets an empty one.
fn syncSelection(app: *App, f: ?*Widget, win: ?*@import("platform/platform.zig").Window) void {
    if (!app.platform.hasTextSelection()) return;
    const s = &app.text_input;
    const a = app.gpa;
    var text: []const u8 = "";
    var editable = false;
    const buf = a.alloc(u8, selection_max) catch return;
    defer a.free(buf);
    if (f) |w| if (win != null) {
        const p = w.path;
        const is_text = std.mem.eql(u8, w.class.role, "text area");
        const sel_script = (if (is_text)
            std.fmt.allocPrint(a, "if {{[{{{s}}} tag ranges sel] eq {{}}}} {{}} else {{{{{s}}} get sel.first sel.last}}", .{ p, p })
        else
            std.fmt.allocPrint(a, "if {{![{{{s}}} selection present]}} {{}} else {{string range [{{{s}}} get] [{{{s}}} index sel.first] [expr {{[{{{s}}} index sel.last] - 1}}]}}", .{ p, p, p, p })) catch return;
        defer a.free(sel_script);
        text = evalText(app, sel_script, buf) orelse "";
        const ed_script = std.fmt.allocPrint(a, "if {{[catch {{{{{s}}} instate readonly}} ro]}} {{expr {{[{{{s}}} cget -state] eq {{normal}}}}}} else {{expr {{!$ro && ![{{{s}}} instate disabled]}}}}", .{ p, p, p }) catch return;
        defer a.free(ed_script);
        var eb: [8]u8 = undefined;
        editable = std.mem.eql(u8, evalText(app, ed_script, &eb) orelse "0", "1");
    };
    var h = std.hash.Wyhash.init(@intFromPtr(win));
    h.update(text);
    h.update(&.{@intFromBool(editable)});
    const sum = h.final();
    if (s.selection_hash == sum) return;
    s.selection_hash = sum;
    // The window that had the selection before has none now.
    if (s.selection_win) |old| if (win == null or old != @as(*const anyopaque, win.?)) app.platform.textSelection(@ptrCast(@alignCast(@constCast(old))), "", false);
    s.selection_win = win;
    if (win) |target| app.platform.textSelection(target, text, editable);
}

/// Keeps the composition text of a `preedit` event for the widget with the focus.
pub fn setPreedit(app: *App, text: []const u8, caret: u32) void {
    const s = &app.text_input;
    s.preedit.clearRetainingCapacity();
    s.preedit.appendSlice(app.gpa, text) catch {};
    s.preedit_caret = @min(caret, @as(u32, @intCast(s.preedit.items.len)));
    s.preedit_widget = if (text.len == 0) null else app.focus.current;
    if (app.focus.current) |w| if (w.alive()) w.invalidate(.{ .style = false, .measure = false, .layout = false, .paint = true });
}
