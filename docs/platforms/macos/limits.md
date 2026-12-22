# Limits on macOS

These parts of Tk and ztk do not work on macOS, or work in a smaller form. Each item names what to use in its place, where a replacement exists.

## Commands

- `ztk::recent` gives an error on macOS. `ztk::has recent` gives 0.
- `ztcl::notify` (with `--allow notify`) shows its notification under the name of Script Editor, because macOS shows it through `osascript`.
- `wm attributes -zoomed` keeps its value and does not change the window. `wm state . zoomed` does not change the window either. The green button of the title bar works.

## Menus

- An accelerator shows its key in the menu, but the key does not run the item. Bind the key to the command ([Keys of the menu items](menus.md#keys-of-the-menu-items)).
- A native menu does not show the `-image`, the `-font`, or the colors of an entry. Tear-off menus do not exist on macOS.

## The look

The look of ztk has no small or large control sizes.

## Accessibility

VoiceOver reads the widgets of a window ([VoiceOver](features.md#voiceover)). It cannot edit the text of an entry or move a scale, and the elements are one flat list in each window, with no groups.

## Headless pictures

`ztk --headless` on a Mac draws with the look of Linux. `--look macos` gives the look of macOS, with the fonts of ztk in place of SF Pro, because the headless program has no Core Text. Take a picture of a real window to see the look of macOS.

The [iOS](../ios/README.md) section has the apps of the iPhone and the iPad, which also need a Mac.
