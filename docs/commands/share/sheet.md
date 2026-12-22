# `ztk::share::sheet`

Shows the share sheet of the system: the user picks an app or a service, such as Mail, Messages, or AirDrop, and it gets a text, a link, or a file of the app.

## Synopsis

```tcl
ztk::share::sheet show ?-text TEXT? ?-url URL? ?-file PATH? ?-parent WIDGET? ?-command SCRIPT?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-text TEXT` | string | | A text to share. |
| `-url URL` | string | | A link to share. Android sends it after the text, on a line of its own. |
| `-file PATH` | path | | A file to share, with a path of the file commands. It needs the file capability. In the jail of `--root` the file must be in the root. On the web it is a [file in memory](../../web.md#files). |
| `-parent WIDGET` | widget | `.` | The widget that the sheet points to. A Mac and an iPad show the sheet as a popover next to its box. An iPhone and Android show the sheet at the bottom of the screen. |
| `-command SCRIPT` | script | | Runs at the end of the sheet, with one more word: a dict with the keys `status` and `service`. |

`show` needs at least one of `-text`, `-url`, and `-file`. It returns at once, and the sheet stays open until the user picks a service or closes it. One sheet is open at a time.

The `status` of the dict is one of these values:

| Status | Meaning | `service` |
|---|---|---|
| `done` | The user picked a service. On iOS, the service completed. | The service: its title on macOS, such as `Mail`, or its activity type on iOS, such as `com.apple.UIKit.activity.Mail`. |
| `cancelled` | The user closed the sheet. | Empty. |
| `shown` | The system gives the app no answer: Android, where the status comes when the sheet opens, and the web, when the browser downloaded the file. | Empty. |

## Return value

An empty string.

## Errors

| Error | `-errorcode` | When |
|---|---|---|
| `nothing to share: give -text, -url, or -file` | `ZTK SHARE SHEET EMPTY` | No item. |
| `this platform has no share sheet` | `ZTK SHARE SHEET UNSUPPORTED` | The backend has no share sheet. Test `ztk::has share::sheet` first. On the web, `-file` does not give this error. |
| `a share sheet is open` | `ZTK SHARE SHEET BUSY` | The last sheet has not ended. |
| `ztk::share::sheet -file needs the file commands` | `ZTK SHARE SHEET FILE` | `-file` with the file capability off. |
| `this platform cannot share a file yet` | `ZTK SHARE SHEET FILE` | `-file` on Android. |
| `no file "PATH"` | | The file is not there. |
| `the system did not show the share sheet` | `ZTK SHARE SHEET FAILED` | The system refused the sheet. On the web, also for a folder. |
| `bad option "X": must be -command, -file, -parent, -text, or -url` | `TCL LOOKUP INDEX option X` | An unknown option. |
| `bad window path name "W"` | | `-parent` is not a widget. |

## Platforms

| Platform | Works |
|---|---|
| macOS | Yes: `NSSharingServicePicker`, a popover next to the widget. |
| iOS | Yes: `UIActivityViewController`. |
| Android | Text and links: `ACTION_SEND` in the chooser of the system. A file is not supported yet. |
| Windows | Yes: `DataTransferManager`, the share sheet of Windows 10 and 11, placed by the system. `done` gives the name of the app. A close gives `cancelled` on Windows 10 1809 and later; before 1809 a close gives no end, and a new `show` fails until the end. Windows shows the sheet only for the active window: call `show` from a click or a key of the user. |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | Text and links: `navigator.share`, where the browser has it (Chrome and Edge on Windows, ChromeOS, and Android, and Safari). The browser allows it only after an input of the user, so call `show` from a click or a key. The end of its promise gives `done`, and a close or a refusal gives `cancelled`. A file goes to the sheet when the browser can share its type (`navigator.canShare`), such as an image, a PDF, or a text. When it cannot, or when the browser has no share sheet, `-file` downloads the file with no `-text` and `-url`, and gives `shown`. So `show -file` works also where `ztk::has share::sheet` gives 0. |
| Headless | Yes: the backend keeps the items, and a test ends the sheet. |

## Example

```tcl
button .share -text Share -command {
    if {[ztk::has share::sheet]} {
        ztk::share::sheet show -text "My deck" -url https://example.com/decks/42 \
            -parent .share -command {apply {{answer} {
                if {[dict get $answer status] eq "done"} {puts "shared with [dict get $answer service]"}
            }}}
    }
}
pack .share
```

## See also

- [`ztk::has`](../has.md)
- [`ztk::dnd`](../dnd.md)
