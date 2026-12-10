# `ztk::ios::Slider`

Makes a slider (`UISlider`): a value in a range, which the user drags.

## Synopsis

```tcl
ztk::ios::Slider new ?OPTION VALUE ...?
$stack add slider ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-from` | number | 0 | The value at the left end. |
| `-to` | number | 1 | The value at the right end. |
| `-value` | number | 0 | The value. A value outside the range becomes the nearest end, as in UIKit. `cget -value` gives the value after the drags of the user. `-from` and `-to` go first in a call, so `-value` uses the new range. |
| `-enabled` | boolean | 1 | 0 dims the slider, and it ignores touches. |
| `-command` | script | empty | Runs at the global level with the value appended: on each change of a drag, and one time more at the end of the drag. |
| `invoke VALUE` | method | | Sets the value and runs `-command`, as a drag does. `-command` runs before `invoke` returns, and its error comes out of `invoke`. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::ios`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::ios`](README.md)). |

UIKit keeps the value as a 32-bit float, so `cget -value` on a phone can give `0.6000000238418579` for `0.6`. Round the value for a display.

## Return value

`new` gives the object. `invoke` gives an empty string.

## Errors

| Error | When |
|---|---|
| `expected floating-point number but got "X"` | `-from`, `-to`, `-value`, or the value of `invoke` is no number. |
| `expected boolean value but got "X"` | `-enabled` is no boolean. |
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
| Android | No |
| Headless | With `--fake-native ios`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::ios::Screen new -title Groove]
set row [$screen add stack -axis horizontal -spacing 12]
$row add label -text Swing
$row add slider -from 0.5 -to 0.75 -value 0.5 \
    -command {apply {{v} {puts [format %.2f $v]}}}
ztk::ios::app root $screen
```

## See also

- [`ztk::ios::Switch`](switch.md)
- [`ztk::ios::Stack`](stack.md)
- [iOS features: native views of UIKit](../../platforms/ios/features.md#native-views-of-uikit)
