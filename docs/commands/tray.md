# `ztk::tray`

Shows an icon in the tray of the system, with a tooltip, a menu, and a command.

## Synopsis

```tcl
ztk::tray create ?OPTION VALUE ...?
ztk::tray configure NAME ?OPTION VALUE ...?
ztk::tray destroy NAME
ztk::tray names
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `create` | subcommand | | Makes a tray icon with the options and gives its name. |
| `configure NAME` | subcommand | | Sets the options of the icon `NAME`. The pixels of `-image` go to the system again. |
| `destroy NAME` | subcommand | | Removes the icon. |
| `names` | subcommand | | Gives the names of the icons, oldest first. |
| `-image` | photo image | none | The picture of the icon. A later change of the photo shows at the next `configure`. |
| `-tooltip` | text | empty | The text that the system shows when the pointer stays on the icon. |
| `-menu` | menu widget | none | The menu that the system shows as a native menu. |
| `-command` | script | empty | Runs at the global level at an action of the user. `%a` is the action: `click`, `double`, or `menu`. `%%` is `%`. |
| `-template` | boolean | 0 | macOS: 1 shows the image as a template image, in the colors of the menu bar. |

## Return value

`create` gives the name of the icon: `tray1`, `tray2`, and so on. `names` gives a list of names. The other subcommands give an empty string.

## Errors

| Error | When |
|---|---|
| `this platform has no tray` | `create` on a backend with no tray. Test `ztk::has tray` first. |
| `the system has no tray` | `create` on a desktop with no tray host, such as a Wayland session with no session bus. |
| `tray "NAME" doesn't exist` | `configure` or `destroy` of an unknown name. |
| `image "NAME" doesn't exist` | `-image` names no photo. |
| `bad window path name "W"`, `"W" is not a menu` | `-menu` names no menu widget. |
| `bad option "-X": must be -command, -image, -menu, -template, or -tooltip` | An unknown option. |
| `value for "-X" missing` | An option with no value. |
| `bad option "X": must be configure, create, destroy, or names` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: the notification area. |
| macOS | Yes: the menu bar. |
| Linux, Wayland | Yes: a StatusNotifierItem on the session bus. The panel shows `-menu` as a native menu (`com.canonical.dbusmenu`). |
| Linux, X11 | No |
| Web | No |
| iOS, Android | No |
| Headless | Yes: the backend keeps the icon, with no window of the system. |

## Example

```tcl
if {[ztk::has tray]} {
    image create photo dot -width 16 -height 16
    dot put #2c7be5 -to 2 2 14 14
    menu .traymenu -tearoff 0
    .traymenu add command -label Quit -command exit
    set t [ztk::tray create -image dot -tooltip Backup -menu .traymenu \
        -command {if {"%a" eq "double"} {wm deiconify .}}]
    ztk::tray configure $t -tooltip "Backup: done"
}
```

## See also

- [`ztk::has`](has.md)
- [Windows features: an icon in the notification area](../platforms/windows/features.md#an-icon-in-the-notification-area)
- [macOS features: an icon in the menu bar](../platforms/macos/features.md#an-icon-in-the-menu-bar)
- [Linux features: an icon in the tray](../platforms/linux/features.md#an-icon-in-the-tray)
