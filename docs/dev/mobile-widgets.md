# The widgets on a phone

The plan of Q265: one script of Tk runs on a desktop, a tablet, and a phone, and each widget takes the look and the behavior that a finger needs on a phone. The script keeps the same commands, options, and bindings. The native views of iOS and Android stay as they are, for a script that wants them, under new names.

This page is step 1: the plan for each widget, and the naming plan of the native views. Step 2 is the phone look in the Ember theme for the five widgets with the biggest gap, one PR each, with pictures from the iOS Simulator.

## What a phone gets today

The facts below come from the pages of `docs/platforms/` at this commit.

- A tap is a click, a long press is button 3, and a drag scrolls a text, a listbox, a treeview, and a canvas with a `-scrollregion`, with glide after a fast lift ([Touch and the screen](../platforms/phones.md)).
- A menu and an option menu of `tk_optionMenu` open under the finger, as on a desktop, with the entries at desktop size ([menus on iOS](../platforms/ios/menus.md)).
- `tk_messageBox` shows an alert of the system on iOS, and `tk_chooseColor` the color picker of iOS ([features of iOS](../platforms/ios/features.md)).
- The soft keyboard opens for a text widget with the focus, and the input method of the system works in it.
- `ztk::platform form` gives `desktop`, `phone`, or `tablet`: a touch screen with a short side under 600 logical pixels is a phone.
- The style engine has `@media (pointer: coarse)` for a touch screen (`style.zig`), but no theme uses it yet. So each widget has its desktop size on a phone. The requested sizes in logical pixels with Ember, from `ztk --headless --touch --size 390x844` (form `phone`), at the commit of this page on an Apple M1, 2026-12-08:

| Widget | Size |
|---|---|
| `button`, `ttk::button`, `ttk::entry`, `ttk::spinbox`, `ttk::combobox`, `menubutton` | 27 high |
| `ttk::checkbutton` | 25 high |
| `ttk::scale` | 22 high |
| `ttk::progressbar` | 14 high |
| `ttk::scrollbar` | 13 wide |
| a row of `listbox` | 25 high |
| a row of `ttk::treeview` | 25 high |

So the widgets work by touch, but they keep the size and the popups of a desktop. That is the gap.

## The rules for all widgets

These apply to each widget on a touch screen (`pointer: coarse`), on a phone and a tablet:

| Rule | Value | Source |
|---|---|---|
| The smallest target of a finger | 44 by 44 logical pixels. The widget can draw smaller, as a check box does, but its hit box grows to 44. | Apple Human Interface Guidelines (44 pt); Material asks 48 dp, and 44 is the common floor. |
| The gap between two targets | At least 8 logical pixels. | Material. |
| No hover | A state `:hover` does not show after a tap. A tooltip has no hover to open it. | |
| The text size | The size of the system (Dynamic Type, the font scale of Android), as today. | |
| The focus ring | Only for a hardware keyboard, as `:focus-visible` on the web. | |

What changes with the form:

- **phone:** a popup becomes a sheet from the bottom edge of the screen, at the full width of the screen.
- **tablet:** a popup stays a popover next to its widget, with the sizes of touch.
- **desktop:** nothing changes, even with a touch screen on a laptop, apart from the hit boxes of 44.

## Each widget

"Same API" means that the commands, the options, the variables, the virtual events, and the bindings of the script do not change. Where a widget gets a new popup, its value, its `-command`, and its virtual events, such as `<<ComboboxSelected>>`, fire as on a desktop.

