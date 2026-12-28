//! `ttk::style`. Each theme keeps the settings of `configure` and `map`
//! and the layouts that a script set. The settings of the current theme
//! and its parents become one style sheet with the origin `ttk`: a style
//! name `Accent.TButton` is the selector `TButton.Accent`, an option is a
//! CSS property, and each pair of a map is a rule with `:state()`. The
//! settings that the themes of `wish` 8.6.16 have are in each theme too,
//! for `lookup`, and give no rules. The themes `classic`, `default`,
//! `clam`, and `alt` have the geometry of the theme of that name of Tk on
//! X11, for old scripts (`Tk` and `tk_sheet`); `modern` and the themes of
//! `themes.list`, such as Ember, have the modern look.
//!
//! The space of the modern look comes from the spacing scale of its
//! sheet (ztk#1070): in a theme that is not classic, `lookup` of
//! `-padding`, `-margin`, or `-tabmargins` with no setting of the script
//! gives the value of the CSS of a probe widget of the style, in the order
//! of Tk (left top right bottom). `configure` of those options writes a
//! rule, as for the other options.
//!
//! The styles `Heading` and `Item` of Tk, also `Treeview.Heading` and
//! `Treeview.Item` with the classes of a style before them, are the parts
//! `::heading` and `::item` of a Treeview (`elementOf`, ztk#1091): their
//! `lookup` of `-padding` gives the space of the heading and of the cells,
//! and `configure` writes a rule for the part.
//!
//! Each theme owns the elements of `element create` (ztk#885). A name of
//! a layout finds its element in the current theme first, then in each
//! parent (`findElement`), so two themes can use one name for two images.
//! A script of Tk starts in `default`, the root of the parents, and ztk
//! starts in a theme that Tk does not have. An element made in such a
//! current theme is an element of `default` too (`shared`).
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const std = @import("std");
const themes = @import("../themes/themes.zig");
const ztcl = @import("ztcl");
const geom = @import("../base/geom.zig");
const num = @import("../base/num.zig");
const options = @import("../options.zig");
const style_mod = @import("../style.zig");
const App = @import("../app.zig").App;
const widget = @import("../widget.zig");
const Value = ztcl.Value;
const layoutsize = @import("layoutsize.zig");
const scene = @import("../scene.zig");

/// The state names of `ttk`, in the order of `state` with no argument.
pub const state_names = [_][]const u8{ "active", "disabled", "focus", "pressed", "selected", "background", "alternate", "invalid", "readonly", "hover", "user6", "user5", "user4", "user3", "user2", "user1" };

/// The style types of the `ttk` widgets, for the style ".".
pub const types = [_][]const u8{ "TButton", "TCheckbutton", "TRadiobutton", "TLabel", "TFrame", "TLabelframe", "TEntry", "TSeparator", "TSizegrip" };

const Setting = struct { style: []u8, option: []u8, value: []u8, seed: bool };
const Layout = struct { style: []u8, spec: []u8 };

/// The themes of Tk that ztk draws with their geometry.
pub const Tk = enum { classic, default, clam, alt };

const Theme = struct {
    name: []u8,
    parent: ?usize,
    /// The theme of Tk whose look the theme has, or null for the modern look.
    tk: ?Tk,
    /// The theme of `themes.list` that the look draws, or null.
    skin: ?u8 = null,
    /// A theme of `theme create`: it has no settings of its parent.
    made: bool = false,
    conf: std.ArrayListUnmanaged(Setting) = .empty,
    map: std.ArrayListUnmanaged(Setting) = .empty,
    layouts: std.ArrayListUnmanaged(Layout) = .empty,
    /// The elements of `element create` in this theme, in that order.
    elements: std.ArrayListUnmanaged(ThemeElement) = .empty,

    /// True for a theme of ztk that Tk does not have, such as Ember.
    fn ztkOnly(t: *const Theme) bool {
        return t.tk == null and !t.made;
    }

    fn deinit(t: *Theme, gpa: std.mem.Allocator) void {
        for ([_]*std.ArrayListUnmanaged(Setting){ &t.conf, &t.map }) |l| {
            for (l.items) |s| {
                gpa.free(s.style);
                gpa.free(s.option);
                gpa.free(s.value);
            }
            l.deinit(gpa);
        }
        for (t.layouts.items) |l| {
            gpa.free(l.style);
            gpa.free(l.spec);
        }
        t.layouts.deinit(gpa);
        for (t.elements.items) |*e| e.deinit(gpa);
        t.elements.deinit(gpa);
        gpa.free(t.name);
    }
};

/// An element of `ttk::style element create NAME TYPE`. The name is
/// owned. The type `from` has a copy of the image element of its source,
/// or no image when the source is not an image element.
const ThemeElement = struct {
    name: []u8,
    image: ?ImageElement = null,

    fn deinit(e: *ThemeElement, gpa: std.mem.Allocator) void {
        if (e.image) |*img| img.deinit(gpa);
        gpa.free(e.name);
    }
};

/// The image of `ttk::style element create NAME image SPEC`, with its
/// options as ttkImage.c reads them. The strings are owned.
pub const ImageElement = struct {
    /// The base image: the first word of the spec.
    base: []u8,
    /// The spec: the base image, then pairs of a state spec and an image.
    spec: []u8,
    sticky: []u8,
    /// Left, top, right, and bottom: the parts of the image that stay
    /// fixed when it stretches.
    border: [4]i32 = @splat(0),
    /// The space inside the element for its children, -border by default.
    padding: [4]i32 = @splat(0),
    /// The least size, or -1 for the size of the base image.
    width: i32 = -1,
    height: i32 = -1,

    /// Makes `e`, whose strings are empty, a copy of `from`. After an
    /// error, `deinit` frees the strings that `e` has.
    fn copy(e: *ImageElement, gpa: std.mem.Allocator, from: *const ImageElement) !void {
        const own = [_][]u8{ e.base, e.spec, e.sticky };
        e.* = from.*;
        e.base, e.spec, e.sticky = own;
        e.base = try gpa.dupe(u8, from.base);
        e.spec = try gpa.dupe(u8, from.spec);
        e.sticky = try gpa.dupe(u8, from.sticky);
    }

    fn deinit(e: *ImageElement, gpa: std.mem.Allocator) void {
        for ([_][]u8{ e.base, e.spec, e.sticky }) |x| gpa.free(x);
    }

    /// The requested size: -width and -height, else the size of the base
    /// image.
    pub fn size(e: *const ImageElement, app: *App) ?geom.Size {
        const ph = app.images.find(e.base) orelse return null;
        return .{ .w = if (e.width >= 0) e.width else @intCast(ph.width), .h = if (e.height >= 0) e.height else @intCast(ph.height) };
    }
};

pub const Data = struct {
    themes: std.ArrayListUnmanaged(Theme) = .empty,
    current: usize = 0,
    /// Counts each change of a setting or of the theme, so a widget can
    /// cache a value that it read from the style.
    gen: u32 = 0,
    /// The theme of `theme settings` while its script runs.
    target: ?usize = null,
    /// The id of the sheet of the settings, or 0.
    sheet: u32 = 0,
    /// The count of the image elements of all themes. An element is never
    /// deleted before `deinit`.
    image_elements: u32 = 0,
    /// The theme and the index of each element made while its theme was the
    /// current theme and one that Tk does not have, such as Ember. The
    /// theme `default` has these elements too.
    shared: std.ArrayListUnmanaged([2]usize) = .empty,
    /// The bad settings (style, option, and value) that a background error
    /// reported already, owned, so a frame reports each one only once.
    reported: std.StringHashMapUnmanaged(void) = .empty,

    pub fn deinit(d: *Data, gpa: std.mem.Allocator) void {
        var ki = d.reported.keyIterator();
        while (ki.next()) |k| gpa.free(k.*);
        d.reported.deinit(gpa);
        for (d.themes.items) |*t| t.deinit(gpa);
        d.themes.deinit(gpa);
        d.shared.deinit(gpa);
    }

    fn find(d: *const Data, name: []const u8) ?usize {
        for (d.themes.items, 0..) |t, i| if (std.mem.eql(u8, t.name, name)) return i;
        return null;
    }

    /// The theme of `themes.list` of the current theme, such as Ember,
    /// or null.
    pub fn skin(d: *const Data) ?u8 {
        if (d.themes.items.len == 0) return null;
        return d.themes.items[d.current].skin;
    }

    /// True when the current theme has the look of a theme of Tk.
    pub fn classic(d: *const Data) bool {
        return d.tkLook() != null;
    }

    /// The theme of Tk of the look of the current theme, or null.
    pub fn tkLook(d: *const Data) ?Tk {
        if (d.themes.items.len == 0) return null;
        return d.themes.items[d.current].tk;
    }
};

