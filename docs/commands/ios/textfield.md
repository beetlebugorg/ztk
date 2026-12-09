# `ztk::ios::TextField`

Makes a field of one line of text (`UITextField`) with a rounded border.

## Synopsis

```tcl
ztk::ios::TextField new ?OPTION VALUE ...?
$screen add textfield ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-text` | text | empty | The text. `cget -text` gives the text that the user typed. |
| `-placeholder` | text | empty | The gray text of an empty field. |
| `-secure` | boolean | 0 | 1 hides the text, for a password. |
| `-keyboard` | `text`, `number`, `decimal`, `email`, `url` | `text` | The keyboard of the field: letters, the digits 0 to 9, the digits with a decimal point, or the keyboard of an email address or of a web address. `email` and `url` turn off capitals and correction. |
| `-enabled` | boolean | 1 | 0 dims the field, and it ignores taps. |
| `-command` | script | empty | Runs at the global level at Return, with the field appended. |
| `-changecommand` | script | empty | Runs at the global level at each change of the text by the user, with the field appended. |
| `-accessory` | list | empty | The labels of a row of buttons over the soft keyboard, such as `{Next Done}`. The last button is at the right edge. An empty list shows no row. |
| `-accessorycommand` | script | empty | Runs at the global level at a tap on a button of the row, with the field and the label appended. |
| `invoke` | method | | Runs the action of Return. `-command` runs before `invoke` returns, as with the `invoke` of a Tk button, and its error comes out of `invoke`. |
| `focus` | method | | Gives the keyboard focus to the field, and the keyboard opens. |
| `blur` | method | | Takes the keyboard focus from the field, and the keyboard closes. |
| `tapAccessory INDEX` | method | | Runs `-accessorycommand` for the button `INDEX` of the row, as a tap does. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::ios`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::ios`](README.md)). |

## Return value

`new` gives the object. `invoke`, `focus`, `blur`, and `tapAccessory` give an empty string.

## Errors

| Error | When |
|---|---|
| `expected boolean value but got "X"` | `-secure` or `-enabled` is no boolean. |
| `bad keyboard "X": must be decimal, email, number, text, or url` | `-keyboard` has another value. |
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
| Android | No: [`ztk::android::TextField`](../android/textfield.md) |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::ios::Screen new -title Sign-in]
$screen add textfield -placeholder Name -changecommand {apply {{f} {puts [$f cget -text]}}}
$screen add textfield -placeholder Password -secure 1
ztk::ios::app root $screen
```

## See also

- [`ztk::ios::TextView`](textview.md)
- [`ztk::ios::Screen`](screen.md)
- [`ztk::ios::Stack`](stack.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
