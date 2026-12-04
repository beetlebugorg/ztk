# `ztk::android::TextView`

Makes a text of many lines that the user edits (`EditText`), which grows with its text.

| Light | Dark |
|---|---|
| ![A screen Block of Android with the text view Water the plums before the heat of the day, the label Level 0 over it, and the soft keyboard with the buttons Outdent, Indent, and Done over it](../../site/shots/android-native-note-light.png) | ![The same screen in the dark mode of Android](../../site/shots/android-native-note-dark.png) |

The pictures show [`examples/android-note.tcl`](../../../examples/android-note.tcl), the edit of one block of an outline.

## Synopsis

```tcl
ztk::android::TextView new ?OPTION VALUE ...?
$screen add textview ?OPTION VALUE ...?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-text` | text | empty | The text. `cget -text` gives the text that the user typed. |
| `-font` | text style | `body` | The text style, as for a [label](label.md). |
| `-editable` | boolean | 1 | 0 shows the text with no keyboard and no cursor. |
| `-changecommand` | script | empty | Runs at the global level at each change of the text, with the text view appended. |
| `-accessory` | list | empty | The labels of a row of buttons over the soft keyboard, such as `{Outdent Indent Done}`, at the right edge. An empty list shows no row. |
| `-accessorycommand` | script | empty | Runs at the global level at a tap on a button of the row, with the text view and the label appended. The keyboard stays open. |
| `focus` | method | | Gives the keyboard focus to the text view, and the keyboard opens. |
| `blur` | method | | Takes the keyboard focus from the text view, and the keyboard closes. |
| `tapAccessory INDEX` | method | | Runs `-accessorycommand` for the button `INDEX` of the row, as a tap does. |
| `-hidden`, `-accessibilityLabel`, `-accessibilityHint` | option | | As for each view ([`ztk::android`](README.md)). |
| `configure`, `cget`, `destroy` | method | | As for each object ([`ztk::android`](README.md)). |

The text view has no scrolling of its own: the column of its screen scrolls. Return starts a new line.

Android has no row of buttons over the keyboard for a view, so ztk shows the row under the views of the window while the text view has the focus. The window grows smaller for the keyboard, so the row is just over it. The row goes when the focus goes.

## Return value

`new` gives the object. `focus`, `blur`, and `tapAccessory` give an empty string.

## Errors

| Error | When |
|---|---|
| `bad font "X": must be ...` | `-font` names no text style. |
| `expected boolean value but got "X"` | `-editable` is no boolean. |
| `unknown option "-X": must be ...` | Another option. |

## Platforms

| Platform | Works |
|---|---|
| Windows | No |
| macOS | No |
| Linux, Wayland | No |
| Linux, X11 | No |
| Web | No |
| iOS | Yes, as `ztk::ios::TextView`. |
| Android | Yes |
| Headless | With `--fake-native android`: fake views for a test ([Test on a desktop](README.md#test-on-a-desktop)). |

## Example

```tcl
set screen [ztk::android::Screen new -title Note]
set view [$screen add textview -text "A note" -accessory {Indent Done} \
    -accessorycommand {apply {{view label} {if {$label eq "Done"} {$view blur}}}}]
ztk::android::app root [ztk::android::NavigationStack new $screen]
$view focus
```

## See also

- [`ztk::android::TextField`](textfield.md)
- [`ztk::android::Screen`](screen.md)
- [`ztk::ios::TextView`](../ios/textview.md)
- [Android features: native views of Android](../../platforms/android/features.md#native-views-of-android)
