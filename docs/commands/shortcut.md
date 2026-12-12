# `ztk::shortcut`

Keeps one table of the keyboard shortcuts of an app: the keys of each action in a portable form, the bindings, and the text of a menu accelerator and of a tooltip.

## Synopsis

```tcl
ztk::shortcut add ACTION KEYS ?-command SCRIPT? ?-label TEXT?
ztk::shortcut command ACTION ?SCRIPT?
ztk::shortcut remove ACTION
ztk::shortcut bind WINDOW
ztk::shortcut invoke ACTION
ztk::shortcut accelerator ACTION
ztk::shortcut tip ACTION
ztk::shortcut sequence ACTION
ztk::shortcut list ?ACTION?
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `add ACTION KEYS` | subcommand | | Puts the action in the table with its keys. An `add` of an action that the table has takes the place of the old one. |
| `-command SCRIPT` | script | none | The script of the action. It runs at the global level for a key and for `invoke`. |
| `-label TEXT` | text | the action | The name of the action in a tip and in `list`, such as `Undo`. |
| `command ACTION ?SCRIPT?` | subcommand | | Gives the command of the action, or sets it. An empty script removes it. |
| `remove ACTION` | subcommand | | Removes the action and its bindings. |
| `bind WINDOW` | subcommand | | Binds the keys of each action on the window, and of each action that a later `add` puts in the table. A toplevel covers its children, through the toplevel in their binding tags. |
| `invoke ACTION` | subcommand | | Runs the command of the action. |
| `accelerator ACTION` | subcommand | | Gives the text of the first key of the action for the `-accelerator` of a menu entry. |
| `tip ACTION` | subcommand | | Gives the label and the accelerator, such as `Undo (Ctrl+Z)`, for a tooltip. |
| `sequence ACTION` | subcommand | | Gives the sequences of `bind` of the keys of the action on this platform. |
| `list ?ACTION?` | subcommand | | Gives the action, the keys, and the label of each action, or of one action. |
| `KEYS` | list | | One or more keys. A key is modifiers and one key name joined with `+`: `Primary+Z`, `Shift+Primary+Z`, `Alt+F4`, `Delete`, `V`. The modifiers are `Primary`, `Control`, `Alt`, `Shift`, and `Command`; `Ctrl`, `Option`, and `Cmd` are other names. The key is a key symbol of Tk, such as `Z`, `F1`, `Delete`, `BackSpace`, `Left`, or `plus`, or one printable character, such as `=` or `+`. |

`Primary` is Command on macOS and iOS and Control elsewhere. The table takes macOS from the target, from `tk windowingsystem` aqua, or from the look of macOS (`ztk --look macos`). `Alt` is Option on macOS. A key with `Command` is a key of macOS only: the other platforms skip it, so an action can have `{Command+Q Primary+Q}`.

A key of a letter binds two sequences: the key, and the key with Caps Lock, which gives the other case in Tk. `Shift+Primary+Z` binds `<Control-Shift-Z>` and `<Control-Shift-Lock-z>`.

A key does not run its action when the focus is in a text input (`entry`, `ttk::entry`, `text`, `spinbox`, `ttk::spinbox`, `ttk::combobox`) and the input uses the key: a key with no Control, Alt, or Command, except F1 to F35, and the editing keys `Primary+A`, `C`, `V`, `X`, `Y`, `Z`, and `Shift+Primary+Z`. A key that runs its action stops the other bindings of the key, as `break` does.

The accelerator on Windows and Linux has the modifiers in the order Ctrl, Alt, Shift, then the key: `Ctrl+Shift+Z`, `Alt+F4`, `Del`, `Backspace`, `Enter`, `Esc`, `Space`, `PgUp`. On macOS it has the symbols of macOS in the order ⌃⌥⇧⌘, then the key: `⇧⌘Z`, `⌘⌫`, `⌦`, `↩`, `⎋`, `⇥`, `←`. The native menus of macOS read these symbols as the key equivalent of the entry.

## Return value

`accelerator`, `tip`, and `sequence` give text; `sequence` gives a list. `accelerator` of an action with no key on this platform gives an empty string, and `tip` then gives the label. `list` gives a list of `{ACTION KEYS LABEL}`, in the order of `add`, or one such list for `list ACTION`. `command` with no script and `invoke` give the command and its result. The other subcommands give an empty string.

## Errors

| Error | When |
|---|---|
| `key "KEY" is already the shortcut of "ACTION"` | `add` of a key that another action has on this platform. `Control+Z` and `Primary+Z` are the same key on Windows and Linux. |
| `bad modifier "X" in "KEY": must be Primary, Control, Alt, Shift, or Command` | An unknown modifier. |
| `bad key "X" in "KEY"` | An unknown key name, or no key after the last `+`. |
| `bad option "X": must be -command or -label` | An unknown option of `add`. |
| `action "ACTION" doesn't exist` | An action that the table does not have. |
| `bad window path name "WINDOW"` | `bind` of a window that does not exist. |
| `bad option "X": must be accelerator, add, bind, invoke, list, remove, sequence, or tip` | An unknown subcommand. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes. `Primary` is Control. |
| macOS | Yes. `Primary` is Command, `Alt` is Option, and the accelerators are symbols. |
| Linux, X11 and Wayland | Yes. `Primary` is Control. |
| Web | Yes. `Primary` is Control, or Command with the look of macOS. |
| iOS | Yes, with a hardware keyboard. `Primary` is Command. |
| Android | Yes, with a hardware keyboard. `Primary` is Control. |
| Headless | Yes. |

