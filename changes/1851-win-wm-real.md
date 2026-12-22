<!-- area: Platforms -->
- **The window manager on Windows matches wish 9.1 in wm.test with real
  windows**: `wm geometry` gives the size of the screen right after
  `wm attributes -fullscreen 1` and the old size after 0; a new
  toplevel gives `1x1+0+0` until its first layout; `lower` and `raise`
  map a new toplevel at once; and a window that opens while another
  program is in front leaves the focus of the app where it was (#1851).
