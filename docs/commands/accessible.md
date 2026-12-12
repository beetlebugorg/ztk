# `ztk::accessible`

Sets what a screen reader says about a widget: its name and its description.

## Synopsis

```tcl
ztk::accessible PATHNAME ?-name TEXT? ?-description TEXT?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | widget path | | The widget. |
| `-name` | text | the text of the widget | The name that a screen reader says. Give it to a widget with no text, such as a button with only an icon. An empty text gives the text of the widget again. A widget with no text, such as an entry or a scale with no `-label`, takes the text of the label to its left on its row, or of the label above it, in the same parent. |
| `-description` | text | empty | More words about the widget, such as what a click does. |

With no option, the command gives a dict of `-name` and `-description`.

### The command of Tk 9.1

`tk accessible` of Tk 9.1 also works, so a script for Tk 9.1 runs unchanged. Both commands set the same texts.

| Subcommand | Description |
|---|---|
| `tk accessible set_acc_KEY PATHNAME VALUE` | Sets a text. KEY is `name`, `description`, `role`, `value`, `state`, `action`, or `help`. The name and the role go to the screen reader. |
| `tk accessible get_acc_KEY PATHNAME` | Gives a text. |
| `tk accessible add_acc_object PATHNAME` | Checks the path. ztk adds each widget to the tree of the screen reader itself. |
| `tk accessible emit_focus_change PATHNAME` | Checks the path. ztk tells the screen reader about each change itself. |
| `tk accessible emit_selection_change PATHNAME` | Checks the path. ztk tells the screen reader about each change itself. |
| `tk accessible check_screenreader` | 1 when the backend gives the tree to a screen reader, else 0. |

## Return value

An empty string, or the dict with no option.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `bad option "X": must be -name or -description` | Another option. |

## Platforms

All platforms. On a backend with no screen reader, the texts stay set, and `tk accessible check_screenreader` gives 0.

## Example

```tcl
button .fav -text ★ -command toggle
ztk::accessible .fav -name Favorite -description "Marks the item"
```

The same in Zig:

```zig
const fav = try ztk.Label.create(&ui, ui.root(), .{
    .text = "★",
    .a11y = .{ .name = "Favorite", .description = "Marks the item" },
});
```

## See also

- [The Zig API](../zig-api.md)
