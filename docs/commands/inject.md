# `ztk::inject`

Sends one input event to the window of a toplevel, through the same path as an event of the backend.

## Synopsis

```tcl
ztk::inject PATHNAME motion X Y ?-state MODS?
ztk::inject PATHNAME press BUTTON X Y ?-state MODS?
ztk::inject PATHNAME release BUTTON X Y ?-state MODS?
ztk::inject PATHNAME wheel X Y DELTA ?-state MODS?
ztk::inject PATHNAME key KEYSYM ?press|release? ?-state MODS?
ztk::inject PATHNAME text STRING ?-state MODS?
ztk::inject PATHNAME url URL
ztk::inject PATHNAME file PATH
ztk::inject PATHNAME dialog ?VALUE ...?
ztk::inject PATHNAME focus in|out
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | widget path | | A widget. The event goes to the window of its toplevel. |
| `motion X Y` | form | | Moves the pointer. `X` and `Y` are logical pixels in the toplevel. |
| `press BUTTON X Y` | form | | Presses a mouse button at the point. |
| `release BUTTON X Y` | form | | Releases a mouse button at the point. |
| `wheel X Y DELTA` | form | | Turns the wheel at the point. `DELTA` is as in `<MouseWheel>`: 120 is one step up. |
| `key KEYSYM` | form | press and release | A key, by its keysym name or by one character. `press` or `release` sends only that half. |
| `text STRING` | form | | Sends the text as a commit of an input method: a press and a release of the keysym of each character. |
| `url URL` | form | | Opens the URL in the app, as a link of a URL scheme of the app does: `<<OpenURL>>` on `.` ([Open a link or a file](../platforms/phones.md#open-a-link-or-a-file-in-the-app)). |
| `file PATH` | form | | Opens the file of the host `PATH` in the app, as the system does: `<<OpenFile>>` on `.`. |
| `dialog ?VALUE ...?` | form | the cancel | The answer of the next modal dialog, on the headless backend only: `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory`, `tk_messageBox`, `tk_chooseColor`, and `tk_dialog`. The dialog gives the first `VALUE` at once, or the list of the values for `tk_getOpenFile -multiple 1`. With no `VALUE`, it gives the answer of its cancel: an empty string, or the cancel button of a message box. |
| `focus in\|out` | form | | The window of the toplevel gains or loses the keyboard, as when the user moves to another window: FocusIn or FocusOut from the focus widget up to the toplevel, with the detail of X. |
| `-state` | integer | 0 | The modifier bits, as `-state` of `event generate`. It goes at the end of each form. |

The dispatcher does the hit test, the hover state, `<Enter>` and `<Leave>`, the grab, the focus, and the click count, as for a real event. So a press and a release on a button invoke it.

## Return value

An empty string.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `window "W" is not shown` | The toplevel has no window. |
| `bad form "X": must be motion, press, release, wheel, pan, touch, key, text, url, file, dialog, or focus` | An unknown form. |
| `bad focus "X": must be in or out` | A bad word after `focus`. |
| `ztk::inject dialog needs the headless backend` | `dialog` on another backend. |
| `bad keysym "X"` | `key` with an unknown keysym. |
| `bad key action "X": must be press or release` | `key` with a third word other than `press` or `release`. |
| `the text is not valid UTF-8` | `text` with bytes that are not UTF-8. |
| `expected number but got "X"` | A coordinate that is no number. |
| `wrong # args: should be "ztk::inject toplevel motion x y"` | A form with the wrong count of words. Each form has its own message. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes |
| iOS, Android | Yes |
| Headless | Yes |

`dialog` works on the headless backend only, for tests and for the examples of the docs.

## Example

```tcl
set n 0
button .b -text Count -command {incr n}
pack .b -padx 20 -pady 20
update
set x [expr {[winfo x .b] + 5}]
set y [expr {[winfo y .b] + 5}]
ztk::inject . motion $x $y
ztk::inject . press 1 $x $y
ztk::inject . release 1 $x $y
set n
```

The answer of a message box:

```tcl
ztk::inject . dialog no
tk_messageBox -type yesno -message "Save the changes?"
```

## See also

- [`ztk::tree`](tree.md), [`ztk::snapshot`](snapshot.md), [`ztk::debug click`](debug.md)
- [For agents](../agents.md)
