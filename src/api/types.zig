//! The types that the parts of the Zig API share: the error set,
//! callbacks, accessibility, the enums of the options, and the options of
//! the geometry managers.
//!
//! An enum has the Tk words as its tags, so `@tagName` gives the word.
//! A field of an options struct is optional with a null default: a null
//! field gives no word, so a call changes only the fields that it names.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const Widget = @import("Widget.zig");

pub const Error = error{
    /// The widget of the handle was destroyed.
    Destroyed,
    /// Tk refused a call: `Ui.lastError` gives the message.
    Refused,
    OutOfMemory,
};

/// A function and its context, called on an event. It returns the
/// `Result` of the event, when the event has one (`Validate`).
pub fn Callback(comptime Ev: type) type {
    const R = if (@hasDecl(Ev, "Result")) Ev.Result else void;
    return struct {
        f: *const fn (ctx: ?*anyopaque, ev: Ev) R,
        ctx: ?*anyopaque = null,

        pub const Of = Ev;

        /// A callback that calls `method(state, ev)`.
        pub fn from(state: anytype, comptime method: fn (@TypeOf(state), Ev) R) @This() {
            const S = @TypeOf(state);
            return .{ .ctx = @ptrCast(state), .f = struct {
                fn call(ctx: ?*anyopaque, ev: Ev) R {
                    return method(@as(S, @ptrCast(@alignCast(ctx.?))), ev);
                }
            }.call };
        }
    };
}

/// The event of a button press: the widget that has it.
pub const Press = struct { widget: Widget };

/// The event of `xscrollcommand` and `yscrollcommand`: the part of the
/// content that the widget shows, as fractions from 0 to 1.
pub const Scroll = struct { widget: Widget, first: f64, last: f64 };

/// What the `command` of a scrollbar asks of the widget that it scrolls:
/// a place, or a number of steps.
pub const ViewAction = enum { moveto, scroll };
/// The step of a scroll: a line (`units`) or a page.
pub const ScrollUnit = enum { units, pages };

/// The event of the `command` of a scrollbar. `moveto` puts `fraction`
/// of the content at the top or the left of the view; `scroll` moves the
/// view by `number` steps of `what`, back for a negative number. Pass the
/// event to `KIND_xview_moveto` and `KIND_xview_scroll` (or `yview`) of
/// the widget that the scrollbar scrolls.
pub const View = struct {
    widget: Widget,
    action: ViewAction,
    fraction: f64 = 0,
    number: i32 = 0,
    what: ScrollUnit = .units,
};

/// The place of `xview moveto` and `yview moveto`: the fraction of the
/// content at the left or the top of the view.
pub const ViewMoveto = struct { fraction: f64 };
/// The steps of `xview scroll` and `yview scroll`.
pub const ViewScroll = struct { number: i32, what: ScrollUnit };

/// The event of a binding (`bind`): the `%` fields of Tk. A field that
/// the kind of event does not have is 0 or empty.
pub const Event = struct {
    widget: Widget,
    /// The place of the pointer in the widget (%x %y).
    x: i32,
    y: i32,
    /// The place of the pointer on the screen (%X %Y).
    x_root: i32,
    y_root: i32,
    /// The mouse button of a press or a release (%b).
    button: i32,
    /// The name of the key, such as "Return" or "a" (%K).
    keysym: []const u8,
    /// The text of the key (%A).
    char: []const u8,
    /// The turn of the mouse wheel (%D).
    delta: f64,
    /// The size of the widget in a Configure event (%w %h).
    width: i32,
    height: i32,
    /// The mask of the modifier keys and buttons (%s).
    state: i32,
    /// The data of a virtual event of `event generate -data` (%d).
    data: []const u8,
};

/// The options of `event generate`. `sequence` is the event, such as
/// "<Button-1>" or "<<Changed>>".
pub const EventGenerate = struct {
    sequence: []const u8,
    x: ?i32 = null,
    y: ?i32 = null,
    rootx: ?i32 = null,
    rooty: ?i32 = null,
    button: ?i32 = null,
    keysym: ?[]const u8 = null,
    delta: ?i32 = null,
    state: ?i32 = null,
    width: ?i32 = null,
    height: ?i32 = null,
    /// The data of a virtual event (%d).
    data: ?[]const u8 = null,
    /// "now", "tail", "head", or "mark": when the event runs.
    when: ?[]const u8 = null,
    /// Moves the pointer to x and y.
    warp: ?bool = null,
    /// The window id of the sibling below the window (%a).
    above: ?[]const u8 = null,
    /// The border width of the window (%B).
    borderwidth: ?i32 = null,
    /// The count of Expose events that follow (%c).
    count: ?i32 = null,
    /// The detail of a crossing or focus event, such as "NotifyAncestor" (%d).
    detail: ?[]const u8 = null,
    /// Whether the window has the focus (%f).
    focus: ?bool = null,
    /// The mode of a crossing or focus event, such as "NotifyNormal" (%m).
    mode: ?[]const u8 = null,
    /// The override-redirect flag (%o).
    override: ?bool = null,
    /// "PlaceOnTop" or "PlaceOnBottom" (%p).
    place: ?[]const u8 = null,
    /// The root window, a path or an id (%R).
    root: ?[]const u8 = null,
    /// The send_event flag (%E).
    sendevent: ?bool = null,
    /// The serial number of the event (%#).
    serial: ?i32 = null,
    /// The subwindow, a path or an id (%S).
    subwindow: ?[]const u8 = null,
    /// The window of a Configure, Map, or other structure event (%W).
    window: ?[]const u8 = null,
};

/// The text of `clipboard append`.
pub const TextArg = struct { text: []const u8 };
/// The options of `ztk::pdfview`: the path of the new widget, the document of `ztcl::pdf open` or
/// `create`, the zoom (`fitwidth`, `fitpage`, or a percent), and the
/// pixels between two pages.
pub const PdfView = struct {
    path: []const u8,
    document: ?[]const u8 = null,
    zoom: ?[]const u8 = null,
    gap: ?i32 = null,
};
/// The title of `wm title`.
pub const Title = struct { title: []const u8 };
/// The size and the place of `wm geometry`, such as "400x300+10+20".
pub const Geometry = struct { geometry: []const u8 };

/// The time and the command of `after`.
pub const After = struct { ms: i32, command: Callback(Press) };

/// The command of `after idle`.
pub const AfterIdle = struct { command: Callback(Press) };

/// The id of a timer of `after`.
pub const Id = struct { id: []const u8 };

/// The text and the politeness of `ztk::announce`.
pub const Announce = struct {
    text: []const u8,
    /// `polite` (the default) or `assertive`.
    politeness: ?[]const u8 = null,
};

/// The text and the options of `ztk::toast`.
pub const Toast = struct {
    text: []const u8,
    /// The time that the message stays, in milliseconds (2500).
    duration: ?i32 = null,
};

// ---- The arguments of the methods of the widgets ----
//
// An index is the text of Tk, as "end", "insert", "3", or the "1.0" of a
// text widget, so each language has one type for it.

