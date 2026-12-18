<!-- area: Compatibility -->
- `-length` of a ttk scale and a ttk progressbar is the whole length of the widget, and the `-padding` of a ttk treeview counts once, as in Tk 8.6. This changes the geometry on each platform: `-length 200` asked for 204 pixels before, and `-padding 10` added 40 pixels to the treeview, where it now adds 20 (#691).
