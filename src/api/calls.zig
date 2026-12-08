//! The calls of the API that are not options of a kind: the geometry
//! managers, bind, focus, wm, winfo, the clipboard, the dialogs, and the
//! commands of the app. tools/api-gen writes the C function, the Go
//! method, and the Rust method of each one from this list, as it writes
//! the kinds from `api.kinds`: one file for each group in each language
//! (`bindings/c/ztk/GROUP.h`, `bindings/go/GROUP_gen.go`,
//! `bindings/rust/src/calls/GROUP.rs`).
//!
//! A call (`Spec`) has the Tk words of its command (`head`), the name of
//! its function in each language (`name`, in snake case), and the options
//! struct of its pairs (`Options`, or void for none). The call is on a
//! widget, or on the app (`target = .ui`). On a widget, a word `$w` of
//! `head` is the path; with none, the path follows `head`. With `index`,
//! an int follows the path (the column of `grid columnconfigure`). The
//! first `positional` fields of the options are words after that, and
//! arguments of the function in each language (the sequence and the
//! command of `bind`). `Result` is the value of the call: void, text, an
//! int, or a boolean. `on` names the widget commands of a call that
//! the widgets of more than one kind share, for the command reference.
//!
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("types.zig");

pub const Target = enum { widget, ui };

pub const Spec = struct {
    name: []const u8,
    head: []const []const u8,
    /// The widget commands of a call with the head `$w SUB` that the
    /// widgets of more than one kind share, such as "ttk::entry", for the
    /// pages of the command reference (docs/site/fm/ztk.tcl).
    on: []const []const u8 = &.{},
    index: bool = false,
    Options: type = void,
    positional: usize = 0,
    Result: type = void,
    target: Target = .widget,
    /// The callback runs one time, and then goes away (`after`).
    once: bool = false,
    doc: []const u8,
};

pub fn Call(comptime s: Spec) type {
    return struct {
        pub const name = s.name;
        pub const head = s.head;
        pub const on = s.on;
        pub const index = s.index;
        pub const Options = s.Options;
        pub const positional = s.positional;
        pub const Result = s.Result;
        pub const target = s.target;
        pub const once = s.once;
        pub const doc = s.doc;
    };
}

/// A group of calls: one file in each language.
pub fn Group(comptime name_: []const u8, comptime doc_: []const u8, comptime calls_: anytype) type {
    return struct {
        pub const name = name_;
        pub const doc = doc_;
        pub const calls = calls_;
    };
}

// geometry

pub const pack = Call(.{ .name = "pack", .head = &.{ "pack", "configure" }, .Options = t.Pack, .doc = "Packs the widget in its container (pack configure)." });
pub const pack_forget = Call(.{ .name = "pack_forget", .head = &.{ "pack", "forget" }, .doc = "Takes the widget out of the packing of its container (pack forget)." });
pub const grid = Call(.{ .name = "grid", .head = &.{ "grid", "configure" }, .Options = t.Grid, .doc = "Puts the widget in the grid of its container (grid configure)." });
pub const grid_forget = Call(.{ .name = "grid_forget", .head = &.{ "grid", "forget" }, .doc = "Takes the widget out of the grid of its container (grid forget)." });
pub const grid_columnconfigure = Call(.{ .name = "grid_columnconfigure", .head = &.{ "grid", "columnconfigure" }, .index = true, .Options = t.GridLine, .doc = "Sets the column index of the grid of this container (grid columnconfigure)." });
pub const grid_rowconfigure = Call(.{ .name = "grid_rowconfigure", .head = &.{ "grid", "rowconfigure" }, .index = true, .Options = t.GridLine, .doc = "Sets the row index of the grid of this container (grid rowconfigure)." });
pub const place = Call(.{ .name = "place", .head = &.{ "place", "configure" }, .Options = t.Place, .doc = "Places the widget in its container (place configure)." });
pub const place_forget = Call(.{ .name = "place_forget", .head = &.{ "place", "forget" }, .doc = "Takes the widget out of the placing of its container (place forget)." });
pub const raise = Call(.{ .name = "raise", .head = &.{ "raise", "$w" }, .doc = "Puts the widget above its siblings (raise)." });
pub const lower = Call(.{ .name = "lower", .head = &.{ "lower", "$w" }, .doc = "Puts the widget below its siblings (lower)." });

// event

pub const bind = Call(.{ .name = "bind", .head = &.{"bind"}, .Options = t.Bind, .positional = 2, .doc = "Calls command on each event of sequence in the widget, such as <Button-1> or <Key-Return> (bind). It takes the place of the binding of the same sequence." });
pub const event_generate = Call(.{ .name = "event_generate", .head = &.{ "event", "generate" }, .Options = t.EventGenerate, .positional = 1, .doc = "Sends the event of sequence to the widget (event generate)." });
pub const focus = Call(.{ .name = "focus", .head = &.{ "focus", "$w" }, .doc = "Gives the keyboard focus to the widget, when its window has the focus (focus)." });
pub const focus_force = Call(.{ .name = "focus_force", .head = &.{ "focus", "-force", "$w" }, .doc = "Gives the keyboard focus to the widget, and its window the focus of the screen (focus -force)." });
pub const grab_set = Call(.{ .name = "grab_set", .head = &.{ "grab", "set", "$w" }, .doc = "Sends the events of the mouse and the keys of the app only to the widget and its children (grab set)." });
pub const grab_release = Call(.{ .name = "grab_release", .head = &.{ "grab", "release", "$w" }, .doc = "Ends the grab of the widget (grab release)." });

// wm

pub const wm_title = Call(.{ .name = "wm_title", .head = &.{ "wm", "title", "$w" }, .Options = t.Title, .positional = 1, .doc = "Sets the title of the window of the toplevel widget (wm title)." });
pub const wm_geometry = Call(.{ .name = "wm_geometry", .head = &.{ "wm", "geometry", "$w" }, .Options = t.Geometry, .positional = 1, .doc = "Sets the size and the place of the window, such as 400x300 or +10+20 (wm geometry)." });
pub const wm_state = Call(.{ .name = "wm_state", .head = &.{ "wm", "state", "$w" }, .Result = []const u8, .doc = "The state of the window: normal, iconic, withdrawn, or zoomed (wm state)." });
pub const wm_withdraw = Call(.{ .name = "wm_withdraw", .head = &.{ "wm", "withdraw", "$w" }, .doc = "Hides the window (wm withdraw)." });
pub const wm_deiconify = Call(.{ .name = "wm_deiconify", .head = &.{ "wm", "deiconify", "$w" }, .doc = "Shows the window (wm deiconify)." });
pub const wm_iconify = Call(.{ .name = "wm_iconify", .head = &.{ "wm", "iconify", "$w" }, .doc = "Makes the window an icon (wm iconify)." });
pub const titlebar = Call(.{ .name = "titlebar", .head = &.{ "ztk::titlebar", "$w" }, .Result = []const u8, .doc = "Gives the path of a frame in the title bar of the toplevel, for widgets in the bar, as the unified toolbar of macOS (ztk::titlebar)." });

// winfo

pub const winfo_width = Call(.{ .name = "winfo_width", .head = &.{ "winfo", "width", "$w" }, .Result = i64, .doc = "The width of the widget on the screen, in pixels (winfo width)." });
pub const winfo_height = Call(.{ .name = "winfo_height", .head = &.{ "winfo", "height", "$w" }, .Result = i64, .doc = "The height of the widget on the screen, in pixels (winfo height)." });
pub const winfo_x = Call(.{ .name = "winfo_x", .head = &.{ "winfo", "x", "$w" }, .Result = i64, .doc = "The x of the widget in its parent (winfo x)." });
pub const winfo_y = Call(.{ .name = "winfo_y", .head = &.{ "winfo", "y", "$w" }, .Result = i64, .doc = "The y of the widget in its parent (winfo y)." });
pub const winfo_rootx = Call(.{ .name = "winfo_rootx", .head = &.{ "winfo", "rootx", "$w" }, .Result = i64, .doc = "The x of the widget on the screen (winfo rootx)." });
pub const winfo_rooty = Call(.{ .name = "winfo_rooty", .head = &.{ "winfo", "rooty", "$w" }, .Result = i64, .doc = "The y of the widget on the screen (winfo rooty)." });
pub const winfo_reqwidth = Call(.{ .name = "winfo_reqwidth", .head = &.{ "winfo", "reqwidth", "$w" }, .Result = i64, .doc = "The width that the widget asks for (winfo reqwidth)." });
pub const winfo_reqheight = Call(.{ .name = "winfo_reqheight", .head = &.{ "winfo", "reqheight", "$w" }, .Result = i64, .doc = "The height that the widget asks for (winfo reqheight)." });
pub const winfo_ismapped = Call(.{ .name = "winfo_ismapped", .head = &.{ "winfo", "ismapped", "$w" }, .Result = bool, .doc = "True when the widget is on the screen (winfo ismapped)." });
pub const winfo_viewable = Call(.{ .name = "winfo_viewable", .head = &.{ "winfo", "viewable", "$w" }, .Result = bool, .doc = "True when the widget and each of its parents are on the screen (winfo viewable)." });
pub const winfo_class = Call(.{ .name = "winfo_class", .head = &.{ "winfo", "class", "$w" }, .Result = []const u8, .doc = "The class of the widget, such as Button (winfo class)." });
pub const winfo_manager = Call(.{ .name = "winfo_manager", .head = &.{ "winfo", "manager", "$w" }, .Result = []const u8, .doc = "The geometry manager of the widget: pack, grid, place, or empty (winfo manager)." });

// clipboard

pub const clipboard_clear = Call(.{ .name = "clipboard_clear", .head = &.{ "clipboard", "clear", "-displayof", "$w" }, .doc = "Empties the clipboard (clipboard clear)." });
pub const clipboard_append = Call(.{ .name = "clipboard_append", .head = &.{ "clipboard", "append", "-displayof", "$w", "--" }, .Options = t.TextArg, .positional = 1, .doc = "Adds text to the clipboard (clipboard append). Clear it first to set it." });
pub const clipboard_get = Call(.{ .name = "clipboard_get", .head = &.{ "clipboard", "get", "-displayof", "$w" }, .Result = []const u8, .doc = "The text of the clipboard (clipboard get)." });

// popup

pub const popup = Call(.{ .name = "popup", .head = &.{"tk_popup"}, .Options = t.Popup, .positional = 2, .doc = "Shows the menu at x and y on the screen, as a menu of a right click (tk_popup)." });

// dialog

pub const message_box = Call(.{ .name = "message_box", .head = &.{"tk_messageBox"}, .Options = t.MessageBox, .Result = []const u8, .target = .ui, .doc = "Shows a message and waits for a button, and gives the name of the button, such as ok or yes (tk_messageBox)." });
pub const choose_color = Call(.{ .name = "choose_color", .head = &.{"tk_chooseColor"}, .Options = t.ChooseColor, .Result = []const u8, .target = .ui, .doc = "Shows the color chooser and gives the color, such as #ff8000, or an empty text when the user cancels (tk_chooseColor)." });
pub const get_open_file = Call(.{ .name = "get_open_file", .head = &.{"tk_getOpenFile"}, .Options = t.FileDialog, .Result = []const u8, .target = .ui, .doc = "Shows the file chooser to open a file and gives its path, or an empty text when the user cancels (tk_getOpenFile)." });
pub const get_save_file = Call(.{ .name = "get_save_file", .head = &.{"tk_getSaveFile"}, .Options = t.FileDialog, .Result = []const u8, .target = .ui, .doc = "Shows the file chooser to save a file and gives its path, or an empty text when the user cancels (tk_getSaveFile)." });
pub const choose_directory = Call(.{ .name = "choose_directory", .head = &.{"tk_chooseDirectory"}, .Options = t.ChooseDirectory, .Result = []const u8, .target = .ui, .doc = "Shows the folder chooser and gives the path of the folder, or an empty text when the user cancels (tk_chooseDirectory)." });

// bindtags