/// The settings of the themes of `wish` 8.6.16: theme, style, `configure`, and `map`.
const seeds = [_][4][]const u8{
    .{ "default", ".", "-selectforeground #ffffff -font TkDefaultFont -foreground #000000 -indicatordiameter 10 -selectbackground #4a6984 -troughcolor #c3c3c3 -background #d9d9d9 -insertwidth 1 -borderwidth 1", "-foreground {disabled #a3a3a3} -background {disabled #d9d9d9 active #ececec}" },
    .{ "default", "TButton", "-relief raised -padding {3 3} -anchor center -width -9 -shiftrelief 1", "-relief {{!disabled pressed} sunken}" },
    .{ "default", "TCheckbutton", "-padding 1 -indicatorrelief sunken -indicatorcolor #ffffff", "-indicatorrelief {alternate raised} -indicatorcolor {pressed #ececec {!disabled alternate} #9fbdd8 {disabled alternate} #c0c0c0 {!disabled selected} #4a6984 {disabled selected} #a3a3a3}" },
    .{ "default", "TRadiobutton", "-padding 1 -indicatorrelief sunken -indicatorcolor #ffffff", "-indicatorrelief {alternate raised} -indicatorcolor {pressed #ececec {!disabled alternate} #9fbdd8 {disabled alternate} #c0c0c0 {!disabled selected} #4a6984 {disabled selected} #a3a3a3}" },
    .{ "default", "TLabelframe", "-relief groove -borderwidth 2", "" },
    .{ "default", "TEntry", "-focuscolor #4a6984 -padding 1 -focuswidth 2 -fieldbackground white", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9}" },
    .{ "default", "Toolbutton", "-relief flat -padding 2", "-relief {disabled flat selected sunken pressed sunken active raised} -background {pressed #c3c3c3 active #ececec}" },
    .{ "default", "ComboboxPopdownFrame", "-relief solid -borderwidth 1", "" },
    .{ "classic", "ComboboxPopdownFrame", "-relief solid -borderwidth 1", "" },
    .{ "alt", "ComboboxPopdownFrame", "-relief solid -borderwidth 1", "" },
    .{ "clam", "ComboboxPopdownFrame", "-relief solid -borderwidth 1", "" },
    .{ "default", "TCombobox", "-focuscolor #4a6984 -padding 1 -focuswidth 1 -fieldbackground white -arrowcolor black -arrowsize 12", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9} -arrowcolor {disabled #a3a3a3}" },
    .{ "default", "TSpinbox", "-focuscolor #4a6984 -padding {2 0 10 0} -focuswidth 1 -fieldbackground white -arrowcolor black -arrowsize 10", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9} -arrowcolor {disabled #a3a3a3}" },
    .{ "default", "TProgressbar", "-background #4a6984", "" },
    .{ "default", "TScale", "-sliderborderwidth 1 -sliderrelief raised", "" },
    .{ "default", "TScrollbar", "-width 12 -arrowsize 12", "-arrowcolor {disabled #a3a3a3}" },
    .{ "default", "TMenubutton", "-padding {10 3} -indicatorborderwidth 1 -relief raised", "" },
    .{ "default", "Treeview", "-focuscolor #4a6984 -foreground #000000 -focuswidth 1 -background #ffffff", "-foreground {disabled #a3a3a3 selected #ffffff} -background {disabled #d9d9d9 selected #4a6984}" },
    .{ "default", "Heading", "-relief raised -font TkHeadingFont", "" },
    .{ "classic", ".", "-highlightthickness 1 -borderwidth 1 -font TkDefaultFont -highlightcolor #d9d9d9 -background #d9d9d9 -selectbackground #c3c3c3 -troughcolor #b3b3b3 -focuswidth 0 -foreground black -selectforeground #000000 -indicatorcolor #d9d9d9 -insertwidth 2", "-highlightcolor {focus black} -foreground {disabled #a3a3a3} -background {disabled #d9d9d9 active #ececec}" },
    .{ "classic", "TButton", "-relief raised -padding {3m 1m} -anchor center -shiftrelief 1", "-relief {{!disabled pressed} sunken}" },
    .{ "classic", "TCheckbutton", "-indicatorrelief raised", "-indicatorrelief {alternate raised  selected sunken  pressed sunken} -indicatorcolor {pressed #d9d9d9 alternate #b05e5e selected #b03060}" },
    .{ "classic", "TRadiobutton", "-indicatorrelief raised", "-indicatorrelief {alternate raised  selected sunken  pressed sunken} -indicatorcolor {pressed #d9d9d9 alternate #b05e5e selected #b03060}" },
    .{ "classic", "TLabelframe", "-relief groove -borderwidth 2", "" },
    .{ "classic", "TEntry", "-font TkTextFont -padding 1 -relief sunken", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9}" },
    .{ "classic", "Toolbutton", "-focussolid 1 -relief flat -padding 2 -shiftrelief 2", "-relief {disabled flat selected sunken pressed sunken active raised} -background {pressed #b3b3b3 active #ececec}" },
    .{ "classic", "TCombobox", "-padding 1 -arrowsize 12", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9}" },
    .{ "classic", "TSpinbox", "-padding {2 0 10 0} -arrowsize 10", "-fieldbackground {readonly #d9d9d9 disabled #d9d9d9}" },
    .{ "classic", "TProgressbar", "-background SteelBlue", "" },
    .{ "classic", "TScale", "-sliderborderwidth 2 -sliderrelief raised", "-sliderrelief {{pressed !disabled} sunken}" },
    .{ "classic", "TScrollbar", "-relief raised -width 12 -arrowsize 12", "-relief {{pressed !disabled} sunken}" },
    .{ "classic", "TMenubutton", "-padding {3m 1m} -indicatorborderwidth 2 -relief raised", "" },
    .{ "classic", "Treeview", "-background #ffffff", "-foreground {disabled #a3a3a3 selected #000000} -background {disabled #d9d9d9 selected #c3c3c3}" },
    .{ "classic", "Heading", "-relief raised -font TkHeadingFont", "" },
};

/// The layouts of the themes: theme, style, and layout. `layouts8` and
/// `layouts9` have the ones that only one level has, and go first.
const layouts = [_][3][]const u8{
    .{ "default", "TButton", "Button.border -sticky nswe -border 1 -children {Button.focus -sticky nswe -children {Button.padding -sticky nswe -children {Button.label -sticky nswe}}}" },
    .{ "default", "TCheckbutton", "Checkbutton.padding -sticky nswe -children {Checkbutton.indicator -side left -sticky {} Checkbutton.focus -side left -sticky w -children {Checkbutton.label -sticky nswe}}" },
    .{ "default", "TRadiobutton", "Radiobutton.padding -sticky nswe -children {Radiobutton.indicator -side left -sticky {} Radiobutton.focus -side left -sticky {} -children {Radiobutton.label -sticky nswe}}" },
    .{ "default", "TLabel", "Label.border -sticky nswe -border 1 -children {Label.padding -sticky nswe -border 1 -children {Label.label -sticky nswe}}" },
    .{ "default", "TFrame", "Frame.border -sticky nswe" },
    .{ "default", "TLabelframe", "Labelframe.border -sticky nswe" },
    .{ "default", "TEntry", "Entry.field -sticky nswe -border 1 -children {Entry.padding -sticky nswe -children {Entry.textarea -sticky nswe}}" },
    .{ "default", "TSeparator", "Separator.separator -sticky nswe" },
    .{ "default", "Horizontal.TSeparator", "Separator.separator -sticky nswe" },
    .{ "default", "Vertical.TSeparator", "Separator.separator -sticky nswe" },
    .{ "default", "TSizegrip", "Sizegrip.sizegrip -side bottom -sticky se" },
    .{ "default", "ComboboxPopdownFrame", "ComboboxPopdownFrame.border -sticky nswe" },
    .{ "default", "Toolbutton", "Toolbutton.border -sticky nswe -children {Toolbutton.focus -sticky nswe -children {Toolbutton.padding -sticky nswe -children {Toolbutton.label -sticky nswe}}}" },
    .{ "default", "TMenubutton", "Menubutton.border -sticky nswe -children {Menubutton.focus -sticky nswe -children {Menubutton.indicator -side right -sticky {} Menubutton.padding -sticky we -children {Menubutton.label -side left -sticky {}}}}" },
    .{ "default", "Horizontal.TScale", "Horizontal.Scale.focus -sticky nswe -children {Horizontal.Scale.padding -sticky nswe -children {Horizontal.Scale.trough -sticky nswe -children {Horizontal.Scale.slider -side left -sticky {}}}}" },
    .{ "default", "TCombobox", "Combobox.field -sticky nswe -children {Combobox.downarrow -side right -sticky ns Combobox.padding -sticky nswe -children {Combobox.textarea -sticky nswe}}" },
    .{ "default", "TSpinbox", "Spinbox.field -side top -sticky we -children {null -side right -sticky {} -children {Spinbox.uparrow -side top -sticky e Spinbox.downarrow -side bottom -sticky e} Spinbox.padding -sticky nswe -children {Spinbox.textarea -sticky nswe}}" },
    .{ "default", "Horizontal.TProgressbar", "Horizontal.Progressbar.trough -sticky nswe -children {Horizontal.Progressbar.pbar -side left -sticky ns}" },
    .{ "default", "Vertical.TProgressbar", "Vertical.Progressbar.trough -sticky nswe -children {Vertical.Progressbar.pbar -side bottom -sticky we}" },
    // The types of progress bar of ztk (#2447).
    .{ "default", "Horizontal.Ring.TProgressbar", "Ring.Progressbar.trough -sticky nswe -children {Ring.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Vertical.Ring.TProgressbar", "Ring.Progressbar.trough -sticky nswe -children {Ring.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Horizontal.Spinner.TProgressbar", "Spinner.Progressbar.trough -sticky nswe -children {Spinner.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Vertical.Spinner.TProgressbar", "Spinner.Progressbar.trough -sticky nswe -children {Spinner.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Segments.Horizontal.TProgressbar", "Segments.Progressbar.trough -sticky nswe -children {Segments.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Segments.Vertical.TProgressbar", "Segments.Progressbar.trough -sticky nswe -children {Segments.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Line.Horizontal.TProgressbar", "Line.Progressbar.trough -sticky nswe -children {Line.Progressbar.pbar -sticky nswe}" },
    .{ "default", "Horizontal.TScrollbar", "Horizontal.Scrollbar.trough -sticky we -children {Horizontal.Scrollbar.leftarrow -side left -sticky {} Horizontal.Scrollbar.rightarrow -side right -sticky {} Horizontal.Scrollbar.thumb -sticky nswe}" },
    .{ "default", "Vertical.TScrollbar", "Vertical.Scrollbar.trough -sticky ns -children {Vertical.Scrollbar.uparrow -side top -sticky {} Vertical.Scrollbar.downarrow -side bottom -sticky {} Vertical.Scrollbar.thumb -sticky nswe}" },
    .{ "default", "Vertical.TScale", "Vertical.Scale.focus -sticky nswe -children {Vertical.Scale.padding -sticky nswe -children {Vertical.Scale.trough -sticky nswe -children {Vertical.Scale.slider -side top -sticky {}}}}" },
    // The layouts of ttk::toggleswitch of Tk 9.1, with the elements of ztk.
    .{ "default", "Toggleswitch1", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -sticky {} -children {Toggleswitch.slider -side left -sticky {}}}}" },
    .{ "default", "Toggleswitch2", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -sticky {} -children {Toggleswitch.slider -side left -sticky {}}}}" },
    .{ "default", "Toggleswitch3", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -sticky {} -children {Toggleswitch.slider -side left -sticky {}}}}" },
    .{ "default", "ToggleswitchEx1", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -side right -sticky {} -children {Toggleswitch.slider -side left -sticky {}} Toggleswitch.label -side left -sticky {}}}" },
    .{ "default", "ToggleswitchEx2", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -side right -sticky {} -children {Toggleswitch.slider -side left -sticky {}} Toggleswitch.label -side left -sticky {}}}" },
    .{ "default", "ToggleswitchEx3", "Toggleswitch.focus -sticky nswe -children {Toggleswitch.padding -sticky nswe -children {Toggleswitch.trough -side right -sticky {} -children {Toggleswitch.slider -side left -sticky {}} Toggleswitch.label -side left -sticky {}}}" },
    .{ "classic", "TButton", "Button.highlight -sticky nswe -children {Button.border -sticky nswe -border 1 -children {Button.padding -sticky nswe -children {Button.label -sticky nswe}}}" },
    .{ "default", "TNotebook", "Notebook.client -sticky nswe" },
    .{ "default", "Treeview", "Treeview.field -sticky nswe -border 1 -children {Treeview.padding -sticky nswe -children {Treeview.treearea -sticky nswe}}" },
    .{ "default", "Item", "Treeitem.padding -sticky nswe -children {Treeitem.indicator -side left -sticky {} Treeitem.image -side left -sticky {} Treeitem.text -sticky nswe}" },
    .{ "default", "TPanedwindow", "Panedwindow.background -sticky {}" },
    .{ "default", "Label", "Label.fill -sticky nswe -children {Label.text -sticky nswe}" },
    .{ "classic", "TCheckbutton", "Checkbutton.highlight -sticky nswe -children {Checkbutton.border -sticky nswe -children {Checkbutton.padding -sticky nswe -children {Checkbutton.indicator -side left -sticky {} Checkbutton.label -side left -sticky nswe}}}" },
    .{ "classic", "TRadiobutton", "Radiobutton.highlight -sticky nswe -children {Radiobutton.border -sticky nswe -children {Radiobutton.padding -sticky nswe -children {Radiobutton.indicator -side left -sticky {} Radiobutton.label -side left -sticky nswe}}}" },
    .{ "classic", "TMenubutton", "Menubutton.highlight -sticky nswe -children {Menubutton.border -sticky nswe -children {Menubutton.indicator -side right -sticky {} Menubutton.padding -sticky we -children {Menubutton.label -sticky {}}}}" },
    .{ "classic", "TEntry", "Entry.highlight -sticky nswe -children {Entry.field -sticky nswe -border 1 -children {Entry.padding -sticky nswe -children {Entry.textarea -sticky nswe}}}" },
    .{ "clam", "TCombobox", "Combobox.downarrow -side right -sticky ns Combobox.field -sticky nswe -children {Combobox.padding -sticky nswe -children {Combobox.textarea -sticky nswe}}" },
};