| Widget | On a phone | Tablet | Same API | Gap now |
|---|---|---|---|---|
| `button`, `ttk::button` | 44 high, with a corner radius from the theme. The pressed state shows at once at the touch, and the click comes at the lift inside the button. | As on a phone. | Yes | Small: 27 high. |
| `checkbutton`, `ttk::checkbutton` | The box draws at 22, and the hit box covers the box and the label, 44 high. The style `Switch.TCheckbutton` is the switch of the system in size and motion: 51 by 31 on iOS. | As on a phone. | Yes | Medium: 25 high. |
| `radiobutton`, `ttk::radiobutton` | As a check button. The style `segmented` is a segmented control, 32 high, at the full width of its row. | As on a phone. | Yes | Medium. |
| `label`, `ttk::label`, `message` | The text size of the system. No change of behavior. | Same. | Yes | None. |
| `entry`, `ttk::entry` | 44 high. A tap places the cursor; a long press opens the menu of the system: Cut, Copy, Paste, Look Up. The handles of the selection drag. The keyboard type follows the validation: digits for `-validate key` with an integer pattern. | Same. | Yes | Medium: no selection handles, no edit menu. |
| `spinbox`, `ttk::spinbox` | A stepper: the field with a − and a + button of 44 each at its sides, in place of the small arrows. With `-values`, a tap on the field opens the picker of the combobox. | Same. | Yes | Big: two arrows share the 27-high field. |
| `ttk::combobox` | A tap opens a sheet from the bottom with a list of the values (a wheel picker on iOS, a list on Android), and a button Done. The field with `-state normal` still takes typed text. | A popover under the field with the list, at touch size. | Yes | Big: a desktop drop-down. |
| `menubutton`, `ttk::menubutton`, `tk_optionMenu` | A tap opens the menu as an action sheet from the bottom: the entries as rows of 50, the destructive entry in red, and Cancel. | A popover next to the button. | Yes | Big. |
| `menu`, popup (`tk_popup`) | A context menu of a long press opens as the menu of the system shows it: a list of 44-high rows near the finger, with a blur behind it. A cascade opens in place, with a back row. | Same. | Yes | Big: desktop size, and cascades to the side, which a phone has no room for. |
| `menu` as the menu bar (`. configure -menu`) | A phone has no menu bar. Its menus go into one button ⋯ in the top bar of the window, which opens them as an action sheet with a level for each cascade. | The menu bar shows as a row of buttons at the top, at touch size. | Yes | Big: the bar is a desktop bar today. |
| `listbox` | Rows of 44, a tap selects, a drag scrolls with glide (as today), and a swipe does not select. With `-selectmode multiple`, each row has a check at its right. | Same. | Yes | Medium: 25-high rows. |
| `ttk::treeview` | Rows of 44, and the indicator of a folder has a hit box of 44. Columns that do not fit scroll sideways as a unit with the tree column fixed. | Same, with more columns in view. | Yes | Medium: 25-high rows. |
| `text` | As an entry for the cursor, the selection handles, and the edit menu. A drag scrolls; a long press then a drag selects. | Same. | Yes | Medium: shares the work of the entry. |
| `canvas` | No change: a game or a drawing reads the finger itself. A drag scrolls only with a `-scrollregion` and no binding of its own, as today. | Same. | Yes | None. |
| `scale`, `ttk::scale` | The thumb draws at 28 with a hit box of 44, and the trough is 4 high. A tap on the trough moves the thumb there. | Same. | Yes | Medium: 22 high in all. |
| `scrollbar`, `ttk::scrollbar` | An overlay: it takes no room in the layout, shows a thin thumb while the view scrolls, and goes after a second. A drag on the thumb scrolls fast. | Same. | Yes: the widget still exists and still gets `-command` and `set`. Its requested width is 0. | Big: 13 wide in the layout, always there. |
| `ttk::progressbar` | 4 high, rounded, at the full width of its row. | Same. | Yes | Small. |
| `ttk::notebook` | The tabs go to a tab bar at the bottom of the screen, with an icon from `-image` over the text, as the tab bar of iOS or the navigation bar of Android, when the notebook fills the window. A notebook inside a page shows its tabs as a segmented control at the top. | The tabs stay at the top, at touch size. | Yes | Big: desktop tabs at the top. |
| `panedwindow`, `ttk::panedwindow` | A phone shows one pane at a time, with a back button to the first pane, as a navigation stack. | Two panes side by side, the sash at touch size, as a split view. | Yes, with a new option `-collapse` to choose the pane to show. | Big. |
| `labelframe`, `ttk::labelframe` | A grouped section: the label as a small caption above a rounded box, as a section of the settings of iOS. | Same. | Yes | Small. |
| `frame`, `ttk::frame`, `ttk::separator` | No change. | Same. | Yes | None. |
| `ttk::sizegrip` | Hidden: a phone window has no size to grip. | Hidden. | Yes | Small. |
| `toplevel` | A new toplevel shows as a sheet over `.`, with the full screen on a phone and a page sheet on a tablet. `wm title` is its title; a close button closes it. | A page sheet. | Yes | Big: toplevels stack in one screen today. |
| `ztk::tooltip` | A long press on the widget shows the tooltip as a small popup above the finger, when the widget has no binding of its own for button 3. | Same. | Yes | Medium: no way to see a tooltip today. |
| `tk_messageBox` | The alert of the system: done on iOS; Android next. | Same. | Yes | Small. |
| `tk_chooseColor` | The color picker of the system: done on iOS; Android next. | Same. | Yes | Small. |
| `tk_getOpenFile`, `tk_getSaveFile`, `tk_chooseDirectory` | The document picker of the system. | Same. | Yes | To check on each phone. |

