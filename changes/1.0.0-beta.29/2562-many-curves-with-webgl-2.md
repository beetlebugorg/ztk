<!-- area: Web -->
- **A canvas with many curves draws fast on a web page with WebGL 2**
  (ztk#2562): the time of a frame grew with the square of the count of the
  curves, so 400 curves took 2.5 seconds. The same frame takes 0.1 seconds.
