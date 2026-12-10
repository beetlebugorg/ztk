//! Tests of the AppKit backend. A test that opens a window runs only with
//! ZTK_TEST_WINDOWS=1, which CI sets, because rule 12 of AGENTS.md keeps
//! windows off the live desktop session of a development machine. Without
//! it, or off the main thread, the test prints a `SKIP:` line and returns.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const tst = @import("../testing.zig");
const appkit = @import("../platform/macos/appkit.zig");
const objc = @import("../sys/objc.zig");
const event = @import("../base/event.zig");
const plat = @import("../platform/platform.zig");
const scene_tests = @import("scene.zig");
const Frame = @import("../scene.zig").Frame;
const t = std.testing;

extern "c" fn pthread_main_np() c_int;

fn windowsAllowed() bool {
    const v = std.c.getenv("ZTK_TEST_WINDOWS") orelse {
        tst.note("SKIP: appkit windows need ZTK_TEST_WINDOWS=1", .{});
        return false;
    };
    if (v[0] != '1') return false;
    if (pthread_main_np() == 0) {
        tst.note("SKIP: appkit windows need the main thread", .{});
        return false;
    }
    return true;
}

const NSPoint = extern struct { x: f64, y: f64 };

fn windowNumber(ns_window: objc.Id) isize {
    return objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, ns_window, "windowNumber", .{});
}

/// Sends an `NSEvent` key of `kind` (10 keyDown, 11 keyUp) to the window.
fn sendKey(ns_window: objc.Id, kind: usize, chars: []const u8, plain: []const u8, code: u16, flags: u64) void {
    const c = objc.nsString(chars);
    defer objc.release(c);
    const pl = objc.nsString(plain);
    defer objc.release(pl);
    const ev = objc.call(fn (objc.Class, objc.Sel, usize, NSPoint, u64, f64, isize, ?objc.Id, objc.Id, objc.Id, bool, u16) callconv(.c) objc.Id, objc.class("NSEvent").?, "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:", .{ kind, NSPoint{ .x = 0, .y = 0 }, flags, 0, windowNumber(ns_window), null, c, pl, false, code });
    objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) void, ns_window, "sendEvent:", .{ev});
}

/// Sends a mouse `NSEvent` of `kind` (1 left down, 2 left up) at a point
/// of the window, from the bottom left.
fn sendMouse(ns_window: objc.Id, kind: usize, x: f64, y: f64) void {
    const ev = objc.call(fn (objc.Class, objc.Sel, usize, NSPoint, u64, f64, isize, ?objc.Id, isize, isize, f32) callconv(.c) objc.Id, objc.class("NSEvent").?, "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:", .{ kind, NSPoint{ .x = x, .y = y }, 0, 0, windowNumber(ns_window), null, 0, 1, 1 });
    objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) void, ns_window, "sendEvent:", .{ev});
}

/// Polls until an event of kind `tag` comes, for at most two seconds.
/// The first batch of events, in order, into `out`. The texts of the
/// events live until the next poll, so the batch is the last poll.
fn drain(p: plat.Platform, out: *std.ArrayListUnmanaged(event.Event)) !void {
    out.clearRetainingCapacity();
    const end = p.nowUs() + 2_000_000;
    while (p.nowUs() < end and out.items.len == 0) {
        p.wait(50_000);
        try p.poll(t.allocator, out);
    }
}

fn waitFor(p: plat.Platform, tag: std.meta.Tag(event.Event)) !event.Event {
    var list: std.ArrayListUnmanaged(event.Event) = .empty;
    defer list.deinit(t.allocator);
    const end = p.nowUs() + 2_000_000;
    while (p.nowUs() < end) {
        p.wait(50_000);
        list.clearRetainingCapacity();
        try p.poll(t.allocator, &list);
        for (list.items) |e| if (e == tag) return e;
    }
    std.debug.print("appkit: no {s} event in two seconds\n", .{@tagName(tag)});
    return error.NoEvent;
}

