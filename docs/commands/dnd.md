# `ztk::dnd`

Drags files or text from a widget to a drop target, and reads the bytes of a dropped file.

## Synopsis

```tcl
ztk::dnd drag WINDOW ?-files LIST? ?-text STRING? ?-move BOOLEAN? ?-image PHOTO? ?-command SCRIPT?
ztk::dnd read PATH
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `drag WINDOW` | subcommand | | Starts a drag from the widget `WINDOW`, from a binding of `<B1-Motion>`. The drag ends when the user releases the button over a target, or cancels the drag. |
| `-files` | list of paths | empty | Full host paths of files to drag. |
| `-text` | text | empty | Text to drag. |
| `-move` | boolean | 0 | 1 offers a move to the target as well as a copy. |
| `-image` | photo | empty | A photo to show under the pointer in place of the picture of the dragged items. |
| `-command` | script | empty | Runs at the end of the drag, with the action of the target appended: `copy`, `move`, or `none`. |
| `read PATH` | subcommand | | Gives the bytes of a dropped file as a binary string. A file of a drop on the web page comes from the memory of the drop. Another path goes through `open`, with the file capability and `--root` of the program. |

A drag needs `-files` or `-text`. A drag of the system runs until the drag ends. On X11 the timers and the redraws of the app go on in that time, and a script can destroy the widget: the drag goes on, as it has its data. A toplevel that is destroyed or hidden before the release, or the destroy of `.`, ends the drag with `none`. The widget gets its `<ButtonRelease>` before `-command` runs. At that time the target may not have read the files yet, so a script that removes dragged files does so in `-command`. A `ztk::dnd drag` during an open drag gives an empty string and does not run `-command`. An in-app drag returns at once, follows the pointer until the release of button 1, and ends at Escape.

## Return value

`drag` gives the action of the target (`copy`, `move`, or `none`) after a drag of the system, and an empty string for an in-app drag. `read` gives the bytes of the file.

## Errors

| Error | When |
|---|---|
| `a drag needs -files or -text` | `drag` with no data. |
| `bad window path name "W"` | No widget has the name. |
| `"W" has no window` | The toplevel of the widget has no platform window. |
| `bad option "X": must be -command, -files, -image, -move, or -text` | An unknown option. |
| `image "X" doesn't exist` | `-image` names no photo. |
| `expected boolean value but got "X"` | A bad value of `-move`. |
| `couldn't open "PATH": no such file or directory` | `read` of a file that is gone, or of a file of the web page that no drop has. |
| `wrong # args: should be "ztk::dnd drag window ?-option value ...?" or "ztk::dnd read path"` | Another subcommand, or no window. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: a drag of the system through OLE, to the app and to other apps. |
| macOS | Yes: a drag of the system, with the drag picture of ztk. |
| Linux, Wayland | Yes: a drag of the system through the data device of the compositor. |
| Linux, X11 | Yes: a drag of the system through the XDND protocol, to the app and to other apps. |
| Web | Yes: an in-app drag by mouse and by touch, with the drag picture. `read` gives the files of the last 4 drops on the page. |
| iOS, Android | Yes: an in-app drag, with the drag picture. |
| Headless | Yes: an in-app drag, with the drag picture. |

The drag of the system on Windows and Wayland shows the picture of the platform in this version, and on X11 it shows only the shape of the pointer; the drag picture of ztk comes to them later (ztk#736).

`ztk::has drag-out` gives 1 where a drag can go to other apps.

## Example

```tcl
label .src -text "Drag me" -relief raised
label .bin -text "Drop here" -width 20 -height 4 -relief groove
pack .src .bin -padx 10 -pady 10
tkdnd::drop_target register .bin DND_Text
bind .bin <<Drop:DND_Text>> {.bin configure -text %D}
bind .src <B1-Motion> {ztk::dnd drag .src -text hello -command {puts}}
```

## See also

- [`tkdnd::drop_target`](tkdnd/drop_target.md)
- [`ztk::has`](has.md)
- [Drag and drop](../drag-and-drop.md)
- [Windows features: drags with Explorer](../platforms/windows/features.md#drags-with-explorer)
- [macOS features: drags with Finder](../platforms/macos/features.md#drags-with-finder)
- [Linux features: drags with other apps](../platforms/linux/features.md#drags-with-other-apps)
