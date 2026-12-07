//! The calls of the API on a widget that are not options of a kind: the
//! geometry managers, bind, event generate, focus, grab, the clipboard,
//! wm, and winfo. tools/api-gen writes the C function, the Go method,
//! and the Rust method of each one from this list, as it writes the
//! kinds from `api.kinds`.
//!
//! A call has the Tk words before the path of the widget (`head`), the
//! name of its function in each language (`name`, in snake case), and
//! the options struct of its pairs (`Options`, or void for none). With
//! `index`, an int follows the path (the column of `grid
//! columnconfigure`). The first `positional` fields of the options are
//! words after the path, and arguments of the function in each language
//! (the sequence and the command of `bind`). A word `$w` of `head` is the
//! path; with none, the path follows `head`. A `Query` gives a value
//! (`Result`): text, an int, or a boolean.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("types.zig");

pub fn Call(comptime name_: []const u8, comptime head_: []const []const u8, comptime index_: bool, comptime O: type, comptime positional_: usize, comptime doc_: []const u8) type {
    return struct {
        pub const name = name_;
        pub const head = head_;
        pub const index = index_;
        pub const Options = O;
        pub const positional = positional_;
        pub const Result = void;
        pub const doc = doc_;
    };
}

/// A call with no options that gives a value: text, an int, or a boolean.
pub fn Query(comptime name_: []const u8, comptime head_: []const []const u8, comptime R: type, comptime doc_: []const u8) type {
    return struct {
        pub const name = name_;
        pub const head = head_;
        pub const index = false;
        pub const Options = void;
        pub const positional = 0;
        pub const Result = R;
        pub const doc = doc_;
    };
}

pub const focus = Call("focus", &.{ "focus", "$w" }, false, void, 0, "Gives the keyboard focus to the widget, when its window has the focus (focus).");
pub const focus_force = Call("focus_force", &.{ "focus", "-force", "$w" }, false, void, 0, "Gives the keyboard focus to the widget, and its window the focus of the screen (focus -force).");
pub const grab_set = Call("grab_set", &.{ "grab", "set", "$w" }, false, void, 0, "Sends the events of the mouse and the keys of the app only to the widget and its children (grab set).");
pub const grab_release = Call("grab_release", &.{ "grab", "release", "$w" }, false, void, 0, "Ends the grab of the widget (grab release).");
pub const raise = Call("raise", &.{ "raise", "$w" }, false, void, 0, "Puts the widget above its siblings (raise).");
pub const lower = Call("lower", &.{ "lower", "$w" }, false, void, 0, "Puts the widget below its siblings (lower).");
pub const bell = Call("bell", &.{ "bell", "-displayof", "$w" }, false, void, 0, "Rings the bell of the display of the widget (bell).");
pub const clipboard_clear = Call("clipboard_clear", &.{ "clipboard", "clear", "-displayof", "$w" }, false, void, 0, "Empties the clipboard (clipboard clear).");
pub const clipboard_append = Call("clipboard_append", &.{ "clipboard", "append", "-displayof", "$w", "--" }, false, t.Text, 1, "Adds text to the clipboard (clipboard append). Clear it first to set it.");
pub const clipboard_get = Query("clipboard_get", &.{ "clipboard", "get", "-displayof", "$w" }, []const u8, "The text of the clipboard (clipboard get).");
pub const wm_title = Call("wm_title", &.{ "wm", "title", "$w" }, false, t.Title, 1, "Sets the title of the window of the toplevel widget (wm title).");
pub const wm_geometry = Call("wm_geometry", &.{ "wm", "geometry", "$w" }, false, t.Geometry, 1, "Sets the size and the place of the window, such as 400x300 or +10+20 (wm geometry).");
pub const wm_state = Query("wm_state", &.{ "wm", "state", "$w" }, []const u8, "The state of the window: normal, iconic, withdrawn, or zoomed (wm state).");
pub const wm_withdraw = Call("wm_withdraw", &.{ "wm", "withdraw", "$w" }, false, void, 0, "Hides the window (wm withdraw).");
pub const wm_deiconify = Call("wm_deiconify", &.{ "wm", "deiconify", "$w" }, false, void, 0, "Shows the window (wm deiconify).");
pub const wm_iconify = Call("wm_iconify", &.{ "wm", "iconify", "$w" }, false, void, 0, "Makes the window an icon (wm iconify).");
pub const winfo_width = Query("winfo_width", &.{ "winfo", "width", "$w" }, i64, "The width of the widget on the screen, in pixels (winfo width).");
pub const winfo_height = Query("winfo_height", &.{ "winfo", "height", "$w" }, i64, "The height of the widget on the screen, in pixels (winfo height).");
pub const winfo_x = Query("winfo_x", &.{ "winfo", "x", "$w" }, i64, "The x of the widget in its parent (winfo x).");
pub const winfo_y = Query("winfo_y", &.{ "winfo", "y", "$w" }, i64, "The y of the widget in its parent (winfo y).");
pub const winfo_rootx = Query("winfo_rootx", &.{ "winfo", "rootx", "$w" }, i64, "The x of the widget on the screen (winfo rootx).");
pub const winfo_rooty = Query("winfo_rooty", &.{ "winfo", "rooty", "$w" }, i64, "The y of the widget on the screen (winfo rooty).");
pub const winfo_reqwidth = Query("winfo_reqwidth", &.{ "winfo", "reqwidth", "$w" }, i64, "The width that the widget asks for (winfo reqwidth).");
pub const winfo_reqheight = Query("winfo_reqheight", &.{ "winfo", "reqheight", "$w" }, i64, "The height that the widget asks for (winfo reqheight).");
pub const winfo_ismapped = Query("winfo_ismapped", &.{ "winfo", "ismapped", "$w" }, bool, "True when the widget is on the screen (winfo ismapped).");
pub const winfo_viewable = Query("winfo_viewable", &.{ "winfo", "viewable", "$w" }, bool, "True when the widget and each of its parents are on the screen (winfo viewable).");
pub const winfo_class = Query("winfo_class", &.{ "winfo", "class", "$w" }, []const u8, "The class of the widget, such as Button (winfo class).");
pub const winfo_manager = Query("winfo_manager", &.{ "winfo", "manager", "$w" }, []const u8, "The geometry manager of the widget: pack, grid, place, or empty (winfo manager).");

