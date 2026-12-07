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
| `-name` | text | the text of the widget | The name that a screen reader says. Give it to a widget with no text, such as a button with only an icon. An empty text gives the text of the widget again. |
| `-description` | text | empty | More words about the widget, such as what a click does. |

With no option, the command gives a dict of `-name` and `-description`.

## Return value

An empty string, or the dict with no option.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `bad option "X": must be -name or -description` | Another option. |

## Example

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
button .fav -text ★ -command toggle
ztk::accessible .fav -name Favorite -description "Marks the item"
```

<!-- tab: Zig -->

```zig
const fav = try ui.label(ui.root(), .{
    .text = "★",
    .a11y = .{ .name = "Favorite", .description = "Marks the item" },
});
```

<!-- end tabs -->

## See also

- [The Zig API](../zig-api.md)
