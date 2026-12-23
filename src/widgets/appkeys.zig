//! The keys of Emacs in the entries and the text, and the keys of the app.
//!
//! The class bindings of Tk on X11 have the keys of Emacs, such as
//! Control-f. An app often uses such a key for a command of its own, so a
//! class binding of ztk asks here first: the key does no edit when a tag
//! other than the class binds it, or when its letter opens a menu.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const bind = @import("../bind.zig");
const Widget = @import("../widget.zig").Widget;

/// True when the app has its own use for the key `name`: a binding of the
/// widget, its toplevel, or `all`, which `ztk::shortcut` also makes, or
/// the underlined letter of a menu. `name` is a keysym with Control, or
/// `M-` and a keysym with Meta (the Alt key). The bindings of `class_tags`
/// do not count.
pub fn appHas(w: *Widget, name: []const u8, class_tags: []const []const u8) bool {
    const meta = std.mem.startsWith(u8, name, "M-");
    const sym = if (meta) name[2..] else name;
    const ev: bind.WidgetEvent = .{
        .type = .key_press,
        .widget = w,
        .keysym = @import("../base/keysym.zig").fromName(sym) orelse return false,
        .mods = if (meta) .{ .mod1 = true } else .{ .control = true },
    };
    if (bind.appBindsKey(w.app, &ev, class_tags)) return true;
    return meta and sym.len == 1 and @import("menudraw.zig").hasAltKey(w, sym);
}