pub const bindtags_get = Call(.{ .name = "bindtags_get", .head = &.{ "bindtags", "$w" }, .Result = []const u8, .doc = "The binding tags of the widget, as a Tcl list in the order that their bindings run (bindtags)." });
pub const bindtags_set = Call(.{ .name = "bindtags_set", .head = &.{ "bindtags", "$w" }, .Options = t.Tags, .positional = 1, .doc = "Sets the binding tags of the widget, a Tcl list; an empty list sets the default tags (bindtags)." });

// font

pub const font_create = Call(.{ .name = "font_create", .head = &.{ "font", "create" }, .Options = t.FontSpec, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a named font, which the option font of a widget can name, and gives its name (font create)." });
pub const font_configure = Call(.{ .name = "font_configure", .head = &.{ "font", "configure" }, .Options = t.FontSpec, .positional = 1, .target = .ui, .doc = "Changes the look of a named font; each widget with the font changes (font configure)." });
pub const font_delete = Call(.{ .name = "font_delete", .head = &.{ "font", "delete" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Deletes a named font (font delete)." });
pub const font_measure = Call(.{ .name = "font_measure", .head = &.{ "font", "measure" }, .Options = t.FontText, .positional = 2, .Result = i64, .target = .ui, .doc = "The width in pixels of the text in the font (font measure)." });
pub const font_families = Call(.{ .name = "font_families", .head = &.{ "font", "families" }, .Result = []const u8, .target = .ui, .doc = "The font families of the system, as a Tcl list (font families)." });
pub const font_actual = Call(.{ .name = "font_actual", .head = &.{ "font", "actual" }, .Options = t.FontQuery, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The value of an option of the font that the system gives, such as -family or -size (font actual)." });
pub const font_metrics = Call(.{ .name = "font_metrics", .head = &.{ "font", "metrics" }, .Options = t.FontQuery, .positional = 2, .Result = i64, .target = .ui, .doc = "A metric of the font in pixels: -ascent, -descent, -linespace, or -fixed (font metrics)." });

// image

pub const image_create_photo = Call(.{ .name = "image_create_photo", .head = &.{ "image", "create", "photo" }, .Options = t.Photo, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a photo image from a file or from data, which the option image of a widget can name, and gives its name (image create photo)." });
pub const image_delete = Call(.{ .name = "image_delete", .head = &.{ "image", "delete" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Deletes an image (image delete)." });
pub const image_width = Call(.{ .name = "image_width", .head = &.{ "image", "width" }, .Options = t.Name, .positional = 1, .Result = i64, .target = .ui, .doc = "The width of an image in pixels (image width)." });
pub const image_height = Call(.{ .name = "image_height", .head = &.{ "image", "height" }, .Options = t.Name, .positional = 1, .Result = i64, .target = .ui, .doc = "The height of an image in pixels (image height)." });
pub const image_type = Call(.{ .name = "image_type", .head = &.{ "image", "type" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The type of an image, such as photo or bitmap (image type)." });
pub const image_names = Call(.{ .name = "image_names", .head = &.{ "image", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the images, as a Tcl list (image names)." });

// option

pub const option_add = Call(.{ .name = "option_add", .head = &.{ "option", "add" }, .Options = t.OptionAdd, .positional = 2, .target = .ui, .doc = "Adds an entry to the option database, the default of an option for each widget that the pattern names, such as *Button.background (option add)." });
pub const option_get = Call(.{ .name = "option_get", .head = &.{ "option", "get", "$w" }, .Options = t.OptionQuery, .positional = 2, .Result = []const u8, .doc = "The value of the option database for the widget, by the name and the class of the option, or empty (option get)." });
pub const option_clear = Call(.{ .name = "option_clear", .head = &.{ "option", "clear" }, .target = .ui, .doc = "Empties the option database (option clear)." });

// selection

pub const selection_get = Call(.{ .name = "selection_get", .head = &.{ "selection", "get", "-displayof", "$w" }, .Options = t.SelectionGet, .Result = []const u8, .doc = "The data of a selection of the display of the widget, PRIMARY by default (selection get)." });
pub const selection_clear = Call(.{ .name = "selection_clear", .head = &.{ "selection", "clear", "-displayof", "$w" }, .Options = t.SelectionName, .doc = "Clears a selection of the display of the widget, PRIMARY by default (selection clear)." });

// tk

pub const tk_appname = Call(.{ .name = "tk_appname", .head = &.{ "tk", "appname" }, .Result = []const u8, .target = .ui, .doc = "The name of the app (tk appname)." });
pub const tk_set_appname = Call(.{ .name = "tk_set_appname", .head = &.{ "tk", "appname" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Sets the name of the app, and gives the name, which Tk makes unique (tk appname)." });
pub const tk_scaling = Call(.{ .name = "tk_scaling", .head = &.{ "tk", "scaling" }, .Result = []const u8, .target = .ui, .doc = "The pixels of a point on the screen, as a decimal number (tk scaling)." });
pub const tk_set_scaling = Call(.{ .name = "tk_set_scaling", .head = &.{ "tk", "scaling" }, .Options = t.Scaling, .positional = 1, .target = .ui, .doc = "Sets the pixels of a point, which scales the sizes in points (tk scaling)." });
pub const tk_windowingsystem = Call(.{ .name = "tk_windowingsystem", .head = &.{ "tk", "windowingsystem" }, .Result = []const u8, .target = .ui, .doc = "The window system: aqua, win32, or x11 (tk windowingsystem)." });
pub const tkwait_variable = Call(.{ .name = "tkwait_variable", .head = &.{ "tkwait", "variable" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Runs the events of the app until a script or a callback sets the global variable (tkwait variable)." });
pub const tkwait_window = Call(.{ .name = "tkwait_window", .head = &.{ "tkwait", "window", "$w" }, .doc = "Runs the events of the app until the widget is destroyed (tkwait window)." });
pub const tkwait_visibility = Call(.{ .name = "tkwait_visibility", .head = &.{ "tkwait", "visibility", "$w" }, .doc = "Runs the events of the app until the visibility of the widget changes (tkwait visibility)." });

// system: the ztk:: commands of the clock, the pictures, the taskbar,
// the recent documents, the global shortcuts, and the limits

pub const clock_get = Call(.{ .name = "clock_get", .head = &.{ "ztk::clock", "get" }, .Result = i64, .target = .ui, .doc = "The time of the animation clock in milliseconds (ztk::clock get)." });
pub const clock_set = Call(.{ .name = "clock_set", .head = &.{ "ztk::clock", "set" }, .Options = t.Ms, .positional = 1, .target = .ui, .doc = "Sets the animation clock, on the headless backend, and asks for a frame, so each animation moves to that time (ztk::clock set)." });
pub const snapshot = Call(.{ .name = "snapshot", .head = &.{ "ztk::snapshot", "$w" }, .Result = []const u8, .doc = "The PNG of the widget in the last frame of its toplevel, as base64 (ztk::snapshot)." });
pub const widget_tree = Call(.{ .name = "widget_tree", .head = &.{ "ztk::tree", "$w" }, .Result = []const u8, .doc = "The widget and each widget under it, one Tcl list each of its path, its class, and its place and size (ztk::tree)." });
pub const recent_add = Call(.{ .name = "recent_add", .head = &.{ "ztk::recent", "add" }, .Options = t.FileArg, .positional = 1, .target = .ui, .doc = "Puts a file in the recent documents of the system and in the jump list of the app (ztk::recent add)." });
pub const recent_clear = Call(.{ .name = "recent_clear", .head = &.{ "ztk::recent", "clear" }, .target = .ui, .doc = "Empties the recent documents of the app (ztk::recent clear)." });
pub const taskbar_progress = Call(.{ .name = "taskbar_progress", .head = &.{ "ztk::taskbar", "progress" }, .Result = []const u8, .target = .ui, .doc = "The progress on the button of the app in the taskbar or the Dock (ztk::taskbar progress)." });
pub const taskbar_set_progress = Call(.{ .name = "taskbar_set_progress", .head = &.{ "ztk::taskbar", "progress" }, .Options = t.ProgressValue, .positional = 1, .target = .ui, .doc = "Shows a progress on the button of the app: a value from 0 to 1, indeterminate, or none to remove it (ztk::taskbar progress)." });
pub const taskbar_badge = Call(.{ .name = "taskbar_badge", .head = &.{ "ztk::taskbar", "badge" }, .Result = []const u8, .target = .ui, .doc = "The count of the badge on the button of the app (ztk::taskbar badge)." });
pub const taskbar_set_badge = Call(.{ .name = "taskbar_set_badge", .head = &.{ "ztk::taskbar", "badge" }, .Options = t.Count, .positional = 1, .target = .ui, .doc = "Shows a count on the button of the app; 0 removes it (ztk::taskbar badge)." });
pub const taskbar_attention = Call(.{ .name = "taskbar_attention", .head = &.{ "ztk::taskbar", "attention" }, .target = .ui, .doc = "Asks the user to look at the app, as a flash of its button (ztk::taskbar attention)." });
pub const hotkey_add = Call(.{ .name = "hotkey_add", .head = &.{ "ztk::hotkey", "add" }, .Options = t.Hotkey, .positional = 2, .Result = []const u8, .target = .ui, .doc = "Registers a global shortcut of the system, which runs the command when its keys go down in any app, and gives its name (ztk::hotkey add). It needs the grant hotkey of the embedder." });
pub const hotkey_remove = Call(.{ .name = "hotkey_remove", .head = &.{ "ztk::hotkey", "remove" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a global shortcut (ztk::hotkey remove)." });
pub const hotkey_names = Call(.{ .name = "hotkey_names", .head = &.{ "ztk::hotkey", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the global shortcuts, oldest first, as a Tcl list (ztk::hotkey names)." });
pub const limit_compute = Call(.{ .name = "limit_compute", .head = &.{ "ztk::limit", "-compute" }, .Options = t.Limited, .positional = 2, .Result = []const u8, .target = .ui, .doc = "Runs a Tcl script with at most limit compute units, and gives its result (ztk::limit -compute)." });
pub const limit_memory = Call(.{ .name = "limit_memory", .head = &.{ "ztk::limit", "-memory" }, .Options = t.Limited, .positional = 2, .Result = []const u8, .target = .ui, .doc = "Runs a Tcl script that can allocate at most limit bytes, and gives its result (ztk::limit -memory)." });

// more ztk:: commands: input, photos, animations, flex, the tray, and
// drag and drop

pub const inject_motion = Call(.{ .name = "inject_motion", .head = &.{ "ztk::inject", "$w", "motion" }, .Options = t.PointerArgs, .positional = 2, .doc = "Moves the pointer to x y of the toplevel, as the system would (ztk::inject motion)." });
pub const inject_press = Call(.{ .name = "inject_press", .head = &.{ "ztk::inject", "$w", "press" }, .Options = t.ButtonArgs, .positional = 3, .doc = "Presses a mouse button at x y of the toplevel (ztk::inject press)." });
pub const inject_release = Call(.{ .name = "inject_release", .head = &.{ "ztk::inject", "$w", "release" }, .Options = t.ButtonArgs, .positional = 3, .doc = "Releases a mouse button at x y of the toplevel (ztk::inject release)." });
pub const inject_wheel = Call(.{ .name = "inject_wheel", .head = &.{ "ztk::inject", "$w", "wheel" }, .Options = t.WheelArgs, .positional = 3, .doc = "Turns the wheel at x y: a delta of 120 is one step up (ztk::inject wheel)." });
pub const inject_key = Call(.{ .name = "inject_key", .head = &.{ "ztk::inject", "$w", "key" }, .Options = t.KeyArgs, .positional = 1, .doc = "Presses and releases a key, such as Return (ztk::inject key)." });
pub const inject_text = Call(.{ .name = "inject_text", .head = &.{ "ztk::inject", "$w", "text" }, .Options = t.TypedText, .positional = 1, .doc = "Types text, as an input method would (ztk::inject text)." });
pub const inject_url = Call(.{ .name = "inject_url", .head = &.{ "ztk::inject", "$w", "url" }, .Options = t.UrlArg, .positional = 1, .doc = "Opens a URL in the app, as the system does for a link of its scheme (ztk::inject url)." });
pub const inject_file = Call(.{ .name = "inject_file", .head = &.{ "ztk::inject", "$w", "file" }, .Options = t.FileArg, .positional = 1, .doc = "Opens a file in the app, as the system does for a document (ztk::inject file)." });
pub const photo_crop = Call(.{ .name = "photo_crop", .head = &.{ "ztk::photo", "crop" }, .Options = t.CropArgs, .positional = 6, .target = .ui, .doc = "Copies the rectangle x1 y1 x2 y2 of the photo src into the photo dst (ztk::photo crop)." });
pub const photo_flip = Call(.{ .name = "photo_flip", .head = &.{ "ztk::photo", "flip" }, .Options = t.FlipArgs, .positional = 3, .target = .ui, .doc = "Flips the photo src into dst: horizontal or vertical (ztk::photo flip)." });
pub const photo_orient = Call(.{ .name = "photo_orient", .head = &.{ "ztk::photo", "orient" }, .Options = t.OrientArgs, .positional = 3, .target = .ui, .doc = "Turns the photo src into dst so that a picture with the EXIF orientation shows upright (ztk::photo orient)." });
pub const photo_orientation = Call(.{ .name = "photo_orientation", .head = &.{ "ztk::photo", "orientation" }, .Options = t.ImageData, .positional = 1, .Result = i64, .target = .ui, .doc = "The EXIF orientation of a JPEG, from 1 to 8 (ztk::photo orientation)." });
pub const photo_resize = Call(.{ .name = "photo_resize", .head = &.{ "ztk::photo", "resize" }, .Options = t.ResizeArgs, .positional = 4, .target = .ui, .doc = "Scales the photo src into dst; a width or a height of 0 keeps the aspect (ztk::photo resize)." });
pub const photo_rotate = Call(.{ .name = "photo_rotate", .head = &.{ "ztk::photo", "rotate" }, .Options = t.RotateArgs, .positional = 3, .target = .ui, .doc = "Turns the photo src into dst by degrees, anticlockwise (ztk::photo rotate)." });
pub const animate = Call(.{ .name = "animate", .head = &.{ "ztk::animate", "$w" }, .Options = t.AnimateArgs, .positional = 2, .Result = []const u8, .doc = "Moves an option of the widget, such as -background, to a value over a time, and gives the id of the animation (ztk::animate)." });
pub const animate_cancel = Call(.{ .name = "animate_cancel", .head = &.{ "ztk::animate", "cancel" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Stops an animation where it is (ztk::animate cancel)." });
pub const animate_pause = Call(.{ .name = "animate_pause", .head = &.{ "ztk::animate", "pause" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Pauses an animation (ztk::animate pause)." });
pub const animate_resume = Call(.{ .name = "animate_resume", .head = &.{ "ztk::animate", "resume" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Runs a paused animation again (ztk::animate resume)." });
pub const animate_info = Call(.{ .name = "animate_info", .head = &.{ "ztk::animate", "info" }, .Result = []const u8, .target = .ui, .doc = "The ids of the running animations, as a Tcl list (ztk::animate info)." });
pub const animate_reduce = Call(.{ .name = "animate_reduce", .head = &.{ "ztk::animate", "reduce" }, .Result = bool, .target = .ui, .doc = "True when the animations are short, as the system setting to reduce motion asks (ztk::animate reduce)." });
pub const flex_container = Call(.{ .name = "flex_container", .head = &.{ "flex", "container", "$w" }, .Options = t.FlexBox, .doc = "Makes the widget a flex container, and sets its direction, wrap, alignment, gap, and padding (flex container)." });
pub const flex_item = Call(.{ .name = "flex_item", .head = &.{ "flex", "configure", "$w" }, .Options = t.FlexItem, .doc = "Puts the widget in the flex container of its parent, with its grow, shrink, basis, and alignment (flex configure)." });
pub const flex_forget = Call(.{ .name = "flex_forget", .head = &.{ "flex", "forget", "$w" }, .doc = "Takes the widget out of its flex container (flex forget)." });
pub const tray_create = Call(.{ .name = "tray_create", .head = &.{ "ztk::tray", "create", "-command" }, .Options = t.TrayArgs, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes an icon in the tray or the menu bar of the system, and gives its name. The command gets the action: click, double, or menu (ztk::tray create)." });
pub const tray_configure = Call(.{ .name = "tray_configure", .head = &.{ "ztk::tray", "configure" }, .Options = t.TrayOptions, .positional = 1, .target = .ui, .doc = "Changes the image, the tooltip, or the menu of a tray icon (ztk::tray configure)." });
pub const tray_destroy = Call(.{ .name = "tray_destroy", .head = &.{ "ztk::tray", "destroy" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a tray icon (ztk::tray destroy)." });
pub const tray_names = Call(.{ .name = "tray_names", .head = &.{ "ztk::tray", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the tray icons, as a Tcl list (ztk::tray names)." });
pub const dnd_drag = Call(.{ .name = "dnd_drag", .head = &.{ "ztk::dnd", "drag", "$w" }, .Options = t.DragArgs, .doc = "Starts a drag of files or text out of the window to another app (ztk::dnd drag)." });
pub const dnd_read = Call(.{ .name = "dnd_read", .head = &.{ "ztk::dnd", "read" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The bytes of a file that a drop gave, as base64, also in a sandbox of the system (ztk::dnd read)." });

// ztk::debug, ztk::game, and ztk::scene

pub const debug_why = Call(.{ .name = "debug_why", .head = &.{ "ztk::debug", "why" }, .Result = []const u8, .doc = "The source of each option of the widget, as a list of dicts (ztk::debug why)." });
pub const debug_why_option = Call(.{ .name = "debug_why_option", .head = &.{ "ztk::debug", "why" }, .Options = t.OptionName, .positional = 1, .Result = []const u8, .doc = "The source of an option of the widget, as a dict (ztk::debug why)." });
pub const debug_explain = Call(.{ .name = "debug_explain", .head = &.{ "ztk::debug", "explain" }, .Result = []const u8, .doc = "Why the widget has its options and its place, as lines of text (ztk::debug explain)." });
pub const debug_explain_option = Call(.{ .name = "debug_explain_option", .head = &.{ "ztk::debug", "explain" }, .Options = t.OptionName, .positional = 1, .Result = []const u8, .doc = "Why the widget has the value of an option, as lines of text (ztk::debug explain)." });
pub const debug_geometry = Call(.{ .name = "debug_geometry", .head = &.{ "ztk::debug", "geometry" }, .Result = []const u8, .doc = "The size and the place of the widget and why, as a dict (ztk::debug geometry)." });
pub const debug_style = Call(.{ .name = "debug_style", .head = &.{ "ztk::debug", "style" }, .Result = []const u8, .doc = "The rules of the style of the widget, as a dict (ztk::debug style)." });
pub const debug_tree = Call(.{ .name = "debug_tree", .head = &.{ "ztk::debug", "tree" }, .Result = []const u8, .doc = "The widget and the widgets under it, with their class and place, as lines (ztk::debug tree)." });
pub const debug_click = Call(.{ .name = "debug_click", .head = &.{ "ztk::debug", "click" }, .doc = "Clicks in the middle of the widget with button 1 (ztk::debug click)." });
pub const debug_sources_on = Call(.{ .name = "debug_sources_on", .head = &.{ "ztk::debug", "sources", "1" }, .target = .ui, .doc = "Records the call that sets each option, for debug_why (ztk::debug sources 1)." });
pub const debug_sources_off = Call(.{ .name = "debug_sources_off", .head = &.{ "ztk::debug", "sources", "0" }, .target = .ui, .doc = "Stops the record of the calls that set the options (ztk::debug sources 0)." });
pub const debug_trace_start = Call(.{ .name = "debug_trace_start", .head = &.{ "ztk::debug", "trace", "start" }, .Options = t.TraceStart, .target = .ui, .doc = "Starts a ring of records of the events, the bindings, and the changes (ztk::debug trace start)." });
pub const debug_trace_stop = Call(.{ .name = "debug_trace_stop", .head = &.{ "ztk::debug", "trace", "stop" }, .target = .ui, .doc = "Stops the trace and keeps its records (ztk::debug trace stop)." });
pub const debug_trace_clear = Call(.{ .name = "debug_trace_clear", .head = &.{ "ztk::debug", "trace", "clear" }, .target = .ui, .doc = "Removes the records of the trace (ztk::debug trace clear)." });
pub const debug_trace_status = Call(.{ .name = "debug_trace_status", .head = &.{ "ztk::debug", "trace", "status" }, .Result = []const u8, .target = .ui, .doc = "The state of the trace, as a dict (ztk::debug trace status)." });
pub const debug_trace_records = Call(.{ .name = "debug_trace_records", .head = &.{ "ztk::debug", "trace", "records" }, .Options = t.TraceFilter, .Result = []const u8, .target = .ui, .doc = "The records of the trace that pass each filter, as a list of dicts (ztk::debug trace records)." });
pub const debug_ran = Call(.{ .name = "debug_ran", .head = &.{ "ztk::debug", "ran" }, .Result = []const u8, .target = .ui, .doc = "What ran for the last event of the trace, as lines (ztk::debug ran)." });
pub const debug_mark = Call(.{ .name = "debug_mark", .head = &.{ "ztk::debug", "mark" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Keeps the image and the widgets of the main window under a name (ztk::debug mark)." });
pub const debug_diff = Call(.{ .name = "debug_diff", .head = &.{ "ztk::debug", "diff" }, .Options = t.DiffArgs, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The changes since a mark, as a dict (ztk::debug diff)." });
pub const debug_changes = Call(.{ .name = "debug_changes", .head = &.{ "ztk::debug", "changes" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The changes since a mark, as lines (ztk::debug changes)." });
pub const debug_forget = Call(.{ .name = "debug_forget", .head = &.{ "ztk::debug", "forget" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a mark (ztk::debug forget)." });
pub const debug_marks = Call(.{ .name = "debug_marks", .head = &.{ "ztk::debug", "marks" }, .Result = []const u8, .target = .ui, .doc = "The names of the marks, as a Tcl list (ztk::debug marks)." });
pub const game_action = Call(.{ .name = "game_action", .head = &.{ "ztk::game", "action" }, .Options = t.ActionSources, .positional = 1, .target = .ui, .doc = "Names an action of the game and its keys, touch zones, and buttons (ztk::game action)." });
pub const game_axis = Call(.{ .name = "game_axis", .head = &.{ "ztk::game", "axis" }, .Options = t.AxisSources, .positional = 1, .target = .ui, .doc = "Names an axis of the game and its keys, drag, stick, or tilt (ztk::game axis)." });
pub const game_axis_value = Call(.{ .name = "game_axis_value", .head = &.{ "ztk::game", "axis" }, .Options = t.Name, .positional = 1, .Result = f64, .target = .ui, .doc = "The value of an axis, from -1 to 1 (ztk::game axis)." });
pub const game_pressed = Call(.{ .name = "game_pressed", .head = &.{ "ztk::game", "pressed" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True when the action was pressed in this step (ztk::game pressed)." });
pub const game_held = Call(.{ .name = "game_held", .head = &.{ "ztk::game", "held" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True while the action is held (ztk::game held)." });
pub const game_released = Call(.{ .name = "game_released", .head = &.{ "ztk::game", "released" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True when the action was released in this step (ztk::game released)." });
pub const game_draw = Call(.{ .name = "game_draw", .head = &.{ "ztk::game", "loop", "-draw" }, .Options = t.GameDraw, .positional = 1, .target = .ui, .doc = "Sets the function that draws the game once for each frame of the display (ztk::game loop -draw)." });
pub const game_loop = Call(.{ .name = "game_loop", .head = &.{ "ztk::game", "loop", "-update" }, .Options = t.LoopOptions, .positional = 1, .target = .ui, .doc = "Starts the loop of the game, or changes its options. update runs at each step, draw at each frame (ztk::game loop)." });
pub const game_stop = Call(.{ .name = "game_stop", .head = &.{ "ztk::game", "stop" }, .target = .ui, .doc = "Stops the loop of the game (ztk::game stop)." });
pub const game_pause = Call(.{ .name = "game_pause", .head = &.{ "ztk::game", "pause" }, .target = .ui, .doc = "Pauses the loop of the game (ztk::game pause)." });
pub const game_resume = Call(.{ .name = "game_resume", .head = &.{ "ztk::game", "resume" }, .target = .ui, .doc = "Runs the paused loop again (ztk::game resume)." });
pub const game_step = Call(.{ .name = "game_step", .head = &.{ "ztk::game", "step" }, .Options = t.Count, .positional = 1, .target = .ui, .doc = "Runs a count of steps now, then draw once, also while the loop is paused (ztk::game step)." });
pub const game_time = Call(.{ .name = "game_time", .head = &.{ "ztk::game", "time" }, .Result = i64, .target = .ui, .doc = "The count of steps since the start of the loop (ztk::game time)." });
pub const game_info = Call(.{ .name = "game_info", .head = &.{ "ztk::game", "info" }, .Result = []const u8, .target = .ui, .doc = "The state of the loop, as a dict (ztk::game info)." });
pub const game_pointers = Call(.{ .name = "game_pointers", .head = &.{ "ztk::game", "pointers" }, .Result = []const u8, .target = .ui, .doc = "The mouse and the fingers, as a list of dicts {id x y state} (ztk::game pointers)." });
pub const game_random = Call(.{ .name = "game_random", .head = &.{ "ztk::game", "random" }, .Result = f64, .target = .ui, .doc = "A number of the generator of the game, from 0 to 1 (ztk::game random)." });
pub const game_random_int = Call(.{ .name = "game_random_int", .head = &.{ "ztk::game", "random" }, .Options = t.RandomRange, .positional = 2, .Result = i64, .target = .ui, .doc = "An integer of the generator of the game, from min to max (ztk::game random)." });
pub const game_seed = Call(.{ .name = "game_seed", .head = &.{ "ztk::game", "random", "-seed" }, .Options = t.Seed, .positional = 1, .target = .ui, .doc = "Starts the generator of the game again from a seed (ztk::game random -seed)." });
pub const game_view = Call(.{ .name = "game_view", .head = &.{ "ztk::game", "view", "$w" }, .Options = t.GameView, .doc = "Fits the game into the toplevel with its zoom (ztk::game view)." });
pub const game_save = Call(.{ .name = "game_save", .head = &.{ "ztk::game", "save" }, .Options = t.GameSave, .positional = 2, .target = .ui, .doc = "Writes a dict as a save of the game (ztk::game save)." });
pub const game_load = Call(.{ .name = "game_load", .head = &.{ "ztk::game", "load" }, .Options = t.GameLoad, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The dict defaults with the keys of a save over it (ztk::game load)." });
pub const scene_create = Call(.{ .name = "scene_create", .head = &.{ "ztk::scene", "create" }, .Options = t.SceneOptions, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a canvas with a backdrop that draws once, and gives its path (ztk::scene create)." });
pub const scene_backdrop = Call(.{ .name = "scene_backdrop", .head = &.{ "ztk::scene", "backdrop", "$w" }, .Options = t.Script, .positional = 1, .doc = "Draws the backdrop of the scene with a script of the commands of the canvas (ztk::scene backdrop)." });
pub const scene_paint = Call(.{ .name = "scene_paint", .head = &.{ "ztk::scene", "paint", "$w" }, .Options = t.PaintArgs, .positional = 5, .doc = "Fills a rectangle of the backdrop with a color (ztk::scene paint)." });
pub const scene_animate = Call(.{ .name = "scene_animate", .head = &.{ "ztk::scene", "animate", "$w" }, .Options = t.SceneAnimate, .positional = 1, .Result = []const u8, .doc = "Runs a script at each frame, and gives the id of the animation (ztk::scene animate)." });
pub const scene_stop = Call(.{ .name = "scene_stop", .head = &.{ "ztk::scene", "stop" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Ends an animation of a scene (ztk::scene stop)." });
pub const scene_info = Call(.{ .name = "scene_info", .head = &.{ "ztk::scene", "info", "$w" }, .Result = []const u8, .doc = "The counts of the items, the draws of the backdrop, and the frames, as a dict (ztk::scene info)." });

// app

pub const bell = Call(.{ .name = "bell", .head = &.{ "bell", "-displayof", "$w" }, .doc = "Rings the bell of the display of the widget (bell)." });
pub const toast = Call(.{ .name = "toast", .head = &.{"ztk::toast"}, .Options = t.Toast, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Shows a short message at the bottom of the window, which goes away after a time, and gives the path of its label (ztk::toast)." });
pub const tooltip = Call(.{ .name = "tooltip", .head = &.{ "ztk::tooltip", "$w" }, .Options = t.TextArg, .positional = 1, .doc = "Shows text in a tip when the pointer rests on the widget; an empty text takes the tip away (ztk::tooltip)." });
pub const has = Call(.{ .name = "has", .head = &.{"ztk::has"}, .Options = t.Feature, .positional = 1, .Result = bool, .target = .ui, .doc = "True when the system and the backend have the feature, such as tray or native-menus (ztk::has)." });
pub const platform_os = Call(.{ .name = "platform_os", .head = &.{ "ztk::platform", "os" }, .Result = []const u8, .target = .ui, .doc = "The system of the program: linux, macos, windows, ios, android, or web (ztk::platform os)." });
pub const platform_form = Call(.{ .name = "platform_form", .head = &.{ "ztk::platform", "form" }, .Result = []const u8, .target = .ui, .doc = "The form of the device: desktop, phone, or tablet (ztk::platform form)." });

// after

pub const after = Call(.{ .name = "after", .head = &.{"after"}, .Options = t.After, .positional = 2, .Result = []const u8, .target = .ui, .once = true, .doc = "Runs the command one time after ms milliseconds, and gives the id of the timer for after_cancel (after)." });
pub const after_idle = Call(.{ .name = "after_idle", .head = &.{ "after", "idle" }, .Options = t.AfterIdle, .positional = 1, .Result = []const u8, .target = .ui, .once = true, .doc = "Runs the command one time when the app has no events to run, and gives the id of the timer for after_cancel (after idle)." });
pub const after_cancel = Call(.{ .name = "after_cancel", .head = &.{ "after", "cancel" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Stops the timer of an id of after or after_idle before it runs (after cancel)." });

// ---- style ----

pub const style_add = Call(.{ .name = "style_add", .head = &.{ "ztk::style", "add" }, .Options = t.Css, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Adds a stylesheet from the text css, and gives its id, such as style1 (ztk::style add)." });
pub const style_load = Call(.{ .name = "style_load", .head = &.{ "ztk::style", "load" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Adds the stylesheet of a file of the folder of the main script, and gives its id (ztk::style load)." });
pub const style_remove = Call(.{ .name = "style_remove", .head = &.{ "ztk::style", "remove" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Removes the stylesheet of the id of style_add or style_load (ztk::style remove)." });
pub const style_diagnostics = Call(.{ .name = "style_diagnostics", .head = &.{ "ztk::style", "diagnostics" }, .Options = t.Id, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The problems of the stylesheet of the id, as a Tcl list of {LINE MESSAGE} pairs (ztk::style diagnostics)." });
pub const style_theme = Call(.{ .name = "style_theme", .head = &.{ "ztk::style", "theme" }, .Result = []const u8, .target = .ui, .doc = "The look of the app: modern or classic (ztk::style theme)." });
pub const style_set_theme = Call(.{ .name = "style_set_theme", .head = &.{ "ztk::style", "theme" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the look of the app: modern or classic (ztk::style theme)." });
pub const style_scheme = Call(.{ .name = "style_scheme", .head = &.{ "ztk::style", "scheme" }, .Result = []const u8, .target = .ui, .doc = "The color scheme in use: light or dark (ztk::style scheme)." });
pub const style_set_scheme = Call(.{ .name = "style_set_scheme", .head = &.{ "ztk::style", "scheme" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the color scheme: light, dark, or system, which follows the system again (ztk::style scheme)." });
pub const style_cursors = Call(.{ .name = "style_cursors", .head = &.{ "ztk::style", "cursors" }, .Result = []const u8, .target = .ui, .doc = "The default cursors: web or tk (ztk::style cursors)." });
pub const style_set_cursors = Call(.{ .name = "style_set_cursors", .head = &.{ "ztk::style", "cursors" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the default cursors: web, with the hand over a button, or tk, with the arrow (ztk::style cursors)." });
pub const style_system = Call(.{ .name = "style_system", .head = &.{ "ztk::style", "system" }, .Result = []const u8, .target = .ui, .doc = "The settings of the system that the styles follow, as a Tcl dict: scheme, contrast, transparency, motion, and text-scale (ztk::style system)." });
pub const classes = Call(.{ .name = "classes", .head = &.{ "ztk::class", "$w" }, .Result = []const u8, .doc = "The style classes of the widget, as a Tcl list, for the selectors of a stylesheet (ztk::class)." });
pub const class_add = Call(.{ .name = "class_add", .head = &.{ "ztk::class", "$w", "add" }, .Options = t.Name, .positional = 1, .doc = "Adds the style class name to the widget, so the selector .name matches it (ztk::class add)." });
pub const class_remove = Call(.{ .name = "class_remove", .head = &.{ "ztk::class", "$w", "remove" }, .Options = t.Name, .positional = 1, .doc = "Removes the style class name from the widget (ztk::class remove)." });
pub const class_clear = Call(.{ .name = "class_clear", .head = &.{ "ztk::class", "$w", "set" }, .doc = "Removes each style class of the widget (ztk::class set)." });
pub const ttk_style_configure = Call(.{ .name = "ttk_style_configure", .head = &.{ "ttk::style", "configure" }, .Options = t.TtkConfigure, .positional = 3, .target = .ui, .doc = "Sets an option of a style of ttk, such as TButton, -foreground, and red (ttk::style configure)." });
pub const ttk_style_lookup = Call(.{ .name = "ttk_style_lookup", .head = &.{ "ttk::style", "lookup" }, .Options = t.TtkLookup, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The value of an option of a style of ttk, such as TButton and -foreground (ttk::style lookup)." });
pub const ttk_style_theme_use = Call(.{ .name = "ttk_style_theme_use", .head = &.{ "ttk::style", "theme", "use" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the theme of ttk, such as default or classic (ttk::style theme use)." });

// ---- The methods of the widgets ----

// entry, ttk::entry, ttk::combobox, spinbox, and ttk::spinbox
pub const entry_get = Call(.{ .name = "entry_get", .head = &.{ "$w", "get" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = []const u8, .doc = "The text of an entry, a combobox, or a spinbox (get)." });
pub const entry_insert = Call(.{ .name = "entry_insert", .head = &.{ "$w", "insert" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.InsertText, .positional = 2, .doc = "Inserts text at an index of an entry, such as end or insert (insert)." });
pub const entry_delete = Call(.{ .name = "entry_delete", .head = &.{ "$w", "delete" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.Range, .positional = 2, .doc = "Deletes the characters of an entry from first up to last, last not included, such as 0 and end (delete)." });
pub const entry_icursor = Call(.{ .name = "entry_icursor", .head = &.{ "$w", "icursor" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .doc = "Puts the insertion cursor of an entry before the character at the index (icursor)." });
pub const entry_select = Call(.{ .name = "entry_select", .head = &.{ "$w", "selection", "range" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.Range, .positional = 2, .doc = "Selects the characters of an entry from first up to last (selection range)." });
pub const entry_select_clear = Call(.{ .name = "entry_select_clear", .head = &.{ "$w", "selection", "clear" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .doc = "Clears the selection of an entry (selection clear)." });

// canvas
pub const canvas_create_item = Call(.{ .name = "canvas_create_item", .head = &.{ "$w", "create" }, .Options = t.CanvasItem, .positional = 2, .Result = []const u8, .doc = "Makes an item of a canvas, such as a rectangle at the coordinates 10 10 80 40, and gives its id (create)." });
pub const canvas_coords = Call(.{ .name = "canvas_coords", .head = &.{ "$w", "coords" }, .Options = t.ItemCoords, .positional = 2, .doc = "Sets the coordinates of an item of a canvas, as a Tcl list (coords)." });
pub const canvas_itemconfigure = Call(.{ .name = "canvas_itemconfigure", .head = &.{ "$w", "itemconfigure" }, .Options = t.ItemOption, .positional = 3, .doc = "Sets an option of an item of a canvas, such as -fill and red (itemconfigure)." });
pub const canvas_itemcget = Call(.{ .name = "canvas_itemcget", .head = &.{ "$w", "itemcget" }, .Options = t.ItemLookup, .positional = 2, .Result = []const u8, .doc = "The value of an option of an item of a canvas, such as -fill (itemcget)." });
pub const canvas_move = Call(.{ .name = "canvas_move", .head = &.{ "$w", "move" }, .Options = t.ItemMove, .positional = 3, .doc = "Moves the items of an id or a tag of a canvas by dx and dy (move)." });
pub const canvas_delete = Call(.{ .name = "canvas_delete", .head = &.{ "$w", "delete" }, .Options = t.Item, .positional = 1, .doc = "Deletes the items of an id or a tag of a canvas, or each item with all (delete)." });
pub const canvas_raise = Call(.{ .name = "canvas_raise", .head = &.{ "$w", "raise" }, .Options = t.Item, .positional = 1, .doc = "Puts the items of an id or a tag above the others (raise)." });

// ttk::treeview
pub const treeview_insert = Call(.{ .name = "treeview_insert", .head = &.{ "$w", "insert" }, .Options = t.TreeItem, .positional = 2, .Result = []const u8, .doc = "Makes an item of a treeview under parent (empty for the top) at index, such as end, and gives its id (insert)." });
pub const treeview_delete = Call(.{ .name = "treeview_delete", .head = &.{ "$w", "delete" }, .Options = t.Item, .positional = 1, .doc = "Deletes an item of a treeview and its children (delete)." });
pub const treeview_children = Call(.{ .name = "treeview_children", .head = &.{ "$w", "children" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The children of an item of a treeview (empty for the top), as a Tcl list (children)." });
pub const treeview_set_cell = Call(.{ .name = "treeview_set_cell", .head = &.{ "$w", "set" }, .Options = t.TreeCell, .positional = 3, .doc = "Sets the value of a column of an item of a treeview (set)." });
pub const treeview_selection = Call(.{ .name = "treeview_selection", .head = &.{ "$w", "selection" }, .Result = []const u8, .doc = "The selected items of a treeview, as a Tcl list (selection)." });
pub const treeview_select = Call(.{ .name = "treeview_select", .head = &.{ "$w", "selection", "set" }, .Options = t.Item, .positional = 1, .doc = "Selects the items of a treeview, a Tcl list (selection set)." });
pub const treeview_see = Call(.{ .name = "treeview_see", .head = &.{ "$w", "see" }, .Options = t.Item, .positional = 1, .doc = "Opens the parents of an item of a treeview and scrolls to it (see)." });

// ttk::combobox
pub const combobox_current = Call(.{ .name = "combobox_current", .head = &.{ "$w", "current" }, .Result = i64, .doc = "The index of the value of a combobox in its values, or -1 (current)." });
pub const combobox_set_current = Call(.{ .name = "combobox_set_current", .head = &.{ "$w", "current" }, .Options = t.IndexArg, .positional = 1, .doc = "Sets the value of a combobox to the value at an index of its values (current)." });

// ttk::progressbar
pub const progressbar_start = Call(.{ .name = "progressbar_start", .head = &.{ "$w", "start" }, .Options = t.Interval, .positional = 1, .doc = "Starts the motion of a progressbar, one step each interval milliseconds (start)." });
pub const progressbar_stop = Call(.{ .name = "progressbar_stop", .head = &.{ "$w", "stop" }, .doc = "Stops the motion of a progressbar (stop)." });
pub const progressbar_step = Call(.{ .name = "progressbar_step", .head = &.{ "$w", "step" }, .Options = t.Amount, .positional = 1, .doc = "Adds amount to the value of a progressbar (step)." });

// panedwindow
pub const pane_add = Call(.{ .name = "pane_add", .head = &.{ "$w", "add" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Options = t.Child, .positional = 1, .doc = "Adds a child widget as a pane of a panedwindow (add)." });

// draw
pub const draw_create = Call(.{ .name = "draw_create", .head = &.{ "ztk::draw", "create" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes an empty picture of the drawing API with a name, and gives the name (ztk::draw create)." });
pub const draw_fill = Call(.{ .name = "draw_fill", .head = &.{ "ztk::draw", "fill" }, .Options = t.DrawFill, .positional = 2, .target = .ui, .doc = "Adds the fill of a path, in the path data of SVG, to a picture (ztk::draw fill)." });
pub const draw_stroke = Call(.{ .name = "draw_stroke", .head = &.{ "ztk::draw", "stroke" }, .Options = t.DrawStroke, .positional = 2, .target = .ui, .doc = "Adds the stroke of a path, in the path data of SVG, to a picture (ztk::draw stroke)." });
pub const draw_clear = Call(.{ .name = "draw_clear", .head = &.{ "ztk::draw", "clear" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes each fill and stroke of a picture (ztk::draw clear)." });
pub const draw_delete = Call(.{ .name = "draw_delete", .head = &.{ "ztk::draw", "delete" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a picture (ztk::draw delete)." });
pub const draw_rect = Call(.{ .name = "draw_rect", .head = &.{ "ztk::draw", "rect" }, .Options = t.DrawRect, .positional = 5, .target = .ui, .doc = "Adds a rect with radii, smooth corners, and a border to a picture (ztk::draw rect)." });
pub const draw_text = Call(.{ .name = "draw_text", .head = &.{ "ztk::draw", "text" }, .Options = t.DrawText, .positional = 4, .target = .ui, .doc = "Adds a line of text in a font of Tk to a picture, with the left end of its base line at the point (ztk::draw text)." });
pub const draw_image = Call(.{ .name = "draw_image", .head = &.{ "ztk::draw", "image" }, .Options = t.DrawImage, .positional = 6, .target = .ui, .doc = "Adds a photo stretched to a rect to a picture (ztk::draw image)." });
pub const draw_push = Call(.{ .name = "draw_push", .head = &.{ "ztk::draw", "push" }, .Options = t.DrawPush, .positional = 1, .target = .ui, .doc = "Starts a transform, a clip, and an opacity for the next commands of a picture, until the pop (ztk::draw push)." });
pub const draw_pop = Call(.{ .name = "draw_pop", .head = &.{ "ztk::draw", "pop" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Ends the last push of a picture (ztk::draw pop)." });
pub const draw_picture = Call(.{ .name = "draw_picture", .head = &.{ "ztk::draw", "picture" }, .Options = t.DrawPicture, .positional = 2, .target = .ui, .doc = "Draws another picture by its name inside a picture, with a transform (ztk::draw picture)." });
pub const draw_names = Call(.{ .name = "draw_names", .head = &.{ "ztk::draw", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the pictures, as a Tcl list (ztk::draw names)." });

pub const ttk_state = Call(.{ .name = "ttk_state", .head = &.{ "$w", "state" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Options = t.StateSpec, .positional = 1, .Result = []const u8, .doc = "Changes the state flags of a ttk widget, such as disabled or !pressed, and gives the old flags (state)." });
pub const ttk_states = Call(.{ .name = "ttk_states", .head = &.{ "$w", "state" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Result = []const u8, .doc = "The state flags of a ttk widget that are on (state)." });
pub const ttk_instate = Call(.{ .name = "ttk_instate", .head = &.{ "$w", "instate" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Options = t.StateSpec, .positional = 1, .Result = bool, .doc = "True when the state of a ttk widget matches the state spec (instate)." });
pub const identify = Call(.{ .name = "identify", .head = &.{ "$w", "identify" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "scale", "scrollbar", "spinbox", "panedwindow" }, .Options = t.Xy, .positional = 2, .Result = []const u8, .doc = "The name of the element at the point x y of the widget, or an empty text (identify)." });
pub const button_invoke = Call(.{ .name = "button_invoke", .head = &.{ "$w", "invoke" }, .on = &.{ "button", "checkbutton", "radiobutton", "ttk::button", "ttk::checkbutton", "ttk::radiobutton" }, .Result = []const u8, .doc = "Runs the command of a button, as a click does, and gives its result (invoke)." });
pub const button_flash = Call(.{ .name = "button_flash", .head = &.{ "$w", "flash" }, .on = &.{ "button", "checkbutton", "radiobutton" }, .doc = "Shows the button in its active colors and its normal colors, a few times (flash)." });
pub const button_select = Call(.{ .name = "button_select", .head = &.{ "$w", "select" }, .on = &.{ "checkbutton", "radiobutton" }, .doc = "Selects a checkbutton or a radiobutton: it sets the variable to the on value (select)." });
pub const button_deselect = Call(.{ .name = "button_deselect", .head = &.{ "$w", "deselect" }, .on = &.{ "checkbutton", "radiobutton" }, .doc = "Clears the selection of a checkbutton or a radiobutton (deselect)." });
pub const checkbutton_toggle = Call(.{ .name = "checkbutton_toggle", .head = &.{ "$w", "toggle" }, .doc = "Selects a checkbutton when it is clear, and clears it when it is selected (toggle)." });
pub const entry_bbox = Call(.{ .name = "entry_bbox", .head = &.{ "$w", "bbox" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The box of the character at the index, as a list x y width height (bbox)." });
pub const entry_index = Call(.{ .name = "entry_index", .head = &.{ "$w", "index" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The number of the character at the index, such as end or insert (index)." });
pub const entry_xview = Call(.{ .name = "entry_xview", .head = &.{ "$w", "xview" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = []const u8, .doc = "The first and the last fraction of the text that the field shows (xview)." });
pub const entry_validate = Call(.{ .name = "entry_validate", .head = &.{ "$w", "validate" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = bool, .doc = "Runs the validation command of the field, and gives its result (validate)." });
pub const entry_scan_mark = Call(.{ .name = "entry_scan_mark", .head = &.{ "$w", "scan", "mark" }, .on = &.{ "entry", "spinbox" }, .Options = t.ScanX, .positional = 1, .doc = "Marks the x of the pointer for a later scan dragto (scan mark)." });
pub const entry_scan_dragto = Call(.{ .name = "entry_scan_dragto", .head = &.{ "$w", "scan", "dragto" }, .on = &.{ "entry", "spinbox" }, .Options = t.ScanX, .positional = 1, .doc = "Scrolls the text by ten times the distance from the mark of scan mark (scan dragto)." });
pub const field_set_text = Call(.{ .name = "field_set_text", .head = &.{ "$w", "set" }, .on = &.{ "spinbox", "ttk::combobox", "ttk::spinbox" }, .Options = t.TextArg, .positional = 1, .doc = "Sets the text of a combobox or a spinbox (set)." });
pub const spinbox_invoke = Call(.{ .name = "spinbox_invoke", .head = &.{ "$w", "invoke" }, .Options = t.Element, .positional = 1, .doc = "Runs the action of an arrow of a spinbox, buttonup or buttondown, as a click does (invoke)." });
pub const scale_get = Call(.{ .name = "scale_get", .head = &.{ "$w", "get" }, .on = &.{ "scale", "ttk::scale" }, .Result = f64, .doc = "The value of a scale (get)." });
pub const scale_set_value = Call(.{ .name = "scale_set_value", .head = &.{ "$w", "set" }, .on = &.{ "scale", "ttk::scale" }, .Options = t.ScaleValue, .positional = 1, .doc = "Sets the value of a scale (set)." });
pub const scale_coords = Call(.{ .name = "scale_coords", .head = &.{ "$w", "coords" }, .on = &.{ "scale", "ttk::scale" }, .Result = []const u8, .doc = "The point of the slider for the value of the scale, as a list x y (coords)." });
pub const scrollbar_set_view = Call(.{ .name = "scrollbar_set_view", .head = &.{ "$w", "set" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Fractions, .positional = 2, .doc = "Sets the first and the last fraction of the view that the scrollbar shows (set)." });
pub const scrollbar_get = Call(.{ .name = "scrollbar_get", .head = &.{ "$w", "get" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Result = []const u8, .doc = "The first and the last fraction of the view that the scrollbar shows (get)." });
pub const scrollbar_delta = Call(.{ .name = "scrollbar_delta", .head = &.{ "$w", "delta" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Delta, .positional = 2, .Result = f64, .doc = "The change of the fraction of the scrollbar for a move of the slider by dx dy pixels (delta)." });
pub const scrollbar_fraction = Call(.{ .name = "scrollbar_fraction", .head = &.{ "$w", "fraction" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Xy, .positional = 2, .Result = f64, .doc = "The fraction of the trough at the point x y, from 0 to 1 (fraction)." });
pub const scrollbar_activate = Call(.{ .name = "scrollbar_activate", .head = &.{ "$w", "activate" }, .Options = t.Element, .positional = 1, .doc = "Shows an element of a scrollbar in its active colors, such as arrow1 or slider (activate)." });
pub const notebook_tab = Call(.{ .name = "notebook_tab", .head = &.{ "$w", "tab" }, .Options = t.Tab, .positional = 1, .Result = []const u8, .doc = "The options of a tab and their values, as a list (tab)." });
pub const notebook_tabs = Call(.{ .name = "notebook_tabs", .head = &.{ "$w", "tabs" }, .Result = []const u8, .doc = "The child widgets of the pages, in the order of their tabs (tabs)." });
pub const pane_insert = Call(.{ .name = "pane_insert", .head = &.{ "$w", "insert" }, .on = &.{ "ttk::panedwindow" }, .Options = t.PaneInsert, .positional = 2, .doc = "Puts a child widget as a pane of a ttk panedwindow at a position (insert)." });
pub const pane_forget = Call(.{ .name = "pane_forget", .head = &.{ "$w", "forget" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Options = t.Pane, .positional = 1, .doc = "Removes a pane from a panedwindow (forget)." });
pub const pane_options = Call(.{ .name = "pane_options", .head = &.{ "$w", "pane" }, .on = &.{ "ttk::panedwindow" }, .Options = t.Pane, .positional = 1, .Result = []const u8, .doc = "The options of a pane of a ttk panedwindow and their values, as a list (pane)." });
pub const pane_list = Call(.{ .name = "pane_list", .head = &.{ "$w", "panes" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Result = []const u8, .doc = "The child widgets of the panes, in order (panes)." });
pub const pane_sashpos = Call(.{ .name = "pane_sashpos", .head = &.{ "$w", "sashpos" }, .on = &.{ "ttk::panedwindow" }, .Options = t.SashIndex, .positional = 1, .Result = i64, .doc = "The position of a sash of a ttk panedwindow, in pixels (sashpos)." });
pub const pane_set_sashpos = Call(.{ .name = "pane_set_sashpos", .head = &.{ "$w", "sashpos" }, .on = &.{ "ttk::panedwindow" }, .Options = t.SashPos, .positional = 2, .Result = i64, .doc = "Moves a sash of a ttk panedwindow, and gives its new position (sashpos)." });
pub const treeview_item = Call(.{ .name = "treeview_item", .head = &.{ "$w", "item" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The options of an item and their values, as a list (item)." });
pub const treeview_set_item = Call(.{ .name = "treeview_set_item", .head = &.{ "$w", "item" }, .Options = t.ItemOption, .positional = 3, .doc = "Sets an option of an item, such as -text or -open (item)." });
pub const treeview_parent = Call(.{ .name = "treeview_parent", .head = &.{ "$w", "parent" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The parent of an item, or an empty text for the top (parent)." });
pub const treeview_next = Call(.{ .name = "treeview_next", .head = &.{ "$w", "next" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The next sibling of an item, or an empty text (next)." });
pub const treeview_prev = Call(.{ .name = "treeview_prev", .head = &.{ "$w", "prev" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The previous sibling of an item, or an empty text (prev)." });
pub const treeview_index = Call(.{ .name = "treeview_index", .head = &.{ "$w", "index" }, .Options = t.Item, .positional = 1, .Result = i64, .doc = "The index of an item among its siblings (index)." });
pub const treeview_exists = Call(.{ .name = "treeview_exists", .head = &.{ "$w", "exists" }, .Options = t.Item, .positional = 1, .Result = bool, .doc = "True when the item is in the tree (exists)." });
pub const treeview_move = Call(.{ .name = "treeview_move", .head = &.{ "$w", "move" }, .Options = t.TreeMove, .positional = 3, .doc = "Moves an item to a parent at an index (move)." });
pub const treeview_detach = Call(.{ .name = "treeview_detach", .head = &.{ "$w", "detach" }, .Options = t.Item, .positional = 1, .doc = "Takes the items of a Tcl list out of the tree. They stay, and move puts them back (detach)." });
pub const treeview_focus = Call(.{ .name = "treeview_focus", .head = &.{ "$w", "focus" }, .Result = []const u8, .doc = "The item with the focus of the tree, or an empty text (focus)." });
pub const treeview_set_focus = Call(.{ .name = "treeview_set_focus", .head = &.{ "$w", "focus" }, .Options = t.Item, .positional = 1, .doc = "Gives the focus of the tree to an item (focus)." });
pub const treeview_bbox = Call(.{ .name = "treeview_bbox", .head = &.{ "$w", "bbox" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The box of an item that the tree shows, as a list x y width height (bbox)." });
pub const treeview_identify = Call(.{ .name = "treeview_identify", .head = &.{ "$w", "identify" }, .Options = t.Identify, .positional = 3, .Result = []const u8, .doc = "The region, the item, the column, the row, or the element at the point x y (identify)." });
pub const treeview_column = Call(.{ .name = "treeview_column", .head = &.{ "$w", "column" }, .Options = t.Column, .positional = 1, .Result = []const u8, .doc = "The options of a column and their values, as a list (column)." });
pub const treeview_set_column = Call(.{ .name = "treeview_set_column", .head = &.{ "$w", "column" }, .Options = t.ColumnOption, .positional = 3, .doc = "Sets an option of a column, such as -width (column)." });
pub const treeview_heading = Call(.{ .name = "treeview_heading", .head = &.{ "$w", "heading" }, .Options = t.Column, .positional = 1, .Result = []const u8, .doc = "The options of the heading of a column and their values, as a list (heading)." });
pub const treeview_set_heading = Call(.{ .name = "treeview_set_heading", .head = &.{ "$w", "heading" }, .Options = t.ColumnOption, .positional = 3, .doc = "Sets an option of the heading of a column, such as -text (heading)." });
pub const treeview_tag_add = Call(.{ .name = "treeview_tag_add", .head = &.{ "$w", "tag", "add" }, .Options = t.TagItems, .positional = 2, .doc = "Adds a tag to the items of a Tcl list (tag add)." });
pub const treeview_drag = Call(.{ .name = "treeview_drag", .head = &.{ "$w", "drag" }, .Options = t.Drag, .positional = 2, .doc = "Moves a column to the x of the pointer, as a drag of its heading does (drag)." });
pub const treeview_drop = Call(.{ .name = "treeview_drop", .head = &.{ "$w", "drop" }, .doc = "Ends the drag of a column (drop)." });
pub const treeview_xview = Call(.{ .name = "treeview_xview", .head = &.{ "$w", "xview" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the tree shows (xview)." });
pub const treeview_yview = Call(.{ .name = "treeview_yview", .head = &.{ "$w", "yview" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the tree shows (yview)." });
pub const ttk_style_map = Call(.{ .name = "ttk_style_map", .head = &.{ "ttk::style", "map" }, .Options = t.Style, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The values of the options of a style for each state, as a list (ttk::style map)." });
pub const ttk_style_layout = Call(.{ .name = "ttk_style_layout", .head = &.{ "ttk::style", "layout" }, .Options = t.Style, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The layout of a style: its elements and their places, as a list (ttk::style layout)." });
pub const ttk_style_element_names = Call(.{ .name = "ttk_style_element_names", .head = &.{ "ttk::style", "element", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the elements of the current theme (ttk::style element names)." });

pub const canvas_addtag = Call(.{ .name = "canvas_addtag", .head = &.{ "$w", "addtag" }, .Options = t.AddTag, .positional = 3, .doc = "Adds a tag to the items of a search: withtag, above, or below an item (addtag)." });
pub const canvas_find = Call(.{ .name = "canvas_find", .head = &.{ "$w", "find" }, .Options = t.Find, .positional = 2, .Result = []const u8, .doc = "The ids of the items of a search: withtag, above, or below an item (find)." });
pub const canvas_bbox = Call(.{ .name = "canvas_bbox", .head = &.{ "$w", "bbox" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The box of the items, as a list x1 y1 x2 y2 (bbox)." });
pub const canvas_bind = Call(.{ .name = "canvas_bind", .head = &.{ "$w", "bind" }, .Options = t.ItemBind, .positional = 3, .doc = "Calls command on each event of the sequence on the items (bind)." });
pub const canvas_canvasx = Call(.{ .name = "canvas_canvasx", .head = &.{ "$w", "canvasx" }, .Options = t.ScreenX, .positional = 1, .Result = f64, .doc = "The x of the canvas at an x of the window (canvasx)." });
pub const canvas_canvasy = Call(.{ .name = "canvas_canvasy", .head = &.{ "$w", "canvasy" }, .Options = t.ScreenY, .positional = 1, .Result = f64, .doc = "The y of the canvas at a y of the window (canvasy)." });
pub const canvas_dchars = Call(.{ .name = "canvas_dchars", .head = &.{ "$w", "dchars" }, .Options = t.ItemRange, .positional = 3, .doc = "Deletes the characters or the coordinates of the items from first to last (dchars)." });
pub const canvas_dtag = Call(.{ .name = "canvas_dtag", .head = &.{ "$w", "dtag" }, .Options = t.ItemTag, .positional = 2, .doc = "Removes a tag from the items (dtag)." });
pub const canvas_focus = Call(.{ .name = "canvas_focus", .head = &.{ "$w", "focus" }, .Result = []const u8, .doc = "The item with the keyboard focus of the canvas, or an empty text (focus)." });
pub const canvas_set_focus = Call(.{ .name = "canvas_set_focus", .head = &.{ "$w", "focus" }, .Options = t.Item, .positional = 1, .doc = "Gives the keyboard focus of the canvas to an item (focus)." });
pub const canvas_gettags = Call(.{ .name = "canvas_gettags", .head = &.{ "$w", "gettags" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The tags of the first item, as a list (gettags)." });
pub const canvas_icursor = Call(.{ .name = "canvas_icursor", .head = &.{ "$w", "icursor" }, .Options = t.ItemIndex, .positional = 2, .doc = "Puts the insertion cursor of a text item before the character at the index (icursor)." });
pub const canvas_index = Call(.{ .name = "canvas_index", .head = &.{ "$w", "index" }, .Options = t.ItemIndex, .positional = 2, .Result = i64, .doc = "The number of the character or the coordinate of an item at the index (index)." });
pub const canvas_insert = Call(.{ .name = "canvas_insert", .head = &.{ "$w", "insert" }, .Options = t.ItemInsert, .positional = 3, .doc = "Inserts text or coordinates in the items at the index (insert)." });
pub const canvas_lower = Call(.{ .name = "canvas_lower", .head = &.{ "$w", "lower" }, .Options = t.Item, .positional = 1, .doc = "Puts the items below the other items (lower)." });
pub const canvas_moveto = Call(.{ .name = "canvas_moveto", .head = &.{ "$w", "moveto" }, .Options = t.ItemPoint, .positional = 3, .doc = "Moves the items so that the top left corner of their box is at x y (moveto)." });
pub const canvas_imove = Call(.{ .name = "canvas_imove", .head = &.{ "$w", "imove" }, .Options = t.ItemIndexPoint, .positional = 4, .doc = "Moves one coordinate of the items to x y (imove)." });
pub const canvas_rchars = Call(.{ .name = "canvas_rchars", .head = &.{ "$w", "rchars" }, .Options = t.ItemReplace, .positional = 4, .doc = "Replaces the characters or the coordinates of the items from first to last (rchars)." });
pub const canvas_scale = Call(.{ .name = "canvas_scale", .head = &.{ "$w", "scale" }, .Options = t.ItemScale, .positional = 5, .doc = "Scales the coordinates of the items about x0 y0 (scale)." });
pub const canvas_rotate = Call(.{ .name = "canvas_rotate", .head = &.{ "$w", "rotate" }, .Options = t.ItemRotate, .positional = 4, .doc = "Turns the coordinates of the items about x y by an angle in degrees (rotate)." });
pub const canvas_scan_mark = Call(.{ .name = "canvas_scan_mark", .head = &.{ "$w", "scan", "mark" }, .Options = t.Xy, .positional = 2, .doc = "Marks the point of the pointer for a later scan dragto (scan mark)." });
pub const canvas_select_adjust = Call(.{ .name = "canvas_select_adjust", .head = &.{ "$w", "select", "adjust" }, .Options = t.ItemIndex, .positional = 2, .doc = "Moves the nearer end of the text selection to the index of the item (select adjust)." });
pub const canvas_select_clear = Call(.{ .name = "canvas_select_clear", .head = &.{ "$w", "select", "clear" }, .doc = "Clears the text selection of the canvas (select clear)." });
pub const canvas_type = Call(.{ .name = "canvas_type", .head = &.{ "$w", "type" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The kind of the first item, such as rectangle (type)." });
pub const canvas_image = Call(.{ .name = "canvas_image", .head = &.{ "$w", "image" }, .Options = t.Name, .positional = 1, .doc = "Copies the picture of the canvas into a photo image (image)." });
pub const canvas_path_data = Call(.{ .name = "canvas_path_data", .head = &.{ "$w", "path", "data" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The SVG path data of an item (path data)." });
pub const canvas_paint_create = Call(.{ .name = "canvas_paint_create", .head = &.{ "$w", "paint", "create" }, .Options = t.Name, .positional = 1, .Result = []const u8, .doc = "Makes a named paint of the canvas (paint create)." });
pub const canvas_transform = Call(.{ .name = "canvas_transform", .head = &.{ "$w", "transform" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The transform of an item, as a list of six numbers (transform)." });
pub const canvas_view_zoom = Call(.{ .name = "canvas_view_zoom", .head = &.{ "$w", "view", "zoom" }, .Result = []const u8, .doc = "The zoom factor of the view of the canvas (view zoom)." });
pub const canvas_postscript = Call(.{ .name = "canvas_postscript", .head = &.{ "$w", "postscript" }, .Result = []const u8, .doc = "The PostScript of the items that the canvas shows (postscript)." });
pub const canvas_xview = Call(.{ .name = "canvas_xview", .head = &.{ "$w", "xview" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the canvas shows (xview)." });
pub const canvas_yview = Call(.{ .name = "canvas_yview", .head = &.{ "$w", "yview" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the canvas shows (yview)." });
pub const text_bbox = Call(.{ .name = "text_bbox", .head = &.{ "$w", "bbox" }, .on = &.{ "text", "listbox" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The box of the character or the line at the index, as a list x y width height (bbox)." });
pub const text_compare = Call(.{ .name = "text_compare", .head = &.{ "$w", "compare" }, .Options = t.Compare, .positional = 3, .Result = bool, .doc = "True when the relation op of the two indexes is true (compare)." });
pub const text_count = Call(.{ .name = "text_count", .head = &.{ "$w", "count" }, .Options = t.Range, .positional = 2, .Result = i64, .doc = "The count of the characters from first to last (count)." });
pub const text_debug = Call(.{ .name = "text_debug", .head = &.{ "$w", "debug" }, .Result = bool, .doc = "True when the checks of the data structure of the text are on (debug)." });
pub const text_delete = Call(.{ .name = "text_delete", .head = &.{ "$w", "delete" }, .on = &.{ "text", "listbox", "menu" }, .Options = t.Range, .positional = 2, .doc = "Deletes the characters, the lines, or the entries from first to last (delete)." });
pub const text_dlineinfo = Call(.{ .name = "text_dlineinfo", .head = &.{ "$w", "dlineinfo" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The box and the baseline of the line at the index, as a list (dlineinfo)." });
pub const text_dump = Call(.{ .name = "text_dump", .head = &.{ "$w", "dump" }, .Options = t.Range, .positional = 2, .Result = []const u8, .doc = "The text, the marks, the tags, and the embedded windows from first to last, as a list (dump)." });
pub const text_edit_canredo = Call(.{ .name = "text_edit_canredo", .head = &.{ "$w", "edit", "canredo" }, .Result = bool, .doc = "True when the undo stack has a change to redo (edit canredo)." });
pub const text_edit_undo = Call(.{ .name = "text_edit_undo", .head = &.{ "$w", "edit", "undo" }, .doc = "Undoes the last change (edit undo)." });
pub const text_edit_redo = Call(.{ .name = "text_edit_redo", .head = &.{ "$w", "edit", "redo" }, .doc = "Does again the last change that undo undid (edit redo)." });
pub const text_get = Call(.{ .name = "text_get", .head = &.{ "$w", "get" }, .on = &.{ "text", "listbox" }, .Options = t.Range, .positional = 2, .Result = []const u8, .doc = "The text or the items from first to last (get)." });
pub const text_image_cget = Call(.{ .name = "text_image_cget", .head = &.{ "$w", "image", "cget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the embedded image at the index (image cget)." });
pub const text_index = Call(.{ .name = "text_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The index in the form line.char, such as 1.0 (index)." });
pub const text_insert = Call(.{ .name = "text_insert", .head = &.{ "$w", "insert" }, .on = &.{ "text", "listbox" }, .Options = t.InsertText, .positional = 2, .doc = "Inserts text or an item at the index (insert)." });
pub const text_mark_gravity = Call(.{ .name = "text_mark_gravity", .head = &.{ "$w", "mark", "gravity" }, .Options = t.Mark, .positional = 1, .Result = []const u8, .doc = "The side of a mark: left or right (mark gravity)." });
pub const text_mark_set = Call(.{ .name = "text_mark_set", .head = &.{ "$w", "mark", "set" }, .Options = t.MarkSet, .positional = 2, .doc = "Puts a mark at the index (mark set)." });
pub const text_peer_create = Call(.{ .name = "text_peer_create", .head = &.{ "$w", "peer", "create" }, .Options = t.PathArg, .positional = 1, .doc = "Makes a peer text widget at the path, with the same text (peer create)." });
pub const text_pendingsync = Call(.{ .name = "text_pendingsync", .head = &.{ "$w", "pendingsync" }, .Result = bool, .doc = "True when the line metrics are not up to date (pendingsync)." });
pub const text_replace = Call(.{ .name = "text_replace", .head = &.{ "$w", "replace" }, .Options = t.Replace, .positional = 3, .doc = "Replaces the characters from first to last with the text (replace)." });
pub const text_scan_mark = Call(.{ .name = "text_scan_mark", .head = &.{ "$w", "scan", "mark" }, .on = &.{ "text", "listbox" }, .Options = t.Xy, .positional = 2, .doc = "Marks the point of the pointer for a later scan dragto (scan mark)." });
pub const text_search = Call(.{ .name = "text_search", .head = &.{ "$w", "search" }, .Options = t.Search, .positional = 2, .Result = []const u8, .doc = "The index of the first match of the pattern after the index, or an empty text (search)." });
pub const text_see = Call(.{ .name = "text_see", .head = &.{ "$w", "see" }, .on = &.{ "text", "listbox" }, .Options = t.IndexArg, .positional = 1, .doc = "Scrolls the widget so that the index is in view (see)." });
pub const text_sync = Call(.{ .name = "text_sync", .head = &.{ "$w", "sync" }, .doc = "Brings the line metrics up to date (sync)." });
pub const text_tag_add = Call(.{ .name = "text_tag_add", .head = &.{ "$w", "tag", "add" }, .Options = t.TagRange, .positional = 3, .doc = "Adds a tag to the characters from first to last (tag add)." });
pub const text_window_cget = Call(.{ .name = "text_window_cget", .head = &.{ "$w", "window", "cget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the embedded window at the index (window cget)." });
pub const text_xview = Call(.{ .name = "text_xview", .head = &.{ "$w", "xview" }, .on = &.{ "text", "listbox" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the widget shows (xview)." });
pub const text_yview = Call(.{ .name = "text_yview", .head = &.{ "$w", "yview" }, .on = &.{ "text", "listbox" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the widget shows (yview)." });
pub const listbox_activate = Call(.{ .name = "listbox_activate", .head = &.{ "$w", "activate" }, .on = &.{ "listbox", "menu" }, .Options = t.IndexArg, .positional = 1, .doc = "Makes the item or the entry at the index the active one (activate)." });
pub const listbox_curselection = Call(.{ .name = "listbox_curselection", .head = &.{ "$w", "curselection" }, .Result = []const u8, .doc = "The indexes of the selected items, as a list (curselection)." });
pub const listbox_index = Call(.{ .name = "listbox_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The number of the item at the index, such as end or active (index)." });
pub const listbox_itemcget = Call(.{ .name = "listbox_itemcget", .head = &.{ "$w", "itemcget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the item at the index (itemcget)." });
pub const listbox_itemconfigure = Call(.{ .name = "listbox_itemconfigure", .head = &.{ "$w", "itemconfigure" }, .Options = t.IndexOptionValue, .positional = 3, .doc = "Sets an option of the item at the index, such as -background (itemconfigure)." });
pub const listbox_nearest = Call(.{ .name = "listbox_nearest", .head = &.{ "$w", "nearest" }, .Options = t.YArg, .positional = 1, .Result = i64, .doc = "The index of the item nearest to the y of the window (nearest)." });
pub const listbox_selection_set = Call(.{ .name = "listbox_selection_set", .head = &.{ "$w", "selection", "set" }, .Options = t.Range, .positional = 2, .doc = "Selects the items from first to last (selection set)." });
pub const listbox_size = Call(.{ .name = "listbox_size", .head = &.{ "$w", "size" }, .Result = i64, .doc = "The count of the items (size)." });
pub const menu_add = Call(.{ .name = "menu_add", .head = &.{ "$w", "add" }, .Options = t.MenuEntry, .positional = 1, .doc = "Adds an entry of a kind to the end of a menu, such as command or separator (add)." });
pub const menu_insert = Call(.{ .name = "menu_insert", .head = &.{ "$w", "insert" }, .Options = t.MenuInsert, .positional = 2, .doc = "Puts an entry of a kind in a menu at the index (insert)." });
pub const menu_clone = Call(.{ .name = "menu_clone", .head = &.{ "$w", "clone" }, .Options = t.PathArg, .positional = 1, .doc = "Makes a copy of the menu at the path (clone)." });
pub const menu_entrycget = Call(.{ .name = "menu_entrycget", .head = &.{ "$w", "entrycget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the entry at the index (entrycget)." });
pub const menu_entryconfigure = Call(.{ .name = "menu_entryconfigure", .head = &.{ "$w", "entryconfigure" }, .Options = t.IndexOptionValue, .positional = 3, .doc = "Sets an option of the entry at the index, such as -label (entryconfigure)." });
pub const menu_index = Call(.{ .name = "menu_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The number of the entry at the index, or none (index)." });
pub const menu_invoke = Call(.{ .name = "menu_invoke", .head = &.{ "$w", "invoke" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "Runs the action of the entry at the index, as a click does (invoke)." });
pub const menu_post = Call(.{ .name = "menu_post", .head = &.{ "$w", "post" }, .Options = t.Xy, .positional = 2, .doc = "Shows the menu at the point x y of the screen (post)." });
pub const menu_postcascade = Call(.{ .name = "menu_postcascade", .head = &.{ "$w", "postcascade" }, .Options = t.IndexArg, .positional = 1, .doc = "Shows the submenu of the cascade entry at the index (postcascade)." });
pub const menu_type = Call(.{ .name = "menu_type", .head = &.{ "$w", "type" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The kind of the entry at the index, such as command (type)." });
pub const menu_unpost = Call(.{ .name = "menu_unpost", .head = &.{ "$w", "unpost" }, .doc = "Hides the menu (unpost)." });
pub const menu_xposition = Call(.{ .name = "menu_xposition", .head = &.{ "$w", "xposition" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The x of the entry at the index in the menu, in pixels (xposition)." });
pub const menu_yposition = Call(.{ .name = "menu_yposition", .head = &.{ "$w", "yposition" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The y of the entry at the index in the menu, in pixels (yposition)." });
pub const panedwindow_panecget = Call(.{ .name = "panedwindow_panecget", .head = &.{ "$w", "panecget" }, .Options = t.PaneOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of a pane (panecget)." });
pub const panedwindow_paneconfigure = Call(.{ .name = "panedwindow_paneconfigure", .head = &.{ "$w", "paneconfigure" }, .Options = t.PaneSet, .positional = 3, .doc = "Sets an option of a pane, such as -minsize (paneconfigure)." });
pub const panedwindow_proxy_coord = Call(.{ .name = "panedwindow_proxy_coord", .head = &.{ "$w", "proxy", "coord" }, .Result = []const u8, .doc = "The point of the proxy of a sash, as a list x y (proxy coord)." });
pub const panedwindow_sash_coord = Call(.{ .name = "panedwindow_sash_coord", .head = &.{ "$w", "sash", "coord" }, .Options = t.SashIndex, .positional = 1, .Result = []const u8, .doc = "The point of a sash, as a list x y (sash coord)." });

pub const groups = .{
    Group("geometry", "pack, grid, and place: the size and the place of a widget in its container, and its order among its siblings.", .{ pack, pack_forget, grid, grid_forget, grid_columnconfigure, grid_rowconfigure, place, place_forget, raise, lower }),
    Group("event", "bind and event generate, and the keyboard focus and the grab of the events.", .{ bind, event_generate, focus, focus_force, grab_set, grab_release, bindtags_get, bindtags_set }),
    Group("wm", "The window manager: the title, the size, and the state of a toplevel window.", .{ wm_title, wm_geometry, wm_state, wm_withdraw, wm_deiconify, wm_iconify, titlebar }),
    Group("winfo", "The facts of a widget: its size, its place, and its state on the screen.", .{ winfo_width, winfo_height, winfo_x, winfo_y, winfo_rootx, winfo_rooty, winfo_reqwidth, winfo_reqheight, winfo_ismapped, winfo_viewable, winfo_class, winfo_manager }),
    Group("clipboard", "The clipboard of the system.", .{ clipboard_clear, clipboard_append, clipboard_get }),
    Group("popup", "A menu at a place on the screen, as the menu of a right click.", .{popup}),
    Group("dialog", "The dialogs of the system: a message, the color chooser, and the file choosers.", .{ message_box, choose_color, get_open_file, get_save_file, choose_directory }),
    Group("after", "The timers of the app: a command that runs one time later.", .{ after, after_idle, after_cancel }),
    Group("style", "The stylesheets, the theme, the color scheme, and the style classes of a widget, and the styles of ttk.", .{ style_add, style_load, style_remove, style_diagnostics, style_theme, style_set_theme, style_scheme, style_set_scheme, style_cursors, style_set_cursors, style_system, classes, class_add, class_remove, class_clear, ttk_style_configure, ttk_style_lookup, ttk_style_theme_use }),
    Group("edit", "The methods of an entry, a combobox, or a spinbox: the text, the cursor, and the selection.", .{ entry_get, entry_insert, entry_delete, entry_icursor, entry_select, entry_select_clear }),
    Group("items", "The methods of a canvas: its items, their coordinates, and their options.", .{ canvas_create_item, canvas_coords, canvas_itemconfigure, canvas_itemcget, canvas_move, canvas_delete, canvas_raise }),
    Group("tree", "The methods of a treeview: its items, their columns, and the selection.", .{ treeview_insert, treeview_delete, treeview_children, treeview_set_cell, treeview_selection, treeview_select, treeview_see }),
    Group("containers", "The methods of a panedwindow, a combobox, and a progressbar.", .{ pane_add, combobox_current, combobox_set_current, progressbar_start, progressbar_stop, progressbar_step }),
    Group("font", "Named fonts, the size of a text in a font, and the fonts of the system.", .{ font_create, font_configure, font_delete, font_measure, font_families, font_actual, font_metrics }),
    Group("image", "Photo images from a file or from data, which the option image of a widget names.", .{ image_create_photo, image_delete, image_width, image_height, image_type, image_names }),
    Group("option", "The option database: the defaults of the options of the widgets by a pattern.", .{ option_add, option_get, option_clear }),
    Group("selection", "The selections of the display, such as PRIMARY.", .{ selection_get, selection_clear }),
    Group("tk", "The name of the app, the scale of the screen, the window system, and the waits of tkwait.", .{ tk_appname, tk_set_appname, tk_scaling, tk_set_scaling, tk_windowingsystem, tkwait_variable, tkwait_window, tkwait_visibility }),
    Group("system", "The ztk:: commands of the animation clock, the pictures of the widgets, the taskbar, the recent documents, the global shortcuts, and the limits of a script.", .{ clock_get, clock_set, snapshot, widget_tree, recent_add, recent_clear, taskbar_progress, taskbar_set_progress, taskbar_badge, taskbar_set_badge, taskbar_attention, hotkey_add, hotkey_remove, hotkey_names, limit_compute, limit_memory }),
    Group("inject", "Input as the system gives it: the pointer, the buttons, the wheel, the keys, typed text, and the opening of a URL or a file.", .{ inject_motion, inject_press, inject_release, inject_wheel, inject_key, inject_text, inject_url, inject_file }),
    Group("photo", "The changes of a photo image: crop, flip, orient, resize, and rotate.", .{ photo_crop, photo_flip, photo_orient, photo_orientation, photo_resize, photo_rotate }),
    Group("animate", "The animations of the options of a widget.", .{ animate, animate_cancel, animate_pause, animate_resume, animate_info, animate_reduce }),
    Group("flex", "The flex layout of CSS: a container and its items.", .{ flex_container, flex_item, flex_forget }),
    Group("tray", "The icons of the tray or the menu bar of the system.", .{ tray_create, tray_configure, tray_destroy, tray_names }),
    Group("dnd", "Drags out of the app, and the files of a drop.", .{ dnd_drag, dnd_read }),
    Group("debug", "The questions of ztk::debug about a widget: why, explain, geometry, style, and tree; the trace of the events; and the marks of the window.", .{ debug_why, debug_why_option, debug_explain, debug_explain_option, debug_geometry, debug_style, debug_tree, debug_click, debug_sources_on, debug_sources_off, debug_trace_start, debug_trace_stop, debug_trace_clear, debug_trace_status, debug_trace_records, debug_ran, debug_mark, debug_diff, debug_changes, debug_forget, debug_marks }),
    Group("game", "The loop of a game, its actions and axes, its generator of numbers, its view, and its saves.", .{ game_action, game_axis, game_axis_value, game_pressed, game_held, game_released, game_loop, game_draw, game_stop, game_pause, game_resume, game_step, game_time, game_info, game_pointers, game_random, game_random_int, game_seed, game_view, game_save, game_load }),
    Group("scene", "A canvas with a backdrop that draws once, and the animations of its items.", .{ scene_create, scene_backdrop, scene_paint, scene_animate, scene_stop, scene_info }),
    Group("draw", "Pictures of the drawing API: fills and strokes of SVG paths, rects, texts, images, states, and other pictures, which a canvas item of the type picture shows.", .{ draw_create, draw_fill, draw_stroke, draw_rect, draw_text, draw_image, draw_push, draw_pop, draw_picture, draw_clear, draw_delete, draw_names }),
    Group("app", "The app: the bell, a toast, a tooltip, and the features and the form of the system.", .{ bell, toast, tooltip, has, platform_os, platform_form }),
    Group("ttk", "The methods that the ttk widgets share: the state flags and the element at a point.", .{ ttk_state, ttk_states, ttk_instate, identify }),
    Group("buttons", "The methods of the buttons: invoke, flash, select, and toggle.", .{ button_invoke, button_flash, button_select, button_deselect, checkbutton_toggle }),
    Group("text_fields", "The methods of the entries, the comboboxes, and the spinboxes: the view, the indexes, and the validation.", .{ entry_bbox, entry_index, entry_xview, entry_validate, entry_scan_mark, entry_scan_dragto, field_set_text, spinbox_invoke }),
    Group("scales", "The methods of the scales and the scrollbars: the value, the position, and the parts.", .{ scale_get, scale_set_value, scale_coords, scrollbar_set_view, scrollbar_get, scrollbar_delta, scrollbar_fraction, scrollbar_activate }),
    Group("notebook_pages", "The methods of a notebook: its pages and their tabs.", .{ notebook_tab, notebook_tabs }),
    Group("panes", "The methods of the panedwindows: their panes and their sashes.", .{ pane_insert, pane_forget, pane_options, pane_list, pane_sashpos, pane_set_sashpos }),
    Group("treeview_items", "The other methods of a treeview: the items, the columns, the headings, the tags, and the view.", .{ treeview_item, treeview_set_item, treeview_parent, treeview_next, treeview_prev, treeview_index, treeview_exists, treeview_move, treeview_detach, treeview_focus, treeview_set_focus, treeview_bbox, treeview_identify, treeview_column, treeview_set_column, treeview_heading, treeview_set_heading, treeview_tag_add, treeview_drag, treeview_drop, treeview_xview, treeview_yview }),
    Group("ttk_style", "The other commands of the styles of ttk: the maps of the states, the layouts, and the elements.", .{ ttk_style_map, ttk_style_layout, ttk_style_element_names }),
    Group("canvas_items", "The other methods of a canvas: the tags, the text, the transforms, the bindings, and the view of its items.", .{ canvas_addtag, canvas_find, canvas_bbox, canvas_bind, canvas_canvasx, canvas_canvasy, canvas_dchars, canvas_dtag, canvas_focus, canvas_set_focus, canvas_gettags, canvas_icursor, canvas_index, canvas_insert, canvas_lower, canvas_moveto, canvas_imove, canvas_rchars, canvas_scale, canvas_rotate, canvas_scan_mark, canvas_select_adjust, canvas_select_clear, canvas_type, canvas_image, canvas_path_data, canvas_paint_create, canvas_transform, canvas_view_zoom, canvas_postscript, canvas_xview, canvas_yview }),
    Group("text_widget", "The methods of a text widget: the text, the indexes, the marks, the tags, the search, the undo, and the view.", .{ text_bbox, text_compare, text_count, text_debug, text_delete, text_dlineinfo, text_dump, text_edit_canredo, text_edit_undo, text_edit_redo, text_get, text_image_cget, text_index, text_insert, text_mark_gravity, text_mark_set, text_peer_create, text_pendingsync, text_replace, text_scan_mark, text_search, text_see, text_sync, text_tag_add, text_window_cget, text_xview, text_yview }),
    Group("listbox_items", "The other methods of a listbox: the active item, the selection, and the options of the items.", .{ listbox_activate, listbox_curselection, listbox_index, listbox_itemcget, listbox_itemconfigure, listbox_nearest, listbox_selection_set, listbox_size }),
    Group("menu_entries", "The methods of a menu: its entries, the post of the menu, and the places of the entries.", .{ menu_add, menu_insert, menu_clone, menu_entrycget, menu_entryconfigure, menu_index, menu_invoke, menu_post, menu_postcascade, menu_type, menu_unpost, menu_xposition, menu_yposition }),
    Group("panedwindow_panes", "The other methods of a panedwindow: the options of the panes, the sashes, and the proxy.", .{ panedwindow_panecget, panedwindow_paneconfigure, panedwindow_proxy_coord, panedwindow_sash_coord }),
};

/// Each call of each group.
pub const list = blk: {
    var all: []const type = &.{};
    for (groups) |g| {
        for (g.calls) |c| all = all ++ .{c};
    }
    break :blk all;
};
