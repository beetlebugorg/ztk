//! The keyboard focus. The App has one `Focus` for `.`. `current` is a
//! pointer, so a key event does not search the tree. `set` changes the
//! `focus` state bits and puts FocusOut and FocusIn on a queue that the
//! next pass of the loop gives, as the X server gives them to Tk after
//! the command returns. The window
//! that loses the keyboard keeps `current`, clears the `focus` bit, and
//! gets the `background` bit on the toplevel. When the keyboard moves to
//! the window of another toplevel, the focus goes to the last widget with
//! the focus in that toplevel (`State.focus_last` of `wm.zig`), or to the
//! toplevel, as in Tk. A move of the focus sends the events of the X
//! server for a move between two windows of a tree, with the detail of
//! each (`transition`): FocusOut from the old window up to the common
//! parent, then FocusIn from there down to the new one, as in the Xlib
//! manual, "Focus Events". The toplevels sit under one root, so a move
//! between two toplevels goes up and down each whole chain, and the
//! window that gains or loses the keyboard moves from or to that root.
//! Traversal follows the
//! depth-first order of the tree and stops at the widgets that accept
//! the focus. `Tab` and `Shift-Tab` call `::ztk::priv::focus_move`
//! through bindings on the tag `all`.
//!
//! A focus is visible or not (`:focus-visible`). The last input decides:
//! after a key press each widget that gets the focus shows it, and after a
//! press of a button of the pointer or of a finger none does, as in a
//! browser. A `focus` of a script follows the last input too. A key press
//! also shows the focus where it is. A widget for typed text shows its
//! focus at all times. Only the style reads the bit: the events, the
//! traversal, and the accessibility tree have the one state `focus`.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const ztcl = @import("ztcl");
const bind = @import("bind.zig");
const options = @import("options.zig");
const widget_mod = @import("widget.zig");
const App = @import("app.zig").App;
const Widget = widget_mod.Widget;
const Value = ztcl.Value;

pub const Focus = struct {
    /// The widget with the focus in the toplevel, or null.
    current: ?*Widget = null,
    /// True when the platform window has the keyboard.
    window_focused: bool = true,
    /// The focus moved while the window had no keyboard, as in a grab: its end
    /// tells the reader then.
    moved: bool = false,
    /// A toplevel embedded in a container of another app asked for the
    /// focus while this app had no keyboard: the next pass of the loop
    /// gives the focus to the container (`claimPass`).
    claim: bool = false,
};

/// The pass of the loop after a focus in an embedded toplevel: the app of
/// the container gives it the focus, as the window system moves the
/// keyboard in Tk.
pub fn claimPass(app: *App) void {
    if (!app.focus.claim) return;
    app.focus.claim = false;
    if (app.focus.window_focused) return;
    const n = app.focus.current orelse return;
    if (!n.alive()) return;
    if (@import("xembed.zig").claim(n.toplevel())) return;
    const c = app.wmOf(n.toplevel()).embed orelse return;
    if (c.app != app and c.alive() and c.app.focus.window_focused) set(c.app, c);
}

fn markStyle(w: *Widget) void {
    w.invalidate(.{ .style = true, .measure = false, .layout = false, .paint = true });
}

/// Gives the state `focus` to a widget, or removes it.
fn mark(w: *Widget, on: bool) void {
    w.state.focus = on;
    w.state.focus_visible = on and (w.app.hub.focus_shown or takesText(w));
    markStyle(w);
}

/// True for a widget for typed text, which shows its focus at all times. A
/// readonly combobox is a button that opens a list.
fn takesText(w: *const Widget) bool {
    const ti = @import("textinput.zig");
    if (ti.wantsText(w) or std.mem.eql(u8, w.class.role, "terminal")) return true;
    return ti.isTextWidget(w) and !(w.state.readonly and std.mem.eql(u8, w.class.role, "combo box"));
}

/// Shows or hides the focus where it is, after the last input, or after
/// a change of the state `readonly`.
pub fn refresh(w: *Widget) void {
    const now = w.state.focus and (w.app.hub.focus_shown or takesText(w));
    if (w.state.focus_visible == now) return;
    w.state.focus_visible = now;
    markStyle(w);
}

/// A press of a button of the pointer or of a finger: the next focus does
/// not show. The widget with the focus keeps its ring until the focus moves
/// or a script or a binding gives it the focus again.
pub fn pointerInput(app: *App) void {
    app.hub.focus_shown = false;
}

