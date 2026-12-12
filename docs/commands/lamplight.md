# `ztk::lamplight`

Turns on a light that follows the keyboard focus: a ring around the widget with the focus, which glides to the next widget when the focus moves.

## Synopsis

```tcl
ztk::lamplight
ztk::lamplight -option
ztk::lamplight -option value ?-option value ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-enabled` | boolean | `0` | Draws the ring. |
| `-color` | color | `""` | The color of the ring. An empty value uses the focus outline color of the widget, as its style gives it. |
| `-width` | pixels, 1 to 16 | `2` | The width of the ring. |
| `-radius` | pixels, 0 to 64 | `4` | The radius of the corners of the ring. |
| `-pad` | pixels, -16 to 32 | `2` | The space between the widget and the ring. A negative value puts the ring inside the widget. |
| `-duration` | ms, 0 to 5000 | `160` | The time of the glide from the old widget to the new one, with an ease-out curve. With `0`, the ring jumps. |

The ring is drawn over the widgets of the toplevel of the focus widget. It follows the widget when the widget moves or changes its size. The toplevel itself and a widget that is not mapped get no ring. When the focus moves to another toplevel, the ring starts there with no glide. With less motion (`ztk::animate reduce 1`, or the setting of the system), the ring jumps.

## Return value

With no argument, a list of each option and its value. With one option, its value. With pairs, an empty string.

## Errors

| Error | When |
|---|---|
| `bad option "X": must be -color, -duration, -enabled, -pad, -radius, or -width` | An unknown option. |
| `expected boolean value but got "X"` | A bad value of `-enabled`. |
| `unknown color name "X"` | A bad value of `-color`. |
| `bad width "N": must be from 1 to 16` | A number out of its range. `-radius`, `-pad`, and `-duration` give the same error with their name. |
| `wrong # args: should be "ztk::lamplight ?-option? ?value -option value ...?"` | An option with no value. |

A command with an error changes no option.

## Platforms

| Platform | Works |
|---|---|
| Windows, macOS, Linux | Yes |
| Web | Yes |
| iOS, Android | Yes: the Tk widgets of a screen |
| Headless | Yes |

## Example

```tcl
button .open -text Open
button .save -text Save
pack .open .save -side left -padx 12 -pady 12
ztk::lamplight -enabled 1 -duration 200
focus .open
puts [ztk::lamplight -duration]
```

Press Tab to move the focus: the ring glides from Open to Save.

The same call in each language:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ztk::lamplight -enabled 1 -duration 200
```

<!-- tab: Zig -->

```zig
try ui.lamplightSet(.{ .enabled = true, .duration = 200 });
```

<!-- tab: Go -->

```go
err := ztk.LamplightSet(ztk.Lamplight{Enabled: ztk.Ptr(true), Duration: ztk.Ptr(200)})
```

<!-- tab: Rust -->

```rust
ztk.lamplight_set(Lamplight { enabled: Some(true), duration: Some(200), ..Default::default() })?;
```

<!-- end tabs -->

## See also

- [`focus`](../reference/focus.tcl)
- [`ztk::animate`](animate.md)
- [Styling and themes](../styling.md)