/// The layouts of `wish` 8.6 that `wish` 9.1 does not have.
const layouts8 = [_][3][]const u8{
    .{ "default", "Toolbutton", "Toolbutton.border -sticky nswe -children {Toolbutton.padding -sticky nswe -children {Toolbutton.label -sticky nswe}}" },
    .{ "default", "Tab", "Notebook.tab -sticky nswe -children {Notebook.padding -side top -sticky nswe -children {Notebook.focus -side top -sticky nswe -children {Notebook.label -side top -sticky {}}}}" },
    .{ "default", "Cell", "Treedata.padding -sticky nswe -children {Treeitem.text -sticky nswe}" },
    .{ "default", "Heading", "Treeheading.cell -sticky nswe Treeheading.border -sticky nswe -children {Treeheading.padding -sticky nswe -children {Treeheading.image -side right -sticky {} Treeheading.text -sticky we}}" },
    .{ "default", "Row", "Treeitem.row -sticky nswe" },
    .{ "default", "Horizontal.Sash", "Sash.hsash -sticky we" },
    .{ "default", "Vertical.Sash", "Sash.vsash -sticky ns" },
    .{ "default", "Horizontal.TScale", "Horizontal.Scale.trough -sticky nswe -children {Horizontal.Scale.slider -side left -sticky {}}" },
    .{ "default", "Vertical.TScale", "Vertical.Scale.trough -sticky nswe -children {Vertical.Scale.slider -side top -sticky {}}" },
    .{ "classic", "Tab", "Notebook.tab -sticky nswe -children {Notebook.padding -sticky nswe -children {Notebook.label -sticky nswe}}" },
    .{ "clam", "Horizontal.Sash", "Sash.hsash -sticky nswe -children {Sash.hgrip -sticky nswe}" },
    .{ "clam", "Vertical.Sash", "Sash.vsash -sticky nswe -children {Sash.vgrip -sticky nswe}" },
};

/// The layouts of `wish` 9.1 that `wish` 8.6 does not have.
const layouts9 = [_][3][]const u8{
    .{ "default", "Tab", "Notebook.tab -sticky nswe -children {Notebook.padding -sticky nswe -children {Notebook.focus -sticky nswe -children {Notebook.label -sticky nswe}}}" },
    .{ "default", "Cell", "Treedata.padding -sticky nswe -children {Treeitem.image -side left -sticky {} Treeitem.text -sticky nswe}" },
    .{ "default", "Heading", "Treeheading.cell -sticky nswe Treeheading.border -sticky nswe -children {Treeheading.padding -sticky nswe -children {Treeheading.image -side right -sticky {} Treeheading.indicator -side right -sticky {} Treeheading.text -sticky we}}" },
    .{ "default", "Row", "Treeitem.focus -sticky nswe -children {Treeitem.padding -sticky nswe -children {Treeitem.row -sticky nswe}}" },
    .{ "default", "Separator", "Treeitem.separator -sticky nswe" },
    .{ "default", "Horizontal.Sash", "Sash.hsash -sticky nswe -children {Sash.hgrip -sticky nswe}" },
    .{ "default", "Vertical.Sash", "Sash.vsash -sticky nswe -children {Sash.vgrip -sticky nswe}" },
    .{ "default", "Horizontal.TProgressbar", "Horizontal.Progressbar.trough -sticky nswe -children {Horizontal.Progressbar.pbar -side left -sticky ns Horizontal.Progressbar.ctext -side left -sticky {}}" },
    .{ "default", "Horizontal.TScrollbar", "Horizontal.Scrollbar.trough -sticky we -children {Horizontal.Scrollbar.leftarrow -side left -sticky ns Horizontal.Scrollbar.rightarrow -side right -sticky ns Horizontal.Scrollbar.thumb -sticky nswe}" },
    .{ "default", "Vertical.TScrollbar", "Vertical.Scrollbar.trough -sticky ns -children {Vertical.Scrollbar.uparrow -side top -sticky we Vertical.Scrollbar.downarrow -side bottom -sticky we Vertical.Scrollbar.thumb -sticky nswe}" },
    .{ "classic", "Toolbutton", "Toolbutton.focus -sticky nswe -children {Toolbutton.border -sticky nswe -children {Toolbutton.padding -sticky nswe -children {Toolbutton.label -sticky nswe}}}" },
    .{ "classic", "TCombobox", "Combobox.highlight -sticky nswe -children {Combobox.field -sticky nswe -children {Combobox.downarrow -side right -sticky ns Combobox.padding -sticky nswe -children {Combobox.textarea -sticky nswe}}}" },
    .{ "classic", "TSpinbox", "Spinbox.highlight -sticky nswe -children {Spinbox.field -sticky nswe -children {null -side right -sticky {} -children {Spinbox.uparrow -side top -sticky e Spinbox.downarrow -side bottom -sticky e} Spinbox.padding -sticky nswe -children {Spinbox.textarea -sticky nswe}}}" },
    .{ "classic", "Treeview", "Treeview.highlight -sticky nswe -children {Treeview.field -sticky nswe -border 1 -children {Treeview.padding -sticky nswe -children {Treeview.treearea -sticky nswe}}}" },
    .{ "classic", "Horizontal.Sash", "Sash.hsash -sticky we" },
    .{ "classic", "Vertical.Sash", "Sash.vsash -sticky ns" },
    .{ "classic", "Horizontal.TScale", "Horizontal.Scale.highlight -sticky nswe -children {Horizontal.Scale.trough -sticky nswe -children {Horizontal.Scale.slider -side left -sticky {}}}" },
    .{ "classic", "Vertical.TScale", "Vertical.Scale.highlight -sticky nswe -children {Vertical.Scale.trough -sticky nswe -children {Vertical.Scale.slider -side top -sticky {}}}" },
};

/// The layouts of themes that Tk has at the level of the interpreter, the
/// ones of the level first.
fn tkLayouts(nine: bool) [2][]const [3][]const u8 {
    return .{ if (nine) &layouts9 else &layouts8, &layouts };
}