/// A press of a key: the next focus shows. A key that is not a shortcut
/// also shows the focus where it is. A modifier and a media key change
/// nothing.
pub fn keyInput(app: *App, sym: u32, mods: @import("base/event.zig").Mods) void {
    if (bind.isModifierKey(sym) or (sym >= 0xfe01 and sym <= 0xfe0f) or sym == 0xff7e or sym == 0xff7f) return;
    if (sym >= 0x10000000) return;
    app.hub.focus_shown = true;
    // Alt, Command, and the logo key start a shortcut with each key, and
    // Control with a character: Control-Tab and Control-Down navigate.
    if (mods.mod1 or mods.mod4 or (mods.control and sym > 0x20 and sym < 0xfe00)) return;
    if (app.focus.current) |c| if (c.alive()) refresh(c);
}

/// True when a mark of the focus inside a widget shows, such as the ring
/// of the active row of a list. The looks of Tk show it for each focus.
pub fn marksInside(w: *const Widget) bool {
    return if (w.app.classic_look) w.state.focus else w.state.focus_visible;
}

fn send(app: *App, t: bind.EventType, w: *Widget, detail: []const u8) void {
    var ev: bind.WidgetEvent = .{ .type = t, .widget = w, .serial = 0, .detail = detail };
    bind.deliver(app, &ev);
}

/// A FocusOut or FocusIn for the next pass of the loop (`App.focus_queue`).
/// The detail is one of the static names of `Detail`.
pub const Queued = struct { type: bind.EventType, path: []u8, detail: []const u8 = "" };

/// Puts the event on the queue of the next pass. With no memory, it
/// goes now.
fn post(app: *App, t: bind.EventType, w: *Widget, detail: []const u8) void {
    const path = app.gpa.dupe(u8, w.path) catch return send(app, t, w, detail);
    app.focus_queue.append(app.gpa, .{ .type = t, .path = path, .detail = detail }) catch {
        app.gpa.free(path);
        send(app, t, w, detail);
    };
}

/// The details of focus events (XFocusChangeEvent).
const Detail = struct {
    const ancestor = "NotifyAncestor";
    const virtual = "NotifyVirtual";
    const inferior = "NotifyInferior";
    const nonlinear = "NotifyNonlinear";
    const nonlinear_virtual = "NotifyNonlinearVirtual";
};

/// A window and its parents, up to its toplevel.
fn chain(w: ?*Widget, buf: []*Widget) []*Widget {
    var n: usize = 0;
    var p = w;
    while (p) |x| : (p = x.parent) {
        if (n == buf.len) break;
        buf[n] = x;
        n += 1;
        if (x.class.is_toplevel) break;
    }
    return buf[0..n];
}

/// Sends the FocusOut and FocusIn events of a move from `old` to `new`,
/// on the queue of the next pass with `queued`, else now. A null window
/// is the root above the toplevels. With `gone`, the old window is
/// deleted and `old` is its parent: the chain of the old window is that
/// of `old` shifted by one, and the deleted window gets no event.
fn transition(app: *App, old: ?*Widget, gone: bool, new: ?*Widget, queued: bool) void {
    var abuf: [64]*Widget = undefined;
    var bbuf: [64]*Widget = undefined;
    const ca = chain(old, &abuf);
    const cb = chain(new, &bbuf);
    var ci: ?usize = null;
    var cj: ?usize = null;
    outer: for (ca, 0..) |a, i| for (cb, 0..) |b, j| if (a == b) {
        ci = i;
        cj = j;
        break :outer;
    };
    const off: usize = @intFromBool(gone);
    const from_root = old == null;
    // The old window is a parent of the new one, or the reverse.
    const down = from_root or (ci != null and ci.? + off == 0);
    const up = new == null or (cj != null and cj.? == 0);
    const emit = struct {
        fn f(a: *App, t: bind.EventType, w: *Widget, d: []const u8, q: bool) void {
            if (!w.alive()) return;
            if (q) post(a, t, w, d) else send(a, t, w, d);
        }
    }.f;
    if (!down) {
        const stop = ci orelse ca.len;
        for (ca[0..stop], 0..) |w, i| {
            const d = if (up) (if (i + off == 0) Detail.ancestor else Detail.virtual) else if (i + off == 0) Detail.nonlinear else Detail.nonlinear_virtual;
            emit(app, .focus_out, w, d, queued);
        }
    } else if (!from_root) {
        emit(app, .focus_out, ca[0], Detail.inferior, queued);
    }
    const nw = new orelse return;
    if (up) return emit(app, .focus_in, nw, Detail.inferior, queued);
    const stop = if (from_root) cb.len else cj orelse cb.len;
    var j = stop;
    while (j > 0) {
        j -= 1;
        const d = if (down) (if (j == 0) Detail.ancestor else Detail.virtual) else if (j == 0) Detail.nonlinear else Detail.nonlinear_virtual;
        emit(app, .focus_in, cb[j], d, queued);
    }
}