## How it works

- **Sizes:** rules of the Ember theme under `@media (pointer: coarse)`, so a script with its own style sheet can change them. The other looks (aqua, fluent, modern) keep their sizes; a phone app uses Ember by default.
- **Phone or tablet:** a new media feature, `@media (form: phone)`, from `ztk::platform form`, so a sheet can differ from a popover in style. `headless --touch --size WxH` tests both.
- **Popups:** the code of the combobox, the menu, the menubutton, and the toplevel asks for the form when it opens a popup, and opens a sheet on a phone. The sheet is one shared widget of the core, with the material `sheet` of the scene. A script can still post its own `menu` at a point with `tk_popup`; that opens as the menu of the system shows it.
- **Opt out:** `ztk::mobile look desktop` keeps the desktop look on a touch screen, for a script that draws its own phone screens. `ztk::mobile look auto` is the default.
- **Hit boxes:** the hit test of the core takes the larger of the widget box and a box of 44 centered on it, clipped to the gap to the next widget, on a touch screen.

## The five biggest gaps, for step 2

By the use in scripts and the distance from a usable phone control:

1. **`ttk::combobox`** → the picker sheet. Done: a list sheet with 44-high rows over a scrim, in the core for iOS and Android. A tap on a row selects it and closes the sheet, so it needs no Done button; a tap on the scrim closes it with no change. A wheel picker of iOS can come later; the list fits values of any count and both systems. When the sheet covers the combobox, the window moves up (`src/lift.zig`), as it does when the soft keyboard covers the focused text widget.
2. **`menubutton` and `tk_optionMenu`** → the action sheet, which also gives the sheet to `menu`.
3. **`scrollbar`** → the overlay scrollbar.
4. **`spinbox`** → the stepper.
5. Done: **the sizes of touch** for `button`, `checkbutton`, `radiobutton`, `entry`, `listbox`, and `treeview` rows, in one PR of Ember rules.

`ttk::notebook` (the tab bar), `toplevel` (the sheet), and the menu bar come after them: they change the structure of the screen, not one widget, and need the sheet of item 2 first.

Each PR has pictures from the iOS Simulator of the gallery (`examples/platform-gallery.tcl`) in light and dark, from `tools/gallery-shots.tcl`, and a headless test with `--touch --size 390x844` of the hit boxes and the popup.

## The names of the native views

The native views of UIKit and of Android stay. Their names move under `ztk::mobile`, so the names `ztk::ios` and `ztk::android` do not suggest the only way to make a phone app:

| Now | New name |
|---|---|
| `ztk::ios::app`, `ztk::ios::alert`, `ztk::ios::photos` | `ztk::mobile::ios::app`, `ztk::mobile::ios::alert`, `ztk::mobile::ios::photos` |
| `ztk::ios::Button`, `ztk::ios::Label`, ..., the classes of `src/native/ios/` | `ztk::mobile::ios::Button`, `ztk::mobile::ios::Label`, ... |
| `ztk::android::*` | `ztk::mobile::android::*` |
| `ztk::ios::tkscreen` | `ztk::mobile::ios::tkscreen` |

- The new names are the real ones: the classes and commands are made in `ztk::mobile::ios` and `ztk::mobile::android`.
- The old names stay as aliases: the namespace `ztk::ios` imports each command of `ztk::mobile::ios` (`namespace import`), so `ztk::ios::Button new` and `info object class` keep working, and the same for `ztk::android`. They stay at least until 2.0.
- The pages move to `docs/commands/mobile/ios/` and `docs/commands/mobile/android/`. Each old page becomes a line in the new page: "Also `ztk::ios::NAME`". `tools/check-commands.tcl` gets the aliases in its list `aliases`.
- `ztk::mobile` also gets the cross-platform commands of this plan, such as `ztk::mobile look`, so `ztk::mobile` is the one place for what is only on a phone.

The rename is its own PR, after step 2 starts, so the pages of step 2 link to the new names.

## Open questions

- A sheet on Android: the bottom sheet of Material 3 or the dialog of Android. The plan takes the bottom sheet, as it is closer to the sheet of iOS, so one shared widget serves both.
- The menu bar on a phone: one button ⋯, or a bar of the first menus as buttons when they fit. The plan takes the button.
