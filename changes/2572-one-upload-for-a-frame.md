<!-- area: Web -->
- **A canvas that changes in many places draws faster on a web page with
  WebGL 2** (ztk#2572): the page built and uploaded the whole scene again
  for each place. With 400 curves and 16 places, a frame needs 9 ms of
  the module and WebGL, and not 69 ms.