/// Gives the events of the queue, in order. An event of a widget that is
/// gone is dropped. The events that a binding queues wait for the next
/// pass.
pub fn runQueued(app: *App) void {
    const n = app.focus_queue.items.len;
    if (n == 0) return;
    const items = app.gpa.dupe(Queued, app.focus_queue.items) catch return;
    defer app.gpa.free(items);
    app.focus_queue.replaceRangeAssumeCapacity(0, n, &.{});
    for (items) |e| {
        defer app.gpa.free(e.path);
        if (app.find(e.path)) |w| send(app, e.type, w, e.detail);
    }
}

/// Gives the focus to a widget. Sends FocusOut and FocusIn and changes
/// the state bits. Without the keyboard it only stores the widget. A
/// widget that has the focus shows or hides it after the last input.
pub fn set(app: *App, w: ?*Widget) void {
    const f = &app.focus;
    if (f.current == w) {
        if (w) |n| if (n.alive()) refresh(n);
        return;
    }
    const old = f.current;
    f.current = w;
    // A flex container with `overflow` scrolls the new focus into view.
    if (w) |n| if (n.alive()) @import("flex.zig").reveal(n);
    // Each toplevel keeps its last focus widget, for `focus -lastfor`.
    if (w) |n| if (n.alive()) {
        app.wmOf(n.toplevel()).focus_last = n;
    };
    if (app.dbg.trace.mask != 0) @import("debug.zig").focus(app, old, w);
    if (!f.window_focused) {
        f.moved = true;
        // A toplevel embedded in a container of another app: its focus
        // moves the focus of that app to the container, as the keyboard
        // of the window of Tk goes to the embedded window.
        if (w) |n| if (n.alive()) {
            const st = app.wmOf(n.toplevel());
            if (st.embed_remote != null) app.focus.claim = true;
            if (st.embed) |c| if (c.app != app) {
                app.focus.claim = true;
            };
        };
        return;
    }
    defer {
        if (old) |o| if (o.alive()) embedded(o, false);
        if (w) |n| if (n.alive() and f.current == n) embedded(n, true);
    }
    const o_live: ?*Widget = if (old) |o| (if (o.alive()) o else null) else null;
    const n_live: ?*Widget = if (w) |n| (if (n.alive() and f.current == n) n else null) else null;
    if (o_live) |o| {
        mark(o, false);
    }
    if (n_live) |n| {
        mark(n, true);
    }
    if (o_live != null or n_live != null) transition(app, o_live, false, n_live, true);
    if (w) |n| {
        if (n.alive() and f.current == n) {
            tellReader(app, n);
        }
    }
}

/// A container that holds a toplevel of another app of the hub, as with
/// `load {} Tk child` and `toplevel -use` in the child: the focus of the
/// container is the keyboard of that toplevel.
fn embedded(c: *Widget, focused: bool) void {
    if (@import("xembed.zig").focus(c, focused)) return;
    const top = @import("embed.zig").topIn(c) orelse return;
    if (top.app == c.app or !top.alive()) return;
    embeddedTop(top, focused);
}

/// The keyboard of an embedded toplevel comes or goes with the focus of
/// its container.
pub fn embeddedTop(top: *Widget, focused: bool) void {
    const f = &top.app.focus;
    if (focused) if (f.current == null or !f.current.?.alive() or f.current.?.toplevel() != top) {
        const last = top.app.wmOf(top).focus_last;
        const target = if (last) |l| (if (l.alive() and l.toplevel() == top) l else top) else top;
        if (f.window_focused) return set(top.app, target);
        f.current = target;
    };
    windowFocus(top.app, top, focused);
}

