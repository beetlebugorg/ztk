# The Zig API, and Go and Rust

ztk has an API in Zig: the main entry point of ztk from code. A Zig program makes the app, the widgets, and the layout with typed calls, and it needs no Tcl script. The bindings of Go and Rust have the same widgets and options. Each example of this page shows the app in Tcl, Zig, Go, and Rust. Select a tab, and each example of the docs shows that language.

The API grows widget by widget. This page lists the widgets that are ready. The plan is in [docs/dev/zig-api.md](dev/zig-api.md).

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
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    try ui.title("Hello");
    const f = try ztk.Frame.create(&ui, ui.root(), .{ .width = 200, .height = 100 });
    try f.pack(.{ .fill = .both, .expand = true });
    const l = try ztk.Label.create(&ui, f, .{ .text = "Hello", .anchor = .w });
    try l.pack(.{ .side = .top, .padx = 4 });
    try ui.run();
}
```

<!-- tab: Go -->

```go
package main

import ztk "github.com/beetlebugorg/ztk/bindings/go"

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	ztk.Title("Hello")
	f, _ := ztk.NewFrame(ztk.Root(), ztk.FrameOptions{Width: ztk.Ptr(200), Height: ztk.Ptr(100)})
	f.Pack(ztk.Pack{Fill: ztk.FillBoth, Expand: ztk.Ptr(true)})
	l, _ := ztk.NewLabel(f.Widget, ztk.LabelOptions{Text: ztk.Ptr("Hello"), Anchor: ztk.AnchorW})
	l.Pack(ztk.Pack{Side: ztk.SideTop, Padx: ztk.Ptr(4)})
	ztk.Run()
}
```

<!-- tab: Rust -->

```rust
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    ztk.title("Hello")?;
    let f = ztk.frame(&ztk.root(), FrameOptions { width: Some(200), height: Some(100), ..Default::default() })?;
    f.w.pack(Pack { fill: Some(Fill::Both), expand: Some(true), ..Default::default() })?;
    let l = ztk.label(&f.w, LabelOptions { text: Some("Hello".into()), anchor: Some(Anchor::W), ..Default::default() })?;
    l.w.pack(Pack { side: Some(Side::Top), padx: Some(4), ..Default::default() })?;
    ztk.run();
    Ok(())
}
```

<!-- end tabs -->

## Start an app in Go, Rust, or C

An app in Go, Rust, or C links libztk, the library of ztk. You do not build it: the release has an SDK of libztk for each platform, with the libraries, the headers, `ztk.pc` for pkg-config, and the crate of the Rust binding. The `ztk` program downloads the SDK of its own version ([Install](install.md)).

1. Get the SDK: `ztk sdk install`. It downloads one archive of about 8 MB, checks the signature of the release, and keeps the SDK in the cache of the user. The next run uses the cache.
2. Give the SDK to your tools in each new shell: `eval "$(ztk sdk env)"`. In PowerShell, use `ztk sdk env -shell pwsh | Invoke-Expression`. It sets `CGO_LDFLAGS`, `RUSTFLAGS`, `ZTK_LIB_DIR`, `PKG_CONFIG_PATH`, and `ZTK_SDK`. On Windows it puts the folder of the DLLs on `PATH` in place of `RUSTFLAGS`.
3. Build and run the app of your language. The examples of the widget pages are in `examples/widgets/` ([Entry](widgets/entry.md) has `entry`).

<!-- tabs -->

<!-- tab: Tcl -->

```sh
printf 'ttk::entry .e\npack .e -padx 8 -pady 8\n' > app.tcl
ztk app.tcl
```

A Tcl app needs no SDK: the `ztk` program runs the script.

<!-- tab: Zig -->

```sh
mkdir app && cd app
zig init
zig fetch --save git+https://github.com/beetlebugorg/ztk
curl -fsSL -o src/main.zig https://raw.githubusercontent.com/beetlebugorg/ztk/main/examples/widgets/zig/entry.zig
```

A Zig app needs no SDK: zig builds ztk from source. Add the module to `build.zig` as [Embed in Zig](embedding.md#add-the-package) shows, then run `zig build run`.

<!-- tab: Go -->

```sh
mkdir app && cd app
go mod init example.com/app
curl -fsSLO https://raw.githubusercontent.com/beetlebugorg/ztk/main/examples/widgets/go/entry/main.go
go get github.com/beetlebugorg/ztk/bindings/go
go run github.com/beetlebugorg/ztk/bindings/go/cmd/ztk-sdk@latest install
go build -o app && ./app
```

A Go app needs no `ztk` program and no `ztk sdk env`: the command `ztk-sdk` of the module downloads and checks the SDK of the version of the module, and sets `go env PKG_CONFIG` so that `go build` finds it. The binding links through `pkg-config` and the `ztk.pc` of the SDK, so with no SDK `go build` stops with `Package ztk was not found`. The Go module has only the binding and its headers: cgo compiles the binding in some seconds, and no code of ztk. On Windows, put the folder `bin` of the SDK on `PATH` to run the app, and set a C compiler for cgo, such as `zig cc`. [The README of the binding](https://github.com/beetlebugorg/ztk/tree/main/bindings/go) has the details.

<!-- tab: Rust -->

```sh
cargo new app && cd app
cargo add ztk --path "$ZTK_SDK/rust"
curl -fsSL -o src/main.rs https://raw.githubusercontent.com/beetlebugorg/ztk/main/examples/widgets/rust/src/bin/entry.rs
cargo run
```

The crate is in the SDK, so cargo downloads no crate of ztk. Its `build.rs` finds the libraries through `ZTK_LIB_DIR`, `ZTK_SDK`, the folder `lib` next to the crate in the SDK, or `ztk sdk path`.

<!-- tab: C -->

```sh
curl -fsSLO https://raw.githubusercontent.com/beetlebugorg/ztk/main/examples/widgets/c/entry.c
cc -o app entry.c $(pkg-config --cflags --libs ztk)
./app
```

With no pkg-config, give the folders yourself: `cc -o app entry.c -I"$ZTK_SDK/include" -L"$ZTK_SDK/lib" -Wl,-rpath,"$ZTK_SDK/lib" -ltcl9tk9.1 -ltcl9.1`. On Windows the libraries are `-ltcl9tk91 -ltcl91`, and the DLLs are in `$ZTK_SDK/bin`. The SDK of Tcl and Tk 8.6 has `-ltk8.6 -ltcl8.6` (`-ltk86t -ltcl86t` on Windows).

<!-- end tabs -->

A program that you give to other people needs the libraries of the SDK: on Linux and macOS, `libtcl9.1` and `libtcl9tk9.1` from `lib/`, and on Windows, `tcl91.dll` and `tcl9tk91.dll` from `bin/` (with the SDK of 8.6: `libtcl8.6` and `libtk8.6`, or `tcl86t.dll` and `tk86t.dll`). Put them next to the program, or use [ztk bundle](cli.md) for a Tcl app. The release also has each SDK as an archive, `libztk-VERSION-TARGET.tar.gz` (`.zip` for Windows), for a machine with no `ztk` program.

## The rules

- The app is `ztk.Ui` in Zig, the default app of `ztk.Init` in Go, and `Ztk` in Rust, which a program names `ztk`. So each language reads `ztk.` and the widget: `ztk.Label.create(...)` in Zig, `ztk.NewLabel(...)` in Go, and `ztk.label(...)` in Rust. A Go program with more than one app calls the same methods on each `*ztk.App` of `ztk.New`. The old names `UI` (Go) and `Ui` (Rust) work until the next beta. In Zig, `ui.init` needs an allocator and `std.Io`, and `Ui` stays at its address until `deinit`. `.headless = true` gives an app with no window on the screen, for tests and servers. With `.environ_map = init.environ_map`, `ui.init` picks the backend of the system, as Go and Rust do: AppKit on macOS, Win32 on Windows, Wayland or X11 on Linux, and the headless backend with `ZTK_HEADLESS=1`. On Linux `.app_id = "org.example.Notes"` is the name for the desktop, which then shows the name and the icon of `org.example.Notes.desktop` in the task bar. With `ZTK_SCREENSHOT=FILE` too, `ui.run` runs the pending events, writes the picture of the main window to FILE as a PNG, and returns: a test gets the picture of a program with no change to the program. A Go, Rust, or C program on libztk does the same with `ZTK_SCRIPT`, a script that libztk sources at the first idle time.
- Each widget class is a type: `Frame`, `Label`. In Zig, `Label.create(&ui, parent, options)` makes one. The parent is the root, a `Widget`, or another handle.
- Options are structs. Each field has a null default, so a call names only what it needs. `set` changes only the fields that it names: `try l.set(.{ .text = "Bye" })`.
- `get` gives one field in its type: `try l.get(.text)` gives a string, `try l.get(.anchor)` gives an `Anchor`, and `try f.get(.width)` gives an `i32`. A string stays valid until the next call on the `Ui`.
- Errors are error unions in Zig, `error` in Go, and `Result` in Rust. `Destroyed` is a call on a widget after `destroy`. `Refused` is a value that Tk refuses, such as a bad color: `ui.lastError()` gives the message.
- A callback is a function and a context in Zig: `Callback(Press).from(&state, State.method)` calls a method of your state. In Go and Rust, a callback is a closure.

## Widgets that are ready

| Widget | Zig | Go | Rust | Tcl |
|---|---|---|---|---|
| Frame | `ztk.Frame.create` | `ztk.NewFrame` | `ztk.frame` | `frame` |
| Label | `ztk.Label.create` | `ztk.NewLabel` | `ztk.label` | `label` |
| Button | `ztk.Button.create` | `ztk.NewButton` | `ztk.button` | `button` |
| Entry | `ztk.Entry.create` | `ztk.NewEntry` | `ztk.entry` | `entry` |
| Checkbutton | `ztk.Checkbutton.create` | `ztk.NewCheckbutton` | `ztk.checkbutton` | `checkbutton` |
| Radiobutton | `ztk.Radiobutton.create` | `ztk.NewRadiobutton` | `ztk.radiobutton` | `radiobutton` |
| Scale | `ztk.Scale.create` | `ztk.NewScale` | `ztk.scale` | `scale` |
| Spinbox | `ztk.Spinbox.create` | `ztk.NewSpinbox` | `ztk.spinbox` | `spinbox` |
| Listbox | `ztk.Listbox.create` | `ztk.NewListbox` | `ztk.listbox` | `listbox` |
| Text | `ztk.Text.create` | `ztk.NewText` | `ztk.text` | `text` |
| Notebook | `ztk.Notebook.create` | `ztk.NewNotebook` | `ztk.notebook` | `ttk::notebook` |
| Menu | `ztk.Menu.create` | `ztk.NewMenu` | `ztk.menu` | `menu` |

A widget with calls of its own, such as `insert` of a listbox, is a struct in Zig that takes the common calls from `Base(Self, class, Options)` by name, beside its own calls. In Go and Rust, those calls are methods of the widget type.

The methods of an entry, a canvas, a treeview, a combobox, a progressbar, and a panedwindow are methods of each widget. Their names start with the kind of widget, and an index is the text of Tk, such as `end`, `insert`, or `3`.

| Tk | Zig | Go | Rust | C |
|---|---|---|---|---|
| `$e insert end hi` | `w.entryInsert("end", "hi")` | `w.EntryInsert("end", "hi")` | `w.entry_insert("end", "hi")` | `ztk_entry_insert` |
| `$c create oval 0 0 9 9 -fill red` | `w.canvasCreateItem(.{ .kind = "oval", .coords = "0 0 9 9", .fill = "red" })` | `w.CanvasCreateItem("oval", "0 0 9 9", CanvasItem{Fill: Ptr("red")})` | `w.canvas_create_item("oval", "0 0 9 9", CanvasItem { fill: Some("red".into()), ..Default::default() })` | `ztk_canvas_create_item` |
| `$t insert {} end -text Docs` | `w.treeviewInsert(.{ .parent = "", .index = "end", .text = "Docs" })` | `w.TreeviewInsert("", "end", TreeItem{Text: Ptr("Docs")})` | `w.treeview_insert("", "end", TreeItem { text: Some("Docs".into()), ..Default::default() })` | `ztk_treeview_insert` |

The groups `edit`, `items`, `tree`, and `containers` of `src/api/calls.zig` list them all, with a line about each one.

## Fonts, images, and the other commands of Tk

The commands `font`, `image`, `option`, `selection`, `bindtags`, `tk`, and `tkwait` are calls of the app or of a widget:

| Tk | Zig | Go | Rust | C |
|---|---|---|---|---|
| `font create big -size 20` | `ui.fontCreate(.{ .name = "big", .size = 20 })` | `app.FontCreate("big", FontSpec{Size: Ptr(20)})` | `ztk.font_create("big", FontSpec { size: Some(20), ..Default::default() })` | `ztk_font_create` |
| `font measure big hi` | `ui.fontMeasure("big", "hi")` | `app.FontMeasure("big", "hi")` | `ztk.font_measure("big", "hi")` | `ztk_font_measure` |
| `image create photo logo -file logo.png` | `ui.imageCreatePhoto(.{ .name = "logo", .file = "logo.png" })` | `app.ImageCreatePhoto("logo", Photo{File: Ptr("logo.png")})` | `ztk.image_create_photo("logo", Photo { file: Some("logo.png".into()), ..Default::default() })` | `ztk_image_create_photo` |
| `option add *Label.background gray90` | `ui.optionAdd("*Label.background", "gray90")` | `app.OptionAdd("*Label.background", "gray90")` | `ztk.option_add("*Label.background", "gray90")` | `ztk_option_add` |
| `bindtags $w {mytag all}` | `w.bindtagsSet("mytag all")` | `w.BindtagsSet("mytag all")` | `w.bindtags_set("mytag all")` | `ztk_bindtags_set` |
| `tk appname demo` | `ui.tkSetAppname("demo")` | `app.TkSetAppname("demo")` | `ztk.tk_set_appname("demo")` | `ztk_tk_set_appname` |
| `tkwait window $w` | `w.tkwaitWindow()` | `w.TkwaitWindow()` | `w.tkwait_window()` | `ztk_tkwait_window` |

The `ztk::` commands of the animation clock, the pictures, the taskbar, the recent documents, the global shortcuts, and the limits are calls too:

| Tcl | Zig | Go | Rust |
|---|---|---|---|
| `ztk::snapshot $w` | `w.snapshot()` | `w.Snapshot()` | `w.snapshot()` |
| `ztk::snapshot $w -format pdf` | `w.snapshotAs(.pdf)` | `w.SnapshotAs(ztk.SnapshotFormatPdf)` | `w.snapshot_as(SnapshotFormat::Pdf)` |
| `ztk::clock set 1000` | `ui.clockSet(1000)` | `app.ClockSet(1000)` | `ztk.clock_set(1000)` |
| `ztk::taskbar badge 3` | `ui.taskbarSetBadge(3)` | `app.TaskbarSetBadge(3)` | `ztk.taskbar_set_badge(3)` |
| `ztk::limit -compute 1000 $script` | `ui.limitCompute(1000, script)` | `app.LimitCompute(1000, script)` | `ztk.limit_compute(1000, script)` |
| `ztk::inject . press 1 $x $y` | `root.injectPress(.{ .button = 1, .x = x, .y = y })` | `root.InjectPress(1, x, y, ButtonArgs{})` | `root.inject_press(1, x, y, ButtonArgs::default())` |
| `ztk::photo resize a b 100 0` | `ui.photoResize(.{ .src = "a", .dst = "b", .width = 100, .height = 0 })` | `app.PhotoResize("a", "b", 100, 0, ResizeArgs{})` | `ztk.photo_resize("a", "b", 100, 0, ResizeArgs::default())` |
| `ztk::animate $w -background red` | `w.animate(.{ .option = "-background", .value = "red" })` | `w.Animate("-background", "red", AnimateArgs{})` | `w.animate("-background", "red", AnimateArgs::default())` |
| `flex $w -grow 1` | `w.flexItem(.{ .grow = 1 })` | `w.FlexItem(FlexItem{Grow: ztk.Ptr(1.0)})` | `w.flex_item(FlexItem { grow: Some(1.0), ..Default::default() })` |
| `ztk::tray create -command $cb` | `ui.trayCreate(.{ .command = cb })` | `app.TrayCreate(func(w Widget, action string) {...}, TrayArgs{})` | `ztk.tray_create(cb, TrayArgs::default())` |
| `ztk::game step 3` | `ui.gameStep(3)` | `app.GameStep(3)` | `ztk.game_step(3)` |
| `ztk::game axis x` | `ui.gameGetAxis("x")` | `app.GameGetAxis("x")` | `ztk.game_get_axis("x")` |
| `ztk::scene paint .sky navy 0 0 9 9` | `ui.window(".sky").scenePaint(.{ ... })` | `app.Window(".sky").ScenePaint("navy", 0, 0, 9, 9)` | `ztk.window(".sky").scene_paint("navy", 0.0, 0.0, 9.0, 9.0)` |
| `ztk::debug why $w -text` | `w.debugWhyOption("-text")` | `w.DebugWhyOption("-text")` | `w.debug_why_option("-text")` |

The command of a tray icon gets the action of the user: `click`, `double`, or `menu`. `ztk::scene create` gives a path: `window(path)` gives its widget in each language. A call such as `gameAxisValue` or `gameRandom` gives a float. The groups `font`, `image`, `option`, `selection`, `tk`, `system`, `inject`, `photo`, `animate`, `flex`, `tray`, `dnd`, `debug`, `game`, and `scene` of `src/api/calls.zig` list each call. A list, such as the result of `font families`, is the text of a Tcl list. The C ABI copies each string of a call, so a command can keep it after the call returns.

## Variables

The value of an entry, a checkbutton, a radiobutton, a scale, or a spinbox is a variable: a typed handle of a Tcl variable. Each widget with the variable shows its value, and a change in a widget changes it, so two widgets with one variable show the same value. A Tcl script can read or trace it by its name.

| | Zig | Go | Rust |
|---|---|---|---|
| Make | `ui.variable(T, initial)` | `ztk.Variable(initial)` | `ztk.variable(initial)` |
| Type | `Var(T)` | `*Var[T]` | `Var<T>` |
| Read and write | `get()`, `set(x)` | `Get()`, `Set(x)` | `get()`, `set(x)` |
| Name in Tcl | `.name` | `.Name` | `.name` |
| Watch | `watch(cb)`, `unwatch(id)` | `Watch(f)`, `Unwatch(id)` | `watch(f)`, `unwatch(id)` |

T is a string, a bool, an integer, or a float. A bool is "1" or "0" in Tcl, the values of a checkbutton.

`watch` calls the callback after each write of the variable, by a widget, by `set`, or by a Tcl script, as `trace add variable NAME write`, and gives an id. The callback reads the new value with `get`. `unwatch` with that id ends the watch and frees the callback. In C they are `ztk_var_watch` and `ztk_var_unwatch`.

## Layout

<!-- tabs -->

<!-- tab: Tcl -->
<!-- check: skip -->

```tcl
pack .f.l -side left -fill x -expand 1
grid .f.e -row 1 -column 2 -sticky nsew
```

<!-- tab: Zig -->
<!-- check-setup: const l = try ztk.Label.create(&ui, ui.root(), .{}); const e = try ztk.Entry.create(&ui, ui.root(), .{}); -->

```zig
try l.pack(.{ .side = .left, .fill = .x, .expand = true });
try e.grid(.{ .row = 1, .column = 2, .sticky = "nsew" });
```

<!-- tab: Go -->
<!-- check-setup: l, _ := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{}); e, _ := ztk.NewEntry(ztk.Root(), ztk.EntryOptions{}) -->

```go
l.Pack(ztk.Pack{Side: ztk.SideLeft, Fill: ztk.FillX, Expand: ztk.Ptr(true)})
e.Grid(ztk.Grid{Row: ztk.Ptr(1), Column: ztk.Ptr(2), Sticky: ztk.Ptr("nsew")})
```

<!-- tab: Rust -->
<!-- check-setup: let l = ztk.label(&ztk.root(), LabelOptions::default())?; let e = ztk.entry(&ztk.root(), EntryOptions::default())?; -->

```rust
l.w.pack(Pack { side: Some(Side::Left), fill: Some(Fill::X), expand: Some(true), ..Default::default() })?;
e.w.grid(Grid { row: Some(1), column: Some(2), sticky: Some("nsew".into()), ..Default::default() })?;
```

<!-- end tabs -->

## Accessibility

Each options struct has `a11y`: the name and the description that a screen reader says. A widget with text needs no name: the reader says its text. A widget with only an icon needs one. In Tcl, [`ztk::accessible`](commands/accessible.md) does the same.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
label .fav -text ★
ztk::accessible .fav -name Favorite -description "Marks the item"
```