/// The elements of the default theme and their options, from `wish` 8.6.16.
const elements = [_][2][]const u8{
    .{ "", "" },
    .{ "Checkbutton.indicator", "-background -indicatorcolor -indicatorrelief -indicatordiameter -indicatormargin -borderwidth" },
    .{ "Combobox.downarrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "Menubutton.indicator", "-background -indicatorwidth -indicatorheight -indicatorborderwidth -indicatorrelief -indicatormargin" },
    .{ "Radiobutton.indicator", "-background -indicatorcolor -indicatorrelief -indicatordiameter -indicatormargin -borderwidth" },
    .{ "Spinbox.downarrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "Spinbox.uparrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "Treeheading.cell", "-background -rownumber" },
    .{ "Treeitem.indicator", "-foreground -indicatorsize -indicatormargins" },
    .{ "Treeitem.row", "-background -rownumber" },
    .{ "arrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "background", "-background" },
    .{ "border", "-background -borderwidth -relief" },
    .{ "client", "-borderwidth -background -highlight -highlightcolor" },
    .{ "downarrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "field", "-fieldbackground -borderwidth -focuswidth -focuscolor" },
    .{ "fill", "-background" },
    .{ "focus", "-focuscolor -focusthickness -focussolid" },
    .{ "hsash", "-sashthickness" },
    .{ "hseparator", "-orient -background" },
    .{ "image", "-image -stipple -background" },
    .{ "indicator", "" },
    .{ "label", "-compound -space -text -font -foreground -underline -width -anchor -justify -wraplength -embossed -image -stipple -background" },
    .{ "leftarrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "padding", "-padding -relief -shiftrelief" },
    .{ "pbar", "-orient -thickness -barsize -pbarrelief -borderwidth -background" },
    .{ "rightarrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "separator", "-orient -background" },
    .{ "sizegrip", "-background" },
    .{ "slider", "-sliderlength -sliderthickness -sliderrelief -sliderborderwidth -background -orient" },
    .{ "tab", "-borderwidth -background -highlight -highlightcolor" },
    .{ "text", "-text -font -foreground -underline -width -anchor -justify -wraplength -embossed" },
    .{ "textarea", "-font -width" },
    .{ "thumb", "-orient -width -relief -background -borderwidth" },
    .{ "treearea", "" },
    .{ "trough", "-borderwidth -troughcolor -troughrelief" },
    .{ "uparrow", "-arrowsize -arrowcolor -background -borderwidth -relief" },
    .{ "vsash", "-sashthickness" },
    .{ "vseparator", "-orient -background" },
};

fn data(app: *App) *Data {
    return &app.ttk;
}

/// Makes the themes of `wish` with their settings.
pub fn setup(app: *App) !void {
    const d = data(app);
    const gpa = app.gpa;
    const names = [_][]const u8{ "clam", "alt", "default", "classic" };
    for (names) |n| {
        const parent: ?usize = if (std.mem.eql(u8, n, "default")) null else d.find("default");
        const owned = try gpa.dupe(u8, n);
        errdefer gpa.free(owned);
        try d.themes.append(gpa, .{ .name = owned, .parent = parent, .tk = std.meta.stringToEnum(Tk, n) });
    }
    // The themes of ztk over the modern sheet, such as Ember.
    for (themes.list, 0..) |th, k| {
        const owned = try gpa.dupe(u8, th.name);
        errdefer gpa.free(owned);
        try d.themes.append(gpa, .{ .name = owned, .parent = d.find("default"), .tk = null, .skin = @intCast(k) });
    }
    // `modern`: the modern sheet with the sheet of the platform.
    const modern = try gpa.dupe(u8, "modern");
    d.themes.append(gpa, .{ .name = modern, .parent = d.find("default"), .tk = null }) catch |e| {
        gpa.free(modern);
        return e;
    };
    // `clam` and `alt` come before `default` in the list, as in `wish`.
    d.themes.items[0].parent = 2;
    d.themes.items[1].parent = 2;
    // The first theme follows the look of App.init: ember, or modern.
    d.current = if (app.skin) |k| d.find(themes.list[k].name).? else d.find("modern").?;
    const it = app.it;
    for (seeds) |row| {
        const t = d.find(row[0]).?;
        const conf = try it.list(.{ .str = row[2] });
        var i: usize = 0;
        while (i + 1 < conf.len) : (i += 2) try put(app, &d.themes.items[t].conf, row[1], try it.str(conf[i]), try it.str(conf[i + 1]), true);
        const map = try it.list(.{ .str = row[3] });
        i = 0;
        while (i + 1 < map.len) : (i += 2) try put(app, &d.themes.items[t].map, row[1], try it.str(map[i]), try it.str(map[i + 1]), true);
    }
}

fn put(app: *App, list: *std.ArrayListUnmanaged(Setting), st: []const u8, opt: []const u8, value: []const u8, seed: bool) !void {
    const gpa = app.gpa;
    data(app).gen +%= 1;
    for (list.items) |*s| if (std.mem.eql(u8, s.style, st) and std.mem.eql(u8, s.option, opt)) {
        const v = try gpa.dupe(u8, value);
        gpa.free(s.value);
        s.value = v;
        s.seed = seed;
        return;
    };
    const s1 = try gpa.dupe(u8, st);
    errdefer gpa.free(s1);
    const o1 = try gpa.dupe(u8, opt);
    errdefer gpa.free(o1);
    const v1 = try gpa.dupe(u8, value);
    errdefer gpa.free(v1);
    try list.append(gpa, .{ .style = s1, .option = o1, .value = v1, .seed = seed });
}

fn get(list: []const Setting, st: []const u8, opt: []const u8) ?[]const u8 {
    for (list) |s| if (std.mem.eql(u8, s.style, st) and std.mem.eql(u8, s.option, opt)) return s.value;
    return null;
}

// ---- states ----

/// The index of a state name in `state_names`.
pub fn stateIndex(name: []const u8) ?usize {
    for (state_names, 0..) |n, i| if (std.mem.eql(u8, n, name)) return i;
    return null;
}

pub const Spec = struct { on: u16 = 0, off: u16 = 0 };

/// Parses a state spec: a list of names, each with an optional `!`.
pub fn parseSpec(it: *ztcl.Interp, v: Value) ztcl.Error!Spec {
    var sp: Spec = .{};
    for (try it.list(v)) |e| {
        const word = try it.str(e);
        const neg = word.len > 0 and word[0] == '!';
        const name = if (neg) word[1..] else word;
        const i = stateIndex(name) orelse return options.failCode(it, "TTK VALUE STATE", null, "Invalid state name {s}", .{name});
        const bit = @as(u16, 1) << @intCast(i);
        if (neg) sp.off |= bit else sp.on |= bit;
    }
    return sp;
}

pub fn specMatches(sp: Spec, bits: u16) bool {
    return bits & sp.on == sp.on and bits & sp.off == 0;
}

// ---- the style sheet ----

fn validIdent(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and c != '-' and c != '_') return false;
    return true;
}

/// The Treeview and the part of a style of an element of Tk: `Heading`,
/// `Item`, and `PREFIX.Treeview.Heading`.
const Element = struct { st: []const u8, part: []const u8 };

fn elementOf(a: std.mem.Allocator, st: []const u8) !?Element {
    const table = [_][2][]const u8{ .{ "Heading", "heading" }, .{ "Item", "item" } };
    for (table) |e| {
        if (std.mem.eql(u8, st, e[0])) return .{ .st = "Treeview", .part = e[1] };
        const full = try std.mem.concat(a, u8, &.{ "Treeview.", e[0] });
        if (std.mem.endsWith(u8, st, full)) {
            const prefix = st[0 .. st.len - full.len];
            return .{ .st = try std.mem.concat(a, u8, &.{ prefix, "Treeview" }), .part = e[1] };
        }
    }
    return null;
}

/// Writes the selector of a style, with the text `tail` after each compound.
fn selector(out: *std.ArrayListUnmanaged(u8), a: std.mem.Allocator, st: []const u8, tail: []const u8) !bool {
    if (std.mem.eql(u8, st, ".")) {
        for (types, 0..) |t, i| {
            if (i > 0) try out.appendSlice(a, ", ");
            try out.print(a, "{s}{s}", .{ t, tail });
        }
        return true;
    }
    const dot = std.mem.lastIndexOfScalar(u8, st, '.');
    const ty = if (dot) |i| st[i + 1 ..] else st;
    if (!validIdent(ty)) return false;
    try out.appendSlice(a, ty);
    if (dot) |end| {
        var parts = std.mem.splitScalar(u8, st[0..end], '.');
        while (parts.next()) |p| {
            if (!validIdent(p)) return false;
            try out.print(a, ".{s}", .{p});
        }
    }
    try out.appendSlice(a, tail);
    return true;
}

fn isField(st: []const u8) bool {
    return std.mem.endsWith(u8, st, "TEntry") or std.mem.endsWith(u8, st, "TCombobox") or std.mem.endsWith(u8, st, "TSpinbox");
}

fn colorText(buf: *[7]u8, v: []const u8) ?[]const u8 {
    const c = geom.Color.parseTk(v) orelse return null;
    return c.formatTk(buf);
}

/// The CSS declaration of one option for its part, and one for the
/// part `::tabs` of a notebook.
const Decl = struct { part: []const u8, text: []const u8, tabs: []const u8 = "" };

/// The CSS of a value of `-tabposition`: the declarations of the
/// notebook and of its `::tabs`, or null for a value that Tk refuses.
pub fn tabPlacement(v: []const u8) ?struct { root: []const u8, tabs: []const u8 } {
    if (v.len == 0 or v.len > 2) return null;
    const vert = v[0] == 'e' or v[0] == 'w';
    if (!vert and v[0] != 'n' and v[0] != 's') return null;
    const root: []const u8 = switch (v[0]) {
        'n' => "flex-direction: column;",
        's' => "flex-direction: column-reverse;",
        'w' => "flex-direction: row;",
        else => "flex-direction: row-reverse;",
    };
    const at: u8 = if (v.len == 2) v[1] else 0;
    const start: u8 = if (vert) 'n' else 'w';
    const end: u8 = if (vert) 's' else 'e';
    if (at == 0) return .{ .root = root, .tabs = if (vert) "flex-direction: column; justify-content: center;" else "flex-direction: row; justify-content: center;" };
    if (at == start) return .{ .root = root, .tabs = if (vert) "flex-direction: column; justify-content: flex-start;" else "flex-direction: row; justify-content: flex-start;" };
    if (at == end) return .{ .root = root, .tabs = if (vert) "flex-direction: column; justify-content: flex-end;" else "flex-direction: row; justify-content: flex-end;" };
    return null;
}

/// The CSS declaration and the part of one option, or null for an option with no CSS form.
fn declOf(it: *ztcl.Interp, a: std.mem.Allocator, st: []const u8, opt: []const u8, v: []const u8) !?Decl {
    var buf: [7]u8 = undefined;
    const eq = std.mem.eql;
    if (eq(u8, opt, "-foreground")) {
        const c = colorText(&buf, v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "color: {s};", .{c}) };
    }
    if ((eq(u8, opt, "-background") and !isField(st)) or (eq(u8, opt, "-fieldbackground") and isField(st))) {
        const c = colorText(&buf, v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "background-color: {s};", .{c}) };
    }
    if (eq(u8, opt, "-bordercolor")) {
        const c = colorText(&buf, v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "border-color: {s};", .{c}) };
    }
    if (eq(u8, opt, "-indicatorcolor")) {
        const c = colorText(&buf, v) orelse return null;
        return .{ .part = "::indicator", .text = try std.fmt.allocPrint(a, "background-color: {s};", .{c}) };
    }
    if (eq(u8, opt, "-borderwidth")) {
        const px = options.parsePixels(v, 96.0 / 72.0) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "border-width: {d}px;", .{@max(px, 0)}) };
    }
    if (eq(u8, opt, "-relief")) {
        if (eq(u8, v, "flat")) return .{ .part = "", .text = "border-style: solid; border-color: transparent;" };
        const r = style_mod.reliefOf(v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "border-style: {s};", .{@tagName(r)}) };
    }
    if (eq(u8, opt, "-padding")) {
        const p = style_mod.parsePadding(v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "padding: {d}px {d}px {d}px {d}px;", .{ p.top, p.right, p.bottom, p.left }) };
    }
    if (eq(u8, opt, "-margin")) {
        const p = style_mod.parsePadding(v) orelse return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "margin: {d}px {d}px {d}px {d}px;", .{ p.top, p.right, p.bottom, p.left }) };
    }
    if (eq(u8, opt, "-tabposition") and std.mem.endsWith(u8, st, "TNotebook")) {
        // The first letter is the side of the tabs, and the second is
        // the end of that side where the row starts, as TabPlacement of
        // Tk's ttkNotebook.c reads it. One letter centers the row.
        const tp = tabPlacement(v) orelse return null;
        return .{ .part = "", .text = tp.root, .tabs = tp.tabs };
    }
    if (eq(u8, opt, "-tabmargins") and std.mem.endsWith(u8, st, "TNotebook")) {
        const p = style_mod.parsePadding(v) orelse return null;
        return .{ .part = "::tabs", .text = try std.fmt.allocPrint(a, "padding: {d}px {d}px {d}px {d}px;", .{ p.top, p.right, p.bottom, p.left }) };
    }
    if (eq(u8, opt, "-font")) {
        const words = it.list(.{ .str = v }) catch return null;
        var fam: []const u8 = undefined;
        var size: i32 = undefined;
        var bold = false;
        if (words.len < 2) {
            // One word is a named font, such as `TkDefaultFont` or a font
            // of `font create`: `font actual` gives its family, size, and
            // weight. A later `font configure` makes the sheet again
            // (`fontChanged`).
            const script = try std.fmt.allocPrint(a, "font actual {s}", .{try it.str(try ztcl.value.newList(a, &.{.{ .str = v }}))});
            const actual = it.eval(script) catch return null;
            const pairs = it.list(actual) catch return null;
            var have_family = false;
            var have_size = false;
            var k: usize = 0;
            while (k + 1 < pairs.len) : (k += 2) {
                const key = try it.str(pairs[k]);
                const val = try it.str(pairs[k + 1]);
                if (eq(u8, key, "-family")) {
                    fam = try a.dupe(u8, val);
                    have_family = true;
                } else if (eq(u8, key, "-size")) {
                    size = std.fmt.parseInt(i32, val, 10) catch return null;
                    have_size = true;
                } else if (eq(u8, key, "-weight")) {
                    bold = eq(u8, val, "bold");
                }
            }
            if (!have_family or !have_size) return null;
        } else {
            fam = try it.str(words[0]);
            size = std.fmt.parseInt(i32, try it.str(words[1]), 10) catch return null;
            for (words[2..]) |wd| if (eq(u8, try it.str(wd), "bold")) {
                bold = true;
            };
        }
        const size64: i64 = size;
        const px = num.px(if (size < 0) -size64 else @divTrunc(size64 * 4 + 1, 3));
        if (!validIdent(std.mem.trim(u8, fam, " ")) and std.mem.indexOfAny(u8, fam, "\";{}") != null) return null;
        return .{ .part = "", .text = try std.fmt.allocPrint(a, "font-family: \"{s}\"; font-size: {d}px; font-weight: {s};", .{ fam, px, if (bold) "700" else "400" }) };
    }
    return null;
}

/// True when the option of a style holds a color. Tk reads such an option
/// with Ttk_GetColorFromObj (ttkTheme.c) and Tk_GetColorFromObj (tkColor.c),
/// so the name of an option says it: `-foreground`, `-bordercolor`, and so on.
fn isColorOption(opt: []const u8) bool {
    const e = std.mem.endsWith;
    return e(u8, opt, "color") or e(u8, opt, "background") or e(u8, opt, "foreground") or std.mem.eql(u8, opt, "-focusfill");
}

/// The message of Tk for a bad color or font value, or null when it is good.
fn badMessage(app: *App, opt: []const u8, v: []const u8) ?[]const u8 {
    if (v.len == 0) return null;
    const it = app.it;
    if (isColorOption(opt)) {
        if (geom.Color.parseTk(v) == null) return std.fmt.allocPrint(it.alloc(), "unknown color name \"{s}\"", .{v}) catch null;
    } else if (std.mem.eql(u8, opt, "-font")) {
        const saved = it.result;
        defer it.result = saved;
        @import("../fontcmd.zig").check(app, v) catch return it.str(it.result) catch null;
    }
    return null;
}

/// True when a widget that is mapped uses a setting of the style `st`:
/// Ttk_GetStyle and Ttk_QueryStyle (ttkTheme.c) look a setting up in the
/// style of the widget, then in each parent style (`A.B.TButton`, then
/// `B.TButton`, then `TButton`), then in `.`.
fn styleUsed(w: *const widget.Widget, st: []const u8) bool {
    if (w.class.ttk and w.mapped) {
        const ws = if (w.ttkStyle().len > 0) w.ttkStyle() else w.tk_class;
        if (std.mem.eql(u8, st, ".") or std.mem.eql(u8, ws, st)) return true;
        if (ws.len > st.len and ws[ws.len - st.len - 1] == '.' and std.mem.endsWith(u8, ws, st)) return true;
    }
    for (w.children.items) |c| if (styleUsed(c, st)) return true;
    return false;
}

/// Gives each bad color or font of a style that a mapped widget uses to
/// the handler of background errors, once. Tk finds a bad value only when
/// it draws an element of such a widget (the element draw procs of
/// ttkDefaultTheme.c call Ttk_QueryStyle), so a style that no widget uses
/// gives no error. A frame calls it.
pub fn reportBad(app: *App) void {
    const d = data(app);
    const root = app.root orelse return;
    var t: ?usize = d.current;
    var depth: usize = 0;
    while (t) |i| : (t = d.themes.items[i].parent) {
        depth += 1;
        if (depth > 16) break;
        for (d.themes.items[i].conf.items) |s| {
            if (s.seed) continue;
            const m = badMessage(app, s.option, s.value) orelse continue;
            const key = std.fmt.allocPrint(app.gpa, "{s}\x00{s}\x00{s}", .{ s.style, s.option, s.value }) catch return;
            if (d.reported.contains(key) or !styleUsed(root, s.style)) {
                app.gpa.free(key);
                continue;
            }
            d.reported.put(app.gpa, key, {}) catch {
                app.gpa.free(key);
                return;
            };
            _ = app.it.fail("{s}", .{m}) catch {};
            app.backgroundError(error.TclError);
        }
    }
}