/// The screen readers of the system follow the focus: to `w`, when a
/// binding of the change left the focus there.
fn tellReader(app: *App, w: *Widget) void {
    if (!w.alive() or app.focus.current != w or !app.focus.window_focused) return;
    if (app.winOf(w.toplevel())) |win| app.platform.accessFocus(win, @import("a11y.zig").idFor(w));
}

/// The window of a toplevel gains or loses the keyboard.
pub fn windowFocus(app: *App, top: *Widget, focused: bool) void {
    windowFocusAt(app, top, focused, .{});
}

/// How a focus event of a window came.
pub const How = struct {
    /// The events go on the queue of the next pass, as Tk queues the focus
    /// events of an event that `event generate` gives to the wrapper of a
    /// toplevel.
    queued: bool = false,
    /// Another program grabs a key, or ends its grab. A screen reader does it
    /// for each of its keys on X11, and the person did not go anywhere: so
    /// the reader hears nothing of it.
    grab: bool = false,
};

/// `windowFocus`, for an event that came in another way.
pub fn windowFocusAt(app: *App, top: *Widget, focused: bool, how: How) void {
    const queued = how.queued;
    const f = &app.focus;
    if (focused) if (f.current) |c| if (c.alive() and c.toplevel() != top) {
        // The keyboard moved to another toplevel: its last focus widget
        // gets the focus. The old widget had its FocusOut at the loss of
        // its window, unless the gain came first.
        const old_top = c.toplevel();
        app.wmOf(old_top).focus_last = c;
        const last = app.wmOf(top).focus_last;
        const target = if (last) |l| (if (l.alive() and l.toplevel() == top) l else top) else top;
        const was = f.window_focused;
        if (was) {
            mark(c, false);
        }
        f.current = target;
        f.window_focused = true;
        old_top.state.background = true;
        markStyle(old_top);
        top.state.background = false;
        markStyle(top);
        mark(target, true);
        transition(app, if (was) c else null, false, target, queued);
        if (!how.grab or f.moved) tellReader(app, target);
        return;
    };
    // The loss of a window after the gain of another one changes nothing.
    if (!focused) if (f.current) |c| if (c.alive() and c.toplevel() != top) return;
    if (f.window_focused == focused) return;
    f.window_focused = focused;
    if (!focused) f.moved = false;
    const root = app.root orelse return;
    root.state.background = !focused;
    markStyle(root);
    const target = f.current orelse root;
    if (focused) {
        if (f.current) |c| {
            mark(c, true);
        }
        transition(app, null, false, target, queued);
        if (!how.grab or f.moved) tellReader(app, target);
    } else {
        if (f.current) |c| {
            mark(c, false);
        }
        transition(app, target, false, null, queued);
    }
}

/// True when `w` and each widget above it up to its toplevel is mapped,
/// and the toplevel is on the screen, as `winfo viewable` says.
pub fn viewable(w: *const Widget) bool {
    var x: ?*const Widget = w;
    while (x) |p| : (x = p.parent) {
        if (!p.mapped) return false;
        // The state of the toplevels above does not count.
        if (p.isToplevel()) return !w.app.wmOf(p).withdrawn and !@import("wm.zig").iconicNow(w.app, @constCast(p));
    }
    return true;
}

/// True when a traversal can stop at the widget.
pub fn accepts(w: *const Widget) bool {
    if (!viewable(w) or w.state.disabled) return false;
    for (w.class.specs, w.opts) |sp, slot| {
        if (!std.mem.eql(u8, sp.name, "-takefocus")) continue;
        const text = if (slot.set) slot.text else sp.default;
        if (std.mem.eql(u8, text, "1")) return true;
        if (std.mem.eql(u8, text, "0")) return false;
        break;
    }
    // A toplevel with no -takefocus is passed by a traversal.
    if (w.isToplevel()) return false;
    // A key binding of the widget or of its class makes it take keys, as
    // the manual page of the option -takefocus says.
    const b = &w.app.bindings;
    return w.class.focusable or b.hasKeyBinding(w.path) or b.hasKeyBinding(w.tk_class);
}

/// The next widget in depth-first order.
fn successor(w: *Widget) *Widget {
    if (w.children.items.len > 0) return w.children.items[0];
    var x = w;
    while (true) {
        const p = x.parent orelse return x;
        for (p.children.items, 0..) |c, i| if (c == x) {
            if (i + 1 < p.children.items.len) return p.children.items[i + 1];
            break;
        };
        x = p;
    }
}

