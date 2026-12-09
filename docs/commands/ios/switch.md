# `ztk::ios::Switch`

Makes an on and off switch (`UISwitch`).

## Synopsis

```tcl
ztk::ios::Switch new ?OPTION VALUE ...?
$stack add switch ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-on` | boolean | 0 | The state. `cget -on` gives the state after the taps of the user. |
| `-enabled` | boolean | 1 | 0 dims the switch, and it ignores taps. |
| `-command` | script | empty | Runs at the global level after the user changes the state, with the switch appended. |
| `invoke` | method | | Changes the state and runs `-command`, as a tap does. `-command` runs before `invoke` returns, as with the `invoke` of a Tk button, and its error comes out of `invoke`. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::ios`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::ios`](README.md)). |

## Return value

`new` gives the object. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `expected boolean value but got "X"` | `-on` or `-enabled` is no boolean. |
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
| Android | No: [`ztk::android::Switch`](../android/switch.md) |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::ios::Screen new -title Settings]
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text "Wi-Fi"
$row add switch -on 1 -command {apply {{sw} {puts [$sw cget -on]}}}
ztk::ios::app root $screen
```

## See also

- [`ztk::ios::Screen`](screen.md)
- [`ztk::ios::Stack`](stack.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
