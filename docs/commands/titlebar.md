# `ztk::titlebar`

Puts widgets in the title bar of a toplevel, as the unified toolbar of macOS.

## Synopsis

```tcl
ztk::titlebar WINDOW
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `WINDOW` | window path | | A toplevel, such as `.`. |

The command makes a frame of the class `Titlebar` in the title bar of `WINDOW`, at the first call, and gives its path. `pack`, `grid`, `place`, and [`ztk::flex`](flex.md) work in it as in any frame. The content of the window goes up under the title bar, and the other content of `WINDOW` goes below the frame.

The parts of the system keep their place: on macOS the window buttons stay at the left, and the frame starts after them. On Windows the buttons minimize, maximize, and close stay at the right, and the frame ends before them. On the web the page has no window buttons, and the frame is the full top row of the canvas. The frame has the height of the title bar of the system, or the height that its content asks for, the larger. In a taller bar the window buttons of macOS go to the middle of its height; the buttons of the caption of Windows stay at its top, where the system draws them.

A press on the empty part of the bar, where no child of the frame is, moves the window. A double click there does what the setting "Double-click a window's title bar to" of macOS says: zoom, minimize, or nothing. On Windows a double click there maximizes or restores the window, and a right click opens the menu of the window. A press on a child goes to the child.

`destroy` of the frame gives the title bar back to the system. `winfo manager` of the frame is `titlebar`.

## Return value

The path of the frame, such as `.titlebar`, or `.top.titlebar` for a toplevel `.top`. When a widget of that name exists, the name gets a number, such as `.titlebar2`. A second call gives the same frame.

## Errors

| Error | When |
|---|---|
| `bad window path name "X"` | No widget has the path. |
| `"X" is not a toplevel` | The widget is not a toplevel. |
| `the title bar of this platform takes no widgets` | The platform has no widgets in its title bar yet. The error code is `ZTK TITLEBAR UNAVAILABLE`. |
| `wrong # args: should be "ztk::titlebar window"` | No window, or more than one argument. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes. The client area replaces the caption, as in a custom frame of DWM, and the frame starts at the left edge. The buttons of the caption are the ones of the system, with their hover, and the snap layouts of Windows 11 open over maximize. The top edge of the window still resizes it. A window with a menu bar (`-menu`) keeps its caption, and the frame is a row at the top of the client area. |
| macOS | Yes |
| Linux, Wayland | Yes, when ztk draws the title bar (client-side decorations, as on GNOME and weston). The frame takes the row of that bar, between the buttons of the window at the left and at the right, and the bar shows no title. With a title bar of the compositor the command gives the error `ZTK TITLEBAR UNAVAILABLE`. |
| Linux, X11 | Not yet |
| Web | No |
| iOS, Android | No |
| Headless | Yes, with a title bar 28 pixels high and 78 pixels at the left for the window buttons, as on macOS |

| Light | Dark |
|---|---|
| ![A window Mail on macOS with the window buttons, the label Inbox, a switch Sync, and a button New message in its title bar, above a list of messages](../site/shots/macos-titlebar-light.png) | ![The same window in the dark appearance](../site/shots/macos-titlebar-dark.png) |

## Example

```tcl
wm title . Mail
set tb [ztk::titlebar .]
ttk::label $tb.title -text Inbox -font {-size 13 -weight bold}
ttk::checkbutton $tb.sync -text Sync -style Switch.TCheckbutton -variable sync
ttk::button $tb.new -text "New message"
pack $tb.title -side left -padx 8
pack $tb.new $tb.sync -side right -padx 8
listbox .list
pack .list -fill both -expand 1
```

### Samples

Each picture is the window of the script under it, captured on macOS, and on Windows 11 at a scale of 200%. The script is in `examples/titlebar/`.

#### A toolbar

Back and forward, a title, a search field, and a button share the row of the window buttons. The empty part of the bar still moves the window.