pub const list = .{
    Call("pack", &.{ "pack", "configure" }, false, t.Pack, 0, "Packs the widget in its container (pack configure)."),
    Call("pack_forget", &.{ "pack", "forget" }, false, void, 0, "Takes the widget out of the packing of its container (pack forget)."),
    Call("grid", &.{ "grid", "configure" }, false, t.Grid, 0, "Puts the widget in the grid of its container (grid configure)."),
    Call("grid_forget", &.{ "grid", "forget" }, false, void, 0, "Takes the widget out of the grid of its container (grid forget)."),
    Call("grid_columnconfigure", &.{ "grid", "columnconfigure" }, true, t.GridLine, 0, "Sets the column index of the grid of this container (grid columnconfigure)."),
    Call("grid_rowconfigure", &.{ "grid", "rowconfigure" }, true, t.GridLine, 0, "Sets the row index of the grid of this container (grid rowconfigure)."),
    Call("place", &.{ "place", "configure" }, false, t.Place, 0, "Places the widget in its container (place configure)."),
    Call("bind", &.{"bind"}, false, t.Bind, 2, "Calls command on each event of sequence in the widget, such as <Button-1> or <Key-Return> (bind). It takes the place of the binding of the same sequence."),
    Call("event_generate", &.{ "event", "generate" }, false, t.EventGenerate, 1, "Sends the event of sequence to the widget (event generate)."),
    Call("place_forget", &.{ "place", "forget" }, false, void, 0, "Takes the widget out of the placing of its container (place forget)."),
    focus,
    focus_force,
    grab_set,
    grab_release,
    raise,
    lower,
    bell,
    clipboard_clear,
    clipboard_append,
    clipboard_get,
    wm_title,
    wm_geometry,
    wm_state,
    wm_withdraw,
    wm_deiconify,
    wm_iconify,
    winfo_width,
    winfo_height,
    winfo_x,
    winfo_y,
    winfo_rootx,
    winfo_rooty,
    winfo_reqwidth,
    winfo_reqheight,
    winfo_ismapped,
    winfo_viewable,
    winfo_class,
    winfo_manager,
};
