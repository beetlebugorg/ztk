# `ztk::android::TabScreen`

Makes a tab screen that shows one of its tabs at a time, with a tab bar at the bottom.

| Light | Dark |
|---|---|
| ![A tab screen of Android: the list Notes with three notes, and the tab bar with the tabs Notes and Settings at the bottom](../../site/shots/android-native-tabs-light.png) | ![The same tab screen in the dark mode of Android](../../site/shots/android-native-tabs-dark.png) |

## Synopsis

```tcl
ztk::android::TabScreen new ?-selected INDEX? ?-command SCRIPT?
$TABS add CHILD ?-title TEXT? ?-symbol NAME?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-selected` | integer | 0 | The index of the tab that shows. `cget -selected` gives the tab after the taps of the user. |
| `-command` | script | empty | Runs at the global level at a tap on a tab, with the tab screen appended. A change of `-selected` by the script does not run it. |
| `add CHILD` | method | | Puts a screen or a navigation stack in the next tab. |
| `-title` | option of `add` | empty | The text under the icon of the tab. |
| `-symbol` | option of `add` | none | The icon of the tab: a symbol of SF Symbols, as on iOS, or the name of an icon of the Android framework, such as `ic_menu_search`. |
| `tabs` | method | | Gives the screens and navigation stacks of the tabs, in their order. |
| `invoke INDEX` | method | | Shows the tab `INDEX` and runs `-command`, as a tap does. |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::android`](README.md)). `destroy` also frees the tabs. |

The Android framework has no tab bar of its own (the bar of Material is a library), so ztk draws one: a row of items with the icon over the title, the selected tab in the accent of the theme. Android has no SF Symbols. ztk gives the common symbols, such as `calendar`, `gear`, `magnifyingglass`, `note.text`, `person`, `star`, and `trash`, an icon of the framework of the same meaning. A symbol with no icon on Android gives a tab with only its title, so a script of iOS runs with no change.

Back goes to the selected tab: a navigation stack in it pops while it can, and at its root screen the app goes to the background.

## Return value

`new` gives the object. `add` gives `CHILD`. `tabs` gives a list. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `"OBJECT" is not a screen or a navigation stack` | The argument of `add` is a control, a tab screen, or no object of `ztk::android`. |
| `unknown option "-X": must be -symbol or -title` | `add` has another option. |
| `value for "-X" missing` | An option of `add` with no value. |
| `no tab N: the tab screen has M tabs` | `-selected` or `invoke` names a tab out of range. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes, as `ztk::ios::TabScreen`. |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set tabs [ztk::android::TabScreen new]
$tabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Notes]] -title Notes -symbol note.text
$tabs add [ztk::android::NavigationStack new [ztk::android::Screen new -title Settings]] -title Settings -symbol gear
ztk::android::app root $tabs
```

## See also

- [`ztk::android::app`](app.md)
- [`ztk::android::NavigationStack`](navigationstack.md)
- [`ztk::android::Screen`](screen.md)
- [`ztk::ios::TabScreen`](../ios/tabscreen.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
