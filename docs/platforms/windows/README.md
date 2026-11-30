# Windows

ztk runs a Tk script as a native app on Windows 10 and Windows 11. This section goes from the install to a signed program that you can give to other people.

<!-- figure: windows-gallery | The widget gallery in a window of Windows 11, with its title bar, a menu bar, buttons, an entry, check and radio buttons, a listbox, a notebook, a combobox, a menubutton, a scale, a progressbar, and a text widget | The widget gallery on Windows 11: `ztk examples/platform-gallery.tcl`. -->

## What a script gets on Windows

Each toplevel is a window of Windows. Direct3D 12 draws the content, and DirectWrite draws the text in Segoe UI Variable. The widgets have the Fluent look of Windows 11 apps, in light and dark, with the accent color of the system.

The parts of Windows that a user expects are native:

| Part | Page |
|---|---|
| The menu bar of the window, and the context menus | [Menus](menus.md) |
| The file, color, and font dialogs, and the message box | [Windows features](features.md#the-dialogs-of-windows) |
| The taskbar button: progress, a badge, a flash, a jump list, and buttons under the thumbnail | [Windows features](features.md#the-taskbar-button) |
| An icon in the notification area | [Windows features](features.md#an-icon-in-the-notification-area) |
| Drags of files to and from Explorer | [Windows features](features.md#drags-with-explorer) |
| Screen readers, through UI Automation | [Widgets](widgets.md#screen-readers) |

The texts of a window in the language of the user, with msgcat: [Translations](../../i18n.md).

## From a script to an app

```sh
ztk hello.tcl
ztk bundle -o hello.exe --icon hello.png hello.tcl
```

The first command opens a window. The second command writes one program file with the script inside it. `hello.tcl` can be one line:

```tcl
ttk::button .b -text "Hello, Windows" -command exit; pack .b -padx 40 -pady 30
```

## The pages of this section

1. [Install](install.md): the release archive, or a build from source.
2. [Develop](develop.md): run, debug, test, and make a signed program.
3. [Widgets](widgets.md): the look, the scale, the keys, and the text on Windows.
4. [Menus](menus.md): the menu bar, the keys, and the context menus.
5. [Windows features](features.md): the taskbar, the notification area, the dialogs, drags, backdrops, file types, and global shortcuts.
6. [Limits](limits.md): what does not work on Windows.