/// An index of a widget.
pub const IndexArg = struct { index: []const u8 };
/// The indexes from `first` to `last`.
pub const Range = struct { first: []const u8, last: []const u8 };
/// Text to put at an index.
pub const InsertText = struct { index: []const u8, text: []const u8 };
/// An item of a canvas or a treeview: an id or a tag.
pub const Item = struct { item: []const u8 };
/// The selection mode of `ztk::canvas select`: the tag of the selection,
/// whether the handles show, and the rule of the marquee (enclosed,
/// overlapping, or none).
pub const CanvasSelect = struct { tag: ?[]const u8 = null, handles: ?bool = null, marquee: ?[]const u8 = null };
/// A list of the IDs or the tags of canvas items, as a Tcl list.
pub const Ids = struct { ids: []const u8 };
/// Many items of one type (`bulk create`): an item for each N numbers of
/// the Tcl list coords, with N from stride, and the same options.
pub const CanvasBulkCreate = struct {
    kind: []const u8,
    coords: []const u8,
    stride: ?i32 = null,
    fill: ?[]const u8 = null,
    outline: ?[]const u8 = null,
    width: ?f64 = null,
    tags: ?[]const u8 = null,
    parent: ?[]const u8 = null,
};
/// The options of many items (`bulk configure`): item K of the Tcl list
/// ids gets value K of each list.
pub const CanvasBulkConfigure = struct {
    ids: []const u8,
    fill: ?[]const u8 = null,
    outline: ?[]const u8 = null,
    width: ?[]const u8 = null,
    tags: ?[]const u8 = null,
};
/// A rect of a canvas for `svg` and `pdf`: the region of the scroll by
/// default.
pub const CanvasRegion = struct { x: ?f64 = null, y: ?f64 = null, width: ?f64 = null, height: ?f64 = null };
/// An SVG document to read into items (`svg import`), with the tags of
/// the new items.
pub const CanvasSvgImport = struct { data: []const u8, tags: ?[]const u8 = null };
/// The record of the history of a canvas: on or off, and the count of
/// steps that it keeps (`history on -limit N`).
pub const CanvasHistory = struct { on: bool, limit: ?i32 = null };
/// The label of a step of the history (`history mark`).
pub const Label = struct { label: []const u8 };
/// A step of the history (`history get`).
pub const Step = struct { step: i32 };
/// A point of a canvas for `pick`: the halo is the distance in pixels
/// that still hits an item, and group gives the top group of the item.
pub const CanvasPick = struct { x: f64, y: f64, halo: ?f64 = null, group: ?bool = null };
/// A point of a canvas for `snap` and the rules of the snap.
pub const CanvasSnap = struct {
    x: f64,
    y: f64,
    radius: ?f64 = null,
    targets: ?[]const u8 = null,
    exclude: ?[]const u8 = null,
    tags: ?[]const u8 = null,
    visible: ?bool = null,
    unlocked: ?bool = null,
    box: ?[]const u8 = null,
};
/// An artboard of a canvas (`artboard create` and `configure`): its name,
/// and its box as "X0 Y0 X1 Y1", or a paper size such as "A4" or "W H" at
/// the origin "X Y". The orientation is
/// "portrait", "landscape", or "" to keep a size as given.
pub const CanvasArtboard = struct {
    name: []const u8,
    box: ?[]const u8 = null,
    size: ?[]const u8 = null,
    origin: ?[]const u8 = null,
    orientation: ?[]const u8 = null,
    fill: ?[]const u8 = null,
    visible: ?bool = null,
};
/// A guide of a canvas (`guide create`): at an x, at a y, or at an angle in
/// degrees counterclockwise through the point "X Y".
pub const CanvasGuide = struct {
    x: ?f64 = null,
    y: ?f64 = null,
    angle: ?f64 = null,
    through: ?[]const u8 = null,
};
/// The new place of a guide of a canvas (`guide configure`).
pub const CanvasSetGuide = struct {
    name: []const u8,
    x: ?f64 = null,
    y: ?f64 = null,
    angle: ?f64 = null,
    through: ?[]const u8 = null,
};
/// A picture of the drawing API drawn into a photo (`ztk::draw render`).
pub const DrawRender = struct { name: []const u8, photo: []const u8, width: i32, height: i32, scale: ?i32 = null };
/// A picture of the drawing API and the size of its page.
pub const DrawPage = struct { name: []const u8, width: f64, height: f64 };
/// A call of a function of the page of a web view: the command gets its
/// result, and the function path is such as "app.update".
pub const WebviewCall = struct { command: Callback(Data), function: []const u8 };
/// The command of a name that the page calls with `ztk.call` (bind): it
/// gets the last argument.
pub const WebviewBind = struct { name: []const u8, command: Callback(Data) };
/// The command of an event of the page, `ztk.emit` (on): it gets the data.
pub const WebviewOn = struct { event: []const u8, command: Callback(Data) };
/// A new item of a canvas: its kind, such as "rectangle", "oval",
/// "line", "polygon", or "text", its coordinates as a Tcl list, such as
/// "10 10 80 40", and some options. The kind "group" has no coordinates,
/// and `parent` is the group of the new item.
pub const CanvasItem = struct {
    kind: []const u8,
    coords: []const u8,
    fill: ?[]const u8 = null,
    outline: ?[]const u8 = null,
    width: ?i32 = null,
    text: ?[]const u8 = null,
    tags: ?[]const u8 = null,
    parent: ?[]const u8 = null,
};
/// Items that go into a group of a canvas (`group add`), at the top or
/// next to an item of the group.
pub const CanvasGroupAdd = struct { group: []const u8, items: []const u8, above: ?[]const u8 = null, below: ?[]const u8 = null };
/// The coordinates of an item, as a Tcl list.
pub const ItemCoords = struct { item: []const u8, coords: []const u8 };
/// An option of an item and its value, such as "-fill" and "red".
pub const ItemOption = struct { item: []const u8, option: []const u8, value: []const u8 };
/// An option of an item, such as "-fill".
pub const ItemLookup = struct { item: []const u8, option: []const u8 };
/// A move of an item by `dx` and `dy` pixels.
pub const ItemMove = struct { item: []const u8, dx: i32, dy: i32 };
/// A new item of a treeview under `parent` ("" for the top) at `index`.
pub const TreeItem = struct {
    parent: []const u8,
    index: []const u8,
    text: ?[]const u8 = null,
    /// The values of the columns, as a Tcl list.
    values: ?[]const u8 = null,
    open: ?bool = null,
};
/// The value of a column of an item of a treeview.
pub const TreeCell = struct { item: []const u8, column: []const u8, value: []const u8 };
/// A child widget of a container, such as a page of a notebook.
pub const Child = struct { child: Widget };
/// Which panes of a panedwindow get the extra space (`-stretch`).
pub const Stretch = enum { always, first, last, middle, never };
/// A child widget and its options as a pane (`panedwindow add`). A
/// panedwindow has each option but `weight`; a ttk::panedwindow has only
/// `weight`.
pub const PaneAdd = struct {
    child: Widget,
    /// The pane goes after this pane, or before it.
    after: ?Widget = null,
    before: ?Widget = null,
    height: ?i32 = null,
    hide: ?bool = null,
    /// The smallest size along the orient of the panedwindow.
    minsize: ?i32 = null,
    padx: ?i32 = null,
    pady: ?i32 = null,
    /// The sides that the child sticks to, such as "nsew".
    sticky: ?[]const u8 = null,
    stretch: ?Stretch = null,
    width: ?i32 = null,
    /// The share of the pane in a change of the size (ttk).
    weight: ?i32 = null,
};
/// A time in milliseconds.
pub const Interval = struct { interval: i32 };
/// An amount, as of `ttk::progressbar step`.
pub const Amount = struct { amount: f64 };

