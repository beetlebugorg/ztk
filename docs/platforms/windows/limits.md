# Limits on Windows

These parts of Tk and ztk do not work on Windows, or work in a smaller form.

## Commands

- `ztcl::notify` (with `--allow notify`) shows its notification under the name `ztcl`, also from an app with its own name.

## Text

The glyphs do not have the contrast and the gamma of the system yet.

## Windows and menus

- The frames come at 60 each second, also on a monitor with a faster refresh.
- While the user moves a window or drags its edge, the timers of the script (`after`) and the input wait until the mouse button goes up. A window that changes size draws its content at each new size.
- The menus of Windows do not show the `-image` of an entry. The dark menus need Windows 10 version 1903 or later.

## Screen readers

UI Automation does not give the items of a list, such as a listbox, or the text of a text widget. A screen reader cannot move a scale.

The [Linux](../linux/README.md) and [macOS](../macos/README.md) sections have the other desktops.
