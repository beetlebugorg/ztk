# `ztk::platform`

Gives the name of the backend that runs the app. `tk windowingsystem` gives the value of Tk for the same platform: `x11`, `win32`, or `aqua`.

## Synopsis

```tcl
ztk::platform
```

## Arguments

None.

## Return value

| Value | Backend |
|---|---|
| `wayland` | A Wayland compositor on Linux or BSD. |
| `x11` | An X server on Linux or BSD. |
| `windows` | Win32 on Windows. |
| `macos` | AppKit on macOS. |
| `ios` | UIKit on iOS and iPadOS. |
| `android` | An Android app. |
| `web` | The web build in a browser or in Node.js. |
| `direct` | The screen of Linux with no display server (KMS or the frame buffer). |
| `headless` | No screen: `--headless`, the tests, and the pictures of the docs. |

`tk windowingsystem` gives `x11` for `wayland`, `x11`, `direct`, `ios`, `android`, and `web`, the value that a script of Tk treats as the general case. A script that needs the real backend asks `ztk::platform`.

## Errors

| Error | When |
|---|---|
| `wrong # args: should be "ztk::platform"` | An argument. |

## Platforms

Each backend gives its own name.

## Example

```tcl
if {[ztk::platform] in {ios android}} {
    puts "a phone layout"
} else {
    puts "the backend is [ztk::platform], and Tk says [tk windowingsystem]"
}
```

## See also

- [`ztk::has`](has.md)
- [Phones](../platforms/phones.md)