fn lastDescendant(w: *Widget) *Widget {
    var x = w;
    while (x.children.items.len > 0) x = x.children.items[x.children.items.len - 1];
    return x;
}

fn predecessor(w: *Widget) *Widget {
    const p = w.parent orelse return lastDescendant(w);
    for (p.children.items, 0..) |c, i| if (c == w) {
        if (i > 0) return lastDescendant(p.children.items[i - 1]);
        return p;
    };
    return p;
}

/// The next widget of the same toplevel in the traversal order that
/// accepts the focus. Tab stays in its window, as in Tk (ztk#1227).
pub fn next(app: *App, w: *Widget) *Widget {
    _ = app;
    const top = w.toplevel();
    var x = successor(w);
    while (x != w) : (x = successor(x)) if (accepts(x) and x.toplevel() == top) return x;
    return w;
}

pub fn prev(app: *App, w: *Widget) *Widget {
    _ = app;
    const top = w.toplevel();
    var x = predecessor(w);
    while (x != w) : (x = predecessor(x)) if (accepts(x) and x.toplevel() == top) return x;
    return w;
}

/// The script of a tag for Tab, or for Shift-Tab with `back`, or null. A
/// script of only a comment is none. The virtual events `<<NextWindow>>`
/// and `<<PrevWindow>>` of the default bindings come first, then the keys
/// themselves, as a page may bind either.
fn tabScript(app: *App, tag: []const u8, back: bool) ?[]const u8 {
    const back_words = [_][]const u8{ "<<PrevWindow>>", "<Shift-Key-Tab>", "<Key-Tab>" };
    const fwd_words = [_][]const u8{ "<<NextWindow>>", "<Key-Tab>" };
    const words: []const []const u8 = if (back) &back_words else &fwd_words;
    for (words) |x| {
        const p = bind.parsePattern(app.it, x) catch return null;
        const s = std.mem.trim(u8, app.bindings.get(tag, p) orelse continue, " \t\n");
        return if (s.len == 0 or (s[0] == '#' and std.mem.indexOfScalar(u8, s, '\n') == null)) null else s;
    }
    return null;
}

/// True for a script that moves the focus in the direction of the key and
/// does nothing else: the default binding, or the common ones of a script,
/// with or without `break`. The space between the words does not count.
fn onlyMoves(script: []const u8, back: bool) bool {
    const next_forms = [_][]const u8{ "::ztk::priv::focus_move %W next", "focus [tk_focusNext %W]", "tk::TabToWindow [tk_focusNext %W]", "::tk::TabToWindow [tk_focusNext %W]" };
    const prev_forms = [_][]const u8{ "::ztk::priv::focus_move %W prev", "focus [tk_focusPrev %W]", "tk::TabToWindow [tk_focusPrev %W]", "::tk::TabToWindow [tk_focusPrev %W]" };
    const forms: []const []const u8 = if (back) &prev_forms else &next_forms;
    const blank = " \t\r\n;";
    for (forms) |form| {
        var a = std.mem.tokenizeAny(u8, script, blank);
        var b = std.mem.tokenizeScalar(u8, form, ' ');
        const same = while (b.next()) |x| {
            if (!std.mem.eql(u8, a.next() orelse break false, x)) break false;
        } else true;
        if (!same) continue;
        const rest = a.next() orelse return true;
        if (std.mem.eql(u8, rest, "break") and a.next() == null) return true;
    }
    return false;
}

