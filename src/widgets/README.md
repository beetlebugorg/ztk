# The classic widgets

This folder has the widgets that Tk has had from the start: labels, buttons, entries, listboxes, menus, scrollbars, and the `text` widget. Each one is a table of options and a few functions: how large it wants to be, how it draws itself, and what its subcommands do. The themed widgets in [../ttk/](../ttk) reuse most of this code.

## How a widget works

Follow a button.

```tcl
button .b -text Save -command save
pack .b
```

1. [button.zig](button.zig) has a constant `class`, a `widget.Class`. It names the option table (`specs`) and the functions of the widget. `register` adds the command `button` to the interpreter.
2. The command calls `widget.make` in [../widget.zig](../widget.zig), which makes a node in the tree and applies the options. [../options.zig](../options.zig) does `configure` and `cget` from the table. After a change it calls the `configured` function of the class, which for a button is the one of the label.
3. The layout calls `measure`, and the frame calls `paint`. A button uses both from [label.zig](label.zig), because it is a label that you can press.
4. The behavior is in class bindings, as in Tk. `register` binds `<Button-1>` on the tag `Button` to `::ztk::priv::button down %W`, and `cmdButton` handles it. The release calls `invoke`, which runs the `-command`.

Colors, borders, and padding do not come from here. They come from the style sheet, and an option of the script wins over it.

## Where to look

| To change | Open |
|---|---|
| Text, image, and size of a label or a button | `label.zig` |
| Check buttons, radio buttons, and switches | `check.zig` |
| Editing in an entry, and its validation | `entry.zig`. `spinbox.zig` adds the two arrows. |
| What a menu contains, and `entryconfigure` | `menu.zig` |
| How ztk draws a menu, and its popup windows | `menudraw.zig`, `menupop.zig` |
| Panes and sashes of both paned windows | `paned.zig` |
| The right-click menu of text | `textmenu.zig` |
| The user's own key bindings on macOS | `keydict.zig` |

The `text` widget has one file for each job:

| Job | File |
|---|---|
| Options, subcommands, insert, and delete | `text.zig` |
| Keys, mouse, caret, and input methods | `textbind.zig` |
| Scrolling, line heights, and paint | `textview.zig` |
| Wrapping, tabs, and margins of one line | `textlayout.zig` |
| Tags and their bindings | `texttag.zig` |
| Embedded windows and images | `textembed.zig` |
| `search` and `dump` | `textsearch.zig` |
| `sync` and `<<WidgetViewSync>>` | `textsync.zig` |

The stored text is in [../text_widget/](../text_widget). `textdebug.zig` and `testobj.zig` are for the test files of Tk.

## What to watch out for

- **A callback can destroy the widget.** The `-command`, a binding, and a variable trace are scripts of the user. After one runs, check `w.alive()` before you use `w`. Wrap the code in `app.enter()` and `defer app.leave()`, so that the memory stays valid. Copy the text of a script before you run it, as `invoke` in `button.zig` does.
- **Run a callback at the global level,** and put the frame and the namespace of the interpreter back after it, also on an error.
- **Tell the frame what changed.** `w.invalidate` has a flag for the style, the measure, the layout, and the paint. A missing flag leaves an old picture. A paint that reads the time or another widget needs `record = false` or a `paint_key` in its class, because the picture of an unchanged widget is reused.
- **Remove traces and timers in `teardown`.** A class with a `-variable` or `-textvariable` also needs `retrace`, because a compact of the interpreter drops the traces.
- **Error messages are the messages of `wish`.** The tests compare the text. Check a new message with a real `wish`.
- **The order of `specs` is visible.** `configure` with no arguments lists the options in that order.
- **Add no import of `../ttk/`.** The themed widgets are above this layer. `entry.zig`, `menubutton.zig`, `paned.zig`, and `scrollbar.zig` break the rule today.

## Test it

```sh
zig build test -Dtest-filter="button:"     # or entry:, listbox:, menu:, scale:, ...
zig build test -Dtest-filter=textw         # the text widget
tclsh tools/tksuite.tcl button.test        # the test file of Tk
```

The tests are in [../tests/](../tests), in files with the name of the widget. The text widget has `textw.zig`. The file `text.zig` there tests fonts.

## Add a widget

Start from [badge.zig](badge.zig), the smallest one. Register it in [../cmds.zig](../cmds.zig), give it a look in `../themes/modern.css`, and add its form in [../api/](../api). [AGENTS.md](../../AGENTS.md) lists the docs that go with it.

## Read more

- [All widgets](https://beetlebug.org/ztk/widgets/) and [Differences from Tk](https://beetlebug.org/ztk/differences/): the user pages.
- [docs/dev/widget-recording.md](../../docs/dev/widget-recording.md): when the paint of a widget is reused.
- [docs/dev/menus.md](../../docs/dev/menus.md): native and drawn menus.
