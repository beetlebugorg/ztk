# macOS

ztk runs a Tk script as a native Mac app on macOS 13 and later, on Apple silicon and on Intel. This section goes from the install to an app that you can give to other people.

<!-- figure: macos-gallery | The widget gallery in a window of macOS, with the traffic lights, buttons, an entry, check and radio buttons, a listbox, a notebook, a combobox, a menubutton, a scale, a progressbar, and a text widget | The widget gallery on macOS: `ztk examples/platform-gallery.tcl`. -->

## What a script gets on macOS

Each toplevel is a window of macOS, with the title bar, the traffic lights, and the full screen of the system. Metal draws the content, and Core Text draws the text in SF Pro. The widgets have the look of AppKit, in the light and the dark appearance and with the accent color that you chose in System Settings.

The parts of macOS that a Mac user expects are native:

- The menu bar at the top of the screen, with the application menu ([Menus](menus.md)).
- The file dialogs and the alerts, as sheets of their window.
- The Dock icon, with a badge, a progress bar, a bounce, and a menu.
- An icon in the menu bar for an app that runs in the background.
- Drags of files to and from Finder.

[macOS features](features.md) shows each one with a script.

<!-- figure: macos-gallery-menubar | The menu bar of macOS with the File menu of the gallery open: New, Open, and Quit, each with its Command key | The menu bar of the gallery, with the File menu open. -->

The texts of a window in the language of the user, with msgcat: [Translations](../../i18n.md).

## From a script to an app

These three commands are the whole path. [Install](install.md) gives `ztk`, and [Develop](develop.md) has each step.

```sh
brew install beetlebugorg/tap/ztk
# A window:
ztk hello.tcl
# An app for the Finder and the Dock:
ztk bundle -o Hello.app hello.tcl
```

`hello.tcl` can be one line:

```tcl
ttk::button .b -text "Hello, Mac" -command exit; pack .b -padx 40 -pady 30
```

## The pages of this section

1. [Install](install.md): Homebrew, the release archive, or a build from source.
2. [Develop](develop.md): run, debug, test, and make an app that you can sign.
3. [Widgets](widgets.md): the look, the keys, and the text on macOS.
4. [Menus](menus.md): the menu bar, the application menu, and the context menus.
5. [macOS features](features.md): the Dock, the menu bar icon, the dialogs, the drags, and the window tabs.
6. [Limits](limits.md): what does not work on macOS.