test "appkit: a window draws with Metal and gives frame, resize, and close events" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    const win = try p.createWindow(.{ .title = "ztk test", .size = .{ .w = 320, .h = 200 } });
    var destroyed = false;
    defer if (!destroyed) p.destroyWindow(win);
    try t.expect(win.scale >= 1);

    // The first frame comes with no request.
    _ = try waitFor(p, .frame);

    // One draw of a scene of the size of the window in device pixels.
    var f: Frame = .{};
    defer f.scene.deinit(t.allocator);
    try scene_tests.build(t.allocator, &f.scene, 0, win.scale);
    f.scene.width = @intFromFloat(@round(@as(f32, @floatFromInt(win.size.w)) * win.scale));
    f.scene.height = @intFromFloat(@round(@as(f32, @floatFromInt(win.size.h)) * win.scale));
    const target = p.target(win);
    try target.draw(target.ctx, &f);

    // The display link answers a request with one frame event.
    p.requestFrame(win);
    _ = try waitFor(p, .frame);

    p.vtable.requestSize(p.ptr, win, .{ .w = 400, .h = 300 });
    const r = try waitFor(p, .resize);
    try t.expectEqual(@as(i32, 400), r.resize.size.w);
    try t.expectEqual(@as(i32, 300), r.resize.size.h);
    try target.draw(target.ctx, &f);

    const w: *appkit.Win = @ptrCast(@alignCast(win.impl.?));

    // A key that the window gets goes through the view and the key map:
    // the key code of A, with Shift, gives the keysym and the text "A".
    sendKey(w.ns_window, 10, "A", "A", 0x00, 1 << 17);
    const k = try waitFor(p, .key);
    try t.expectEqual(@as(u32, 'A'), k.key.keysym);
    try t.expect(k.key.pressed and k.key.mods.shift);
    try t.expectEqualStrings("A", k.key.text[0..k.key.text_len]);
    // Command-c gives the keysym c, Mod1, and no text.
    sendKey(w.ns_window, 10, "c", "c", 0x08, 1 << 20);
    const cmd = try waitFor(p, .key);
    try t.expectEqual(@as(u32, 'c'), cmd.key.keysym);
    try t.expect(cmd.key.mods.mod1);
    try t.expectEqual(@as(u8, 0), cmd.key.text_len);

    // A click 20 points from the left and 30 from the top of the content.
    sendMouse(w.ns_window, 1, 20, 300 - 30);
    const b = try waitFor(p, .button);
    try t.expectEqual(@as(u8, 1), b.button.button);
    try t.expect(b.button.pressed);
    try t.expectApproxEqAbs(@as(f32, 20), b.button.x, 0.5);
    try t.expectApproxEqAbs(@as(f32, 30), b.button.y, 0.5);
    sendMouse(w.ns_window, 2, 20, 300 - 30);
    _ = try waitFor(p, .button);

    // With the input method on, a plain key still comes as a key with its text.
    p.textInput(win, true, .{ .x = 10, .y = 10, .w = 200, .h = 24 });
    sendKey(w.ns_window, 10, "a", "a", 0x00, 0);
    const typed = try waitFor(p, .key);
    try t.expectEqual(@as(u32, 'a'), typed.key.keysym);
    try t.expectEqualStrings("a", typed.key.text[0..typed.key.text_len]);
    // The answers of an input method: marked text, then the final text.
    const Range = extern struct { location: usize, length: usize };
    const marked = objc.nsString("ni");
    defer objc.release(marked);
    objc.call(fn (objc.Id, objc.Sel, objc.Id, Range, Range) callconv(.c) void, w.view, "setMarkedText:selectedRange:replacementRange:", .{ marked, Range{ .location = 2, .length = 0 }, Range{ .location = std.math.maxInt(isize), .length = 0 } });
    const pre = try waitFor(p, .preedit);
    try t.expectEqualStrings("ni", pre.preedit.text);
    try t.expectEqual(@as(u32, 2), pre.preedit.caret);
    const final = objc.nsString("你");
    defer objc.release(final);
    objc.call(fn (objc.Id, objc.Sel, objc.Id, Range) callconv(.c) void, w.view, "insertText:replacementRange:", .{ final, Range{ .location = std.math.maxInt(isize), .length = 0 } });
    const done = try waitFor(p, .commit);
    try t.expectEqualStrings("你", done.commit.text);

    // The input method reads the text around the cursor that the core
    // gives (`textContext`), in UTF-16 units.
    p.textContext(win, "日本", "語です");
    const Sub = fn (objc.Id, objc.Sel, Range, ?*Range) callconv(.c) ?objc.Id;
    const sel_range = objc.callStruct(Range, w.view, "selectedRange");
    try t.expectEqual(@as(usize, 2), sel_range.location);
    try t.expectEqual(@as(usize, 0), sel_range.length);
    var actual: Range = .{ .location = 0, .length = 0 };
    const sub = objc.call(Sub, w.view, "attributedSubstringForProposedRange:actualRange:", .{ Range{ .location = 1, .length = 2 }, &actual }).?;
    const sub_text = objc.call(fn (objc.Id, objc.Sel) callconv(.c) objc.Id, sub, "string", .{});
    try t.expectEqualStrings("本語", objc.utf8(sub_text));
    try t.expectEqual(@as(usize, 1), actual.location);
    try t.expectEqual(@as(usize, 2), actual.length);

    // The candidate window opens at the insert cursor, not at the box of
    // the widget: x of the rectangle is that of the cursor.
    const Rect = extern struct { x: f64, y: f64, w: f64, h: f64 };
    const Pt = extern struct { x: f64, y: f64 };
    p.textCaret(win, .{ .x = 150, .y = 12, .w = 0, .h = 18 });
    const caret = objc.callStruct2(Rect, Range, ?*Range, w.view, "firstRectForCharacterRange:actualRange:", Range{ .location = 2, .length = 0 }, null);
    const origin_win = objc.call(fn (objc.Id, objc.Sel, Pt, ?objc.Id) callconv(.c) Pt, w.view, "convertPoint:toView:", .{ Pt{ .x = 150, .y = 30 }, null });
    const frame = objc.callStruct(Rect, w.ns_window, "frame");
    try t.expectApproxEqAbs(frame.x + origin_win.x, caret.x, 0.5);
    try t.expectApproxEqAbs(frame.y + origin_win.y, caret.y, 0.5);
    try t.expectApproxEqAbs(@as(f64, 18), caret.h, 0.5);

    // The accent menu of a held key: é replaces the e before the cursor,
    // a delete of one character and a commit.
    var got: std.ArrayListUnmanaged(event.Event) = .empty;
    defer got.deinit(t.allocator);
    p.textContext(win, "cafe", "");
    const acute = objc.nsString("é");
    defer objc.release(acute);
    objc.call(fn (objc.Id, objc.Sel, objc.Id, Range) callconv(.c) void, w.view, "insertText:replacementRange:", .{ acute, Range{ .location = 3, .length = 1 } });
    try drain(p, &got);
    try t.expectEqual(@as(usize, 2), got.items.len);
    try t.expectEqual(@as(u32, 1), got.items[0].delete_surrounding.before);
    try t.expectEqualStrings("é", got.items[1].commit.text);

    // Korean: a syllable composes in place, and unmarkText, as at a click
    // away, keeps it in the widget.
    const han = objc.nsString("한");
    defer objc.release(han);
    objc.call(fn (objc.Id, objc.Sel, objc.Id, Range, Range) callconv(.c) void, w.view, "setMarkedText:selectedRange:replacementRange:", .{ han, Range{ .location = 1, .length = 0 }, Range{ .location = std.math.maxInt(isize), .length = 0 } });
    const marked_range = objc.callStruct(Range, w.view, "markedRange");
    try t.expectEqual(@as(usize, 4), marked_range.location);
    try t.expectEqual(@as(usize, 1), marked_range.length);
    objc.call(fn (objc.Id, objc.Sel) callconv(.c) void, w.view, "unmarkText", .{});
    try drain(p, &got);
    try t.expectEqualStrings("한", got.items[0].preedit.text);
    try t.expectEqualStrings("", got.items[1].preedit.text);
    try t.expectEqualStrings("한", got.items[2].commit.text);
    p.textInput(win, false, .{});

    // The Services: the view is the requestor of a service of text when
    // it has a selection, and of one that gives text back when the widget
    // accepts typed text.
    const str_type = objc.nsString("public.utf8-plain-text");
    defer objc.release(str_type);
    const Valid = fn (objc.Id, objc.Sel, ?objc.Id, ?objc.Id) callconv(.c) ?objc.Id;
    try t.expect(objc.call(Valid, w.view, "validRequestorForSendType:returnType:", .{ str_type, null }) == null);
    p.textSelection(win, "serendipity", false);
    try t.expect(objc.call(Valid, w.view, "validRequestorForSendType:returnType:", .{ str_type, null }) == w.view);
    try t.expect(objc.call(Valid, w.view, "validRequestorForSendType:returnType:", .{ str_type, str_type }) == null);
    p.textSelection(win, "serendipity", true);
    try t.expect(objc.call(Valid, w.view, "validRequestorForSendType:returnType:", .{ str_type, str_type }) == w.view);
    const board = objc.call(fn (objc.Class, objc.Sel) callconv(.c) objc.Id, objc.class("NSPasteboard").?, "pasteboardWithUniqueName", .{});
    defer objc.call(fn (objc.Id, objc.Sel) callconv(.c) void, board, "releaseGlobally", .{});
    const types = objc.call(fn (objc.Class, objc.Sel, objc.Id) callconv(.c) objc.Id, objc.class("NSArray").?, "arrayWithObject:", .{str_type});
    try t.expect(objc.call(fn (objc.Id, objc.Sel, objc.Id, objc.Id) callconv(.c) bool, w.view, "writeSelectionToPasteboard:types:", .{ board, types }));
    const sent = objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) objc.Id, board, "stringForType:", .{str_type});
    try t.expectEqualStrings("serendipity", objc.utf8(sent));
    // The text of the service comes back as typed text.
    _ = objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, board, "clearContents", .{});
    const back = objc.nsString("SERENDIPITY");
    defer objc.release(back);
    _ = objc.call(fn (objc.Id, objc.Sel, objc.Id, objc.Id) callconv(.c) bool, board, "setString:forType:", .{ back, str_type });
    try t.expect(objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) bool, w.view, "readSelectionFromPasteboard:", .{board}));
    const svc = try waitFor(p, .commit);
    try t.expectEqualStrings("SERENDIPITY", svc.commit.text);
    p.textSelection(win, "", false);

    // The appearance: the program goes dark, the observer gives an
    // appearance event, and the dark mode reads true. Only this program
    // changes, so the test leaves the system setting alone.
    const get = p.vtable.appearance.?;
    try t.expect(get(p.ptr).accent != null);
    const look = struct {
        fn named(name: []const u8) !objc.Id {
            const n = objc.nsString(name);
            defer objc.release(n);
            return objc.call(fn (objc.Class, objc.Sel, objc.Id) callconv(.c) ?objc.Id, objc.class("NSAppearance").?, "appearanceNamed:", .{n}) orelse error.NoAppearance;
        }
    };
    const setLook = struct {
        fn set(app: objc.Id, ap: ?objc.Id) void {
            objc.call(fn (objc.Id, objc.Sel, ?objc.Id) callconv(.c) void, app, "setAppearance:", .{ap});
        }
    }.set;
    // Light first: the runner can be dark already, and a change is what
    // gives the event.
    setLook(a.app, try look.named("NSAppearanceNameAqua"));
    _ = waitFor(p, .appearance) catch {};
    try t.expect(!get(p.ptr).dark);
    setLook(a.app, try look.named("NSAppearanceNameDarkAqua"));
    _ = try waitFor(p, .appearance);
    try t.expect(get(p.ptr).dark);
    setLook(a.app, null);

    // The close button asks the core, and the window stays.
    objc.call(fn (objc.Id, objc.Sel, ?objc.Id) callconv(.c) void, w.ns_window, "performClose:", .{null});
    _ = try waitFor(p, .close);

    p.destroyWindow(win);
    destroyed = true;
}