/// The text of a stylesheet of `ztk::style add`.
pub const Css = struct { css: []const u8 };
/// A file of the folder of the main script, for `ztk::style load`.
pub const FileArg = struct { file: []const u8 };
/// A wasm app and where it runs (`ztk::wasm::run`): the frame of its root
/// (`.` by default) and the compute limit of each call of the module.
pub const WasmRun = struct { file: []const u8, in: ?[]const u8 = null, compute: ?i64 = null };
/// An id of a wasm app and the frame of the app (`ztk::wasm::widget -in`).
pub const WasmId = struct { id: []const u8, in: ?[]const u8 = null };
/// A name of a setting, such as a theme, a scheme, or a style class.
pub const Name = struct { name: []const u8 };
/// A CSS property, such as "background-color", or a variable, such as
/// "--accent" (`ztk::style get`).
pub const Property = struct { property: []const u8 };
/// An option of a style of ttk and its value, such as "TButton",
/// "-foreground", and "red" (`ttk::style configure`).
pub const TtkConfigure = struct { style: []const u8, option: []const u8, value: []const u8 };
/// An option of a style of ttk, such as "TButton" and "-foreground"
/// (`ttk::style lookup`).
pub const TtkLookup = struct { style: []const u8, option: []const u8 };

/// A feature of `ztk::has`, such as "tray" or "native-menus".
pub const Feature = struct { feature: []const u8 };

/// A package of `ztk get`, with an optional version: `chromium@156.0.34`
/// (`ztk::get`).
pub const Package = struct { name: []const u8 };

/// The binding tags of a widget, as a Tcl list in their order, such as
/// ".b Button . all" (`bindtags`).
pub const Tags = struct { tags: []const u8 };

/// A named font and its look (`font create`, `font configure`).
pub const FontSpec = struct {
    name: []const u8,
    /// The family, such as "Helvetica" or "Courier".
    family: ?[]const u8 = null,
    /// The size in points, or in pixels when it is negative.
    size: ?i64 = null,
    /// normal or bold.
    weight: ?[]const u8 = null,
    /// roman or italic.
    slant: ?[]const u8 = null,
    underline: ?bool = null,
    overstrike: ?bool = null,
};
/// The fill of a path of a picture of `ztk::draw`: the name of the
/// picture, the path data of SVG, and its paint.
pub const DrawFill = struct {
    name: []const u8,
    d: []const u8,
    /// A color of Tk or "#rrggbbaa"; black when it is not given.
    color: ?[]const u8 = null,
    /// From 0 to 1.
    opacity: ?f64 = null,
};
/// The ends of an open subpath of a stroke of `ztk::draw`.
pub const DrawCap = enum { butt, round, square };
/// The corners of a stroke of `ztk::draw`.
pub const DrawJoin = enum { miter, round, bevel };
/// The stroke of a path of a picture of `ztk::draw`.
pub const DrawStroke = struct {
    name: []const u8,
    d: []const u8,
    color: ?[]const u8 = null,
    /// The width of the line in pixels.
    width: ?f64 = null,
    cap: ?DrawCap = null,
    join: ?DrawJoin = null,
    miterlimit: ?f64 = null,
    /// The lengths on and off in pixels, as a Tcl list, such as "8 4".
    dash: ?[]const u8 = null,
    opacity: ?f64 = null,
};
/// A rect of a picture of `ztk::draw`: a box with radii and a border.
pub const DrawRect = struct {
    name: []const u8,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    /// A color of Tk or "#rrggbbaa"; black when it is not given.
    color: ?[]const u8 = null,
    /// One radius, or four as a Tcl list: top-left, top-right,
    /// bottom-right, and bottom-left.
    radius: ?[]const u8 = null,
    /// Smooth corners (superellipses) in place of round ones.
    smooth: ?bool = null,
    /// The width of the border, inside the rect.
    borderwidth: ?f64 = null,
    bordercolor: ?[]const u8 = null,
    opacity: ?f64 = null,
};
/// A line of text of a picture of `ztk::draw`, with the left end of its
/// base line at (x, y).
pub const DrawText = struct {
    name: []const u8,
    x: f64,
    y: f64,
    text: []const u8,
    /// A font of Tk; TkDefaultFont when it is not given.
    font: ?[]const u8 = null,
    color: ?[]const u8 = null,
    opacity: ?f64 = null,
};
/// A photo stretched to a rect of a picture of `ztk::draw`.
pub const DrawImage = struct {
    name: []const u8,
    photo: []const u8,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    opacity: ?f64 = null,
    /// The nearest pixel of the photo for each pixel, in place of the
    /// bilinear filter.
    nearest: ?bool = null,
};
/// A state of a picture of `ztk::draw` until its pop.
pub const DrawPush = struct {
    name: []const u8,
    /// Six numbers as a Tcl list, "a b c d e f", as the transform of a
    /// canvas item.
    transform: ?[]const u8 = null,
    /// "x y width height" in the units at the push.
    clip: ?[]const u8 = null,
    opacity: ?f64 = null,
};
/// Another picture drawn inside a picture of `ztk::draw`.
pub const DrawPicture = struct {
    name: []const u8,
    other: []const u8,
    transform: ?[]const u8 = null,
};
/// A font and a text to measure (`font measure`).
pub const FontText = struct { font: []const u8, text: []const u8 };
/// A font and an option of it, such as "-size" or "-ascent".
pub const FontQuery = struct { font: []const u8, option: []const u8 };

/// A photo image and where its picture comes from (`image create
/// photo`): a file, or the data of a PNG or a GIF as base64.
pub const Photo = struct {
    name: []const u8,
    file: ?[]const u8 = null,
    data: ?[]const u8 = null,
    /// The format of the file or the data, such as "png".
    format: ?[]const u8 = null,
    width: ?i64 = null,
    height: ?i64 = null,
};

/// An icon image and its path (`image create icon`): SVG path data that
/// a widget draws in the color of its own text.
pub const Icon = struct {
    name: []const u8,
    /// The text of the attribute d of an SVG path, in viewbox units.
    data: []const u8,
    /// The width and the height in logical pixels (16).
    size: ?i64 = null,
    /// The width of the line in viewbox units, or 0 for a fill (0).
    stroke: ?f64 = null,
    /// "X Y WIDTH HEIGHT" of the path units that fill the icon (0 0 24 24).
    viewbox: ?[]const u8 = null,
    /// A fixed color; empty for the color of the text of the widget.
    foreground: ?[]const u8 = null,
};

/// An entry of the option database, such as "*Button.background" and
/// "gray90" (`option add`).
pub const OptionAdd = struct { pattern: []const u8, value: []const u8 };
/// The name and the class of an option of the database, such as
/// "background" and "Background" (`option get`).
pub const OptionQuery = struct { name: []const u8, class: []const u8 };

