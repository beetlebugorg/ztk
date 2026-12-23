- **The word keys of `text` go where Tk goes** (#2522). Control-Left,
  Control-Right, and the same keys with Shift stop at the places of Tk 8.6
  and of Tk 9.1, each at its level, also over an embedded window and elided
  text. At 9.1, `tk::startOfPreviousWord`, `tk::endOfWord`, and
  `tk::startOfNextWord` use the words of Unicode, as Tk does. On Linux, a
  text has the keys Meta-b, Meta-f, Meta-d, Meta-BackSpace, Meta-Delete,
  Meta-less, and Meta-greater. `+ N any chars` and `+ N display chars` go
  past a window at the place where they end.