extern "Foundation" const NSDefaultRunLoopMode: objc.Id;
extern "Foundation" const NSRunLoopCommonModes: objc.Id;

/// Posts `ev` and removes it from the queue, so it is the current event of
/// `NSApp`, as for an event that the run loop gives.
fn makeCurrent(app: objc.Id, ev: objc.Id) void {
    objc.call(fn (objc.Id, objc.Sel, objc.Id, bool) callconv(.c) void, app, "postEvent:atStart:", .{ ev, true });
    const past = objc.call(fn (objc.Class, objc.Sel) callconv(.c) objc.Id, objc.class("NSDate").?, "distantPast", .{});
    _ = objc.call(fn (objc.Id, objc.Sel, u64, objc.Id, objc.Id, bool) callconv(.c) ?objc.Id, app, "nextEventMatchingMask:untilDate:inMode:dequeue:", .{ std.math.maxInt(u64), past, NSDefaultRunLoopMode, true });
}

/// An application-defined event, the current event of a click on an item.
fn otherEvent() objc.Id {
    return objc.call(fn (objc.Class, objc.Sel, usize, NSPoint, usize, f64, isize, ?objc.Id, i16, isize, isize) callconv(.c) objc.Id, objc.class("NSEvent").?, "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:", .{ 15, NSPoint{ .x = 0, .y = 0 }, 0, 0, 0, null, 0, 0, 0 });
}

