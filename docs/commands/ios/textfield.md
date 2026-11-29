# `ztk::ios::TextField`

Makes a field of one line of text (`UITextField`) with a rounded border.

## Synopsis

```tcl
ztk::ios::TextField new ?OPTION VALUE ...?
$screen add textfield ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Meaning |
|---|---|---|---|
| `-text` | text | empty | The text. `cget -text` gives the text that the user typed. |
| `-placeholder` | text | empty | The gray text of an empty field. |
| `-secure` | boolean | 0 | 1 hides the text, for a password. |
| `-enabled` | boolean | 1 | 0 dims the field, and it ignores taps. |
| `-command` | script | empty | Runs at the global level at Return, with the field appended. |
| `-changecommand` | script | empty | Runs at the global level at each change of the text by the user, with the field appended. |
| `invoke` | method | | Runs the action of Return. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::ios`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::ios`](README.md)). |

## Return value

`new` gives the object. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `expected boolean value but got "X"` | `-secure` or `-enabled` is no boolean. |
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
| Headless | No: the namespace does not exist. |

## Example

```tcl
set screen [ztk::ios::Screen new -title Sign-in]
$screen add textfield -placeholder Name -changecommand {apply {{f} {puts [$f cget -text]}}}
$screen add textfield -placeholder Password -secure 1
ztk::ios::app root $screen
```

## See also

- [`ztk::ios::Screen`](screen.md)
- [`ztk::ios::Stack`](stack.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
