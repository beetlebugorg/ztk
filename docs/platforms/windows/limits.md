# Limits on Windows

These parts of Tk and ztk do not work on Windows, or work in a smaller form.

## Commands

- The system gets no notification from ztk. `ztk::toast` shows a short message at the bottom of the window.

## Text

- DirectWrite shapes a text with one font. A character that the font does not have shows as the missing glyph, because ztk does not fall back to another font yet.
- Right-to-left text keeps the order of its characters.
- The glyphs do not have the contrast and the gamma of the system yet.
- The entry does not show the text that an input method composes. The input method shows its list of choices next to the entry.

## Windows and menus

- The frames come at 60 each second, also on a monitor with a faster refresh.
- While a window moves or changes size, it shows its last frame until the move ends.
- The menus of Windows do not show the `-image` of an entry. The dark menus need Windows 10 version 1903 or later.

## Screen readers

UI Automation does not give the items of a list, such as a listbox, or the text of a text widget.

The [Linux](../linux/README.md) and [macOS](../macos/README.md) sections have the other desktops.
