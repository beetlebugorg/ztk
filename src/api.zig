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
pub const A11y = types.A11y;
pub const Side = types.Side;
pub const Fill = types.Fill;
pub const Anchor = types.Anchor;
pub const Relief = types.Relief;
pub const State = types.State;
pub const EntryState = types.EntryState;
pub const Justify = types.Justify;
pub const Orient = types.Orient;
pub const EditState = types.EditState;
pub const SelectMode = types.SelectMode;
pub const Wrap = types.Wrap;
pub const Pack = types.Pack;
pub const Grid = types.Grid;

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

/// The widget classes of the API. The widget code of the Go and Rust
/// bindings comes from this list (tools/api-gen.zig). A new widget adds
/// its file in `api/widgets/` and one entry here.
pub const kinds = .{ Frame, Label, Button, Entry, Checkbutton, Radiobutton, Scale, Spinbox, Listbox, Text, Notebook, Menu };