| macOS, light | macOS, dark |
|---|---|
| ![A window Notes on macOS with buttons back and forward, the title Garden plan, a search field, and a button Share in its title bar, above the text of a note](../site/shots/macos-titlebar-toolbar-light.png) | ![The same window in the dark appearance](../site/shots/macos-titlebar-toolbar-dark.png) |

| Windows, light | Windows, dark |
|---|---|
| ![The window Notes on Windows 11: buttons back and forward, the title Garden plan, a search field, and a button Share in its title bar, left of the buttons minimize, maximize, and close](../site/shots/windows-titlebar-toolbar-light.png) | ![The same window in the dark mode of Windows](../site/shots/windows-titlebar-toolbar-dark.png) |

```tcl
wm title . Notes
wm geometry . 640x300
set tb [ztk::titlebar .]
ttk::button $tb.back -text \u2039 -width 2 -style Toolbutton
ttk::button $tb.next -text \u203a -width 2 -style Toolbutton
ttk::label $tb.title -text "Garden plan" -font {-size 13 -weight bold}
ttk::entry $tb.find -width 16 -placeholder Search
ttk::button $tb.share -text Share
pack $tb.back $tb.next -side left -padx {6 0}
pack $tb.title -side left -padx 12
pack $tb.share $tb.find -side right -padx {0 8}

text .note -font TkDefaultFont -borderwidth 0 -highlightthickness 0 -padx 16 -pady 12 -wrap word
.note insert end "Tomatoes along the south fence.\nBeans on the old trellis.\nMove the herbs to the pots by the door."
pack .note -fill both -expand 1
```

#### A taller bar

The padding of a flex container makes the bar taller than the title bar of the system, and the window buttons of macOS go to the middle of its height. On Windows the buttons of the caption stay at the top. Two spacers that grow keep the switch of views in the middle.

| macOS, light | macOS, dark |
|---|---|
| ![A window Photos on macOS with a tall title bar: the window buttons in its middle, the title Library, a switch Days, Months, Years, and a button Import, above a grid of colored tiles](../site/shots/macos-titlebar-tall-light.png) | ![The same window in the dark appearance](../site/shots/macos-titlebar-tall-dark.png) |

| Windows, light | Windows, dark |
|---|---|
| ![The window Photos on Windows 11 with a tall title bar: the title Library, a switch Days, Months, Years, and a button Import, with the buttons minimize, maximize, and close at its top right](../site/shots/windows-titlebar-tall-light.png) | ![The same window in the dark mode of Windows](../site/shots/windows-titlebar-tall-dark.png) |

```tcl
wm title . Photos
wm geometry . 656x300
set tb [ztk::titlebar .]
ttk::label $tb.title -text Library -font {-size 15 -weight bold}
ttk::frame $tb.views
foreach v {Days Months Years} {
    ttk::radiobutton $tb.views.[string tolower $v] -text $v -value $v -variable view -style Toolbutton
    pack $tb.views.[string tolower $v] -side left
}
set view Months
ttk::button $tb.import -text Import -style Accent.TButton
ttk::frame $tb.left
ttk::frame $tb.right
ztk::flex container $tb -align center -padding {10 12} -gap 12
ztk::flex $tb.title
ztk::flex $tb.left -grow 1
ztk::flex $tb.views
ztk::flex $tb.right -grow 1
ztk::flex $tb.import

canvas .grid -highlightthickness 0
pack .grid -fill both -expand 1
foreach {x y c} {16 16 #c8a27a 176 16 #7a9cc8 336 16 #8fbf7a 496 16 #d9b75c 16 136 #b98ac8 176 136 #c87a7a 336 136 #7ac8bd 496 136 #a0a0a0} {
    .grid create rectangle $x $y [expr {$x + 144}] [expr {$y + 104}] -fill $c -outline ""
}
```

For content that goes up under the title bar, as a sidebar under the window buttons, see [`ztk::mac::titlebar`](mac/titlebar.md#sample).

## See also

- [`ztk::mac::titlebar`](mac/titlebar.md)
- [`ztk::flex`](flex.md)
- [`wm`](../reference/wm.tcl)
