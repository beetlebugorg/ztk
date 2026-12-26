# `ztk::snapshot`

Renders a widget to a PNG image, a WebP image, or a PDF page with the CPU renderer and gives the file as base64 text.

## Synopsis

```tcl
ztk::snapshot PATHNAME ?-format png|webp|pdf?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | widget path | | The widget. The image is the rectangle of the widget in the last frame of its toplevel, in device pixels. |
| `-format` | `png`, `webp`, or `pdf` | `png` | The format of the file. `webp` gives a lossless WebP (VP8L) with the same pixels, often smaller. `pdf` gives a PDF file of one page with the same pixels. The bytes are the same on each run. |

The command first runs the pending frames, as `update` does. The image is the same on each backend.

The page of a PDF has the size of the widget at 0.75 point for each logical pixel, as the page of `CANVAS pdf` and `ztk::draw pdf`: a widget of 200 by 120 gives a page of 150 by 90 points. The page has one image with the device pixels of the widget, so the text of the widget is pixels, and a reader can not select it. For a page of vectors with text, use `CANVAS pdf` or `ztk::draw pdf`. An image of more than 32,768 pixels on a side gives an error. At a scale such as 1.5 the size of the page follows the whole device pixels, so a widget of 31 by 23 gives a page of 23 by 17.5 points. The image in the file has the exact pixels, but some readers smooth it when they draw the page.

The image of a toplevel has its posted menus over it, as the screen shows them: a menu draws in a popup window of its own. The image of a posted menu is its box. An animation of the frame, such as the fade of a menu, is at the time of the clock.

On iOS and Android, the system draws the native views of `ztk::ios` and `ztk::android`, and the renderer of ztk does not have them. So when a native screen shows, such as a navigation stack of `ztk::ios::app root`, `ztk::snapshot .` gives the picture of the window of the native views, in device pixels: on iOS the window that UIKit draws, and on Android the window of the views over the Tk surface, drawn with `View.draw`. A path other than `.` gives the picture of the Tk widget, as on the other platforms.

## Return value

The PNG, WebP, or PDF file as base64 text. `image create photo -data` reads the PNG and the WebP. `binary decode base64` gives the bytes of the file.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name, or a script of the frames deleted it. |
| `window "W" has no visible area` | The widget has no width or no height in the image. |
| `wrong # args: should be "ztk::snapshot pathName ?-format png\|webp\|pdf?"` | No argument, or a wrong count. |
| `bad option "X": must be -format` | The second argument is not `-format`. |
| `bad format "X": must be png, webp, or pdf` | Another format. |
| `the image is too large for a PDF: at most 32768 pixels on a side` | A PDF of a larger widget. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes, with each renderer and in a web worker: the same PNG bytes as on the desktop. `picture(path)` of `ztk.js` gives them to the page. |
| iOS | Yes. With a native screen of `ztk::ios`, the picture of `.` has the native views. |
| Android | Yes. With a native screen of `ztk::android`, the picture of `.` has the native views. |
| Headless | Yes |

## Example

```tcl
button .ok -text OK
pack .ok -padx 20 -pady 20
image create photo shot -data [ztk::snapshot .ok]
list [image width shot] [image height shot]
```

The PDF file of the same button, which a script with the `file` capability writes to a file:

```tcl
button .ok -text OK
pack .ok -padx 20 -pady 20
set pdf [binary decode base64 [ztk::snapshot .ok -format pdf]]
string range $pdf 0 4    ;# %PDF-
```

## See also

- [`ztk::draw`](draw.md), whose `pdf` gives a page of vectors
- [`ztk::tree`](tree.md), [`ztk::inject`](inject.md), [`ztk::debug mark`](debug.md)
- [For agents](../agents.md)
