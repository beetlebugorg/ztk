//! The icons of the tabs of `ztk::android::TabScreen`. `-symbol` names a
//! symbol of SF Symbols, as on iOS, so one script runs on both. Android
//! has no SF Symbols, and the icons of Material are a library, so ztk
//! maps the common symbols to the icons of the framework
//! (`android.R.drawable`, public since Android 1). `-symbol` can also
//! name an icon of the framework, such as `ic_menu_search`. A symbol with
//! no icon gives a tab with only its title, so a script of iOS needs no
//! change.
//!
//! The tab bar itself is in `views.zig`: a row of `TextView`s under the
//! host of the selected tab, each with its icon over its title, in the
//! accent of the theme for the selected tab and in the secondary color
//! for the others.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

/// The icons of the framework for the symbols of SF Symbols.
const table = [_]struct { []const u8, []const u8 }{
    .{ "calendar", "ic_menu_my_calendar" },
    .{ "gear", "ic_menu_preferences" },
    .{ "gearshape", "ic_menu_preferences" },
    .{ "magnifyingglass", "ic_menu_search" },
    .{ "note.text", "ic_menu_edit" },
    .{ "pencil", "ic_menu_edit" },
    .{ "square.and.pencil", "ic_menu_edit" },
    .{ "info.circle", "ic_menu_info_details" },
    .{ "questionmark.circle", "ic_menu_help" },
    .{ "clock", "ic_menu_recent_history" },
    .{ "map", "ic_menu_mapmode" },
    .{ "location", "ic_menu_mylocation" },
    .{ "camera", "ic_menu_camera" },
    .{ "photo", "ic_menu_gallery" },
    .{ "photo.on.rectangle", "ic_menu_gallery" },
    .{ "trash", "ic_menu_delete" },
    .{ "plus", "ic_menu_add" },
    .{ "square.and.arrow.up", "ic_menu_share" },
    .{ "paperplane", "ic_menu_send" },
    .{ "envelope", "ic_dialog_email" },
    .{ "phone", "ic_menu_call" },
    .{ "person", "ic_menu_myplaces" },
    .{ "list.bullet", "ic_menu_agenda" },
    .{ "star", "star_big_off" },
    .{ "star.fill", "star_big_on" },
    .{ "lock", "ic_lock_lock" },
    .{ "play", "ic_media_play" },
    .{ "pause", "ic_media_pause" },
};

/// The name of the icon of the framework for `symbol`, or null for none.
/// A name that is not a symbol of the table goes to the framework as it
/// is, and the caller checks that it exists.
pub fn drawableName(symbol: []const u8) ?[]const u8 {
    if (symbol.len == 0) return null;
    var base = symbol;
    // The filled form of a symbol has the icon of the symbol.
    if (std.mem.endsWith(u8, base, ".fill")) {
        for (table) |t| if (std.mem.eql(u8, t[0], base)) return t[1];
        base = base[0 .. base.len - ".fill".len];
    }
    for (table) |t| if (std.mem.eql(u8, t[0], base)) return t[1];
    // An icon of the framework by its own name: letters, digits, and _.
    for (symbol) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return null;
    return symbol;
}

test "tabs: the icons of the symbols" {
    try std.testing.expectEqualStrings("ic_menu_my_calendar", drawableName("calendar").?);
    try std.testing.expectEqualStrings("ic_menu_preferences", drawableName("gearshape.fill").?);
    try std.testing.expectEqualStrings("star_big_on", drawableName("star.fill").?);
    try std.testing.expectEqualStrings("ic_menu_search", drawableName("ic_menu_search").?);
    try std.testing.expect(drawableName("no.such.symbol") == null);
    try std.testing.expect(drawableName("") == null);
}