/// The events of one poll after a short wait.
fn pollAll(p: plat.Platform, list: *std.ArrayListUnmanaged(event.Event)) !void {
    list.clearRetainingCapacity();
    p.wait(50_000);
    try p.poll(t.allocator, list);
}

/// Polls until a `menu` event with `action` comes, for at most two
/// seconds. A menu also gives `opening` and `select` events.
fn waitMenu(p: plat.Platform, action: event.MenuAction) !event.Event {
    const end = p.nowUs() + 2_000_000;
    while (p.nowUs() < end) {
        const e = try waitFor(p, .menu);
        if (e.menu.action == action) return e;
    }
    return error.NoEvent;
}

/// Sends the action of an item to its target, as AppKit does at the end
/// of a click. On the CI runner, where the app is not active, an item of
/// the menu bar gave no invoke through `performActionForItemAtIndex:`.
fn choose(app: objc.Id, menu: objc.Id, index: isize) bool {
    const item = objc.call(fn (objc.Id, objc.Sel, isize) callconv(.c) objc.Id, menu, "itemAtIndex:", .{index});
    const action = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Sel, item, "action", .{});
    const target = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, item, "target", .{});
    return objc.call(fn (objc.Id, objc.Sel, ?objc.Sel, ?objc.Id, objc.Id) callconv(.c) bool, app, "sendAction:to:from:", .{ action, target, item });
}