/// A selection, such as PRIMARY or CLIPBOARD, and the type of its data,
/// such as STRING (`selection get`).
pub const SelectionGet = struct { selection: ?[]const u8 = null, type_: ?[]const u8 = null };
/// A selection, such as PRIMARY or CLIPBOARD (`selection clear`).
pub const SelectionName = struct { selection: ?[]const u8 = null };

/// The pixels of a point (`tk scaling`).
pub const Scaling = struct { factor: f64 };

/// A time in milliseconds (`ztk::clock set`).
pub const Ms = struct { ms: i64 };
/// The format of the file of `ztk::snapshot -format`.
pub const SnapshotFormat = enum { png, webp, pdf };
pub const SnapshotAs = struct { format: SnapshotFormat };
/// A count, as the badge of `ztk::taskbar badge`.
pub const Count = struct { count: i64 };
/// The options of `ztk::lamplight`, the light that follows the focus.
pub const Lamplight = struct {
    enabled: ?bool = null,
    /// A color, or "" for the focus outline color of the widget.
    color: ?[]const u8 = null,
    /// The width of the ring, in pixels from 1 to 16.
    width: ?i64 = null,
    /// The radius of its corners, in pixels from 0 to 64.
    radius: ?i64 = null,
    /// The space between the widget and the ring, in pixels from -16 to 32.
    pad: ?i64 = null,
    /// The time of the glide to a new widget, in ms from 0 to 5000.
    duration: ?i64 = null,
};
/// The progress of `ztk::taskbar progress`: none, indeterminate, or a
/// value from 0 to 1, and with a value, the state normal, paused, or
/// error.
pub const ProgressValue = struct { value: []const u8, state: ?[]const u8 = null };
/// A global shortcut, such as "Control-Alt-k", and its command
/// (`ztk::hotkey add`).
pub const Hotkey = struct { sequence: []const u8, command: Callback(Press) };
/// An action of the table of shortcuts: its name, its keys as a Tcl
/// list, such as "Primary+Z" or "Shift+Primary+Z Primary+Y", and the
/// label of its tip (`ztk::shortcut add`).
pub const Shortcut = struct { action: []const u8, keys: []const u8, label: ?[]const u8 = null };
/// The command of an action of the table of shortcuts (`ztk::shortcut command`).
pub const ShortcutCommand = struct { action: []const u8, command: Callback(Press) };
/// The name of an action of the table of shortcuts (`ztk::shortcut`).
pub const ShortcutAction = struct { action: []const u8 };
/// The options of a document (`ztk::document create` and `configure`):
/// the window of its title and close button, the name of the app in the
/// title, and the options of the file dialogs.
pub const DocumentOptions = struct {
    name: []const u8,
    window: ?Widget = null,
    app: ?[]const u8 = null,
    /// A list of {label patterns} pairs, as for tk_getOpenFile.
    filetypes: ?[]const u8 = null,
    defaultextension: ?[]const u8 = null,
    initialdir: ?[]const u8 = null,
    /// A text or a canvas whose undo history sets the modified state.
    history: ?Widget = null,
    /// Seconds from a change to the write of a recovery file; 0 is off.
    autosave: ?u32 = null,
    /// The name of the document type: `-read` and `-write` get it after
    /// the path, and `open` and `saveas` set it from the extension.
    type_: ?[]const u8 = null,
};
/// A command of a document that gets the path of the file
/// (`-read` and `-write`): the path is the data of the event.
pub const DocumentFile = struct { name: []const u8, command: Callback(Path) };
/// The type and the path of an export (`export`); empty ones ask with
/// tk_getSaveFile.
pub const DocumentExport = struct { name: []const u8, type_: []const u8 = "", file: []const u8 = "" };
/// A command of a document with no argument (`-new` and `-changed`).
pub const DocumentCommand = struct { name: []const u8, command: Callback(Press) };
/// The path of `open`; an empty path asks with tk_getOpenFile.
pub const DocumentOpen = struct { name: []const u8, file: []const u8 };
/// The document types of `ztk::documents configure -types`.
pub const DocumentsTypes = struct { types: []const u8 };
/// The command of `-opencommand` (it gets the path) or `-newcommand`
/// (it gets the type).
pub const DocumentsCommand = struct { command: Callback(Data) };
/// The type of `ztk::documents new`; empty for the first editor type.
pub const DocumentsNew = struct { doc_type: []const u8 = "" };
/// The modified flag of a document.
pub const DocumentModified = struct { name: []const u8, modified: bool };
/// A change of the change count of a document (`DOCUMENT change`).
pub const DocumentChangeKind = enum { done, undone, redone, cleared };
pub const DocumentChange = struct { name: []const u8, change: DocumentChangeKind };
/// A limit and the script that runs under it (`ztk::limit`).
pub const Limited = struct { limit: i64, script: []const u8 };

/// A point of `ztk::inject`, and the modifiers that are down, such as
/// "Shift Control".
pub const PointerArgs = struct { x: i64, y: i64, state: ?[]const u8 = null };
/// A mouse button and a point of `ztk::inject press` and `release`.
pub const ButtonArgs = struct { button: i64, x: i64, y: i64, state: ?[]const u8 = null };
/// A turn of the wheel at a point: 120 is one step up (`ztk::inject wheel`).
pub const WheelArgs = struct { x: i64, y: i64, delta: i64, state: ?[]const u8 = null };
/// A key symbol, such as "Return" or "a" (`ztk::inject key`).
pub const KeyArgs = struct { keysym: []const u8, state: ?[]const u8 = null };
/// Text that the keyboard types (`ztk::inject text`).
pub const TypedText = struct { text: []const u8, state: ?[]const u8 = null };
/// A URL that the system opens in the app (`ztk::inject url`).
pub const UrlArg = struct { url: []const u8 };
/// The answer of a dialog: a path, a button name, or a color (`ztk::inject dialog`).
pub const AnswerArg = struct { answer: []const u8 };

/// A rectangle of a photo into another photo (`ztk::photo crop`).
pub const CropArgs = struct { src: []const u8, dst: []const u8, x1: i64, y1: i64, x2: i64, y2: i64 };
/// A flip of a photo: horizontal or vertical (`ztk::photo flip`).
pub const FlipArgs = struct { src: []const u8, dst: []const u8, axis: []const u8 };
/// An EXIF orientation from 1 to 8 to undo (`ztk::photo orient`).
pub const OrientArgs = struct { src: []const u8, dst: []const u8, orientation: i64 };
/// A new size of a photo; 0 keeps the aspect (`ztk::photo resize`).
pub const ResizeArgs = struct {
    src: []const u8,
    dst: []const u8,
    width: i64,
    height: i64,
    /// smooth or nearest.
    filter: ?[]const u8 = null,
};
/// A turn of a photo in degrees, anticlockwise (`ztk::photo rotate`).
pub const RotateArgs = struct { src: []const u8, dst: []const u8, degrees: i64, background: ?[]const u8 = null };
/// The bytes of a JPEG as base64 (`ztk::photo orientation`).
pub const ImageData = struct { data: []const u8 };

