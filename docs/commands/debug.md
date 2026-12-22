# `ztk::debug`

Gives the source of an option, the geometry chain of a widget, a trace of events and changes, and visual diffs of a window.

## Synopsis

```tcl
ztk::debug sources ?BOOLEAN?
ztk::debug why PATHNAME ?OPTION? ?-all?
ztk::debug geometry PATHNAME
ztk::debug style PATHNAME
ztk::debug access ?PATHNAME?
ztk::debug trace start ?-kinds LIST? ?-size N?
ztk::debug trace stop|clear|status
ztk::debug trace records ?-kind LIST? ?-widget PATTERN? ?-match PATTERN? ?-cause N? ?-since N? ?-last N?
ztk::debug mark NAME ?PATHNAME?
ztk::debug diff NAME ?-image? ?-tolerance N?
ztk::debug marks
ztk::debug forget NAME
ztk::debug explain PATHNAME ?OPTION?
ztk::debug click PATHNAME ?BUTTON?
ztk::debug type TEXT ?PATHNAME?
ztk::debug ran ?SEQ?
ztk::debug changes NAME
ztk::debug tree ?PATHNAME?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `sources ?BOOLEAN?` | subcommand | 0 | 1 records the call that sets each option. With no value, gives the current state. |
| `why PATHNAME ?OPTION?` | subcommand | | Gives a dict of the source of the option. With no option, gives a list of dicts: one for each option that a call, a style, or a variable set. `-all` gives each option. |
| `geometry PATHNAME` | subcommand | | Gives a list of dicts, one for each level from the widget up to its toplevel: the requested size, the box, the manager, and notes. |
| `style PATHNAME` | subcommand | | Gives the style that ztk computed for the widget, as a dict: `border`, `padding`, and `margin` (each a list of top, right, bottom, and left in logical px), `radius` (top left, top right, bottom right, bottom left), `outline` (width, offset, color), `background`, `color`, `border-color`, `font` (family, size, weight), `opacity`, and `shadow` (dx, dy, blur, spread, color, and 1 for an inset shadow; empty with no shadow). Colors are `#rrggbbaa`. The margin is inside the window of the widget. |
| `access ?PATHNAME?` | subcommand | `.` | Gives what a screen reader reads of `PATHNAME` and of the widgets under it in the same window, as a list of dicts ([Accessible nodes](#accessible-nodes)). |
| `trace start` | subcommand | | Starts a ring of records. `-kinds` is a list of `event`, `motion`, `binding`, `command`, `option`, `geometry`, `dirty`, `frame`, `focus`, and `grab`, or `all`. The default is each kind but `motion`. `-size` is 1 to 1000000 records, default 10000. |
| `trace stop` | subcommand | | Stops the trace and keeps the records. |
| `trace clear` | subcommand | | Removes the records. |
| `trace status` | subcommand | | Gives a dict of `on`, `kinds`, `count`, `size`, and `dropped`. |
| `trace records` | subcommand | | Gives the records that pass each filter, as a list of dicts. |
| `mark NAME ?PATHNAME?` | subcommand | `.` | Keeps the image and the widgets of the toplevel of `PATHNAME` under `NAME`. |
| `diff NAME` | subcommand | | Compares the mark with the toplevel now and gives a dict of the changes. `-image` adds a PNG of the changed pixels as base64. `-tolerance` is the change of a color channel, 0 to 255, that counts as no change (default 0). |
| `marks` | subcommand | | Gives the names of the marks, sorted. |
| `forget NAME` | subcommand | | Removes a mark. An unknown name is no error. |
| `explain PATHNAME ?OPTION?` | subcommand | | Gives the answer of `why` and `geometry` as lines of text. |
| `click PATHNAME ?BUTTON?` | subcommand | 1 | Clicks the center of the widget and gives, as lines, each event with what it ran and changed. |
| `type TEXT ?PATHNAME?` | subcommand | | Types the text into the widget with the focus, or into `PATHNAME` after a click on it, and gives the same lines as `click`. |
| `ran ?SEQ?` | subcommand | the last event | Gives, as lines, what ran for an event of the trace. |
| `changes NAME` | subcommand | | Gives the answer of `diff` as lines. |
| `tree ?PATHNAME?` | subcommand | `.` | Gives one line for each widget: the path, the class, the box, and the map state. |

## Return value

The value in the table for each subcommand. `trace start`, `trace stop`, `trace clear`, and `forget` give an empty string. `mark` gives `NAME`.

### Accessible nodes

`access` gives one dict for the window and one for each mapped widget with a role, in the order of the widget tree. A backend gives the same nodes to the screen readers. A toplevel has its own list: `ztk::debug access .t`. The list of a widget that is not mapped is empty.

| Key | What it has |
|---|---|
| `path` | The path of the widget. |
| `role` | The role, such as `button`, `check box`, or `text field`: the role of the class, or the one of [`ztk::accessible`](accessible.md). |
| `name` | The name that a screen reader says: the one of `ztk::accessible`, the text of the widget, or the text of the label next to it. The name of a window or of a group is empty unless a script sets it for the group. |
| `parent` | The path of the nearest widget above with a node, or an empty string for the window. |
| `box` | The place in the toplevel and the size, as a list of x, y, width, and height in logical pixels. |
| `disabled`, `selected`, `focused` | 1 when the widget has the state, else 0. |
| `live` | `off`, `polite`, or `assertive`: how a screen reader says a change of the name. |
| `value` | The text of an entry, a spinbox, or a combobox. Other widgets do not have this key. The value of a password field (an entry with `-show`) is always empty. |
| `password` | 1 for a password field. Only a widget with `value` has this key. |

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `PATHNAME is not mapped` | `click` or `type` of a widget that is not on the screen. |
| `unknown option "-X"` | `why` of an option that the widget does not have. |
| `bad kind in "X": must be event, motion, binding, command, option, geometry, dirty, frame, focus, grab, or all` | An unknown kind of `-kinds` or `-kind`. |
| `bad size "N": must be 1 to 1000000` | A `-size` out of range. |
| `bad option "-X": must be -kinds or -size` | An unknown option of `trace start`. |
| `bad option "-X": must be -cause, -kind, -last, -match, -since, or -widget` | An unknown filter of `trace records`. |
| `bad option "X": must be clear, records, start, status, or stop` | An unknown subcommand of `trace`. |
| `no mark "NAME"` | `diff` or `changes` of an unknown mark. |
| `bad option "-X": must be -image or -tolerance` | An unknown option of `diff`. |
| `bad option "X": must be access, changes, click, diff, explain, forget, geometry, mark, marks, ran, sources, style, trace, tree, type, or why` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes, with each renderer and in a web worker: the same answers as on the desktop. |
| iOS, Android | Yes |
| Headless | Yes |

## Example

```tcl
ztk::debug sources on
button .save -text Save
pack .save
.save configure -state disabled
dict get [ztk::debug why .save -state] source
```

A check that each control has a name:

```tcl
foreach n [ztk::debug access] {
    if {[dict get $n role] ni {window group} && [dict get $n name] eq ""} {
        puts "[dict get $n path] has no name"
    }
}
```

## See also

- [`ztk::accessible`](accessible.md), [`ztk::tree`](tree.md), [`ztk::snapshot`](snapshot.md), [`ztk::inject`](inject.md)
- [Debugging](../debugging.md), [Visual diffs](../debug/visual-diff.md), [Traces](../debug/trace.md)
- [Debug a form](../debug-a-form.md)
