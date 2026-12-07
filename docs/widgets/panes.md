# Panes and tabs

**Live:** the Panes and Tabs cards of the [gallery](https://beetlebug.org/ztk/play/index.html?example=gallery).

## panedwindow and ttk::panedwindow

![A mail window with a list of folders on the left, and two panes on the right, the messages above and the text of a message below, with a thin line between each pair of panes](../site/shots/widget-panedwindow-light.png)

<!-- widget: panedwindow; shot: update -->
```tcl
wm title . "Mail"
panedwindow .p
listbox .p.folders -width 8 -activestyle none
.p.folders insert end Inbox Drafts Sent Archive
.p.folders selection set 0
ztk::class .p.folders add sidebar
ttk::panedwindow .p.right -orient vertical
listbox .p.right.list -height 3
.p.right.list insert end "Lunch on Friday?" "Your invoice for November" "Build 412 passed"
.p.right.list selection set 0
message .p.right.body -width 220 -text "Hi! Are you free for lunch on Friday at noon? The new place on Main Street has a terrace. Drag a sash to resize the panes."
.p.right add .p.right.list -weight 1
.p.right add .p.right.body -weight 2
.p add .p.folders -stretch never
.p add .p.right -stretch always
pack .p -fill both -expand 1 -padx 8 -pady 8
```


<!-- more: The details of panedwindow and ttk::panedwindow -->

- `panedwindow` puts its panes in a row (`-orient horizontal`) or a column, with a sash between two panes. It has the options, the pane options, and the subcommands of Tk 8.6: `add`, `forget`, `identify`, `panecget`, `paneconfigure`, `panes`, `proxy`, and `sash` with `coord`, `dragto`, `mark`, and `place`.
- A pane has the size of its widget, or its `-width` or `-height`, plus `-padx` or `-pady`. `-sticky` places the widget in its pane. `-stretch` picks the panes that get the extra space, or lose space, when the panedwindow changes size. A sash move stops at the `-minsize` of the panes.
- `ttk::panedwindow` has `add`, `forget`, `identify`, `insert`, `pane`, `panes`, and `sashpos`. A change of the size goes to the panes in proportion to their `-weight`. `sashpos` puts a sash between its neighbors and pushes them when it must.
- A press on a sash and a drag move it. The panes follow the pointer in each frame, and the render thread moves the sash with the pointer while a script is busy. With `-opaqueresize 0`, a drag moves a line, and the release moves the sash. `-showhandle` draws a handle on each sash.
- The pointer shape is a resize arrow over a sash, or the shape of `-sashcursor`.
- The modern theme draws a sash as a thin line in the part `::sash`. The sash under the pointer or in a drag fades to the part `::sash-active` in 120 ms.

<!-- end more -->

## ttk::notebook

![A preferences window with the tabs General, Network, and Advanced, the General tab selected, and three switches, with Open at login on](../site/shots/widget-notebook-light.png)

<!-- widget: notebook; shot: update -->
```tcl
wm title . "Preferences"
ttk::notebook .n
foreach {page title} {general General network Network advanced Advanced} {
    frame .n.$page -padx 16 -pady 12
    .n add .n.$page -text $title -underline 0
}
set login 1
foreach {w text} {login "Open at login" menubar "Show in the menu bar" sounds "Play sounds"} {
    checkbutton .n.general.$w -text $text -variable $w
    ztk::class .n.general.$w add switch
    pack .n.general.$w -anchor w -pady 4
}
set proxy none
foreach {v t} {none "No proxy" system "Use the system proxy"} {
    radiobutton .n.network.$v -text $t -variable proxy -value $v
    pack .n.network.$v -anchor w -pady 4
}
.n tab .n.advanced -state disabled
ttk::notebook::enableTraversal .n
pack .n -fill both -expand 1 -padx 8 -pady 8
```

<!-- toy-card: lamplighter -->

<!-- more: The details of ttk::notebook -->

- `ttk::notebook` has the subcommands of Tk 8.6: `add`, `forget`, `hide`, `identify`, `index`, `insert`, `select`, `tab`, and `tabs`, with `instate` and `state`. A tab is `normal`, `disabled`, or `hidden`, and it has `-text`, `-underline`, `-padding`, and `-sticky`.
- A click on a tab selects it. `Left` and `Right` move to the next tab that is not disabled, and `Control-Tab` and `Control-Shift-Tab` cycle the tabs. `ttk::notebook::enableTraversal` adds these keys to the whole window, with `Control-Page Up`, `Control-Page Down`, and `Alt` with the letter of `-underline`.
- Each change of the selected tab sends `<<NotebookTabChanged>>` after the script that made the change.
- The line under the selected tab slides to the new tab in 200 ms, and the new page fades in over 150 ms. A change during the slide starts from the shown place.
- The parts `::tab`, `::tab-selected`, `::tab-hover`, `::tab-disabled`, `::indicator`, and `::client` of `TNotebook` accept CSS rules.

<!-- end more -->

### The notebook in Zig, Go, and Rust

A page is a widget whose parent is the notebook, such as a frame. `add` gives it a tab, `select` shows it, and `selected` gives the number of the page that shows.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ttk::notebook .nb
pack .nb
frame .nb.general
frame .nb.advanced
.nb add .nb.general -text General
.nb add .nb.advanced -text Advanced
.nb select .nb.advanced
```

<!-- tab: Zig -->

```zig
const nb = try ztk.Notebook.create(&ui, ui.root(), .{});
try nb.pack(.{});
const general = try ztk.Frame.create(&ui, nb, .{});
const advanced = try ztk.Frame.create(&ui, nb, .{});
try nb.add(general, .{ .text = "General" });
try nb.add(advanced, .{ .text = "Advanced" });
try nb.select(advanced);
```

<!-- tab: Go -->

```go
nb, _ := ztk.NewNotebook(ztk.Root(), ztk.NotebookOptions{})
nb.Pack(ztk.Pack{})
general, _ := ztk.NewFrame(nb.Widget, ztk.FrameOptions{})
advanced, _ := ztk.NewFrame(nb.Widget, ztk.FrameOptions{})
nb.Add(general.Widget, ztk.Tab{Text: ztk.Ptr("General")})
nb.Add(advanced.Widget, ztk.Tab{Text: ztk.Ptr("Advanced")})
nb.Select(advanced.Widget)
```

<!-- tab: Rust -->

```rust
let nb = ztk.notebook(&ztk.root(), NotebookOptions::default())?;
nb.w.pack(Pack::default())?;
let general = ztk.frame(&nb.w, FrameOptions::default())?;
let advanced = ztk.frame(&nb.w, FrameOptions::default())?;
nb.add(&general.w, Tab { text: Some("General".into()), ..Default::default() })?;
nb.add(&advanced.w, Tab { text: Some("Advanced".into()), ..Default::default() })?;
nb.select(&advanced.w)?;
```

<!-- end tabs -->
