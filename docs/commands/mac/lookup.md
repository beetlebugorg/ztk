# `ztk::mac::lookup`

Shows the popover of Look Up of macOS for a word or a phrase: the dictionary, the thesaurus, and the suggestions of the system, with the text marked in the window.

## Synopsis

```tcl
ztk::mac::lookup WINDOW TEXT X Y
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `WINDOW` | widget | | A widget of the window, such as `.`. |
| `TEXT` | string | | The word or the phrase. An empty text shows nothing. |
| `X`, `Y` | number | | The start of the baseline of the text, in points from the top left corner of the window. macOS marks the text there and points the popover at it. |

## Return value

An empty string.

## Errors

| Error | When |
|---|---|
| `ztk::mac::lookup is only on macOS` | A backend other than macOS. The error code is `ZTK MAC UNAVAILABLE`. |
| `expected floating-point number but got "X"` | `X` or `Y` is not a number. |
| `bad window path name "W"`, `"W" has no window` | `WINDOW` is not a widget of a window. |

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
ttk::entry .e
pack .e -padx 20 -pady 20
.e insert 0 "a serendipity here"
update
if {[ztk::has mac]} {
    lassign [.e bbox 2] x y w h
    ztk::mac::lookup . serendipity [expr {[winfo rootx .e] + $x}] [expr {[winfo rooty .e] + $y + $h - 3}]
}
```

The popover of the word in the entry. With the macOS look, the menu of a right click on text has Look Up, so a script needs this command only for a menu or a key of its own.

## See also

- [macOS widgets: the keys and the menu of text](../../platforms/macos/widgets.md#the-keys-of-text)
- [`ztk::mac::titlebar`](titlebar.md)
