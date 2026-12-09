# `ztk::android::DatePicker`

Makes a picker of a date, a time, or both (`DatePicker` and `TimePicker`).

| Light | Dark |
|---|---|
| ![A screen Reminder of Android with the calendar of November 2026 in the page and a row Time with a field of the time](../../site/shots/android-native-date-light.png) | ![The same screen in the dark mode of Android](../../site/shots/android-native-date-dark.png) |

The pictures show [`examples/android-date.tcl`](../../../examples/android-date.tcl).

## Synopsis

```tcl
ztk::android::DatePicker new ?OPTION VALUE ...?
$screen add datepicker ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-date` | integer | the current time | The date and time, in seconds since 1970, as `clock seconds` gives. `cget -date` gives the date that the user picked. |
| `-mode` | `date`, `time`, `dateAndTime` | `date` | What the picker shows. |
| `-style` | `compact`, `inline`, `wheels`, `automatic` | `compact` | `compact`: a field with the date that opens the calendar or the clock in a dialog. `inline`: the calendar or the clock in the page. `wheels`: spinners. `automatic` is `compact`. |
| `-enabled` | boolean | 1 | 0 dims the picker, and it ignores taps. |
| `-command` | script | empty | Runs at the global level after each change by the user, with the picker appended. |
| `invoke` | method | | Runs `-command`, as a change does. `-command` runs before `invoke` returns, as with the `invoke` of a Tk button, and its error comes out of `invoke`. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::android`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::android`](README.md)). |

The picker shows the date in the time zone of the device, and the time in 12 or 24 hours as the settings give. A change in the dialog of a compact picker sets the date at once, as on iOS, and OK closes the dialog. `clock format` of ztcl gives UTC for `:localtime`, so give `-timezone` a zone name, such as `:Europe/Paris`, to show the same hour as the picker.

## Return value

`new` gives the object. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `expected a number of seconds but got "X"` | `-date` is no number. |
| `bad mode "X": must be date, dateAndTime, or time` | `-mode` has another value. |
| `bad style "X": must be automatic, compact, inline, or wheels` | `-style` has another value. |
| `unknown option "-X": must be ...` | Another option. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes, as `ztk::ios::DatePicker`. |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::android::Screen new -title Reminder]
$screen add label -text "Water the plants on"
$screen add datepicker -style inline -command {apply {{p} {puts [$p cget -date]}}}
ztk::android::app root [ztk::android::NavigationStack new $screen]
```

## See also

- [`ztk::android::Screen`](screen.md)
- [`ztk::android::TextField`](textfield.md)
- [`ztk::ios::DatePicker`](../ios/datepicker.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