const HandlerLog = struct {
    calls: u32 = 0,
    last: event.MenuAction = .closed,
    fn call(ctx: ?*anyopaque, _: plat.MenuId, _: i32, action: event.MenuAction) void {
        const l: *HandlerLog = @ptrCast(@alignCast(ctx.?));
        l.calls += 1;
        l.last = action;
    }
};

test "appkit: native menus in the menu bar and as a popup" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    try t.expect(p.hasNativeMenus());
    const win = try p.createWindow(.{ .title = "ztk menus", .size = .{ .w = 320, .h = 200 } });
    defer p.destroyWindow(win);
    _ = try waitFor(p, .frame);
    const w: *appkit.Win = @ptrCast(@alignCast(win.impl.?));
    const app = a.app;
    const mainMenu = struct {
        fn get(ns_app: objc.Id) objc.Id {
            return objc.call(fn (objc.Id, objc.Sel) callconv(.c) objc.Id, ns_app, "mainMenu", .{});
        }
    }.get;
    // The window becomes key, as after a click on it.
    objc.call(fn (objc.Id, objc.Sel, ?objc.Id) callconv(.c) void, w.delegate, "windowDidBecomeKey:", .{null});
    _ = try waitFor(p, .focus);

    // A File menu in the bar of the window.
    p.menuSet(&.{ .id = 2, .entries = &.{
        .{ .label = "Open…", .accelerator = "Command-O" },
        .{ .label = "Wrap", .kind = .checkbutton },
    } });
    p.menuSet(&.{ .id = 1, .entries = &.{.{ .label = "File", .kind = .cascade, .submenu = 2 }} });
    p.setMenuBar(win, 1);
    const bar = a.menus.menus.get(1).?.ns;
    const file = a.menus.menus.get(2).?.ns;
    try t.expect(mainMenu(app) == bar);
    try t.expectEqual(@as(isize, 2), objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, bar, "numberOfItems", .{}));

    var list: std.ArrayListUnmanaged(event.Event) = .empty;
    defer list.deinit(t.allocator);

    // A click on an item gives an `invoke` of the window.
    makeCurrent(app, otherEvent());
    try t.expect(choose(app, file, 1));
    const inv = try waitMenu(p, .invoke);
    try t.expect(inv.menu.window == win);
    try t.expectEqual(@as(u32, 2), inv.menu.menu);
    try t.expectEqual(@as(i32, 1), inv.menu.entry);
    try t.expectEqual(event.MenuAction.invoke, inv.menu.action);

    // Command-O matches the key equivalent of Open, and the core gets the
    // key in place of an `invoke`, as a binding of Tk asks.
    const c = objc.nsString("o");
    defer objc.release(c);
    const cmd: u64 = 1 << 20;
    const key = objc.call(fn (objc.Class, objc.Sel, usize, NSPoint, u64, f64, isize, ?objc.Id, objc.Id, objc.Id, bool, u16) callconv(.c) objc.Id, objc.class("NSEvent").?, "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:", .{ 10, NSPoint{ .x = 0, .y = 0 }, cmd, 0, windowNumber(w.ns_window), null, c, c, false, 31 });
    makeCurrent(app, key);
    try t.expect(objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) bool, bar, "performKeyEquivalent:", .{key}));
    try pollAll(p, &list);
    var got_key = false;
    for (list.items) |e| switch (e) {
        .key => |k| if (k.pressed and k.keysym == 'o') {
            got_key = true;
        },
        .menu => |m| if (m.action == .invoke) return error.MenuFromKey,
        else => {},
    };
    try t.expect(got_key);

    // A menu that opens calls the handler of the core at once.
    var log: HandlerLog = .{};
    p.setMenuHandler(.{ .ctx = &log, .call = HandlerLog.call });
    makeCurrent(app, otherEvent());
    objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) void, a.menus.target, "menuNeedsUpdate:", .{file});
    try t.expectEqual(@as(u32, 1), log.calls);
    try t.expectEqual(event.MenuAction.opening, log.last);

    // A popup runs until it closes: here a timer cancels it.
    const modes = objc.call(fn (objc.Class, objc.Sel, objc.Id) callconv(.c) objc.Id, objc.class("NSArray").?, "arrayWithObject:", .{NSRunLoopCommonModes});
    objc.call(fn (objc.Id, objc.Sel, objc.Sel, ?objc.Id, f64, objc.Id) callconv(.c) void, file, "performSelector:withObject:afterDelay:inModes:", .{ objc.sel("cancelTracking"), null, 0.3, modes });
    p.postMenu(win, 2, .{ .x = 20, .y = 20 }, 0);
    const closed = try waitMenu(p, .closed);
    try t.expect(closed.menu.window == win);
    try t.expectEqual(event.MenuAction.closed, closed.menu.action);

    // Quit of the application menu is an application command.
    const app_menu = a.menus.app_menu;
    const n = objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, app_menu, "numberOfItems", .{});
    makeCurrent(app, otherEvent());
    try t.expect(choose(app, app_menu, n - 1));
    const quit = try waitFor(p, .app_command);
    try t.expectEqual(event.AppCommand.quit, quit.app_command.command);

    // With no bar, the default bar shows.
    p.setMenuBar(win, 0);
    try t.expect(mainMenu(app) != bar);
    p.menuDrop(1);
    p.menuDrop(2);
}