/// True when Tab (Shift-Tab with `back`) has no next widget in the main
/// window, so a page that shows the app moves its own focus on (WCAG
/// 2.1.2, ztk#1224). False in another toplevel, with a grab or a posted
/// menu, and for a widget with a binding of its own for the key.
pub fn leaves(app: *App, back: bool) bool {
    const root = app.root orelse return true;
    if (app.grab.widget != null or app.menu_root != null) return false;
    const w = app.keyTarget() orelse return true;
    if (w.toplevel() != root) return false;
    var buf: [4][]const u8 = undefined;
    var moves = false;
    app.enter();
    defer app.leave();
    for (bind.tagsOf(w, &buf)) |tag| {
        if (std.mem.eql(u8, tag, "all")) {
            const s = tabScript(app, tag, back) orelse continue;
            moves = onlyMoves(s, back);
            if (!moves) return false;
            continue;
        }
        // A disabled text types no tab: the key moves the focus.
        if (w.state.disabled and std.mem.eql(u8, tag, "Text")) continue;
        // A script that only gives the focus to the next widget does the
        // work of the tag `all`: `{focus [tk_focusNext %W]; break}`. Each
        // other script runs, as it can do more or move another way.
        const s = tabScript(app, tag, back) orelse continue;
        if (!onlyMoves(s, back)) return false;
        moves = true;
        break;
    }
    if (!moves) return false;
    var x = if (back) predecessor(w) else successor(w);
    while (x != root and x != w) : (x = if (back) predecessor(x) else successor(x)) {
        if (accepts(x) and x.toplevel() == root) return false;
    }
    return true;
}

/// Gives the focus to the first widget of the main window that accepts
/// it, or to the last one with `back`: Tab of the page came in. A grab or
/// a posted menu keeps the focus.
pub fn enter(app: *App, back: bool) void {
    const root = app.root orelse return;
    if (app.grab.widget != null or app.menu_root != null) return;
    const w = if (back) prev(app, root) else next(app, root);
    if (w != root) set(app, w);
}

/// Clears the focus of a widget that is deleted. The events of the move
/// to its toplevel wait for the next pass.
pub fn forget(app: *App, w: *Widget) void {
    // As in wish, the focus goes to the toplevel of a destroyed focus
    // widget, while that toplevel lives (#699).
    if (app.focus.current == w) {
        const top = w.toplevel();
        app.focus.current = if (top != w and top.alive()) top else null;
        // The events of a move from the deleted window to its toplevel
        // come at the next pass: FocusOut up the parents, then FocusIn of
        // the toplevel, as Tk gives them.
        if (app.focus.current) |t| if (app.focus.window_focused) if (w.parent) |p| if (p.alive()) {
            mark(t, true);
            transition(app, p, true, t, true);
        };
    }
    if (app.root) |r| if (app.wmOf(r).focus_last == w) {
        app.wmOf(r).focus_last = null;
    };
    for (app.tops.items) |t| if (app.wmOf(t).focus_last == w) {
        app.wmOf(t).focus_last = null;
    };
}

const focus_opts = "-displayof, -force, or -lastfor";

/// `focus ?-option value ...?`
pub fn cmdFocus(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    const a = it.alloc();
    if (argv.len == 1) {
        const c = app.focus.current orelse return Value.empty;
        // A script does not see the focus in a dialog of ztk (capask.zig).
        if (!app.focus.window_focused or c.sealed) return Value.empty;
        return .{ .str = try a.dupe(u8, c.path) };
    }
    const first = try it.str(argv[1]);
    if (first.len > 0 and first[0] == '-') {
        // As in Tk, an option can be a unique short form (#699).
        const names = [_][]const u8{ "-displayof", "-force", "-lastfor" };
        const found = @import("grid.zig").findPrefix(void, &names, first) orelse
            return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", first }, "bad option \"{s}\": must be " ++ focus_opts, .{first});
        if (found.ambiguous) return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", first }, "ambiguous option \"{s}\": must be " ++ focus_opts, .{first});
        const which: u8 = @intCast(found.idx);
        if (argv.len != 3) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"focus {s} window\"", .{first});
        const path = try it.str(argv[2]);
        if (path.len == 0 and which == 1) return Value.empty;
        const w = app.lookup(path) orelse return options.badWindow(it, path);
        switch (which) {
            0 => {
                const c = app.focus.current orelse return Value.empty;
                if (!app.focus.window_focused or c.sealed) return Value.empty;
                return .{ .str = try a.dupe(u8, c.path) };
            },
            1 => {
                try focusForce(w);
                return Value.empty;
            },
            else => {
                // The last widget with the focus in the toplevel of W, or
                // the toplevel.
                const top = w.toplevel();
                var c: *Widget = top;
                if (app.wmOf(top).focus_last) |l| {
                    if (l.alive() and l.toplevel() == top) c = l;
                } else if (app.focus.current) |cur| {
                    if (cur.alive() and cur.toplevel() == top) c = cur;
                }
                if (c.sealed) c = top;
                return .{ .str = try a.dupe(u8, c.path) };
            },
        }
    }
    if (argv.len != 2) return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", "option", first }, "bad option \"{s}\": must be " ++ focus_opts, .{first});
    if (first.len == 0) return Value.empty;
    const w = app.lookup(first) orelse return options.badWindow(it, first);
    try focus(w);
    return Value.empty;
}

