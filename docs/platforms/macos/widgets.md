# Widgets on macOS

The widgets of Tk and ttk work on macOS with no change to a script. This page shows how they look on a Mac, and the keys and the text that differ from the other platforms.

## The look

ztk draws each widget itself, with its own design: the same look on each platform. It is not a copy of the AppKit controls. On macOS the window follows the appearance and the accent color of the system, and it uses the title bar, the menu bar, the fonts, and the dialogs of macOS.

<!-- figure: macos-gallery-tree | The gallery on macOS with the tab Tree open: a treeview with the folders Documents and Pictures and a selected row | The tab Tree of the gallery: `ztk examples/platform-gallery.tcl tab=tree`. -->

The window follows two settings of macOS, also while the app runs:

| Setting | What follows it |
|---|---|
| Appearance: Light, Dark, or Auto | The colors of each widget. |
| Accent color | The default button, the check boxes, the switches, and the scales. |

<!-- figure: macos-gallery-canvas | The gallery on macOS with the tab Canvas open: a bar chart of five colored bars | The tab Canvas: `ztk examples/platform-gallery.tcl tab=canvas`. -->

<!-- figure: macos-gallery-dark | The gallery on macOS in the dark appearance | The same gallery with the dark appearance of macOS. -->

- `ztk::style scheme` gives `light` or `dark`.
- `.` gets `<<SchemeChanged>>` at a change of the mode, so a script can draw its own colors again ([Dark mode](../phones.md#dark-mode)).
- A rule of a style sheet in `@media (prefers-color-scheme: dark)` has the colors of the dark scheme ([Styling](../../styling.md)).
- `ztk --dark` forces the dark scheme.
- `ztk::style theme classic` gives the look of Tk on X11.

## Text and fonts

Core Text draws the text, as AppKit does. The default font is SF Pro, the system font, at 13 points. `monospace`, `Courier`, and `TkFixedFont` are SF Mono. Each other font of the Mac works by its family name:

```tcl
ttk::label .a -text "The system font"
ttk::label .b -text "Menlo, 14 points" -font {Menlo 14}
ttk::label .c -text "Georgia, italic" -font {Georgia 14 italic}
pack .a .b .c -anchor w -padx 16 -pady 4
```

<!-- figure: macos-fonts | Three labels on macOS in SF Pro, Menlo, and Georgia italic | Three fonts of the Mac in labels. -->

On a Retina display a window draws at twice the pixels. It changes its scale when it moves to another kind of display.

## The Command key

In a binding, `Command` is the Command key and `Option` is the Option key. `Control` stays the Control key.

```tcl
bind . <Command-s> {save}
bind . <Command-Shift-s> {saveAs}
bind . <Option-Left> {wordLeft}
```

### The keys of text

The entry, the spinbox, the combobox, and the text widget (classic and ttk) have the keys of a text field of macOS, as the text system of Cocoa gives them:

| Keys | What they do |
|---|---|
| Command-C, Command-X, Command-V | Copy, cut, and paste |
| Command-Z, Command-Shift-Z | Undo and redo |
| Command-A | Select all |
| Command-Left, Command-Right | The start or the end of the line |
| Command-Up, Command-Down | The start or the end of the text (of the line in an entry) |
| Option-Left, Option-Right | The word before or after |
| Shift with each of the moves above | Select to the place |
| Option-Delete, Command-Delete | Delete to the start of the word, or of the line |
| Option-Forward Delete | Delete to the end of the word |
| Control-A, Control-E | The start or the end of the line |
| Control-F, Control-B, Control-N, Control-P | One character forward or back, one line down or up |
| Control-D, Control-H | Delete the character after or before |
| Control-K | Delete to the end of the line, or the newline at the end |

A right click or a Control-click on text shows the menu of text of macOS: Look Up with the word, Cut, Copy, Paste, Share…, and Select All. Share… gives the selected text to the share sheet ([`ztk::share::sheet`](../../commands/share/sheet.md)). With no selection, the click first selects the word under the pointer, as in a text field of macOS. Look Up shows the popover of the dictionary at the word ([`ztk::mac::lookup`](../../commands/mac/lookup.md)). On a misspelled word of an entry or a text with `-spellcheck 1`, the menu starts with the guesses of the spell check of macOS, Ignore Spelling, and Learn Spelling, as in a text field of macOS.

A delete with Option or Command deletes the selection when there is one. The keys of Control-C, Control-X, and Control-V of the other platforms stay. The keys and the menu come with the macOS look: a program with `--headless` has the keys of Tk and no menu.

### The Services

The Services menu of the application menu lists the services of text of macOS, such as Make New Sticky Note, Search With Google, and Convert Text to Simplified Chinese, when an entry, a spinbox, a combobox, or a text has the focus and a selection. A service gets the selected text, up to 64 KB. A service that gives text back, such as Convert Text, is in the menu only for a widget that accepts typed text: its text comes as typed text, so it replaces the selection, as a paste does. The keys of the services, such as Shift-Command-Y, work in the same way. A script needs no code for this.

## The pointer and the trackpad

A click is button 1. A right click, or a click with two fingers on the trackpad, is button 3, as on the other platforms. Bind Control-click too for a mouse with one button ([Context menus](menus.md#context-menus)). 
```tcl
listbox .l
pack .l -padx 20 -pady 20
.l insert end Apples Pears Plums
bind .l <Button-3> {puts "a right click on row [.l nearest %y]"}
```

## The keyboard focus

Tab and Shift-Tab move the focus between the widgets that take it. The widget with the focus shows the focus ring of macOS. A click on a button shows no ring, as in AppKit. A text field shows the ring for a click too. A `ttk::button` with `-default active` has the accent fill of the default button of a Mac dialog.

<!-- figure: macos-gallery-focus | The gallery on macOS with the focus ring of the accent color around the entry | The focus in the entry: `ztk examples/platform-gallery.tcl focus=entry`. -->

## Less motion

When Reduce motion is on in the Accessibility settings, `ztk::animate` shows the end state of each animation at once. A change of the setting while the app runs has an effect at once. [Animation](../../animation.md) has the details.

The next page, [Menus](menus.md), shows the menu bar of macOS.