<!-- tab: Zig -->

```zig
const fav = try ztk.Label.create(&ui, ui.root(), .{
    .text = "★",
    .a11y = .{ .name = "Favorite", .description = "Marks the item" },
});
```

<!-- tab: Go -->

```go
fav, err := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{
	Text: ztk.Ptr("★"),
	A11y: ztk.A11y{Name: ztk.Ptr("Favorite"), Description: ztk.Ptr("Marks the item")},
})
```

<!-- tab: Rust -->

```rust
let fav = ztk.label(&ztk.root(), LabelOptions {
    text: Some("★".into()),
    a11y: A11y { name: Some("Favorite".into()), description: Some("Marks the item".into()) },
    ..Default::default()
})?;
```

<!-- end tabs -->

## The names of Tk

In Go, the package `tk` has each name of the package `ztk` as an alias, for code in the style of Tk. Both work, and you can mix them: `tk.FillBoth` is `ztk.FillBoth`. A Tk word works too, because each enum is a string type: `Fill: "both"`. In Rust, the module `ztk::tk` does the same: `tk::Fill::Both` is `ztk::Fill::Both`.

```go
import "github.com/beetlebugorg/ztk/bindings/go/tk"

err := tk.Init(tk.Options{})
l, err := tk.NewLabel(tk.Root(), tk.LabelOptions{Text: tk.Ptr("Hello")})
l.Pack(tk.Pack{Fill: tk.FillBoth, Side: tk.SideTop})
```

