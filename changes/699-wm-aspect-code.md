<!-- area: Tk compatibility -->
- **`wm aspect`, `wm grid`, and `wm iconposition` give the integer error code of Tcl 8.6 (ztk#699).** In Tcl 8.6 mode, a word that is not an integer gives `TCL VALUE INTEGER`, as wish 8.6 does.
