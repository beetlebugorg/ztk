# Menus on macOS

On macOS each menu of a script is a native menu of macOS. This page shows the menu bar at the top of the screen, the application menu, the keys of the menu items, and the menus that open in a window.

## The menu bar

Give a toplevel a menu bar with `-menu`, as in Tk. macOS shows the bar of the active window at the top of the screen, after the application menu:

```tcl
menu .bar
. configure -menu .bar
menu .bar.file -tearoff 0
.bar add cascade -label File -menu .bar.file
.bar.file add command -label "New" -accelerator Command-N -command newDoc
.bar.file add command -label "Open..." -accelerator Command-O -command openDoc
.bar.file add separator
.bar.file add command -label "Close" -accelerator Command-W -command {destroy .}
proc newDoc {} {puts new}
proc openDoc {} {puts open}
```

<!-- figure: macos-gallery-menubar | The menu bar of macOS with the File menu of the gallery open | The File menu of the gallery in the menu bar of macOS. -->

The window has no row for the bar, so its content keeps its full height. When no window has a bar, the menu bar shows the application menu alone.

## The application menu

macOS puts the application menu first in the menu bar, with the name of the app. ztk fills it with the standard items:

| Item | What it does |
|---|---|
| About NAME | Calls the proc `tkAboutDialog` of the script, if it exists. |
| Settings... (Command-,) | Calls the proc `::tk::mac::ShowPreferences`, if it exists. |
| Services | The Services menu of macOS. |
| Hide NAME, Hide Others, Show All | Hide and show the windows of the apps, as in each Mac app. |
| Quit NAME (Command-Q) | Calls the proc `::tk::mac::Quit`. With no such proc, it closes the main window, and the app ends. |

NAME is the name of the app of `ztk bundle`, or `ztk` for a script that the `ztk` program runs. Define the procs to connect the items to the script:

```tcl
proc tkAboutDialog {} {
    tk_messageBox -title "About Notes" -message "Notes 1.2" -detail "Made with ztk."
}
proc ::tk::mac::ShowPreferences {} {
    toplevel .settings
    wm title .settings Settings
    ttk::checkbutton .settings.open -text "Open the last file at start" -variable openLast
    pack .settings.open -padx 20 -pady 20
}
proc ::tk::mac::Quit {} {
    if {[tk_messageBox -type yesno -message "Quit Notes?"] eq "yes"} exit
}
```

A cascade of the menu bar with the name `apple` adds its items at the top of the application menu, in place of About:

```tcl
menu .bar.apple -tearoff 0
.bar add cascade -menu .bar.apple
.bar.apple add command -label "About Notes" -command tkAboutDialog
.bar.apple add command -label "Check for Updates..." -command checkUpdates
proc checkUpdates {} {puts check}
```

## The Help menu and the Window menu

Two other names of a cascade have a special place, as in Tk on macOS:

- `.bar.help` is the Help menu of macOS, at the end of the menu bar.
- `.bar.window` is the Window menu of macOS.

```tcl
menu .bar.window -tearoff 0
.bar add cascade -label Window -menu .bar.window
menu .bar.help -tearoff 0
.bar add cascade -label Help -menu .bar.help
.bar.help add command -label "Notes Help" -command {puts help}
```

## Keys of the menu items

An accelerator such as `Command-N` becomes the key equivalent of its item, and the menu shows it with the symbols of macOS. The modifier names are `Command` (or `Cmd`), `Shift`, `Option`, and `Control`, joined with `-` or `+`: `Command-Shift-S`, `Option-Command-I`, `Cmd+,`.

The key equivalent shows the key, and a binding of the script runs the command, as in Tk. When the user presses the key, the key goes to the window as a key event, and the item does not run. So bind each key to the command of its item:

```tcl
bind all <Command-n> newDoc
bind all <Command-o> openDoc
```

One script can give each platform its own keys. macOS uses Command, and the other platforms use Control:

```tcl
if {[ztk::has mac]} {
    set mod Command
    set label Command
} else {
    set mod Control
    set label Ctrl
}
.bar.file entryconfigure "New" -accelerator $label+N
bind all <$mod-n> newDoc
```

## Check and radio items, cascades, and state

Each kind of entry of Tk is a native item:

- A `checkbutton` entry shows a check mark while its variable is on.
- A `radiobutton` entry shows a check mark on the entry of the current value.
- A `cascade` entry opens a submenu.
- A `separator` is the line of macOS.
- An entry with `-state disabled` is gray, and a click on it runs no command.

```tcl
menu .bar.view -tearoff 0
.bar add cascade -label View -menu .bar.view
.bar.view add checkbutton -label "Show Sidebar" -variable sidebar
.bar.view add separator
.bar.view add radiobutton -label "Small" -variable size -value small
.bar.view add radiobutton -label "Large" -variable size -value large
menu .bar.view.sort -tearoff 0
.bar.view add cascade -label "Sort By" -menu .bar.view.sort
.bar.view.sort add command -label Name
.bar.view.sort add command -label Date -state disabled
set sidebar 1
set size small
```

`-postcommand` runs before the menu opens, so it can change the entries. A change of the active item sends `<<MenuSelect>>` to the menu.

A native menu shows the label, the accelerator, the check mark, and the state of each entry. It does not show the `-image`, the `-font`, or the colors of an entry. macOS has no tear-off menus, so a menu with `-tearoff 1` shows no tear-off entry.

## Context menus

`tk_popup` opens a menu of macOS at the pointer. A right click, or a click with two fingers on the trackpad, is button 3. Bind Control-click too, for a mouse with one button:

```tcl
menu .ctx -tearoff 0
.ctx add command -label Cut -command {puts cut}
.ctx add command -label Copy -command {puts copy}
.ctx add command -label Paste -command {puts paste}
text .t -width 40 -height 6
pack .t -padx 10 -pady 10
bind .t <Button-3> {tk_popup .ctx %X %Y}
bind .t <Control-Button-1> {tk_popup .ctx %X %Y}
```

The menu of a `menubutton`, a `ttk::menubutton`, and `tk_optionMenu` is also a menu of macOS.

<!-- figure: macos-gallery-menu | The gallery on macOS with the menu of the menubutton open, a native menu with Apples, Pears, Plums, and Cherries | The menu of a ttk::menubutton is a menu of macOS: `ztk examples/platform-gallery.tcl menu=1`. -->

## A menu in the menu bar icon

The menu of a menu bar icon is a native menu too. [macOS features](features.md#an-icon-in-the-menu-bar) shows it, and the menu of the Dock icon.

The next page, [macOS features](features.md), shows the parts of a Mac that only macOS has.
