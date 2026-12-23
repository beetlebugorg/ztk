//! The defaults of the classic widgets of Tk on Windows (ztk#2400): the
//! names of the colors of the system, such as SystemButtonFace, and the
//! other defaults that differ from X11. They count with the classic theme
//! and the windowing system win32. The values are those of wish 9.1.0 on
//! Windows, from tools/tk-fuzz.tcl.
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");

const Entry = struct { []const u8, []const u8, []const u8 };

/// The class command, the option, and the default of Tk on Windows.
pub const table = [_]Entry{
    .{ "button", "-activebackground", "SystemButtonFace" },
    .{ "button", "-activeforeground", "SystemButtonText" },
    .{ "button", "-background", "SystemButtonFace" },
    .{ "button", "-borderwidth", "2" },
    .{ "button", "-disabledforeground", "SystemDisabledText" },
    .{ "button", "-foreground", "SystemButtonText" },
    .{ "button", "-highlightbackground", "SystemButtonFace" },
    .{ "button", "-highlightcolor", "SystemWindowFrame" },
    .{ "button", "-padx", "1" },
    .{ "button", "-pady", "1" },
    .{ "canvas", "-background", "SystemButtonFace" },
    .{ "canvas", "-highlightbackground", "SystemButtonFace" },
    .{ "canvas", "-highlightcolor", "SystemWindowFrame" },
    .{ "canvas", "-highlightthickness", "2" },
    .{ "canvas", "-insertbackground", "SystemButtonText" },
    .{ "canvas", "-selectbackground", "SystemHighlight" },
    .{ "canvas", "-selectforeground", "SystemHighlightText" },
    .{ "checkbutton", "-activebackground", "SystemButtonFace" },
    .{ "checkbutton", "-activeforeground", "SystemWindowText" },
    .{ "checkbutton", "-background", "SystemButtonFace" },
    .{ "checkbutton", "-borderwidth", "2" },
    .{ "checkbutton", "-disabledforeground", "SystemDisabledText" },
    .{ "checkbutton", "-foreground", "SystemWindowText" },
    .{ "checkbutton", "-highlightbackground", "SystemButtonFace" },
    .{ "checkbutton", "-highlightcolor", "SystemWindowFrame" },
    .{ "checkbutton", "-selectcolor", "SystemWindow" },
    .{ "entry", "-background", "SystemWindow" },
    .{ "entry", "-disabledbackground", "SystemButtonFace" },
    .{ "entry", "-disabledforeground", "SystemDisabledText" },
    .{ "entry", "-foreground", "SystemWindowText" },
    .{ "entry", "-highlightbackground", "SystemButtonFace" },
    .{ "entry", "-highlightcolor", "SystemWindowFrame" },
    .{ "entry", "-highlightthickness", "0" },
    .{ "entry", "-insertbackground", "SystemWindowText" },
    .{ "entry", "-placeholderforeground", "SystemPlaceHolderText" },
    .{ "entry", "-readonlybackground", "SystemButtonFace" },
    .{ "entry", "-selectbackground", "SystemHighlight" },
    .{ "entry", "-selectforeground", "SystemHighlightText" },
    .{ "frame", "-background", "SystemButtonFace" },
    .{ "frame", "-highlightbackground", "SystemButtonFace" },
    .{ "frame", "-highlightcolor", "SystemWindowFrame" },
    .{ "label", "-activebackground", "SystemButtonFace" },
    .{ "label", "-activeforeground", "SystemButtonText" },
    .{ "label", "-background", "SystemButtonFace" },
    .{ "label", "-borderwidth", "2" },
    .{ "label", "-disabledforeground", "SystemDisabledText" },
    .{ "label", "-foreground", "SystemButtonText" },
    .{ "label", "-highlightbackground", "SystemButtonFace" },
    .{ "label", "-highlightcolor", "SystemWindowFrame" },
    .{ "labelframe", "-background", "SystemButtonFace" },
    .{ "labelframe", "-foreground", "SystemButtonText" },
    .{ "labelframe", "-highlightbackground", "SystemButtonFace" },
    .{ "labelframe", "-highlightcolor", "SystemWindowFrame" },
    .{ "listbox", "-activestyle", "underline" },
    .{ "listbox", "-background", "SystemWindow" },
    .{ "listbox", "-disabledforeground", "SystemDisabledText" },
    .{ "listbox", "-foreground", "SystemButtonText" },
    .{ "listbox", "-highlightbackground", "SystemButtonFace" },
    .{ "listbox", "-highlightcolor", "SystemWindowFrame" },
    .{ "listbox", "-inactiveselectbackground", "#d9d9d9" },
    .{ "listbox", "-inactiveselectforeground", "SystemButtonText" },
    .{ "listbox", "-selectbackground", "SystemHighlight" },
    .{ "listbox", "-selectforeground", "SystemHighlightText" },
    .{ "menu", "-activebackground", "SystemHighlight" },
    .{ "menu", "-activeforeground", "SystemHighlightText" },
    .{ "menu", "-activerelief", "flat" },
    .{ "menu", "-background", "SystemMenu" },
    .{ "menu", "-disabledforeground", "SystemDisabledText" },
    .{ "menu", "-font", "{Segoe UI} 9" },
    .{ "menu", "-foreground", "SystemMenuText" },
    .{ "menu", "-relief", "flat" },
    .{ "menu", "-selectcolor", "SystemMenuText" },
    .{ "menubutton", "-activebackground", "SystemButtonFace" },
    .{ "menubutton", "-activeforeground", "SystemButtonText" },
    .{ "menubutton", "-background", "SystemButtonFace" },
    .{ "menubutton", "-disabledforeground", "SystemDisabledText" },
    .{ "menubutton", "-foreground", "SystemButtonText" },
    .{ "menubutton", "-highlightbackground", "SystemButtonFace" },
    .{ "menubutton", "-highlightcolor", "SystemWindowFrame" },
    .{ "message", "-background", "SystemButtonFace" },
    .{ "message", "-foreground", "SystemButtonText" },
    .{ "message", "-highlightbackground", "SystemButtonFace" },
    .{ "message", "-highlightcolor", "SystemWindowFrame" },
    .{ "panedwindow", "-background", "SystemButtonFace" },
    .{ "radiobutton", "-activebackground", "SystemButtonFace" },
    .{ "radiobutton", "-activeforeground", "SystemWindowText" },
    .{ "radiobutton", "-background", "SystemButtonFace" },
    .{ "radiobutton", "-borderwidth", "2" },
    .{ "radiobutton", "-disabledforeground", "SystemDisabledText" },
    .{ "radiobutton", "-foreground", "SystemWindowText" },
    .{ "radiobutton", "-highlightbackground", "SystemButtonFace" },
    .{ "radiobutton", "-highlightcolor", "SystemWindowFrame" },
    .{ "radiobutton", "-selectcolor", "SystemWindow" },
    .{ "scale", "-activebackground", "SystemButtonFace" },
    .{ "scale", "-background", "SystemButtonFace" },
    .{ "scale", "-foreground", "SystemButtonText" },
    .{ "scale", "-highlightbackground", "SystemButtonFace" },
    .{ "scale", "-highlightcolor", "SystemWindowFrame" },
    .{ "scale", "-highlightthickness", "2" },
    .{ "scale", "-troughcolor", "SystemScrollbar" },
    .{ "scrollbar", "-activebackground", "SystemButtonFace" },
    .{ "scrollbar", "-background", "SystemButtonFace" },
    .{ "scrollbar", "-borderwidth", "0" },
    .{ "scrollbar", "-highlightbackground", "SystemButtonFace" },
    .{ "scrollbar", "-highlightcolor", "SystemWindowFrame" },
    .{ "scrollbar", "-troughcolor", "SystemScrollbar" },
    .{ "spinbox", "-activebackground", "SystemButtonFace" },
    .{ "spinbox", "-background", "SystemWindow" },
    .{ "spinbox", "-buttonbackground", "SystemButtonFace" },
    .{ "spinbox", "-disabledbackground", "SystemButtonFace" },
    .{ "spinbox", "-disabledforeground", "SystemDisabledText" },
    .{ "spinbox", "-foreground", "SystemWindowText" },
    .{ "spinbox", "-highlightbackground", "SystemButtonFace" },
    .{ "spinbox", "-highlightcolor", "SystemWindowFrame" },
    .{ "spinbox", "-highlightthickness", "0" },
    .{ "spinbox", "-insertbackground", "SystemWindowText" },
    .{ "spinbox", "-placeholderforeground", "SystemPlaceHolderText" },
    .{ "spinbox", "-readonlybackground", "SystemButtonFace" },
    .{ "spinbox", "-selectbackground", "SystemHighlight" },
    .{ "spinbox", "-selectforeground", "SystemHighlightText" },
    .{ "text", "-background", "SystemWindow" },
    .{ "text", "-foreground", "SystemWindowText" },
    .{ "text", "-highlightbackground", "SystemButtonFace" },
    .{ "text", "-highlightcolor", "SystemWindowFrame" },
    .{ "text", "-highlightthickness", "0" },
    .{ "text", "-inactiveselectbackground", "" },
    .{ "text", "-insertbackground", "SystemWindowText" },
    .{ "text", "-selectbackground", "SystemHighlight" },
    .{ "text", "-selectforeground", "SystemHighlightText" },
    .{ "toplevel", "-background", "SystemButtonFace" },
    .{ "toplevel", "-highlightbackground", "SystemButtonFace" },
    .{ "toplevel", "-highlightcolor", "SystemWindowFrame" },
};

/// The default that `configure` lists in wish 9.1 on Windows where it is
/// not the value of a new widget: a menu of Tk 9.1 lists the defaults 0
/// and TkMenuFont, and gets the border and the font of the menus of the
/// system when it is made (the value table above).
pub const listed9 = [_]Entry{
    .{ "menu", "-activeborderwidth", "0" },
    .{ "menu", "-borderwidth", "0" },
    .{ "menu", "-font", "TkMenuFont" },
};

/// The default on Windows of option `opt` of the widgets of `class`, or
/// null when it is the default of X11.
pub fn find(class: []const u8, opt: []const u8) ?[]const u8 {
    return findIn(&table, class, opt);
}

/// The default that `configure` lists in Tcl 9 on Windows, or null when it
/// is the one of `find`.
pub fn findListed9(class: []const u8, opt: []const u8) ?[]const u8 {
    return findIn(&listed9, class, opt);
}

fn findIn(entries: []const Entry, class: []const u8, opt: []const u8) ?[]const u8 {
    for (entries) |e| {
        if (std.mem.eql(u8, e[0], class) and std.mem.eql(u8, e[1], opt)) return e[2];
    }
    return null;
}
