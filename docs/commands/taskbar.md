# `ztk::taskbar`

Shows a progress bar, a badge, or a request for attention on the taskbar button or the Dock icon of the app.

## Synopsis

```tcl
ztk::taskbar progress ?none|indeterminate|VALUE ?-state STATE??
ztk::taskbar badge ?COUNT?
ztk::taskbar attention ?-critical?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `progress` | subcommand | | With no argument, gives the current value. `VALUE` from 0 to 1 shows a progress bar, `indeterminate` shows a progress with no value, and `none` removes the bar. |
| `-state` | `normal`, `paused`, `error` | `normal` | The colors of the system for a running, a paused, or a failed job. It needs a `VALUE`. |
| `badge` | subcommand | | With no argument, gives the current count. `COUNT` shows the count on the button, and 0 removes the badge. |
| `attention` | subcommand | | Asks the user to look at the app. Windows flashes the button 3 times. macOS makes an informational request on the Dock icon, and makes no request while the app is active. Linux marks the button as urgent until the window gets the keyboard, and makes no request while the window has the keyboard. |
| `-critical` | flag | off | Windows flashes the button until the app comes to the front. macOS makes a critical request. |

The command acts on the window of `.`. The app keeps the state and sends all of it to the system at each change.

## Return value

`progress` with no argument gives `none`, `indeterminate`, or the value. `badge` with no argument gives the count. Each other form gives an empty string.

## Errors

| Error | When |
|---|---|
| `expected a number from 0 to 1, none, or indeterminate but got "X"` | A bad progress value. |
| `-state needs a value from 0 to 1` | `-state` after `none` or `indeterminate`. |
| `bad state "X": must be error, normal, or paused` | An unknown state. |
| `bad option "X": must be -state` | Another option after the value of `progress`. |
| `expected a count of 0 or more but got "N"` | A negative count. |
| `wrong # args: should be "ztk::taskbar attention ?-critical?"` | `attention` with another argument. |
| `bad option "X": must be attention, badge, or progress` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes: the taskbar button. |
| macOS | Yes: the Dock icon. The Dock has no colors for `-state paused` and `-state error`, so the bar shows only its value. |
| Linux, Wayland | Yes: the button of the app in a dock that reads the Unity launcher API, such as the task manager of KDE Plasma, Dash to Dock, or Plank. The bar has no colors for `-state paused` and `-state error`, and an indeterminate bar shows as an empty bar. A desktop with no such dock shows nothing. |
| Linux, X11 | No: the command keeps the state and gives no error. |
| Web | The badge only, where the browser has `navigator.setAppBadge`: an installed web app in Chrome, Edge, and Safari. There `ztk::has taskbar` is 1. Progress and attention keep the state and give no error. |
| iOS, Android | No: the command keeps the state and gives no error. |
| Headless | Yes: the backend keeps the state, with no window of the system. |

`ztk::has taskbar` gives 1 where the command shows the state.

## Example

```tcl
for {set i 0} {$i <= 10} {incr i} {
    ztk::taskbar progress [expr {$i / 10.0}]
    update
}
ztk::taskbar progress 0.4 -state paused
ztk::taskbar progress none
ztk::taskbar badge 3
puts [ztk::taskbar badge]
```

## See also

- [`ztk::has`](has.md)
- [`ztk::recent`](recent.md)
- [Windows features: the taskbar button](../platforms/windows/features.md#the-taskbar-button)
- [macOS features: the Dock icon](../platforms/macos/features.md#the-dock-icon)
