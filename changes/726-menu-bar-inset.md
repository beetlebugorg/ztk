<!-- area: Platforms -->
- **The drawn menu bar starts below the status bar**: on Android and iOS
  the row of `-menu` starts at the top inset of the window, so the status
  bar no longer covers it, and the widgets of the toplevel start below the
  row (#726). A script with a menu bar that also pads its top by
  `tk insets` gets that space twice: remove the padding.