/// The settings of the current theme and its parents, as CSS.
fn sheetText(app: *App, a: std.mem.Allocator) ![]const u8 {
    const d = data(app);
    const it = app.it;
    var chain: [16]usize = undefined;
    var n: usize = 0;
    var t: ?usize = d.current;
    while (t) |i| : (t = d.themes.items[i].parent) {
        if (n == chain.len) break;
        chain[n] = i;
        n += 1;
    }
    var out: std.ArrayListUnmanaged(u8) = .empty;
    // The parents first, so the settings of a child theme come later and win.
    var k = n;
    while (k > 0) {
        k -= 1;
        const th = &d.themes.items[chain[k]];
        // The style "." first, so the settings of a style win over it.
        for ([_]bool{ true, false }) |root| {
            for (th.conf.items) |s| {
                if (s.seed or std.mem.eql(u8, s.style, ".") != root) continue;
                const dc = (try declOf(it, a, s.style, s.option, s.value)) orelse continue;
                if (try elementOf(a, s.style)) |e| {
                    if (dc.part.len > 0) continue;
                    if (!try selector(&out, a, e.st, try std.mem.concat(a, u8, &.{ "::", e.part }))) continue;
                } else if (!try selector(&out, a, s.style, dc.part)) continue;
                try out.print(a, " {{ {s} }}\n", .{dc.text});
                if (dc.tabs.len > 0 and try selector(&out, a, s.style, "::tabs")) try out.print(a, " {{ {s} }}\n", .{dc.tabs});
            }
            for (th.map.items) |s| {
                if (s.seed or std.mem.eql(u8, s.style, ".") != root) continue;
                const pairs = it.list(.{ .str = s.value }) catch continue;
                // The first pair that matches wins in Tk, and the last rule wins in CSS.
                var p = pairs.len / 2;
                while (p > 0) {
                    p -= 1;
                    const dc = (try declOf(it, a, s.style, s.option, try it.str(pairs[2 * p + 1]))) orelse continue;
                    var tail: std.ArrayListUnmanaged(u8) = .empty;
                    for (try it.list(pairs[2 * p])) |e| try tail.print(a, ":state({s})", .{try it.str(e)});
                    try tail.appendSlice(a, dc.part);
                    if (!try selector(&out, a, s.style, tail.items)) continue;
                    try out.print(a, " {{ {s} }}\n", .{dc.text});
                }
            }
        }
    }
    return out.items;
}

/// Makes the sheet again after a change of a named font, when a `-font`
/// setting of a style names a font: the sheet has the size and the
/// family that the font had when the sheet was made.
pub fn fontChanged(app: *App) void {
    const d = data(app);
    for (d.themes.items) |t| for (t.conf.items) |s| {
        if (std.mem.eql(u8, s.option, "-font") and std.mem.indexOfAny(u8, s.value, " \t{") == null) {
            d.gen +%= 1;
            rebuild(app) catch {};
            return;
        }
    };
}

/// A change of the colors of the system of Windows (ztk#2521): the sheet
/// holds each color of a setting as #rrggbb, so a setting that names a
/// color of the system, such as `-background SystemHighlight`, needs the
/// sheet made again. A seed is no part of the sheet.
pub fn systemColorsChanged(app: *App) void {
    const d = data(app);
    for (d.themes.items) |t| for ([_][]const Setting{ t.conf.items, t.map.items }) |list| for (list) |s| {
        if (s.seed or std.ascii.findIgnoreCase(s.value, "system") == null) continue;
        d.gen +%= 1;
        rebuild(app) catch {};
        return;
    };
}

/// Makes the sheet of the settings again, and the theme sheets when the look changed.
pub fn rebuild(app: *App) !void {
    const d = data(app);
    var arena = std.heap.ArenaAllocator.init(app.gpa);
    defer arena.deinit();
    const text = try sheetText(app, arena.allocator());
    if (d.sheet != 0) app.styles.remove(d.sheet);
    d.sheet = 0;
    if (text.len > 0) d.sheet = try app.styles.add(.ttk, "ttk", text);
    // A setting that the sheet does not hold, such as the -textangle of a
    // tab, still restyles each widget, for its `restyled` hook.
    app.styles.generation +%= 1;
    try app.setLook(d.tkLook(), d.skin());
}

// ---- the command ----

/// The word of `list` that `word` names, or a unique prefix of it.
pub fn pick(it: *ztcl.Interp, word: []const u8, list: []const []const u8, what: []const u8) ztcl.Error!usize {
    // The full word first, with a check of the length: a call gives it
    // most of the time, and it wins over the words that it starts.
    for (list, 0..) |w, i| {
        if (w.len == word.len and std.mem.eql(u8, w, word)) return i;
    }
    var found: ?usize = null;
    for (list, 0..) |w, i| {
        if (word.len > 0 and std.mem.startsWith(u8, w, word)) {
            if (found != null) {
                found = null;
                break;
            }
            found = i;
        }
    }
    if (found) |f| return f;
    // As Tcl_GetIndexFromObj: "ambiguous" for an empty word or a prefix of
    // more than one name, and the code TCL LOOKUP INDEX with the name of
    // the kind of word.
    if (std.mem.startsWith(u8, what, "bad ")) {
        const kind = what[4..];
        var n: usize = 0;
        for (list) |x| {
            if (std.mem.startsWith(u8, x, word)) n += 1;
        }
        const head = if (n > 1) "ambiguous" else "bad";
        return it.failWords(&.{ "TCL", "LOOKUP", "INDEX", kind, word }, "{s} {s} \"{s}\": must be {s}", .{ head, kind, word, try joinOr(it.alloc(), list) });
    }
    return it.fail("{s} \"{s}\": must be {s}", .{ what, word, try joinOr(it.alloc(), list) });
}

/// "a, b, or c"
pub fn joinOr(a: std.mem.Allocator, list: []const []const u8) ![]const u8 {
    var out: std.ArrayListUnmanaged(u8) = .empty;
    for (list, 0..) |w, i| {
        if (i > 0) try out.appendSlice(a, if (i + 1 == list.len) (if (list.len > 2) ", or " else " or ") else ", ");
        try out.appendSlice(a, w);
    }
    return out.items;
}

fn str(it: *ztcl.Interp, text: []const u8) ztcl.Error!Value {
    return .{ .str = try it.alloc().dupe(u8, text) };
}

fn flat(it: *ztcl.Interp, list: []const Setting, st: []const u8) ztcl.Error!Value {
    const a = it.alloc();
    var out: std.ArrayListUnmanaged(Value) = .empty;
    for (list) |s| if (std.mem.eql(u8, s.style, st)) {
        try out.append(a, .{ .str = try a.dupe(u8, s.option) });
        try out.append(a, .{ .str = try a.dupe(u8, s.value) });
    };
    return ztcl.value.newList(a, out.items);
}

/// The theme that `configure`, `map`, and `layout` change.
fn target(d: *const Data) usize {
    return d.target orelse d.current;
}

/// `ttk::style configure|map|lookup|layout|theme|element`
pub fn command(it: *ztcl.Interp, argv: []const Value, _: ?*ztcl.interp.Cmd) ztcl.Error!Value {
    const app = App.of(it);
    app.enter();
    defer app.leave();
    if (argv.len < 2) return it.wrongArgs("ttk::style option ?arg ...?");
    const subs = [_][]const u8{ "configure", "map", "lookup", "layout", "theme", "element" };
    const d = data(app);
    switch (try pick(it, try it.str(argv[1]), &subs, "bad command")) {
        0, 1 => |which| {
            const is_map = which == 1;
            const name = subs[which];
            if (argv.len < 3 or (argv.len > 4 and argv.len % 2 == 0)) return it.failCode("TCL WRONGARGS", "wrong # args: should be \"ttk::style {s} style ?-option ?value...??\"", .{name});
            const st = try it.str(argv[2]);
            const th = &d.themes.items[target(d)];
            const list = if (is_map) &th.map else &th.conf;
            if (argv.len == 3) return flat(it, list.items, st);
            if (argv.len == 4) return str(it, get(list.items, st, try it.str(argv[3])) orelse "");
            var k: usize = 3;
            // Check each value of a map first, so an error changes nothing.
            if (is_map) while (k < argv.len) : (k += 2) {
                const pairs = try it.list(argv[k + 1]);
                if (pairs.len % 2 != 0) return it.fail("State map must have an even number of elements", .{});
                var p: usize = 0;
                while (p < pairs.len) : (p += 2) _ = try parseSpec(it, pairs[p]);
            };
            k = 3;
            while (k < argv.len) : (k += 2) try put(app, list, st, try it.str(argv[k]), try it.str(argv[k + 1]), false);
            try rebuild(app);
            return Value.empty;
        },
        2 => {
            if (argv.len < 4 or argv.len > 6) return it.wrongArgs("ttk::style lookup style -option ?state? ?default?");
            const opt = try it.str(argv[3]);
            const bits: u16 = if (argv.len >= 5) blk: {
                const sp = try parseSpec(it, argv[4]);
                break :blk sp.on;
            } else 0;
            if (try lookup(app, try it.str(argv[2]), opt, bits)) |v| return str(it, v);
            return if (argv.len == 6) argv[5] else Value.empty;
        },
        3 => {
            if (argv.len < 3 or argv.len > 4) return it.wrongArgs("ttk::style layout name ?spec?");
            const st = try it.str(argv[2]);
            const th = &d.themes.items[target(d)];
            if (argv.len == 4) {
                const nodes = try layoutsize.parse(it, argv[3], pick);
                if (nodes.len == 0) return it.fail("", .{});
                const spec = try layoutsize.text(it.alloc(), nodes);
                for (th.layouts.items) |*l| if (std.mem.eql(u8, l.style, st)) {
                    const v = try app.gpa.dupe(u8, spec);
                    app.gpa.free(l.spec);
                    l.spec = v;
                    return Value.empty;
                };
                const s1 = try app.gpa.dupe(u8, st);
                errdefer app.gpa.free(s1);
                const v1 = try app.gpa.dupe(u8, spec);
                errdefer app.gpa.free(v1);
                try th.layouts.append(app.gpa, .{ .style = s1, .spec = v1 });
                return Value.empty;
            }
            if (layoutOf(d, st, it.tcl9())) |l| return str(it, l);
            return options.failCode(it, "TTK LOOKUP LAYOUT", st, "Layout {s} not found", .{st});
        },
        4 => return theme(app, it, argv),
        5 => return element(app, it, argv),
        else => unreachable,
    }
}

/// The theme of Tk whose look the current theme has, or null.
pub fn tkLook(app: *App) ?Tk {
    const d = data(app);
    return d.themes.items[d.current].tk;
}

/// The value of an option of a style in a state: the map and then the
/// settings of the style, of each style that it builds on, and of ".",
/// in the current theme and the built-in themes that it builds on. As in
/// Tk, a theme of `theme create` has no settings of its parent.
pub fn lookup(app: *App, st: []const u8, opt: []const u8, bits: u16) !?[]const u8 {
    const d = data(app);
    var t: ?usize = d.current;
    while (t) |i| : (t = if (d.themes.items[i].made) null else d.themes.items[i].parent) {
        const th = &d.themes.items[i];
        var name = st;
        while (true) {
            if (get(th.map.items, name, opt)) |m| {
                const pairs = app.it.list(.{ .str = m }) catch &.{};
                var p: usize = 0;
                while (p + 1 < pairs.len) : (p += 2) {
                    const sp = parseSpec(app.it, pairs[p]) catch continue;
                    if (specMatches(sp, bits)) return try app.it.str(pairs[p + 1]);
                }
            }
            if (getSetting(th.conf.items, name, opt)) |s| {
                if (!(s.seed and spaceOption(opt) and !d.classic())) return s.value;
            }
            if (std.mem.eql(u8, name, ".")) break;
            name = if (std.mem.indexOfScalar(u8, name, '.')) |dot| name[dot + 1 ..] else ".";
        }
    }
    if (spaceOption(opt) and !d.classic()) return cssSpace(app, st, opt);
    return null;
}

