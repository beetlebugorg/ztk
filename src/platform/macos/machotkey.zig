//! The global shortcuts of macOS (ztk#63), with the hot keys of Carbon:
//! `RegisterEventHotKey` takes a key code and the Carbon modifiers, and
//! the system sends a `kEventHotKeyPressed` event to the application
//! target when the keys go down, also when another app has the focus.
//! A hot key needs no permission of Accessibility, as a tap of the
//! events of the whole system would.
//!
//! One handler, installed at the first shortcut, reads the id of the hot
//! key from the event and gives it to the sink with the window of the
//! shortcut. The key comes from its keysym by its place on the ANSI
//! keyboard (`mackeys.codeOf`), so a letter of another layout is the key
//! at the place of that letter on a US keyboard. Alt is Option, Super is
//! Command.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause
const std = @import("std");
const plat = @import("../platform.zig");
const event = @import("../../base/event.zig");
const mackeys = @import("mackeys.zig");

const OSStatus = i32;
const EventTargetRef = *opaque {};
const EventRef = *opaque {};
const EventHandlerCallRef = ?*opaque {};
const EventHotKeyRef = *opaque {};
const EventHandlerRef = *opaque {};
const EventTypeSpec = extern struct { class: u32, kind: u32 };
const EventHotKeyID = extern struct { signature: u32, id: u32 };
const Handler = *const fn (EventHandlerCallRef, EventRef, ?*anyopaque) callconv(.c) OSStatus;

extern "c" fn GetApplicationEventTarget() EventTargetRef;
extern "c" fn InstallEventHandler(target: EventTargetRef, handler: Handler, count: usize, list: [*]const EventTypeSpec, data: ?*anyopaque, out: ?*EventHandlerRef) OSStatus;
extern "c" fn RemoveEventHandler(h: EventHandlerRef) OSStatus;
extern "c" fn RegisterEventHotKey(code: u32, modifiers: u32, id: EventHotKeyID, target: EventTargetRef, options: u32, out: *EventHotKeyRef) OSStatus;
extern "c" fn UnregisterEventHotKey(h: EventHotKeyRef) OSStatus;
extern "c" fn GetEventParameter(e: EventRef, name: u32, kind: u32, actual: ?*u32, size: usize, out_size: ?*usize, data: *anyopaque) OSStatus;

fn fourCC(comptime s: *const [4]u8) u32 {
    return std.mem.readInt(u32, s, .big);
}

const class_keyboard = fourCC("keyb");
const kind_pressed: u32 = 5;
/// `eventNotHandledErr`: the next handler gets the event.
const not_handled: OSStatus = -9874;
const param_direct = fourCC("----");
const type_hotkey_id = fourCC("hkid");
/// The signature of the hot keys of ztk.
const signature = fourCC("ztkh");

/// The Carbon modifiers (`cmdKey` and the others of the Events headers).
const cmd_key: u32 = 1 << 8;
const shift_key: u32 = 1 << 9;
const option_key: u32 = 1 << 11;
const control_key: u32 = 1 << 12;

/// The Carbon modifiers of the modifiers of a shortcut.
pub fn carbonMods(m: event.Mods) u32 {
    var r: u32 = 0;
    if (m.shift) r |= shift_key;
    if (m.control) r |= control_key;
    if (m.mod1) r |= option_key;
    if (m.mod4) r |= cmd_key;
    return r;
}

pub const Sink = struct {
    ctx: *anyopaque,
    pressed: *const fn (ctx: *anyopaque, owner: *anyopaque, id: plat.HotkeyId) void,
};

const Rec = struct { id: plat.HotkeyId, ref: EventHotKeyRef, owner: *anyopaque };

pub const Hotkeys = struct {
    gpa: std.mem.Allocator,
    sink: Sink,
    recs: std.ArrayListUnmanaged(Rec) = .empty,
    next: plat.HotkeyId = 1,
    handler: ?EventHandlerRef = null,

    pub fn init(gpa: std.mem.Allocator, sink: Sink) Hotkeys {
        return .{ .gpa = gpa, .sink = sink };
    }

    pub fn deinit(h: *Hotkeys) void {
        for (h.recs.items) |r| _ = UnregisterEventHotKey(r.ref);
        h.recs.deinit(h.gpa);
        if (h.handler) |x| _ = RemoveEventHandler(x);
        h.handler = null;
    }

    /// Registers a shortcut for `owner`. Gives 0 when the key has no key
    /// code or the system refuses it.
    pub fn add(h: *Hotkeys, owner: *anyopaque, m: event.Mods, sym: u32) plat.HotkeyId {
        const code = mackeys.codeOf(sym) orelse return 0;
        if (h.handler == null) {
            const spec = [_]EventTypeSpec{.{ .class = class_keyboard, .kind = kind_pressed }};
            var out: EventHandlerRef = undefined;
            if (InstallEventHandler(GetApplicationEventTarget(), onPressed, spec.len, &spec, h, &out) != 0) return 0;
            h.handler = out;
        }
        const id = h.next;
        var ref: EventHotKeyRef = undefined;
        if (RegisterEventHotKey(code, carbonMods(m), .{ .signature = signature, .id = id }, GetApplicationEventTarget(), 0, &ref) != 0) return 0;
        h.recs.append(h.gpa, .{ .id = id, .ref = ref, .owner = owner }) catch {
            _ = UnregisterEventHotKey(ref);
            return 0;
        };
        h.next += 1;
        return id;
    }

    pub fn remove(h: *Hotkeys, id: plat.HotkeyId) void {
        for (h.recs.items, 0..) |r, i| if (r.id == id) {
            _ = UnregisterEventHotKey(r.ref);
            _ = h.recs.orderedRemove(i);
            return;
        };
    }

    /// Removes the shortcuts of a window that goes away.
    pub fn removeOwner(h: *Hotkeys, owner: *anyopaque) void {
        var i: usize = 0;
        while (i < h.recs.items.len) {
            if (h.recs.items[i].owner == owner) {
                _ = UnregisterEventHotKey(h.recs.items[i].ref);
                _ = h.recs.orderedRemove(i);
            } else i += 1;
        }
    }
};

fn onPressed(_: EventHandlerCallRef, e: EventRef, data: ?*anyopaque) callconv(.c) OSStatus {
    const h: *Hotkeys = @ptrCast(@alignCast(data orelse return not_handled));
    var hk: EventHotKeyID = undefined;
    if (GetEventParameter(e, param_direct, type_hotkey_id, null, @sizeOf(EventHotKeyID), null, &hk) != 0) return not_handled;
    if (hk.signature != signature) return not_handled;
    for (h.recs.items) |r| if (r.id == hk.id) {
        h.sink.pressed(h.sink.ctx, r.owner, r.id);
        return 0;
    };
    return not_handled;
}

test "machotkey: the Carbon modifiers" {
    try std.testing.expectEqual(cmd_key | shift_key, carbonMods(.{ .mod4 = true, .shift = true }));
    try std.testing.expectEqual(control_key | option_key, carbonMods(.{ .control = true, .mod1 = true }));
}