/// A photo and the data to put into it: image data, a color, or a list
/// of rows of colors (`IMAGENAME put`).
pub const ImagePut = struct {
    name: []const u8,
    data: []const u8,
    /// The format of the data, such as "png".
    format: ?[]const u8 = null,
};
/// A photo and a pixel of it (`IMAGENAME get`).
pub const ImagePixel = struct { name: []const u8, x: i64, y: i64 };
/// A photo and the form of its data (`IMAGENAME data`).
pub const ImageDataOptions = struct {
    name: []const u8,
    /// The format, such as "png".
    format: ?[]const u8 = null,
    /// The color of the transparent pixels.
    background: ?[]const u8 = null,
};
/// A photo, a file, and its format (`IMAGENAME write`).
pub const ImageWrite = struct {
    name: []const u8,
    file: []const u8,
    format: ?[]const u8 = null,
    /// The color of the transparent pixels.
    background: ?[]const u8 = null,
};
/// A photo and a file to read into it (`IMAGENAME read`).
pub const ImageRead = struct {
    name: []const u8,
    file: []const u8,
    format: ?[]const u8 = null,
};
/// A photo and the photo to copy into it (`IMAGENAME copy`).
pub const ImageCopy = struct {
    name: []const u8,
    source: []const u8,
    /// overlay, the default, or set.
    compositingrule: ?[]const u8 = null,
};
/// An image and the name of an option, such as "-width" (`IMAGENAME cget`).
pub const ImageOption = struct { name: []const u8, option: []const u8 };

/// An animation of one option of a widget to a value, such as
/// "-background" to "red" (`ztk::animate`).
pub const AnimateArgs = struct {
    option: []const u8,
    value: []const u8,
    duration: ?i64 = null,
    /// linear, ease, ease-in, ease-out, ease-in-out, or a cubic-bezier.
    easing: ?[]const u8 = null,
    delay: ?i64 = null,
    repeat: ?i64 = null,
};

/// The options of a flex container (`flex container`).
pub const FlexBox = struct {
    /// row, row-reverse, column, or column-reverse.
    direction: ?[]const u8 = null,
    /// nowrap, wrap, or wrap-reverse.
    wrap: ?[]const u8 = null,
    /// start, end, center, space-between, space-around, or space-evenly.
    justify: ?[]const u8 = null,
    /// start, end, center, or stretch.
    align_: ?[]const u8 = null,
    aligncontent: ?[]const u8 = null,
    /// One or two screen distances.
    gap: ?[]const u8 = null,
    /// One to four screen distances.
    padding: ?[]const u8 = null,
};
/// The options of an item of a flex container (`flex configure`).
pub const FlexItem = struct {
    grow: ?f64 = null,
    shrink: ?f64 = null,
    /// auto or a screen distance.
    basis: ?[]const u8 = null,
    /// auto, start, end, center, or stretch.
    align_: ?[]const u8 = null,
    order: ?i64 = null,
    /// One to four screen distances.
    margin: ?[]const u8 = null,
};

/// A new icon of the tray of the system (`ztk::tray create`).
pub const TrayArgs = struct {
    command: Callback(Action),
    /// A photo image.
    image: ?[]const u8 = null,
    tooltip: ?[]const u8 = null,
    menu: ?Widget = null,
    /// macOS: the image in the colors of the menu bar.
    template: ?bool = null,
};
/// The options of an icon of the tray (`ztk::tray configure`).
pub const TrayOptions = struct {
    name: []const u8,
    image: ?[]const u8 = null,
    tooltip: ?[]const u8 = null,
    menu: ?Widget = null,
    template: ?bool = null,
};

/// The data of a drag out of the app (`ztk::dnd drag`).
pub const DragArgs = struct {
    /// The paths of the files, as a Tcl list.
    files: ?[]const u8 = null,
    text: ?[]const u8 = null,
    move_: ?bool = null,
    /// A photo image that the pointer carries.
    image: ?[]const u8 = null,
};

/// An option of a widget, such as "-background".
pub const OptionName = struct { option: []const u8 };
/// The ring of records of `ztk::debug trace start`.
pub const TraceStart = struct {
    /// The kinds to record, as a Tcl list: event, motion, binding,
    /// command, option, geometry, ...
    kinds: ?[]const u8 = null,
    /// The most records in the ring.
    size: ?i64 = null,
};
/// The filters of `ztk::debug trace records`.
pub const TraceFilter = struct {
    kind: ?[]const u8 = null,
    widget: ?[]const u8 = null,
    match_: ?[]const u8 = null,
    cause: ?i64 = null,
    since: ?i64 = null,
    last: ?i64 = null,
};
/// A mark of `ztk::debug diff`, and the most difference of a pixel that
/// counts as no change.
pub const DiffArgs = struct { name: []const u8, tolerance: ?i64 = null };

/// The sources of an action of a game (`ztk::game action`).
pub const ActionSources = struct {
    name: []const u8,
    /// Key names, as bind names them, as a Tcl list.
    keys: ?[]const u8 = null,
    /// Touch zones, as a Tcl list.
    touch: ?[]const u8 = null,
    /// Buttons of a controller, as a Tcl list.
    pad: ?[]const u8 = null,
};
/// The sources of an axis of a game (`ztk::game axis`).
pub const AxisSources = struct {
    name: []const u8,
    /// The negative key and the positive key, as a Tcl list.
    keys: ?[]const u8 = null,
    /// x or y: a drag of the pointer.
    drag: ?[]const u8 = null,
    pad: ?[]const u8 = null,
    /// x or y: the tilt of the device.
    tilt: ?[]const u8 = null,
};
/// The loop of a game (`ztk::game loop`).
pub const LoopOptions = struct {
    /// Runs at each step.
    update: Callback(Press),
    /// The steps in each second, from 1 to 1000.
    rate: ?i64 = null,
    /// The compute units of one run of update; 0 is no budget.
    budget: ?i64 = null,
    /// The most steps in one frame.
    maxsteps: ?i64 = null,
    pauseonblur: ?bool = null,
    /// The speed of the time of the game.
    scale: ?f64 = null,
};
/// The script of each frame of a game (`ztk::game loop -draw`).
pub const GameDraw = struct { draw: Callback(Press) };
/// The speed of a game: 0.5 runs it at half speed, and 0 runs no step
/// (`ztk::game loop -scale`).
pub const GameScale = struct { scale: f64 };
/// The fit of a game in its toplevel (`ztk::game view`).
pub const GameView = struct {
    /// The logical size of the game, as a list {W H}.
    size: ?[]const u8 = null,
    /// letterbox, fill, integer, or none.
    fit: ?[]const u8 = null,
    /// landscape, portrait, or any.
    orientation: ?[]const u8 = null,
    fullscreen: ?bool = null,
};
/// A save of a game: a name and a dict (`ztk::game save`).
pub const GameSave = struct { name: []const u8, dict: []const u8 };
/// A save of a game and the dict under it (`ztk::game load`).
pub const GameLoad = struct { name: []const u8, defaults: []const u8 };
/// The range of a random integer (`ztk::game random`).
pub const RandomRange = struct { min: i64, max: i64 };
/// The seed of the generator of a game (`ztk::game random -seed`).
pub const Seed = struct { seed: i64 };

