# `ztk::ios`

Makes the views of UIKit from a script: screens, lists, a navigation stack, tabs, alerts, and controls.

## Synopsis

```tcl
ztk::ios::app root ?OBJECT?
ztk::ios::alert ?OPTION VALUE ...?
ztk::ios::photos ?OPTION VALUE ...?
ztk::ios::CLASS new ?ARG ...?
$OBJECT METHOD ?ARG ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| [`ztk::ios::app`](app.md) | command | | Shows a screen, a navigation stack, or a tab screen in place of the Tk window. |
| [`ztk::ios::alert`](alert.md) | command | | Shows an alert or an action sheet, and gives its object. |
| [`ztk::ios::photos`](photos.md) | command | | Shows the photo picker, and gives copies of the picked photos and videos. |
| [`ztk::ios::NavigationStack`](navigationstack.md) | class | | A stack of screens with a navigation bar (`UINavigationController`). |
| [`ztk::ios::TabScreen`](tabscreen.md) | class | | One of its tabs at a time, with a tab bar (`UITabBarController`). |
| [`ztk::ios::Screen`](screen.md) | class | | A page with a column of views (`UIViewController`). |
| [`ztk::ios::ListScreen`](listscreen.md) | class | | A page of rows in sections (`UITableView`). |
| [`ztk::ios::TkScreen`](tkscreen.md) | class | | The Tk window of the app as a screen of a navigation stack or a tab screen. |
| [`ztk::ios::Label`](label.md) | class | | A text (`UILabel`). |
| [`ztk::ios::Image`](image.md) | class | | A Tk photo in an image view (`UIImageView`). |
| [`ztk::ios::Button`](button.md) | class | | A button (`UIButton`). |
| [`ztk::ios::Slider`](slider.md) | class | | A value in a range, which the user drags (`UISlider`). |
| [`ztk::ios::Switch`](switch.md) | class | | An on and off switch (`UISwitch`). |
| [`ztk::ios::Segmented`](segmented.md) | class | | A segmented control: one item of a few. |
| [`ztk::ios::Picker`](picker.md) | class | | A picker of one item from a list. |
| [`ztk::ios::DatePicker`](datepicker.md) | class | | A picker of a date, a time, or both (`UIDatePicker`). |
| [`ztk::ios::TextField`](textfield.md) | class | | A field of one line of text (`UITextField`). |
| [`ztk::ios::TextView`](textview.md) | class | | A text of many lines (`UITextView`). |
| [`ztk::ios::Stack`](stack.md) | class | | A row or a column of views (`UIStackView`). |
| `configure ?OPTION VALUE ...?` | method | | Sets options. With one option, gives `{OPTION DEFAULT VALUE}`. With no argument, gives that list for each option. Each object but an alert has it. |
| `cget OPTION` | method | | Gives the value of an option. For the text of a label, a text field, or a button, the title of a screen, and the state of a switch, it reads the value from UIKit. |
| `destroy` | method | | Frees the object and its view. |
| `-hidden` | boolean | 0 | Label, button, switch, text field, text view, stack: 1 hides the view. |
| `-accessibilityLabel` | text | empty | Label, button, switch, text field, text view, stack: the name that VoiceOver reads. |
| `-accessibilityHint` | text | empty | Label, button, switch, text field, text view, stack: what the view does, read by VoiceOver after the label. |

Each object is a TclOO object. A `-command` script runs at the global level with the object appended. An error in a script or in a method of a data source goes to `bgerror`.

## Return value

`new` gives the name of the new object. `configure` with values, and `destroy`, give an empty string.

## Errors

| Error | When |
|---|---|
| `unknown option "-X": must be ...` | The class has no such option. The message lists the options of the class. |
| `value for "-X" missing` | `configure` has an option with no value. |
| `expected boolean value but got "X"` | A boolean option has another value. |
| `invalid command name "ztk::ios::..."` | The program is not an app on iOS. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes |
| Android | No: [`ztk::android`](../android/README.md) |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](#test-on-a-desktop)). |

## Example

```tcl
if {[namespace exists ztk::ios]} {
    set screen [ztk::ios::Screen new -title Hello]
    $screen add label -text "A screen of iOS."
    $screen add button -text "Tap me" -command {puts tapped}
    ztk::ios::app root [ztk::ios::NavigationStack new $screen]
}
```

### Test on a desktop

`ztk --headless --fake-native ios` runs a script with fake views in place of UIKit, so a test of the native UI runs in CI with no Simulator. The namespace `ztk::ios` has each class, and the methods `invoke`, `invokeAction`, `invokeSearch`, and `invokeMove` act as a tap does:

```sh
ztk --headless --fake-native ios app-test.tcl
```

The fake views:

- keep the last value of each option, and `cget` gives it back;
- run `-command` in `invoke`, before it returns, as the `invoke` of a Tk button does, so a test needs no `update`, and turn a switch first;
- ask a list for its sections, titles, rows, and cells at `reload`, `insertRows`, and `deleteRows`, as a table does;
- give `closed` to a screen at `pop`.

They draw nothing and check no layout, so a test of the look or the size of a view needs the Simulator. `tests/fake-native.tcl` in the repository is an example. Without `--headless`, or with another name, `ztk` stops with an error.

## See also

- [iOS](../../platforms/ios/README.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