test "appkit: a tray icon in the menu bar" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    try t.expect(p.hasTray());
    const win = try p.createWindow(.{ .title = "ztk tray", .size = .{ .w = 200, .h = 100 } });
    defer p.destroyWindow(win);
    _ = try waitFor(p, .frame);

    var px: [16 * 16 * 4]u8 = @splat(255);
    const id = p.trayCreate(win, .{ .width = 16, .height = 16, .pixels = &px }, true, "ztk test");
    try t.expect(id != 0);
    const rec = a.trays.find(id).?;
    const button = objc.call(fn (objc.Id, objc.Sel) callconv(.c) objc.Id, rec.item, "button", .{});
    const image = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, button, "image", .{}) orelse return error.NoImage;
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) bool, image, "isTemplate", .{}));

    // A click on a tray with no menu is a `click` of its window.
    makeCurrent(a.app, otherEvent());
    objc.call(fn (objc.Id, objc.Sel, ?objc.Id) callconv(.c) void, button, "performClick:", .{null});
    const click = try waitFor(p, .tray);
    try t.expect(click.tray.window == win);
    try t.expectEqual(id, click.tray.id);
    try t.expectEqual(event.TrayAction.click, click.tray.action);

    // A menu goes on the status item, and the menu bar shows it on a click.
    p.menuSet(&.{ .id = 5, .entries = &.{.{ .label = "Quit" }} });
    p.traySet(id, .{ .width = 0, .height = 0, .pixels = "" }, false, "", 5);
    const menu = objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, rec.item, "menu", .{});
    try t.expect(menu == a.menus.menus.get(5).?.ns);
    p.trayDrop(id);
    try t.expect(a.trays.find(id) == null);
    p.menuDrop(5);
}

