`wm` and `winfo` follow Tk on X11 in more cases (unixWm.test 147 to 205 of 281):

- A toplevel with no content and a `-width` and `-height` gets that size.
- A position from the right or the bottom, such as `-10-5`, puts the window 10 pixels from the right edge, and `wm geometry` gives it back in the same form.
- `winfo x` and `winfo y` of a toplevel give its place on the screen.
- `winfo containing` skips a withdrawn, iconic, or not yet mapped toplevel, and follows the stacking order.
- `raise W OTHER` and `lower W OTHER` put a toplevel next to another toplevel.
- `update idletasks` lays out each toplevel. A toplevel gets Unmap when it is iconified or withdrawn, Map when it comes back, and Configure when it moves.
- `wm iconwindow` moves the icon window off the screen with the state `icon`.
- `wm colormapwindows` lists the widgets with a `-colormap` until a script sets the list.
- `-setgrid` in a toplevel other than `.` sets the grid of that toplevel, and drops the size of `wm geometry`.
- `wm icon` gives the error "ambiguous option", and `wm state` lists no `zoomed` in its error on Linux.
- `wm overrideredirect` of a menu gives 1, and the error of a bad geometry keeps its `=`.