## Example

```tcl
proc edit {what} { puts $what }
ztk::shortcut add undo Primary+Z -command {edit Undo} -label Undo
ztk::shortcut add redo {Shift+Primary+Z Primary+Y} -command {edit Redo} -label Redo
puts [ztk::shortcut accelerator redo]
puts [ztk::shortcut tip undo]
puts [ztk::shortcut sequence undo]
ztk::shortcut invoke redo
```

### A menu from the table

The menu takes its labels and accelerators from the table, and one `bind` makes the keys work in the whole window. On macOS the same script shows ⌘Z and ⇧⌘Z.

![A window with the menu bar Edit, a button Undo, and the line Press a key, and below them the menu of Edit: Undo with Ctrl+Z, Redo with Ctrl+Shift+Z, and Delete with Del](../site/shots/widget-shortcut-light.png)

<!-- widget: shortcut; needs: ztk::shortcut; shot: update; tk_popup .mb.edit [expr {[winfo rootx .] + 8}] [expr {[winfo rooty .] + 120}]; update -->
```tcl
proc edit {what} { .status configure -text $what }
ztk::shortcut add undo Primary+Z -command {edit Undo} -label Undo
ztk::shortcut add redo {Shift+Primary+Z Primary+Y} -command {edit Redo} -label Redo
ztk::shortcut add delete Delete -command {edit Delete} -label Delete

menu .mb
menu .mb.edit -tearoff 0
.mb add cascade -label Edit -menu .mb.edit
foreach a {undo redo delete} {
    .mb.edit add command -label [lindex [ztk::shortcut list $a] 2] \
        -accelerator [ztk::shortcut accelerator $a] -command [list ztk::shortcut invoke $a]
}
. configure -menu .mb

ttk::button .undo -text Undo -command {ztk::shortcut invoke undo}
ztk::tooltip .undo [ztk::shortcut tip undo]
ttk::label .status -text "Press a key"
pack .undo .status -padx 12 -pady 12
ztk::shortcut bind .
```

### In Zig, Go, and Rust

The same table, with a button that shows the tip.

<!-- tabs -->

<!-- tab: Tcl -->

```tcl
ztk::shortcut add undo Primary+Z -label Undo
ztk::shortcut command undo {.status configure -text Undo}
ttk::button .undo -text Undo
ztk::tooltip .undo [ztk::shortcut tip undo]
pack .undo -padx 12 -pady 12
ttk::label .status -text "Press a key"
pack .status -padx 12 -pady 12
ztk::shortcut bind .
```

