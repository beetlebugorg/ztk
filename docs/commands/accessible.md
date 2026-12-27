# `ztk::accessible`

Sets what a screen reader says about a widget: its name, its description, and its role, and makes it a live region, whose new text the screen reader says.

## Synopsis

```tcl
ztk::accessible PATHNAME ?-name TEXT? ?-description TEXT? ?-role ROLE? ?-live off|polite|assertive?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `PATHNAME` | widget path | | The widget. |
| `-name` | text | the text of the widget | The name that a screen reader says. Give it to a widget with no text, such as a button with only an icon. An empty text gives the text of the widget again. A widget with no text, such as an entry or a scale with no `-label`, takes the text of the label to its left on its row, or of the label above it, in the same parent. |
| `-description` | text | empty | More words about the widget, such as what a click does or its state. The screen reader says them after the name and the role. |
| `-role` | text | the role of the class | The role that a screen reader says, such as `button` or `label`. The role `status` makes a polite live region, and `alert` an assertive one. An empty text gives the role of the class again. With the role `button`, `check box`, or `radio button`, a press of the screen reader on a widget with no `invoke`, such as a frame, sends it a click: `<Enter>`, `<ButtonPress-1>`, and `<ButtonRelease-1>` in its middle. |
| `-live` | `off`, `polite`, or `assertive` | from the role | Makes the widget a live region, or stops it. |

With no option, the command gives a dict of `-name`, `-description`, `-role`, and `-live`. `-role` is the role of the class when none was set, and `-live` is the politeness that the role gives when `-live` was not set.

### Live regions

A live region is a widget whose text changes with no move of the focus, such as a status line. When its text changes, ztk gives the new text to the screen reader at the next frame, and the focus stays where it is. A polite text waits until the screen reader ends what it says; an assertive text stops it. The text that the widget shows when it becomes a live region is not said, and an empty text is not said. Each other text is said, so do not make a live region of a clock.

```tcl
label .status -text ""
pack .status
ztk::accessible .status -role status
.status configure -text "Milk is already on the list."   ;# the screen reader says it
```

[`ztk::announce`](announce.md) says a text with no widget, and with no argument it gives the texts said.

### The command of Tk 9.1

`tk accessible` of Tk 9.1 also works, so a script for Tk 9.1 runs unchanged. Both commands set the same texts.

| Subcommand | Description |
|---|---|
| `tk accessible set_acc_KEY PATHNAME VALUE` | Sets a text. KEY is `name`, `description`, `role`, `value`, `state`, `action`, or `help`. The name, the description, and the role go to the screen reader. On the web, the value and the help go there too. `set_acc_role PATHNAME status` makes a live region, as `-role status`. |
| `tk accessible get_acc_KEY PATHNAME` | Gives a text. |
| `tk accessible add_acc_object PATHNAME` | Checks the path. ztk adds each widget to the tree of the screen reader itself. |
| `tk accessible emit_focus_change PATHNAME` | Checks the path. ztk tells the screen reader about each change itself. |
| `tk accessible emit_selection_change PATHNAME` | Checks the path. ztk tells the screen reader about each change itself. |
| `tk accessible check_screenreader` | 1 when the backend gives the tree to a screen reader, else 0. |

### Menus

A menu that ztk draws needs no `ztk::accessible`. The menu bar, a posted menu, and each line of them are in the tree of the screen reader: the label is the name of a line, and the accelerator is its description. The screen reader follows the active line, and its press on a line does what a click does. A second press on the open entry of the menu bar closes its menu, and a press on an entry of the bar with no menu runs its command.

## Return value

An empty string, or the dict with no option.

## Errors

| Error | When |
|---|---|
| `bad window path name "W"` | No widget has the name. |
| `bad option "X": must be -name, -description, -role, or -live` | Another option. |
| `bad politeness "X": must be off, polite, or assertive` | Another value of `-live`. The command sets no option. |

## Platforms

All platforms. On a backend with no screen reader, the texts stay set, and `tk accessible check_screenreader` gives 0.

| Platform | A live region |
|---|---|
| Linux, on Wayland and on X11 | The role `status bar` or `alert` of AT-SPI, the attributes `live` and `container-live`, and the event `Announcement` of AT-SPI 2.46, which Orca reads. |
| Windows | The property `LiveSetting` of UI Automation, and a notification event (`UiaRaiseNotificationEvent`, Windows 10 1709 and later). |
| macOS | An announcement of NSAccessibility (`NSAccessibilityAnnouncementRequestedNotification`) for VoiceOver, with the priority medium or high. |
| iOS | An announcement of UIAccessibility for VoiceOver; a polite text waits in its queue. |
| The web | The role `status` or `alert` in the [tree of the page](../web.md#screen-readers), and a region of the page with `aria-live` that gets each text. |
| Android, headless | No screen reader. The role and the politeness show in `ztk::accessible`, and the texts in `ztk::announce`. |

## Example

```tcl
button .fav -text ★ -command toggle
ztk::accessible .fav -name Favorite -description "Marks the item"
label .status -text ""
ztk::accessible .status -role status
pack .fav .status
.status configure -text "Added to the favorites."
```

The same in each language:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
button .fav -text ★ -command toggle
ztk::accessible .fav -name Favorite -description "Marks the item"
label .status -text ""
ztk::accessible .status -role status
pack .fav .status
.status configure -text "Added to the favorites."
```

<!-- tab: Zig -->

```zig
const fav = try ztk.Button.create(&ui, ui.root(), .{
    .text = "★",
    .a11y = .{ .name = "Favorite", .description = "Marks the item" },
});
const status = try ztk.Label.create(&ui, ui.root(), .{ .text = "" });
try status.widget.accessibleName(.{ .role = "status" });
try fav.widget.pack(.{});
try status.widget.pack(.{});
try status.widget.configure(.{ .text = "Added to the favorites." });
```

<!-- tab: Go -->

```go
fav, _ := ztk.NewButton(ztk.Root(), ztk.ButtonOptions{Text: ztk.Ptr("★")})
fav.AccessibleName(ztk.Accessible{Name: ztk.Ptr("Favorite"), Description: ztk.Ptr("Marks the item")})
status, _ := ztk.NewLabel(ztk.Root(), ztk.LabelOptions{Text: ztk.Ptr("")})
status.AccessibleName(ztk.Accessible{Role: ztk.Ptr("status")})
fav.Pack(ztk.Pack{})
status.Pack(ztk.Pack{})
status.Set(ztk.LabelOptions{Text: ztk.Ptr("Added to the favorites.")})
```

<!-- tab: Rust -->

```rust
let fav = ztk.button(&ztk.root(), ButtonOptions { text: Some("★".into()), ..Default::default() })?;
fav.w.accessible_name(Accessible { name: Some("Favorite".into()), description: Some("Marks the item".into()), ..Default::default() })?;
let status = ztk.label(&ztk.root(), LabelOptions { text: Some("".into()), ..Default::default() })?;
status.w.accessible_name(Accessible { role: Some("status".into()), ..Default::default() })?;
fav.w.pack(Pack::default())?;
status.w.pack(Pack::default())?;
status.set(LabelOptions { text: Some("Added to the favorites.".into()), ..Default::default() })?;
```

<!-- end tabs -->

## See also

- [`ztk::announce`](announce.md)
- [The Zig API](../zig-api.md)
