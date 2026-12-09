# `ztk::android`

Makes the views of the Android framework from a script: screens, lists, a navigation stack, tabs, alerts, and controls.

The classes, options, and methods are those of `ztk::ios` in the namespace `ztk::android`. Each object is a TclOO object. A `-command` script runs at the global level with the object appended, and an error in it goes to `bgerror`.

## Synopsis

```tcl
ztk::android::app root ?OBJECT?
ztk::android::alert ?OPTION VALUE ...?
ztk::android::CLASS new ?ARG ...?
$OBJECT METHOD ?ARG ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| [`ztk::android::app`](app.md) | command | | Shows a screen, a navigation stack, or a tab screen over the Tk window. |
| [`ztk::android::alert`](alert.md) | command | | Shows an alert or a list of choices (`AlertDialog`), and gives its object. |
| [`ztk::android::photos`](photos.md) | command | | Shows the photo picker of the system, and gives the copies of the picked items to a script. |
| [`ztk::android::NavigationStack`](navigationstack.md) | class | | A stack of screens with a `Toolbar` and a back arrow. |
| [`ztk::android::Screen`](screen.md) | class | | A page with a column of views (`ScrollView` and `LinearLayout`). |
| [`ztk::android::ListScreen`](listscreen.md) | class | | A page of rows in sections (`ListView`). |
| [`ztk::android::TabScreen`](tabscreen.md) | class | | Tabs with a tab bar at the bottom. |
| [`ztk::android::Label`](label.md) | class | | A text (`TextView`). |
| [`ztk::android::Image`](image.md) | class | | A Tk photo in an image view (`ImageView`). |
| [`ztk::android::Button`](button.md) | class | | A button (`Button`). |
| [`ztk::android::Switch`](switch.md) | class | | An on and off switch (`Switch`). |
| [`ztk::android::Segmented`](segmented.md) | class | | A segmented control: one item of a few. |
| [`ztk::android::Picker`](picker.md) | class | | A picker of one item from a list. |
| [`ztk::android::DatePicker`](datepicker.md) | class | | A picker of a date, a time, or both (`DatePicker`, `TimePicker`). |
| [`ztk::android::TextField`](textfield.md) | class | | A field of one line of text (`EditText`). |
| [`ztk::android::TextView`](textview.md) | class | | A text of many lines (`EditText`). |
| [`ztk::android::Stack`](stack.md) | class | | A row or a column of views (`LinearLayout`). |
| `configure ?OPTION VALUE ...?` | method | | Sets options. With one option, gives `{OPTION DEFAULT VALUE}`. With no argument, gives that list for each option. |
| `cget OPTION` | method | | Gives the value of an option. For the text of a text field and the state of a switch, it gives the value on the screen. |
| `destroy` | method | | Frees the object and its view. A screen frees the controls of its `add` calls, and a navigation stack frees its screens. |
| `-hidden` | boolean | 0 | Label, button, switch, text field, text view, stack: 1 hides the view, and its column or row closes the gap. |
| `-accessibilityLabel` | text | empty | Label, button, switch, text field, text view, stack: the name that TalkBack reads: the content description of the view. |
| `-accessibilityHint` | text | empty | Label, button, switch, text field, text view, stack: Android has no hint for a view: the option keeps its value and has no effect. |

## Return value

`new` gives the name of the new object. `configure` with values, and `destroy`, give an empty string.

## Errors

| Error | When |
|---|---|
| `unknown option "-X": must be ...` | The class has no such option. The message lists the options. |
| `value for "-X" missing` | `configure` has an option with no value. |
| `expected boolean value but got "X"` | A boolean option has another value. |
| `bad kind "tkscreen": must be ...` | `ztk::android::TkScreen`: the class exists, and the backend of Android has no Tk screen. |
| `invalid command name "ztk::android::..."` | The program is not an app on Android. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | No: [`ztk::ios`](../ios/README.md) |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](#test-on-a-desktop)). |

## Example

```tcl
if {[namespace exists ztk::android]} {
    set screen [ztk::android::Screen new -title Hello]
    $screen add label -text "A screen of Android."
    $screen add button -text "Tap me" -command {puts tapped}
    ztk::android::app root [ztk::android::NavigationStack new $screen]
}
```

### Test on a desktop

`ztk --headless --fake-native android` runs a script with fake views in place of the views of Android, so a test of the native UI runs in CI with no emulator. The namespace `ztk::android` has each class, and the methods `invoke`, `invokeAction`, `invokeSearch`, and `invokeMove` act as a tap does:

```sh
ztk --headless --fake-native android app-test.tcl
```

The fake views:

- keep the last value of each option, and `cget` gives it back;
- run `-command` in `invoke`, before it returns, as the `invoke` of a Tk button does, so a test needs no `update`, and turn a switch first;
- ask a list for its sections, titles, rows, and cells at `reload`, `insertRows`, and `deleteRows`, as a table does;
- give `closed` to a screen at `pop`.

They draw nothing and check no layout, so a test of the look or the size of a view needs the emulator. `tests/fake-native.tcl` in the repository is an example. Without `--headless`, or with another name, `ztk` stops with an error.

## See also

- [`ztk::ios`](../ios/README.md)
- [Android](../../platforms/android/README.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