/// A new scene: a canvas with a backdrop (`ztk::scene create`).
pub const SceneOptions = struct {
    pathname: []const u8,
    width: ?[]const u8 = null,
    height: ?[]const u8 = null,
    background: ?[]const u8 = null,
};
/// A script of the commands of the canvas (`ztk::scene backdrop`).
pub const Script = struct { script: []const u8 };
/// A rectangle of the backdrop in a color (`ztk::scene paint`).
pub const PaintArgs = struct { color: []const u8, x0: f64, y0: f64, x1: f64, y1: f64 };
/// A script that runs at each frame (`ztk::scene animate`).
pub const SceneAnimate = struct {
    script: []const u8,
    /// The most frames in each second, from 1 to 120.
    fps: ?i64 = null,
    /// The time until the end in milliseconds; 0 is no end.
    for_: ?i64 = null,
};

/// The place of `tk_popup` on the screen.
pub const Popup = struct { x: i32, y: i32 };

/// The options of `tk_messageBox`.
pub const MessageBox = struct {
    title: ?[]const u8 = null,
    message: ?[]const u8 = null,
    /// More text, under the message.
    detail: ?[]const u8 = null,
    /// error, info, question, or warning.
    icon: ?[]const u8 = null,
    /// The buttons: ok, okcancel, yesno, yesnocancel, retrycancel, or
    /// abortretryignore.
    type_: ?[]const u8 = null,
    /// The name of the button of the Return key, such as "yes".
    default_: ?[]const u8 = null,
    /// The window that the dialog belongs to.
    parent: ?Widget = null,
};

/// The options of `tk_chooseColor`.
pub const ChooseColor = struct {
    /// The color that the chooser shows first, such as "#ff8000".
    initialcolor: ?[]const u8 = null,
    title: ?[]const u8 = null,
    parent: ?Widget = null,
};

/// The options of `tk_getOpenFile` and `tk_getSaveFile`.
pub const FileDialog = struct {
    title: ?[]const u8 = null,
    /// The folder that the chooser shows first.
    initialdir: ?[]const u8 = null,
    /// The name of the file that the chooser shows first.
    initialfile: ?[]const u8 = null,
    /// The extension added to a name with none, such as ".txt".
    defaultextension: ?[]const u8 = null,
    /// The kinds of files, as a Tcl list: {{Text files} {.txt}} {{All files} *}.
    filetypes: ?[]const u8 = null,
    parent: ?Widget = null,
};

/// The options of `tk_chooseDirectory`.
pub const ChooseDirectory = struct {
    title: ?[]const u8 = null,
    initialdir: ?[]const u8 = null,
    /// The folder must exist.
    mustexist: ?bool = null,
    parent: ?Widget = null,
};

/// The arguments of `bind`: the event pattern, such as "<Button-1>" or
/// "<Key-Return>", and the function that it calls.
pub const Bind = struct {
    sequence: []const u8,
    command: Callback(Event),
};

/// The action of a tray icon: click, double, or menu (the `%a` of the
/// `-command` of `ztk::tray`).
pub const Action = struct { widget: Widget, data: []const u8 };

/// A path, the first word of the event (`-read` and `-write` of a
/// document, which get the path and then the type).
pub const Path = struct { widget: Widget, data: []const u8 };

/// An event with text: the status of `exitcommand`, the bytes of
/// `inputcommand`, or the path of the new menu of `tearoffcommand`.
pub const Data = struct { widget: Widget, data: []const u8 };

/// The event of `validatecommand` and `invalidcommand` (the `%` fields
/// of Tk). `validatecommand` returns true to take the change; Tk does
/// not read the result of `invalidcommand`.
pub const Validate = struct {
    widget: Widget,
    /// 1 for an insert, 0 for a delete, -1 for another validation (%d).
    action: i32,
    /// The index of the change, or -1 (%i).
    index: i32,
    /// The text after the change (%P).
    new: []const u8,
    /// The text before the change (%s).
    old: []const u8,
    /// The text of the insert or delete (%S).
    change: []const u8,
    /// What started the validation: key, focusin, focusout, or forced (%V).
    reason: []const u8,

    pub const Result = bool;
};

/// What a screen reader says about a widget. A widget with text needs no
/// name: the reader says its text.
pub const A11y = struct {
    /// The name, when the widget shows no text, such as a button with
    /// only an icon.
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
};

pub const Side = enum { top, bottom, left, right };
pub const Fill = enum { none, x, y, both };
pub const Anchor = enum { n, ne, e, se, s, sw, w, nw, center };
pub const Relief = enum { flat, raised, sunken, groove, ridge, solid };
/// The state of a widget that the user can use: `disabled` takes no
/// input and shows grayed out.
pub const State = enum { normal, active, disabled };
/// The state of an entry: `readonly` shows the text and lets the user
/// select it, but not edit it.
pub const EntryState = enum { normal, disabled, readonly };
/// Where the lines of a text sit in the width of the widget.
pub const Justify = enum { left, center, right };
/// The state of a listbox or a text: `disabled` takes no input.
pub const EditState = enum { normal, disabled };
/// How many items of a listbox the user selects, and how.
pub const SelectMode = enum { browse, single, multiple, extended };
/// Where a text breaks a line that is too long.
pub const Wrap = enum { none, char, word };
/// The direction of a scale or a scrollbar.
pub const Orient = enum { horizontal, vertical };

/// How `place` counts the border of the container: `inside` (the
/// default) places in the area inside the border.
pub const BorderMode = enum { inside, outside, ignore };

/// The options of `pack`. `padx` is the space on the left and the right;
/// with `padx_right`, `padx` is the space on the left only (Tk `-padx
/// {left right}`). `pady` and `pady_bottom` are the same for the top and
/// the bottom.
pub const Pack = struct {
    side: ?Side = null,
    fill: ?Fill = null,
    expand: ?bool = null,
    anchor: ?Anchor = null,
    padx: ?i32 = null,
    padx_right: ?i32 = null,
    pady: ?i32 = null,
    pady_bottom: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    /// The container, when it is not the parent.
    in_: ?Widget = null,
    /// Packs the widget before this one, in the order of the container.
    before: ?Widget = null,
    /// Packs the widget after this one.
    after: ?Widget = null,
};

/// The options of `grid`. The pads are as in `Pack`.
pub const Grid = struct {
    row: ?i32 = null,
    column: ?i32 = null,
    rowspan: ?i32 = null,
    columnspan: ?i32 = null,
    /// The sides that the widget sticks to, such as "nsew".
    sticky: ?[]const u8 = null,
    padx: ?i32 = null,
    padx_right: ?i32 = null,
    pady: ?i32 = null,
    pady_bottom: ?i32 = null,
    ipadx: ?i32 = null,
    ipady: ?i32 = null,
    /// The container, when it is not the parent.
    in_: ?Widget = null,
};

/// The options of `place`: a place in pixels (`x`, `width`), as a part
/// of the container from 0 to 1 (`relx`, `relwidth`), or both added.
pub const Place = struct {
    x: ?i32 = null,
    y: ?i32 = null,
    relx: ?f64 = null,
    rely: ?f64 = null,
    width: ?i32 = null,
    height: ?i32 = null,
    relwidth: ?f64 = null,
    relheight: ?f64 = null,
    /// The point of the widget at x and y.
    anchor: ?Anchor = null,
    bordermode: ?BorderMode = null,
    /// The container, when it is not the parent.
    in_: ?Widget = null,
};

