# Limits on Linux

These parts of Tk and ztk do not work on Linux, or work in a smaller form. Each item names what to use in its place, where a replacement exists.

## Commands

- `ztk::taskbar`, `ztk::recent`, and `ztk::hotkey` give an error on Linux. `ztk::has taskbar` and `ztk::has recent` give 0.
- The desktop gets no notification from ztk. `ztk::toast` shows a short message at the bottom of the window.
- A tray icon has no menu of its own: `-menu` has no effect. Post a menu from `-command` ([An icon in the tray](features.md#an-icon-in-the-tray)).
- `tk_messageBox`, `tk_chooseColor`, and `tk fontchooser` show the dialogs that ztk draws, with the same look on each desktop.
- `wm attributes -topmost` keeps its value on Wayland and does not change the window.

## The look

- The window does not follow the dark mode or the accent color of the desktop. Use `ztk --dark`.
- ztk draws text only with its own fonts, Inter and JetBrains Mono, and a color emoji font of the system. A family name such as `{DejaVu Serif 12}` selects Inter.
- The menus do not show the `-image` of an entry.

## X11

The X11 client has one window, no menus outside the window, no clipboard, no input method, no drags, no tray, and no file dialog of the desktop. It draws at the scale 1 and does not read `Xft.dpi`. Use a Wayland session for these parts.

## The direct backend

`--direct` needs `--direct-unsafe-test-device`, because the backend does not take full control of the virtual terminal: it sets no keyboard mode and does not handle a switch of the terminal. It has one window, the CPU renderer, and the keys of the US layout.

## Accessibility

A screen reader such as Orca does not see the widgets of a window.

The [macOS](../macos/README.md) section has the native backend of the Mac, and the [Windows](../windows/README.md) section has the backend of Windows.
