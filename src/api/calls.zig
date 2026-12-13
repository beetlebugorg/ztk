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
//! `head` is the path; with none, the path follows `head`. A word `$1`
//! of `head` is the first positional field, a string, in that place: the
//! name of an image is the command of the image (`IMAGENAME put`). With `index`,
//! an int follows the path (the column of `grid columnconfigure`). The
//! first `positional` fields of the options are words after that, and
//! arguments of the function in each language (the sequence and the
//! command of `bind`). `Result` is the value of the call: void, text, an
//! int, or a boolean. `on` names the widget commands of a call that
//! the widgets of more than one kind share, for the command reference.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const t = @import("types.zig");
const pack_core = @import("../pack.zig");
const grid_core = @import("../grid.zig");
const place_core = @import("../place.zig");
const winfo_core = @import("../cmds.zig");
const focus_core = @import("../focus.zig");
const wm_core = @import("../wm.zig");

/// The core function of `wm SUB` for a call whose options `O` are all
/// positional, with the result type `R` (`wm.wmCall`).
fn wmF(comptime sub: []const u8, comptime O: type, comptime R: type) @TypeOf(wm_core.wmCall(sub, coreArgs(O), R).f) {
    return wm_core.wmCall(sub, coreArgs(O), R).f;
}

/// The core types of the fields of `O`: a widget is a `*Widget`.
fn coreArgs(comptime O: type) []const type {
    if (O == void) return &.{};
    comptime var out: []const type = &.{};
    inline for (@typeInfo(O).@"struct".field_types) |T| {
        out = out ++ .{if (T == @import("Widget.zig")) *@import("../widget.zig").Widget else T};
    }
    return out;
}
const clipboard_core = @import("../clipboard.zig");
const style_core = @import("../style.zig");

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
    /// The call that replaces this one, for a call that stays for one
    /// release with another form: each language marks it deprecated, and
    /// the style check skips it.
    deprecated: []const u8 = "",
    /// The old names of the call after a rename, kept for one release:
    /// each language gets a function of each old name, marked
    /// deprecated, that calls the call (docs/dev/api-style.md).
    old: []const []const u8 = &.{},
    doc: []const u8,
};

