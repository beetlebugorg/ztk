# Widgets on Windows

The widgets of Tk and ttk work on Windows with no change to a script. This page shows how they look, how the window scales, and the keys and the text on Windows.

## The Fluent look

On Windows the default theme has the Fluent look of Windows 11 apps. Its shapes, strokes, fills, and sizes come from the theme resources of WinUI 3, in light and dark.

<!-- figure: windows-gallery-tree | The gallery on Windows with the tab Tree open: a treeview with the folders Documents and Pictures | The tab Tree of the gallery: `ztk examples/platform-gallery.tcl tab=tree`. -->

The window follows two settings of Windows, also while the app runs:

| Setting | What follows it |
|---|---|
| The dark mode of apps | The colors of each widget, the title bar, the frame of the window, and the menus. |
| The accent color | The buttons of the style class `primary`, the line under an entry with the focus, the check and radio buttons, the switches, and the scales. |

<!-- figure: windows-gallery-dark | The gallery on Windows in dark mode, with a dark title bar | The gallery in the dark mode of Windows. -->

- `ztk::style scheme` gives `light` or `dark`.
- `.` gets `<<SchemeChanged>>` at a change of the mode, so a script can draw its own colors again ([Dark mode](../phones.md#dark-mode)).
- A rule of a style sheet in `@media (prefers-color-scheme: dark)` has the colors of the dark scheme ([Styling](../../styling.md)).
- `ztk --dark` forces the dark scheme.
- `ztk::style theme classic` gives the look of Tk on X11.

## Text and fonts

DirectWrite draws the text with the fonts of Windows, with the grayscale antialiasing of Windows 11 apps.

| Font | On Windows |
|---|---|
| The default font | Segoe UI Variable with the optical size of each size, or Segoe UI on Windows 10. |
| `monospace`, `TkFixedFont` | Cascadia Mono. |
| Each other family | The font of Windows with that name. |

```tcl
ttk::label .a -text "Segoe UI Variable"
ttk::label .b -text "Consolas, 14" -font {Consolas 14}
ttk::label .c -text "Georgia, italic" -font {Georgia 14 italic}
pack .a .b .c -anchor w -padx 16 -pady 4
```

<!-- figure: windows-fonts | Three labels on Windows in Segoe UI Variable, Consolas, and Georgia italic | Three fonts of Windows in labels. -->

## The scale

Each window has the scale of its monitor, and the scale changes when the window moves to another monitor. Sizes in a script are logical pixels, so a layout keeps its size at 100 %, 150 %, and 200 %.

## Keys and the pointer

The keys have the keysyms of Tk. `Control`, `Shift`, and `Alt` in a binding are the keys of those names. Alt+F4 closes the window.

```tcl
bind . <Control-s> {puts save}
bind . <Control-Shift-s> {puts "save as"}
```

The entry and the text widget copy, cut, and paste with Control-C, Control-X, and Control-V through the clipboard of Windows. The text of an input method goes into an entry or a spinbox through the Text Services Framework. The input method and the touch keyboard read the text around the insert cursor, up to 256 characters on each side, so their corrections and text prediction work.

### The keys of text

The entry, the spinbox, the combobox, and the text widget (classic and ttk) have the keys of a text box of Windows:

| Keys | What they do |
|---|---|
| Control-C, Control-X, Control-V | Copy, cut, and paste |
| Control-Insert, Shift-Delete, Shift-Insert | Copy, cut, and paste |
| Control-Z, Control-Y | Undo and redo |
| Control-A | Select all |
| Control-Left, Control-Right | The word before or after |
| Control-Shift-Left, Control-Shift-Right | Select to the word before or after |
| Control-Home, Control-End | The start or the end of the text |
| Control-Backspace, Control-Delete | Delete to the start or the end of the word |

A delete with Control deletes the selection when there is one.

A right click on text shows the menu of text of Windows: Undo, Cut, Copy, Paste, Delete, and Select All, with their keys. A command that cannot act is gray, such as Cut with no selection or Paste with no text on the clipboard. The click keeps the selection. Shift-F10 and the Menu key show the menu at the insert cursor.

The keys and the menu come with the Windows look: a program with `--headless` has the keys of Tk and no menu.

### Spell check

An entry, a ttk::entry, or a text widget with `-spellcheck 1` uses the spell check of Windows (the language settings of the user, or `-spelllanguage`). A word that the spell check does not know gets a red wavy line, as in a text box of Windows, after a pause of 300 ms in the typing. A right click on the word, or Shift-F10 with the insert cursor in it, shows its suggestions at the top of the menu of text, then Add to dictionary and Ignore. A suggestion replaces the word in one step of Undo. Add to dictionary adds the word to the dictionary of the user of Windows, so other programs know it too. Ignore lasts until the program ends.

The option is 0 by default, as Tk programs often show code or names in a text widget. `option add *Text.spellCheck 1` turns it on for each text widget of a program. A disabled or readonly field, and an entry with `-show`, get no check.

| Pointer | Event |
|---|---|
| The left, middle, and right buttons | Buttons 1, 2, and 3. |
| The two side buttons | Buttons 8 and 9. |
| The wheel, in both directions | The wheel events of Tk. |

The pointer shows the cursor of each widget, from `-cursor` or the style `cursor`. Windows has a pointing hand and no other hand, so `grab` (an open hand) and `grabbing` (a closed hand) are cursors of ztk, drawn from the art of the [cursor sheet](../../sheets/cursors.md) at the size of the screen: 32 pixels at 100 %, 48 at 150 %, and 64 at 200 %.

## The keyboard focus

Tab and Shift-Tab move the focus between the widgets that take it. The widget with the focus shows its focus ring. A click shows no ring, as in WinUI. A text field shows its focus on its lower line for both.

<!-- figure: windows-gallery-focus | The gallery on Windows with the focus ring around the entry | The focus in the entry: `ztk examples/platform-gallery.tcl focus=entry`. -->

## Screen readers

A screen reader such as Narrator finds each widget of a window through UI Automation, with its type, its name, its place, and the states enabled and focused. A screen reader can press a button, toggle a check box, and read and set the text of an entry.

It gets an event when the focus moves. The text of an entry with `-show` stays hidden.

## Less motion

When the setting "Animation effects" of Windows is off, `ztk::animate` shows the end state of each animation at once ([Animation](../../animation.md#reduced-motion)).

The next page, [Menus](menus.md), shows the menus of Windows.