fn getSetting(list: []const Setting, st: []const u8, opt: []const u8) ?Setting {
    for (list) |s| if (std.mem.eql(u8, s.style, st) and std.mem.eql(u8, s.option, opt)) return s;
    return null;
}

/// The options of space that the sheet of the modern look gives.
fn spaceOption(opt: []const u8) bool {
    return std.mem.eql(u8, opt, "-padding") or std.mem.eql(u8, opt, "-margin") or std.mem.eql(u8, opt, "-tabmargins");
}

/// The value of an option of space from the CSS of a probe widget of the
/// style `st`: `Accent.TButton` is a TButton with the class Accent, and
/// `TNotebook.Tab` is the part `::tab` of a TNotebook. Null when no class
/// of ttk has the type.
fn cssSpace(app: *App, st: []const u8, opt: []const u8) !?[]const u8 {
    var ty = st;
    var part: ?[]const u8 = null;
    var prefix: []const u8 = "";
    if (std.mem.endsWith(u8, st, "TNotebook.Tab")) {
        ty = "TNotebook";
        part = "tab";
        prefix = st[0 .. st.len - "TNotebook.Tab".len];
    } else if (try elementOf(app.it.alloc(), st)) |e| {
        ty = "Treeview";
        part = e.part;
        prefix = e.st[0 .. e.st.len - "Treeview".len];
    } else if (std.mem.lastIndexOfScalar(u8, st, '.')) |dot| {
        ty = st[dot + 1 ..];
        prefix = st[0 .. dot + 1];
    }
    if (std.mem.eql(u8, opt, "-tabmargins")) {
        if (!std.mem.eql(u8, ty, "TNotebook") or part != null) return null;
        part = "tabs";
    }
    const cls = blk: {
        var i = app.classes.valueIterator();
        while (i.next()) |c| if (c.*.ttk and std.mem.eql(u8, c.*.tk_class, ty)) break :blk c.*;
        return null;
    };
    const a = app.it.alloc();
    // The style of the probe is its option -style, as for a widget.
    const opts = try a.alloc(options.Slot, cls.specs.len);
    for (opts, cls.specs) |*o, sp| o.* = .{ .set = std.mem.eql(u8, sp.name, "-style"), .text = if (std.mem.eql(u8, sp.name, "-style")) try std.mem.concat(a, u8, &.{ prefix, ty }) else "" };
    var probe: widget.Widget = .{ .app = app, .path = ".", .class = cls, .tk_class = ty, .parent = null, .opts = opts };
    // A part inherits from the style of its widget, with the variables.
    const whole = app.styles.compute(&probe, null, null, app.env);
    const s = if (part) |p| app.styles.compute(&probe, p, &whole, app.env) else whole;
    const v: geom.Insets = if (std.mem.eql(u8, opt, "-margin")) s.flex.margin else s.padding;
    if (v.left == v.right and v.top == v.bottom) {
        if (v.left == v.top) return try std.fmt.allocPrint(a, "{d}", .{v.left});
        return try std.fmt.allocPrint(a, "{d} {d}", .{ v.left, v.top });
    }
    return try std.fmt.allocPrint(a, "{d} {d} {d} {d}", .{ v.left, v.top, v.right, v.bottom });
}

fn layoutOf(d: *const Data, st: []const u8, nine: bool) ?[]const u8 {
    var name = st;
    while (true) {
        var t: ?usize = d.current;
        while (t) |i| : (t = d.themes.items[i].parent) {
            const th = &d.themes.items[i];
            for (th.layouts.items) |l| if (std.mem.eql(u8, l.style, name)) return l.spec;
            for (tkLayouts(nine)) |list| for (list) |l| if (std.mem.eql(u8, l[0], th.name) and std.mem.eql(u8, l[1], name)) return l[2];
        }
        name = if (std.mem.indexOfScalar(u8, name, '.')) |dot| name[dot + 1 ..] else return null;
    }
}

/// True when a widget of the ttk class `tk_class` can use the style `st`:
/// a layout of the theme or its parents has the name, or the last part of
/// the name is the style of the class.
pub fn styleKnown(app: *App, st: []const u8, tk_class: []const u8) bool {
    if (layoutOf(data(app), st, app.it.tcl9()) != null) return true;
    const last = if (std.mem.lastIndexOfScalar(u8, st, '.')) |i| st[i + 1 ..] else st;
    // Tk 9.1 has the style CheckTreeview for a tree view with check boxes.
    if (app.it.tcl9() and std.mem.eql(u8, tk_class, "Treeview") and std.mem.eql(u8, last, "CheckTreeview")) return true;
    return std.mem.eql(u8, last, tk_class);
}

/// `ttk::style theme styles ?THEME?` (Tk 9.1): the styles that a theme
/// or its parents set or lay out, once each, in the order found.
fn themeStyles(app: *App, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(app);
    if (argv.len > 4) return it.wrongArgs("ttk::style theme styles ?theme?");
    const a = it.alloc();
    const start: usize = if (argv.len == 4) blk: {
        const name = try it.str(argv[3]);
        break :blk d.find(name) orelse return options.failCode(it, "TTK LOOKUP THEME", name, "theme \"{s}\" {s}", .{ name, options.notExist(it) });
    } else d.current;
    var seen: std.StringArrayHashMapUnmanaged(void) = .empty;
    var t: ?usize = start;
    while (t) |i| : (t = d.themes.items[i].parent) {
        const th = &d.themes.items[i];
        for (th.conf.items) |s| try seen.put(a, s.style, {});
        for (th.map.items) |s| try seen.put(a, s.style, {});
        for (th.layouts.items) |l| try seen.put(a, l.style, {});
        for (tkLayouts(it.tcl9())) |list| for (list) |l| if (std.mem.eql(u8, l[0], th.name)) try seen.put(a, l[1], {});
    }
    const out = try a.alloc(Value, seen.count());
    for (seen.keys(), out) |k, *v| v.* = .{ .str = k };
    return ztcl.value.newList(a, out);
}

/// Selects a theme by name for `theme use` and `ztk::style theme`.
pub fn useTheme(app: *App, name: []const u8) !bool {
    const d = data(app);
    const i = d.find(name) orelse return false;
    d.current = i;
    d.gen +%= 1;
    // The layouts and the elements differ between two themes, also when
    // the CSS of a widget is the same.
    var widgets = app.widgets.valueIterator();
    while (widgets.next()) |w| if (w.*.class.ttk) w.*.invalidate(.{ .measure = true, .layout = true, .paint = true });
    try rebuild(app);
    return true;
}

fn theme(app: *App, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(app);
    if (argv.len < 3) return it.wrongArgs("ttk::style theme option ?arg ...?");
    const subs86 = [_][]const u8{ "create", "names", "settings", "use" };
    const subs9 = [_][]const u8{ "create", "names", "settings", "styles", "use" };
    const subs: []const []const u8 = if (it.tcl9()) &subs9 else &subs86;
    const chosen = subs[try pick(it, try it.str(argv[2]), subs, "bad command")];
    if (std.mem.eql(u8, chosen, "styles")) return try themeStyles(app, it, argv);
    const index: usize = for (subs86, 0..) |x, i| {
        if (std.mem.eql(u8, x, chosen)) break i;
    } else unreachable;
    switch (index) {
        0 => {
            if (argv.len < 4 or argv.len % 2 != 0) return it.wrongArgs("ttk::style theme create name ?-option value ...?");
            const name = try it.str(argv[3]);
            if (d.find(name) != null) return it.fail("Theme {s} already exists", .{name});
            var parent: usize = d.find("default").?;
            var script: ?Value = null;
            var k: usize = 4;
            while (k < argv.len) : (k += 2) {
                const o = try it.str(argv[k]);
                if (std.mem.eql(u8, o, "-parent")) {
                    const pn = try it.str(argv[k + 1]);
                    parent = d.find(pn) orelse return it.fail("theme \"{s}\" {s}", .{ pn, options.notExist(it) });
                } else if (std.mem.eql(u8, o, "-settings")) {
                    script = argv[k + 1];
                } else return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -parent or -settings", .{o});
            }
            // The theme owns the name once it is in the list. It stays
            // there when the -settings script fails, as in Tk.
            const owned = try app.gpa.dupe(u8, name);
            d.themes.append(app.gpa, .{ .name = owned, .parent = parent, .tk = d.themes.items[parent].tk, .skin = d.themes.items[parent].skin, .made = true }) catch |e| {
                app.gpa.free(owned);
                return e;
            };
            if (script) |s| return settings(app, it, d.themes.items.len - 1, s);
            return Value.empty;
        },
        1 => {
            // `wish` accepts more words here.
            const a = it.alloc();
            const items = try a.alloc(Value, d.themes.items.len);
            for (d.themes.items, items) |t, *v| v.* = .{ .str = try a.dupe(u8, t.name) };
            return ztcl.value.newList(a, items);
        },
        2 => {
            if (argv.len != 5) return it.wrongArgs("ttk::style theme settings theme script");
            const name = try it.str(argv[3]);
            const i = d.find(name) orelse return options.failCode(it, "TTK LOOKUP THEME", name, "theme \"{s}\" {s}", .{ name, options.notExist(it) });
            return settings(app, it, i, argv[4]);
        },
        3 => {
            if (argv.len > 4) return it.wrongArgs("ttk::style theme use ?theme?");
            if (argv.len == 3) return str(it, d.themes.items[d.current].name);
            const name = try it.str(argv[3]);
            if (!try useTheme(app, name)) return options.failCode(it, "TTK LOOKUP THEME", name, "theme \"{s}\" {s}", .{ name, options.notExist(it) });
            return Value.empty;
        },
        else => unreachable,
    }
}

fn settings(app: *App, it: *ztcl.Interp, i: usize, script: Value) ztcl.Error!Value {
    const d = data(app);
    const saved = d.target;
    d.target = i;
    defer d.target = saved;
    _ = try it.eval(try it.str(script));
    return Value.empty;
}

