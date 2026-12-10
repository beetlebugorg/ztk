# `ztk::ios::app`

Shows a screen, a navigation stack, or a tab screen as the whole window of the app, in place of the Tk window.

## Synopsis

```tcl
ztk::ios::app root ?OBJECT?
ztk::ios::app configure ?OPTION? ?VALUE OPTION VALUE ...?
ztk::ios::app cget OPTION
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `root` | subcommand | | Sets the root of the window. |
| `configure`, `cget` | subcommand | | Set or give the options of the app ([Options](#options)). |
| `OBJECT` | screen, navigation stack, or tab screen | none | The object to show. With no object, the Tk window shows again. The Tk widgets keep their state while a native root shows. |

## Options

| Option | Type | Default | Description |
|---|---|---|---|
| `-keepawake` | boolean | `0` | With `1`, the screen does not dim or lock while the app shows: the idle timer of `UIApplication` (`isIdleTimerDisabled`). With `0`, the system rules come back. Set it while a view must stay in sight, such as a full-screen view for a practice room, and clear it after. |

`configure` and `cget` work as for a Tk widget. `configure` with no option gives a list with one entry for each option: `{-keepawake keepAwake KeepAwake 0 VALUE}`. A unique prefix of an option name works.

## Return value

`root` and `configure` with values give an empty string. `cget` gives the value of the option.

## Errors

| Error | When |
|---|---|
| `"OBJECT" is not a screen, a navigation stack, or a tab screen` | `OBJECT` is a control, an alert, or no object of `ztk::ios`. |
| `unknown or ambiguous subcommand "SUB": must be cget, configure, or root` | The subcommand is not one of these. |
| `unknown option "OPTION"` | `configure` or `cget` gets an option that is not `-keepawake`. |
| `expected boolean value but got "VALUE"` | The value of `-keepawake` is not a boolean. |
| `wrong # args: should be "ztk::ios::app root ?object?"` | More than one object. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes |
| Android | No: [`ztk::android::app`](../android/app.md) |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::ios::Screen new -title Hello]
$screen add button -text "Back to Tk" -command {ztk::ios::app root}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]

# The screen stays on while the screen shows.
ztk::ios::app configure -keepawake 1
```

## See also

- [`ztk::ios`](README.md)
- [`ztk::ios::NavigationStack`](navigationstack.md)
- [`ztk::ios::Screen`](screen.md)
- [`ztk::ios::TabScreen`](tabscreen.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
