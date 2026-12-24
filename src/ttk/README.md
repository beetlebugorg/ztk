# The themed widgets

This folder has the `ttk::` widgets and the command `ttk::style`. The simple ones, such as `ttk::button`, are a thin layer over the classic widgets in [../widgets/](../widgets). The tree, the notebook, the combobox, and the progress bar have code of their own.

## How it works

In ztk, a `ttk` style is CSS. Follow this script:

```tcl
ttk::style configure Accent.TButton -background red
ttk::button .b -text Go -style Accent.TButton
```

1. `command` in [style.zig](style.zig) stores the setting in the current theme.
2. `rebuild` writes all settings of the theme and its parents as one style sheet. `Accent.TButton` becomes the selector `TButton.Accent`, and `-background` becomes `background-color`. A `ttk::style map` becomes rules with `:state()`.
3. The sheet goes to the style engine ([../style.zig](../style.zig)), above the theme and below the sheets of the app.
4. `ttk::button` is a class in [widgets.zig](widgets.zig). `derive` makes it from the class of the classic button with the option list of `ttk`. The classic code measures and draws it, with the colors from the sheet.

## Where to look

| To change | Open |
|---|---|
| The options of a simple widget: button, label, frame, entry, check, radio | `widgets.zig` |
| `ttk::style` | `style.zig`. `layoutsize.zig` has the layouts of a script. |
| Scale, scrollbar, spinbox, and progress bar | `range.zig` |
| Tabs | `notebook.zig` |
| The drop-down list of a combobox | `combobox.zig`. The text part is in `../widgets/entry.zig`. |
| The switch of Tk 9.1 | `toggleswitch.zig` |
| `ttk::panedwindow`, `ttk::menubutton` | `../widgets/paned.zig`, `../widgets/menubutton.zig` |

The treeview has several files:

| Job | File |
|---|---|
| Items, columns, paint, and the subcommands of Tk 8.6 | `treeview.zig` |
| Subcommands that Tk 9.1 adds to the tree | `treeview_tree.zig` |
| Selection of items and cells | `treeview_sel.zig` |
| Keys and clicks of Tk 9.1 | `treeview_nav.zig` |
| `search` and `sort` | `treeview_find.zig` |
| Tags of cells | `treeview_tag.zig` |

## What to watch out for

- **A fix often belongs in the classic widget.** `ttk::entry` and `entry` run the same code. Test both.
- **Hidden options are there on purpose.** `options.withHidden` adds the options of the classic class, because the shared code reads them. A script cannot see them.
- **Tk 8.6 and Tk 9.1 differ.** A spec has `default9` and `tk9` for the values of 9.1, and `it.tcl9()` is true when the interpreter follows Tcl 9. Treeview tries the 9.1 subcommands first in that mode.
- **The look is in the sheets.** Change a color or a space in [../themes/](../themes). The paint code reads them from the computed style.
- **Only one combobox list is open at a time,** and it has the grab. The script of an event can close it or destroy the widget. The rules for callbacks in [../widgets/README.md](../widgets/README.md) apply here too.
- **`<<NotebookTabChanged>>` comes later.** The notebook sends it from an idle call, after the script that changed the tab.

## Test it

```sh
zig build test -Dtest-filter=ttk           # styles and the simple widgets
zig build test -Dtest-filter="treeview:"
zig build test -Dtest-filter="notebook:"
```

The tests are in `ttk.zig`, `ttk2.zig`, `treeview.zig`, and `notebook.zig` of [../tests/](../tests).

## Read more

- [Themed widgets](https://beetlebug.org/ztk/widgets/ttk/) and [Tree](https://beetlebug.org/ztk/widgets/tree/): the user pages.
- [Stylesheet reference](https://beetlebug.org/ztk/stylesheet/): the order of the rules, and how `ttk::style` fits in.