## Many calls at once

Each call from Go into C has a fixed cost of about 25 ns. `Batch` runs the calls of a function that give no result, such as `Set`, `Pack`, and `EntryInsert`, in one call into C at its end, in their order:

```go
err := app.Batch(func() {
    for i, l := range labels {
        l.Set(ztk.LabelOptions{Text: ztk.Ptr(names[i])})
    }
})
```

A call in the function that gives a result, such as `GetText`, first runs the calls before it, so it sees their changes. The first error stops the calls after it, as in a Tcl script, and `Batch` gives that error. A C program calls `ztk_batch` of `ztk/batch.h` with a list of ops and their arguments.

## Tcl in a Go or Rust app

The bindings of Go and Rust run on the C API of Tcl and Tk in libztk: the same API as Tcl/Tk 9.1, or 8.6 with the libztk of 8.6. Each app has a Tcl interpreter. `Eval` runs one Tcl command, with each word as one word and no substitution:

<!-- tabs for: Go, Rust -->
<!-- tabs -->

<!-- tab: Go -->

```go
v, err := ztk.Eval("expr", "6 * 7")
```

<!-- tab: Rust -->

```rust
let v = ztk.eval(&["expr", "6 * 7"])?;
```

<!-- end tabs -->

## Call Go or Rust from Tcl