<!-- tab: Zig -->

```zig
const std = @import("std");
const ztk = @import("ztk");

const App = struct {
    status: ztk.TtkLabel = undefined,
    fn undo(a: *App, _: ztk.Press) void {
        a.status.set(.{ .text = "Undo" }) catch {};
    }
};

pub fn main(init: std.process.Init) !void {
    var ui: ztk.Ui = undefined;
    try ui.init(init.gpa, .{ .io = init.io, .environ_map = init.environ_map });
    defer ui.deinit();
    var app: App = .{};
    try ui.shortcutAdd(.{ .action = "undo", .keys = "Primary+Z", .label = "Undo" });
    try ui.shortcutCommand("undo", .from(&app, App.undo));
    const b = try ztk.TtkButton.create(&ui, ui.root(), .{ .text = "Undo" });
    try b.widget.tooltip(try ui.shortcutTip("undo"));
    try b.pack(.{ .padx = 12, .pady = 12 });
    app.status = try ztk.TtkLabel.create(&ui, ui.root(), .{ .text = "Press a key" });
    try app.status.pack(.{ .padx = 12, .pady = 12 });
    try ui.root().shortcutBind();
    try ui.run();
}
```

<!-- tab: Go -->

```go
package main

import ztk "github.com/beetlebugorg/ztk/bindings/go"

func main() {
	if err := ztk.Init(ztk.Options{}); err != nil {
		panic(err)
	}
	defer ztk.Close()
	ztk.ShortcutAdd("undo", "Primary+Z", ztk.Shortcut{Label: ztk.Ptr("Undo")})
	b, _ := ztk.NewTtkButton(ztk.Root(), ztk.TtkButtonOptions{Text: ztk.Ptr("Undo")})
	tip, _ := ztk.ShortcutTip("undo")
	b.Tooltip(tip)
	b.Pack(ztk.Pack{Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	status, _ := ztk.NewTtkLabel(ztk.Root(), ztk.TtkLabelOptions{Text: ztk.Ptr("Press a key")})
	status.Pack(ztk.Pack{Padx: ztk.Ptr(12), Pady: ztk.Ptr(12)})
	ztk.ShortcutCommand("undo", func(ztk.Widget) { status.Set(ztk.TtkLabelOptions{Text: ztk.Ptr("Undo")}) })
	ztk.Root().ShortcutBind()
	ztk.Run()
}
```

<!-- tab: Rust -->

```rust
use ztk::*;

fn main() -> Result<()> {
    let ztk = Ztk::new(Options::default())?;
    ztk.shortcut_add("undo", "Primary+Z", Shortcut { label: Some("Undo".into()), ..Default::default() })?;
    let b = ztk.ttk_button(&ztk.root(), TtkButtonOptions { text: Some("Undo".into()), ..Default::default() })?;
    b.w.tooltip(&ztk.shortcut_tip("undo")?)?;
    b.w.pack(Pack { padx: Some(12), pady: Some(12), ..Default::default() })?;
    let status = ztk.ttk_label(&ztk.root(), TtkLabelOptions { text: Some("Press a key".into()), ..Default::default() })?;
    status.w.pack(Pack { padx: Some(12), pady: Some(12), ..Default::default() })?;
    let s = status.clone();
    ztk.shortcut_command("undo", Box::new(move |_| { let _ = s.set(TtkLabelOptions { text: Some("Undo".into()), ..Default::default() }); }))?;
    ztk.root().shortcut_bind()?;
    ztk.run();
    Ok(())
}
```

<!-- end tabs -->

## See also

- [`ztk::hotkey`](hotkey.md): a global shortcut, which works when another app has the focus.
- [`ztk::tooltip`](tooltip.md)
- [`bind`](https://www.tcl-lang.org/man/tcl8.6/TkCmd/bind.htm) and the `-accelerator` of a menu entry
