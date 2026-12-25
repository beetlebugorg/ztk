- **A new widget can fade in: `@starting-style`** (#836): a widget that
  appeared took its style at once, as it had no old style for its
  `transition` to start from. The rules in `@starting-style { ... }` are
  that start: `Label { transition: opacity 150ms } @starting-style {
  Label { opacity: 0 } }` fades each new label in. Less motion
  (`ztk::animate reduce`) gives the true style at once. A widget that
  the program hid and shows again starts from the block once more; a
  scroll in a text or a canvas, and a window that comes back from an
  icon, do not count. A widget
  that goes away has no transition yet.
