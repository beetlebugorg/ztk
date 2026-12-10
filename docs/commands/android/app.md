# `ztk::android::app`

Shows a screen, a navigation stack, or a tab screen over the whole Tk window of the app, in a window of its own.

## Synopsis

```tcl
ztk::android::app root ?OBJECT?
ztk::android::app configure ?OPTION? ?VALUE OPTION VALUE ...?
ztk::android::app cget OPTION
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `root OBJECT` | subcommand | | Shows the screen, the navigation stack, or the tab screen. Back goes back one screen of a navigation stack, the one of the selected tab of a tab screen. At the root screen, or for a screen with no stack, Back sends the app to the background. |
| `root` | subcommand | | Closes the window of the views and shows the Tk window again. The Tk widgets keep their state. |
| `configure`, `cget` | subcommand | | Set or give the options of the app ([Options](#options)). |

## Options

| Option | Type | Default | Description |
|---|---|---|---|
| `-keepawake` | boolean | `0` | With `1`, the screen does not dim or lock while the app shows: `FLAG_KEEP_SCREEN_ON` on the window of the activity and on the window of the views. With `0`, the system rules come back. Set it while a view must stay in sight, such as a full-screen view for a practice room, and clear it after. |

`configure` and `cget` work as for a Tk widget. `configure` with no option gives a list with one entry for each option: `{-keepawake keepAwake KeepAwake 0 VALUE}`. A unique prefix of an option name works.

## Return value

`root` and `configure` with values give an empty string. `cget` gives the value of the option.

## Errors

| Error | When |
|---|---|
| `"OBJECT" is not a screen, a navigation stack, or a tab screen` | The object is a control, or no TclOO object. |
| `unknown or ambiguous subcommand "SUB": must be cget, configure, or root` | The subcommand is not one of these. |
| `unknown option "OPTION"` | `configure` or `cget` gets an option that is not `-keepawake`. |
| `expected boolean value but got "VALUE"` | The value of `-keepawake` is not a boolean. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | No: [`ztk::ios::app`](../ios/app.md) |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::android::Screen new -title Hello]
$screen add label -text "A native screen."
ztk::android::app root $screen

# The screen stays on while the screen shows.
ztk::android::app configure -keepawake 1
```

## See also

- [`ztk::android::NavigationStack`](navigationstack.md)
- [`ztk::android::Screen`](screen.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