test "appkit: the badge, the progress bar, and the attention of the Dock icon" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    try t.expect(p.hasTaskbar());
    const win = try p.createWindow(.{ .title = "ztk dock", .size = .{ .w = 200, .h = 100 } });
    defer p.destroyWindow(win);
    p.taskbarSet(win, .{ .progress = .normal, .value = 0.5, .badge = 7 });
    try t.expectEqualStrings("7", a.dock.badge());
    try t.expect(a.dock.view != null);
    try t.expectEqual(@as(f64, 0.5), objc.call(fn (objc.Id, objc.Sel) callconv(.c) f64, a.dock.bar.?, "doubleValue", .{}));
    p.taskbarSet(win, .{ .progress = .indeterminate });
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) bool, a.dock.bar.?, "isIndeterminate", .{}));
    p.taskbarSet(win, .{});
    try t.expectEqualStrings("", a.dock.badge());
    try t.expect(a.dock.view == null);
    p.attention(win, false);
}

extern "AppKit" const NSModalPanelRunLoopMode: objc.Id;

/// Aborts the modal loop of AppKit after `seconds`, as a test of a modal
/// dialog needs with no user.
fn abortModalLater(app: objc.Id, seconds: f64) void {
    const modes = objc.call(fn (objc.Class, objc.Sel, objc.Id) callconv(.c) objc.Id, objc.class("NSArray").?, "arrayWithObject:", .{NSModalPanelRunLoopMode});
    objc.call(fn (objc.Id, objc.Sel, objc.Sel, ?objc.Id, f64, objc.Id) callconv(.c) void, app, "performSelector:withObject:afterDelay:inModes:", .{ objc.sel("abortModal"), null, seconds, modes });
}

test "appkit: a file dialog runs as a sheet and alone, and ends" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    const win = try p.createWindow(.{ .title = "ztk dialog", .size = .{ .w = 400, .h = 300 } });
    defer p.destroyWindow(win);
    _ = try waitFor(p, .frame);
    const w: *appkit.Win = @ptrCast(@alignCast(win.impl.?));
    const f = p.vtable.fileDialog.?;

    // A sheet of the window: the abort ends the dialog with no answer,
    // and no sheet stays on the window.
    abortModalLater(a.app, 0.5);
    const filters = [_]plat.FileDialog.Filter{.{ .name = "Text", .patterns = &.{"*.txt"} }};
    try t.expect(f(p.ptr, t.allocator, &.{ .kind = .open, .parent = win, .title = "Open", .filters = &filters, .initial_dir = "/tmp" }) == null);
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) ?objc.Id, w.ns_window, "attachedSheet", .{}) == null);

    // A save with no parent runs as a panel of its own.
    abortModalLater(a.app, 0.5);
    try t.expect(f(p.ptr, t.allocator, &.{ .kind = .save, .initial_file = "a.txt", .default_ext = "txt" }) == null);
}

