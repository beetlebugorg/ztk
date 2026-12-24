# Widgets

ztk has the widgets below today. Each one has the commands and the options of Tk 9.1, and the default theme, Ember, gives it its look. Each card below opens the live snippet of the widget: edit its code, and the window next to it runs the code as you type. [Differences from Tk](../differences.md) lists what each widget lacks.

> [!NOTE]
> You do not need `ttk` for the look. One stylesheet styles each widget, and the classic widgets have the look of the theme. A `ttk` widget with a classic twin, such as `ttk::button`, uses the code and the CSS rules of the classic widget. It adds `-style`, `-padding`, `state`, `instate`, and `identify`. Use `ttk` for the widgets that only `ttk` has: `ttk::notebook`, `ttk::treeview`, `ttk::combobox`, `ttk::progressbar`, `ttk::separator`, and `ttk::sizegrip`. Use it also to run a script that uses it.

<!-- widget-grid -->

| Page | Widgets and commands |
|---|---|
| [Frames, labels, and buttons](basic.md) | `frame`, `label`, `button`, `labelframe`, `message`, `toplevel`, `grab`, `ztk::tooltip` |
| [Check and radio buttons](toggles.md) | `checkbutton`, `radiobutton`, `ttk::toggleswitch`, the switch and the segmented control |
| [Entry and spinbox](entry.md) | `entry`, `spinbox`, placeholders, the search field, validation, undo, `clipboard` |
| [Scale and scrollbar](range.md) | `scale`, `scrollbar`, the mouse wheel |
| [Listbox](listbox.md) | `listbox`, the sidebar style |
| [Canvas](canvas.md) | `canvas` with all item types, `image create photo` |
| [Text](text.md) | `text`, tags, marks, undo |
| [Tree](tree.md) | `ttk::treeview`, columns, the sidebar style |
| [Panes and tabs](panes.md) | `panedwindow`, `ttk::panedwindow`, `ttk::notebook` |
| [Dialogs](dialogs.md) | `tk_messageBox`, `tk_dialog`, `tk_chooseColor`, the file dialogs, `ztk::toast`, the banner style |
| [Menus](menus.md) | `menu`, `menubutton`, `ttk::menubutton`, `tk_popup`, the menu bar |
| [Terminal](terminal.md) | `ztk::terminal`, a terminal emulator on libghostty-vt, with scrollback, the shell of ztcl, and a pseudo-terminal |
| [PDF view](pdfview.md) | `ztk::pdfview`, the pages of a PDF document of `ztcl::pdf`, with the zoom, the page, and the keys of a viewer |
| [Web view](webview.md) | `ztk::webview`, the web view of the system, with calls and events between Tcl and the JavaScript of the page |
| [Themed widgets (ttk)](ttk.md) | `ttk::button`, `ttk::checkbutton`, `ttk::radiobutton`, `ttk::label`, `ttk::frame`, `ttk::labelframe`, `ttk::entry`, `ttk::separator`, `ttk::sizegrip` |
| [pack, grid, and place](geometry.md) | The three geometry managers |

`bind`, `bindtags`, `event generate`, `focus`, `wm`, `winfo`, and `tk` work as in Tk. [Styling and themes](../styling.md) and [Animation](../animation.md) cover the look and the motion.


Open the [gallery in the playground](https://beetlebug.org/ztk/play/index.html?example=gallery) to try each widget.
