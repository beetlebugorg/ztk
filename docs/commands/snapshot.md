# `ztk::snapshot`

Renders a widget to a PNG or WebP image with the CPU renderer and gives the image as base64 text.

## Synopsis

```tcl
ztk::snapshot PATHNAME ?-format png|webp?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | widget path | | The widget. The image is the rectangle of the widget in the last frame of its toplevel, in device pixels. |
| `-format` | `png` or `webp` | `png` | The format of the image. `webp` gives a lossless WebP (VP8L) with the same pixels, often smaller. The bytes are the same on each run. |

The command first runs the pending frames, as `update` does. The image is the same on each backend.

The image of a toplevel has its posted menus over it, as the screen shows them: a menu draws in a popup window of its own. The image of a posted menu is its box. An animation of the frame, such as the fade of a menu, is at the time of the clock.

On iOS and Android, the system draws the native views of `ztk::ios` and `ztk::android`, and the renderer of ztk does not have them. So when a native screen shows, such as a navigation stack of `ztk::ios::app root`, `ztk::snapshot .` gives the picture of the window of the native views, in device pixels: on iOS the window that UIKit draws, and on Android the window of the views over the Tk surface, drawn with `View.draw`. A path other than `.` gives the picture of the Tk widget, as on the other platforms.

## Return value

The PNG or WebP image as base64 text. `image create photo -data` reads it.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name, or a script of the frames deleted it. |
| `window "W" has no visible area` | The widget has no width or no height in the image. |
| `wrong # args: should be "ztk::snapshot pathName ?-format png\|webp?"` | No argument, or a wrong count. |
| `bad option "X": must be -format` | The second argument is not `-format`. |
| `bad format "X": must be png or webp` | Another format. |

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

## See also

- [`ztk::tree`](tree.md), [`ztk::inject`](inject.md), [`ztk::debug mark`](debug.md)
- [For agents](../agents.md)
