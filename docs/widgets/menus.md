# Menus

**Live:** the Menus card of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

## menu, menubutton, and ttk::menubutton

![A window with a menu bar of File, Edit, and View, the File menu open with New, Open, a separator, and Close, each with its key, and a status line](../site/shots/widget-menu-light.png)

<!-- widget: menu; shot: focus .; event generate . <Key-F10> -->
```tcl
wm title . "Sketch"
ztk::style add {Label.muted { color: var(--muted); }}
menu .bar
. configure -menu .bar
foreach name {file edit view} { menu .bar.$name -tearoff 0 }
.bar add cascade -label File -menu .bar.file -underline 0
.bar add cascade -label Edit -menu .bar.edit -underline 0
.bar add cascade -label View -menu .bar.view -underline 0
.bar.file add command -label New -accelerator Ctrl+N -command {set status "New sketch"}
.bar.file add command -label Open... -accelerator Ctrl+O -command {set status "Open a sketch"}
.bar.file add separator
.bar.file add command -label Close -accelerator Ctrl+W -command {set status Closed}
.bar.edit add command -label Undo -accelerator Ctrl+Z -command {set status "Undid the last stroke"}
.bar.edit add command -label Redo -state disabled
.bar.view add checkbutton -label "Show grid" -variable grid -command {set status "Grid: $grid"}
.bar.view add radiobutton -label Small -variable size -value Small -command {set status "Size: $size"}
.bar.view add radiobutton -label Large -variable size -value Large -command {set status "Size: $size"}
set grid 1
set size Small
set status "Click File, press F10, or right-click"
menubutton .mb -text "Brush size" -menu .bar.view -direction below
label .status -textvariable status -anchor w
ztk::class .status add muted
pack .status -side bottom -fill x -padx 16 -pady 8
pack .mb -anchor nw -padx 16 -pady 16
bind . <Button-3> {tk_popup .bar.edit %X %Y}
```


<!-- more: The details of menu, menubutton, and ttk::menubutton -->

- `menu` has the five entry types of Tk 8.6 (`command`, `cascade`, `checkbutton`, `radiobutton`, and `separator`), the tearoff entry, and the subcommands and the messages of `wish` 8.6.16. `invoke` sets the variable of a check or radio entry and then runs `-command`. A change of the active entry sends `<<MenuSelect>>`.
- `toplevel -menu` gives the window a menu bar. On Linux and the web, ztk draws the bar as a row at the top of the window, as Tk on X11 does. The content of the window goes below the row. macOS and Windows show their own menus.
- `tk_popup` and `post` show a menu at a point of the window. A cascade opens on the right of its entry. On Wayland, each posted menu and each cascade is a popup surface (`xdg_popup`) that can extend past the window: the compositor flips a cascade to the left and slides a menu when the screen has no room. On the web, each one is a canvas in a layer above the page, and the viewport is the screen.
- `menubutton` and `ttk::menubutton` post their `-menu` on the side of `-direction`. A drag from the button to an entry and a release there invokes the entry.
- The pointer: motion activates an entry and opens a cascade, a release invokes the entry, and a press outside the menus closes them.
- The keys: `Up` and `Down` move the active entry, `Right` opens a cascade, `Left` closes it, and `Return` or `space` invokes the entry. `Escape` closes the menu. The letter of `-underline` invokes its entry. On the menu bar, `F10` opens the first menu, `Alt` with a letter opens the menu with that `-underline` letter, and `Left` and `Right` move along the bar.
- A menu opens with a fade and a slide of 6 logical pixels in 150 ms, and fades out in 150 ms after it closes. The moves run on the render thread. The highlight of the active entry eases from one entry to the next in 120 ms, and the text color of each entry follows the highlight.
- The parts `::item`, `::item-active`, `::separator`, `::accelerator`, and `::indicator` of the class `Menu` accept CSS rules, and so do `::bar`, `::bar-item`, and `::bar-item-active` for the menu bar row. `Menubutton::indicator` is the chevron of a menu button.

<!-- end more -->

### The menu bar in Zig, Go, and Rust

A menu of the menu bar is a menu whose parent is the bar, added with `addCascade`. `attach` makes the bar the menu bar of a window; on macOS the menu bar of the main window is the menu bar of the screen.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
menu .bar -tearoff 0
menu .bar.file -tearoff 0
.bar.file add command -label Open -command open_file
.bar.file add separator
.bar.file add checkbutton -label "Wrap lines" -variable wrap
.bar add cascade -label File -menu .bar.file
. configure -menu .bar
```

<!-- tab: Zig -->
<!-- check-setup: const App = struct { fn open(_: *App, _: ztk.Press) void {} }; var app: App = .{}; -->

```zig
const bar = try ztk.Menu.create(&ui, ui.root(), .{ .tearoff = false });
const file = try ztk.Menu.create(&ui, bar, .{ .tearoff = false });
try file.addCommand("Open", .from(&app, App.open));
try file.addSeparator();
try file.addCheckbutton("Wrap lines", try ui.variable(bool, false));
try bar.addCascade("File", file);
try bar.attach(ui.root());
```

<!-- tab: Go -->
<!-- check-setup: openFile := func() {} -->

```go
bar, _ := ztk.NewMenu(ztk.Root(), ztk.MenuOptions{Tearoff: ztk.Ptr(false)})
file, _ := ztk.NewMenu(bar.Widget, ztk.MenuOptions{Tearoff: ztk.Ptr(false)})
file.AddCommand("Open", func(ztk.Widget) { openFile() })
file.AddSeparator()
wrap, _ := ztk.Variable(false)
file.AddCheckbutton("Wrap lines", wrap)
bar.AddCascade("File", file)
bar.Attach(ztk.Root())
```

<!-- tab: Rust -->
<!-- check-setup: fn open_file() {} -->

```rust
let bar = ztk.menu(&ztk.root(), MenuOptions { tearoff: Some(false), ..Default::default() })?;
let file = ztk.menu(&bar.w, MenuOptions { tearoff: Some(false), ..Default::default() })?;
file.add_command("Open", |_| open_file())?;
file.add_separator()?;
file.add_checkbutton("Wrap lines", &ztk.variable(false)?)?;
bar.add_cascade("File", &file)?;
bar.attach(&ztk.root())?;
```

<!-- end tabs -->