/// `focus WINDOW`: the core of the command and of the native API. As in
/// `wish`, a widget that is being deleted does not take the focus.
pub fn focus(w: *Widget) ztcl.Error!void {
    if (w.alive()) set(w.app, w);
}

/// `focus -force WINDOW`: the focus, and the keyboard of the screen.
pub fn focusForce(w: *Widget) ztcl.Error!void {
    if (!w.alive()) return;
    const app = w.app;
    // An app with no keyboard stores the widget first, so the gain of the
    // keyboard gives its events straight to the widget, as in Tk:
    // FocusIn of the parents with NotifyVirtual, then of the widget with
    // NotifyAncestor.
    if (!app.focus.window_focused) set(app, w);
    // On a shared display the app gets the keyboard from the other apps,
    // as XSetInputFocus does.
    if (app.shared_display) |sh| {
        sh.vt.focus(sh.ctx) catch {};
        if (!app.focus.window_focused) windowFocus(app, w.toplevel(), true);
    }
    // The apps of one process share the keyboard, as the apps of Tk in
    // the interpreters of one process do on macOS: the force takes it
    // from the others (focus-1.x of Tk 9.1 with aqua, ztk#1851).
    if (app.hub.apps.items.len > 1) {
        for (app.hub.apps.items) |o| if (o != app and o.focus.window_focused) {
            const top = if (o.focus.current) |c| (if (c.alive()) c.toplevel() else o.root) else o.root;
            if (top) |t| windowFocus(o, t, false);
        };
        if (!app.focus.window_focused) windowFocus(app, w.toplevel(), true);
    }
    // wish on macOS brings the window of the widget to the front, as
    // `raise` does (ztk#699).
    if (std.mem.eql(u8, app.platform.nativeLook() orelse "", "macos")) @import("wm.zig").restackTop(app, w.toplevel(), true);
    set(app, w);
}

fn cmdMove(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len != 3) return it.wrongArgs("::ztk::priv::focus_move window next|prev");
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    const dir = try it.str(argv[2]);
    const target = if (std.mem.eql(u8, dir, "next")) next(app, w) else prev(app, w);
    // The move of a Tab key is a command of Tk, so a script can replace it.
    _ = try it.callWords(&.{ .{ .str = "::tk::TabToWindow" }, .{ .str = try it.alloc().dupe(u8, target.path) } });
    return Value.empty;
}

/// `::ztk::priv::focus_ok window`: 1 when a traversal can stop at it.
fn cmdFocusOk(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    if (argv.len != 2) return it.wrongArgs("::ztk::priv::focus_ok window");
    const w = app.find(try it.str(argv[1])) orelse return .{ .int = 0 };
    return .{ .int = @intFromBool(accepts(w)) };
}

/// `tk_focusFollowsMouse`: from now on the focus follows the pointer.
fn cmdFollows(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    if (argv.len != 1) return it.wrongArgs("tk_focusFollowsMouse");
    _ = try it.eval("bind all <Enter> {::ztk::priv::focus_follow %W}");
    return Value.empty;
}

/// `::ztk::priv::focus_follow path`: the pointer entered a widget.
fn cmdFollow(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len != 2) return Value.empty;
    const w = app.find(try it.str(argv[1])) orelse return Value.empty;
    pointerInput(app);
    if (accepts(w)) set(app, w);
    return Value.empty;
}

pub fn register(app: *App) !void {
    const it = app.it;
    try it.register("tk_focusFollowsMouse", cmdFollows);
    try it.register("ztk::priv::focus_follow", cmdFollow);
    try it.register("focus", cmdFocus);
    // tk_focusNext and tk_focusPrev are Tcl in library/tk.tcl, as in Tk:
    // an app such as Tablelist reads their bodies. They ask this command
    // whether a traversal can stop at a widget.
    try it.register("ztk::priv::focus_ok", cmdFocusOk);
    try it.register("ztk::priv::focus_move", cmdMove);
    _ = try it.eval("bind all <<NextWindow>> {::ztk::priv::focus_move %W next}; bind all <<PrevWindow>> {::ztk::priv::focus_move %W prev}");
}
