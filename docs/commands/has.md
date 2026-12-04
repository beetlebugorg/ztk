# `ztk::has`

Gives 1 when the program has a platform feature on this backend, and 0 when it does not.

## Synopsis

```tcl
ztk::has FEATURE
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `drag-out` | feature | | [`ztk::dnd drag`](dnd.md) starts a drag of the system, so a drag can go to other apps. |
| `tray` | feature | | [`ztk::tray create`](tray.md) can show an icon. |
| `taskbar` | feature | | [`ztk::taskbar`](taskbar.md) reaches the taskbar button or the Dock icon of the app. |
| `recent` | feature | | [`ztk::recent`](recent.md) reaches the recent documents of the system. |
| `native-menus` | feature | | Menus show as menus of the system. |
| `share::sheet` | feature | | [`ztk::share::sheet`](share/sheet.md) shows the share sheet of the system. |
| `mac` | feature | | The `ztk::mac::` commands work: [`dockmenu`](mac/dockmenu.md) and [`tabbing`](mac/tabbing.md). |
| `win` | feature | | The `ztk::win::` commands work: [`backdrop`](win/backdrop.md), [`fileassoc`](win/fileassoc.md), [`jumplist`](win/jumplist.md), and [`thumbbar`](win/thumbbar.md). |

## Return value

1 or 0.

## Errors

| Error | When |
|---|---|
| `bad feature "NAME": must be drag-out, mac, native-menus, recent, share::sheet, taskbar, tray, or win` | An unknown feature. |
| `wrong # args: should be "ztk::has feature"` | No feature, or more than one. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: 1 for `drag-out`, `tray`, `taskbar`, `recent`, `native-menus`, `win`, `share::sheet` |
| macOS | Yes: 1 for `drag-out`, `tray`, `taskbar`, `native-menus`, `mac`, `share::sheet` |
| Linux, Wayland | Yes: 1 for `drag-out` and `tray`. With no session bus, `ztk::tray create` fails. |
| Linux, X11 | Yes: 0 for each feature |
| Web | Yes: 0 for each feature, but 1 for `taskbar` where the browser has an app badge, and 1 for `share::sheet` where it has `navigator.share` |
| iOS, Android | Yes: 1 for `share::sheet`, and 0 for the other features |
| Headless | Yes: 1 for `tray`, `taskbar`, `recent`, `share::sheet` |

## Example

```tcl
foreach f {drag-out tray taskbar recent native-menus mac win share::sheet} {
    puts "$f: [ztk::has $f]"
}
```

## See also

- [Windows features](../platforms/windows/features.md)
- [macOS features](../platforms/macos/features.md)
- [Linux features](../platforms/linux/features.md)
