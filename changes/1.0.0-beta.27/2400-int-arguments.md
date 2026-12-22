<!-- area: Compatibility -->
- **Integers past 64 bits** (ztk#2400): At the level 9.1, an integer argument past 64 bits of `listbox nearest`, `listbox xview`, and `ttk::panedwindow sashpos` gives the overflow error of Tcl 9.1, and `end-1` names a column of a `ttk::treeview` out of bounds.
