//! One input event, in one form for all backends. Positions are logical
//! pixels in the window. The modifier bits follow the X11 state field.
//! SPDX-License-Identifier: BSD-2-Clause

const geom = @import("geom.zig");
const Window = @import("platform/platform.zig").Window;

pub const Mods = packed struct(u16) {
    shift: bool = false,
    lock: bool = false,
    control: bool = false,
    /// Alt
    mod1: bool = false,
    mod2: bool = false,
    mod3: bool = false,
    /// The logo key.
    mod4: bool = false,
    mod5: bool = false,
    button1: bool = false,
    button2: bool = false,
    button3: bool = false,
    button4: bool = false,
    button5: bool = false,
    _pad: u3 = 0,
};

/// The kinds of the `menu` event.
pub const MenuAction = enum {
    /// The user chose the entry. The core invokes it, as `invoke` does.
    invoke,
    /// The highlighted entry changed. The core sends `<<MenuSelect>>`. The entry is -1 for none.
    active,
    /// The menu is about to open from a bar or a cascade. The core runs
    /// `-postcommand` and calls `menuSet` when the entries changed. The
    /// backend can show the menu before the new entries arrive.
    opening,
    /// The menu closed.
    closed,
};

pub const Event = union(enum) {
    motion: struct { window: *Window, x: f32, y: f32, mods: Mods, time_ms: u32 },
    button: struct { window: *Window, button: u8, pressed: bool, x: f32, y: f32, mods: Mods, time_ms: u32 },
    leave: struct { window: *Window },
    scroll: struct { window: *Window, dx: f32, dy: f32, x: f32, y: f32, mods: Mods, time_ms: u32 },
    key: struct {
        window: *Window,
        keysym: u32,
        keycode: u32,
        pressed: bool,
        repeat: bool,
        /// The UTF-8 that the key gives.
        text: [8]u8 = @splat(0),
        text_len: u8 = 0,
        mods: Mods,
        time_ms: u32,
    },
    focus: struct { window: *Window, focused: bool },
    resize: struct { window: *Window, size: geom.Size },
    scale: struct { window: *Window, scale: f32 },
    close: struct { window: *Window },
    frame: struct { window: *Window, time_us: i64 },
    /// An action of the user in a native menu. `window` is the window of
    /// the menu bar or of the post. `entry` is an index into the entries of
    /// the last `menuSet` of the menu, or -1.
    menu: struct { window: *Window, menu: u32, entry: i32, action: MenuAction },

    /// The window of the event. The pointer is never dereferenced by the
    /// caller when the window may be gone.
    pub fn window(e: Event) *Window {
        return switch (e) {
            inline else => |v| v.window,
        };
    }
};
