- **A scroll of a canvas draws only the part that comes into view**: with
  the CPU renderer, the round corners of the canvas, a widget over it, or
  a slanted scroll made each frame draw the whole canvas again. A drag
  over a nautical chart of 7,800 items in a window of 1000x700 now takes
  22 ms for a frame and not 69 ms.