/// A call of `s`, a `Spec` with an optional field `f`: the typed core
/// function of the call, `f(w: *Widget, o: Options) Error!void`. The C ABI
/// calls it through `ztkCall` (src/api/adapt.zig) with no words of Tcl.
/// `head` stays the command of the call, for the docs and the methods.
pub fn Call(comptime spec: anytype) type {
    const s: Spec = comptime blk: {
        var r: Spec = .{ .name = spec.name, .head = spec.head, .doc = spec.doc };
        for (@typeInfo(Spec).@"struct".field_names) |n| {
            if (@hasField(@TypeOf(spec), n)) @field(r, n) = @field(spec, n);
        }
        break :blk r;
    };
    const f_ = if (@hasField(@TypeOf(spec), "f")) spec.f else null;
    return struct {
        pub const f = f_;
        pub const name = s.name;
        pub const head = s.head;
        pub const on = s.on;
        pub const index = s.index;
        pub const Options = s.Options;
        pub const positional = s.positional;
        pub const Result = s.Result;
        pub const target = s.target;
        pub const once = s.once;
        pub const old = s.old;
        pub const deprecated = s.deprecated;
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

pub const pack = Call(.{ .name = "pack", .head = &.{ "pack", "configure" }, .f = pack_core.configure, .Options = t.Pack, .doc = "Packs the widget in its container (pack configure)." });
pub const pack_forget = Call(.{ .name = "pack_forget", .head = &.{ "pack", "forget" }, .doc = "Takes the widget out of the packing of its container (pack forget)." });
pub const grid = Call(.{ .name = "grid", .head = &.{ "grid", "configure" }, .f = grid_core.configure, .Options = t.Grid, .doc = "Puts the widget in the grid of its container (grid configure)." });
pub const grid_forget = Call(.{ .name = "grid_forget", .head = &.{ "grid", "forget" }, .doc = "Takes the widget out of the grid of its container (grid forget)." });
pub const grid_set_column = Call(.{ .name = "grid_set_column", .old = &.{"grid_columnconfigure"}, .head = &.{ "grid", "columnconfigure" }, .index = true, .Options = t.GridLine, .doc = "Sets the column index of the grid of this container (grid columnconfigure)." });
pub const grid_set_row = Call(.{ .name = "grid_set_row", .old = &.{"grid_rowconfigure"}, .head = &.{ "grid", "rowconfigure" }, .index = true, .Options = t.GridLine, .doc = "Sets the row index of the grid of this container (grid rowconfigure)." });
pub const place = Call(.{ .name = "place", .head = &.{ "place", "configure" }, .f = place_core.configure, .Options = t.Place, .doc = "Places the widget in its container (place configure)." });
pub const place_forget = Call(.{ .name = "place_forget", .head = &.{ "place", "forget" }, .doc = "Takes the widget out of the placing of its container (place forget)." });
pub const raise = Call(.{ .name = "raise", .head = &.{ "raise", "$w" }, .doc = "Puts the widget above its siblings (raise)." });
pub const lower = Call(.{ .name = "lower", .head = &.{ "lower", "$w" }, .doc = "Puts the widget below its siblings (lower)." });

// event

pub const bind = Call(.{ .name = "bind", .head = &.{"bind"}, .Options = t.Bind, .positional = 2, .doc = "Calls command on each event of sequence in the widget, such as <Button-1> or <Key-Return> (bind). It takes the place of the binding of the same sequence." });
pub const event_generate = Call(.{ .name = "event_generate", .head = &.{ "event", "generate" }, .Options = t.EventGenerate, .positional = 1, .doc = "Sends the event of sequence to the widget (event generate)." });
pub const focus = Call(.{ .name = "focus", .head = &.{ "focus", "$w" }, .f = focus_core.focus, .doc = "Gives the keyboard focus to the widget, when its window has the focus (focus)." });
pub const focus_force = Call(.{ .name = "focus_force", .head = &.{ "focus", "-force", "$w" }, .f = focus_core.focusForce, .doc = "Gives the keyboard focus to the widget, and its window the focus of the screen (focus -force)." });
pub const grab_set = Call(.{ .name = "grab_set", .head = &.{ "grab", "set", "$w" }, .doc = "Sends the events of the mouse and the keys of the app only to the widget and its children (grab set)." });
pub const grab_release = Call(.{ .name = "grab_release", .head = &.{ "grab", "release", "$w" }, .doc = "Ends the grab of the widget (grab release)." });

// wm

pub const wm_set_title = Call(.{ .name = "wm_set_title", .old = &.{"wm_title"}, .head = &.{ "wm", "title", "$w" }, .f = wmF("title", t.Title, void), .Options = t.Title, .positional = 1, .doc = "Sets the title of the window of the toplevel widget (wm title)." });
pub const wm_set_geometry = Call(.{ .name = "wm_set_geometry", .old = &.{"wm_geometry"}, .head = &.{ "wm", "geometry", "$w" }, .f = wmF("geometry", t.Geometry, void), .Options = t.Geometry, .positional = 1, .doc = "Sets the size and the place of the window, such as 400x300 or +10+20 (wm geometry)." });
pub const wm_get_state = Call(.{ .name = "wm_get_state", .old = &.{"wm_state"}, .head = &.{ "wm", "state", "$w" }, .f = wmF("state", void, []const u8), .Result = []const u8, .doc = "The state of the window: normal, iconic, withdrawn, or zoomed (wm state)." });
pub const wm_withdraw = Call(.{ .name = "wm_withdraw", .head = &.{ "wm", "withdraw", "$w" }, .f = wmF("withdraw", void, void), .doc = "Hides the window (wm withdraw)." });
pub const wm_deiconify = Call(.{ .name = "wm_deiconify", .head = &.{ "wm", "deiconify", "$w" }, .f = wmF("deiconify", void, void), .doc = "Shows the window (wm deiconify)." });
pub const wm_iconify = Call(.{ .name = "wm_iconify", .head = &.{ "wm", "iconify", "$w" }, .f = wmF("iconify", void, void), .doc = "Makes the window an icon (wm iconify)." });
pub const titlebar = Call(.{ .name = "titlebar", .head = &.{ "ztk::titlebar", "$w" }, .Result = []const u8, .doc = "Gives the path of a frame in the title bar of the toplevel, for widgets in the bar, as the unified toolbar of macOS (ztk::titlebar)." });

// winfo

pub const winfo_width = Call(.{ .name = "winfo_width", .head = &.{ "winfo", "width", "$w" }, .f = winfo_core.winfoCall(.width, i64), .Result = i64, .doc = "The width of the widget on the screen, in pixels (winfo width)." });
pub const winfo_height = Call(.{ .name = "winfo_height", .head = &.{ "winfo", "height", "$w" }, .f = winfo_core.winfoCall(.height, i64), .Result = i64, .doc = "The height of the widget on the screen, in pixels (winfo height)." });
pub const winfo_x = Call(.{ .name = "winfo_x", .head = &.{ "winfo", "x", "$w" }, .f = winfo_core.winfoCall(.x, i64), .Result = i64, .doc = "The x of the widget in its parent (winfo x)." });
pub const winfo_y = Call(.{ .name = "winfo_y", .head = &.{ "winfo", "y", "$w" }, .f = winfo_core.winfoCall(.y, i64), .Result = i64, .doc = "The y of the widget in its parent (winfo y)." });
pub const winfo_rootx = Call(.{ .name = "winfo_rootx", .head = &.{ "winfo", "rootx", "$w" }, .f = winfo_core.winfoCall(.rootx, i64), .Result = i64, .doc = "The x of the widget on the screen (winfo rootx)." });
pub const winfo_rooty = Call(.{ .name = "winfo_rooty", .head = &.{ "winfo", "rooty", "$w" }, .f = winfo_core.winfoCall(.rooty, i64), .Result = i64, .doc = "The y of the widget on the screen (winfo rooty)." });
pub const winfo_reqwidth = Call(.{ .name = "winfo_reqwidth", .head = &.{ "winfo", "reqwidth", "$w" }, .f = winfo_core.winfoCall(.reqwidth, i64), .Result = i64, .doc = "The width that the widget asks for (winfo reqwidth)." });
pub const winfo_reqheight = Call(.{ .name = "winfo_reqheight", .head = &.{ "winfo", "reqheight", "$w" }, .f = winfo_core.winfoCall(.reqheight, i64), .Result = i64, .doc = "The height that the widget asks for (winfo reqheight)." });
pub const winfo_ismapped = Call(.{ .name = "winfo_ismapped", .head = &.{ "winfo", "ismapped", "$w" }, .f = winfo_core.winfoCall(.ismapped, bool), .Result = bool, .doc = "True when the widget is on the screen (winfo ismapped)." });
pub const winfo_viewable = Call(.{ .name = "winfo_viewable", .head = &.{ "winfo", "viewable", "$w" }, .f = winfo_core.winfoCall(.viewable, bool), .Result = bool, .doc = "True when the widget and each of its parents are on the screen (winfo viewable)." });
pub const winfo_class = Call(.{ .name = "winfo_class", .head = &.{ "winfo", "class", "$w" }, .f = winfo_core.winfoCall(.class, []const u8), .Result = []const u8, .doc = "The class of the widget, such as Button (winfo class)." });
pub const winfo_manager = Call(.{ .name = "winfo_manager", .head = &.{ "winfo", "manager", "$w" }, .f = winfo_core.winfoCall(.manager, []const u8), .Result = []const u8, .doc = "The geometry manager of the widget: pack, grid, place, or empty (winfo manager)." });

// clipboard

pub const clipboard_clear = Call(.{ .name = "clipboard_clear", .f = clipboard_core.clear, .head = &.{ "clipboard", "clear", "-displayof", "$w" }, .doc = "Empties the clipboard (clipboard clear)." });
pub const clipboard_append = Call(.{ .name = "clipboard_append", .f = clipboard_core.append, .head = &.{ "clipboard", "append", "-displayof", "$w", "--" }, .Options = t.TextArg, .positional = 1, .doc = "Adds text to the clipboard (clipboard append). Clear it first to set it." });
pub const clipboard_get = Call(.{ .name = "clipboard_get", .f = clipboard_core.get, .head = &.{ "clipboard", "get", "-displayof", "$w" }, .Result = []const u8, .doc = "The text of the clipboard (clipboard get)." });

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
pub const font_set = Call(.{ .name = "font_set", .old = &.{"font_configure"}, .head = &.{ "font", "configure" }, .Options = t.FontSpec, .positional = 1, .target = .ui, .doc = "Changes the look of a named font; each widget with the font changes (font configure)." });
pub const font_delete = Call(.{ .name = "font_delete", .head = &.{ "font", "delete" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Deletes a named font (font delete)." });
pub const font_measure = Call(.{ .name = "font_measure", .head = &.{ "font", "measure" }, .Options = t.FontText, .positional = 2, .Result = i64, .target = .ui, .doc = "The width in pixels of the text in the font (font measure)." });
pub const font_families = Call(.{ .name = "font_families", .head = &.{ "font", "families" }, .Result = []const u8, .target = .ui, .doc = "The font families of the system, as a Tcl list (font families)." });
pub const font_actual = Call(.{ .name = "font_actual", .head = &.{ "font", "actual" }, .Options = t.FontQuery, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The value of an option of the font that the system gives, such as -family or -size (font actual)." });
pub const font_metrics = Call(.{ .name = "font_metrics", .head = &.{ "font", "metrics" }, .Options = t.FontQuery, .positional = 2, .Result = i64, .target = .ui, .doc = "A metric of the font in pixels: -ascent, -descent, -linespace, or -fixed (font metrics)." });

// image

pub const image_create_photo = Call(.{ .name = "image_create_photo", .head = &.{ "image", "create", "photo" }, .Options = t.Photo, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a photo image from a file or from data, which the option image of a widget can name, and gives its name (image create photo)." });
pub const image_create_icon = Call(.{ .name = "image_create_icon", .head = &.{ "image", "create", "icon" }, .Options = t.Icon, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes an icon image from SVG path data, which a widget draws in the color of its own text, and gives its name (image create icon)." });
pub const image_delete = Call(.{ .name = "image_delete", .head = &.{ "image", "delete" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Deletes an image (image delete)." });
pub const image_width = Call(.{ .name = "image_width", .head = &.{ "image", "width" }, .Options = t.Name, .positional = 1, .Result = i64, .target = .ui, .doc = "The width of an image in pixels (image width)." });
pub const image_height = Call(.{ .name = "image_height", .head = &.{ "image", "height" }, .Options = t.Name, .positional = 1, .Result = i64, .target = .ui, .doc = "The height of an image in pixels (image height)." });
pub const image_type = Call(.{ .name = "image_type", .head = &.{ "image", "type" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The type of an image, such as photo or bitmap (image type)." });
pub const image_put = Call(.{ .name = "image_put", .head = &.{ "$1", "put" }, .Options = t.ImagePut, .positional = 2, .target = .ui, .doc = "Puts image data, or a color or a list of rows of colors, into a photo at 0 0 (IMAGENAME put)." });
pub const image_get_pixel = Call(.{ .name = "image_get_pixel", .head = &.{ "$1", "get" }, .Options = t.ImagePixel, .positional = 3, .Result = []const u8, .target = .ui, .doc = "The red, green, and blue of the pixel at x y of a photo, as a Tcl list (IMAGENAME get)." });
pub const image_data = Call(.{ .name = "image_data", .head = &.{ "$1", "data" }, .Options = t.ImageDataOptions, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The data of a photo as text: with no format, the rows of colors as a Tcl list. The result is text, so a format of bytes, such as png, needs image_write (IMAGENAME data)." });
pub const image_write = Call(.{ .name = "image_write", .head = &.{ "$1", "write" }, .Options = t.ImageWrite, .positional = 2, .target = .ui, .doc = "Writes a photo to a file in a format, such as png (IMAGENAME write)." });
pub const image_read = Call(.{ .name = "image_read", .head = &.{ "$1", "read" }, .Options = t.ImageRead, .positional = 2, .target = .ui, .doc = "Reads a file into a photo at 0 0 (IMAGENAME read)." });
pub const image_blank = Call(.{ .name = "image_blank", .head = &.{ "$1", "blank" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Makes each pixel of a photo transparent (IMAGENAME blank)." });
pub const image_copy = Call(.{ .name = "image_copy", .head = &.{ "$1", "copy" }, .Options = t.ImageCopy, .positional = 2, .target = .ui, .doc = "Copies the photo source into a photo at 0 0 (IMAGENAME copy)." });
pub const image_set = Call(.{ .name = "image_set", .head = &.{ "$1", "configure" }, .Options = t.Photo, .positional = 1, .target = .ui, .doc = "Changes the options of a photo: its data, its file, its format, or its size (IMAGENAME configure)." });
pub const image_get_option = Call(.{ .name = "image_get_option", .head = &.{ "$1", "cget" }, .Options = t.ImageOption, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The value of an option of an image, such as -width (IMAGENAME cget)." });
pub const image_names = Call(.{ .name = "image_names", .head = &.{ "image", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the images, as a Tcl list (image names)." });

// option

pub const option_add = Call(.{ .name = "option_add", .head = &.{ "option", "add" }, .Options = t.OptionAdd, .positional = 2, .target = .ui, .doc = "Adds an entry to the option database, the default of an option for each widget that the pattern names, such as *Button.background (option add)." });
pub const option_get = Call(.{ .name = "option_get", .head = &.{ "option", "get", "$w" }, .Options = t.OptionQuery, .positional = 2, .Result = []const u8, .doc = "The value of the option database for the widget, by the name and the class of the option, or empty (option get)." });
pub const option_clear = Call(.{ .name = "option_clear", .head = &.{ "option", "clear" }, .target = .ui, .doc = "Empties the option database (option clear)." });

// selection

pub const selection_get = Call(.{ .name = "selection_get", .head = &.{ "selection", "get", "-displayof", "$w" }, .Options = t.SelectionGet, .Result = []const u8, .doc = "The data of a selection of the display of the widget, PRIMARY by default (selection get)." });
pub const selection_clear = Call(.{ .name = "selection_clear", .head = &.{ "selection", "clear", "-displayof", "$w" }, .Options = t.SelectionName, .doc = "Clears a selection of the display of the widget, PRIMARY by default (selection clear)." });

// tk

pub const tk_get_appname = Call(.{ .name = "tk_get_appname", .old = &.{"tk_appname"}, .head = &.{ "tk", "appname" }, .Result = []const u8, .target = .ui, .doc = "The name of the app (tk appname)." });
pub const tk_set_appname = Call(.{ .name = "tk_set_appname", .head = &.{ "tk", "appname" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Sets the name of the app, and gives the name, which Tk makes unique (tk appname)." });
pub const tk_get_scaling = Call(.{ .name = "tk_get_scaling", .old = &.{"tk_scaling"}, .head = &.{ "tk", "scaling" }, .Result = []const u8, .target = .ui, .doc = "The pixels of a point on the screen, as a decimal number (tk scaling)." });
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
pub const tree = Call(.{ .name = "tree", .old = &.{"widget_tree"}, .head = &.{ "ztk::tree", "$w" }, .Result = []const u8, .doc = "The widget and each widget under it, one Tcl list each of its path, its class, and its place and size (ztk::tree)." });
pub const recent_add = Call(.{ .name = "recent_add", .head = &.{ "ztk::recent", "add" }, .Options = t.FileArg, .positional = 1, .target = .ui, .doc = "Puts a file in the recent documents of the system and in the jump list of the app (ztk::recent add)." });
pub const recent_clear = Call(.{ .name = "recent_clear", .head = &.{ "ztk::recent", "clear" }, .target = .ui, .doc = "Empties the recent documents of the app (ztk::recent clear)." });
pub const taskbar_get_progress = Call(.{ .name = "taskbar_get_progress", .old = &.{"taskbar_progress"}, .head = &.{ "ztk::taskbar", "progress" }, .Result = []const u8, .target = .ui, .doc = "The progress on the button of the app in the taskbar or the Dock (ztk::taskbar progress)." });
pub const taskbar_set_progress = Call(.{ .name = "taskbar_set_progress", .head = &.{ "ztk::taskbar", "progress" }, .Options = t.ProgressValue, .positional = 1, .target = .ui, .doc = "Shows a progress on the button of the app: a value from 0 to 1, indeterminate, or none to remove it (ztk::taskbar progress)." });
pub const taskbar_get_badge = Call(.{ .name = "taskbar_get_badge", .old = &.{"taskbar_badge"}, .head = &.{ "ztk::taskbar", "badge" }, .Result = []const u8, .target = .ui, .doc = "The count of the badge on the button of the app (ztk::taskbar badge)." });
pub const taskbar_set_badge = Call(.{ .name = "taskbar_set_badge", .head = &.{ "ztk::taskbar", "badge" }, .Options = t.Count, .positional = 1, .target = .ui, .doc = "Shows a count on the button of the app; 0 removes it (ztk::taskbar badge)." });
pub const taskbar_attention = Call(.{ .name = "taskbar_attention", .head = &.{ "ztk::taskbar", "attention" }, .target = .ui, .doc = "Asks the user to look at the app, as a flash of its button (ztk::taskbar attention)." });
pub const document_create = Call(.{ .name = "document_create", .head = &.{ "ztk::document", "create" }, .Options = t.DocumentOptions, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a document, the state of a file that the app opens and saves, with a command of its name, and gives the name. With a window, it sets the title and the close button of the window (ztk::document create)." });
pub const document_set = Call(.{ .name = "document_set", .head = &.{ "$1", "configure" }, .Options = t.DocumentOptions, .positional = 1, .target = .ui, .doc = "Changes the options of a document (DOCUMENT configure)." });
pub const document_set_read_command = Call(.{ .name = "document_set_read_command", .head = &.{ "$1", "configure", "-read" }, .Options = t.DocumentFile, .positional = 2, .target = .ui, .doc = "Sets the command that reads the file of a document: it gets the path, and the type when the document has one (DOCUMENT configure -read)." });
pub const document_set_write_command = Call(.{ .name = "document_set_write_command", .head = &.{ "$1", "configure", "-write" }, .Options = t.DocumentFile, .positional = 2, .target = .ui, .doc = "Sets the command that writes the file of a document: it gets the path, and the type when the document has one (DOCUMENT configure -write)." });
pub const document_export = Call(.{ .name = "document_export", .head = &.{ "$1", "export" }, .Options = t.DocumentExport, .positional = 3, .Result = bool, .target = .ui, .doc = "Writes a copy of a document in a type with -write, with no change of its path, type, or modified state; an empty type or path asks with tk_getSaveFile. False on a cancel (DOCUMENT export ?TYPE? ?PATH?)." });
pub const document_set_new_command = Call(.{ .name = "document_set_new_command", .head = &.{ "$1", "configure", "-new" }, .Options = t.DocumentCommand, .positional = 2, .target = .ui, .doc = "Sets the command that empties the data of the app for a new document (DOCUMENT configure -new)." });
pub const document_set_changed_command = Call(.{ .name = "document_set_changed_command", .head = &.{ "$1", "configure", "-changed" }, .Options = t.DocumentCommand, .positional = 2, .target = .ui, .doc = "Sets the command that runs after a change of the modified flag or the path of a document (DOCUMENT configure -changed)." });
pub const document_new = Call(.{ .name = "document_new", .head = &.{ "$1", "new" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "Starts an untitled document; a modified document asks to save first. False on a cancel (DOCUMENT new)." });
pub const document_open = Call(.{ .name = "document_open", .head = &.{ "$1", "open" }, .Options = t.DocumentOpen, .positional = 2, .Result = bool, .target = .ui, .doc = "Opens a file in a document, or asks for one with tk_getOpenFile when the path is empty; a modified document asks to save first. False on a cancel (DOCUMENT open)." });
pub const document_save = Call(.{ .name = "document_save", .head = &.{ "$1", "save" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "Writes a document to its path, or asks for one when it has none. False on a cancel (DOCUMENT save)." });
pub const document_save_as = Call(.{ .name = "document_save_as", .head = &.{ "$1", "saveas" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "Asks for a path with tk_getSaveFile and writes a document to it. False on a cancel (DOCUMENT saveas)." });
pub const document_close = Call(.{ .name = "document_close", .head = &.{ "$1", "close" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "Asks to save a modified document: true when the document can go, false on a cancel (DOCUMENT close)." });
pub const document_get_modified = Call(.{ .name = "document_get_modified", .head = &.{ "$1", "modified" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True when a document has changes that are not saved (DOCUMENT modified)." });
pub const document_set_modified = Call(.{ .name = "document_set_modified", .head = &.{ "$1", "modified" }, .Options = t.DocumentModified, .positional = 2, .target = .ui, .doc = "Sets the modified flag of a document, which marks the title (DOCUMENT modified)." });
pub const document_revert = Call(.{ .name = "document_revert", .head = &.{ "$1", "revert" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "Reads the file of a document again, after a question when it is modified. False on a cancel (DOCUMENT revert)." });
pub const document_change = Call(.{ .name = "document_change", .head = &.{ "$1", "change" }, .Options = t.DocumentChange, .positional = 2, .Result = bool, .target = .ui, .doc = "Counts a change of a document: done, undone, redone, or cleared for a save point; gives the modified state (DOCUMENT change)." });
pub const document_path = Call(.{ .name = "document_path", .head = &.{ "$1", "path" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The path of a document, empty for an untitled one (DOCUMENT path)." });
pub const document_delete = Call(.{ .name = "document_delete", .head = &.{ "$1", "destroy" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a document and its command (DOCUMENT destroy)." });
pub const documents_set_types = Call(.{ .name = "documents_set_types", .head = &.{ "ztk::documents", "configure", "-types" }, .Options = t.DocumentsTypes, .positional = 1, .target = .ui, .doc = "Sets the document types of the app: a list of dicts with the keys name, ext, mime, uti, icon, and role (ztk::documents configure -types)." });
pub const documents_set_open_command = Call(.{ .name = "documents_set_open_command", .head = &.{ "ztk::documents", "configure", "-opencommand" }, .Options = t.DocumentsCommand, .positional = 1, .target = .ui, .doc = "Sets the command that makes a document and its window for a path to open: it gets the path (ztk::documents configure -opencommand)." });
pub const documents_set_new_command = Call(.{ .name = "documents_set_new_command", .head = &.{ "ztk::documents", "configure", "-newcommand" }, .Options = t.DocumentsCommand, .positional = 1, .target = .ui, .doc = "Sets the command that makes a new document and its window: it gets the name of the type (ztk::documents configure -newcommand)." });
pub const documents_open = Call(.{ .name = "documents_open", .head = &.{ "ztk::documents", "open" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Opens a file in a new document, or raises the document that has it, and gives its name; an empty path asks with tk_getOpenFile, and a cancel gives an empty name (ztk::documents open)." });
pub const documents_new = Call(.{ .name = "documents_new", .head = &.{ "ztk::documents", "new" }, .Options = t.DocumentsNew, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a new document of a type, the first editor type when empty, and gives its name (ztk::documents new)." });
pub const documents_list = Call(.{ .name = "documents_list", .head = &.{ "ztk::documents", "list" }, .Result = []const u8, .target = .ui, .doc = "The names of the documents, as a list (ztk::documents list)." });
pub const documents_current = Call(.{ .name = "documents_current", .head = &.{ "ztk::documents", "current" }, .Result = []const u8, .target = .ui, .doc = "The document of the window with the focus, or the last document (ztk::documents current)." });
pub const documents_find = Call(.{ .name = "documents_find", .head = &.{ "ztk::documents", "find" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The document that has a path, or an empty name (ztk::documents find)." });
pub const documents_close_all = Call(.{ .name = "documents_close_all", .head = &.{ "ztk::documents", "closeall" }, .Result = bool, .target = .ui, .doc = "Asks to save each modified document: true when all can go, false at the first cancel (ztk::documents closeall)." });
pub const documents_recover = Call(.{ .name = "documents_recover", .head = &.{ "ztk::documents", "recover" }, .Result = []const u8, .target = .ui, .doc = "The recovery files of a run that crashed, as a list of dicts with the keys file and path (ztk::documents recover)." });
pub const documents_recover_file = Call(.{ .name = "documents_recover_file", .head = &.{ "ztk::documents", "recover" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Opens a recovery file as a modified document with the path of its file, and gives the name of the document (ztk::documents recover FILE)." });
pub const documents_recent = Call(.{ .name = "documents_recent", .head = &.{ "ztk::documents", "recent" }, .Result = []const u8, .target = .ui, .doc = "The recent documents of the app, the newest first, as a list (ztk::documents recent)." });
pub const documents_recent_add = Call(.{ .name = "documents_recent_add", .head = &.{ "ztk::documents", "recent", "add" }, .Options = t.FileArg, .positional = 1, .target = .ui, .doc = "Puts a file first in the recent documents of the app (ztk::documents recent add)." });
pub const documents_recent_remove = Call(.{ .name = "documents_recent_remove", .head = &.{ "ztk::documents", "recent", "remove" }, .Options = t.FileArg, .positional = 1, .target = .ui, .doc = "Takes a file out of the recent documents of the app (ztk::documents recent remove)." });
pub const documents_recent_clear = Call(.{ .name = "documents_recent_clear", .head = &.{ "ztk::documents", "recent", "clear" }, .target = .ui, .doc = "Empties the recent documents of the app and of the system (ztk::documents recent clear)." });
pub const documents_recent_menu = Call(.{ .name = "documents_recent_menu", .head = &.{ "ztk::documents", "recent", "menu" }, .Options = t.MenuArg, .positional = 1, .target = .ui, .doc = "Fills a menu with the recent documents and Clear Menu, and fills it again at each change (ztk::documents recent menu)." });
pub const hotkey_add = Call(.{ .name = "hotkey_add", .head = &.{ "ztk::hotkey", "add" }, .Options = t.Hotkey, .positional = 2, .Result = []const u8, .target = .ui, .doc = "Registers a global shortcut of the system, which runs the command when its keys go down in any app, and gives its name (ztk::hotkey add). It needs the grant hotkey of the embedder." });
pub const hotkey_remove = Call(.{ .name = "hotkey_remove", .head = &.{ "ztk::hotkey", "remove" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a global shortcut (ztk::hotkey remove)." });
pub const shortcut_add = Call(.{ .name = "shortcut_add", .head = &.{ "ztk::shortcut", "add" }, .Options = t.Shortcut, .positional = 2, .target = .ui, .doc = "Puts an action in the table of shortcuts of the app, with its keys, such as Primary+Z, which is Command+Z on macOS and Control+Z elsewhere (ztk::shortcut add). A key of another action is an error." });
pub const shortcut_command = Call(.{ .name = "shortcut_command", .head = &.{ "ztk::shortcut", "command" }, .Options = t.ShortcutCommand, .positional = 2, .target = .ui, .doc = "Sets the command of an action of the table of shortcuts, which a key of the action and invoke run (ztk::shortcut command)." });
pub const shortcut_remove = Call(.{ .name = "shortcut_remove", .head = &.{ "ztk::shortcut", "remove" }, .Options = t.ShortcutAction, .positional = 1, .target = .ui, .doc = "Removes an action from the table of shortcuts, and its bindings (ztk::shortcut remove)." });
pub const shortcut_bind = Call(.{ .name = "shortcut_bind", .head = &.{ "ztk::shortcut", "bind", "$w" }, .doc = "Binds the keys of each action of the table on the window, and of each action that a later add puts in it; a toplevel covers its children (ztk::shortcut bind)." });
pub const shortcut_accelerator = Call(.{ .name = "shortcut_accelerator", .head = &.{ "ztk::shortcut", "accelerator" }, .Options = t.ShortcutAction, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The text of the keys of an action for the accelerator of a menu entry: Ctrl+Shift+Z, or the symbols of macOS (ztk::shortcut accelerator)." });
pub const shortcut_tip = Call(.{ .name = "shortcut_tip", .head = &.{ "ztk::shortcut", "tip" }, .Options = t.ShortcutAction, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The text of a tooltip of an action: its label and its keys, such as Undo (Ctrl+Z) (ztk::shortcut tip)." });
pub const shortcut_sequence = Call(.{ .name = "shortcut_sequence", .head = &.{ "ztk::shortcut", "sequence" }, .Options = t.ShortcutAction, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The bind sequences of the keys of an action on this platform, such as <Control-z>, as a Tcl list (ztk::shortcut sequence)." });
pub const shortcut_list = Call(.{ .name = "shortcut_list", .head = &.{ "ztk::shortcut", "list" }, .Result = []const u8, .target = .ui, .doc = "The table of shortcuts as a Tcl list: the action, the keys, and the label of each one (ztk::shortcut list)." });
pub const shortcut_invoke = Call(.{ .name = "shortcut_invoke", .head = &.{ "ztk::shortcut", "invoke" }, .Options = t.ShortcutAction, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Runs the command of an action and gives its result (ztk::shortcut invoke)." });
pub const hotkey_names = Call(.{ .name = "hotkey_names", .head = &.{ "ztk::hotkey", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the global shortcuts, oldest first, as a Tcl list (ztk::hotkey names)." });
pub const lamplight_get = Call(.{ .name = "lamplight_get", .head = &.{"ztk::lamplight"}, .Result = []const u8, .target = .ui, .doc = "The options of the light that follows the focus and their values, as a Tcl list (ztk::lamplight)." });
pub const lamplight_set = Call(.{ .name = "lamplight_set", .head = &.{"ztk::lamplight"}, .Options = t.Lamplight, .target = .ui, .doc = "Turns on or sets the light that follows the focus: a ring that glides to the widget with the focus (ztk::lamplight)." });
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
pub const inject_dialog = Call(.{ .name = "inject_dialog", .head = &.{ "ztk::inject", "$w", "dialog" }, .Options = t.AnswerArg, .positional = 1, .doc = "Sets the answer of the next modal dialog, such as a path or a button name; headless backend only (ztk::inject dialog)." });
pub const inject_dialog_cancel = Call(.{ .name = "inject_dialog_cancel", .head = &.{ "ztk::inject", "$w", "dialog" }, .doc = "Makes the next modal dialog give the answer of its cancel; headless backend only (ztk::inject dialog)." });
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
pub const tray_set = Call(.{ .name = "tray_set", .old = &.{"tray_configure"}, .head = &.{ "ztk::tray", "configure" }, .Options = t.TrayOptions, .positional = 1, .target = .ui, .doc = "Changes the image, the tooltip, or the menu of a tray icon (ztk::tray configure)." });
pub const tray_delete = Call(.{ .name = "tray_delete", .old = &.{"tray_destroy"}, .head = &.{ "ztk::tray", "destroy" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Removes a tray icon (ztk::tray destroy)." });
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
pub const debug_set_sources = Call(.{ .name = "debug_set_sources", .head = &.{ "ztk::debug", "sources" }, .Options = t.Flag, .positional = 1, .target = .ui, .doc = "Starts or stops the record of the call that sets each option, for debug_why (ztk::debug sources)." });
pub const debug_sources_on = Call(.{ .name = "debug_sources_on", .deprecated = "debug_set_sources", .head = &.{ "ztk::debug", "sources", "1" }, .target = .ui, .doc = "Records the call that sets each option, for debug_why (ztk::debug sources 1)." });
pub const debug_sources_off = Call(.{ .name = "debug_sources_off", .deprecated = "debug_set_sources", .head = &.{ "ztk::debug", "sources", "0" }, .target = .ui, .doc = "Stops the record of the calls that set the options (ztk::debug sources 0)." });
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
pub const game_get_axis = Call(.{ .name = "game_get_axis", .old = &.{"game_axis_value"}, .head = &.{ "ztk::game", "axis" }, .Options = t.Name, .positional = 1, .Result = f64, .target = .ui, .doc = "The value of an axis, from -1 to 1 (ztk::game axis)." });
pub const game_pressed = Call(.{ .name = "game_pressed", .head = &.{ "ztk::game", "pressed" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True when the action was pressed in this step (ztk::game pressed)." });
pub const game_held = Call(.{ .name = "game_held", .head = &.{ "ztk::game", "held" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True while the action is held (ztk::game held)." });
pub const game_released = Call(.{ .name = "game_released", .head = &.{ "ztk::game", "released" }, .Options = t.Name, .positional = 1, .Result = bool, .target = .ui, .doc = "True when the action was released in this step (ztk::game released)." });
pub const game_draw = Call(.{ .name = "game_draw", .head = &.{ "ztk::game", "loop", "-draw" }, .Options = t.GameDraw, .positional = 1, .target = .ui, .doc = "Sets the function that draws the game once for each frame of the display (ztk::game loop -draw)." });
pub const game_loop = Call(.{ .name = "game_loop", .head = &.{ "ztk::game", "loop", "-update" }, .Options = t.LoopOptions, .positional = 1, .target = .ui, .doc = "Starts the loop of the game, or changes its options. update runs at each step, draw at each frame (ztk::game loop)." });
pub const game_set_scale = Call(.{ .name = "game_set_scale", .head = &.{ "ztk::game", "loop", "-scale" }, .Options = t.GameScale, .positional = 1, .target = .ui, .doc = "Sets the speed of the game: the seconds of the game in each second of the clock, from 0 to 16 (ztk::game loop -scale)." });
pub const game_stop = Call(.{ .name = "game_stop", .head = &.{ "ztk::game", "stop" }, .target = .ui, .doc = "Stops the loop of the game (ztk::game stop)." });
pub const game_pause = Call(.{ .name = "game_pause", .head = &.{ "ztk::game", "pause" }, .target = .ui, .doc = "Pauses the loop of the game (ztk::game pause)." });
pub const game_resume = Call(.{ .name = "game_resume", .head = &.{ "ztk::game", "resume" }, .target = .ui, .doc = "Runs the paused loop again (ztk::game resume)." });
pub const game_step = Call(.{ .name = "game_step", .head = &.{ "ztk::game", "step" }, .Options = t.Count, .positional = 1, .target = .ui, .doc = "Runs a count of steps now, then draw once, also while the loop is paused (ztk::game step)." });
pub const game_time = Call(.{ .name = "game_time", .head = &.{ "ztk::game", "time" }, .Result = i64, .target = .ui, .doc = "The count of steps since the start of the loop (ztk::game time)." });
pub const game_info = Call(.{ .name = "game_info", .head = &.{ "ztk::game", "info" }, .Result = []const u8, .target = .ui, .doc = "The state of the loop, as a dict (ztk::game info)." });
pub const game_pointers = Call(.{ .name = "game_pointers", .head = &.{ "ztk::game", "pointers" }, .Result = []const u8, .target = .ui, .doc = "The mouse and the fingers, as a list of dicts {id x y state} (ztk::game pointers)." });
pub const game_random = Call(.{ .name = "game_random", .head = &.{ "ztk::game", "random" }, .Result = f64, .target = .ui, .doc = "A number of the generator of the game, from 0 to 1 (ztk::game random)." });
pub const game_random_int = Call(.{ .name = "game_random_int", .head = &.{ "ztk::game", "random" }, .Options = t.RandomRange, .positional = 2, .Result = i64, .target = .ui, .doc = "An integer of the generator of the game, from min to max (ztk::game random)." });
pub const game_set_seed = Call(.{ .name = "game_set_seed", .old = &.{"game_seed"}, .head = &.{ "ztk::game", "random", "-seed" }, .Options = t.Seed, .positional = 1, .target = .ui, .doc = "Starts the generator of the game again from a seed (ztk::game random -seed)." });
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

pub const style_add = Call(.{ .name = "style_add", .f = style_core.styleAdd, .head = &.{ "ztk::style", "add" }, .Options = t.Css, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Adds a stylesheet from the text css, and gives its id, such as style1 (ztk::style add)." });
pub const style_load = Call(.{ .name = "style_load", .f = style_core.styleLoad, .head = &.{ "ztk::style", "load" }, .Options = t.FileArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Adds the stylesheet of a file of the folder of the main script, and gives its id (ztk::style load)." });
pub const style_remove = Call(.{ .name = "style_remove", .f = style_core.styleRemove, .head = &.{ "ztk::style", "remove" }, .Options = t.Id, .positional = 1, .target = .ui, .doc = "Removes the stylesheet of the id of style_add or style_load (ztk::style remove)." });
pub const style_diagnostics = Call(.{ .name = "style_diagnostics", .f = style_core.styleDiagnostics, .head = &.{ "ztk::style", "diagnostics" }, .Options = t.Id, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The problems of the stylesheet of the id, as a Tcl list of {LINE MESSAGE} pairs (ztk::style diagnostics)." });
pub const style_get_theme = Call(.{ .name = "style_get_theme", .f = style_core.styleGetTheme, .old = &.{"style_theme"}, .head = &.{ "ztk::style", "theme" }, .Result = []const u8, .target = .ui, .doc = "The look of the app: a name of style_themes, such as ember, modern, or classic (ztk::style theme)." });
pub const style_set_theme = Call(.{ .name = "style_set_theme", .f = style_core.styleSetTheme, .head = &.{ "ztk::style", "theme" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the look of the app to a name of style_themes, such as ember, modern, or classic (ztk::style theme)." });
pub const style_themes = Call(.{ .name = "style_themes", .f = style_core.styleThemes, .head = &.{ "ztk::style", "themes" }, .Result = []const u8, .target = .ui, .doc = "The name of each theme, as a Tcl list, Ember first (ztk::style themes)." });
pub const style_get_scheme = Call(.{ .name = "style_get_scheme", .f = style_core.styleGetScheme, .old = &.{"style_scheme"}, .head = &.{ "ztk::style", "scheme" }, .Result = []const u8, .target = .ui, .doc = "The color scheme in use: light or dark (ztk::style scheme)." });
pub const style_set_scheme = Call(.{ .name = "style_set_scheme", .f = style_core.styleSetScheme, .head = &.{ "ztk::style", "scheme" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the color scheme: light, dark, or system, which follows the system again (ztk::style scheme)." });
pub const style_get_cursors = Call(.{ .name = "style_get_cursors", .f = style_core.styleGetCursors, .old = &.{"style_cursors"}, .head = &.{ "ztk::style", "cursors" }, .Result = []const u8, .target = .ui, .doc = "The default cursors: web or tk (ztk::style cursors)." });
pub const style_set_cursors = Call(.{ .name = "style_set_cursors", .f = style_core.styleSetCursors, .head = &.{ "ztk::style", "cursors" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the default cursors: web, with the hand over a button, or tk, with the arrow (ztk::style cursors)." });
pub const style_system = Call(.{ .name = "style_system", .f = style_core.styleSystem, .head = &.{ "ztk::style", "system" }, .Result = []const u8, .target = .ui, .doc = "The settings of the system that the styles follow, as a Tcl dict: scheme, contrast, transparency, motion, and text-scale (ztk::style system)." });
pub const class_names = Call(.{ .name = "class_names", .f = style_core.classNames, .old = &.{"classes"}, .head = &.{ "ztk::class", "$w" }, .Result = []const u8, .doc = "The style classes of the widget, as a Tcl list, for the selectors of a stylesheet (ztk::class)." });
pub const class_add = Call(.{ .name = "class_add", .f = style_core.classAdd, .head = &.{ "ztk::class", "$w", "add" }, .Options = t.Name, .positional = 1, .doc = "Adds the style class name to the widget, so the selector .name matches it (ztk::class add)." });
pub const class_remove = Call(.{ .name = "class_remove", .f = style_core.classRemove, .head = &.{ "ztk::class", "$w", "remove" }, .Options = t.Name, .positional = 1, .doc = "Removes the style class name from the widget (ztk::class remove)." });
pub const class_clear = Call(.{ .name = "class_clear", .f = style_core.classClear, .head = &.{ "ztk::class", "$w", "set" }, .doc = "Removes each style class of the widget (ztk::class set)." });
pub const ttk_style_set = Call(.{ .name = "ttk_style_set", .old = &.{"ttk_style_configure"}, .head = &.{ "ttk::style", "configure" }, .Options = t.TtkConfigure, .positional = 3, .target = .ui, .doc = "Sets an option of a style of ttk, such as TButton, -foreground, and red (ttk::style configure)." });
pub const ttk_style_lookup = Call(.{ .name = "ttk_style_lookup", .head = &.{ "ttk::style", "lookup" }, .Options = t.TtkLookup, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The value of an option of a style of ttk, such as TButton and -foreground (ttk::style lookup)." });
pub const ttk_style_theme_use = Call(.{ .name = "ttk_style_theme_use", .head = &.{ "ttk::style", "theme", "use" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Sets the theme of ttk, such as default or classic (ttk::style theme use)." });

// ---- The methods of the widgets ----

// entry, ttk::entry, ttk::combobox, spinbox, and ttk::spinbox
pub const entry_get = Call(.{ .name = "entry_get", .head = &.{ "$w", "get" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = []const u8, .doc = "The text of an entry, a combobox, or a spinbox (get)." });
pub const entry_insert = Call(.{ .name = "entry_insert", .head = &.{ "$w", "insert" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.InsertText, .positional = 2, .doc = "Inserts text at an index of an entry, such as end or insert (insert)." });
pub const entry_delete = Call(.{ .name = "entry_delete", .head = &.{ "$w", "delete" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.Range, .positional = 2, .doc = "Deletes the characters of an entry from first up to last, last not included, such as 0 and end (delete)." });
pub const entry_set_cursor = Call(.{ .name = "entry_set_cursor", .old = &.{"entry_icursor"}, .head = &.{ "$w", "icursor" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .doc = "Puts the insertion cursor of an entry before the character at the index (icursor)." });
pub const entry_select = Call(.{ .name = "entry_select", .head = &.{ "$w", "selection", "range" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.Range, .positional = 2, .doc = "Selects the characters of an entry from first up to last (selection range)." });
pub const entry_clear_selection = Call(.{ .name = "entry_clear_selection", .old = &.{"entry_select_clear"}, .head = &.{ "$w", "selection", "clear" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .doc = "Clears the selection of an entry (selection clear)." });

// canvas
pub const canvas_create_item = Call(.{ .name = "canvas_create_item", .head = &.{ "$w", "create" }, .Options = t.CanvasItem, .positional = 2, .Result = []const u8, .doc = "Makes an item of a canvas, such as a rectangle at the coordinates 10 10 80 40, and gives its id (create)." });
pub const canvas_coords = Call(.{ .name = "canvas_coords", .head = &.{ "$w", "coords" }, .Options = t.ItemCoords, .positional = 2, .doc = "Sets the coordinates of an item of a canvas, as a Tcl list (coords)." });
pub const canvas_set_item = Call(.{ .name = "canvas_set_item", .old = &.{"canvas_itemconfigure"}, .head = &.{ "$w", "itemconfigure" }, .Options = t.ItemOption, .positional = 3, .doc = "Sets an option of an item of a canvas, such as -fill and red (itemconfigure)." });
pub const canvas_get_item = Call(.{ .name = "canvas_get_item", .old = &.{"canvas_itemcget"}, .head = &.{ "$w", "itemcget" }, .Options = t.ItemLookup, .positional = 2, .Result = []const u8, .doc = "The value of an option of an item of a canvas, such as -fill (itemcget)." });
pub const canvas_move = Call(.{ .name = "canvas_move", .head = &.{ "$w", "move" }, .Options = t.ItemMove, .positional = 3, .doc = "Moves the items of an id or a tag of a canvas by dx and dy (move)." });
pub const canvas_delete = Call(.{ .name = "canvas_delete", .head = &.{ "$w", "delete" }, .Options = t.Item, .positional = 1, .doc = "Deletes the items of an id or a tag of a canvas, or each item with all (delete)." });
pub const canvas_raise = Call(.{ .name = "canvas_raise", .head = &.{ "$w", "raise" }, .Options = t.Item, .positional = 1, .doc = "Puts the items of an id or a tag above the others (raise)." });
pub const canvas_editor_select = Call(.{ .name = "canvas_editor_select", .head = &.{ "ztk::canvas", "select", "$w" }, .Options = t.CanvasSelect, .doc = "Turns on the selection mode of a canvas: a click selects an item, a drag of the marquee selects items, and the handles move and scale them (ztk::canvas select)." });
pub const canvas_editor_off = Call(.{ .name = "canvas_editor_off", .head = &.{ "ztk::canvas", "select", "$w", "off" }, .doc = "Turns off the selection mode of a canvas (ztk::canvas select off)." });
pub const canvas_editor_selection = Call(.{ .name = "canvas_editor_selection", .head = &.{ "ztk::canvas", "selection", "$w" }, .Result = []const u8, .doc = "The IDs of the selected items of a canvas, as a Tcl list in the order of the display list (ztk::canvas selection)." });
pub const canvas_editor_selection_set = Call(.{ .name = "canvas_editor_selection_set", .head = &.{ "ztk::canvas", "selection", "$w", "set" }, .Options = t.Ids, .positional = 1, .doc = "Makes the items of a list of IDs or tags the selection of a canvas; an empty list clears it (ztk::canvas selection set)." });
pub const canvas_bulk_create = Call(.{ .name = "canvas_bulk_create", .head = &.{ "$w", "bulk", "create" }, .Options = t.CanvasBulkCreate, .positional = 2, .Result = []const u8, .doc = "Makes an item of a type for each stride numbers of the coordinates, each with the same options, and gives the ids of the first and the last item (bulk create)." });
pub const canvas_bulk_set = Call(.{ .name = "canvas_bulk_set", .head = &.{ "$w", "bulk", "configure" }, .Options = t.CanvasBulkConfigure, .positional = 1, .doc = "Gives item K of a list of ids the value K of each list of options (bulk configure)." });
pub const canvas_set_history = Call(.{ .name = "canvas_set_history", .head = &.{ "$w", "history" }, .Options = t.CanvasHistory, .positional = 1, .doc = "Starts or stops the record of the changes of the items of a canvas in steps, up to a limit of steps (history on, history off)." });
pub const canvas_get_history = Call(.{ .name = "canvas_get_history", .head = &.{ "$w", "history" }, .Result = bool, .doc = "True when a canvas records the history of its changes (history)." });
pub const canvas_set_changes = Call(.{ .name = "canvas_set_changes", .head = &.{ "$w", "changes" }, .Options = t.Flag, .positional = 1, .doc = "Starts or stops the record of the changes of the items of a canvas, which sends <<CanvasChanged>> (changes on, changes off)." });
pub const canvas_get_changes = Call(.{ .name = "canvas_get_changes", .head = &.{ "$w", "changes" }, .Result = bool, .doc = "True when a canvas records its changes (changes)." });
pub const canvas_svg = Call(.{ .name = "canvas_svg", .head = &.{ "$w", "svg" }, .Options = t.CanvasRegion, .Result = []const u8, .doc = "The items of a canvas as an SVG document of vectors, of the region of the scroll or of a rect (svg)." });
pub const canvas_svg_import = Call(.{ .name = "canvas_svg_import", .head = &.{ "$w", "svg", "import" }, .Options = t.CanvasSvgImport, .positional = 1, .Result = []const u8, .doc = "Reads an SVG document into items of a canvas (svg import)." });
pub const canvas_pdf = Call(.{ .name = "canvas_pdf", .head = &.{ "$w", "pdf" }, .Options = t.CanvasRegion, .Result = []const u8, .doc = "The bytes of a PDF file of one page with the items of a canvas as vectors (pdf)." });
pub const canvas_history_clear = Call(.{ .name = "canvas_history_clear", .head = &.{ "$w", "history", "clear" }, .doc = "Removes each step of the history of a canvas (history clear)." });
pub const canvas_history_mark = Call(.{ .name = "canvas_history_mark", .head = &.{ "$w", "history", "mark" }, .Options = t.Label, .positional = 1, .doc = "Ends the current step of the history of a canvas with a label (history mark)." });
pub const canvas_history_undo = Call(.{ .name = "canvas_history_undo", .head = &.{ "$w", "history", "undo" }, .Result = bool, .doc = "Undoes the last step of the history of a canvas; false when there is none (history undo)." });
pub const canvas_history_redo = Call(.{ .name = "canvas_history_redo", .head = &.{ "$w", "history", "redo" }, .Result = bool, .doc = "Does again the last step that undo undid; false when there is none (history redo)." });
pub const canvas_history_steps = Call(.{ .name = "canvas_history_steps", .head = &.{ "$w", "history", "steps" }, .Result = []const u8, .doc = "The steps of the history of a canvas, as a Tcl list (history steps)." });
pub const canvas_history_get = Call(.{ .name = "canvas_history_get", .head = &.{ "$w", "history", "get" }, .Options = t.Step, .positional = 1, .Result = []const u8, .doc = "The changes of a step of the history of a canvas, as a Tcl list (history get)." });
pub const canvas_changes_get = Call(.{ .name = "canvas_changes_get", .head = &.{ "$w", "changes", "get" }, .Result = []const u8, .doc = "The records of the changes of a canvas since the last get, as a Tcl list (changes get)." });
pub const canvas_pick = Call(.{ .name = "canvas_pick", .head = &.{ "$w", "pick" }, .Options = t.CanvasPick, .positional = 2, .Result = []const u8, .doc = "The id of the top item at a point of a canvas, by its true shape, or an empty string (pick)." });
pub const canvas_snap = Call(.{ .name = "canvas_snap", .head = &.{ "$w", "snap" }, .Options = t.CanvasSnap, .positional = 2, .Result = []const u8, .doc = "The best snap of a point of a canvas to the items near it, as a dict, or an empty string (snap)." });

// ttk::treeview
pub const treeview_insert = Call(.{ .name = "treeview_insert", .head = &.{ "$w", "insert" }, .Options = t.TreeItem, .positional = 2, .Result = []const u8, .doc = "Makes an item of a treeview under parent (empty for the top) at index, such as end, and gives its id (insert)." });
pub const treeview_delete = Call(.{ .name = "treeview_delete", .head = &.{ "$w", "delete" }, .Options = t.Item, .positional = 1, .doc = "Deletes an item of a treeview and its children (delete)." });
pub const treeview_children = Call(.{ .name = "treeview_children", .head = &.{ "$w", "children" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The children of an item of a treeview (empty for the top), as a Tcl list (children)." });
pub const treeview_set_cell = Call(.{ .name = "treeview_set_cell", .head = &.{ "$w", "set" }, .Options = t.TreeCell, .positional = 3, .doc = "Sets the value of a column of an item of a treeview (set)." });
pub const treeview_get_selection = Call(.{ .name = "treeview_get_selection", .old = &.{"treeview_selection"}, .head = &.{ "$w", "selection" }, .Result = []const u8, .doc = "The selected items of a treeview, as a Tcl list (selection)." });
pub const treeview_set_selection = Call(.{ .name = "treeview_set_selection", .old = &.{"treeview_select"}, .head = &.{ "$w", "selection", "set" }, .Options = t.Item, .positional = 1, .doc = "Selects the items of a treeview, a Tcl list (selection set)." });
pub const treeview_see = Call(.{ .name = "treeview_see", .head = &.{ "$w", "see" }, .Options = t.Item, .positional = 1, .doc = "Opens the parents of an item of a treeview and scrolls to it (see)." });

// ttk::combobox
pub const combobox_get_current = Call(.{ .name = "combobox_get_current", .old = &.{"combobox_current"}, .head = &.{ "$w", "current" }, .Result = i64, .doc = "The index of the value of a combobox in its values, or -1 (current)." });
pub const combobox_set_current = Call(.{ .name = "combobox_set_current", .head = &.{ "$w", "current" }, .Options = t.IndexArg, .positional = 1, .doc = "Sets the value of a combobox to the value at an index of its values (current)." });

// ttk::progressbar
pub const progressbar_start = Call(.{ .name = "progressbar_start", .head = &.{ "$w", "start" }, .Options = t.Interval, .positional = 1, .doc = "Starts the motion of a progressbar, one step each interval milliseconds (start)." });
pub const progressbar_stop = Call(.{ .name = "progressbar_stop", .head = &.{ "$w", "stop" }, .doc = "Stops the motion of a progressbar (stop)." });
pub const progressbar_step = Call(.{ .name = "progressbar_step", .head = &.{ "$w", "step" }, .Options = t.Amount, .positional = 1, .doc = "Adds amount to the value of a progressbar (step)." });

// panedwindow
pub const panedwindow_add = Call(.{ .name = "panedwindow_add", .old = &.{"pane_add"}, .head = &.{ "$w", "add" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Options = t.PaneAdd, .positional = 1, .doc = "Adds a child widget as a pane of a panedwindow, with the options of the pane: -stretch and the others on a panedwindow, -weight on a ttk::panedwindow (add)." });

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
pub const draw_render = Call(.{ .name = "draw_render", .head = &.{ "ztk::draw", "render" }, .Options = t.DrawRender, .positional = 4, .target = .ui, .doc = "Draws a picture with the CPU renderer into a photo of a size in units, with a scale of 1, 2, or 3 pixels for each unit (ztk::draw render)." });
pub const draw_pdf = Call(.{ .name = "draw_pdf", .head = &.{ "ztk::draw", "pdf" }, .Options = t.DrawPage, .positional = 3, .Result = []const u8, .target = .ui, .doc = "The bytes of a PDF file of one page of a size in units with a picture (ztk::draw pdf)." });
pub const draw_svg = Call(.{ .name = "draw_svg", .head = &.{ "ztk::draw", "svg" }, .Options = t.DrawPage, .positional = 3, .Result = []const u8, .target = .ui, .doc = "An SVG document of a size in units with a picture (ztk::draw svg)." });

// ztk::webview: the bridge of the page and the engine
pub const webview_call = Call(.{ .name = "webview_call", .head = &.{ "$w", "call", "-command" }, .Options = t.WebviewCall, .positional = 2, .once = true, .doc = "Calls a function of the page of a web view, such as app.update, and gives its result to the command (call)." });
pub const webview_bind = Call(.{ .name = "webview_bind", .head = &.{ "$w", "bind" }, .Options = t.WebviewBind, .positional = 2, .doc = "Sets the command that ztk.call of the page runs for a name, with the last argument of the call (bind)." });
pub const webview_on = Call(.{ .name = "webview_on", .head = &.{ "$w", "on" }, .Options = t.WebviewOn, .positional = 2, .doc = "Sets the command that ztk.emit of the page runs for an event, with its data (on)." });
pub const webview_engine = Call(.{ .name = "webview_engine", .head = &.{ "$w", "engine" }, .Result = []const u8, .doc = "The name and the version of the web view, such as webkitgtk 2.54.1, or none for the placeholder (engine)." });

pub const widget_set_state = Call(.{ .name = "widget_set_state", .old = &.{"ttk_state"}, .head = &.{ "$w", "state" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::toggleswitch", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Options = t.StateSpec, .positional = 1, .Result = []const u8, .doc = "Changes the state flags of a ttk widget, such as disabled or !pressed, and gives the old flags (state)." });
pub const widget_get_state = Call(.{ .name = "widget_get_state", .old = &.{"ttk_states"}, .head = &.{ "$w", "state" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::toggleswitch", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Result = []const u8, .doc = "The state flags of a ttk widget that are on (state)." });
pub const widget_instate = Call(.{ .name = "widget_instate", .old = &.{"ttk_instate"}, .head = &.{ "$w", "instate" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::toggleswitch", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "ttk::treeview" }, .Options = t.StateSpec, .positional = 1, .Result = bool, .doc = "True when the state of a ttk widget matches the state spec (instate)." });
pub const widget_identify = Call(.{ .name = "widget_identify", .old = &.{"identify"}, .head = &.{ "$w", "identify" }, .on = &.{ "ttk::button", "ttk::checkbutton", "ttk::toggleswitch", "ttk::combobox", "ttk::entry", "ttk::frame", "ttk::label", "ttk::labelframe", "ttk::menubutton", "ttk::notebook", "ttk::panedwindow", "ttk::progressbar", "ttk::radiobutton", "ttk::scale", "ttk::scrollbar", "ttk::separator", "ttk::sizegrip", "ttk::spinbox", "scale", "scrollbar", "spinbox", "panedwindow" }, .Options = t.Xy, .positional = 2, .Result = []const u8, .doc = "The name of the element at the point x y of the widget, or an empty text (identify)." });
pub const button_invoke = Call(.{ .name = "button_invoke", .head = &.{ "$w", "invoke" }, .on = &.{ "button", "checkbutton", "radiobutton", "ttk::button", "ttk::checkbutton", "ttk::radiobutton" }, .Result = []const u8, .doc = "Runs the command of a button, as a click does, and gives its result (invoke)." });
pub const button_flash = Call(.{ .name = "button_flash", .head = &.{ "$w", "flash" }, .on = &.{ "button", "checkbutton", "radiobutton" }, .doc = "Shows the button in its active colors and its normal colors, a few times (flash)." });
pub const button_select = Call(.{ .name = "button_select", .head = &.{ "$w", "select" }, .on = &.{ "checkbutton", "radiobutton" }, .doc = "Selects a checkbutton or a radiobutton: it sets the variable to the on value (select)." });
pub const button_deselect = Call(.{ .name = "button_deselect", .head = &.{ "$w", "deselect" }, .on = &.{ "checkbutton", "radiobutton" }, .doc = "Clears the selection of a checkbutton or a radiobutton (deselect)." });
pub const toggleswitch_set_state = Call(.{ .name = "toggleswitch_set_state", .head = &.{ "$w", "switchstate" }, .on = &.{"ttk::toggleswitch"}, .Options = t.Flag, .positional = 1, .Result = []const u8, .doc = "Sets the switch state of a toggleswitch, on or off, and gives the result of its command when the state changed (switchstate)." });
pub const toggleswitch_get_state = Call(.{ .name = "toggleswitch_get_state", .head = &.{ "$w", "switchstate" }, .on = &.{"ttk::toggleswitch"}, .Result = bool, .doc = "True when a toggleswitch is on (switchstate)." });
pub const toggleswitch_toggle = Call(.{ .name = "toggleswitch_toggle", .head = &.{ "$w", "toggle" }, .on = &.{"ttk::toggleswitch"}, .Result = []const u8, .doc = "Turns a toggleswitch on or off, and gives the result of its command (toggle)." });
pub const checkbutton_toggle = Call(.{ .name = "checkbutton_toggle", .head = &.{ "$w", "toggle" }, .doc = "Selects a checkbutton when it is clear, and clears it when it is selected (toggle)." });
pub const entry_bbox = Call(.{ .name = "entry_bbox", .head = &.{ "$w", "bbox" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The box of the character at the index, as a list x y width height (bbox)." });
pub const entry_index = Call(.{ .name = "entry_index", .head = &.{ "$w", "index" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The number of the character at the index, such as end or insert (index)." });
pub const entry_xview = Call(.{ .name = "entry_xview", .head = &.{ "$w", "xview" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = []const u8, .doc = "The first and the last fraction of the text that the field shows (xview)." });
pub const entry_xview_moveto = Call(.{ .name = "entry_xview_moveto", .head = &.{ "$w", "xview", "moveto" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the text of the field so that fraction of its width is at the left of the view (xview moveto)." });
pub const entry_xview_scroll = Call(.{ .name = "entry_xview_scroll", .head = &.{ "$w", "xview", "scroll" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the text of the field by number units or pages, left when negative (xview scroll)." });
pub const entry_validate = Call(.{ .name = "entry_validate", .head = &.{ "$w", "validate" }, .on = &.{ "entry", "spinbox", "ttk::entry", "ttk::combobox", "ttk::spinbox" }, .Result = bool, .doc = "Runs the validation command of the field, and gives its result (validate)." });
pub const entry_scan_mark = Call(.{ .name = "entry_scan_mark", .head = &.{ "$w", "scan", "mark" }, .on = &.{ "entry", "spinbox" }, .Options = t.ScanX, .positional = 1, .doc = "Marks the x of the pointer for a later scan dragto (scan mark)." });
pub const entry_scan_dragto = Call(.{ .name = "entry_scan_dragto", .head = &.{ "$w", "scan", "dragto" }, .on = &.{ "entry", "spinbox" }, .Options = t.ScanX, .positional = 1, .doc = "Scrolls the text by ten times the distance from the mark of scan mark (scan dragto)." });
pub const entry_set_text = Call(.{ .name = "entry_set_text", .old = &.{"field_set_text"}, .head = &.{ "$w", "set" }, .on = &.{ "spinbox", "ttk::combobox", "ttk::spinbox" }, .Options = t.TextArg, .positional = 1, .doc = "Sets the text of a combobox or a spinbox (set)." });
pub const spinbox_invoke = Call(.{ .name = "spinbox_invoke", .head = &.{ "$w", "invoke" }, .Options = t.Element, .positional = 1, .doc = "Runs the action of an arrow of a spinbox, buttonup or buttondown, as a click does (invoke)." });
pub const scale_get = Call(.{ .name = "scale_get", .head = &.{ "$w", "get" }, .on = &.{ "scale", "ttk::scale" }, .Result = f64, .doc = "The value of a scale (get)." });
pub const scale_set_value = Call(.{ .name = "scale_set_value", .head = &.{ "$w", "set" }, .on = &.{ "scale", "ttk::scale" }, .Options = t.ScaleValue, .positional = 1, .doc = "Sets the value of a scale (set)." });
pub const scale_coords = Call(.{ .name = "scale_coords", .head = &.{ "$w", "coords" }, .on = &.{ "scale", "ttk::scale" }, .Result = []const u8, .doc = "The point of the slider for the value of the scale, as a list x y (coords)." });
pub const scrollbar_set_view = Call(.{ .name = "scrollbar_set_view", .head = &.{ "$w", "set" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Fractions, .positional = 2, .doc = "Sets the first and the last fraction of the view that the scrollbar shows (set)." });
pub const scrollbar_get = Call(.{ .name = "scrollbar_get", .head = &.{ "$w", "get" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Result = []const u8, .doc = "The first and the last fraction of the view that the scrollbar shows (get)." });
pub const scrollbar_delta = Call(.{ .name = "scrollbar_delta", .head = &.{ "$w", "delta" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Delta, .positional = 2, .Result = f64, .doc = "The change of the fraction of the scrollbar for a move of the slider by dx dy pixels (delta)." });
pub const scrollbar_fraction = Call(.{ .name = "scrollbar_fraction", .head = &.{ "$w", "fraction" }, .on = &.{ "scrollbar", "ttk::scrollbar" }, .Options = t.Xy, .positional = 2, .Result = f64, .doc = "The fraction of the trough at the point x y, from 0 to 1 (fraction)." });
pub const scrollbar_activate = Call(.{ .name = "scrollbar_activate", .head = &.{ "$w", "activate" }, .Options = t.Element, .positional = 1, .doc = "Shows an element of a scrollbar in its active colors, such as arrow1 or slider (activate)." });
pub const notebook_get_tab = Call(.{ .name = "notebook_get_tab", .old = &.{"notebook_tab"}, .head = &.{ "$w", "tab" }, .Options = t.Tab, .positional = 1, .Result = []const u8, .doc = "The options of a tab and their values, as a list (tab)." });
pub const notebook_tabs = Call(.{ .name = "notebook_tabs", .head = &.{ "$w", "tabs" }, .Result = []const u8, .doc = "The child widgets of the pages, in the order of their tabs (tabs)." });
pub const ttk_panedwindow_insert = Call(.{ .name = "ttk_panedwindow_insert", .old = &.{"pane_insert"}, .head = &.{ "$w", "insert" }, .on = &.{"ttk::panedwindow"}, .Options = t.PaneInsert, .positional = 2, .doc = "Puts a child widget as a pane of a ttk panedwindow at a position (insert)." });
pub const panedwindow_forget = Call(.{ .name = "panedwindow_forget", .old = &.{"pane_forget"}, .head = &.{ "$w", "forget" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Options = t.Pane, .positional = 1, .doc = "Removes a pane from a panedwindow (forget)." });
pub const ttk_panedwindow_get_pane = Call(.{ .name = "ttk_panedwindow_get_pane", .old = &.{"pane_options"}, .head = &.{ "$w", "pane" }, .on = &.{"ttk::panedwindow"}, .Options = t.Pane, .positional = 1, .Result = []const u8, .doc = "The options of a pane of a ttk panedwindow and their values, as a list (pane)." });
pub const panedwindow_panes = Call(.{ .name = "panedwindow_panes", .old = &.{"pane_list"}, .head = &.{ "$w", "panes" }, .on = &.{ "panedwindow", "ttk::panedwindow" }, .Result = []const u8, .doc = "The child widgets of the panes, in order (panes)." });
pub const ttk_panedwindow_get_sashpos = Call(.{ .name = "ttk_panedwindow_get_sashpos", .old = &.{"pane_sashpos"}, .head = &.{ "$w", "sashpos" }, .on = &.{"ttk::panedwindow"}, .Options = t.SashIndex, .positional = 1, .Result = i64, .doc = "The position of a sash of a ttk panedwindow, in pixels (sashpos)." });
pub const ttk_panedwindow_set_sashpos = Call(.{ .name = "ttk_panedwindow_set_sashpos", .old = &.{"pane_set_sashpos"}, .head = &.{ "$w", "sashpos" }, .on = &.{"ttk::panedwindow"}, .Options = t.SashPos, .positional = 2, .Result = i64, .doc = "Moves a sash of a ttk panedwindow, and gives its new position (sashpos)." });
pub const treeview_get_item = Call(.{ .name = "treeview_get_item", .old = &.{"treeview_item"}, .head = &.{ "$w", "item" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The options of an item and their values, as a list (item)." });
pub const treeview_set_item = Call(.{ .name = "treeview_set_item", .head = &.{ "$w", "item" }, .Options = t.ItemOption, .positional = 3, .doc = "Sets an option of an item, such as -text or -open (item)." });
pub const treeview_parent = Call(.{ .name = "treeview_parent", .head = &.{ "$w", "parent" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The parent of an item, or an empty text for the top (parent)." });
pub const treeview_next = Call(.{ .name = "treeview_next", .head = &.{ "$w", "next" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The next sibling of an item, or an empty text (next)." });
pub const treeview_prev = Call(.{ .name = "treeview_prev", .head = &.{ "$w", "prev" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The previous sibling of an item, or an empty text (prev)." });
pub const treeview_index = Call(.{ .name = "treeview_index", .head = &.{ "$w", "index" }, .Options = t.Item, .positional = 1, .Result = i64, .doc = "The index of an item among its siblings (index)." });
pub const treeview_exists = Call(.{ .name = "treeview_exists", .head = &.{ "$w", "exists" }, .Options = t.Item, .positional = 1, .Result = bool, .doc = "True when the item is in the tree (exists)." });
pub const treeview_move = Call(.{ .name = "treeview_move", .head = &.{ "$w", "move" }, .Options = t.TreeMove, .positional = 3, .doc = "Moves an item to a parent at an index (move)." });
pub const treeview_detach = Call(.{ .name = "treeview_detach", .head = &.{ "$w", "detach" }, .Options = t.Item, .positional = 1, .doc = "Takes the items of a Tcl list out of the tree. They stay, and move puts them back (detach)." });
pub const treeview_cellselection = Call(.{ .name = "treeview_cellselection", .head = &.{ "$w", "cellselection" }, .Result = []const u8, .doc = "The selected cells of a treeview, as a Tcl list of item and column pairs (cellselection)." });
pub const treeview_cellfocus = Call(.{ .name = "treeview_cellfocus", .head = &.{ "$w", "cellfocus" }, .Result = []const u8, .doc = "The cell of a treeview with the focus, as an item and a column, or an empty text (cellfocus)." });
pub const treeview_search = Call(.{ .name = "treeview_search", .head = &.{ "$w", "search" }, .Options = t.TreeSearch, .positional = 2, .Result = []const u8, .doc = "The items under a parent whose values match a pattern, as a Tcl list (search)." });
pub const treeview_sort = Call(.{ .name = "treeview_sort", .head = &.{ "$w", "sort" }, .Options = t.TreeParent, .positional = 1, .doc = "Sorts the children of a parent item of a treeview (sort)." });
pub const treeview_after = Call(.{ .name = "treeview_after", .head = &.{ "$w", "after" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The item after an item in the order of the display of a treeview, or an empty text (after)." });
pub const treeview_before = Call(.{ .name = "treeview_before", .head = &.{ "$w", "before" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The item before an item in the order of the display of a treeview, or an empty text (before)." });
pub const treeview_range = Call(.{ .name = "treeview_range", .head = &.{ "$w", "range" }, .Options = t.Range, .positional = 2, .Result = []const u8, .doc = "The items from first to last in the order of the display of a treeview, as a Tcl list (range)." });
pub const treeview_size = Call(.{ .name = "treeview_size", .head = &.{ "$w", "size" }, .Options = t.Item, .positional = 1, .Result = i64, .doc = "The count of the children of an item of a treeview (size)." });
pub const treeview_visible = Call(.{ .name = "treeview_visible", .head = &.{ "$w", "visible" }, .Options = t.Item, .positional = 1, .Result = bool, .doc = "True when an item of a treeview has a row in the display (visible)." });
pub const treeview_depth = Call(.{ .name = "treeview_depth", .head = &.{ "$w", "depth" }, .Options = t.Item, .positional = 1, .Result = i64, .doc = "The count of the parents of an item of a treeview (depth)." });
pub const treeview_haschildren = Call(.{ .name = "treeview_haschildren", .head = &.{ "$w", "haschildren" }, .Options = t.Item, .positional = 1, .Result = bool, .doc = "True when an item of a treeview has children (haschildren)." });
pub const treeview_detached = Call(.{ .name = "treeview_detached", .head = &.{ "$w", "detached" }, .Result = []const u8, .doc = "The detached items of a treeview, as a Tcl list (detached)." });
pub const treeview_identifier = Call(.{ .name = "treeview_identifier", .head = &.{ "$w", "identifier" }, .Options = t.ItemIndex, .positional = 2, .Result = []const u8, .doc = "The id of the item at an index among the children of an item of a treeview (identifier)." });
pub const treeview_expand = Call(.{ .name = "treeview_expand", .head = &.{ "$w", "expand" }, .Options = t.TreeItems, .positional = 1, .doc = "Opens the items of a Tcl list of a treeview (expand)." });
pub const treeview_collapse = Call(.{ .name = "treeview_collapse", .head = &.{ "$w", "collapse" }, .Options = t.TreeItems, .positional = 1, .doc = "Closes the items of a Tcl list of a treeview (collapse)." });
pub const treeview_hide = Call(.{ .name = "treeview_hide", .head = &.{ "$w", "hide" }, .Options = t.TreeItems, .positional = 1, .doc = "Hides the items of a Tcl list of a treeview (hide)." });
pub const treeview_unhide = Call(.{ .name = "treeview_unhide", .head = &.{ "$w", "unhide" }, .Options = t.TreeItems, .positional = 1, .doc = "Shows the hidden items of a Tcl list of a treeview again (unhide)." });
pub const treeview_current = Call(.{ .name = "treeview_current", .head = &.{ "$w", "current" }, .Result = []const u8, .doc = "The item and the column of a treeview under the pointer (current)." });
pub const canvas_layer_create = Call(.{ .name = "canvas_layer_create", .head = &.{ "$w", "layer", "create" }, .Options = t.Name, .positional = 1, .doc = "Makes a named layer of a canvas, with its own order, visibility, and lock (layer create)." });
pub const text_locale = Call(.{ .name = "text_locale", .head = &.{ "$w", "locale" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The locale of the text at an index of a text widget (locale)." });
pub const image_transparency_get = Call(.{ .name = "image_transparency_get", .head = &.{ "$1", "transparency", "get" }, .Options = t.ImagePixel, .positional = 3, .Result = bool, .target = .ui, .doc = "True when the pixel at x y of a photo is transparent (IMAGENAME transparency get)." });
pub const image_redither = Call(.{ .name = "image_redither", .head = &.{ "$1", "redither" }, .Options = t.Name, .positional = 1, .target = .ui, .doc = "Dithers a photo again. It does nothing in ztk (IMAGENAME redither)." });
pub const tk_documents = Call(.{ .name = "tk_documents", .head = &.{ "tk", "documents" }, .Result = []const u8, .target = .ui, .doc = "The documents folder of the user (tk documents)." });
pub const canvas_rulers = Call(.{ .name = "canvas_rulers", .head = &.{ "ztk::canvas", "rulers", "$w" }, .doc = "Shows rulers at the top and at the left of a canvas (ztk::canvas rulers)." });
pub const canvas_drag = Call(.{ .name = "canvas_drag", .head = &.{ "ztk::canvas", "drag", "$w" }, .Options = t.Item, .positional = 1, .doc = "Lets the mouse drag the items of a tag or an id of a canvas (ztk::canvas drag)." });
pub const treeview_get_focus = Call(.{ .name = "treeview_get_focus", .old = &.{"treeview_focus"}, .head = &.{ "$w", "focus" }, .Result = []const u8, .doc = "The item with the focus of the tree, or an empty text (focus)." });
pub const treeview_set_focus = Call(.{ .name = "treeview_set_focus", .head = &.{ "$w", "focus" }, .Options = t.Item, .positional = 1, .doc = "Gives the focus of the tree to an item (focus)." });
pub const treeview_bbox = Call(.{ .name = "treeview_bbox", .head = &.{ "$w", "bbox" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The box of an item that the tree shows, as a list x y width height (bbox)." });
pub const treeview_identify = Call(.{ .name = "treeview_identify", .head = &.{ "$w", "identify" }, .Options = t.Identify, .positional = 3, .Result = []const u8, .doc = "The region, the item, the column, the row, or the element at the point x y (identify)." });
pub const treeview_get_column = Call(.{ .name = "treeview_get_column", .old = &.{"treeview_column"}, .head = &.{ "$w", "column" }, .Options = t.Column, .positional = 1, .Result = []const u8, .doc = "The options of a column and their values, as a list (column)." });
pub const treeview_set_column = Call(.{ .name = "treeview_set_column", .head = &.{ "$w", "column" }, .Options = t.ColumnOption, .positional = 3, .doc = "Sets an option of a column, such as -width (column)." });
pub const treeview_get_heading = Call(.{ .name = "treeview_get_heading", .old = &.{"treeview_heading"}, .head = &.{ "$w", "heading" }, .Options = t.Column, .positional = 1, .Result = []const u8, .doc = "The options of the heading of a column and their values, as a list (heading)." });
pub const treeview_set_heading = Call(.{ .name = "treeview_set_heading", .head = &.{ "$w", "heading" }, .Options = t.ColumnOption, .positional = 3, .doc = "Sets an option of the heading of a column, such as -text (heading)." });
pub const treeview_tag_add = Call(.{ .name = "treeview_tag_add", .head = &.{ "$w", "tag", "add" }, .Options = t.TagItems, .positional = 2, .doc = "Adds a tag to the items of a Tcl list (tag add)." });
pub const treeview_drag = Call(.{ .name = "treeview_drag", .head = &.{ "$w", "drag" }, .Options = t.Drag, .positional = 2, .doc = "Moves a column to the x of the pointer, as a drag of its heading does (drag)." });
pub const treeview_drop = Call(.{ .name = "treeview_drop", .head = &.{ "$w", "drop" }, .doc = "Ends the drag of a column (drop)." });
pub const treeview_xview = Call(.{ .name = "treeview_xview", .head = &.{ "$w", "xview" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the tree shows (xview)." });
pub const treeview_yview = Call(.{ .name = "treeview_yview", .head = &.{ "$w", "yview" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the tree shows (yview)." });
pub const treeview_xview_moveto = Call(.{ .name = "treeview_xview_moveto", .head = &.{ "$w", "xview", "moveto" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the tree so that fraction of its width is at the left of the view (xview moveto)." });
pub const treeview_xview_scroll = Call(.{ .name = "treeview_xview_scroll", .head = &.{ "$w", "xview", "scroll" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the tree by number units or pages, left when negative (xview scroll)." });
pub const treeview_yview_moveto = Call(.{ .name = "treeview_yview_moveto", .head = &.{ "$w", "yview", "moveto" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the tree so that fraction of its height is at the top of the view (yview moveto)." });
pub const treeview_yview_scroll = Call(.{ .name = "treeview_yview_scroll", .head = &.{ "$w", "yview", "scroll" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the tree by number units or pages, up when negative (yview scroll)." });
pub const ttk_style_get_map = Call(.{ .name = "ttk_style_get_map", .old = &.{"ttk_style_map"}, .head = &.{ "ttk::style", "map" }, .Options = t.Style, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The values of the options of a style for each state, as a list (ttk::style map)." });
pub const ttk_style_set_map = Call(.{ .name = "ttk_style_set_map", .head = &.{ "ttk::style", "map" }, .Options = t.TtkConfigure, .positional = 3, .target = .ui, .doc = "Sets the values of an option of a style for each state, such as TButton, -background, and {active #1d4ed8} (ttk::style map)." });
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
pub const canvas_get_focus = Call(.{ .name = "canvas_get_focus", .old = &.{"canvas_focus"}, .head = &.{ "$w", "focus" }, .Result = []const u8, .doc = "The item with the keyboard focus of the canvas, or an empty text (focus)." });
pub const canvas_set_focus = Call(.{ .name = "canvas_set_focus", .head = &.{ "$w", "focus" }, .Options = t.Item, .positional = 1, .doc = "Gives the keyboard focus of the canvas to an item (focus)." });
pub const canvas_gettags = Call(.{ .name = "canvas_gettags", .head = &.{ "$w", "gettags" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The tags of the first item, as a list (gettags)." });
pub const canvas_set_cursor = Call(.{ .name = "canvas_set_cursor", .old = &.{"canvas_icursor"}, .head = &.{ "$w", "icursor" }, .Options = t.ItemIndex, .positional = 2, .doc = "Puts the insertion cursor of a text item before the character at the index (icursor)." });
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
pub const canvas_clear_selection = Call(.{ .name = "canvas_clear_selection", .old = &.{"canvas_select_clear"}, .head = &.{ "$w", "select", "clear" }, .doc = "Clears the text selection of the canvas (select clear)." });
pub const canvas_type = Call(.{ .name = "canvas_type", .head = &.{ "$w", "type" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The kind of the first item, such as rectangle (type)." });
pub const canvas_image = Call(.{ .name = "canvas_image", .head = &.{ "$w", "image" }, .Options = t.Name, .positional = 1, .doc = "Copies the picture of the canvas into a photo image (image)." });
pub const canvas_path_data = Call(.{ .name = "canvas_path_data", .head = &.{ "$w", "path", "data" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The SVG path data of an item (path data)." });
pub const canvas_paint_create = Call(.{ .name = "canvas_paint_create", .head = &.{ "$w", "paint", "create" }, .Options = t.Name, .positional = 1, .Result = []const u8, .doc = "Makes a named paint of the canvas (paint create)." });
pub const canvas_transform = Call(.{ .name = "canvas_transform", .head = &.{ "$w", "transform" }, .Options = t.Item, .positional = 1, .Result = []const u8, .doc = "The transform of an item, as a list of six numbers (transform)." });
pub const canvas_view_zoom = Call(.{ .name = "canvas_view_zoom", .head = &.{ "$w", "view", "zoom" }, .Result = []const u8, .doc = "The zoom factor of the view of the canvas (view zoom)." });
pub const canvas_postscript = Call(.{ .name = "canvas_postscript", .head = &.{ "$w", "postscript" }, .Result = []const u8, .doc = "The PostScript of the items that the canvas shows (postscript)." });
pub const canvas_xview = Call(.{ .name = "canvas_xview", .head = &.{ "$w", "xview" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the canvas shows (xview)." });
pub const canvas_yview = Call(.{ .name = "canvas_yview", .head = &.{ "$w", "yview" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the canvas shows (yview)." });
pub const canvas_xview_moveto = Call(.{ .name = "canvas_xview_moveto", .head = &.{ "$w", "xview", "moveto" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the canvas so that fraction of its width is at the left of the view (xview moveto)." });
pub const canvas_xview_scroll = Call(.{ .name = "canvas_xview_scroll", .head = &.{ "$w", "xview", "scroll" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the canvas by number units or pages, left when negative (xview scroll)." });
pub const canvas_yview_moveto = Call(.{ .name = "canvas_yview_moveto", .head = &.{ "$w", "yview", "moveto" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the canvas so that fraction of its height is at the top of the view (yview moveto)." });
pub const canvas_yview_scroll = Call(.{ .name = "canvas_yview_scroll", .head = &.{ "$w", "yview", "scroll" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the canvas by number units or pages, up when negative (yview scroll)." });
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
pub const text_get_image = Call(.{ .name = "text_get_image", .old = &.{"text_image_cget"}, .head = &.{ "$w", "image", "cget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the embedded image at the index (image cget)." });
pub const text_index = Call(.{ .name = "text_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The index in the form line.char, such as 1.0 (index)." });
pub const text_insert = Call(.{ .name = "text_insert", .head = &.{ "$w", "insert" }, .on = &.{ "text", "listbox" }, .Options = t.InsertText, .positional = 2, .doc = "Inserts text or an item at the index (insert)." });
pub const text_get_mark_gravity = Call(.{ .name = "text_get_mark_gravity", .head = &.{ "$w", "mark", "gravity" }, .Options = t.Mark, .positional = 1, .Result = []const u8, .doc = "The side of a mark: left or right (mark gravity)." });
pub const text_set_mark_gravity = Call(.{ .name = "text_set_mark_gravity", .head = &.{ "$w", "mark", "gravity" }, .Options = t.MarkGravity, .positional = 2, .doc = "Sets the side of a mark, left or right: the side of the text that the mark keeps when text goes in at it (mark gravity)." });
pub const text_mark_set = Call(.{ .name = "text_mark_set", .head = &.{ "$w", "mark", "set" }, .Options = t.MarkSet, .positional = 2, .doc = "Puts a mark at the index (mark set)." });
pub const text_peer_create = Call(.{ .name = "text_peer_create", .head = &.{ "$w", "peer", "create" }, .Options = t.PathArg, .positional = 1, .doc = "Makes a peer text widget at the path, with the same text (peer create)." });
pub const text_pendingsync = Call(.{ .name = "text_pendingsync", .head = &.{ "$w", "pendingsync" }, .Result = bool, .doc = "True when the line metrics are not up to date (pendingsync)." });
pub const text_replace = Call(.{ .name = "text_replace", .head = &.{ "$w", "replace" }, .Options = t.Replace, .positional = 3, .doc = "Replaces the characters from first to last with the text (replace)." });
pub const text_scan_mark = Call(.{ .name = "text_scan_mark", .head = &.{ "$w", "scan", "mark" }, .on = &.{ "text", "listbox" }, .Options = t.Xy, .positional = 2, .doc = "Marks the point of the pointer for a later scan dragto (scan mark)." });
pub const text_search = Call(.{ .name = "text_search", .head = &.{ "$w", "search" }, .Options = t.Search, .positional = 2, .Result = []const u8, .doc = "The index of the first match of the pattern after the index, or an empty text (search)." });
pub const text_see = Call(.{ .name = "text_see", .head = &.{ "$w", "see" }, .on = &.{ "text", "listbox" }, .Options = t.IndexArg, .positional = 1, .doc = "Scrolls the widget so that the index is in view (see)." });
pub const text_sync = Call(.{ .name = "text_sync", .head = &.{ "$w", "sync" }, .doc = "Brings the line metrics up to date (sync)." });
pub const text_set_tag = Call(.{ .name = "text_set_tag", .head = &.{ "$w", "tag", "configure" }, .Options = t.TextTag, .positional = 1, .doc = "Sets the options of a tag of a text widget, such as the font and the color of its text (tag configure)." });
pub const text_insert_tagged = Call(.{ .name = "text_insert_tagged", .head = &.{ "$w", "insert" }, .Options = t.TaggedText, .positional = 3, .doc = "Inserts text at the index with the tags, a Tcl list (insert)." });
pub const text_tag_bind = Call(.{ .name = "text_tag_bind", .head = &.{ "$w", "tag", "bind" }, .Options = t.TagBind, .positional = 3, .doc = "Calls command on each event of the sequence on the text of the tag (tag bind)." });
pub const text_tag_add = Call(.{ .name = "text_tag_add", .head = &.{ "$w", "tag", "add" }, .Options = t.TagRange, .positional = 3, .doc = "Adds a tag to the characters from first to last (tag add)." });
pub const text_get_window = Call(.{ .name = "text_get_window", .old = &.{"text_window_cget"}, .head = &.{ "$w", "window", "cget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the embedded window at the index (window cget)." });
pub const text_xview = Call(.{ .name = "text_xview", .head = &.{ "$w", "xview" }, .on = &.{ "text", "listbox" }, .Result = []const u8, .doc = "The first and the last fraction of the width that the widget shows (xview)." });
pub const text_yview = Call(.{ .name = "text_yview", .head = &.{ "$w", "yview" }, .on = &.{ "text", "listbox" }, .Result = []const u8, .doc = "The first and the last fraction of the height that the widget shows (yview)." });
pub const text_xview_moveto = Call(.{ .name = "text_xview_moveto", .head = &.{ "$w", "xview", "moveto" }, .on = &.{ "text", "listbox" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the widget so that fraction of its width is at the left of the view (xview moveto)." });
pub const text_xview_scroll = Call(.{ .name = "text_xview_scroll", .head = &.{ "$w", "xview", "scroll" }, .on = &.{ "text", "listbox" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the widget by number units or pages, left when negative (xview scroll)." });
pub const text_yview_moveto = Call(.{ .name = "text_yview_moveto", .head = &.{ "$w", "yview", "moveto" }, .on = &.{ "text", "listbox" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the widget so that fraction of its height is at the top of the view (yview moveto)." });
pub const text_yview_scroll = Call(.{ .name = "text_yview_scroll", .head = &.{ "$w", "yview", "scroll" }, .on = &.{ "text", "listbox" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the widget by number units or pages, up when negative (yview scroll)." });
pub const listbox_activate = Call(.{ .name = "listbox_activate", .head = &.{ "$w", "activate" }, .on = &.{ "listbox", "menu" }, .Options = t.IndexArg, .positional = 1, .doc = "Makes the item or the entry at the index the active one (activate)." });
pub const listbox_get_selection = Call(.{ .name = "listbox_get_selection", .old = &.{"listbox_curselection"}, .head = &.{ "$w", "curselection" }, .Result = []const u8, .doc = "The indexes of the selected items, as a list (curselection)." });
pub const listbox_index = Call(.{ .name = "listbox_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The number of the item at the index, such as end or active (index)." });
pub const listbox_get_item = Call(.{ .name = "listbox_get_item", .old = &.{"listbox_itemcget"}, .head = &.{ "$w", "itemcget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the item at the index (itemcget)." });
pub const listbox_set_item = Call(.{ .name = "listbox_set_item", .old = &.{"listbox_itemconfigure"}, .head = &.{ "$w", "itemconfigure" }, .Options = t.IndexOptionValue, .positional = 3, .doc = "Sets an option of the item at the index, such as -background (itemconfigure)." });
pub const listbox_nearest = Call(.{ .name = "listbox_nearest", .head = &.{ "$w", "nearest" }, .Options = t.YArg, .positional = 1, .Result = i64, .doc = "The index of the item nearest to the y of the window (nearest)." });
pub const listbox_set_selection = Call(.{ .name = "listbox_set_selection", .old = &.{"listbox_selection_set"}, .head = &.{ "$w", "selection", "set" }, .Options = t.Range, .positional = 2, .doc = "Selects the items from first to last (selection set)." });
pub const listbox_size = Call(.{ .name = "listbox_size", .head = &.{ "$w", "size" }, .Result = i64, .doc = "The count of the items (size)." });
pub const listbox_insert = Call(.{ .name = "listbox_insert", .head = &.{ "$w", "insert" }, .Options = t.InsertText, .positional = 2, .doc = "Inserts an item before the item at the index, or at the end with end (insert)." });
pub const listbox_delete = Call(.{ .name = "listbox_delete", .head = &.{ "$w", "delete" }, .Options = t.Range, .positional = 2, .doc = "Deletes the items from first to last, both included (delete)." });
pub const listbox_get = Call(.{ .name = "listbox_get", .head = &.{ "$w", "get" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The text of the item at the index (get)." });
pub const listbox_yview = Call(.{ .name = "listbox_yview", .head = &.{ "$w", "yview" }, .Result = []const u8, .doc = "The first and the last fraction of the items that the listbox shows (yview)." });
pub const listbox_yview_moveto = Call(.{ .name = "listbox_yview_moveto", .head = &.{ "$w", "yview", "moveto" }, .Options = t.ViewMoveto, .positional = 1, .doc = "Scrolls the listbox so that fraction of its items is at the top of the view (yview moveto)." });
pub const listbox_yview_scroll = Call(.{ .name = "listbox_yview_scroll", .head = &.{ "$w", "yview", "scroll" }, .Options = t.ViewScroll, .positional = 2, .doc = "Scrolls the listbox by number items or pages, up when negative (yview scroll)." });
pub const menu_add = Call(.{ .name = "menu_add", .head = &.{ "$w", "add" }, .Options = t.MenuEntry, .positional = 1, .doc = "Adds an entry of a kind to the end of a menu, such as command or separator (add)." });
pub const menu_insert = Call(.{ .name = "menu_insert", .head = &.{ "$w", "insert" }, .Options = t.MenuInsert, .positional = 2, .doc = "Puts an entry of a kind in a menu at the index (insert)." });
pub const menu_clone = Call(.{ .name = "menu_clone", .head = &.{ "$w", "clone" }, .Options = t.PathArg, .positional = 1, .doc = "Makes a copy of the menu at the path (clone)." });
pub const menu_get_entry = Call(.{ .name = "menu_get_entry", .old = &.{"menu_entrycget"}, .head = &.{ "$w", "entrycget" }, .Options = t.IndexOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of the entry at the index (entrycget)." });
pub const menu_set_entry = Call(.{ .name = "menu_set_entry", .old = &.{"menu_entryconfigure"}, .head = &.{ "$w", "entryconfigure" }, .Options = t.IndexOptionValue, .positional = 3, .doc = "Sets an option of the entry at the index, such as -label (entryconfigure)." });
pub const menu_index = Call(.{ .name = "menu_index", .head = &.{ "$w", "index" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The number of the entry at the index, or none (index)." });
pub const menu_invoke = Call(.{ .name = "menu_invoke", .head = &.{ "$w", "invoke" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "Runs the action of the entry at the index, as a click does (invoke)." });
pub const menu_post = Call(.{ .name = "menu_post", .head = &.{ "$w", "post" }, .Options = t.Xy, .positional = 2, .doc = "Shows the menu at the point x y of the screen (post)." });
pub const menu_postcascade = Call(.{ .name = "menu_postcascade", .head = &.{ "$w", "postcascade" }, .Options = t.IndexArg, .positional = 1, .doc = "Shows the submenu of the cascade entry at the index (postcascade)." });
pub const menu_type = Call(.{ .name = "menu_type", .head = &.{ "$w", "type" }, .Options = t.IndexArg, .positional = 1, .Result = []const u8, .doc = "The kind of the entry at the index, such as command (type)." });
pub const menu_unpost = Call(.{ .name = "menu_unpost", .head = &.{ "$w", "unpost" }, .doc = "Hides the menu (unpost)." });
pub const menu_xposition = Call(.{ .name = "menu_xposition", .head = &.{ "$w", "xposition" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The x of the entry at the index in the menu, in pixels (xposition)." });
pub const menu_yposition = Call(.{ .name = "menu_yposition", .head = &.{ "$w", "yposition" }, .Options = t.IndexArg, .positional = 1, .Result = i64, .doc = "The y of the entry at the index in the menu, in pixels (yposition)." });
pub const panedwindow_get_pane = Call(.{ .name = "panedwindow_get_pane", .old = &.{"panedwindow_panecget"}, .head = &.{ "$w", "panecget" }, .Options = t.PaneOption, .positional = 2, .Result = []const u8, .doc = "The value of an option of a pane (panecget)." });
pub const panedwindow_set_pane = Call(.{ .name = "panedwindow_set_pane", .old = &.{"panedwindow_paneconfigure"}, .head = &.{ "$w", "paneconfigure" }, .Options = t.PaneSet, .positional = 3, .doc = "Sets an option of a pane, such as -minsize (paneconfigure)." });
pub const panedwindow_proxy_coord = Call(.{ .name = "panedwindow_proxy_coord", .head = &.{ "$w", "proxy", "coord" }, .Result = []const u8, .doc = "The point of the proxy of a sash, as a list x y (proxy coord)." });
pub const panedwindow_sash_coord = Call(.{ .name = "panedwindow_sash_coord", .head = &.{ "$w", "sash", "coord" }, .Options = t.SashIndex, .positional = 1, .Result = []const u8, .doc = "The point of a sash, as a list x y (sash coord)." });

pub const wm_set_aspect = Call(.{ .name = "wm_set_aspect", .head = &.{ "wm", "aspect", "$w" }, .f = wmF("aspect", t.Aspect, void), .Options = t.Aspect, .positional = 4, .doc = "Sets the limits of the aspect ratio of the window (wm aspect)." });
pub const wm_attributes = Call(.{ .name = "wm_attributes", .head = &.{ "wm", "attributes", "$w" }, .f = wmF("attributes", void, []const u8), .Result = []const u8, .doc = "The attributes of the window and their values, as a list (wm attributes)." });
pub const wm_client = Call(.{ .name = "wm_client", .head = &.{ "wm", "client", "$w" }, .f = wmF("client", void, []const u8), .Result = []const u8, .doc = "The name of the host of the window for the window manager (wm client)." });
pub const wm_colormapwindows = Call(.{ .name = "wm_colormapwindows", .head = &.{ "wm", "colormapwindows", "$w" }, .f = wmF("colormapwindows", void, []const u8), .Result = []const u8, .doc = "The windows with their own color maps, as a list (wm colormapwindows)." });
pub const wm_command = Call(.{ .name = "wm_command", .head = &.{ "wm", "command", "$w" }, .f = wmF("command", void, []const u8), .Result = []const u8, .doc = "The command that started the app, for the window manager (wm command)." });
pub const wm_set_focusmodel = Call(.{ .name = "wm_set_focusmodel", .head = &.{ "wm", "focusmodel", "$w" }, .f = wmF("focusmodel", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the focus model of the window: active or passive (wm focusmodel)." });
pub const wm_forget = Call(.{ .name = "wm_forget", .head = &.{ "wm", "forget", "$w" }, .f = wmF("forget", void, void), .doc = "Makes a toplevel window a widget in its parent again (wm forget)." });
pub const wm_frame = Call(.{ .name = "wm_frame", .head = &.{ "wm", "frame", "$w" }, .f = wmF("frame", void, []const u8), .Result = []const u8, .doc = "The id of the outer frame of the window (wm frame)." });
pub const wm_set_grid = Call(.{ .name = "wm_set_grid", .head = &.{ "wm", "grid", "$w" }, .f = wmF("grid", t.WmGrid, void), .Options = t.WmGrid, .positional = 4, .doc = "Makes the window resize in steps of a grid (wm grid)." });
pub const wm_set_group = Call(.{ .name = "wm_set_group", .head = &.{ "wm", "group", "$w" }, .f = wmF("group", t.Other, void), .Options = t.Other, .positional = 1, .doc = "Puts the window in the group of the leader window (wm group)." });
pub const wm_set_iconbitmap = Call(.{ .name = "wm_set_iconbitmap", .head = &.{ "wm", "iconbitmap", "$w" }, .f = wmF("iconbitmap", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the bitmap of the icon of the window (wm iconbitmap)." });
pub const wm_set_iconmask = Call(.{ .name = "wm_set_iconmask", .head = &.{ "wm", "iconmask", "$w" }, .f = wmF("iconmask", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the mask bitmap of the icon of the window (wm iconmask)." });
pub const wm_set_iconname = Call(.{ .name = "wm_set_iconname", .head = &.{ "wm", "iconname", "$w" }, .f = wmF("iconname", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the name of the icon of the window (wm iconname)." });
pub const wm_set_iconphoto = Call(.{ .name = "wm_set_iconphoto", .head = &.{ "wm", "iconphoto", "$w" }, .f = wmF("iconphoto", t.ImageName, void), .Options = t.ImageName, .positional = 1, .doc = "Sets a photo image as the icon of the window (wm iconphoto)." });
pub const wm_set_iconposition = Call(.{ .name = "wm_set_iconposition", .head = &.{ "wm", "iconposition", "$w" }, .f = wmF("iconposition", t.Xy, void), .Options = t.Xy, .positional = 2, .doc = "Sets the place of the icon of the window (wm iconposition)." });
pub const wm_set_iconwindow = Call(.{ .name = "wm_set_iconwindow", .head = &.{ "wm", "iconwindow", "$w" }, .f = wmF("iconwindow", t.Other, void), .Options = t.Other, .positional = 1, .doc = "Uses a window as the icon of the window (wm iconwindow)." });
pub const wm_manage = Call(.{ .name = "wm_manage", .head = &.{ "wm", "manage", "$w" }, .f = wmF("manage", void, void), .doc = "Makes a frame widget a toplevel window (wm manage)." });
pub const wm_set_maxsize = Call(.{ .name = "wm_set_maxsize", .head = &.{ "wm", "maxsize", "$w" }, .f = wmF("maxsize", t.Size, void), .Options = t.Size, .positional = 2, .doc = "Sets the largest size of the window (wm maxsize)." });
pub const wm_set_minsize = Call(.{ .name = "wm_set_minsize", .head = &.{ "wm", "minsize", "$w" }, .f = wmF("minsize", t.Size, void), .Options = t.Size, .positional = 2, .doc = "Sets the smallest size of the window (wm minsize)." });
pub const wm_set_overrideredirect = Call(.{ .name = "wm_set_overrideredirect", .head = &.{ "wm", "overrideredirect", "$w" }, .f = wmF("overrideredirect", t.Flag, void), .Options = t.Flag, .positional = 1, .doc = "Removes the frame of the window manager from the window, or puts it back (wm overrideredirect)." });
pub const wm_set_positionfrom = Call(.{ .name = "wm_set_positionfrom", .head = &.{ "wm", "positionfrom", "$w" }, .f = wmF("positionfrom", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the source of the place of the window: program or user (wm positionfrom)." });
pub const wm_set_protocol = Call(.{ .name = "wm_set_protocol", .head = &.{ "wm", "protocol", "$w" }, .Options = t.Protocol, .positional = 2, .doc = "Calls command for a protocol of the window manager, such as WM_DELETE_WINDOW (wm protocol)." });
pub const wm_set_resizable = Call(.{ .name = "wm_set_resizable", .head = &.{ "wm", "resizable", "$w" }, .f = wmF("resizable", t.Resizable, void), .Options = t.Resizable, .positional = 2, .doc = "Sets if the user can change the width and the height of the window (wm resizable)." });
pub const wm_set_sizefrom = Call(.{ .name = "wm_set_sizefrom", .head = &.{ "wm", "sizefrom", "$w" }, .f = wmF("sizefrom", t.Word, void), .Options = t.Word, .positional = 1, .doc = "Sets the source of the size of the window: program or user (wm sizefrom)." });
pub const wm_stackorder = Call(.{ .name = "wm_stackorder", .head = &.{ "wm", "stackorder", "$w" }, .f = wmF("stackorder", void, []const u8), .Result = []const u8, .doc = "The toplevel windows from the bottom to the top, as a list (wm stackorder)." });
pub const wm_set_transient = Call(.{ .name = "wm_set_transient", .head = &.{ "wm", "transient", "$w" }, .f = wmF("transient", t.Other, void), .Options = t.Other, .positional = 1, .doc = "Makes the window a transient window of a container window, such as a dialog (wm transient)." });
pub const winfo_atom = Call(.{ .name = "winfo_atom", .head = &.{ "winfo", "atom" }, .Options = t.Word, .positional = 1, .Result = i64, .target = .ui, .doc = "The id of the atom of a name (winfo atom)." });
pub const winfo_atomname = Call(.{ .name = "winfo_atomname", .head = &.{ "winfo", "atomname" }, .Options = t.Word, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The name of the atom of an id (winfo atomname)." });
pub const winfo_cells = Call(.{ .name = "winfo_cells", .head = &.{ "winfo", "cells", "$w" }, .f = winfo_core.winfoCall(.cells, i64), .Result = i64, .doc = "The count of the cells of the color map of the widget (winfo cells)." });
pub const winfo_children = Call(.{ .name = "winfo_children", .head = &.{ "winfo", "children", "$w" }, .f = winfo_core.winfoCall(.children, []const u8), .Result = []const u8, .doc = "The children of the widget, as a list (winfo children)." });
pub const winfo_colormapfull = Call(.{ .name = "winfo_colormapfull", .head = &.{ "winfo", "colormapfull", "$w" }, .f = winfo_core.winfoCall(.colormapfull, bool), .Result = bool, .doc = "True when the color map of the widget is full (winfo colormapfull)." });
pub const winfo_containing = Call(.{ .name = "winfo_containing", .head = &.{ "winfo", "containing" }, .Options = t.RootXy, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The widget at a point of the screen, or an empty text (winfo containing)." });
pub const winfo_depth = Call(.{ .name = "winfo_depth", .head = &.{ "winfo", "depth", "$w" }, .f = winfo_core.winfoCall(.depth, i64), .Result = i64, .doc = "The bits of each pixel of the widget (winfo depth)." });
pub const winfo_exists = Call(.{ .name = "winfo_exists", .head = &.{ "winfo", "exists", "$w" }, .f = winfo_core.winfoCall(.exists, bool), .Result = bool, .doc = "True when the widget exists (winfo exists)." });
pub const winfo_fpixels = Call(.{ .name = "winfo_fpixels", .head = &.{ "winfo", "fpixels", "$w" }, .Options = t.Distance, .positional = 1, .Result = f64, .doc = "The pixels of a distance, such as 2c, as a decimal number (winfo fpixels)." });
pub const winfo_geometry = Call(.{ .name = "winfo_geometry", .head = &.{ "winfo", "geometry", "$w" }, .f = winfo_core.winfoCall(.geometry, []const u8), .Result = []const u8, .doc = "The size and the place of the widget, such as 200x100+10+20 (winfo geometry)." });
pub const winfo_id = Call(.{ .name = "winfo_id", .head = &.{ "winfo", "id", "$w" }, .f = winfo_core.winfoCall(.id, []const u8), .Result = []const u8, .doc = "The id of the window of the widget (winfo id)." });
pub const winfo_interps = Call(.{ .name = "winfo_interps", .head = &.{ "winfo", "interps" }, .Result = []const u8, .target = .ui, .doc = "The names of the apps of the display, as a list (winfo interps)." });
pub const winfo_name = Call(.{ .name = "winfo_name", .head = &.{ "winfo", "name", "$w" }, .f = winfo_core.winfoCall(.name, []const u8), .Result = []const u8, .doc = "The last part of the path of the widget (winfo name)." });
pub const winfo_parent = Call(.{ .name = "winfo_parent", .head = &.{ "winfo", "parent", "$w" }, .f = winfo_core.winfoCall(.parent, []const u8), .Result = []const u8, .doc = "The path of the parent of the widget (winfo parent)." });
pub const winfo_pathname = Call(.{ .name = "winfo_pathname", .head = &.{ "winfo", "pathname" }, .Options = t.Word, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The path of the widget with a window id (winfo pathname)." });
pub const winfo_pixels = Call(.{ .name = "winfo_pixels", .head = &.{ "winfo", "pixels", "$w" }, .Options = t.Distance, .positional = 1, .Result = i64, .doc = "The pixels of a distance, such as 2c, rounded (winfo pixels)." });
pub const winfo_pointerx = Call(.{ .name = "winfo_pointerx", .head = &.{ "winfo", "pointerx", "$w" }, .f = winfo_core.winfoCall(.pointerx, i64), .Result = i64, .doc = "The x of the pointer on the screen (winfo pointerx)." });
pub const winfo_pointerxy = Call(.{ .name = "winfo_pointerxy", .head = &.{ "winfo", "pointerxy", "$w" }, .f = winfo_core.winfoCall(.pointerxy, []const u8), .Result = []const u8, .doc = "The x and the y of the pointer on the screen, as a list (winfo pointerxy)." });
pub const winfo_pointery = Call(.{ .name = "winfo_pointery", .head = &.{ "winfo", "pointery", "$w" }, .f = winfo_core.winfoCall(.pointery, i64), .Result = i64, .doc = "The y of the pointer on the screen (winfo pointery)." });
pub const winfo_rgb = Call(.{ .name = "winfo_rgb", .head = &.{ "winfo", "rgb", "$w" }, .Options = t.Color, .positional = 1, .Result = []const u8, .doc = "The red, the green, and the blue of a color, from 0 to 65535, as a list (winfo rgb)." });
pub const winfo_screen = Call(.{ .name = "winfo_screen", .head = &.{ "winfo", "screen", "$w" }, .f = winfo_core.winfoCall(.screen, []const u8), .Result = []const u8, .doc = "The name of the screen of the widget (winfo screen)." });
pub const winfo_screencells = Call(.{ .name = "winfo_screencells", .head = &.{ "winfo", "screencells", "$w" }, .f = winfo_core.winfoCall(.screencells, i64), .Result = i64, .doc = "The count of the cells of the default color map of the screen (winfo screencells)." });
pub const winfo_screendepth = Call(.{ .name = "winfo_screendepth", .head = &.{ "winfo", "screendepth", "$w" }, .f = winfo_core.winfoCall(.screendepth, i64), .Result = i64, .doc = "The bits of each pixel of the screen (winfo screendepth)." });
pub const winfo_screenheight = Call(.{ .name = "winfo_screenheight", .head = &.{ "winfo", "screenheight", "$w" }, .f = winfo_core.winfoCall(.screenheight, i64), .Result = i64, .doc = "The height of the screen, in pixels (winfo screenheight)." });
pub const winfo_screenmmheight = Call(.{ .name = "winfo_screenmmheight", .head = &.{ "winfo", "screenmmheight", "$w" }, .f = winfo_core.winfoCall(.screenmmheight, i64), .Result = i64, .doc = "The height of the screen, in millimeters (winfo screenmmheight)." });
pub const winfo_screenmmwidth = Call(.{ .name = "winfo_screenmmwidth", .head = &.{ "winfo", "screenmmwidth", "$w" }, .f = winfo_core.winfoCall(.screenmmwidth, i64), .Result = i64, .doc = "The width of the screen, in millimeters (winfo screenmmwidth)." });
pub const winfo_screenvisual = Call(.{ .name = "winfo_screenvisual", .head = &.{ "winfo", "screenvisual", "$w" }, .f = winfo_core.winfoCall(.screenvisual, []const u8), .Result = []const u8, .doc = "The class of the default visual of the screen, such as truecolor (winfo screenvisual)." });
pub const winfo_screenwidth = Call(.{ .name = "winfo_screenwidth", .head = &.{ "winfo", "screenwidth", "$w" }, .f = winfo_core.winfoCall(.screenwidth, i64), .Result = i64, .doc = "The width of the screen, in pixels (winfo screenwidth)." });
pub const winfo_server = Call(.{ .name = "winfo_server", .head = &.{ "winfo", "server", "$w" }, .f = winfo_core.winfoCall(.server, []const u8), .Result = []const u8, .doc = "The name and the version of the display server (winfo server)." });
pub const winfo_toplevel = Call(.{ .name = "winfo_toplevel", .head = &.{ "winfo", "toplevel", "$w" }, .f = winfo_core.winfoCall(.toplevel, []const u8), .Result = []const u8, .doc = "The path of the toplevel of the widget (winfo toplevel)." });
pub const winfo_visual = Call(.{ .name = "winfo_visual", .head = &.{ "winfo", "visual", "$w" }, .f = winfo_core.winfoCall(.visual, []const u8), .Result = []const u8, .doc = "The class of the visual of the widget, such as truecolor (winfo visual)." });
pub const winfo_visualid = Call(.{ .name = "winfo_visualid", .head = &.{ "winfo", "visualid", "$w" }, .f = winfo_core.winfoCall(.visualid, []const u8), .Result = []const u8, .doc = "The id of the visual of the widget (winfo visualid)." });
pub const winfo_visualsavailable = Call(.{ .name = "winfo_visualsavailable", .head = &.{ "winfo", "visualsavailable", "$w" }, .f = winfo_core.winfoCall(.visualsavailable, []const u8), .Result = []const u8, .doc = "The visuals of the screen, as a list (winfo visualsavailable)." });
pub const winfo_vrootheight = Call(.{ .name = "winfo_vrootheight", .head = &.{ "winfo", "vrootheight", "$w" }, .f = winfo_core.winfoCall(.vrootheight, i64), .Result = i64, .doc = "The height of the virtual root window (winfo vrootheight)." });
pub const winfo_vrootwidth = Call(.{ .name = "winfo_vrootwidth", .head = &.{ "winfo", "vrootwidth", "$w" }, .f = winfo_core.winfoCall(.vrootwidth, i64), .Result = i64, .doc = "The width of the virtual root window (winfo vrootwidth)." });
pub const winfo_vrootx = Call(.{ .name = "winfo_vrootx", .head = &.{ "winfo", "vrootx", "$w" }, .f = winfo_core.winfoCall(.vrootx, i64), .Result = i64, .doc = "The x of the virtual root window (winfo vrootx)." });
pub const winfo_vrooty = Call(.{ .name = "winfo_vrooty", .head = &.{ "winfo", "vrooty", "$w" }, .f = winfo_core.winfoCall(.vrooty, i64), .Result = i64, .doc = "The y of the virtual root window (winfo vrooty)." });
pub const grid_remove = Call(.{ .name = "grid_remove", .head = &.{ "grid", "remove" }, .doc = "Takes the widget out of the grid, and keeps its grid options for a later grid (grid remove)." });
pub const grid_info = Call(.{ .name = "grid_info", .head = &.{ "grid", "info" }, .Result = []const u8, .doc = "The grid options of the widget, as a list (grid info)." });
pub const grid_slaves = Call(.{ .name = "grid_slaves", .head = &.{ "grid", "slaves" }, .Result = []const u8, .doc = "The widgets in the grid of this container, as a list (grid slaves)." });
pub const grid_content = Call(.{ .name = "grid_content", .head = &.{ "grid", "content" }, .Result = []const u8, .doc = "The widgets in the grid of this container, as a list (grid content)." });
pub const grid_size = Call(.{ .name = "grid_size", .head = &.{ "grid", "size" }, .Result = []const u8, .doc = "The count of the columns and the rows of the grid of this container, as a list (grid size)." });
pub const grid_bbox = Call(.{ .name = "grid_bbox", .head = &.{ "grid", "bbox" }, .Result = []const u8, .doc = "The box of the grid of this container, as a list x y width height (grid bbox)." });
pub const grid_location = Call(.{ .name = "grid_location", .head = &.{ "grid", "location", "$w" }, .Options = t.Xy, .positional = 2, .Result = []const u8, .doc = "The column and the row of the grid at the point x y, as a list (grid location)." });
pub const grid_set_anchor = Call(.{ .name = "grid_set_anchor", .head = &.{ "grid", "anchor", "$w" }, .Options = t.Word, .positional = 1, .doc = "Sets the place of the grid in a container that is too large, such as nw or center (grid anchor)." });
pub const grid_set_propagate = Call(.{ .name = "grid_set_propagate", .head = &.{ "grid", "propagate", "$w" }, .Options = t.Flag, .positional = 1, .doc = "Sets if the grid sets the size of this container (grid propagate)." });
pub const pack_info = Call(.{ .name = "pack_info", .head = &.{ "pack", "info" }, .Result = []const u8, .doc = "The pack options of the widget, as a list (pack info)." });
pub const pack_set_propagate = Call(.{ .name = "pack_set_propagate", .head = &.{ "pack", "propagate", "$w" }, .Options = t.Flag, .positional = 1, .doc = "Sets if pack sets the size of this container (pack propagate)." });
pub const pack_slaves = Call(.{ .name = "pack_slaves", .head = &.{ "pack", "slaves" }, .Result = []const u8, .doc = "The packed widgets of this container, in order, as a list (pack slaves)." });
pub const pack_content = Call(.{ .name = "pack_content", .head = &.{ "pack", "content" }, .Result = []const u8, .doc = "The packed widgets of this container, in order, as a list (pack content)." });
pub const pack_append = Call(.{ .name = "pack_append", .head = &.{ "pack", "append", "$w" }, .Options = t.Other, .positional = 1, .doc = "Packs a widget at the end of this container, in the old form of pack (pack append)." });
pub const pack_before = Call(.{ .name = "pack_before", .head = &.{ "pack", "before", "$w" }, .Options = t.Other, .positional = 1, .doc = "Packs the widget before another widget, in the old form of pack (pack before)." });
pub const pack_after = Call(.{ .name = "pack_after", .head = &.{ "pack", "after", "$w" }, .Options = t.Other, .positional = 1, .doc = "Packs the widget after another widget, in the old form of pack (pack after)." });
pub const pack_unpack = Call(.{ .name = "pack_unpack", .head = &.{ "pack", "unpack" }, .doc = "Takes the widget out of the packing of its container, in the old form of pack (pack unpack)." });
pub const place_info = Call(.{ .name = "place_info", .head = &.{ "place", "info" }, .Result = []const u8, .doc = "The place options of the widget, as a list (place info)." });
pub const place_slaves = Call(.{ .name = "place_slaves", .head = &.{ "place", "slaves" }, .Result = []const u8, .doc = "The placed widgets of this container, as a list (place slaves)." });
pub const place_content = Call(.{ .name = "place_content", .head = &.{ "place", "content" }, .Result = []const u8, .doc = "The placed widgets of this container, as a list (place content)." });
pub const tk_accessible_role = Call(.{ .name = "tk_accessible_role", .head = &.{ "tk", "accessible", "role", "$w" }, .Result = []const u8, .doc = "The accessible role of the widget (tk accessible role)." });
pub const tk_appdata = Call(.{ .name = "tk_appdata", .head = &.{ "tk", "appdata" }, .Result = []const u8, .target = .ui, .doc = "The folder of the data of the app (tk appdata)." });
pub const tk_insets = Call(.{ .name = "tk_insets", .head = &.{ "tk", "insets", "$w" }, .Result = []const u8, .doc = "The insets of the safe area of the window, as a list (tk insets)." });
pub const tk_touchscreen = Call(.{ .name = "tk_touchscreen", .head = &.{ "tk", "touchscreen" }, .Result = bool, .target = .ui, .doc = "True when the screen is a touch screen (tk touchscreen)." });
pub const tk_busy = Call(.{ .name = "tk_busy", .head = &.{ "tk", "busy", "$w" }, .Options = t.Busy, .doc = "Makes the window busy: it takes no input of the mouse or the keys (tk busy)." });
pub const tk_set_caret = Call(.{ .name = "tk_set_caret", .head = &.{ "tk", "caret", "$w" }, .Options = t.Caret, .doc = "Sets the place of the text cursor of the window for the input methods (tk caret)." });
pub const tk_fontchooser_show = Call(.{ .name = "tk_fontchooser_show", .head = &.{ "tk", "fontchooser", "show" }, .doc = "Shows the font chooser of the system (tk fontchooser show)." });
pub const tk_inactive = Call(.{ .name = "tk_inactive", .head = &.{ "tk", "inactive" }, .Result = i64, .target = .ui, .doc = "The milliseconds since the last input of the user (tk inactive)." });
pub const tk_useinputmethods = Call(.{ .name = "tk_useinputmethods", .head = &.{ "tk", "useinputmethods" }, .Result = bool, .target = .ui, .doc = "True when the app uses the input methods of the system (tk useinputmethods)." });
pub const image_types = Call(.{ .name = "image_types", .head = &.{ "image", "types" }, .Result = []const u8, .target = .ui, .doc = "The kinds of the images, such as photo, as a list (image types)." });
pub const image_inuse = Call(.{ .name = "image_inuse", .head = &.{ "image", "inuse" }, .Options = t.ImageName, .positional = 1, .Result = bool, .target = .ui, .doc = "True when a widget shows the image (image inuse)." });
pub const font_load = Call(.{ .name = "font_load", .head = &.{ "font", "load" }, .Options = t.FontLoad, .positional = 1, .target = .ui, .doc = "Loads the fonts of a file, such as a TTF file (font load)." });
pub const font_names = Call(.{ .name = "font_names", .head = &.{ "font", "names" }, .Result = []const u8, .target = .ui, .doc = "The names of the named fonts, as a list (font names)." });
pub const event_add = Call(.{ .name = "event_add", .head = &.{ "event", "add" }, .Options = t.Virtual, .positional = 2, .target = .ui, .doc = "Makes an event sequence fire a virtual event (event add)." });
pub const event_delete = Call(.{ .name = "event_delete", .head = &.{ "event", "delete" }, .Options = t.VirtualName, .positional = 1, .target = .ui, .doc = "Removes each sequence of a virtual event (event delete)." });
pub const event_info = Call(.{ .name = "event_info", .head = &.{ "event", "info" }, .Result = []const u8, .target = .ui, .doc = "The virtual events, as a list (event info)." });
pub const grab_current = Call(.{ .name = "grab_current", .head = &.{ "grab", "current" }, .Result = []const u8, .target = .ui, .doc = "The windows with a grab, as a list (grab current)." });
pub const grab_status = Call(.{ .name = "grab_status", .head = &.{ "grab", "status", "$w" }, .Result = []const u8, .doc = "The grab of the widget: none, local, or global (grab status)." });
pub const option_readfile = Call(.{ .name = "option_readfile", .head = &.{ "option", "readfile" }, .Options = t.FileArg, .positional = 1, .target = .ui, .doc = "Adds the options of a file to the option database (option readfile)." });
pub const selection_own = Call(.{ .name = "selection_own", .head = &.{ "selection", "own" }, .Result = []const u8, .target = .ui, .doc = "The widget that owns the PRIMARY selection, or an empty text (selection own)." });
pub const selection_handle = Call(.{ .name = "selection_handle", .head = &.{ "selection", "handle", "$w" }, .Options = t.Script, .positional = 1, .doc = "Gives the script that makes the PRIMARY selection when the widget owns it (selection handle)." });
pub const destroy_widget = Call(.{ .name = "destroy_widget", .head = &.{"destroy"}, .doc = "Destroys the widget and its children (destroy)." });
pub const draw_info = Call(.{ .name = "draw_info", .head = &.{ "ztk::draw", "info" }, .Options = t.Name, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The facts of a picture: its size and its parts, as a dict (ztk::draw info)." });
pub const game_pad_list = Call(.{ .name = "game_pad_list", .head = &.{ "ztk::game", "pad", "list" }, .Result = []const u8, .target = .ui, .doc = "The game controllers, as a list (ztk::game pad list)." });

pub const ios_alert = Call(.{ .name = "ios_alert", .head = &.{"ztk::ios::alert"}, .Options = t.NativeAlert, .Result = []const u8, .target = .ui, .doc = "Shows a native alert of iOS with a title, a message, and buttons (ztk::ios::alert)." });
pub const ios_app_root = Call(.{ .name = "ios_app_root", .head = &.{ "ztk::ios::app", "root" }, .Options = t.ObjectArg, .positional = 1, .target = .ui, .doc = "Shows a screen or a stack as the root of the app (ztk::ios::app root)." });
pub const ios_button_new = Call(.{ .name = "ios_button_new", .head = &.{ "ztk::ios::Button", "new" }, .Options = t.NativeButton, .Result = []const u8, .target = .ui, .doc = "Makes a native button of iOS, and gives its object (ztk::ios::Button new)." });
pub const ios_datepicker_new = Call(.{ .name = "ios_datepicker_new", .head = &.{ "ztk::ios::DatePicker", "new" }, .Options = t.NativeDatePicker, .Result = []const u8, .target = .ui, .doc = "Makes a native date picker of iOS, and gives its object (ztk::ios::DatePicker new)." });
pub const ios_image_new = Call(.{ .name = "ios_image_new", .head = &.{ "ztk::ios::Image", "new" }, .Options = t.NativeImage, .Result = []const u8, .target = .ui, .doc = "Makes a native image view of iOS, and gives its object (ztk::ios::Image new)." });
pub const ios_label_new = Call(.{ .name = "ios_label_new", .head = &.{ "ztk::ios::Label", "new" }, .Options = t.NativeLabel, .Result = []const u8, .target = .ui, .doc = "Makes a native label of iOS, and gives its object (ztk::ios::Label new)." });
pub const ios_listscreen_new = Call(.{ .name = "ios_listscreen_new", .head = &.{ "ztk::ios::ListScreen", "new" }, .Options = t.NativeScreen, .Result = []const u8, .target = .ui, .doc = "Makes a native list screen of iOS, and gives its object (ztk::ios::ListScreen new)." });
pub const ios_navigationstack_new = Call(.{ .name = "ios_navigationstack_new", .head = &.{ "ztk::ios::NavigationStack", "new" }, .Options = t.ObjectArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a native navigation stack of iOS with a root screen, and gives its object (ztk::ios::NavigationStack new)." });
pub const ios_photos = Call(.{ .name = "ios_photos", .head = &.{"ztk::ios::photos"}, .Options = t.NativePhotos, .target = .ui, .doc = "Shows the photo picker of iOS (ztk::ios::photos)." });
pub const ios_picker_new = Call(.{ .name = "ios_picker_new", .head = &.{ "ztk::ios::Picker", "new" }, .Options = t.NativeChoice, .Result = []const u8, .target = .ui, .doc = "Makes a native picker of iOS, and gives its object (ztk::ios::Picker new)." });
pub const ios_screen_new = Call(.{ .name = "ios_screen_new", .head = &.{ "ztk::ios::Screen", "new" }, .Options = t.NativeScreen, .Result = []const u8, .target = .ui, .doc = "Makes a native screen of iOS, and gives its object (ztk::ios::Screen new)." });
pub const ios_segmented_new = Call(.{ .name = "ios_segmented_new", .head = &.{ "ztk::ios::Segmented", "new" }, .Options = t.NativeChoice, .Result = []const u8, .target = .ui, .doc = "Makes a native segmented control of iOS, and gives its object (ztk::ios::Segmented new)." });
pub const ios_stack_new = Call(.{ .name = "ios_stack_new", .head = &.{ "ztk::ios::Stack", "new" }, .Options = t.NativeStack, .Result = []const u8, .target = .ui, .doc = "Makes a native stack of iOS, and gives its object (ztk::ios::Stack new)." });
pub const ios_slider_new = Call(.{ .name = "ios_slider_new", .head = &.{ "ztk::ios::Slider", "new" }, .Options = t.NativeSlider, .Result = []const u8, .target = .ui, .doc = "Makes a native slider of iOS, and gives its object (ztk::ios::Slider new)." });
pub const ios_switch_new = Call(.{ .name = "ios_switch_new", .head = &.{ "ztk::ios::Switch", "new" }, .Options = t.NativeSwitch, .Result = []const u8, .target = .ui, .doc = "Makes a native switch of iOS, and gives its object (ztk::ios::Switch new)." });
pub const ios_tabscreen_new = Call(.{ .name = "ios_tabscreen_new", .head = &.{ "ztk::ios::TabScreen", "new" }, .Options = t.NativeTabs, .Result = []const u8, .target = .ui, .doc = "Makes a native tab screen of iOS, and gives its object (ztk::ios::TabScreen new)." });
pub const ios_textfield_new = Call(.{ .name = "ios_textfield_new", .head = &.{ "ztk::ios::TextField", "new" }, .Options = t.NativeTextField, .Result = []const u8, .target = .ui, .doc = "Makes a native text field of iOS, and gives its object (ztk::ios::TextField new)." });
pub const ios_textview_new = Call(.{ .name = "ios_textview_new", .head = &.{ "ztk::ios::TextView", "new" }, .Options = t.NativeTextView, .Result = []const u8, .target = .ui, .doc = "Makes a native text view of iOS, and gives its object (ztk::ios::TextView new)." });
pub const android_alert = Call(.{ .name = "android_alert", .head = &.{"ztk::android::alert"}, .Options = t.NativeAlert, .Result = []const u8, .target = .ui, .doc = "Shows a native alert of Android with a title, a message, and buttons (ztk::android::alert)." });
pub const android_app_root = Call(.{ .name = "android_app_root", .head = &.{ "ztk::android::app", "root" }, .Options = t.ObjectArg, .positional = 1, .target = .ui, .doc = "Shows a screen or a stack as the root of the app (ztk::android::app root)." });
pub const android_button_new = Call(.{ .name = "android_button_new", .head = &.{ "ztk::android::Button", "new" }, .Options = t.NativeButton, .Result = []const u8, .target = .ui, .doc = "Makes a native button of Android, and gives its object (ztk::android::Button new)." });
pub const android_datepicker_new = Call(.{ .name = "android_datepicker_new", .head = &.{ "ztk::android::DatePicker", "new" }, .Options = t.NativeDatePicker, .Result = []const u8, .target = .ui, .doc = "Makes a native date picker of Android, and gives its object (ztk::android::DatePicker new)." });
pub const android_image_new = Call(.{ .name = "android_image_new", .head = &.{ "ztk::android::Image", "new" }, .Options = t.NativeImage, .Result = []const u8, .target = .ui, .doc = "Makes a native image view of Android, and gives its object (ztk::android::Image new)." });
pub const android_label_new = Call(.{ .name = "android_label_new", .head = &.{ "ztk::android::Label", "new" }, .Options = t.NativeLabel, .Result = []const u8, .target = .ui, .doc = "Makes a native label of Android, and gives its object (ztk::android::Label new)." });
pub const android_listscreen_new = Call(.{ .name = "android_listscreen_new", .head = &.{ "ztk::android::ListScreen", "new" }, .Options = t.NativeScreen, .Result = []const u8, .target = .ui, .doc = "Makes a native list screen of Android, and gives its object (ztk::android::ListScreen new)." });
pub const android_navigationstack_new = Call(.{ .name = "android_navigationstack_new", .head = &.{ "ztk::android::NavigationStack", "new" }, .Options = t.ObjectArg, .positional = 1, .Result = []const u8, .target = .ui, .doc = "Makes a native navigation stack of Android with a root screen, and gives its object (ztk::android::NavigationStack new)." });
pub const android_photos = Call(.{ .name = "android_photos", .head = &.{"ztk::android::photos"}, .Options = t.NativePhotos, .target = .ui, .doc = "Shows the photo picker of Android (ztk::android::photos)." });
pub const android_picker_new = Call(.{ .name = "android_picker_new", .head = &.{ "ztk::android::Picker", "new" }, .Options = t.NativeChoice, .Result = []const u8, .target = .ui, .doc = "Makes a native picker of Android, and gives its object (ztk::android::Picker new)." });
pub const android_screen_new = Call(.{ .name = "android_screen_new", .head = &.{ "ztk::android::Screen", "new" }, .Options = t.NativeScreen, .Result = []const u8, .target = .ui, .doc = "Makes a native screen of Android, and gives its object (ztk::android::Screen new)." });
pub const android_segmented_new = Call(.{ .name = "android_segmented_new", .head = &.{ "ztk::android::Segmented", "new" }, .Options = t.NativeChoice, .Result = []const u8, .target = .ui, .doc = "Makes a native segmented control of Android, and gives its object (ztk::android::Segmented new)." });
pub const android_stack_new = Call(.{ .name = "android_stack_new", .head = &.{ "ztk::android::Stack", "new" }, .Options = t.NativeStack, .Result = []const u8, .target = .ui, .doc = "Makes a native stack of Android, and gives its object (ztk::android::Stack new)." });
pub const android_switch_new = Call(.{ .name = "android_switch_new", .head = &.{ "ztk::android::Switch", "new" }, .Options = t.NativeSwitch, .Result = []const u8, .target = .ui, .doc = "Makes a native switch of Android, and gives its object (ztk::android::Switch new)." });
pub const android_tabscreen_new = Call(.{ .name = "android_tabscreen_new", .head = &.{ "ztk::android::TabScreen", "new" }, .Options = t.NativeTabs, .Result = []const u8, .target = .ui, .doc = "Makes a native tab screen of Android, and gives its object (ztk::android::TabScreen new)." });
pub const android_textfield_new = Call(.{ .name = "android_textfield_new", .head = &.{ "ztk::android::TextField", "new" }, .Options = t.NativeTextField, .Result = []const u8, .target = .ui, .doc = "Makes a native text field of Android, and gives its object (ztk::android::TextField new)." });
pub const android_textview_new = Call(.{ .name = "android_textview_new", .head = &.{ "ztk::android::TextView", "new" }, .Options = t.NativeTextView, .Result = []const u8, .target = .ui, .doc = "Makes a native text view of Android, and gives its object (ztk::android::TextView new)." });
pub const ios_tkscreen_new = Call(.{ .name = "ios_tkscreen_new", .head = &.{ "ztk::ios::TkScreen", "new" }, .Options = t.NativeScreen, .Result = []const u8, .target = .ui, .doc = "Makes a native screen of iOS that shows the Tk widgets, and gives its object (ztk::ios::TkScreen new)." });
pub const accessible_name = Call(.{ .name = "accessible_name", .head = &.{ "ztk::accessible", "$w" }, .Options = t.Accessible, .doc = "Sets the accessible name and the description of the widget (ztk::accessible)." });
pub const mac_dockmenu = Call(.{ .name = "mac_dockmenu", .head = &.{"ztk::mac::dockmenu"}, .Options = t.MenuArg, .positional = 1, .target = .ui, .doc = "Uses a menu as the menu of the icon of the app in the Dock (ztk::mac::dockmenu)." });
pub const mac_lookup = Call(.{ .name = "mac_lookup", .head = &.{ "ztk::mac::lookup", "$w" }, .Options = t.Lookup, .positional = 3, .doc = "Shows the definition of a word at x y of the window (ztk::mac::lookup)." });
pub const mac_tabbing = Call(.{ .name = "mac_tabbing", .head = &.{ "ztk::mac::tabbing", "$w" }, .Options = t.Tabbing, .doc = "Sets the tab mode and the tab group of the window (ztk::mac::tabbing)." });
pub const mac_titlebar = Call(.{ .name = "mac_titlebar", .head = &.{ "ztk::mac::titlebar", "$w" }, .Options = t.MacTitlebar, .doc = "Sets the look of the title bar of the window (ztk::mac::titlebar)." });
pub const share_sheet_show = Call(.{ .name = "share_sheet_show", .head = &.{ "ztk::share::sheet", "show" }, .Options = t.ShareSheet, .target = .ui, .doc = "Shows the share sheet of the system with a text, a URL, or a file (ztk::share::sheet show)." });
pub const drop_target_register = Call(.{ .name = "drop_target_register", .head = &.{ "tkdnd::drop_target", "register", "$w" }, .Options = t.DropTypes, .positional = 1, .doc = "Makes the widget a target of drops of the kinds of data (tkdnd::drop_target register)." });
pub const drop_target_unregister = Call(.{ .name = "drop_target_unregister", .head = &.{ "tkdnd::drop_target", "unregister", "$w" }, .doc = "Stops the drops on the widget (tkdnd::drop_target unregister)." });
pub const wasm_item = Call(.{ .name = "wasm_item", .head = &.{"ztk::wasm::item"}, .Options = t.CanvasRef, .positional = 2, .Result = []const u8, .target = .ui, .doc = "The object of the wasm module for an item of a canvas (ztk::wasm::item)." });
pub const wasm_run = Call(.{ .name = "wasm_run", .head = &.{"ztk::wasm::run"}, .Options = t.WasmRun, .positional = 1, .target = .ui, .doc = "Runs a wasm app from a file (ztk::wasm::run)." });
pub const wasm_view = Call(.{ .name = "wasm_view", .head = &.{"ztk::wasm::view"}, .Options = t.Id, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The view of the wasm app with the id (ztk::wasm::view)." });
pub const wasm_widget = Call(.{ .name = "wasm_widget", .head = &.{"ztk::wasm::widget"}, .Options = t.WasmId, .positional = 1, .Result = []const u8, .target = .ui, .doc = "The widget of the wasm app with the id (ztk::wasm::widget)." });
pub const win_backdrop = Call(.{ .name = "win_backdrop", .head = &.{ "ztk::win::backdrop", "$w" }, .Options = t.Backdrop, .positional = 1, .doc = "Sets the backdrop of the window, such as mica or acrylic (ztk::win::backdrop)." });
pub const win_fileassoc_add = Call(.{ .name = "win_fileassoc_add", .head = &.{ "ztk::win::fileassoc", "add" }, .Options = t.FileAssoc, .positional = 1, .target = .ui, .doc = "Makes the app open the files of an extension (ztk::win::fileassoc add)." });
pub const win_fileassoc_remove = Call(.{ .name = "win_fileassoc_remove", .head = &.{ "ztk::win::fileassoc", "remove" }, .Options = t.Extension, .positional = 1, .target = .ui, .doc = "Removes the entry of the app for an extension (ztk::win::fileassoc remove)." });
pub const win_jumplist = Call(.{ .name = "win_jumplist", .head = &.{"ztk::win::jumplist"}, .Options = t.ListArg, .positional = 1, .target = .ui, .doc = "Sets the tasks of the jump list of the app, as a list (ztk::win::jumplist)." });
pub const win_thumbbar = Call(.{ .name = "win_thumbbar", .head = &.{ "ztk::win::thumbbar", "$w" }, .Options = t.ListArg, .positional = 1, .doc = "Sets the buttons of the thumbnail bar of the window, as a list (ztk::win::thumbbar)." });

pub const groups = .{
    Group("geometry", "pack, grid, and place: the size and the place of a widget in its container, and its order among its siblings.", .{ pack, pack_forget, grid, grid_forget, grid_set_column, grid_set_row, place, place_forget, raise, lower }),
    Group("event", "bind and event generate, and the keyboard focus and the grab of the events.", .{ bind, event_generate, focus, focus_force, grab_set, grab_release, bindtags_get, bindtags_set }),
    Group("wm", "The window manager: the title, the size, and the state of a toplevel window.", .{ wm_set_title, wm_set_geometry, wm_get_state, wm_withdraw, wm_deiconify, wm_iconify, titlebar }),
    Group("winfo", "The facts of a widget: its size, its place, and its state on the screen.", .{ winfo_width, winfo_height, winfo_x, winfo_y, winfo_rootx, winfo_rooty, winfo_reqwidth, winfo_reqheight, winfo_ismapped, winfo_viewable, winfo_class, winfo_manager }),
    Group("clipboard", "The clipboard of the system.", .{ clipboard_clear, clipboard_append, clipboard_get }),
    Group("popup", "A menu at a place on the screen, as the menu of a right click.", .{popup}),
    Group("dialog", "The dialogs of the system: a message, the color chooser, and the file choosers.", .{ message_box, choose_color, get_open_file, get_save_file, choose_directory }),
    Group("after", "The timers of the app: a command that runs one time later.", .{ after, after_idle, after_cancel }),
    Group("style", "The stylesheets, the theme, the color scheme, and the style classes of a widget, and the styles of ttk.", .{ style_add, style_load, style_remove, style_diagnostics, style_get_theme, style_set_theme, style_themes, style_get_scheme, style_set_scheme, style_get_cursors, style_set_cursors, style_system, class_names, class_add, class_remove, class_clear, ttk_style_set, ttk_style_lookup, ttk_style_theme_use }),
    Group("edit", "The methods of an entry, a combobox, or a spinbox: the text, the cursor, and the selection.", .{ entry_get, entry_insert, entry_delete, entry_set_cursor, entry_select, entry_clear_selection }),
    Group("items", "The methods of a canvas: its items, their coordinates, and their options.", .{ canvas_create_item, canvas_coords, canvas_set_item, canvas_get_item, canvas_move, canvas_delete, canvas_raise }),
    Group("tree", "The methods of a treeview: its items, their columns, and the selection.", .{ treeview_insert, treeview_delete, treeview_children, treeview_set_cell, treeview_get_selection, treeview_set_selection, treeview_see }),
    Group("containers", "The methods of a panedwindow, a combobox, and a progressbar.", .{ panedwindow_add, combobox_get_current, combobox_set_current, progressbar_start, progressbar_stop, progressbar_step }),
    Group("font", "Named fonts, the size of a text in a font, and the fonts of the system.", .{ font_create, font_set, font_delete, font_measure, font_families, font_actual, font_metrics }),
    Group("image", "Photo images from a file or from data, which the option image of a widget names.", .{ image_create_photo, image_create_icon, image_delete, image_width, image_height, image_type, image_names, image_put, image_get_pixel, image_data, image_write, image_read, image_blank, image_copy, image_set, image_get_option }),
    Group("option", "The option database: the defaults of the options of the widgets by a pattern.", .{ option_add, option_get, option_clear }),
    Group("selection", "The selections of the display, such as PRIMARY.", .{ selection_get, selection_clear }),
    Group("tk", "The name of the app, the scale of the screen, the window system, and the waits of tkwait.", .{ tk_get_appname, tk_set_appname, tk_get_scaling, tk_set_scaling, tk_windowingsystem, tkwait_variable, tkwait_window, tkwait_visibility }),
    Group("system", "The ztk:: commands of the animation clock, the pictures of the widgets, the taskbar, the recent documents, the global shortcuts, the table of keyboard shortcuts, the light that follows the focus, and the limits of a script.", .{ clock_get, clock_set, snapshot, tree, recent_add, recent_clear, taskbar_get_progress, taskbar_set_progress, taskbar_get_badge, taskbar_set_badge, taskbar_attention, hotkey_add, hotkey_remove, hotkey_names, shortcut_add, shortcut_command, shortcut_remove, shortcut_bind, shortcut_accelerator, shortcut_tip, shortcut_sequence, shortcut_list, shortcut_invoke, lamplight_get, lamplight_set, limit_compute, limit_memory }),
    Group("inject", "Input as the system gives it: the pointer, the buttons, the wheel, the keys, typed text, the opening of a URL or a file, and the answer of a dialog.", .{ inject_motion, inject_press, inject_release, inject_wheel, inject_key, inject_text, inject_url, inject_file, inject_dialog, inject_dialog_cancel }),
    Group("photo", "The changes of a photo image: crop, flip, orient, resize, and rotate.", .{ photo_crop, photo_flip, photo_orient, photo_orientation, photo_resize, photo_rotate }),
    Group("animate", "The animations of the options of a widget.", .{ animate, animate_cancel, animate_pause, animate_resume, animate_info, animate_reduce }),
    Group("flex", "The flex layout of CSS: a container and its items.", .{ flex_container, flex_item, flex_forget }),
    Group("document", "The state of a document that the app opens and saves: the path, the modified flag, the title of its window, and the questions before a change is lost.", .{ document_create, document_set, document_set_read_command, document_set_write_command, document_set_new_command, document_set_changed_command, document_new, document_open, document_save, document_save_as, document_export, document_revert, document_close, document_get_modified, document_set_modified, document_change, document_path, document_delete }),
    Group("documents", "The controller of the documents of an app: the types, the commands that make a document for a path or a type, and the open requests of the system.", .{ documents_set_types, documents_set_open_command, documents_set_new_command, documents_open, documents_new, documents_list, documents_current, documents_find, documents_close_all, documents_recent, documents_recent_add, documents_recent_remove, documents_recent_clear, documents_recent_menu, documents_recover, documents_recover_file }),
    Group("tray", "The icons of the tray or the menu bar of the system.", .{ tray_create, tray_set, tray_delete, tray_names }),
    Group("dnd", "Drags out of the app, and the files of a drop.", .{ dnd_drag, dnd_read }),
    Group("debug", "The questions of ztk::debug about a widget: why, explain, geometry, style, and tree; the trace of the events; and the marks of the window.", .{ debug_why, debug_why_option, debug_explain, debug_explain_option, debug_geometry, debug_style, debug_tree, debug_click, debug_set_sources, debug_sources_on, debug_sources_off, debug_trace_start, debug_trace_stop, debug_trace_clear, debug_trace_status, debug_trace_records, debug_ran, debug_mark, debug_diff, debug_changes, debug_forget, debug_marks }),
    Group("game", "The loop of a game, its actions and axes, its generator of numbers, its view, and its saves.", .{ game_action, game_axis, game_get_axis, game_pressed, game_held, game_released, game_loop, game_draw, game_set_scale, game_stop, game_pause, game_resume, game_step, game_time, game_info, game_pointers, game_random, game_random_int, game_set_seed, game_view, game_save, game_load }),
    Group("scene", "A canvas with a backdrop that draws once, and the animations of its items.", .{ scene_create, scene_backdrop, scene_paint, scene_animate, scene_stop, scene_info }),
    Group("draw", "Pictures of the drawing API: fills and strokes of SVG paths, rects, texts, images, states, and other pictures, which a canvas item of the type picture shows.", .{ draw_create, draw_fill, draw_stroke, draw_rect, draw_text, draw_image, draw_push, draw_pop, draw_picture, draw_clear, draw_delete, draw_names, draw_render, draw_pdf, draw_svg }),
    Group("webview_bridge", "The bridge of a web view: the calls of the functions of the page, the commands of its calls and events, and the engine.", .{ webview_call, webview_bind, webview_on, webview_engine }),
    Group("app", "The app: the bell, a toast, a tooltip, and the features and the form of the system.", .{ bell, toast, tooltip, has, platform_os, platform_form }),
    Group("ttk", "The methods that the ttk widgets share: the state flags and the element at a point.", .{ widget_set_state, widget_get_state, widget_instate, widget_identify }),
    Group("buttons", "The methods of the buttons: invoke, flash, select, and toggle, and the switch state of a toggleswitch.", .{ button_invoke, button_flash, button_select, button_deselect, checkbutton_toggle, toggleswitch_set_state, toggleswitch_get_state, toggleswitch_toggle }),
    Group("text_fields", "The methods of the entries, the comboboxes, and the spinboxes: the view, the indexes, and the validation.", .{ entry_bbox, entry_index, entry_xview, entry_xview_moveto, entry_xview_scroll, entry_validate, entry_scan_mark, entry_scan_dragto, entry_set_text, spinbox_invoke }),
    Group("scales", "The methods of the scales and the scrollbars: the value, the position, and the parts.", .{ scale_get, scale_set_value, scale_coords, scrollbar_set_view, scrollbar_get, scrollbar_delta, scrollbar_fraction, scrollbar_activate }),
    Group("notebook_pages", "The methods of a notebook: its pages and their tabs.", .{ notebook_get_tab, notebook_tabs }),
    Group("panes", "The methods of the panedwindows: their panes and their sashes.", .{ ttk_panedwindow_insert, panedwindow_forget, ttk_panedwindow_get_pane, panedwindow_panes, ttk_panedwindow_get_sashpos, ttk_panedwindow_set_sashpos }),
    Group("treeview_items", "The other methods of a treeview: the items, the columns, the headings, the tags, and the view.", .{ treeview_get_item, treeview_set_item, treeview_parent, treeview_next, treeview_prev, treeview_index, treeview_exists, treeview_move, treeview_detach, treeview_get_focus, treeview_set_focus, treeview_bbox, treeview_identify, treeview_get_column, treeview_set_column, treeview_get_heading, treeview_set_heading, treeview_tag_add, treeview_drag, treeview_drop, treeview_xview, treeview_yview, treeview_xview_moveto, treeview_xview_scroll, treeview_yview_moveto, treeview_yview_scroll, treeview_cellselection, treeview_cellfocus, treeview_search, treeview_sort, treeview_after, treeview_before, treeview_range, treeview_size, treeview_visible, treeview_depth, treeview_haschildren, treeview_detached, treeview_identifier, treeview_expand, treeview_collapse, treeview_hide, treeview_unhide, treeview_current }),
    Group("ttk_style", "The other commands of the styles of ttk: the maps of the states, the layouts, and the elements.", .{ ttk_style_get_map, ttk_style_set_map, ttk_style_layout, ttk_style_element_names }),
    Group("canvas_items", "The other methods of a canvas: the tags, the text, the transforms, the bindings, and the view of its items.", .{ canvas_addtag, canvas_find, canvas_bbox, canvas_bind, canvas_canvasx, canvas_canvasy, canvas_dchars, canvas_dtag, canvas_get_focus, canvas_set_focus, canvas_gettags, canvas_set_cursor, canvas_index, canvas_insert, canvas_lower, canvas_moveto, canvas_imove, canvas_rchars, canvas_scale, canvas_rotate, canvas_scan_mark, canvas_select_adjust, canvas_clear_selection, canvas_editor_select, canvas_editor_off, canvas_editor_selection, canvas_editor_selection_set, canvas_bulk_create, canvas_bulk_set, canvas_svg, canvas_svg_import, canvas_pdf, canvas_set_history, canvas_get_history, canvas_history_clear, canvas_history_mark, canvas_history_undo, canvas_history_redo, canvas_history_steps, canvas_history_get, canvas_set_changes, canvas_get_changes, canvas_changes_get, canvas_pick, canvas_snap, canvas_type, canvas_image, canvas_path_data, canvas_paint_create, canvas_transform, canvas_view_zoom, canvas_postscript, canvas_xview, canvas_yview, canvas_xview_moveto, canvas_xview_scroll, canvas_yview_moveto, canvas_yview_scroll }),
    Group("text_widget", "The methods of a text widget: the text, the indexes, the marks, the tags, the search, the undo, and the view.", .{ text_bbox, text_compare, text_count, text_debug, text_delete, text_dlineinfo, text_dump, text_edit_canredo, text_edit_undo, text_edit_redo, text_get, text_get_image, text_index, text_insert, text_get_mark_gravity, text_set_mark_gravity, text_mark_set, text_peer_create, text_pendingsync, text_replace, text_scan_mark, text_search, text_see, text_sync, text_tag_add, text_set_tag, text_insert_tagged, text_tag_bind, text_get_window, text_xview, text_yview, text_xview_moveto, text_xview_scroll, text_yview_moveto, text_yview_scroll }),
    Group("listbox_items", "The other methods of a listbox: the active item, the selection, and the options of the items.", .{ listbox_activate, listbox_get_selection, listbox_index, listbox_get_item, listbox_set_item, listbox_nearest, listbox_set_selection, listbox_size, listbox_insert, listbox_delete, listbox_get, listbox_yview, listbox_yview_moveto, listbox_yview_scroll }),
    Group("menu_entries", "The methods of a menu: its entries, the post of the menu, and the places of the entries.", .{ menu_add, menu_insert, menu_clone, menu_get_entry, menu_set_entry, menu_index, menu_invoke, menu_post, menu_postcascade, menu_type, menu_unpost, menu_xposition, menu_yposition }),
    Group("panedwindow_panes", "The other methods of a panedwindow: the options of the panes, the sashes, and the proxy.", .{ panedwindow_get_pane, panedwindow_set_pane, panedwindow_proxy_coord, panedwindow_sash_coord }),
    Group("wm_more", "The other commands of the window manager: the limits of the size, the icon, the group, the protocols, and the order of the windows.", .{ wm_set_aspect, wm_attributes, wm_client, wm_colormapwindows, wm_command, wm_set_focusmodel, wm_forget, wm_frame, wm_set_grid, wm_set_group, wm_set_iconbitmap, wm_set_iconmask, wm_set_iconname, wm_set_iconphoto, wm_set_iconposition, wm_set_iconwindow, wm_manage, wm_set_maxsize, wm_set_minsize, wm_set_overrideredirect, wm_set_positionfrom, wm_set_protocol, wm_set_resizable, wm_set_sizefrom, wm_stackorder, wm_set_transient }),
    Group("winfo_more", "The other facts of a widget and of its screen.", .{ winfo_atom, winfo_atomname, winfo_cells, winfo_children, winfo_colormapfull, winfo_containing, winfo_depth, winfo_exists, winfo_fpixels, winfo_geometry, winfo_id, winfo_interps, winfo_name, winfo_parent, winfo_pathname, winfo_pixels, winfo_pointerx, winfo_pointerxy, winfo_pointery, winfo_rgb, winfo_screen, winfo_screencells, winfo_screendepth, winfo_screenheight, winfo_screenmmheight, winfo_screenmmwidth, winfo_screenvisual, winfo_screenwidth, winfo_server, winfo_toplevel, winfo_visual, winfo_visualid, winfo_visualsavailable, winfo_vrootheight, winfo_vrootwidth, winfo_vrootx, winfo_vrooty }),
    Group("geometry_info", "The facts of pack, grid, and place: the options of a widget, the content of a container, and the grid cells.", .{ grid_remove, grid_info, grid_slaves, grid_content, grid_size, grid_bbox, grid_location, grid_set_anchor, grid_set_propagate, pack_info, pack_set_propagate, pack_slaves, pack_content, pack_append, pack_before, pack_after, pack_unpack, place_info, place_slaves, place_content }),
    Group("tk_more", "The other commands of tk: the busy windows, the text cursor, the input methods, the insets, and the folder of the app data.", .{ tk_accessible_role, tk_appdata, tk_insets, tk_touchscreen, tk_busy, tk_set_caret, tk_fontchooser_show, tk_inactive, tk_useinputmethods }),
    Group("commands_more", "The other commands: image, font, event, grab, option, selection, destroy, ztk::draw, and ztk::game.", .{ canvas_layer_create, text_locale, image_transparency_get, image_redither, tk_documents, canvas_rulers, canvas_drag, image_types, image_inuse, font_load, font_names, event_add, event_delete, event_info, grab_current, grab_status, option_readfile, selection_own, selection_handle, destroy_widget, draw_info, game_pad_list }),
    Group("native_views", "The native views of iOS and Android: the screens, the controls, the alerts, and the photo picker.", .{ ios_alert, ios_app_root, ios_button_new, ios_datepicker_new, ios_image_new, ios_label_new, ios_listscreen_new, ios_navigationstack_new, ios_photos, ios_picker_new, ios_screen_new, ios_segmented_new, ios_slider_new, ios_stack_new, ios_switch_new, ios_tabscreen_new, ios_textfield_new, ios_textview_new, android_alert, android_app_root, android_button_new, android_datepicker_new, android_image_new, android_label_new, android_listscreen_new, android_navigationstack_new, android_photos, android_picker_new, android_screen_new, android_segmented_new, android_stack_new, android_switch_new, android_tabscreen_new, android_textfield_new, android_textview_new, ios_tkscreen_new }),
    Group("platform_more", "The commands of one platform: the title bar, the tabs, and the dock menu of macOS; the backdrop, the jump list, the thumbnail bar, and the file types of Windows; the share sheet; the drop targets; the wasm views; and the accessible name.", .{ accessible_name, mac_dockmenu, mac_lookup, mac_tabbing, mac_titlebar, share_sheet_show, drop_target_register, drop_target_unregister, wasm_item, wasm_run, wasm_view, wasm_widget, win_backdrop, win_fileassoc_add, win_fileassoc_remove, win_jumplist, win_thumbbar }),
};

/// Each call of each group.
pub const list = blk: {
    var all: []const type = &.{};
    for (groups) |g| {
        for (g.calls) |c| all = all ++ .{c};
    }
    break :blk all;
};
