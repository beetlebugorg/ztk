# `ztk::ios::DatePicker`

Makes a picker of a date, a time, or both (`UIDatePicker`).

| Light | Dark |
|---|---|
| ![A screen Reminder of iOS with a calendar of November 2026 in the page and a row Time with a compact field of the time](../../site/shots/ios-native-date-light.png) | ![The same screen in the dark mode of iOS](../../site/shots/ios-native-date-dark.png) |

The pictures show [`examples/ios-date.tcl`](../../../examples/ios-date.tcl).

## Synopsis

```tcl
ztk::ios::DatePicker new ?OPTION VALUE ...?
$screen add datepicker ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-date` | integer | the current time | The date and time, in seconds since 1970, as `clock seconds` gives. `cget -date` gives the date that the user picked. |
| `-mode` | `date`, `time`, `dateAndTime` | `date` | What the picker shows. |
| `-style` | `compact`, `inline`, `wheels`, `automatic` | `compact` | `compact`: a field that opens a calendar or a clock. `inline`: a calendar in the page. `wheels`: turning wheels. |
| `-enabled` | boolean | 1 | 0 dims the picker, and it ignores taps. |
| `-command` | script | empty | Runs at the global level after each change by the user, with the picker appended. |
| `invoke` | method | | Runs `-command`, as a change does. `-command` runs before `invoke` returns, as with the `invoke` of a Tk button, and its error comes out of `invoke`. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::ios`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::ios`](README.md)). |

The picker shows the date in the time zone and the calendar of the system, and `clock format` gives the date in the same time zone.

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
| iOS | Yes |
| Android | Yes, as [`ztk::android::DatePicker`](../android/datepicker.md). |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::ios::Screen new -title Reminder]
$screen add label -text "Water the plants on"
$screen add datepicker -style inline -command {apply {{p} {puts [clock format [$p cget -date] -format "%e %B %Y"]}}}
ztk::ios::app root [ztk::ios::NavigationStack new $screen]
```

## See also

- [`ztk::ios::Screen`](screen.md)
- [`ztk::ios::TextField`](textfield.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