/// The options of a column or a row of a grid (`grid columnconfigure`
/// and `grid rowconfigure`).
pub const GridLine = struct {
    /// The share of the extra space that the column or row takes.
    weight: ?i32 = null,
    /// The smallest size, in pixels.
    minsize: ?i32 = null,
    /// The space added to the largest widget of the column or row.
    pad: ?i32 = null,
    /// A group name: the columns or rows of a group have the same size.
    uniform: ?[]const u8 = null,
};

/// A state spec of a ttk widget, such as "disabled" or "!pressed".
pub const StateSpec = struct { statespec: []const u8 };
/// A point of a widget, in pixels from its top left corner.
pub const Xy = struct { x: i32, y: i32 };
/// The name of an element of a widget, such as "arrow1" of a scrollbar.
pub const Element = struct { element: []const u8 };
/// The first and the last fraction of a view, from 0 to 1.
pub const Fractions = struct { first: f64, last: f64 };
/// A move of the pointer, in pixels.
pub const Delta = struct { dx: i32, dy: i32 };
/// The value of a scale.
pub const ScaleValue = struct { value: f64 };
/// The x of the pointer at the start of a scan.
pub const ScanX = struct { x: i32 };
/// A tab of a notebook: its index, its child widget, or current.
pub const Tab = struct { tab: []const u8 };
/// A pane of a ttk panedwindow and its weight.
pub const PaneWeight = struct { child: Widget, weight: ?i32 = null };
/// A pane of a ttk panedwindow at a position, and its weight.
pub const PaneInsert = struct { position: []const u8, child: Widget, weight: ?i32 = null };
/// A pane of a panedwindow: its index or its child widget.
pub const Pane = struct { pane: []const u8 };
/// The index of a sash of a panedwindow.
pub const SashIndex = struct { index: i32 };
/// The index of a sash of a panedwindow and its new position.
pub const SashPos = struct { index: i32, position: i32 };
/// An item of a treeview, its new parent, and its index there.
pub const TreeMove = struct { item: []const u8, parent: []const u8, index: []const u8 };
/// A column of a treeview: its name, #0, or an index such as #1.
pub const Column = struct { column: []const u8 };
/// An option of a column of a treeview and its value.
pub const ColumnOption = struct { column: []const u8, option: []const u8, value: []const u8 };
/// A tag and a Tcl list of items.
pub const TagItems = struct { tagname: []const u8, items: []const u8 };
/// A column of a treeview and the x of the pointer.
pub const Drag = struct { column: []const u8, x: i32 };
/// A component and a point: region, item, column, row, or element.
pub const Identify = struct { component: []const u8, x: i32, y: i32 };
/// The name of a style of ttk, such as "TButton".
pub const Style = struct { style: []const u8 };

/// A tag, a search, and an item: search is withtag, above, or below.
pub const AddTag = struct { tagname: []const u8, search: []const u8, item: []const u8 };
/// A search of the items of a canvas and its item: withtag, above, or below.
pub const Find = struct { search: []const u8, item: []const u8 };
/// A binding of an event sequence on the items of a canvas.
pub const ItemBind = struct { item: []const u8, sequence: []const u8, command: Callback(Event) };
/// An x of the window, in pixels.
pub const ScreenX = struct { x: i32 };
/// A y of the window, in pixels.
pub const ScreenY = struct { y: i32 };
/// The characters of an item from first to last.
pub const ItemRange = struct { item: []const u8, first: []const u8, last: []const u8 };
/// An item and a tag to remove from it.
pub const ItemTag = struct { item: []const u8, tagname: []const u8 };
/// An item and an index of its text or its coordinates.
pub const ItemIndex = struct { item: []const u8, index: []const u8 };
/// Text to put at an index of an item.
pub const ItemInsert = struct { item: []const u8, index: []const u8, text: []const u8 };
/// An item, and the largest distance of a line from its curve.
pub const ItemTolerance = struct { item: []const u8, tolerance: f64 };
/// An item, and a fraction of its length, from 0 to 1.
pub const ItemFraction = struct { item: []const u8, fraction: f64 };
/// An item and a point of the canvas.
pub const ItemPoint = struct { item: []const u8, x: f64, y: f64 };
/// An item, an index of its coordinates, and a new point there.
pub const ItemIndexPoint = struct { item: []const u8, index: []const u8, x: f64, y: f64 };
/// The characters of an item from first to last, and their new text.
pub const ItemReplace = struct { item: []const u8, first: []const u8, last: []const u8, text: []const u8 };
/// An item, an origin, and the scale factors of x and y.
pub const ItemScale = struct { item: []const u8, x0: f64, y0: f64, sx: f64, sy: f64 };
/// An item, a center, and an angle in degrees.
pub const ItemRotate = struct { item: []const u8, x: f64, y: f64, angle: f64 };
/// Two indexes and an operator, such as <, ==, or >=.
pub const Compare = struct { index1: []const u8, op: []const u8, index2: []const u8 };
/// An index and an option, such as an embedded image and -name.
pub const IndexOption = struct { index: []const u8, option: []const u8 };
/// An index, an option, and its value.
pub const IndexOptionValue = struct { index: []const u8, option: []const u8, value: []const u8 };
/// A mark of a text.
pub const Mark = struct { mark: []const u8 };
/// A mark of a text and an index.
pub const MarkSet = struct { mark: []const u8, index: []const u8 };
/// A mark of a text and its side: left or right.
pub const MarkGravity = struct { mark: []const u8, gravity: []const u8 };
/// The characters from first to last, and their new text.
pub const Replace = struct { first: []const u8, last: []const u8, text: []const u8 };
/// A pattern and the index where the search starts.
pub const Search = struct { pattern: []const u8, index: []const u8 };
/// A tag and the characters from first to last.
pub const TagRange = struct { tagname: []const u8, first: []const u8, last: []const u8 };
/// A tag of a text widget and its options (`tag configure`). A null field
/// keeps its value.
pub const TextTag = struct {
    tagname: []const u8,
    background: ?[]const u8 = null,
    foreground: ?[]const u8 = null,
    font: ?[]const u8 = null,
    underline: ?bool = null,
    overstrike: ?bool = null,
    justify: ?Justify = null,
    /// The left margin of the first line of a paragraph, and of the
    /// other lines, in pixels.
    lmargin1: ?i32 = null,
    lmargin2: ?i32 = null,
    rmargin: ?i32 = null,
    /// The space above a paragraph, between its lines, and below it.
    spacing1: ?i32 = null,
    spacing2: ?i32 = null,
    spacing3: ?i32 = null,
    /// The shift of the baseline: up for a positive number.
    offset: ?i32 = null,
    elide: ?bool = null,
    wrap: ?Wrap = null,
};
/// Text to put at an index with tags, as a Tcl list (`insert`).
pub const TaggedText = struct { index: []const u8, text: []const u8, tags: []const u8 };
/// A tag, a sequence, and the command of a binding of the tag (`tag bind`).
pub const TagBind = struct { tagname: []const u8, sequence: []const u8, command: Callback(Event) };
/// A path of a new widget.
pub const PathArg = struct { newpath: []const u8 };
/// The y of a point of a widget, in pixels.
pub const YArg = struct { y: i32 };
/// A new entry of a menu: its kind, such as command, and its options.
pub const MenuEntry = struct { kind: []const u8, label: ?[]const u8 = null, command: ?Callback(Press) = null, accelerator: ?[]const u8 = null, underline: ?i32 = null, state: ?[]const u8 = null, variable: ?[]const u8 = null, value: ?[]const u8 = null, menu: ?[]const u8 = null, image: ?[]const u8 = null };
/// A new entry of a menu at an index: its kind and its options.
pub const MenuInsert = struct { index: []const u8, kind: []const u8, label: ?[]const u8 = null, command: ?Callback(Press) = null, accelerator: ?[]const u8 = null, underline: ?i32 = null, state: ?[]const u8 = null, variable: ?[]const u8 = null, value: ?[]const u8 = null, menu: ?[]const u8 = null, image: ?[]const u8 = null };
/// A pane of a panedwindow and an option.
pub const PaneOption = struct { pane: []const u8, option: []const u8 };
/// A pane of a panedwindow, an option, and its value.
pub const PaneSet = struct { pane: []const u8, option: []const u8, value: []const u8 };

