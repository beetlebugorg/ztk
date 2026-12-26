//! The Zig API of ztk: the main entry point (docs/zig-api.md, plan in
//! docs/dev/zig-api.md).
//!
//!     var ui: ztk.Ui = undefined;
//!     try ui.init(gpa, .{ .io = io });
//!     defer ui.deinit();
//!     const l = try ztk.Label.create(&ui, ui.root(), .{ .text = "Hello" });
//!     try l.pack(.{ .padx = 4 });
//!     try ui.run();
//!
//! The parts, one file each in `api/`:
//!
//! - `Ui.zig`: the app.
//! - `Widget.zig`: a widget of any class, and the words of its options.
//! - `Handle.zig`: the typed handle of a class, from its `Options`.
//! - `types.zig`: the error set, callbacks, accessibility, enums, layout.
//! - `widgets/`: one file for each widget class.
//!
//! Stage 1 of the plan: a call runs the Tk command of the class. Later
//! stages move the logic of each widget under this API, and the Tcl
//! command becomes the thin layer, in the shape of the C layer of Tk.
//!
//! Copyright (c) 2026 Jeremy Collins
//! SPDX-License-Identifier: BSD-2-Clause

const types = @import("api/types.zig");

pub const Ui = @import("api/Ui.zig");
pub const Widget = @import("api/Widget.zig");
pub const Handle = @import("api/Handle.zig").Handle;
pub const Base = @import("api/Handle.zig").Base;
pub const Var = @import("api/Var.zig").Var;

pub const Error = types.Error;
pub const Callback = types.Callback;
pub const Press = types.Press;
pub const Id = types.Id;
pub const AfterIdle = types.AfterIdle;
pub const After = types.After;
pub const Geometry = types.Geometry;
pub const Title = types.Title;
pub const TextArg = types.TextArg;
pub const ChooseDirectory = types.ChooseDirectory;
pub const FileDialog = types.FileDialog;
pub const ChooseColor = types.ChooseColor;
pub const MessageBox = types.MessageBox;
pub const Popup = types.Popup;
pub const Feature = types.Feature;
pub const Toast = types.Toast;
pub const Bind = types.Bind;
pub const EventGenerate = types.EventGenerate;
pub const Event = types.Event;
pub const Validate = types.Validate;
pub const Data = types.Data;
pub const Action = types.Action;
pub const Path = types.Path;
pub const Scroll = types.Scroll;
pub const View = types.View;
pub const ViewAction = types.ViewAction;
pub const ScrollUnit = types.ScrollUnit;
pub const A11y = types.A11y;
pub const Side = types.Side;
pub const Stretch = types.Stretch;
pub const DocumentChangeKind = types.DocumentChangeKind;
pub const SnapshotFormat = types.SnapshotFormat;
pub const Fill = types.Fill;
pub const Anchor = types.Anchor;
pub const Relief = types.Relief;
pub const State = types.State;
pub const EntryState = types.EntryState;
pub const Justify = types.Justify;
pub const Orient = types.Orient;
pub const EditState = types.EditState;
pub const DrawCap = types.DrawCap;
pub const DrawJoin = types.DrawJoin;
pub const SelectMode = types.SelectMode;
pub const Wrap = types.Wrap;
pub const Pack = types.Pack;
pub const Grid = types.Grid;
pub const Place = types.Place;
pub const GridLine = types.GridLine;
pub const BorderMode = types.BorderMode;
/// The enums that tools/api-gen writes as types of each binding. Each enum
/// of the options of a call is here, and in the root of ztk for the C ABI
/// (a test in src/tests/api2.zig checks both).
pub const binding_enums = .{ Side, Fill, BorderMode, Anchor, Relief, State, EntryState, Justify, Orient, EditState, DrawCap, DrawJoin, SelectMode, Wrap, ViewAction, ScrollUnit, Stretch, DocumentChangeKind, SnapshotFormat };
/// The calls on a widget that tools/api-gen writes for each language.
pub const calls = @import("api/calls.zig").list;
/// The declarations of the calls, by name (the ABI of `ztkCall`).
pub const call_decls = @import("api/calls.zig");
pub const natives = @import("api/natives.zig");
/// The groups of the calls: one file of each binding for each.
pub const call_groups = @import("api/calls.zig").groups;
pub const CallTarget = @import("api/calls.zig").Target;

