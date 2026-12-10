# The style of the native API

The native API is the API that api-gen writes from `src/api/` (`zig build bindings`): the calls of `src/api/calls.zig`, the kinds of `src/api/widgets/` with their options and their native calls (`c_calls`), and the C, Go, and Rust bindings of [zig-api.md](zig-api.md). This page is its one scheme of names, verbs, arguments, values, errors, and handles. `tools/api-gen/style.zig` checks the rules that a program can check, and `zig build bindings` fails on a break (see [The check](#the-check)).

The interfaces of the wasm demos (`src/library/wasm/tk.wit`, `native.wit`) are written by hand in WIT, with names in kebab case. They keep their own form; a new function there uses the verbs of this page.

## Names

A call has a name in lower snake case, in ASCII: `GROUP_VERB` or `GROUP_VERB_OBJECT`, such as `font_create`, `treeview_set_focus`, `wm_set_title`. A call of one word is the name of its command, such as `pack`, `bind`, or `bell`.

The group is the first word of the name:

- **A command of Tk or ztk:** the command with no namespace and no `tk_`, in snake case: `wm`, `winfo`, `font`, `image`, `style` (`ztk::style`), `game` (`ztk::game`), `message_box` (`tk_messageBox`). `ttk::style` is `ttk_style`, apart from `style`.
- **A method of a widget** (a head that starts with `$w`): the kind of the widget, such as `entry`, `canvas`, `treeview`, `panedwindow`. A method that a family of kinds shares has the base kind of the family: `entry` for an entry, a `ttk::entry`, a combobox, and a spinbox. A method of each widget, such as `state` and `identify` of the ttk widgets, has `widget`.
- **A kind:** `KIND_create`, `KIND_set`, `KIND_get_OPTION`, and the native calls `KIND_VERB`, such as `notebook_select`. A ttk widget with a classic widget of the same name is `ttk_KIND`. `KIND_set` sets the options, so the value of a widget has its own name: `entry_set_text`, `scale_set_value`, `scrollbar_set_view`.

## Verbs

| Verb | Meaning | Examples |
|---|---|---|
| `get`, `get_X` | Reads a value that the API can also set. | `clock_get`, `treeview_get_focus`, `KIND_get_OPTION` |
| `set`, `set_X` | Writes a value, or the options of a part (a column, an item, a pane). | `clock_set`, `wm_set_title`, `grid_set_column`, `canvas_set_item` |
| a noun | Reads a fact that the API does not set. | `winfo_width`, `image_height`, `platform_os`, `notebook_tabs` |
| `create`, `delete` | Makes and frees a named object of the app: a font, an image, a picture, a tray icon. | `font_create`, `image_delete`, `tray_delete` |
| `add`, `remove` | Puts a member into a set of the app or of a widget, and moves it out. | `class_add`, `hotkey_remove`, `style_add` |
| `insert`, `delete` | Puts an item at an index of a widget, and removes items. | `entry_insert`, `treeview_delete` |
| `forget` | Takes a widget out of a manager or a container, and keeps it. | `pack_forget`, `panedwindow_forget` |
| `clear` | Empties a set. | `clipboard_clear`, `recent_clear` |
| `cancel` | Stops a pending job by its id. | `after_cancel`, `animate_cancel` |
| `names` | The names of the named objects of a group. | `image_names`, `tray_names`, `class_names` |
| `start`, `stop`, `pause`, `resume` | A process in time. | `progressbar_start`, `game_pause` |
| a verb of Tk | An action of a widget: `invoke`, `flash`, `select`, `toggle`, `see`, `move`, `raise`. | `button_invoke`, `treeview_see` |

- `destroy` is for widgets only.
- No call has `configure` or `cget` in its name: those are `set_X` and `get_X`.
- A state with two values is one setter with a boolean, `debug_set_sources(on)`, and no pair `_on`, `_off`.
- When the API both reads and writes a value, the reader is `get_X` and the writer `set_X`. A writer is always `set_X`, also before its reader exists.

## Arguments

The arguments are in this order:

1. The target: the widget, or the app (`ui` in C, the `UI` or `Ui` value in Go and Rust).
2. The index of the target, when the call has one (`grid_set_column`: the column).
3. The positional words, in the order of the Tk command (`bind`: the sequence, then the command).
4. The options struct of the pairs, last, with a default for each field.

A call has one value for each argument: a command of Tk with a list of names is one call for each name, as `class_add`.

## Values

- **A closed set of words is an enum:** the scheme (`light`, `dark`, `auto`), the state of a toplevel, the window system, the os and the form of the platform. The text of an enum is the Tk word. An enum value of C is `ZTK_ENUM_CASE`.
- **A list is a list:** a call that gives a Tcl list gives `[]string` in Go, `Vec<String>` in Rust, and an array with its count in C; numbers give `[]float64`, `Vec<f64>`, and `double`.
- **A count or an index is an int**, a fraction or a value of a scale a float, a yes or no a boolean.
- A text that ztk reads, such as a CSS sheet or a script, stays a string.

## Errors

- C: each call gives `ZTK_OK` or a `ZTK_ERR_*` code, and `ztk_last_error(ui)` gives the name of the last error. A value comes back through the last pointer arguments.
- Go: the last result is an `error`.
- Rust: each call gives a `Result`.
- Zig: an error union. The errors of a kind are in its `Error` set, and each language gets their names from it.

## Handles

- A widget is a handle (`ztk_widget`, a `uint64_t`; `Widget` in Go and Rust). 0 is no widget. A handle of a destroyed widget gives `ZTK_ERR_DESTROYED`.
- A typed handle (`Button`, `Notebook`) wraps one `Widget`. A method of a kind is on its typed handle; a method of each widget is on `Widget`.
- A named object of the app (a font, an image, a picture, a tray icon, a timer) is its name or id as a string. `create` gives it, and `delete` or `cancel` frees it.

## Case

The name of a call is one snake case name, and each language spells it in its own case, with no other change:

| Language | Form | `treeview_get_focus` | `entry_xview` |
|---|---|---|---|
| C | `ztk_` and the name | `ztk_treeview_get_focus` | `ztk_entry_xview` |
| Go | each part with a capital | `TreeviewGetFocus` | `EntryXview` |
| Rust | the name | `treeview_get_focus` | `entry_xview` |

A Go getter keeps `Get`, so the three languages read the same. A word of Tk such as `xview` or `rootx` stays one word.

## The renames of 1.0.0-beta.15

These calls have new names. Each old name stays for one release in `.old` of the `Spec` of the call: api-gen writes a function of the old name in each language that calls the new one, marked deprecated (`ZTK_DEPRECATED` in C, `Deprecated:` in Go, `#[deprecated]` in Rust), and libztk exports the C symbol of the old name too.

| Now | Name | Rule |
|---|---|---|
| `tk_appname`, `tk_scaling` | `tk_get_appname`, `tk_get_scaling` | a value with a setter |
| `style_theme`, `style_scheme`, `style_cursors` | `style_get_theme`, `style_get_scheme`, `style_get_cursors` | a value with a setter |
| `taskbar_progress`, `taskbar_badge` | `taskbar_get_progress`, `taskbar_get_badge` | a value with a setter |
| `combobox_current` | `combobox_get_current` | a value with a setter |
| `treeview_focus`, `treeview_item`, `treeview_column`, `treeview_heading` | `treeview_get_focus`, `treeview_get_item`, `treeview_get_column`, `treeview_get_heading` | a value with a setter |
| `treeview_selection`, `treeview_select` | `treeview_get_selection`, `treeview_set_selection` | a value with a setter |
| `pane_add`, `pane_forget`, `pane_list` | `panedwindow_add`, `panedwindow_forget`, `panedwindow_panes` | the group of a method is its kind |
| `pane_insert`, `pane_options`, `pane_sashpos`, `pane_set_sashpos` | `ttk_panedwindow_insert`, `ttk_panedwindow_get_pane`, `ttk_panedwindow_get_sashpos`, `ttk_panedwindow_set_sashpos` | the kind (these are of the ttk panedwindow only), and a value with a setter |
| `field_set_text` | `entry_set_text` | the base kind (`entry_set` sets the options of an entry) |
| `ttk_state`, `ttk_states`, `ttk_instate`, `identify` | `widget_set_state`, `widget_get_state`, `widget_instate`, `widget_identify` | a method of each widget |
| `entry_icursor`, `entry_select_clear` | `entry_set_cursor`, `entry_clear_selection` | a setter; the verb before its object |
| `notebook_tab` | `notebook_get_tab` | a value with a setter (`notebook_set_tab`) |
| `wm_title`, `wm_geometry`, `wm_state` | `wm_set_title`, `wm_set_geometry`, `wm_get_state` | a writer is `set_X` |
| `grid_columnconfigure`, `grid_rowconfigure` | `grid_set_column`, `grid_set_row` | no `configure` |
| `canvas_itemconfigure`, `canvas_itemcget` | `canvas_set_item`, `canvas_get_item` | no `configure`, no `cget` |
| `font_configure`, `tray_configure` | `font_set`, `tray_set` | no `configure` |
| `tray_destroy` | `tray_delete` | `destroy` is for widgets |
| `classes`, `widget_tree` | `class_names`, `tree` | the group of `ztk::class`, `ztk::tree` |
| `game_axis_value`, `game_seed` | `game_get_axis`, `game_set_seed` | a value with a setter |
| `canvas_focus` | `canvas_get_focus` | a value with a setter |
| `ttk_style_configure` | `ttk_style_set` | no `configure` |
| `text_image_cget`, `text_window_cget` | `text_get_image`, `text_get_window` | no `cget` |
| `listbox_itemconfigure`, `listbox_itemcget` | `listbox_set_item`, `listbox_get_item` | no `configure`, no `cget` |
| `menu_entryconfigure`, `menu_entrycget` | `menu_set_entry`, `menu_get_entry` | no `configure`, no `cget` |
| `panedwindow_paneconfigure`, `panedwindow_panecget` | `panedwindow_set_pane`, `panedwindow_get_pane` | no `configure`, no `cget` |
| `canvas_icursor`, `canvas_select_clear` | `canvas_set_cursor`, `canvas_clear_selection` | the names of the entry |
| `listbox_curselection`, `listbox_selection_set` | `listbox_get_selection`, `listbox_set_selection` | the names of the treeview |

The setters of the window manager, of the geometry managers, and of `tk caret` came after 1.0.0-beta.14 with no `set_`, such as `wm_minsize` and `grid_propagate`. They have the names of rule 3 now, such as `wm_set_minsize`, `wm_set_protocol`, `grid_set_propagate`, and `tk_set_caret`, with no old names: no release had them.

`text_mark_gravity`, also after 1.0.0-beta.14, is `text_get_mark_gravity`, beside a new `text_set_mark_gravity`. The native calls of the notebook have the `get_` names too: `notebook_selected`, `notebook_tab_text`, and `notebook_tab_state` are `notebook_get_selected`, `notebook_get_tab_text`, and `notebook_get_tab_state` (`GetSelected` in Go, `get_selected` in Rust). An entry of `c_calls` of a kind can give a C name after its Zig function and the old C name, and api-gen writes the old name as it does for `.old`. The Zig functions of `Notebook` keep their names.

The Zig methods of `Ui` and `Widget` take the new names in camel case (`wmSetTitle`), and each old method stays as a `pub const` of the new one for one release. The ops of `ztk_batch` take the new names too (`ZTK_OP_ENTRY_SET_CURSOR`), with the old ones as deprecated aliases in C and Rust.

Left for later PRs, because each needs more than a new name:

- **The `text_*` calls on a listbox or a menu, and `listbox_activate` on a menu.** `widget_*`: a method of kinds of no one family.

Not names, for later PRs:

- **Lists as text.** `class_names`, `notebook_tabs`, `panedwindow_panes`, `treeview_children`, `treeview_get_selection`, `bindtags_get`, `font_families`, `image_names`, `image_get_pixel`, `hotkey_names`, `tray_names`, `draw_names`, `debug_marks`, `entry_bbox`, `treeview_bbox`, `scale_coords`, `scrollbar_get`, and the `xview` and `yview` calls give one string with a Tcl list. They become lists when api-gen has a list result.
- **Words as text.** `style_set_scheme`, `wm_get_state`, `tk_windowingsystem`, `platform_os`, and `platform_form` take or give a string of a closed set, and so do the search of the canvas (`withtag`, `above`, `below`), the part of a treeview, the kind of a menu entry, the state of a tab, `wm_set_focusmodel`, `wm_set_positionfrom`, `wm_set_sizefrom`, `grid_set_anchor`, the kind of `win_backdrop`, the axis of a native stack, the mode of `mac_tabbing`, and the style and the fit of a native view. They become enums.
- **Field names.** The field of a Tk option has the name of the option: `tagname` is `tag`, `newpath` is `path`, `kinds` (the types of tkdnd) is `types`. The native label has no `align` yet.
- **Setters with no getter.** Many `wm_set_*` calls have no `wm_get_*`, and some calls of `winfo` and `tk` with an optional value have one form only. Each setter gets its getter.
- **Forms of api-gen.** It has no callback field of a call (`-command`), and no field of more than one word or of no value: the photo calls `image_put`, `image_copy`, `image_data`, `image_write`, and `image_read` have no `-to`, `-from`, `-zoom`, `-subsample`, `-shrink`, or `-grayscale`. A result is text, an int, a float, or a boolean, and no call gives bytes: `image_data` with a format of bytes, such as png, gives them changed, so the docs of `image_data` name `image_write` for these formats.
- **Two calls for one command.** `calls.zig` has `notebook_get_tab` (`$w tab`, all the options as text) beside the native `notebook_get_tab_text` and `notebook_get_tab_state`. The native calls stay; the text call goes when the native ones cover each option.

## The check

`tools/api-gen/style.zig` runs in `zig build bindings` over each call of `calls.zig` and each native call of a kind, and fails with a line for each break:

1. **Case.** A name is lower snake case: `[a-z][a-z0-9]*(_[a-z0-9]+)*`.
2. **Group.** A method of a widget starts with a kind or `widget`. A call of a command starts with the group of its command.
3. **Get and set.** When `G_set_X` exists, `G_X` does not: the reader is `G_get_X`. The same for `G_select` and `G_selected`.
4. **Verbs.** No `configure` or `cget` in a name, no `destroy` in the name of a call that frees no widget, and no pair `G_X_on`, `G_X_off`.

A break that the check finds goes in `known` of `style.zig` until a PR fixes it, so the check passes; the list is empty today. A name of `known` that the check no longer finds fails it too, so the list shrinks with each rename. The old names of a renamed call are in `.old` of its `Spec`, and the check skips them. A call that another call with a new form replaces, such as `debug_sources_on` and `debug_sources_off` beside `debug_set_sources(on)`, has `.deprecated` with the name of the new call: it stays for one release, marked deprecated in each language as an old name is, and the check skips it. Some rows of the table of renames needed a reader: the check has no way to know that `wm_title` sets a value.

The docs job of CI also runs `tools/api-gen/coverage.tcl -max N`: the pages of the command reference with no native call. N is the count of today (9), and a PR that covers a page lowers it.
