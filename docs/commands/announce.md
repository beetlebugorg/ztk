# `ztk::announce`

Gives a text to the screen reader, with no widget and with the focus where it is.

## Synopsis

```tcl
ztk::announce ?TEXT? ?-politeness polite|assertive?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `TEXT` | text | | The text that the screen reader says. An empty text says nothing. |
| `-politeness` | `polite` or `assertive` | `polite` | A polite text waits until the screen reader ends what it says. An assertive text stops it, for an error that needs the person now. |

With no argument, the command gives the last 32 texts said, of `ztk::announce` and of the live regions of [`ztk::accessible`](accessible.md), the oldest first, as a list of the politeness and the text of each one. A script or a test reads there what a screen reader heard, on each backend and headless.

## Return value

An empty string, or the list of the texts said with no argument.

## Errors

| Error | When |
|---|---|
| `wrong # args: should be "ztk::announce ?text? ?-politeness polite|assertive?"` | Another count of arguments. |
| `bad option "X": must be -politeness` | Another option. |
| `bad politeness "X": must be polite or assertive` | Another politeness. |

## Platforms

The text goes to the screen reader of the window that has the focus, else of the main window.

| Platform | How |
|---|---|
| Linux, on Wayland and on X11 | The event `Announcement` of AT-SPI 2.46, which Orca reads, with the politeness 1 or 2. |
| Windows | A notification event of UI Automation (`UiaRaiseNotificationEvent`, Windows 10 1709 and later). An assertive text is important. |
| macOS | An announcement of NSAccessibility for VoiceOver, with the priority medium or high. |
| iOS | An announcement of UIAccessibility for VoiceOver; a polite text waits in its queue. |
| The web | A region of the page with `aria-live` `polite` or `assertive`. |
| Android, headless | No screen reader. The text goes only to the list of `ztk::announce`. |

The output of a script does not change on any backend.

## Example

```tcl
button .add -text Add -command {
    ztk::announce "Milk is already on the list."
}
pack .add
.add invoke
ztk::announce
```

The same in each language:

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
button .add -text Add -command {
    ztk::announce "Milk is already on the list."
}
pack .add
.add invoke
ztk::announce
```

<!-- tab: Zig -->

```zig
const List = struct {
    fn add(ui_: *ztk.Ui, _: ztk.Press) void {
        ui_.announce(.{ .text = "Milk is already on the list." }) catch {};
    }
};
const add = try ztk.Button.create(&ui, ui.root(), .{ .text = "Add", .command = .from(&ui, List.add) });
try add.pack(.{});
try add.widget.invoke();
```

<!-- tab: Go -->

```go
add, _ := ztk.NewButton(ztk.Root(), ztk.ButtonOptions{
	Text:    ztk.Ptr("Add"),
	Command: func(ztk.Widget) { ztk.NewAnnounce("Milk is already on the list.", ztk.Announce{}) },
})
add.Pack(ztk.Pack{})
add.Invoke()
```

<!-- tab: Rust -->

```rust
let z = ztk.clone();
let add = ztk.button(&ztk.root(), ButtonOptions {
    text: Some("Add".into()),
    command: Some(Box::new(move |_| { let _ = z.announce("Milk is already on the list.", Announce::default()); })),
    ..Default::default()
})?;
add.w.pack(Pack::default())?;
add.w.invoke()?;
```

<!-- end tabs -->

## See also

- [`ztk::accessible`](accessible.md): a live region, whose new text the screen reader says.
- [The Zig API](../zig-api.md)
