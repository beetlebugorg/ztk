//! The values of the properties of the native views of UIKit: a
//! boolean, a text style of Dynamic Type, and a color of the system.
//!
//! A color name is the one open part of the tables of `ztk::ios`: `label`
//! calls the class method `labelColor` of `UIColor` after a check with
//! `respondsToSelector:`, and each such method takes no argument and gives
//! a color. A name has only letters, so it names no other selector.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const objc = @import("../../../sys/objc.zig");

const Id = objc.Id;
const Class = objc.Class;
const Sel = objc.Sel;

const send = @import("msg.zig").send;
const eql = @import("msg.zig").eql;

extern "UIKit" const UIFontTextStyleBody: Id;
extern "UIKit" const UIFontTextStyleCallout: Id;
extern "UIKit" const UIFontTextStyleCaption1: Id;
extern "UIKit" const UIFontTextStyleCaption2: Id;
extern "UIKit" const UIFontTextStyleFootnote: Id;
extern "UIKit" const UIFontTextStyleHeadline: Id;
extern "UIKit" const UIFontTextStyleSubheadline: Id;
extern "UIKit" const UIFontTextStyleLargeTitle: Id;
extern "UIKit" const UIFontTextStyleTitle1: Id;
extern "UIKit" const UIFontTextStyleTitle2: Id;
extern "UIKit" const UIFontTextStyleTitle3: Id;

/// A boolean of Tcl: 1, true, yes, on, or 0, false, no, off.
pub fn parseBool(s: []const u8) ?bool {
    for ([_][]const u8{ "1", "true", "yes", "on" }) |t| if (std.ascii.eqlIgnoreCase(s, t)) return true;
    for ([_][]const u8{ "0", "false", "no", "off" }) |f| if (std.ascii.eqlIgnoreCase(s, f)) return false;
    return null;
}

/// Gives a view the font of a text style, and makes the font follow the
/// size of text of the system.
pub fn setFont(view: Id, style: Id) void {
    const font = objc.call(fn (Class, Sel, Id) callconv(.c) Id, objc.class("UIFont").?, "preferredFontForTextStyle:", .{style});
    send(view, "setFont:", .{font});
    send(view, "setAdjustsFontForContentSizeCategory:", .{true});
}

/// The text style of a name of `-font`, such as `body` or `headline`.
pub fn textStyle(name: []const u8) ?Id {
    const table = .{
        .{ "body", &UIFontTextStyleBody },               .{ "callout", &UIFontTextStyleCallout },
        .{ "caption", &UIFontTextStyleCaption1 },        .{ "caption2", &UIFontTextStyleCaption2 },
        .{ "footnote", &UIFontTextStyleFootnote },       .{ "headline", &UIFontTextStyleHeadline },
        .{ "subheadline", &UIFontTextStyleSubheadline }, .{ "largeTitle", &UIFontTextStyleLargeTitle },
        .{ "title", &UIFontTextStyleTitle1 },            .{ "title2", &UIFontTextStyleTitle2 },
        .{ "title3", &UIFontTextStyleTitle3 },
    };
    inline for (table) |row| if (eql(name, row[0])) return row[1].*;
    return null;
}

/// A color of the system by its name, such as `label`, `systemBlue`, or
/// `tint` (the class method NAME + "Color" of `UIColor`), or #RRGGBB.
pub fn color(name: []const u8) ?Id {
    const cls = objc.class("UIColor").?;
    if (name.len == 7 and name[0] == '#') {
        const n = std.fmt.parseInt(u24, name[1..], 16) catch return null;
        const r: f64 = @floatFromInt((n >> 16) & 0xff);
        const g: f64 = @floatFromInt((n >> 8) & 0xff);
        const b: f64 = @floatFromInt(n & 0xff);
        return objc.call(fn (Class, Sel, f64, f64, f64, f64) callconv(.c) Id, cls, "colorWithRed:green:blue:alpha:", .{ r / 255, g / 255, b / 255, 1 });
    }
    // Only letters: the name becomes a selector.
    if (name.len == 0 or name.len > 48) return null;
    for (name) |c| if (!std.ascii.isAlphabetic(c)) return null;
    var buf: [64]u8 = undefined;
    const sel_name = std.mem.printSentinel(&buf, "{s}Color", .{name}, 0) catch return null;
    const s = objc.sel(sel_name);
    const responds = objc.call(fn (Class, Sel, Sel) callconv(.c) bool, cls, "respondsToSelector:", .{s});
    if (!responds) return null;
    // Each class method of UIColor whose name ends in Color and takes no
    // argument gives a color.
    return objc.call(fn (Class, Sel) callconv(.c) Id, cls, sel_name, .{});
}
