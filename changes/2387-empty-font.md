<!-- area: Tk compatibility -->
- **An empty font is an error in Tcl 9.1 mode.** `font measure {} xyz` gives `font "" does not exist`, as wish 9.1 does (unixfont-1.1).
