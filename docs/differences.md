# Differences from Tk

ztk follows the widgets of Tk 8.6.16, with some commands of Tk 8.7 and 9. A script that runs in `wish` 8.6 runs in ztk when it uses the widgets and the commands that ztk has, also on Tcl 9.1 when the script has no difference of the language (below). This page lists what a script can see that differs, what is in progress, and what ztk leaves out on purpose. It was checked against ztk `main` on 2026-11-27. The full list, with each option and each test, is [the limits file](dev/stage2-limits.md). [Compatibility](compatibility.md) gives the results of the Tk test suite: each area and each file.

## Tcl and Tk releases

The `ztk` program, a program of `ztk bundle`, and the web build run a script on Tcl 9.1 by default, as the `ztcl` runner does, and report Tk 9.1.0 (`tk_version` 9.1, `package require Tk` 9.1.0, also as the package `tk`). Run a script of Tcl and Tk 8.6 with `ztk --tcl 8.6`, `ZTCL_TCL=8.6`, or `ztk bundle --tcl 8.6`: it then reports Tcl 8.6 and Tk 8.6.16. A bundled app keeps the release of its build. libztk, the drop-in libtk8.6, stays at 8.6.

The release changes the language: an integer with a leading zero is decimal, a bad byte in an encoding is an error, and the other changes of [Tcl 9.1 and Tcl 8.6](https://github.com/beetlebugorg/ztcl/blob/main/docs/tcl91.md). The widgets of ztk are the same in both releases. Of the widget changes of Tk 9.0 and 9.1, ztk has `ttk::toggleswitch` with its own look ([ttk::toggleswitch](widgets/toggles.md#ttktoggleswitch)) and the option `-textangle` of `label` and `ttk::label`, which turns the text, each in both releases. The screen reader support of Tk 9.1 is not in ztk yet. Right-to-left text follows the bidirectional algorithm: the shaper orders Hebrew and Arabic, a paragraph of a text widget whose first strong letter runs from right to left goes to the right edge when no tag sets `-justify`, and the caret, the selection, `bbox`, and the arrow keys follow the letters on the screen. The text widget has the ztk option `-direction` (`auto`, `ltr`, or `rtl`) for the direction of its paragraphs ([#1036](https://github.com/beetlebugorg/ztk/issues/1036)).

## Platforms

Each platform has a native backend of its own, with no toolkit library between ztk and the system.

| Platform | Window and renderer | What the system gives a script | Reference |
|---|---|---|---|
| Linux, Wayland | The Wayland client of ztk, Vulkan into dma-bufs or the CPU renderer | The clipboard, drops and drags, tray icons, file dialogs through the portal, full screen, window icons, less motion | [Linux](platforms/linux/README.md) |
| Linux, X11 | The X11 client of ztk with the CPU renderer, for a desktop with no Wayland compositor | One window for each toplevel, the keys, the pointer, window icons, and the clipboard. No popups, and no input method yet | [Linux features](platforms/linux/features.md#wayland-and-x11) |
| macOS 13 and later | AppKit and Metal, with live resize | Native menus and dialogs, Core Text with SF Pro, drops and drags, tray, the Dock menu and badge, window tabs, full screen | [macOS](platforms/macos/README.md) |
| Windows 10 and 11 | Win32 and Direct3D 12 | Native menus and dialogs, DirectWrite with Segoe UI Variable, the Fluent look, drops and drags, tray, taskbar, jump list, global shortcuts | [Windows](platforms/windows/README.md) |
| Android 10 and later | A native activity, with Vulkan or the CPU renderer | Touch and each finger, the life of the app, insets, orientation and zoom, `tk appdata`. No soft keyboard yet | [Android](platforms/android/README.md) |
| The web | WebGPU, WebGL 2, or a 2D canvas, in WebAssembly | One window (`.`) on a canvas, and drops of files and text from the desktop. A second `toplevel` has no canvas | [On the web](web.md) |
| No display | The headless backend with the CPU renderer | Screenshots and input for tests and agents | [For agents](agents.md) |

`ztk::has` tells a script which platform features this program has ([`ztk::has`](commands/has.md)).

## Missing today

| Feature of Tk | State in ztk | Issue |
|---|---|---|
| Tk in a child interpreter (`load {} Tk child`, or `load {} Tk` in the child) | Each child gets its own Tk app in the same process, and a safe child gets Tk with `safe::loadTk`. A child with `-use` in its `argv` has no window of the system: ztk paints it as a group in the picture of its host, at the place of the container and inside its clip. So it also works where an app has one window, such as a phone or the web. A toplevel can go in a container of another ztk process only on the shared headless display of Linux (`ZTK_HEADLESS_DISPLAY`), not in a window of another program. A safe child has a hidden command of Tcl (`exec`, `open`, and so on) only when its parent has the capability of that command. | |
| `selection` with other apps | The selection works inside the app only. The clipboard is the clipboard of the system on Windows, macOS, Wayland, and X11, and local to the app on the web for the `clipboard` command. On the web, the Copy, Cut, and Paste keys and menu items of the browser reach the clipboard of the system. | |
| `send` and `winfo interps` on Windows | wish on Windows has no `send`, and its `winfo interps` gives no name. ztk keeps both on Windows, also with `tk windowingsystem` win32. An app reaches another process only on the shared headless display; an app with a window of Windows finds only itself in `winfo interps`. A run of the Tk suite with win32 gives the constraints of `send` the values of wish on Windows, and the tests of `send` skip with the reason "wish on Windows has no send". | [#2400](https://github.com/beetlebugorg/ztk/issues/2400) |
| `tk busy` | Keeps the busy mark of a window and does not block its input. | |
| `tk systray`, `tk sysnotify` (Tk 9) | With Tcl 9, as in Tk 9.1. On X11 the icon goes to the panel through the session bus, not to a tray of the XEmbed protocol. A notification needs the capability `notify`. | [#1065](https://github.com/beetlebugorg/ztk/issues/1065) |
| `wm iconbadge` (Tk 9) | With Tcl 9 a count shows as the badge of `ztk::taskbar`, and `!` asks for attention with no drawn badge. | [#1065](https://github.com/beetlebugorg/ztk/issues/1065) |
| `tk fontchooser` | On Windows, `show` runs the font dialog of the system to its end, then sets `-font`, calls `-command` with the font, and sends `<<TkFontchooserFontChanged>>`. On macOS it shows the font panel of the system as Tk does. On the other platforms it shows the dialog that ztk draws. | [#57](https://github.com/beetlebugorg/ztk/issues/57) |
| Bold monospace text | ztk has the regular face of JetBrains Mono only, so `{TkFixedFont 9 bold}` renders in the regular weight. | [#300](https://github.com/beetlebugorg/ztk/issues/300) |

## In progress

- Python tkinter apps on ztk, through a drop-in `libtk8.6` (libztk) with libztcl: [#223](https://github.com/beetlebugorg/ztk/issues/223).
- Grapheme clusters in the text widgets, in the renderer, and in the cell widths of the terminal: [#296](https://github.com/beetlebugorg/ztk/issues/296). Fallback faces and color emoji: [#300](https://github.com/beetlebugorg/ztk/issues/300).
- Well-known Tk apps: the Tk widget demo, tkcon, BWidget, Tablelist, tklib with Plotchart, and gitk run with no change. TkDiff and git gui are in progress ([Runs on ztk](apps.md)).

## Differences that a script can see

### Text and fonts

- The fonts come with ztk: `TkDefaultFont` is Inter and `TkFixedFont` is JetBrains Mono on Linux, the web, and headless. macOS uses SF Pro through Core Text, and Windows uses Segoe UI Variable through DirectWrite. So text widths differ from `wish`. The reason: an app has the same layout on each Linux system and in each browser.
- Digits of text that changes have one width: the text of a `-textvariable`, a `-text` that changes after the widget shows, and the value of a progress bar, a spinbox, or a scale. So a count does not move the text after it. Tk keeps the width of each digit of the font. `font-variant-numeric: proportional-nums` in a stylesheet gives the widths of Tk ([Styling](styling.md)).
- When the text of a widget changes and its width shrinks less than 1 second after the last change of its width, the geometry managers keep the wider width for 1 second. Tk moves the widgets next to it at once. `winfo reqwidth` gives the same width as in Tk, and `width-hold: none` in a stylesheet gives the layout of Tk ([Styling](styling.md)).
- A widget that a geometry manager moves goes to its new place over 120 ms in the paint. `winfo` gives the new place at once, as in Tk. `layout-animation: none` in a stylesheet or `ZTK_NO_ANIMATION=1` moves it at once ([Styling](styling.md)).
- With `-wraplength`, a word that is wider than the line breaks after a hyphen between two letters of it, or at a zero-width space (U+200B), which goes away there. Tk breaks such a word at any letter. A space still goes first, a word that fits stays whole, and a part with no such place breaks at a letter, as in Tk. The reason: a name of two parts stays readable in a narrow label.
- With `--headless` on Windows, ztk measures a font of the system such as Arial with its own text path and not with GDI, so a width can differ by a pixel from `wish`: Arial -12 has 8 pixels where GDI gives 7 (the test entry-16.3 of Tk).
- A font list with a named font as its family, such as `{TkFixedFont 9 bold}`, keeps the face of that named font with the new size and style, as Tk does.
- Color emoji in the built-in text path (Linux, the web, and headless): the `ztk` program reads the font file of `ZTK_EMOJI_FONT` as a fallback face. With no variable it reads Noto Color Emoji from the font folders of Debian, Ubuntu, Arch, and Fedora on Linux, and on macOS with `--headless` the emoji font of the system. An empty `ZTK_EMOJI_FONT` turns it off. ztk reads the color bitmaps of the `sbix` table and of the `CBDT` and `CBLC` tables. A flag, a skin tone, a keycap, and a ZWJ sequence are one glyph: ztk reads them from the `GSUB` ligatures of the font, as in Noto Color Emoji, or from the `morx` table of a font with no `GSUB` ligatures, as in the emoji font of macOS. A font with only `COLR` tables shows no emoji yet ([#300](https://github.com/beetlebugorg/ztk/issues/300)).
- At 9.1, Control-Left and Control-Right in a `text`, and `tk::startOfNextWord` and its two sister commands, split Chinese, Japanese, and Thai by the rules of Unicode alone: each Chinese character is a word. Tk uses the dictionaries of ICU. The reason: ztk links no ICU.

### Windows

- `tk windowingsystem` gives `win32` on Windows, `aqua` on macOS, and `x11` on every other system, also with Wayland, iOS, Android, and the web. [`ztk::platform`](commands/platform.md) gives the real backend. The flag `--windowingsystem NAME` of the `ztk` program gives another name ([Install](install.md)).
- `winfo rootx` and `rooty` of a widget in a second toplevel count from the corner of its own window on Wayland, because a Wayland program does not know the position of its windows. For the same reason, `winfo x`, `winfo y`, `winfo geometry`, and `%x` and `%y` of `<Configure>` give a toplevel on Wayland the position of the last `wm geometry`, or 0 with none.
- Before the first `update` of a toplevel, `winfo geometry`, `winfo width`, and `winfo height` give the size that it starts with, such as 200 by 200. Tk gives 1 by 1. After `update` or `update idletasks` both give the size of the contents. `wm geometry` gives `1x1+0+0` in both.
- `grab -global` acts as a local grab, and `grab status` reports `global`. As in Tk, a window that is not on the screen gives `grab failed: window not viewable`.
- `focus W` without `-force`, for a widget in another toplevel of an app that has the keyboard, moves the focus of ztk and its FocusIn and FocusOut, but the keyboard of the system stays on the window that had it. Tk on X11 moves the keyboard to the other toplevel. `focus -force` moves it on each backend.
- `package require tcltest` gives tcltest 2.5.9 with a part of its commands: `test`, `testConstraint`, `customMatch`, and `cleanupTests` ([Run a project](projects.md#test-a-project)). `configure` and `verbose` have no effect, and the test commands go into the global namespace.

### The look

- The theme gives the border and the padding. So `-borderwidth`, `-padx`, and `-pady` of a label, a button, and a check button default to 0. A value of the script still applies ([Styling and themes](styling.md)).
- Options for looks that the modern theme does not draw are stored and have no effect: for example `-highlightthickness`, `-overrelief`, `-troughcolor`, `-repeatdelay` of a scale, and the canvas stipples. The theme `classic` has the look of Tk on X11.
- A `-background` of the script with no text color of the script (no `-foreground`, and no `color` from a rule of `ztk::style`, `ttk::style`, or the option database) keeps text that can be read on it: when the text color of the theme has less than 4.5 to 1 on the fill, as the light text of the dark scheme on `#fde68a`, ztk draws the text black or white, whichever has more contrast. A disabled widget keeps 3 to 1, and the placeholder of an entry keeps 4.5 to 1. The thumb of a scrollbar keeps 3 to 1 on its trough. Tk keeps the foreground of the option database whatever the background.
- The modern scrollbar has no arrows, so `identify` never gives `arrow1` or `arrow2`, and `fraction` and `delta` count from the ends of the trough.
- A color of a canvas item can be `#rrggbbaa`, with the alpha in the last two digits, for `-fill`, `-outline`, and their active and disabled forms. Tk 8.6 gives `invalid color name`. The other widgets take the color forms of Tk.
- `PATHNAME image NAME` of a canvas with no image NAME gives `image "NAME" does not exist`, with the code `TK LOOKUP IMAGE NAME`. Tk 9.1 gives an empty message. A photo of a canvas has at most 8192 pixels on a side.
- A canvas with a `-scrollregion` scrolls by the wheel (`<MouseWheel>`, `<Shift-MouseWheel>`) and the touchpad (`<TouchpadScroll>`) with bindings of the class `Canvas`. Tk 8.6 and 9 have no such bindings. A canvas with no `-scrollregion` does not scroll by them, and `bind .c <MouseWheel> break` turns them off for one canvas.
- Canvas items that keep the default black of Tk render with the text color of the theme, so they stay visible in the dark scheme. `itemcget` still gives `#000000`.

### Menus

- On macOS and Windows, the `-menu` of a toplevel is the menu bar of the system, and `tk_popup` shows a menu of the system. On Wayland, a posted menu and each cascade is a popup surface that can extend past the window. On X11 and the web, ztk renders the menus inside the window ([Menus](widgets/menus.md)).
- The menu bar that ztk renders is a top inset of the toplevel, so `winfo height` of the toplevel includes the row of the bar.
- A tearoff entry shows as a line. A click on it does not tear off the menu.
- `insert` of a menu entry before the active entry keeps that entry active, and `index active` gives its new index. In `wish` the index stays the same, so it is the index of another entry.
- The entry options `-image`, `-bitmap`, `-compound`, `-hidemargin`, and `-columnbreak` are stored and have no effect on a menu that ztk renders.

### Styles and themes

- The classic widgets have the look of the theme, as the `ttk` widgets do. One stylesheet styles both kinds. In Tk, the theme changes only the `ttk` widgets.
- `ttk::style configure` and `map` change the look through CSS for `-foreground`, `-background`, `-fieldbackground`, `-bordercolor`, `-borderwidth`, `-relief`, `-padding`, `-margin`, `-tabmargins`, `-tabposition`, `-font`, and `-indicatorcolor`. Other options are stored for `lookup`. `TNotebook -tabposition` puts the tabs on each edge and at each end of it, as in Tk. On the left or the right edge a tab has no flare of its theme. In the modern look, `lookup` of `-padding`, `-margin`, and `-tabmargins` gives the space of the theme of ztk, which differs from the numbers of `wish` ([The space of the theme](styling.md#the-space-of-the-theme)).
- In the modern look, `cget` of `-padx`, `-pady`, and `-highlightthickness` of `button`, `label`, `entry`, `checkbutton`, `radiobutton`, and `labelframe` gives the space that the look draws, such as `-padx` 12 of a button, when the script did not set the option ([Styling](styling.md#the-space-of-the-theme)). The default column of `configure` keeps the default of the option, such as 0 for `-padx` of a button. In `wish` 8.6.16 it is 3m. `ttk::style lookup` of `Item -padding` and `Heading -padding` gives the space of the cells and the headings of a Treeview.
- `ttk::style layout` and `element create` change the look only through image elements: CSS gives the look of each other part ([ttk::style](styling.md#ttkstyle)). ztk draws each image element of a layout of the script over the widget, with the image of the state from its map, in 9 parts with `-border` as Tk draws it. A layout of the script sets the requested size of a widget other than a `ttk::frame` or `ttk::labelframe` when ztk knows the size of each element of it: image elements, `border`, `padding`, and `null`. The `-children` of a layout can be 100 levels deep.
- `cget` and `configure` give a value of the type of Tk, but a number in a script is a number at once: with `-onvalue 3`, `tcl::unsupported::representation` of the value gives `int`, where `wish` gives `pure string`. The string form is the same.
- `ttk::style configure`, `map`, and `lookup` give text for a number, where `wish` gives a number.
- In `ttk::style map`, a pair with more states wins over an earlier pair with fewer states. Tk takes the earlier pair.
- The states `active` and `hover` are one flag.
- The themes `default`, `clam`, and `alt` have the geometry of the classic look, with the colors of the theme of that name of Tk. Their elements are those of the classic look: a `clam` button has no gradient.

### Behavior

- A canvas tag expression has at most 256 levels of `!` and of parentheses. More give the error `too many nested levels in tag search expression`. Tk has no limit.
- `tk_library` is `//zipfs:/lib/tk`, a folder of files built into ztk. It has one file, `console.tcl`: the console of ztk, which a script loads as wish does, in a new interp with Tk and the command `consoleinterp` (ztk#1063). The folder of Tk has the whole library of Tk. In a program on libztk, `tk_library` is empty.
- `bgerror`: Tk shows a dialog for an error of an event handler. The `bgerror` of ztk writes the error and its trace to the error output. A script replaces it with `proc bgerror`.
- A press on the trough of a scale or a scrollbar moves one step. Holding the button does not repeat.
- A `scale` runs `-command` at once after a change by the user. `wish` runs it as an idle callback.
- The list of a `ttk::combobox` is rendered by ztk in the window of the combobox, and no `$cb.popdown` toplevel or listbox exists. The list is as wide as its longest value, where the list of `wish` has the width of the field. A combobox with no values does not open its list. `ttk::scale set` gives an empty result, where `wish` gives the result of `-command`.
- A `labelframe` sends one `<Configure>` at a new border, and none at a new `-text`. `wish` sends two. A sash of a `ttk::panedwindow` that moved before the widget shows takes a place from the sizes of its panes at the map, where `wish` keeps it at the start.
- The rows of a `listbox` have the height of the theme.
- The start order of `<Map>` is by container: a window gets its event, then its content. Tk sends the events of all the windows of one level first. When the content of a container is mapped again inside an `<Unmap>` of its container, each window that shows gets its `<Map>`; Tk leaves a window that comes later in the order unmapped.
- `xview scroll` and `yview scroll` accept a fraction of a unit, and a scroll eases over 160 ms.
- `PHOTO copy` with the rule `overlay` blends a pixel with some alpha over another one with the exact "over" of alpha blending. A copy of the pixel 222 49 52 with the alpha 164 over 114 224 86 with the alpha 40 gives 213 63 54 with the alpha 178. The exact values are 213.4 63.0 54.7. `wish` 8.6.16 and 9.1.0 give the darker 148 43 37 with the same alpha. Over a clear pixel, the two rules agree.
- A photo with no `-width` and `-height` grows by itself to at most 8192 pixels on a side, or to the size of the picture that it takes when that one is larger. A `copy`, `read`, or `put` that ends past that size gives an error with the limit, and the photo stays as it is. Tk makes the larger photo. With `-width` and `-height`, the photo takes the part that is inside it, as in Tk.
- `<MouseWheel>` and `<Shift-MouseWheel>` follow Tk 8.7. The wheel does not send `<Button-4>` and `<Button-5>`.
- The wheel over a closed `ttk::combobox` or a `ttk::spinbox` changes the value only in the themes of Tk, such as `clam`. In the modern look the value stays, and a container with `overflow` around the field scrolls. A touchpad steps a `ttk::spinbox` one time for each 120 of its delta.
- `<<Paste>>` deletes the selection before it inserts, as Tk does on Windows and macOS.
- `vwait` of Tcl 9.1 takes the options of TIP 455, such as `-readable` and `-timeout`. `-nofileevents`, `-notimerevents`, `-noidleevents`, and `-nowindowevents` hold back only the events of ztcl: the windows, the timers of `after`, and the idle scripts of ztk still run during the wait.
- `grid` differs by one pixel from `wish` in a few layouts with overlapping spans.
- The cursor `none` hides the pointer on each backend: on X11 with a blank cursor of one pixel, on Wayland with no cursor surface, on Windows with no cursor, on macOS with a blank cursor, and in `--direct` with no drawn arrow.
- A `panedwindow` that is smaller than its panes, with no pane that can stretch, cuts the last pane at its end. Over a sash, the pointer shape changes with no change of `-cursor`.
- At the level of Tk 8.6, a `ttk::treeview` has the keys Home and End, and Shift with Up and Down selects a range. With no focus item, Up, Down, and Home select the first row, and End selects the last row. In `wish` 8.6 these keys do not exist or have no effect, and Shift with Up and Down selects one item. The space key selects the focus item or takes it out of the selection, with each `-selectmode`, and `wish` 8.6 opens or closes the item and keeps the selection. Right on an open item goes to its first child, and `wish` keeps the focus item and selects it. Right on an open item or on an item with no children sends no `<<TreeviewOpen>>`, and does not set `-open`. `wish` does both. Down at the last item and Up at the first item select the item again and send `<<TreeviewSelect>>`, and `wish` does nothing. Return opens and closes an item as in `wish`.
- At the level of Tk 9.1, each `ttk::treeview` keeps its own end of a range. In `wish` 9.1 all treeviews of a program share one, so the first Shift with an arrow in a new treeview starts at a row of another treeview. In `ztk` it starts at the first row. The rows and the borders have other sizes, so a page to the side can move the view a few pixels more or less. With `-titlecolumns`, Control-Shift-Next and Control-Shift-Prior go to the last and the first column beside the title columns that shows whole. `wish` counts the title columns two times there, and can go to a column that does not show.
- `delete` of a `ttk::treeview` item with a selected item below it sends `<<TreeviewSelect>>`, because the selection changes. `wish` sends the event only when a deleted item of the list is selected itself.
- At the level of Tk 9.1, a scroll across of a touchpad over a `ttk::notebook` changes the tab after each 100 pixels, and the small steps of a fine wheel add up to one tab for each 120 of the delta. In `wish` 9.1 the count of events sets the rate of a touchpad, and each small step changes one tab. A wheel or a scroll down that changes no tab scrolls a flex container around the notebook, unless a script binds the event for the notebook, its toplevel, or `all`.
- A `ttk::notebook` with pages shares its container with `pack` or with `grid`. `wish` lets both have content in it when `pack propagate` or `grid propagate` is off. A `pack` or a `grid` of a page that fails because the other one has content keeps the page in the notebook. In `wish` the page then has no manager.
- A `ttk::notebook` with no current tab keeps a tab of `add -state hidden` hidden and selects no tab. `wish` makes it a normal tab and selects it. A notebook has no current tab when it has no tabs, and when each tab is disabled or hidden.
- The row of tabs of a `ttk::notebook` has the height of the theme, so the place of a page differs from `wish`. `-image` and `-compound` of a tab are stored with no effect.
- A window run of `ztk` asks the user at the first use of a command of a capability that is off, such as `socket` or `exec`, and the command runs when the user allows it ([Security](../SECURITY.md#asking-at-the-first-use)). An `unknown` of the script does not get those names. A bundled app, `--headless`, and a child interpreter get the error `invalid command name`.
- `search -regexp` of a text can give other matches than Tk when the pattern matches over the end of a line and the search has `-backwards` or `-strictlimits`. With `-strictlimits`, ztk drops a match that ends after the stop index, where Tk can give a shorter match from the same start.
- `<<Selection>>` of a text comes in the order of the `after idle` scripts. Tk sends it after the `after idle` scripts that wait at that time.
- A click in a `text` right of the end of a line puts the insert cursor at the end of that line, and a drag to that place selects to the end of the line. In `wish`, a click past the middle of the space right of the text goes to the start of the next line, so a triple click there selects the next line.
- A double click in a `text` selects a word of the Unicode rules (UAX #29): `can't` and `3.14` are one word each, and a comma is not in one selection with the space after it. `wish` selects a run of letters, digits, and `_`, or a run of all other characters. A run of spaces and line ends is one selection in both.

## Absent by design

- No code of Tk and no Xlib: ztk is a new implementation. The behavior follows the manual pages of Tk and the results of `wish` 8.6.16 ([References](references/README.md)). Its X11 client is only a backend for a window.
- No global grab: `grab -global` stays local, so an app cannot take the input of other apps.

## Additions

ztk adds these commands and options. [The ztk:: commands](commands/README.md) lists the reference page of each.

- `ztk::badge`, a short label in a pill with a tone ([`ztk::badge`](reference/ztk-badge.tcl)).
- `ztk::chart`, bars and lines with axes, a title, and a legend ([`ztk::chart`](reference/ztk-chart.tcl)).
- `ztk::terminal`, a terminal widget on libghostty-vt, with `-shell` for the shell of ztcl ([Terminal](widgets/terminal.md)).
- `ztk::webview`, the web view of the system in a widget, with calls and events between Tcl and the page ([Web view](widgets/webview.md)).
- `ztk::pdfview`, a viewer of the pages of a PDF document of `ztcl::pdf`, with a zoom and the keys of a viewer. It builds a page only when the page comes into view ([`ztk::pdfview`](commands/pdfview.md)).
- `ztk code claude`, a window that runs Claude Code in the harness of ztcl and shows its tool calls, tasks, and tokens ([Claude Code in a window](code-claude.md)).
- `ztk::style`, `ztk::class`, and `ztk::animate`: CSS styles, style classes, and animation ([Styling and themes](styling.md), [Animation](animation.md)).
- `flex` (also `ztk::flex`), a geometry manager with the flexible box layout of CSS, and `display: flex` with the flex properties in a stylesheet ([Flex layout](flex.md)).
- `ztk::tooltip`, `ztk::limit`, and `ztk::clock` ([`ztk::limit`](commands/limit.md)).
- `ztk::announce`, a text for the screen reader with no move of the focus, and the live regions of `ztk::accessible -role status|alert` and `-live` ([`ztk::announce`](commands/announce.md)).
- `ztk::game`, the loop, the actions, the random numbers, the fit, and the saves of a 2D game ([Games: the loop and actions](game-loop.md)).
- `ztk::snapshot`, `ztk::tree`, and `ztk::inject` for tests and agents ([For agents](agents.md)), and `ztk::debug` with the Inspect panel and its Probe tab on the site ([Debugging](debugging.md)).
- The platform commands: `ztk::dnd`, `ztk::tray`, `ztk::taskbar`, `ztk::recent`, `ztk::hotkey`, `ztk::win::*`, and `ztk::mac::*`.
- The canvas item type `path` with the path data of SVG and `-fillrule`, and the widget command `path` with `data`, `flatten`, `reverse`, `point`, `outline`, `fromtext`, and the boolean operations `unite`, `subtract`, `intersect`, and `exclude`. `coords`, `move`, `scale`, `rotate`, `index`, `insert`, `dchars`, `rchars`, `imove`, and `postscript` work on a `path` too.
- The canvas widget command `paint` for linear, radial, and conic gradients and patterns, and the item options `-fills`, `-strokes`, `-opacity`, `-fillopacity`, `-strokeopacity`, and `-miterlimit`.
- The canvas option `-transform` on each item type but a window and a group, and the widget command `transform`, with `translate`, `rotate`, `scale`, `skew`, `map`, and `unmap`. The full list of `itemconfigure` has `-transform` only after a script sets it.
- The canvas option `-spans` of a text item: parts of the text with a font, a color, an underline, and a base line of their own. `insert` and `dchars` move the spans with the text. The full list of `itemconfigure` has it only after a script sets it.
- The canvas options `-along`, `-alongoffset`, `-alongalign`, and `-alongnormal` of a text item: the text, with its `-spans`, follows the path of another item.
- The canvas item type `group`, the option `-parent GROUP` of `create`, and the widget command `group` with `add`, `remove`, `ungroup`, `children`, `descendants`, and `parent`. A group is in the results of `find all` and `find withtag`, just before its items. `delete`, `bbox`, `raise`, and `lower` with a group act on the items under it. A canvas with no group runs each Tk command as before.
- The canvas widget command `svg`: an SVG document of vectors of the items in an area, by the writer of `ztk::draw svg`.
- The canvas widget command `artboard`: named boxes, such as the pages of a document, that draw under the items, and `-artboard NAME` of `svg` and `pdf` for the export of one.
- The canvas widget command `guide`: lines that points and boxes snap to, and the targets `guide` and `artboard` of `snap`.
- The canvas widget command `bulk`: `bulk create TYPE COORDS ?-stride N? ?OPTION VALUE ...?` makes one item for each N numbers with the same options, and `bulk configure IDS ?OPTION LIST ...?` gives each item its own value of each option.
- The canvas widget command `changes`: after `changes on`, the canvas sends `<<CanvasChanged>>` once when the event loop is idle after one or more changes of its items, and `changes get` gives the changes since the last call as `{ID KIND}`, with the kinds `create`, `delete`, `coords`, `config`, `order`, `layer`, and `group`. `changes off` stops it; off by default.
- `image create icon`: an icon of SVG path data that a label, a button, a check or radio button, a row of a treeview, or a text widget draws in the color of its own text, so it follows the scheme and the state of the widget, sharp at each scale.
- `image create photo -density 2`: a photo made for a screen of scale 2. A widget lays it out at its logical size and renders its pixels 1:1 on such a screen. An image item of a canvas has the same size and the same pixels.
- `PHOTO data -format webp` and `PHOTO write FILE -format webp` (or a file name that ends with `.webp`) give a lossless WebP with the same pixels, and `ztk::snapshot PATH -format webp` a WebP of a widget. A WebP also loads with `-data` and `-file`.
- `ztk::snapshot PATH -format pdf` gives a PDF file of one page with the picture of a widget ([`ztk::snapshot`](commands/snapshot.md)).
- `wm iconphoto` sets the window icon on each desktop platform, and the Dock icon on macOS.
- `tk insets`, `tk touchscreen`, `tk appdata`, `wm attributes -orientation` and `-zoom`, and the virtual events `<<Insets>>`, `<<AppBackground>>`, `<<AppForeground>>`, `<<LowMemory>>`, `<<AppTerminate>>`, `<<TouchBegan>>`, `<<TouchMoved>>`, `<<TouchEnded>>`, `<<PinchBegan>>`, `<<PinchMoved>>`, and `<<PinchEnded>>`, for phones ([Touch and the screen](platforms/phones.md)).
- The virtual event `<<SchemeChanged>>` on `.` at a change of the light or dark mode of the system, on each platform ([Dark mode](platforms/phones.md#dark-mode)).
- The style classes `switch`, `segmented`, and `search`, `-placeholder` on entries (italic and muted in each theme, where Tk 8.7 draws it upright), undo in entries, and fractional wheel steps.
- Text widgets move, delete, and wrap by grapheme cluster (UAX #29), where Tk 8.6 steps by character. The text index unit `graphemes` is a ztk addition.
