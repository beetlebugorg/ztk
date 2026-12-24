- **`-miterlimit` of a canvas item works in the window**: it had an
  effect only in the SVG and PDF exports. Now the window, `find`, `bbox`,
  and `path outline` follow it too, and so does `miterlimit` in a layer
  of `-strokes`. The default is 10 in place of 4, the limit that the
  window always had, so a line with no option looks as before in the
  window, and an export has the same corners as the window. The corners
  of a stippled outline and of a layer of `-strokes` are sharp with the
  join `miter`: they were always cut. `svg import` reads
  `stroke-miterlimit` (#2544).
