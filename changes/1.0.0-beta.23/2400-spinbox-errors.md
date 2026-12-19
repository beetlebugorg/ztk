- spinbox, ttk::spinbox, entry, and the ttk entries give the errors of
  wish: the error codes of a bad format, a bad range, and a bad element,
  "ambiguous" for an empty word, and the sorted element names at
  Tcl 9.1. The disabled, readonly, and select colors of entry and
  spinbox take an empty value. ttk::spinbox takes any `-format`, and
  at Tcl 9.1 its `-from`, `-to`, and `-increment` default to `0.0`,
  `0.0`, and `1.0`. (#2400)
