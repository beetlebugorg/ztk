# Widgets on macOS

The widgets of Tk and ttk work on macOS with no change to a script. This page shows how they look on a Mac, and the keys and the text that differ from the other platforms.

## The look of AppKit

On macOS the default theme has the look of AppKit. ztk draws each widget itself, with the sizes, the corners, and the colors of the AppKit controls, measured from AppKit in the light and the dark appearance.

<!-- figure: macos-gallery-tree | The gallery on macOS with the tab Tree open: a treeview with the folders Documents and Pictures and a selected row | The tab Tree of the gallery: `ztk examples/platform-gallery.tcl tab=tree`. -->

The window follows the appearance of macOS. When you change Light, Dark, or Auto in System Settings, the open windows change with no script. The default button, the check boxes, the switches, and the scales use the accent color of System Settings, and they also change at once.

<!-- figure: macos-gallery-dark | The gallery on macOS in the dark appearance | The same gallery with the dark appearance of macOS. -->

A script reads the scheme with `ztk::style scheme`, and a style sheet gives colors for each scheme with `@media (prefers-color-scheme: dark)`. `ztk --dark` forces the dark scheme. [Styling](../../styling.md) has the style sheets, and the `classic` theme gives the look of Tk on X11 on each platform.

## Text and fonts

Core Text draws the text, as AppKit does. The default font is the system font, SF Pro, at 13 points with the optical size of each point size. The fonts `monospace`, `Courier`, and `TkFixedFont` are SF Mono. Any font that macOS has works by its family name:

```tcl
ttk::label .a -text "The system font"
ttk::label .b -text "Menlo, 14 points" -font {Menlo 14}
ttk::label .c -text "Georgia, italic" -font {Georgia 14 italic}
pack .a .b .c -anchor w -padx 16 -pady 4
```

On a Retina display each window draws at twice the pixels, and it changes its scale when you move it to a display of another kind.

## The Command key

In a binding, `Command` is the Command key and `Option` is the Option key. `Control` stays the Control key.

```tcl
bind . <Command-s> {save}
bind . <Command-Shift-s> {saveAs}
bind . <Option-Left> {wordLeft}
```

The entry and the text widget copy, cut, and paste with Control-C, Control-X, and Control-V, as on Linux and Windows. Add these bindings to give them the Command keys of a Mac:

```tcl
if {[tk windowingsystem] eq "aqua" || [ztk::has mac]} {
    foreach class {Entry TEntry Spinbox TSpinbox TCombobox Text} {
        bind $class <Command-c> {event generate %W <<Copy>>}
        bind $class <Command-x> {event generate %W <<Cut>>}
        bind $class <Command-v> {event generate %W <<Paste>>}
        bind $class <Command-a> {event generate %W <<SelectAll>>}
        bind $class <Command-z> {event generate %W <<Undo>>}
    }
}
```

The test `ztk::has mac` is 1 in the `ztk` program on macOS. `tk windowingsystem` gives `aqua` only with `ztk --windowingsystem aqua`, so test both.

## The pointer and the trackpad

A click is button 1. A right click, or a click with two fingers on the trackpad, is button 3, as on the other platforms. 
```tcl
listbox .l
pack .l -padx 20 -pady 20
.l insert end Apples Pears Plums
bind .l <Button-3> {puts "a right click on row [.l nearest %y]"}
```

## The keyboard focus

Tab and Shift-Tab move the focus between the widgets that take it. The widget with the focus shows the focus ring of macOS. A `ttk::button` with `-default active` has the accent fill of the default button of a Mac dialog.

<!-- figure: macos-gallery-focus | The gallery on macOS with the focus ring of the accent color around the entry | The focus in the entry: `ztk examples/platform-gallery.tcl focus=entry`. -->

## Less motion

When Reduce motion is on in the Accessibility settings, `ztk::animate` shows the end state of each animation at once. A change of the setting while the app runs has an effect at once. [Animation](../../animation.md) has the details.

The next page, [Menus](menus.md), shows the menu bar of macOS.