fn element(app: *App, it: *ztcl.Interp, argv: []const Value) ztcl.Error!Value {
    const d = data(app);
    if (argv.len < 3) return it.wrongArgs("ttk::style element option ?arg ...?");
    const subs = [_][]const u8{ "create", "names", "options" };
    const a = it.alloc();
    switch (try pick(it, try it.str(argv[2]), &subs, "bad command")) {
        0 => {
            if (argv.len < 5) return it.wrongArgs("ttk::style element create name type ?-option value ...?");
            const name = try it.str(argv[3]);
            const ty = try it.str(argv[4]);
            if (std.mem.eql(u8, ty, "from") and argv.len < 6) return it.wrongArgs("theme ?element?");
            if (std.mem.eql(u8, ty, "from")) {
                const th = try it.str(argv[5]);
                if (d.find(th) == null) return options.failCode(it, "TTK LOOKUP THEME", th, "theme \"{s}\" {s}", .{ th, options.notExist(it) });
            }
            if (!std.mem.eql(u8, ty, "from") and !std.mem.eql(u8, ty, "image")) return it.fail("No such element type {s}", .{ty});
            const base = if (std.mem.eql(u8, ty, "image")) try checkImageElement(app, it, argv[5..]) else null;
            if (elementKnown(d, target(d), name)) return options.failCode(it, "TTK REGISTER_ELEMENT DUPE", null, "Duplicate element {s}", .{name});
            // The first image of the spec must exist, as in ttkImage.c of Tk.
            if (std.mem.eql(u8, ty, "image") and argv.len > 5) check: {
                const spec = try it.list(argv[5]);
                if (spec.len == 0) break :check;
                const first = try it.str(spec[0]);
                const ex = [_]Value{ .{ .str = "image" }, .{ .str = "type" }, spec[0] };
                if (it.callWords(&ex)) |_| {} else |e| {
                    if (e != error.TclError) return e;
                    return options.failCode(it, "TK LOOKUP IMAGE", first, "image \"{s}\" {s}", .{ first, options.notExist(it) });
                }
            }
            const shared = target(d) == d.current and d.themes.items[d.current].ztkOnly();
            var e: ThemeElement = .{ .name = try app.gpa.dupe(u8, name) };
            errdefer e.deinit(app.gpa);
            // The first word of the image spec is the image of each state
            // that the map does not name.
            if (base) |img| {
                e.image = .{ .base = &.{}, .spec = &.{}, .sticky = &.{} };
                const im = &e.image.?;
                im.base = try app.gpa.dupe(u8, img);
                im.spec = try app.gpa.dupe(u8, try it.str(argv[5]));
                try imageOptions(app, it, argv[6..], im);
            } else if (std.mem.eql(u8, ty, "from")) {
                // The source is the element of the same name when the
                // script gives none. A later change of its theme has no
                // effect on the copy.
                const from = if (argv.len > 6) try it.str(argv[6]) else name;
                const src = findElement(d, d.find(try it.str(argv[5])).?, from);
                if (src) |s| if (s.image) |*img| {
                    e.image = .{ .base = &.{}, .spec = &.{}, .sticky = &.{} };
                    try e.image.?.copy(app.gpa, img);
                };
            }
            // The append is the last step that can fail, so an error
            // registers no element.
            const list = &d.themes.items[target(d)].elements;
            if (shared) try d.shared.ensureUnusedCapacity(app.gpa, 1);
            try list.append(app.gpa, e);
            if (shared) d.shared.appendAssumeCapacity(.{ target(d), list.items.len - 1 });
            if (e.image != null) d.image_elements += 1;
            return Value.empty;
        },
        1 => {
            if (argv.len != 3) return it.wrongArgs("ttk::style element names");
            var out: std.ArrayListUnmanaged(Value) = .empty;
            // Only the elements of the theme, without those of its parents.
            const th = &d.themes.items[target(d)];
            if (!th.made) for (elements) |e| if (e[0].len > 0) try out.append(a, .{ .str = e[0] });
            for (th.elements.items) |e| try out.append(a, .{ .str = try a.dupe(u8, e.name) });
            if (isDefault(th) and d.shared.items.len > 0) {
                // Two themes of ztk can share one name.
                var seen: std.StringHashMapUnmanaged(void) = .empty;
                for (th.elements.items) |e| try seen.put(a, e.name, {});
                for (d.shared.items) |x| {
                    const n = d.themes.items[x[0]].elements.items[x[1]].name;
                    if (!(try seen.getOrPut(a, n)).found_existing) try out.append(a, .{ .str = try a.dupe(u8, n) });
                }
            }
            return ztcl.value.newList(a, out.items);
        },
        2 => {
            if (argv.len != 4) return it.wrongArgs("ttk::style element options element");
            return str(it, elementOptions(d, target(d), try it.str(argv[3])));
        },
        else => unreachable,
    }
}

/// Checks the arguments of `ttk::style element create NAME image` in the
/// order of Ttk_CreateImageElement and TtkGetImageSpecEx of Tk's
/// generic/ttk/ttkImage.c, with its messages and error codes: the base
/// image, each state and image of the map (Ttk_GetStateSpecFromObj of
/// ttkState.c, Tk_GetImage of tkImage.c), then the options. Returns the
/// name of the base image.
fn checkImageElement(app: *App, it: *ztcl.Interp, args: []const Value) ztcl.Error![]const u8 {
    if (args.len == 0) return options.failCode(it, "TTK IMAGE BASE", null, "Must supply a base image", .{});
    const spec = try it.list(args[0]);
    if (spec.len % 2 != 1) return options.failCode(it, "TTK IMAGE SPEC", null, "image specification must contain an odd number of elements", .{});
    const base = try it.str(spec[0]);
    try checkImageName(app, it, base);
    var i: usize = 1;
    while (i < spec.len) : (i += 2) {
        _ = try parseSpec(it, spec[i]);
        try checkImageName(app, it, try it.str(spec[i + 1]));
    }
    const opts = [_][]const u8{ "-border", "-height", "-padding", "-sticky", "-width" };
    i = 1;
    while (i < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        if (i == args.len - 1) return options.failCode(it, "TTK IMAGE VALUE", null, "Value for {s} missing", .{o});
        // The five names differ at the second letter, so a prefix is unique.
        const k = for (opts, 0..) |w, n| {
            if (o.len > 1 and std.mem.startsWith(u8, w, o)) break n;
        } else return options.failCode(it, "TCL LOOKUP INDEX option", o, "bad option \"{s}\": must be -border, -height, -padding, -sticky, or -width", .{o});
        if (k == 1 or k == 4) {
            const v = try it.str(args[i + 1]);
            _ = std.fmt.parseInt(i32, std.mem.trim(u8, v, " \t\n"), 0) catch
                return options.failCode(it, "TCL VALUE NUMBER", null, "expected integer but got \"{s}\"", .{v});
        }
    }
    return base;
}

/// Reads the options of an image element into `e`, after
/// `checkImageElement` checked them: -sticky (`nswe` by default),
/// -border and -padding (1 to 4 numbers, as Ttk_GetPaddingFromObj reads
/// them), -width, and -height.
fn imageOptions(app: *App, it: *ztcl.Interp, args: []const Value, e: *ImageElement) ztcl.Error!void {
    var sticky: []const u8 = "nswe";
    var padding: ?[4]i32 = null;
    var i: usize = 0;
    while (i + 1 < args.len) : (i += 2) {
        const o = try it.str(args[i]);
        if (o.len < 2) continue;
        const v = args[i + 1];
        if (std.mem.startsWith(u8, "-sticky", o)) sticky = try it.str(v) else if (std.mem.startsWith(u8, "-border", o)) e.border = try fourOf(it, v) else if (std.mem.startsWith(u8, "-padding", o)) padding = try fourOf(it, v) else if (std.mem.startsWith(u8, "-width", o)) e.width = intOf(it, v) else if (std.mem.startsWith(u8, "-height", o)) e.height = intOf(it, v);
    }
    e.padding = padding orelse e.border;
    e.sticky = try app.gpa.dupe(u8, sticky);
}

/// A number in the pixel range, or -1 for a bad number.
fn intOf(it: *ztcl.Interp, v: Value) i32 {
    const t = it.str(v) catch return -1;
    return num.px(std.fmt.parseInt(i32, std.mem.trim(u8, t, " \t\n"), 0) catch return -1);
}

/// Left, top, right, and bottom from 1 to 4 numbers: a missing bottom is
/// the top, a missing right the left, a missing top the left.
fn fourOf(it: *ztcl.Interp, v: Value) ztcl.Error![4]i32 {
    const words = try it.list(v);
    var n: [4]i32 = @splat(0);
    for (words[0..@min(words.len, 4)], 0..) |x, k| n[k] = @max(0, intOf(it, x));
    return switch (words.len) {
        0 => n,
        1 => .{ n[0], n[0], n[0], n[0] },
        2 => .{ n[0], n[1], n[0], n[1] },
        3 => .{ n[0], n[1], n[2], n[1] },
        else => n,
    };
}

/// Tk_GetImage of tkImage.c: an image that does not exist is an error
/// with the code {TK LOOKUP IMAGE name}.
fn checkImageName(app: *App, it: *ztcl.Interp, name: []const u8) ztcl.Error!void {
    if (app.images.find(name) == null) return options.failCode(it, "TK LOOKUP IMAGE", name, "image \"{s}\" {s}", .{ name, options.notExist(it) });
}

/// True when the theme `i` itself has the element `name`. A built-in
/// theme has the elements of the table too.
fn elementKnown(d: *const Data, i: usize, name: []const u8) bool {
    if (!d.themes.items[i].made) for (elements) |e| if (std.mem.eql(u8, e[0], name)) return true;
    return themeElement(d, i, name) != null;
}

/// The element `name` of the theme `i`, without its parents. The theme
/// `default` has the shared elements of the other themes after its own.
fn themeElement(d: *const Data, i: usize, name: []const u8) ?*const ThemeElement {
    const th = &d.themes.items[i];
    if (ownElement(th, name)) |e| return e;
    if (isDefault(th)) for (d.shared.items) |x| {
        const e = &d.themes.items[x[0]].elements.items[x[1]];
        if (std.mem.eql(u8, e.name, name)) return e;
    };
    return null;
}

fn isDefault(th: *const Theme) bool {
    return th.tk == .default and !th.made;
}

fn ownElement(th: *const Theme, name: []const u8) ?*const ThemeElement {
    for (th.elements.items) |*e| if (std.mem.eql(u8, e.name, name)) return e;
    return null;
}

/// The name without its first part, or null for a name of one part.
fn lessPart(name: []const u8) ?[]const u8 {
    return if (std.mem.indexOfScalar(u8, name, '.')) |dot| name[dot + 1 ..] else null;
}

/// The element of `element create` for `name` in the theme `start` or its
/// parents. As in Tk, each theme looks for `A.B.E`, `B.E`, and `E` before
/// its parent does, so an `E` of a theme hides a `B.E` of its parent. The
/// pointer is valid until the next `element create` or `theme create`.
fn findElement(d: *const Data, start: usize, name: []const u8) ?*const ThemeElement {
    if (d.themes.items.len == 0) return null;
    var t: ?usize = start;
    while (t) |i| : (t = d.themes.items[i].parent) {
        const th = &d.themes.items[i];
        if (th.elements.items.len == 0 and !isDefault(th)) continue;
        var n: ?[]const u8 = name;
        while (n) |x| : (n = lessPart(x)) if (themeElement(d, i, x)) |e| return e;
    }
    return null;
}

/// The image element for `name` in the current theme, or null.
fn findImage(d: *const Data, name: []const u8) ?*const ImageElement {
    if (d.image_elements == 0) return null;
    const e = findElement(d, d.current, name) orelse return null;
    return if (e.image) |*img| img else null;
}

/// The options of the element `name`, in the order of `findElement`. An
/// image element has none. An element of the type `from` with no image
/// does not have the name of its source, so the search goes on past it.
fn elementOptions(d: *const Data, start: usize, name: []const u8) []const u8 {
    var t: ?usize = start;
    while (t) |i| : (t = d.themes.items[i].parent) {
        const th = &d.themes.items[i];
        var n: ?[]const u8 = name;
        while (n) |x| : (n = lessPart(x)) {
            if (themeElement(d, i, x)) |e| if (e.image != null) return "";
            if (!th.made) for (elements) |e| if (std.mem.eql(u8, e[0], x)) return e[1];
        }
    }
    return "";
}

/// True when an element of `ttk::style element create NAME image` has the
/// image `name`.
pub fn usesImage(app: *App, name: []const u8) bool {
    const d = data(app);
    if (d.image_elements == 0) return false;
    for (d.themes.items) |*th| for (th.elements.items) |*e| if (e.image) |*img| {
        if (@import("../image.zig").listHas(app, img.spec, name)) return true;
    };
    return false;
}

/// The size of the image of the element `name` of `ttk::style element
/// create NAME image`, or null.
pub fn elementImageSize(app: *App, name: []const u8) ?geom.Size {
    const e = findImage(data(app), name) orelse return null;
    return e.size(app);
}

