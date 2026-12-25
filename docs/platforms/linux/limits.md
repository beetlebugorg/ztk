# Limits on Linux

These parts of Tk and ztk do not work on Linux, or work in a smaller form. Each item names what to use in its place, where a replacement exists.

## Commands

- `ztk::recent` gives an error on Linux. `ztk::has recent` gives 0.
- `ztk::hotkey` gives an error on X11. On Wayland, the desktop decides the keys of a shortcut ([Global shortcuts](features.md#global-shortcuts)).
- `ztk::taskbar` shows its state only in a dock that reads the Unity launcher API. On X11 it keeps the state and shows nothing.
- The desktop gets no notification from ztk. `ztk::toast` shows a short message at the bottom of the window.
- `tk_messageBox`, `tk_chooseColor`, and `tk fontchooser` show the dialogs that ztk draws, with the same look on each desktop.
- `wm attributes -topmost` keeps its value on Wayland and does not change the window.
- `ztk::dnd drag` on Wayland stops the timers and the frames of the app until the drag ends. On X11 they go on.
- A drop from another app on Wayland stops the app until its data is there, 10 seconds at most.
- On GNOME and weston, the title bar that ztk draws has no shadow and no round corners.

## The look

- On X11, and on a desktop with no Settings portal, the window does not follow the dark mode or the accent color of the desktop. Use `ztk --dark`.
- ztk draws an installed font only when it has TrueType outlines and no variations. A family of CFF fonts (as in many `.otf` files) or of variable fonts selects Inter. Install the TrueType files of the family, or use a family of TrueType fonts ([Text and fonts](widgets.md#text-and-fonts)).
- ztk reads no configuration of fontconfig: an alias such as `Helvetica` for `Liberation Sans` has no effect. Name the installed family.
- Subpixel glyphs (`Xft.rgba`) show only in the windows of the X11 client. A Wayland session with `font-antialiasing` set to `rgba` gets gray glyphs. Turned text, the text of a canvas, a color font, and a window with alpha get gray glyphs. ztk has no interpreter of the hint programs of TrueType fonts, so a hint style moves the edges of the outline with the autohinter of ztk. Turned text and slanted fonts get less hinting.
- The menus do not show the `-image` of an entry.

## X11

A drop from another app, also from another ztk app, is always a copy, on X11 and on Wayland. After a move, the other app deletes its data, and a `<<Drop>>` script cannot say that it wants that. A drag between widgets of one app is a move with `-move 1`.

After the release of the button, a drag out of a window waits 10 seconds for a target that gives no answer, and 60 seconds in all. The app runs in that time.

The X11 client has no menus outside the window, no input method, no tray, and no file dialog of the desktop. Use a Wayland session for these parts.

## The direct backend

`--direct` needs `--direct-unsafe-test-device`, because the backend does not take full control of the virtual terminal: it sets no keyboard mode and does not handle a switch of the terminal. It has one window, the keys of the US layout, and the CPU renderer when Vulkan cannot start. It does not use a swapchain on a display plane (`VK_KHR_display`).

## Accessibility

A screen reader such as Orca reads the widgets of each window ([Screen readers](features.md#screen-readers)). It cannot edit the text of an entry or move a scale, and the place of a widget is in the coordinates of its window, because Wayland gives no place of a window on the screen. The place is the same on X11. When the bus of the screen readers ends while a program runs, the program is silent until you start it again.

The [macOS](../macos/README.md) section has the native backend of the Mac, and the [Windows](../windows/README.md) section has the backend of Windows.
