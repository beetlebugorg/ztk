- **A canvas image or bitmap with `-transform` in the right place**: on
  a screen with a scale other than 1, such as a Retina screen, it was
  drawn at a wrong place and size. On a scrolled canvas, or a canvas away
  from the corner of the window, it was drawn at a wrong place at each
  scale (#2543).
