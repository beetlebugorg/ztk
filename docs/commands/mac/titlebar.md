# `ztk::mac::titlebar`

Sets the title bar of a toplevel on macOS: the style of the toolbar, a title bar that shows the content under it, content that fills the window under the title bar, and the title.

## Synopsis

```tcl
ztk::mac::titlebar WINDOW ?-style STYLE? ?-transparent BOOLEAN? ?-fullsize BOOLEAN? ?-title BOOLEAN?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `WINDOW` | toplevel | | The toplevel, such as `.`. |
| `-style` | `automatic`, `expanded`, `preference`, `unified`, `compact` | `automatic` | The `toolbarStyle` of the window. `compact` is the unified compact style of AppKit. |
| `-transparent` | boolean | 0 | The title bar has no fill of its own and shows the content under it (`titlebarAppearsTransparent`). |
| `-fullsize` | boolean | 0 | The content fills the whole window, under the title bar (the full size content view of AppKit), as the sidebars of Finder and System Settings do. |
| `-title` | boolean | 1 | The title shows in the title bar. With 0, the traffic lights stay and the title is hidden. |

Each call sets all four values. An option that the call leaves out gets its default, so `ztk::mac::titlebar .` gives the title bar of a new window again.

## Return value

The height in points of the title bar over the content: the space at the top of the window that the traffic lights use. It is 0 unless `-fullsize` is 1. A script pads the top of its content by this height.

## Errors

| Error | When |
|---|---|
| `ztk::mac::titlebar is only on macOS` | A backend other than macOS. The error code is `ZTK MAC UNAVAILABLE`. |
| `bad style "X": must be automatic, compact, expanded, preference, or unified` | An unknown style. |
| `expected boolean value but got "X"` | A value of `-transparent`, `-fullsize`, or `-title` that is not a boolean. |
| `bad option "X": must be -fullsize, -style, -title, or -transparent` | An unknown option. |
| `bad window path name "W"`, `"W" is not a toplevel`, `"W" has no window` | `WINDOW` is not a toplevel with a platform window. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No: `ZTK MAC UNAVAILABLE` |
| macOS | Yes |
| Linux, Wayland | No: `ZTK MAC UNAVAILABLE` |
| Linux, X11 | No: `ZTK MAC UNAVAILABLE` |
| Web | No: `ZTK MAC UNAVAILABLE` |
| iOS, Android | No: `ZTK MAC UNAVAILABLE` |
| Headless | No: `ZTK MAC UNAVAILABLE` |

## Example

```tcl
if {[ztk::has mac]} {
    set top [ztk::mac::titlebar . -transparent 1 -fullsize 1 -title 0]
} else {
    set top 0
}
frame .side -width 160
pack .side -side left -fill y
label .side.first -text Notes
pack .side.first -anchor w -padx 12 -pady [list [expr {$top + 8}] 0]
```

A sidebar that goes up under the traffic lights, with no title.

### Sample

A sidebar and a note that each go up to the top edge, under a transparent title bar with no title, as in Finder. The script is `examples/titlebar/sidebar.tcl`, captured on macOS.

| Light | Dark |
|---|---|
| ![A window on macOS with no title: a sidebar with the notes All notes, Garden, Trips, and Recipes goes up under the window buttons, beside the text of a note](../../site/shots/macos-titlebar-sidebar-light.png) | ![The same window in the dark appearance](../../site/shots/macos-titlebar-sidebar-dark.png) |

```tcl
wm title . Notes
wm geometry . 640x300
if {[ztk::has mac]} {
    set top [ztk::mac::titlebar . -transparent 1 -fullsize 1 -title 0]
} else {
    set top 0
}
# The sidebar has the color of the window and the note the color of a
# field, each up to the top edge, so the two follow the light and the
# dark scheme. The first line of each starts below the window buttons.
frame .side
listbox .side.list -width 18 -borderwidth 0 -highlightthickness 0 -activestyle none
foreach name {"All notes" Garden Trips Recipes} { .side.list insert end $name }
.side.list selection set 0
pack .side.list -fill both -expand 1 -padx 8 -pady [list [expr {$top + 8}] 0]
pack .side -side left -fill y
text .note -font TkDefaultFont -borderwidth 0 -highlightthickness 0 -padx 16 -pady 12 -wrap word
.note insert end "Tomatoes along the south fence.\nBeans on the old trellis."
.note tag add first 1.0 1.end
.note tag configure first -spacing1 $top
pack .note -fill both -expand 1
proc sideColor {} {
    set bg [. cget -background]
    .side configure -background $bg
    .side.list configure -background $bg
}
sideColor
bind . <<SchemeChanged>> sideColor
```

## See also

- [macOS features: the title bar](../../platforms/macos/features.md#the-title-bar)
- [`ztk::mac::tabbing`](tabbing.md)