pub const Frame = @import("api/widgets/frame.zig").Frame;
pub const Label = @import("api/widgets/label.zig").Label;
pub const Button = @import("api/widgets/button.zig").Button;
pub const Entry = @import("api/widgets/entry.zig").Entry;
pub const Checkbutton = @import("api/widgets/checkbutton.zig").Checkbutton;
pub const Radiobutton = @import("api/widgets/radiobutton.zig").Radiobutton;
pub const Scale = @import("api/widgets/scale.zig").Scale;
pub const Spinbox = @import("api/widgets/spinbox.zig").Spinbox;
pub const Listbox = @import("api/widgets/listbox.zig").Listbox;
pub const Text = @import("api/widgets/text.zig").Text;
pub const Notebook = @import("api/widgets/notebook.zig").Notebook;
pub const Menu = @import("api/widgets/menu.zig").Menu;

pub const Scrollbar = @import("api/widgets/scrollbar.zig").Scrollbar;
pub const Canvas = @import("api/widgets/canvas.zig").Canvas;
pub const Labelframe = @import("api/widgets/labelframe.zig").Labelframe;
pub const Message = @import("api/widgets/message.zig").Message;
pub const Panedwindow = @import("api/widgets/panedwindow.zig").Panedwindow;
pub const Menubutton = @import("api/widgets/menubutton.zig").Menubutton;
pub const Toplevel = @import("api/widgets/toplevel.zig").Toplevel;
pub const TtkFrame = @import("api/widgets/ttk_frame.zig").TtkFrame;
pub const TtkLabel = @import("api/widgets/ttk_label.zig").TtkLabel;
pub const TtkButton = @import("api/widgets/ttk_button.zig").TtkButton;
pub const TtkCheckbutton = @import("api/widgets/ttk_checkbutton.zig").TtkCheckbutton;
pub const Toggleswitch = @import("api/widgets/toggleswitch.zig").Toggleswitch;
pub const TtkRadiobutton = @import("api/widgets/ttk_radiobutton.zig").TtkRadiobutton;
pub const TtkEntry = @import("api/widgets/ttk_entry.zig").TtkEntry;
pub const Combobox = @import("api/widgets/combobox.zig").Combobox;
pub const TtkSpinbox = @import("api/widgets/ttk_spinbox.zig").TtkSpinbox;
pub const TtkScale = @import("api/widgets/ttk_scale.zig").TtkScale;
pub const TtkScrollbar = @import("api/widgets/ttk_scrollbar.zig").TtkScrollbar;
pub const Progressbar = @import("api/widgets/progressbar.zig").Progressbar;
pub const Separator = @import("api/widgets/separator.zig").Separator;
pub const Sizegrip = @import("api/widgets/sizegrip.zig").Sizegrip;
pub const TtkLabelframe = @import("api/widgets/ttk_labelframe.zig").TtkLabelframe;
pub const TtkPanedwindow = @import("api/widgets/ttk_panedwindow.zig").TtkPanedwindow;
pub const TtkMenubutton = @import("api/widgets/ttk_menubutton.zig").TtkMenubutton;
pub const Treeview = @import("api/widgets/treeview.zig").Treeview;
pub const Terminal = @import("api/widgets/terminal.zig").Terminal;
pub const Badge = @import("api/widgets/badge.zig").Badge;
pub const Webview = @import("api/widgets/webview.zig").Webview;
pub const Chart = @import("api/widgets/chart.zig").Chart;

/// The widget classes of the API. The widget code of the Go and Rust
/// bindings comes from this list (tools/api-gen/). A new widget adds
/// its file in `api/widgets/` and one entry here.
pub const kinds = .{ Frame, Label, Button, Entry, Checkbutton, Radiobutton, Scale, Spinbox, Listbox, Text, Notebook, Menu, Scrollbar, Canvas, Labelframe, Message, Panedwindow, Menubutton, Toplevel, TtkFrame, TtkLabel, TtkButton, TtkCheckbutton, TtkRadiobutton, TtkEntry, Combobox, TtkSpinbox, TtkScale, TtkScrollbar, Progressbar, Separator, Sizegrip, TtkLabelframe, TtkPanedwindow, TtkMenubutton, Treeview, Terminal, Badge, Webview, Toggleswitch, Chart };
