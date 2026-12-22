# The widget changes of Tk 9.0 and 9.1

ztk#336: this page lists the changes of Tk 9.0 and 9.1 that a script can see in the widgets, with the state of each in ztk.

## Sources and method

- The release notes of Tk 9.0.0 to 9.0.3 and of Tk 9.1.0 (`changes.md`) name the features. The TIP numbers on this page come from those notes. The TIP pages were not read for this draft, because the network of the session did not allow core.tcl-lang.org.
- Scripts ran in `wish8.6` 8.6.16, in `wish9.1` 9.1.0, both under `xvfb-run`, and in `ztk --headless` with `--tcl 9.1` and `--tcl 8.6`. The ztk build was a Debug build near ed478d810 (2026-12-22). The source of Tk was not read.
- No `wish` 9.0 was available. The table does not say which of the two releases made a change, except where the release notes name it.
- An event came from `event generate`. A check with a real pointer, on Windows, or on macOS was not done.

The states:

| State | Meaning |
|---|---|
| yes | The checked calls gave the result of `wish9.1`. |
| part | The change is in ztk, and a difference is in the row. |
| no | The change is not in ztk. |
| not run | No check ran for this draft. |

## All widgets

| Change | ztk | Difference or note |
|---|---|---|
| An index accepts `end-1` and `1+2` (entry, listbox, menu, canvas text, `ttk::combobox current`) | yes | |
| The same in `ttk::notebook` | part | `index end-1` gives the tab before the last tab. Tk 9.1 gives the last tab. |
| `-underline` is an index (`end-1`), and its default is empty | part | A menu entry, a canvas text item, and a notebook tab still have the default -1. `-underline -1` on a `label` or a `button` stays -1. Tk 9.1 gives an empty string. |
| A negative screen distance is an error for `-width`, `-borderwidth`, and `-highlightthickness` (TIP 698) | yes | |
| A screen distance that is too large is an error | no | `frame .f -width 99999999999` passes. |
| `cget` keeps the unit of a distance (`2m`) | part | `ttk::frame -width`, `ttk::scale -length`, and `ttk::progressbar -length` and `-wraplength` give pixels. Tk 8.6 keeps the unit of the first two. |
| The buttons 8 and 9 in `bind` | yes | |
| The event `<TouchpadScroll>` | part | It has no effect on `ttk::scrollbar` and `scrollbar`. |
| `<MouseWheel>` in place of the buttons 4 and 5 on X11 | part | `listbox` still scrolls on `<Button-5>`. |
| `bind` with a character past U+FFFF | yes | |
| The keysym form `U1F600` | no | The error is `unknown keysym "U1F600"`. |

## Classic widgets

| Change | ztk | Difference or note |
|---|---|---|
| `frame`, `toplevel`: `-backgroundimage` (`-bgimg`) and `-tile` | yes | |
| `label`: `-textangle` (TIP 751) | yes | |
| `entry`, `spinbox`: `-placeholder` and `-placeholderforeground` | yes | |
| `entry`: the mouse wheel scrolls the text (TIP 736) | no | `<MouseWheel>` has no effect. |
| `entry`, `spinbox`, `text`: `-locale` (TIP 687) | part | The option and `text locale` are there. `tk::TextNextWord` gives the end of the word, and Tk 9.1 gives the start of the next word. |
| `listbox`: `-inactiveselectbackground` and `-inactiveselectforeground` (TIP 747) | yes | |
| `menu`: `id`, and an ID in `add` and `insert` | yes | |
| `menu`: `-tearoff` is 0 by default, and `-activerelief` | yes | |
| `menu index` gives an empty string in place of `none` | yes | |
| `scrollbar set` with four numbers is an error | yes | |
| `canvas`: `rotate`, `image`, and arc `-height` | part | The three work. The message of a bad subcommand does not list `image` and `rotate`. |
| `canvas`: a polygon has no fill and a black outline by default | no | The polygon has the fill `black` and the outline `black`. |
| Right-to-left text on X11 and Windows | part | See [Differences from Tk](../differences.md). It was not compared with `wish` here. |

## Ttk widgets