/// The layout of the script for the style of `w` in the current theme or
/// a parent of it, or null.
fn scriptLayout(app: *App, w: *const widget.Widget) ?[]const u8 {
    const d = data(app);
    if (d.themes.items.len == 0) return null;
    var st = w.ttkStyle();
    if (st.len == 0) st = w.tk_class;
    var t: ?usize = d.current;
    while (t) |i| : (t = d.themes.items[i].parent) {
        for (d.themes.items[i].layouts.items) |l| if (std.mem.eql(u8, l.style, st)) return l.spec;
    }
    return null;
}

/// Draws the image elements of the layout of the script for the style of
/// `w`, as Ttk_DrawLayout of ttkLayout.c places them: a node with -side
/// takes its requested size from that edge of the parcel, another node
/// the rest. The -sticky of the node places its box of the requested
/// size in its parcel, and the -sticky of the element places the image
/// in that box. The children get the box less the padding of the element. An image fills its parcel
/// with copies from the top left, or sits at its center with -sticky {}.
///
/// The image of a node comes from the map of states of its spec. Each
/// node keeps the key of its last draw: the image, the size, and the
/// content of its image and of each node below it. A test image logs
/// `display` when the image or the size changes, and after an Expose when
/// the content changed, as the node cache of Tk 9.1 draws a node again
/// (tests/ttk/nodecache.test).
pub fn paintElements(w: *widget.Widget, b: *scene.Builder) !void {
    const app = w.app;
    if (data(app).image_elements == 0) return;
    const spec = scriptLayout(app, w) orelse return;
    const nodes = layoutsize.parse(app.it, .{ .str = spec }, pick) catch return;
    var p: Painter = .{ .w = w, .b = b, .bits = @import("widgets.zig").bits(w) };
    defer w.exposed = false;
    try p.list(nodes, .{ .x = 0, .y = 0, .w = w.geom.w, .h = w.geom.h });
}

const Painter = struct {
    w: *widget.Widget,
    b: *scene.Builder,
    bits: u16,
    index: usize = 0,
    below: u64 = 0,

    fn list(p: *Painter, nodes: []const layoutsize.Node, parcel: geom.Rect) anyerror!void {
        var rest = parcel;
        for (nodes) |n| {
            var r = rest;
            const sz = layoutsize.sizeOf(&.{n}, SizeCtx{ .app = p.w.app }) orelse geom.Size{};
            if (n.side) |side| {
                switch (side) {
                    .left, .right => {
                        r.w = @min(sz.w, rest.w);
                        if (side == .right) r.x = rest.x + rest.w - r.w else rest.x += r.w;
                        rest.w -= r.w;
                    },
                    .top, .bottom => {
                        r.h = @min(sz.h, rest.h);
                        if (side == .bottom) r.y = rest.y + rest.h - r.h else rest.y += r.h;
                        rest.h -= r.h;
                    },
                }
            }
            // The -sticky of the node places its box of the requested size
            // in the parcel, as Ttk_PlaceNodeList does.
            const box = placed(n.sticky orelse "nswe", r, sz.w, sz.h);
            const inner = try p.node(n, box);
            try p.list(n.children, inner);
        }
    }

    /// Draws the node `n` in the parcel `r`, and gives the parcel of its
    /// children: `r` less the padding of an image element.
    fn node(p: *Painter, n: layoutsize.Node, r: geom.Rect) !geom.Rect {
        const app = p.w.app;
        const it = app.it;
        const e = findImage(data(app), n.name) orelse return r;
        const pad = e.padding;
        // A box less its padding keeps at least 1 pixel each way, as
        // Ttk_PadBox does.
        const inner: geom.Rect = .{ .x = r.x + pad[0], .y = r.y + pad[1], .w = @max(r.w - pad[0] - pad[2], 1), .h = @max(r.h - pad[1] - pad[3], 1) };
        // The image of the state: the first entry of the map that matches.
        var name: []const u8 = e.base;
        const words = it.list(.{ .str = e.spec }) catch return inner;
        var i: usize = 1;
        while (i + 1 < words.len) : (i += 2) {
            const sp = parseSpec(it, words[i]) catch continue;
            if (specMatches(sp, p.bits)) {
                name = it.str(words[i + 1]) catch break;
                break;
            }
        }
        const ph = app.images.find(name) orelse return inner;
        const iw: i32 = @intCast(ph.logicalWidth());
        const ih: i32 = @intCast(ph.logicalHeight());
        if (iw <= 0 or ih <= 0 or r.w <= 0 or r.h <= 0) return inner;
        const area = placed(e.sticky, r, iw, ih);
        p.b.pushClip(r);
        defer p.b.popClip();
        try p.slices(ph, e.border, area, iw, ih);
        const k = p.index;
        p.index += 1;
        var h = std.hash.Wyhash.init(0);
        h.update(name);
        h.update(std.mem.asBytes(&area));
        const look = h.final();
        const content = std.hash.Wyhash.hash(p.below, std.mem.asBytes(&ph.version));
        p.below = content;
        if (ph.tst == null) return inner;
        if (p.w.node_keys.len <= k) {
            const more = try app.gpa.realloc(p.w.node_keys, k + 1);
            for (more[p.w.node_keys.len..]) |*x| x.* = .{ .look = 0, .content = 0 };
            p.w.node_keys = more;
        }
        const old = &p.w.node_keys[k];
        if (old.look == look and (old.content == content or !p.w.exposed)) return inner;
        old.* = .{ .look = look, .content = content };
        @import("../image.zig").testDisplay(app, ph, .{ 0, 0, @min(iw, r.w), @min(ih, r.h) });
        return inner;
    }

    /// Draws the image of `iw` by `ih` into `area` in 9 parts, as
    /// ttkImage.c does: the corners that `border` gives stay fixed, the
    /// edges fill their length with copies, and the center fills both
    /// ways.
    fn slices(p: *Painter, ph: *const @import("../image.zig").Photo, border: [4]i32, area: geom.Rect, iw: i32, ih: i32) !void {
        const l = @min(border[0], iw);
        const rr = @min(border[2], iw - l);
        const t = @min(border[1], ih);
        const bb = @min(border[3], ih - t);
        const sx = [3][2]i32{ .{ 0, l }, .{ l, iw - rr }, .{ iw - rr, iw } };
        const sy = [3][2]i32{ .{ 0, t }, .{ t, ih - bb }, .{ ih - bb, ih } };
        // A box smaller than the two borders keeps the right and the
        // bottom border, and the left and the top get the rest, as wish
        // 9.1 draws them.
        const dr = @min(rr, area.w);
        const dl = @min(l, area.w - dr);
        const db = @min(bb, area.h);
        const dt = @min(t, area.h - db);
        const dx = [3][2]i32{ .{ 0, dl }, .{ dl, area.w - dr }, .{ area.w - dr, area.w } };
        const dy = [3][2]i32{ .{ 0, dt }, .{ dt, area.h - db }, .{ area.h - db, area.h } };
        for (0..3) |row| for (0..3) |col| {
            const src: geom.Rect = .{ .x = sx[col][0], .y = sy[row][0], .w = sx[col][1] - sx[col][0], .h = sy[row][1] - sy[row][0] };
            const dst: geom.Rect = .{ .x = area.x + dx[col][0], .y = area.y + dy[row][0], .w = dx[col][1] - dx[col][0], .h = dy[row][1] - dy[row][0] };
            try p.tile(ph, src, dst);
        };
    }

    /// Fills `dst` with copies of the part `src` of the image.
    fn tile(p: *Painter, ph: *const @import("../image.zig").Photo, src: geom.Rect, dst: geom.Rect) !void {
        if (src.w <= 0 or src.h <= 0 or dst.w <= 0 or dst.h <= 0) return;
        const app = p.w.app;
        const st = @import("../anim.zig").shown(app, p.w);
        const label = @import("../widgets/label.zig");
        p.b.pushClip(dst);
        defer p.b.popClip();
        var y = dst.y;
        while (y < dst.y + dst.h) : (y += src.h) {
            var x = dst.x;
            while (x < dst.x + dst.w) : (x += src.w) {
                p.b.pushClip(.{ .x = x, .y = y, .w = src.w, .h = src.h });
                defer p.b.popClip();
                try label.drawImage(p.b, app.atlas, ph, x - src.x, y - src.y, st.opacity, st.color);
            }
        }
    }
};

/// The box of an image of `iw` by `ih` in the parcel `r`: each axis
/// stretches to the parcel when -sticky has both of its sides, else the
/// image keeps its size at the side that -sticky names, or at the center.
/// A box larger than the parcel takes the size of the parcel.
fn placed(sticky: []const u8, r: geom.Rect, iw: i32, ih: i32) geom.Rect {
    const has = struct {
        fn f(s: []const u8, c: u8) bool {
            return std.mem.indexOfScalar(u8, s, c) != null;
        }
    }.f;
    // A box larger than the parcel takes the size of the parcel, as
    // Ttk_StickBox of ttkLayout.c does.
    var out = r;
    if (!(has(sticky, 'e') and has(sticky, 'w'))) {
        out.w = @min(iw, r.w);
        out.x = if (has(sticky, 'w')) r.x else if (has(sticky, 'e')) r.x + r.w - out.w else r.x + @divTrunc(r.w - out.w, 2);
    }
    if (!(has(sticky, 'n') and has(sticky, 's'))) {
        out.h = @min(ih, r.h);
        out.y = if (has(sticky, 'n')) r.y else if (has(sticky, 's')) r.y + r.h - out.h else r.y + @divTrunc(r.h - out.h, 2);
    }
    return out;
}

const SizeCtx = struct {
    app: *App,
    pub fn element(c: SizeCtx, name: []const u8) ?layoutsize.ElementSize {
        const e = findImage(data(c.app), name) orelse return .{};
        const sz = e.size(c.app) orelse geom.Size{};
        return .{ .w = sz.w, .h = sz.h, .pad_w = e.padding[0] + e.padding[2], .pad_h = e.padding[1] + e.padding[3] };
    }
};

/// The requested size of a `ttk` widget from the layout of its style,
/// when the script set that layout and ztk knows the size of each of its
/// elements (layoutsize.zig), else null.
pub fn layoutSize(app: *App, w: *const widget.Widget) ?geom.Size {
    var st = w.ttkStyle();
    if (st.len == 0) st = w.tk_class;
    const spec = scriptLayout(app, w) orelse return null;
    const nodes = layoutsize.parse(app.it, .{ .str = spec }, pick) catch return null;
    const Ctx = struct {
        app: *App,
        st: []const u8,
        /// The option of the style, or `unset`, the default of the element.
        fn number(c: @This(), opt: []const u8, unset: i32) i32 {
            const v = (lookup(c.app, c.st, opt, 0) catch null) orelse return unset;
            return num.px(std.fmt.parseInt(i32, std.mem.trim(u8, v, " "), 10) catch return 0);
        }
        pub fn element(c: @This(), name: []const u8) ?layoutsize.ElementSize {
            if (findImage(data(c.app), name)) |e| {
                const sz = e.size(c.app) orelse return null;
                return .{ .w = sz.w, .h = sz.h, .pad_w = e.padding[0] + e.padding[2], .pad_h = e.padding[1] + e.padding[3] };
            }
            const base = layoutsize.baseName(name);
            if (std.mem.eql(u8, base, "null")) return .{};
            if (std.mem.eql(u8, base, "border")) {
                const b = c.number("-borderwidth", if (c.app.it.tcl9()) 1 else 2);
                return .{ .pad_w = 2 * b, .pad_h = 2 * b };
            }
            if (std.mem.eql(u8, base, "padding")) {
                const p = c.number("-padding", 0);
                return .{ .pad_w = 2 * p, .pad_h = 2 * p };
            }
            return null;
        }
    };
    return layoutsize.sizeOf(nodes, Ctx{ .app = app, .st = st });
}
