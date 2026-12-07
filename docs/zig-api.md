# The Zig API

ztk has an API in Zig. A Zig program makes the app, the widgets, and the layout with typed calls, and it needs no Tcl script. Each example of this page also shows the same app in Tcl. Select a tab, and each example of the docs shows that language.

The API grows widget by widget. This page lists the parts that are ready. The plan is in [docs/dev/zig-api.md](dev/zig-api.md): Go and Rust come next, from the same API.

## A first app

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
wm title . Hello
frame .f -width 200 -height 100
pack .f -fill both -expand 1
label .f.l -text "Hello" -anchor w
pack .f.l -side top -padx 4
```

<!-- tab: Zig -->

```zig
const std = @import("std");
const ztk = @import("ztk");

pub fn main(init: std.process.Init) !void {
    var ui: ztk.api.Ui = undefined;
    try ui.init(init.gpa, .{ .headless = true, .io = init.io });
    defer ui.deinit();
    try ui.title("Hello");
    const f = try ui.frame(ui.root(), .{ .width = 200, .height = 100 });
    try f.w.pack(.{ .fill = .both, .expand = true });
    const l = try ui.label(f.w, .{ .text = "Hello", .anchor = .w });
    try l.w.pack(.{ .side = .top, .padx = 4 });
    try ui.run();
}
```

<!-- end tabs -->

## The rules

- **`Ui`** owns the app. `ui.init` needs an allocator and `std.Io`. `.headless = true` gives an app with no window on the screen, for tests and servers.
- **A handle for each widget.** `ui.frame` gives a `Frame`, `ui.label` gives a `Label`. The field `w` is the `Widget` of each handle, with the calls that each widget has: `set`, `get`, `pack`, `grid`, `accessible`, and `destroy`.
- **Options are structs.** Each field has a default, so a call names only what it needs. `set` changes only the fields that it names: `try l.set(.{ .text = "Bye" })`.
- **Errors are error unions.** `error.Destroyed` is a call on a widget after `destroy`. `error.Refused` is a value that Tk refuses, such as a bad color.
- **Callbacks are a function and a context**, `Callback(Event)`. `.from(&state, method)` makes one that calls a method of your state.

## Widgets that are ready

| Widget | Zig | Tcl |
|---|---|---|
| Frame | `ui.frame(parent, Frame.Options)` | `frame` |
| Label | `ui.label(parent, Label.Options)` | `label` |

## Layout

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
pack .f.l -side left -fill x -expand 1
grid .f.e -row 1 -column 2 -sticky nsew
```

<!-- tab: Zig -->

```zig
try l.w.pack(.{ .side = .left, .fill = .x, .expand = true });
try e.w.grid(.{ .row = 1, .column = 2, .sticky = "nsew" });
```

<!-- end tabs -->

## Accessibility

Each option struct has `.a11y`, with the name and the description that a screen reader says. A widget with text needs no name: the reader says its text. A widget with only an icon needs one. In Tcl, [`ztk::accessible`](commands/accessible.md) does the same.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
label .fav -text ★
ztk::accessible .fav -name Favorite -description "Marks the item"
```

<!-- tab: Zig -->

```zig
const fav = try ui.label(ui.root(), .{
    .text = "★",
    .a11y = .{ .name = "Favorite", .description = "Marks the item" },
});
```

<!-- end tabs -->