| Change | ztk | Difference or note |
|---|---|---|
| `ttk::toggleswitch` (TIP 727) | part | The options and subcommands are there. ztk has its own look. |
| The subcommand `style` of each widget | part | It works. The message of a bad subcommand does not list it. |
| `ttk::label`: `-textangle` (TIP 751) | yes | |
| `ttk::button` and the other buttons: `-justify` | yes | The option only. |
| `ttk::entry`, `ttk::combobox`, `ttk::spinbox`: `-placeholder`, `-placeholderforeground`, and `-locale` | yes | The options only. |
| `ttk::entry`: the mouse wheel scrolls the text (TIP 736) | no | `<MouseWheel>` has no effect. |
| `ttk::progressbar`: `-text`, `-font`, `-foreground`, `-anchor`, `-justify`, and `-wraplength` | yes | The options only. |
| `ttk::notebook`: the mouse wheel selects a tab | no | `<MouseWheel>` has no effect. |
| The states `first`, `last`, `open`, and `leaf` (TIP 719) | no | The error is `Invalid state name first`. |
| `ttk::style theme styles` | yes | The list has other names, because the themes differ. |
| The style `Wide.TSpinbox` (TIP 739) | no | `ttk::style layout` gives the layout of `TSpinbox`. |
| The layout `CheckTreeview.Item` | no | The error is `Layout CheckTreeview.Item not found`. |

### ttk::treeview (TIP 740 and Tk 9.0)

| Change | ztk | Difference or note |
|---|---|---|
| `after`, `before`, `cellfocus`, `cellselection`, `collapse`, `current`, `depth`, `detached`, `expand`, `haschildren`, `hide`, `identifier`, `range`, `search`, `size`, `sort`, `unhide`, `visible` | part | `cellselection set {i1 a}` passes. Tk 9.1 gives an error, because the argument is a list of cells. |
| `id ITEM INDEX` | no | The error is `ambiguous command "id"`. |
| `tag cell` and `tag delete` | yes | |
| `-selecttype`, `-striped`, `-titlecolumns`, `-titleitems`, `-rowheight`, `-headingheight` | yes | |
| Item `-height`, `-hidden`, and `-imageanchor`, column `-separator`, tag `-stripedbackground` and `-padding` | yes | |
| Home, End, and Control-space | yes | |
| Page Up and Page Down move the focus and the selection | no | They scroll the view only, as in Tk 8.6. |
| Control-slash selects each item, and Control-backslash clears the selection | no | The keys have no effect. |
| `+` and `*` open the item with the focus | no | The keys have no effect. |

## Images

| Change | ztk | Difference or note |
|---|---|---|
| The photo format `svg`, with `-scaletoheight` and `-dpi` | yes | |
| Photo `-metadata` | part | The PNG reader gives `DPI`. It does not give `aspect`. |
| `get -withalpha` and `transparency -alpha` | yes | |
| `data -format {default -colorformat argb}` and `list` | yes | |

## Commands of Tk

| Change | ztk | Difference or note |
|---|---|---|
| `tk attribtable` (TIP 729) | yes | |
| `tk systray` and `tk sysnotify` | part | They show nothing (ztk#1065). |
| `tk print` | no | |
| `tk fileicon` (TIP 743) | no | |
| `wm iconbadge` | part | The call passes. The badge was not checked (ztk#1065). |
| Screen reader support (TIP 733) | part | `tk accessible set_acc_role` works in ztk. `wish9.1` of this check has no `tk accessible`, so the results were not compared. |
| `winfo isdark` and `wm attributes -appearance` | yes | On Linux only. TIP 750 names Windows and macOS. |

## Other differences that are not a change of Tk 9

- `<MouseWheel>` does not change the value of `ttk::combobox` and `ttk::spinbox`. It does in `wish8.6` and `wish9.1`.
- `ttk::toggleswitch`, `-textangle`, `-placeholder`, `canvas rotate`, `canvas image`, and several options of `ttk::treeview` also work with `--tcl 8.6`. Tk 8.6 does not have them.

## Not checked

- The dialogs, the look, and the scaling of the widgets.
- The default bindings that this page does not name.
- The changes for Windows and macOS only: the theme `xpnative`, the option `-xpstyle`, the `send` command on macOS, and the `Info.plist` access (TIP 725).
- The zoom of the Tk console with the mouse wheel (TIP 742).
