- **A canvas with many pictures in the window is fast** (ztk#2573). ztk
  draws pictures from one image page of 1024 rows. From the tenth picture of
  256 by 256 on, it drew each one as thousands of small boxes. The page now
  grows to 2048 and 4096 rows when a paint needs it: 45 such pictures fit. An
  app with few pictures uses no more memory than before.
- **`ztk::draw image` draws all of its photos** (ztk#2574). Of 16 photos of
  256 by 256 it drew 9, with no error. Now 45 fit, and a line on stderr says
  how many photos found no room.
- **A photo of a canvas is sharp on a Mac at a zoom** (ztk#2573). Metal
  drew it soft, and each other renderer drew whole pixels.