`Command` adds a Tcl command that calls a function of the app. The function gets the words after the name, and gives the result or an error. A user script can then call the app, and a panic in the function becomes a Tcl error.

<!-- tabs for: Go, Rust -->
<!-- tabs -->

<!-- tab: Go -->

```go
ztk.Command("greet", func(args []string) (string, error) {
	if len(args) != 1 {
		return "", errors.New(`wrong # args: should be "greet name"`)
	}
	return "Hello, " + args[0], nil
})
ztk.Eval("source", "plugin.tcl") // plugin.tcl can call greet
```

<!-- tab: Rust -->

```rust
ztk.command("greet", |args| match args {
    [name] => Ok(format!("Hello, {name}")),
    _ => Err("wrong # args: should be \"greet name\"".into()),
});
ztk.eval(&["source", "plugin.tcl"])?; // plugin.tcl can call greet
```

<!-- end tabs -->

One program can have parts in more than one language on one interpreter. `Interp()` of a Go app gives its `Tcl_Interp *`, and in Rust `unsafe { Ztk::from_interp(ptr) }` makes an app on it that does not delete it: a Rust library then adds its commands to the app of a Go program. [examples/polyglot](https://github.com/beetlebugorg/ztk/tree/main/examples/polyglot) has a window in Tcl, a Go main program, and a Rust library, and each calls the others.

## Build the bindings from source

This part is for the work on ztk itself. An app uses the SDK of the release ([Start an app in Go, Rust, or C](#start-an-app-in-go-rust-or-c)).

1. Build libztk: `zig build libztk`. It writes `libtcl9.1` and `libtcl9tk9.1` in `zig-out/lib`, and `-Dtcl-api=8.6` writes `libtcl8.6` and `libtk8.6`. The Go binding gets the level from `ztk.pc`, and the Rust crate from the names of the libraries (ztk#2368).
2. Go: give the folder to the linker, `CGO_LDFLAGS="-L$PWD/zig-out/lib -Wl,-rpath,$PWD/zig-out/lib" go test ./bindings/go`.
3. Rust: set the folder, `ZTK_LIB_DIR=$PWD/zig-out/lib cargo test --manifest-path bindings/rust/Cargo.toml`.

`zig build bindings` writes the widget code of the bindings (`bindings/go/KIND_gen.go`, `bindings/go/tk/tk.go`, `bindings/rust/src/widgets/KIND.rs`, and the C header `bindings/c/ztk.h` with `bindings/c/ztk/KIND.h`) from `src/api/`. It also writes a copy of the C headers in `bindings/go/include/`, because the Go module has only the files of its own folder. These files are not in git: run `zig build bindings` before a build of the Go or Rust binding from a checkout. The tag of each release has them, so `go get` and a Cargo dependency on git find them. `zig build libztk` makes the C ABI in the cache.
