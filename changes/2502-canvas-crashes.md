- **canvas and photo: crashes and a loop with no end** (ztk#2502). These commands
  read freed memory or memory past a list, and now give the result of Tk or an
  error: `CANVAS paint create -stops {}`, a photo `copy` with a -zoom or
  -subsample of more than 32 bits, a window item that takes the window of an
  item in another canvas, a `-command` of `ztk::canvas select` that turns the
  editor off or destroys the canvas, a `<Leave>` binding that deletes the item
  under the pointer, and a trace on `open` that deletes an item while it gets
  an `@file` bitmap. `ztk::canvas rulers` ends at a view far from 0, and the
  origin of a canvas with no `-scrollregion` stays in the range of 32 bits.