/// The limits of the aspect ratio of a window: min and max as fractions.
pub const Aspect = struct { minnumer: i32, mindenom: i32, maxnumer: i32, maxdenom: i32 };
/// A width and a height.
pub const Size = struct { width: i32, height: i32 };
/// A width and a height, each 1 for on or 0 for off.
pub const Resizable = struct { width: bool, height: bool };
/// A boolean argument: true for on.
pub const Flag = struct { flag: bool };
/// A word argument, such as a name, a model, or a source.
pub const Word = struct { value: []const u8 };
/// A widget argument.
pub const Other = struct { other: Widget };
/// The name of a protocol of the window manager and its command.
pub const Protocol = struct { name: []const u8, command: Callback(Press) };
/// The base size and the steps of the grid of a window.
pub const WmGrid = struct { basewidth: i32, baseheight: i32, widthinc: i32, heightinc: i32 };
/// A distance of the screen, such as 2c or 10p.
pub const Distance = struct { distance: []const u8 };
/// A color, such as red or #ff0000.
pub const Color = struct { color: []const u8 };
/// A point of the screen.
pub const RootXy = struct { rootx: i32, rooty: i32 };
/// A cell of a grid: a column and a row.
pub const Cell = struct { column: i32, row: i32 };
/// A virtual event and an event sequence.
pub const Virtual = struct { name: []const u8, sequence: []const u8 };
/// A virtual event, such as <<Paste>>.
pub const VirtualName = struct { name: []const u8 };
/// A file and the family name for its fonts.
pub const FontLoad = struct { file: []const u8, family: ?[]const u8 = null };
/// The name of an image.
pub const ImageName = struct { image: []const u8 };
/// The options of the busy cursor of a window.
pub const Busy = struct { cursor: ?[]const u8 = null };
/// The place of the text cursor of a window, for input methods.
pub const Caret = struct { x: ?i32 = null, y: ?i32 = null, height: ?i32 = null };

/// The options of a native alert: its title, its message, its style, and its buttons as a list.
pub const NativeAlert = struct { title: ?[]const u8 = null, message: ?[]const u8 = null, style: ?[]const u8 = null, buttons: ?[]const u8 = null };
/// An object of the native views, such as a screen.
pub const ObjectArg = struct { object: []const u8 };
/// The options of a native button.
pub const NativeButton = struct { text: ?[]const u8 = null, style: ?[]const u8 = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native date picker.
pub const NativeDatePicker = struct { date: ?[]const u8 = null, mode: ?[]const u8 = null, style: ?[]const u8 = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native image view.
pub const NativeImage = struct { image: ?[]const u8 = null, fit: ?[]const u8 = null, height: ?i32 = null, hidden: ?bool = null };
/// The options of a native label.
pub const NativeLabel = struct { text: ?[]const u8 = null, color: ?[]const u8 = null, font: ?[]const u8 = null, lines: ?i32 = null, hidden: ?bool = null };
/// The options of a native screen: its title and its style.
pub const NativeScreen = struct { title: ?[]const u8 = null, style: ?[]const u8 = null };
/// The options of the photo picker of the system.
pub const NativePhotos = struct { limit: ?i32 = null, filter: ?[]const u8 = null, format: ?[]const u8 = null };
/// The options of a native picker or a segmented control: the items as a list and the selected index.
pub const NativeChoice = struct { items: ?[]const u8 = null, selected: ?i32 = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native slider.
pub const NativeSlider = struct { from: ?f64 = null, to: ?f64 = null, value: ?f64 = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native stack.
pub const NativeStack = struct { axis: ?[]const u8 = null, alignment: ?[]const u8 = null, spacing: ?i32 = null, hidden: ?bool = null };
/// The options of a native switch.
pub const NativeSwitch = struct { on: ?bool = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native tab screen.
pub const NativeTabs = struct { selected: ?i32 = null };
/// The options of a native text field.
pub const NativeTextField = struct { text: ?[]const u8 = null, placeholder: ?[]const u8 = null, keyboard: ?[]const u8 = null, secure: ?bool = null, enabled: ?bool = null, hidden: ?bool = null };
/// The options of a native text view.
pub const NativeTextView = struct { text: ?[]const u8 = null, font: ?[]const u8 = null, editable: ?bool = null, hidden: ?bool = null };
/// The accessible name and description of a widget.
/// The options of `ztk::accessible`: the role `status` or `alert`, or
/// `live` (`off`, `polite`, or `assertive`), makes a live region.
pub const Accessible = struct { name: ?[]const u8 = null, description: ?[]const u8 = null, role: ?[]const u8 = null, live: ?[]const u8 = null };
/// A menu widget.
pub const MenuArg = struct { menu: Widget };
/// A word to look up and its point in the window.
pub const Lookup = struct { text: []const u8, x: i32, y: i32 };
/// The tab mode and the tab group of a window.
pub const Tabbing = struct { mode: ?[]const u8 = null, group: ?[]const u8 = null };
/// The look of the title bar of a window of macOS.
pub const MacTitlebar = struct { style: ?[]const u8 = null, transparent: ?bool = null, fullsize: ?bool = null, title: ?bool = null };
/// The things to share: a text, a URL, or a file.
pub const ShareSheet = struct { text: ?[]const u8 = null, url: ?[]const u8 = null, file: ?[]const u8 = null, parent: ?Widget = null };
/// The kinds of the data of a drop, as a list, such as DND_Files.
pub const DropTypes = struct { kinds: []const u8 };
/// An item of a canvas.
pub const CanvasRef = struct { canvas: Widget, id: []const u8 };
/// A file extension and its program entry.
pub const FileAssoc = struct { extension: []const u8, name: ?[]const u8 = null, args: ?[]const u8 = null, icon: ?[]const u8 = null, iconindex: ?i32 = null };
/// A file extension, such as .txt.
pub const Extension = struct { extension: []const u8 };
/// A list of items, such as the tasks of a jump list.
pub const ListArg = struct { list: []const u8 };
/// The kind of a backdrop of a window, such as mica or acrylic.
pub const Backdrop = struct { kind: []const u8 };
/// The parent item of a call of a treeview, such as sort.
pub const TreeParent = struct { parent: []const u8 };
/// The parent item and the pattern of the search of a treeview.
pub const TreeSearch = struct { parent: []const u8, pattern: []const u8 };
/// A Tcl list of items of a treeview.
pub const TreeItems = struct { items: []const u8 };