test "appkit: the menu of the Dock icon and the tabs of a window" {
    if (!windowsAllowed()) return;
    const a = try appkit.AppKit.init(t.allocator);
    const p = a.platform();
    defer p.vtable.deinit(p.ptr);
    const win = try p.createWindow(.{ .title = "ztk tabs", .size = .{ .w = 200, .h = 100 } });
    defer p.destroyWindow(win);
    const w: *appkit.Win = @ptrCast(@alignCast(win.impl.?));

    p.menuSet(&.{ .id = 9, .entries = &.{.{ .label = "New Window" }} });
    p.vtable.macDockMenu.?(p.ptr, 9);
    const d = a.app_delegate.?;
    const got = objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) ?objc.Id, d, "applicationDockMenu:", .{a.app});
    try t.expect(got == a.menus.menus.get(9).?.ns);
    p.vtable.macDockMenu.?(p.ptr, 0);
    try t.expect(objc.call(fn (objc.Id, objc.Sel, objc.Id) callconv(.c) ?objc.Id, d, "applicationDockMenu:", .{a.app}) == null);
    p.menuDrop(9);

    p.vtable.macTabbing.?(p.ptr, win, .preferred, "docs");
    try t.expectEqual(@as(isize, 1), objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, w.ns_window, "tabbingMode", .{}));
    const id = objc.call(fn (objc.Id, objc.Sel) callconv(.c) objc.Id, w.ns_window, "tabbingIdentifier", .{});
    try t.expectEqualStrings("docs", objc.utf8(id));

    // The title bar: a full size content under a transparent title bar
    // with no title, then the default again.
    const h = p.vtable.macTitlebar.?(p.ptr, win, .{ .style = .unified, .transparent = true, .fullsize = true, .title = false });
    try t.expect(h > 0);
    try t.expectEqual(@as(isize, 3), objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, w.ns_window, "toolbarStyle", .{}));
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) bool, w.ns_window, "titlebarAppearsTransparent", .{}));
    try t.expectEqual(@as(isize, 1), objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, w.ns_window, "titleVisibility", .{}));
    const mask = objc.call(fn (objc.Id, objc.Sel) callconv(.c) usize, w.ns_window, "styleMask", .{});
    try t.expect(mask & (1 << 15) != 0);
    try t.expectEqual(@as(f32, 0), p.vtable.macTitlebar.?(p.ptr, win, .{}));
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) usize, w.ns_window, "styleMask", .{}) & (1 << 15) == 0);

    // The materials (ztk#1073): one view of the material under the view
    // of the layer, then none again.
    const scale: f32 = w.window.scale;
    const bd: @import("../scene.zig").Backdrop = .{ .rect = .{ 0, 0, 50 * scale, 100 * scale }, .clip = .{ 0, 0, 200 * scale, 100 * scale }, .radii = @splat(0), .material = .sidebar };
    p.vtable.setMaterials.?(p.ptr, win, &.{bd});
    try t.expectEqual(@as(usize, 1), w.effects.items.len);
    const e = w.effects.items[0];
    try t.expectEqual(@as(isize, 7), objc.call(fn (objc.Id, objc.Sel) callconv(.c) isize, e, "material", .{}));
    const subs = objc.call(fn (objc.Id, objc.Sel) callconv(.c) objc.Id, w.container, "subviews", .{});
    try t.expectEqual(@as(usize, 2), objc.call(fn (objc.Id, objc.Sel) callconv(.c) usize, subs, "count", .{}));
    try t.expect(objc.call(fn (objc.Id, objc.Sel, usize) callconv(.c) objc.Id, subs, "objectAtIndex:", .{0}) == e);
    try t.expect(!objc.call(fn (objc.Id, objc.Sel) callconv(.c) bool, w.layer, "isOpaque", .{}));
    p.vtable.setMaterials.?(p.ptr, win, &.{});
    try t.expectEqual(@as(usize, 0), w.effects.items.len);
    try t.expect(objc.call(fn (objc.Id, objc.Sel) callconv(.c) bool, w.layer, "isOpaque", .{}));
}

test {
    _ = @import("../platform/macos/macdrag.zig");
    _ = @import("../platform/macos/macdialog.zig");
}
