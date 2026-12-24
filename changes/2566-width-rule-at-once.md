- **A rule for the width of the window works at the same resize** (#2566):
  in `@media (max-width: 300px)`, a `display`, a `font-size`, or a size
  took effect only at the next resize, and at the start of the program it
  used the width from before the first layout. Colors were right.
