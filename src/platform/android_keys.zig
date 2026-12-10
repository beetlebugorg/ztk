//! The keys of a hardware keyboard on Android: the key codes of
//! `AKeyEvent_getKeyCode` (android/keycodes.h) and their keysyms, with
//! the text of a letter, a digit, or a sign. A key with no keysym here
//! (Back, the volume, the media keys) goes to the system.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

pub const Key = struct { sym: u32, text: u8 = 0 };

/// The keysym of an Android key code, or null for a key that goes to
/// the system (Back, the volume).
pub fn keysymOf(code: i32, shift: bool) ?Key {
    // KEYCODE_A to KEYCODE_Z, KEYCODE_0 to KEYCODE_9.
    if (code >= 29 and code <= 54) {
        const c: u8 = @intCast(code - 29 + @as(i32, if (shift) 'A' else 'a'));
        return .{ .sym = c, .text = c };
    }
    if (code >= 7 and code <= 16) {
        const c: u8 = @intCast(code - 7 + '0');
        return .{ .sym = c, .text = c };
    }
    return switch (code) {
        62 => .{ .sym = ' ', .text = ' ' }, // SPACE
        66 => .{ .sym = 0xff0d }, // ENTER: Return
        67 => .{ .sym = 0xff08 }, // DEL: BackSpace
        112 => .{ .sym = 0xffff }, // FORWARD_DEL: Delete
        61 => .{ .sym = 0xff09 }, // TAB
        111 => .{ .sym = 0xff1b }, // ESCAPE
        19 => .{ .sym = 0xff52 }, // DPAD_UP: Up
        20 => .{ .sym = 0xff54 }, // DPAD_DOWN: Down
        21 => .{ .sym = 0xff51 }, // DPAD_LEFT: Left
        22 => .{ .sym = 0xff53 }, // DPAD_RIGHT: Right
        122 => .{ .sym = 0xff50 }, // MOVE_HOME: Home
        123 => .{ .sym = 0xff57 }, // MOVE_END: End
        55 => .{ .sym = ',', .text = ',' },
        56 => .{ .sym = '.', .text = '.' },
        else => null,
    };
}

test "android: the key codes of the letters, the digits, and the edit keys" {
    try std.testing.expectEqual(@as(u32, 'a'), keysymOf(29, false).?.sym);
    try std.testing.expectEqual(@as(u8, 'Z'), keysymOf(54, true).?.text);
    try std.testing.expectEqual(@as(u8, '7'), keysymOf(14, false).?.text);
    try std.testing.expectEqual(@as(u32, 0xff08), keysymOf(67, false).?.sym);
    // Back (4) and the volume keys go to the system.
    try std.testing.expect(keysymOf(4, false) == null);
    try std.testing.expect(keysymOf(24, false) == null);
}
