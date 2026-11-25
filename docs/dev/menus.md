# Menus on each platform

This page is the design of the menus of task 12. The user decided on 2026-11-25 that each platform shows its own kind of menu. The core keeps the Tk menu model on each platform. Each backend shows the menus in one of two ways.

## The split

The core has the model of Tk:

- the `menu` widget with its entries, its options, and its subcommands;
- `menubutton`, `ttk::menubutton`, `tk_popup`, and the `-menu` option of a toplevel;
- `invoke`, the variables of the check and radio entries, `-postcommand`, and `<<MenuSelect>>`;
- the class bindings and the keys of the menus.

A backend shows the menus:

| Platform | Menu bar | Popup and cascade |
|---|---|---|
| macOS | The system menu bar (`NSMenu`) | `NSMenu` popup |
| Windows | The menu bar of the window (`HMENU`) | `TrackPopupMenuEx` |
| Linux (Wayland, X11) | Drawn by the core in the window, as Tk does on X11 | A popup surface that the core draws (`xdg_popup` on Wayland) |
| Web | Drawn by the core in the page canvas | A canvas in a layer above the page canvas |
| Headless | Drawn, or native for a test | Drawn into a popup window, or native for a test |

## The native menus

A backend with native menus sets `Platform.native_menus` and has the menu functions of the table in `src/platform/platform.zig`:

1. `menuSet` defines a menu or replaces each entry of it. The core gives each `menu` widget a `MenuId`. It calls `menuSet` for a menu before the menu is in a bar, in a cascade, or posted, and again after a change. The tearoff entry of Tk is not in the list. The core maps the Tk index to the index in the list.
2. `menuEntrySet` changes one entry and keeps the count, for example the indicator of a check entry after a write of its variable.
3. `menuDrop` removes a menu after the core removed it from each bar and cascade.
4. `setMenuBar` sets the bar of a window. The cascades of the menu are the menus of the bar. On macOS the system bar shows the bar of the key window.
5. `postMenu` shows a popup at a point of the window in logical pixels. When the entry index is 0 or more, that entry goes at the point, as `post x y index` does in Tk. A backend with a modal menu loop returns after the menu closes and queues the events of the menu.
6. `unpostMenu` closes a posted menu and its cascades.

The strings of a `MenuEntry` are valid only during the call. The backend copies what it keeps.

The backend answers with the `menu` event. Its `entry` is an index into the list of the last `menuSet` of that menu, or -1. Its actions are:

- `invoke`: the user chose the entry. The core runs the entry as `invoke` does: it sets the variable, then runs `-command`.
- `active`: the highlighted entry changed. The core sends `<<MenuSelect>>` to the menu widget, with the entry as the active entry.
- `opening`: a menu opens from a bar or a cascade. The core runs `-postcommand` and calls `menuSet` when the entries changed. A backend can show the menu before the new entries arrive.
- `closed`: the menu closed.

In Tk, `-accelerator` only shows text, and a binding of the script handles the key. So a backend shows the accelerator text and gives the key to the core as a `key` event. It does not invoke the entry from the key.

## The drawn menus

A backend without native menus gets the menus that the core draws. The bar is a row at the top of the window, as Tk on X11 has it. A popup and a cascade each go in a popup surface when the backend sets `Platform.popups`: `createWindow` with `WindowOptions.popup` gives a window next to an anchor rectangle of its parent window. The popup can extend past the edges of the parent. The backend flips or slides it when the screen has no room on the side that the core asked for. The backend sends `close` for the popup window when the system dismissed it. A backend without popups gets the menu drawn inside the parent window.

A drawn menu opens with a fade and a short slide from its anchor, as the list of a combobox does.

## The PRs

1. This page, the interface in `src/platform/platform.zig`, the `menu` event, and the record of the calls in the headless backend. The core ignores the `menu` event until PR 2.
2. The menu model, the drawn menus in popup windows of the headless backend, and the native path against the record of the headless backend.
3. The popup surfaces of the Wayland backend and the popup layer of the web backend.

The macOS and Windows backends fill the native functions in their own PRs.
